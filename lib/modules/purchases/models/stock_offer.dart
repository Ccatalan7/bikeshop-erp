import 'package:flutter/foundation.dart';

import 'part_grade.dart';
import 'stock_need.dart';

/// Algo que falta y que este proveedor también vende, aunque el de siempre sea
/// otro (`stock_order_offers_v1`, 20261231201000): cuál de los suyos, cuántos
/// conviene sumar y cuánto antes llegaría.
@immutable
class StockOffer {
  const StockOffer({
    required this.needKey,
    required this.buy,
    required this.units,
    required this.sooner,
    this.due = false,
    this.usualSupplier,
    this.usualCost,
    this.usualGrade,
    this.costOn,
    this.brand,
    this.grade,
  });

  final String needKey;
  final StockNeedBuy buy;
  final int units;

  /// Días antes que pidiéndolo al de siempre.
  final int sooner;

  /// Al pedido de este proveedor le toca salir ya.
  final bool due;
  final String? usualSupplier;
  final double? usualCost;
  final double? usualGrade;

  /// De cuándo es el precio. Sin fecha nunca se le ha comprado: es el de la
  /// ficha y hay que confirmarlo.
  final DateTime? costOn;
  final String? brand;
  final PartGrade? grade;

  /// Lo que cuesta de más cada una. Bajo cero, de menos; nulo si uno de los dos
  /// precios no se sabe.
  double? get dearer {
    final usual = usualCost ?? 0;
    return costOn == null || usual <= 0 ? null : buy.cost - usual;
  }

  /// Uno si su nota es mejor que la de siempre, menos uno si es peor. Cero si es
  /// igual o falta una de las dos.
  int get better => switch ((grade?.value, usualGrade)) {
        (final own?, final usual?) => own.compareTo(usual),
        _ => 0,
      };

  static StockOffer? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString();
    final buy = StockNeedBuy.fromMap(raw['buy']);
    final units = _number(raw['units'])?.round() ?? 0;
    if (key == null || buy == null || buy.supplierId == null || units <= 0) {
      return null;
    }
    final brand = raw['brand'];
    return StockOffer(
      needKey: key,
      buy: buy,
      units: units,
      sooner: _number(raw['sooner'])?.round() ?? 0,
      due: raw['due'] == true,
      usualSupplier: raw['usual_supplier']?.toString(),
      usualCost: _number(raw['usual_cost']),
      usualGrade: _number(raw['usual_grade']),
      costOn: DateTime.tryParse(raw['cost_on']?.toString() ?? ''),
      brand: brand is Map ? brand['name']?.toString().trim() : null,
      grade: PartGrade.fromMap(raw['grade']),
    );
  }

  static double? _number(Object? raw) => switch (raw) {
        num() => raw.toDouble(),
        String() => double.tryParse(raw),
        _ => null,
      };
}

/// La oferta junto a su necesidad como está ahora.
@immutable
class StockOrderOffer {
  const StockOrderOffer({required this.need, required this.offer});

  final StockNeed need;
  final StockOffer offer;

  /// Lo que suma al pedido, sin IVA.
  double get net => offer.buy.costFor(offer.units);
}
