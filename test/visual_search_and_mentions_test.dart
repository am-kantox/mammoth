import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/l10n/app_localizations.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/screens/search_screen.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

void main() {
  test('MastodonSearchFilters.buildQuery composes exact Fedi.Tips operator syntax with no spaces after colons', () {
    final now = DateTime(2026, 6, 15);
    const f1 = MastodonSearchFilters(
      keywords: 'rust lang',
      exactPhrase: true,
      authorMode: SearchAuthorMode.specificUser,
      authorHandle: 'mudasobwa@mastodon.social',
      inLibraryOnly: true,
      hasMedia: true,
      hasPoll: true,
      hasEmbed: true,
      isReply: true,
      isSensitive: true,
      languageCode: 'en',
      datePreset: SearchDatePreset.pastWeek,
    );
    expect(
      f1.buildQuery(now: now),
      '"rust lang" from:@mudasobwa@mastodon.social in:library has:media has:poll has:embed is:reply is:sensitive language:en after:2026-06-08',
    );

    final f2 = MastodonSearchFilters(
      keywords: 'cats',
      authorMode: SearchAuthorMode.me,
      datePreset: SearchDatePreset.custom,
      afterDate: DateTime(2026, 1, 1),
      beforeDate: DateTime(2026, 6, 1),
    );
    expect(
      f2.buildQuery(now: now),
      'cats from:me after:2026-01-01 before:2026-06-01',
    );

    final f3 = MastodonSearchFilters(datePreset: SearchDatePreset.today);
    expect(f3.buildQuery(now: now), 'during:2026-06-15');
  });

  test(
    'extractMentionQueryAtCursor only triggers after 2+ nickname characters',
    () {
      expect(extractMentionQueryAtCursor('@', 1), isNull);
      expect(extractMentionQueryAtCursor('@m', 2), isNull);
      expect(extractMentionQueryAtCursor('Hello @', 7), isNull);
      expect(extractMentionQueryAtCursor('Hello @m', 8), isNull);
      expect(extractMentionQueryAtCursor('user@mu', 7), isNull);

      final m1 = extractMentionQueryAtCursor('@mu', 3);
      expect(m1, isNotNull);
      expect(m1!.start, 0);
      expect(m1.end, 3);
      expect(m1.query, 'mu');

      final m2 = extractMentionQueryAtCursor('Hey @mudasobwa', 14);
      expect(m2, isNotNull);
      expect(m2!.start, 4);
      expect(m2.end, 14);
      expect(m2.query, 'mudasobwa');
    },
  );

  testWidgets(
    'VisualSearchView fills author via lookup-as-you-type and builds filtered Mastodon query',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const account = Account(
        id: 'mastodon:me@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'me',
        acct: 'me@mastodon.social',
        displayName: 'Me',
        accessToken: 'tok',
      );
      await appState.addOrUpdateAccount(account);

      String? finalSearchQuery;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v2/search') {
          final q = request.url.queryParameters['q'] ?? '';
          final type = request.url.queryParameters['type'];
          if (type == 'accounts') {
            return http.Response(
              jsonEncode({
                'accounts': [
                  {
                    'id': 'u_mu',
                    'username': 'mudasobwa',
                    'acct': 'mudasobwa@mastodon.social',
                    'display_name': 'Aleksei Matiushkin',
                  },
                ],
                'statuses': [],
                'hashtags': [],
              }),
              200,
            );
          }
          finalSearchQuery = q;
          return http.Response(
            jsonEncode({
              'accounts': [],
              'hashtags': [],
              'statuses': [
                {
                  'id': 'st_1',
                  'uri': 'https://mastodon.social/@mudasobwa/1',
                  'url': 'https://mastodon.social/@mudasobwa/1',
                  'created_at': '2026-06-01T12:00:00Z',
                  'content': '<p>Elixir photo post</p>',
                  'account': {
                    'id': 'u_mu',
                    'username': 'mudasobwa',
                    'acct': 'mudasobwa@mastodon.social',
                    'display_name': 'Aleksei Matiushkin',
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('reply_app'),
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: SearchScreen(
            appState: appState,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter keywords.
      await tester.enterText(
        find.byKey(const Key('tools_search_input')),
        'elixir',
      );
      // Pick "Specific person…" and type "mu".
      await tester.tap(find.byKey(const Key('search_author_specific')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('search_author_input')),
        'mu',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      // Select @mudasobwa@mastodon.social from lookup-as-you-type suggestions.
      expect(
        find.byKey(const Key('search_author_suggestions')),
        findsOneWidget,
      );
      await tester.tap(find.text('@mudasobwa@mastodon.social'));
      await tester.pumpAndSettle();

      // Toggle "Photos / Videos" (`has:media`).
      await tester.tap(find.byKey(const Key('search_filter_media')));
      await tester.pumpAndSettle();

      // Live query preview reflects the friendly selections.
      expect(
        find.text('elixir from:@mudasobwa@mastodon.social has:media'),
        findsOneWidget,
      );

      // Run search.
      await tester.tap(find.byKey(const Key('tools_search_submit')));
      await tester.pumpAndSettle();

      expect(
        finalSearchQuery,
        'elixir from:@mudasobwa@mastodon.social has:media',
      );
      expect(find.textContaining('Elixir photo post'), findsOneWidget);
    },
  );

  testWidgets(
    'VisualSearchView uses icon-only controls with localized tooltips and reset',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        AppLocalizationsScope(
          localizations: const AppLocalizations(Locale('ru')),
          child: MaterialApp(
            theme: buildMammothTheme(brightness: Brightness.dark),
            home: SearchScreen(appState: appState),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Icon-only scope buttons including comment_outlined for statuses.
      expect(find.byIcon(Icons.apps_rounded), findsOneWidget);
      expect(find.byIcon(Icons.comment_outlined), findsOneWidget);
      expect(find.byIcon(Icons.people_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.tag_rounded), findsOneWidget);

      // No hardcoded English filter captions remain.
      expect(find.text('Easy Search Filters'), findsNothing);
      expect(find.text('Posted by'), findsNothing);
      expect(find.text('Must include'), findsNothing);
      expect(find.text('Search Mastodon'), findsNothing);

      // Localized Russian tooltips & tip are present.
      expect(find.byTooltip('Посты'), findsOneWidget);
      expect(find.byTooltip('Опрос'), findsOneWidget);
      expect(find.textContaining('Поиск по словам'), findsOneWidget);

      // Toggling a filter reveals the reset button and clears it on tap.
      expect(find.byKey(const Key('search_clear_filters')), findsNothing);
      await tester.tap(find.byKey(const Key('search_filter_poll')));
      await tester.pumpAndSettle();
      expect(find.text('has:poll'), findsOneWidget);
      expect(find.byKey(const Key('search_clear_filters')), findsOneWidget);

      await tester.tap(find.byKey(const Key('search_clear_filters')));
      await tester.pumpAndSettle();
      expect(find.text('has:poll'), findsNothing);
      expect(find.byKey(const Key('search_clear_filters')), findsNothing);
    },
  );

  testWidgets(
    'ComposeScreen @mention autocomplete stays silent for @ and @m, then suggests on @mu',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const account = Account(
        id: 'mastodon:me@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'me',
        acct: 'me@mastodon.social',
        displayName: 'Me',
        accessToken: 'tok',
      );
      await appState.addOrUpdateAccount(account);

      final queriedTerms = <String>[];
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v2/search') {
          final q = request.url.queryParameters['q'] ?? '';
          queriedTerms.add(q);
          return http.Response(
            jsonEncode({
              'accounts': [
                {
                  'id': 'u_mu',
                  'username': 'mudasobwa',
                  'acct': 'mudasobwa@mastodon.social',
                  'display_name': 'Aleksei Matiushkin',
                },
                {
                  'id': 'u_mu2',
                  'username': 'muffin',
                  'acct': 'muffin@infosec.exchange',
                  'display_name': 'Muffin',
                },
              ],
              'statuses': [],
              'hashtags': [],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('reply_app'),
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            account: account,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = find.byKey(const Key('compose_text_field'));

      // Typing `@` -> nothing happens.
      await tester.enterText(field, 'Hi @');
      await tester.pump(const Duration(milliseconds: 250));
      expect(queriedTerms, isEmpty);
      expect(
        find.byKey(const Key('compose_mention_suggestions')),
        findsNothing,
      );

      // Typing `@m` -> still nothing happens.
      await tester.enterText(field, 'Hi @m');
      await tester.pump(const Duration(milliseconds: 250));
      expect(queriedTerms, isEmpty);
      expect(
        find.byKey(const Key('compose_mention_suggestions')),
        findsNothing,
      );

      // Typing `@mu` -> opens suggestion dropdown!
      await tester.enterText(field, 'Hi @mu');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(queriedTerms, ['mu']);
      expect(
        find.byKey(const Key('compose_mention_suggestions')),
        findsOneWidget,
      );
      expect(find.text('@mudasobwa@mastodon.social'), findsOneWidget);
      expect(find.text('@muffin@infosec.exchange'), findsOneWidget);

      // Tapping a suggestion inserts the full handle + trailing space and closes dropdown.
      await tester.tap(find.byKey(const Key('mention_suggestion_u_mu')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('compose_mention_suggestions')),
        findsNothing,
      );
      final tf = tester.widget<TextField>(field);
      expect(tf.controller!.text, 'Hi @mudasobwa@mastodon.social ');
    },
  );

  testWidgets(
    'ComposeScreen shows Posting as / Replying as account dropdown and honors persisted default visibility',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const acct1 = Account(
        id: 'mastodon:alice@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'alice',
        acct: 'alice@mastodon.social',
        displayName: 'Alice',
        accessToken: 'tok1',
      );
      const acct2 = Account(
        id: 'mastodon:bob@mastodon.ml',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.ml',
        username: 'bob',
        acct: 'bob@mastodon.ml',
        displayName: 'Bob',
        accessToken: 'tok2',
      );
      await appState.addOrUpdateAccount(acct1, setActive: true);
      await appState.addOrUpdateAccount(acct2, setActive: false);

      // 1. Change default visibility in SettingsScreen to `unlisted`.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('reply_app'),
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: SettingsScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('setting_default_visibility')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('setting_default_visibility')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unlisted').last);
      await tester.pumpAndSettle();
      expect(appState.settings.lastPostVisibility, 'unlisted');

      // 2. Open New Post ComposeScreen: defaults to active account (acct1)
      // and persisted visibility (`unlisted`), and switching to acct2 posts from acct2.
      String? postedByAccountId;
      String? postedVisibility;

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('compose_new_app'),
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: MockClient((request) async {
                if (request.url.path == '/api/v1/statuses' &&
                    request.method == 'POST') {
                  postedByAccountId = acct.id;
                  final body = jsonDecode(request.body) as Map<String, dynamic>;
                  postedVisibility = body['visibility'] as String?;
                  return http.Response(
                    jsonEncode({
                      'id': 'new_1',
                      'uri': '${acct.instanceUrl}/statuses/new_1',
                      'url': '${acct.instanceUrl}/statuses/new_1',
                      'created_at': '2026-06-01T12:00:00Z',
                      'content': '<p>Hello from Bob</p>',
                      'account': {
                        'id': 'u2',
                        'username': acct.username,
                        'acct': acct.acct,
                        'display_name': acct.displayName,
                      },
                    }),
                    200,
                  );
                }
                return http.Response('{}', 200);
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compose_account_dropdown')), findsOneWidget);
      expect(find.text('Posting as'), findsOneWidget);
      expect(find.text('@alice@mastodon.social'), findsOneWidget);

      // Switch Posting as dropdown to Bob (acct2).
      await tester.tap(find.byKey(const Key('compose_account_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .byKey(const Key('compose_account_option_mastodon:bob@mastodon.ml'))
            .last,
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('compose_text_field')),
        'Hello from Bob',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('compose_submit_button')));
      await tester.pumpAndSettle();

      expect(postedByAccountId, acct2.id);
      expect(postedVisibility, 'unlisted');

      // 3. Open Reply ComposeScreen with receiving account acct2:
      // defaults to acct2 ("Replying as") even though activeAccount is acct1.
      final incoming = Status(
        id: 'orig_99',
        uri: 'https://mastodon.ml/@carol/99',
        url: 'https://mastodon.ml/@carol/99',
        account: const StatusAccount(
          id: 'u_carol',
          username: 'carol',
          acct: 'carol@mastodon.ml',
          displayName: 'Carol',
        ),
        contentHtml: '<p>Hi Bob!</p>',
        createdAt: DateTime.utc(2026, 6, 1, 12, 0),
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('compose_reply_app'),
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: ComposeScreen(
            appState: appState,
            account: acct2,
            replyTo: incoming,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Replying as'), findsOneWidget);
      expect(find.text('@bob@mastodon.ml'), findsOneWidget);
    },
  );
}
