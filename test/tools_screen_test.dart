import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/screens/tools_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const testAccount = Account(
    id: 'mastodon:alice@mastodon.social',
    kind: ServerKind.mastodon,
    instanceUrl: 'https://mastodon.social',
    username: 'alice',
    acct: 'alice@mastodon.social',
    displayName: 'Alice',
    accessToken: 'tok',
  );

  testWidgets('ToolsScreen loads Bookmarks and executes Fediverse Search', (
    tester,
  ) async {
    final appState = AppState();
    await appState.init();
    await appState.addOrUpdateAccount(testAccount);

    MastodonClient mockFactory(Account account) => MastodonClient(
      instanceUrl: account.instanceUrl,
      accessToken: account.accessToken,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/bookmarks') {
          return http.Response(
            jsonEncode([
              {
                'id': 'bm_1',
                'uri': 'https://mastodon.social/statuses/bm_1',
                'url': 'https://mastodon.social/@bob/bm_1',
                'content': '<p>Saved bookmark post</p>',
                'created_at': '2026-12-28T10:00:00Z',
                'bookmarked': true,
                'account': {
                  'id': 'u_bob',
                  'username': 'bob',
                  'acct': 'bob@mastodon.social',
                  'display_name': 'Bob',
                },
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v2/search') {
          expect(request.url.queryParameters['q'], 'elixir');
          return http.Response(
            jsonEncode({
              'accounts': [
                {
                  'id': 'u_jose',
                  'username': 'josevalim',
                  'acct': 'josevalim@mastodon.social',
                  'display_name': 'José Valim',
                  'url': 'https://mastodon.social/@josevalim',
                },
              ],
              'hashtags': [
                {'name': 'elixirlang'},
              ],
              'statuses': [
                {
                  'id': 'st_99',
                  'uri': 'https://mastodon.social/statuses/st_99',
                  'url': 'https://mastodon.social/@josevalim/st_99',
                  'content': '<p>Elixir 1.20 released!</p>',
                  'created_at': '2026-12-28T11:00:00Z',
                  'account': {
                    'id': 'u_jose',
                    'username': 'josevalim',
                    'acct': 'josevalim@mastodon.social',
                    'display_name': 'José Valim',
                  },
                },
              ],
            }),
            200,
          );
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

    // Bookmarks tab loads and renders saved post.
    expect(find.text('Saved bookmark post'), findsOneWidget);

    // Switch to Search tab and run a query.
    await tester.tap(find.byKey(const Key('tools_tab_search')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('tools_search_input')),
      'elixir',
    );
    await tester.tap(find.byKey(const Key('tools_search_submit')));
    await tester.pumpAndSettle();

    expect(find.text('#elixirlang'), findsOneWidget);
    expect(find.text('José Valim'), findsOneWidget);
    expect(find.text('Elixir 1.20 released!'), findsOneWidget);
  });
}
