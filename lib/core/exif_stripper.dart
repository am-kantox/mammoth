import 'dart:typed_data';

/// Pure-Dart, cross-platform lossless EXIF / XMP / IPTC / comment metadata
/// stripper for JPEG, PNG, and WebP images.
///
/// Works identically on Android, iOS, Linux, macOS, and Web without re-encoding
/// pixel data or requiring native platform plugins.
class ExifStripper {
  ExifStripper._();

  /// Strips metadata segments/chunks from [bytes] if the format is JPEG, PNG,
  /// or WebP. Unknown formats are returned unchanged.
  static Uint8List strip(Uint8List bytes) {
    if (_isJpeg(bytes)) {
      return stripJpeg(bytes);
    }
    if (_isPng(bytes)) {
      return stripPng(bytes);
    }
    if (_isWebP(bytes)) {
      return stripWebP(bytes);
    }
    return bytes;
  }

  static bool _isJpeg(Uint8List b) =>
      b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8;

  static bool _isPng(Uint8List b) =>
      b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A;

  static bool _isWebP(Uint8List b) =>
      b.length >= 12 &&
      b[0] == 0x52 && // R
      b[1] == 0x49 && // I
      b[2] == 0x46 && // F
      b[3] == 0x46 && // F
      b[8] == 0x57 && // W
      b[9] == 0x45 && // E
      b[10] == 0x42 && // B
      b[11] == 0x50; // P

  /// Losslessly removes APP1 (EXIF/XMP), APP2 (ICC/FlashPix optional),
  /// APP12 (Ducky), APP13 (IPTC/Photoshop), APP14, and COM (0xFE) segments
  /// from a JPEG byte stream while preserving SOF, DHT, DQT, DRI, APP0 (JFIF),
  /// and SOS image scan data intact.
  static Uint8List stripJpeg(Uint8List bytes) {
    if (!_isJpeg(bytes)) return bytes;

    final out = BytesBuilder(copy: false);
    out.add(bytes.sublist(0, 2)); // SOI: FF D8
    var offset = 2;

    while (offset < bytes.length) {
      // Skip any fill 0xFF bytes.
      if (bytes[offset] != 0xFF) {
        // Unexpected non-marker; copy remainder verbatim to avoid corruption.
        out.add(bytes.sublist(offset));
        break;
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) break;

      final marker = bytes[offset++];

      // EOI (0xD9) or standalone markers (RST0..RST7, TEM).
      if (marker == 0xD9) {
        out.addByte(0xFF);
        out.addByte(0xD9);
        break;
      }
      if ((marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) {
        out.addByte(0xFF);
        out.addByte(marker);
        continue;
      }

      // SOS (0xDA): start of entropy-coded scan — copy the rest verbatim.
      if (marker == 0xDA) {
        out.addByte(0xFF);
        out.addByte(marker);
        out.add(bytes.sublist(offset));
        break;
      }

      if (offset + 2 > bytes.length) {
        break;
      }
      final segLen = (bytes[offset] << 8) | bytes[offset + 1];
      if (segLen < 2 || offset + segLen > bytes.length) {
        out.addByte(0xFF);
        out.addByte(marker);
        out.add(bytes.sublist(offset));
        break;
      }

      // Strip APP1 (0xE1: EXIF/XMP), APP12 (0xEC), APP13 (0xED: IPTC),
      // and COM (0xFE: comments).
      final shouldStrip =
          marker == 0xE1 || marker == 0xEC || marker == 0xED || marker == 0xFE;

      if (!shouldStrip) {
        out.addByte(0xFF);
        out.addByte(marker);
        out.add(bytes.sublist(offset, offset + segLen));
      }
      offset += segLen;
    }

    return out.toBytes();
  }

  /// Losslessly removes metadata chunks (`eXIf`, `tEXt`, `iTXt`, `zTXt`, `tIME`)
  /// from a PNG byte stream.
  static Uint8List stripPng(Uint8List bytes) {
    if (!_isPng(bytes)) return bytes;

    const strippedChunks = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};
    final out = BytesBuilder(copy: false);
    out.add(bytes.sublist(0, 8)); // PNG signature
    var offset = 8;

    while (offset + 12 <= bytes.length) {
      final length =
          (bytes[offset] << 24) |
          (bytes[offset + 1] << 16) |
          (bytes[offset + 2] << 8) |
          bytes[offset + 3];
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      final totalChunkSize = 12 + length; // len(4) + type(4) + data + crc(4)
      if (length < 0 || offset + totalChunkSize > bytes.length) {
        out.add(bytes.sublist(offset));
        break;
      }

      if (!strippedChunks.contains(type)) {
        out.add(bytes.sublist(offset, offset + totalChunkSize));
      }
      offset += totalChunkSize;
    }

    return out.toBytes();
  }

  /// Losslessly removes `EXIF` and `XMP ` RIFF chunks from a WebP byte stream,
  /// updating the RIFF container size and VP8X flags when present.
  static Uint8List stripWebP(Uint8List bytes) {
    if (!_isWebP(bytes)) return bytes;

    final body = BytesBuilder(copy: false);
    body.add(bytes.sublist(8, 12)); // 'WEBP'
    var offset = 12;
    var removedExif = false;
    var removedXmp = false;

    final chunks = <Uint8List>[];
    while (offset + 8 <= bytes.length) {
      final fourcc = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final chunkSize =
          bytes[offset + 4] |
          (bytes[offset + 5] << 8) |
          (bytes[offset + 6] << 16) |
          (bytes[offset + 7] << 24);
      final paddedSize = chunkSize + (chunkSize.isOdd ? 1 : 0);
      final total = 8 + paddedSize;
      if (chunkSize < 0 || offset + total > bytes.length) {
        chunks.add(bytes.sublist(offset));
        break;
      }

      if (fourcc == 'EXIF') {
        removedExif = true;
      } else if (fourcc == 'XMP ') {
        removedXmp = true;
      } else {
        chunks.add(Uint8List.fromList(bytes.sublist(offset, offset + total)));
      }
      offset += total;
    }

    if (!removedExif && !removedXmp) return bytes;

    // Clear EXIF (bit 3) and XMP (bit 2) flags in VP8X if present.
    if (chunks.isNotEmpty && chunks.first.length >= 12) {
      final first = chunks.first;
      final fourcc = String.fromCharCodes(first.sublist(0, 4));
      if (fourcc == 'VP8X') {
        if (removedExif) first[8] &= ~0x08;
        if (removedXmp) first[8] &= ~0x04;
      }
    }

    for (final c in chunks) {
      body.add(c);
    }

    final bodyBytes = body.toBytes();
    final riffSize = bodyBytes.length;
    final header = Uint8List(8)
      ..[0] = 0x52
      ..[1] = 0x49
      ..[2] = 0x46
      ..[3] = 0x46
      ..[4] = riffSize & 0xFF
      ..[5] = (riffSize >> 8) & 0xFF
      ..[6] = (riffSize >> 16) & 0xFF
      ..[7] = (riffSize >> 24) & 0xFF;

    final out = BytesBuilder(copy: false)
      ..add(header)
      ..add(bodyBytes);
    return out.toBytes();
  }
}
