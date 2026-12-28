import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/notification_item.dart';

/// Dispatches native OS notifications into the system Notification Center /
/// Android notification tray & lock screen (Linux, Android, iOS, macOS, Web).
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

  final FlutterLocalNotificationsPlugin _plugin;

  /// Optional callback invoked when the user taps an OS notification.
  void Function(String? payload)? onNotificationTap;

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

  Future<void> showNotification(ActivityNotification item) async {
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
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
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

  Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
