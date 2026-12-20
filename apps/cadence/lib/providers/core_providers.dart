import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/database/app_database.dart';
import '../data/repositories/library_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/services/artwork_palette_service.dart';
import '../data/services/audio_player_handler.dart';
import '../data/services/lyrics_service.dart';
import '../data/services/share_intent_service.dart';
import '../data/services/ytdlp_service.dart';

/// Overridden in main() with the initialized SharedPreferences instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden in main()');
});

/// Overridden in main() with the initialized AudioService handler.
final audioHandlerProvider = Provider<CadenceAudioHandler>((ref) {
  throw UnimplementedError('audioHandlerProvider must be overridden in main()');
});

final appDatabaseProvider = Provider<AppDatabase>((ref) => AppDatabase.instance);

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(ref.watch(appDatabaseProvider));
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(sharedPreferencesProvider));
});

final ytDlpServiceProvider = Provider<YtDlpService>((ref) {
  final service = YtDlpService();
  ref.onDispose(service.dispose);
  return service;
});

final artworkPaletteServiceProvider = Provider<ArtworkPaletteService>((ref) {
  final service = ArtworkPaletteService();
  ref.onDispose(service.clear);
  return service;
});

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  return LyricsService(ref.watch(libraryRepositoryProvider));
});

final shareIntentServiceProvider = Provider<ShareIntentService>((ref) {
  final service = ShareIntentService();
  ref.onDispose(service.dispose);
  return service;
});
