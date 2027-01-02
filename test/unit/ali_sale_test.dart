import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_sale.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need_copy.dart';

/// Códigos y montos inventados. Los tramos van sin IVA y el total del carro,
/// con IVA y el cupón ya restado.
void main() {
  const raw = {
    'name': 'Inventada',
    'starts_on': '2027-01-01',
    'ends_on': '2027-01-07',
    'open': true,
    'off': 0.1,
    'coupons': [
      {'code': 'INV2', 'over': 15000, 'off': 2000},
      {'code': 'INV13', 'over': 98000, 'off': 13000},
      {'code': 'INV20', 'over': 160000, 'off': 20000},
    ],
  };
  AliSale sale([Map<String, Object?> change = const {}]) =>
      AliSale.fromMap({...raw, ...change})!;

  test('sin cupón se paga lo que el total ya trae restado', () {
    expect(sale().without(90000), 100000);
    expect(sale({'off': 0}).without(90000), 90000);
  });

  test('sirve el que más baja de los que alcanza, con su IVA', () {
    // El mínimo se mira sin IVA: $116.620 son justo $98.000.
    expect(sale().couponOn(116621)?.code, 'INV13');
    expect(sale().couponOn(116619)?.code, 'INV2');
    expect(sale().couponOn(900000)?.code, 'INV20');
    expect(sale().couponOn(9000), isNull);
    expect(sale({'coupons': null}).couponOn(900000), isNull);
    expect(sale().charged(120000), 120000 - 13000 * 1.19);
    expect(sale().charged(9000), 9000);
  });

  test('cuánto falta para el que sigue, si queda cerca', () {
    final next = sale().nextOn(173000)!;
    expect(next.coupon.code, 'INV20');
    expect(next.missing.round(), 17400);
    expect(sale().couponOn(173000 + next.missing + 1)?.code, 'INV20');
    // Para medio carro más no se dice nada.
    expect(sale().nextOn(120000), isNull);
    // El primero se dice igual: sin él no hay cupón.
    expect(sale().nextOn(9000)?.coupon.code, 'INV2');
    expect(sale().nextOn(900000), isNull);
  });

  test('el cupón va aparte sólo con la campaña abierta y sus códigos', () {
    expect(sale().couponApart, isTrue);
    expect(sale({'open': false}).couponApart, isFalse);
    expect(sale({'coupons': null}).couponApart, isFalse);
  });

  test('hasta cuándo, o cuándo es', () {
    expect(aliSaleDays(sale()), 'hasta el 7 de enero');
    expect(aliSaleDays(sale(), short: true), 'hasta el 7 ene');
    final coming = sale({'open': false});
    expect(aliSaleDays(coming), '1 al 7 de enero');
    expect(aliSaleDays(coming, short: true), '1 al 7 ene');
    expect(
        aliSaleDays(sale({
          'open': false,
          'starts_on': '2026-09-28',
          'ends_on': '2026-10-07'
        })),
        '28 de septiembre al 7 de octubre');
  });

  test('una respuesta que no se entiende no es una campaña', () {
    expect(AliSale.fromMap(null), isNull);
    expect(AliSale.fromMap({...raw, 'off': 0.9}), isNull);
    expect(AliSale.fromMap({...raw, 'ends_on': null}), isNull);
    expect(
        sale({
          'coupons': [
            {'code': 'INV2', 'over': 15000},
            'INV13',
          ]
        }).coupons,
        isEmpty);
  });
}
