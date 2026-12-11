import 'package:material_ui/material_ui.dart';
import '../models/browser_models.dart';

class AetherTheme {
  static const List<int> accentPalette = [
    0xFF8C9EFF, // Zen Periwinkle
    0xFF34D399, // Calm Mint
    0xFFFBBF24, // Warm Amber
    0xFFC084FC, // Soft Lavender
    0xFFFB7185, // Muted Rose
    0xFF38BDF8, // Mist Sky
    0xFFA3E635, // Matcha Sage
    0xFFFB923C, // Sunset Peach
  ];

  static const List<int> gradientBackdropPalette = [
    0xFF1D2238, // Midnight Indigo
    0xFF142926, // Deep Forest
    0xFF2B2217, // Warm Espresso
    0xFF261936, // Dusk Plum
    0xFF2D1924, // Velvet Berry
    0xFF152533, // Ocean Slate
  ];

  static const Map<String, IconData> spaceIcons = {
    'compass': Icons.explore_outlined,
    'briefcase': Icons.work_outline_rounded,
    'book': Icons.auto_stories_outlined,
    'shield': Icons.shield_outlined,
    'code': Icons.code_rounded,
    'bolt': Icons.bolt_rounded,
    'star': Icons.auto_awesome_outlined,
    'music': Icons.headphones_outlined,
    'shopping': Icons.shopping_bag_outlined,
    'planet': Icons.public_rounded,
  };

  static IconData iconForSpace(String key) =>
      spaceIcons[key] ?? Icons.explore_outlined;

  static LinearGradient workspaceGradient(
    BrowserSpace space,
    Brightness brightness,
  ) {
    final primary = Color(space.colorValue);
    final secondary = Color(space.secondaryColorValue);
    if (brightness == Brightness.light) {
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          primary.withValues(alpha: 0.14),
          const Color(0xFFF6F7FA),
        ],
      );
    }
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(secondary, primary, 0.24)!,
        const Color(0xFF0E1016),
      ],
    );
  }

  static ThemeMode resolveThemeMode(BrowserSettings settings) {
    switch (settings.themeMode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
      case 'oled':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static ThemeData buildTheme({
    required Brightness brightness,
    required Color accent,
    bool oled = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark
        ? (oled ? const Color(0xFF000000) : const Color(0xFF0C0E14))
        : const Color(0xFFF6F7FA);
    final surface = isDark
        ? (oled ? const Color(0xFF0B0D12) : const Color(0xFF141720))
        : const Color(0xFFFFFFFF);
    final surfaceVariant = isDark
        ? (oled ? const Color(0xFF141720) : const Color(0xFF1D212E))
        : const Color(0xFFECEFF5);

    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      surface: surface,
    ).copyWith(
      primary: accent,
      surface: surface,
      surfaceContainerHighest: surfaceVariant,
      outlineVariant:
          isDark ? const Color(0xFF262B3A) : const Color(0xFFE2E6EF),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceVariant,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.45),
        thickness: 0.8,
      ),
    );
  }
}
