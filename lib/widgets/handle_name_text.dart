import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/handle_emoji_formatter.dart';
import '../models/settings.dart';
import '../models/status.dart';
import 'cached_network_image_provider.dart';
import 'post_body.dart';

/// Builds [InlineSpan]s for an account display name / handle according to the
/// active [HandleEmojiMode] (from [modeOverride] or [PostDisplaySettingsScope]).
List<InlineSpan> buildHandleNameSpans(
  BuildContext context, {
  required String name,
  List<CustomEmoji> emojis = const [],
  TextStyle? style,
  HandleEmojiMode? modeOverride,
}) {
  final mode =
      modeOverride ??
      PostDisplaySettingsScope.maybeOf(context)?.handleEmojiMode ??
      HandleEmojiMode.all;

  final tokens = tokenizeHandleName(name, mode: mode, emojis: emojis);
  if (tokens.isEmpty) return const [];

  final effectiveFontSize =
      style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14.0;
  final emojiSize = (effectiveFontSize * 1.18).clamp(13.0, 28.0);

  return [
    for (final token in tokens)
      switch (token) {
        HandleTextToken text => TextSpan(text: text.text, style: style),
        HandleCustomEmojiToken custom => WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          baseline: TextBaseline.alphabetic,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: _InlineCustomEmoji(
              shortcode: custom.shortcode,
              url: custom.url,
              size: emojiSize,
              fallbackStyle: style,
            ),
          ),
        ),
      },
  ];
}

/// Renders an account display name / handle respecting [HandleEmojiMode]:
/// - [HandleEmojiMode.commonOnly]: native Unicode emojis, `:shortcode:` as-is.
/// - [HandleEmojiMode.all]: native Unicode emojis + inline cached custom emoji images.
/// - [HandleEmojiMode.spartan]: flags → `🏴‍☠️`, other common emojis → `💀`,
///   instance custom emojis → `👽`.
class HandleNameText extends StatelessWidget {
  const HandleNameText(
    this.name, {
    super.key,
    this.emojis = const [],
    this.prefix,
    this.suffix,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.modeOverride,
  });

  final String name;
  final List<CustomEmoji> emojis;
  final String? prefix;
  final String? suffix;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final HandleEmojiMode? modeOverride;

  @override
  Widget build(BuildContext context) {
    final nameSpans = buildHandleNameSpans(
      context,
      name: name,
      emojis: emojis,
      style: style,
      modeOverride: modeOverride,
    );

    final children = <InlineSpan>[
      if (prefix != null && prefix!.isNotEmpty)
        TextSpan(text: prefix, style: style),
      ...nameSpans,
      if (suffix != null && suffix!.isNotEmpty)
        TextSpan(text: suffix, style: style),
    ];

    return Text.rich(
      TextSpan(style: style, children: children),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

class _InlineCustomEmoji extends StatelessWidget {
  const _InlineCustomEmoji({
    required this.shortcode,
    required this.url,
    required this.size,
    this.fallbackStyle,
  });

  final String shortcode;
  final String url;
  final double size;
  final TextStyle? fallbackStyle;

  @override
  Widget build(BuildContext context) {
    final ImageProvider provider = ResizeImage.resizeIfNeeded(
      (size * 3).round().clamp(32, 128),
      null,
      kIsWeb ? NetworkImage(url) : CachedNetworkImageProvider(url),
    );
    return Semantics(
      label: ':$shortcode:',
      image: true,
      child: Image(
        image: provider,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Text(':$shortcode:', style: fallbackStyle),
      ),
    );
  }
}
