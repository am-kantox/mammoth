/// Application theme preference.
enum AppThemeMode { dark, light, system }

/// Local-first toot translation strategy.
enum TranslationMode {
  /// Try local endpoint first, then fall back to the Mastodon instance API.
  localFirst,

  /// Strictly local endpoint only (never sends toot text to remote servers).
  localOnly,

  /// Use the Mastodon instance's built-in `/api/v1/statuses/:id/translate`.
  instance,
}

/// Visual style for vertical thread nesting lines.
enum ThreadLineStyle {
  /// Monochrome black-and-white / neutral grey lines (default).
  monochrome,

  /// Multi-color lines per nesting depth.
  colored,

  /// No vertical lines (indentation only).
  none,
}

/// How emojis inside account display names / handles are rendered.
enum HandleEmojiMode {
  /// Show standard Unicode emojis and display instance `:shortcode:` text as-is.
  commonOnly,

  /// Show standard Unicode emojis and download/render instance `:shortcode:`
  /// custom emojis inline (default).
  all,

  /// Replace flags with 🏴‍☠️, other common Unicode emojis with 💀, and
  /// instance-specific `:shortcode:` emojis with 👽.
  spartan,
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

/// Supported Mastodon post visibility values.
const List<String> kValidPostVisibilities = [
  'public',
  'unlisted',
  'private',
  'direct',
];

/// Normalizes a visibility string to a valid Mastodon visibility value.
String normalizePostVisibility(String? value) {
  if (value != null && kValidPostVisibilities.contains(value)) {
    return value;
  }
  return 'public';
}

/// Intentionally spartan application settings.
class SpartanSettings {
  const SpartanSettings({
    this.sanitizeLinks = true,
    this.stripExif = true,
    this.themeMode = AppThemeMode.dark,
    this.accentColorValue = 0xFF59C98E,
    this.threadLineStyle = ThreadLineStyle.monochrome,
    this.translationMode = TranslationMode.localFirst,
    this.translationTargetLanguage = 'en',
    this.localTranslationEndpoint = 'http://127.0.0.1:5000',
    this.interfaceLanguage = '',
    this.lastPostVisibility = 'public',
    this.notificationPollMinutes = 15,
    this.showRepliesInFeed = true,
    this.defaultFeedListKey = '',
    this.defaultFeedListTitle = '',
    this.mediaCacheTtlDays = 3,
    this.mediaCacheMaxMb = 200,
    this.longPostCharThreshold = 500,
    this.longPostPreviewParagraphs = 2,
    this.handleEmojiMode = HandleEmojiMode.all,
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

  /// Local-first translation backend preference.
  final TranslationMode translationMode;

  /// Default target ISO 639-1 language code for toot translations.
  final String translationTargetLanguage;

  /// Local LibreTranslate / Ollama endpoint URL (default `http://127.0.0.1:5000`).
  final String localTranslationEndpoint;

  /// Preferred UI language code (`''` = system default, or `en`, `ru`, `de`, `es`, `ca`).
  final String interfaceLanguage;

  /// Last selected post visibility (`public`, `unlisted`, `private`, or `direct`).
  final String lastPostVisibility;

  /// Notification polling interval in minutes (`0` = never, default `15`).
  final int notificationPollMinutes;

  /// Whether replies (`inReplyToId != null`) are shown in the main feed.
  final bool showRepliesInFeed;

  /// Default feed list key (`''` = Main feed, or `'<accountId>::<listId>'`).
  final String defaultFeedListKey;

  /// Cached display title for [defaultFeedListKey].
  final String defaultFeedListTitle;

  /// Disk cache TTL in days for images & thumbnails (`0` = disabled, default `3`).
  final int mediaCacheTtlDays;

  /// Maximum disk cache size in megabytes (default `200`).
  final int mediaCacheMaxMb;

  /// Character threshold above which long posts collapse to
  /// [longPostPreviewParagraphs] with an inline "▸ read more" toggle
  /// (`0` = disabled, default `500`).
  final int longPostCharThreshold;

  /// Number of leading paragraphs shown for a collapsed long post
  /// (minimum `1`, default `2`).
  final int longPostPreviewParagraphs;

  /// How emojis in account display names / handles are rendered
  /// (default: [HandleEmojiMode.all]).
  final HandleEmojiMode handleEmojiMode;

  SpartanSettings copyWith({
    bool? sanitizeLinks,
    bool? stripExif,
    AppThemeMode? themeMode,
    int? accentColorValue,
    ThreadLineStyle? threadLineStyle,
    TranslationMode? translationMode,
    String? translationTargetLanguage,
    String? localTranslationEndpoint,
    String? interfaceLanguage,
    String? lastPostVisibility,
    int? notificationPollMinutes,
    bool? showRepliesInFeed,
    String? defaultFeedListKey,
    String? defaultFeedListTitle,
    int? mediaCacheTtlDays,
    int? mediaCacheMaxMb,
    int? longPostCharThreshold,
    int? longPostPreviewParagraphs,
    HandleEmojiMode? handleEmojiMode,
  }) {
    return SpartanSettings(
      sanitizeLinks: sanitizeLinks ?? this.sanitizeLinks,
      stripExif: stripExif ?? this.stripExif,
      themeMode: themeMode ?? this.themeMode,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      threadLineStyle: threadLineStyle ?? this.threadLineStyle,
      translationMode: translationMode ?? this.translationMode,
      translationTargetLanguage:
          translationTargetLanguage ?? this.translationTargetLanguage,
      localTranslationEndpoint:
          localTranslationEndpoint ?? this.localTranslationEndpoint,
      interfaceLanguage: interfaceLanguage ?? this.interfaceLanguage,
      lastPostVisibility: lastPostVisibility != null
          ? normalizePostVisibility(lastPostVisibility)
          : this.lastPostVisibility,
      notificationPollMinutes: notificationPollMinutes != null
          ? (notificationPollMinutes < 0 ? 0 : notificationPollMinutes)
          : this.notificationPollMinutes,
      showRepliesInFeed: showRepliesInFeed ?? this.showRepliesInFeed,
      defaultFeedListKey: defaultFeedListKey ?? this.defaultFeedListKey,
      defaultFeedListTitle: defaultFeedListTitle ?? this.defaultFeedListTitle,
      mediaCacheTtlDays: mediaCacheTtlDays != null
          ? (mediaCacheTtlDays < 0 ? 0 : mediaCacheTtlDays)
          : this.mediaCacheTtlDays,
      mediaCacheMaxMb: mediaCacheMaxMb != null
          ? (mediaCacheMaxMb < 10 ? 10 : mediaCacheMaxMb)
          : this.mediaCacheMaxMb,
      longPostCharThreshold: longPostCharThreshold != null
          ? (longPostCharThreshold < 0 ? 0 : longPostCharThreshold)
          : this.longPostCharThreshold,
      longPostPreviewParagraphs: longPostPreviewParagraphs != null
          ? (longPostPreviewParagraphs < 1 ? 1 : longPostPreviewParagraphs)
          : this.longPostPreviewParagraphs,
      handleEmojiMode: handleEmojiMode ?? this.handleEmojiMode,
    );
  }

  Map<String, dynamic> toJson() => {
    'sanitizeLinks': sanitizeLinks,
    'stripExif': stripExif,
    'themeMode': themeMode.name,
    'accentColorValue': accentColorValue,
    'threadLineStyle': threadLineStyle.name,
    'translationMode': translationMode.name,
    'translationTargetLanguage': translationTargetLanguage,
    'localTranslationEndpoint': localTranslationEndpoint,
    'interfaceLanguage': interfaceLanguage,
    'lastPostVisibility': lastPostVisibility,
    'notificationPollMinutes': notificationPollMinutes,
    'showRepliesInFeed': showRepliesInFeed,
    'defaultFeedListKey': defaultFeedListKey,
    'defaultFeedListTitle': defaultFeedListTitle,
    'mediaCacheTtlDays': mediaCacheTtlDays,
    'mediaCacheMaxMb': mediaCacheMaxMb,
    'longPostCharThreshold': longPostCharThreshold,
    'longPostPreviewParagraphs': longPostPreviewParagraphs,
    'handleEmojiMode': handleEmojiMode.name,
  };

  factory SpartanSettings.fromJson(Map<String, dynamic> json) {
    final rawPoll = (json['notificationPollMinutes'] as num?)?.toInt();
    final rawTtl = (json['mediaCacheTtlDays'] as num?)?.toInt();
    final rawMaxMb = (json['mediaCacheMaxMb'] as num?)?.toInt();
    final rawLongPostChars = (json['longPostCharThreshold'] as num?)?.toInt();
    final rawLongPostParagraphs = (json['longPostPreviewParagraphs'] as num?)
        ?.toInt();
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
      translationMode: TranslationMode.values.firstWhere(
        (m) => m.name == json['translationMode'],
        orElse: () => TranslationMode.localFirst,
      ),
      translationTargetLanguage:
          json['translationTargetLanguage'] as String? ?? 'en',
      localTranslationEndpoint:
          json['localTranslationEndpoint'] as String? ??
          'http://127.0.0.1:5000',
      interfaceLanguage: json['interfaceLanguage'] as String? ?? '',
      lastPostVisibility: normalizePostVisibility(
        json['lastPostVisibility'] as String?,
      ),
      notificationPollMinutes: rawPoll == null
          ? 15
          : (rawPoll < 0 ? 0 : rawPoll),
      showRepliesInFeed: json['showRepliesInFeed'] as bool? ?? true,
      defaultFeedListKey: json['defaultFeedListKey'] as String? ?? '',
      defaultFeedListTitle: json['defaultFeedListTitle'] as String? ?? '',
      mediaCacheTtlDays: rawTtl == null ? 3 : (rawTtl < 0 ? 0 : rawTtl),
      mediaCacheMaxMb: rawMaxMb == null ? 200 : (rawMaxMb < 10 ? 10 : rawMaxMb),
      longPostCharThreshold: rawLongPostChars == null
          ? 500
          : (rawLongPostChars < 0 ? 0 : rawLongPostChars),
      longPostPreviewParagraphs: rawLongPostParagraphs == null
          ? 2
          : (rawLongPostParagraphs < 1 ? 1 : rawLongPostParagraphs),
      handleEmojiMode: HandleEmojiMode.values.firstWhere(
        (m) => m.name == json['handleEmojiMode'],
        orElse: () => HandleEmojiMode.all,
      ),
    );
  }
}
