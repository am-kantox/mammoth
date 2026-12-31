import 'dart:collection';

import 'package:http/http.dart' as http;

import '../models/status.dart';

/// Normalized media category used to decide how to render and play an attachment.
enum MediaKind { image, video, gifv, audio, unknown }

/// Extension helpers on [MediaKind].
extension MediaKindX on MediaKind {
  bool get isVideo => this == MediaKind.video || this == MediaKind.gifv;
  bool get isAudio => this == MediaKind.audio;
  bool get isPlayable => isVideo || isAudio;
}

/// Resolves whether a media attachment or URL is an image, video, GIFV, or
/// audio stream using declared ActivityPub types, URL file extensions, and
/// HTTP `Content-Type` (MIME) probing with a bounded in-memory cache.
class MediaTypeResolver {
  MediaTypeResolver({http.Client? client, this.maxCacheEntries = 256})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  /// Shared default instance used by feed and viewer widgets.
  static MediaTypeResolver instance = MediaTypeResolver();

  final http.Client _client;
  final bool _ownsClient;
  final int maxCacheEntries;

  final LinkedHashMap<String, MediaKind> _cache =
      LinkedHashMap<String, MediaKind>();

  static const Set<String> _videoExtensions = {
    'mp4',
    'm4v',
    'webm',
    'mov',
    'ogv',
    'mkv',
    'avi',
    '3gp',
    'm3u8',
    'mpd',
  };

  static const Set<String> _audioExtensions = {
    'mp3',
    'm4a',
    'aac',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'weba',
    'aiff',
    'aif',
    'wma',
  };

  static const Set<String> _imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'avif',
    'bmp',
    'heic',
    'heif',
    'svg',
  };

  /// Classifies a MIME `Content-Type` header value (e.g. `"video/mp4; codecs=..."`).
  static MediaKind? classifyMimeType(String? contentType) {
    if (contentType == null) return null;
    final mime = contentType.split(';').first.trim().toLowerCase();
    if (mime.isEmpty) return null;
    if (mime.startsWith('video/')) return MediaKind.video;
    if (mime.startsWith('audio/')) return MediaKind.audio;
    if (mime.startsWith('image/')) return MediaKind.image;
    if (mime == 'application/vnd.apple.mpegurl' ||
        mime == 'application/x-mpegurl' ||
        mime == 'application/dash+xml') {
      return MediaKind.video;
    }
    if (mime == 'application/ogg') return MediaKind.audio;
    return null;
  }

  /// Classifies a URL by its path extension (ignoring query strings and fragments).
  static MediaKind? classifyUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    final path = (uri?.path ?? trimmed.split('?').first.split('#').first)
        .toLowerCase();
    final lastSlash = path.lastIndexOf('/');
    final segment = lastSlash >= 0 ? path.substring(lastSlash + 1) : path;
    final dot = segment.lastIndexOf('.');
    if (dot < 0 || dot == segment.length - 1) return null;
    final ext = segment.substring(dot + 1);
    if (_videoExtensions.contains(ext)) return MediaKind.video;
    if (_audioExtensions.contains(ext)) return MediaKind.audio;
    if (_imageExtensions.contains(ext)) return MediaKind.image;
    return null;
  }

  /// Synchronous classification for a [MediaAttachment].
  ///
  /// Honors explicit `video` / `gifv` / `audio` types from the server, and also
  /// catches video/audio URLs that were mislabeled as `image` or `unknown`.
  static MediaKind classifyAttachmentSync(MediaAttachment attachment) {
    final declared = attachment.type.trim().toLowerCase();
    if (declared == 'gifv') return MediaKind.gifv;
    if (declared == 'video') return MediaKind.video;
    if (declared == 'audio') return MediaKind.audio;

    final byUrl = classifyUrl(attachment.url);
    if (byUrl != null && byUrl.isPlayable) return byUrl;

    if (declared == 'image') return MediaKind.image;
    return byUrl ?? MediaKind.unknown;
  }

  /// Returns `true` when [attachment] does not have an unambiguous image
  /// extension and is not already classified as playable video/audio, meaning
  /// an HTTP `Content-Type` probe can clarify its true media kind.
  static bool needsMimeProbe(MediaAttachment attachment) {
    final url = attachment.url.trim();
    if (url.isEmpty) return false;
    final syncKind = classifyAttachmentSync(attachment);
    if (syncKind.isPlayable) return false;
    if (syncKind == MediaKind.unknown) return true;
    // Declared as 'image', but URL has no recognizable image extension.
    return classifyUrl(url) != MediaKind.image;
  }

  /// Returns `true` if [attachment.previewUrl] looks like a displayable still
  /// image rather than pointing directly at a video or audio file.
  static bool hasImagePreview(MediaAttachment attachment) {
    final preview = attachment.previewUrl.trim();
    if (preview.isEmpty) return false;
    final previewKind = classifyUrl(preview);
    if (previewKind != null && previewKind.isPlayable) return false;
    // If previewUrl is identical to a playable attachment's main URL, don't
    // try to decode the video/audio bytes with Image.network.
    if (preview == attachment.url.trim() &&
        classifyAttachmentSync(attachment).isPlayable) {
      return false;
    }
    return true;
  }

  /// Extracts a human-readable filename or host label from a media URL.
  static String displayLabel(String url, {String? fallback}) {
    final uri = Uri.tryParse(url.trim());
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final last = uri.pathSegments.last.trim();
      if (last.isNotEmpty) return Uri.decodeComponent(last);
    }
    if (fallback != null && fallback.trim().isNotEmpty) {
      return fallback.trim();
    }
    return uri?.host ?? url;
  }

  /// Returns the cached [MediaKind] for [url], if previously probed.
  MediaKind? cachedKind(String url) => _cache[url.trim()];

  /// Resolves the [MediaKind] of [attachment], using synchronous hints first
  /// and falling back to an HTTP `HEAD` (or 1-byte `Range` `GET`) MIME probe
  /// when the URL's type is ambiguous or [forceProbe] is `true`.
  Future<MediaKind> resolveAttachment(
    MediaAttachment attachment, {
    bool forceProbe = false,
  }) async {
    final syncKind = classifyAttachmentSync(attachment);
    if (syncKind.isPlayable && !forceProbe) return syncKind;

    final url = attachment.url.trim();
    if (url.isEmpty) return syncKind;

    if (!forceProbe && !needsMimeProbe(attachment)) {
      return syncKind;
    }

    final probed = await resolveUrl(url);
    if (probed != null && probed != MediaKind.unknown) {
      if (attachment.type.trim().toLowerCase() == 'gifv' &&
          probed == MediaKind.video) {
        return MediaKind.gifv;
      }
      return probed;
    }
    return syncKind;
  }

  /// Probes [url] for its HTTP `Content-Type` header and caches the result.
  Future<MediaKind?> resolveUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    final cached = _cache[trimmed];
    if (cached != null) return cached;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return classifyUrl(trimmed);
    }

    MediaKind? detected;
    try {
      final headResp = await _client
          .head(uri)
          .timeout(const Duration(seconds: 5));
      if (headResp.statusCode >= 200 && headResp.statusCode < 400) {
        detected = classifyMimeType(headResp.headers['content-type']);
      }
      // Some servers reject HEAD (405/403/501) or omit Content-Type on HEAD;
      // fall back to a 1-byte range GET so we never download the whole file.
      if (detected == null &&
          (headResp.statusCode == 405 ||
              headResp.statusCode == 403 ||
              headResp.statusCode == 501 ||
              (headResp.statusCode >= 200 && headResp.statusCode < 400))) {
        final rangeReq = http.Request('GET', uri)
          ..headers['Range'] = 'bytes=0-0';
        final streamed = await _client
            .send(rangeReq)
            .timeout(const Duration(seconds: 5));
        detected = classifyMimeType(streamed.headers['content-type']);
        // Drain/cancel the 1-byte body immediately so the socket closes cleanly.
        await streamed.stream.listen((_) {}).cancel();
      }
    } catch (_) {
      // Network/CORS/timeout error: fall back to extension classification.
    }

    final result = detected ?? classifyUrl(trimmed) ?? MediaKind.unknown;
    _putCache(trimmed, result);
    return result;
  }

  void _putCache(String url, MediaKind kind) {
    if (_cache.length >= maxCacheEntries && !_cache.containsKey(url)) {
      _cache.remove(_cache.keys.first);
    }
    _cache[url] = kind;
  }

  void clearCache() => _cache.clear();

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
