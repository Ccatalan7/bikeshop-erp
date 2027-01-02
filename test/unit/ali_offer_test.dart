import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_offer.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need_copy.dart';

void main() {
  const raw = {
    'state': 'ok',
    'item_id': '1005000000000222',
    'sku_id': '222',
    'units': 4,
    'pack_cost': 5000,
    'shipping_cost': 1000,
    'unit_cost': 1375.0,
    'paid': 1200,
    'arrives_from': '2027-01-09',
    'arrives_to': '2027-01-17',
  };
  final now = DateTime.utc(2026, 12, 28, 15);
  AliOffer offer([Map<String, Object?> changes = const {}]) =>
      AliOffer.fromMap({...raw, ...changes})!;
  StockNeedBuy buy(Map<String, Object?>? ali) => StockNeedBuy.fromMap(
      {'product_id': 'p', 'name': 'Pastilla', 'cost': 1400, 'ali': ali})!;

  test('de un paquete no se compra una parte', () {
    expect(buy(raw).costFor(7), 11000);
    expect(buy(raw).costFor(8), 11000);
    expect(buy(raw).costFor(9), 16000);
    expect(buy(raw).costFor(0), 0);
    expect(offer().step, 4);
    expect(aliPacks(offer(), 7), '2 paquetes de 4');
    expect(aliPacks(offer(), 4), '1 paquete de 4');
    expect(aliPacks(offer({'units': 1}), 3), isNull);
  });

  test('de un juego se paga entero aunque se necesite una mitad', () {
    final set = {...raw, 'units': 1, 'share': 0.5, 'pack_cost': 40000};
    expect(buy(set).costFor(1), 41000);
    expect(offer(set).unitCostFor(1), 20500);
    expect(aliPacks(offer(set), 1), 'Viene en juego');
    // Agotado, vale lo que costó entero la última vez: la mitad son 1.400.
    expect(buy({...set, 'state': 'out_of_stock'}).costFor(2), 5600);
  });

  test('si no se puede volver a comprar manda la última compra', () {
    for (final (state, label) in [
      ('out_of_stock', 'Sin stock'),
      ('sku_gone', 'Ya no está esa opción'),
      ('item_gone', 'Ya no se vende'),
      ('not_shipped', 'No llega a Chile'),
      ('unread', 'Sin precio de hoy'),
    ]) {
      final gone = {...raw, 'state': state};
      expect(offer(gone).state.label, label);
      expect(offer(gone).buyable, isFalse);
      expect(buy(gone).costFor(7), 9800);
      expect(aliChange(offer(gone), 7), isNull);
      expect(offer(gone).unitCostFor(7), isNull);
      expect(offer(gone).step, 1);
    }
    expect(buy({...raw, 'shipping_cost': null}).costFor(7), 9800,
        reason: 'Sin el envío no hay precio de hoy');
    expect(buy(null).costFor(7), 9800);
  });

  test('cuánto cambió y cuándo llega', () {
    // 11.000 por ocho; 16.000 por doce: el envío se reparte entre más.
    expect(offer().unitCostFor(8), 1375);
    expect(offer().unitCostFor(7), 1375, reason: 'Llegan ocho igual');
    expect(offer().unitCostFor(0), 1375);
    expect(aliChange(offer(), 8), '15 %');
    expect(aliChange(offer(), 12), '11 %');
    expect(offer().changeFor(8), greaterThan(0));
    expect(aliChange(offer({'paid': 1500}), 8), '8 %');
    expect(offer({'paid': 1500}).changeFor(8), lessThan(0));
    expect(aliChange(offer({'paid': 1360}), 8), isNull,
        reason: 'Casi no se movió');
    expect(aliChange(offer({'paid': null}), 8), isNull);
    expect(stockDays(offer().arrivesFrom, offer().arrivesTo), '9–17 ene');
    expect(stockDays(DateTime(2026, 12, 28), DateTime(2027, 1, 6)),
        '28 dic – 6 ene');
    expect(stockDays(DateTime(2027, 1, 6), DateTime(2027, 1, 6)), '6 ene');
    expect(stockDays(null, DateTime(2027)), isNull);
    expect(
        stockReadAt(DateTime.utc(2026, 12, 28, 10, 50), now: now), 'hoy 07:50');
    expect(
        stockReadAt(DateTime.utc(2026, 12, 27, 22, 5), now: now), 'ayer 19:05');
  });

  test('el total cuenta con el descuento habitual y se sabe cuánto pesa', () {
    // Oficial con IVA, 7.000 el paquete; al pagar suele quedar en 5.000. El
    // envío es gratis desde 9.000 por la compra completa.
    final usual = {
      ...raw,
      'list_cost': 7000,
      'shipping_cost': 0,
      'free_over': 9000,
    };
    expect(buy(usual).costFor(7), 10000);
    expect(offer(usual).unitCostFor(8), 1250);
    expect(offer(usual).listUnitCostFor(8), 1750);
    expect(offer(usual).freeOver, 9000);
    final set = {...usual, 'units': 1, 'share': 0.5};
    expect(offer(set).listUnitCostFor(1), 3500, reason: 'La mitad del juego');
    // Sin descuento contado no hay otra cifra.
    expect(offer().listUnitCostFor(8), isNull);
    // Estimado, un movimiento chico es el descuento y no el precio.
    expect(aliChange(offer(usual), 8), isNull, reason: '4 % sobre 1.200');
    expect(aliChange(offer({...usual, 'paid': 1000}), 8), '25 %');
  });

  test('una respuesta que no se entiende no es una oferta', () {
    expect(AliOffer.fromMap(null), isNull);
    expect(AliOffer.fromMap({...raw, 'state': 'otro'}), isNull);
    expect(AliOffer.fromMap({...raw, 'units': 0}), isNull);
    expect(AliOffer.fromMap({...raw, 'item_id': null}), isNull);
    expect(
        offer().url.toString(),
        'https://www.aliexpress.com/item/1005000000000222.html'
        '?skuId=222&pdp_ext_f=%7B%22sku_id%22%3A%22222%22%7D');
  });
  group('la misma cosa en otra publicación', () {
    // Todo inventado: de a dos, $4.000 el paquete y $8.000 la de siempre.
    Map<String, Object?> raw([Map<String, Object?> over = const {}]) => {
          'item_id': '1005000000000002',
          'sku_id': '21',
          'units': 2,
          'packs': 3,
          'pack_cost': 7000,
          'shipping_cost': 0,
          'stock': 6,
          'store': 'Otra tienda',
          'rating': 4.7,
          'sold': 88,
          ...over,
        };
    AliOffer usual([Map<String, Object?> over = const {}]) => AliOffer.fromMap({
          'state': 'ok',
          'item_id': '1005000000000001',
          'sku_id': '11',
          'units': 2,
          'pack_cost': 8000,
          'shipping_cost': 0,
          ...over,
        })!;

    test('se compara lo que se paga por lo que se lleva', () {
      final other = AliOtherListing.fromMap(raw())!;
      expect(other.totalFor(6), 21000);
      expect(other.savesFor(usual(), 6), 3000);
      expect(other.worthFor(usual(), 6), isTrue);
      // Un solo paquete: $1.000 menos no vale el cambio.
      expect(other.worthFor(usual(), 2), isFalse);
      // Le quedan seis paquetes.
      expect(other.worthFor(usual(), 12), isTrue);
      expect(other.worthFor(usual(), 13), isFalse);
      expect(other.worthFor(usual(), 0), isFalse);
    });

    test('si sin el descuento habitual sale más cara, no conviene', () {
      // El envío no tiene descuento: gana con él y pierde sin él.
      final other = AliOtherListing.fromMap(raw({
        'pack_cost': 5000,
        'list_cost': 10000,
        'shipping_cost': 2000,
      }))!;
      final now = usual({'pack_cost': 8000, 'list_cost': 9000});
      expect(other.savesFor(now, 6), 7000);
      expect(other.worthFor(now, 6), isFalse);
    });

    test('si la de siempre no se puede comprar, sirve aunque cueste más', () {
      final other = AliOtherListing.fromMap(raw({'pack_cost': 9000}))!;
      expect(other.worthFor(usual({'state': 'out_of_stock'}), 6), isTrue);
      expect(other.worthFor(null, 6), isTrue);
      // Sin leer no es sin vender.
      expect(other.worthFor(usual({'state': 'unread'}), 6), isFalse);
      expect(other.savesFor(null, 6), isNull);
    });

    test('sin precio o sin envío no hay con qué comparar', () {
      expect(AliOtherListing.fromMap(raw({'shipping_cost': null})), isNull);
      expect(AliOtherListing.fromMap(raw({'pack_cost': null})), isNull);
      expect(AliOtherListing.fromMap(null), isNull);
      // La versión que no la conoce sigue sin inventar una de siempre.
      expect(AliOffer.fromMap({'other': raw()}), isNull);
      final buy = StockNeedBuy.fromMap({
        'product_id': 'p1',
        'name': 'Disco',
        'ali': {'other': raw()},
      })!;
      expect(buy.ali, isNull);
      expect(buy.other!.itemId, '1005000000000002');
    });

    test('quién la vende, en una línea', () {
      final other = AliOtherListing.fromMap(raw())!;
      expect(aliOtherFacts(other, 5),
          'Otra tienda · 4,7 · 88 vendidos · 3 paquetes de 2');
      expect(
          aliOtherFacts(
              AliOtherListing.fromMap(raw({'units': 1, 'sold': 5000}))!, 5),
          'Otra tienda · 4,7 · 5.000+ vendidos');
      final known = AliOtherListing.fromMap(raw({'reviews': 1240}))!;
      expect(aliOtherFacts(known, 2),
          'Otra tienda · 4,7 · 1.240 reseñas · 88 vendidos · 1 paquete de 2');
      expect(
          aliSeller(known, sales: false), 'Otra tienda · 4,7 · 1.240 reseñas');
      expect(aliRecord(known), '4,7 de 5 · 1.240 reseñas · 88 vendidos');
      expect(aliSeller(AliOtherListing.fromMap(raw({'reviews': 1}))!),
          'Otra tienda · 4,7 · 1 reseña · 88 vendidos');
      expect(
          aliRecord(AliOtherListing.fromMap(
              raw({'rating': null, 'reviews': null, 'sold': null}))!),
          '');
    });
  });

  group('lo que nunca quedó en qué publicación se compró', () {
    // Todo inventado: de a dos, $3.000 el paquete y $500 de envío. La última vez
    // costó $900 cada una.
    Map<String, Object?> found([Map<String, Object?> over = const {}]) => {
          'item_id': '1005000000000003',
          'sku_id': '31',
          'units': 2,
          'pack_cost': 3000,
          'shipping_cost': 500,
          'free_over': 9000,
          'stock': 5,
          'counts': true,
          ...over,
        };
    StockNeedBuy buy(Map<String, Object?> ali) => StockNeedBuy.fromMap(
        {'product_id': 'p1', 'name': 'Disco', 'cost': 900, 'ali': ali})!;

    test('vale lo que cobra hoy la que se encontró', () {
      final known = buy({'other': found()});
      expect(known.ali, isNull);
      expect(known.foundFor(3)!.itemId, '1005000000000003');
      expect(known.foundFor(3)!.freeOver, 9000);
      // Tres son dos paquetes, y llegan cuatro.
      expect(known.costFor(3), 6500);
      expect(known.other!.unitCostFor(3), 1625);
      expect(known.step, 2);
      expect(known.costFor(0), 0);
      expect(known.other!.unitCostFor(0), isNull);
    });

    test('si no alcanza o todavía no cuenta, manda el costo de antes', () {
      final short = buy({'other': found()});
      expect(short.foundFor(10), isNotNull);
      expect(short.foundFor(11), isNull, reason: 'Quedan cinco paquetes');
      expect(short.costFor(11), 9900);
      for (final off in [
        found({'counts': null}),
        found({'counts': false}),
      ]) {
        final shown = buy({'other': off});
        expect(shown.other, isNotNull);
        expect(shown.foundFor(3), isNull);
        expect(shown.costFor(3), 2700);
        expect(shown.step, 1);
      }
      expect(
          buy({
            'other': found({'stock': null})
          }).foundFor(500),
          isNotNull,
          reason: 'Sin saber cuántas quedan no se descarta');
    });

    test('la opción y el envío, como se leen', () {
      expect(aliOption('Color: RT56 180 mm; Envíos desde: China Mainland'),
          'RT56 180 mm');
      expect(aliOption('Color: Negro; Talla: 56 mm'), 'Negro · Talla: 56 mm');
      expect(aliOption('Negra, 32 perforaciones'), 'Negra, 32 perforaciones');
      expect(aliOption('Ships From: Chile'), '');
      final other = buy({'other': found()}).other!;
      expect(aliShipping(other, 2), r'Con $500 de envío');
      final free = buy({
        'other': found({'shipping_cost': 0})
      }).other!;
      expect(aliShipping(free, 2), r'Envío gratis desde $9.000');
      expect(aliShipping(free, 6), 'Envío incluido');
      expect(
          aliShipping(
              buy({
                'other': found({'shipping_cost': 0, 'free_over': null})
              }).other!,
              2),
          'Envío incluido');
    });

    test('una dudosa se muestra y no se cuenta', () {
      final doubt = buy({
        'maybe': found({'counts': null, 'doubt': 'modelo'})
      });
      expect(doubt.maybe!.doubt, 'modelo');
      expect(aliDoubt(doubt.maybe!.doubt!), 'El modelo');
      expect(doubt.other, isNull);
      expect(doubt.foundFor(3), isNull);
      expect(doubt.costFor(3), 2700);
      expect(doubt.step, 1);
      // Una falta que esta versión no conoce se dice igual.
      expect(aliDoubt('otra cosa'), 'Si es la misma');
    });

    test('la que ya se compró manda sobre cualquier encontrada', () {
      final usual = {
        'state': 'ok',
        'item_id': '1005000000000001',
        'sku_id': '11',
        'units': 1,
        'pack_cost': 1000,
        'shipping_cost': 0,
        'other': found(),
      };
      expect(buy(usual).foundFor(3), isNull);
      expect(buy(usual).costFor(3), 3000);
      expect(buy(usual).step, 1);
      expect(buy(usual).insteadFor(3), isNull);
      // Agotada donde siempre, se compra en la otra: dos paquetes y su envío.
      final gone = buy({...usual, 'state': 'out_of_stock'});
      expect(gone.foundFor(3), isNull, reason: 'No es la única que se conoce');
      expect(gone.insteadFor(3), isNotNull);
      expect(gone.costFor(3), 6500);
      expect(gone.step, 2);
      expect(gone.buyableFor(3), isTrue);
      // De la que no se alcanzó a leer no se sabe nada: no se cambia.
      final unread = buy({...usual, 'state': 'unread'});
      expect(unread.insteadFor(3), isNull);
      expect(unread.costFor(3), 2700);
      expect(unread.buyableFor(3), isFalse);
    });

    test('cada ficha de la fila abierta la trae igual', () {
      final product = StockNeedProduct.fromMap({
        'id': 'p1',
        'name': 'Disco',
        'cost': 900,
        'supplier_id': 's1',
        'ali': {
          'other': found(),
          'maybe': found({'item_id': '1005000000000004', 'doubt': 'marca'}),
        },
      })!;
      expect(product.asBuy!.foundFor(3)!.itemId, '1005000000000003');
      expect(product.asBuy!.maybe!.itemId, '1005000000000004');
    });
  });
}
