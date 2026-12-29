import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/profile_screen.dart';
import 'package:mammoth/screens/tools_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const primaryAccount = Account(
    id: 'mastodon:me@mastodon.social',
    kind: ServerKind.mastodon,
    instanceUrl: 'https://mastodon.social',
    username: 'me',
    acct: 'me@mastodon.social',
    displayName: 'Me',
    accessToken: 'tok-1',
  );

  const secondaryAccount = Account(
    id: 'mastodon:sec@infosec.exchange',
    kind: ServerKind.mastodon,
    instanceUrl: 'https://infosec.exchange',
    username: 'sec',
    acct: 'sec@infosec.exchange',
    displayName: 'Sec',
    accessToken: 'tok-2',
  );

  testWidgets('PostBody collapses warn-filtered posts and reveals on tap', (
    tester,
  ) async {
    final status = Status.fromMastodonJson({
      'id': 'f1',
      'uri': 'https://mastodon.social/statuses/f1',
      'url': 'https://mastodon.social/@bob/f1',
      'content': '<p>Secret spoiler text</p>',
      'created_at': '2026-12-28T10:00:00Z',
      'account': {
        'id': '1',
        'username': 'bob',
        'acct': 'bob',
        'display_name': 'Bob',
      },
      'filtered': [
        {
          'filter': {
            'id': 'flt_1',
            'title': 'Movie spoilers',
            'filter_action': 'warn',
          },
        },
      ],
    });

    expect(status.isHiddenByFilter, isFalse);
    expect(status.filterWarningTitle, 'Movie spoilers');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: Scaffold(body: PostBody(status: status, sanitizeLinks: true)),
      ),
    );

    expect(find.text('Filtered: Movie spoilers'), findsOneWidget);
    expect(find.textContaining('Secret spoiler text'), findsNothing);

    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Secret spoiler text'), findsOneWidget);
  });

  test('Status.isHiddenByFilter is true for hide action filters', () {
    final hidden = Status.fromMastodonJson({
      'id': 'f2',
      'uri': 'https://mastodon.social/statuses/f2',
      'url': 'https://mastodon.social/@bob/f2',
      'content': '<p>Blocked topic</p>',
      'created_at': '2026-12-28T10:00:00Z',
      'account': {
        'id': '1',
        'username': 'bob',
        'acct': 'bob',
        'display_name': 'Bob',
      },
      'filtered': [
        {
          'filter': {
            'id': 'flt_2',
            'title': 'Crypto spam',
            'filter_action': 'hide',
          },
        },
      ],
    });
    expect(hidden.isHiddenByFilter, isTrue);
  });

  testWidgets(
    'ToolsScreen Server tab opens FiltersScreen and supports creating & deleting stop-word filters',
    (tester) async {
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(primaryAccount);

      final filters = <Map<String, dynamic>>[
        {
          'id': 'flt_1',
          'title': 'Politics',
          'context': ['home', 'public'],
          'filter_action': 'warn',
          'keywords': [
            {'id': 'kw_1', 'keyword': 'election', 'whole_word': true},
          ],
        },
      ];

      MastodonClient mockFactory(Account account) => MastodonClient(
        instanceUrl: account.instanceUrl,
        accessToken: account.accessToken,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v2/filters' &&
              request.method == 'GET') {
            return http.Response(jsonEncode(filters), 200);
          }
          if (request.url.path == '/api/v2/filters' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final created = {
              'id': 'flt_2',
              'title': body['title'],
              'context': body['context'],
              'filter_action': body['filter_action'],
              'keywords': [
                for (final k in (body['keywords_attributes'] as List? ?? []))
                  {
                    'id': 'kw_new',
                    'keyword': k['keyword'],
                    'whole_word': k['whole_word'],
                  },
              ],
            };
            filters.add(created);
            return http.Response(jsonEncode(created), 200);
          }
          if (request.url.path == '/api/v2/filters/flt_1' &&
              request.method == 'DELETE') {
            filters.removeWhere((f) => f['id'] == 'flt_1');
            return http.Response('{}', 200);
          }
          return http.Response('[]', 200);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: ToolsScreen(appState: appState, clientFactory: mockFactory),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Server tab and open Filters.
      await tester.tap(find.byKey(const Key('tools_tab_server')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tool_card_filters')), findsOneWidget);
      expect(find.byKey(const Key('tool_card_lists')), findsOneWidget);
      expect(find.byKey(const Key('tool_card_hashtags')), findsOneWidget);
      expect(find.byKey(const Key('tool_card_moderation')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tool_card_filters')));
      await tester.pumpAndSettle();

      expect(find.text('Politics'), findsOneWidget);
      expect(find.text('election'), findsOneWidget);

      // Add a new stop-word filter.
      await tester.tap(find.byKey(const Key('filters_add_button')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('filter_title_input')),
        'Crypto',
      );
      await tester.enterText(
        find.byKey(const Key('filter_keyword_input')),
        'airdrop',
      );
      await tester.tap(find.byKey(const Key('filter_keyword_add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('filter_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('Crypto'), findsOneWidget);
      expect(find.text('airdrop'), findsOneWidget);

      // Delete the first filter.
      await tester.tap(find.byKey(const Key('filter_delete_flt_1')));
      await tester.pumpAndSettle();

      expect(find.text('Politics'), findsNothing);
    },
  );

  testWidgets(
    'ProfileScreen shows multi-server mute/block status and allows moderating across servers',
    (tester) async {
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(primaryAccount, setActive: true);
      await appState.addOrUpdateAccount(secondaryAccount, setActive: false);

      var primaryMuted = false;
      var secondaryBlocked = true;

      final primaryHttp = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/accounts/42') {
          return http.Response(
            jsonEncode({
              'id': '42',
              'username': 'troll',
              'acct': 'troll',
              'display_name': 'Loud Account',
              'url': 'https://mastodon.social/@troll',
            }),
            200,
          );
        }
        if (path == '/api/v1/accounts/relationships') {
          return http.Response(
            jsonEncode([
              {
                'id': '42',
                'following': false,
                'muting': primaryMuted,
                'blocking': false,
              },
            ]),
            200,
          );
        }
        if (path == '/api/v1/accounts/42/mute') {
          primaryMuted = true;
          return http.Response(
            jsonEncode({
              'id': '42',
              'following': false,
              'muting': true,
              'blocking': false,
            }),
            200,
          );
        }
        if (path == '/api/v1/accounts/42/statuses') {
          return http.Response('[]', 200);
        }
        return http.Response('[]', 200);
      });

      final secondaryHttp = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/accounts/lookup') {
          return http.Response(
            jsonEncode({
              'id': '99',
              'username': 'troll',
              'acct': 'troll@mastodon.social',
              'display_name': 'Loud Account',
              'url': 'https://mastodon.social/@troll',
            }),
            200,
          );
        }
        if (path == '/api/v1/accounts/relationships') {
          return http.Response(
            jsonEncode([
              {
                'id': '99',
                'following': false,
                'muting': false,
                'blocking': secondaryBlocked,
              },
            ]),
            200,
          );
        }
        if (path == '/api/v1/accounts/99/unblock') {
          secondaryBlocked = false;
          return http.Response(
            jsonEncode({
              'id': '99',
              'following': false,
              'muting': false,
              'blocking': false,
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: ProfileScreen(
            appState: appState,
            viewerAccount: primaryAccount,
            initialAccount: const StatusAccount(
              id: '42',
              username: 'troll',
              acct: 'troll',
              displayName: 'Loud Account',
              url: 'https://mastodon.social/@troll',
            ),
            clientFactory: (account) => MastodonClient(
              instanceUrl: account.instanceUrl,
              accessToken: account.accessToken,
              httpClient: account.id == primaryAccount.id
                  ? primaryHttp
                  : secondaryHttp,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Secondary server's Blocked status is displayed right in the profile header.
      expect(find.byKey(const Key('profile_moderation_status')), findsOneWidget);
      expect(find.text('Blocked'), findsOneWidget);

      // Open multi-server moderation dialog and mute on primary server.
      await tester.tap(find.byKey(const Key('profile_moderate_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile_mod_mute_button')));
      await tester.pumpAndSettle();

      expect(primaryMuted, isTrue);
      expect(find.text('Muted'), findsOneWidget);
      expect(find.text('Blocked'), findsOneWidget);
    },
  );
}
