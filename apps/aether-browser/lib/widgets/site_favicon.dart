import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Crisp, memory-bounded real website favicon loader with smooth fallback monogram.
/// - Quantizes decoded cache size to a single constant (96 px) so every widget
///   for a given URL shares 1 ImageCache slot across the entire app.
/// - Persists decoded favicon bytes in a lightweight disk LRU cache under the
///   OS temp/app-cache directory so favicons survive cold starts.
/// - Skips unsupported `.svg` favicon URLs (falling back to Google s2 PNG),
///   enables `gaplessPlayback: true`, builds fallback widgets lazily, and uses
///   `Clip.hardEdge`.
class SiteFavicon extends StatelessWidget {
  const SiteFavicon({
    super.key,
    required this.url,
    required this.fallbackText,
    required this.accentColor,
    this.faviconUrl = '',
    this.size = 32,
    this.borderRadius = 10,
    this.opacity = 1.0,
    this.isPrivate = false,
  });

  /// Single quantized cache dimension shared across all icon sizes (16..38 dp).
  static const int _cachePx = 96;

  final String url;
  final String faviconUrl;
  final String fallbackText;
  final Color accentColor;
  final double size;
  final double borderRadius;
  final double opacity;
  final bool isPrivate;

  static bool _isSvgUrl(String candidate) {
    final uri = Uri.tryParse(candidate);
    final path = (uri?.path ?? candidate).toLowerCase();
    return path.endsWith('.svg') || path.endsWith('.svgz');
  }

  static bool _isLocalOrPrivateHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' ||
        h == '::1' ||
        h.endsWith('.local') ||
        h.endsWith('.internal') ||
        h.startsWith('127.') ||
        h.startsWith('10.') ||
        h.startsWith('192.168.') ||
        h.startsWith('169.254.')) {
      return true;
    }
    if (h.startsWith('172.')) {
      final parts = h.split('.');
      final second = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (second != null && second >= 16 && second <= 31) return true;
    }
    return false;
  }

  String? _resolveIconUrl() {
    if ((faviconUrl.startsWith('http://') ||
            faviconUrl.startsWith('https://')) &&
        !_isSvgUrl(faviconUrl)) {
      return faviconUrl;
    }
    if (isPrivate) return null;
    final uri = Uri.tryParse(url);
    final host = uri?.host ?? '';
    if (host.isEmpty || _isLocalOrPrivateHost(host)) return null;
    final cleanHost = host.startsWith('m.') ? host.substring(2) : host;
    return 'https://www.google.com/s2/favicons?domain=${Uri.encodeQueryComponent(cleanHost)}&sz=128';
  }

  Widget _buildFallback() {
    final effectiveAccent = opacity < 1.0
        ? accentColor.withValues(alpha: accentColor.a * opacity)
        : accentColor;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.16 * opacity),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Text(
        fallbackText,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * (fallbackText.length > 2 ? 0.28 : 0.4),
          fontWeight: FontWeight.w800,
          color: effectiveAccent,
        ),
      ),
    );
  }

  Widget _buildErrorGlyph() {
    final effectiveAccent = opacity < 1.0
        ? accentColor.withValues(alpha: accentColor.a * opacity)
        : accentColor;
    return Center(
      child: Text(
        fallbackText,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * (fallbackText.length > 2 ? 0.28 : 0.38),
          fontWeight: FontWeight.w800,
          color: effectiveAccent,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = _resolveIconUrl();
    if (resolved == null) return _buildFallback();

    final ImageProvider baseProvider = kIsWeb
        ? NetworkImage(resolved)
        : _DiskCachedFaviconProvider(resolved, persistToDisk: !isPrivate);
    final ImageProvider provider = ResizeImage(
      baseProvider,
      width: _cachePx,
      height: _cachePx,
    );

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.13 * opacity),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: ClipRRect(
        clipBehavior: Clip.hardEdge,
        borderRadius: BorderRadius.circular((borderRadius - 3).clamp(4, 16)),
        child: Image(
          image: provider,
          width: size * 0.72,
          height: size * 0.72,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          color: opacity < 1.0 ? Colors.white.withValues(alpha: opacity) : null,
          colorBlendMode: opacity < 1.0 ? BlendMode.modulate : null,
          errorBuilder: (_, _, _) => _buildErrorGlyph(),
        ),
      ),
    );
  }
}

/// Lightweight persistent disk LRU cache for website favicons.
/// Stores fetched image bytes under `${Directory.systemTemp.path}/aether_favicons`
/// (which maps to the app's cache dir on Android) and deduplicates in-flight fetches.
class _FaviconDiskCache {
  static const int _maxEntries = 200;
  static const int _pruneInterval = 25;
  static const int _maxFaviconBytes = 512 * 1024; // 512 KB OOM guard

  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static HttpClient? _httpClient;
  static Directory? _cacheDir;
  static int _writesSincePrune = 0;

  static Directory _getCacheDir() {
    return _cacheDir ??= Directory('${Directory.systemTemp.path}/aether_favicons');
  }

  static String _keyForUrl(String url) {
    // 64-bit FNV-1a hash (split into two 32-bit halves for JS/VM portability)
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (var i = 0; i < url.length; i++) {
      final c = url.codeUnitAt(i);
      h1 ^= c;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 ^= (c + i);
      h2 = (h2 * 0x811c9dc5) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  static bool _looksLikeSvg(Uint8List bytes) {
    if (bytes.length < 4) return false;
    var start = 0;
    while (start < bytes.length &&
        start < 32 &&
        (bytes[start] == 0x20 ||
            bytes[start] == 0x09 ||
            bytes[start] == 0x0A ||
            bytes[start] == 0x0D)) {
      start++;
    }
    if (start + 4 > bytes.length) return false;
    // Check '<svg' or '<?xm'
    if (bytes[start] == 0x3C) {
      final b1 = bytes[start + 1];
      if (b1 == 0x3F || b1 == 0x73 || b1 == 0x53) {
        return true;
      }
    }
    return false;
  }

  static Future<Uint8List?> getOrFetch(
    String url, {
    bool persistToDisk = true,
  }) {
    final key = persistToDisk ? url : 'priv:$url';
    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _loadOrFetch(url, persistToDisk: persistToDisk).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  static Future<Uint8List?> _loadOrFetch(
    String url, {
    required bool persistToDisk,
  }) async {
    final dir = _getCacheDir();
    final file = File('${dir.path}/${_keyForUrl(url)}.img');

    // 1. Check persistent disk cache first (non-private tabs only)
    if (persistToDisk) {
      try {
        if (await file.exists()) {
          final stat = await file.stat();
          if (stat.size > 0 && stat.size <= _maxFaviconBytes) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty && !_looksLikeSvg(bytes)) {
              unawaited(
                file.setLastModified(DateTime.now()).catchError((_) => file),
              );
              return bytes;
            }
          }
        }
      } catch (_) {
        // Fall through to network fetch on any filesystem read issue
      }
    }

    // 2. Fetch over HTTPS/HTTP with strict 512 KB cap & redirect limit
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        return null;
      }
      final client = _httpClient ??= (HttpClient()
        ..connectionTimeout = const Duration(seconds: 6)
        ..idleTimeout = const Duration(seconds: 15));
      final req = await client.getUrl(uri);
      req.followRedirects = true;
      req.maxRedirects = 3;
      req.headers.set(HttpHeaders.acceptHeader, 'image/*,*/*;q=0.8');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        return null;
      }
      if (res.contentLength > _maxFaviconBytes) {
        await res.drain<void>();
        return null;
      }
      final contentType = res.headers.contentType?.mimeType.toLowerCase() ?? '';
      if (contentType.contains('svg') || contentType.startsWith('text/html')) {
        await res.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in res.timeout(const Duration(seconds: 8))) {
        total += chunk.length;
        if (total > _maxFaviconBytes) {
          return null;
        }
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty || _looksLikeSvg(bytes)) {
        return null;
      }

      // 3. Persist asynchronously to disk cache (non-private tabs only)
      if (persistToDisk) {
        unawaited(_writeAndMaybePrune(dir, file, bytes));
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeAndMaybePrune(
    Directory dir,
    File file,
    Uint8List bytes,
  ) async {
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await file.writeAsBytes(bytes, flush: false);
      _writesSincePrune++;
      if (_writesSincePrune >= _pruneInterval) {
        _writesSincePrune = 0;
        await _pruneLru(dir);
      }
    } catch (_) {
      // Ignore best-effort cache persistence errors
    }
  }

  static Future<void> _pruneLru(Directory dir) async {
    try {
      final entries = <(File, DateTime)>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final stat = await entity.stat();
          entries.add((entity, stat.modified));
        }
      }
      if (entries.length <= _maxEntries) return;
      entries.sort((a, b) => a.$2.compareTo(b.$2));
      final removeCount = entries.length - _maxEntries;
      for (var i = 0; i < removeCount; i++) {
        try {
          await entries[i].$1.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}

@immutable
class _DiskCachedFaviconProvider
    extends ImageProvider<_DiskCachedFaviconProvider> {
  const _DiskCachedFaviconProvider(this.url, {this.persistToDisk = true});

  final String url;
  final bool persistToDisk;

  @override
  Future<_DiskCachedFaviconProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<_DiskCachedFaviconProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _DiskCachedFaviconProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<String>('URL', key.url),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    _DiskCachedFaviconProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await _FaviconDiskCache.getOrFetch(
      key.url,
      persistToDisk: key.persistToDisk,
    );
    if (bytes == null || bytes.isEmpty) {
      // Evict failed entry so future attempts can retry once online.
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      throw StateError('Unable to load favicon: ${key.url}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _DiskCachedFaviconProvider &&
        other.url == url &&
        other.persistToDisk == persistToDisk;
  }

  @override
  int get hashCode => Object.hash(url, persistToDisk);
}
