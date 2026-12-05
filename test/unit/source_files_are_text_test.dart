import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A Dart source with a raw control byte (a NUL or a 0x1F typed inside a
/// string) reads as binary to `file`, `grep` and git: a search of the
/// repository skips it without a word, and the release-notes generator refuses
/// the record that names it («Binary content cannot establish a reviewed
/// release change»). Found on 2026-12-05 in two inventory files; the escape
/// (`\u0000`, `\u001f`) is the same string and keeps the file text.
void main() {
  test('no Dart source carries a raw control byte', () {
    final offenders = <String>[];
    for (final root in const ['lib', 'test']) {
      for (final entity in Directory(root).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final bytes = entity.readAsBytesSync();
        for (final byte in bytes) {
          if (byte < 0x20 && byte != 0x09 && byte != 0x0a && byte != 0x0d) {
            offenders.add(entity.path);
            break;
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Escribe el carácter escapado (\\u0000, \\u001f) en vez del '
          'byte crudo: el archivo vuelve a ser texto y vale lo mismo.',
    );
  });
}
