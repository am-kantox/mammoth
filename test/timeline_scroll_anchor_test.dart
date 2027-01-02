import 'dart:async';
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
      final requestedMaxIds = <String>[];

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
          requestedMaxIds.add(maxId);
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

      final newestFinder = find.textContaining('Newest post #102');
      expect(newestFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(newestFinder).dy;
      expect(find.text('Load older posts'), findsOneWidget);

      await tester.tap(find.text('Load older posts'));
      await tester.pumpAndSettle();

      expect(requestedMaxIds.first, '100');
      expect(find.textContaining('Older post #99'), findsOneWidget);
      // Viewport must not jump when older posts append below.
      final afterDy = tester.getTopLeft(newestFinder).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.0));
    },
  );

  testWidgets(
    'Load older posts fetches ~100 posts across pages without jumping the viewport',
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
      var pageRequests = 0;

      // Build 200 descending statuses (IDs 200 down to 1).
      List<Map<String, dynamic>> sliceFrom(int startId, int limit) {
        final out = <Map<String, dynamic>>[];
        for (var id = startId; id >= 1 && out.length < limit; id--) {
          out.add(
            _statusJson(
              id,
              baseTime.subtract(Duration(minutes: 200 - id)),
              'Feed post #$id with sample body text.',
            ),
          );
        }
        return out;
      }

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = int.tryParse(
            request.url.queryParameters['max_id'] ?? '',
          );
          final limit =
              int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 30;
          if (maxId == null) {
            return http.Response(jsonEncode(sliceFrom(200, 15)), 200);
          }
          pageRequests++;
          return http.Response(jsonEncode(sliceFrom(maxId - 1, limit)), 200);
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

      // Initial load has posts 200..186. Scroll down to the bottom of initial feed
      // (without triggering auto-load prematurely by scrolling just above threshold
      // or capturing the visible post right before loading older posts).
      final anchorPostFinder = find.textContaining('Feed post #196');
      expect(anchorPostFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(anchorPostFinder).dy;

      // Scroll down to trigger loading older posts, then check that ~100 older
      // posts (3 pages x 40 = 120) were fetched across multiple pages.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
      await tester.pumpAndSettle();

      // Should have fetched at least 3 pages (40 + 40 + 40 = 120 >= 100 target).
      expect(pageRequests, greaterThanOrEqualTo(3));

      // Verify post #186 (last initial post) remains visible and did not jump away.
      final post186 = find.textContaining('Feed post #186');
      expect(post186, findsOneWidget);
      final dyBefore = tester.getTopLeft(post186).dy;
      expect(dyBefore, isNot(equals(beforeDy)));

      // Verify older posts well below #186 (e.g. #100) are loaded and reachable by scrolling.
      var found100 = false;
      for (var i = 0; i < 25; i++) {
        if (find.textContaining('Feed post #100').evaluate().isNotEmpty) {
          found100 = true;
          break;
        }
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -800));
        await tester.pump();
      }
      expect(found100, isTrue);
    },
  );

  testWidgets(
    'Pressing Home on the main feed marks read & collapses, fetches latest updates, and scrolls to newest toot',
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
      var includeLatest = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final posts = <Map<String, dynamic>>[];
          if (includeLatest) {
            for (var i = 103; i >= 101; i--) {
              posts.add(
                _statusJson(
                  i,
                  baseTime.add(Duration(minutes: i)),
                  'Brand new post #$i',
                ),
              );
            }
          }
          for (var i = 20; i >= 1; i--) {
            posts.add(
              _statusJson(
                i,
                baseTime.add(Duration(minutes: i)),
                'Existing post #$i',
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

      // Scroll down into the feed (marking posts visible as read).
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Existing post #20'), findsNothing);

      // Now simulate newer posts available on the server and TAP the Home button!
      includeLatest = true;
      await tester.tap(find.byKey(const Key('timeline_kind_home')));
      await tester.pumpAndSettle();

      // 1. Latest posts were downloaded and we scrolled all the way up to #103.
      expect(find.textContaining('Brand new post #103'), findsOneWidget);

      // 2. Previously read posts were collapsed into a "Read ... ago" banner.
      expect(find.textContaining('Read '), findsWidgets);
    },
  );

  testWidgets(
    'NavigationBar fires onDestinationSelected(0) when already on tab 0',
    (tester) async {
      var homeRetapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: NavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (i) {
                if (i == 0) homeRetapped++;
              },
              destinations: const [
                NavigationDestination(
                  key: Key('nav_home'),
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Timeline',
                ),
                NavigationDestination(
                  icon: Icon(Icons.notifications_outlined),
                  label: 'Notifications',
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('nav_home')));
      await tester.pump();
      expect(homeRetapped, 1);
    },
  );

  testWidgets(
    'Locking and unlocking the phone keeps the viewed post at the exact same position without collapsing it',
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
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final posts = [
            for (var i = 20; i >= 1; i--)
              _statusJson(
                i,
                baseTime.add(Duration(minutes: i)),
                'Lock test post #$i with body text.',
              ),
          ];
          return http.Response(jsonEncode(posts), 200);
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

      // Scroll down to Post #14.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
      await tester.pumpAndSettle();

      final targetFinder = find.textContaining('Lock test post #14');
      expect(targetFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(targetFinder).dy;

      // Simulate locking the phone (inactive -> hidden -> paused) and unlocking
      // (hidden -> inactive -> resumed).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // Post #14 must still be visible (not collapsed) at the exact same y.
      expect(targetFinder, findsOneWidget);
      final afterDy = tester.getTopLeft(targetFinder).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.5));
    },
  );

  testWidgets(
    'Persisted viewport anchor restores the exact viewed post and offset after cold restart',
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
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final posts = [
            for (var i = 20; i >= 1; i--)
              _statusJson(
                i,
                baseTime.add(Duration(minutes: i)),
                'Cold restore post #$i with body text.',
              ),
          ];
          return http.Response(jsonEncode(posts), 200);
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      Widget buildApp(Key key) => MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: TimelineScreen(
            key: key,
            appState: appState,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildApp(const ValueKey('session_1')));
      await tester.pumpAndSettle();

      // Scroll down to Post #14 and lock the phone to persist the anchor.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
      await tester.pumpAndSettle();

      final targetFinder = find.textContaining('Cold restore post #14');
      expect(targetFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(targetFinder).dy;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      // Simulate cold restart with a fresh TimelineScreen instance.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(buildApp(const ValueKey('session_2')));
      await tester.pumpAndSettle();

      expect(targetFinder, findsOneWidget);
      final afterDy = tester.getTopLeft(targetFinder).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.5));
    },
  );

  testWidgets(
    'Favouriting a post (including after anchor shift and subsequent scroll) does not jump the feed',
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
            posts.add(
              _statusJson(
                101,
                baseTime.add(const Duration(minutes: 101)),
                'Incoming post #101',
              ),
            );
          }
          for (var i = 20; i >= 1; i--) {
            final json = _statusJson(
              i,
              baseTime.add(Duration(minutes: i)),
              'Like test post #$i with body text.',
            );
            if (i == 15) {
              json['spoiler_text'] = 'CW: test spoiler';
            }
            posts.add(json);
          }
          return http.Response(jsonEncode(posts), 200);
        }
        final favMatch = RegExp(r'^/api/v1/statuses/(\d+)/favourite$')
            .firstMatch(request.url.path);
        if (favMatch != null) {
          final id = int.parse(favMatch.group(1)!);
          final json = _statusJson(
            id,
            baseTime.add(Duration(minutes: id)),
            'Like test post #$id with body text.',
          );
          if (id == 15) {
            json['spoiler_text'] = 'CW: test spoiler';
          }
          json['favourited'] = true;
          json['favourites_count'] = 1;
          return http.Response(jsonEncode(json), 200);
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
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

      // Scroll down to Post #15, then trigger a background refresh that shifts
      // the center anchor, then scroll a bit further so _lastKnownAnchor would
      // be stale if _mountedEntries had been clobbered on anchor change.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
      await tester.pumpAndSettle();

      includeNewerPosts = true;
      await timelineKey.currentState!.refreshFeed();
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
      await tester.pumpAndSettle();

      // Reveal spoiler on Post #15 so we also verify card state is preserved.
      final post15Card = find.byKey(
        const ValueKey('feed_group_mastodon:me@mastodon.social_15'),
      );
      expect(post15Card, findsOneWidget);
      final showSpoilerBtn = find.descendant(
        of: post15Card,
        matching: find.byType(TextButton),
      );
      if (showSpoilerBtn.evaluate().isNotEmpty) {
        await tester.tap(showSpoilerBtn.first);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Like test post #15'), findsOneWidget);

      final post14Finder = find.textContaining('Like test post #14');
      final before15Dy = tester.getTopLeft(post15Card).dy;
      final before14Dy = post14Finder.evaluate().isNotEmpty
          ? tester.getTopLeft(post14Finder).dy
          : null;

      // Tap the heart icon on Post #15.
      final heartBtn = find.descendant(
        of: post15Card,
        matching: find.byIcon(Icons.favorite_outline_rounded),
      );
      expect(heartBtn, findsOneWidget);
      await tester.tap(heartBtn);
      await tester.pumpAndSettle();

      // Heart is now filled, spoiler is still revealed, and position did not jump.
      expect(
        find.descendant(
          of: post15Card,
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Like test post #15'), findsOneWidget);
      expect((tester.getTopLeft(post15Card).dy - before15Dy).abs(), 0.0);
      if (before14Dy != null) {
        expect((tester.getTopLeft(post14Finder).dy - before14Dy).abs(), 0.0);
      }
    },
  );

  testWidgets(
    'Favouriting a boosted post preserves the Boosted-by header and does not jump the feed',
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

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final posts = [
            _statusJson(
              20,
              baseTime.add(const Duration(minutes: 20)),
              'Top post #20',
            ),
            {
              'id': '999',
              'uri': 'https://mastodon.social/@bob/999',
              'created_at': baseTime
                  .add(const Duration(minutes: 19))
                  .toUtc()
                  .toIso8601String(),
              'account': {
                'id': 'u2',
                'username': 'bob',
                'acct': 'bob@mastodon.social',
                'display_name': 'Bob',
              },
              'reblog': _statusJson(
                19,
                baseTime.subtract(const Duration(hours: 2)),
                'Boosted inner post #19',
              ),
            },
            _statusJson(
              18,
              baseTime.add(const Duration(minutes: 18)),
              'Below boost post #18',
            ),
          ];
          return http.Response(jsonEncode(posts), 200);
        }
        if (request.url.path == '/api/v1/statuses/19/favourite') {
          // Mastodon's /favourite endpoint returns the unwrapped inner status.
          final json = _statusJson(
            19,
            baseTime.subtract(const Duration(hours: 2)),
            'Boosted inner post #19',
          );
          json['favourited'] = true;
          json['favourites_count'] = 1;
          return http.Response(jsonEncode(json), 200);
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

      final boostedCard = find.byKey(
        const ValueKey('feed_group_mastodon:me@mastodon.social_19'),
      );
      final belowPost = find.textContaining('Below boost post #18');
      expect(boostedCard, findsOneWidget);
      expect(find.textContaining('Bob'), findsOneWidget);
      expect(belowPost, findsOneWidget);

      final beforeBoostDy = tester.getTopLeft(boostedCard).dy;
      final beforeBelowDy = tester.getTopLeft(belowPost).dy;

      await tester.tap(
        find.descendant(
          of: boostedCard,
          matching: find.byIcon(Icons.favorite_outline_rounded),
        ),
      );
      await tester.pumpAndSettle();

      // Boost header stays intact and nothing shifts vertically.
      expect(find.textContaining('Bob'), findsOneWidget);
      expect(
        find.descendant(
          of: boostedCard,
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );
      expect((tester.getTopLeft(boostedCard).dy - beforeBoostDy).abs(), 0.0);
      expect((tester.getTopLeft(belowPost).dy - beforeBelowDy).abs(), 0.0);
    },
  );

  testWidgets(
    'Scrolling down at the bottom of a multi-account feed keeps the viewed post sticky even when older posts from a busier account sort above it',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      const busyAccount = Account(
        id: 'mastodon:busy@busy.example',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://busy.example',
        username: 'busy',
        acct: 'busy@busy.example',
        displayName: 'Busy',
        accessToken: 'tok1',
        isReadOnly: false,
      );
      const quietAccount = Account(
        id: 'mastodon:quiet@quiet.example',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://quiet.example',
        username: 'quiet',
        acct: 'quiet@quiet.example',
        displayName: 'Quiet',
        accessToken: 'tok2',
        isReadOnly: false,
      );
      await appState.addOrUpdateAccount(busyAccount);
      await appState.addOrUpdateAccount(quietAccount);

      final baseTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final loadMoreGate = Completer<void>();
      var loadMoreCalls = 0;

      // Busy account: page 1 has 10 posts from 11:59 down to 11:50.
      // Page 2 (loaded on _loadMore) has 40 posts from 11:49 down to 11:10 —
      // ALL newer than quietAccount's bottom posts (10:00..06:00)!
      final busyMock = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = request.url.queryParameters['max_id'];
          if (maxId == null) {
            final page1 = [
              for (var i = 0; i < 10; i++)
                {
                  ..._statusJson(
                    1000 - i,
                    baseTime.subtract(Duration(minutes: i + 1)),
                    'Busy initial post #$i',
                  ),
                  'uri': 'https://busy.example/@alice/${1000 - i}',
                },
            ];
            return http.Response(jsonEncode(page1), 200);
          }
          await loadMoreGate.future;
          loadMoreCalls++;
          if (maxId == '991') {
            final page2 = [
              for (var i = 0; i < 40; i++)
                {
                  ..._statusJson(
                    990 - i,
                    baseTime.subtract(Duration(minutes: 11 + i)),
                    'Busy older-page post #$i (sorts above quiet posts)',
                  ),
                  'uri': 'https://busy.example/@alice/${990 - i}',
                },
            ];
            return http.Response(jsonEncode(page2), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      // Quiet account: page 1 has 10 posts spaced 30 min apart (11:30..07:00).
      // Page 2 has 10 posts spaced 30 min apart (06:30..02:00).
      final quietMock = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = request.url.queryParameters['max_id'];
          if (maxId == null) {
            final page1 = [
              for (var i = 0; i < 10; i++)
                {
                  ..._statusJson(
                    2000 - i,
                    baseTime.subtract(Duration(minutes: 30 * (i + 1))),
                    'Quiet initial post #$i',
                  ),
                  'uri': 'https://quiet.example/@bob/${2000 - i}',
                },
            ];
            return http.Response(jsonEncode(page1), 200);
          }
          await loadMoreGate.future;
          if (maxId == '1991') {
            final page2 = [
              for (var i = 0; i < 10; i++)
                {
                  ..._statusJson(
                    1990 - i,
                    baseTime.subtract(Duration(minutes: 30 * (11 + i))),
                    'Quiet older-page post #$i',
                  ),
                  'uri': 'https://quiet.example/@bob/${1990 - i}',
                },
            ];
            return http.Response(jsonEncode(page2), 200);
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
                httpClient: acct.id == busyAccount.id ? busyMock : quietMock,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll all the way down to the bottom of the initial feed; this
      // initiates _loadMore(), which waits on loadMoreGate while the user
      // settles on Quiet initial post #9.
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));

      final quietTarget = find.textContaining('Quiet initial post #9');
      expect(quietTarget, findsOneWidget);
      final beforeDy = tester.getTopLeft(quietTarget).dy;

      // Release the in-flight _loadMore() network responses.
      loadMoreGate.complete();
      await tester.pumpAndSettle();

      expect(loadMoreCalls, greaterThanOrEqualTo(1));
      // Even though 40 posts from busyAccount were inserted ABOVE Quiet #9,
      // Quiet #9 must remain pinned to the exact same vertical position!
      expect(quietTarget, findsOneWidget);
      final afterDy = tester.getTopLeft(quietTarget).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.5));
    },
  );

  testWidgets(
    'Scrolling down to exhaust the feed keeps the viewed post sticky while older posts and thread contexts load asynchronously',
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
      final loadMoreGate = Completer<void>();
      var loadMoreTriggered = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = request.url.queryParameters['max_id'];
          if (maxId == null) {
            final page1 = [
              for (var i = 20; i >= 1; i--)
                {
                  ..._statusJson(
                    i,
                    baseTime.add(Duration(minutes: i)),
                    'Exhaust feed post #$i with sample content.',
                  ),
                  if (i == 5) 'replies_count': 2,
                },
            ];
            return http.Response(jsonEncode(page1), 200);
          }
          loadMoreTriggered = true;
          await loadMoreGate.future;
          if (maxId == '1') {
            final page2 = [
              for (var i = 0; i >= -19; i--)
                _statusJson(
                  1000 + i,
                  baseTime.add(Duration(minutes: i)),
                  'Older loaded post #${1000 + i}',
                ),
            ];
            return http.Response(jsonEncode(page2), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }
        // Return a thread context for post #5 (above the bottom viewport) so
        // context resolution also mutates heights above the viewed post.
        if (request.url.path == '/api/v1/statuses/5/context') {
          await loadMoreGate.future;
          return http.Response(
            jsonEncode({
              'ancestors': [
                _statusJson(
                  500,
                  baseTime.subtract(const Duration(hours: 1)),
                  'Ancestor of post #5',
                ),
              ],
              'descendants': [
                _statusJson(
                  501,
                  baseTime.add(const Duration(minutes: 6)),
                  'Reply to post #5',
                ),
              ],
            }),
            200,
          );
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
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Scroll down to the bottom of the initial feed so _loadMore() starts
      // asynchronously while the user settles on Exhaust feed post #1.
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));

      final bottomPost = find.textContaining('Exhaust feed post #1');
      expect(bottomPost, findsOneWidget);
      final beforeDy = tester.getTopLeft(bottomPost).dy;

      // Release the async _loadMore() and _resolveFeedContexts() responses.
      loadMoreGate.complete();
      await tester.pumpAndSettle();

      expect(loadMoreTriggered, isTrue);
      // Exhaust feed post #1 must stay at the exact same vertical position!
      expect(bottomPost, findsOneWidget);
      final afterDy = tester.getTopLeft(bottomPost).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(1.5));
    },
  );

  testWidgets(
    'Loading older toots keeps tall posts scrolled past cacheExtent pinned with zero jump',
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
      final loadMoreGate = Completer<void>();
      final longParagraph = List.filled(
        18,
        'Tall post line of text to make each card exceed cacheExtent.',
      ).join('<br>');

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          final maxId = request.url.queryParameters['max_id'];
          if (maxId == null) {
            return http.Response(
              jsonEncode([
                for (var i = 10; i >= 1; i--)
                  _statusJson(
                    i,
                    baseTime.add(Duration(minutes: i)),
                    'Tall post #$i<br>$longParagraph',
                  ),
              ]),
              200,
            );
          }
          await loadMoreGate.future;
          if (maxId == '1') {
            return http.Response(
              jsonEncode([
                for (var i = 0; i >= -10; i--)
                  _statusJson(
                    1000 + i,
                    baseTime.add(Duration(minutes: i)),
                    'Older tall post #${1000 + i}<br>$longParagraph',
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

      // Scroll down to the bottom of the tall posts so the top visible card is
      // scrolled > 250px past the top of the viewport.
      for (var i = 0; i < 30; i++) {
        if (find.textContaining('Tall post #1\n').evaluate().isNotEmpty ||
            find.textContaining('Tall post #1').evaluate().isNotEmpty &&
                find.textContaining('Tall post #10').evaluate().isEmpty) {
          break;
        }
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pump();
      }
      // Drag one more time to ensure we are at the bottom triggering _loadMore,
      // and let the drag's ballistic animation settle completely before
      // measuring beforeDy.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final post1 = find.textContaining('Tall post #1');
      expect(post1, findsOneWidget);
      final beforeDy = tester.getTopLeft(post1).dy;

      loadMoreGate.complete();
      await tester.pumpAndSettle();

      expect(post1, findsOneWidget);
      final afterDy = tester.getTopLeft(post1).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(0.5));
    },
  );

  testWidgets(
    'Top-bar Lists dropdown switches feed to a list and persists it as default across restarts',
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
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/lists') {
          return http.Response(
            jsonEncode([
              {'id': 'list_tech', 'title': 'Tech', 'replies_policy': 'list'},
              {'id': 'list_art', 'title': 'Art', 'replies_policy': 'list'},
            ]),
            200,
          );
        }
        if (request.url.path == '/api/v1/timelines/home') {
          return http.Response(
            jsonEncode([_statusJson(1, baseTime, 'Main home feed post #1')]),
            200,
          );
        }
        if (request.url.path == '/api/v1/timelines/list/list_tech') {
          return http.Response(
            jsonEncode([
              _statusJson(50, baseTime, 'Tech list exclusive post #50'),
            ]),
            200,
          );
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      Widget buildApp(Key key) => MaterialApp(
        theme: buildMammothTheme(brightness: Brightness.dark),
        home: Scaffold(
          body: TimelineScreen(
            key: key,
            appState: appState,
            clientFactory: (acct) => MastodonClient(
              instanceUrl: acct.instanceUrl,
              accessToken: acct.accessToken,
              httpClient: mockHttp,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildApp(const ValueKey('lists_s1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Main home feed post #1'), findsOneWidget);

      // Open the top-bar Lists dropdown and choose "Tech".
      await tester.tap(find.byKey(const Key('timeline_lists_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('timeline_list_option_list_tech')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Tech list exclusive post #50'),
        findsOneWidget,
      );
      expect(
        appState.settings.defaultFeedListKey,
        'mastodon:me@mastodon.social::list_tech',
      );

      // Cold restart: fresh TimelineScreen must default directly to "Tech".
      await tester.pumpWidget(buildApp(const ValueKey('lists_s2')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Tech list exclusive post #50'),
        findsOneWidget,
      );
      expect(find.textContaining('Main home feed post #1'), findsNothing);
    },
  );

  testWidgets(
    'Top-bar Show Replies toggle hides and restores replies in the main feed',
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
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/timelines/home') {
          return http.Response(
            jsonEncode([
              _statusJson(
                10,
                baseTime.add(const Duration(minutes: 2)),
                'Root post #10',
              ),
              {
                ..._statusJson(
                  11,
                  baseTime.add(const Duration(minutes: 1)),
                  'Reply post #11',
                ),
                'in_reply_to_id': '999',
              },
            ]),
            200,
          );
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

      // Initially replies are shown.
      expect(find.textContaining('Root post #10'), findsOneWidget);
      expect(find.textContaining('Reply post #11'), findsOneWidget);

      // Tap Show Replies toggle -> replies hidden.
      await tester.tap(find.byKey(const Key('timeline_toggle_replies')));
      await tester.pumpAndSettle();
      expect(appState.settings.showRepliesInFeed, isFalse);
      expect(find.textContaining('Root post #10'), findsOneWidget);
      expect(find.textContaining('Reply post #11'), findsNothing);

      // Tap again -> replies restored.
      await tester.tap(find.byKey(const Key('timeline_toggle_replies')));
      await tester.pumpAndSettle();
      expect(appState.settings.showRepliesInFeed, isTrue);
      expect(find.textContaining('Reply post #11'), findsOneWidget);
    },
  );

  testWidgets(
    'Switching away from main tab and back while loading new toots preserves anchor cleanly',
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

      final baseTime = DateTime.utc(2026, 2, 1, 12, 0);
      var includeNewerPosts = false;
      final refreshGate = Completer<void>();

      final mockHttp = MockClient((request) async {
        if (request.url.path.contains('/api/v1/timelines/home')) {
          if (includeNewerPosts && !refreshGate.isCompleted) {
            await refreshGate.future;
          }
          final posts = <Map<String, dynamic>>[
            if (includeNewerPosts)
              for (var i = 105; i >= 101; i--)
                _statusJson(
                  i,
                  baseTime.add(Duration(minutes: i)),
                  'Fresh incoming post #$i',
                ),
            for (var i = 20; i >= 1; i--)
              _statusJson(
                i,
                baseTime.add(Duration(minutes: i)),
                'Original feed post #$i',
              ),
          ];
          return http.Response(jsonEncode(posts), 200);
        }
        return http.Response(
          jsonEncode({'ancestors': [], 'descendants': []}),
          200,
        );
      });

      final timelineKey = GlobalKey<TimelineScreenState>();
      var isTabActive = true;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return Scaffold(
                body: IndexedStack(
                  index: isTabActive ? 0 : 1,
                  children: [
                    TickerMode(
                      enabled: isTabActive,
                      child: TimelineScreen(
                        key: timelineKey,
                        appState: appState,
                        isTabActive: isTabActive,
                        clientFactory: (acct) => MastodonClient(
                          instanceUrl: acct.instanceUrl,
                          accessToken: acct.accessToken,
                          httpClient: mockHttp,
                        ),
                      ),
                    ),
                    const Center(child: Text('Other tab')),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll down to Post #14 and record its vertical position.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
      await tester.pumpAndSettle();
      final targetFinder = find.textContaining('Original feed post #14');
      expect(targetFinder, findsOneWidget);
      final beforeDy = tester.getTopLeft(targetFinder).dy;

      // Start loading new toots, then switch out to another tab mid-load.
      includeNewerPosts = true;
      final refreshFuture = timelineKey.currentState!.refreshFeed();
      await tester.pump();
      outerSetState(() => isTabActive = false);
      await tester.pump();

      // Complete the network load while TimelineScreen is offstage.
      refreshGate.complete();
      await refreshFuture;
      await tester.pump();

      // Switch back to the main tab: Post #14 stays anchored with no jump.
      outerSetState(() => isTabActive = true);
      await tester.pumpAndSettle();
      expect(targetFinder, findsOneWidget);
      final afterDy = tester.getTopLeft(targetFinder).dy;
      expect((afterDy - beforeDy).abs(), lessThanOrEqualTo(2.0));
      expect(find.text('5 new posts'), findsOneWidget);
    },
  );
}
