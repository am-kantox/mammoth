import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge to the native Linux / macOS system tray and window lifecycle.
///
/// On Linux and macOS, closing the main window hides it to the system tray so
/// notifications and background polling continue running. Calling [quitApp]
/// explicitly exits the application.
class DesktopTrayService {
  DesktopTrayService._();

  static const String channelName = 'com.oeditus.mammoth/desktop_tray';
  static const MethodChannel _channel = MethodChannel(channelName);

  /// Whether the current platform supports minimizing to the desktop tray.
  static bool get isDesktopTraySupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Explicitly terminates the application, bypassing close-to-tray.
  static Future<void> quitApp() async {
    if (!isDesktopTraySupported) return;
    try {
      await _channel.invokeMethod<void>('quit');
    } catch (e) {
      debugPrint('DesktopTrayService.quitApp failed: $e');
    }
  }

  /// Restores and focuses the main desktop window if it was hidden to tray.
  static Future<void> showWindow() async {
    if (!isDesktopTraySupported) return;
    try {
      await _channel.invokeMethod<void>('showWindow');
    } catch (e) {
      debugPrint('DesktopTrayService.showWindow failed: $e');
    }
  }
}
