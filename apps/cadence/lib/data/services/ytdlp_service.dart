import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';
import '../../domain/models/media_info.dart';

class YtDlpEvent {
  const YtDlpEvent({
    required this.taskId,
    required this.phase,
    required this.progress,
    required this.etaSeconds,
    this.speed = '',
    this.line = '',
    this.filePath,
    this.fileSize = 0,
    this.codec,
    this.artworkPath,
    this.title,
    this.artist,
    this.album,
    this.errorCode,
    this.errorMessage,
  });

  final String taskId;
  final String phase;
  final double progress;
  final int etaSeconds;
  final String speed;
  final String line;
  final String? filePath;
  final int fileSize;
  final String? codec;
  final String? artworkPath;
  final String? title;
  final String? artist;
  final String? album;
  final String? errorCode;
  final String? errorMessage;

  factory YtDlpEvent.fromMap(Map<dynamic, dynamic> map) {
    return YtDlpEvent(
      taskId: map['taskId'] as String? ?? '',
      phase: map['phase'] as String? ?? 'downloading',
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      etaSeconds: (map['etaSeconds'] as num?)?.toInt() ?? -1,
      speed: map['speed'] as String? ?? '',
      line: map['line'] as String? ?? '',
      filePath: map['filePath'] as String?,
      fileSize: (map['fileSize'] as num?)?.toInt() ?? 0,
      codec: map['codec'] as String?,
      artworkPath: map['artworkPath'] as String?,
      title: map['title'] as String?,
      artist: map['artist'] as String?,
      album: map['album'] as String?,
      errorCode: map['errorCode'] as String?,
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

class YtDlpException implements Exception {
  const YtDlpException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Thin Dart bridge over native Kotlin NewPipeExtractor v0.27.2 + OkHttp 4.12
/// chunked downloader and DeviceMusicScanner (MediaStore + ACTION_OPEN_DOCUMENT).
class YtDlpService {
  YtDlpService();

  static const MethodChannel _channel = MethodChannel(AppConstants.ytdlpMethodChannel);
  static const EventChannel _eventChannel = EventChannel(AppConstants.ytdlpEventChannel);

  Stream<YtDlpEvent>? _cachedStream;
  final StreamController<YtDlpEvent> _fallbackEvents = StreamController<YtDlpEvent>.broadcast();

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Stream<YtDlpEvent> get events {
    if (_isAndroid) {
      return _cachedStream ??= _eventChannel
          .receiveBroadcastStream()
          .where((e) => e is Map)
          .map((e) => YtDlpEvent.fromMap(e as Map));
    }
    return _fallbackEvents.stream;
  }

  Future<Map<String, dynamic>> initialize() async {
    if (!_isAndroid) return {'ready': false, 'ytDlpVersion': 'Android only'};
    try {
      return await _channel.invokeMapMethod<String, dynamic>('initialize') ?? {'ready': true};
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Initialization failed');
    }
  }

  Future<Map<String, dynamic>> getVersion() async => initialize();

  Future<Map<String, dynamic>> updateYtDlp({String channel = 'STABLE'}) async {
    return {'status': 'NATIVE_BUILTIN', 'version': 'NewPipe 0.27.2'};
  }

  Future<MediaInfo> fetchInfo(
    String url, {
    String? cookiesPath,
    String? proxy,
  }) async {
    if (!_isAndroid) {
      throw const YtDlpException('UNSUPPORTED', 'Supported on Android.');
    }
    try {
      final raw = await _channel.invokeMethod<String>('fetchInfo', {'url': url}) ?? '';
      if (raw.isEmpty) {
        throw const YtDlpException('EMPTY', 'No metadata returned.');
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _mediaInfoFromNative(map, url);
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Could not load track info.');
    }
  }

  Future<List<MediaEntry>> search(
    String query, {
    int limit = 18,
    String? cookiesPath,
    String? proxy,
  }) async {
    if (!_isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('search', {
            'query': query,
            'limit': limit,
          }) ??
          '';
      if (raw.isEmpty) return const [];
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final list = map['entries'] as List<dynamic>? ?? const [];
      return list.whereType<Map<String, dynamic>>().map(_entryFromNative).toList(growable: false);
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Search failed.');
    }
  }

  Future<void> startDownload({
    required String taskId,
    required String url,
    required String title,
    required String artist,
    required String album,
    required String format,
    required int bitrateKbps,
    required bool embedThumbnail,
    required bool embedMetadata,
    required String outputDir,
    required String artworkDir,
    required String filenameTemplate,
    required int retries,
    String? cookiesPath,
    String? proxy,
  }) async {
    if (!_isAndroid) {
      throw const YtDlpException('UNSUPPORTED', 'Downloads run natively on Android.');
    }
    try {
      await _channel.invokeMethod('startDownload', {
        'taskId': taskId,
        'url': url,
        'title': title,
        'artist': artist,
        'album': album,
        'format': format,
        'bitrateKbps': bitrateKbps,
        'embedThumbnail': embedThumbnail,
        'outputDir': outputDir,
        'artworkDir': artworkDir,
        'retries': retries,
      });
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Could not start download.');
    }
  }

  Future<void> cancelDownload(String taskId, {bool keepPartial = false}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('cancelDownload', {
        'taskId': taskId,
        'keepPartial': keepPartial,
      });
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> scanDeviceMusic() async {
    if (!_isAndroid) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('scanDeviceMusic') ?? const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList(growable: false);
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Could not scan device music.');
    }
  }

  Future<List<Map<String, dynamic>>> pickAndImportAudio() async {
    if (!_isAndroid) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('pickAndImportAudio') ?? const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList(growable: false);
    } on PlatformException catch (e) {
      throw YtDlpException(e.code, e.message ?? 'Could not import audio files.');
    }
  }

  Future<void> scanMediaFile(String path) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('scanMediaFile', {'path': path});
    } catch (_) {}
  }

  Future<int> getCacheSize() async {
    if (!_isAndroid) return 0;
    try {
      return await _channel.invokeMethod<int>('getCacheSize') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clearStagingCache() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('clearStagingCache');
    } catch (_) {}
  }

  MediaInfo _mediaInfoFromNative(Map<String, dynamic> map, String fallbackUrl) {
    final rawEntries = map['entries'] as List<dynamic>? ?? const [];
    final entries = rawEntries
        .whereType<Map<String, dynamic>>()
        .map(_entryFromNative)
        .toList(growable: false);
    return MediaInfo(
      id: (map['id'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'Untitled',
      url: (map['url'] as String?) ?? fallbackUrl,
      artist: (map['artist'] as String?) ?? 'Unknown Artist',
      album: (map['album'] as String?) ?? '',
      thumbnailUrl: (map['thumbnailUrl'] as String?)?.isNotEmpty == true
          ? map['thumbnailUrl'] as String
          : null,
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      viewCount: (map['viewCount'] as num?)?.toInt(),
      uploadYear: (map['uploadYear'] as num?)?.toInt(),
      isPlaylist: map['isPlaylist'] == true,
      entries: entries,
      estimatedBestKbps: (map['estimatedBestKbps'] as num?)?.toInt() ?? 0,
    );
  }

  MediaEntry _entryFromNative(Map<String, dynamic> m) {
    return MediaEntry(
      id: (m['id'] as String?) ?? '',
      title: (m['title'] as String?) ?? 'Untitled',
      url: (m['url'] as String?) ?? '',
      artist: (m['artist'] as String?) ?? 'Unknown Artist',
      album: (m['album'] as String?) ?? '',
      thumbnailUrl: (m['thumbnailUrl'] as String?)?.isNotEmpty == true
          ? m['thumbnailUrl'] as String
          : null,
      durationSeconds: (m['durationSeconds'] as num?)?.toInt() ?? 0,
      viewCount: (m['viewCount'] as num?)?.toInt(),
    );
  }

  void dispose() {
    _fallbackEvents.close();
  }
}
