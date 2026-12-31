import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mammoth/models/account.dart';
import 'package:mammoth/services/mastodon_client.dart';
import 'package:mammoth/state/notification_store.dart';

import 'helpers/fixtures.dart';

Map<String, dynamic> _notif(String id, {String author = 'Rachel'}) => {
  'id': id,
  'type': 'mention',
  'created_at': '2026-12-28T10:00:00Z',
  'account': {
    'id': 'u_$author',
    'username': author.toLowerCase(),
    'acct': '${author.toLowerCase()}@infosec.exchange',
    'display_name': author,
  },
};

void main() {
  test(
    'overlapping refresh() calls do not deliver the same notification twice',
    () async {
      final appState = await testAppState(
        accounts: const [kTestMastodonAccount],
      );

      final delivered = <String>[];
      var notificationFetches = 0;
      // Hold the first fetch open so a second refresh() can overlap it.
      final gate = Completer<void>();

      final store = NotificationStore(
        appState: appState,
        pollInterval: const Duration(hours: 1),
        onDeliverOsNotification: (item) async => delivered.add(item.id),
        clientFactory: (_) => MastodonClient(
          instanceUrl: kTestMastodonAccount.instanceUrl,
          accessToken: kTestMastodonAccount.accessToken,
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
            if (request.url.path == '/api/v1/markers') {
              return http.Response('{}', 200);
            }
            if (request.url.path == '/api/v1/notifications') {
              notificationFetches++;
              // First call establishes the baseline; later calls are the
              // overlapping pair that must not double-deliver.
              if (notificationFetches == 1) {
                return http.Response(jsonEncode([_notif('101')]), 200);
              }
              await gate.future;
              return http.Response(
                jsonEncode([_notif('102'), _notif('101')]),
                200,
              );
            }
            return http.Response('Not found', 404);
          }),
        ),
      );

      // Baseline load: 101 is seen, nothing delivered for historical items.
      await store.refresh();
      expect(delivered, isEmpty);
      expect(store.notifications.map((n) => n.id), contains('101'));

      // Fire two overlapping refreshes; the second must be a no-op because the
      // first is still in flight.
      final first = store.refresh();
      final second = store.refresh();
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await Future.wait([first, second]);

      // 102 is new and must be delivered exactly once, not twice.
      expect(delivered.where((id) => id == '102').length, 1);

      store.dispose();
    },
  );

  test(
    'markAllRead advances every account locally before contacting servers',
    () async {
      final appState = await testAppState(
        accounts: const [kTestMastodonAccount, kTestMastodonAccount2],
      );

      final serverCalls = <String>[];
      // Slow server: proves the local state update does not wait on it.
      final serverGate = Completer<void>();

      MastodonClient clientFor(Account acct) => MastodonClient(
        instanceUrl: acct.instanceUrl,
        accessToken: acct.accessToken,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/markers' &&
              request.method == 'GET') {
            return http.Response(jsonEncode({'notifications': {}}), 200);
          }
          if (request.url.path == '/api/v1/markers' &&
              request.method == 'POST') {
            await serverGate.future;
            serverCalls.add(acct.id);
            return http.Response('{}', 200);
          }
          if (request.url.path == '/api/v1/notifications') {
            return http.Response(
              jsonEncode([_notif('500', author: acct.username)]),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final store = NotificationStore(
        appState: appState,
        pollInterval: const Duration(hours: 1),
        onDeliverOsNotification: (_) async {},
        clientFactory: clientFor,
      );

      await store.refresh();
      expect(store.unreadCount, 2);

      // Start markAllRead but do not let the servers respond yet.
      final marking = store.markAllRead();
      await Future<void>.delayed(Duration.zero);

      // The local read state must already be cleared — the UI does not block on
      // the slowest server.
      expect(store.unreadCount, 0);

      serverGate.complete();
      await marking;
      expect(serverCalls.length, 2);

      store.dispose();
    },
  );
}
