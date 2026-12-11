import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/browser_shell.dart';
import 'state/browser_controller.dart';
import 'theme/aether_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Cap decoded image cache memory for lean mobile RAM footprint.
  PaintingBinding.instance.imageCache.maximumSize = 120;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 25 << 20; // 25 MB
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  runApp(const AetherBrowserApp());
}

class AetherBrowserApp extends StatefulWidget {
  const AetherBrowserApp({super.key, this.controller});

  final BrowserController? controller;

  @override
  State<AetherBrowserApp> createState() => _AetherBrowserAppState();
}

class _AetherBrowserAppState extends State<AetherBrowserApp> {
  late final BrowserController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? BrowserController();
    _controller.init();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Listen ONLY to themeNotifier so browsing, scrolling, and progress ticks
    // never trigger a full MaterialApp / ThemeData rebuild.
    return ValueListenableBuilder<({String themeMode, int accent})>(
      valueListenable: _controller.themeNotifier,
      builder: (context, themeCfg, _) {
        final accent = Color(themeCfg.accent);
        final isOled = themeCfg.themeMode == 'oled';
        final resolvedMode = switch (themeCfg.themeMode) {
          'light' => ThemeMode.light,
          'dark' || 'oled' => ThemeMode.dark,
          _ => ThemeMode.system,
        };

        final ThemeData? lightTheme = resolvedMode != ThemeMode.dark
            ? AetherTheme.buildTheme(
                brightness: Brightness.light,
                accent: accent,
              )
            : null;
        final ThemeData? darkTheme = resolvedMode != ThemeMode.light
            ? AetherTheme.buildTheme(
                brightness: Brightness.dark,
                accent: accent,
                oled: isOled,
              )
            : null;

        return MaterialApp(
          title: 'Aether Browser',
          debugShowCheckedModeBanner: false,
          themeMode: resolvedMode,
          theme: lightTheme ?? darkTheme,
          darkTheme: darkTheme,
          home: BrowserShell(controller: _controller),
        );
      },
    );
  }
}
