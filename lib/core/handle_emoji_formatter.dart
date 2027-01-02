import 'package:flutter/widgets.dart';

import '../models/settings.dart';
import '../models/status.dart';

/// Replacement glyphs for [HandleEmojiMode.spartan].
const String kSpartanFlagEmoji = '🏴\u200D☠️';
const String kSpartanCommonEmoji = '💀';
const String kSpartanCustomEmoji = '👽';

/// Matches instance-specific custom emoji shortcodes such as `:mastodon:` or
/// `:foo-bar-baz:`. Requires at least one letter, underscore, or hyphen so
/// numeric ratios/timestamps like `12:34:56` are never matched.
final RegExp kCustomEmojiShortcodeRegex = RegExp(
  r':([A-Za-z0-9_+-]*[A-Za-z_-][A-Za-z0-9_+-]*):',
);

/// A parsed segment of an account display name / handle.
sealed class HandleNameToken {
  const HandleNameToken();
}

/// Plain text (including standard Unicode emojis or Spartan replacements).
class HandleTextToken extends HandleNameToken {
  const HandleTextToken(this.text);

  final String text;
}

/// An inline custom instance emoji image to be rendered in [HandleEmojiMode.all].
class HandleCustomEmojiToken extends HandleNameToken {
  const HandleCustomEmojiToken({required this.shortcode, required this.url});

  final String shortcode;
  final String url;
}

/// Returns `true` when [grapheme] (a single extended grapheme cluster) is a
/// Unicode flag emoji:
/// - Regional indicator pairs (country/region flags, e.g. `🇺🇦`, `🇪🇸`),
/// - Subdivision tag-sequence flags (`🏴󠁧󠁢󠁳󠁣󠁴󠁿`, `🏴󠁥󠁳󠁣󠁴󠁿`, etc.),
/// - Standalone & ZWJ flags (`🏁`, `🏳`, `🏳️‍🌈`, `🏳️‍⚧️`, `🏴`, `🏴‍☠️`, `🚩`, `🎌`, `⚐`, `⚑`).
bool isFlagEmojiGrapheme(String grapheme) {
  final runes = grapheme.runes.toList(growable: false);
  if (runes.isEmpty) return false;
  final first = runes.first;

  // Regional indicator pairs: U+1F1E6..U+1F1FF (two or more regional indicators).
  if (runes.length >= 2 &&
      _isRegionalIndicator(first) &&
      _isRegionalIndicator(runes[1])) {
    return true;
  }

  // Standalone / ZWJ / subdivision flags.
  if (first == 0x1F3C1 || // 🏁 chequered flag
      first == 0x1F3F3 || // 🏳 white flag (incl. 🏳️‍🌈, 🏳️‍⚧️)
      first ==
          0x1F3F4 || // 🏴 black flag (incl. 🏴‍☠️ and tag subdivision flags)
      first == 0x1F6A9 || // 🚩 triangular flag
      first == 0x1F38C || // 🎌 crossed flags
      first == 0x2690 || // ⚐ white flag
      first == 0x2691) {
    // ⚑ black flag
    return true;
  }

  return false;
}

/// Returns `true` when [grapheme] is a standard Unicode emoji (excluding flags,
/// which are classified separately by [isFlagEmojiGrapheme]).
bool isCommonEmojiGrapheme(String grapheme) {
  if (isFlagEmojiGrapheme(grapheme)) return false;
  final runes = grapheme.runes.toList(growable: false);
  if (runes.isEmpty) return false;
  final first = runes.first;

  // Keycap sequences: [0-9#*]\uFE0F?\u20E3
  if (runes.contains(0x20E3)) return true;

  // Explicit emoji presentation via Variation Selector-16 (U+FE0F) on non-ASCII
  // or ©/®/™/etc.
  final hasVs16 = runes.contains(0xFE0F);
  if (hasVs16 &&
      (first == 0x00A9 || // ©️
          first == 0x00AE || // ®️
          first == 0x203C || // ‼️
          first == 0x2049 || // ⁉️
          first == 0x2122 || // ™️
          first == 0x2139 || // ℹ️
          (first >= 0x2194 && first <= 0x21AA) ||
          (first >= 0x2300 && first <= 0x27BF) ||
          (first >= 0x2934 && first <= 0x2935) ||
          (first >= 0x2B05 && first <= 0x2B55) ||
          first == 0x3030 ||
          first == 0x303D ||
          first == 0x3297 ||
          first == 0x3299)) {
    return true;
  }

  // Main SMP emoji blocks (U+1F000..U+1FAFF), excluding Regional Indicators
  // (handled as flags) and plain geometric/text symbols.
  if (first >= 0x1F000 && first <= 0x1FAFF) {
    return !_isRegionalIndicator(first);
  }

  // BMP emoji-by-default ranges: Misc Symbols, Dingbats, Watch/Hourglass,
  // Media controls, Star/Circle, etc.
  if ((first >= 0x2600 && first <= 0x27BF) ||
      (first >= 0x231A && first <= 0x231B) ||
      (first >= 0x23E9 && first <= 0x23F3) ||
      (first >= 0x23F8 && first <= 0x23FA) ||
      first == 0x25FD ||
      first == 0x25FE ||
      first == 0x2B1B ||
      first == 0x2B1C ||
      first == 0x2B50 ||
      first == 0x2B55) {
    return true;
  }

  return false;
}

bool _isRegionalIndicator(int rune) => rune >= 0x1F1E6 && rune <= 0x1F1FF;

/// Transforms Unicode emojis in a plain text slice according to [HandleEmojiMode.spartan]:
/// - flag grapheme → `🏴‍☠️`
/// - other common emoji grapheme → `💀`
/// - all other characters → unchanged
String _transformUnicodeEmojisSpartan(String text) {
  if (text.isEmpty) return text;
  final buffer = StringBuffer();
  for (final grapheme in text.characters) {
    if (isFlagEmojiGrapheme(grapheme)) {
      buffer.write(kSpartanFlagEmoji);
    } else if (isCommonEmojiGrapheme(grapheme)) {
      buffer.write(kSpartanCommonEmoji);
    } else {
      buffer.write(grapheme);
    }
  }
  return buffer.toString();
}

/// Tokenizes [name] according to [mode] and optional instance [emojis].
///
/// - [HandleEmojiMode.commonOnly]: returns a single [HandleTextToken] with [name]
///   unchanged (common emojis render natively, `:shortcode:` stays as-is).
/// - [HandleEmojiMode.all]: splits out known `:shortcode:` matches from [emojis]
///   into [HandleCustomEmojiToken]s for inline image rendering.
/// - [HandleEmojiMode.spartan]: replaces flags with `🏴‍☠️`, other common Unicode
///   emojis with `💀`, and instance-specific `:shortcode:` tokens with `👽`.
List<HandleNameToken> tokenizeHandleName(
  String name, {
  required HandleEmojiMode mode,
  List<CustomEmoji> emojis = const [],
}) {
  if (name.isEmpty) return const [];

  if (mode == HandleEmojiMode.commonOnly) {
    return [HandleTextToken(name)];
  }

  if (mode == HandleEmojiMode.spartan) {
    final buffer = StringBuffer();
    var cursor = 0;
    for (final match in kCustomEmojiShortcodeRegex.allMatches(name)) {
      if (match.start > cursor) {
        buffer.write(
          _transformUnicodeEmojisSpartan(name.substring(cursor, match.start)),
        );
      }
      buffer.write(kSpartanCustomEmoji);
      cursor = match.end;
    }
    if (cursor < name.length) {
      buffer.write(_transformUnicodeEmojisSpartan(name.substring(cursor)));
    }
    return [HandleTextToken(buffer.toString())];
  }

  // HandleEmojiMode.all: resolve custom :shortcode: emojis from metadata.
  if (emojis.isEmpty || !name.contains(':')) {
    return [HandleTextToken(name)];
  }

  final byShortcode = <String, CustomEmoji>{
    for (final e in emojis)
      if (e.shortcode.isNotEmpty && e.effectiveUrl.isNotEmpty)
        e.shortcode.toLowerCase(): e,
  };
  if (byShortcode.isEmpty) {
    return [HandleTextToken(name)];
  }

  final tokens = <HandleNameToken>[];
  var cursor = 0;
  for (final match in kCustomEmojiShortcodeRegex.allMatches(name)) {
    final code = match.group(1)!;
    final emoji = byShortcode[code.toLowerCase()];
    if (emoji == null) continue;

    if (match.start > cursor) {
      tokens.add(HandleTextToken(name.substring(cursor, match.start)));
    }
    tokens.add(
      HandleCustomEmojiToken(shortcode: code, url: emoji.effectiveUrl),
    );
    cursor = match.end;
  }

  if (tokens.isEmpty) {
    return [HandleTextToken(name)];
  }
  if (cursor < name.length) {
    tokens.add(HandleTextToken(name.substring(cursor)));
  }
  return tokens;
}

/// Plain-text representation of [name] under [mode] (useful for semantics,
/// titles, or Spartan mode assertions).
String formatHandleNamePlainText(String name, {required HandleEmojiMode mode}) {
  if (mode == HandleEmojiMode.spartan) {
    final tokens = tokenizeHandleName(name, mode: mode);
    if (tokens.isEmpty) return '';
    return (tokens.first as HandleTextToken).text;
  }
  return name;
}
