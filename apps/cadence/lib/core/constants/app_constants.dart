class AppConstants {
  AppConstants._();

  static const String appName = 'Cadence';
  static const String appTagline = 'Quiet precision for your music.';
  static const String appVersion = '1.1.0';

  // Platform channel identifiers
  static const String ytdlpMethodChannel = 'com.cadence.music/ytdlp';
  static const String ytdlpEventChannel = 'com.cadence.music/ytdlp_events';
  static const String shareMethodChannel = 'com.cadence.music/share';
  static const String audioFxMethodChannel = 'com.cadence.music/audiofx';

  // Database
  static const String databaseName = 'cadence_library.db';
  static const int databaseVersion = 1;

  // Audio playback defaults
  static const List<double> playbackSpeeds = [0.5, 0.75, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0];
  static const List<int> sleepTimerMinutes = [5, 15, 30, 45, 60, 90];

  // Download defaults
  static const List<String> audioExtensions = [
    'm4a',
    'opus',
    'mp3',
    'flac',
    'ogg',
    'webm',
    'aac',
    'wav',
  ];
  static const List<String> outputTemplates = [
    '%(artist)s - %(title)s',
    '%(title)s',
    '%(uploader)s - %(title)s',
    '%(title)s [%(id)s]',
  ];

  // Audio service channel
  static const String audioNotificationChannelId = 'com.cadence.music.playback';
  static const String audioNotificationChannelName = 'Playback';
}
