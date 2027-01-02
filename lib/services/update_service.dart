import 'dart:convert';

import 'package:http/http.dart' as http;

import 'storage_service.dart';
import 'update_installer_web.dart'
    if (dart.library.io) 'update_installer_io.dart'
    as platform_installer;

/// Current application version (kept in sync with `pubspec.yaml`).
const String kAppVersion = '0.9.0';

/// GitHub repository checked for new releases.
const String kGitHubRepo = 'am-kantox/mammoth';

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    this.size = 0,
  });

  final String name;
  final String downloadUrl;
  final int size;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      name: json['name'] as String? ?? '',
      downloadUrl: json['browser_download_url'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReleaseUpdateInfo {
  const ReleaseUpdateInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    required this.assets,
    this.bestAsset,
  });

  final String tagName;
  final String version;
  final String title;
  final String notes;
  final String htmlUrl;
  final List<ReleaseAsset> assets;
  final ReleaseAsset? bestAsset;

  String get downloadUrl => bestAsset?.downloadUrl ?? htmlUrl;
}

/// Compares two SemVer strings (e.g. `v0.2.0`, `0.3.0-beta.1`).
/// Returns > 0 if [a] is newer than [b], 0 if equal, < 0 if older.
int compareSemVer(String a, String b) {
  final pa = _parseSemVer(a);
  final pb = _parseSemVer(b);
  if (pa.major != pb.major) return pa.major.compareTo(pb.major);
  if (pa.minor != pb.minor) return pa.minor.compareTo(pb.minor);
  if (pa.patch != pb.patch) return pa.patch.compareTo(pb.patch);
  // A release without prerelease tag is newer than a prerelease of the same version.
  if (pa.prerelease.isEmpty && pb.prerelease.isNotEmpty) return 1;
  if (pa.prerelease.isNotEmpty && pb.prerelease.isEmpty) return -1;
  return pa.prerelease.compareTo(pb.prerelease);
}

({int major, int minor, int patch, String prerelease}) _parseSemVer(
  String raw,
) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
    cleaned = cleaned.substring(1);
  }
  final plusIdx = cleaned.indexOf('+');
  if (plusIdx >= 0) cleaned = cleaned.substring(0, plusIdx);

  var prerelease = '';
  final dashIdx = cleaned.indexOf('-');
  if (dashIdx >= 0) {
    prerelease = cleaned.substring(dashIdx + 1);
    cleaned = cleaned.substring(0, dashIdx);
  }

  final parts = cleaned.split('.');
  int partAt(int i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0;
  return (
    major: partAt(0),
    minor: partAt(1),
    patch: partAt(2),
    prerelease: prerelease,
  );
}

/// Selects the best release asset for [platform] (`android`, `linux`, `windows`, `macos`, `ios`, `web`).
ReleaseAsset? selectAssetForPlatform(
  List<ReleaseAsset> assets,
  String platform,
) {
  if (assets.isEmpty) return null;
  final lower = assets
      .map((a) => (asset: a, name: a.name.toLowerCase()))
      .toList(growable: false);

  ReleaseAsset? firstWhere(bool Function(String name) test) {
    for (final item in lower) {
      if (test(item.name)) return item.asset;
    }
    return null;
  }

  switch (platform) {
    case 'android':
      return firstWhere((n) => n.endsWith('-android-arm64-v8a.apk')) ??
          firstWhere((n) => n.endsWith('-android-universal.apk')) ??
          firstWhere((n) => n.endsWith('.apk'));
    case 'linux':
      return firstWhere((n) => n.contains('linux') && n.endsWith('.tar.gz'));
    case 'windows':
      return firstWhere((n) => n.contains('windows') && n.endsWith('.zip')) ??
          firstWhere((n) => n.contains('windows') && n.endsWith('.exe')) ??
          firstWhere((n) => n.contains('windows') && n.endsWith('.msix'));
    case 'macos':
      return firstWhere((n) => n.endsWith('.dmg')) ??
          firstWhere((n) => n.contains('macos') && n.endsWith('.zip'));
    case 'ios':
      return firstWhere((n) => n.endsWith('.ipa'));
    default:
      return null;
  }
}

/// Checks GitHub Releases for newer Mammoth versions (throttled to once per
/// [checkInterval] for automatic checks) and triggers platform-appropriate
/// self-update / download.
class UpdateService {
  UpdateService({
    StorageService? storage,
    this.httpClient,
    DateTime Function()? clock,
    this.currentVersion = kAppVersion,
    this.repo = kGitHubRepo,
    this.checkInterval = const Duration(hours: 24),
    this.platformOverride,
  }) : _storage = storage ?? StorageService(),
       _clock = clock ?? (() => DateTime.now().toUtc());

  final StorageService _storage;
  final http.Client? httpClient;
  final DateTime Function() _clock;
  final String currentVersion;
  final String repo;
  final Duration checkInterval;
  final String? platformOverride;

  bool get supportsDirectInAppInstall =>
      platform_installer.supportsDirectInAppInstall;

  String get _platform =>
      platformOverride ?? platform_installer.currentUpdatePlatform();

  Future<DateTime?> lastCheckedAt() => _storage.loadLastUpdateCheckAt();

  Future<void> skipVersion(String version) =>
      _storage.saveSkippedUpdateVersion(version);

  /// Checks GitHub Releases for an update.
  ///
  /// When [force] is `false` (automatic startup/daily check):
  /// - Returns `null` without making any network call if checked within [checkInterval].
  /// - Returns `null` if the latest version was previously skipped by the user.
  ///
  /// When [force] is `true` (manual "Check for updates"):
  /// - Always queries GitHub and ignores skipped-version suppression.
  Future<ReleaseUpdateInfo?> checkForUpdate({bool force = false}) async {
    final now = _clock().toUtc();
    if (!force) {
      final lastCheck = await _storage.loadLastUpdateCheckAt();
      if (lastCheck != null && now.difference(lastCheck) < checkInterval) {
        return null;
      }
    }

    final ownsClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$repo/releases/latest',
      );
      final resp = await client.get(
        uri,
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Mammoth/$currentVersion',
        },
      );
      await _storage.saveLastUpdateCheckAt(now);

      if (resp.statusCode == 404) {
        // No published release yet.
        return null;
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        if (force) {
          throw Exception(
            'GitHub Releases check failed (HTTP ${resp.statusCode})',
          );
        }
        return null;
      }

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final tagName = (json['tag_name'] as String? ?? '').trim();
      if (tagName.isEmpty) return null;

      final normalizedVersion =
          tagName.startsWith('v') || tagName.startsWith('V')
          ? tagName.substring(1)
          : tagName;
      if (compareSemVer(normalizedVersion, currentVersion) <= 0) {
        return null;
      }

      if (!force) {
        final skipped = await _storage.loadSkippedUpdateVersion();
        if (skipped != null && compareSemVer(normalizedVersion, skipped) <= 0) {
          return null;
        }
      }

      final assets = (json['assets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ReleaseAsset.fromJson)
          .where((a) => a.downloadUrl.isNotEmpty)
          .toList(growable: false);

      return ReleaseUpdateInfo(
        tagName: tagName,
        version: normalizedVersion,
        title: (json['name'] as String? ?? tagName).trim(),
        notes: (json['body'] as String? ?? '').trim(),
        htmlUrl:
            json['html_url'] as String? ??
            'https://github.com/$repo/releases/tag/$tagName',
        assets: assets,
        bestAsset: selectAssetForPlatform(assets, _platform),
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<void> downloadAndInstall(
    ReleaseUpdateInfo update, {
    void Function(double? progress)? onProgress,
  }) {
    return platform_installer.downloadAndInstallUpdate(
      update: update,
      onProgress: onProgress,
    );
  }
}
