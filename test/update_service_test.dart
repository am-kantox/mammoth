import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammoth/services/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'compareSemVer compares standard and prerelease versions accurately',
    () {
      expect(compareSemVer('v0.3.0', '0.2.0'), greaterThan(0));
      expect(compareSemVer('0.2.0', 'v0.2.0'), equals(0));
      expect(compareSemVer('0.1.9', '0.2.0'), lessThan(0));
      expect(compareSemVer('0.2.0', '0.2.0-beta.1'), greaterThan(0));
      expect(compareSemVer('0.2.0-beta.2', '0.2.0-beta.1'), greaterThan(0));
      expect(compareSemVer('1.0.0', '0.99.99'), greaterThan(0));
    },
  );

  test('selectAssetForPlatform picks the best artifact per platform', () {
    const assets = [
      ReleaseAsset(
        name: 'mammoth-v0.3.0-android-universal.apk',
        downloadUrl: 'https://example.com/universal.apk',
      ),
      ReleaseAsset(
        name: 'mammoth-v0.3.0-android-arm64-v8a.apk',
        downloadUrl: 'https://example.com/arm64.apk',
      ),
      ReleaseAsset(
        name: 'mammoth-v0.3.0-linux-x86_64.tar.gz',
        downloadUrl: 'https://example.com/linux.tar.gz',
      ),
      ReleaseAsset(
        name: 'mammoth-v0.3.0-windows-x86_64.zip',
        downloadUrl: 'https://example.com/windows.zip',
      ),
      ReleaseAsset(
        name: 'mammoth-v0.3.0-macos.dmg',
        downloadUrl: 'https://example.com/macos.dmg',
      ),
      ReleaseAsset(
        name: 'mammoth-v0.3.0-ios-unsigned.ipa',
        downloadUrl: 'https://example.com/ios.ipa',
      ),
    ];

    expect(
      selectAssetForPlatform(assets, 'android')?.name,
      'mammoth-v0.3.0-android-arm64-v8a.apk',
    );
    expect(
      selectAssetForPlatform(assets, 'linux')?.name,
      'mammoth-v0.3.0-linux-x86_64.tar.gz',
    );
    expect(
      selectAssetForPlatform(assets, 'windows')?.name,
      'mammoth-v0.3.0-windows-x86_64.zip',
    );
    expect(
      selectAssetForPlatform(assets, 'macos')?.name,
      'mammoth-v0.3.0-macos.dmg',
    );
    expect(
      selectAssetForPlatform(assets, 'ios')?.name,
      'mammoth-v0.3.0-ios-unsigned.ipa',
    );
  });

  test('UpdateService detects newer GitHub release, throttles daily checks, and respects skipped version', () async {
    var now = DateTime.utc(2026, 12, 28, 12, 0);
    var requests = 0;

    final client = MockClient((request) async {
      requests++;
      expect(
        request.url.toString(),
        'https://api.github.com/repos/am-kantox/mammoth/releases/latest',
      );
      return http.Response(
        jsonEncode({
          'tag_name': 'v0.3.0',
          'name': 'Mammoth v0.3.0',
          'body': 'New features and fixes',
          'html_url':
              'https://github.com/am-kantox/mammoth/releases/tag/v0.3.0',
          'assets': [
            {
              'name': 'mammoth-v0.3.0-android-arm64-v8a.apk',
              'browser_download_url': 'https://example.com/v0.3.0-arm64.apk',
              'size': 25000000,
            },
          ],
        }),
        200,
      );
    });

    final service = UpdateService(
      httpClient: client,
      clock: () => now,
      currentVersion: '0.2.0',
      platformOverride: 'android',
    );

    // First check hits GitHub and returns v0.3.0 with Android APK selected.
    final first = await service.checkForUpdate();
    expect(requests, 1);
    expect(first, isNotNull);
    expect(first!.version, '0.3.0');
    expect(
      first.bestAsset?.downloadUrl,
      'https://example.com/v0.3.0-arm64.apk',
    );

    // Second check 2 hours later is throttled -> zero network requests.
    now = now.add(const Duration(hours: 2));
    expect(await service.checkForUpdate(), isNull);
    expect(requests, 1);

    // After 25 hours, automatic check runs again.
    now = now.add(const Duration(hours: 23));
    expect(await service.checkForUpdate(), isNotNull);
    expect(requests, 2);

    // Skipping 0.3.0 suppresses automatic prompts, while force:true still returns it.
    await service.skipVersion('0.3.0');
    now = now.add(const Duration(hours: 25));
    expect(await service.checkForUpdate(), isNull);
    expect(requests, 3);

    final forced = await service.checkForUpdate(force: true);
    expect(forced?.version, '0.3.0');
    expect(requests, 4);
  });
}
