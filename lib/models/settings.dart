/// Application theme preference.
enum AppThemeMode { dark, light, system }

/// Visual style for vertical thread nesting lines.
enum ThreadLineStyle {
  /// Monochrome black-and-white / neutral grey lines (default).
  monochrome,

  /// Multi-color lines per nesting depth.
  colored,

  /// No vertical lines (indentation only).
  none,
}

class AccentColorOption {
  const AccentColorOption({required this.name, required this.argb});

  final String name;
  final int argb;
}

/// Curated main accent colors.
const List<AccentColorOption> kAccentColorOptions = [
  AccentColorOption(name: 'Emerald', argb: 0xFF59C98E),
  AccentColorOption(name: 'Cobalt', argb: 0xFF4CA6D9),
  AccentColorOption(name: 'Amber', argb: 0xFFE89A3C),
  AccentColorOption(name: 'Coral', argb: 0xFFE06C75),
  AccentColorOption(name: 'Violet', argb: 0xFF9B87F5),
  AccentColorOption(name: 'Rose', argb: 0xFFE879A9),
  AccentColorOption(name: 'Slate', argb: 0xFF8E9AAB),
];

/// Intentionally spartan application settings.
class SpartanSettings {
  const SpartanSettings({
    this.sanitizeLinks = true,
    this.stripExif = true,
    this.themeMode = AppThemeMode.dark,
    this.accentColorValue = 0xFF59C98E,
    this.threadLineStyle = ThreadLineStyle.monochrome,
  });

  /// Strip tracking parameters (utm_*, fbclid, gclid, yclid, si, igsh, ref, ...)
  /// on both incoming links (tap/copy/share) and outgoing posts.
  final bool sanitizeLinks;

  /// Losslessly strip EXIF/XMP/IPTC metadata from photos before uploading.
  final bool stripExif;

  /// Dark, Light, or System theme.
  final AppThemeMode themeMode;

  /// Main accent color (ARGB int, default Emerald `#59C98E`).
  final int accentColorValue;

  /// Thread nesting line style (default: monochrome black-and-white).
  final ThreadLineStyle threadLineStyle;

  SpartanSettings copyWith({
    bool? sanitizeLinks,
    bool? stripExif,
    AppThemeMode? themeMode,
    int? accentColorValue,
    ThreadLineStyle? threadLineStyle,
  }) {
    return SpartanSettings(
      sanitizeLinks: sanitizeLinks ?? this.sanitizeLinks,
      stripExif: stripExif ?? this.stripExif,
      themeMode: themeMode ?? this.themeMode,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      threadLineStyle: threadLineStyle ?? this.threadLineStyle,
    );
  }

  Map<String, dynamic> toJson() => {
    'sanitizeLinks': sanitizeLinks,
    'stripExif': stripExif,
    'themeMode': themeMode.name,
    'accentColorValue': accentColorValue,
    'threadLineStyle': threadLineStyle.name,
  };

  factory SpartanSettings.fromJson(Map<String, dynamic> json) {
    return SpartanSettings(
      sanitizeLinks: json['sanitizeLinks'] as bool? ?? true,
      stripExif: json['stripExif'] as bool? ?? true,
      themeMode: AppThemeMode.values.firstWhere(
        (m) => m.name == json['themeMode'],
        orElse: () => AppThemeMode.dark,
      ),
      accentColorValue:
          (json['accentColorValue'] as num?)?.toInt() ?? 0xFF59C98E,
      threadLineStyle: ThreadLineStyle.values.firstWhere(
        (s) => s.name == json['threadLineStyle'],
        orElse: () => ThreadLineStyle.monochrome,
      ),
    );
  }
}
