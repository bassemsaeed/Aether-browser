import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'screens/browser_shell.dart';
import 'state/browser_controller.dart';
import 'theme/aether_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final s = _controller.settings;
        final accent = Color(s.accentColorValue);
        final isOled = s.themeMode == 'oled';

        return MaterialApp(
          title: 'Aether Browser',
          debugShowCheckedModeBanner: false,
          themeMode: AetherTheme.resolveThemeMode(s),
          theme: AetherTheme.buildTheme(
            brightness: Brightness.light,
            accent: accent,
          ),
          darkTheme: AetherTheme.buildTheme(
            brightness: Brightness.dark,
            accent: accent,
            oled: isOled,
          ),
          home: BrowserShell(controller: _controller),
        );
      },
    );
  }
}
