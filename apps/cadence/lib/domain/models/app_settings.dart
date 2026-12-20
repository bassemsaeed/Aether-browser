import 'package:material_ui/material_ui.dart';

enum AppCornerStyle { soft, balanced, sharp }

enum MiniPlayerStyle { floating, docked }

enum ArtworkMotionStyle { breathe, vinyl, staticArt }

enum AccentSourceMode { preset, systemDynamic, albumArt }

enum LyricsStyleMode { fluid, editorial, spotlight }

enum LyricsAnimPreset { spring, silk, snap }

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.amoledBlack = false,
    this.accentId = 'vermilion',
    this.accentSource = AccentSourceMode.albumArt,
    this.cornerStyle = AppCornerStyle.balanced,
    this.miniPlayerStyle = MiniPlayerStyle.floating,
    this.artworkMotion = ArtworkMotionStyle.breathe,
    this.hapticsEnabled = true,
    this.reduceMotion = false,
    this.showQualityBadges = true,
    this.gaplessPlayback = true,
    this.defaultFormat = 'm4a',
    this.defaultBitrateKbps = 256,
    this.maxConcurrentDownloads = 2,
    this.autoEmbedThumbnail = true,
    this.autoEmbedMetadata = true,
    this.autoRetryCount = 3,
    this.wifiOnlyDownloads = false,
    this.filenameTemplate = '%(artist)s - %(title)s',
    this.cookiesFilePath,
    this.proxyUrl = '',
    this.ytDlpChannel = 'STABLE',
    this.librarySort = 'added_desc',
    this.lyricsStyle = LyricsStyleMode.fluid,
    this.lyricsAnim = LyricsAnimPreset.spring,
    this.lyricsScale = 1.0,
    this.lyricsKaraokeSweep = true,
    this.lyricsDepthBlur = false,
    this.lyricsOffsetMs = 0,
  });

  final ThemeMode themeMode;
  final bool amoledBlack;
  final String accentId;
  final AccentSourceMode accentSource;
  final AppCornerStyle cornerStyle;
  final MiniPlayerStyle miniPlayerStyle;
  final ArtworkMotionStyle artworkMotion;
  final bool hapticsEnabled;
  final bool reduceMotion;
  final bool showQualityBadges;
  final bool gaplessPlayback;

  final String defaultFormat;
  final int defaultBitrateKbps;
  final int maxConcurrentDownloads;
  final bool autoEmbedThumbnail;
  final bool autoEmbedMetadata;
  final int autoRetryCount;
  final bool wifiOnlyDownloads;
  final String filenameTemplate;
  final String? cookiesFilePath;
  final String proxyUrl;
  final String ytDlpChannel;
  final String librarySort;

  // Lyrics visual & timing customization
  final LyricsStyleMode lyricsStyle;
  final LyricsAnimPreset lyricsAnim;
  final double lyricsScale;
  final bool lyricsKaraokeSweep;
  final bool lyricsDepthBlur;
  final int lyricsOffsetMs;

  double get cardRadius {
    switch (cornerStyle) {
      case AppCornerStyle.soft:
        return 22;
      case AppCornerStyle.balanced:
        return 14;
      case AppCornerStyle.sharp:
        return 6;
    }
  }

  double get artworkRadius {
    switch (cornerStyle) {
      case AppCornerStyle.soft:
        return 16;
      case AppCornerStyle.balanced:
        return 10;
      case AppCornerStyle.sharp:
        return 4;
    }
  }

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? amoledBlack,
    String? accentId,
    AccentSourceMode? accentSource,
    AppCornerStyle? cornerStyle,
    MiniPlayerStyle? miniPlayerStyle,
    ArtworkMotionStyle? artworkMotion,
    bool? hapticsEnabled,
    bool? reduceMotion,
    bool? showQualityBadges,
    bool? gaplessPlayback,
    String? defaultFormat,
    int? defaultBitrateKbps,
    int? maxConcurrentDownloads,
    bool? autoEmbedThumbnail,
    bool? autoEmbedMetadata,
    int? autoRetryCount,
    bool? wifiOnlyDownloads,
    String? filenameTemplate,
    String? cookiesFilePath,
    bool clearCookiesFile = false,
    String? proxyUrl,
    String? ytDlpChannel,
    String? librarySort,
    LyricsStyleMode? lyricsStyle,
    LyricsAnimPreset? lyricsAnim,
    double? lyricsScale,
    bool? lyricsKaraokeSweep,
    bool? lyricsDepthBlur,
    int? lyricsOffsetMs,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      amoledBlack: amoledBlack ?? this.amoledBlack,
      accentId: accentId ?? this.accentId,
      accentSource: accentSource ?? this.accentSource,
      cornerStyle: cornerStyle ?? this.cornerStyle,
      miniPlayerStyle: miniPlayerStyle ?? this.miniPlayerStyle,
      artworkMotion: artworkMotion ?? this.artworkMotion,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      showQualityBadges: showQualityBadges ?? this.showQualityBadges,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      defaultFormat: defaultFormat ?? this.defaultFormat,
      defaultBitrateKbps: defaultBitrateKbps ?? this.defaultBitrateKbps,
      maxConcurrentDownloads: maxConcurrentDownloads ?? this.maxConcurrentDownloads,
      autoEmbedThumbnail: autoEmbedThumbnail ?? this.autoEmbedThumbnail,
      autoEmbedMetadata: autoEmbedMetadata ?? this.autoEmbedMetadata,
      autoRetryCount: autoRetryCount ?? this.autoRetryCount,
      wifiOnlyDownloads: wifiOnlyDownloads ?? this.wifiOnlyDownloads,
      filenameTemplate: filenameTemplate ?? this.filenameTemplate,
      cookiesFilePath: clearCookiesFile ? null : (cookiesFilePath ?? this.cookiesFilePath),
      proxyUrl: proxyUrl ?? this.proxyUrl,
      ytDlpChannel: ytDlpChannel ?? this.ytDlpChannel,
      librarySort: librarySort ?? this.librarySort,
      lyricsStyle: lyricsStyle ?? this.lyricsStyle,
      lyricsAnim: lyricsAnim ?? this.lyricsAnim,
      lyricsScale: lyricsScale ?? this.lyricsScale,
      lyricsKaraokeSweep: lyricsKaraokeSweep ?? this.lyricsKaraokeSweep,
      lyricsDepthBlur: lyricsDepthBlur ?? this.lyricsDepthBlur,
      lyricsOffsetMs: lyricsOffsetMs ?? this.lyricsOffsetMs,
    );
  }
}
