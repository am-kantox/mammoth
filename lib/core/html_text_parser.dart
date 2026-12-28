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
