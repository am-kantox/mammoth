import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards against reintroducing synchronous `dart:io` filesystem calls under
/// `lib/`, which block the Flutter UI isolate and cause frame stalls/freezes.
void main() {
  final syncIoPattern = RegExp(
    r'\.(?:exists|stat|readAsBytes|readAsString|readAsLines|writeAsBytes|'
    r'writeAsString|list|delete|create|createTemp|rename|copy|open|length|'
    r'lastAccessed|lastModified|setLastAccessed|setLastModified|'
    r'resolveSymbolicLinks|flush)Sync\s*\(',
  );

  test('lib/ contains no synchronous dart:io filesystem calls', () async {
    final libDir = Directory('lib');
    expect(await libDir.exists(), isTrue);

    final violations = <String>[];
    await for (final entity in libDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = await entity.readAsLines();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        if (syncIoPattern.hasMatch(line)) {
          violations.add('${entity.path}:${i + 1}: ${trimmed.trim()}');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'Synchronous disk I/O blocks the Flutter UI thread. Use async '
          'dart:io methods instead:\n${violations.join('\n')}',
    );
  });
}
