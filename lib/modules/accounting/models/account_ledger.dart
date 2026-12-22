/// El mayor de una cuenta, como lo contesta `account_ledger_v1`: una página de
/// movimientos con los totales de todo el período. Los totales vienen de la
/// base; sumar las filas cargadas daba un saldo falso en toda cuenta con más
/// de una página.
class AccountLedger {
  const AccountLedger({
    this.total = 0,
    this.debit = 0,
    this.credit = 0,
    this.balance = 0,
    this.rows = const [],
  });

  factory AccountLedger.fromJson(Map<String, dynamic> json) => AccountLedger(
        total: (json['total'] as num).toInt(),
        debit: (json['debit'] as num).toDouble(),
        credit: (json['credit'] as num).toDouble(),
        balance: (json['balance'] as num).toDouble(),
        rows: [
          for (final row in json['rows'] as List)
            AccountLedgerRow.fromJson(Map<String, dynamic>.from(row as Map)),
        ],
      );

  /// Movimientos del período, estén o no cargados.
  final int total;
  final double debit;
  final double credit;

  /// Saldo de la cuenta al último día pedido, con el signo del balance.
  final double balance;
  final List<AccountLedgerRow> rows;

  bool get hasMore => rows.length < total;

  /// Agrega la página siguiente. Los totales son los de la última lectura.
  AccountLedger followedBy(AccountLedger next) {
    final known = {for (final row in rows) row.id};
    return AccountLedger(
      total: next.total,
      debit: next.debit,
      credit: next.credit,
      balance: next.balance,
      rows: [...rows, ...next.rows.where((row) => !known.contains(row.id))],
    );
  }
}

class AccountLedgerRow {
  const AccountLedgerRow({
    required this.id,
    required this.entryNumber,
    required this.date,
    required this.description,
    required this.debit,
    required this.credit,
  });

  factory AccountLedgerRow.fromJson(Map<String, dynamic> json) =>
      AccountLedgerRow(
        id: json['id'] as String,
        entryNumber: json['entry_number'] as String? ?? '',
        date: DateTime.parse(json['entry_date'] as String),
        description: json['description'] as String? ?? '',
        debit: (json['debit'] as num).toDouble(),
        credit: (json['credit'] as num).toDouble(),
      );

  final String id;
  final String entryNumber;
  final DateTime date;
  final String description;
  final double debit;
  final double credit;
}
