import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'link_sanitizer.dart';

typedef LinkTapCallback = void Function(String url);

/// Converts Mastodon / ActivityPub HTML content into styled Flutter [TextSpan]s,
/// honoring link sanitization and styling @mentions, #hashtags, and links.
List<InlineSpan> parseActivityPubHtml({
  required String html,
  required TextStyle baseStyle,
  required TextStyle linkStyle,
  required bool sanitizeLinks,
  LinkTapCallback? onLinkTap,
}) {
  final fragment = html_parser.parseFragment(html);
  final spans = <InlineSpan>[];

  void walk(dom.Node node, {bool insideParagraph = false}) {
    if (node is dom.Text) {
      final text = node.text;
      if (text.isNotEmpty) {
        spans.add(TextSpan(text: text, style: baseStyle));
      }
      return;
    }

    if (node is! dom.Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    final classes = node.classes;

    if (classes.contains('invisible')) {
      return;
    }

    if (tag == 'br') {
      spans.add(TextSpan(text: '\n', style: baseStyle));
      return;
    }

    if (tag == 'p') {
      if (spans.isNotEmpty) {
        spans.add(TextSpan(text: '\n\n', style: baseStyle));
      }
      for (final child in node.nodes) {
        walk(child, insideParagraph: true);
      }
      return;
    }

    if (tag == 'a') {
      final rawHref = node.attributes['href'] ?? '';
      final effectiveHref = sanitizeLinks
          ? LinkSanitizer.sanitizeUrl(rawHref)
          : rawHref;

      var display = _extractVisibleText(node);
      if (display.isEmpty) {
        display = effectiveHref;
      } else if (sanitizeLinks &&
          (display.startsWith('http://') || display.startsWith('https://'))) {
        display = LinkSanitizer.sanitizeUrl(display);
      }

      spans.add(
        TextSpan(
          text: display,
          style: linkStyle,
          recognizer: effectiveHref.isEmpty || onLinkTap == null
              ? null
              : (TapGestureRecognizer()
                  ..onTap = () => onLinkTap(effectiveHref)),
        ),
      );
      return;
    }

    if (tag == 'strong' || tag == 'b') {
      final boldText = _extractVisibleText(node);
      spans.add(
        TextSpan(
          text: boldText,
          style: baseStyle.copyWith(fontWeight: FontWeight.w700),
        ),
      );
      return;
    }

    if (tag == 'em' || tag == 'i') {
      final italicText = _extractVisibleText(node);
      spans.add(
        TextSpan(
          text: italicText,
          style: baseStyle.copyWith(fontStyle: FontStyle.italic),
        ),
      );
      return;
    }

    if (tag == 'code') {
      spans.add(
        TextSpan(
          text: node.text,
          style: baseStyle.copyWith(
            fontFamily: 'monospace',
            backgroundColor: Colors.white.withValues(alpha: 0.08),
          ),
        ),
      );
      return;
    }

    for (final child in node.nodes) {
      walk(child, insideParagraph: insideParagraph);
    }
  }

  for (final node in fragment.nodes) {
    walk(node);
  }

  if (spans.isEmpty && html.trim().isNotEmpty) {
    final plain = sanitizeLinks ? LinkSanitizer.sanitizeText(html) : html;
    spans.add(TextSpan(text: plain, style: baseStyle));
  }

  return spans;
}

String _extractVisibleText(dom.Node node) {
  if (node is dom.Text) return node.text;
  if (node is dom.Element) {
    if (node.classes.contains('invisible')) return '';
    final buffer = StringBuffer();
    for (final child in node.nodes) {
      buffer.write(_extractVisibleText(child));
    }
    if (node.classes.contains('ellipsis')) {
      buffer.write('…');
    }
    return buffer.toString();
  }
  return '';
}

/// Default character threshold above which a post is collapsed to a preview.
const int kLongPostCharThreshold = 500;

/// Default number of leading paragraphs displayed for a collapsed long post.
const int kLongPostPreviewParagraphs = 2;

/// Result of preparing rich-text spans with optional long-post collapsing.
class LongPostTruncationResult {
  const LongPostTruncationResult({
    required this.spans,
    required this.isTruncated,
  });

  final List<InlineSpan> spans;
  final bool isTruncated;
}

/// Collapses [spans] when the visible text exceeds [charThreshold] characters.
///
/// When the post has more than [maxParagraphs] paragraphs (delimited by `<p>`
/// boundaries or blank lines), returns the first [maxParagraphs] paragraphs.
/// When a long post has [maxParagraphs] or fewer paragraphs (e.g. a single
/// long wall of text), truncates near [charThreshold] on a word boundary with
/// an ellipsis so that every post over [charThreshold] symbols collapses.
LongPostTruncationResult truncateSpansForPreview({
  required List<InlineSpan> spans,
  required TextStyle baseStyle,
  int charThreshold = kLongPostCharThreshold,
  int maxParagraphs = kLongPostPreviewParagraphs,
}) {
  if (spans.isEmpty || charThreshold <= 0 || maxParagraphs <= 0) {
    return LongPostTruncationResult(spans: spans, isTruncated: false);
  }

  final totalChars = _visibleCharCount(spans);
  if (totalChars <= charThreshold) {
    return LongPostTruncationResult(spans: spans, isTruncated: false);
  }

  final paragraphs = _splitSpansIntoParagraphs(spans, baseStyle);
  if (paragraphs.length > maxParagraphs) {
    final preview = <InlineSpan>[];
    for (var i = 0; i < maxParagraphs; i++) {
      if (i > 0) {
        preview.add(TextSpan(text: '\n\n', style: baseStyle));
      }
      preview.addAll(paragraphs[i]);
    }
    return LongPostTruncationResult(spans: preview, isTruncated: true);
  }

  // Fallback for long posts with <= maxParagraphs paragraphs (e.g. a single
  // long paragraph): truncate around charThreshold at a word boundary.
  final truncated = _truncateSpansByChars(
    spans,
    charThreshold: charThreshold,
    baseStyle: baseStyle,
  );
  return LongPostTruncationResult(spans: truncated, isTruncated: true);
}

/// Collapses plain text (e.g. decrypted E2EE messages) using the same rules as
/// [truncateSpansForPreview].
({String text, bool isTruncated}) truncatePlainTextForPreview({
  required String text,
  int charThreshold = kLongPostCharThreshold,
  int maxParagraphs = kLongPostPreviewParagraphs,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty ||
      charThreshold <= 0 ||
      maxParagraphs <= 0 ||
      trimmed.length <= charThreshold) {
    return (text: text, isTruncated: false);
  }

  final paragraphs = trimmed
      .split(RegExp(r'\r?\n\s*\r?\n'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();

  if (paragraphs.length > maxParagraphs) {
    return (
      text: paragraphs.take(maxParagraphs).join('\n\n'),
      isTruncated: true,
    );
  }

  final cut = _findWordBoundaryCut(trimmed, charThreshold);
  return (text: '${trimmed.substring(0, cut).trimRight()}…', isTruncated: true);
}

int _visibleCharCount(List<InlineSpan> spans) {
  final buffer = StringBuffer();
  for (final span in spans) {
    if (span is TextSpan && span.text != null) {
      buffer.write(span.text);
    }
  }
  return buffer.toString().trim().length;
}

List<List<TextSpan>> _splitSpansIntoParagraphs(
  List<InlineSpan> spans,
  TextStyle baseStyle,
) {
  final paragraphs = <List<TextSpan>>[];
  var current = <TextSpan>[];
  var consecutiveNewlines = 0;

  void pushContent(TextSpan token) {
    final text = token.text ?? '';
    if (text.isEmpty) return;

    // Ignore pure horizontal whitespace sitting directly between paragraph
    // breaks (e.g. pretty-printed HTML between `</p>` and `<p>`).
    if (consecutiveNewlines >= 1 && text.trim().isEmpty) {
      return;
    }

    if (consecutiveNewlines >= 2) {
      if (current.isNotEmpty) {
        paragraphs.add(current);
        current = <TextSpan>[];
      }
    } else if (consecutiveNewlines == 1) {
      if (current.isNotEmpty) {
        current.add(TextSpan(text: '\n', style: baseStyle));
      }
    }
    consecutiveNewlines = 0;
    current.add(token);
  }

  for (final span in spans) {
    if (span is! TextSpan) continue;
    final raw = span.text;
    if (raw == null || raw.isEmpty) continue;
    final normalized = raw.replaceAll('\r\n', '\n');
    final parts = normalized.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        consecutiveNewlines++;
      }
      final part = parts[i];
      if (part.isNotEmpty) {
        pushContent(
          TextSpan(text: part, style: span.style, recognizer: span.recognizer),
        );
      }
    }
  }

  if (current.isNotEmpty) {
    paragraphs.add(current);
  }
  return paragraphs;
}

List<InlineSpan> _truncateSpansByChars(
  List<InlineSpan> spans, {
  required int charThreshold,
  required TextStyle baseStyle,
}) {
  final result = <InlineSpan>[];
  var remaining = charThreshold;

  for (final span in spans) {
    if (remaining <= 0) break;
    if (span is! TextSpan) continue;
    final text = span.text ?? '';
    if (text.isEmpty) continue;

    if (text.length <= remaining) {
      result.add(span);
      remaining -= text.length;
    } else {
      final cut = _findWordBoundaryCut(text, remaining);
      final slice = text.substring(0, cut).trimRight();
      if (slice.isNotEmpty) {
        result.add(
          TextSpan(text: slice, style: span.style, recognizer: span.recognizer),
        );
      }
      remaining = 0;
    }
  }

  // Trim trailing whitespace on the last span before appending the ellipsis.
  while (result.isNotEmpty) {
    final last = result.last;
    if (last is TextSpan) {
      final trimmed = (last.text ?? '').trimRight();
      if (trimmed.isEmpty) {
        result.removeLast();
        continue;
      }
      result[result.length - 1] = TextSpan(
        text: trimmed,
        style: last.style,
        recognizer: last.recognizer,
      );
    }
    break;
  }

  result.add(TextSpan(text: '…', style: baseStyle));
  return result;
}

int _findWordBoundaryCut(String text, int maxLen) {
  if (text.length <= maxLen) return text.length;
  final minBoundary = (maxLen * 0.7).floor();
  for (var i = maxLen; i >= minBoundary; i--) {
    final ch = text.codeUnitAt(i);
    if (ch == 0x20 || ch == 0x0A || ch == 0x09) {
      return i;
    }
  }
  return maxLen;
}

/// Strips HTML tags to produce a plain-text snippet (used for collapsed previews).
String htmlToPlainText(String html) {
  final fragment = html_parser.parseFragment(html);
  final buffer = StringBuffer();
  void walk(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.text);
    } else if (node is dom.Element) {
      if (node.classes.contains('invisible')) return;
      if (node.localName == 'br') {
        buffer.write(' ');
        return;
      }
      if (node.localName == 'p' && buffer.isNotEmpty) {
        buffer.write(' ');
      }
      for (final child in node.nodes) {
        walk(child);
      }
    }
  }

  for (final node in fragment.nodes) {
    walk(node);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
