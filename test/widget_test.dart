import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/services/clipboard_image_service.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/thread_tree_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('ThreadTreeView collapses and expands nested reply branches', (
    tester,
  ) async {
    final sample = AppState.buildSampleThread();
    final tree = buildThreadTree(
      focalStatus: sample.focal,
      context: sample.context,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: Scaffold(body: ThreadTreeView(tree: tree, sanitizeLinks: true)),
      ),
    );

    // Both top-level reply and nested child are initially visible.
    expect(find.text('Rachel Levieva'), findsWidgets);
    expect(find.text('Aleksei Matiushkin'), findsOneWidget);

    // Tap collapse chevron on s_r1 (Rachel Levieva's root reply).
    await tester.tap(find.byKey(const Key('collapse_toggle_s_r1')));
    await tester.pumpAndSettle();

    // Child replies are hidden and banner shows hidden reply count.
    expect(find.text('Aleksei Matiushkin'), findsNothing);
    expect(find.text('4 hidden replies — tap to expand'), findsOneWidget);

    // Tap the banner to expand again.
    await tester.tap(find.text('4 hidden replies — tap to expand'));
    await tester.pumpAndSettle();

    expect(find.text('Aleksei Matiushkin'), findsOneWidget);
  });

  testWidgets(
    'SettingsScreen exposes spartan privacy and appearance controls with B&W thread lines default',
    (tester) async {
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: SettingsScreen(appState: appState),
        ),
      );

      expect(find.byType(SwitchListTile), findsNWidgets(2));
      expect(find.text('Sanitize links'), findsOneWidget);
      expect(find.text('Strip EXIF from uploaded photos'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);
      expect(find.text('Main color'), findsOneWidget);
      expect(find.text('Thread lines'), findsOneWidget);

      expect(appState.settings.sanitizeLinks, isTrue);
      expect(appState.settings.stripExif, isTrue);
      expect(appState.settings.themeMode, AppThemeMode.dark);
      expect(appState.settings.threadLineStyle, ThreadLineStyle.monochrome);

      await tester.tap(find.byKey(const Key('setting_sanitize_links')));
      await tester.pumpAndSettle();
      expect(appState.settings.sanitizeLinks, isFalse);

      await tester.tap(find.byKey(const Key('setting_strip_exif')));
      await tester.pumpAndSettle();
      expect(appState.settings.stripExif, isFalse);

      // Switch theme to Light, main color to Cobalt, thread lines to Colored & None.
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(appState.settings.themeMode, AppThemeMode.light);

      await tester.tap(find.byKey(const Key('setting_accent_cobalt')));
      await tester.pumpAndSettle();
      expect(appState.settings.accentColorValue, 0xFF4CA6D9);

      await tester.tap(find.text('Colored'));
      await tester.pumpAndSettle();
      expect(appState.settings.threadLineStyle, ThreadLineStyle.colored);

      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();
      expect(appState.settings.threadLineStyle, ThreadLineStyle.none);
    },
  );

  test('AppState supports adding, switching, and removing accounts from empty storage', () async {
    final appState = AppState();
    await appState.init();
    expect(appState.accounts, isEmpty);

    const a1 = Account(
      id: 'mastodon:alice@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'alice',
      acct: 'alice@mastodon.social',
      displayName: 'Alice',
      accessToken: 'tok1',
    );
    const a2 = Account(
      id: 'amic:alice@amic.oeditus.com',
      kind: ServerKind.amic,
      instanceUrl: 'https://amic.oeditus.com',
      username: 'alice',
      acct: '@alice@amic.oeditus.com',
      displayName: 'Alice (Amic)',
      sessionCookie: 'amic_session=abc',
    );

    await appState.addOrUpdateAccount(a1);
    await appState.addOrUpdateAccount(a2);
    expect(appState.accounts.length, 2);
    expect(appState.activeAccount?.id, a2.id);

    await appState.switchAccount(a1.id);
    expect(appState.activeAccount?.id, a1.id);

    await appState.removeAccount(a1.id);
    expect(appState.accounts.length, 1);
    expect(appState.activeAccount?.id, a2.id);
  });

  test(
    'AppState settings setters are no-ops when the value is unchanged',
    () async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      var notifications = 0;
      appState.addListener(() => notifications++);

      // Writing the value it already holds must not notify or hit disk.
      await appState.setSanitizeLinks(appState.settings.sanitizeLinks);
      await appState.setStripExif(appState.settings.stripExif);
      await appState.setThemeMode(appState.settings.themeMode);
      await appState.setAccentColor(appState.settings.accentColorValue);
      await appState.setThreadLineStyle(appState.settings.threadLineStyle);
      await appState.setTranslationMode(appState.settings.translationMode);
      await appState.setInterfaceLanguage(appState.settings.interfaceLanguage);
      await appState.setShowRepliesInFeed(appState.settings.showRepliesInFeed);
      expect(notifications, 0);

      // A real change notifies exactly once.
      await appState.setSanitizeLinks(!appState.settings.sanitizeLinks);
      expect(notifications, 1);

      // Setting it back notifies again.
      await appState.setSanitizeLinks(!appState.settings.sanitizeLinks);
      expect(notifications, 2);
    },
  );

  test('Account.copyWith can clear nullable credential fields', () {
    const account = Account(
      id: 'mastodon:alice@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'alice',
      acct: 'alice@mastodon.social',
      displayName: 'Alice',
      accessToken: 'tok',
      sessionCookie: 'amic_session=abc',
      csrfToken: 'csrf',
    );

    // Passing null keeps the existing value (the standard copyWith contract).
    expect(account.copyWith(displayName: 'Alicia').accessToken, 'tok');

    // Explicit clear flags are the only way to null them out.
    final cleared = account.copyWith(
      clearAccessToken: true,
      clearSessionCookie: true,
      clearCsrfToken: true,
    );
    expect(cleared.accessToken, isNull);
    expect(cleared.sessionCookie, isNull);
    expect(cleared.csrfToken, isNull);
    // Non-cleared fields are untouched.
    expect(cleared.displayName, 'Alice');
  });

  testWidgets('ComposeScreen pastes image from clipboard and strips EXIF', (
    tester,
  ) async {
    final appState = AppState();
    await appState.init();

    final jpegWithExif = Uint8List.fromList([
      0xFF, 0xD8,
      0xFF, 0xE1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // 10B APP1
      0xFF, 0xDA, 0x00, 0x04, 0x11, 0x22,
      0xFF, 0xD9,
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: ComposeScreen(
          appState: appState,
          readClipboardImage: () async => ClipboardImage(
            bytes: jpegWithExif,
            filename: 'clipboard_test.jpg',
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('compose_paste_image')));
    await tester.pumpAndSettle();

    expect(find.text('clipboard_test.jpg (-10B EXIF)'), findsOneWidget);
  });

  testWidgets(
    'ComposeScreen remembers last chosen visibility across restarts',
    (tester) async {
      final appState = AppState();
      await appState.init();
      expect(appState.settings.lastPostVisibility, 'public');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ComposeScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      // Default visibility is Public.
      expect(find.text('Public'), findsOneWidget);

      // Open modern visibility menu and pick Unlisted.
      await tester.tap(find.byKey(const Key('compose_visibility_picker')));
      await tester.pumpAndSettle();
      expect(find.text('Public, hidden from discovery feeds'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('compose_visibility_option_unlisted')),
      );
      await tester.pumpAndSettle();

      expect(appState.settings.lastPostVisibility, 'unlisted');
      expect(find.text('Unlisted'), findsOneWidget);

      // Simulate a fresh AppState loaded from SharedPreferences.
      final reloaded = AppState();
      await reloaded.init();
      expect(reloaded.settings.lastPostVisibility, 'unlisted');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ComposeScreen(appState: reloaded),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unlisted'), findsOneWidget);
    },
  );

  testWidgets(
    'ComposeScreen shows link sanitization warning, CW input, and hides Mastodon controls for Amic',
    (tester) async {
      final appState = AppState();
      await appState.init();

      const readOnly = Account(
        id: 'mastodon:guest@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'guest',
        acct: 'guest@mastodon.social',
        displayName: 'Guest',
        isReadOnly: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ComposeScreen(appState: appState, account: readOnly),
        ),
      );
      await tester.pumpAndSettle();

      // Typing a URL with tracking params shows the sanitization notice.
      await tester.enterText(
        find.byType(TextField).first,
        'Check https://example.com/?utm_source=x',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Tracking parameters will be stripped before publishing.'),
        findsOneWidget,
      );

      // Tapping Content warning reveals the CW field.
      await tester.tap(find.byTooltip('Content warning'));
      await tester.pumpAndSettle();
      expect(find.text('Content warning'), findsOneWidget);

      // Publishing as read-only shows an error without crashing.
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(
        find.text('Sign in to a Mastodon, Lemmy, or Amic account to publish.'),
        findsOneWidget,
      );

      // Amic account hides Mastodon-only toolbar (visibility, schedule, photos).
      const amicAcc = Account(
        id: 'amic:alice@amic.oeditus.com',
        kind: ServerKind.amic,
        instanceUrl: 'https://amic.oeditus.com',
        username: 'alice',
        acct: '@alice@amic.oeditus.com',
        displayName: 'Alice',
        sessionCookie: 'amic_session=abc',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ComposeScreen(appState: appState, account: amicAcc),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New Amic Note'), findsOneWidget);
      expect(find.byKey(const Key('compose_visibility_picker')), findsNothing);
      expect(find.byKey(const Key('compose_schedule_button')), findsNothing);
    },
  );
}
