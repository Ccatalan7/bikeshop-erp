import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due_copy.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

import '../support/fake_supplier_dues_gateway.dart';

/// Lo que quedó debiendo un proveedor: cómo se dice, y en qué queda.
void main() {
  List<SupplierDue> read(List<Map<String, Object?>> rows) =>
      SupplierDue.listFrom(rows);
  final now = DateTime.utc(2026, 12, 28, 18);

  group('cómo se dice', () {
    test('la plata va sumada y las piezas con su nombre', () {
      final dues = read([
        dueMoney('a'),
        dueMoney('b', amount: 1500, invoice: '9003'),
        duePiece('c', 'Biela izquierda'),
        duePiece('d', 'Cámara 26', quantity: 3),
      ]);
      expect(supplierDuesLine(dues), '\$7.500 · biela izquierda · 3 cámara 26');
      expect(supplierDueTitle(dues.first), '\$6.000 a favor');
      expect(supplierDueTitle(dues[2]), '1 biela izquierda');
      expect(supplierDueWhere(dues.first, now: now), 'Factura 9001 · 1 dic');
      expect(supplierDuesHeading(dues), 'Nos debe');
    });

    test('un reclamo sin respuesta no es una deuda todavía', () {
      final claimed = read([
        dueMoney('a', state: 'claimed', amount: null, item: 'Cadena 8v'),
      ]);
      expect(supplierDuesHeading(claimed), 'Reclamado');
      expect(supplierDueTitle(claimed.single), 'Reclamo por cadena 8v');
      expect(supplierDueState(claimed.single), 'Reclamado · sin respuesta');
      expect(supplierDuesLine(claimed), 'reclamo por cadena 8v');
    });

    test('lo que ya se descontó no se cobra de nuevo', () {
      final dues = read([dueMoney('a', discounted: true)]);
      expect(supplierDuesToAsk(dues), isEmpty);
      expect(supplierDuesReminder(dues), isNull);
      expect(supplierDueState(dues.single),
          'Descontado · falta ingresar esa compra');
    });

    test('la nota de crédito: la que falta se dice, y la que llegó también',
        () {
      expect(supplierDueState(read([dueMoney('a', lacks: true)]).single),
          'Falta su nota de crédito');
      expect(supplierDueState(read([dueMoney('a', official: '77')]).single),
          'Nota de crédito 77');
      expect(supplierDueState(read([dueMoney('a')]).single), isNull);
    });
  });

  group('lo que se le escribe', () {
    test('en el pedido, de qué factura es cada cosa', () {
      final dues = read([dueMoney('a'), duePiece('b', 'Biela izquierda')]);
      expect(
          supplierDuesInOrder(dues),
          'Quedaron de antes \$6.000 a favor (factura 9001) y 1 biela '
          'izquierda que faltó en la factura 9002: ¿los puede considerar en '
          'este pedido?');
      // La base reconoce una línea pedida por «8 × …»: aquí no puede salir.
      expect(supplierDuesInOrder(dues), isNot(contains('×')));
      expect(supplierDuesInOrder(const []), isNull);
    });

    test('por su cuenta, con saludo o sin él si ya se saludaron', () {
      final dues = read([dueMoney('a')]);
      expect(
          supplierDuesReminder(dues, greeting: 'Ana'),
          'Hola Ana, nos quedaron pendientes \$6.000 a favor (factura 9001). '
          '¿Lo puede considerar en el próximo pedido? Gracias.');
      expect(supplierDuesReminder(dues, greeted: true),
          startsWith('Nos quedaron pendientes'));
    });

    test('a quien cobró lo que no llegó se le pide su nota de crédito', () {
      expect(
          supplierDuesReminder(read([dueMoney('a', lacks: true)]),
              greeted: true),
          'Nos quedaron pendientes \$6.000 a favor (factura 9001). ¿Lo puede '
          'considerar en el próximo pedido y enviarme la nota de crédito de la '
          'factura 9001? Gracias.');
      expect(
          supplierDuesReminder(
              read([
                dueMoney('a', lacks: true),
                dueMoney('b', lacks: true, invoice: '9003'),
              ]),
              greeted: true),
          contains('y enviarme la nota de crédito?'));
    });

    test('lo dañado y lo cambiado se dicen como fueron', () {
      expect(
          supplierDuesReminder(
              read([
                duePiece('a', 'Cámara 26', quantity: 2, reason: 'damaged'),
                duePiece('b', 'Cadena', reason: 'swapped'),
              ]),
              greeted: true),
          contains('2 cámara 26 que llegaron con daño en la factura 9002 y '
              '1 cadena que no era lo pedido en la factura 9002'));
    });
  });

  group('en qué queda', () {
    test('se lee una vez para todas las pantallas y sigue los cambios',
        () async {
      final gateway = FakeSupplierDuesGateway([
        dueMoney('a'),
        duePiece('b', 'Cadena', supplier: 'sur'),
      ]);
      final service = SupplierDuesService(gateway: gateway);
      addTearDown(service.dispose);
      service
        ..follow()
        ..follow();
      await pumpEventQueue();
      expect(gateway.loads, 1);
      expect(gateway.watched, ['taller']);
      expect(service.of('norte').single.id, 'a');
      expect(service.of('sur').single.id, 'b');
      expect(service.of(null), isEmpty);

      gateway.rows = [duePiece('b', 'Cadena', supplier: 'sur')];
      gateway.changed!();
      await pumpEventQueue();
      expect(service.of('norte'), isEmpty);
    });

    test('con otra cuenta parte de cero', () async {
      final gateway = FakeSupplierDuesGateway([dueMoney('a')]);
      final service = SupplierDuesService(gateway: gateway);
      addTearDown(service.dispose);
      service.follow();
      await pumpEventQueue();
      gateway
        ..tenant = 'otro'
        ..rows = [];
      service.follow();
      expect(service.of('norte'), isEmpty);
      await pumpEventQueue();
      expect(gateway.watched, ['otro']);
    });

    test('se cierra, se deshace, y lo que no se guardó se dice', () async {
      final gateway =
          FakeSupplierDuesGateway([dueMoney('a'), duePiece('b', 'Cadena')]);
      final service = SupplierDuesService(gateway: gateway);
      addTearDown(service.dispose);
      await service.load();
      final piece = service.of('norte').last;
      expect(await service.end(piece, SupplierDueEnd.arrived), isTrue);
      expect(service.of('norte').single.id, 'a');
      expect(await service.end(piece, SupplierDueEnd.open), isTrue);
      expect(service.of('norte'), hasLength(2));
      expect(gateway.ended, ['b arrived', 'b open']);

      // Lo que ya entró al stock no vuelve a deberse por aquí.
      gateway.final_.add('b');
      await service.end(piece, SupplierDueEnd.arrived);
      expect(await service.end(piece, SupplierDueEnd.open), isFalse);

      gateway.failure = StateError('sin red');
      expect(
          await service.end(service.of('norte').first, SupplierDueEnd.dropped),
          isFalse);
      expect(service.of('norte').single.id, 'a');
      await service.load();
      expect(service.of('norte').single.id, 'a', reason: 'se queda lo leído');
    });

    test('leer se puede repetir, y cerrar es un guardado', () {
      final base = Uri.parse('https://x.example/rest/v1/rpc/');
      expect(classifyRequest('POST', base.resolve('supplier_dues_v1')).effect,
          RequestEffect.read);
      final close =
          classifyRequest('POST', base.resolve('supplier_due_close_v1'));
      expect(close.effect, isNot(RequestEffect.read));
      expect(close.label, 'Lo que debe un proveedor');
    });
  });
}
