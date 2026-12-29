import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/account.dart';
import '../models/settings.dart';

class StorageService {
  static const _settingsKey = 'mammoth_spartan_settings_v1';
  static const _accountsKey = 'mammoth_accounts_v1';
  static const _activeAccountKey = 'mammoth_active_account_id_v1';

  Future<SpartanSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) {
      return const SpartanSettings();
    }
    try {
      return SpartanSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const SpartanSettings();
    }
  }

  Future<void> saveSettings(SpartanSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<List<Account>> loadAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_accountsKey);
    if (raw == null || raw.isEmpty) {
      return <Account>[];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(Account.fromJson)
          .toList();
    } catch (_) {
      return <Account>[];
    }
  }

  Future<void> saveAccounts(List<Account> accounts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _accountsKey,
      jsonEncode(accounts.map((a) => a.toJson()).toList()),
    );
  }

  Future<String?> loadActiveAccountId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_activeAccountKey);
  }

  Future<void> saveActiveAccountId(String? accountId) async {
    final prefs = await SharedPreferences.getInstance();
    if (accountId == null) {
      await prefs.remove(_activeAccountKey);
    } else {
      await prefs.setString(_activeAccountKey, accountId);
    }
  }

  Future<String?> loadNotificationLastReadId(String accountId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('mammoth_notif_last_read_$accountId');
  }

  Future<void> saveNotificationLastReadId(
    String accountId,
    String lastReadId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mammoth_notif_last_read_$accountId', lastReadId);
  }

  Future<String?> loadNotificationLastNotifiedId(String accountId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('mammoth_notif_last_notified_$accountId');
  }

  Future<void> saveNotificationLastNotifiedId(
    String accountId,
    String lastNotifiedId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'mammoth_notif_last_notified_$accountId',
      lastNotifiedId,
    );
  }

  static const _feedReadStateKey = 'mammoth_feed_read_state_v1';
  static const _timelineAnchorPrefix = 'mammoth_timeline_anchor_v1_';

  /// Reloads SharedPreferences from disk so values written by native
  /// background workers (e.g. Android NotificationPollWorker) are visible
  /// immediately in Dart.
  Future<void> reload() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
  }

  Future<Map<String, dynamic>?> loadTimelineViewportAnchor(
    String timelineKind,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_timelineAnchorPrefix$timelineKind');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Ignore corrupt persisted anchor.
    }
    return null;
  }

  Future<void> saveTimelineViewportAnchor(
    String timelineKind,
    Map<String, dynamic>? anchor,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_timelineAnchorPrefix$timelineKind';
    if (anchor == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(anchor));
    }
  }

  Future<Map<String, dynamic>?> loadFeedReadState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_feedReadStateKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Ignore corrupt persisted state.
    }
    return null;
  }

  Future<void> saveFeedReadState(Map<String, dynamic> state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_feedReadStateKey, jsonEncode(state));
  }

  static const _lastUpdateCheckKey = 'mammoth_last_update_check_v1';
  static const _skippedVersionKey = 'mammoth_skipped_update_version_v1';

  Future<DateTime?> loadLastUpdateCheckAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastUpdateCheckKey);
    return raw != null ? DateTime.tryParse(raw)?.toUtc() : null;
  }

  Future<void> saveLastUpdateCheckAt(DateTime timestamp) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastUpdateCheckKey,
      timestamp.toUtc().toIso8601String(),
    );
  }

  Future<String?> loadSkippedUpdateVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_skippedVersionKey);
  }

  Future<void> saveSkippedUpdateVersion(String? version) async {
    final prefs = await SharedPreferences.getInstance();
    if (version == null || version.isEmpty) {
      await prefs.remove(_skippedVersionKey);
    } else {
      await prefs.setString(_skippedVersionKey, version);
    }
  }
}
