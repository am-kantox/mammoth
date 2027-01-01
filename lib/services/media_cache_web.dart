import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Web stub for [MediaCacheBackend]: browsers manage HTTP image caching
/// natively, so disk cache operations are safe no-ops on Web.
class MediaCacheBackend {
  MediaCacheBackend({
    String? cacheDirPath,
    http.Client? httpClient,
    DateTime Function()? now,
  });

  int _ttlDays = 3;
  int _maxBytes = 200 * 1024 * 1024;

  int get ttlDays => _ttlDays;
  int get maxBytes => _maxBytes;
  bool get isSupported => false;

  void configure({required int ttlDays, required int maxMb}) {
    _ttlDays = ttlDays < 0 ? 0 : ttlDays;
    _maxBytes = (maxMb < 10 ? 10 : maxMb) * 1024 * 1024;
  }

  Future<Uint8List?> getOrFetch(
    String url, {
    bool isAvatar = false,
    void Function(int received, int? total)? onProgress,
  }) async => null;

  Future<void> prune() async {}

  Future<int> computeSizeBytes() async => 0;

  Future<void> clear() async {}

  void dispose() {}
}
