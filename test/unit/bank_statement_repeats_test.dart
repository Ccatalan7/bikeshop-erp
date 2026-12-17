import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_repeats.dart';

void main() {
  const day = BankCivilDate(2026, 3, 16);

  BankStatementPrint print(
    String statement,
    String words,
    int amount, {
    int? balance,
    bool mailed = false,
    bool credit = false,
    bool onlyRecorded = false,
    BankCivilDate on = day,
  }) =>
      BankStatementPrint(
        statement: statement,
        mailed: mailed,
        bookingDate: on,
        direction:
            credit ? BankMovementDirection.credit : BankMovementDirection.debit,
        amountClp: amount,
        balanceClp: balance,
        words: words,
        onlyRecorded: onlyRecorded,
      );

  group('a movement two statements print', () {
    test('is the same with its balance in another order', () {
      // The file from the site lists the fee last; the mailed one, third.
      final earlier = <BankStatementPrint>[
        print('web', 'App-traspaso A: Ofelia Trincado Internet', 73000,
            balance: 827000),
        print('web', 'App-traspaso A: Arriendos Del Sur Internet', 500000,
            balance: 327000),
      ];
      final here = <BankStatementPrint>[
        print('mail', 'APP-TRASPASO A:Arriendos Del Sur', 500000,
            balance: 400000, mailed: true),
        print('mail', 'APP-TRASPASO A:Ofelia Trincado', 73000,
            balance: 327000, mailed: true),
        print('mail', 'APP-TRASPASO A:Otra Persona', 9000,
            balance: 318000, mailed: true),
      ];
      expect(BankStatementRepeats.pair(here: here, earlier: earlier),
          <int, int>{0: 1, 1: 0});
    });

    test('counts once for each one the other statement has', () {
      // The file was downloaded before the second transfer arrived.
      final earlier = <BankStatementPrint>[
        print('web', 'Traspaso De: Trincado Ofelia Internet', 4000,
            credit: true),
      ];
      final here = <BankStatementPrint>[
        print('mail', 'TRASPASO DE:LLANQUILEF RIOS OTILIO', 4000,
            credit: true, mailed: true),
        print('mail', 'TRASPASO DE:TRINCADO OFELIA', 4000,
            credit: true, mailed: true),
      ];
      expect(BankStatementRepeats.pair(here: here, earlier: earlier),
          <int, int>{1: 0});
    });

    test('is not another with the opposite sign, amount, day or statement', () {
      final here = <BankStatementPrint>[
        print('mail', 'Ofelia Trincado', 4000, mailed: true),
      ];
      for (final other in <BankStatementPrint>[
        print('web', 'Ofelia Trincado', 4000, credit: true),
        print('web', 'Ofelia Trincado', 4001),
        print('web', 'Ofelia Trincado', 4000,
            on: const BankCivilDate(2026, 3, 17)),
        print('mail', 'Ofelia Trincado', 4000, mailed: true),
      ]) {
        expect(
            BankStatementRepeats.pair(here: here, earlier: [other]), isEmpty);
      }
    });

    test('two mailed pages never share one unless the balance agrees', () {
      final page = print('page-1', 'Ofelia Trincado', 4000,
          balance: 90000, mailed: true, credit: true);
      expect(
        BankStatementRepeats.pair(
          here: [
            print('page-2', 'Ofelia Trincado', 4000,
                balance: 94000, mailed: true, credit: true),
          ],
          earlier: [page],
        ),
        isEmpty,
      );
      expect(
        BankStatementRepeats.pair(
          here: [
            print('page-1-again', 'Ofelia Trincado', 4000,
                balance: 90000, mailed: true, credit: true),
          ],
          earlier: [page],
        ),
        <int, int>{0: 0},
      );
    });

    test('one that only noted it does not count as one more', () {
      final earlier = <BankStatementPrint>[
        print('web', 'Ofelia Trincado', 4000, balance: 100, onlyRecorded: true),
        print('older', 'Ofelia Trincado', 4000, balance: 100),
      ];
      final here = <BankStatementPrint>[
        print('mail', 'Ofelia Trincado', 4000, balance: 50, mailed: true),
        print('mail', 'Ofelia Trincado', 4000, balance: 46, mailed: true),
      ];
      expect(BankStatementRepeats.pair(here: here, earlier: earlier),
          <int, int>{0: 1});
    });
  });

  BankStatementMovement movement(
    int ordinal,
    int amount,
    int balance, {
    bool credit = false,
    BankCivilDate on = day,
  }) =>
      BankStatementMovement(
        sourceRowId: 'row-$ordinal',
        ordinal: ordinal,
        bookingDate: on,
        description: 'Movimiento $ordinal',
        normalizedDescription: 'movimiento $ordinal',
        direction:
            credit ? BankMovementDirection.credit : BankMovementDirection.debit,
        amountClp: amount,
        balanceClp: balance,
        sourcePage: 1,
        sourceLineStart: ordinal,
        sourceLineEnd: ordinal,
      );

  group('where the account stood', () {
    test('reads oldest first and newest first', () {
      final oldest = <BankStatementMovement>[
        movement(1, 10000, 90000),
        movement(2, 5000, 95000, credit: true),
        movement(3, 1000, 94000),
      ];
      final newest = <BankStatementMovement>[
        movement(1, 1000, 94000),
        movement(2, 5000, 95000, credit: true),
        movement(3, 10000, 90000),
      ];
      for (final rows in [oldest, newest]) {
        final ends = BankStatementEnds.of(rows)!;
        expect((ends.openingClp, ends.closingClp), (100000, 94000));
      }
    });

    test('says nothing when the balances do not follow', () {
      expect(
        BankStatementEnds.of([
          movement(1, 10000, 90000),
          movement(2, 5000, 70000),
          movement(3, 1000, 94000),
        ]),
        isNull,
      );
      expect(BankStatementEnds.of(const []), isNull);
    });
  });

  test('a missing statement shows between the two that do not meet', () {
    const april = BankCivilDate(2026, 4, 2);
    final march = <BankStatementMovement>[movement(1, 10000, 90000)];
    final meets = <BankStatementMovement>[
      movement(1, 5000, 85000, on: april),
    ];
    final skips = <BankStatementMovement>[
      movement(1, 5000, 60000, on: april),
    ];
    expect(BankStatementGap.between([meets, march]), isEmpty);
    final gap = BankStatementGap.between([skips, march]).single;
    expect((gap.after, gap.before), (day, april));
    expect((gap.closingClp, gap.openingClp), (90000, 65000));
    // One inside another is an overlap, not a gap.
    expect(
      BankStatementGap.between([
        [...march, movement(2, 40000, 50000, on: april)],
        [movement(1, 7000, 11000)],
      ]),
      isEmpty,
    );
  });
}
