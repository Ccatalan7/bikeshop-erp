import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/hr/models/payroll_statement_reconciliation.dart';
import 'package:vinabike_erp/modules/hr/services/payroll_bank_statement_parser.dart';

/// The drawing of the statement the bank mails, with invented movements: the
/// columns, the «0» where a day is not closed and the stray letter far to the
/// right are the real ones.
String _page({
  required String from,
  required String to,
  required List<String> rows,
}) =>
    [
      _at({0: 'Estado', 20: 'de', 30: 'Cuenta'}),
      _at({12: 'EMPRESA', 28: 'EJEMPLO', 44: 'SpA'}),
      _at({218: 'N°   DE     CUENTA', 250: ': XXXXXXXX4321'}),
      _at({
        12: 'TELEFONO',
        152: 'DESDE',
        180: ':',
        184: from,
        210: 'HASTA',
        242: ':',
        246: to,
      }),
      _at({
        14: 'FECHA',
        45: 'DETALLE',
        64: 'DE',
        70: 'TRANSACCION',
        119: 'SUCURSAL',
        152: 'N°',
        158: 'DOCTO',
        176: 'MONTO',
        192: 'CARGOS',
        213: 'MONTO',
        228: 'DEPOSITOS',
        265: 'SALDO',
      }),
      _at({13: 'DIA/MES', 222: 'O', 226: 'ABONOS'}),
      ...rows,
      _at({43: 'RETENCION', 67: 'A', 71: '1', 74: 'DIA'}),
      _at({105: '0', 202: '0', 270: '999.999'}),
    ].join('\n');

String _movement(
  String day,
  Map<int, String> words, {
  String branch = 'INTERNET',
  String? charge,
  String? deposit,
  String balance = '0',
}) =>
    _at({
      15: day,
      ...words,
      114: branch,
      if (charge != null) 206 - charge.length: charge,
      if (deposit != null) 246 - deposit.length: deposit,
      288 - balance.length: balance,
      900: 'D',
    });

String _total(String day, String which, String balance) =>
    _at({15: day, 32: 'SALDO', 44: which, 288 - balance.length: balance});

String _at(Map<int, String> words) {
  final line = StringBuffer();
  for (final at in words.keys.toList()..sort()) {
    line.write(' ' * (at - line.length));
    line.write(words[at]);
  }
  return line.toString();
}

void main() {
  const parser = PayrollBankStatementParser();

  test('a period in which nothing moved is read, not unreadable', () {
    final still = parser.parsePages([
      _page(from: '30/12/2026', to: '31/12/2026', rows: [
        _total('30/12', 'INICIAL', '640.000'),
        _total('31/12', 'FINAL', '640.000'),
      ]),
    ], statementYear: 2026);
    expect(still.rows, isEmpty);
    expect(still.hasNoMovements, isTrue);

    // The balance changed and no movement says why: that is a bad reading.
    final lost = parser.parsePages([
      _page(from: '30/12/2026', to: '31/12/2026', rows: [
        _total('30/12', 'INICIAL', '640.000'),
        _total('31/12', 'FINAL', '610.000'),
      ]),
    ], statementYear: 2026);
    expect(lost.rows, isEmpty);
    expect(lost.hasNoMovements, isFalse);
    expect(
      parser.parsePages(['una hoja cualquiera'],
          statementYear: 2026).hasNoMovements,
      isFalse,
    );
  });

  test('reads charges and deposits, and works out every balance', () {
    final result = parser.parsePages([
      _page(from: '15/09/2026', to: '16/09/2026', rows: [
        _total('15/09', 'INICIAL', '500.000'),
        _movement('16/09', {31: 'APP-TRASPASO', 58: 'A:Ana', 66: 'Ejemplo'},
            charge: '120.000'),
        _movement('16/09', {31: 'COMISION', 49: 'COMPRAS', 67: 'EN'},
            branch: 'CENTRAL', charge: '459'),
        _movement('16/09', {31: 'PAGO:Abonos', 54: 'debito', 67: 'y'},
            branch: 'CENTRAL', deposit: '1.030.000', balance: '1.409.541'),
        _total('16/09', 'FINAL', '1.409.541'),
      ]),
    ], statementYear: 2026);

    expect(result.warnings, isEmpty);
    expect(result.openingBalanceClp, 500000);
    expect(result.closingBalanceClp, 1409541);
    expect(
      result.rows.map((row) => (
            row.bookingDate,
            row.description,
            row.debitAmountClp,
            row.creditAmountClp,
            row.balanceAmountClp,
          )),
      [
        (
          const PayrollCivilDate(2026, 9, 16),
          'APP-TRASPASO A:Ana Ejemplo',
          120000,
          null,
          380000,
        ),
        (
          const PayrollCivilDate(2026, 9, 16),
          'COMISION COMPRAS EN',
          459,
          null,
          379541,
        ),
        (
          const PayrollCivilDate(2026, 9, 16),
          'PAGO:Abonos debito y',
          null,
          1030000,
          1409541,
        ),
      ],
    );
    expect(result.rows.first.beneficiaryObserved, 'Ana Ejemplo');
    expect(
      result.rows.first.direction,
      PayrollStatementMovementDirection.outgoing,
    );
  });

  test('a statement that crosses the year dates each movement in its own', () {
    final result = parser.parsePages([
      _page(from: '29/12/2026', to: '05/01/2027', rows: [
        _total('28/12', 'INICIAL', '10.000'),
        _movement('30/12', {31: 'TRASPASO', 50: 'DE:PERSONA'},
            deposit: '5.000', balance: '15.000'),
        _movement('04/01', {31: 'TRASPASO', 50: 'DE:PERSONA'},
            deposit: '5.000', balance: '20.000'),
        _total('05/01', 'FINAL', '20.000'),
      ]),
    ], statementYear: 2027);

    expect(result.rows.map((row) => row.bookingDate), [
      const PayrollCivilDate(2026, 12, 30),
      const PayrollCivilDate(2027, 1, 4),
    ]);
  });

  test('a movement that was not read shows in the balance', () {
    final result = parser.parsePages([
      _page(from: '01/10/2026', to: '02/10/2026', rows: [
        _total('30/09', 'INICIAL', '100.000'),
        _movement('01/10', {31: 'TRASPASO', 50: 'DE:PERSONA'},
            deposit: '20.000', balance: '150.000'),
        _total('02/10', 'FINAL', '150.000'),
      ]),
    ], statementYear: 2026);

    expect(result.warnings.map((warning) => warning.code), [
      'balance_mismatch',
    ]);
    expect(result.warnings.single.message, contains('no calza'));
  });

  test('several pages are one statement', () {
    final result = parser.parsePages([
      _page(from: '01/10/2026', to: '03/10/2026', rows: [
        _total('30/09', 'INICIAL', '100.000'),
        _movement('01/10', {31: 'TRASPASO', 50: 'DE:PERSONA'},
            deposit: '20.000', balance: '120.000'),
      ]),
      _page(from: '01/10/2026', to: '03/10/2026', rows: [
        _movement('02/10', {31: 'PAGO:TIENDA'},
            charge: '999', balance: '119.001'),
        _total('03/10', 'FINAL', '119.001'),
      ]),
    ], statementYear: 2026);

    expect(result.warnings, isEmpty);
    expect(result.rows, hasLength(2));
    expect(result.rows.last.balanceAmountClp, 119001);
    expect(result.rows.last.evidence.startPageNumber, 2);
    expect(result.closingBalanceClp, 119001);
  });
}
