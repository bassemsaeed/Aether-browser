import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';

/// Fast, zero-dependency, bounded-LRU accent extractor from local/cached artwork.
/// Keeps saturated, tasteful hues suitable for dark/light editorial UI.
class ArtworkPaletteService {
  ArtworkPaletteService({this.maxCacheEntries = 48});

  final int maxCacheEntries;
  final LinkedHashMap<String, Color> _cache = LinkedHashMap();

  Future<Color?> extractAccent({String? localPath}) async {
    if (localPath == null || localPath.isEmpty) return null;
    final cached = _cache.remove(localPath);
    if (cached != null) {
      _cache[localPath] = cached; // refresh LRU
      return cached;
    }

    try {
      final file = File(localPath);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      final color = await _dominantColorFromBytes(bytes);
      if (color != null) {
        _cache[localPath] = color;
        while (_cache.length > maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
      }
      return color;
    } catch (_) {
      return null;
    }
  }

  Future<Color?> _dominantColorFromBytes(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 28,
        targetHeight: 28,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;

      final buckets = <int, List<double>>{};
      final pixels = data.buffer.asUint8List();
      for (var i = 0; i < pixels.length - 3; i += 4) {
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        final a = pixels[i + 3];
        if (a < 180) continue;

        final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
        // Ignore near-black, near-white, and dead grays.
        if (hsl.lightness < 0.14 || hsl.lightness > 0.88) continue;
        if (hsl.saturation < 0.16) continue;

        final hueBin = (hsl.hue / 18).floor() % 20;
        final score = hsl.saturation * (1.0 - (hsl.lightness - 0.52).abs() * 1.3);
        final acc = buckets.putIfAbsent(hueBin, () => [0, 0, 0, 0]);
        acc[0] += score;
        acc[1] += r * score;
        acc[2] += g * score;
        acc[3] += b * score;
      }

      if (buckets.isEmpty) return null;
      var bestWeight = -1.0;
      List<double>? best;
      for (final val in buckets.values) {
        if (val[0] > bestWeight) {
          bestWeight = val[0];
          best = val;
        }
      }
      if (best == null || best[0] <= 0) return null;
      final rawColor = Color.fromARGB(
        255,
        (best[1] / best[0]).round().clamp(0, 255),
        (best[2] / best[0]).round().clamp(0, 255),
        (best[3] / best[0]).round().clamp(0, 255),
      );
      final tuned = HSLColor.fromColor(rawColor);
      return tuned
          .withSaturation(tuned.saturation.clamp(0.36, 0.72))
          .withLightness(tuned.lightness.clamp(0.46, 0.64))
          .toColor();
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  void clear() => _cache.clear();
}
