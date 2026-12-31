import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// «Otra persona lo cambió antes» se contesta con `PT409`. PostgREST 14 toma
/// un `40001` por un tropiezo y repite la transacción sin tope: la app espera
/// hasta el corte y la base da vueltas sola. El 31 de diciembre de 2026 eran
/// 77 funciones (`20261231760000_a_conflict_answers_at_once.sql`); la forma de
/// la base la mira `supabase/tests/a_conflict_answers_at_once.sql`.
void main() {
  test('ninguna migración nueva contesta un choque con 40001', () {
    final raises = RegExp(
      r"errcode\s*=\s*'(40001|serialization_failure)'"
      r"|raise\s+(exception\s+)?(serialization_failure|sqlstate\s+'40001')",
      caseSensitive: false,
    );
    final found = <String>[];
    for (final file in Directory('supabase/migrations').listSync()) {
      final name = file.uri.pathSegments.last;
      final version = RegExp(r'^\d{14}').stringMatch(name);
      if (file is! File ||
          version == null ||
          version.compareTo('20261231760000') <= 0) {
        continue;
      }
      final code = file
          .readAsLinesSync()
          .map((line) => line.split('--').first)
          .join('\n');
      if (raises.hasMatch(code)) found.add(name);
    }
    expect(found, isEmpty,
        reason: 'Con PT409 llega al tiro, como un 409. 40001 sólo sirve '
            'cuando la misma transacción, repetida, pasa.');
  });
}
