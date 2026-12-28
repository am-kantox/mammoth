import 'package:material_ui/material_ui.dart';

class MammothColors {
  MammothColors._();

  static const Color background = Color(0xFF121316);
  static const Color surface = Color(0xFF1A1B1F);
  static const Color surfaceElevated = Color(0xFF22242A);
  static const Color border = Color(0xFF2C2F36);
  static const Color textPrimary = Color(0xFFE8EAED);
  static const Color textSecondary = Color(0xFF9AA0A6);
  static const Color link = Color(0xFF59C98E);
  static const Color star = Color(0xFFE89A3C);
  static const Color boost = Color(0xFF59C98E);
  static const Color bookmark = Color(0xFF64B5F6);

  /// Vertical rail colors per thread nesting depth (matching reference style).
  static const List<Color> threadRailPalette = [
    Color(0xFF6F7580), // depth 0: neutral slate
    Color(0xFF4CC38A), // depth 1: emerald
    Color(0xFFD98C3F), // depth 2: amber
    Color(0xFFC95B5B), // depth 3: coral
    Color(0xFF8A7CE0), // depth 4: violet
    Color(0xFF4CA6D9), // depth 5: sky
  ];

  static Color railColorForDepth(int depth) {
    return threadRailPalette[depth % threadRailPalette.length];
  }
}

ThemeData buildMammothTheme() {
  const colorScheme = ColorScheme.dark(
    primary: MammothColors.link,
    secondary: MammothColors.star,
    surface: MammothColors.surface,
    onSurface: MammothColors.textPrimary,
    outline: MammothColors.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: MammothColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: MammothColors.surface,
      foregroundColor: MammothColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: MammothColors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: MammothColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: MammothColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: MammothColors.border,
      thickness: 1,
      space: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: MammothColors.surface,
      indicatorColor: MammothColors.link.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? MammothColors.link : MammothColors.textSecondary,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MammothColors.surfaceElevated,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MammothColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MammothColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MammothColors.link, width: 1.5),
      ),
    ),
  );
}
