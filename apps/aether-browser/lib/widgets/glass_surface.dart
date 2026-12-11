import 'dart:ui';
import 'package:material_ui/material_ui.dart';

/// Refined, 60/120fps Apple/Zen layered glass surface.
/// Uses zero-readback specular gradients and dual-contrast hairline borders by default
/// so animations over live GeckoView and scrolling grids stay silky smooth while
/// maintaining unmistakable visibility on pure white, pure black, and colorful pages.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding,
    this.height,
    this.width,
    this.blurSigma = 12,
    this.enableBlur = false,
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

    // High-contrast, smooth translucent fills that stay legible on both #FFF and #000 sites
    final baseFill = tintColor ??
        (isDark
            ? (isOled
                ? const Color(0xF20D1017)
                : const Color(0xF0171C28))
            : const Color(0xF5FFFFFF));

    final topSheen = isDark
        ? Colors.white.withValues(alpha: isOled ? 0.09 : 0.11)
        : Colors.white.withValues(alpha: 0.90);

    final bottomSheen = isDark
        ? Colors.black.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.35);

    final edgeColor = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: isOled ? 0.18 : 0.17)
            : const Color(0xFF0F172A).withValues(alpha: 0.14));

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
          stops: const [0.0, 0.36, 1.0],
        ),
        border: Border.all(color: edgeColor, width: 1.05),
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
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                  blurRadius: isDark ? 20 : 18,
                  spreadRadius: -1,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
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
