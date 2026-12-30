import 'package:flutter/foundation.dart';

import '../bank_reconciliation/services/bank_review_client.dart'
    show bankDisplayTitle;

/// El movimiento del banco que pagó un gasto (`expense_bank_v1`).
///
/// El monto, el medio y la fecha del gasto son los del movimiento: no se
/// corrigen. Eliminar uno que [isBorn] lo anula y su movimiento vuelve como
/// pregunta; si no, el movimiento sólo se suelta.
@immutable
class ExpenseBankRow {
  const ExpenseBankRow({
    required this.id,
    this.text,
    this.isBorn = true,
    this.others = const [],
    this.canCorrect = false,
    this.canRemove = false,
  });

  factory ExpenseBankRow.fromJson(Map<String, dynamic> json) => ExpenseBankRow(
        id: json['row_id'] as String,
        text: json['text'] as String?,
        isBorn: json['origin'] != 'linked',
        others: [
          for (final other in json['others'] as List? ?? const [])
            (
              what: (other as Map)['what'] as String,
              amount: (other['amount'] as num).toDouble(),
            ),
        ],
        canCorrect: json['can_correct'] == true,
        canRemove: json['can_remove'] == true,
      );

  final String id;

  /// Como lo imprimió la cartola.
  final String? text;

  /// Lo creó la conciliación; si no, alguien lo anotó y la cartola lo calzó.
  final bool isBorn;

  /// Qué más pagó ese movimiento.
  final List<({String what, double amount})> others;
  final bool canCorrect;
  final bool canRemove;

  String get name => switch (text?.trim() ?? '') {
        '' => 'Movimiento',
        final said => bankDisplayTitle(said),
      };
}
