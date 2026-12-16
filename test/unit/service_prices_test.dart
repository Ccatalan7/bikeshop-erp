import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/service_price.dart';
import 'package:vinabike_erp/modules/inventory/models/service_price_copy.dart';
import 'package:vinabike_erp/modules/inventory/services/service_prices_controller.dart';

import '../support/fake_service_prices_service.dart';

/// Miércoles 16 de diciembre de 2026, 10:32 en Chile.
final _now = DateTime.utc(2026, 12, 16, 13, 32);

ServicePrice _service({
  double price = 8000,
  double perMonth = 2,
  double? charged,
  int times = 0,
  int above = 0,
  int below = 0,
}) =>
    ServicePrice.fromMap(FakeServicePricesService.service(
      's',
      'Servicio',
      price: price,
      perMonth: perMonth,
      charged: charged,
      times: times,
      above: above,
      below: below,
    ))!;

void main() {
  group('cuánto suma', () {
    test('cuenta contra lo que ya se cobra, igual que la base', () {
      expect(_service(charged: 9333).gainAt(12000), 5300);
      expect(_service(charged: 9333).gainAt(9000), 0,
          reason: 'ya se cobra más');
      expect(_service().gainAt(8000), 0);
    });

    test('un descuento de costumbre no infla la suma', () {
      expect(_service(price: 10000, charged: 9000).gainAt(12000), 4000);
    });

    test('una baja resta', () {
      expect(_service(charged: 9333).gainAt(7000), -2000);
    });

    test('se lee como cifra', () {
      expect(servicePriceGain(_service(charged: 9333), 12000), '+\$5.300');
      expect(servicePriceGain(_service(charged: 9333), 9000), 'Sólo la lista');
      expect(servicePriceGain(_service(), 7000), '−\$2.000');
      expect(servicePricesTotal(31500), '+\$31.500 al mes');
      expect(servicePricesTotal(0), isNull);
    });
  });

  test('una lista que quedó atrás lo dice; una que calza, no', () {
    expect(serviceOverList(_service(times: 40, above: 31)),
        '31 de 40 ventas sobre la lista');
    expect(serviceOverList(_service(times: 20, below: 14)),
        '14 de 20 ventas bajo la lista');
    expect(serviceOverList(_service(times: 20, above: 8)), isNull);
    expect(serviceOverList(_service(times: 2, above: 2)), isNull,
        reason: 'dos ventas no dicen nada');
    expect(_service(times: 40, above: 31).outgrewList, isTrue);
  });

  test('los días, con su año cuando no es de éste', () {
    expect(serviceDay(DateTime(2026, 12, 16), now: _now), '16 dic');
    expect(serviceDay(DateTime(2025, 8, 20), now: _now), '20 ago 2025');
    // 01:30 UTC del 17 todavía es 16 en el taller.
    expect(serviceDay(DateTime.utc(2026, 12, 17, 1, 30), now: _now), '16 dic');
    expect(servicePerMonth(_service(perMonth: 6.8)), '6,8 al mes');
    expect(servicePerMonth(_service(perMonth: 3)), '3 al mes');
  });

  group('la tanda', () {
    late FakeServicePricesService service;
    late ServicePricesController controller;

    ServicePrice of(String id) =>
        controller.services!.firstWhere((service) => service.id == id);

    setUp(() async {
      service = FakeServicePricesService();
      controller = ServicePricesController(service: service);
      await controller.load();
    });
    tearDown(() => controller.dispose());

    test('parte con lo propuesto', () {
      expect([for (final s in controller.going) s.id],
          ['maza', 'direccion', 'camara']);
      // 5 × (11.000 − 8.200) + 2 × (9.000 − 7.000) + 0.
      expect(controller.gain, 18000);
    });

    test('se saca uno, se cambia otro y se suma uno que no estaba', () {
      controller
        ..toggle(of('direccion'))
        ..write(of('maza'), 10000)
        ..write(of('centrado'), 12000);
      expect([for (final s in controller.going) s.id],
          ['maza', 'camara', 'centrado']);
      expect(controller.gain, 9000 + 6000);
      // Escribir de nuevo en el que se sacó lo devuelve.
      controller.write(of('direccion'), 8000);
      expect(controller.goesIn(of('direccion')), isTrue);
      // El mismo precio de la lista, o nada, no es un cambio.
      controller
        ..write(of('centrado'), 10000)
        ..write(of('maza'), null);
      expect([for (final s in controller.going) s.id], ['direccion', 'camara']);
    });

    test('se aprueba junta y se deshace junta', () async {
      controller.write(of('maza'), 10000);
      final (edits, error) = await controller.apply();
      expect(error, isNull);
      expect(service.commands.single,
          'apply maza:7000>10000 direccion:5000>9000 camara:2000>4000');
      expect(controller.going, isEmpty);
      expect(of('maza').price, 10000);
      expect(of('maza').changed!.from, 7000);

      expect(await controller.undo(edits!), isNull);
      expect(service.commands.last,
          'undo maza:10000>7000 direccion:9000>5000 camara:4000>2000');
      expect(of('maza').price, 7000);
      expect(of('maza').proposal!.price, 11000);
    });

    test('si un precio cambió entre medio, se relee y no se pisa', () async {
      service.services.first['price'] = 7500.0;
      controller.write(of('maza'), 10000);
      final (edits, error) = await controller.apply();
      expect(edits, isNull);
      expect(error, isNotNull);
      expect(of('maza').price, 7500);
      expect(controller.nextOf(of('maza')), 10000, reason: 'lo escrito queda');
      expect((await controller.apply()).$2, isNull, reason: 'ahora sí');
    });

    test('mientras se guarda, otro toque no repite el cambio', () async {
      final first = controller.apply();
      final (edits, error) = await controller.apply();
      expect((edits, error), isNot((isNotNull, isNull)));
      expect((await first).$1, hasLength(3));
      expect(service.commands, hasLength(1));
    });

    test('lo anotado de otro taller no se pierde si no se guardó', () async {
      controller.startAsking(of('maza'));
      controller.marketDraft
        ..source = ' Taller Tres '
        ..place = 'Calle Larga'
        ..prices['maza'] = 11500;
      controller.stopAsking();
      expect(controller.marketDraft.prices, {'maza': 11500});

      controller.startAsking();
      service.writeError = StateError('sin red');
      expect(await controller.saveMarketDraft(), isNotNull);
      expect(controller.isAsking, isTrue);
      service.writeError = null;
      expect(await controller.saveMarketDraft(), isNull);
      expect(
          service.commands.last, 'market Taller Tres|Calle Larga| maza:11500');
      expect(controller.isAsking, isFalse);
      expect(controller.marketDraft.prices, isEmpty);
      expect(of('maza').market, hasLength(3));
    });

    test('lo que falla al leer deja lo anterior a la vista', () async {
      service.loadError = StateError('sin red');
      await controller.load();
      expect(controller.isStale, isTrue);
      expect(controller.services, isNotEmpty);
      service.loadError = null;
      await controller.load();
      expect(controller.isStale, isFalse);
    });
  });

  test('los talleres anotados salen una vez, con su último enlace', () {
    final services = ServicePrices.fromMap({
      'services': [
        {
          'product_id': 'a',
          'name': 'A',
          'price': 1,
          'market': [
            {
              'id': '1',
              'source': 'Taller Uno',
              'price': 1,
              'read_on': '2026-08-01'
            },
            {'id': '2', 'source': 'Taller Uno', 'place': 'Centro', 'price': 2},
          ],
        },
        {
          'product_id': 'b',
          'name': 'B',
          'price': 1,
          'market': [
            {
              'id': '3',
              'source': 'taller uno',
              'price': 1,
              'read_on': '2026-12-01',
              'url': 'https://example.com',
            },
          ],
        },
      ],
    })!
        .services;
    expect([for (final shop in serviceShops(services)) (shop.shop, shop.url)],
        [('taller uno', 'https://example.com'), ('Taller Uno, Centro', null)]);
  });
}
