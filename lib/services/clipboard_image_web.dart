import 'package:pasteboard/pasteboard.dart';

import 'clipboard_image_service.dart';

Future<ClipboardImage?> readClipboardImage() async {
  try {
    final bytes = await Pasteboard.image;
    if (bytes != null && bytes.isNotEmpty) {
      final ext = ClipboardImageService.extensionForBytes(bytes);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      return ClipboardImage(bytes: bytes, filename: 'clipboard_$stamp.$ext');
    }
  } catch (_) {}
  return null;
}
