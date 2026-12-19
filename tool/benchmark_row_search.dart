// Run with dart run tool/benchmark_row_search.dart. No app or database needed.
import 'dart:io';

import 'package:vinabike_erp/shared/utils/row_search.dart';

void main() {
  final rows = List.generate(
      3000,
      (i) => [
            'PG-${i.toString().padLeft(5, '0')}',
            i.isEven ? 'José Pérez' : 'Inés Muñoz',
            i % 3 == 0 ? 'Oxford urbana' : 'Montaña aluminio',
            'Revisión de la transmisión y ajuste de frenos',
            '+56 9 8765 ${i.toString().padLeft(4, '0')}',
            '12.345.678-K',
            'En reparación',
          ]);
  const cases = {'perez oxford': 500, '98765': 3000, 'ausente': 0};
  for (final entry in cases.entries) {
    final micros = <int>[];
    for (var run = -15; run < 80; run++) {
      final clock = Stopwatch()..start();
      final query = RowSearch(entry.key);
      var hits = 0;
      for (final fields in rows) {
        if (query.matches(fields)) hits++;
      }
      clock.stop();
      if (hits != entry.value) throw StateError('Incorrect hit count: $hits');
      if (run >= 0) micros.add(clock.elapsedMicroseconds);
    }
    micros.sort();
    String ms(int index) => (micros[index] / 1000).toStringAsFixed(2);
    stdout.writeln(
        '${entry.key} (${entry.value}): p50 ${ms(39)} ms, p95 ${ms(75)} ms');
  }
}
