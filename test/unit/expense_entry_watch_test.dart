import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_entry_check.dart';
import 'package:vinabike_erp/modules/accounting/services/expense_entry_watch.dart';

ExpenseEntry _entry(String text, {double total = 0, String supplier = ''}) => (
      text: text,
      supplierId: null,
      supplierName: supplier,
      total: total,
      day: DateTime(2026, 12, 16),
      document: '',
    );

void main() {
  test('pregunta al dejar de escribir, una vez, y vale lo último', () {
    fakeAsync((clock) {
      final asked = <String>[];
      final answers = <String, Completer<ExpenseEntryCheck>>{};
      final watch = ExpenseEntryWatch((entry) {
        asked.add(entry.text);
        return (answers[entry.text] = Completer()).future;
      });
      var told = 0;
      watch.addListener(() => told++);

      for (final text in ['x1 c', 'x1 cad', 'x1 cadena']) {
        watch.look(_entry(text));
        clock.elapse(const Duration(milliseconds: 100));
      }
      expect(asked, isEmpty);
      clock.elapse(const Duration(milliseconds: 500));
      expect(asked, ['x1 cadena']);

      // Mientras contesta se siguió escribiendo: esa respuesta ya no vale.
      watch.look(_entry('x1 cadena 10v'));
      answers['x1 cadena']!.complete(const ExpenseEntryCheck(accountId: 'a'));
      clock.elapse(const Duration(milliseconds: 500));
      expect(told, 0);
      expect(asked.last, 'x1 cadena 10v');
      answers['x1 cadena 10v']!
          .complete(const ExpenseEntryCheck(accountId: 'b'));
      clock.flushMicrotasks();
      expect((told, watch.check.accountId), (1, 'b'));

      // Un cambio que no cambia nada no vuelve a preguntar.
      watch.look(_entry('x1 cadena 10v'));
      clock.elapse(const Duration(seconds: 1));
      expect(asked, hasLength(2));

      // Al limpiar el formulario se borra lo dicho, sin preguntar.
      watch.look(_entry(''));
      clock.elapse(const Duration(seconds: 1));
      expect((asked.length, told, watch.check.accountId), (2, 2, null));
      watch.dispose();
    });
  });

  test('si la pregunta falla, el formulario sigue igual', () {
    fakeAsync((clock) {
      final watch = ExpenseEntryWatch((_) async => throw StateError('sin red'));
      var told = 0;
      watch.addListener(() => told++);
      watch.look(_entry('flete', total: 13150, supplier: 'Fletes Prueba'));
      clock.elapse(const Duration(seconds: 1));
      expect((told, watch.check.noted), (0, null));
      watch.dispose();
    });
  });

  test('lee la respuesta de la base', () {
    final check = ExpenseEntryCheck.fromJson({
      'v': 1,
      'account_id': null,
      'noted': {
        'id': 'g1',
        'number': 'GTO-09166',
        'total': 13150,
        'issued_on': '2026-12-16',
        'supplier': 'Fletes Prueba',
        'text': null,
      },
    });
    expect(check.accountId, isNull);
    expect(check.noted!.number, 'GTO-09166');
    expect(check.noted!.day, DateTime(2026, 12, 16));
    expect(
      ExpenseEntryCheck.fromJson({'v': 1, 'account_id': 'c', 'noted': null})
          .noted,
      isNull,
    );
  });
}
