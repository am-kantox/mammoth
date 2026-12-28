import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/screens/timeline_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

Map<String, dynamic> _statusJson(int id, DateTime createdAt, String text) => {
  'id': '$id',
  'uri': 'https://mastodon.social/@user/$id',
  'url': 'https://mastodon.social/@user/$id',
  'created_at': createdAt.toUtc().toIso8601String(),
  'content': '<p>$text</p>',
  'account': {
    'id': 'u1',
    'username': 'alice',
    'acct': 'alice@mastodon.social',
    'display_name': 'Alice',
  },
};

void main() {
  testWidgets(
    'Loading new toots keeps the currently viewed post anchored to the viewport',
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
        isReadOnly: false,
      );
      await appState.addOrUpdateAccount(account);

      final baseTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      var includeNewerPosts = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final posts = <Map<String, dynamic>>[];
          if (includeNewerPosts) {
            for (var i = 105; i >= 101; i--) {
              posts.add(
                _statusJson(
                  i,
                  baseTime.add(Duration(minutes: i)),
                  'Fresh incoming post #$i with extra body text.',
                ),
              );
            }
          }
          for (var i = 20; i >= 1; i--) {
            posts.add(
              _statusJson(
                i,
                baseTime.add(Duration(minutes: i)),
                'Original feed post #$i with body text.',
              ),
            );
          }
          return http.Response(jsonEncode(posts), 200);
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      final timelineKey = GlobalKey<TimelineScreenState>();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: TimelineScreen(
              key: timelineKey,
              appState: appState,
              clientFactory: (acct) => MastodonClient(
                instanceUrl: acct.instanceUrl,
                accessToken: acct.accessToken,
                httpClient: mockHttp,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down until Post #14 is clearly in the viewport.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
      await tester.pumpAndSettle();

      final targetFinder = find.textContaining('Original feed post #14');
      expect(targetFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(targetFinder).dy;

      // Now simulate 5 brand-new toots arriving at the top of the feed.
      includeNewerPosts = true;
      await timelineKey.currentState!.refreshFeed();
      await tester.pumpAndSettle();

      // Post #14 must stay pinned to the exact same vertical position!
      expect(targetFinder, findsOneWidget);
      final afterDy = tester.getTopLeft(targetFinder).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.5));

      // The "5 new posts" pill should appear, and tapping it scrolls up.
      final pill = find.byKey(const Key('timeline_new_posts_pill'));
      expect(pill, findsOneWidget);
      expect(find.text('5 new posts'), findsOneWidget);

      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(find.textContaining('Fresh incoming post #105'), findsOneWidget);
    },
  );
}
