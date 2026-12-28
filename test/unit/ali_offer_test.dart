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

  test('una respuesta que no se entiende no es una oferta', () {
    expect(AliOffer.fromMap(null), isNull);
    expect(AliOffer.fromMap({...raw, 'state': 'otro'}), isNull);
    expect(AliOffer.fromMap({...raw, 'units': 0}), isNull);
    expect(AliOffer.fromMap({...raw, 'item_id': null}), isNull);
    expect(offer().url.toString(),
        'https://www.aliexpress.com/item/1005000000000222.html');
  });
}
