import '../models/bank_reconciliation_models.dart';
import 'bank_counterparty_identity.dart';
import 'bank_reconciliation_matcher.dart';
import 'bank_statement_repeats.dart';
import 'bank_statement_rule_text.dart';
import 'bank_transfer_notices.dart';

/// Why the ERP closes a bank movement by itself.
enum BankAutopilotClose {
  /// One registered operation, to the peso, and no other it could be.
  operation,

  /// A card deposit: the money leaves the account its sales wait in.
  cardDeposit,

  /// A rule somebody saved for lines with these words.
  rule,
}

/// Why it does not, and a person answers.
enum BankAutopilotDoubt {
  /// The reading left out or doubted something of the line.
  unreadable,

  /// Somebody already worked on it: it is theirs.
  heldByPerson,

  /// Statements around these days are missing: the movement that owns the
  /// operation may be in one nobody read.
  statementGap,

  /// Card sales of these days were booked straight to the bank: the deposit
  /// may already be in it.
  cardSaleInBank,

  /// The deposit is from before its sales waited in an account.
  cardBeforeClearing,

  /// Fewer sales wait than what was deposited.
  cardNotCovered,

  /// The rule is for this line, but it never charged anything like this.
  ruleOutOfRange,

  /// Nothing registered explains it.
  nothingRegistered,

  /// Several explanations, none decisive.
  severalPossible,

  /// Only an estimate or several operations together add up.
  estimate,

  /// The one operation that fits is for another amount.
  amountDiffers,

  /// The operation is in somebody else's name.
  otherName,

  /// The dates are apart: no name makes up for it, or the operation is
  /// registered for days after the bank's.
  farWithoutName,

  /// Two operations are the same for the bank.
  twinOperations,

  /// Two movements claim the same operation.
  twinMovements,
}

/// What was decided about one movement: either [close] or [doubt].
class BankAutopilotDecision {
  const BankAutopilotDecision._({
    required this.sourceRowId,
    this.close,
    this.doubt,
    this.proposal,
    this.accountId,
    this.rule,
    this.evidence = '',
    this.rivals = const <BankReconciliationCandidate>[],
  });

  final String sourceRowId;
  final BankAutopilotClose? close;
  final BankAutopilotDoubt? doubt;

  /// The association of [BankAutopilotClose.operation].
  final BankReconciliationProposal? proposal;

  /// The account of [BankAutopilotClose.cardDeposit].
  final String? accountId;

  /// The rule of [BankAutopilotClose.rule], or the one that fell short.
  final BankReconciliationRule? rule;

  /// With what it was closed, as the screen says it.
  final String evidence;

  /// The operations that could be it, when there is more than one.
  final List<BankReconciliationCandidate> rivals;

  bool get closes => close != null;
}

/// A day of the account card sales wait in.
class BankClearingDay {
  const BankClearingDay({
    required this.on,
    this.debitClp = 0,
    this.creditClp = 0,
  });

  final BankCivilDate on;
  final int debitClp;
  final int creditClp;
}

/// Which movements the ERP reconciles with nobody looking.
///
/// This is the only place that decides it: the server runs it when a
/// statement arrives and the screen when somebody opens one. Ranking what a
/// movement could be is [BankReconciliationMatcher]'s job; a good first place
/// there is a suggestion, not a proof. Here an operation has to be the only
/// one possible, to the peso, seen from the movement and from the operation.
///
/// Measured over every statement of a year (2026-12-20), deciding each one
/// with what was registered that day: nothing it closed was decided
/// otherwise by a person. The matcher's own selection was wrong in 48, all of
/// them card deposits given to a group of sales that added up by chance, and
/// choosing the closest of two equal operations would have been wrong one
/// time in ten. A second exam hid the right operation of each movement, as
/// when nobody has registered it yet, and none was given to another one. Run
/// both again before loosening anything here.
class BankAutopilot {
  const BankAutopilot({BankReconciliationMatcher? matcher})
      : _matcher = matcher ?? const BankReconciliationMatcher();

  final BankReconciliationMatcher _matcher;

  /// Without a name that agrees, the operation is from at most these days
  /// before the bank's date, and never from after it. With one, it is not
  /// later than these days, nor earlier when the party works here or is paid
  /// the same amount time after time: with the salary of a week still to be
  /// registered, the one of another week would take its transfer.
  static const nearDays = 3;

  /// Another operation or movement of the same amount this close could be
  /// the one.
  static const twinDays = 12;

  /// The same party is paid the same amount again within these days.
  static const samePartyTwinDays = 40;

  /// A rule speaks for what its lines usually charge. Half as much again,
  /// and at least this much more, is asked.
  static const ruleJumpClp = 3000;

  /// Decides every one of [movements]: all the open movements of the account,
  /// of whatever statement, because each can be the owner of what another
  /// one claims.
  Map<String, BankAutopilotDecision> decide({
    required List<BankStatementMovement> movements,
    required BankReconciliationContext context,
    required List<BankTerminalMatchPolicy> terminals,
    required Map<String, List<BankClearingDay>> clearing,
    Set<String> heldByPerson = const <String>{},
    List<BankStatementGap> gaps = const <BankStatementGap>[],
  }) {
    final decisions = <String, BankAutopilotDecision>{};
    void ask(
      BankStatementMovement movement,
      BankAutopilotDoubt doubt, {
      List<BankReconciliationCandidate> rivals =
          const <BankReconciliationCandidate>[],
      BankReconciliationRule? rule,
    }) {
      decisions[movement.sourceRowId] = BankAutopilotDecision._(
        sourceRowId: movement.sourceRowId,
        doubt: doubt,
        rivals: List.unmodifiable(rivals),
        rule: rule,
      );
    }

    final taken = <String, int>{};
    final rules = <String, BankReconciliationRule>{};
    final matchable = <BankStatementMovement>[];
    for (final movement in _inBankOrder(movements)) {
      if (!_isReadable(movement)) {
        ask(movement, BankAutopilotDoubt.unreadable);
        continue;
      }
      final held = heldByPerson.contains(movement.sourceRowId);
      final policies = movement.direction == BankMovementDirection.credit
          ? BankReconciliationMatcher.policiesFor(movement, terminals)
          : const <BankTerminalMatchPolicy>[];
      if (policies.isNotEmpty) {
        final decision = held
            ? null
            : _cardDeposit(
                movement, policies, terminals, context, clearing, taken);
        if (decision == null) {
          ask(movement, BankAutopilotDoubt.heldByPerson);
        } else {
          decisions[movement.sourceRowId] = decision;
        }
        continue;
      }
      final rule = BankStatementRuleText.ruleFor(movement, context.rules);
      if (rule != null) rules[movement.sourceRowId] = rule;
      // Held by a person, or with a rule of its own, it still competes for
      // the operations.
      matchable.add(movement);
    }
    if (matchable.isEmpty) return decisions;

    final match = _matcher.analyze(
      movements: matchable,
      candidates: context.candidates,
      terminalPolicies: terminals,
    );
    for (final movement in matchable) {
      final proposals = match.proposals[movement.sourceRowId] ??
          const <BankReconciliationProposal>[];
      final rule = rules[movement.sourceRowId];
      if (heldByPerson.contains(movement.sourceRowId)) {
        ask(movement, BankAutopilotDoubt.heldByPerson, rule: rule);
        continue;
      }
      final decision = _operation(
        movement,
        proposals,
        matchable: matchable,
        candidates: context.candidates,
        reconciled: context.reconciledRows,
      );
      if (decision.closes && _isNearGap(movement.bookingDate!, gaps)) {
        ask(movement, BankAutopilotDoubt.statementGap, rivals: [
          for (final allocation in decision.proposal!.allocations)
            allocation.candidate,
        ]);
        continue;
      }
      // What somebody already registered goes before the rule: the rule would
      // book the same charge a second time.
      if (decision.closes || rule == null) {
        decisions[movement.sourceRowId] = decision;
        continue;
      }
      final registered = [
        for (final candidate in context.candidates)
          if (_couldBeRegistered(movement, candidate)) candidate,
      ];
      if (registered.isNotEmpty) {
        ask(
          movement,
          registered.length > 1
              ? BankAutopilotDoubt.twinOperations
              : BankAutopilotDoubt.severalPossible,
          rivals: registered,
        );
      } else if (_isUnusualFor(rule, movement, context.decisions)) {
        ask(movement, BankAutopilotDoubt.ruleOutOfRange, rule: rule);
      } else {
        decisions[movement.sourceRowId] = BankAutopilotDecision._(
          sourceRowId: movement.sourceRowId,
          close: BankAutopilotClose.rule,
          rule: rule,
          evidence: 'Regla «${rule.pattern}»',
        );
      }
    }
    return decisions;
  }

  static bool _isReadable(BankStatementMovement movement) =>
      movement.bookingDate != null &&
      movement.amountClp != null &&
      movement.direction != BankMovementDirection.unknown &&
      movement.warningCodes.isEmpty;

  /// The oldest deposit takes first from what waits.
  static List<BankStatementMovement> _inBankOrder(
    List<BankStatementMovement> movements,
  ) =>
      [...movements]..sort((left, right) {
          final a = left.bookingDate;
          final b = right.bookingDate;
          if (a != null && b != null) {
            final byDate = a.compareTo(b);
            if (byDate != 0) return byDate;
          } else if (a != b) {
            return a == null ? 1 : -1;
          }
          final byOrdinal = left.ordinal.compareTo(right.ordinal);
          return byOrdinal != 0
              ? byOrdinal
              : left.sourceRowId.compareTo(right.sourceRowId);
        });

  // ---------------------------------------------------------------------
  // Card deposits.
  // ---------------------------------------------------------------------

  /// Which sales a deposit pays is not printed, and several groups add up to
  /// it by chance. What is known is where the money comes from: the account
  /// those sales wait in.
  BankAutopilotDecision _cardDeposit(
    BankStatementMovement movement,
    List<BankTerminalMatchPolicy> policies,
    List<BankTerminalMatchPolicy> terminals,
    BankReconciliationContext context,
    Map<String, List<BankClearingDay>> clearing,
    Map<String, int> taken,
  ) {
    BankAutopilotDecision doubt(
      BankAutopilotDoubt value, [
      List<BankReconciliationCandidate> rivals =
          const <BankReconciliationCandidate>[],
    ]) =>
        BankAutopilotDecision._(
          sourceRowId: movement.sourceRowId,
          doubt: value,
          rivals: List.unmodifiable(rivals),
        );
    final date = movement.bookingDate!;
    // Somebody may have booked this same deposit by hand.
    final registered = [
      for (final candidate in context.candidates)
        if (candidate.targetKind == BankReconciliationTargetKind.journalEntry &&
            _couldBeRegistered(movement, candidate))
          candidate,
    ];
    if (registered.isNotEmpty) {
      return doubt(BankAutopilotDoubt.severalPossible, registered);
    }
    final straightToBank = context.candidates.any((candidate) {
      if (!candidate.isAcquirerSale) return false;
      final waited = terminals.any((policy) =>
          policy.paymentMethodCode == candidate.paymentMethodCode &&
          policy.appliesOn(candidate.occurredOn));
      final days = candidate.occurredOn.daysUntil(date);
      return !waited && days >= 0 && days <= twinDays;
    });
    if (straightToBank) return doubt(BankAutopilotDoubt.cardSaleInBank);
    final accounts = <String>{
      for (final policy in policies)
        if (policy.clearedOn(date)) policy.clearingAccountId!,
    };
    if (accounts.isEmpty) return doubt(BankAutopilotDoubt.cardBeforeClearing);
    if (accounts.length > 1) return doubt(BankAutopilotDoubt.severalPossible);
    final account = accounts.single;
    var waiting = -(taken[account] ?? 0);
    for (final day in clearing[account] ?? const <BankClearingDay>[]) {
      // What left it counts whenever it did; what came in, only until then.
      waiting -= day.creditClp;
      if (day.on.compareTo(date) <= 0) waiting += day.debitClp;
    }
    if (waiting < movement.amountClp!) {
      return doubt(BankAutopilotDoubt.cardNotCovered);
    }
    taken.update(
      account,
      (value) => value + movement.amountClp!,
      ifAbsent: () => movement.amountClp!,
    );
    return BankAutopilotDecision._(
      sourceRowId: movement.sourceRowId,
      close: BankAutopilotClose.cardDeposit,
      accountId: account,
      evidence: 'Sale de Tarjetas por recibir',
    );
  }

  // ---------------------------------------------------------------------
  // Rules.
  // ---------------------------------------------------------------------

  /// An operation of the same amount, around the same days, that nothing says
  /// is somebody else's.
  static bool _couldBeRegistered(
    BankStatementMovement movement,
    BankReconciliationCandidate candidate,
  ) =>
      !_isCardSale(candidate) &&
      candidate.direction == movement.direction &&
      candidate.amountClp == movement.amountClp &&
      candidate.occurredOn.daysUntil(movement.bookingDate!).abs() <= twinDays &&
      _identity(movement, candidate) != BankIdentityStrength.conflict &&
      BankTransferNotices.allow(movement, candidate);

  /// A rule is written in words, so it would also take a charge a hundred
  /// times larger from the same merchant.
  static bool _isUnusualFor(
    BankReconciliationRule rule,
    BankStatementMovement movement,
    List<BankPriorDecision> decisions,
  ) {
    var largest = 0;
    for (final decision in decisions) {
      final amount = decision.amountClp;
      if (amount == null ||
          amount <= largest ||
          decision.direction != rule.direction ||
          decision.accountId != rule.accountId ||
          !BankStatementRuleText.matches(
            rule.pattern,
            BankCounterpartyIdentity.tokens(decision.description),
          )) {
        continue;
      }
      largest = amount;
    }
    if (largest == 0) return false;
    final amount = movement.amountClp!;
    return amount * 2 > largest * 3 && amount - largest >= ruleJumpClp;
  }

  // ---------------------------------------------------------------------
  // Operations already registered.
  // ---------------------------------------------------------------------

  BankAutopilotDecision _operation(
    BankStatementMovement movement,
    List<BankReconciliationProposal> proposals, {
    required List<BankStatementMovement> matchable,
    required List<BankReconciliationCandidate> candidates,
    required List<BankReconciledRow> reconciled,
  }) {
    BankAutopilotDecision doubt(
      BankAutopilotDoubt value, [
      List<BankReconciliationCandidate> rivals =
          const <BankReconciliationCandidate>[],
    ]) =>
        BankAutopilotDecision._(
          sourceRowId: movement.sourceRowId,
          doubt: value,
          rivals: List.unmodifiable(rivals),
        );
    final chosen =
        proposals.where((proposal) => proposal.isSelectedByDefault).firstOrNull;
    if (chosen == null) {
      return proposals.isEmpty
          ? doubt(BankAutopilotDoubt.nothingRegistered)
          : doubt(BankAutopilotDoubt.severalPossible, [
              for (final proposal in proposals)
                if (proposal.allocations.length == 1)
                  proposal.allocations.single.candidate,
            ]);
    }
    if (chosen.matchKind != BankReconciliationMatchKind.direct ||
        chosen.allocations.length != 1) {
      return doubt(BankAutopilotDoubt.estimate);
    }
    final operation = chosen.allocations.single.candidate;
    if (operation.amountClp != movement.amountClp) {
      return doubt(BankAutopilotDoubt.amountDiffers, [operation]);
    }
    final identity = _identity(movement, operation);
    final days = operation.occurredOn.daysUntil(movement.bookingDate!);
    if (identity == BankIdentityStrength.conflict) {
      return doubt(BankAutopilotDoubt.otherName, [operation]);
    }
    final strong = identity == BankIdentityStrength.strong;
    final apart = strong
        ? days < -nearDays ||
            days > nearDays && _isPaidAgain(operation, movement, reconciled)
        : days < 0 || days > nearDays;
    if (apart) return doubt(BankAutopilotDoubt.farWithoutName, [operation]);
    // Without a name that says so, the amount has to be the only one around
    // these days. Somebody else does pay for a customer, so a sale in another
    // name counts as possible too, unless its own notice says who paid it.
    bool couldBe(
            BankStatementMovement line, BankReconciliationCandidate item) =>
        BankTransferNotices.allow(line, item) &&
        (!strong || _identity(line, item) == BankIdentityStrength.strong);

    final twins = <BankReconciliationCandidate>[
      for (final other in candidates)
        if (other.identity != operation.identity &&
            !_isCardSale(other) &&
            other.direction == movement.direction &&
            other.amountClp == movement.amountClp &&
            other.occurredOn.daysUntil(movement.bookingDate!).abs() <=
                (strong ? samePartyTwinDays : twinDays) &&
            couldBe(movement, other))
          other,
    ];
    if (twins.isNotEmpty) {
      return doubt(BankAutopilotDoubt.twinOperations, [operation, ...twins]);
    }
    final contested = matchable.any((other) =>
        other.sourceRowId != movement.sourceRowId &&
        other.direction == movement.direction &&
        other.amountClp == movement.amountClp &&
        operation.occurredOn.daysUntil(other.bookingDate!).abs() <= twinDays &&
        couldBe(other, operation));
    if (contested) {
      return doubt(BankAutopilotDoubt.twinMovements, [operation]);
    }
    return BankAutopilotDecision._(
      sourceRowId: movement.sourceRowId,
      close: BankAutopilotClose.operation,
      proposal: chosen,
      evidence: '${operation.label} · ${switch (identity) {
        BankIdentityStrength.strong
            when !BankCounterpartyIdentity.compare(
                    movement.party, operation.ownNames)
                .isStrong =>
          'aviso del banco con ese nombre y monto',
        BankIdentityStrength.strong => 'mismo nombre y monto',
        _ => 'única por ese monto',
      }}, ${_apart(days)}',
    );
  }

  /// Somebody who works here is paid every week, and the bank may already show
  /// the same amount with the same party around these days.
  static bool _isPaidAgain(
    BankReconciliationCandidate operation,
    BankStatementMovement movement,
    List<BankReconciledRow> reconciled,
  ) =>
      operation.counterpartyKind == BankCounterpartyKind.employee ||
      reconciled.any((row) =>
          !row.settledElsewhere &&
          row.direction == movement.direction &&
          row.amountClp == movement.amountClp &&
          row.bookingDate != null &&
          row.bookingDate!.daysUntil(movement.bookingDate!).abs() <=
              samePartyTwinDays &&
          BankCounterpartyIdentity.compare(
            row.description ?? '',
            operation.identityNames,
          ).isStrong);

  static BankIdentityStrength _identity(
    BankStatementMovement movement,
    BankReconciliationCandidate candidate,
  ) =>
      BankCounterpartyIdentity.compare(movement.party, candidate.identityNames)
          .strength;

  /// A card sale reaches the bank inside a deposit, never as a transfer for
  /// its amount.
  static bool _isCardSale(BankReconciliationCandidate candidate) {
    final method = candidate.paymentMethodCode ?? '';
    return candidate.targetKind == BankReconciliationTargetKind.salesPayment &&
        (candidate.provider != BankSettlementProvider.none ||
            method == 'card' ||
            method.startsWith('card_'));
  }

  static bool _isNearGap(BankCivilDate date, List<BankStatementGap> gaps) =>
      gaps.any((gap) =>
          date.compareTo(gap.after.addDays(-twinDays)) >= 0 &&
          date.compareTo(gap.before.addDays(twinDays)) <= 0);

  static String _apart(int days) => switch (days) {
        0 => 'mismo día',
        1 => 'un día antes',
        -1 => 'un día después',
        > 0 => '$days días antes',
        _ => '${-days} días después',
      };
}
