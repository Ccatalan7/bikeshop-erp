import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box_copy.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_controller.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

import '../support/fake_supplier_box_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/pinned_clock.dart';

void main() {
  pinShopNow();
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 12, 17, 15);

  group('lo que contesta la base', () {
    test('la caja trae sus líneas, su pago y lo que dijo el correo', () {
      final box = SupplierBox.fromMap({
        'id': 'o1',
        'supplier_id': 's1',
        'supplier': 'Repuestos Uno',
        'ref': 'P-1',
        'ordered_at': '2026-12-10T18:00:00+00:00',
        'arrived_at': '2026-12-16T15:00:00+00:00',
        'net': 27300,
        'total': '32487.00',
        'ready': true,
        'chat': 'c1',
        'paid': {'on': '2026-12-14', 'amount': 32487.00},
        'document': {'number': '5551', 'on': '2026-12-15'},
        'lines': [
          {
            'id': 'l1',
            'code': 'R1',
            'description': 'CAMARA  26',
            'quantity': 10,
            'unit': 1000.0,
            'product': {
              'id': 'p1',
              'name': 'Cámara aro 26',
              'stock': 2,
              'cost': 910.4,
            },
          },
          {
            'id': 'l2',
            'description': 'CABLE',
            'quantity': 40,
            'unit': 500,
            'candidates': [
              {'id': 'p2', 'name': 'Piola', 'stock': 0, 'supply': true},
              {'name': 'sin id'},
            ],
          },
          {'id': 'l3', 'description': 'sin cantidad'},
        ],
        'unbilled': [
          {'description': 'Cámara aro 29', 'quantity': 4},
          {'description': 'sin cantidad'},
          {'description': 'nada', 'quantity': 0},
        ],
        'waiting': [
          {'id': 'o2', 'supplier': 'Comercial Dos', 'lines': 4},
        ],
      });
      expect(box.unbilled, [(name: 'Cámara aro 29', quantity: 4)]);
      expect(box.total, 32487);
      expect(box.paid, (on: DateTime.utc(2026, 12, 14), amount: 32487));
      expect(box.documentNumber, '5551');
      expect(box.chatId, 'c1');
      expect([for (final line in box.lines) line.description],
          ['CAMARA 26', 'CABLE']);
      expect(box.lines.first.product!.cost, 910);
      expect(box.lines.last.product, isNull);
      expect(box.lines.last.candidates.single.isSupply, isTrue);
      expect(box.waiting.single.supplier, 'Comercial Dos');
      // 30.000 en líneas, 27.300 neto: 9 % menos en cada una.
      expect(box.unitCostOf(box.lines.first), 910);
      expect(() => SupplierBox.fromMap(null), throwsFormatException);
    });

    test('las que esperan: llegaron y nadie las ha ingresado', () {
      final boxes = SupplierBoxArrived.listFrom({
        'orders': [
          {
            'id': 'vieja',
            'supplier_name': 'Uno',
            'state': 'arrived',
            'delivered_at': '2026-10-01T19:00:00Z',
            'total': 59075,
            'lines': <Object?>[],
          },
          {'id': 'viene', 'supplier_name': 'Dos', 'state': 'shipping'},
          {
            'id': 'con-compra',
            'supplier_name': 'Tres',
            'state': 'arrived',
            'registered_at': '2026-12-16T19:00:00Z',
          },
          {
            'id': 'nueva',
            'supplier_name': 'Cuatro',
            'state': 'arrived',
            'delivered_at': '2026-12-16T19:00:00Z',
            'lines': [<String, Object?>{}, <String, Object?>{}],
          },
        ],
      });
      expect([for (final box in boxes) (box.id, box.lines)],
          [('nueva', 2), ('vieja', 0)]);
      expect(SupplierBoxArrived.listFrom(null), isEmpty);
    });

    test('lo que viene, primero lo que llega antes', () {
      final raw = {
        'orders': [
          {
            'id': 'llego',
            'supplier_name': 'Uno',
            'state': 'arrived',
            'ordered_at': '2026-12-01T18:00:00Z',
          },
          {
            'id': 'sin-fecha',
            'supplier_name': 'Dos',
            'state': 'ordered',
            'ordered_at': '2026-12-20T18:00:00Z',
          },
          {
            'id': 'en-linea',
            'supplier_name': 'AliExpress',
            'origin': 'portal',
            'ref': 'AE131226-2',
            'state': 'shipping',
            'ordered_at': '2026-12-13T18:00:00Z',
            'arrival': {'on': '2026-12-18', 'late_days': 2},
            'total': '14415.00',
            'lines': [<String, Object?>{}],
          },
          {
            'id': 'sin-senales',
            'supplier_name': 'Tres',
            'state': 'ordered',
            'stale': true,
            'ordered_at': '2026-10-01T18:00:00Z',
          },
          {
            'id': 'registrado',
            'supplier_name': 'Cuatro',
            'state': 'shipping',
            'registered_at': '2026-12-16T19:00:00Z',
            'ordered_at': '2026-12-15T18:00:00Z',
          },
          {'id': 'sin-nombre', 'state': 'shipping'},
        ],
      };
      final coming = SupplierBoxComing.listFrom(raw);
      expect([for (final order in coming) order.id], ['en-linea', 'sin-fecha']);
      final online = coming.first;
      expect((online.arrivesOn, online.lateDays, online.total, online.lines),
          (DateTime.utc(2026, 12, 18), 2, 14415, 1));
      expect(online.isOnline, isTrue);
      expect(coming.last.isOnline, isFalse);
      expect(SupplierBoxComing.listFrom(null), isEmpty);
    });

    test('lo comprado en una publicación trae su paquete', () {
      final box = SupplierBox.fromMap({
        'id': 'o1',
        'ordered_at': '2026-12-13T18:00:00Z',
        'ready': true,
        'arrival': {'on': '2027-01-02'},
        'lines': [
          {
            'id': 'l1',
            'description': 'Bicycle brake · Color: LF RR',
            'quantity': 2,
            'unit': 19501.0,
            'photo': 'https://ae01.alicdn.com/kf/a.jpg',
            'variant': 'Color: LF RR; Envíos desde: China',
            'packs': 2,
            'units': 1,
            'pack': 'o:i:s',
            'link': 'https://es.aliexpress.com/item/1.html',
            'coming': true,
            'guess': true,
            'product': {'id': 'p1', 'name': 'Freno delantero'},
          },
          {
            'id': 'l2',
            'description': 'Bicycle brake · Color: LF RR',
            'quantity': 2,
            'unit': 19501.0,
            'packs': 2,
            'units': 1,
            'pack': 'o:i:s',
            'product': {'id': 'p2', 'name': 'Freno trasero'},
          },
          {
            'id': 'l3',
            'description': 'Auriculares',
            'name': 'Juego de dirección 44/44',
            'quantity': 8,
            'unit': 1000,
            'variant': 'Color: MS-01B',
            'packs': 2,
            'units': 4,
            'pack': 'o:i:t',
          },
        ],
      });
      expect(box.isOnline, isTrue);
      expect(box.arrivesOn, DateTime.utc(2027, 1, 2));
      final [front, rear, headset] = box.lines;
      expect(box.packOf(rear), [front, rear]);
      expect((front.isGuess, front.isComing, front.link!.host),
          (true, true, 'es.aliexpress.com'));
      expect((rear.isGuess, rear.link), (false, null));
      expect(supplierBoxPack(front), 'LF RR, China');
      expect(supplierBoxPack(headset), 'MS-01B · 2 paquetes de 4');
      expect(supplierBoxLineName(headset), 'Juego de dirección 44/44');
      expect(supplierBoxLineName(front), 'Bicycle brake · Color: LF RR');
    });

    test('cuándo llega', () {
      String? arrives(DateTime? on, [int late = 0]) =>
          supplierBoxArrives(on: on, lateDays: late, now: now);
      expect(arrives(null), isNull);
      expect(arrives(DateTime.utc(2026, 12, 17)), 'Llega hoy');
      expect(arrives(DateTime.utc(2026, 12, 18)), 'Llega mañana');
      expect(arrives(DateTime.utc(2026, 12, 22)), 'Llega el 22 de diciembre');
      expect(arrives(DateTime.utc(2026, 12, 16), 1), 'Atrasado 1 día');
      expect(arrives(DateTime.utc(2026, 12, 12), 5), 'Atrasado 5 días');
    });

    test('los trabajos que esperaban algo', () {
      final jobs = SupplierBoxJob.listFrom([
        {
          'id': 'j1',
          'number': 'PG-1',
          'who': 'Ana',
          'products': ['CADENA\n9 VEL', null],
        },
        {'number': 'sin id'},
      ]);
      expect(jobs.single.products, ['CADENA 9 VEL']);
      expect(SupplierBoxJob.listFrom(null), isEmpty);
    });

    test('la compra en que quedó, y la que ya estaba', () {
      final entered = SupplierBoxEntered.fromMap({
        'invoice': {'id': 'c1', 'number': '56', 'total': 16460, 'balance': 0},
        'units': 5,
        'missing': 2,
        'products': [
          {'id': 'p1', 'name': 'Cámara', 'before': -1, 'after': 3},
        ],
        'waiting': <Object?>[],
      });
      expect(entered.isPaid, isTrue);
      expect(entered.already, isFalse);
      expect(entered.products.single.before, -1);
      final again = SupplierBoxEntered.fromMap({
        'already': true,
        'invoice': {'id': 'c1', 'number': '56', 'total': 16460, 'balance': 9},
      });
      expect(again.already, isTrue);
      expect(again.isPaid, isFalse);
      expect(() => SupplierBoxEntered.fromMap({'units': 1}),
          throwsFormatException);
    });
  });

  group('revisarla', () {
    late FakeSupplierBoxService service;
    late SupplierBoxController controller;

    SupplierBoxController build() =>
        SupplierBoxController(service: service, clock: () => now);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FormDrafts.store = SharedPreferencesFormDraftStore();
      FormDrafts.currentUserId = () => 'persona-prueba';
      service = FakeSupplierBoxService();
      controller = build();
    });
    tearDown(() {
      controller.dispose();
      FormDrafts.currentUserId = () => null;
    });

    SupplierBoxLine line(String id) =>
        controller.lines.firstWhere((line) => line.id == id);

    test('lo que falta se dice en orden, y sólo después de querer ingresar',
        () async {
      await controller.open(FakeSupplierBoxService.first);
      expect(controller.pending, isNull);
      expect(await controller.save(), isFalse);
      expect(controller.pending, SupplierBoxPending.unmarked);
      expect(controller.pendingLine!.id, 'l1');
      controller.markRest(came: true);
      expect(controller.pending, SupplierBoxPending.product);
      expect(controller.pendingLine!.id, 'l3');
      controller.setProduct(line('l3'), FakeSupplierBoxService.cable);
      expect(controller.pending, isNull,
          reason: 'el papel se pregunta con su propio toque');
      expect(await controller.save(), isFalse);
      expect(controller.pending, SupplierBoxPending.paper);
      controller.setNumber('77');
      expect(controller.pending, isNull);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.paper.number, '77');
      expect(controller.entered!.units, 62);
    });

    test('una que no cobraron no necesita producto', () async {
      await controller.open(FakeSupplierBoxService.first);
      controller
        ..toggle(line('l1'))
        ..toggle(line('l2'))
        ..setArrived(line('l3'), 0)
        ..setNumber('77');
      expect(controller.needsProduct(line('l3')), isTrue,
          reason: 'pagaron el pedido entero: ésa también la cobraron');
      controller.setChargedMissing(line('l3'), false);
      expect(controller.needsProduct(line('l3')), isFalse);
      // (15.000 + 19.000) × 0,91 × 1,19.
      expect(controller.total, 36819);
      expect(controller.unpaid, 36819 - 43316);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.lines['l3'], (0, 0, null));
    });

    test('el total del papel dice si cobraron lo que falta', () async {
      await controller.open(FakeSupplierBoxService.first);
      controller.setArrived(line('l2'), 1);
      expect(controller.chargedMissing(line('l2')), isTrue);
      controller.setTotal(33028);
      expect(controller.chargedMissing(line('l2')), isFalse,
          reason: 'el papel suma menos que el pedido');
      expect(controller.isTotalFar, isFalse);
      controller.setTotal(330280);
      expect(controller.isTotalFar, isTrue);
      controller.setTotal(null);
      expect(controller.total, 43316);
    });

    test('más de las pedidas también se cobran', () async {
      await controller.open(FakeSupplierBoxService.second);
      controller.setArrived(line('m1'), 12);
      expect(controller.chargedOf(line('m1')), 12);
      expect(controller.total, 14280);
      controller.toggle(line('m1'));
      expect(controller.isMarked(line('m1')), isFalse);
      expect(controller.total, 11900);
    });

    test('al que no cobra IVA aparte no se le suma', () async {
      service.box2 = SupplierBox.fromMap({
        'id': FakeSupplierBoxService.second,
        'supplier': 'Importadora Tres',
        'ordered_at': '2026-12-12T18:00:00+00:00',
        'net': 11900,
        'total': 11900,
        'no_tax': true,
        'ready': true,
        'lines': [
          {'id': 'm1', 'description': 'DISCO', 'quantity': 10, 'unit': 1000},
        ],
      });
      await controller.open(FakeSupplierBoxService.second);
      expect(controller.total, 11900);
      controller.setArrived(line('m1'), 5);
      controller.setChargedMissing(line('m1'), false);
      expect(controller.total, 5950, reason: 'con su parte del envío');
      expect(service.box2.unitCostOf(line('m1')), 1190);
    });

    test('lo revisado queda en el equipo para seguir al otro día', () async {
      await controller.open(FakeSupplierBoxService.first);
      controller
        ..toggle(line('l1'))
        ..setArrived(line('l2'), 1)
        ..setChargedMissing(line('l2'), false)
        ..setProduct(line('l3'), FakeSupplierBoxService.cable)
        ..setNumber('77')
        ..setOn(DateTime(2026, 12, 15))
        ..dispose();
      await Future<void>.delayed(Duration.zero);
      controller = build();
      await controller.open(FakeSupplierBoxService.first);
      expect(controller.marked, 2);
      expect(controller.chargedOf(line('l2')), 1);
      expect(
          controller.productOf(line('l3'))!.name, 'Piola de cambio MTB 1,90 m');
      expect(controller.number, '77');
      expect(controller.on, DateTime.utc(2026, 12, 15));

      controller.toggle(line('l3'));
      expect(await controller.save(), isTrue);
      await controller.open(FakeSupplierBoxService.first);
      expect(controller.marked, 0, reason: 'ya entró: el borrador se fue');
    });

    test('mientras se guarda nadie cambia nada, y un segundo toque no repite',
        () async {
      await controller.open(FakeSupplierBoxService.second);
      controller.toggle(line('m1'));
      final first = controller.save();
      expect(controller.isSaving, isTrue);
      expect(await controller.save(), isFalse);
      controller
        ..setNumber('otro')
        ..toggle(line('m1'));
      expect(await first, isTrue);
      expect(service.sent, hasLength(1));
      expect(service.sent.single.paper.number, '5551');
    });

    test('lo reclamado es lo que cobraron y no venía', () async {
      await controller.open(FakeSupplierBoxService.first);
      controller.setArrived(line('l1'), 7);
      expect(
          supplierBoxClaim(
            missing: controller.claimed,
            number: '77',
            ref: 'P-1',
            greeting: 'Ana',
          ),
          'Hola Ana, llegó el pedido P-1 (factura 77), pero faltaron estas '
          'cosas, que vienen cobradas:\n'
          '\n• 3 × CAMARA 26 X 1.95/2.20 A/V 48MM (10011)\n'
          '\n¿Me lo puede mandar en el próximo despacho, o prefiere hacer una '
          'nota de crédito? Gracias.');
      controller.setChargedMissing(line('l1'), false);
      expect(controller.claimed, isEmpty);
    });
  });

  test('el pago del banco dice si calza', () {
    final box = FakeSupplierBoxService().box1;
    expect(supplierBoxPaid(box, 43316, now: now),
        'Igual a lo pagado el 14 de diciembre');
    expect(supplierBoxPaid(box, 45000, now: now),
        '\$43.316 pagados el 14 de diciembre · faltan \$1.684');
    expect(supplierBoxPaid(box, 43000, now: now),
        '\$43.316 pagados el 14 de diciembre · quedan \$316 a favor');
    expect(supplierBoxPaid(FakeSupplierBoxService().box2, 1, now: now), isNull);
  });

  test('lo que debía de antes explica un pago más corto (20261229020000)', () {
    final box = SupplierBox.fromMap({
      'id': 'pedido',
      'supplier_id': 'norte',
      'supplier': 'Distribuidora Norte',
      'ordered_at': '2026-12-12T18:00:00Z',
      'ready': true,
      'total': 35700,
      'paid': {'on': '2026-12-14', 'amount': 29700},
      'dues': [
        dueMoney('a'),
        // Lo que sólo se reclamó no se puede descontar todavía.
        dueMoney('c', state: 'claimed', amount: 900),
        duePiece('b', 'Biela izquierda'),
      ],
      'lines': [
        {'id': 'l1', 'description': 'CAMARA 29', 'quantity': 30, 'unit': 1000},
      ],
    });
    expect(box.credit, 6000);
    expect(box.owedPieces.single.item, 'Biela izquierda');
    expect(box.settles(35700), isTrue);
    expect(supplierBoxPaid(box, 35700, now: now),
        '\$29.700 pagados el 14 de diciembre + \$6.000 a favor');
    expect(box.settles(36000), isFalse);
    expect(supplierBoxPaid(box, 36000, now: now),
        '\$29.700 pagados el 14 de diciembre · faltan \$6.300');
    expect(
        SupplierBox.fromMap({
          'id': 'x',
          'ordered_at': '2026-12-12T18:00:00Z',
        }).dues,
        isEmpty);
  });

  test('por qué no entró, en palabras', () {
    String why(String message) =>
        supplierBoxFailure(PostgrestException(message: message),
            supplier: 'Repuestos Uno');
    expect(why('supplier_order_lines_changed'),
        'No se ingresó la caja: el pedido cambió');
    expect(why('supplier_order_product_missing'),
        contains('ya no está en el catálogo'));
    expect(why('otra cosa'), startsWith('No se ingresó la caja: '));
  });

  test('leerla se reintenta sola, e ingresarla se llama por su nombre', () {
    final base = Uri.parse('https://base.example.invalid/rest/v1/rpc/');
    for (final read in [
      'supplier_order_box_v1',
      'supplier_orders_in_transit_v1',
      'supplier_box_products_v1',
      'supplier_box_jobs_v1',
    ]) {
      expect(classifyRequest('POST', base.resolve(read)).effect,
          RequestEffect.read,
          reason: read);
    }
    final save =
        classifyRequest('POST', base.resolve('supplier_order_receive_v1'));
    expect(save.effect, isNot(RequestEffect.read));
    expect(save.label, 'Caja de un proveedor');
  });
}
