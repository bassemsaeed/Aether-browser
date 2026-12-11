import 'dart:ui';
import 'package:material_ui/material_ui.dart';

/// Refined, zero-slop Apple/Zen Frosted Glass surface.
/// Adapts seamlessly across Zen Dark, Pure OLED Black, and Crisp Light themes
/// with subtle specular top highlights and hairline glass borders.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.height,
    this.width,
    this.blurSigma = 18,
    this.enableBlur = true,
    this.tintColor,
    this.borderColor,
    this.elevationShadow = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? height;
  final double? width;
  final double blurSigma;
  final bool enableBlur;
  final Color? tintColor;
  final Color? borderColor;
  final bool elevationShadow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isOled = isDark && theme.scaffoldBackgroundColor == Colors.black;

    final baseFill = tintColor ??
        (isDark
            ? (isOled
                ? const Color(0xFF0A0C10).withValues(alpha: 0.78)
                : const Color(0xFF151924).withValues(alpha: 0.76))
            : Colors.white.withValues(alpha: 0.78));

    final topSheen = isDark
        ? Colors.white.withValues(alpha: isOled ? 0.08 : 0.11)
        : Colors.white.withValues(alpha: 0.72);

    final bottomSheen = isDark
        ? Colors.white.withValues(alpha: 0.02)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.22);

    final edgeColor = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: isOled ? 0.12 : 0.14)
            : Colors.black.withValues(alpha: 0.08));

    final body = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        color: baseFill,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topSheen, Colors.transparent, bottomSheen],
          stops: const [0.0, 0.38, 1.0],
        ),
        border: Border.all(color: edgeColor, width: 0.9),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: elevationShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
                  blurRadius: isDark ? 24 : 20,
                  spreadRadius: -2,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: enableBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                ),
                child: body,
              )
            : body,
      ),
    );
  }
}
