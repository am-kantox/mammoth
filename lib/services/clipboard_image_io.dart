import 'dart:io';
import 'dart:typed_data';

import 'package:pasteboard/pasteboard.dart';

import 'clipboard_image_service.dart';

Future<ClipboardImage?> readClipboardImage() async {
  // On Linux Wayland, try wl-paste first so screenshots & copied images work
  // seamlessly even when XWayland clipboard bridging is inactive.
  if (Platform.isLinux) {
    final waylandImage = await _readLinuxWayland();
    if (waylandImage != null) return waylandImage;
  }

  try {
    final bytes = await Pasteboard.image;
    if (bytes != null && bytes.isNotEmpty) {
      return _wrap(bytes);
    }
  } catch (_) {}

  if (Platform.isLinux) {
    final x11Image = await _readLinuxXclip();
    if (x11Image != null) return x11Image;
  }

  return null;
}

ClipboardImage _wrap(Uint8List bytes, {String? forcedExt}) {
  final ext = forcedExt ?? ClipboardImageService.extensionForBytes(bytes);
  final stamp = DateTime.now().millisecondsSinceEpoch;
  return ClipboardImage(bytes: bytes, filename: 'clipboard_$stamp.$ext');
}

Future<ClipboardImage?> _readLinuxWayland() async {
  try {
    final typesResult = await Process.run('wl-paste', ['--list-types']);
    if (typesResult.exitCode != 0) return null;
    final types = (typesResult.stdout as String)
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();

    const preferred = [
      ('image/png', 'png'),
      ('image/jpeg', 'jpg'),
      ('image/webp', 'webp'),
    ];
    for (final (mime, ext) in preferred) {
      if (!types.contains(mime)) continue;
      final imgResult = await Process.run('wl-paste', [
        '--no-newline',
        '--type',
        mime,
      ], stdoutEncoding: null);
      if (imgResult.exitCode == 0 && imgResult.stdout is List<int>) {
        final bytes = Uint8List.fromList(imgResult.stdout as List<int>);
        if (bytes.isNotEmpty) return _wrap(bytes, forcedExt: ext);
      }
    }
  } catch (_) {}
  return null;
}

Future<ClipboardImage?> _readLinuxXclip() async {
  const preferred = [
    ('image/png', 'png'),
    ('image/jpeg', 'jpg'),
    ('image/webp', 'webp'),
  ];
  for (final (mime, ext) in preferred) {
    try {
      final result = await Process.run('xclip', [
        '-selection',
        'clipboard',
        '-t',
        mime,
        '-o',
      ], stdoutEncoding: null);
      if (result.exitCode == 0 && result.stdout is List<int>) {
        final bytes = Uint8List.fromList(result.stdout as List<int>);
        if (bytes.isNotEmpty) return _wrap(bytes, forcedExt: ext);
      }
    } catch (_) {}
  }
  return null;
}
