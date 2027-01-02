import 'package:flutter/foundation.dart';

/// Un código de la campaña: baja [off] desde una compra de [over]. Los dos van
/// sin IVA, que es como los cuenta AliExpress.
typedef AliCoupon = ({String code, double off, double over});

/// La campaña de cupones que ya está contada en el total del carro: la de hoy,
/// o la que viene (`aliexpress_connection_v1`, 20261229220000).
@immutable
class AliSale {
  const AliSale({
    required this.startsOn,
    required this.endsOn,
    required this.off,
    this.open = false,
    this.expected = false,
    this.coupons = const [],
  });

  final DateTime startsOn, endsOn;

  /// Qué parte de la compra baja. El total del carro ya la trae restada.
  final double off;
  final bool open;

  /// Son las fechas de siempre: todavía no se ven sus códigos.
  final bool expected;
  final List<AliCoupon> coupons;

  /// El mínimo de un código se mira sin IVA, y así también se resta.
  static const double tax = 1.19;

  /// Abierta y con sus códigos a la vista: cada cosa va a su precio y el cupón
  /// aparte, como en la página. Antes, lo que se sabe es un promedio.
  bool get couponApart => open && coupons.isNotEmpty;

  /// Lo mismo pagado sin cupón.
  double without(double total) => total / (1 - off);

  /// El código que más baja de los que alcanza una compra de [listed], con IVA y
  /// sin descuentos (`aliexpress_coupon_for_internal`).
  AliCoupon? couponOn(double listed) {
    // Un total justo en el mínimo lo alcanza: $11.900 con IVA son $10.000, y la
    // división puede dar una millonésima menos.
    final counted = listed / tax + 0.001;
    AliCoupon? best;
    for (final coupon in coupons) {
      if (coupon.over <= counted && coupon.off > (best?.off ?? 0)) {
        best = coupon;
      }
    }
    return best;
  }

  /// Lo que cobra la página por esa compra.
  double charged(double listed) => listed - (couponOn(listed)?.off ?? 0) * tax;

  /// El que sigue, y cuánto le falta al carro. Sólo si queda cerca: sirve para
  /// sumar algo que ya hacía falta, no para inflar el pedido.
  ({AliCoupon coupon, double missing})? nextOn(double listed) {
    final counted = listed / tax, now = couponOn(listed);
    AliCoupon? next;
    for (final coupon in coupons) {
      if (coupon.over > counted &&
          coupon.off > (now?.off ?? 0) &&
          coupon.over < (next?.over ?? double.infinity)) {
        next = coupon;
      }
    }
    if (next == null) return null;
    final missing = (next.over - counted) * tax;
    return now != null && missing > listed / 4
        ? null
        : (coupon: next, missing: missing);
  }

  static AliSale? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final starts = DateTime.tryParse(raw['starts_on']?.toString() ?? '');
    final ends = DateTime.tryParse(raw['ends_on']?.toString() ?? '');
    final off = (raw['off'] as num?)?.toDouble();
    if (starts == null || ends == null || off == null || off < 0 || off > 0.5) {
      return null;
    }
    return AliSale(
      startsOn: starts,
      endsOn: ends,
      off: off,
      open: raw['open'] == true,
      expected: raw['expected'] == true,
      coupons: [
        if (raw['coupons'] case final List list)
          for (final coupon in list)
            if (coupon
                case {
                  'code': final String code,
                  'off': final num off,
                  'over': final num over
                })
              (code: code, off: off.toDouble(), over: over.toDouble()),
      ],
    );
  }
}
