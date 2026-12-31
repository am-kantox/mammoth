import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/screens/compose_screen.dart';
import 'package:mammoth/screens/search_screen.dart';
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
}
