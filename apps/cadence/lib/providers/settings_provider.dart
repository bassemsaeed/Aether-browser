import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/models/app_settings.dart';
import 'core_providers.dart';

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    return ref.watch(settingsRepositoryProvider).load();
  }

  Future<void> _update(AppSettings next) async {
    state = next;
    await ref.read(settingsRepositoryProvider).save(next);
  }

  void hapticLight() {
    if (state.hapticsEnabled) HapticFeedback.lightImpact();
  }

  void hapticSelection() {
    if (state.hapticsEnabled) HapticFeedback.selectionClick();
  }

  Future<void> setThemeMode(ThemeMode mode) => _update(state.copyWith(themeMode: mode));
  Future<void> setAmoledBlack(bool v) => _update(state.copyWith(amoledBlack: v));
  Future<void> setAccentId(String id) =>
      _update(state.copyWith(accentId: id, accentSource: AccentSourceMode.preset));
  Future<void> setAccentSource(AccentSourceMode source) =>
      _update(state.copyWith(accentSource: source));
  Future<void> setCornerStyle(AppCornerStyle style) => _update(state.copyWith(cornerStyle: style));
  Future<void> setMiniPlayerStyle(MiniPlayerStyle style) =>
      _update(state.copyWith(miniPlayerStyle: style));
  Future<void> setArtworkMotion(ArtworkMotionStyle motion) =>
      _update(state.copyWith(artworkMotion: motion));
  Future<void> setHapticsEnabled(bool v) => _update(state.copyWith(hapticsEnabled: v));
  Future<void> setReduceMotion(bool v) => _update(state.copyWith(reduceMotion: v));
  Future<void> setShowQualityBadges(bool v) => _update(state.copyWith(showQualityBadges: v));
  Future<void> setGaplessPlayback(bool v) => _update(state.copyWith(gaplessPlayback: v));

  Future<void> setDefaultFormat(String format, int bitrateKbps) =>
      _update(state.copyWith(defaultFormat: format, defaultBitrateKbps: bitrateKbps));
  Future<void> setMaxConcurrentDownloads(int count) =>
      _update(state.copyWith(maxConcurrentDownloads: count.clamp(1, 3)));
  Future<void> setAutoEmbedThumbnail(bool v) => _update(state.copyWith(autoEmbedThumbnail: v));
  Future<void> setAutoEmbedMetadata(bool v) => _update(state.copyWith(autoEmbedMetadata: v));
  Future<void> setAutoRetryCount(int count) =>
      _update(state.copyWith(autoRetryCount: count.clamp(0, 5)));
  Future<void> setWifiOnlyDownloads(bool v) => _update(state.copyWith(wifiOnlyDownloads: v));
  Future<void> setFilenameTemplate(String template) =>
      _update(state.copyWith(filenameTemplate: template));
  Future<void> setCookiesFile(String? path) => _update(
        path == null || path.isEmpty
            ? state.copyWith(clearCookiesFile: true)
            : state.copyWith(cookiesFilePath: path),
      );
  Future<void> setProxyUrl(String url) => _update(state.copyWith(proxyUrl: url.trim()));
  Future<void> setYtDlpChannel(String channel) => _update(state.copyWith(ytDlpChannel: channel));
  Future<void> setLibrarySort(String sort) => _update(state.copyWith(librarySort: sort));

  Future<void> setLyricsStyle(LyricsStyleMode mode) => _update(state.copyWith(lyricsStyle: mode));
  Future<void> setLyricsAnim(LyricsAnimPreset anim) => _update(state.copyWith(lyricsAnim: anim));
  Future<void> setLyricsScale(double scale) =>
      _update(state.copyWith(lyricsScale: scale.clamp(0.84, 1.24)));
  Future<void> setLyricsKaraokeSweep(bool v) => _update(state.copyWith(lyricsKaraokeSweep: v));
  Future<void> setLyricsDepthBlur(bool v) => _update(state.copyWith(lyricsDepthBlur: v));
  Future<void> setLyricsOffsetMs(int ms) =>
      _update(state.copyWith(lyricsOffsetMs: ms.clamp(-3000, 3000)));
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
