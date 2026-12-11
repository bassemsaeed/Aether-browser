import 'package:flutter/services.dart';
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

  /// Returns an appropriate high-contrast foreground color for text/icons on a colored surface.
  static Color contrastOn(Color color) =>
      ThemeData.estimateBrightnessForColor(color) == Brightness.dark
          ? Colors.white
          : const Color(0xFF0E1118);

  /// Returns the matching Android status bar & navigation bar icon brightness.
  static SystemUiOverlayStyle overlayStyle(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    );
  }

  /// Resolves the exact scaffold/viewport background color for native GeckoView sync.
  static int viewportColorFor(String themeMode, Brightness platformBrightness) {
    switch (themeMode) {
      case 'light':
        return 0xFFF4F6FB;
      case 'oled':
        return 0xFF000000;
      case 'dark':
        return 0xFF0B0D13;
      default:
        return platformBrightness == Brightness.dark ? 0xFF0B0D13 : 0xFFF4F6FB;
    }
  }

  static LinearGradient workspaceGradient(
    BrowserSpace space,
    Brightness brightness, {
    bool oled = false,
  }) {
    final primary = Color(space.colorValue);
    final secondary = Color(space.secondaryColorValue);
    if (brightness == Brightness.light) {
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(const Color(0xFFF6F8FC), primary, 0.11)!,
          const Color(0xFFF3F5FA),
          const Color(0xFFECEFF6),
        ],
      );
    }
    if (oled) {
      // Pure OLED true black base with a whisper-subtle top-left aura
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(Colors.black, primary, 0.08)!,
          Colors.black,
          Colors.black,
        ],
        stops: const [0.0, 0.35, 1.0],
      );
    }
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(secondary, primary, 0.22)!,
        const Color(0xFF0D1018),
        const Color(0xFF0A0C12),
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
        ? (oled ? Colors.black : const Color(0xFF0B0D13))
        : const Color(0xFFF4F6FB);
    final surface = isDark
        ? (oled ? const Color(0xFF0A0B0F) : const Color(0xFF141822))
        : const Color(0xFFFFFFFF);
    final surfaceVariant = isDark
        ? (oled ? const Color(0xFF14161D) : const Color(0xFF1D2230))
        : const Color(0xFFE9EDF5);

    // For Light Mode, darken luminous pastel accents so buttons & text stay crisp & legible
    final effectivePrimary = isDark
        ? accent
        : Color.lerp(accent, const Color(0xFF101828), 0.26)!;
    final effectiveOnPrimary = contrastOn(effectivePrimary);

    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      surface: surface,
    ).copyWith(
      primary: effectivePrimary,
      onPrimary: effectiveOnPrimary,
      surface: surface,
      surfaceContainerHighest: surfaceVariant,
      outlineVariant: isDark
          ? (oled ? const Color(0xFF1F222C) : const Color(0xFF272D3D))
          : const Color(0xFFDCE2EE),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlayStyle(brightness),
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: scheme.onSurface),
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: Color.alphaBlend(
          isDark
              ? surface.withValues(alpha: oled ? 0.96 : 0.88)
              : surface.withValues(alpha: 0.92),
          bg,
        ),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: oled ? 0.08 : 0.10)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark
            ? (oled ? const Color(0xFF0A0B10) : const Color(0xFF141823))
            : const Color(0xFFFDFEFF),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? (oled ? const Color(0xFF0C0E14) : const Color(0xFF161B27))
            : const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceVariant,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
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
