import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/notification_item.dart';
import 'package:mammoth/screens/notifications_screen.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/state/notification_store.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _notifJson(
  String id, {
  String type = 'mention',
  String author = 'Rachel',
  String text = 'Hello!',
}) {
  return {
    'id': id,
    'type': type,
    'created_at': '2026-12-28T10:00:00Z',
    'account': {
      'id': 'u_$author',
      'username': author.toLowerCase(),
      'acct': '${author.toLowerCase()}@infosec.exchange',
      'display_name': author,
    },
    'status': {
      'id': 's_$id',
      'uri': 'https://infosec.exchange/statuses/s_$id',
      'url': 'https://infosec.exchange/@$author/s_$id',
      'content': '<p>$text</p>',
      'created_at': '2026-12-28T10:00:00Z',
      'account': {
        'id': 'u_$author',
        'username': author.toLowerCase(),
        'acct': '${author.toLowerCase()}@infosec.exchange',
        'display_name': author,
      },
    },
  };
}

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

  test('NotificationStore tracks unread via markers, polls for new items, and delivers to app & OS', () async {
    final appState = AppState();
    await appState.init();
    await appState.addOrUpdateAccount(testAccount);

    var pollPhase = 0;
    String? postedMarker;
    final osDelivered = <ActivityNotification>[];
    final inAppDelivered = <ActivityNotification>[];

    final store = NotificationStore(
      appState: appState,
      pollInterval: const Duration(hours: 1),
      onDeliverOsNotification: (item) async => osDelivered.add(item),
      clientFactory: (_) => MastodonClient(
        instanceUrl: testAccount.instanceUrl,
        accessToken: testAccount.accessToken,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/markers' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'notifications': {'last_read_id': '100'},
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/markers' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            postedMarker = (body['notifications'] as Map)['last_read_id']
                .toString();
            return http.Response(jsonEncode(body), 200);
          }
          if (request.url.path == '/api/v1/notifications') {
            if (pollPhase == 0) {
              return http.Response(
                jsonEncode([
                  _notifJson('101', author: 'Rachel', text: 'Unread mention'),
                  _notifJson('100', author: 'Bob', text: 'Already read'),
                ]),
                200,
              );
            }
            expect(request.url.queryParameters['since_id'], '101');
            return http.Response(
              jsonEncode([
                _notifJson(
                  '102',
                  type: 'favourite',
                  author: 'Charlie',
                  text: 'Fresh fav',
                ),
              ]),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      ),
    );
    store.onNewNotificationsInApp = inAppDelivered.addAll;

    await store.refresh();
    expect(store.notifications.length, 2);
    expect(store.unreadCount, 1);
    expect(store.unreadNotifications.single.id, '101');
    // Initial load must not spam OS Notification Center for historical items.
    expect(osDelivered, isEmpty);
    expect(inAppDelivered, isEmpty);

    // Next poll finds notification 102 -> delivers both in-app and to OS Notification Center.
    pollPhase = 1;
    await store.pollForNew();
    expect(store.notifications.length, 3);
    expect(store.unreadCount, 2);
    expect(osDelivered.map((n) => n.id), ['102']);
    expect(inAppDelivered.map((n) => n.id), ['102']);

    // Mark all read syncs marker to server and zeroes unreadCount.
    await store.markAllRead();
    expect(store.unreadCount, 0);
    expect(postedMarker, '102');

    store.dispose();
  });

  testWidgets(
    'NotificationsScreen filters between All and Unread and supports Mark all read',
    (tester) async {
      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(testAccount);

      final store = NotificationStore(
        appState: appState,
        pollInterval: const Duration(hours: 1),
        onDeliverOsNotification: (_) async {},
        clientFactory: (_) => MastodonClient(
          instanceUrl: testAccount.instanceUrl,
          accessToken: testAccount.accessToken,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/markers' &&
                request.method == 'GET') {
              return http.Response(
                jsonEncode({
                  'notifications': {'last_read_id': '100'},
                }),
                200,
              );
            }
            if (request.url.path == '/api/v1/markers' &&
                request.method == 'POST') {
              return http.Response('{}', 200);
            }
            if (request.url.path == '/api/v1/notifications') {
              return http.Response(
                jsonEncode([
                  _notifJson('101', author: 'Rachel', text: 'New reply'),
                  _notifJson('100', author: 'OldUser', text: 'Old item'),
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        ),
      );

      await store.refresh();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: NotificationsScreen(appState: appState, store: store),
          ),
        ),
      );

      // In "All" mode, both notifications are shown.
      expect(find.text('New reply'), findsOneWidget);
      expect(find.text('Old item'), findsOneWidget);
      expect(find.text('Unread (1)'), findsOneWidget);

      // Switch to "Unread" -> only the unread one remains visible.
      await tester.tap(find.text('Unread (1)'));
      await tester.pumpAndSettle();
      expect(find.text('New reply'), findsOneWidget);
      expect(find.text('Old item'), findsNothing);

      // Tap "Mark all read" -> empty unread list.
      await tester.tap(find.byKey(const Key('notifications_mark_all_read')));
      await tester.pumpAndSettle();
      expect(find.text('No unread notifications.'), findsOneWidget);

      store.dispose();
    },
  );
}
