import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/services/media_cache_service.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

void main() {
  test('MediaCacheService caches images on disk, deduplicates in-flight requests, honors TTL & clears', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mammoth_cache_test_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    var now = DateTime.now();
    var httpCalls = 0;
    final payload = Uint8List.fromList(List<int>.generate(256, (i) => i));

    final mockClient = MockClient.streaming((request, bodyStream) async {
      httpCalls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return http.StreamedResponse(
        Stream<List<int>>.value(payload),
        200,
        contentLength: payload.length,
      );
    });

    final cache = MediaCacheService.forTest(
      cacheDirPath: tempDir.path,
      httpClient: mockClient,
      now: () => now,
    );
    cache.configure(ttlDays: 3, maxMb: 200);

    // 1. Concurrent requests for the same URL deduplicate to 1 HTTP call.
    final results = await Future.wait([
      cache.getOrFetch('https://cdn.example.social/photo1.jpg'),
      cache.getOrFetch('https://cdn.example.social/photo1.jpg'),
      cache.getOrFetch('https://cdn.example.social/photo1.jpg'),
    ]);
    expect(httpCalls, 1);
    for (final r in results) {
      expect(r, payload);
    }

    // Allow atomic disk write to settle.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await cache.computeSizeBytes(), greaterThanOrEqualTo(256));

    // 2. Subsequent fetch hits disk cache (still 1 HTTP call).
    final cached = await cache.getOrFetch(
      'https://cdn.example.social/photo1.jpg',
    );
    expect(cached, payload);
    expect(httpCalls, 1);

    // 3. Avatar uses at least 7-day TTL even when image TTL is 3 days.
    final avatarBytes = await cache.getOrFetch(
      'https://cdn.example.social/avatar.png',
      isAvatar: true,
    );
    expect(avatarBytes, payload);
    expect(httpCalls, 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Advance clock by 4 days: regular image expires (>3d), avatar stays valid (<=7d).
    now = now.add(const Duration(days: 4));

    await cache.getOrFetch('https://cdn.example.social/photo1.jpg');
    expect(httpCalls, 3); // re-fetched

    await cache.getOrFetch(
      'https://cdn.example.social/avatar.png',
      isAvatar: true,
    );
    expect(httpCalls, 3); // still served from disk!

    // Advance clock by 8 more days (past 7-day avatar TTL from the LRU touch): avatar now expires too.
    now = now.add(const Duration(days: 8));
    await cache.getOrFetch(
      'https://cdn.example.social/avatar.png',
      isAvatar: true,
    );
    expect(httpCalls, 4);

    // 4. Clear removes all cached files.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await cache.clear();
    expect(await cache.computeSizeBytes(), 0);

    // 5. TTL = 0 disables disk writing.
    cache.configure(ttlDays: 0, maxMb: 200);
    await cache.getOrFetch('https://cdn.example.social/nocache.jpg');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await cache.computeSizeBytes(), 0);
  });

  testWidgets(
    'SettingsScreen exposes Media cache TTL (3d default), max size (200 MB default), and Clear',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      expect(appState.settings.mediaCacheTtlDays, 3);
      expect(appState.settings.mediaCacheMaxMb, 200);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: SettingsScreen(appState: appState),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('setting_media_cache_card')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      // Switch TTL to 7 days.
      await tester.ensureVisible(find.byKey(const Key('setting_cache_ttl_7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('setting_cache_ttl_7')));
      await tester.pumpAndSettle();
      expect(appState.settings.mediaCacheTtlDays, 7);

      // Switch max size to 500 MB.
      await tester.ensureVisible(
        find.byKey(const Key('setting_cache_max_500')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('setting_cache_max_500')));
      await tester.pumpAndSettle();
      expect(appState.settings.mediaCacheMaxMb, 500);

      // Tap Clear cache button (async disk delete + size recompute).
      await tester.ensureVisible(find.byKey(const Key('setting_cache_clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('setting_cache_clear')));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Media cache cleared'), findsOneWidget);
    },
  );
}
