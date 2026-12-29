/// Lo que se ha escrito de un gasto, para preguntar por él.
typedef ExpenseEntry = ({
  String text,
  String? supplierId,
  String supplierName,
  double total,
  DateTime day,
  String document,
});

/// Lo que un gasto dice por sí solo mientras se anota
/// (`expense_entry_check_v1`).
class ExpenseEntryCheck {
  const ExpenseEntryCheck({this.accountId, this.noted});

  factory ExpenseEntryCheck.fromJson(Map<String, dynamic> json) =>
      ExpenseEntryCheck(
        accountId: json['account_id'] as String?,
        noted: switch (json['noted']) {
          final Map<dynamic, dynamic> noted =>
            NotedExpense.fromJson(Map<String, dynamic>.from(noted)),
          _ => null,
        },
      );

  static const nothing = ExpenseEntryCheck();

  /// La cuenta que le toca: nombra un repuesto, o se le compró a un taller al
  /// que ya se le compran repuestos.
  final String? accountId;

  /// El mismo gasto, ya anotado.
  final NotedExpense? noted;
}

class NotedExpense {
  const NotedExpense({
    required this.id,
    required this.number,
    required this.total,
    required this.day,
    this.supplier,
    this.text,
    this.opens = true,
  });

  factory NotedExpense.fromJson(Map<String, dynamic> json) => NotedExpense(
        id: json['id'] as String,
        number: json['number'] as String,
        total: (json['total'] as num).toInt(),
        day: DateTime.parse(json['issued_on'] as String),
        supplier: json['supplier'] as String?,
        text: json['text'] as String?,
        opens: json['opens'] as bool? ?? true,
      );

  final String id;
  final String number;
  final int total;
  final DateTime day;
  final String? supplier;
  final String? text;

  /// Si quien pregunta puede abrirlo: lo anotó otra persona y quien compra sin
  /// llevar la contabilidad ve sólo los suyos.
  final bool opens;
}
