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

  test('parseNextMaxIdFromLinkHeader extracts max_id from rel="next" link', () {
    expect(
      parseNextMaxIdFromLinkHeader(
        '<https://mastodon.social/api/v1/timelines/home?max_id=1093820064>; rel="next", '
        '<https://mastodon.social/api/v1/timelines/home?min_id=1093820999>; rel="prev"',
      ),
      '1093820064',
    );
    expect(
      parseNextMaxIdFromLinkHeader(
        '<https://mastodon.social/api/v1/timelines/home?min_id=1093820999>; rel="prev"',
      ),
      isNull,
    );
    expect(parseNextMaxIdFromLinkHeader(null), isNull);
  });

  testWidgets(
    'Load older posts uses outer reblog timelineId / Link cursor and appends older toots',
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
      String? requestedMaxId;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = request.url.queryParameters['max_id'];
          if (maxId == null) {
            // Page 1 ends with a boost whose inner post has an ancient ID (5)
            // while its outer timeline entry ID is 100.
            final page1 = [
              _statusJson(
                102,
                baseTime.add(const Duration(minutes: 2)),
                'Newest post #102',
              ),
              {
                'id': '100',
                'uri': 'https://mastodon.social/@booster/100',
                'created_at': baseTime.toUtc().toIso8601String(),
                'account': {
                  'id': 'u2',
                  'username': 'bob',
                  'acct': 'bob@mastodon.social',
                  'display_name': 'Bob',
                },
                'reblog': _statusJson(
                  5,
                  baseTime.subtract(const Duration(days: 30)),
                  'Ancient boosted post #5',
                ),
              },
            ];
            return http.Response(jsonEncode(page1), 200);
          }
          requestedMaxId = maxId;
          if (maxId == '100') {
            return http.Response(
              jsonEncode([
                _statusJson(
                  99,
                  baseTime.subtract(const Duration(minutes: 5)),
                  'Older post #99',
                ),
              ]),
              200,
            );
          }
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: TimelineScreen(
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

      expect(find.textContaining('Newest post #102'), findsOneWidget);
      expect(find.text('Load older posts'), findsOneWidget);

      await tester.tap(find.text('Load older posts'));
      await tester.pumpAndSettle();

      expect(requestedMaxId, '100');
      expect(find.textContaining('Older post #99'), findsOneWidget);
    },
  );
}
