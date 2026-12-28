import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/core/link_sanitizer.dart';

void main() {
  group('LinkSanitizer', () {
    test('strips utm_*, fbclid, gclid, yclid, si, igsh, ref and keeps real params', () {
      const dirty =
          'https://habr.com/ru/articles/428469/?utm_source=mastodon&utm_medium=social&fbclid=abc&gclid=def&yclid=ghi&si=jkl&igsh=mno&ref=feed&page=2#comments';
      expect(
        LinkSanitizer.sanitizeUrl(dirty),
        'https://habr.com/ru/articles/428469/?page=2#comments',
      );
    });

    test(
      'removes trailing question mark when all query params are stripped',
      () {
        const dirty =
            'https://youtu.be/dQw4w9WgXcQ?si=tracking123&feature=shared';
        expect(
          LinkSanitizer.sanitizeUrl(dirty),
          'https://youtu.be/dQw4w9WgXcQ',
        );
      },
    );

    test('leaves clean URLs untouched', () {
      const clean = 'https://amic.oeditus.com/v1/search?q=elixir&limit=10';
      expect(LinkSanitizer.sanitizeUrl(clean), clean);
    });

    test('sanitizes multiple URLs in post text while preserving punctuation', () {
      const text =
          'Check https://example.com/a?utm_campaign=x&fbclid=1, and (https://example.org/b?ref=home&id=42).';
      expect(
        LinkSanitizer.sanitizeText(text),
        'Check https://example.com/a, and (https://example.org/b?id=42).',
      );
    });
  });
}
