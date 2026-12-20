import 'package:flutter_test/flutter_test.dart';
import 'package:cadence/core/utils/formatters.dart';
import 'package:cadence/core/utils/url_parser.dart';
import 'package:cadence/domain/models/audio_fx.dart';
import 'package:cadence/domain/models/download_task.dart';
import 'package:cadence/domain/models/lyrics_data.dart';
import 'package:cadence/domain/models/media_info.dart';
import 'package:cadence/domain/models/track.dart';

void main() {
  group('UrlParser', () {
    test('classifies YouTube Music track URL', () {
      final p = UrlParser.classify('https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=abc');
      expect(p.type, MediaSourceType.youtubeMusic);
      expect(p.isUrl, isTrue);
      expect(p.isPlaylist, isFalse);
      expect(
        UrlParser.normalizeYouTubeUrl(p.extractedUrl!),
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
      );
    });

    test('classifies YouTube playlist URL', () {
      final p = UrlParser.classify('https://www.youtube.com/playlist?list=PL123456789');
      expect(p.type, MediaSourceType.youtubePlaylist);
      expect(p.isPlaylist, isTrue);
    });

    test('classifies YouTube Shorts URL', () {
      final p = UrlParser.classify('https://youtube.com/shorts/abcdef12345');
      expect(p.type, MediaSourceType.youtubeShort);
    });

    test('extracts URL embedded inside shared text', () {
      final p = UrlParser.classify('Listen to this track: https://youtu.be/abc123?si=xyz');
      expect(p.type, MediaSourceType.youtubeVideo);
      expect(p.extractedUrl, 'https://youtu.be/abc123?si=xyz');
    });

    test('classifies plain text as search query', () {
      final p = UrlParser.classify('radiohead weird fishes');
      expect(p.type, MediaSourceType.searchQuery);
      expect(p.isUrl, isFalse);
    });
  });

  group('Formatters', () {
    test('formats durations cleanly', () {
      expect(formatDuration(const Duration(seconds: 7)), '0:07');
      expect(formatDuration(const Duration(minutes: 3, seconds: 42)), '3:42');
      expect(formatDuration(const Duration(hours: 1, minutes: 4, seconds: 9)), '1:04:09');
    });

    test('formats file sizes cleanly', () {
      expect(formatFileSize(0), '0 B');
      expect(formatFileSize(1536), '2 KB');
      expect(formatFileSize(5 * 1024 * 1024), '5.0 MB');
    });

    test('sanitizes noisy YouTube title suffixes', () {
      expect(
        sanitizeTitleForDisplay('Midnight City (Official Music Video)'),
        'Midnight City',
      );
      expect(
        sanitizeTitleForDisplay('Daydreaming [Official Audio]'),
        'Daydreaming',
      );
    });
  });

  group('LyricsData', () {
    test('parses synced LRC timestamps and computes active index', () {
      const lrc = '''
[00:12.50] First line
[00:25.100] Second line
[01:02.00] Third line
''';
      final lines = LyricsData.parseLrc(lrc);
      expect(lines.length, 3);
      final data = LyricsData(syncedLines: lines);
      expect(data.activeLineIndex(const Duration(seconds: 5)), -1);
      expect(data.activeLineIndex(const Duration(seconds: 15)), 0);
      expect(data.activeLineIndex(const Duration(seconds: 30)), 1);
      expect(data.activeLineIndex(const Duration(minutes: 2)), 2);
    });
  });

  group('Models & Serialization', () {
    test('Track round-trips through SQLite map', () {
      const track = Track(
        id: 't1',
        title: 'Nude',
        artist: 'Radiohead',
        album: 'In Rainbows',
        filePath: '/music/nude.m4a',
        durationMs: 255000,
        fileSizeBytes: 8123456,
        codec: 'M4A',
        bitrateKbps: 256,
        isFavorite: true,
        addedAtMs: 1700000000,
      );
      final restored = Track.fromMap(track.toMap());
      expect(restored.id, track.id);
      expect(restored.title, track.title);
      expect(restored.isFavorite, isTrue);
      expect(restored.qualityBadge, 'M4A 256k');
    });

    test('MediaInfo parses yt-dlp playlist JSON and ignores deleted entries', () {
      final info = MediaInfo.fromYtDlpJson({
        '_type': 'playlist',
        'id': 'PL99',
        'title': 'Night Drive',
        'uploader': 'Curator - Topic',
        'entries': [
          {
            'id': 'vid1',
            'title': 'Track One',
            'uploader': 'Artist A - Topic',
            'duration': 200,
          },
          {
            'id': 'vid2',
            'title': '[Deleted video]',
            'duration': 0,
          },
        ],
      }, fallbackUrl: 'https://youtube.com/playlist?list=PL99');

      expect(info.isPlaylist, isTrue);
      expect(info.artist, 'Curator');
      expect(info.entries.length, 1);
      expect(info.entries.first.artist, 'Artist A');
    });

    test('DownloadTask round-trips through map', () {
      const task = DownloadTask(
        id: 'dl-1',
        url: 'https://youtu.be/abc',
        title: 'Song',
        format: 'opus',
        bitrateKbps: 160,
        phase: DownloadPhase.completed,
        progress: 100,
        createdAtMs: 1700000000,
      );
      final restored = DownloadTask.fromMap(task.toMap());
      expect(restored.phase, DownloadPhase.completed);
      expect(restored.format, 'opus');
    });

    test('AudioFxState applies Slowed + Reverb preset and round-trips JSON', () {
      const initial = AudioFxState();
      final slowed = initial.applyPreset(VibePreset.slowedReverb);
      expect(slowed.enabled, isTrue);
      expect(slowed.isActive, isTrue);
      expect(slowed.speed, slowed.pitch);
      expect(slowed.reverbMix, greaterThan(0.5));

      final restored = AudioFxState.fromPrefsJson(slowed.toPrefsJson());
      expect(restored.presetId, VibePreset.slowedReverb.id);
      expect(restored.speed, closeTo(0.85, 0.001));
      expect(restored.bandGainsDb.length, 5);
      expect(restored.reverbWarmth, closeTo(0.80, 0.001));
    });
  });
}
