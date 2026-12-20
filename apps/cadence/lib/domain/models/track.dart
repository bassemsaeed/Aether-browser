class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    required this.filePath,
    this.artworkPath,
    this.artworkUrl,
    this.sourceUrl,
    this.sourceId,
    this.durationMs = 0,
    this.fileSizeBytes = 0,
    this.codec = '',
    this.bitrateKbps = 0,
    this.playCount = 0,
    this.isFavorite = false,
    required this.addedAtMs,
    this.lastPlayedAtMs,
    this.year,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String filePath;
  final String? artworkPath;
  final String? artworkUrl;
  final String? sourceUrl;
  final String? sourceId;
  final int durationMs;
  final int fileSizeBytes;
  final String codec;
  final int bitrateKbps;
  final int playCount;
  final bool isFavorite;
  final int addedAtMs;
  final int? lastPlayedAtMs;
  final int? year;

  Duration get duration => Duration(milliseconds: durationMs);
  String get displayArtist => artist.trim().isEmpty ? 'Unknown Artist' : artist;
  String get displayAlbum => album.trim().isEmpty ? 'Singles' : album;

  String get qualityBadge {
    final c = codec.trim().toUpperCase();
    if (c.isEmpty) return '';
    if (bitrateKbps > 0) return '$c ${bitrateKbps}k';
    return c;
  }

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? filePath,
    String? artworkPath,
    bool clearArtworkPath = false,
    String? artworkUrl,
    String? sourceUrl,
    String? sourceId,
    int? durationMs,
    int? fileSizeBytes,
    String? codec,
    int? bitrateKbps,
    int? playCount,
    bool? isFavorite,
    int? addedAtMs,
    int? lastPlayedAtMs,
    int? year,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      filePath: filePath ?? this.filePath,
      artworkPath: clearArtworkPath ? null : (artworkPath ?? this.artworkPath),
      artworkUrl: artworkUrl ?? this.artworkUrl,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      sourceId: sourceId ?? this.sourceId,
      durationMs: durationMs ?? this.durationMs,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      codec: codec ?? this.codec,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      playCount: playCount ?? this.playCount,
      isFavorite: isFavorite ?? this.isFavorite,
      addedAtMs: addedAtMs ?? this.addedAtMs,
      lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
      year: year ?? this.year,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'file_path': filePath,
        'artwork_path': artworkPath,
        'artwork_url': artworkUrl,
        'source_url': sourceUrl,
        'source_id': sourceId,
        'duration_ms': durationMs,
        'file_size_bytes': fileSizeBytes,
        'codec': codec,
        'bitrate_kbps': bitrateKbps,
        'play_count': playCount,
        'is_favorite': isFavorite ? 1 : 0,
        'added_at_ms': addedAtMs,
        'last_played_at_ms': lastPlayedAtMs,
        'year': year,
      };

  factory Track.fromMap(Map<String, Object?> map) {
    return Track(
      id: map['id'] as String,
      title: map['title'] as String? ?? 'Untitled',
      artist: map['artist'] as String? ?? 'Unknown Artist',
      album: map['album'] as String? ?? '',
      filePath: map['file_path'] as String,
      artworkPath: map['artwork_path'] as String?,
      artworkUrl: map['artwork_url'] as String?,
      sourceUrl: map['source_url'] as String?,
      sourceId: map['source_id'] as String?,
      durationMs: (map['duration_ms'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (map['file_size_bytes'] as num?)?.toInt() ?? 0,
      codec: map['codec'] as String? ?? '',
      bitrateKbps: (map['bitrate_kbps'] as num?)?.toInt() ?? 0,
      playCount: (map['play_count'] as num?)?.toInt() ?? 0,
      isFavorite: ((map['is_favorite'] as num?)?.toInt() ?? 0) == 1,
      addedAtMs: (map['added_at_ms'] as num?)?.toInt() ?? 0,
      lastPlayedAtMs: (map['last_played_at_ms'] as num?)?.toInt(),
      year: (map['year'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          isFavorite == other.isFavorite &&
          playCount == other.playCount &&
          filePath == other.filePath &&
          artworkPath == other.artworkPath;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        artist,
        album,
        isFavorite,
        playCount,
        filePath,
        artworkPath,
      );
}
