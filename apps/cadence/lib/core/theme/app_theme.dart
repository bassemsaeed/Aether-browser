import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../domain/models/app_settings.dart';
import 'accent_palettes.dart';

class CadenceTokens extends ThemeExtension<CadenceTokens> {
  const CadenceTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.hairline,
    required this.ink,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.cardRadius,
    required this.artworkRadius,
    required this.monoStyle,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color hairline;
  final Color ink;
  final Color inkMuted;
  final Color accent;
  final Color accentSoft;
  final double cardRadius;
  final double artworkRadius;
  final TextStyle monoStyle;

  @override
  CadenceTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? hairline,
    Color? ink,
    Color? inkMuted,
    Color? accent,
    Color? accentSoft,
    double? cardRadius,
    double? artworkRadius,
    TextStyle? monoStyle,
  }) {
    return CadenceTokens(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      hairline: hairline ?? this.hairline,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      cardRadius: cardRadius ?? this.cardRadius,
      artworkRadius: artworkRadius ?? this.artworkRadius,
      monoStyle: monoStyle ?? this.monoStyle,
    );
  }

  @override
  CadenceTokens lerp(covariant CadenceTokens? other, double t) {
    if (other == null) return this;
    return CadenceTokens(
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t) ?? surfaceElevated,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t) ?? inkMuted,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t) ?? accentSoft,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t),
      artworkRadius: lerpDouble(artworkRadius, other.artworkRadius, t),
      monoStyle: TextStyle.lerp(monoStyle, other.monoStyle, t) ?? monoStyle,
    );
  }

  static double lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

extension CadenceThemeX on BuildContext {
  CadenceTokens get tokens =>
      Theme.of(this).extension<CadenceTokens>() ?? AppTheme.fallbackDarkTokens;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

class AppTheme {
  AppTheme._();

  static const CadenceTokens fallbackDarkTokens = CadenceTokens(
    canvas: Color(0xFF0E0E10),
    surface: Color(0xFF161619),
    surfaceElevated: Color(0xFF1F1F24),
    hairline: Color(0x14FFFFFF),
    ink: Color(0xFFF4F3EF),
    inkMuted: Color(0xFF96948F),
    accent: Color(0xFFE85D3F),
    accentSoft: Color(0x28E85D3F),
    cardRadius: 14,
    artworkRadius: 10,
    monoStyle: TextStyle(fontSize: 11, fontFeatures: [FontFeature.tabularFigures()]),
  );

  static ThemeData build({
    required Brightness brightness,
    required AppSettings settings,
    Color? dynamicPrimary,
  }) {
    final isDark = brightness == Brightness.dark;
    final palette = AccentPalette.byId(settings.accentId);
    final accent = dynamicPrimary ?? palette.primaryFor(brightness);

    final canvas = isDark
        ? (settings.amoledBlack ? const Color(0xFF000000) : const Color(0xFF0E0E10))
        : const Color(0xFFF6F4EF);
    final surface = isDark
        ? (settings.amoledBlack ? const Color(0xFF0C0C0E) : const Color(0xFF161619))
        : const Color(0xFFFFFFFF);
    final surfaceElevated = isDark
        ? (settings.amoledBlack ? const Color(0xFF16161A) : const Color(0xFF202025))
        : const Color(0xFFECE9E2);
    final ink = isDark ? const Color(0xFFF4F3EF) : const Color(0xFF161513);
    final inkMuted = isDark ? const Color(0xFF96948F) : const Color(0xFF6B6862);
    final hairline = isDark
        ? Colors.white.withValues(alpha: settings.amoledBlack ? 0.09 : 0.07)
        : Colors.black.withValues(alpha: 0.07);

    final onAccent = accent.computeLuminance() > 0.52
        ? const Color(0xFF111113)
        : const Color(0xFFFFFFFF);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: accent.withValues(alpha: isDark ? 0.20 : 0.14),
      onPrimaryContainer: isDark ? Color.lerp(accent, Colors.white, 0.35)! : accent,
      secondary: isDark ? const Color(0xFFC7C4BC) : const Color(0xFF4F4C46),
      onSecondary: isDark ? const Color(0xFF161619) : Colors.white,
      secondaryContainer: surfaceElevated,
      onSecondaryContainer: ink,
      error: isDark ? const Color(0xFFF06B66) : const Color(0xFFBF342E),
      onError: Colors.white,
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: inkMuted,
      outline: hairline,
      outlineVariant: hairline,
      surfaceContainerHighest: surfaceElevated,
      surfaceContainerHigh: Color.lerp(surface, surfaceElevated, 0.65)!,
      surfaceContainer: surface,
      surfaceContainerLow: Color.lerp(canvas, surface, 0.5)!,
      surfaceContainerLowest: canvas,
    );

    final baseText = isDark
        ? ThemeData.dark(useMaterial3: true).textTheme
        : ThemeData.light(useMaterial3: true).textTheme;

    TextTheme textTheme;
    TextStyle monoStyle;
    try {
      textTheme = GoogleFonts.plusJakartaSansTextTheme(baseText).apply(
        bodyColor: ink,
        displayColor: ink,
      );
      monoStyle = GoogleFonts.jetBrainsMono(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: inkMuted,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
    } catch (_) {
      textTheme = baseText.apply(bodyColor: ink, displayColor: ink);
      monoStyle = TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        color: inkMuted,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
    }

    textTheme = textTheme.copyWith(
      displaySmall: textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        height: 1.1,
      ),
      headlineMedium: textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
        height: 1.15,
      ),
      headlineSmall: textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleLarge: textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
      titleMedium: textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
      ),
      titleSmall: textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: textTheme.bodyLarge?.copyWith(
        height: 1.35,
      ),
      bodyMedium: textTheme.bodyMedium?.copyWith(
        color: inkMuted,
        height: 1.35,
      ),
      labelLarge: textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0.05,
      ),
      labelSmall: textTheme.labelSmall?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: inkMuted,
      ),
    );

    final radius = settings.cardRadius;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: DividerThemeData(color: hairline, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: ink,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
              ),
        titleTextStyle: textTheme.titleLarge?.copyWith(color: ink),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: hairline),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: inkMuted.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius + 10)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius + 6),
          side: BorderSide(color: hairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF26262C) : const Color(0xFF1F1E1B),
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: const Color(0xFFF4F3EF)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: textTheme.bodyLarge?.copyWith(color: inkMuted.withValues(alpha: 0.8)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: BorderSide(color: hairline),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: accent.withValues(alpha: isDark ? 0.22 : 0.14),
        side: BorderSide(color: hairline),
        labelStyle: textTheme.labelMedium?.copyWith(color: ink),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: accent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius.clamp(6, 20)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      extensions: [
        CadenceTokens(
          canvas: canvas,
          surface: surface,
          surfaceElevated: surfaceElevated,
          hairline: hairline,
          ink: ink,
          inkMuted: inkMuted,
          accent: accent,
          accentSoft: accent.withValues(alpha: isDark ? 0.18 : 0.12),
          cardRadius: radius,
          artworkRadius: settings.artworkRadius,
          monoStyle: monoStyle,
        ),
      ],
    );
  }
}
