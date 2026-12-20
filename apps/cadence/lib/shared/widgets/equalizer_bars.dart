import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class EqualizerBars extends StatefulWidget {
  const EqualizerBars({
    super.key,
    required this.playing,
    required this.color,
    this.size = 16,
    this.reduceMotion = false,
  });

  final bool playing;
  final Color color;
  final double size;
  final bool reduceMotion;

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.playing && !widget.reduceMotion) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant EqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !widget.reduceMotion) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      if (_controller.isAnimating) _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _EqPainter(
              t: widget.playing ? _controller.value : 0.0,
              playing: widget.playing,
              reduceMotion: widget.reduceMotion,
              color: widget.color,
            ),
          );
        },
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  _EqPainter({
    required this.t,
    required this.playing,
    required this.reduceMotion,
    required this.color,
  });

  final double t;
  final bool playing;
  final bool reduceMotion;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;

    const barCount = 3;
    final barW = size.width * 0.21;
    final gap = (size.width - barCount * barW) / (barCount - 1);
    const phases = [0.0, 2.1, 4.2];
    const staticHeights = [0.42, 0.78, 0.56];

    for (var i = 0; i < barCount; i++) {
      final double norm;
      if (!playing) {
        norm = 0.22;
      } else if (reduceMotion) {
        norm = staticHeights[i];
      } else {
        final wave = math.sin(t * 2 * math.pi + phases[i]);
        norm = 0.28 + (wave * 0.5 + 0.5) * 0.68;
      }
      final h = (size.height * norm).clamp(barW, size.height);
      final x = i * (barW + gap);
      final y = size.height - h;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barW, h),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.playing != playing ||
      oldDelegate.color != color ||
      oldDelegate.reduceMotion != reduceMotion;
}
