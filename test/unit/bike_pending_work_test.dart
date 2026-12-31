import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_pending_work.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_form_lines.dart';

// Lo que quedó pendiente en la bicicleta (`bike_pending_work_v1`,
// 20261217110000): cómo se lee, cómo se dice y cómo vuelve a un trabajo.
// Todo inventado.

Map<String, dynamic> _row({
  String? declinedId = 'salida-1',
  String item = 'linea-1',
  String job = 'trabajo-1',
  String? bike = 'bici-1',
  bool sameJob = false,
  String basis = 'sent',
  String name = 'Cadena 8 velocidades',
  num quantity = 1,
  num unitPrice = 16000,
  num? offered,
  String? reason,
  String? detail,
  String? note,
  Map<String, dynamic> line = const {},
}) =>
    {
      'declined_id': declinedId,
      'item_id': item,
      'job_id': job,
      'job_number': 'PG-$job',
      'bike_id': bike,
      'same_job': sameJob,
      'basis': basis,
      'name': name,
      'detail': detail,
      'item_type': 'product',
      'quantity': quantity,
      'unit_price': unitPrice,
      'offered_unit_price': offered ?? unitPrice,
      'total': quantity * unitPrice,
      'reason': reason,
      'note': note,
      'left_at': '2026-11-18T14:24:35Z',
      'item': {
        'id': item,
        'job_id': job,
        'job_bike_id': 'union-1',
        'product_id': 'producto-1',
        'product_name': name,
        'item_type': 'product',
        'quantity': 9,
        'unit_price': 1,
        'location_key': 'none',
        'created_at': '2026-11-16T17:48:10Z',
        'updated_at': '2026-11-16T17:48:10Z',
        ...line,
      },
    };

BikePendingWork _work(Map<String, dynamic> row) =>
    BikePendingWork.fromMap(row)!;

class _FakeService implements BikePendingWorkService {
  List<BikePendingWork> next = const [];
  Object? error;
  final asked = <({List<String> bikes, String? job})>[];
  final dismissals = <({String key, bool dismissed})>[];
  Completer<void>? gate;

  @override
  Future<List<BikePendingWork>> load({
    Iterable<String> bikeIds = const [],
    String? jobId,
  }) async {
    asked.add((bikes: bikeIds.toList(), job: jobId));
    final answer = next;
    final waits = gate;
    if (waits != null) await waits.future;
    if (error != null) throw error!;
    return answer;
  }

  @override
  Future<void> dismiss(BikePendingWork item, {bool dismissed = true}) async {
    if (error != null) throw error!;
    dismissals.add((key: item.key, dismissed: dismissed));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('lo que pidió el diagnóstico de otra visita se descarta en su hoja',
      () async {
    final asked = <(String, Map<String, dynamic>)>[];
    final service = BikePendingWorkService(
      client: SupabaseClient('http://127.0.0.1:54321', 'local',
          httpClient: MockClient((request) async {
        asked.add((request.url.pathSegments.last, jsonDecode(request.body)));
        return http.Response('{}', 200,
            request: request,
            headers: const {'content-type': 'application/json'});
      })),
    );
    // Nunca fue una línea: no tiene id. Antes se mandaba vacío y la base no lo
    // tomaba.
    await service.dismiss(_work(_row(
        declinedId: null,
        item: '',
        basis: 'sheet',
        reason: 'Muy gastada',
        line: {
          'gap': {
            'key': 'chain:chain',
            'job_bike_id': 'union-1',
            'side': 'none'
          },
        })));
    await service.dismiss(_work(_row()), dismissed: false);
    expect([for (final (name, _) in asked) name],
        ['dismiss_job_diagnosis_gap_v1', 'dismiss_bike_pending_work_v1']);
    expect([
      for (final (_, params) in asked) params
    ], [
      {
        'p_job_bike_id': 'union-1',
        'p_key': 'chain:chain',
        'p_name': 'Cadena 8 velocidades',
        'p_reason': 'Muy gastada',
        'p_dismissed': true,
      },
      {
        'p_item_id': 'linea-1',
        'p_declined_id': 'salida-1',
        'p_dismissed': false,
      },
    ]);
  });

  group('cómo se lee', () {
    test('la línea vuelve como nueva, con la cantidad y el precio de hoy', () {
      final item = _work(_row(
        quantity: 2,
        unitPrice: 18000,
        line: {
          'location_key': 'rear',
          'notes': '+INSTALACIÓN',
          'service_configuration_data': {'which_wheel': 'rear'},
        },
      ));
      final line = JobPartItem.fromPersisted(item.line);
      expect(item.line.id, isNull, reason: 'no pisa la línea de donde salió');
      expect(item.line.jobBikeId, isNull);
      expect(item.line.version, isNull);
      expect(line.quantity, 2);
      expect(line.unitPrice, 18000);
      expect(line.location, BikeMemoryLocation.rear);
      expect(line.notes, '+INSTALACIÓN');
      expect(line.wizardAnswers, {'which_wheel': 'rear'});
    });

    test('una fila sin lo suyo no se muestra', () {
      expect(BikePendingWork.fromMap(null), isNull);
      expect(BikePendingWork.fromMap(_row(name: '  ')), isNull);
      expect(BikePendingWork.fromMap(_row()..remove('item')), isNull);
    });

    test('una línea de un trabajo cancelado se reconoce por la línea', () {
      expect(_work(_row(declinedId: null)).key, 'linea-1');
      expect(_work(_row()).key, 'salida-1');
    });
  });

  group('cómo se dice', () {
    final now = DateTime.utc(2026, 12, 17, 12);

    test('de este trabajo quedó fuera; de otro, sin hacer desde su día', () {
      final here = BikePendingGroup([_work(_row(sameJob: true))]);
      final before = BikePendingGroup([_work(_row())]);
      expect(bikePendingHeading(here, now: now), 'Quedó fuera');
      expect(bikePendingHeading(before, now: now), 'Sin hacer del 18 nov');
      expect(
        bikePendingHeading(before, now: DateTime.utc(2027, 3, 2, 12)),
        'Sin hacer del 18 nov 2026',
      );
    });

    test('el día es el de Chile', () {
      expect(
        bikePendingDay(DateTime.utc(2026, 11, 19, 1, 30), now: now),
        '18 nov',
      );
    });

    test('el precio, con la cantidad sólo si es más de una', () {
      expect(bikePendingPrice(_work(_row())), r'$16.000');
      expect(
        bikePendingPrice(_work(_row(quantity: 2, unitPrice: 22000))),
        r'2 × $22.000',
      );
    });

    test('por qué faltaba, y qué pasó con ella', () {
      expect(bikePendingFacts(_work(_row())), '');
      expect(
        bikePendingFacts(
            _work(_row(detail: 'Trasero', reason: 'Cambio urgente'))),
        'Trasero · Cambio urgente',
      );
      expect(
        bikePendingFacts(_work(_row(basis: 'job', reason: 'Con juego'))),
        'Con juego · No se ofreció',
      );
      expect(bikePendingFacts(_work(_row(basis: 'declined'))), 'No aceptó');
      expect(
        bikePendingFacts(
            _work(_row(basis: 'declined', note: 'Lo hace en marzo'))),
        'Lo hace en marzo',
      );
      expect(
        bikePendingFacts(_work(_row(offered: 14000))),
        r'se ofreció en $14.000',
      );
    });
  });

  // Lo que pidió el cliente (20261223190000): un servicio con su precio, o un
  // repuesto por elegir con el que más se usa.
  group('lo que pidió el cliente', () {
    BikePendingWork asked({
      String name = 'Cámara',
      String kind = 'change',
      num quantity = 1,
      num? install,
      Map<String, dynamic>? best,
      num? about,
      String reason = 'Cambio pedido',
    }) =>
        BikePendingWork.fromMap({
          'job_id': 'trabajo',
          'same_job': true,
          'basis': 'sheet',
          'name': name,
          'detail': 'Atrás',
          'reason': reason,
          'quantity': quantity,
          'item': {
            'gap': {
              'key': 'tube:tubes',
              'side': 'rear',
              'install': install,
              'asked': kind,
              'best': best,
              'about': about,
            },
          },
        })!;
    const service = {
      'product_id': 'regular',
      'name': 'Regulación de frenos',
      'price': 4000,
      'service': true,
    };
    const tube = {
      'product_id': 'camara',
      'name': 'Cámara 29 Schrader',
      'price': 5000,
      'stock': 4,
      'offer': true,
    };

    test('un servicio cuesta lo que cuesta, por cada freno', () {
      final gap = asked(
          name: 'Freno',
          kind: 'service',
          quantity: 2,
          best: service,
          install: 2000);
      expect(gap.gap!.wanted, isTrue);
      expect(gap.cost, 8000);
      expect(gap.approximate, isFalse);
      expect(bikePendingPrice(gap), r'2 × $4.000');
      expect(bikePendingCost(gap), r'$8.000');
      expect(bikePendingFacts(gap, untold: true), 'Atrás',
          reason: 'el encabezado ya dice que lo pidió');
    });

    test('un repuesto que calza lleva su instalación y lo que queda', () {
      final gap = asked(best: tube, install: 2000);
      expect(bikePendingCost(gap), r'$7.000');
      expect(bikePendingFacts(gap, untold: true),
          'Atrás · con instalación · quedan 4');
    });

    test('si lo que se cobra no lo nombra, dice qué pidió', () {
      final spoke = BikePendingWork.fromMap({
        'job_id': 'trabajo',
        'same_job': true,
        'basis': 'sheet',
        'name': 'Rayos',
        'detail': 'Atrás',
        'item': {
          'gap': {
            'key': 'spokes:truing',
            'asked': 'change',
            'best': {
              'product_id': 'centrar',
              'name': 'Centrado de rueda',
              'price': 10000,
              'service': true,
            },
          },
        },
      })!;
      expect(bikePendingFacts(spoke, untold: true), 'Rayos · Atrás');
    });

    test('uno por elegir dice cuánto, más o menos', () {
      final gap = asked(about: 7500, install: 2000);
      expect(gap.approximate, isTrue);
      expect(bikePendingCost(gap), r'≈ $9.500');
      expect(bikePendingFacts(gap, untold: true), 'Atrás · con instalación');
    });

    test('lo que pidió revisar no tiene precio, y lo dice', () {
      final gap = asked(kind: 'review', reason: 'Revisión pedida');
      expect(gap.gap!.wanted, isFalse);
      expect(gap.cost, isNull);
      expect(bikePendingCost(gap), '');
      expect(bikePendingFacts(gap, untold: true), 'Atrás · Revisión pedida');
    });

    test('la suma dice qué tan cierta es', () {
      final sure = asked(kind: 'service', best: service);
      final about = asked(about: 7500, install: 2000);
      final unknown = asked(kind: 'review');
      expect(bikePendingSum([sure]), r'$4.000');
      expect(bikePendingSum([sure, about]), r'≈ $13.500');
      expect(bikePendingSum([sure, about, unknown]), r'desde $13.500');
      expect(bikePendingSum([unknown]), '');
    });
  });

  group('en el formulario', () {
    late _FakeService service;
    late BikePendingWorkController controller;

    setUp(() {
      service = _FakeService();
      controller = BikePendingWorkController(service: service);
    });

    test('lo de antes y lo de este trabajo van aparte, por bici', () async {
      service.next = [
        _work(_row(declinedId: 'a', job: 'este', sameJob: true)),
        _work(_row(declinedId: 'b', job: 'este', sameJob: true, bike: null)),
        _work(_row(declinedId: 'c', job: 'otro')),
        _work(_row(declinedId: 'd', job: 'otro')),
        _work(_row(declinedId: 'e', job: 'ajeno', bike: 'bici-2')),
      ];
      await controller.load(bikeIds: ['bici-1', 'bici-2'], jobId: 'este');
      expect(service.asked.single.job, 'este');

      List<String> keys(List<BikePendingGroup> groups) => [
            for (final group in groups)
              group.items.map((item) => item.key).join(),
          ];
      expect(keys(controller.groups(sameJob: false, bikeId: 'bici-1')), ['cd']);
      expect(keys(controller.groups(sameJob: false, bikeId: 'bici-2')), ['e']);
      expect(keys(controller.groups(sameJob: true, bikeId: 'bici-1')), ['a']);
      expect(
        keys(controller.groups(sameJob: true, bikeId: 'bici-1', anyBike: true)),
        ['ab'],
      );
    });

    test('agregada una vez, no se ofrece de nuevo mientras su línea esté',
        () async {
      service.next = [_work(_row())];
      await controller.load(bikeIds: ['bici-1']);
      final item = controller.groups(sameJob: false, bikeId: 'bici-1').single;
      await controller.add(item.first, (_) async => 'temporal');
      expect(controller.addedAmong(['temporal']), {'salida-1'});
      expect(controller.addedAmong(const []), isEmpty,
          reason: 'quitó la línea antes de guardar');
      controller.adopt('temporal', 'guardada');
      expect(controller.addedAmong(['guardada']), {'salida-1'});
    });

    test('varias seguidas, y un segundo toque no pone la misma dos veces',
        () async {
      service.next = [_work(_row()), _work(_row(declinedId: 'salida-2'))];
      await controller.load(bikeIds: ['bici-1']);
      final item = service.next.first;
      final gate = Completer<String?>();
      var built = 0;
      final first = controller.add(item, (_) {
        built++;
        return gate.future;
      });
      expect(controller.busyKeys, {'salida-1'});
      await controller.add(item, (_) async {
        built++;
        return 'otra';
      });
      expect(built, 1);
      await controller.add(service.next.last, (_) async => 'segunda');
      expect(controller.busyKeys, {'salida-1'}, reason: 'la otra no espera');
      gate.complete('temporal');
      await first;
      expect(controller.busyKeys, isEmpty);
      expect(
        controller.addedAmong(['temporal', 'segunda']),
        {'salida-1', 'salida-2'},
      );
    });

    test('una lectura vieja que llega tarde no pisa a la nueva', () async {
      service
        ..next = [_work(_row(declinedId: 'vieja'))]
        ..gate = Completer<void>();
      final slow = controller.load(bikeIds: ['bici-1']);
      final gate = service.gate!;
      service
        ..next = [_work(_row(declinedId: 'nueva'))]
        ..gate = null;
      await controller.load(bikeIds: ['bici-1']);
      gate.complete();
      await slow;
      final group = controller.groups(sameJob: false, bikeId: 'bici-1').single;
      expect(group.first.key, 'nueva');
    });

    test('si no se puede leer, no se muestra nada y el trabajo sigue',
        () async {
      service.error = StateError('sin red');
      await controller.load(bikeIds: ['bici-1']);
      expect(controller.groups(sameJob: false, bikeId: 'bici-1'), isEmpty);
    });

    test('descartada sale altiro, y vuelve si la base no la tomó', () async {
      service.next = [_work(_row())];
      await controller.load(bikeIds: ['bici-1']);
      await controller.dismiss(service.next.single);
      expect(controller.groups(sameJob: false, bikeId: 'bici-1'), isEmpty);
      expect(service.dismissals, [(key: 'salida-1', dismissed: true)]);

      await controller.load(bikeIds: ['bici-1']);
      service.error = StateError('sin red');
      await expectLater(
        controller.dismiss(service.next.single),
        throwsStateError,
      );
      expect(controller.groups(sameJob: false, bikeId: 'bici-1'), hasLength(1));
    });
  });
}
