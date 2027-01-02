import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/core/handle_emoji_formatter.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/screens/tools/help_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/handle_name_text.dart';
import 'package:mammoth/widgets/post_body.dart';

void main() {
  group('handle_emoji_formatter', () {
    const customEmojis = [
      CustomEmoji(
        shortcode: 'foo-bar-baz',
        url: 'https://example.social/emoji/foo.gif',
        staticUrl: 'https://example.social/emoji/foo_static.png',
      ),
      CustomEmoji(
        shortcode: 'verified',
        url: 'https://example.social/emoji/verified.png',
      ),
    ];

    test(
      'mode 1 (commonOnly) preserves Unicode emojis and raw :shortcodes:',
      () {
        const name = 'Alice 🇺🇦 🚀 :foo-bar-baz:';
        final tokens = tokenizeHandleName(
          name,
          mode: HandleEmojiMode.commonOnly,
          emojis: customEmojis,
        );
        expect(tokens, hasLength(1));
        expect((tokens.first as HandleTextToken).text, name);
      },
    );

    test('mode 2 (all, default) resolves known instance :shortcodes: to image tokens', () {
      const name = 'Alice 🇺🇦 :foo-bar-baz: & :VERIFIED: 12:34:56 :unknown:';
      final tokens = tokenizeHandleName(
        name,
        mode: HandleEmojiMode.all,
        emojis: customEmojis,
      );

      expect(tokens.whereType<HandleCustomEmojiToken>(), hasLength(2));
      final customTokens = tokens.whereType<HandleCustomEmojiToken>().toList();
      expect(customTokens[0].shortcode, 'foo-bar-baz');
      expect(
        customTokens[0].url,
        'https://example.social/emoji/foo_static.png',
      );
      expect(customTokens[1].shortcode, 'VERIFIED');
      expect(customTokens[1].url, 'https://example.social/emoji/verified.png');

      // Unknown shortcodes and timestamps remain plain text.
      final plainText = tokens
          .whereType<HandleTextToken>()
          .map((t) => t.text)
          .join();
      expect(plainText, contains('12:34:56'));
      expect(plainText, contains(':unknown:'));
    });

    test('mode 3 (spartan) replaces flags with pirate flag, common emojis with skull, instance emojis with alien', () {
      const name =
          'Алєкс 🇺🇦 🏳️‍🌈 🏴󠁧󠁢󠁳󠁣󠁴󠁿 🚩 🚀 👨‍👩‍👧‍👦 ❤️ ⭐ 1️⃣ :foo-bar-baz: 12:34:56';
      final result = formatHandleNamePlainText(
        name,
        mode: HandleEmojiMode.spartan,
      );

      expect(
        result,
        'Алєкс $kSpartanFlagEmoji $kSpartanFlagEmoji $kSpartanFlagEmoji '
        '$kSpartanFlagEmoji $kSpartanCommonEmoji $kSpartanCommonEmoji '
        '$kSpartanCommonEmoji $kSpartanCommonEmoji $kSpartanCommonEmoji '
        '$kSpartanCustomEmoji 12:34:56',
      );
    });

    test('flag and common emoji classifiers do not match normal scripts', () {
      for (final ch in ['A', 'z', '0', '9', 'Ї', 'ñ', 'ç', '·', '@', ':']) {
        expect(isFlagEmojiGrapheme(ch), isFalse, reason: 'flag: $ch');
        expect(isCommonEmojiGrapheme(ch), isFalse, reason: 'common: $ch');
      }
      expect(isFlagEmojiGrapheme('🇪🇸'), isTrue);
      expect(isFlagEmojiGrapheme('🏳️‍⚧️'), isTrue);
      expect(isCommonEmojiGrapheme('🇪🇸'), isFalse);
      expect(isCommonEmojiGrapheme('👍🏽'), isTrue);
      expect(isCommonEmojiGrapheme('♻️'), isTrue);
    });
  });

  test('SpartanSettings defaults to HandleEmojiMode.all and round-trips', () {
    const defaults = SpartanSettings();
    expect(defaults.handleEmojiMode, HandleEmojiMode.all);

    for (final mode in HandleEmojiMode.values) {
      final encoded = defaults.copyWith(handleEmojiMode: mode).toJson();
      final decoded = SpartanSettings.fromJson(encoded);
      expect(decoded.handleEmojiMode, mode);
    }
  });

  test('StatusAccount.fromMastodonJson parses custom emojis', () {
    final account = StatusAccount.fromMastodonJson({
      'id': '42',
      'username': 'alice',
      'acct': 'alice@mastodon.social',
      'display_name': 'Alice :blobcat:',
      'emojis': [
        {
          'shortcode': 'blobcat',
          'url': 'https://cdn.example/blobcat.gif',
          'static_url': 'https://cdn.example/blobcat.png',
        },
      ],
    });
    expect(account.emojis, hasLength(1));
    expect(account.emojis.first.shortcode, 'blobcat');
    expect(
      account.emojis.first.effectiveUrl,
      'https://cdn.example/blobcat.png',
    );
  });

  testWidgets('HandleNameText renders according to PostDisplaySettingsScope', (
    tester,
  ) async {
    const emojis = [
      CustomEmoji(shortcode: 'foo-bar-baz', url: 'https://cdn.example/foo.png'),
    ];

    Widget buildWithMode(HandleEmojiMode mode) => MaterialApp(
      theme: buildMammothTheme(brightness: Brightness.dark),
      home: PostDisplaySettingsScope(
        longPostCharThreshold: 500,
        longPostPreviewParagraphs: 2,
        handleEmojiMode: mode,
        child: const Scaffold(
          body: HandleNameText('Alice 🇺🇦 🚀 :foo-bar-baz:', emojis: emojis),
        ),
      ),
    );

    // Mode 1: commonOnly -> raw shortcode text, no Image widget.
    await tester.pumpWidget(buildWithMode(HandleEmojiMode.commonOnly));
    expect(find.text('Alice 🇺🇦 🚀 :foo-bar-baz:'), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    // Mode 2: all -> inline Image for :foo-bar-baz:.
    await tester.pumpWidget(buildWithMode(HandleEmojiMode.all));
    expect(find.byType(Image), findsOneWidget);

    // Mode 3: spartan -> pirate flag + skull + alien, no Image widget.
    await tester.pumpWidget(buildWithMode(HandleEmojiMode.spartan));
    expect(
      find.text(
        'Alice $kSpartanFlagEmoji $kSpartanCommonEmoji $kSpartanCustomEmoji',
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets(
    'SettingsScreen and InteractiveHelpScreen expose & cycle Emoji in handles',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();
      expect(appState.settings.handleEmojiMode, HandleEmojiMode.all);

      // 1. SettingsScreen card & live chips.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: SettingsScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('setting_handle_emoji_card')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('setting_handle_emoji_card')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('setting_handle_emoji_spartan')));
      await tester.pumpAndSettle();
      expect(appState.settings.handleEmojiMode, HandleEmojiMode.spartan);
      expect(
        find.text(
          'Alice $kSpartanFlagEmoji $kSpartanCommonEmoji $kSpartanCustomEmoji',
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('setting_handle_emoji_commonOnly')),
      );
      await tester.pumpAndSettle();
      expect(appState.settings.handleEmojiMode, HandleEmojiMode.commonOnly);

      // 2. InteractiveHelpScreen card, ♻ cycle, and ❓ demo sheet.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: InteractiveHelpScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('help_card_handle_emojis')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_card_handle_emojis')), findsOneWidget);

      // Cycling ♻: commonOnly -> all -> spartan.
      await tester.tap(find.byKey(const Key('help_toggle_handle_emojis')));
      await tester.pumpAndSettle();
      expect(appState.settings.handleEmojiMode, HandleEmojiMode.all);

      await tester.tap(find.byKey(const Key('help_toggle_handle_emojis')));
      await tester.pumpAndSettle();
      expect(appState.settings.handleEmojiMode, HandleEmojiMode.spartan);

      // Tapping ❓ opens the interactive demo bottom sheet.
      await tester.tap(find.byKey(const Key('help_demo_handle_emojis')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help_emoji_demo_preview')), findsOneWidget);
      expect(find.byKey(const Key('help_emoji_demo_all')), findsOneWidget);
    },
  );
}
