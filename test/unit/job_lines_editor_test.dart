import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_edits.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_lines_editor.dart';

import '../support/fake_job_lines_gateway.dart';
import '../support/job_page_samples.dart' show jobPageProduct;
import 'job_line_edits_test.dart' show knowing;

void main() {
  /// Corre [body] con el reloj en la mano y las líneas ya leídas.
  void editing(
    void Function(
            FakeAsync clock, JobLinesEditor lines, FakeJobLinesGateway base)
        body, {
    List<MechanicJobItem>? rows,
  }) =>
      fakeAsync((clock) {
        final base = FakeJobLinesGateway(rows ??
            [
              jobLine('a', name: 'CADENA KMC', price: 12000, productId: 'p-a'),
              jobLine('b',
                  name: 'Purga de freno', price: 9000, isService: true),
              jobLine('c', name: 'PASTILLAS', quantity: 2, price: 8000),
            ]);
        var keys = 0;
        final lines = JobLinesEditor('j-1', base, newKey: () => 'k-${++keys}');
        // La página relee al guardar.
        lines.onSaved = () async {
          final mark = lines.mark;
          final now = await base.read('j-1');
          lines.adopt(now, since: mark);
        };
        lines.adopt(base.rows.toList(), since: lines.mark);
        body(clock, lines, base);
        lines.dispose();
        clock.elapse(const Duration(minutes: 5));
      });

  MechanicJobItem priced(MechanicJobItem line, double price) =>
      jobLineWith(line, unitPrice: price);

  test('lo escrito se ve al tiro y sale una sola vez, al dejar el campo', () {
    editing((clock, lines, base) {
      for (final price in [1.0, 15.0, 150.0, 1500.0, 15000.0]) {
        lines.edit('a', (line) => priced(line, price));
      }
      expect(lines.lineOf('a')!.totalPrice, 15000);
      expect(lines.isAhead, isTrue);
      clock.elapse(const Duration(seconds: 3));
      expect(base.saves, isEmpty, reason: 'sigue en el campo');
      lines.commit();
      clock.flushMicrotasks();
      expect(base.saves, hasLength(1));
      expect(base.saves.single, hasLength(3), reason: 'va el trabajo entero');
      expect(base.row('a').unitPrice, 15000);
      expect(lines.notice!.text, 'Guardado');
      expect(lines.isAhead, isFalse);
    });
  });

  test('entrar y salir sin cambiar nada no guarda', () {
    editing((clock, lines, base) {
      lines.edit('a', (line) => priced(line, 5));
      lines.edit('a', (line) => priced(line, 12000));
      lines.commit();
      clock.flushMicrotasks();
      expect(base.saves, isEmpty);
      expect(lines.notice, isNull);
    });
  });

  test('tres «+» son un guardado, y «Deshacer» devuelve los tres', () {
    editing((clock, lines, base) {
      for (var i = 0; i < 3; i++) {
        lines.step('c', 1);
        clock.elapse(const Duration(milliseconds: 200));
      }
      expect(lines.lineOf('c')!.quantity, 5);
      clock.elapse(const Duration(seconds: 1));
      expect(base.saves, hasLength(1));
      expect(base.row('c').quantity, 5);
      lines.undo();
      clock.flushMicrotasks();
      expect(base.row('c').quantity, 2);
      expect(lines.notice, isNull);
    });
  });

  test('no baja de una: para sacarla está «Quitar»', () {
    editing((clock, lines, base) {
      lines.step('a', -1);
      clock.elapse(const Duration(seconds: 1));
      expect(lines.lineOf('a')!.quantity, 1);
      expect(base.saves, isEmpty);
    });
  });

  test('a los diez segundos ya no se deshace', () {
    editing((clock, lines, base) {
      lines.change('a', (line) => priced(line, 1));
      clock.flushMicrotasks();
      clock.elapse(const Duration(seconds: 9));
      expect(lines.notice!.action, 'Deshacer');
      clock.elapse(const Duration(seconds: 2));
      expect(lines.notice, isNull);
      lines.undo();
      clock.flushMicrotasks();
      expect(base.row('a').unitPrice, 1);
    });
  });

  group('«Quitar»', () {
    test('sale de la vista al tiro y de la base cuando ya no se deshace', () {
      editing((clock, lines, base) {
        lines.remove('b');
        clock.elapse(const Duration(seconds: 5));
        expect([for (final line in lines.shown) line.id], ['a', 'c']);
        expect(lines.notice!.text, 'Quitado: Purga de freno');
        expect(base.saves, isEmpty);
        clock.elapse(const Duration(seconds: 6));
        expect([for (final row in base.rows) row.id], ['a', 'c']);
        expect(lines.notice, isNull);
      });
    });

    test('al deshacer vuelve la misma, en su lugar', () {
      editing((clock, lines, base) {
        lines.remove('b');
        lines.undo();
        clock.elapse(const Duration(seconds: 20));
        expect([for (final line in lines.shown) line.id], ['a', 'b', 'c']);
        expect(base.saves, isEmpty, reason: 'la base nunca se enteró');
      });
    });

    test('otro cambio la deja salir con él', () {
      editing((clock, lines, base) {
        lines.remove('b');
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(base.saves, hasLength(1));
        expect([for (final row in base.rows) row.id], ['a', 'c']);
        expect(base.row('a').unitPrice, 13000);
      });
    });

    test('dos seguidas: la primera sale y la segunda espera', () {
      editing((clock, lines, base) {
        lines.remove('a');
        lines.remove('b');
        clock.flushMicrotasks();
        expect([for (final row in base.rows) row.id], ['b', 'c']);
        lines.undo();
        clock.flushMicrotasks();
        expect([for (final line in lines.shown) line.id], ['b', 'c']);
      });
    });

    test('un guardado que venía en camino no se la lleva antes', () {
      editing((clock, lines, base) {
        base.hold = Completer();
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        lines.remove('b');
        base.hold!.complete();
        base.hold = null;
        clock.elapse(const Duration(seconds: 1));
        expect(base.saves, hasLength(1));
        expect([for (final row in base.rows) row.id], ['a', 'b', 'c']);
        lines.undo();
        expect(lines.lineOf('b'), isNotNull);
      });
    });
  });

  group('agregar', () {
    test('se ve al tiro, sale con su rueda y conserva su llave', () {
      editing((clock, lines, base) {
        base
          ..known = knowing(const {
            'cassette': {'__template_key': 'cassette', 'cassette_speeds': 11},
          })
          ..holdKnown = Completer();
        final key = lines.add(
          jobPageProduct('cassette', name: 'CASSETTE 11V', price: 35000),
          jobBikeId: 'b-1',
        );
        expect(lines.lineOf(key)!.unitPrice, 35000);
        expect(lines.notice!.text, 'Agregado: Cassette 11V');
        clock.elapse(const Duration(milliseconds: 300));
        expect(base.saves, isEmpty, reason: 'espera su ficha técnica');
        base.holdKnown!.complete();
        clock.flushMicrotasks();
        expect(base.saves, hasLength(1));
        final row = base.rows.last;
        expect((row.id != key, row.location), (true, BikeMemoryLocation.rear));
        expect(row.serviceConfigurationData!['part_change'],
            {'key': 'rearCogs', 'value': 11});
        expect(lines.keyOf(row.id!), key);
        expect(lines.lineOf(key)!.id, row.id);
        lines.undo();
        clock.flushMicrotasks();
        expect(base.rows, hasLength(3));
      });
    });

    test('si la ficha no llega, se guarda igual y se completa después', () {
      editing((clock, lines, base) {
        base
          ..known = knowing(const {
            'cassette': {'__template_key': 'cassette', 'cassette_speeds': 11},
          })
          ..holdKnown = Completer();
        lines.add(jobPageProduct('cassette'), jobBikeId: 'b-1');
        clock.elapse(const Duration(seconds: 3));
        expect(base.rows.last.location, BikeMemoryLocation.none);
        base.holdKnown!.complete();
        clock.flushMicrotasks();
        expect(base.rows.last.location, BikeMemoryLocation.rear);
        expect(base.rows, hasLength(4), reason: 'no se agregó dos veces');
      });
    });

    test('lo escrito a mano parte sin precio y se le pone ahí mismo', () {
      editing((clock, lines, base) {
        final key = lines.addText(' Revisar ruido ', jobBikeId: 'b-1');
        lines.edit(key, (line) => priced(line, 4));
        clock.flushMicrotasks();
        expect(base.rows.last.unitPrice, 0, reason: 'el precio va a medias');
        lines.edit(key, (line) => priced(line, 4000));
        lines.commit();
        clock.flushMicrotasks();
        final row = base.rows.last;
        expect((row.productName, row.itemType, row.unitPrice),
            ('Revisar ruido', 'adhoc', 4000));
        expect(base.rows, hasLength(4));
      });
    });

    test('quitar una que todavía viaja la borra una sola vez', () {
      editing((clock, lines, base) {
        base.hold = Completer();
        final key = lines.addText('Error', jobBikeId: 'b-1');
        clock.flushMicrotasks();
        lines.remove(key);
        base.hold!.complete();
        base.hold = null;
        clock.elapse(const Duration(seconds: 12));
        expect([for (final row in base.rows) row.id], ['a', 'b', 'c']);
        expect(lines.shown, hasLength(3));
      });
    });
  });

  group('otra persona en el mismo trabajo', () {
    test('se juntan los dos cambios y nadie pierde el suyo', () {
      editing((clock, lines, base) {
        base
          ..touch(
              'a',
              (line) => jobLineOnSide(
                  line, JobLineSide.rear, const JobLineProducts()))
          ..insert(jobLine('suya', price: 500));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect((base.row('a').unitPrice, base.row('a').location),
            (13000, BikeMemoryLocation.rear));
        expect(
            [for (final line in lines.shown) line.id], ['a', 'b', 'c', 'suya']);
        expect(base.saves, hasLength(2), reason: 'el primero lo rechazó');
      });
    });

    test('sobre el mismo precio queda el suyo, y se dice', () {
      editing((clock, lines, base) {
        base.touch('a', (line) => priced(line, 11000));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(base.row('a').unitPrice, 11000);
        expect(lines.lineOf('a')!.unitPrice, 11000);
        expect(lines.notice!.text, 'Otra persona cambió Cadena KMC');
        expect(lines.notice!.action, isNull);
      });
    });

    test('lo que llega mientras se escribe no borra lo escrito', () {
      editing((clock, lines, base) {
        lines.edit('a', (line) => priced(line, 13));
        base.touch('b', (line) => priced(line, 9500));
        lines.adopt(base.rows.toList(), since: lines.mark);
        expect(lines.lineOf('a')!.unitPrice, 13);
        expect(lines.lineOf('b')!.unitPrice, 9500);
        expect(base.saves, isEmpty);
      });
    });

    test('lo suyo no se devuelve por lo que aquí se está escribiendo', () {
      editing((clock, lines, base) {
        base.hold = Completer();
        lines.change('a', (line) => priced(line, 13000));
        lines.edit('c', (line) => jobLineWithNote(line, 'las de dis'));
        base.touch('c', (line) => jobLineWith(line, quantity: 5));
        base.hold!.complete();
        base.hold = null;
        clock.flushMicrotasks();
        (double, String?) inBase() =>
            (base.row('c').quantity, base.row('c').notes);
        expect(base.saves, hasLength(2), reason: 'el primero lo rechazó');
        expect(base.row('a').unitPrice, 13000);
        expect(inBase(), (5, null));
        lines.edit('c', (line) => jobLineWithNote(line, 'las de disco'));
        lines.commit();
        clock.flushMicrotasks();
        expect(inBase(), (5, 'las de disco'));
        lines.undo();
        clock.flushMicrotasks();
        expect(inBase(), (5, null));
      });
    });

    test('una lectura que partió antes de guardar ya no vale', () {
      editing((clock, lines, base) {
        final old = base.rows.toList();
        final mark = lines.mark;
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        lines.adopt(old, since: mark);
        expect(lines.lineOf('a')!.unitPrice, 13000);
      });
    });
  });

  test('un precio a medio escribir no sale con el guardado de otra línea', () {
    editing((clock, lines, base) {
      lines.change(
          'b',
          (line) =>
              jobLineOnSide(line, JobLineSide.rear, const JobLineProducts()));
      lines.edit('a', (line) => priced(line, 1));
      clock.flushMicrotasks();
      expect(base.row('b').location, BikeMemoryLocation.rear);
      expect(base.row('a').unitPrice, 12000);
      expect(lines.lineOf('a')!.unitPrice, 1, reason: 'en la pantalla sigue');
    });
  });

  test('de a un guardado: lo que cambia mientras tanto va en el que sigue', () {
    editing((clock, lines, base) {
      base.hold = Completer();
      lines.change('a', (line) => priced(line, 13000));
      clock.flushMicrotasks();
      lines.change('c', (line) => priced(line, 8500));
      lines.change('a', (line) => priced(line, 14000));
      clock.flushMicrotasks();
      expect(base.saves, hasLength(1));
      base.hold!.complete();
      base.hold = null;
      clock.flushMicrotasks();
      expect(base.saves, hasLength(2));
      expect((base.row('a').unitPrice, base.row('c').unitPrice), (14000, 8500));
    });
  });

  group('cuando no se puede', () {
    test('sin conexión lo dice, sigue solo y no pierde lo de después', () {
      editing((clock, lines, base) {
        base.isOffline = true;
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(lines.notice!.text, 'Sin conexión · se guarda al volver');
        lines.change('c', (line) => priced(line, 8500));
        clock.elapse(const Duration(seconds: 20));
        expect(base.saves, hasLength(1), reason: 'espera su turno');
        base.isOffline = false;
        clock.elapse(const Duration(seconds: 60));
        expect(
            (base.row('a').unitPrice, base.row('c').unitPrice), (13000, 8500));
        expect(lines.notice?.warns ?? false, isFalse);
      });
    });

    test('sin conexión también se deshace lo que se quitó', () {
      editing((clock, lines, base) {
        base.isOffline = true;
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        lines.remove('b');
        clock.flushMicrotasks();
        expect((lines.notice!.text, lines.notice!.action),
            ('Quitado: Purga de freno', 'Deshacer'));
        lines.undo();
        expect(lines.notice!.text, 'Sin conexión · se guarda al volver');
        base.isOffline = false;
        clock.elapse(const Duration(seconds: 60));
        expect([for (final row in base.rows) row.id], ['a', 'b', 'c']);
      });
    });

    test('un paso del trabajo no espera a que vuelva la conexión', () {
      editing((clock, lines, base) {
        base.isOffline = true;
        lines.change('a', (line) => priced(line, 13000));
        bool? done;
        unawaited(lines.settle().then((value) => done = value));
        clock.elapse(const Duration(seconds: 1));
        expect(done, isFalse);
        expect(lines.notice!.text, 'Sin conexión · se guarda al volver');
      });
    });

    test('un error deja lo escrito y se reintenta con un toque', () {
      editing((clock, lines, base) {
        base.errors.add(StateError('algo'));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect((lines.notice!.text, lines.notice!.action),
            ('No se guardó', 'Reintentar'));
        expect(lines.lineOf('a')!.unitPrice, 13000);
        lines.notice!.onAction!();
        clock.flushMicrotasks();
        expect(base.row('a').unitPrice, 13000);
        expect(lines.notice!.text, 'Guardado');
      });
    });

    test('un error que se resuelve dejándolo como estaba se va', () {
      editing((clock, lines, base) {
        base.errors.add(const PostgrestException(
            message: 'La línea «X» es de una bici que no está en este trabajo.',
            code: '23503'));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(lines.notice!.text, startsWith('La línea «X» es de una bici'));
        lines.change('a', (line) => priced(line, 12000));
        clock.flushMicrotasks();
        expect(lines.notice, isNull);
        expect(base.saves, hasLength(1));
      });
    });

    test('la factura se confirmó entre medio: se ve lo que quedó', () {
      editing((clock, lines, base) {
        base.errors.add(const PostgrestException(
            message: 'La factura FV-1 de este trabajo ya está confirmada.',
            code: '55000',
            hint: 'invoice_posted'));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(lines.lineOf('a')!.unitPrice, 12000);
        expect(lines.notice!.text, 'La factura ya está confirmada');
        expect(base.saves, hasLength(1));
      });
    });

    test('la factura se confirmó mientras se escribía otra: no insiste', () {
      editing((clock, lines, base) {
        const posted = PostgrestException(
            message: 'La factura FV-1 de este trabajo ya está confirmada.',
            code: '55000',
            hint: 'invoice_posted');
        base.hold = Completer();
        base.errors.addAll(const [posted, posted, posted]);
        lines.change('a', (line) => priced(line, 13000));
        lines.edit('c', (line) => jobLineWithNote(line, 'las de dis'));
        base.touch('c', (line) => jobLineWith(line, quantity: 5));
        base.hold!.complete();
        base.hold = null;
        clock.flushMicrotasks();
        expect(base.saves, hasLength(1));
        final line = lines.lineOf('c')!;
        expect((line.quantity, line.notes), (5, null));
      });
    });

    test('dos cambios que se cruzan en la base se mandan de nuevo solos', () {
      editing((clock, lines, base) {
        base.errors.add(const PostgrestException(
            message: 'vuelve a intentarlo', code: 'PT409', hint: 'retry'));
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        expect(base.row('a').unitPrice, 13000);
      });
    });
  });

  group('«El cliente no quiso»', () {
    test('sale, queda anotada y «Deshacer» trae la misma', () {
      editing((clock, lines, base) {
        unawaited(lines.decline('b'));
        clock.flushMicrotasks();
        expect(base.declined.values.single.productName, 'Purga de freno');
        expect(lines.lineOf('b'), isNull);
        expect(lines.notice!.text, 'Queda para la próxima visita');
        lines.undo();
        clock.flushMicrotasks();
        expect(lines.lineOf('b')!.unitPrice, 9000);
        expect(base.declined, isEmpty);
      });
    });

    test('lo que se le acababa de escribir va primero', () {
      editing((clock, lines, base) {
        lines.edit('b', (line) => priced(line, 9900));
        unawaited(lines.decline('b'));
        clock.flushMicrotasks();
        expect(base.declined.values.single.unitPrice, 9900);
      });
    });

    test('dos seguidas se anotan de a una', () {
      editing((clock, lines, base) {
        final answer = base.hold = Completer();
        unawaited(lines.decline('b'));
        unawaited(lines.decline('c'));
        clock.flushMicrotasks();
        base.hold = null;
        answer.complete();
        clock.flushMicrotasks();
        expect(base.mostAtOnce, 1);
        expect([for (final line in base.declined.values) line.id], ['b', 'c']);
        expect([for (final line in lines.shown) line.id], ['a']);
      });
    });

    test('sin conexión dice que no se anotó, y no lo promete', () {
      editing((clock, lines, base) {
        base.isOffline = true;
        lines.change('a', (line) => priced(line, 13000));
        clock.flushMicrotasks();
        unawaited(lines.decline('b'));
        clock.flushMicrotasks();
        expect(lines.notice!.text, 'No se anotó: sin conexión');
        expect(lines.lineOf('b'), isNotNull);
        base.isOffline = false;
        clock.elapse(const Duration(seconds: 60));
        expect(base.row('a').unitPrice, 13000);
        expect(base.declined, isEmpty);
      });
    });

    test('si no se pudo, sigue en el trabajo', () {
      editing((clock, lines, base) {
        base.errors.add(const PostgrestException(message: 'x', code: '42501'));
        unawaited(lines.decline('b'));
        clock.flushMicrotasks();
        expect([for (final line in lines.shown) line.id], ['a', 'b', 'c']);
        expect(lines.notice!.text, 'Tu cuenta no puede cambiar estas líneas');
      });
    });
  });

  group('la casilla de un presupuesto', () {
    test('sale al tiro, espera, y marcada otra vez vuelve la misma', () {
      editing((clock, lines, base) {
        lines.tick('a', isIn: false);
        expect(lines.waiting.single.line.id, 'a', reason: 'todavía viaja');
        expect(lines.isAhead, isTrue);
        clock.flushMicrotasks();
        expect(base.left, [
          ['a']
        ]);
        expect(base.saves, isEmpty, reason: 'es otro comando');
        expect(lines.waiting.single.declinedId, isNotNull);
        expect(lines.isAhead, isFalse);
        final before = lines.waiting.single.line;
        lines.tick('a', isIn: true);
        expect(lines.waiting, isEmpty);
        clock.flushMicrotasks();
        expect(base.row('a').unitPrice, before.unitPrice);
        expect(base.declined, isEmpty);
        expect(lines.lineOf('a'), isNotNull);
      });
    });

    test('marcarla y desmarcarla mientras viaja deja lo último', () {
      editing((clock, lines, base) {
        final hold = base.hold = Completer<void>();
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        lines.tick('a', isIn: true);
        expect(lines.waiting, isEmpty);
        lines.tick('b', isIn: false);
        hold.complete();
        base.hold = null;
        clock.flushMicrotasks();
        expect(base.rows.map((row) => row.id), unorderedEquals(['a', 'c']));
        expect(lines.waiting.single.line.id, 'b');
        expect(base.mostAtOnce, 1);
      });
    });

    test('lo que se le estaba escribiendo va primero', () {
      editing((clock, lines, base) {
        lines.edit('a', (line) => priced(line, 15000));
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        expect(base.saves, hasLength(1));
        expect(base.declined.values.single.unitPrice, 15000);
      });
    });

    test('sale con otra que se acaba de quitar: la quitada no vuelve', () {
      editing((clock, lines, base) {
        lines.remove('b');
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        expect(base.rows.map((row) => row.id), ['c']);
        lines.undo();
        clock.flushMicrotasks();
        expect(base.rows.map((row) => row.id), unorderedEquals(['c', 'a']));
      });
    });

    test('si no se pudo, vuelve sola y lo dice', () {
      editing((clock, lines, base) {
        base.errors.add(const JobLinesRefused('El presupuesto ya se facturó'));
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        expect(lines.waiting, isEmpty);
        expect(lines.notice!.text, 'El presupuesto ya se facturó');
        expect(lines.notice!.action, isNull);
        expect(base.rows, hasLength(3));
        // Y se puede tocar otra vez.
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        expect(base.rows, hasLength(2));
      });
    });

    test('sin conexión no la promete: vuelve', () {
      editing((clock, lines, base) {
        base.isOffline = true;
        lines.change('b', (line) => priced(line, 9500));
        clock.flushMicrotasks();
        lines.tick('a', isIn: false);
        clock.flushMicrotasks();
        expect(lines.waiting, isEmpty);
        expect(lines.notice!.text, 'No se guardó: sin conexión');
        base.isOffline = false;
        clock.elapse(const Duration(minutes: 2));
        expect(base.row('b').unitPrice, 9500);
        expect(base.rows, hasLength(3));
      });
    });

    test('mover el trabajo espera la casilla; si no se guardó, no se mueve',
        () {
      editing((clock, lines, base) {
        final hold = base.hold = Completer<void>();
        bool? settled;
        lines.tick('a', isIn: false);
        unawaited(lines.settle().then((it) => settled = it));
        clock.flushMicrotasks();
        expect(settled, isNull);
        hold.complete();
        base.hold = null;
        clock.flushMicrotasks();
        expect(settled, isTrue);

        base.errors.add(StateError('sin red'));
        lines.tick('b', isIn: false);
        unawaited(lines.settle().then((it) => settled = it));
        clock.flushMicrotasks();
        expect(settled, isFalse);
      });
    });

    test('la última con precio no sale', () {
      editing((clock, lines, base) {
        lines
          ..tick('a', isIn: false)
          ..tick('b', isIn: false)
          ..tick('c', isIn: false);
        clock.flushMicrotasks();
        expect(base.rows.single.id, 'c');
        expect(lines.notice!.text, 'Falta dejar algo en el presupuesto');
      });
    });

    test('otra persona la dejó afuera: se ve igual, y vuelve de un toque', () {
      editing((clock, lines, base) {
        base.declined['no-1'] = base.row('b');
        base.delete('b');
        final mark = lines.mark;
        lines
          ..adopt(base.rows.toList(), since: mark)
          ..adoptWaiting([
            JobWaitingLine(line: base.declined['no-1']!, declinedId: 'no-1'),
          ], since: mark);
        expect(lines.waiting.single.line.id, 'b');
        lines.tick('b', isIn: true);
        clock.flushMicrotasks();
        expect(base.rows.last.id, 'b');
        expect(lines.waiting, isEmpty);
      });
    });
  });

  group('lo que falta, de un toque', () {
    JobPick pick(String product, {double extra = 0, JobLineSide? side}) =>
        JobPick(
            from: 'need-$product',
            productId: product,
            extra: extra,
            side: side,
            jobBikeId: 'b-1');

    test('entra con su lado y con lo que cuesta ponerlo, una sola vez', () {
      editing((clock, lines, base) {
        base.catalog = [jobPageProduct('p-pad', name: 'Pastilla', price: 9000)];
        final wanted = pick('p-pad', extra: 4000, side: JobLineSide.front);
        unawaited(lines.put([wanted]));
        unawaited(lines.put([wanted]));
        expect(lines.isPutting('need-p-pad'), isTrue);
        clock.flushMicrotasks();
        expect(lines.isPutting('need-p-pad'), isFalse);
        expect(lines.hasPut('need-p-pad'), isTrue);
        final added = base.rows.last;
        expect((added.unitPrice, added.location, added.jobBikeId),
            (13000, BikeMemoryLocation.front, 'b-1'));
        expect(base.rows, hasLength(4));
        expect(lines.cameFrom(added.id!), 'need-p-pad');
        lines.undo();
        clock.flushMicrotasks();
        expect(base.rows, hasLength(3));
        expect(lines.hasPut('need-p-pad'), isFalse, reason: 'vuelve a faltar');
      });
    });

    test('un servicio ya trae su mano de obra', () {
      editing((clock, lines, base) {
        base.catalog = [
          jobPageProduct('s-freno',
              name: 'Regulación', price: 6000, isService: true),
        ];
        unawaited(lines.put([pick('s-freno', extra: 4000)]));
        clock.flushMicrotasks();
        expect(base.rows.last.unitPrice, 6000);
      });
    });

    test('la que no se pudo leer no detiene a las otras', () {
      editing((clock, lines, base) {
        base.catalog = [jobPageProduct('p-pad', name: 'Pastilla', price: 9000)];
        unawaited(lines.put([pick('p-no-está'), pick('p-pad')]));
        clock.flushMicrotasks();
        expect(base.rows.last.productId, 'p-pad');
        expect(base.saves, hasLength(1));
        expect(lines.hasPut('need-p-no-está'), isFalse);
        expect(lines.isPutting('need-p-no-está'), isFalse);
      });
    });

    test('mover el trabajo espera lo que se está agregando', () {
      editing((clock, lines, base) {
        base.catalog = [jobPageProduct('p-pad', name: 'Pastilla', price: 9000)];
        final hold = base.holdProduct = Completer<void>();
        bool? settled;
        unawaited(lines.put([pick('p-pad')]));
        unawaited(lines.settle().then((it) => settled = it));
        clock.flushMicrotasks();
        expect((settled, lines.isAhead), (null, true));
        hold.complete();
        clock.flushMicrotasks();
        expect(settled, isTrue);
        expect(base.rows, hasLength(4));
      });
    });
  });

  test('al cerrar la página, lo que quedaba a medias sale igual', () {
    editing((clock, lines, base) {
      final other = JobLinesEditor('j-1', base);
      other.adopt(base.rows.toList(), since: other.mark);
      other.edit('a', (line) => priced(line, 13000));
      other.remove('b');
      other.edit('c', (line) => priced(line, 1));
      var heard = 0;
      other.addListener(() => heard++);
      other.dispose();
      clock.flushMicrotasks();
      expect(heard, 0, reason: 'la página ya no está');
      expect([for (final row in base.rows) (row.id, row.unitPrice)],
          [('a', 13000.0), ('c', 1.0)]);
    });
  });

  test('antes de mover el trabajo espera lo guardado y lo releído', () {
    editing((clock, lines, base) {
      final reread = Completer<void>();
      lines.onSaved = () => reread.future;
      lines.edit('a', (line) => priced(line, 13000));
      bool? done;
      unawaited(lines.settle().then((value) => done = value));
      clock.flushMicrotasks();
      expect(base.row('a').unitPrice, 13000);
      expect((done, lines.isAhead), (null, true));
      reread.complete();
      clock.flushMicrotasks();
      expect(done, isTrue);
    });
  });

  test('lo quitado sale antes de mover el trabajo, y ya no ofrece volver', () {
    editing((clock, lines, base) {
      lines.remove('b');
      unawaited(lines.settle());
      clock.flushMicrotasks();
      expect([for (final row in base.rows) row.id], ['a', 'c']);
      expect(lines.notice, isNull);
    });
  });

  test('lo archivado no se ofrece', () {
    editing((clock, lines, base) {
      base.catalog = [
        jobPageProduct('p-1', name: 'CADENA VIEJA', isActive: false),
        for (var at = 2; at < 15; at++) jobPageProduct('p-$at', name: 'CADENA'),
      ];
      List<String>? found;
      unawaited(lines.search('cadena', onlyParts: false).then(
          (products) => found = [for (final product in products) product.id]));
      clock.flushMicrotasks();
      expect(found, [for (var at = 2; at < 10; at++) 'p-$at']);
    });
  });

  test('sin nada que guardar no espera', () {
    editing((clock, lines, base) {
      bool? done;
      unawaited(lines.settle().then((value) => done = value));
      clock.flushMicrotasks();
      expect(done, isTrue);
      expect(base.saves, isEmpty);
    });
  });

  test('lo que quedó sin mandar otro día sale primero, y se relee', () {
    editing((clock, lines, base) {
      var reads = 0;
      lines.onSaved = () async => reads++;
      base.hasOldPending = true;
      unawaited(lines.resume());
      clock.flushMicrotasks();
      expect(reads, 1);
    });
  });
}
