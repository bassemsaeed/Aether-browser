enum DownloadPhase {
  queued,
  preparing,
  downloading,
  retrying,
  converting,
  embeddingArt,
  tagging,
  finalizing,
  paused,
  completed,
  failed,
  canceled,
}

extension DownloadPhaseX on DownloadPhase {
  bool get isActive =>
      this == DownloadPhase.preparing ||
      this == DownloadPhase.downloading ||
      this == DownloadPhase.retrying ||
      this == DownloadPhase.converting ||
      this == DownloadPhase.embeddingArt ||
      this == DownloadPhase.tagging ||
      this == DownloadPhase.finalizing;

  bool get isFinished =>
      this == DownloadPhase.completed ||
      this == DownloadPhase.failed ||
      this == DownloadPhase.canceled;

  String get label {
    switch (this) {
      case DownloadPhase.queued:
        return 'Queued';
      case DownloadPhase.preparing:
        return 'Preparing';
      case DownloadPhase.downloading:
        return 'Downloading';
      case DownloadPhase.retrying:
        return 'Retrying';
      case DownloadPhase.converting:
        return 'Extracting audio';
      case DownloadPhase.embeddingArt:
        return 'Embedding cover';
      case DownloadPhase.tagging:
        return 'Writing metadata';
      case DownloadPhase.finalizing:
        return 'Saving to library';
      case DownloadPhase.paused:
        return 'Paused';
      case DownloadPhase.completed:
        return 'Saved';
      case DownloadPhase.failed:
        return 'Failed';
      case DownloadPhase.canceled:
        return 'Canceled';
    }
  }

  static DownloadPhase fromNative(String raw) {
    switch (raw) {
      case 'queued':
        return DownloadPhase.queued;
      case 'preparing':
        return DownloadPhase.preparing;
      case 'downloading':
        return DownloadPhase.downloading;
      case 'retrying':
        return DownloadPhase.retrying;
      case 'converting':
        return DownloadPhase.converting;
      case 'embedding_art':
        return DownloadPhase.embeddingArt;
      case 'tagging':
        return DownloadPhase.tagging;
      case 'finalizing':
        return DownloadPhase.finalizing;
      case 'paused':
        return DownloadPhase.paused;
      case 'completed':
        return DownloadPhase.completed;
      case 'failed':
        return DownloadPhase.failed;
      case 'canceled':
        return DownloadPhase.canceled;
      default:
        return DownloadPhase.downloading;
    }
  }
}

class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    this.artist = 'Unknown Artist',
    this.album = '',
    this.thumbnailUrl,
    this.sourceId,
    this.durationSeconds = 0,
    required this.format,
    this.bitrateKbps = 0,
    this.embedThumbnail = true,
    this.embedMetadata = true,
    this.phase = DownloadPhase.queued,
    this.progress = 0.0,
    this.etaSeconds = -1,
    this.speed = '',
    this.lastLog = '',
    this.errorCode,
    this.errorMessage,
    this.outputFilePath,
    this.outputFileSize = 0,
    required this.createdAtMs,
  });

  final String id;
  final String url;
  final String title;
  final String artist;
  final String album;
  final String? thumbnailUrl;
  final String? sourceId;
  final int durationSeconds;
  final String format;
  final int bitrateKbps;
  final bool embedThumbnail;
  final bool embedMetadata;
  final DownloadPhase phase;
  final double progress;
  final int etaSeconds;
  final String speed;
  final String lastLog;
  final String? errorCode;
  final String? errorMessage;
  final String? outputFilePath;
  final int outputFileSize;
  final int createdAtMs;

  DownloadTask copyWith({
    DownloadPhase? phase,
    double? progress,
    int? etaSeconds,
    String? speed,
    String? lastLog,
    String? errorCode,
    bool clearError = false,
    String? errorMessage,
    String? outputFilePath,
    int? outputFileSize,
    String? title,
    String? artist,
    String? album,
  }) {
    return DownloadTask(
      id: id,
      url: url,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      thumbnailUrl: thumbnailUrl,
      sourceId: sourceId,
      durationSeconds: durationSeconds,
      format: format,
      bitrateKbps: bitrateKbps,
      embedThumbnail: embedThumbnail,
      embedMetadata: embedMetadata,
      phase: phase ?? this.phase,
      progress: progress ?? this.progress,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      speed: speed ?? this.speed,
      lastLog: lastLog ?? this.lastLog,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      outputFilePath: outputFilePath ?? this.outputFilePath,
      outputFileSize: outputFileSize ?? this.outputFileSize,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'url': url,
        'title': title,
        'artist': artist,
        'album': album,
        'thumbnail_url': thumbnailUrl,
        'source_id': sourceId,
        'duration_seconds': durationSeconds,
        'format': format,
        'bitrate_kbps': bitrateKbps,
        'embed_thumbnail': embedThumbnail ? 1 : 0,
        'embed_metadata': embedMetadata ? 1 : 0,
        'phase': phase.name,
        'progress': progress,
        'error_code': errorCode,
        'error_message': errorMessage,
        'output_file_path': outputFilePath,
        'output_file_size': outputFileSize,
        'created_at_ms': createdAtMs,
      };

  factory DownloadTask.fromMap(Map<String, Object?> map) {
    final phaseName = map['phase'] as String? ?? 'queued';
    final parsedPhase = DownloadPhase.values.firstWhere(
      (p) => p.name == phaseName,
      orElse: () => DownloadPhase.failed,
    );
    return DownloadTask(
      id: map['id'] as String,
      url: map['url'] as String,
      title: map['title'] as String? ?? 'Audio track',
      artist: map['artist'] as String? ?? 'Unknown Artist',
      album: map['album'] as String? ?? '',
      thumbnailUrl: map['thumbnail_url'] as String?,
      sourceId: map['source_id'] as String?,
      durationSeconds: (map['duration_seconds'] as num?)?.toInt() ?? 0,
      format: map['format'] as String? ?? 'm4a',
      bitrateKbps: (map['bitrate_kbps'] as num?)?.toInt() ?? 0,
      embedThumbnail: ((map['embed_thumbnail'] as num?)?.toInt() ?? 1) == 1,
      embedMetadata: ((map['embed_metadata'] as num?)?.toInt() ?? 1) == 1,
      phase: parsedPhase,
      progress: (map['progress'] as num?)?.toDouble() ?? 0.0,
      errorCode: map['error_code'] as String?,
      errorMessage: map['error_message'] as String?,
      outputFilePath: map['output_file_path'] as String?,
      outputFileSize: (map['output_file_size'] as num?)?.toInt() ?? 0,
      createdAtMs: (map['created_at_ms'] as num?)?.toInt() ?? 0,
    );
  }
}
