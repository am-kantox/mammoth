import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/services/desktop_tray_service.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DesktopTrayService.channelName);
  final calls = <String>[];

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'DesktopTrayService invokes native quit and showWindow on Linux & macOS',
    () async {
      for (final platform in [TargetPlatform.linux, TargetPlatform.macOS]) {
        calls.clear();
        debugDefaultTargetPlatformOverride = platform;
        expect(DesktopTrayService.isDesktopTraySupported, isTrue);

        await DesktopTrayService.showWindow();
        await DesktopTrayService.quitApp();
        expect(calls, ['showWindow', 'quit']);
      }

      calls.clear();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(DesktopTrayService.isDesktopTraySupported, isFalse);
      await DesktopTrayService.quitApp();
      expect(calls, isEmpty);
    },
  );

  testWidgets(
    'SettingsScreen shows Quit Mammoth button on Linux/macOS and invokes native quit',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(),
          home: SettingsScreen(appState: appState),
        ),
      );

      final quitFinder = find.byKey(const Key('setting_quit_mammoth'));
      await tester.scrollUntilVisible(
        quitFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(quitFinder, findsOneWidget);
      expect(find.text('Quit Mammoth'), findsOneWidget);

      await tester.tap(quitFinder);
      await tester.pump();
      expect(calls, ['quit']);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('SettingsScreen hides Quit Mammoth button on Android', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final appState = AppState();
    await appState.init();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: SettingsScreen(appState: appState),
      ),
    );

    expect(find.byKey(const Key('setting_quit_mammoth')), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
