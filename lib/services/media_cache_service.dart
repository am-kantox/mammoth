import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'media_cache_web.dart' if (dart.library.io) 'media_cache_io.dart';

/// App-wide media cache service for images, avatars, and video/GIFV posters.
///
/// Never stores decrypted E2EE media or full video/audio streams on disk.
class MediaCacheService {
  MediaCacheService._(this._backend);

  /// Shared singleton used by [CachedNetworkImageProvider] and [AppState].
  static final MediaCacheService instance = MediaCacheService._(
    MediaCacheBackend(),
  );

  /// Isolated instance for unit tests with a custom temp directory, mock HTTP
  /// client, and controllable clock.
  factory MediaCacheService.forTest({
    required String cacheDirPath,
    http.Client? httpClient,
    DateTime Function()? now,
  }) {
    return MediaCacheService._(
      MediaCacheBackend(
        cacheDirPath: cacheDirPath,
        httpClient: httpClient,
        now: now,
      ),
    );
  }

  final MediaCacheBackend _backend;

  int get ttlDays => _backend.ttlDays;
  int get maxBytes => _backend.maxBytes;
  bool get isSupported => _backend.isSupported;

  void configure({required int ttlDays, required int maxMb}) {
    _backend.configure(ttlDays: ttlDays, maxMb: maxMb);
  }

  Future<Uint8List?> getOrFetch(
    String url, {
    bool isAvatar = false,
    void Function(int received, int? total)? onProgress,
  }) {
    return _backend.getOrFetch(url, isAvatar: isAvatar, onProgress: onProgress);
  }

  Future<void> prune() => _backend.prune();

  Future<int> computeSizeBytes() => _backend.computeSizeBytes();

  /// Clears both the on-disk media cache and Flutter's in-memory image cache.
  Future<void> clear() async {
    await _backend.clear();
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {
      // PaintingBinding may not be initialized in pure Dart unit tests.
    }
  }

  void dispose() => _backend.dispose();
}
