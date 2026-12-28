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
    expect(buy(usual).listCostFor(7), 14000);
    expect(offer(usual).unitCostFor(8), 1250);
    expect(offer(usual).listUnitCostFor(8), 1750);
    expect(offer(usual).freeOver, 9000);
    final set = {...usual, 'units': 1, 'share': 0.5};
    expect(offer(set).listUnitCostFor(1), 3500, reason: 'La mitad del juego');
    // Sin descuento contado no hay otra cifra.
    expect(buy(raw).listCostFor(8), buy(raw).costFor(8));
    expect(offer().listUnitCostFor(8), isNull);
    expect(buy({...usual, 'state': 'out_of_stock'}).listCostFor(7), 9800);
    expect(buy(usual).listCostFor(0), 0);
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
    });
  });
}
