class LyricLine {
  const LyricLine({required this.timestamp, required this.text});

  final Duration timestamp;
  final String text;
}

class LyricsData {
  const LyricsData({
    this.plainLyrics,
    this.syncedLines = const [],
    this.source = 'LRCLIB',
  });

  final String? plainLyrics;
  final List<LyricLine> syncedLines;
  final String source;

  bool get hasSynced => syncedLines.isNotEmpty;
  bool get hasAny => hasSynced || (plainLyrics != null && plainLyrics!.trim().isNotEmpty);

  int activeLineIndex(Duration position) {
    if (!hasSynced) return -1;
    var index = -1;
    for (var i = 0; i < syncedLines.length; i++) {
      if (position >= syncedLines[i].timestamp) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  static List<LyricLine> parseLrc(String lrc) {
    final regex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)');
    final lines = <LyricLine>[];
    for (final raw in lrc.split('\n')) {
      final m = regex.firstMatch(raw.trim());
      if (m == null) continue;
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      final fracRaw = m.group(3) ?? '0';
      final ms = int.tryParse(fracRaw.padRight(3, '0').substring(0, 3)) ?? 0;
      final text = (m.group(4) ?? '').trim();
      if (text.isEmpty) continue;
      lines.add(
        LyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: text,
        ),
      );
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }
}
