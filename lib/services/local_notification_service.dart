import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/notification_item.dart';

/// Dispatches native OS notifications into the system Notification Center /
/// Android notification tray & lock screen (Linux, Windows, Android, iOS, macOS, Web).
class LocalNotificationService {
  LocalNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this.onNotificationTap,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String androidChannelId = 'mammoth_activity_v2';
  static const String androidChannelName = 'ActivityPub Notifications';
  static const String androidChannelDescription =
      'Mentions, replies, boosts, favourites, and follows';
  static const String androidGroupKey = 'com.oeditus.mammoth.ACTIVITY';
  static const int androidSummaryId = 0;
  static const String darwinThreadIdentifier = androidGroupKey;

  final FlutterLocalNotificationsPlugin _plugin;
  final List<String> _recentAndroidSummaryLines = <String>[];

  /// Optional callback invoked when the user taps an OS notification.
  void Function(String? payload)? onNotificationTap;

  bool _initialized = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Computes a stable positive notification ID that never collides with
  /// [androidSummaryId].
  static int notificationIdFor(String rawId) {
    final id = rawId.hashCode & 0x7FFFFFFF;
    return id == androidSummaryId ? 1 : id;
  }

  /// Formats a single compact line for Android's [InboxStyleInformation] stack.
  static String formatSummaryLine(String title, String body) {
    final trimmedTitle = title.trim();
    final trimmedBody = body.trim();
    if (trimmedBody.isEmpty) return trimmedTitle;
    if (trimmedTitle.isEmpty) return trimmedBody;
    return '$trimmedTitle: $trimmedBody';
  }

  /// Summary heading for the stacked Android group notification.
  static String summaryTitleForCount(int count) {
    return count == 1 ? '1 new notification' : '$count new notifications';
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        ),
        linux: LinuxInitializationSettings(defaultActionName: 'Open Mammoth'),
        windows: WindowsInitializationSettings(
          appName: 'Mammoth',
          appUserModelId: 'com.oeditus.mammoth',
          guid: 'd4f92c8a-6b1e-4f0b-9c3d-8a1e5b7f2c90',
          groupName: 'mammoth_activity',
        ),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          onNotificationTap?.call(response.payload);
        },
      );

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidPlugin != null) {
        // Android 13+ requires explicitly requesting POST_NOTIFICATIONS at runtime.
        await androidPlugin.requestNotificationsPermission();
        // Register a high-importance channel so alerts appear in the tray and
        // on the lock screen.
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            androidChannelId,
            androidChannelName,
            description: androidChannelDescription,
            importance: Importance.high,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ),
        );
      }

      _initialized = true;
    } catch (e) {
      // Headless / test environments without a notification daemon fail safely.
      debugPrint('LocalNotificationService init skipped: $e');
    }
  }

  Future<void> showNotification(
    ActivityNotification item, {
    bool postSummary = true,
  }) async {
    if (!_initialized) {
      await init();
    }
    if (!_initialized) return;

    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.social,
          playSound: true,
          enableVibration: true,
          channelShowBadge: true,
          autoCancel: true,
          groupKey: androidGroupKey,
          groupAlertBehavior: GroupAlertBehavior.summary,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          threadIdentifier: darwinThreadIdentifier,
        ),
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          threadIdentifier: darwinThreadIdentifier,
        ),
        linux: LinuxNotificationDetails(
          urgency: LinuxNotificationUrgency.normal,
        ),
        windows: WindowsNotificationDetails(),
      );

      final numericId = notificationIdFor(item.id);
      await _plugin.show(
        id: numericId,
        title: item.osNotificationTitle,
        body: item.osNotificationBody,
        notificationDetails: details,
        payload: item.status?.id ?? item.id,
      );

      _recordSummaryLine(
        formatSummaryLine(item.osNotificationTitle, item.osNotificationBody),
      );

      if (postSummary && _isAndroid) {
        await _showAndroidGroupSummary();
      }
    } catch (e) {
      debugPrint('LocalNotificationService show failed: $e');
    }
  }

  /// Displays a batch of notifications, updating Android's stacked group
  /// summary once after all children are posted so the device alerts only once.
  Future<void> showNotifications(List<ActivityNotification> items) async {
    if (items.isEmpty) return;
    if (!_initialized) {
      await init();
    }
    if (!_initialized) return;

    for (final item in items) {
      await showNotification(item, postSummary: false);
    }
    if (_isAndroid) {
      await _showAndroidGroupSummary();
    }
  }

  void _recordSummaryLine(String line) {
    if (line.isEmpty) return;
    _recentAndroidSummaryLines.insert(0, line);
    if (_recentAndroidSummaryLines.length > 5) {
      _recentAndroidSummaryLines.removeRange(
        5,
        _recentAndroidSummaryLines.length,
      );
    }
  }

  Future<void> _showAndroidGroupSummary() async {
    try {
      final lines = <String>[];
      var totalCount = 0;

      try {
        final active = await _plugin.getActiveNotifications();
        final children = active
            .where(
              (n) => n.id != androidSummaryId && n.groupKey == androidGroupKey,
            )
            .toList(growable: false);
        if (children.isNotEmpty) {
          totalCount = children.length;
          for (final child in children.take(5)) {
            final line = formatSummaryLine(child.title ?? '', child.body ?? '');
            if (line.isNotEmpty) {
              lines.add(line);
            }
          }
        }
      } catch (_) {
        // Older Android versions or mocked environments may not support
        // getActiveNotifications(); fall back to in-memory recent lines.
      }

      if (lines.isEmpty) {
        lines.addAll(_recentAndroidSummaryLines.take(5));
      }
      if (totalCount == 0) {
        totalCount = lines.isEmpty ? 1 : lines.length;
      }

      final summaryTitle = summaryTitleForCount(totalCount);
      final summaryDetails = NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          androidChannelName,
          channelDescription: androidChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.social,
          playSound: true,
          enableVibration: true,
          channelShowBadge: true,
          autoCancel: true,
          groupKey: androidGroupKey,
          setAsGroupSummary: true,
          groupAlertBehavior: GroupAlertBehavior.summary,
          number: totalCount,
          styleInformation: InboxStyleInformation(
            lines,
            contentTitle: summaryTitle,
            summaryText: 'Mammoth',
          ),
        ),
      );

      await _plugin.show(
        id: androidSummaryId,
        title: 'Mammoth',
        body: summaryTitle,
        notificationDetails: summaryDetails,
      );
    } catch (e) {
      debugPrint('LocalNotificationService summary failed: $e');
    }
  }

  Future<void> cancelAll() async {
    _recentAndroidSummaryLines.clear();
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
