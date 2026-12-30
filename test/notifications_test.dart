import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/notification_item.dart';
import 'package:mammoth/screens/notifications_screen.dart';
import 'package:mammoth/services/local_notification_service.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/state/notification_store.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordedNotification {
  const _RecordedNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.details,
    required this.payload,
  });

  final int id;
  final String? title;
  final String? body;
  final NotificationDetails? details;
  final String? payload;
}

class _FakeNotificationsPlugin implements FlutterLocalNotificationsPlugin {
  final List<_RecordedNotification> shown = <_RecordedNotification>[];
  List<ActiveNotification> activeNotifications = const <ActiveNotification>[];

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    return true;
  }

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    return null;
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown.add(
      _RecordedNotification(
        id: id,
        title: title,
        body: body,
        details: notificationDetails,
        payload: payload,
      ),
    );
  }

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async {
    return activeNotifications;
  }

  @override
  Future<void> cancelAll() async {
    shown.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _notifJson(
  String id, {
  String type = 'mention',
  String author = 'Rachel',
  String text = 'Hello!',
  String createdAt = '2026-12-28T10:00:00Z',
}) {
  return {
    'id': id,
    'type': type,
    'created_at': createdAt,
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
      'created_at': createdAt,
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

  testWidgets(
    'NotificationStore mixes notifications from all accounts sorted by timestamp with account ribbons',
    (tester) async {
      const secondAccount = Account(
        id: 'mastodon:bob@infosec.exchange',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://infosec.exchange',
        username: 'bob',
        acct: 'bob@infosec.exchange',
        displayName: 'Bob',
        accessToken: 'tok2',
      );

      final appState = AppState();
      await appState.init();
      await appState.addOrUpdateAccount(testAccount);
      await appState.addOrUpdateAccount(secondAccount, setActive: false);

      final store = NotificationStore(
        appState: appState,
        pollInterval: const Duration(hours: 1),
        onDeliverOsNotification: (_) async {},
        clientFactory: (account) => MastodonClient(
          instanceUrl: account.instanceUrl,
          accessToken: account.accessToken,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/markers' &&
                request.method == 'GET') {
              return http.Response(
                jsonEncode({
                  'notifications': {
                    'last_read_id': account.id == testAccount.id ? '10' : '20',
                  },
                }),
                200,
              );
            }
            if (request.url.path == '/api/v1/markers' &&
                request.method == 'POST') {
              return http.Response('{}', 200);
            }
            if (request.url.path == '/api/v1/notifications') {
              if (account.id == testAccount.id) {
                return http.Response(
                  jsonEncode([
                    _notifJson(
                      '11',
                      author: 'AliceFan',
                      text: 'Middle timestamp',
                      createdAt: '2026-12-28T11:00:00Z',
                    ),
                    _notifJson(
                      '10',
                      author: 'OldFan',
                      text: 'Oldest timestamp',
                      createdAt: '2026-12-28T09:00:00Z',
                    ),
                  ]),
                  200,
                );
              }
              return http.Response(
                jsonEncode([
                  _notifJson(
                    '21',
                    author: 'BobFan',
                    text: 'Newest timestamp',
                    createdAt: '2026-12-28T12:00:00Z',
                  ),
                ]),
                200,
              );
            }
            return http.Response('[]', 200);
          }),
        ),
      );

      await store.refresh();

      // Merged and sorted newest-first across both accounts.
      expect(store.notifications.map((n) => n.id).toList(), ['21', '11', '10']);
      expect(store.unreadCount, 2);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: Scaffold(
            body: NotificationsScreen(appState: appState, store: store),
          ),
        ),
      );

      // Secondary account notification displays a corner ribbon; main account does not.
      expect(
        find.byKey(Key('notif_ribbon_21_${secondAccount.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('notif_ribbon_11_${testAccount.id}')),
        findsNothing,
      );

      // Mark all read clears unread count across BOTH accounts.
      await store.markAllRead();
      expect(store.unreadCount, 0);

      store.dispose();
    },
  );

  test('LocalNotificationService stacks Android notifications under a single group summary and sets Darwin threadIdentifier', () async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final fakePlugin = _FakeNotificationsPlugin();
      final service = LocalNotificationService(plugin: fakePlugin);

      final items = [
        ActivityNotification.fromMastodonJson(
          _notifJson('201', author: 'Rachel', text: 'First mention'),
        ),
        ActivityNotification.fromMastodonJson(
          _notifJson(
            '202',
            type: 'reblog',
            author: 'Bob',
            text: 'Boosted post',
          ),
        ),
      ];

      await service.showNotifications(items);

      // 2 child notifications + 1 Android group summary notification.
      expect(fakePlugin.shown.length, 3);

      final firstChild = fakePlugin.shown[0];
      final secondChild = fakePlugin.shown[1];
      final summary = fakePlugin.shown[2];

      expect(firstChild.id, isNot(LocalNotificationService.androidSummaryId));
      expect(secondChild.id, isNot(LocalNotificationService.androidSummaryId));
      expect(
        firstChild.details?.android?.groupKey,
        LocalNotificationService.androidGroupKey,
      );
      expect(firstChild.details?.android?.setAsGroupSummary, isFalse);
      expect(
        firstChild.details?.android?.groupAlertBehavior,
        GroupAlertBehavior.summary,
      );
      expect(
        firstChild.details?.iOS?.threadIdentifier,
        LocalNotificationService.darwinThreadIdentifier,
      );
      expect(
        firstChild.details?.macOS?.threadIdentifier,
        LocalNotificationService.darwinThreadIdentifier,
      );

      expect(summary.id, LocalNotificationService.androidSummaryId);
      expect(summary.title, 'Mammoth');
      expect(summary.body, '2 new notifications');
      expect(summary.details?.android?.setAsGroupSummary, isTrue);
      expect(
        summary.details?.android?.groupKey,
        LocalNotificationService.androidGroupKey,
      );
      expect(
        summary.details?.android?.groupAlertBehavior,
        GroupAlertBehavior.summary,
      );
      expect(summary.details?.android?.number, 2);
      final style =
          summary.details?.android?.styleInformation as InboxStyleInformation?;
      expect(style, isNotNull);
      expect(style!.contentTitle, '2 new notifications');
      expect(style.summaryText, 'Mammoth');
      expect(style.lines.length, 2);
    } finally {
      debugDefaultTargetPlatformOverride = previousPlatform;
    }
  });

  test(
    'LocalNotificationService does not post Android group summary on iOS',
    () async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final fakePlugin = _FakeNotificationsPlugin();
        final service = LocalNotificationService(plugin: fakePlugin);

        final items = [
          ActivityNotification.fromMastodonJson(
            _notifJson('301', author: 'Rachel', text: 'iOS mention'),
          ),
          ActivityNotification.fromMastodonJson(
            _notifJson('302', author: 'Bob', text: 'Second mention'),
          ),
        ];

        await service.showNotifications(items);

        expect(fakePlugin.shown.length, 2);
        for (final shown in fakePlugin.shown) {
          expect(shown.id, isNot(LocalNotificationService.androidSummaryId));
          expect(
            shown.details?.iOS?.threadIdentifier,
            LocalNotificationService.darwinThreadIdentifier,
          );
        }
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
      }
    },
  );

  test('NotificationStore skips duplicate OS alerts for items already delivered by background poller while locked', () async {
    final appState = AppState();
    await appState.init();
    await appState.addOrUpdateAccount(testAccount);

    var pollPhase = 0;
    final osDelivered = <ActivityNotification>[];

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
          if (request.url.path == '/api/v1/notifications') {
            if (pollPhase == 0) {
              return http.Response(
                jsonEncode([
                  _notifJson('101', author: 'Rachel', text: 'Initial'),
                ]),
                200,
              );
            }
            return http.Response(
              jsonEncode([
                _notifJson('103', author: 'Dave', text: 'Arrived after unlock'),
                _notifJson(
                  '102',
                  author: 'Charlie',
                  text: 'Delivered while locked',
                ),
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      ),
    );

    await store.refresh();
    expect(osDelivered, isEmpty);

    // Simulate native background worker delivering notification 102 while locked.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'mammoth_notif_last_notified_${testAccount.id}',
      '102',
    );

    pollPhase = 1;
    await store.pollForNew();

    // Both 102 and 103 are added to the in-app list & unread count...
    expect(store.notifications.map((n) => n.id).toList(), [
      '103',
      '102',
      '101',
    ]);
    expect(store.unreadCount, 3);
    // ...but ONLY 103 triggers a new OS alert (102 was already shown while locked).
    expect(osDelivered.map((n) => n.id).toList(), ['103']);

    store.dispose();
  });

  test('NotificationStore honors configurable notificationPollMinutes (0 = never, default 15)', () async {
    final appState = AppState();
    await appState.init();
    await appState.addOrUpdateAccount(testAccount);

    expect(appState.settings.notificationPollMinutes, 15);

    final store = NotificationStore(
      appState: appState,
      clientFactory: (_) => MastodonClient(
        instanceUrl: testAccount.instanceUrl,
        accessToken: testAccount.accessToken,
        httpClient: MockClient((_) async => http.Response('[]', 200)),
      ),
    );
    store.start();

    expect(store.effectivePollInterval, const Duration(minutes: 15));
    expect(store.isPollingActive, isTrue);

    // Setting 0 disables periodic polling immediately.
    await appState.setNotificationPollMinutes(0);
    expect(store.effectivePollInterval, isNull);
    expect(store.isPollingActive, isFalse);

    // Setting 30 re-enables periodic polling at 30-minute cadence.
    await appState.setNotificationPollMinutes(30);
    expect(store.effectivePollInterval, const Duration(minutes: 30));
    expect(store.isPollingActive, isTrue);

    store.dispose();
  });
}
