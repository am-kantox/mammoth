import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/media_cache_service.dart';

/// Disk-cached [ImageProvider] backed by [MediaCacheService].
///
/// Falls back gracefully to Flutter's built-in [NetworkImage] on Web (where
/// the browser HTTP cache handles caching natively).
class CachedNetworkImageProvider
    extends ImageProvider<CachedNetworkImageProvider> {
  const CachedNetworkImageProvider(
    this.url, {
    this.isAvatar = false,
    this.scale = 1.0,
    this.cacheService,
  });

  final String url;
  final bool isAvatar;
  final double scale;
  final MediaCacheService? cacheService;

  MediaCacheService get _service => cacheService ?? MediaCacheService.instance;

  @override
  Future<CachedNetworkImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<CachedNetworkImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    CachedNetworkImageProvider key,
    ImageDecoderCallback decode,
  ) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, chunkEvents, decode),
      chunkEvents: chunkEvents.stream,
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<CachedNetworkImageProvider>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    CachedNetworkImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    try {
      final bytes = await _service.getOrFetch(
        key.url,
        isAvatar: key.isAvatar,
        onProgress: (received, total) {
          if (!chunkEvents.isClosed) {
            chunkEvents.add(
              ImageChunkEvent(
                cumulativeBytesLoaded: received,
                expectedTotalBytes: total,
              ),
            );
          }
        },
      );
      if (bytes == null || bytes.isEmpty) {
        throw StateError('Failed to load image: ${key.url}');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (_) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      rethrow;
    } finally {
      await chunkEvents.close();
    }
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is CachedNetworkImageProvider &&
        other.url == url &&
        other.isAvatar == isAvatar &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, isAvatar, scale);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'CachedNetworkImageProvider')}("$url", isAvatar: $isAvatar, scale: $scale)';
}
