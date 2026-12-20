import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../domain/models/app_settings.dart';

class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  AppSettings load() {
    final themeIndex = _prefs.getInt('theme_mode') ?? ThemeMode.dark.index;
    final accentSourceIdx = _prefs.getInt('accent_source') ?? AccentSourceMode.albumArt.index;
    final cornerIdx = _prefs.getInt('corner_style') ?? AppCornerStyle.balanced.index;
    final miniIdx = _prefs.getInt('mini_player_style') ?? MiniPlayerStyle.floating.index;
    final motionIdx = _prefs.getInt('artwork_motion') ?? ArtworkMotionStyle.breathe.index;

    final lyricsStyleIdx = _prefs.getInt('lyrics_style') ?? LyricsStyleMode.fluid.index;
    final lyricsAnimIdx = _prefs.getInt('lyrics_anim') ?? LyricsAnimPreset.spring.index;

    return AppSettings(
      themeMode: ThemeMode.values[themeIndex.clamp(0, ThemeMode.values.length - 1)],
      amoledBlack: _prefs.getBool('amoled_black') ?? false,
      accentId: _prefs.getString('accent_id') ?? 'vermilion',
      accentSource: AccentSourceMode.values[accentSourceIdx.clamp(0, AccentSourceMode.values.length - 1)],
      cornerStyle: AppCornerStyle.values[cornerIdx.clamp(0, AppCornerStyle.values.length - 1)],
      miniPlayerStyle: MiniPlayerStyle.values[miniIdx.clamp(0, MiniPlayerStyle.values.length - 1)],
      artworkMotion: ArtworkMotionStyle.values[motionIdx.clamp(0, ArtworkMotionStyle.values.length - 1)],
      hapticsEnabled: _prefs.getBool('haptics_enabled') ?? true,
      reduceMotion: _prefs.getBool('reduce_motion') ?? false,
      showQualityBadges: _prefs.getBool('show_quality_badges') ?? true,
      gaplessPlayback: _prefs.getBool('gapless_playback') ?? true,
      defaultFormat: _prefs.getString('default_format') ?? 'm4a',
      defaultBitrateKbps: _prefs.getInt('default_bitrate_kbps') ?? 256,
      maxConcurrentDownloads: (_prefs.getInt('max_concurrent_downloads') ?? 2).clamp(1, 3),
      autoEmbedThumbnail: _prefs.getBool('auto_embed_thumbnail') ?? true,
      autoEmbedMetadata: _prefs.getBool('auto_embed_metadata') ?? true,
      autoRetryCount: (_prefs.getInt('auto_retry_count') ?? 3).clamp(0, 5),
      wifiOnlyDownloads: _prefs.getBool('wifi_only_downloads') ?? false,
      filenameTemplate: _prefs.getString('filename_template') ?? '%(artist)s - %(title)s',
      cookiesFilePath: _prefs.getString('cookies_file_path'),
      proxyUrl: _prefs.getString('proxy_url') ?? '',
      ytDlpChannel: _prefs.getString('ytdlp_channel') ?? 'STABLE',
      librarySort: _prefs.getString('library_sort') ?? 'added_desc',
      lyricsStyle: LyricsStyleMode.values[lyricsStyleIdx.clamp(0, LyricsStyleMode.values.length - 1)],
      lyricsAnim: LyricsAnimPreset.values[lyricsAnimIdx.clamp(0, LyricsAnimPreset.values.length - 1)],
      lyricsScale: (_prefs.getDouble('lyrics_scale') ?? 1.0).clamp(0.84, 1.24),
      lyricsKaraokeSweep: _prefs.getBool('lyrics_karaoke_sweep') ?? true,
      lyricsDepthBlur: _prefs.getBool('lyrics_depth_blur') ?? false,
      lyricsOffsetMs: (_prefs.getInt('lyrics_offset_ms') ?? 0).clamp(-3000, 3000),
    );
  }

  Future<void> save(AppSettings s) async {
    await Future.wait([
      _prefs.setInt('theme_mode', s.themeMode.index),
      _prefs.setBool('amoled_black', s.amoledBlack),
      _prefs.setString('accent_id', s.accentId),
      _prefs.setInt('accent_source', s.accentSource.index),
      _prefs.setInt('corner_style', s.cornerStyle.index),
      _prefs.setInt('mini_player_style', s.miniPlayerStyle.index),
      _prefs.setInt('artwork_motion', s.artworkMotion.index),
      _prefs.setBool('haptics_enabled', s.hapticsEnabled),
      _prefs.setBool('reduce_motion', s.reduceMotion),
      _prefs.setBool('show_quality_badges', s.showQualityBadges),
      _prefs.setBool('gapless_playback', s.gaplessPlayback),
      _prefs.setString('default_format', s.defaultFormat),
      _prefs.setInt('default_bitrate_kbps', s.defaultBitrateKbps),
      _prefs.setInt('max_concurrent_downloads', s.maxConcurrentDownloads),
      _prefs.setBool('auto_embed_thumbnail', s.autoEmbedThumbnail),
      _prefs.setBool('auto_embed_metadata', s.autoEmbedMetadata),
      _prefs.setInt('auto_retry_count', s.autoRetryCount),
      _prefs.setBool('wifi_only_downloads', s.wifiOnlyDownloads),
      _prefs.setString('filename_template', s.filenameTemplate),
      if (s.cookiesFilePath != null && s.cookiesFilePath!.isNotEmpty)
        _prefs.setString('cookies_file_path', s.cookiesFilePath!)
      else
        _prefs.remove('cookies_file_path'),
      _prefs.setString('proxy_url', s.proxyUrl),
      _prefs.setString('ytdlp_channel', s.ytDlpChannel),
      _prefs.setString('library_sort', s.librarySort),
      _prefs.setInt('lyrics_style', s.lyricsStyle.index),
      _prefs.setInt('lyrics_anim', s.lyricsAnim.index),
      _prefs.setDouble('lyrics_scale', s.lyricsScale),
      _prefs.setBool('lyrics_karaoke_sweep', s.lyricsKaraokeSweep),
      _prefs.setBool('lyrics_depth_blur', s.lyricsDepthBlur),
      _prefs.setInt('lyrics_offset_ms', s.lyricsOffsetMs),
    ]);
  }
}
