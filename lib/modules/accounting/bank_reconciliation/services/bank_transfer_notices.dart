import '../models/bank_reconciliation_models.dart';
import 'bank_business_calendar.dart';
import 'bank_counterparty_identity.dart';

/// Which bank notices can be of each sale paid by transfer, and which
/// movements they rule out.
///
/// The statement prints who paid and on which day. A sale has the customer,
/// who is not always the payer, and the day somebody wrote the payment down,
/// which can be two weeks later. The mail of the payer's bank comes within
/// minutes with both things the statement will print. So a sale with its
/// notice is not of a movement with only the same amount.
///
/// Measured over the 114 transfers noted from July to December 2026: of 32
/// already in the statement and written down within two hours of a notice for
/// their amount, 31 were that notice, and in 12 of them the payer was not the
/// customer. The other one is why the closest notice proves nothing by
/// itself: that customer had paid the same amount two weeks earlier, and both
/// payments were written down together.
///
/// When a person confirmed the notice from the phone, they said of which sale
/// it is. That is not guessed again: hours may have passed, and the payer may
/// be somebody else.
abstract final class BankTransferNotices {
  /// How late a payment is written down after a notice in the customer's
  /// name.
  static const _late = Duration(days: 45);

  static const _early = Duration(days: 1);

  /// In somebody else's name, only what was written down with it: right
  /// after, or minutes before when the customer shows the transfer at the
  /// counter and the mail follows.
  static const _after = Duration(hours: 2);
  static const _before = Duration(minutes: 15);

  /// A transfer around 14:00 falls on either side of the bank's cut.
  static const _bankDaysApart = 1;

  static const _calendar = BankBusinessCalendar();

  /// [candidates], each with every notice that can be its own when at least
  /// one can be of no other sale. A notice whose movement is in [settled]
  /// already has its owner.
  static List<BankReconciliationCandidate> tie(
    List<BankReconciliationCandidate> candidates, {
    required List<BankTransferNotice> notices,
    required List<BankReconciledRow> settled,
  }) {
    if (notices.isEmpty) return candidates;
    final sales = [
      for (final candidate in candidates)
        if (candidate.targetKind == BankReconciliationTargetKind.salesPayment &&
            candidate.direction == BankMovementDirection.credit &&
            candidate.notedAt != null &&
            (candidate.paymentMethodCode?.contains('transf') ?? false))
          candidate,
    ];
    final possible = <String, List<BankTransferNotice>>{};
    final tied = <String>{};
    final open = {for (final sale in sales) sale.targetId};
    for (final notice in _unexplained(notices, settled, open)) {
      if (notice.paymentId case final payment?) {
        for (final sale in sales) {
          if (sale.targetId != payment) continue;
          tied.add(sale.identity);
          possible.putIfAbsent(sale.identity, () => []).add(notice);
        }
        // With its payment already in the statement, it is nobody else's.
        continue;
      }
      final same = [
        for (final sale in sales)
          if (sale.amountClp == notice.amountClp) sale,
      ];
      final named = [
        for (final sale in same)
          if (_waited(notice, sale, _early, _late) && _isOf(notice, sale)) sale,
      ];
      final owners = named.isNotEmpty
          ? named
          : [
              for (final sale in same)
                if (_waited(notice, sale, _before, _after)) sale,
            ];
      if (owners.length == 1) tied.add(owners.single.identity);
      for (final sale in owners) {
        possible.putIfAbsent(sale.identity, () => []).add(notice);
      }
    }
    return [
      for (final candidate in candidates)
        tied.contains(candidate.identity)
            ? candidate.withNotices(possible[candidate.identity]!)
            : candidate,
    ];
  }

  /// Whether [movement] can be what paid [operation]. Without a notice of its
  /// own, nothing here says otherwise.
  static bool allow(
    BankStatementMovement movement,
    BankReconciliationCandidate operation,
  ) {
    final day = movement.bookingDate;
    if (operation.notices.isEmpty || day == null) return true;
    if (operation.notices.any((notice) =>
        _announces(notice, day, movement.amountClp, movement.party))) {
      return true;
    }
    // Under the customer's own name it may be another transfer, one whose
    // bank mailed nothing, unless somebody said it is this one or the sale
    // was written down with a notice in that name.
    return BankCounterpartyIdentity.compare(movement.party, operation.ownNames)
            .isStrong &&
        !operation.notices.any((notice) =>
            notice.paymentId != null ||
            _waited(notice, operation, _before, _after) &&
                _isOf(notice, operation));
  }

  /// Whether [movement] is what [notice] said had come in.
  static bool announces(
    BankTransferNotice notice,
    BankStatementMovement movement,
  ) =>
      switch (movement.bookingDate) {
        final day? =>
          _announces(notice, day, movement.amountClp, movement.party),
        null => false,
      };

  static bool _waited(
    BankTransferNotice notice,
    BankReconciliationCandidate sale,
    Duration before,
    Duration after,
  ) {
    final wait = sale.notedAt!.difference(notice.receivedAt);
    return wait >= -before && wait <= after;
  }

  static bool _isOf(
    BankTransferNotice notice,
    BankReconciliationCandidate sale,
  ) =>
      BankCounterpartyIdentity.compare(notice.payer, sale.ownNames).isStrong;

  static bool _announces(
    BankTransferNotice notice,
    BankCivilDate day,
    int? amountClp,
    String party,
  ) =>
      notice.amountClp == amountClp &&
      _calendar.businessDaysBetween(notice.bankDay, day).abs() <=
          _bankDaysApart &&
      !BankCounterpartyIdentity.compare(party, [notice.payer]).isConflict;

  static List<BankTransferNotice> _unexplained(
    List<BankTransferNotice> notices,
    List<BankReconciledRow> settled,
    Set<String> open,
  ) {
    final free = [...notices];
    for (final row in settled) {
      final day = row.bookingDate;
      if (day == null ||
          row.settledElsewhere ||
          row.direction != BankMovementDirection.credit) {
        continue;
      }
      final party = row.description ?? '';
      // A confirmed one goes with its payment: first the ones already in the
      // statement, last the ones still waiting for it.
      int waits(BankTransferNotice notice) => switch (notice.paymentId) {
            null => 0,
            final payment => open.contains(payment) ? 100 : -100,
          };
      int doubt(BankTransferNotice notice) =>
          waits(notice) +
          notice.bankDay.daysUntil(day).abs() -
          10 *
              BankCounterpartyIdentity.compare(party, [notice.payer])
                  .strength
                  .index;
      final its = [
        for (final notice in free)
          if (_announces(notice, day, row.amountClp, party)) notice,
      ]..sort((a, b) => doubt(a).compareTo(doubt(b)));
      if (its.isNotEmpty) free.remove(its.first);
    }
    return free;
  }
}
