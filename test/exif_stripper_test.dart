import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/core/exif_stripper.dart';

void main() {
  group('ExifStripper', () {
    test(
      'strips JPEG APP1 (EXIF) and COM segments while preserving JFIF and SOS',
      () {
        final jpeg = Uint8List.fromList([
          0xFF, 0xD8, // SOI
          0xFF, 0xE0, 0x00, 0x06, 0x4A, 0x46, 0x49, 0x46, // APP0 (keep)
          0xFF,
          0xE1,
          0x00,
          0x08,
          0x45,
          0x78,
          0x69,
          0x66,
          0x00,
          0x00, // APP1 EXIF (strip)
          0xFF, 0xFE, 0x00, 0x05, 0x48, 0x69, 0x21, // COM (strip)
          0xFF, 0xDA, 0x00, 0x04, 0x11, 0x22, // SOS + scan data (keep)
          0xFF, 0xD9, // EOI
        ]);

        final stripped = ExifStripper.strip(jpeg);
        expect(
          stripped,
          Uint8List.fromList([
            0xFF,
            0xD8,
            0xFF,
            0xE0,
            0x00,
            0x06,
            0x4A,
            0x46,
            0x49,
            0x46,
            0xFF,
            0xDA,
            0x00,
            0x04,
            0x11,
            0x22,
            0xFF,
            0xD9,
          ]),
        );
      },
    );

    test('strips PNG eXIf and tEXt chunks while keeping IHDR and IEND', () {
      List<int> pngChunk(String type, List<int> data) {
        final len = data.length;
        return [
          (len >> 24) & 0xFF,
          (len >> 16) & 0xFF,
          (len >> 8) & 0xFF,
          len & 0xFF,
          ...type.codeUnits,
          ...data,
          0, 0, 0, 0, // dummy CRC
        ];
      }

      final sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      final ihdr = pngChunk('IHDR', [1, 2, 3, 4]);
      final exif = pngChunk('eXIf', [9, 9, 9]);
      final text = pngChunk('tEXt', [8, 8]);
      final iend = pngChunk('IEND', []);

      final png = Uint8List.fromList([
        ...sig,
        ...ihdr,
        ...exif,
        ...text,
        ...iend,
      ]);
      final stripped = ExifStripper.strip(png);
      expect(stripped, Uint8List.fromList([...sig, ...ihdr, ...iend]));
    });

    test('strips WebP EXIF chunk and clears VP8X EXIF flag bit', () {
      List<int> riffChunk(String fourcc, List<int> data) {
        final len = data.length;
        return [
          ...fourcc.codeUnits,
          len & 0xFF,
          (len >> 8) & 0xFF,
          (len >> 16) & 0xFF,
          (len >> 24) & 0xFF,
          ...data,
          if (len.isOdd) 0,
        ];
      }

      // VP8X with EXIF bit (0x08) set.
      final vp8x = riffChunk('VP8X', [0x08, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      final exif = riffChunk('EXIF', [1, 2, 3, 4]);
      final vp8 = riffChunk('VP8 ', [5, 6, 7, 8]);
      final body = [...'WEBP'.codeUnits, ...vp8x, ...exif, ...vp8];
      final riffSize = body.length;
      final webp = Uint8List.fromList([
        ...'RIFF'.codeUnits,
        riffSize & 0xFF,
        (riffSize >> 8) & 0xFF,
        (riffSize >> 16) & 0xFF,
        (riffSize >> 24) & 0xFF,
        ...body,
      ]);

      final stripped = ExifStripper.strip(webp);
      // Should be shorter by the 12-byte EXIF chunk.
      expect(stripped.length, webp.length - exif.length);
      // VP8X flags byte at offset 20 should now have EXIF bit cleared.
      expect(stripped[20] & 0x08, 0);
    });
  });
}
