import 'package:audio_service/audio_service.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/constants/app_constants.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/services/audio_player_handler.dart';
import 'domain/models/app_settings.dart';
import 'providers/core_providers.dart';
import 'providers/player_provider.dart';
import 'providers/settings_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Enable clean edge-to-edge rendering.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  final prefs = await SharedPreferences.getInstance();

  CadenceAudioHandler audioHandler;
  try {
    audioHandler = await AudioService.init(
      builder: CadenceAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: AppConstants.audioNotificationChannelId,
        androidNotificationChannelName: AppConstants.audioNotificationChannelName,
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  } catch (_) {
    // Graceful fallback if AudioService platform init is unavailable (e.g., desktop dev).
    audioHandler = CadenceAudioHandler();
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const CadenceApp(),
    ),
  );
}

class CadenceApp extends ConsumerWidget {
  const CadenceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(appRouterProvider);
    final artAccent = ref.watch(playerProvider.select((p) => p.dominantColor));

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        Color? resolveDynamic(Brightness brightness) {
          switch (settings.accentSource) {
            case AccentSourceMode.albumArt:
              return artAccent;
            case AccentSourceMode.systemDynamic:
              return brightness == Brightness.dark ? darkDynamic?.primary : lightDynamic?.primary;
            case AccentSourceMode.preset:
              return null;
          }
        }

        return MaterialApp.router(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          themeMode: settings.themeMode,
          theme: AppTheme.build(
            brightness: Brightness.light,
            settings: settings,
            dynamicPrimary: resolveDynamic(Brightness.light),
          ),
          darkTheme: AppTheme.build(
            brightness: Brightness.dark,
            settings: settings,
            dynamicPrimary: resolveDynamic(Brightness.dark),
          ),
          routerConfig: router,
        );
      },
    );
  }
}
