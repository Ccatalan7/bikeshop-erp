import 'dart:collection';

enum BankMovementDirection { debit, credit, unknown }

/// Instrument observed or inferred for a card settlement.
///
/// A sale records its rail explicitly. A mixed bank deposit remains `unknown`
/// because the statement line itself represents a cohort, not one card type.
enum BankPaymentInstrument { unknown, debit, credit, prepaid }

enum BankSettlementProvider { none, transbank, mercadoPago, other }

enum BankReconciliationTargetKind {
  salesPayment,
  purchasePayment,
  expensePayment,
  expense,
  journalEntry,
}

enum BankReconciliationMatchKind {
  direct,
  processorEstimate,
  transbankEstimate,
  manual,

  /// Several ERP operations one transfer to or from somebody else settled
  /// (a relative who paid two salaries and was repaid). Stored as manual.
  thirdParty,
}

enum BankReconciliationConfidence { low, medium, high }

enum BankReconciliationDisposition { pending, reconciled, ignored, held }

/// Versioned acquiring rule used to estimate one terminal deposit.
///
/// The statement description identifies the terminal profile; the payment
/// method identifies the debit/credit rail. This keeps future providers and
/// terminals out of matcher constants.
class BankTerminalMatchPolicy {
  BankTerminalMatchPolicy({
    required this.profileId,
    required this.providerCode,
    required this.providerName,
    required this.terminalName,
    required List<String> descriptorPatterns,
    required this.paymentMethodCode,
    required this.instrument,
    required this.commissionRateBps,
    required this.commissionVatBps,
    required this.settlementBusinessDays,
    required this.bookingGraceBusinessDays,
    required this.amountToleranceClp,
    required this.effectiveFrom,
    this.effectiveTo,
    this.clearingAccountId,
    this.clearingSince,
  })  : assert(profileId != ''),
        assert(paymentMethodCode != ''),
        descriptorPatterns = List.unmodifiable(descriptorPatterns);

  final String profileId;
  final String providerCode;
  final String providerName;
  final String terminalName;
  final List<String> descriptorPatterns;
  final String paymentMethodCode;
  final BankPaymentInstrument instrument;
  final int commissionRateBps;
  final int commissionVatBps;
  final int settlementBusinessDays;
  final int bookingGraceBusinessDays;
  final int amountToleranceClp;
  final BankCivilDate effectiveFrom;
  final BankCivilDate? effectiveTo;

  /// Where this terminal's sales wait until the bank receives them. Null for
  /// a company whose card sales go straight to the bank account.
  final String? clearingAccountId;

  /// The day of the first sale that waited there. Sales from before went
  /// straight to the bank account, so a deposit from before has nothing to
  /// take out of [clearingAccountId]. Null while no sale has waited.
  final BankCivilDate? clearingSince;

  /// Whether a deposit the bank booked on [date] pays sales that waited in
  /// [clearingAccountId].
  bool clearedOn(BankCivilDate date) =>
      clearingAccountId != null &&
      clearingSince != null &&
      date.compareTo(clearingSince!) > 0;

  int expectedNetClp(int grossClp) {
    final commission = (grossClp * commissionRateBps / 10000).round();
    final vat = (commission * commissionVatBps / 10000).round();
    return grossClp - commission - vat;
  }

  bool appliesOn(BankCivilDate date) =>
      date.compareTo(effectiveFrom) >= 0 &&
      (effectiveTo == null || date.compareTo(effectiveTo!) <= 0);
}

/// Operator intent for one statement movement.
///
/// A movement is only [associateExisting], [createExpense] or
/// [classifyAccount] when it will be backed by an accounting operation. A
/// dismissed movement is deliberately excluded with a reason; it is never
/// presented as reconciled.
enum BankReconciliationActionKind {
  pending,
  associateExisting,
  createExpense,
  classifyAccount,
  dismiss,

  /// Pay a salary Nómina owes with this transfer, then associate the row.
  payPayroll,

  /// Book one movement across several accounts: a transfer that repaid the
  /// accountant's fee, the F29 and the municipal licence at once.
  split,
}

class BankReconciliationAccountOption {
  const BankReconciliationAccountOption({
    required this.accountId,
    required this.code,
    required this.name,
  });

  final String accountId;
  final String code;
  final String name;

  String get label => '$code · $name';
}

class BankReconciliationLedgerAccountOption {
  const BankReconciliationLedgerAccountOption({
    required this.accountId,
    required this.code,
    required this.name,
    required this.type,
    this.category,
  });

  final String accountId;
  final String code;
  final String name;
  final String type;
  final String? category;

  String get label => '$code · $name';
  bool get canReceiveExpense => type == 'expense';
}

class BankReconciliationPaymentMethodOption {
  const BankReconciliationPaymentMethodOption({
    required this.paymentMethodId,
    required this.code,
    required this.name,
    required this.accountId,
  });

  final String paymentMethodId;
  final String code;
  final String name;
  final String accountId;
}

class BankReconciliationSupplierOption {
  const BankReconciliationSupplierOption({
    required this.supplierId,
    required this.name,
  });

  final String supplierId;
  final String name;
}

class BankReconciliationWorkspaceOptions {
  BankReconciliationWorkspaceOptions({
    required List<BankReconciliationLedgerAccountOption> accounts,
    required List<BankReconciliationPaymentMethodOption> paymentMethods,
    List<BankReconciliationSupplierOption> suppliers =
        const <BankReconciliationSupplierOption>[],
  })  : accounts = List.unmodifiable(accounts),
        paymentMethods = List.unmodifiable(paymentMethods),
        suppliers = List.unmodifiable(suppliers);

  final List<BankReconciliationLedgerAccountOption> accounts;
  final List<BankReconciliationPaymentMethodOption> paymentMethods;

  /// Who an expense part of a split is paid to.
  final List<BankReconciliationSupplierOption> suppliers;

  BankReconciliationLedgerAccountOption? account(String? accountId) =>
      accounts.where((item) => item.accountId == accountId).firstOrNull;

  List<BankReconciliationLedgerAccountOption> get expenseAccounts => accounts
      .where((account) => account.canReceiveExpense)
      .toList(growable: false);
}

class BankCivilDate implements Comparable<BankCivilDate> {
  const BankCivilDate(this.year, this.month, this.day)
      : assert(year > 0),
        assert(month >= 1 && month <= 12),
        assert(day >= 1 && day <= 31);

  final int year;
  final int month;
  final int day;

  factory BankCivilDate.fromDateTime(DateTime value) =>
      BankCivilDate(value.year, value.month, value.day);

  DateTime get utcDate => DateTime.utc(year, month, day);

  int daysUntil(BankCivilDate other) =>
      other.utcDate.difference(utcDate).inDays;

  BankCivilDate addDays(int days) =>
      BankCivilDate.fromDateTime(utcDate.add(Duration(days: days)));

  @override
  int compareTo(BankCivilDate other) => utcDate.compareTo(other.utcDate);

  @override
  bool operator ==(Object other) =>
      other is BankCivilDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';
}

class BankStatementMovement {
  BankStatementMovement({
    required this.sourceRowId,
    required this.ordinal,
    required this.bookingDate,
    this.operationDate,
    required this.description,
    required this.normalizedDescription,
    this.counterpartyObserved,
    this.documentNumber,
    required this.direction,
    required this.amountClp,
    this.balanceClp,
    List<String> warningCodes = const <String>[],
    required this.sourcePage,
    required this.sourceLineStart,
    required this.sourceLineEnd,
    this.sourcePageEnd,
    this.fileRowId,
  })  : assert(sourceRowId != ''),
        assert(ordinal > 0),
        assert(amountClp == null || amountClp > 0),
        warningCodes = List.unmodifiable(warningCodes);

  final String sourceRowId;
  final int ordinal;
  final BankCivilDate? bookingDate;
  final BankCivilDate? operationDate;
  final String description;
  final String normalizedDescription;
  final String? counterpartyObserved;
  final String? documentNumber;
  final BankMovementDirection direction;
  final int? amountClp;
  final int? balanceClp;
  final List<String> warningCodes;
  final int sourcePage;
  final int sourceLineStart;
  final int sourceLineEnd;

  /// The page it ends on when a page break split it: [sourceLineEnd] is a
  /// line of that page (the 11 August deposit ends on line 1 of page 3).
  final int? sourcePageEnd;

  /// Row id inside its own file when [sourceRowId] was made unique across
  /// several statements. The persisted import always keeps the file's id, so
  /// importing the same file again never duplicates its rows.
  final String? fileRowId;

  String get persistedRowId => fileRowId ?? sourceRowId;

  /// Transbank's deposit of earlier card sales, as Banco de Chile prints it.
  bool get isTransbankDeposit =>
      normalizedDescription.contains('transbank') ||
      normalizedDescription.contains('abonos debito y credito') ||
      normalizedDescription.contains('abono debito credito');

  /// Who the bank says sent or received it, or the whole line.
  String get party {
    final observed = counterpartyObserved?.trim() ?? '';
    return observed.isNotEmpty ? observed : description;
  }

  /// Money a person sent or received ("Traspaso De: …", "App-traspaso A:
  /// …"), not a card charge or a bank's own line.
  bool get isPersonTransfer =>
      !isTransbankDeposit &&
      (normalizedDescription.contains('traspaso') ||
          normalizedDescription.contains('transferencia'));

  BankStatementMovement withSourceRowId(String value) => BankStatementMovement(
        sourceRowId: value,
        ordinal: ordinal,
        bookingDate: bookingDate,
        operationDate: operationDate,
        description: description,
        normalizedDescription: normalizedDescription,
        counterpartyObserved: counterpartyObserved,
        documentNumber: documentNumber,
        direction: direction,
        amountClp: amountClp,
        balanceClp: balanceClp,
        warningCodes: warningCodes,
        sourcePage: sourcePage,
        sourceLineStart: sourceLineStart,
        sourceLineEnd: sourceLineEnd,
        sourcePageEnd: sourcePageEnd,
        fileRowId: persistedRowId,
      );

  bool get isComplete =>
      bookingDate != null &&
      direction != BankMovementDirection.unknown &&
      amountClp != null &&
      description.trim().isNotEmpty &&
      warningCodes.isEmpty;
}

/// Who an ERP operation belongs to, as far as a bank line can tell.
enum BankCounterpartyKind { unknown, customer, supplier, employee, payee }

/// A bank row another module already tied to this ERP operation.
///
/// Nómina reconciles salary transfers against the same statement. Its
/// allocation remembers the observed row (date, amount, beneficiary), which is
/// stronger evidence than any similarity between amounts or dates.
class BankObservedRowEvidence {
  const BankObservedRowEvidence({
    required this.date,
    required this.amountClp,
    this.beneficiary,
  });

  final BankCivilDate date;
  final int amountClp;
  final String? beneficiary;
}

/// What the payer's bank mailed the shop when the transfer was made.
class BankTransferNotice {
  const BankTransferNotice({
    required this.id,
    required this.amountClp,
    required this.receivedAt,
    required this.bankDay,
    required this.payer,
    this.paymentId,
  });

  final String id;
  final int amountClp;
  final DateTime receivedAt;

  /// The payment somebody noted from this very notice, from the phone or from
  /// its page (20261231420000). Then nothing has to be guessed.
  final String? paymentId;

  /// The day the statement shows it with: a banking day, the next one after
  /// 14:00.
  final BankCivilDate bankDay;
  final String payer;
}

class BankReconciliationCandidate {
  BankReconciliationCandidate({
    required this.targetKind,
    required this.targetId,
    required this.direction,
    required this.amountClp,
    required this.occurredOn,
    required this.label,
    this.counterparty,
    this.reference,
    this.paymentMethodCode,
    this.provider = BankSettlementProvider.none,
    this.instrument = BankPaymentInstrument.unknown,
    this.occurredAt,
    this.counterpartyKind = BankCounterpartyKind.unknown,
    this.counterpartyId,
    List<String> counterpartyNames = const <String>[],
    this.documentNumber,
    List<BankObservedRowEvidence> bankEvidence =
        const <BankObservedRowEvidence>[],
    this.notedAt,
    List<BankTransferNotice> notices = const <BankTransferNotice>[],
  })  : assert(targetId != ''),
        assert(amountClp > 0),
        counterpartyNames = List.unmodifiable(counterpartyNames),
        bankEvidence = List.unmodifiable(bankEvidence),
        notices = List.unmodifiable(notices);

  final BankReconciliationTargetKind targetKind;
  final String targetId;
  final BankMovementDirection direction;
  final int amountClp;
  final BankCivilDate occurredOn;
  final String label;
  final String? counterparty;
  final String? reference;
  final String? paymentMethodCode;
  final BankSettlementProvider provider;
  final BankPaymentInstrument instrument;

  /// Operation timestamp, when the source keeps one. Card sales settle in the
  /// order they were taken, so the time orders two sales of the same day.
  final DateTime? occurredAt;
  final BankCounterpartyKind counterpartyKind;
  final String? counterpartyId;

  /// Every name a bank line may show for this counterparty: customer name,
  /// supplier legal/trade names and aliases, employee and payroll aliases.
  final List<String> counterpartyNames;
  final String? documentNumber;
  final List<BankObservedRowEvidence> bankEvidence;

  /// When somebody wrote the operation down, whatever date it carries.
  final DateTime? notedAt;

  /// The bank notices that can be of this payment, if any came: see
  /// `BankTransferNotices`, their only owner.
  final List<BankTransferNotice> notices;

  String get identity => '${targetKind.name}:$targetId';

  /// The names the ERP has, falling back to the display name.
  List<String> get ownNames => counterpartyNames.isNotEmpty
      ? counterpartyNames
      : <String>[if (counterparty != null) counterparty!];

  /// Names to compare with a bank line: with a notice, also who paid.
  List<String> get identityNames => notices.isEmpty
      ? ownNames
      : <String>[...ownNames, for (final notice in notices) notice.payer];

  BankReconciliationCandidate withNotices(List<BankTransferNotice> value) =>
      BankReconciliationCandidate(
        targetKind: targetKind,
        targetId: targetId,
        direction: direction,
        amountClp: amountClp,
        occurredOn: occurredOn,
        label: label,
        counterparty: counterparty,
        reference: reference,
        paymentMethodCode: paymentMethodCode,
        provider: provider,
        instrument: instrument,
        occurredAt: occurredAt,
        counterpartyKind: counterpartyKind,
        counterpartyId: counterpartyId,
        counterpartyNames: counterpartyNames,
        documentNumber: documentNumber,
        bankEvidence: bankEvidence,
        notedAt: notedAt,
        notices: value,
      );

  /// Card sale settled by an acquirer deposit, never by a direct transfer.
  bool get isAcquirerSale =>
      targetKind == BankReconciliationTargetKind.salesPayment &&
      provider == BankSettlementProvider.transbank;
}

class BankReconciliationAllocationDraft {
  const BankReconciliationAllocationDraft({
    required this.candidate,
    required this.bankAmountClp,
  }) : assert(bankAmountClp > 0);

  final BankReconciliationCandidate candidate;
  final int bankAmountClp;
}

class BankReconciliationProposal {
  BankReconciliationProposal({
    required this.sourceRowId,
    required this.matchKind,
    required this.confidence,
    required List<BankReconciliationAllocationDraft> allocations,
    required List<String> reasons,
    bool rankedFirst = false,
    bool isSelectedByDefault = false,
    this.selectedForReview = false,
    this.estimatedGrossClp,
    this.estimatedDifferenceClp,
    this.instrument = BankPaymentInstrument.unknown,
  })  : assert(sourceRowId != ''),
        assert(allocations.isNotEmpty),
        isSelectedByDefault = rankedFirst || isSelectedByDefault,
        _legacyChoice = isSelectedByDefault,
        allocations = List.unmodifiable(allocations),
        reasons = List.unmodifiable(reasons);

  final String sourceRowId;
  final BankReconciliationMatchKind matchKind;
  final BankReconciliationConfidence confidence;
  final List<BankReconciliationAllocationDraft> allocations;
  final List<String> reasons;

  /// Ranking signal used by the assignment algorithm.
  final bool isSelectedByDefault;

  /// Set on the decision's proposal, independently of the ranking.
  final bool selectedForReview;

  // Only legacy callers constructing a complete draft by hand supplied
  // this choice. The matcher reports rankedFirst instead.
  final bool _legacyChoice;

  BankReconciliationProposal selected({String? sourceRowId}) =>
      BankReconciliationProposal(
        sourceRowId: sourceRowId ?? this.sourceRowId,
        matchKind: matchKind,
        confidence: confidence,
        allocations: allocations,
        reasons: reasons,
        rankedFirst: isSelectedByDefault,
        selectedForReview: true,
        estimatedGrossClp: estimatedGrossClp,
        estimatedDifferenceClp: estimatedDifferenceClp,
        instrument: instrument,
      );
  final int? estimatedGrossClp;
  final int? estimatedDifferenceClp;
  final BankPaymentInstrument instrument;

  int get allocatedBankAmountClp => allocations.fold<int>(
        0,
        (sum, allocation) => sum + allocation.bankAmountClp,
      );

  /// What the chosen ERP operations add up to.
  int get targetTotalClp => allocations.fold<int>(
        0,
        (sum, allocation) => sum + allocation.candidate.amountClp,
      );

  /// A difference up to this is rounding or a bank fee, as for a direct
  /// match; beyond it the chosen operations do not explain the movement.
  static const manualToleranceClp = 1000;

  /// The operations the operator chose for one movement: one transfer can
  /// pay several (two salaries a relative paid and was repaid in one
  /// transfer). Each takes its own amount and the last takes what is left,
  /// so the allocations add up to the movement. Null when the operations
  /// exceed the movement.
  static BankReconciliationProposal? manual({
    required String sourceRowId,
    required int movementAmountClp,
    required List<BankReconciliationCandidate> candidates,
  }) {
    if (candidates.isEmpty) return null;
    var remaining = movementAmountClp;
    final allocations = <BankReconciliationAllocationDraft>[];
    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      final last = index == candidates.length - 1;
      final amount = last ? remaining : candidate.amountClp;
      if (amount <= 0 || (!last && amount >= remaining)) return null;
      allocations.add(BankReconciliationAllocationDraft(
        candidate: candidate,
        bankAmountClp: amount,
      ));
      remaining -= amount;
    }
    return BankReconciliationProposal(
      sourceRowId: sourceRowId,
      matchKind: BankReconciliationMatchKind.manual,
      confidence: BankReconciliationConfidence.medium,
      allocations: allocations,
      reasons: <String>[
        candidates.length == 1
            ? 'Operación elegida manualmente'
            : '${candidates.length} operaciones elegidas manualmente',
      ],
    );
  }
}

class BankReconciliationResolutionDraft {
  const BankReconciliationResolutionDraft({
    this.action = BankReconciliationActionKind.pending,
    this.accountId,
    this.paymentMethodId,
    this.description,
    this.counterparty,
    this.reference,
    this.reason,
    this.payroll,
    this.splitParts = const <BankSplitPartDraft>[],
  });

  final BankReconciliationActionKind action;

  /// The counterpart account. For [BankReconciliationActionKind
  /// .associateExisting], the account that takes what the chosen operations
  /// leave of the movement ([BankReconciliationRowDraft
  /// .associationRemainderClp]), with [description] as its gloss.
  final String? accountId;
  final String? paymentMethodId;
  final String? description;
  final String? counterparty;
  final String? reference;
  final String? reason;

  /// The salary a [BankReconciliationActionKind.payPayroll] row pays.
  final BankPayrollPaymentDraft? payroll;

  /// The parts a [BankReconciliationActionKind.split] row is booked as.
  final List<BankSplitPartDraft> splitParts;

  int get splitTotalClp => splitParts.fold<int>(
        0,
        (sum, part) => sum + (part.amountClp ?? 0),
      );

  BankReconciliationResolutionDraft copyWith({
    BankReconciliationActionKind? action,
    String? accountId,
    bool clearAccount = false,
    String? paymentMethodId,
    bool clearPaymentMethod = false,
    String? description,
    bool clearDescription = false,
    String? counterparty,
    bool clearCounterparty = false,
    String? reference,
    bool clearReference = false,
    String? reason,
    bool clearReason = false,
    BankPayrollPaymentDraft? payroll,
    bool clearPayroll = false,
    List<BankSplitPartDraft>? splitParts,
  }) {
    return BankReconciliationResolutionDraft(
      action: action ?? this.action,
      payroll: clearPayroll ? null : payroll ?? this.payroll,
      splitParts: splitParts ?? this.splitParts,
      accountId: clearAccount ? null : accountId ?? this.accountId,
      paymentMethodId:
          clearPaymentMethod ? null : paymentMethodId ?? this.paymentMethodId,
      description: clearDescription ? null : description ?? this.description,
      counterparty:
          clearCounterparty ? null : counterparty ?? this.counterparty,
      reference: clearReference ? null : reference ?? this.reference,
      reason: clearReason ? null : reason ?? this.reason,
    );
  }
}

class BankReconciliationRowDraft {
  BankReconciliationRowDraft({
    required this.movement,
    required List<BankReconciliationProposal> proposals,
    String? selectedProposalId,
    bool selectDefault = true,
    this.disposition = BankReconciliationDisposition.pending,
    BankReconciliationResolutionDraft? resolution,
    this.suggestion,
    this.sourceFileSha256,
    this.settled,
    this.aiAnalysis,
  })  : proposals = List.unmodifiable(proposals),
        _legacyChoice = selectDefault &&
                resolution == null &&
                selectedProposalId == null &&
                settled == null &&
                proposals.length == 1 &&
                proposals.single._legacyChoice
            ? proposalIdentity(proposals.single)
            : null,
        selectedProposalId = selectedProposalId ??
            (selectDefault
                ? proposals
                    .where((proposal) => proposal.selectedForReview)
                    .map(proposalIdentity)
                    .firstOrNull
                : null),
        resolution = resolution ??
            BankReconciliationResolutionDraft(
              action: (selectedProposalId ??
                          (selectDefault
                              ? proposals
                                  .where(
                                      (proposal) => proposal.selectedForReview)
                                  .map(proposalIdentity)
                                  .firstOrNull
                              : null)) !=
                      null
                  ? BankReconciliationActionKind.associateExisting
                  : BankReconciliationActionKind.pending,
            );

  final BankStatementMovement movement;
  final String? _legacyChoice;
  final List<BankReconciliationProposal> proposals;
  final String? selectedProposalId;
  final BankReconciliationDisposition disposition;
  final BankReconciliationResolutionDraft? resolution;

  /// What the ERP proposes when no existing operation explains the movement:
  /// a prefilled expense or journal, a dismissal, or a task in another module.
  final BankReconciliationSuggestion? suggestion;

  /// File this movement was read from when several statements are reviewed
  /// together; null for a single statement.
  final String? sourceFileSha256;

  /// Set when a review already settled this movement, in this statement or
  /// in another one that overlaps it. It is shown, never decided again.
  final BankSettledMovement? settled;

  bool get isSettled => settled != null;

  /// A card processor's deposit: the settlement calibration estimates its
  /// sales, and only the processor's deposit report says which sales it
  /// paid. The AI analysis has no better evidence than that estimate.
  bool get isCardDeposit =>
      movement.direction == BankMovementDirection.credit &&
      (movement.isTransbankDeposit ||
          proposals.any((proposal) =>
              proposal.matchKind ==
                  BankReconciliationMatchKind.processorEstimate ||
              proposal.matchKind ==
                  BankReconciliationMatchKind.transbankEstimate));

  /// What the AI analysis read in this movement, when the operator asked.
  final BankAiAnalysis? aiAnalysis;

  BankReconciliationResolutionDraft get effectiveResolution =>
      resolution ??
      BankReconciliationResolutionDraft(
        action: selectedProposal == null
            ? BankReconciliationActionKind.pending
            : BankReconciliationActionKind.associateExisting,
      );

  static String proposalIdentity(BankReconciliationProposal proposal) =>
      '${proposal.matchKind.name}:'
      '${proposal.allocations.map((item) => item.candidate.identity).join(',')}';

  BankReconciliationProposal? get selectedProposal {
    final selected = selectedProposalId;
    if (selected == null) return null;
    return proposals
        .where((proposal) => proposalIdentity(proposal) == selected)
        .firstOrNull;
  }

  BankReconciliationRowDraft copyWith({
    String? selectedProposalId,
    bool clearSelection = false,
    BankReconciliationDisposition? disposition,
    BankReconciliationResolutionDraft? resolution,
    List<BankReconciliationProposal>? proposals,
    BankAiAnalysis? aiAnalysis,
  }) {
    return BankReconciliationRowDraft(
      movement: movement,
      proposals: proposals ?? this.proposals,
      selectedProposalId:
          clearSelection ? null : selectedProposalId ?? this.selectedProposalId,
      selectDefault: false,
      disposition: disposition ?? this.disposition,
      resolution: resolution ?? effectiveResolution,
      suggestion: suggestion,
      sourceFileSha256: sourceFileSha256,
      settled: settled,
      aiAnalysis: aiAnalysis ?? this.aiAnalysis,
    );
  }

  bool get isResolved =>
      !isSettled &&
      switch (effectiveResolution.action) {
        BankReconciliationActionKind.associateExisting =>
          _explainsMovement(selectedProposal) || _remainderBooked,
        BankReconciliationActionKind.createExpense =>
          (effectiveResolution.accountId?.trim().isNotEmpty ?? false) &&
              (effectiveResolution.paymentMethodId?.trim().isNotEmpty ??
                  false) &&
              (effectiveResolution.description?.trim().isNotEmpty ?? false),
        BankReconciliationActionKind.classifyAccount =>
          (effectiveResolution.accountId?.trim().isNotEmpty ?? false) &&
              (effectiveResolution.description?.trim().isNotEmpty ?? false),
        BankReconciliationActionKind.dismiss => reasonText.trim().isNotEmpty,
        BankReconciliationActionKind.payPayroll =>
          effectiveResolution.payroll != null,
        BankReconciliationActionKind.split => _splitComplete(),
        BankReconciliationActionKind.pending => false,
      };

  /// Every part names an account, an amount and what it was; together they
  /// are the movement, and an expense part (money out only) has the bank
  /// method it was paid with.
  bool _splitComplete() {
    final resolution = effectiveResolution;
    final parts = resolution.splitParts;
    final amount = movement.amountClp;
    if (amount == null || parts.length < 2 || parts.length > 10) return false;
    for (final part in parts) {
      if ((part.accountId?.trim().isEmpty ?? true) ||
          (part.amountClp ?? 0) <= 0 ||
          part.description.trim().length < 2) {
        return false;
      }
    }
    if (resolution.splitTotalClp != amount) return false;
    if (parts.any((part) => part.isExpense)) {
      return movement.direction == BankMovementDirection.debit &&
          (resolution.paymentMethodId?.trim().isNotEmpty ?? false);
    }
    return true;
  }

  String get reasonText => effectiveResolution.reason ?? '';

  /// A manual choice counts once its operations add up to the movement; the
  /// matcher's own proposals already carry their checked difference.
  /// What the operations chosen by hand leave of the movement, when it is
  /// more than the fee tolerance: a customer paid their $7.000 sale and
  /// $11.000 nobody registered in one $18.000 transfer. Null when they add
  /// up, exceed it, or the association is not a manual one.
  int? get associationRemainderClp {
    if (effectiveResolution.action !=
        BankReconciliationActionKind.associateExisting) {
      return null;
    }
    final proposal = selectedProposal;
    final amount = movement.amountClp;
    if (proposal == null ||
        amount == null ||
        proposal.matchKind != BankReconciliationMatchKind.manual) {
      return null;
    }
    final rest = amount - proposal.targetTotalClp;
    return rest > BankReconciliationProposal.manualToleranceClp ? rest : null;
  }

  bool get _remainderBooked =>
      associationRemainderClp != null &&
      (effectiveResolution.accountId?.trim().isNotEmpty ?? false) &&
      (effectiveResolution.description?.trim().length ?? 0) >= 2;

  bool _explainsMovement(BankReconciliationProposal? proposal) {
    if (proposal == null) return false;
    if (proposal.matchKind != BankReconciliationMatchKind.manual) return true;
    final amount = movement.amountClp;
    return amount != null &&
        (proposal.targetTotalClp - amount).abs() <=
            BankReconciliationProposal.manualToleranceClp;
  }
}

/// One part of a movement booked across several accounts.
class BankSplitPartDraft {
  const BankSplitPartDraft({
    this.accountId,
    this.amountClp,
    this.description = '',
    this.supplierId,
    this.isExpense = false,
  });

  final String? accountId;
  final int? amountClp;
  final String description;

  /// Who an expense part was paid to (a person, the municipality).
  final String? supplierId;

  /// On an expense account: booked as a paid expense, not a journal line.
  final bool isExpense;

  BankSplitPartDraft copyWith({
    String? accountId,
    bool? isExpense,
    int? amountClp,
    bool clearAmount = false,
    String? description,
    String? supplierId,
    bool clearSupplier = false,
  }) {
    return BankSplitPartDraft(
      accountId: accountId ?? this.accountId,
      isExpense: isExpense ?? this.isExpense,
      amountClp: clearAmount ? null : amountClp ?? this.amountClp,
      description: description ?? this.description,
      supplierId: clearSupplier ? null : supplierId ?? this.supplierId,
    );
  }

  /// The parts with the last one taking what the others leave, so the
  /// operator types the amounts they know (the fee, the licence) and the
  /// remainder (the F29) follows. The last amount is null when nothing is
  /// left.
  static List<BankSplitPartDraft> withRemainder(
    List<BankSplitPartDraft> parts,
    int movementAmountClp,
  ) {
    if (parts.isEmpty) return parts;
    final fixed = parts
        .take(parts.length - 1)
        .fold<int>(0, (sum, part) => sum + (part.amountClp ?? 0));
    final rest = movementAmountClp - fixed;
    return <BankSplitPartDraft>[
      ...parts.take(parts.length - 1),
      parts.last.copyWith(
        amountClp: rest > 0 ? rest : null,
        clearAmount: rest <= 0,
      ),
    ];
  }
}

/// A part of a split the review applied before.
class BankPriorSplitPart {
  const BankPriorSplitPart({
    required this.accountId,
    required this.amountClp,
    required this.description,
    this.supplierId,
    this.isExpense = false,
  });

  final String accountId;
  final int amountClp;
  final String description;
  final String? supplierId;
  final bool isExpense;
}

/// What the AI analysis read in a movement nothing else explained: what it
/// probably is, what may be missing in the ERP, the question that would
/// settle it, and a proposal the code verified (operations that exist and add
/// up, accounts that exist). Never applied on its own.
/// What one batch of movements came back with from the AI analysis, as soon
/// as it is judged.
typedef BankAiBatchCallback = void Function(
  Map<String, BankAiAnalysis> analyses,
);

class BankAiAnalysis {
  const BankAiAnalysis({
    required this.explanation,
    this.question,
    this.missing,
    this.proposal,
    this.resolution,
    this.answer,
  });

  final String explanation;
  final String? question;
  final String? missing;

  /// ERP operations that explain the movement, as a manual choice.
  final BankReconciliationProposal? proposal;

  /// An expense, a classification or a split for the movement.
  final BankReconciliationResolutionDraft? resolution;

  /// The operator's reply this analysis already took into account.
  final String? answer;

  bool get hasProposal => proposal != null || resolution != null;
}

/// A movement a review already settled.
class BankSettledMovement {
  const BankSettledMovement({
    required this.sameStatement,
    required this.summary,
    required this.disposition,
    this.excluded = false,
    this.decidedOn,
  });

  /// Settled in this very statement, in an earlier sitting. Otherwise it was
  /// settled in an overlapping statement and is recorded here as such.
  final bool sameStatement;

  /// What it was settled as: the operations it explains, or why it was
  /// excluded.
  final String summary;
  final BankReconciliationDisposition disposition;

  /// Excluded by the operator (a returned transfer, a fee checked apart),
  /// not explained by an operation.
  final bool excluded;
  final BankCivilDate? decidedOn;
}

/// One statement file inside a review. Each file is persisted as its own
/// import, so its evidence and idempotency stay tied to that exact file.
class BankStatementSource {
  const BankStatementSource({
    required this.fileSha256,
    required this.filename,
    required this.sourceType,
    this.accountFingerprint,
    this.firstDate,
    this.lastDate,
    this.movementCount = 0,
    this.accountEnding,
    this.mailMessageId,
    this.openingBalanceClp,
    this.closingBalanceClp,
    this.periodFrom,
    this.periodTo,
    this.repeated = const <String, BankStatementMovement>{},
  });

  final String fileSha256;
  final String filename;
  final String sourceType;
  final String? accountFingerprint;
  final BankCivilDate? firstDate;
  final BankCivilDate? lastDate;
  final int movementCount;

  /// The last four digits of the account, as the statement prints them.
  final String? accountEnding;

  /// The mail it came in, when it came by mail.
  final String? mailMessageId;

  /// The balances the statement prints at its ends, when it does.
  final int? openingBalanceClp;
  final int? closingBalanceClp;
  final BankCivilDate? periodFrom;
  final BankCivilDate? periodTo;

  /// Other printings of rows already shown in this review. Keyed by the
  /// displayed movement. Persist the file's own evidence, including its ids.
  final Map<String, BankStatementMovement> repeated;
}

class BankReconciliationPreparedDraft {
  BankReconciliationPreparedDraft({
    required this.fileSha256,
    required this.filename,
    required this.sourceType,
    this.accountFingerprint,
    required this.parserName,
    required this.parserVersion,
    required List<BankReconciliationRowDraft> rows,
    List<BankReconciliationCandidate> candidateCatalog = const [],
    List<String> extractionWarnings = const <String>[],
    List<BankStatementSource>? sources,
    List<BankReconciliationInsight> insights =
        const <BankReconciliationInsight>[],
    this.context,
  })  : rows = List.unmodifiable([
          for (final row in rows)
            // Preserve an explicit choice in an old, manually assembled
            // draft without an account context. A standalone row, any
            // matcher result, or a real review cannot opt in by rank.
            if (sources == null && context == null && row._legacyChoice != null)
              row.copyWith(
                selectedProposalId: row._legacyChoice,
                resolution: const BankReconciliationResolutionDraft(
                    action: BankReconciliationActionKind.associateExisting),
              )
            else
              row,
        ]),
        candidateCatalog = List.unmodifiable(candidateCatalog),
        extractionWarnings = List.unmodifiable(extractionWarnings),
        insights = List.unmodifiable(insights),
        sources = List.unmodifiable(
          sources ??
              <BankStatementSource>[
                BankStatementSource(
                  fileSha256: fileSha256,
                  filename: filename,
                  sourceType: sourceType,
                  accountFingerprint: accountFingerprint,
                  movementCount: rows.length,
                ),
              ],
        );

  final String fileSha256;
  final String filename;
  final String sourceType;
  final String? accountFingerprint;
  final String parserName;
  final String parserVersion;
  final List<BankReconciliationRowDraft> rows;
  final List<BankReconciliationCandidate> candidateCatalog;
  final List<String> extractionWarnings;
  final List<BankStatementSource> sources;
  final List<BankReconciliationInsight> insights;

  /// What the ERP knew when the review was prepared; the AI analysis reads
  /// it. Never persisted.
  final BankReconciliationContext? context;

  int get movementCount => rows.length;
  int get proposedCount => rows.where((row) => row.proposals.isNotEmpty).length;
  int get selectedCount =>
      rows.where((row) => row.selectedProposal != null).length;
  int get resolvedCount => rows.where((row) => row.isResolved).length;

  /// Movements an earlier review settled; they are not decided again.
  int get settledCount => rows.where((row) => row.isSettled).length;
  int get openCount => movementCount - settledCount;
  int get pendingCount => openCount - resolvedCount;

  /// Open movements the AI analysis has not read yet. Card deposits are
  /// left out (see [BankReconciliationRowDraft.isCardDeposit]); one can
  /// still be asked about alone.
  List<BankReconciliationRowDraft> get rowsAwaitingAiAnalysis => rows
      .where((row) =>
          !row.isSettled &&
          !row.isResolved &&
          !row.isCardDeposit &&
          row.aiAnalysis == null &&
          row.movement.amountClp != null)
      .toList(growable: false);

  /// Rows whose suggestion can be accepted without another decision.
  List<BankReconciliationRowDraft> get acceptableSuggestionRows => rows
      .where((row) =>
          !row.isSettled &&
          !row.isResolved &&
          row.suggestion?.resolution != null &&
          row.suggestion!.confidence == BankReconciliationConfidence.high)
      .toList(growable: false);

  /// Operations the ERP records as money through this bank account, dated
  /// inside the statements, that no movement explains: a test purchase
  /// «paid» by transfer, a sale registered as a transfer that never arrived,
  /// salaries a relative paid. Card sales are left out: the acquirer pays
  /// them later and in groups. The last [bookingLagDays] are left out too,
  /// because the bank may book them after the statement ends.
  List<BankReconciliationCandidate> unexplainedErpOperations({
    int bookingLagDays = 3,
  }) {
    final dates = rows
        .map((row) => row.movement.bookingDate)
        .whereType<BankCivilDate>()
        .toList()
      ..sort();
    if (dates.isEmpty) return const <BankReconciliationCandidate>[];
    final until = dates.last.addDays(-bookingLagDays);
    final explained = <String>{
      for (final row in rows)
        for (final allocation in row.selectedProposal?.allocations ??
            const <BankReconciliationAllocationDraft>[])
          allocation.candidate.identity,
    };
    return candidateCatalog
        .where((candidate) =>
            candidate.provider == BankSettlementProvider.none &&
            candidate.occurredOn.compareTo(dates.first) >= 0 &&
            candidate.occurredOn.compareTo(until) <= 0 &&
            !explained.contains(candidate.identity))
        .toList(growable: false)
      ..sort((left, right) => left.occurredOn.compareTo(right.occurredOn));
  }

  Map<String, BankReconciliationRowDraft> get rowsBySourceId =>
      UnmodifiableMapView(<String, BankReconciliationRowDraft>{
        for (final row in rows) row.movement.sourceRowId: row,
      });

  BankReconciliationPreparedDraft replaceRow(
    BankReconciliationRowDraft replacement,
  ) {
    return replaceRows(<BankReconciliationRowDraft>[replacement]);
  }

  BankReconciliationPreparedDraft replaceRows(
    List<BankReconciliationRowDraft> replacements,
  ) {
    final bySource = <String, BankReconciliationRowDraft>{
      for (final row in replacements) row.movement.sourceRowId: row,
    };
    return BankReconciliationPreparedDraft(
      fileSha256: fileSha256,
      filename: filename,
      sourceType: sourceType,
      accountFingerprint: accountFingerprint,
      parserName: parserName,
      parserVersion: parserVersion,
      rows: <BankReconciliationRowDraft>[
        for (final row in rows) bySource[row.movement.sourceRowId] ?? row,
      ],
      candidateCatalog: candidateCatalog,
      extractionWarnings: extractionWarnings,
      sources: sources,
      insights: insights,
      context: context,
    );
  }

  /// The part of this review that belongs to one statement file.
  BankReconciliationPreparedDraft forSource(BankStatementSource source) {
    if (sources.length == 1) return this;
    return BankReconciliationPreparedDraft(
      fileSha256: source.fileSha256,
      filename: source.filename,
      sourceType: source.sourceType,
      accountFingerprint: source.accountFingerprint,
      parserName: parserName,
      parserVersion: parserVersion,
      rows: [
        for (final row in rows)
          if (row.sourceFileSha256 == source.fileSha256)
            row
          else if (source.repeated[row.movement.sourceRowId]
              case final printed?)
            // Sources are applied in order. Until the first printing is
            // decided the second stays open. The kernel independently
            // proves settled_elsewhere before accepting a dismissal.
            BankReconciliationRowDraft(
              movement: printed,
              sourceFileSha256: source.fileSha256,
              proposals: const [],
              selectDefault: false,
              settled: row.isResolved || row.isSettled
                  ? const BankSettledMovement(
                      sameStatement: false,
                      summary: 'Mismo movimiento',
                      disposition: BankReconciliationDisposition.reconciled)
                  : null,
            ),
      ]..sort((a, b) => a.movement.ordinal.compareTo(b.movement.ordinal)),
      candidateCatalog: candidateCatalog,
      extractionWarnings: extractionWarnings,
      sources: <BankStatementSource>[source],
      context: context,
    );
  }
}

/// A saved conciliation as the list shows it: the statements reviewed
/// together and what is still open.
class BankReconciliationSessionSummary {
  const BankReconciliationSessionSummary({
    required this.sessionId,
    required this.statementCount,
    required this.movementCount,
    required this.decidedCount,
    required this.draftRows,
    required this.updatedAt,
    this.draftDecisions = 0,
    this.draftAnalyses = 0,
    this.firstDate,
    this.lastDate,
    this.lastAppliedAt,
  });

  final String sessionId;
  final int statementCount;
  final int movementCount;

  /// Movements with a final decision (applied or excluded).
  final int decidedCount;

  /// Movements saved in the draft: decided and not applied, or read by the
  /// AI.
  final int draftRows;

  /// Movements the operator decided and has not applied.
  final int draftDecisions;

  /// Movements the AI analysis already read.
  final int draftAnalyses;
  final DateTime updatedAt;
  final BankCivilDate? firstDate;
  final BankCivilDate? lastDate;
  final DateTime? lastAppliedAt;

  int get pendingCount => movementCount - decidedCount;
  bool get isComplete => movementCount > 0 && pendingCount <= 0;
}

/// A conciliation open for review: the draft saved so far and the revision
/// the next save must build on.
class BankReconciliationSession {
  const BankReconciliationSession({
    required this.sessionId,
    required this.revision,
    this.draft = const <String, dynamic>{},
    this.created = false,
  });

  final String sessionId;
  final int revision;
  final Map<String, dynamic> draft;

  /// Opened for the first time by this import.
  final bool created;

  BankReconciliationSession withRevision(int value) =>
      BankReconciliationSession(
        sessionId: sessionId,
        revision: value,
        draft: draft,
      );
}

/// A saved conciliation rebuilt from its imports, without the files.
class BankReconciliationResumedSession {
  const BankReconciliationResumedSession({
    required this.draft,
    required this.session,
    required this.importReceipts,
  });

  final BankReconciliationPreparedDraft draft;
  final BankReconciliationSession session;

  /// Each statement's import, by file hash, ready for the next apply.
  final Map<String, BankStatementImportReceipt> importReceipts;
}

class BankStatementImportReceipt {
  BankStatementImportReceipt({
    required this.importId,
    required this.revision,
    required Map<String, String> rowIdsBySourceRowId,
    required this.replayed,
  }) : rowIdsBySourceRowId = Map.unmodifiable(rowIdsBySourceRowId);

  final String importId;
  final int revision;
  final Map<String, String> rowIdsBySourceRowId;
  final bool replayed;
}

class BankReconciliationApplyReceipt {
  const BankReconciliationApplyReceipt({
    required this.importId,
    required this.revision,
    required this.status,
    required this.allocationCount,
    required this.replayed,
    this.createdExpenseCount = 0,
    this.createdJournalCount = 0,
    this.payrollPaymentCount = 0,
  });

  final String importId;
  final int revision;
  final String status;
  final int allocationCount;
  final bool replayed;
  final int createdExpenseCount;
  final int createdJournalCount;

  /// Salaries paid in Nómina by this apply.
  final int payrollPaymentCount;
}

/// What the ERP proposes for a movement no existing operation explains.
enum BankSuggestionKind {
  /// A paid expense, prefilled from how this counterparty was booked before.
  createExpense,

  /// A journal against a counterpart account (bank fees, owner funds…).
  postJournal,

  /// Two movements that cancel each other, or a row that is not accounting.
  dismiss,

  /// A salary owed in Nómina: pay it there, not here.
  payroll,

  /// A supplier payment whose purchase lives in Compras.
  purchase,

  /// A customer payment whose sale lives in Ventas.
  sale,

  /// Several accounts at once, as the same counterparty was split before.
  split,

  /// An ERP operation paid by transfer that somebody else paid or received:
  /// same amount and dates, another name (a relative, a borrowed account).
  otherPayer,
}

class BankReconciliationSuggestion {
  BankReconciliationSuggestion({
    required this.kind,
    required this.confidence,
    required this.title,
    List<String> reasons = const <String>[],
    this.resolution,
    this.followUp,
    this.relatedSourceRowId,
    this.proposalId,
    this.ruleId,
    this.proposal,
    this.salaryAfterClose,
  }) : reasons = List.unmodifiable(reasons);

  /// The employee of a salary that cannot yet be paid in this week.
  final String? salaryAfterClose;

  final BankSuggestionKind kind;
  final BankReconciliationConfidence confidence;

  /// Short, operator-facing name of the proposal ("Arriendo · Darinka L.").
  final String title;
  final List<String> reasons;

  /// Prefilled decision for kinds this workspace can apply by itself.
  final BankReconciliationResolutionDraft? resolution;

  /// What to do in another module when this workspace must not book it.
  final String? followUp;

  /// The row's proposal an association suggestion selects
  /// ([BankReconciliationRowDraft.proposalIdentity]).
  final String? proposalId;

  /// The other half of a pair of movements that cancel each other.
  final String? relatedSourceRowId;

  /// The company rule this comes from ([BankReconciliationRule.ruleId]): a
  /// line it decided is not offered to be taught again.
  final String? ruleId;

  /// An association the row does not have among its proposals yet (the
  /// same person's sale a transfer paid with something more). The review
  /// adds it to the row, and [proposalId] names it.
  final BankReconciliationProposal? proposal;
}

enum BankInsightTone { info, warning }

/// A finding about the whole review, e.g. acquirer terms that do not match
/// what the bank actually paid.
class BankReconciliationInsight {
  const BankReconciliationInsight({
    required this.title,
    required this.body,
    this.tone = BankInsightTone.info,
  });

  final String title;
  final String body;
  final BankInsightTone tone;
}

/// A payroll line Nómina still owes; a bank transfer may already have paid it.
class BankPayrollExpectation {
  BankPayrollExpectation({
    required this.voucherId,
    required this.voucherNumber,
    required this.periodLabel,
    required this.periodEnd,
    required this.lineId,
    required this.employeeName,
    required List<String> names,
    required this.amountClp,
    this.paymentMethod,
    this.paymentMethodId,
    this.status = 'draft',
    this.reconciliationVersion,
    this.payableFrom,
    this.employeeId,
  }) : names = List.unmodifiable(names);

  final String voucherId;
  final String voucherNumber;
  final String periodLabel;
  final BankCivilDate periodEnd;
  final String lineId;
  final String employeeName;
  final List<String> names;

  /// What Nómina still owes on the line (its balance, not its total).
  final int amountClp;
  final String? paymentMethod;
  final String? paymentMethodId;

  /// `draft`, `confirmed` or `partial`.
  final String status;
  final int? reconciliationVersion;

  /// The first day Nómina takes money as this week's salary (its operational
  /// close, Saturday for a Sunday close). Earlier money is an advance. An
  /// older catalog without it falls back to the period end.
  final BankCivilDate? payableFrom;
  final String? employeeId;

  bool get isDraft => status == 'draft';

  bool acceptsSalaryOn(BankCivilDate date) =>
      date.compareTo(payableFrom ?? periodEnd) >= 0;
}

/// A salary to pay through Nómina from a bank row.
class BankPayrollPaymentDraft {
  const BankPayrollPaymentDraft({
    required this.voucherId,
    required this.voucherNumber,
    required this.periodLabel,
    required this.lineId,
    required this.employeeName,
    required this.expectedAmountClp,
    required this.amountClp,
    required this.paymentMethodId,
    required this.confirmDraft,
    this.advances = const <BankPayrollAdvanceUse>[],
  });

  final String voucherId;
  final String voucherNumber;
  final String periodLabel;
  final String lineId;
  final String employeeName;

  /// The line's balance when the review was built; the server refuses to
  /// pay a line that changed since.
  final int expectedAmountClp;

  /// What this transfer pays of it.
  final int amountClp;
  final String paymentMethodId;

  /// The week is a draft and paying it confirms it first.
  final bool confirmDraft;

  /// Advances Nómina discounts from this salary in the same payment.
  final List<BankPayrollAdvanceUse> advances;

  int get advancesClp =>
      advances.fold<int>(0, (sum, item) => sum + item.amountClp);

  /// What Nómina still owes after this payment.
  int get owedAfterClp => expectedAmountClp - amountClp - advancesClp;
}

enum BankOpenInvoiceKind { sale, purchase }

class BankOpenInvoice {
  BankOpenInvoice({
    required this.kind,
    required this.invoiceId,
    required this.number,
    required this.date,
    required this.totalClp,
    required this.balanceClp,
    required this.status,
    this.counterpartyId,
    List<String> names = const <String>[],
  }) : names = List.unmodifiable(names);

  final BankOpenInvoiceKind kind;
  final String invoiceId;
  final String number;
  final BankCivilDate date;
  final int totalClp;
  final int balanceClp;
  final String status;
  final String? counterpartyId;
  final List<String> names;
}

/// How a counterparty was booked before: account, payment method and text.
class BankUsualBooking {
  const BankUsualBooking({
    required this.accountId,
    this.paymentMethodCode,
    this.uses = 0,
    this.lastDescription,
  });

  final String accountId;
  final String? paymentMethodCode;
  final int uses;
  final String? lastDescription;
}

class BankCounterpartyProfile {
  BankCounterpartyProfile({
    required this.kind,
    required this.displayName,
    this.id,
    List<String> names = const <String>[],
    this.purchaseCount = 0,
    List<BankUsualBooking> usual = const <BankUsualBooking>[],
  })  : names = List.unmodifiable(names),
        usual = List.unmodifiable(usual);

  final BankCounterpartyKind kind;
  final String? id;
  final String displayName;
  final List<String> names;

  /// Purchase invoices in the last 18 months: a goods supplier, whose
  /// transfers belong to Compras rather than to a loose expense.
  final int purchaseCount;
  final List<BankUsualBooking> usual;
}

/// A decision taken on an earlier statement, reused for the same counterparty.
class BankPriorDecision {
  const BankPriorDecision({
    required this.action,
    required this.direction,
    required this.description,
    this.counterparty,
    this.amountClp,
    this.accountId,
    this.paymentMethodId,
    this.supplierName,
    this.text,
    this.parts = const <BankPriorSplitPart>[],
  });

  final BankReconciliationActionKind action;
  final BankMovementDirection direction;
  final String description;
  final String? counterparty;
  final int? amountClp;
  final String? accountId;
  final String? paymentMethodId;
  final String? supplierName;
  final String? text;

  /// The parts of an earlier split, in the order they were entered.
  final List<BankPriorSplitPart> parts;
}

/// Everything the ERP knows that can explain a statement movement.
class BankReconciliationContext {
  BankReconciliationContext({
    List<BankReconciliationCandidate> candidates =
        const <BankReconciliationCandidate>[],
    List<BankPayrollExpectation> payrollLines =
        const <BankPayrollExpectation>[],
    List<BankOpenInvoice> openInvoices = const <BankOpenInvoice>[],
    List<BankCounterpartyProfile> parties = const <BankCounterpartyProfile>[],
    List<BankPriorDecision> decisions = const <BankPriorDecision>[],
    List<BankOpenAdvance> openAdvances = const <BankOpenAdvance>[],
    List<BankReconciledRow> reconciledRows = const <BankReconciledRow>[],
    List<BankReconciliationRule> rules = const <BankReconciliationRule>[],
  })  : candidates = List.unmodifiable(candidates),
        reconciledRows = List.unmodifiable(reconciledRows),
        rules = List.unmodifiable(rules),
        payrollLines = List.unmodifiable(payrollLines),
        openInvoices = List.unmodifiable(openInvoices),
        parties = List.unmodifiable(parties),
        decisions = List.unmodifiable(decisions),
        openAdvances = List.unmodifiable(openAdvances);

  final List<BankReconciliationCandidate> candidates;
  final List<BankPayrollExpectation> payrollLines;
  final List<BankOpenInvoice> openInvoices;
  final List<BankCounterpartyProfile> parties;
  final List<BankPriorDecision> decisions;

  /// Advances Nómina has not discounted from a salary yet.
  final List<BankOpenAdvance> openAdvances;

  /// Statement rows an earlier review of this account already settled.
  final List<BankReconciledRow> reconciledRows;

  /// What this company decided for statement lines by their words.
  final List<BankReconciliationRule> rules;

  BankReconciliationContext copyWith({
    List<BankReconciliationCandidate>? candidates,
    List<BankReconciliationRule>? rules,
  }) =>
      BankReconciliationContext(
        candidates: candidates ?? this.candidates,
        payrollLines: payrollLines,
        openInvoices: openInvoices,
        parties: parties,
        decisions: decisions,
        openAdvances: openAdvances,
        reconciledRows: reconciledRows,
        rules: rules ?? this.rules,
      );
}

/// What a company decided for the statement lines whose words contain
/// [pattern] ("youtu" → 3103 Retiros de socio): a journal or a paid expense
/// on [accountId]. Proposed as a safe suggestion.
class BankReconciliationRule {
  const BankReconciliationRule({
    required this.ruleId,
    required this.pattern,
    required this.direction,
    required this.action,
    required this.accountId,
    required this.description,
  });

  final String ruleId;

  /// The bank's words without its channel words, lowercase, unaccented.
  final String pattern;
  final BankMovementDirection direction;

  /// [BankReconciliationActionKind.classifyAccount] or
  /// [BankReconciliationActionKind.createExpense].
  final BankReconciliationActionKind action;
  final String accountId;
  final String description;
}

/// A statement row a review of the account already decided.
class BankReconciledRow {
  BankReconciledRow({
    required this.importId,
    required this.fileSha256,
    required this.sourceRowId,
    required this.bookingDate,
    required this.direction,
    required this.amountClp,
    this.balanceClp,
    required this.disposition,
    required this.action,
    this.settledElsewhere = false,
    this.description,
    this.mailed = false,
    this.note,
    this.decidedOn,
    List<String> labels = const <String>[],
  }) : labels = List.unmodifiable(labels);

  final String importId;
  final String fileSha256;
  final String sourceRowId;
  final BankCivilDate? bookingDate;
  final BankMovementDirection direction;
  final int? amountClp;
  final int? balanceClp;
  final BankReconciliationDisposition disposition;
  final String action;

  /// Dismissed because an overlapping statement had settled it.
  final bool settledElsewhere;

  /// What the bank printed.
  final String? description;

  /// Its statement came by mail: one of the account's consecutive pages.
  final bool mailed;
  final String? note;
  final BankCivilDate? decidedOn;

  /// The ERP operations the row explains.
  final List<String> labels;
}

/// An advance Nómina paid a worker and still has to discount.
class BankOpenAdvance {
  const BankOpenAdvance({
    required this.advanceId,
    required this.employeeId,
    required this.availableClp,
    required this.paidOn,
    this.paymentMethodCode,
  });

  final String advanceId;
  final String employeeId;
  final int availableClp;
  final BankCivilDate paidOn;
  final String? paymentMethodCode;

  bool get isCash => paymentMethodCode == 'cash';
}

/// Part of an advance a salary payment discounts.
class BankPayrollAdvanceUse {
  const BankPayrollAdvanceUse({
    required this.advance,
    required this.amountClp,
  });

  final BankOpenAdvance advance;
  final int amountClp;
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
