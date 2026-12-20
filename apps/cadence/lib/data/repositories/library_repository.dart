import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import '../../core/database/app_database.dart';
import '../../domain/models/download_task.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';

class LibraryRepository {
  LibraryRepository(this._dbProvider);

  final AppDatabase _dbProvider;

  Future<Database> get _db => _dbProvider.database;

  // --- Tracks ---

  Future<List<Track>> getAllTracks({String sort = 'added_desc'}) async {
    final db = await _db;
    final orderBy = switch (sort) {
      'title_asc' => 'LOWER(title) ASC',
      'artist_asc' => 'LOWER(artist) ASC, LOWER(title) ASC',
      'duration_desc' => 'duration_ms DESC',
      'plays_desc' => 'play_count DESC, added_at_ms DESC',
      'size_desc' => 'file_size_bytes DESC',
      _ => 'added_at_ms DESC',
    };
    final rows = await db.query('tracks', orderBy: orderBy);
    return rows.map(Track.fromMap).toList(growable: false);
  }

  Future<Track?> getTrackById(String id) async {
    final db = await _db;
    final rows = await db.query('tracks', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Track.fromMap(rows.first);
  }

  Future<Track?> getTrackBySourceId(String sourceId) async {
    if (sourceId.isEmpty) return null;
    final db = await _db;
    final rows = await db.query('tracks', where: 'source_id = ?', whereArgs: [sourceId], limit: 1);
    if (rows.isEmpty) return null;
    return Track.fromMap(rows.first);
  }

  Future<void> upsertTrack(Track track) async {
    final db = await _db;
    await db.insert('tracks', track.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateTrackMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
  }) async {
    final db = await _db;
    await db.update(
      'tracks',
      {'title': title.trim(), 'artist': artist.trim(), 'album': album.trim()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setFavorite(String id, bool isFavorite) async {
    final db = await _db;
    await db.update(
      'tracks',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> recordPlay(String id) async {
    final db = await _db;
    await db.rawUpdate(
      'UPDATE tracks SET play_count = play_count + 1, last_played_at_ms = ? WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, id],
    );
  }

  Future<void> updateTrackDuration(String id, int durationMs) async {
    if (durationMs <= 0) return;
    final db = await _db;
    await db.update(
      'tracks',
      {'duration_ms': durationMs},
      where: 'id = ? AND duration_ms <= 0',
      whereArgs: [id],
    );
  }

  Future<void> deleteTrack(String id, {bool deleteFile = false}) async {
    final db = await _db;
    final track = await getTrackById(id);
    await db.delete('tracks', where: 'id = ?', whereArgs: [id]);
    if (deleteFile && track != null) {
      await _safeDeleteFile(track.filePath);
      if (track.artworkPath != null) {
        await _safeDeleteFile(track.artworkPath!);
      }
    }
  }

  Future<void> _safeDeleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  // --- Playlists ---

  Future<List<Playlist>> getAllPlaylists() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT p.*, COUNT(pt.track_id) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
      GROUP BY p.id
      ORDER BY p.created_at_ms DESC
    ''');

    final playlists = <Playlist>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final artRows = await db.rawQuery(
        '''
        SELECT t.artwork_path, t.artwork_url
        FROM playlist_tracks pt
        INNER JOIN tracks t ON t.id = pt.track_id
        WHERE pt.playlist_id = ?
        ORDER BY pt.position ASC
        LIMIT 4
        ''',
        [id],
      );
      final previews = artRows
          .map((r) => (r['artwork_path'] as String?) ?? (r['artwork_url'] as String?))
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .toList(growable: false);

      playlists.add(
        Playlist.fromMap(
          row,
          trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
        ).copyWith(previewArtworkPaths: previews),
      );
    }
    return playlists;
  }

  Future<List<Track>> getPlaylistTracks(String playlistId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT t.*
      FROM playlist_tracks pt
      INNER JOIN tracks t ON t.id = pt.track_id
      WHERE pt.playlist_id = ?
      ORDER BY pt.position ASC
      ''',
      [playlistId],
    );
    return rows.map(Track.fromMap).toList(growable: false);
  }

  Future<void> createPlaylist(Playlist playlist) async {
    final db = await _db;
    await db.insert('playlists', playlist.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> renamePlaylist(String id, String name, {String? description}) async {
    final db = await _db;
    await db.update(
      'playlists',
      {
        'name': name.trim(),
        if (description != null) 'description': description.trim(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deletePlaylist(String id) async {
    final db = await _db;
    await db.delete('playlists', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final maxRow = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
        [playlistId],
      );
      final nextPos = ((maxRow.first['max_pos'] as num?)?.toInt() ?? -1) + 1;
      await txn.insert(
        'playlist_tracks',
        {
          'playlist_id': playlistId,
          'track_id': trackId,
          'position': nextPos,
          'added_at_ms': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    });
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    final db = await _db;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND track_id = ?',
      whereArgs: [playlistId, trackId],
    );
  }

  Future<void> reorderPlaylistTracks(String playlistId, List<String> orderedTrackIds) async {
    final db = await _db;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < orderedTrackIds.length; i++) {
        batch.update(
          'playlist_tracks',
          {'position': i},
          where: 'playlist_id = ? AND track_id = ?',
          whereArgs: [playlistId, orderedTrackIds[i]],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  // --- Downloads ---

  Future<List<DownloadTask>> getDownloadHistory({int limit = 150}) async {
    final db = await _db;
    final rows = await db.query(
      'download_tasks',
      orderBy: 'created_at_ms DESC',
      limit: limit,
    );
    return rows.map(DownloadTask.fromMap).toList(growable: false);
  }

  Future<void> upsertDownloadTask(DownloadTask task) async {
    final db = await _db;
    await db.insert('download_tasks', task.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteDownloadTask(String id) async {
    final db = await _db;
    await db.delete('download_tasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearFinishedDownloads() async {
    final db = await _db;
    await db.delete(
      'download_tasks',
      where: "phase IN ('completed', 'canceled', 'failed')",
    );
  }

  // --- Lyrics cache ---

  Future<Map<String, String?>?> getCachedLyrics(String trackId) async {
    final db = await _db;
    final rows = await db.query(
      'lyrics_cache',
      where: 'track_id = ?',
      whereArgs: [trackId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return {
      'plain': rows.first['plain_lyrics'] as String?,
      'synced': rows.first['synced_lrc'] as String?,
    };
  }

  Future<void> cacheLyrics(String trackId, {String? plain, String? synced}) async {
    final db = await _db;
    await db.insert(
      'lyrics_cache',
      {
        'track_id': trackId,
        'plain_lyrics': plain,
        'synced_lrc': synced,
        'fetched_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- Backup JSON export ---

  Future<String> exportBackupJson() async {
    final db = await _db;
    final tracks = await db.query('tracks');
    final playlists = await db.query('playlists');
    final playlistTracks = await db.query('playlist_tracks');
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'cadence',
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'tracks': tracks,
      'playlists': playlists,
      'playlist_tracks': playlistTracks,
    });
  }

  Future<int> importBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup file format.');
    }
    final db = await _db;
    var count = 0;
    await db.transaction((txn) async {
      final playlists = decoded['playlists'];
      if (playlists is List) {
        for (final row in playlists) {
          if (row is Map<String, dynamic>) {
            await txn.insert('playlists', row, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      }
      final tracks = decoded['tracks'];
      if (tracks is List) {
        for (final row in tracks) {
          if (row is Map<String, dynamic>) {
            final path = row['file_path'] as String?;
            if (path != null && File(path).existsSync()) {
              await txn.insert('tracks', row, conflictAlgorithm: ConflictAlgorithm.ignore);
              count++;
            }
          }
        }
      }
      final links = decoded['playlist_tracks'];
      if (links is List) {
        for (final row in links) {
          if (row is Map<String, dynamic>) {
            await txn.insert('playlist_tracks', row, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      }
    });
    return count;
  }
}
