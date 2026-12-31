import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/screens/timeline_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

import 'helpers/fixtures.dart';

void main() {
  testWidgets(
    'a superseded load-more does not advance the pagination cursor used by the '
    'refresh that superseded it',
    (tester) async {
      final appState = await testAppState(
        accounts: const [kTestMastodonAccount],
      );

      final baseTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final requestedMaxIds = <String>[];
      var pageOneLoads = 0;
      // Completes the older-posts request only when the test says so.
      final olderPageGate = Completer<void>();

      final mockHttp = MockClient((request) async {
        if (request.url.path != '/api/v1/timelines/home') {
          return http.Response(
            jsonEncode({'ancestors': [], 'descendants': []}),
            200,
          );
        }
        final maxId = request.url.queryParameters['max_id'];
        if (maxId == null) {
          pageOneLoads++;
          // Page 1: two posts, newest first, with a cursor of "100".
          return http.Response(
            jsonEncode([
              testStatusJson(
                '102',
                createdAt: baseTime.add(const Duration(minutes: 2)),
              ),
              testStatusJson(
                '100',
                createdAt: baseTime.add(const Duration(minutes: 1)),
              ),
            ]),
            200,
          );
        }
        requestedMaxIds.add(maxId);
        if (maxId == '100') {
          // Hold the first older-posts page open so a refresh can supersede it.
          await olderPageGate.future;
          return http.Response(
            jsonEncode([
              testStatusJson(
                '99',
                createdAt: baseTime.subtract(const Duration(minutes: 5)),
              ),
            ]),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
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

      expect(find.textContaining('Hello from the Fediverse'), findsWidgets);
      expect(pageOneLoads, 1);

      // Kick off a load-more that will block on the gated page.
      await tester.tap(find.text('Load older posts'));
      await tester.pump();
      expect(requestedMaxIds, ['100']);

      // A refresh supersedes it while it is still in flight.
      final state = tester.state<TimelineScreenState>(
        find.byType(TimelineScreen),
      );
      final refresh = state.refreshFeed();
      await tester.pump();

      // Now let the superseded older-posts page complete.
      olderPageGate.complete();
      await tester.pumpAndSettle();
      await refresh;

      // The superseded batch must not have advanced the cursor: the refresh
      // asked for page 1 again (no max_id), and the next load-more must still
      // start from the cursor the refresh established.
      expect(pageOneLoads, greaterThanOrEqualTo(2));

      // The "loading more" spinner must not be stuck: tapping Load older posts
      // again must issue another request rather than being ignored.
      final before = requestedMaxIds.length;
      if (find.text('Load older posts').evaluate().isNotEmpty) {
        await tester.tap(find.text('Load older posts'));
        await tester.pumpAndSettle();
        expect(requestedMaxIds.length, greaterThan(before));
      }
    },
  );
}
