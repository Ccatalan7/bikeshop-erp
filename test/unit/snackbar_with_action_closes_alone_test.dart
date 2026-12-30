import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Flutter deja pegado todo aviso que trae una acción: `persist` vale `true`
/// cuando `action` no es nula. El 2026-12-17 había 40 en la app, y cada uno
/// tapaba la parte de abajo hasta que alguien lo tocara.
///
/// Un aviso que de verdad deba quedarse lo dice con `persist: true`.
void main() {
  /// Las que faltan están en un archivo de otro trabajo: sólo pueden bajar.
  const pending = {'lib/modules/bikeshop/pages/pegas_table_page.dart': 11};

  test('un aviso con acción dice si se cierra solo', () {
    final silent = <String, int>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final start in RegExp(r'\bSnackBar\(').allMatches(source)) {
        var depth = 1;
        var end = start.end;
        while (depth > 0 && end < source.length) {
          final char = source[end++];
          if (char == '(') depth++;
          if (char == ')') depth--;
        }
        final block = source.substring(start.start, end);
        // La acción puede llegar en una variable: basta con que haya una.
        if (block.contains(RegExp(r'\baction:')) &&
            !block.contains('persist:')) {
          silent.update(file.path, (many) => many + 1, ifAbsent: () => 1);
        }
      }
    }
    for (final MapEntry(key: path, value: many) in pending.entries) {
      expect(silent.remove(path) ?? 0, lessThanOrEqualTo(many), reason: path);
    }
    expect(silent, isEmpty);
  });
}
