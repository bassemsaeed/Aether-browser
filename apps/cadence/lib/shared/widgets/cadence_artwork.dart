import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_theme.dart';

class CadenceArtwork extends StatelessWidget {
  const CadenceArtwork({
    super.key,
    this.localPath,
    this.remoteUrl,
    this.size = 52,
    this.borderRadius,
    this.heroTag,
    this.iconSize,
    this.aspectRatio,
  });

  final String? localPath;
  final String? remoteUrl;
  final double? size;
  final double? borderRadius;
  final Object? heroTag;
  final double? iconSize;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = BorderRadius.circular(borderRadius ?? t.artworkRadius);

    Widget content;
    final hasLocal = localPath != null && localPath!.isNotEmpty && File(localPath!).existsSync();
    if (hasLocal) {
      content = Image.file(
        File(localPath!),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: size != null ? (size! * 3).round().clamp(120, 1200) : null,
        errorBuilder: (_, _, _) => _Placeholder(t: t, iconSize: iconSize),
      );
    } else if (remoteUrl != null && remoteUrl!.startsWith('http')) {
      content = CachedNetworkImage(
        imageUrl: remoteUrl!,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 220),
        placeholder: (_, _) => _Placeholder(t: t, iconSize: iconSize, shimmer: true),
        errorWidget: (_, _, _) => _Placeholder(t: t, iconSize: iconSize),
      );
    } else {
      content = _Placeholder(t: t, iconSize: iconSize);
    }

    Widget clipped = ClipRRect(
      borderRadius: radius,
      child: aspectRatio != null
          ? AspectRatio(aspectRatio: aspectRatio!, child: content)
          : SizedBox(width: size, height: size, child: content),
    );

    if (heroTag != null) {
      clipped = Hero(tag: heroTag!, child: clipped);
    }
    return clipped;
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.t, this.iconSize, this.shimmer = false});

  final CadenceTokens t;
  final double? iconSize;
  final bool shimmer;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            t.surfaceElevated,
            Color.lerp(t.surface, t.accent, 0.08)!,
          ],
        ),
      ),
      child: Center(
        child: Icon(
          LucideIcons.disc3,
          size: iconSize ?? 22,
          color: t.inkMuted.withValues(alpha: shimmer ? 0.25 : 0.42),
        ),
      ),
    );
  }
}

/// 2x2 mosaic cover for playlists with multiple tracks.
class PlaylistMosaicArtwork extends StatelessWidget {
  const PlaylistMosaicArtwork({
    super.key,
    required this.paths,
    this.size = 56,
    this.borderRadius,
  });

  final List<String> paths;
  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = borderRadius ?? t.artworkRadius;
    if (paths.isEmpty) {
      return CadenceArtwork(size: size, borderRadius: radius);
    }
    if (paths.length < 4) {
      final first = paths.first;
      return CadenceArtwork(
        localPath: first.startsWith('http') ? null : first,
        remoteUrl: first.startsWith('http') ? first : null,
        size: size,
        borderRadius: radius,
      );
    }
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: [
            Row(
              children: [
                _cell(paths[0], half),
                _cell(paths[1], half),
              ],
            ),
            Row(
              children: [
                _cell(paths[2], half),
                _cell(paths[3], half),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cell(String src, double dim) {
    return CadenceArtwork(
      localPath: src.startsWith('http') ? null : src,
      remoteUrl: src.startsWith('http') ? src : null,
      size: dim,
      borderRadius: 0,
      iconSize: dim * 0.4,
    );
  }
}
