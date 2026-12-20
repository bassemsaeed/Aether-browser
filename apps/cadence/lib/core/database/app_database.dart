import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../constants/app_constants.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();
  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final dbPath = p.join(dir.path, AppConstants.databaseName);

    return openDatabase(
      dbPath,
      version: AppConstants.databaseVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.rawQuery('PRAGMA journal_mode = WAL');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tracks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL DEFAULT 'Unknown Artist',
            album TEXT NOT NULL DEFAULT '',
            file_path TEXT NOT NULL UNIQUE,
            artwork_path TEXT,
            artwork_url TEXT,
            source_url TEXT,
            source_id TEXT,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            file_size_bytes INTEGER NOT NULL DEFAULT 0,
            codec TEXT NOT NULL DEFAULT '',
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            play_count INTEGER NOT NULL DEFAULT 0,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            added_at_ms INTEGER NOT NULL,
            last_played_at_ms INTEGER,
            year INTEGER
          )
        ''');
        await db.execute('CREATE INDEX idx_tracks_added ON tracks(added_at_ms DESC)');
        await db.execute('CREATE INDEX idx_tracks_artist ON tracks(artist)');
        await db.execute('CREATE INDEX idx_tracks_album ON tracks(album)');
        await db.execute('CREATE INDEX idx_tracks_fav ON tracks(is_favorite)');

        await db.execute('''
          CREATE TABLE playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            artwork_path TEXT,
            created_at_ms INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id TEXT NOT NULL,
            track_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            added_at_ms INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, track_id),
            FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE,
            FOREIGN KEY (track_id) REFERENCES tracks(id) ON DELETE CASCADE
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_playlist_tracks_order ON playlist_tracks(playlist_id, position ASC)',
        );

        await db.execute('''
          CREATE TABLE download_tasks (
            id TEXT PRIMARY KEY,
            url TEXT NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL DEFAULT 'Unknown Artist',
            album TEXT NOT NULL DEFAULT '',
            thumbnail_url TEXT,
            source_id TEXT,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            format TEXT NOT NULL,
            bitrate_kbps INTEGER NOT NULL DEFAULT 0,
            embed_thumbnail INTEGER NOT NULL DEFAULT 1,
            embed_metadata INTEGER NOT NULL DEFAULT 1,
            phase TEXT NOT NULL,
            progress REAL NOT NULL DEFAULT 0,
            error_code TEXT,
            error_message TEXT,
            output_file_path TEXT,
            output_file_size INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_downloads_created ON download_tasks(created_at_ms DESC)');

        await db.execute('''
          CREATE TABLE lyrics_cache (
            track_id TEXT PRIMARY KEY,
            plain_lyrics TEXT,
            synced_lrc TEXT,
            fetched_at_ms INTEGER NOT NULL,
            FOREIGN KEY (track_id) REFERENCES tracks(id) ON DELETE CASCADE
          )
        ''');
      },
    );
  }

  Future<void> close() async {
    final existing = _db;
    _db = null;
    if (existing != null && existing.isOpen) {
      await existing.close();
    }
  }
}
