import 'dart:async';
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/lyrics_data.dart';
import '../../domain/models/track.dart';
import '../../providers/core_providers.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';

Future<void> showLyricsSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _LyricsSheet(track: track),
  );
}

class _LyricsSheet extends ConsumerStatefulWidget {
  const _LyricsSheet({required this.track});

  final Track track;

  @override
  ConsumerState<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends ConsumerState<_LyricsSheet> {
  final CancelToken _cancelToken = CancelToken();
  final ScrollController _scrollController = ScrollController();

  // Isolated value notifiers prevent full-list rebuilds on every position tick.
  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(-1);
  final ValueNotifier<double> _activeProgress = ValueNotifier<double>(0.0);

  StreamSubscription<Duration>? _positionSub;
  List<GlobalKey> _lineKeys = const [];
  LyricsData? _lyrics;
  bool _loading = true;
  bool _autoScrollPaused = false;
  bool _expanded = false;
  Timer? _resumeScrollTimer;

  @override
  void initState() {
    super.initState();
    _loadLyrics();
    _bindPositionStream();
  }

  void _bindPositionStream() {
    final player = ref.read(audioHandlerProvider).player;
    _positionSub = player.positionStream.listen(_onPositionTick);
  }

  void _onPositionTick(Duration rawPos) {
    final data = _lyrics;
    if (data == null || !data.hasSynced) return;
    final settings = ref.read(settingsProvider);
    final adjusted = rawPos + Duration(milliseconds: settings.lyricsOffsetMs);
    final nextIdx = data.activeLineIndex(adjusted);

    if (nextIdx != _activeIndex.value) {
      _activeIndex.value = nextIdx;
      if (!_autoScrollPaused && nextIdx >= 0) {
        _scrollToLine(nextIdx, settings);
      }
    }

    if (settings.lyricsKaraokeSweep && nextIdx >= 0 && nextIdx < data.syncedLines.length) {
      final startMs = data.syncedLines[nextIdx].timestamp.inMilliseconds;
      final endMs = (nextIdx + 1 < data.syncedLines.length)
          ? data.syncedLines[nextIdx + 1].timestamp.inMilliseconds
          : startMs + 4200;
      final span = (endMs - startMs).clamp(300, 12000);
      final frac = ((adjusted.inMilliseconds - startMs) / span).clamp(0.0, 1.0);
      _activeProgress.value = frac;
    } else {
      _activeProgress.value = 1.0;
    }
  }

  void _scrollToLine(int index, AppSettings settings) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || index >= _lineKeys.length) return;
      final ctx = _lineKeys[index].currentContext;
      if (ctx == null) return;
      final (duration, curve) = _animSpec(settings);
      Scrollable.ensureVisible(
        ctx,
        alignment: settings.lyricsStyle == LyricsStyleMode.editorial ? 0.42 : 0.34,
        duration: duration,
        curve: curve,
      );
    });
  }

  (Duration, Curve) _animSpec(AppSettings settings) {
    if (settings.reduceMotion) {
      return (const Duration(milliseconds: 120), Curves.linear);
    }
    return switch (settings.lyricsAnim) {
      LyricsAnimPreset.spring => (const Duration(milliseconds: 420), Curves.easeOutCubic),
      LyricsAnimPreset.silk => (const Duration(milliseconds: 620), Curves.easeInOutCubic),
      LyricsAnimPreset.snap => (const Duration(milliseconds: 140), Curves.easeOut),
    };
  }

  Future<void> _loadLyrics() async {
    final res = await ref
        .read(lyricsServiceProvider)
        .fetchLyrics(widget.track, cancelToken: _cancelToken);
    if (!mounted) return;
    setState(() {
      _lyrics = res;
      _loading = false;
      _lineKeys = List.generate(res?.syncedLines.length ?? 0, (_) => GlobalKey());
    });
    final currentPos = ref.read(audioHandlerProvider).player.position;
    _onPositionTick(currentPos);
  }

  void _pauseAutoScrollTemporarily() {
    _resumeScrollTimer?.cancel();
    if (!_autoScrollPaused) {
      setState(() => _autoScrollPaused = true);
    }
    _resumeScrollTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _autoScrollPaused = false);
      final idx = _activeIndex.value;
      if (idx >= 0) _scrollToLine(idx, ref.read(settingsProvider));
    });
  }

  void _resyncScroll() {
    _resumeScrollTimer?.cancel();
    setState(() => _autoScrollPaused = false);
    final idx = _activeIndex.value;
    if (idx >= 0) _scrollToLine(idx, ref.read(settingsProvider));
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _resumeScrollTimer?.cancel();
    _cancelToken.cancel();
    _scrollController.dispose();
    _activeIndex.dispose();
    _activeProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);
    final artAccent = ref.watch(playerProvider.select((p) => p.dominantColor));
    final accent = (settings.accentSource == AccentSourceMode.albumArt && artAccent != null)
        ? artAccent
        : t.accent;

    final bgTop = context.isDark
        ? Color.lerp(const Color(0xFF0E0E11), accent, 0.28)!
        : Color.lerp(const Color(0xFFF6F4EF), accent, 0.14)!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      height: MediaQuery.sizeOf(context).height * (_expanded ? 0.96 : 0.80),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(_expanded ? 14 : 26)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bgTop, t.canvas],
          stops: const [0.0, 0.65],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Drag handle + header wrapped in RepaintBoundary so lyric ticks never repaint it
          RepaintBoundary(
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: t.inkMuted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              widget.track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodyMedium?.copyWith(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.type, size: 19),
                        tooltip: 'Lyrics style',
                        onPressed: () => _showStyleSheet(context, accent),
                      ),
                      IconButton(
                        icon: Icon(
                          _expanded ? LucideIcons.minimize2 : LucideIcons.maximize2,
                          size: 18,
                        ),
                        tooltip: _expanded ? 'Collapse' : 'Expand',
                        onPressed: () => setState(() => _expanded = !_expanded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Lyrics body with soft top/bottom ShaderMask fade
          Expanded(
            child: Stack(
              children: [
                _buildBody(context, t, settings, accent),
                if (_autoScrollPaused && (_lyrics?.hasSynced ?? false))
                  Positioned(
                    bottom: 20,
                    right: 20,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: accent.computeLuminance() > 0.52
                            ? const Color(0xFF111113)
                            : Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        elevation: 2,
                      ),
                      onPressed: _resyncScroll,
                      icon: const Icon(LucideIcons.locateFixed, size: 15),
                      label: const Text('Sync'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CadenceTokens t,
    AppSettings settings,
    Color accent,
  ) {
    final data = _lyrics;
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(strokeWidth: 2, color: accent),
      );
    }
    if (data == null || !data.hasAny) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.alignLeft, size: 32, color: t.inkMuted),
            const SizedBox(height: 12),
            Text('No lyrics found', style: context.text.titleMedium),
          ],
        ),
      );
    }

    final fadeMask = ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.09, 0.88, 1.0],
        colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: data.hasSynced
          ? NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is UserScrollNotification && n.direction != ScrollDirection.idle) {
                  _pauseAutoScrollTemporarily();
                }
                return false;
              },
              child: ValueListenableBuilder<int>(
                valueListenable: _activeIndex,
                builder: (context, activeIdx, _) {
                  final lines = data.syncedLines;
                  return SingleChildScrollView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(26, 48, 26, 180),
                    child: Column(
                      crossAxisAlignment: settings.lyricsStyle == LyricsStyleMode.editorial
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: List.generate(lines.length, (i) {
                        final line = lines[i];
                        final distance = activeIdx < 0 ? 1 : (i - activeIdx).abs();
                        return RepaintBoundary(
                          key: _lineKeys[i],
                          child: _GpuLyricLine(
                            text: line.text,
                            isActive: i == activeIdx,
                            isPast: activeIdx >= 0 && i < activeIdx,
                            distance: distance,
                            settings: settings,
                            accent: accent,
                            progressListenable: i == activeIdx ? _activeProgress : null,
                            onTap: () {
                              ref.read(settingsProvider.notifier).hapticSelection();
                              final target = line.timestamp -
                                  Duration(milliseconds: settings.lyricsOffsetMs);
                              ref
                                  .read(playerProvider.notifier)
                                  .seek(target.isNegative ? Duration.zero : target);
                              _resyncScroll();
                            },
                            onLongPress: () {
                              Clipboard.setData(ClipboardData(text: line.text));
                              ref.read(settingsProvider.notifier).hapticLight();
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Copied lyric line')),
                              );
                            },
                          ),
                        );
                      }),
                    ),
                  );
                },
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(26, 28, 26, 90),
              child: Text(
                data.plainLyrics ?? '',
                textAlign: settings.lyricsStyle == LyricsStyleMode.editorial
                    ? TextAlign.center
                    : TextAlign.left,
                style: context.text.titleLarge?.copyWith(
                  fontSize: 20 * settings.lyricsScale,
                  height: 1.65,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
    );

    return fadeMask;
  }

  void _showStyleSheet(BuildContext context, Color accent) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final s = ref.watch(settingsProvider);
          final n = ref.read(settingsProvider.notifier);
          final t = context.tokens;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Lyrics look', style: ctx.text.titleLarge),
                  const SizedBox(height: 14),
                  _ChoiceStrip<LyricsStyleMode>(
                    label: 'Style',
                    value: s.lyricsStyle,
                    accent: accent,
                    items: const [
                      (LyricsStyleMode.fluid, 'Fluid'),
                      (LyricsStyleMode.editorial, 'Centered'),
                      (LyricsStyleMode.spotlight, 'Spotlight'),
                    ],
                    onChanged: n.setLyricsStyle,
                  ),
                  const SizedBox(height: 12),
                  _ChoiceStrip<LyricsAnimPreset>(
                    label: 'Motion',
                    value: s.lyricsAnim,
                    accent: accent,
                    items: const [
                      (LyricsAnimPreset.spring, 'Spring'),
                      (LyricsAnimPreset.silk, 'Silk'),
                      (LyricsAnimPreset.snap, 'Snap'),
                    ],
                    onChanged: n.setLyricsAnim,
                  ),
                  const SizedBox(height: 12),
                  _ChoiceStrip<double>(
                    label: 'Size',
                    value: s.lyricsScale,
                    accent: accent,
                    items: const [
                      (0.88, 'Small'),
                      (1.0, 'Medium'),
                      (1.16, 'Large'),
                    ],
                    onChanged: n.setLyricsScale,
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Karaoke line sweep'),
                    value: s.lyricsKaraokeSweep,
                    activeThumbColor: accent,
                    onChanged: n.setLyricsKaraokeSweep,
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Depth blur on inactive lines'),
                    value: s.lyricsDepthBlur,
                    activeThumbColor: accent,
                    onChanged: n.setLyricsDepthBlur,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text('Sync offset', style: context.text.bodyLarge?.copyWith(fontSize: 14)),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(LucideIcons.minus, size: 17),
                        onPressed: () => n.setLyricsOffsetMs(s.lyricsOffsetMs - 250),
                      ),
                      Text(
                        '${(s.lyricsOffsetMs / 1000).toStringAsFixed(2)}s',
                        style: t.monoStyle.copyWith(color: t.ink, fontSize: 12),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(LucideIcons.plus, size: 17),
                        onPressed: () => n.setLyricsOffsetMs(s.lyricsOffsetMs + 250),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// GPU-composited lyric line: text is laid out ONCE at final bold size.
/// Animates strictly via Transform.scale + Opacity (zero Paragraph re-layout).
class _GpuLyricLine extends StatelessWidget {
  const _GpuLyricLine({
    required this.text,
    required this.isActive,
    required this.isPast,
    required this.distance,
    required this.settings,
    required this.accent,
    required this.progressListenable,
    required this.onTap,
    required this.onLongPress,
  });

  final String text;
  final bool isActive;
  final bool isPast;
  final int distance;
  final AppSettings settings;
  final Color accent;
  final ValueNotifier<double>? progressListenable;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isCentered = settings.lyricsStyle == LyricsStyleMode.editorial;
    final isSpotlight = settings.lyricsStyle == LyricsStyleMode.spotlight;

    final double baseOpacity;
    if (isActive) {
      baseOpacity = 1.0;
    } else if (isSpotlight) {
      baseOpacity = distance == 1 ? 0.30 : 0.16;
    } else if (isPast) {
      baseOpacity = 0.34;
    } else {
      baseOpacity = (distance == 1 ? 0.56 : (distance == 2 ? 0.42 : 0.30));
    }

    final targetScale = isActive ? 1.0 : (isSpotlight ? 0.85 : 0.88);
    final (duration, curve) = switch (settings.reduceMotion ? LyricsAnimPreset.snap : settings.lyricsAnim) {
      LyricsAnimPreset.spring => (const Duration(milliseconds: 360), Curves.easeOutBack),
      LyricsAnimPreset.silk => (const Duration(milliseconds: 520), Curves.easeInOutCubic),
      LyricsAnimPreset.snap => (const Duration(milliseconds: 120), Curves.easeOut),
    };

    final textStyle = context.text.headlineSmall!.copyWith(
      fontSize: 25 * settings.lyricsScale,
      fontWeight: FontWeight.w800,
      height: 1.24,
      letterSpacing: -0.4,
      color: t.ink,
    );

    Widget textWidget;
    if (isActive && settings.lyricsKaraokeSweep && progressListenable != null) {
      textWidget = ValueListenableBuilder<double>(
        valueListenable: progressListenable!,
        builder: (_, prog, child) {
          final stop = prog.clamp(0.02, 1.0);
          return ShaderMask(
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                t.ink,
                t.ink,
                t.ink.withValues(alpha: 0.42),
              ],
              stops: [0.0, stop, (stop + 0.12).clamp(0.0, 1.0)],
            ).createShader(rect),
            blendMode: BlendMode.srcIn,
            child: child,
          );
        },
        child: Text(
          text,
          textAlign: isCentered ? TextAlign.center : TextAlign.left,
          style: textStyle,
        ),
      );
    } else {
      textWidget = Text(
        text,
        textAlign: isCentered ? TextAlign.center : TextAlign.left,
        style: textStyle,
      );
    }

    if (!isActive && settings.lyricsDepthBlur && !settings.reduceMotion) {
      final sigma = (distance * 0.7).clamp(0.6, 2.2);
      textWidget = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: textWidget,
      );
    }

    final inner = Padding(
      padding: EdgeInsets.symmetric(
        vertical: isCentered ? 13 : 11,
        horizontal: isSpotlight ? 4 : 0,
      ),
      child: Row(
        mainAxisSize: isCentered ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (isSpotlight)
            AnimatedContainer(
              duration: duration,
              width: isActive ? 3.5 : 0,
              height: isActive ? 26 : 0,
              margin: EdgeInsets.only(right: isActive ? 12 : 0),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          Flexible(child: textWidget),
        ],
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedOpacity(
        duration: duration,
        curve: Curves.easeOut,
        opacity: baseOpacity,
        child: AnimatedScale(
          scale: targetScale,
          duration: duration,
          curve: curve,
          alignment: isCentered ? Alignment.center : Alignment.centerLeft,
          child: inner,
        ),
      ),
    );
  }
}

class _ChoiceStrip<T> extends StatelessWidget {
  const _ChoiceStrip({
    required this.label,
    required this.value,
    required this.accent,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Color accent;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(label, style: context.text.bodyMedium?.copyWith(color: t.ink, fontSize: 13)),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: t.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: items.map((item) {
                final selected = item.$1 == value;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => onChanged(item.$1),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: selected ? t.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Center(
                        child: Text(
                          item.$2,
                          style: context.text.labelSmall?.copyWith(
                            color: selected ? accent : t.inkMuted,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}
