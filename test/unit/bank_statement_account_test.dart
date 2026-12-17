import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_account.dart';

/// The header of the statement the bank mails: a document number of its own,
/// the account hidden except for its ending.
String _mailed(String document, String ending) => '''
                                        Estado   de   Cuenta
            $document                                          CUENTA   VISTA
   EMPRESA   EJEMPLO   SpA
                                        N°   DE     CUENTA       : XXXXXXXX$ending
   EJECUTIVO     DE     CUENTA          :  Ejecutivo   Comercial
   01/11        SALDO       INICIAL                                    100.000
''';

void main() {
  test('the document number is never taken for the account', () {
    final october = BankStatementAccount.read(
      _mailed('11112222333344445555', '4321'),
    );
    final november = BankStatementAccount.read(
      _mailed('99998888777766665555', '4321'),
    );
    expect(october.fingerprint, isNull);
    expect(october.ending, '4321');
    expect(BankStatementAccount.differ([october, november]), isFalse);
  });

  test('a mailed statement and a downloaded one are the same account', () {
    final downloaded = BankStatementAccount.read(
      'Cartola\nCuenta N° 00-111-22244-321 Moneda Pesos',
    );
    expect(downloaded.fingerprint, hasLength(64));
    expect(downloaded.ending, '4321');
    expect(
      BankStatementAccount.differ([
        downloaded,
        BankStatementAccount.read(_mailed('11112222333344445555', '4321')),
      ]),
      isFalse,
    );
  });

  test('another ending is another account', () {
    expect(
      BankStatementAccount.differ([
        BankStatementAccount.read(_mailed('11112222333344445555', '4321')),
        BankStatementAccount.read(_mailed('11112222333344445555', '9876')),
      ]),
      isTrue,
    );
  });

  test('a statement that does not say stops nothing', () {
    const silent = BankStatementAccount();
    expect(BankStatementAccount.read('01/11 SALDO INICIAL').ending, isNull);
    expect(
      BankStatementAccount.differ([
        silent,
        const BankStatementAccount(ending: '4321'),
      ]),
      isFalse,
    );
  });
}
