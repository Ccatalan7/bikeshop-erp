import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_keys.dart';

void main() {
  test('the first key is the one Banco de Chile names: the last four digits',
      () {
    expect(bankStatementKeysFor('76.123.456-K').first, '3456');
    expect(bankStatementKeysFor('76123456-K').first, '3456');
  });

  test('the check digit is never taken for part of the number', () {
    expect(
      bankStatementKeysFor('76.123.456-7'),
      ['3456', '7612', '76123456', '761234567', '76123456-7'],
    );
  });

  test('without a RUT there is nothing to try', () {
    expect(bankStatementKeysFor(null), isEmpty);
    expect(bankStatementKeysFor('  '), isEmpty);
    expect(bankStatementKeysFor('12-3'), isEmpty);
  });
}
