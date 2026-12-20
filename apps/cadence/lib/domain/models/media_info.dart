class AudioFormatOption {
  const AudioFormatOption({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.format,
    required this.bitrateKbps,
    this.isLossless = false,
  });

  final String id;
  final String label;
  final String subtitle;
  final String format;
  final int bitrateKbps;
  final bool isLossless;

  static const List<AudioFormatOption> presets = [
    AudioFormatOption(
      id: 'm4a_high',
      label: 'M4A High',
      subtitle: 'Best AAC · Universal playback',
      format: 'm4a',
      bitrateKbps: 256,
    ),
    AudioFormatOption(
      id: 'opus_best',
      label: 'OPUS Best',
      subtitle: 'Highest efficiency · WebM',
      format: 'opus',
      bitrateKbps: 160,
    ),
    AudioFormatOption(
      id: 'm4a_saver',
      label: 'M4A Saver',
      subtitle: 'Compact AAC · Lower data',
      format: 'm4a',
      bitrateKbps: 128,
    ),
    AudioFormatOption(
      id: 'opus_saver',
      label: 'OPUS Saver',
      subtitle: 'Smallest file size',
      format: 'opus',
      bitrateKbps: 96,
    ),
  ];

  static AudioFormatOption fromFormat(String format, int bitrate) {
    return presets.firstWhere(
      (p) => p.format == format && (p.bitrateKbps == bitrate || p.isLossless),
      orElse: () => presets.firstWhere(
        (p) => p.format == format,
        orElse: () => presets.first,
      ),
    );
  }
}

class MediaEntry {
  const MediaEntry({
    required this.id,
    required this.title,
    required this.url,
    this.artist = 'Unknown Artist',
    this.album = '',
    this.thumbnailUrl,
    this.durationSeconds = 0,
    this.viewCount,
  });

  final String id;
  final String title;
  final String url;
  final String artist;
  final String album;
  final String? thumbnailUrl;
  final int durationSeconds;
  final int? viewCount;
}

class MediaInfo {
  const MediaInfo({
    required this.id,
    required this.title,
    required this.url,
    this.artist = 'Unknown Artist',
    this.album = '',
    this.thumbnailUrl,
    this.durationSeconds = 0,
    this.viewCount,
    this.uploadYear,
    this.isPlaylist = false,
    this.entries = const [],
    this.estimatedBestKbps = 0,
  });

  final String id;
  final String title;
  final String url;
  final String artist;
  final String album;
  final String? thumbnailUrl;
  final int durationSeconds;
  final int? viewCount;
  final int? uploadYear;
  final bool isPlaylist;
  final List<MediaEntry> entries;
  final int estimatedBestKbps;

  factory MediaInfo.fromYtDlpJson(Map<String, dynamic> json, {required String fallbackUrl}) {
    final type = json['_type'] as String? ?? '';
    final rawEntries = json['entries'] as List<dynamic>?;
    final isPlaylist = type == 'playlist' || (rawEntries != null && rawEntries.isNotEmpty);

    String? pickThumbnail(Map<String, dynamic> m) {
      final direct = m['thumbnail'] as String?;
      if (direct != null && direct.isNotEmpty) return direct;
      final thumbs = m['thumbnails'] as List<dynamic>?;
      if (thumbs != null && thumbs.isNotEmpty) {
        final last = thumbs.last;
        if (last is Map && last['url'] is String) {
          return last['url'] as String;
        }
      }
      final id = m['id'] as String?;
      if (id != null && id.length == 11) {
        return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
      }
      return null;
    }

    String pickArtist(Map<String, dynamic> m) {
      for (final key in const ['artist', 'creator', 'uploader', 'channel']) {
        final val = m[key];
        if (val is String && val.trim().isNotEmpty) {
          return val.replaceAll(RegExp(r'\s*-\s*Topic$'), '').trim();
        }
      }
      return 'Unknown Artist';
    }

    final parsedEntries = <MediaEntry>[];
    if (isPlaylist && rawEntries != null) {
      for (final item in rawEntries) {
        if (item is! Map<String, dynamic>) continue;
        final id = (item['id'] as String?) ?? '';
        final title = (item['title'] as String?)?.trim() ?? '';
        if (title.isEmpty || title == '[Deleted video]' || title == '[Private video]') {
          continue;
        }
        final entryUrl = (item['webpage_url'] as String?) ??
            (item['url'] as String?) ??
            (id.isNotEmpty ? 'https://www.youtube.com/watch?v=$id' : '');
        final normalizedUrl = entryUrl.startsWith('http')
            ? entryUrl
            : (id.isNotEmpty ? 'https://www.youtube.com/watch?v=$id' : fallbackUrl);
        parsedEntries.add(
          MediaEntry(
            id: id.isNotEmpty ? id : normalizedUrl,
            title: title,
            url: normalizedUrl,
            artist: pickArtist(item),
            album: (item['album'] as String?) ?? (json['title'] as String? ?? ''),
            thumbnailUrl: pickThumbnail(item),
            durationSeconds: (item['duration'] as num?)?.round() ?? 0,
            viewCount: (item['view_count'] as num?)?.toInt(),
          ),
        );
      }
    }

    int bestKbps = 0;
    final formats = json['formats'] as List<dynamic>?;
    if (formats != null) {
      for (final f in formats) {
        if (f is Map && f['vcodec'] == 'none') {
          final abr = (f['abr'] as num?)?.round() ?? 0;
          if (abr > bestKbps) bestKbps = abr;
        }
      }
    }

    final uploadDate = json['upload_date'] as String?;
    int? year;
    if (uploadDate != null && uploadDate.length >= 4) {
      year = int.tryParse(uploadDate.substring(0, 4));
    }

    return MediaInfo(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? (json['title'] as String).trim()
          : 'Untitled Audio',
      url: (json['webpage_url'] as String?) ?? fallbackUrl,
      artist: pickArtist(json),
      album: (json['album'] as String?) ?? '',
      thumbnailUrl: pickThumbnail(json),
      durationSeconds: (json['duration'] as num?)?.round() ?? 0,
      viewCount: (json['view_count'] as num?)?.toInt(),
      uploadYear: year,
      isPlaylist: isPlaylist,
      entries: parsedEntries,
      estimatedBestKbps: bestKbps,
    );
  }
}
