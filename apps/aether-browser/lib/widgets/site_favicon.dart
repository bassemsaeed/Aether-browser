import 'package:material_ui/material_ui.dart';

/// Crisp, memory-bounded real website favicon loader with smooth fallback monogram.
/// Uses decoded cacheWidth/cacheHeight to keep Flutter image RAM tiny.
class SiteFavicon extends StatelessWidget {
  const SiteFavicon({
    super.key,
    required this.url,
    required this.fallbackText,
    required this.accentColor,
    this.faviconUrl = '',
    this.size = 32,
    this.borderRadius = 10,
  });

  final String url;
  final String faviconUrl;
  final String fallbackText;
  final Color accentColor;
  final double size;
  final double borderRadius;

  String? _resolveIconUrl() {
    if (faviconUrl.startsWith('http://') || faviconUrl.startsWith('https://')) {
      return faviconUrl;
    }
    final uri = Uri.tryParse(url);
    final host = uri?.host ?? '';
    if (host.isEmpty) return null;
    final cleanHost = host.startsWith('m.') ? host.substring(2) : host;
    return 'https://www.google.com/s2/favicons?domain=$cleanHost&sz=128';
  }

  @override
  Widget build(BuildContext context) {
    final resolved = _resolveIconUrl();
    final cachePx = (size * 2.5).round().clamp(48, 128);

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Text(
        fallbackText,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * (fallbackText.length > 2 ? 0.28 : 0.4),
          fontWeight: FontWeight.w800,
          color: accentColor,
        ),
      ),
    );

    if (resolved == null) return fallback;

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular((borderRadius - 3).clamp(4, 16)),
        child: Image.network(
          resolved,
          width: size * 0.72,
          height: size * 0.72,
          cacheWidth: cachePx,
          cacheHeight: cachePx,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => Center(
            child: Text(
              fallbackText,
              maxLines: 1,
              style: TextStyle(
                fontSize: size * (fallbackText.length > 2 ? 0.28 : 0.38),
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
