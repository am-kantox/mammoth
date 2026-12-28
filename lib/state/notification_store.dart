import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/account.dart';
import '../models/notification_item.dart';
import '../services/local_notification_service.dart';
import '../services/mastodon_client.dart';
import '../services/storage_service.dart';
import 'app_state.dart';

typedef NotificationDeliveryCallback = Future<void> Function(
  ActivityNotification item,
);

/// Manages notification polling, read/unread state, in-app arrival alerts, and
/// OS Notification Center delivery for the active account.
class NotificationStore extends ChangeNotifier {
  NotificationStore({
    required this.appState,
    StorageService? storage,
    LocalNotificationService? localNotifications,
    this.pollInterval = const Duration(seconds: 60),
    this.clientFactory,
    this.onDeliverOsNotification,
  }) : _storage = storage ?? StorageService(),
       _localNotifications = localNotifications ?? LocalNotificationService() {
    appState.addListener(_handleAccountChange);
  }

  final AppState appState;
  final StorageService _storage;
  final LocalNotificationService _localNotifications;
  final Duration pollInterval;
  final MastodonClient Function(Account account)? clientFactory;
  final NotificationDeliveryCallback? onDeliverOsNotification;

  /// Optional UI callback fired when newly arrived notifications are detected
  /// during a poll cycle (used to show an in-app snackbar/banner).
  void Function(List<ActivityNotification> newItems)? onNewNotificationsInApp;

  Timer? _pollTimer;
  String? _activeAccountId;
  bool _loading = false;
  bool _hasCompletedInitialLoad = false;
  String? _error;
  String? _lastReadId;
  String? _highestNotifiedId;
  List<ActivityNotification> _notifications = const [];

  bool get loading => _loading;
  String? get error => _error;
  String? get lastReadId => _lastReadId;
  List<ActivityNotification> get notifications =>
      List.unmodifiable(_notifications);

  bool isUnread(ActivityNotification item) {
    final readId = _lastReadId;
    if (readId == null || readId.isEmpty) return true;
    return compareActivityIds(item.id, readId) > 0;
  }

  List<ActivityNotification> get unreadNotifications =>
      _notifications.where(isUnread).toList(growable: false);

  int get unreadCount => unreadNotifications.length;

  void start() {
    _localNotifications.init();
    _handleAccountChange(force: true);
  }

  void _handleAccountChange({bool force = false}) {
    final active = appState.activeAccount;
    if (!force && active?.id == _activeAccountId) return;
    _activeAccountId = active?.id;
    _pollTimer?.cancel();
    _pollTimer = null;
    _notifications = const [];
    _lastReadId = null;
    _highestNotifiedId = null;
    _hasCompletedInitialLoad = false;
    _error = null;
    notifyListeners();

    if (active == null ||
        active.kind != ServerKind.mastodon ||
        active.isReadOnly) {
      return;
    }

    refresh();
    _pollTimer = Timer.periodic(pollInterval, (_) => pollForNew());
  }

  MastodonClient _createClient(Account account) {
    if (clientFactory != null) return clientFactory!(account);
    return MastodonClient(
      instanceUrl: account.instanceUrl,
      accessToken: account.accessToken,
    );
  }

  /// Full refresh (fetches latest notifications + syncs server/local last-read marker).
  Future<void> refresh() async {
    final active = appState.activeAccount;
    if (active == null ||
        active.kind != ServerKind.mastodon ||
        active.isReadOnly) {
      return;
    }

    _loading = true;
    _error = null;
    notifyListeners();

    final client = _createClient(active);
    try {
      final localRead = await _storage.loadNotificationLastReadId(active.id);
      String? serverRead;
      try {
        serverRead = await client.fetchNotificationLastReadId();
      } catch (_) {
        // Some instances restrict or omit markers; local storage still works.
      }

      _lastReadId = _maxId(localRead, serverRead);
      final fetched = await client.fetchNotifications(limit: 40);
      if (appState.activeAccount?.id != active.id) return;

      final previousHighest = _highestNotifiedId;
      _notifications = fetched;
      if (fetched.isNotEmpty) {
        _highestNotifiedId = _maxId(_highestNotifiedId, fetched.first.id);
      }

      if (_hasCompletedInitialLoad && previousHighest != null) {
        final newlyArrived = fetched
            .where((n) => compareActivityIds(n.id, previousHighest) > 0)
            .where(isUnread)
            .toList();
        if (newlyArrived.isNotEmpty) {
          await _deliverNewNotifications(newlyArrived);
        }
      }
      _hasCompletedInitialLoad = true;
    } catch (e) {
      _error = e.toString();
    } finally {
      client.close();
      _loading = false;
      notifyListeners();
    }
  }

  /// Lightweight incremental poll asking the server only for notifications newer
  /// than the highest seen ID (`since_id`).
  Future<void> pollForNew() async {
    final active = appState.activeAccount;
    if (active == null ||
        active.kind != ServerKind.mastodon ||
        active.isReadOnly) {
      return;
    }
    if (!_hasCompletedInitialLoad || _notifications.isEmpty) {
      await refresh();
      return;
    }

    final sinceId = _notifications.first.id;
    final client = _createClient(active);
    try {
      final fresh = await client.fetchNotifications(
        sinceId: sinceId,
        limit: 30,
      );
      if (appState.activeAccount?.id != active.id || fresh.isEmpty) return;

      final existingIds = _notifications.map((n) => n.id).toSet();
      final trulyNew = fresh.where((n) => !existingIds.contains(n.id)).toList();
      if (trulyNew.isEmpty) return;

      _notifications = [...trulyNew, ..._notifications];
      _highestNotifiedId = _maxId(_highestNotifiedId, trulyNew.first.id);
      notifyListeners();

      final unreadNew = trulyNew.where(isUnread).toList();
      if (unreadNew.isNotEmpty) {
        await _deliverNewNotifications(unreadNew);
      }
    } catch (_) {
      // Background polling errors stay quiet to avoid disrupting the user.
    } finally {
      client.close();
    }
  }

  Future<void> _deliverNewNotifications(
    List<ActivityNotification> items,
  ) async {
    onNewNotificationsInApp?.call(items);
    final deliver =
        onDeliverOsNotification ?? _localNotifications.showNotification;
    // Deliver up to 5 individual OS alerts per cycle so Notification Center stays clean.
    for (final item in items.take(5)) {
      await deliver(item);
    }
  }

  Future<void> markReadUpTo(String notificationId) async {
    final active = appState.activeAccount;
    if (active == null) return;

    final nextRead = _maxId(_lastReadId, notificationId);
    if (nextRead == null || nextRead == _lastReadId) return;

    _lastReadId = nextRead;
    notifyListeners();

    await _storage.saveNotificationLastReadId(active.id, nextRead);
    if (active.kind == ServerKind.mastodon && !active.isReadOnly) {
      final client = _createClient(active);
      try {
        await client.markNotificationsRead(nextRead);
      } catch (_) {
        // Local read state is already persisted.
      } finally {
        client.close();
      }
    }
  }

  Future<void> markAllRead() async {
    if (_notifications.isEmpty) return;
    await markReadUpTo(_notifications.first.id);
  }

  static String? _maxId(String? a, String? b) {
    if (a == null || a.isEmpty) return (b != null && b.isNotEmpty) ? b : null;
    if (b == null || b.isEmpty) return a;
    return compareActivityIds(a, b) >= 0 ? a : b;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    appState.removeListener(_handleAccountChange);
    super.dispose();
  }
}
