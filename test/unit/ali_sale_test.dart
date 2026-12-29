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

  test('sirve el que más baja de los que alcanza', () {
    // $104.958 con el cupón son $98.000 sin él y sin IVA.
    expect(sale().couponFor(104959)?.code, 'INV13');
    expect(sale().couponFor(104957)?.code, 'INV2');
    expect(sale().couponFor(900000)?.code, 'INV20');
    expect(sale().couponFor(9000), isNull);
    expect(sale({'coupons': null}).couponFor(900000), isNull);
  });

  test('cuánto falta para el que sigue, si queda cerca', () {
    final next = sale().nextFor(156100)!;
    expect(next.coupon.code, 'INV20');
    expect(next.missing.round(), 15260);
    expect(sale().couponFor(156100 + next.missing + 1)?.code, 'INV20');
    // Para medio carro más no se dice nada.
    expect(sale().nextFor(110000), isNull);
    // El primero se dice igual: sin él no hay cupón.
    expect(sale().nextFor(9000)?.coupon.code, 'INV2');
    expect(sale().nextFor(900000), isNull);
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
