import 'package:material_ui/material_ui.dart';

import '../models/settings.dart';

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

  /// Vertical rail colors per thread nesting depth (used when Colored is chosen).
  static const List<Color> threadRailPalette = [
    Color(0xFF6F7580), // depth 0: neutral slate
    Color(0xFF4CC38A), // depth 1: emerald
    Color(0xFFD98C3F), // depth 2: amber
    Color(0xFFC95B5B), // depth 3: coral
    Color(0xFF8A7CE0), // depth 4: violet
    Color(0xFF4CA6D9), // depth 5: sky
  ];

  /// Compact thread rail metrics (2px line + 3px gap = 5px per nesting level).
  static const double threadRailWidth = 2.0;
  static const double threadRailGap = 3.0;
  static const double threadRailStep = threadRailWidth + threadRailGap;
  static const double threadRailLeftInset = 6.0;

  static Color railColorForDepth(int depth) {
    return threadRailPalette[depth % threadRailPalette.length];
  }
}

/// Theme-aware palette carrying dark/light surface colors, the user-selected
/// main accent color, and the active [ThreadLineStyle].
class MammothPalette extends ThemeExtension<MammothPalette> {
  const MammothPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.star,
    required this.bookmark,
    required this.threadLineStyle,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color star;
  final Color bookmark;
  final ThreadLineStyle threadLineStyle;

  bool get isDark => brightness == Brightness.dark;

  static MammothPalette of(BuildContext context) {
    return Theme.of(context).extension<MammothPalette>() ??
        const MammothPalette(
          brightness: Brightness.dark,
          background: MammothColors.background,
          surface: MammothColors.surface,
          surfaceElevated: MammothColors.surfaceElevated,
          border: MammothColors.border,
          textPrimary: MammothColors.textPrimary,
          textSecondary: MammothColors.textSecondary,
          accent: MammothColors.link,
          star: MammothColors.star,
          bookmark: MammothColors.bookmark,
          threadLineStyle: ThreadLineStyle.monochrome,
        );
  }

  /// Returns the color for a vertical thread rail at [depth], or `null` when
  /// [threadLineStyle] is [ThreadLineStyle.none].
  Color? railColorForDepth(int depth, {bool isCurrentDepth = false}) {
    switch (threadLineStyle) {
      case ThreadLineStyle.none:
        return null;
      case ThreadLineStyle.monochrome:
        final base = isDark ? const Color(0xFFDADDE2) : const Color(0xFF23272E);
        return base.withValues(alpha: isCurrentDepth ? 0.58 : 0.22);
      case ThreadLineStyle.colored:
        return MammothColors.railColorForDepth(depth)
            .withValues(alpha: isCurrentDepth ? 0.9 : 0.45);
    }
  }

  /// Highlight color for collapsed-branch banners.
  Color collapsedBannerColor(int depth) {
    switch (threadLineStyle) {
      case ThreadLineStyle.colored:
        return MammothColors.railColorForDepth(depth);
      case ThreadLineStyle.monochrome:
      case ThreadLineStyle.none:
        return accent;
    }
  }

  @override
  MammothPalette copyWith({
    Brightness? brightness,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? star,
    Color? bookmark,
    ThreadLineStyle? threadLineStyle,
  }) {
    return MammothPalette(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      star: star ?? this.star,
      bookmark: bookmark ?? this.bookmark,
      threadLineStyle: threadLineStyle ?? this.threadLineStyle,
    );
  }

  @override
  MammothPalette lerp(ThemeExtension<MammothPalette>? other, double t) {
    if (other is! MammothPalette) return this;
    return MammothPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      star: Color.lerp(star, other.star, t)!,
      bookmark: Color.lerp(bookmark, other.bookmark, t)!,
      threadLineStyle: t < 0.5 ? threadLineStyle : other.threadLineStyle,
    );
  }
}

ThemeMode toFlutterThemeMode(AppThemeMode mode) {
  switch (mode) {
    case AppThemeMode.dark:
      return ThemeMode.dark;
    case AppThemeMode.light:
      return ThemeMode.light;
    case AppThemeMode.system:
      return ThemeMode.system;
  }
}

ThemeData buildMammothTheme({
  Brightness brightness = Brightness.dark,
  Color accentColor = MammothColors.link,
  ThreadLineStyle threadLineStyle = ThreadLineStyle.monochrome,
}) {
  final isDark = brightness == Brightness.dark;

  // Slightly darken bright accents on light backgrounds so text/links stay legible.
  final effectiveAccent = isDark
      ? accentColor
      : HSLColor.fromColor(accentColor)
            .withLightness(
              (HSLColor.fromColor(accentColor).lightness * 0.72).clamp(
                0.24,
                0.45,
              ),
            )
            .toColor();

  final palette = isDark
      ? MammothPalette(
          brightness: Brightness.dark,
          background: MammothColors.background,
          surface: MammothColors.surface,
          surfaceElevated: MammothColors.surfaceElevated,
          border: MammothColors.border,
          textPrimary: MammothColors.textPrimary,
          textSecondary: MammothColors.textSecondary,
          accent: effectiveAccent,
          star: MammothColors.star,
          bookmark: MammothColors.bookmark,
          threadLineStyle: threadLineStyle,
        )
      : MammothPalette(
          brightness: Brightness.light,
          background: const Color(0xFFF6F7F9),
          surface: const Color(0xFFFFFFFF),
          surfaceElevated: const Color(0xFFECEFF3),
          border: const Color(0xFFD6DBE2),
          textPrimary: const Color(0xFF16191D),
          textSecondary: const Color(0xFF5B636E),
          accent: effectiveAccent,
          star: const Color(0xFFD4801E),
          bookmark: const Color(0xFF1E88E5),
          threadLineStyle: threadLineStyle,
        );

  final colorScheme = ColorScheme(
    brightness: brightness,
    primary: palette.accent,
    onPrimary: isDark ? const Color(0xFF0E1113) : Colors.white,
    secondary: palette.star,
    onSecondary: isDark ? const Color(0xFF0E1113) : Colors.white,
    error: isDark ? Colors.redAccent : const Color(0xFFC62828),
    onError: Colors.white,
    surface: palette.surface,
    onSurface: palette.textPrimary,
    outline: palette.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: palette.background,
    extensions: [palette],
    appBarTheme: AppBarTheme(
      backgroundColor: palette.surface,
      foregroundColor: palette.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: palette.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: palette.border,
      thickness: 1,
      space: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.accent.withValues(alpha: 0.16),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? palette.accent : palette.textSecondary,
        );
      }),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surfaceElevated,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.accent, width: 1.5),
      ),
    ),
  );
}
