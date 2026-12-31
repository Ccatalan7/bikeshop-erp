import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts_copy.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_service.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_service.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

import '../support/fake_job_parts_gateway.dart';

/// En qué va el repuesto que espera cada trabajo: cómo se lee en la tarjeta de
/// estado, su recorrido y lo que se le escribe al cliente y al proveedor.
void main() {
  // Jueves 26 de noviembre de 2026, 12:00 en Chile.
  final now = DateTime.utc(2026, 11, 26, 15);

  JobParts job(List<Map<String, Object?>> parts,
          {Map<String, Object?>? told}) =>
      JobParts.fromMap(partsJob('j1', parts: parts, told: told))!;
  String? line(JobParts? job, {DateTime? at, bool inQueue = true}) =>
      jobPartsLine(job, now: at ?? now, inQueue: inQueue)?.text;
  JobPartsTone? tone(JobParts job) => jobPartsLine(job, now: now)?.tone;

  group('la línea de la tarjeta', () {
    final wheel = jobPart('v', 'VOLANTE 46D 170MM', buy: partBuy());

    test('por pedir, y cuántos días lleva así', () {
      expect(line(job([wheel]), at: DateTime.utc(2026, 11, 14, 20)),
          'Volante · por pedir');
      expect(line(job([wheel]), at: DateTime.utc(2026, 11, 15, 20)),
          'Volante · 1 día sin pedir');
      expect(line(job([wheel]), at: DateTime.utc(2026, 11, 20, 15)),
          'Volante · 6 días sin pedir');
      expect(tone(job([wheel])), JobPartsTone.urgent);
    });

    test('pedido: el día en que llega', () {
      JobParts coming(String? on, {int? late}) => job([
            jobPart('v', 'VOLANTE 46D',
                step: 'coming', order: partOrder(on: on, lateDays: late)),
          ]);
      expect(line(coming('2026-11-27')), 'Volante · llega mañana');
      expect(line(coming('2026-11-26')), 'Volante · llega hoy');
      expect(line(coming('2026-11-30')), 'Volante · llega el lun 30');
      expect(line(coming('2026-12-10')), 'Volante · llega el 10 dic');
      expect(line(coming(null)), 'Volante · ya pedido');
      expect(line(coming('2026-11-23', late: 3)), 'Volante · atrasado 3 días');
      expect(tone(coming('2026-11-23', late: 3)), JobPartsTone.urgent);
      expect(tone(coming('2026-11-27')), JobPartsTone.plain);
    });

    test('si no cabe, la pieza va sin su apellido', () {
      String? text(String short, String? on) => line(job([
            jobPart('v', 'X',
                short: short,
                step: on == null ? 'missing' : 'ordered',
                order: on == null ? null : partOrder(on: on)),
          ]));
      expect(text('cambio trasero', null), 'Cambio · 12 días sin pedir');
      expect(text('pastillas de freno', '2026-11-30'),
          'Pastillas · llega el lun 30');
      expect(text('juego de dirección', '2026-11-30'),
          'Dirección · llega el lun 30');
      expect(text('pata de cambio', '2026-11-30'),
          'Pata de cambio · llega el lun 30');
      expect(
          text('cambio trasero', '2026-11-26'), 'Cambio trasero · llega hoy');
    });

    test('llegó la caja, y ya está', () {
      final box = job([
        jobPart('v', 'VOLANTE 46D',
            step: 'arrived',
            order: partOrder(arrivedAt: '2026-11-26T13:00:00Z')),
      ]);
      expect(line(box), 'Volante · llegó la caja');
      final here = job([
        jobPart('v', 'VOLANTE 46D',
            step: 'here', hereAt: '2026-11-26T14:00:00Z')
      ]);
      expect(line(here), 'Volante · ya llegó');
      expect(tone(here), JobPartsTone.good);
      // La bici ya se está arreglando: saberlo no sirve de nada.
      expect(line(here, inQueue: false), isNull);
    });

    test('varios: manda lo que más atrasa al trabajo', () {
      final ordered = jobPart('m', 'MANILLA CAMBIO',
          step: 'ordered', order: partOrder(on: '2026-11-27'));
      expect(line(job([wheel, ordered])), '2 repuestos · 1 por pedir');
      expect(
        line(job([
          ordered,
          jobPart('h', 'HORQUILLA',
              step: 'ordered', order: partOrder(on: '2026-11-30')),
        ])),
        '2 repuestos · llegan el lun 30',
      );
      expect(
        line(job([
          jobPart('v', 'VOLANTE', step: 'here'),
          jobPart('m', 'MANILLA', step: 'here'),
        ])),
        '2 repuestos · ya llegaron',
      );
    });

    test('el taller dijo por chat que ya lo pidió: falta confirmarlo', () {
      final said =
          jobPart('n', 'NEUMÁTICO', buy: partBuy(), heard: partHeard());
      expect(line(job([said])), 'Neumático · por confirmar');
      expect(tone(job([said])), JobPartsTone.urgent);
      // Con otro que nadie ha pedido, eso va primero.
      expect(line(job([said, wheel])), '2 repuestos · 1 por pedir');
      expect(
        line(job([
          said,
          jobPart('m', 'MANILLA', step: 'ordered', order: partOrder()),
        ])),
        '2 repuestos · 1 por confirmar',
      );
    });

    test('en REPUESTOS y nadie dijo cuál', () {
      final job = JobParts.fromMap(partsJob('j1', unknown: true, lines: [
        {'id': 'p1', 'name': 'PEDAL', 'stock': 5, 'quantity': 1},
      ]))!;
      expect(line(job), 'Repuesto · sin anotar cuál');
      expect(job.isWaiting, isTrue);
      expect(job.lines.single.stock, 5);
      expect(line(null), isNull);
    });
  });

  test('lo que el taller dijo del pedido, y cuándo', () {
    JobPartHeard heard({String? on = '2026-12-04', String? supplier}) =>
        JobPart.fromMap(jobPart('n', 'NEUMÁTICO',
                heard: partHeard(on: on, supplier: supplier)))!
            .heard!;
    String? title(JobPartHeard heard, {DateTime? at}) =>
        jobPartHeardTitle(heard, now: at ?? now);
    expect(title(heard()), 'Llega el 4 dic');
    expect(title(heard(supplier: 'Distribuidora Norte')),
        'Viene de Distribuidora Norte · llega el 4 dic');
    expect(title(heard(on: null, supplier: 'Distribuidora Norte')),
        'Viene de Distribuidora Norte');
    expect(title(heard(on: null)), isNull, reason: 'no se inventa una fecha');
    // Pasó el día y nadie lo confirmó.
    expect(title(heard(), at: DateTime.utc(2026, 12, 7, 15)),
        'Debía llegar el vie 4');
    expect(jobPartHeardMoment(heard(), now: now), 'Elena · ayer 18:30');
    expect(
        JobPart.fromMap(jobPart('n', 'NEUMÁTICO', heard: {'id': 'x'}))!.heard,
        isNull,
        reason: 'sin el mensaje no hay qué confirmar');
  });

  test('una pieza sin nombre de pieza es un repuesto', () {
    final unnamed = job([
      jobPart('x', 'SHIMANO CUES U6000 1X11',
          short: '', step: 'ordered', order: partOrder(on: '2026-11-30')),
    ]);
    expect(line(unnamed), 'Repuesto · llega el lun 30');
    expect(jobPartsCustomerMessage(unnamed, now: now)!.text,
        contains('a su Oxford Capital le falta un repuesto.'));
  });

  group('el recorrido', () {
    test('de que faltó a que se pone', () {
      final part = job([
        jobPart('v', 'VOLANTE 46D',
            step: 'coming',
            order: partOrder(
              shippedAt: '2026-11-26T12:00:00Z',
              carrier: 'Transporte Sur',
              freight: '889',
              on: '2026-11-27',
              units: 3,
            )),
      ]).parts.single;
      expect(
        [
          for (final moment in jobPartMoments(part, who: 'Marina'))
            '${moment.at == null ? '' : jobPartShortDay(moment.at!, now: now)}'
                '|${moment.label}|${moment.detail ?? ''}|${moment.state.name}',
        ],
        [
          '14 nov|No hay en el taller||done',
          'mié 25|Pedido a Distribuidora Norte|3 unidades, una es de Marina|done',
          'jue 26|Despachado por Transporte Sur|889|done',
          'vie 27|Llega al taller||now',
          '|Puesto en la bici||next',
        ],
      );
    });

    test('atrasado, en la caja y en el taller', () {
      List<String> labels(Map<String, Object?> raw) => [
            for (final moment in jobPartMoments(job([raw]).parts.single))
              '${moment.label}:${moment.state.name}',
          ];
      expect(
        labels(jobPart('v', 'VOLANTE',
            step: 'ordered', order: partOrder(on: '2026-11-23', lateDays: 3))),
        contains('Debía llegar:late'),
      );
      expect(
        labels(jobPart('v', 'VOLANTE',
            step: 'arrived',
            order: partOrder(arrivedAt: '2026-11-26T13:00:00Z'))),
        contains('Llegó la caja:now'),
      );
      expect(
        labels(jobPart('v', 'VOLANTE', step: 'here', order: partOrder())),
        containsAllInOrder(['En el taller:done', 'Puesto en la bici:now']),
      );
    });

    test('cuando viene para varios, los nombra', () {
      final part = job([
        jobPart('v', 'VOLANTE',
            step: 'ordered', order: partOrder(units: 2, others: ['Héctor'])),
      ]).parts.single;
      expect(jobPartUnits(part, who: 'Marina'),
          '2 unidades, para Marina y Héctor');
    });
  });

  group('lo que se escribe', () {
    final coming = jobPart('v', 'VOLANTE 46D',
        step: 'ordered',
        order: partOrder(on: '2026-11-27', latest: '2026-11-30'));

    test('al cliente: la fecha más larga, sin prometer de más', () {
      final message = jobPartsCustomerMessage(job([coming]), now: now)!;
      expect(
        message.text,
        'Hola Marina, a su Oxford Capital le falta el volante. Ya hicimos el '
        'pedido y llega a más tardar el lunes 30. Apenas la bicicleta esté '
        'lista le avisamos por aquí.',
      );
      // Con esas palabras la base sabe que se le dijo.
      expect(message.text, contains(message.day));
      expect(message.on, DateTime.parse('2026-11-30'));
    });

    test('varios, y en femenino', () {
      final message = jobPartsCustomerMessage(
        job([
          coming,
          jobPart('c', 'CADENA GRIS',
              step: 'ordered', order: partOrder(on: '2026-12-10')),
        ]),
        now: now,
      )!;
      expect(message.text, contains('le faltan el volante y la cadena.'));
      expect(message.text,
          contains('llegan a más tardar el jueves 10 de diciembre.'));
    });

    test('si se atrasó, lo dice y pide disculpas', () {
      final message = jobPartsCustomerMessage(
        job([coming], told: {'at': '2026-11-25T15:00:00Z', 'on': '2026-11-27'}),
        now: now,
      )!;
      expect(
          message.text, contains('el volante de su Oxford Capital se atrasó.'));
      expect(message.text, contains('Ahora llega a más tardar el lunes 30.'));
      expect(message.text, contains('Disculpe la espera.'));
    });

    test('sin fecha que prometer no se ofrece', () {
      expect(
        jobPartsCustomerMessage(
            job([coming, jobPart('m', 'MANILLA', buy: partBuy())]),
            now: now),
        isNull,
        reason: 'falta pedir una',
      );
      expect(
        jobPartsCustomerMessage(
            job([
              jobPart('v', 'VOLANTE',
                  step: 'ordered', order: partOrder(on: '2026-11-20')),
            ]),
            now: now),
        isNull,
        reason: 'la fecha ya pasó',
      );
    });

    test('al proveedor, por el que no llega', () {
      final late = job([
        jobPart('v', 'VOLANTE 46D',
            step: 'ordered', order: partOrder(on: '2026-11-23', lateDays: 3)),
      ]).parts;
      expect(
        jobPartsSupplierMessage(late.single.order!, late,
            now: now, greeting: 'Ana'),
        'Hola Ana, ¿me ayuda con el pedido 4471? Lo esperábamos el lunes 23.'
        '\n\n• 1 × VOLANTE 46D (SKU-v)\n\n¿Sabe cuándo llega? Gracias.',
      );
    });
  });

  group('la lectura compartida', () {
    test('guarda lo último si una falla, y avisa a quién movió la base',
        () async {
      final gateway = FakeJobPartsGateway([
        partsJob('j1', parts: [jobPart('v', 'VOLANTE', buy: partBuy())]),
      ])
        ..moved = ['j1'];
      final service = JobPartsService(gateway: gateway);
      addTearDown(service.dispose);
      await Future.wait([service.load(), service.load()]);
      expect(gateway.loads, 1, reason: 'dos a la vez son una');
      expect(service.moved.value, ['j1']);
      gateway.error = StateError('sin conexión');
      await service.load();
      expect(service.forJob('j1')?.parts, hasLength(1));
    });

    test('lo que se decide en otro equipo llega solo, una vez por decisión',
        () async {
      final gateway = FakeJobPartsGateway([partsJob('j1')]);
      final service = JobPartsService(gateway: gateway);
      addTearDown(service.dispose);
      // Dos pantallas abiertas escuchan una sola vez.
      service
        ..watch()
        ..watch();
      await Future<void>.delayed(Duration.zero);
      expect(gateway.commands, ['follow']);

      // La necesidad y su pedido: dos avisos.
      gateway.elsewhere!();
      gateway.elsewhere!();
      expect(gateway.loads, 0);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(gateway.loads, 1);
      expect(service.forJob('j1'), isNotNull);

      service.unwatch();
      await Future<void>.delayed(Duration.zero);
      expect(gateway.elsewhere, isNotNull);
      gateway.elsewhere!();
      service.unwatch();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(gateway.elsewhere, isNull);
      expect(gateway.loads, 1, reason: 'cerradas las dos, no lee');
    });

    test('una caja que entra o una repisa contada los vuelve a leer', () async {
      final gateway = FakeJobPartsGateway();
      final service = JobPartsService(gateway: gateway, followsStock: true);
      SupplierBoxService.changes.value++;
      await service.load();
      expect(gateway.loads, 1);
      StockCountService.changes.value++;
      await service.load();
      expect(gateway.loads, 2);
      service.dispose();
      SupplierBoxService.changes.value++;
      expect(gateway.loads, 2);
    });

    test('lo que se decide de uno no toca a los demás', () async {
      final gateway = FakeJobPartsGateway([
        partsJob('j1', parts: [jobPart('v', 'VOLANTE', buy: partBuy())]),
        partsJob('j2', parts: [jobPart('c', 'CADENA', buy: partBuy())]),
      ]);
      final service = JobPartsService(gateway: gateway);
      addTearDown(service.dispose);
      await service.load();
      gateway.after = [gateway.jobs.last];
      final part = service.forJob('j1')!.parts.single;
      await service.decide('j1', part, JobPartDecision.ordered,
          supplierId: 'norte', expectedOn: DateTime(2026, 12, 4));
      expect(gateway.commands,
          ['ordered v {supplier_id: norte, expected_on: 2026-12-04}']);
      expect(service.forJob('j1'), isNull);
      expect(service.forJob('j2'), isNotNull);
    });
  });

  test('leerlos no es un cambio de la persona; decidir sí', () {
    RequestSafety safety(String name) => classifyRequest(
        'POST', Uri.parse('https://example.supabase.co/rest/v1/rpc/$name'));
    expect(safety('job_parts_v1').effect, RequestEffect.read);
    expect(safety('job_part_decide_v1').label, 'Repuesto del trabajo');
    expect(safety('job_part_decide_v1').effect, isNot(RequestEffect.read));
    expect(safety('job_part_tell_v1').label, 'Fecha dicha al cliente');
  });
}
