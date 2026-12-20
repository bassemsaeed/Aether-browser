class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.description = '',
    this.artworkPath,
    required this.createdAtMs,
    this.trackCount = 0,
    this.previewArtworkPaths = const [],
  });

  final String id;
  final String name;
  final String description;
  final String? artworkPath;
  final int createdAtMs;
  final int trackCount;
  final List<String> previewArtworkPaths;

  Playlist copyWith({
    String? id,
    String? name,
    String? description,
    String? artworkPath,
    int? createdAtMs,
    int? trackCount,
    List<String>? previewArtworkPaths,
  }) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      artworkPath: artworkPath ?? this.artworkPath,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      trackCount: trackCount ?? this.trackCount,
      previewArtworkPaths: previewArtworkPaths ?? this.previewArtworkPaths,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'artwork_path': artworkPath,
        'created_at_ms': createdAtMs,
      };

  factory Playlist.fromMap(Map<String, Object?> map, {int trackCount = 0}) {
    return Playlist(
      id: map['id'] as String,
      name: map['name'] as String? ?? 'Untitled Playlist',
      description: map['description'] as String? ?? '',
      artworkPath: map['artwork_path'] as String?,
      createdAtMs: (map['created_at_ms'] as num?)?.toInt() ?? 0,
      trackCount: trackCount,
    );
  }
}
