import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Native disk-backed LRU + TTL cache for images, avatars, and video/GIFV
/// poster thumbnails.
///
/// - Stores files under the OS temporary cache directory (`mammoth_media_cache`)
///   so the OS can reclaim space under storage pressure without touching user
///   settings or E2EE keys.
/// - Keyed by SHA-256 of the URL with `av_` (avatar) or `im_` (image) prefix.
/// - Atomic `.tmp` -> rename writes prevent corrupt partial files.
/// - Deduplicates concurrent downloads for the same URL.
/// - Enforces both configurable TTL (avatars get at least 7 days when enabled)
///   and configurable maximum disk size via LRU eviction.
class MediaCacheBackend {
  MediaCacheBackend({
    String? cacheDirPath,
    http.Client? httpClient,
    DateTime Function()? now,
  }) : _customDirPath = cacheDirPath,
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _now = now ?? DateTime.now;

  final String? _customDirPath;
  final http.Client _httpClient;
  final bool _ownsClient;
  final DateTime Function() _now;

  static const int maxSingleFileBytes = 15 * 1024 * 1024; // 15 MB ceiling

  int _ttlDays = 3;
  int _maxBytes = 200 * 1024 * 1024;
  int _writesSincePrune = 0;

  final Map<String, Future<Uint8List?>> _inFlight = {};

  int get ttlDays => _ttlDays;
  int get maxBytes => _maxBytes;
  bool get isSupported => true;

  void configure({required int ttlDays, required int maxMb}) {
    _ttlDays = ttlDays < 0 ? 0 : ttlDays;
    final clampedMb = maxMb < 10 ? 10 : maxMb;
    _maxBytes = clampedMb * 1024 * 1024;
    if (_ttlDays > 0) {
      unawaited(prune());
    }
  }

  Directory get _cacheDir {
    final path =
        _customDirPath ??
        '${Directory.systemTemp.path}${Platform.pathSeparator}mammoth_media_cache';
    return Directory(path);
  }

  Duration _effectiveTtl({required bool isAvatar}) {
    if (_ttlDays <= 0) return Duration.zero;
    final days = isAvatar ? (_ttlDays < 7 ? 7 : _ttlDays) : _ttlDays;
    return Duration(days: days);
  }

  String _cacheFileName(String url, {required bool isAvatar}) {
    final bytes = utf8.encode(url);
    // Two independent 64-bit FNV-1a hashes (128 bits total) for a fast,
    // synchronous, collision-resistant filename with zero async overhead.
    var h1 = 0xCBF29CE484222325;
    var h2 = 0x84222325CBF29CE4;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF;
      h2 ^= (b ^ 0x5A);
      h2 = (h2 * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF;
    }
    final hex1 = h1.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    final hex2 = h2.toUnsigned(64).toRadixString(16).padLeft(16, '0');
    return '${isAvatar ? 'av' : 'im'}_$hex1$hex2';
  }

  Future<Uint8List?> getOrFetch(
    String url, {
    bool isAvatar = false,
    void Function(int received, int? total)? onProgress,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    final fileName = _cacheFileName(trimmed, isAvatar: isAvatar);

    // 1. Check disk cache if enabled.
    if (_ttlDays > 0) {
      final file = File('${_cacheDir.path}${Platform.pathSeparator}$fileName');
      try {
        if (file.existsSync()) {
          final stat = file.statSync();
          final age = _now().difference(stat.modified);
          if (age <= _effectiveTtl(isAvatar: isAvatar) && stat.size > 0) {
            final bytes = file.readAsBytesSync();
            if (bytes.isNotEmpty) {
              // Touch mtime for LRU if older than 1 hour.
              if (age > const Duration(hours: 1)) {
                try {
                  file.setLastModifiedSync(_now());
                } catch (_) {}
              }
              onProgress?.call(bytes.length, bytes.length);
              return bytes;
            }
          } else {
            try {
              file.deleteSync();
            } catch (_) {}
          }
        }
      } catch (_) {
        // Disk error: fall through to network.
      }
    }

    // 2. Deduplicate concurrent downloads for the same URL.
    final existing = _inFlight[fileName];
    if (existing != null) {
      final bytes = await existing;
      if (bytes != null) {
        onProgress?.call(bytes.length, bytes.length);
      }
      return bytes;
    }

    final future = _downloadAndCache(
      trimmed,
      fileName: fileName,
      onProgress: onProgress,
    );
    _inFlight[fileName] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(fileName);
    }
  }

  Future<Uint8List?> _downloadAndCache(
    String url, {
    required String fileName,
    void Function(int received, int? total)? onProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return null;
    }

    final request = http.Request('GET', uri);
    final response = await _httpClient.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.stream.drain<void>();
      return null;
    }

    final total = response.contentLength;
    final builder = BytesBuilder(copy: false);
    var received = 0;
    await for (final chunk in response.stream) {
      builder.add(chunk);
      received += chunk.length;
      onProgress?.call(received, total);
    }

    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return null;

    if (_ttlDays > 0 && bytes.length <= maxSingleFileBytes) {
      unawaited(_writeAtomic(fileName, bytes));
    }

    return bytes;
  }

  Future<void> _writeAtomic(String fileName, Uint8List bytes) async {
    try {
      final dir = _cacheDir;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final target = File('${dir.path}${Platform.pathSeparator}$fileName');
      final tmp = File(
        '${dir.path}${Platform.pathSeparator}$fileName.${_now().microsecondsSinceEpoch}.tmp',
      );
      await tmp.writeAsBytes(bytes, flush: false);
      await tmp.rename(target.path);
      _writesSincePrune++;
      if (_writesSincePrune >= 20) {
        _writesSincePrune = 0;
        await prune();
      }
    } catch (_) {
      // Best-effort disk write; never break image rendering.
    }
  }

  /// Removes expired files and enforces the configured [_maxBytes] LRU cap.
  Future<void> prune() async {
    try {
      final dir = _cacheDir;
      if (!await dir.exists()) return;
      final now = _now();
      final entries = <({File file, int size, DateTime modified})>[];
      var totalSize = 0;

      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        // Clean up any stale temp files.
        if (name.endsWith('.tmp')) {
          unawaited(entity.delete().catchError((_) => entity));
          continue;
        }
        final stat = await entity.stat();
        final isAvatar = name.startsWith('av_');
        final ttl = _effectiveTtl(isAvatar: isAvatar);
        if (_ttlDays <= 0 || now.difference(stat.modified) > ttl) {
          unawaited(entity.delete().catchError((_) => entity));
          continue;
        }
        entries.add((file: entity, size: stat.size, modified: stat.modified));
        totalSize += stat.size;
      }

      if (totalSize > _maxBytes) {
        // Evict least-recently-used (oldest modified timestamp) first.
        entries.sort((a, b) => a.modified.compareTo(b.modified));
        for (final entry in entries) {
          if (totalSize <= _maxBytes) break;
          try {
            await entry.file.delete();
            totalSize -= entry.size;
          } catch (_) {
            // Ignore individual delete failures.
          }
        }
      }
    } catch (_) {
      // Best-effort prune.
    }
  }

  Future<int> computeSizeBytes() async {
    try {
      final dir = _cacheDir;
      if (!dir.existsSync()) return 0;
      var total = 0;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File) {
          total += entity.statSync().size;
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    try {
      final dir = _cacheDir;
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    } catch (_) {
      // Best-effort clear.
    }
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }
}
