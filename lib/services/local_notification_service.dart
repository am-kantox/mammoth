import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/notification_item.dart';

/// Dispatches native OS notifications into the system Notification Center
/// (Linux libnotify/freedesktop, Android, iOS, macOS, Web).
class LocalNotificationService {
  LocalNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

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
      );
      await _plugin.initialize(settings: settings);
      _initialized = true;
    } catch (e) {
      // Headless / test environments without a notification daemon fail safely.
      debugPrint('LocalNotificationService init skipped: $e');
    }
  }

  Future<void> showNotification(ActivityNotification item) async {
    if (!_initialized) {
      await init();
    }
    if (!_initialized) return;

    try {
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'mammoth_activity',
          'ActivityPub Notifications',
          channelDescription:
              'Mentions, replies, boosts, favourites, and follows',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
        linux: LinuxNotificationDetails(
          urgency: LinuxNotificationUrgency.normal,
        ),
      );

      final numericId = item.id.hashCode & 0x7FFFFFFF;
      await _plugin.show(
        id: numericId,
        title: item.osNotificationTitle,
        body: item.osNotificationBody,
        notificationDetails: details,
        payload: item.status?.id ?? item.id,
      );
    } catch (e) {
      debugPrint('LocalNotificationService show failed: $e');
    }
  }
}
