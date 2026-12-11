import 'dart:ui';
import 'package:material_ui/material_ui.dart';

/// Refined, 60/120fps Apple/Zen layered glass surface.
/// Uses zero-readback pre-blended specular gradients and hairline borders by default
/// so animations over live GeckoView and scrolling grids stay silky smooth while
/// maintaining unmistakable visibility on pure white, pure black, and colorful pages.
///
/// Performance note: leave [enableBlur] `false` over live PlatformViews (GeckoView)
/// and scrolling lists; `BackdropFilter` forces GPU readback on every frame.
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
    this.clipChild = false,
    this.tintColor,
    this.borderColor,
    this.elevationShadow = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? height;
  final double? width;

  /// Only used when [enableBlur] is `true`.
  final double blurSigma;

  /// Avoid setting `true` over PlatformViews or inside scrollables.
  final bool enableBlur;

  /// Set `true` only when children can visually overflow [borderRadius].
  final bool clipChild;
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

    // Pre-blend specular top/bottom sheen onto baseFill into a single gradient pass
    // (avoids painting both BoxDecoration.color and BoxDecoration.gradient).
    final topColor = Color.alphaBlend(topSheen, baseFill);
    final bottomColor = Color.alphaBlend(bottomSheen, baseFill);

    final edgeColor = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: isOled ? 0.18 : 0.17)
            : const Color(0xFF0F172A).withValues(alpha: 0.14));

    final Widget body = Container(
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, baseFill, bottomColor],
          stops: const [0.0, 0.36, 1.0],
        ),
        border: Border.all(color: edgeColor, width: 1.05),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );

    Widget content;
    if (enableBlur) {
      content = ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: blurSigma,
            sigmaY: blurSigma,
          ),
          child: body,
        ),
      );
    } else if (clipChild) {
      content = ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.hardEdge,
        child: body,
      );
    } else {
      content = body;
    }

    if (!elevationShadow) {
      return content;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.14),
            blurRadius: isDark ? 18 : 16,
            spreadRadius: -1,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: content,
    );
  }
}
