import 'package:flutter/foundation.dart';

// El presupuesto de compra del mes (`purchase_month_internal`, 20261230160000): la
// parte de lo que entra que el taller compra en mercadería, menos lo comprado y lo
// pedido. Las cifras las pone la base; aquí sólo se resta la compra que se mira. Qué
// dice la pantalla lo pone `cash_ahead_copy.dart`.

/// Un mes: lo que entró y lo que se compró en mercadería.
@immutable
class PurchaseTurn {
  const PurchaseTurn({
    required this.month,
    required this.income,
    required this.bought,
  });

  /// Su primer día.
  final DateTime month;
  final int income;
  final int bought;

  /// Qué parte de lo que entró se compró, en %.
  int? get percent => income <= 0 ? null : (bought * 100 / income).round();

  static PurchaseTurn? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final month = _month(raw['month']);
    if (month == null) return null;
    return PurchaseTurn(
      month: month,
      income: _integer(raw['income']) ?? 0,
      bought: _integer(raw['bought']) ?? 0,
    );
  }
}

/// El mes que corre: cuánto se puede comprar y de dónde sale.
@immutable
class PurchaseMonth {
  const PurchaseMonth({
    required this.month,
    required this.left,
    required this.bought,
    required this.ordered,
    this.share,
    this.income = 0,
    this.expected = 0,
    this.budget,
    this.nextBudget,
    this.turns = const [],
  });

  /// Su primer día.
  final DateTime month;

  /// Lo que queda para comprar. Bajo cero, lo que ya se pasó.
  final int left;
  final int bought;

  /// Lo pedido que todavía no tiene su factura.
  final int ordered;

  /// Qué parte de lo que entra se compra, en %. Nula para quien compra sin llevar
  /// la contabilidad: con ella se saca cuánto entra.
  final double? share;

  /// Lo que entró hasta hoy, y con lo que falta del mes.
  final int income;
  final int expected;
  final int? budget;

  /// Con cuánto parte el mes que viene.
  final int? nextBudget;

  /// Los meses cerrados y el que corre, del más viejo al más nuevo.
  final List<PurchaseTurn> turns;

  /// Si se ve de dónde sale.
  bool get isOpen => budget != null && share != null && turns.isNotEmpty;

  bool fits(int amount) => amount <= left;

  /// El presupuesto de un mes: su parte de lo que entró. El que corre cuenta
  /// también lo que falta por entrar.
  int budgetOf(PurchaseTurn turn) => turn.month == month
      ? budget ?? 0
      : ((share ?? 0) * turn.income / 100).round();

  /// Lo comprado y, en el mes que corre, lo que ya está pedido.
  int spentIn(PurchaseTurn turn) =>
      turn.bought + (turn.month == month ? ordered : 0);

  static PurchaseMonth? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final month = _month(raw['month']);
    final left = _integer(raw['left']);
    if (month == null || left == null) return null;
    final next = raw['next'];
    return PurchaseMonth(
      month: month,
      left: left,
      bought: _integer(raw['bought']) ?? 0,
      ordered: _integer(raw['ordered']) ?? 0,
      share: raw['share'] is num ? (raw['share'] as num).toDouble() : null,
      income: _integer(raw['income']) ?? 0,
      expected: _integer(raw['expected']) ?? 0,
      budget: _integer(raw['budget']),
      nextBudget: next is Map ? _integer(next['budget']) : null,
      turns: [
        if (raw['history'] case final List<Object?> history)
          for (final entry in history)
            if (PurchaseTurn.fromMap(entry) case final PurchaseTurn turn) turn,
      ],
    );
  }
}

int? _integer(Object? value) =>
    value is num ? value.round() : num.tryParse('${value ?? ''}')?.round();

/// El primer día de un mes, a medianoche UTC.
DateTime? _month(Object? value) {
  final day = DateTime.tryParse('${value ?? ''}');
  return day == null ? null : DateTime.utc(day.year, day.month);
}
