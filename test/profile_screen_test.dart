import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/feed_thread_group.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/screens/profile_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/feed_thread_card.dart';

void main() {
  testWidgets(
    'Tapping avatar or nickname on FeedThreadCard invokes onOpenProfile',
    (tester) async {
      const author = StatusAccount(
        id: '42',
        username: 'ada',
        acct: 'ada@mastodon.social',
        displayName: 'Ada Lovelace',
      );
      final status = Status(
        id: 's1',
        uri: 'https://mastodon.social/@ada/1',
        url: 'https://mastodon.social/@ada/1',
        account: author,
        contentHtml: '<p>Analytical Engine notes</p>',
        createdAt: DateTime.utc(2026, 1, 1),
      );
      final group = buildFeedThreadGroups(
        statuses: [status],
        contextsByStatusId: const {},
      ).first;

      StatusAccount? opened;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: FeedThreadCard(
              group: group,
              sanitizeLinks: true,
              onOpenThread: (_) {},
              onOpenProfile: (acct) => opened = acct,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ada Lovelace'));
      await tester.pump();
      expect(opened?.id, '42');
      expect(opened?.acct, 'ada@mastodon.social');
    },
  );

  testWidgets('ProfileScreen loads profile, posts, and toggles follow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final appState = AppState();
    await appState.init();

    const viewer = Account(
      id: 'mastodon:me@mastodon.social',
      kind: ServerKind.mastodon,
      instanceUrl: 'https://mastodon.social',
      username: 'me',
      acct: 'me@mastodon.social',
      displayName: 'Me',
      accessToken: 'token-123',
      isReadOnly: false,
    );
    await appState.addOrUpdateAccount(viewer);

    var following = false;
    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/accounts/42') {
        return http.Response(
          jsonEncode({
            'id': '42',
            'username': 'ada',
            'acct': 'ada@mastodon.social',
            'display_name': 'Ada Lovelace',
            'url': 'https://mastodon.social/@ada',
            'note': '<p>Mathematician &amp; first programmer.</p>',
            'followers_count': 1843,
            'following_count': 12,
            'statuses_count': 77,
            'fields': [
              {'name': 'Engine', 'value': 'Analytical'},
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/accounts/relationships') {
        return http.Response(
          jsonEncode([
            {'id': '42', 'following': following, 'followed_by': true},
          ]),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/follow') {
        following = true;
        return http.Response(
          jsonEncode({'id': '42', 'following': true, 'followed_by': true}),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/unfollow') {
        following = false;
        return http.Response(
          jsonEncode({'id': '42', 'following': false, 'followed_by': true}),
          200,
        );
      }
      if (path == '/api/v1/accounts/42/statuses') {
        return http.Response(
          jsonEncode([
            {
              'id': 'p1',
              'uri': 'https://mastodon.social/@ada/p1',
              'url': 'https://mastodon.social/@ada/p1',
              'created_at': '2026-01-01T12:00:00Z',
              'content': '<p>Hello from profile timeline!</p>',
              'account': {
                'id': '42',
                'username': 'ada',
                'acct': 'ada@mastodon.social',
                'display_name': 'Ada Lovelace',
              },
            },
          ]),
          200,
        );
      }
      return http.Response('Not found: $path', 404);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: ProfileScreen(
          appState: appState,
          viewerAccount: viewer,
          initialAccount: const StatusAccount(
            id: '42',
            username: 'ada',
            acct: 'ada@mastodon.social',
            displayName: 'Ada Lovelace',
          ),
          clientFactory: (account) => MastodonClient(
            instanceUrl: account.instanceUrl,
            accessToken: account.accessToken,
            httpClient: mockHttp,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Ada Lovelace'), findsWidgets);
    expect(find.text('@ada@mastodon.social'), findsWidgets);
    expect(find.text('1843'), findsOneWidget);
    expect(find.text('Follows you'), findsOneWidget);
    expect(find.text('Engine'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.textContaining('Hello from profile timeline!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile_follow_button')));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsWidgets);
  });
}
