import 'package:material_ui/material_ui.dart';

/// Curated editorial color accents — zero generic neon/purple AI slop.
class AccentPalette {
  const AccentPalette({
    required this.id,
    required this.label,
    required this.darkPrimary,
    required this.lightPrimary,
    required this.secondary,
  });

  final String id;
  final String label;
  final Color darkPrimary;
  final Color lightPrimary;
  final Color secondary;

  Color primaryFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkPrimary : lightPrimary;

  static const vermilion = AccentPalette(
    id: 'vermilion',
    label: 'Vermilion',
    darkPrimary: Color(0xFFE85D3F),
    lightPrimary: Color(0xFFC94426),
    secondary: Color(0xFFF29C6B),
  );

  static const sage = AccentPalette(
    id: 'sage',
    label: 'Sage',
    darkPrimary: Color(0xFF7FA68A),
    lightPrimary: Color(0xFF476F54),
    secondary: Color(0xFFAEC8B5),
  );

  static const cobalt = AccentPalette(
    id: 'cobalt',
    label: 'Cobalt',
    darkPrimary: Color(0xFF5D8CE2),
    lightPrimary: Color(0xFF2B5AB8),
    secondary: Color(0xFF94B4ED),
  );

  static const ochre = AccentPalette(
    id: 'ochre',
    label: 'Ochre',
    darkPrimary: Color(0xFFDDA14B),
    lightPrimary: Color(0xFF9E6816),
    secondary: Color(0xFFEDCA8E),
  );

  static const terracotta = AccentPalette(
    id: 'terracotta',
    label: 'Clay',
    darkPrimary: Color(0xFFCF7B67),
    lightPrimary: Color(0xFF9E4B38),
    secondary: Color(0xFFE6B1A4),
  );

  static const slate = AccentPalette(
    id: 'slate',
    label: 'Chalk',
    darkPrimary: Color(0xFFD9D6CE),
    lightPrimary: Color(0xFF2A2926),
    secondary: Color(0xFFA5A198),
  );

  static const List<AccentPalette> all = [
    vermilion,
    sage,
    cobalt,
    ochre,
    terracotta,
    slate,
  ];

  static AccentPalette byId(String id) {
    return all.firstWhere(
      (p) => p.id == id,
      orElse: () => vermilion,
    );
  }
}
