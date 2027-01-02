import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/l10n/app_localizations.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/screens/search_screen.dart';
import 'package:mammoth/screens/thread_screen.dart';
import 'package:mammoth/screens/tools/help_screen.dart';
import 'package:mammoth/screens/tools_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

void main() {
  testWidgets(
    'ToolsScreen opens InteractiveHelpScreen and ♻ toggles settings live',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(body: ToolsScreen(appState: appState)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tools_tab_server')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tool_card_help')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tool_card_help')));
      await tester.pumpAndSettle();

      expect(find.byType(InteractiveHelpScreen), findsOneWidget);
      expect(find.text('♻'), findsWidgets);
      expect(find.text('❤'), findsNothing);

      // Toggle Show Replies via ♻ button.
      expect(appState.settings.showRepliesInFeed, isTrue);
      await tester.tap(find.byKey(const Key('help_toggle_replies')));
      await tester.pumpAndSettle();
      expect(appState.settings.showRepliesInFeed, isFalse);

      // Cycle Thread Lines via ♻ button.
      expect(appState.settings.threadLineStyle, ThreadLineStyle.monochrome);
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_toggle_thread_lines')));
      await tester.pumpAndSettle();
      expect(appState.settings.threadLineStyle, ThreadLineStyle.colored);
    },
  );

  testWidgets(
    'InteractiveHelpScreen ❓ demos work (Gesture Sandbox, Link Sanitizer, Search) and localize',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        AppLocalizationsScope(
          localizations: const AppLocalizations(Locale('ru')),
          child: MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: InteractiveHelpScreen(appState: appState),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Интерактивная справка'), findsOneWidget);
      expect(find.text('ВКЛ'), findsWidgets);

      // 1. Gesture Sandbox demo via ❓.
      await tester.tap(find.byKey(const Key('help_demo_gestures')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_sandbox_card')), findsOneWidget);

      await tester.drag(
        find.byKey(const Key('help_sandbox_card')),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_sandbox_result')), findsOneWidget);

      // Close sandbox sheet.
      Navigator.of(tester.element(find.byKey(const Key('help_sandbox_card'))))
          .pop();
      await tester.pumpAndSettle();

      // 2. Link Sanitizer live demo via ❓.
      await tester.scrollUntilVisible(
        find.byKey(const Key('help_demo_sanitize')),
        250,
      );
      await tester.ensureVisible(find.byKey(const Key('help_demo_sanitize')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_demo_sanitize')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_sanitize_demo_after')), findsOneWidget);
      expect(
        find.text('https://example.social/@alice/123?page=2'),
        findsOneWidget,
      );

      Navigator.of(
        tester.element(find.byKey(const Key('help_sanitize_demo_after'))),
      ).pop();
      await tester.pumpAndSettle();

      // 3. Visual Search screen demo via ❓.
      await tester.scrollUntilVisible(
        find.byKey(const Key('help_demo_search')),
        -250,
      );
      await tester.ensureVisible(find.byKey(const Key('help_demo_search')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('help_demo_search')));
      await tester.pumpAndSettle();
      expect(find.byType(SearchScreen), findsOneWidget);
    },
  );

  testWidgets(
    'InteractiveHelpScreen sample thread demo uses isSample: true without hitting network (no 404)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(
        const Account(
          id: 'mastodon:me@mastodon.social',
          kind: ServerKind.mastodon,
          instanceUrl: 'https://mastodon.social',
          username: 'me',
          acct: 'me@mastodon.social',
          displayName: 'Me',
          accessToken: 'tok',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: InteractiveHelpScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('help_demo_replies')));
      await tester.pumpAndSettle();

      final thread = tester.widget<ThreadScreen>(find.byType(ThreadScreen));
      expect(thread.isSample, isTrue);
      expect(find.textContaining('MastodonApiException'), findsNothing);
    },
  );

  testWidgets(
    'InteractiveHelpScreen Long Posts card cycles presets via ♻ and demos "▸ read more" via ❓',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: InteractiveHelpScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('help_card_long_posts')),
        250,
      );
      await tester.ensureVisible(find.byKey(const Key('help_card_long_posts')));
      await tester.pumpAndSettle();

      expect(find.text('500 · 2¶'), findsOneWidget);

      // Cycle preset via ♻ button: (500, 2) -> (300, 1).
      await tester.tap(find.byKey(const Key('help_toggle_long_posts')));
      await tester.pumpAndSettle();
      expect(appState.settings.longPostCharThreshold, 300);
      expect(appState.settings.longPostPreviewParagraphs, 1);
      expect(find.text('300 · 1¶'), findsOneWidget);

      // Open live interactive demo via ❓ button.
      await tester.tap(find.byKey(const Key('help_demo_long_posts')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('help_long_posts_demo_card')),
        findsOneWidget,
      );
      expect(find.text('▸ read more'), findsOneWidget);
      expect(find.textContaining('Paragraph 3:'), findsNothing);

      // Tap "▸ read more" inside the demo sheet to expand in place.
      await tester.tap(find.text('▸ read more'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Paragraph 3:'), findsOneWidget);
      expect(find.text('▸ read more'), findsNothing);
    },
  );
}
