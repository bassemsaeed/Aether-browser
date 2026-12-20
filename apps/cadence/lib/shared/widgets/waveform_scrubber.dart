import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

class WaveformScrubber extends StatefulWidget {
  const WaveformScrubber({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.buffered = Duration.zero,
    this.accentColor,
    this.onDragStart,
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final Color? accentColor;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onDragStart;

  @override
  State<WaveformScrubber> createState() => _WaveformScrubberState();
}

class _WaveformScrubberState extends State<WaveformScrubber> {
  double? _dragFraction;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final accent = widget.accentColor ?? t.accent;
    final totalMs = widget.duration.inMilliseconds;
    final posFrac = totalMs > 0
        ? (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;
    final bufFrac = totalMs > 0
        ? (widget.buffered.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;

    final activeFrac = _dragFraction ?? posFrac;
    final displayPos = _dragFraction != null
        ? Duration(milliseconds: (_dragFraction! * totalMs).round())
        : widget.position;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.clamp(1.0, double.infinity);

            void updateDrag(Offset localPos) {
              if (totalMs <= 0) return;
              setState(() {
                _dragFraction = (localPos.dx / width).clamp(0.0, 1.0);
              });
            }

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) {
                widget.onDragStart?.call();
                updateDrag(d.localPosition);
              },
              onHorizontalDragUpdate: (d) => updateDrag(d.localPosition),
              onHorizontalDragEnd: (_) {
                final frac = _dragFraction;
                setState(() => _dragFraction = null);
                if (frac != null && totalMs > 0) {
                  widget.onSeek(Duration(milliseconds: (frac * totalMs).round()));
                }
              },
              onTapDown: (d) {
                if (totalMs <= 0) return;
                widget.onDragStart?.call();
                final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                widget.onSeek(Duration(milliseconds: (frac * totalMs).round()));
              },
              child: SizedBox(
                height: 36,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    // Base rail
                    Container(
                      height: _dragFraction != null ? 6 : 4,
                      decoration: BoxDecoration(
                        color: t.ink.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    // Buffered rail
                    FractionallySizedBox(
                      widthFactor: bufFrac,
                      child: Container(
                        height: _dragFraction != null ? 6 : 4,
                        decoration: BoxDecoration(
                          color: t.ink.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    // Active progress rail
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 90),
                      height: _dragFraction != null ? 6 : 4,
                      width: width * activeFrac,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    // Tactile expanding thumb
                    Positioned(
                      left: (width * activeFrac - (_dragFraction != null ? 9 : 6))
                          .clamp(0.0, (width - 12).clamp(0.0, double.infinity)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        curve: Curves.easeOutCubic,
                        width: _dragFraction != null ? 18 : 12,
                        height: _dragFraction != null ? 18 : 12,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: _dragFraction != null ? 0.45 : 0.2),
                              blurRadius: _dragFraction != null ? 12 : 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDuration(displayPos),
                style: t.monoStyle.copyWith(
                  color: _dragFraction != null ? accent : t.inkMuted,
                ),
              ),
              Text(
                totalMs > 0 ? formatDuration(widget.duration) : '--:--',
                style: t.monoStyle,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
