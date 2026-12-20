import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/audio_fx.dart';
import '../../providers/audio_fx_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';

Future<void> showAudioFxSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AudioFxSheet(),
  );
}

class _AudioFxSheet extends ConsumerStatefulWidget {
  const _AudioFxSheet();

  @override
  ConsumerState<_AudioFxSheet> createState() => _AudioFxSheetState();
}

class _AudioFxSheetState extends ConsumerState<_AudioFxSheet> {
  int _tab = 0; // 0 = Vibes, 1 = EQ Curve

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fx = ref.watch(audioFxProvider);
    final fxCtrl = ref.read(audioFxProvider.notifier);
    final artAccent = ref.watch(playerProvider.select((p) => p.dominantColor));
    final accent = artAccent ?? t.accent;

    return DraggableScrollableSheet(
      initialChildSize: 0.80,
      minChildSize: 0.50,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Sound FX',
                      style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (fx.isActive)
                    TextButton(
                      onPressed: () {
                        ref.read(settingsProvider.notifier).hapticLight();
                        fxCtrl.reset();
                      },
                      style: TextButton.styleFrom(foregroundColor: t.inkMuted),
                      child: const Text('Reset'),
                    ),
                  Switch(
                    value: fx.enabled,
                    activeThumbColor: accent,
                    onChanged: (v) {
                      ref.read(settingsProvider.notifier).hapticSelection();
                      fxCtrl.setEnabled(v);
                    },
                  ),
                ],
              ),
            ),

            // 2-tab pill switcher
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: t.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    _PillTab('Vibes', _tab == 0, accent, () => setState(() => _tab = 0)),
                    _PillTab('EQ Curve', _tab == 1, accent, () => setState(() => _tab = 1)),
                  ],
                ),
              ),
            ),

            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                child: _tab == 0
                    ? _VibesTab(
                        key: const ValueKey('vibes'),
                        controller: scrollController,
                        fx: fx,
                        accent: accent,
                      )
                    : _EqTab(
                        key: const ValueKey('eq'),
                        controller: scrollController,
                        fx: fx,
                        accent: accent,
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _VibesTab extends ConsumerWidget {
  const _VibesTab({
    super.key,
    required this.controller,
    required this.fx,
    required this.accent,
  });

  final ScrollController controller;
  final AudioFxState fx;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final fxCtrl = ref.read(audioFxProvider.notifier);

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        // Preset grid
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.35,
          ),
          itemCount: VibePreset.all.length,
          itemBuilder: (context, index) {
            final preset = VibePreset.all[index];
            final active = (preset.id == 'flat' && !fx.enabled) ||
                (fx.enabled && fx.presetId == preset.id);
            return Material(
              color: active ? accent.withValues(alpha: 0.18) : t.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  ref.read(settingsProvider.notifier).hapticLight();
                  fxCtrl.applyPreset(preset);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: active ? accent : t.hairline,
                      width: active ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        preset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(
                          color: active ? accent : t.ink,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        preset.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.monoStyle.copyWith(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 22),

        // Tempo & Pitch block
        Row(
          children: [
            Text('TEMPO & PITCH', style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5)),
            const Spacer(),
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () {
                ref.read(settingsProvider.notifier).hapticSelection();
                fxCtrl.setLinkSpeedPitch(!fx.linkSpeedPitch);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: fx.linkSpeedPitch ? accent.withValues(alpha: 0.16) : t.surfaceElevated,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      fx.linkSpeedPitch ? LucideIcons.link2 : LucideIcons.unlink2,
                      size: 12,
                      color: fx.linkSpeedPitch ? accent : t.inkMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Vinyl link',
                      style: context.text.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: fx.linkSpeedPitch ? accent : t.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _FxSliderRow(
          label: 'Speed',
          valueLabel: '${fx.speed.toStringAsFixed(2)}×',
          value: fx.speed,
          min: 0.60,
          max: 1.50,
          accent: accent,
          onChanged: fxCtrl.setSpeed,
        ),
        if (!fx.linkSpeedPitch)
          _FxSliderRow(
            label: 'Pitch',
            valueLabel: '${fx.pitch.toStringAsFixed(2)}×',
            value: fx.pitch,
            min: 0.60,
            max: 1.50,
            accent: accent,
            onChanged: fxCtrl.setPitch,
          ),

        const SizedBox(height: 16),

        // Reverb block
        Text('REVERB', style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5)),
        const SizedBox(height: 8),
        _FxSliderRow(
          label: 'Mix',
          valueLabel: '${(fx.reverbMix * 100).round()}%',
          value: fx.reverbMix,
          min: 0.0,
          max: 1.0,
          accent: accent,
          onChanged: fxCtrl.setReverbMix,
        ),
        if (fx.hasEnvReverb) ...[
          _FxSliderRow(
            label: 'Decay',
            valueLabel: '${(0.5 + fx.reverbRoom * 5.1).toStringAsFixed(1)}s',
            value: fx.reverbRoom,
            min: 0.0,
            max: 1.0,
            accent: accent,
            onChanged: fxCtrl.setReverbRoom,
          ),
          _FxSliderRow(
            label: 'Warmth',
            valueLabel: '${(fx.reverbWarmth * 100).round()}%',
            value: fx.reverbWarmth,
            min: 0.0,
            max: 1.0,
            accent: accent,
            onChanged: fxCtrl.setReverbWarmth,
          ),
        ] else
          _FxSliderRow(
            label: 'Room',
            valueLabel: '${(fx.reverbRoom * 100).round()}%',
            value: fx.reverbRoom,
            min: 0.0,
            max: 1.0,
            accent: accent,
            onChanged: fxCtrl.setReverbRoom,
          ),

        const SizedBox(height: 16),

        // Tone / Space block
        Text('SPACE & PUNCH', style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5)),
        const SizedBox(height: 8),
        _FxSliderRow(
          label: 'Bass',
          valueLabel: '${(fx.bassBoost / 10).round()}%',
          value: fx.bassBoost.toDouble(),
          min: 0.0,
          max: 1000.0,
          accent: accent,
          onChanged: (v) => fxCtrl.setBassBoost(v.round()),
        ),
        _FxSliderRow(
          label: 'Width',
          valueLabel: '${(fx.virtualizer / 10).round()}%',
          value: fx.virtualizer.toDouble(),
          min: 0.0,
          max: 1000.0,
          accent: accent,
          onChanged: (v) => fxCtrl.setVirtualizer(v.round()),
        ),
      ],
    );
  }
}

class _EqTab extends ConsumerWidget {
  const _EqTab({
    super.key,
    required this.controller,
    required this.fx,
    required this.accent,
  });

  final ScrollController controller;
  final AudioFxState fx;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final fxCtrl = ref.read(audioFxProvider.notifier);

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      children: [
        // Interactive spline EQ canvas
        Container(
          height: 230,
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
          decoration: BoxDecoration(
            color: t.surfaceElevated,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.hairline),
          ),
          child: _InteractiveEqCurve(
            gainsDb: fx.bandGainsDb,
            freqsHz: fx.centerFreqsHz,
            minDb: fx.minGainDb,
            maxDb: fx.maxGainDb,
            accent: accent,
            enabled: fx.enabled && fx.eqEnabled,
            onBandChanged: (idx, db) {
              fxCtrl.setBandGain(idx, db);
            },
          ),
        ),
        const SizedBox(height: 16),

        // Quick numeric readout pills
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(5, (i) {
            final db = fx.bandGainsDb[i];
            final sign = db > 0 ? '+' : '';
            return Column(
              children: [
                Text(
                  '$sign${db.toStringAsFixed(1)}',
                  style: t.monoStyle.copyWith(
                    color: db.abs() > 0.1 && fx.enabled ? accent : t.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _fmtFreq(i < fx.centerFreqsHz.length ? fx.centerFreqsHz[i] : 1000),
                  style: t.monoStyle.copyWith(fontSize: 10),
                ),
              ],
            );
          }),
        ),

        const SizedBox(height: 22),

        Row(
          children: [
            Text('HEADROOM / PREAMP', style: t.monoStyle.copyWith(letterSpacing: 1.1, fontSize: 10.5)),
            const Spacer(),
            TextButton(
              onPressed: () {
                ref.read(settingsProvider.notifier).hapticLight();
                fxCtrl.setEqEnabled(!fx.eqEnabled);
              },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: fx.eqEnabled ? accent : t.inkMuted,
              ),
              child: Text(fx.eqEnabled ? 'EQ On' : 'EQ Off'),
            ),
          ],
        ),
        _FxSliderRow(
          label: 'Gain',
          valueLabel: '${fx.preampDb > 0 ? '+' : ''}${fx.preampDb.toStringAsFixed(1)} dB',
          value: fx.preampDb,
          min: -6.0,
          max: 6.0,
          accent: accent,
          onChanged: fxCtrl.setPreampDb,
        ),
      ],
    );
  }

  String _fmtFreq(int hz) {
    if (hz >= 1000) {
      final k = hz / 1000;
      return k == k.roundToDouble() ? '${k.toInt()}k' : '${k.toStringAsFixed(1)}k';
    }
    return '${hz}Hz';
  }
}

class _InteractiveEqCurve extends StatefulWidget {
  const _InteractiveEqCurve({
    required this.gainsDb,
    required this.freqsHz,
    required this.minDb,
    required this.maxDb,
    required this.accent,
    required this.enabled,
    required this.onBandChanged,
  });

  final List<double> gainsDb;
  final List<int> freqsHz;
  final double minDb;
  final double maxDb;
  final Color accent;
  final bool enabled;
  final void Function(int index, double gainDb) onBandChanged;

  @override
  State<_InteractiveEqCurve> createState() => _InteractiveEqCurveState();
}

class _InteractiveEqCurveState extends State<_InteractiveEqCurve> {
  int? _activeBand;

  void _handlePointer(Offset local, Size size) {
    final count = widget.gainsDb.length;
    if (count == 0) return;
    final usableW = math.max(1.0, size.width - 28);
    final usableH = math.max(1.0, size.height - 20);
    final relX = ((local.dx - 14) / usableW).clamp(0.0, 1.0);
    final idx = _activeBand ?? (relX * (count - 1)).round().clamp(0, count - 1);
    final relY = ((local.dy - 10) / usableH).clamp(0.0, 1.0);
    final db = widget.maxDb - relY * (widget.maxDb - widget.minDb);
    setState(() => _activeBand = idx);
    widget.onBandChanged(idx, double.parse(db.toStringAsFixed(1)));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => _handlePointer(d.localPosition, size),
          onPanUpdate: (d) => _handlePointer(d.localPosition, size),
          onPanEnd: (_) => setState(() => _activeBand = null),
          onTapDown: (d) {
            _activeBand = null;
            _handlePointer(d.localPosition, size);
            setState(() => _activeBand = null);
          },
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: _EqCurvePainter(
                gainsDb: widget.gainsDb,
                minDb: widget.minDb,
                maxDb: widget.maxDb,
                accent: widget.enabled ? widget.accent : t.inkMuted,
                gridColor: t.hairline,
                activeBand: _activeBand,
                surfaceColor: t.surfaceElevated,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  _EqCurvePainter({
    required this.gainsDb,
    required this.minDb,
    required this.maxDb,
    required this.accent,
    required this.gridColor,
    required this.activeBand,
    required this.surfaceColor,
  });

  final List<double> gainsDb;
  final double minDb;
  final double maxDb;
  final Color accent;
  final Color gridColor;
  final int? activeBand;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 14.0;
    const padY = 10.0;
    final usableW = size.width - padX * 2;
    final usableH = size.height - padY * 2;
    final zeroY = padY + usableH * (maxDb / (maxDb - minDb));

    // Subtle horizontal dB rails
    final railPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final frac in [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final y = padY + usableH * frac;
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), railPaint);
    }

    // Build control points
    final pts = <Offset>[];
    for (var i = 0; i < gainsDb.length; i++) {
      final x = padX + (gainsDb.length == 1 ? usableW / 2 : usableW * (i / (gainsDb.length - 1)));
      final norm = ((maxDb - gainsDb[i]) / (maxDb - minDb)).clamp(0.0, 1.0);
      pts.add(Offset(x, padY + usableH * norm));
    }
    if (pts.isEmpty) return;

    // Smooth cubic path through band points
    final curve = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      curve.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    // Translucent fill down to 0 dB center line
    final fill = Path.from(curve)
      ..lineTo(pts.last.dx, zeroY)
      ..lineTo(pts.first.dx, zeroY)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.28),
            accent.withValues(alpha: 0.04),
          ],
        ).createShader(Rect.fromLTWH(0, padY, size.width, usableH)),
    );

    // Main spline stroke
    canvas.drawPath(
      curve,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    // Precision node thumbs
    for (var i = 0; i < pts.length; i++) {
      final isHot = i == activeBand;
      if (isHot) {
        canvas.drawCircle(pts[i], 14, Paint()..color = accent.withValues(alpha: 0.22));
      }
      canvas.drawCircle(pts[i], isHot ? 8 : 6, Paint()..color = accent);
      canvas.drawCircle(pts[i], isHot ? 3.5 : 2.5, Paint()..color = surfaceColor);
    }
  }

  @override
  bool shouldRepaint(covariant _EqCurvePainter old) =>
      old.accent != accent ||
      old.activeBand != activeBand ||
      old.gainsDb != gainsDb;
}

class _FxSliderRow extends StatelessWidget {
  const _FxSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.accent,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final Color accent;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(label, style: context.text.bodyMedium?.copyWith(color: t.ink, fontSize: 13.5)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: accent,
              inactiveTrackColor: t.ink.withValues(alpha: 0.14),
              thumbColor: accent,
              overlayColor: accent.withValues(alpha: 0.16),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 54,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: t.monoStyle.copyWith(fontSize: 11.5, color: t.ink),
          ),
        ),
      ],
    );
  }
}

class _PillTab extends StatelessWidget {
  const _PillTab(this.label, this.selected, this.accent, this.onTap);
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? t.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Center(
            child: Text(
              label,
              style: context.text.labelLarge?.copyWith(
                fontSize: 13,
                color: selected ? accent : t.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
