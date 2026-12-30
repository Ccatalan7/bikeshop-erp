import 'package:flutter/foundation.dart';

import 'cash_ahead.dart' show BillSource;

// Lo que ayuda a decidir un pago y su fila no dice (`bill_sheet_v1`,
// 20261231126000): de dónde sale el IVA, cuánto fue la última vez y el efectivo
// que está por depositar.

/// De dónde sale el IVA de un mes.
@immutable
class VatParts {
  const VatParts({
    required this.sales,
    required this.purchases,
    this.carried = 0,
  });

  /// El de lo que se vendió y el de lo que se compró.
  final int sales;
  final int purchases;

  /// Lo que sobró a favor el mes anterior.
  final int carried;

  static VatParts? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final sales = _integer(raw['sales']);
    final purchases = _integer(raw['purchases']);
    if (sales == null || purchases == null) return null;
    return VatParts(
      sales: sales,
      purchases: purchases,
      carried: _integer(raw['carried']) ?? 0,
    );
  }
}

/// La última vez que se pagó lo mismo.
@immutable
class BillLastPaid {
  const BillLastPaid({required this.amount, required this.on, this.source});

  final int amount;
  final DateTime on;
  final BillSource? source;

  static BillLastPaid? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final amount = _integer(raw['amount']);
    final on = DateTime.tryParse('${raw['on']}');
    if (amount == null || on == null) return null;
    return BillLastPaid(
      amount: amount,
      on: DateTime.utc(on.year, on.month, on.day),
      source: BillSource.values
          .where((source) => source.code == raw['source'])
          .firstOrNull,
    );
  }
}

@immutable
class BillSheet {
  const BillSheet({this.vat, this.last, this.outside = 0});

  /// Nulo si no es el IVA.
  final VatParts? vat;
  final BillLastPaid? last;

  /// El efectivo que salió de la caja para el banco y la cartola no muestra.
  final int outside;

  static BillSheet fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    return BillSheet(
      vat: VatParts.fromMap(map['vat']),
      last: BillLastPaid.fromMap(map['last']),
      outside: _integer(map['outside']) ?? 0,
    );
  }
}

int? _integer(Object? value) =>
    value is num ? value.round() : num.tryParse('${value ?? ''}')?.round();
