import 'dart:math' as math;

String formatDuration(Duration d) {
  if (d.isNegative) return '0:00';
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  final secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final minStr = minutes.toString().padLeft(2, '0');
    return '$hours:$minStr:$secStr';
  }
  return '$minutes:$secStr';
}

String formatDurationSeconds(int? seconds) {
  if (seconds == null || seconds <= 0) return '--:--';
  return formatDuration(Duration(seconds: seconds));
}

String formatFileSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  final digitGroups = (math.log(bytes) / math.log(1024)).floor().clamp(0, units.length - 1);
  final value = bytes / math.pow(1024, digitGroups);
  if (digitGroups <= 1) return '${value.round()} ${units[digitGroups]}';
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[digitGroups]}';
}

String formatCount(int? count) {
  if (count == null || count < 0) return '';
  if (count >= 1000000000) return '${(count / 1000000000).toStringAsFixed(1)}B';
  if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(count >= 10000 ? 0 : 1)}K';
  return '$count';
}

String formatEta(int seconds) {
  if (seconds < 0) return '';
  if (seconds < 60) return '${seconds}s';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  if (m < 60) return '${m}m ${s.toString().padLeft(2, '0')}s';
  final h = m ~/ 60;
  final remM = m % 60;
  return '${h}h ${remM}m';
}

String formatGreeting(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Late night';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  if (h < 22) return 'Good evening';
  return 'Late night';
}

String sanitizeTitleForDisplay(String raw) {
  return raw
      .replaceAll(RegExp(r'\s*\(Official\s*(Music\s*)?Video\)\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\[Official\s*(Music\s*)?Video\]\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(Official\s*Audio\)\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\[Official\s*Audio\]\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(Lyric(s)?\s*Video\)\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\[Lyric(s)?\s*Video\]\s*', caseSensitive: false), '')
      .trim();
}
