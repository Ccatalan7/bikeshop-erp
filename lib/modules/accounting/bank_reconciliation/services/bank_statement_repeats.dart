import '../models/bank_reconciliation_models.dart';
import 'bank_counterparty_identity.dart';

/// One movement as one statement of the account prints it.
class BankStatementPrint {
  const BankStatementPrint({
    required this.statement,
    required this.mailed,
    required this.bookingDate,
    required this.direction,
    required this.amountClp,
    required this.balanceClp,
    required this.words,
    this.onlyRecorded = false,
  });

  BankStatementPrint.of(
    BankStatementMovement movement, {
    required this.statement,
    required this.mailed,
  })  : bookingDate = movement.bookingDate,
        direction = movement.direction,
        amountClp = movement.amountClp,
        balanceClp = movement.balanceClp,
        words = movement.description,
        onlyRecorded = false;

  BankStatementPrint.settled(BankReconciledRow row)
      : statement = row.fileSha256,
        mailed = row.mailed,
        bookingDate = row.bookingDate,
        direction = row.direction,
        amountClp = row.amountClp,
        balanceClp = row.balanceClp,
        words = row.description ?? '',
        onlyRecorded = row.settledElsewhere;

  final String statement;
  final bool mailed;
  final BankCivilDate? bookingDate;
  final BankMovementDirection direction;
  final int? amountClp;
  final int? balanceClp;
  final String words;

  /// It was itself noted as settled by another statement: it names the same
  /// movement, but it does not count as one more.
  final bool onlyRecorded;

  bool _couldBe(BankStatementPrint other) =>
      statement != other.statement &&
      bookingDate != null &&
      amountClp != null &&
      bookingDate == other.bookingDate &&
      direction == other.direction &&
      amountClp == other.amountClp;
}

/// Which movements of a statement another one already prints.
///
/// A statement prints a movement once, with the balance it left. When two
/// agree on the day, the sign, the amount and that balance, it is the same
/// movement. The file downloaded from the bank and the one it mails put the
/// movements of a day in a different order, and then the balance beside the
/// same movement differs: what does not change is how many there are of each
/// amount that day, and whose they are (2026-12-17: five of the six
/// movements of 16 and 17 September were offered again).
///
/// The statements the bank mails are consecutive pages. Two of them never
/// repeat a movement, only a page sent twice does, balance included.
class BankStatementRepeats {
  const BankStatementRepeats._();

  /// The index in [earlier] of the movement each one of [here] repeats.
  static Map<int, int> pair({
    required List<BankStatementPrint> here,
    required List<BankStatementPrint> earlier,
  }) {
    final result = <int, int>{};
    final taken = <int>{};
    void exact({required bool onlyRecorded}) {
      for (var i = 0; i < here.length; i++) {
        if (result.containsKey(i) || here[i].balanceClp == null) continue;
        for (var j = 0; j < earlier.length; j++) {
          if (taken.contains(j) ||
              earlier[j].onlyRecorded != onlyRecorded ||
              earlier[j].balanceClp != here[i].balanceClp ||
              !here[i]._couldBe(earlier[j])) {
            continue;
          }
          result[i] = j;
          taken.add(j);
          break;
        }
      }
    }

    // The statement that settled it before one that only noted it.
    exact(onlyRecorded: false);
    exact(onlyRecorded: true);

    final pairs = <(int, int, int)>[
      for (var i = 0; i < here.length; i++)
        if (!result.containsKey(i))
          for (var j = 0; j < earlier.length; j++)
            if (!taken.contains(j) &&
                !earlier[j].onlyRecorded &&
                !(here[i].mailed && earlier[j].mailed) &&
                here[i]._couldBe(earlier[j]))
              (_likeness(here[i].words, earlier[j].words), i, j),
    ]..sort((left, right) {
        final byName = right.$1.compareTo(left.$1);
        if (byName != 0) return byName;
        final byRow = left.$2.compareTo(right.$2);
        return byRow != 0 ? byRow : left.$3.compareTo(right.$3);
      });
    for (final (_, i, j) in pairs) {
      if (result.containsKey(i) || taken.contains(j)) continue;
      result[i] = j;
      taken.add(j);
    }
    return result;
  }

  static int _likeness(String one, String other) =>
      switch (BankCounterpartyIdentity.compare(one, <String>[other]).strength) {
        BankIdentityStrength.strong => 4,
        BankIdentityStrength.medium => 3,
        BankIdentityStrength.weak => 2,
        BankIdentityStrength.unknown => 1,
        BankIdentityStrength.conflict => 0,
      };
}

/// Where the account stood before and after the movements of a statement.
class BankStatementEnds {
  const BankStatementEnds({required this.openingClp, required this.closingClp});

  final int openingClp;
  final int closingClp;

  /// Read from the balances the bank printed. The downloaded file lists the
  /// newest movement first and the mailed one the oldest, so the order is
  /// the one in which each balance follows from the one before. Null when a
  /// balance or an amount is missing, or no order explains them.
  static BankStatementEnds? of(List<BankStatementMovement> movements) {
    if (movements.isEmpty) return null;
    final rows = [...movements]..sort((a, b) => a.ordinal.compareTo(b.ordinal));
    return _read(rows) ?? _read(rows.reversed.toList(growable: false));
  }

  static BankStatementEnds? _read(List<BankStatementMovement> rows) {
    int? opening;
    int? at;
    for (final row in rows) {
      final amount = row.amountClp;
      final balance = row.balanceClp;
      if (amount == null || balance == null) return null;
      final signed = switch (row.direction) {
        BankMovementDirection.credit => amount,
        BankMovementDirection.debit => -amount,
        BankMovementDirection.unknown => null,
      };
      if (signed == null) return null;
      if (at != null && at + signed != balance) return null;
      opening ??= balance - signed;
      at = balance;
    }
    return BankStatementEnds(openingClp: opening!, closingClp: at!);
  }
}

/// Two statements in a row that do not meet: the balance one ends with is
/// not the one the next starts from, so there are movements nobody read.
class BankStatementGap {
  const BankStatementGap({
    required this.after,
    required this.before,
    required this.closingClp,
    required this.openingClp,
  });

  final BankCivilDate after;
  final BankCivilDate before;
  final int closingClp;
  final int openingClp;

  /// The gaps of [statements], each with its movements in any order.
  static List<BankStatementGap> between(
    Iterable<List<BankStatementMovement>> statements,
  ) {
    final read = <(BankCivilDate, BankCivilDate, BankStatementEnds?)>[];
    for (final movements in statements) {
      final days = movements
          .map((movement) => movement.bookingDate)
          .whereType<BankCivilDate>()
          .toList(growable: false)
        ..sort();
      if (days.isEmpty) continue;
      read.add((days.first, days.last, BankStatementEnds.of(movements)));
    }
    read.sort((a, b) {
      final byFirst = a.$1.compareTo(b.$1);
      return byFirst != 0 ? byFirst : a.$2.compareTo(b.$2);
    });
    final gaps = <BankStatementGap>[];
    (BankCivilDate, BankCivilDate, BankStatementEnds?)? latest;
    for (final next in read) {
      final previous = latest;
      if (previous == null || next.$2.compareTo(previous.$2) >= 0) {
        latest = next;
      }
      // Statements that share a day overlap: the repeats rule reads them.
      if (previous == null || next.$1.compareTo(previous.$2) <= 0) continue;
      final closing = previous.$3?.closingClp;
      final opening = next.$3?.openingClp;
      if (closing == null || opening == null || closing == opening) continue;
      gaps.add(BankStatementGap(
        after: previous.$2,
        before: next.$1,
        closingClp: closing,
        openingClp: opening,
      ));
    }
    return gaps;
  }
}
