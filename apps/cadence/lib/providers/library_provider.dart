import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import '../domain/models/playlist.dart';
import '../domain/models/track.dart';
import 'core_providers.dart';
import 'settings_provider.dart';

class LibraryState {
  const LibraryState({
    this.tracks = const [],
    this.playlists = const [],
    this.loading = false,
    this.error,
  });

  final List<Track> tracks;
  final List<Playlist> playlists;
  final bool loading;
  final String? error;

  List<Track> get favorites => tracks.where((t) => t.isFavorite).toList(growable: false);

  List<Track> get recentlyPlayed {
    final played = tracks.where((t) => t.lastPlayedAtMs != null).toList();
    played.sort((a, b) => (b.lastPlayedAtMs ?? 0).compareTo(a.lastPlayedAtMs ?? 0));
    return played.take(12).toList(growable: false);
  }

  List<Track> get recentlyAdded {
    final copy = [...tracks];
    copy.sort((a, b) => b.addedAtMs.compareTo(a.addedAtMs));
    return copy.take(12).toList(growable: false);
  }

  int get totalStorageBytes => tracks.fold<int>(0, (sum, t) => sum + t.fileSizeBytes);
  int get totalDurationMs => tracks.fold<int>(0, (sum, t) => sum + t.durationMs);

  Map<String, List<Track>> get albumsGrouped {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.displayAlbum, () => []).add(t);
    }
    final keys = map.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final k in keys) k: map[k]!};
  }

  Map<String, List<Track>> get artistsGrouped {
    final map = <String, List<Track>>{};
    for (final t in tracks) {
      map.putIfAbsent(t.displayArtist, () => []).add(t);
    }
    final keys = map.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final k in keys) k: map[k]!};
  }

  LibraryState copyWith({
    List<Track>? tracks,
    List<Playlist>? playlists,
    bool? loading,
    String? error,
    bool clearError = false,
  }) {
    return LibraryState(
      tracks: tracks ?? this.tracks,
      playlists: playlists ?? this.playlists,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class LibraryNotifier extends Notifier<LibraryState> {
  static const _uuid = Uuid();

  @override
  LibraryState build() {
    ref.listen(settingsProvider.select((s) => s.librarySort), (_, _) {
      reload();
    });
    Future.microtask(reload);
    return const LibraryState(loading: true);
  }

  Future<void> reload() async {
    try {
      final repo = ref.read(libraryRepositoryProvider);
      final sort = ref.read(settingsProvider).librarySort;
      final results = await Future.wait([
        repo.getAllTracks(sort: sort),
        repo.getAllPlaylists(),
      ]);
      state = LibraryState(
        tracks: results[0] as List<Track>,
        playlists: results[1] as List<Playlist>,
        loading: false,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: 'Could not load library: $e');
    }
  }

  Future<void> addOrUpdateTrack(Track track) async {
    await ref.read(libraryRepositoryProvider).upsertTrack(track);
    await reload();
  }

  Future<int> pickAndImportNative() async {
    final items = await ref.read(ytDlpServiceProvider).pickAndImportAudio();
    if (items.isEmpty) return 0;
    final repo = ref.read(libraryRepositoryProvider);
    var count = 0;
    for (final m in items) {
      final path = (m['filePath'] as String?) ?? '';
      if (path.isEmpty) continue;
      final track = Track(
        id: (m['id'] as String?) ?? _uuid.v4(),
        title: (m['title'] as String?) ?? 'Untitled',
        artist: (m['artist'] as String?) ?? 'Unknown Artist',
        album: (m['album'] as String?) ?? '',
        filePath: path,
        artworkPath: m['artworkPath'] as String?,
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
        fileSizeBytes: (m['fileSizeBytes'] as num?)?.toInt() ?? 0,
        codec: (m['codec'] as String?) ?? '',
        year: (m['year'] as num?)?.toInt(),
        addedAtMs: (m['addedAtMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      );
      await repo.upsertTrack(track);
      count++;
    }
    await reload();
    return count;
  }

  Future<int> scanDeviceMusic() async {
    if (Platform.isAndroid) {
      var audioStatus = await Permission.audio.request();
      if (!audioStatus.isGranted) {
        final storageStatus = await Permission.storage.request();
        if (!storageStatus.isGranted) {
          throw Exception('Audio storage permission is required to scan your device.');
        }
      }
    }
    final items = await ref.read(ytDlpServiceProvider).scanDeviceMusic();
    if (items.isEmpty) return 0;
    final repo = ref.read(libraryRepositoryProvider);
    final existingPaths = state.tracks.map((t) => t.filePath).toSet();
    var added = 0;
    for (final m in items) {
      final path = (m['filePath'] as String?) ?? '';
      if (path.isEmpty || existingPaths.contains(path)) continue;
      final track = Track(
        id: (m['id'] as String?) ?? _uuid.v4(),
        sourceId: m['sourceId'] as String?,
        title: (m['title'] as String?) ?? 'Untitled',
        artist: (m['artist'] as String?) ?? 'Unknown Artist',
        album: (m['album'] as String?) ?? '',
        filePath: path,
        artworkPath: m['artworkPath'] as String?,
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
        fileSizeBytes: (m['fileSizeBytes'] as num?)?.toInt() ?? 0,
        codec: (m['codec'] as String?) ?? '',
        addedAtMs: (m['addedAtMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      );
      await repo.upsertTrack(track);
      existingPaths.add(path);
      added++;
    }
    await reload();
    return added;
  }

  Future<void> importLocalFiles(List<String> filePaths) async {
    final repo = ref.read(libraryRepositoryProvider);
    for (final path in filePaths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final stat = await file.stat();
      final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
      final rawName = p.basenameWithoutExtension(path);

      String artist = 'Unknown Artist';
      String title = rawName;
      if (rawName.contains(' - ')) {
        final parts = rawName.split(' - ');
        artist = parts.first.trim();
        title = parts.sublist(1).join(' - ').trim();
      }

      final track = Track(
        id: _uuid.v4(),
        title: title.isEmpty ? rawName : title,
        artist: artist.isEmpty ? 'Unknown Artist' : artist,
        filePath: path,
        fileSizeBytes: stat.size,
        codec: ext.toUpperCase(),
        addedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await repo.upsertTrack(track);
    }
    await reload();
  }

  Future<void> toggleFavorite(String trackId) async {
    final idx = state.tracks.indexWhere((t) => t.id == trackId);
    if (idx < 0) return;
    final nextVal = !state.tracks[idx].isFavorite;
    // Optimistic update for snappy UI
    final updated = [...state.tracks];
    updated[idx] = updated[idx].copyWith(isFavorite: nextVal);
    state = state.copyWith(tracks: updated);
    await ref.read(libraryRepositoryProvider).setFavorite(trackId, nextVal);
  }

  Future<void> updateTrackMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
  }) async {
    await ref.read(libraryRepositoryProvider).updateTrackMetadata(
          id: id,
          title: title,
          artist: artist,
          album: album,
        );
    await reload();
  }

  Future<void> deleteTrack(String id, {bool deleteFile = true}) async {
    await ref.read(libraryRepositoryProvider).deleteTrack(id, deleteFile: deleteFile);
    await reload();
  }

  Future<void> recordPlay(String trackId) async {
    await ref.read(libraryRepositoryProvider).recordPlay(trackId);
    final idx = state.tracks.indexWhere((t) => t.id == trackId);
    if (idx >= 0) {
      final updated = [...state.tracks];
      updated[idx] = updated[idx].copyWith(
        playCount: updated[idx].playCount + 1,
        lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      state = state.copyWith(tracks: updated);
    }
  }

  Future<void> updateDurationIfMissing(String trackId, Duration duration) async {
    final idx = state.tracks.indexWhere((t) => t.id == trackId);
    if (idx < 0 || state.tracks[idx].durationMs > 0) return;
    await ref.read(libraryRepositoryProvider).updateTrackDuration(trackId, duration.inMilliseconds);
    final updated = [...state.tracks];
    updated[idx] = updated[idx].copyWith(durationMs: duration.inMilliseconds);
    state = state.copyWith(tracks: updated);
  }

  Future<Playlist> createPlaylist(String name, {String description = ''}) async {
    final playlist = Playlist(
      id: _uuid.v4(),
      name: name.trim(),
      description: description.trim(),
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(libraryRepositoryProvider).createPlaylist(playlist);
    await reload();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String name, {String? description}) async {
    await ref.read(libraryRepositoryProvider).renamePlaylist(id, name, description: description);
    await reload();
  }

  Future<void> deletePlaylist(String id) async {
    await ref.read(libraryRepositoryProvider).deletePlaylist(id);
    await reload();
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackId) async {
    await ref.read(libraryRepositoryProvider).addTrackToPlaylist(playlistId, trackId);
    await reload();
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await ref.read(libraryRepositoryProvider).removeTrackFromPlaylist(playlistId, trackId);
    await reload();
  }

  Future<void> reorderPlaylistTracks(String playlistId, List<String> orderedIds) async {
    await ref.read(libraryRepositoryProvider).reorderPlaylistTracks(playlistId, orderedIds);
    await reload();
  }

  Future<String> exportBackup() => ref.read(libraryRepositoryProvider).exportBackupJson();
  Future<int> importBackup(String json) async {
    final count = await ref.read(libraryRepositoryProvider).importBackupJson(json);
    await reload();
    return count;
  }
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(LibraryNotifier.new);

final playlistTracksProvider =
    FutureProvider.autoDispose.family<List<Track>, String>((ref, playlistId) async {
  // Watch libraryProvider so any add/remove/reorder triggers a clean refresh.
  ref.watch(libraryProvider);
  return ref.read(libraryRepositoryProvider).getPlaylistTracks(playlistId);
});
