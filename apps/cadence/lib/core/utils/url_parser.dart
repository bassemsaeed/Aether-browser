enum MediaSourceType {
  youtubeVideo,
  youtubeMusic,
  youtubePlaylist,
  youtubeShort,
  otherUrl,
  searchQuery,
}

class ParsedInput {
  const ParsedInput({
    required this.raw,
    required this.type,
    this.extractedUrl,
  });

  final String raw;
  final MediaSourceType type;
  final String? extractedUrl;

  bool get isUrl => type != MediaSourceType.searchQuery;
  bool get isPlaylist => type == MediaSourceType.youtubePlaylist;
  bool get isYouTubeFamily =>
      type == MediaSourceType.youtubeVideo ||
      type == MediaSourceType.youtubeMusic ||
      type == MediaSourceType.youtubePlaylist ||
      type == MediaSourceType.youtubeShort;
}

class UrlParser {
  UrlParser._();

  static final RegExp _urlRegex = RegExp(
    r'https?://[^\s<>"{}|\\^`\[\]]+',
    caseSensitive: false,
  );

  static String? extractFirstUrl(String text) {
    final match = _urlRegex.firstMatch(text.trim());
    return match?.group(0);
  }

  static ParsedInput classify(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return const ParsedInput(raw: '', type: MediaSourceType.searchQuery);
    }

    final urlStr = extractFirstUrl(trimmed);
    if (urlStr == null) {
      return ParsedInput(raw: trimmed, type: MediaSourceType.searchQuery);
    }

    final uri = Uri.tryParse(urlStr);
    if (uri == null || uri.host.isEmpty) {
      return ParsedInput(raw: trimmed, type: MediaSourceType.searchQuery);
    }

    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    final hasList = uri.queryParameters.containsKey('list');
    final hasVideo = uri.queryParameters.containsKey('v');

    if (host.contains('music.youtube.com')) {
      if (path.contains('/playlist') || (hasList && !hasVideo)) {
        return ParsedInput(
          raw: trimmed,
          type: MediaSourceType.youtubePlaylist,
          extractedUrl: urlStr,
        );
      }
      return ParsedInput(
        raw: trimmed,
        type: MediaSourceType.youtubeMusic,
        extractedUrl: urlStr,
      );
    }

    if (host.contains('youtube.com') || host.contains('youtu.be')) {
      if (path.contains('/playlist') || (hasList && !hasVideo && host.contains('youtube.com'))) {
        return ParsedInput(
          raw: trimmed,
          type: MediaSourceType.youtubePlaylist,
          extractedUrl: urlStr,
        );
      }
      if (path.contains('/shorts/')) {
        return ParsedInput(
          raw: trimmed,
          type: MediaSourceType.youtubeShort,
          extractedUrl: urlStr,
        );
      }
      return ParsedInput(
        raw: trimmed,
        type: MediaSourceType.youtubeVideo,
        extractedUrl: urlStr,
      );
    }

    return ParsedInput(
      raw: trimmed,
      type: MediaSourceType.otherUrl,
      extractedUrl: urlStr,
    );
  }

  /// Strips tracking parameters like ?si=... while preserving essential video/list IDs.
  static String normalizeYouTubeUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return raw.trim();
    final host = uri.host.toLowerCase();
    if (!host.contains('youtube.com') && !host.contains('youtu.be')) {
      return raw.trim();
    }
    final keep = <String, String>{};
    for (final key in const ['v', 'list', 'index']) {
      final val = uri.queryParameters[key];
      if (val != null && val.isNotEmpty) keep[key] = val;
    }
    return uri.replace(queryParameters: keep.isEmpty ? null : keep).toString();
  }
}
