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
/// OS Notification Center delivery across ALL signed-in Mastodon accounts,
/// merged and sorted by timestamp (newest first).
class NotificationStore extends ChangeNotifier {
  NotificationStore({
    required this.appState,
    StorageService? storage,
    LocalNotificationService? localNotifications,
    this.pollInterval,
    this.clientFactory,
    this.onDeliverOsNotification,
  }) : _storage = storage ?? StorageService(),
       _localNotifications = localNotifications ?? LocalNotificationService() {
    appState.addListener(_handleAppStateChange);
  }

  final AppState appState;
  final StorageService _storage;
  final LocalNotificationService _localNotifications;

  /// Optional fixed override (primarily for tests). When `null`, uses
  /// `appState.settings.notificationPollMinutes` (`0` = never).
  final Duration? pollInterval;
  final MastodonClient Function(Account account)? clientFactory;
  final NotificationDeliveryCallback? onDeliverOsNotification;

  /// Optional UI callback fired when newly arrived notifications are detected
  /// during a poll cycle (used to show an in-app snackbar/banner).
  void Function(List<ActivityNotification> newItems)? onNewNotificationsInApp;

  Timer? _pollTimer;
  String _accountsSignature = '';
  int _lastPollMinutes = -1;
  bool _loading = false;
  bool _refreshing = false;
  String? _error;

  final Map<String, List<ActivityNotification>> _notificationsByAccount = {};
  final Map<String, String> _lastReadIdByAccount = {};
  final Map<String, String> _highestNotifiedIdByAccount = {};
  final Set<String> _initialLoadedAccounts = {};
  List<ActivityNotification> _notifications = const [];

  bool get loading => _loading;
  String? get error => _error;

  /// Last-read notification ID for the currently active account (if any).
  String? get lastReadId => _lastReadIdByAccount[appState.activeAccount?.id];

  /// All signed-in Mastodon accounts eligible for notifications.
  List<Account> get notificationAccounts => appState.accounts
      .where((a) => a.kind == ServerKind.mastodon && !a.isReadOnly)
      .toList(growable: false);

  /// Unified notifications across all accounts, sorted newest-first by timestamp.
  List<ActivityNotification> get notifications =>
      List.unmodifiable(_notifications);

  bool isUnread(ActivityNotification item) {
    final accountId = item.ownerAccount?.id ?? appState.activeAccount?.id;
    final readId = accountId != null ? _lastReadIdByAccount[accountId] : null;
    if (readId == null || readId.isEmpty) return true;
    return compareActivityIds(item.id, readId) > 0;
  }

  List<ActivityNotification> get unreadNotifications =>
      _notifications.where(isUnread).toList(growable: false);

  int get unreadCount => unreadNotifications.length;

  /// Effective polling interval (`null` when polling is disabled via `0`).
  Duration? get effectivePollInterval {
    if (pollInterval != null) {
      return pollInterval! > Duration.zero ? pollInterval : null;
    }
    final minutes = appState.settings.notificationPollMinutes;
    if (minutes <= 0) return null;
    return Duration(minutes: minutes);
  }

  bool get isPollingActive => _pollTimer != null && _pollTimer!.isActive;

  void start() {
    _localNotifications.init();
    _handleAppStateChange(force: true);
  }

  void _schedulePollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (notificationAccounts.isEmpty) return;
    final interval = effectivePollInterval;
    if (interval == null) return;
    _pollTimer = Timer.periodic(interval, (_) => pollForNew());
  }

  void _handleAppStateChange({bool force = false}) {
    final accounts = notificationAccounts;
    final sig = accounts.map((a) => a.id).join('|');
    final minutes = appState.settings.notificationPollMinutes;
    final accountsChanged = force || sig != _accountsSignature;
    final intervalChanged = force || minutes != _lastPollMinutes;

    if (!accountsChanged && !intervalChanged) return;
    _accountsSignature = sig;
    _lastPollMinutes = minutes;

    if (accountsChanged) {
      final activeIds = accounts.map((a) => a.id).toSet();
      _notificationsByAccount.removeWhere((id, _) => !activeIds.contains(id));
      _lastReadIdByAccount.removeWhere((id, _) => !activeIds.contains(id));
      _highestNotifiedIdByAccount.removeWhere(
        (id, _) => !activeIds.contains(id),
      );
      _initialLoadedAccounts.removeWhere((id) => !activeIds.contains(id));

      _pollTimer?.cancel();
      _pollTimer = null;
      _error = null;
      _rebuildMergedList();
      notifyListeners();

      if (accounts.isEmpty) return;

      if (effectivePollInterval != null) {
        refresh();
      }
      _schedulePollTimer();
    } else if (intervalChanged) {
      _schedulePollTimer();
    }
  }

  MastodonClient _createClient(Account account) {
    if (clientFactory != null) return clientFactory!(account);
    return MastodonClient(
      instanceUrl: account.instanceUrl,
      accessToken: account.accessToken,
    );
  }

  void _rebuildMergedList() {
    final merged = <ActivityNotification>[
      for (final list in _notificationsByAccount.values) ...list,
    ];
    merged.sort((a, b) {
      final ts = b.createdAt.compareTo(a.createdAt);
      if (ts != 0) return ts;
      final idCmp = compareActivityIds(b.id, a.id);
      if (idCmp != 0) return idCmp;
      return a.uniqueKey.compareTo(b.uniqueKey);
    });
    _notifications = merged;
  }

  /// Full refresh across all signed-in Mastodon accounts in parallel
  /// (fetches latest notifications + syncs per-account server/local read markers).
  ///
  /// Re-entrancy guarded: `_handleAppStateChange` and `pollForNew` can both
  /// reach this method, and two overlapping runs would read the same
  /// `previousHighest` watermark and deliver the same notifications twice.
  Future<void> refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _refreshInternal();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshInternal() async {
    final accounts = notificationAccounts;
    if (accounts.isEmpty) {
      _notificationsByAccount.clear();
      _notifications = const [];
      _error = null;
      notifyListeners();
      return;
    }

    _loading = true;
    _error = null;
    notifyListeners();

    final errors = <String>[];
    final newlyArrivedAll = <ActivityNotification>[];

    await Future.wait(
      accounts.map((account) async {
        final client = _createClient(account);
        try {
          final localRead = await _storage.loadNotificationLastReadId(
            account.id,
          );
          String? serverRead;
          try {
            serverRead = await client.fetchNotificationLastReadId();
          } catch (_) {
            // Some instances restrict or omit markers; local storage still works.
          }

          final mergedRead = _maxId(localRead, serverRead);
          if (mergedRead != null) {
            _lastReadIdByAccount[account.id] = mergedRead;
          }

          final rawFetched = await client.fetchNotifications(limit: 40);
          if (!notificationAccounts.any((a) => a.id == account.id)) return;

          final fetched = rawFetched
              .map((n) => n.copyWith(ownerAccount: account))
              .toList(growable: false);

          final persistedNotified = await _storage
              .loadNotificationLastNotifiedId(account.id);
          final previousHighest = _maxId(
            _highestNotifiedIdByAccount[account.id],
            persistedNotified,
          );
          _notificationsByAccount[account.id] = fetched;
          if (fetched.isNotEmpty) {
            final highest = _maxId(previousHighest, fetched.first.id);
            if (highest != null) {
              _highestNotifiedIdByAccount[account.id] = highest;
              await _storage.saveNotificationLastNotifiedId(
                account.id,
                highest,
              );
            }
          }

          if (_initialLoadedAccounts.contains(account.id) &&
              previousHighest != null) {
            final newlyArrived = fetched
                .where((n) => compareActivityIds(n.id, previousHighest) > 0)
                .where(isUnread);
            newlyArrivedAll.addAll(newlyArrived);
          }
          _initialLoadedAccounts.add(account.id);
        } catch (e) {
          errors.add('${account.host}: $e');
        } finally {
          client.close();
        }
      }),
    );

    _rebuildMergedList();
    if (errors.isNotEmpty) {
      _error = errors.join('\n');
    }
    _loading = false;
    notifyListeners();

    if (newlyArrivedAll.isNotEmpty) {
      newlyArrivedAll.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _deliverNewNotifications(newlyArrivedAll);
    }
  }

  /// Lightweight incremental poll asking each account's server only for
  /// notifications newer than its highest seen ID (`since_id`).
  Future<void> pollForNew() async {
    final accounts = notificationAccounts;
    if (accounts.isEmpty) return;

    final uninitialized = accounts.where(
      (a) =>
          !_initialLoadedAccounts.contains(a.id) ||
          (_notificationsByAccount[a.id]?.isEmpty ?? true),
    );
    if (uninitialized.length == accounts.length) {
      await refresh();
      return;
    }

    final unreadNewAll = <ActivityNotification>[];
    var changed = false;

    // Reload SharedPreferences so watermarks written by native background
    // pollers while the phone was locked are visible before deduplicating
    // OS notifications.
    try {
      await _storage.reload();
    } catch (_) {
      // Safe fallback in test or non-mobile environments.
    }

    await Future.wait(
      accounts.map((account) async {
        final existing = _notificationsByAccount[account.id];
        if (!_initialLoadedAccounts.contains(account.id) ||
            existing == null ||
            existing.isEmpty) {
          return;
        }

        final sinceId = existing.first.id;
        final client = _createClient(account);
        try {
          final rawFresh = await client.fetchNotifications(
            sinceId: sinceId,
            limit: 30,
          );
          if (!notificationAccounts.any((a) => a.id == account.id) ||
              rawFresh.isEmpty) {
            return;
          }

          final fresh = rawFresh
              .map((n) => n.copyWith(ownerAccount: account))
              .toList(growable: false);
          final existingIds = existing.map((n) => n.id).toSet();
          final trulyNew = fresh
              .where((n) => !existingIds.contains(n.id))
              .toList(growable: false);
          if (trulyNew.isEmpty) return;

          final persistedNotified = await _storage
              .loadNotificationLastNotifiedId(account.id);
          final alreadyNotifiedUpTo = _maxId(
            _highestNotifiedIdByAccount[account.id],
            persistedNotified,
          );

          _notificationsByAccount[account.id] = [...trulyNew, ...existing];
          final highest = _maxId(alreadyNotifiedUpTo, trulyNew.first.id);
          if (highest != null) {
            _highestNotifiedIdByAccount[account.id] = highest;
            await _storage.saveNotificationLastNotifiedId(account.id, highest);
          }
          changed = true;

          unreadNewAll.addAll(
            trulyNew.where((n) {
              if (!isUnread(n)) return false;
              if (alreadyNotifiedUpTo != null &&
                  compareActivityIds(n.id, alreadyNotifiedUpTo) <= 0) {
                return false;
              }
              return true;
            }),
          );
        } catch (_) {
          // Background polling errors stay quiet to avoid disrupting the user.
        } finally {
          client.close();
        }
      }),
    );

    if (changed) {
      _rebuildMergedList();
      notifyListeners();
    }

    if (unreadNewAll.isNotEmpty) {
      unreadNewAll.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _deliverNewNotifications(unreadNewAll);
    }
  }

  Future<void> _deliverNewNotifications(
    List<ActivityNotification> items,
  ) async {
    onNewNotificationsInApp?.call(items);
    // Deliver up to 5 individual OS alerts per cycle so Notification Center stays clean.
    final batch = items.take(5).toList(growable: false);
    if (onDeliverOsNotification != null) {
      for (final item in batch) {
        await onDeliverOsNotification!(item);
      }
      return;
    }
    await _localNotifications.showNotifications(batch);
  }

  Account? _accountById(String accountId) {
    for (final a in appState.accounts) {
      if (a.id == accountId) return a;
    }
    return null;
  }

  String? _findOwnerAccountId(String notificationId) {
    for (final item in _notifications) {
      if (item.id == notificationId && item.ownerAccount != null) {
        return item.ownerAccount!.id;
      }
    }
    return appState.activeAccount?.id;
  }

  Future<void> markReadUpTo(String notificationId, {String? accountId}) async {
    final targetAccountId = accountId ?? _findOwnerAccountId(notificationId);
    if (targetAccountId == null) return;
    final account = _accountById(targetAccountId);
    if (account == null) return;

    final currentRead = _lastReadIdByAccount[targetAccountId];
    final nextRead = _maxId(currentRead, notificationId);
    if (nextRead == null || nextRead == currentRead) return;

    _lastReadIdByAccount[targetAccountId] = nextRead;
    notifyListeners();

    await _storage.saveNotificationLastReadId(targetAccountId, nextRead);
    await _syncReadMarkerToServer(account, nextRead);
  }

  /// Pushes [readId] to the server's notification marker. Local state has
  /// already been persisted by the caller, so failures are tolerated.
  Future<void> _syncReadMarkerToServer(Account account, String readId) async {
    if (account.kind != ServerKind.mastodon || account.isReadOnly) return;
    final client = _createClient(account);
    try {
      await client.markNotificationsRead(readId);
    } catch (_) {
      // Local read state is already persisted.
    } finally {
      client.close();
    }
  }

  Future<void> markAllRead() async {
    if (_notificationsByAccount.isEmpty) return;

    // Pass 1: advance every account's local read watermark synchronously so the
    // UI updates in one frame, and cancel the OS notifications immediately
    // instead of waiting behind the slowest server.
    final pendingSync = <({Account account, String readId})>[];
    var changed = false;
    for (final entry in _notificationsByAccount.entries) {
      if (entry.value.isEmpty) continue;
      // Find the highest notification ID for this account.
      var highest = entry.value.first.id;
      for (final item in entry.value.skip(1)) {
        if (compareActivityIds(item.id, highest) > 0) {
          highest = item.id;
        }
      }
      final currentRead = _lastReadIdByAccount[entry.key];
      final nextRead = _maxId(currentRead, highest);
      if (nextRead == null || nextRead == currentRead) continue;
      _lastReadIdByAccount[entry.key] = nextRead;
      changed = true;
      final account = _accountById(entry.key);
      if (account != null) {
        pendingSync.add((account: account, readId: nextRead));
      }
    }
    if (changed) notifyListeners();

    // Pass 2: persist locally, then sync to servers in parallel.
    await Future.wait([
      for (final entry in _notificationsByAccount.entries)
        if (_lastReadIdByAccount[entry.key] != null)
          _storage.saveNotificationLastReadId(
            entry.key,
            _lastReadIdByAccount[entry.key]!,
          ),
    ]);
    await _localNotifications.cancelAll();
    await Future.wait([
      for (final sync in pendingSync)
        _syncReadMarkerToServer(sync.account, sync.readId),
    ]);
  }

  static String? _maxId(String? a, String? b) {
    if (a == null || a.isEmpty) return (b != null && b.isNotEmpty) ? b : null;
    if (b == null || b.isEmpty) return a;
    return compareActivityIds(a, b) >= 0 ? a : b;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    appState.removeListener(_handleAppStateChange);
    super.dispose();
  }
}
