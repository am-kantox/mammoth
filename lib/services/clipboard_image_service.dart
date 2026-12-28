import 'dart:typed_data';

import 'clipboard_image_web.dart'
    if (dart.library.io) 'clipboard_image_io.dart'
    as impl;

/// An image read from the system clipboard.
class ClipboardImage {
  const ClipboardImage({required this.bytes, required this.filename});

  final Uint8List bytes;
  final String filename;
}

/// Cross-platform clipboard image reader (Android, iOS, macOS, Linux Wayland/X11, Web).
class ClipboardImageService {
  ClipboardImageService._();

  static Future<ClipboardImage?> readImage() => impl.readClipboardImage();

  /// Infers a file extension from image magic bytes.
  static String extensionForBytes(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return 'png';
  }
}
