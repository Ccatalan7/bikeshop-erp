import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_glance.dart';

import '../support/today_jobs_fixture.dart';

Map<String, Object?> _item(
  String id, {
  String name = 'Regulación de frenos',
  String type = 'service',
  String? bike,
  Object quantity = 1,
  Object total = 5000,
  String? notes,
  String? side,
  Map<String, Object?>? answers,
  String at = '2026-12-01T12:00:00Z',
}) =>
    {
      'id': id,
      'job_bike_id': bike,
      'item_type': type,
      'product_name': name,
      'quantity': quantity,
      'unit_price': 5000,
      'total_price': total,
      'notes': notes,
      'location_key': side,
      'service_configuration_data': answers,
      'created_at': at,
    };

JobGlanceLine _line(Map<String, Object?> raw) => JobGlanceLine.fromMap(raw)!;

/// Lo que se lee de un trabajo en su ficha: cómo escribe un taller, en
/// mayúsculas y con abreviaturas, con textos inventados.
void main() {
  group('un nombre del catálogo', () {
    for (final (raw, read) in [
      (
        'CADENA 1/2 X 3/32 114 E 8 VEL EN BOLSA\nC/U',
        'Cadena 1/2 X 3/32 114 E 8 vel en Bolsa'
      ),
      ('Maza trasera, C/U.', 'Maza trasera'),
      (
        'CAMARA 24 X 1.75/2.00 V/AUTO 40MM\tDOBLE',
        'Camara 24 X 1.75/2.00 V/auto 40MM Doble'
      ),
      ('Enrayado + centrado', 'Enrayado + centrado'),
      // Adentro del nombre sí dice algo.
      ('Centrado de rueda (c/u)', 'Centrado de rueda (c/u)'),
    ]) {
      test(raw.replaceAll('\n', ' '), () => expect(jobLineName(raw), read));
    }
  });

  group('un texto escrito en el mesón', () {
    for (final (raw, read) in [
      (
        'CAMBIO DE MAZA TRASERA 32H [PEDIR ADAPTADOR]',
        'Cambio de maza trasera 32H [pedir adaptador]'
      ),
      ('+REGULACIÓN', '+Regulación'),
      ('CAMBIO A KMC DE 9V', 'Cambio a KMC de 9V'),
      // Escrito normal, queda como está.
      ('Dejó las llaves en el MESÓN', 'Dejó las llaves en el MESÓN'),
      ('OK', 'OK'),
      ('', ''),
    ]) {
      test('«$raw»', () => expect(jobPlainText(raw), read));
    }

    test('un renglón por cosa, sin los vacíos', () {
      expect(jobTextLines('CAMBIO DE CADENA\n\n  REVISAR RUEDA  \n'),
          ['Cambio de cadena', 'Revisar rueda']);
      expect(jobTextLines(null), isEmpty);
    });
  });

  group('la nota de una línea', () {
    test('lo contestado al configurar se separa de lo que alguien escribió',
        () {
      final read = jobLineNote(
        'Tamaño de rueda: 24" · Cantidad de perforaciones: 28H\n'
        'RAYOS NUEVOS POR PRECAUCION',
        answers: {'wheel_size': 'v_24', '_notes': 'RAYOS NUEVOS…'},
      );
      expect(read.given,
          ['Tamaño de rueda: 24"', 'Cantidad de perforaciones: 28H']);
      expect(read.note, 'Rayos nuevos por precaucion');
    });

    test('sin configurar, todo es de una persona, aunque lleve dos puntos', () {
      final read = jobLineNote('OJO: AMBOS FRENOS');
      expect(read.given, isEmpty);
      expect(read.note, 'Ojo: ambos frenos');
    });

    test('la marca del cambio de ficha de un repuesto no es una respuesta', () {
      final read = jobLineNote('Color: el negro', answers: {
        'part_change': {'key': 'rearRotorSizeMm'}
      });
      expect(read.given, isEmpty);
      expect(read.note, 'Color: el negro');
    });

    test('varias indicaciones van juntas', () {
      expect(jobLineNote('+LIMPIEZA DE CASSETTE\n+REGULACIÓN DE FRENOS').note,
          '+Limpieza de cassette, +regulación de frenos');
      expect(jobLineNote('CAMBIO DE HERRADURA. \n+INSTALACIÓN.').note,
          'Cambio de herradura, +instalación.');
    });

    test('la rueda se contesta aparte: no vuelve respuesta a lo escrito', () {
      final read =
          jobLineNote('Color: el negro', answers: {'which_wheel': 'both'});
      expect(read.given, isEmpty);
      expect(read.note, 'Color: el negro');
    });

    test('para cambiarla se lee como se escribió', () {
      const answers = {'wheel_size': 'v_24', '_notes': 'RAYOS NUEVOS\nOJO'};
      const notes = 'Tamaño de rueda: 24"\nRAYOS NUEVOS\nOJO';
      expect(jobLineWritten(notes, answers: answers), 'RAYOS NUEVOS\nOJO');
      expect(jobLineNotesWith('Otra cosa', notes: notes, answers: answers),
          'Tamaño de rueda: 24"\nOtra cosa');
      expect(jobLineNotesWith(' ', notes: notes, answers: answers),
          'Tamaño de rueda: 24"');
      expect(jobLineNotesWith(' ', notes: 'algo'), isNull);
      expect(jobLineWritten(null, answers: answers), 'RAYOS NUEVOS\nOJO');
      expect(jobLineWritten(null), '');
    });

    test('lo contestado, sin el texto, no se pierde', () {
      expect(jobLineNote(null, answers: {'_notes': 'Con maza nueva'}).note,
          'Con maza nueva');
    });
  });

  group('dónde va', () {
    test('sale de la línea, o de lo que se contestó', () {
      expect(_line(_item('a', side: 'rear')).side, 'atrás');
      expect(
          _line(_item('a', side: 'none', answers: {'which_wheel': 'both'}))
              .side,
          'adelante y atrás');
      expect(_line(_item('a')).side, isNull);
    });

    test('no se repite si el nombre ya lo dice', () {
      expect(
          _line(_item('a', name: 'FRENO HIDRÁULICO TRASERO', side: 'rear'))
              .side,
          isNull);
    });

    test('va con la indicación, con mayúscula al comienzo', () {
      expect(_line(_item('a', side: 'front', notes: 'con maza nueva')).detail,
          'Adelante · con maza nueva');
      expect(_line(_item('a')).detail, isNull);
    });
  });

  test('cuántas son va con el nombre, y el monto es el de todas', () {
    final line = _line(_item('a', quantity: '2.00', total: '10000.00'));
    expect(line.name, 'Regulación de frenos ×2');
    expect(line.amount, 10000);
    expect(_line(_item('a', quantity: 1.5)).name, 'Regulación de frenos ×1,5');
    // Una línea antigua sin su total.
    expect(_line(_item('a', quantity: 2, total: 0)).amount, 10000);
  });

  group('el trabajo', () {
    Map<String, Object?> bike(String id, int order, {String? request}) => {
          'id': id,
          'order_index': order,
          'work_requested': request,
          'image_urls': const <String>[],
          'bike': {
            'id': 'b-$id',
            'tenant_id': 't',
            'customer_id': 'c',
            'brand': 'Marca',
            'model': id,
          },
        };

    test('con una bici, todo es de ella: el encargo puede estar en el trabajo',
        () {
      final job = JobGlance.fromMap({
        'id': 'j',
        'client_request': 'CAMBIO DE CADENA',
        'notes': 'Llamar antes de cobrar',
        'bikes': [bike('uno', 0)],
        'items': [
          _item('2', at: '2026-12-01T12:05:00Z', bike: 'uno'),
          _item('1', at: '2026-12-01T12:01:00Z'),
        ],
      })!;
      expect(job.bikes.single.name, 'Marca uno');
      expect(job.bikes.single.request, ['Cambio de cadena']);
      expect(job.bikes.single.notes, ['Llamar antes de cobrar']);
      expect(job.lines.map((line) => line.id), ['1', '2']);
    });

    test('trae su estado, y lo conserva mientras se le cambian las líneas', () {
      final job = JobGlance.fromMap({
        'id': 'j',
        'job_status': {'id': 's-1', 'name': 'EN CURSO', 'color': '#3B82F6'},
        'bikes': [bike('uno', 0)],
        'items': [_item('1')],
      })!;
      expect((job.status!.id, job.status!.name), ('s-1', 'EN CURSO'));
      expect(job.withItems(const []).status, same(job.status));
      expect(JobGlance.fromMap(const {'id': 'j'})!.status, isNull);
    });

    test('con dos bicis, cada una lo suyo y lo suelto al final', () {
      final job = JobGlance.fromMap({
        'id': 'j',
        'client_request': 'REVISAR LAS DOS',
        'bikes': [
          bike('dos', 1),
          bike('uno', 0, request: 'Frenos'),
        ],
        'items': [
          _item('a', bike: 'dos'),
          _item('b', bike: 'uno'),
          _item('c'),
        ],
      })!;
      expect([for (final bike in job.bikes) bike.name],
          ['Marca uno', 'Marca dos', null]);
      expect([
        for (final bike in job.bikes) [for (final line in bike.lines) line.id],
      ], [
        ['b'],
        ['a'],
        ['c'],
      ]);
      // El encargo del trabajo es copia del de la primera: no se le pone a otra.
      expect([
        for (final bike in job.bikes) bike.request
      ], [
        ['Frenos'],
        isEmpty,
        isEmpty,
      ]);
    });

    test('sin bici, su encargo y sus líneas están igual', () {
      final job = JobGlance.fromMap({
        'id': 'j',
        'client_request': 'Cotizar una rueda',
        'bikes': const <Object?>[],
        'items': [_item('a')],
      })!;
      expect(job.bikes.single.name, isNull);
      expect(job.bikes.single.request, ['Cotizar una rueda']);
      expect(job.lines, hasLength(1));
    });

    test('con otras líneas, cada una sigue en su bici', () {
      List<List<String>> shown(JobGlance job) => [
            for (final bike in job.bikes)
              [for (final line in bike.lines) line.id],
          ];
      final two = JobGlance.fromMap({
        'id': 'j',
        'bikes': [bike('uno', 0), bike('dos', 1)],
        'items': [_item('a', bike: 'uno'), _item('b')],
      })!;
      expect(shown(two), [
        ['a'],
        <String>[],
        ['b'],
      ]);
      final moved = [
        ...two.items.skip(1),
        two.items.first.copyWith(id: 'nueva', jobBikeId: 'dos'),
      ];
      expect(shown(two.withItems(moved)), [
        <String>[],
        ['nueva'],
        ['b'],
      ]);
      expect(shown(two.withItems([moved.last])), [
        <String>[],
        ['nueva'],
      ]);
      for (final bikes in [
        const <Object?>[],
        [bike('uno', 0)],
      ]) {
        final job = JobGlance.fromMap({
          'id': 'j',
          'client_request': 'Frenos',
          'bikes': bikes,
          'items': [_item('a')],
        })!;
        final now = job.withItems([...job.items, ...moved]);
        expect(shown(now), [
          ['a', 'b', 'nueva'],
        ]);
        expect(now.bikes.single.request, ['Frenos']);
      }
    });

    test('lo que no trae su llave no rompe la lectura', () {
      expect(JobGlance.fromMap(const {}), isNull);
      expect(JobGlance.fromMap('nada'), isNull);
      expect(JobGlance.fromMap({'id': 'j'})!.lines, isEmpty);
    });
  });

  test('servicios y repuestos se leen aparte', () {
    final job = JobGlance.fromMap(todayJobGlances()[1])!;
    final bike = job.bikes.single;
    expect([for (final line in bike.services) line.name],
        ['Centrado de rueda (c/u)', 'Ajuste de motor']);
    expect([for (final line in bike.parts) line.name],
        ['Pedal Plastico 9/16X100MM']);
    expect(bike.services.first.detail, 'Atrás');
    expect(bike.color, 'Blanco y naranjo');
  });
}
