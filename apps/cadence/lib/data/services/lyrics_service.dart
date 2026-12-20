import 'package:dio/dio.dart';
import '../../domain/models/lyrics_data.dart';
import '../../domain/models/track.dart';
import '../repositories/library_repository.dart';

/// Fetches synced or plain lyrics from the public LRCLIB catalog with local SQLite caching.
class LyricsService {
  LyricsService(this._repository)
      : _dio = Dio(
          BaseOptions(
            baseUrl: 'https://lrclib.net/api',
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
            headers: const {'User-Agent': 'CadenceMusic/1.0.0'},
          ),
        );

  final LibraryRepository _repository;
  final Dio _dio;

  Future<LyricsData?> fetchLyrics(Track track, {CancelToken? cancelToken}) async {
    // 1. Check local cache first
    final cached = await _repository.getCachedLyrics(track.id);
    if (cached != null) {
      final syncedRaw = cached['synced'];
      final plain = cached['plain'];
      final synced = (syncedRaw != null && syncedRaw.isNotEmpty)
          ? LyricsData.parseLrc(syncedRaw)
          : const <LyricLine>[];
      if (synced.isNotEmpty || (plain != null && plain.isNotEmpty)) {
        return LyricsData(plainLyrics: plain, syncedLines: synced, source: 'Cached');
      }
    }

    // 2. Clean artist/title for lookup
    final cleanedTitle = track.title
        .replaceAll(RegExp(r'\s*\(.*?\)\s*'), ' ')
        .replaceAll(RegExp(r'\s*\[.*?\]\s*'), ' ')
        .trim();
    final artist = track.artist == 'Unknown Artist' ? '' : track.artist.trim();

    try {
      final response = await _dio.get<dynamic>(
        '/search',
        queryParameters: {
          'track_name': cleanedTitle,
          if (artist.isNotEmpty) 'artist_name': artist,
        },
        cancelToken: cancelToken,
      );

      final list = response.data;
      if (list is! List || list.isEmpty) return null;

      // Prefer synced lyrics when available
      Map<String, dynamic>? best;
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          best ??= item;
          final synced = item['syncedLyrics'] as String?;
          if (synced != null && synced.trim().isNotEmpty) {
            best = item;
            break;
          }
        }
      }
      if (best == null) return null;

      final syncedRaw = (best['syncedLyrics'] as String?)?.trim();
      final plain = (best['plainLyrics'] as String?)?.trim();

      if ((syncedRaw == null || syncedRaw.isEmpty) && (plain == null || plain.isEmpty)) {
        return null;
      }

      await _repository.cacheLyrics(
        track.id,
        plain: plain,
        synced: syncedRaw,
      );

      return LyricsData(
        plainLyrics: plain,
        syncedLines: syncedRaw != null ? LyricsData.parseLrc(syncedRaw) : const [],
        source: 'LRCLIB',
      );
    } catch (_) {
      return null;
    }
  }
}
