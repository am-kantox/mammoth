import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/core/html_text_parser.dart';
import 'package:mammoth/l10n/app_localizations.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Status _makeStatus(String id, String contentHtml) {
  return Status(
    id: id,
    uri: 'https://example.social/users/alice/statuses/$id',
    url: 'https://example.social/@alice/$id',
    account: const StatusAccount(
      id: 'u1',
      username: 'alice',
      acct: 'alice@example.social',
      displayName: 'Alice',
    ),
    createdAt: DateTime.utc(2026, 12, 29, 12, 0, 0),
    contentHtml: contentHtml,
  );
}

Widget _wrapWithLocale(Widget child, {Locale locale = const Locale('en')}) {
  return AppLocalizationsScope(
    localizations: AppLocalizations(locale),
    child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  group('truncateSpansForPreview', () {
    const baseStyle = TextStyle(fontSize: 14, color: Colors.white);
    const linkStyle = TextStyle(fontSize: 14, color: Colors.green);

    test('does not truncate posts at or under charThreshold even with many paragraphs', () {
      const html = '<p>One</p><p>Two</p><p>Three</p><p>Four</p>';
      final spans = parseActivityPubHtml(
        html: html,
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: true,
      );

      final result = truncateSpansForPreview(
        spans: spans,
        baseStyle: baseStyle,
        charThreshold: 100,
        maxParagraphs: 2,
      );

      expect(result.isTruncated, isFalse);
      final combined = result.spans
          .map((s) => (s as TextSpan).text ?? '')
          .join();
      expect(combined, 'One\n\nTwo\n\nThree\n\nFour');
    });

    test('shows first M paragraphs for long multi-paragraph HTML and preserves formatting/links', () {
      String? tapped;
      final p1 =
          'First paragraph with <strong>bold</strong> and '
          '<a href="https://example.com/a?utm_source=x">link</a>. ${'a' * 120}';
      final p2 = 'Second paragraph with <em>italic</em>. ${'b' * 120}';
      final p3 = 'Third paragraph should be hidden initially. ${'c' * 120}';
      final p4 = 'Fourth paragraph also hidden.';
      final html = '<p>$p1</p>\n<p>$p2</p>\n<p>$p3</p>\n<p>$p4</p>';

      final spans = parseActivityPubHtml(
        html: html,
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: true,
        onLinkTap: (u) => tapped = u,
      );

      final result = truncateSpansForPreview(
        spans: spans,
        baseStyle: baseStyle,
        charThreshold: 200,
        maxParagraphs: 2,
      );

      expect(result.isTruncated, isTrue);
      final combined = result.spans
          .map((s) => (s as TextSpan).text ?? '')
          .join();
      expect(combined, contains('First paragraph'));
      expect(combined, contains('Second paragraph'));
      expect(combined, isNot(contains('Third paragraph')));
      expect(combined, isNot(contains('Fourth paragraph')));

      final boldSpan = result.spans.whereType<TextSpan>().firstWhere(
        (s) => s.text == 'bold',
      );
      expect(boldSpan.style?.fontWeight, FontWeight.w700);

      final linkSpan = result.spans.whereType<TextSpan>().firstWhere(
        (s) => s.recognizer != null,
      );
      (linkSpan.recognizer! as TapGestureRecognizer).onTap!();
      expect(tapped, 'https://example.com/a');
    });

    test('splits paragraphs separated by double <br> tags', () {
      final html =
          '<p>Para 1 ${'x' * 80}<br><br>'
          'Para 2 ${'y' * 80}<br><br>'
          'Para 3 ${'z' * 80}</p>';
      final spans = parseActivityPubHtml(
        html: html,
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: true,
      );

      final result = truncateSpansForPreview(
        spans: spans,
        baseStyle: baseStyle,
        charThreshold: 120,
        maxParagraphs: 2,
      );

      expect(result.isTruncated, isTrue);
      final combined = result.spans
          .map((s) => (s as TextSpan).text ?? '')
          .join();
      expect(combined, contains('Para 1'));
      expect(combined, contains('Para 2'));
      expect(combined, isNot(contains('Para 3')));
    });

    test(
      'truncates single-paragraph long posts at word boundary with ellipsis',
      () {
        final words = List.generate(40, (i) => 'word$i').join(' ');
        final html = '<p>$words</p>';
        final spans = parseActivityPubHtml(
          html: html,
          baseStyle: baseStyle,
          linkStyle: linkStyle,
          sanitizeLinks: true,
        );

        final result = truncateSpansForPreview(
          spans: spans,
          baseStyle: baseStyle,
          charThreshold: 80,
          maxParagraphs: 2,
        );

        expect(result.isTruncated, isTrue);
        final combined = result.spans
            .map((s) => (s as TextSpan).text ?? '')
            .join();
        expect(combined, endsWith('…'));
        expect(combined.length, lessThanOrEqualTo(81));
        expect(combined, isNot(contains('word39')));
      },
    );
  });

  group('PostBody long post read more', () {
    testWidgets(
      'collapses long post to first M paragraphs and opens inplace on tap',
      (tester) async {
        final status = _makeStatus(
          'long-1',
          '<p>Intro paragraph one. ${'alpha ' * 40}</p>'
              '<p>Second paragraph two. ${'beta ' * 40}</p>'
              '<p>Hidden paragraph three. ${'gamma ' * 40}</p>',
        );

        await tester.pumpWidget(
          _wrapWithLocale(
            PostBody(
              status: status,
              sanitizeLinks: true,
              longPostCharThreshold: 200,
              longPostPreviewParagraphs: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Intro paragraph one.'), findsOneWidget);
        expect(find.textContaining('Second paragraph two.'), findsOneWidget);
        expect(find.textContaining('Hidden paragraph three.'), findsNothing);
        expect(find.byKey(const Key('post_read_more_long-1')), findsOneWidget);
        expect(find.text('▸ read more'), findsOneWidget);

        await tester.tap(find.byKey(const Key('post_read_more_long-1')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Intro paragraph one.'), findsOneWidget);
        expect(find.textContaining('Second paragraph two.'), findsOneWidget);
        expect(find.textContaining('Hidden paragraph three.'), findsOneWidget);
        expect(find.byKey(const Key('post_read_more_long-1')), findsNothing);
      },
    );

    testWidgets('short posts do not show read more toggle', (tester) async {
      final status = _makeStatus(
        'short-1',
        '<p>First short</p><p>Second short</p><p>Third short</p>',
      );

      await tester.pumpWidget(
        _wrapWithLocale(
          PostBody(
            status: status,
            sanitizeLinks: true,
            longPostCharThreshold: 500,
            longPostPreviewParagraphs: 2,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Third short'), findsOneWidget);
      expect(find.byKey(const Key('post_read_more_short-1')), findsNothing);
    });

    testWidgets('tapping read more does not trigger outer card onTap', (
      tester,
    ) async {
      var outerTapped = false;
      final status = _makeStatus(
        'nested-1',
        '<p>First paragraph ${'a' * 120}</p>'
            '<p>Second paragraph ${'b' * 120}</p>'
            '<p>Third paragraph ${'c' * 120}</p>',
      );

      await tester.pumpWidget(
        _wrapWithLocale(
          InkWell(
            onTap: () => outerTapped = true,
            child: PostBody(
              status: status,
              sanitizeLinks: true,
              longPostCharThreshold: 150,
              longPostPreviewParagraphs: 2,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('post_read_more_nested-1')));
      await tester.pumpAndSettle();

      expect(outerTapped, isFalse);
      expect(find.textContaining('Third paragraph'), findsOneWidget);
    });

    testWidgets('localizes "▸ read more" across EN, RU, DE, ES, CA', (
      tester,
    ) async {
      final status = _makeStatus(
        'l10n-1',
        '<p>Paragraph 1 ${'a' * 200}</p>'
            '<p>Paragraph 2 ${'b' * 200}</p>'
            '<p>Paragraph 3 ${'c' * 200}</p>',
      );

      const expectedByLocale = {
        'en': '▸ read more',
        'ru': '▸ читать далее',
        'de': '▸ weiterlesen',
        'es': '▸ leer más',
        'ca': '▸ llegir més',
      };

      for (final entry in expectedByLocale.entries) {
        await tester.pumpWidget(
          _wrapWithLocale(
            PostBody(
              key: ValueKey(entry.key),
              status: status,
              sanitizeLinks: true,
              longPostCharThreshold: 200,
              longPostPreviewParagraphs: 2,
            ),
            locale: Locale(entry.key),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(entry.value),
          findsOneWidget,
          reason: 'Expected "${entry.value}" for locale ${entry.key}',
        );
      }
    });

    testWidgets(
      'preserves expanded state on same status id and resets on new id',
      (tester) async {
        final statusA = _makeStatus(
          'same-id',
          '<p>A1 ${'x' * 120}</p><p>A2 ${'y' * 120}</p><p>A3 hidden</p>',
        );
        final statusAUpdated = statusA.copyWith(favourited: true);
        final statusB = _makeStatus(
          'other-id',
          '<p>B1 ${'x' * 120}</p><p>B2 ${'y' * 120}</p><p>B3 hidden</p>',
        );

        await tester.pumpWidget(
          _wrapWithLocale(
            PostBody(
              status: statusA,
              sanitizeLinks: true,
              longPostCharThreshold: 150,
              longPostPreviewParagraphs: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('post_read_more_same-id')));
        await tester.pumpAndSettle();
        expect(find.textContaining('A3 hidden'), findsOneWidget);

        // Re-render with updated Status of the same ID -> stays expanded.
        await tester.pumpWidget(
          _wrapWithLocale(
            PostBody(
              status: statusAUpdated,
              sanitizeLinks: true,
              longPostCharThreshold: 150,
              longPostPreviewParagraphs: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('A3 hidden'), findsOneWidget);

        // Re-render with a different Status ID -> resets to collapsed.
        await tester.pumpWidget(
          _wrapWithLocale(
            PostBody(
              status: statusB,
              sanitizeLinks: true,
              longPostCharThreshold: 150,
              longPostPreviewParagraphs: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('B3 hidden'), findsNothing);
        expect(
          find.byKey(const Key('post_read_more_other-id')),
          findsOneWidget,
        );
      },
    );

    testWidgets('collapseLongPost: false disables collapsing', (tester) async {
      final status = _makeStatus(
        'no-collapse-1',
        '<p>P1 ${'a' * 200}</p><p>P2 ${'b' * 200}</p><p>P3 visible</p>',
      );

      await tester.pumpWidget(
        _wrapWithLocale(
          PostBody(
            status: status,
            sanitizeLinks: true,
            collapseLongPost: false,
            longPostCharThreshold: 100,
            longPostPreviewParagraphs: 2,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('P3 visible'), findsOneWidget);
      expect(
        find.byKey(const Key('post_read_more_no-collapse-1')),
        findsNothing,
      );
    });

    testWidgets(
      'PostDisplaySettingsScope propagates live N and M to PostBody',
      (tester) async {
        final status = _makeStatus(
          'scoped-1',
          '<p>Para one ${'a' * 120}</p>'
              '<p>Para two ${'b' * 120}</p>'
              '<p>Para three ${'c' * 120}</p>',
        );

        // N = 200, M = 1 -> only Para one visible.
        await tester.pumpWidget(
          _wrapWithLocale(
            PostDisplaySettingsScope(
              longPostCharThreshold: 200,
              longPostPreviewParagraphs: 1,
              child: PostBody(status: status, sanitizeLinks: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Para one'), findsOneWidget);
        expect(find.textContaining('Para two'), findsNothing);
        expect(
          find.byKey(const Key('post_read_more_scoped-1')),
          findsOneWidget,
        );

        // N = 200, M = 2 -> Para one and Para two visible, Para three hidden.
        await tester.pumpWidget(
          _wrapWithLocale(
            PostDisplaySettingsScope(
              longPostCharThreshold: 200,
              longPostPreviewParagraphs: 2,
              child: PostBody(status: status, sanitizeLinks: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Para one'), findsOneWidget);
        expect(find.textContaining('Para two'), findsOneWidget);
        expect(find.textContaining('Para three'), findsNothing);

        // N = 0 (disabled) -> all paragraphs visible, no read more toggle.
        await tester.pumpWidget(
          _wrapWithLocale(
            PostDisplaySettingsScope(
              longPostCharThreshold: 0,
              longPostPreviewParagraphs: 2,
              child: PostBody(status: status, sanitizeLinks: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Para three'), findsOneWidget);
        expect(find.byKey(const Key('post_read_more_scoped-1')), findsNothing);
      },
    );
  });

  group('Long post settings persistence & SettingsScreen', () {
    test('SpartanSettings serializes, deserializes, and clamps N and M', () {
      const defaults = SpartanSettings();
      expect(defaults.longPostCharThreshold, 500);
      expect(defaults.longPostPreviewParagraphs, 2);

      final custom = defaults.copyWith(
        longPostCharThreshold: 750,
        longPostPreviewParagraphs: 3,
      );
      final roundTrip = SpartanSettings.fromJson(custom.toJson());
      expect(roundTrip.longPostCharThreshold, 750);
      expect(roundTrip.longPostPreviewParagraphs, 3);

      final clamped = SpartanSettings.fromJson({
        'longPostCharThreshold': -25,
        'longPostPreviewParagraphs': 0,
      });
      expect(clamped.longPostCharThreshold, 0);
      expect(clamped.longPostPreviewParagraphs, 1);
    });

    testWidgets(
      'SettingsScreen configures N and M via presets and custom input',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final appState = AppState();
        await appState.init();

        await tester.pumpWidget(
          MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: SettingsScreen(appState: appState),
          ),
        );
        await tester.pumpAndSettle();

        final listFinder = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('setting_long_post_card')),
          300,
          scrollable: listFinder,
        );
        await tester.pumpAndSettle();

        // Tap 800 preset chip for N.
        await tester.tap(find.byKey(const Key('setting_long_post_chars_800')));
        await tester.pumpAndSettle();
        expect(appState.settings.longPostCharThreshold, 800);

        // Tap 3 preset chip for M.
        await tester.ensureVisible(
          find.byKey(const Key('setting_long_post_paragraphs_3')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('setting_long_post_paragraphs_3')),
        );
        await tester.pumpAndSettle();
        expect(appState.settings.longPostPreviewParagraphs, 3);

        // Enter custom N = 640 and M = 4.
        await tester.enterText(
          find.byKey(const Key('setting_long_post_chars_input')),
          '640',
        );
        await tester.enterText(
          find.byKey(const Key('setting_long_post_paragraphs_input')),
          '4',
        );
        await tester.pumpAndSettle();
        expect(appState.settings.longPostCharThreshold, 640);
        expect(appState.settings.longPostPreviewParagraphs, 4);

        // Disable collapsing by tapping Off (0) chip -> M controls hide.
        await tester.ensureVisible(
          find.byKey(const Key('setting_long_post_chars_0')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('setting_long_post_chars_0')));
        await tester.pumpAndSettle();
        expect(appState.settings.longPostCharThreshold, 0);
        expect(
          find.byKey(const Key('setting_long_post_paragraphs_input')),
          findsNothing,
        );
      },
    );
  });
}
