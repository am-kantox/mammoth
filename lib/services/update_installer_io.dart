import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'update_service.dart';

const MethodChannel _updaterChannel = MethodChannel(
  'com.oeditus.mammoth/updater',
);

bool get supportsDirectInAppInstall => Platform.isAndroid;

String currentUpdatePlatform() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isLinux) return 'linux';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isIOS) return 'ios';
  if (Platform.isWindows) return 'windows';
  return 'unknown';
}

Future<void> downloadAndInstallUpdate({
  required ReleaseUpdateInfo update,
  void Function(double? progress)? onProgress,
}) async {
  final asset = update.bestAsset;
  if (Platform.isAndroid &&
      asset != null &&
      asset.name.toLowerCase().endsWith('.apk')) {
    final cacheDirPath = await _updaterChannel.invokeMethod<String>(
      'getUpdateCacheDir',
    );
    final dir = Directory(
      cacheDirPath != null && cacheDirPath.isNotEmpty
          ? cacheDirPath
          : '${Directory.systemTemp.path}/mammoth_updates',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final safeName = asset.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${dir.path}/$safeName');

    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(asset.downloadUrl));
      request.headers['User-Agent'] = 'Mammoth/$kAppVersion';
      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Download failed (HTTP ${response.statusCode})');
      }

      final total = response.contentLength ?? asset.size;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          } else {
            onProgress?.call(null);
          }
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }

    await _updaterChannel.invokeMethod<void>('installApk', {'path': file.path});
    return;
  }

  final uri = Uri.tryParse(update.downloadUrl);
  if (uri != null) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
