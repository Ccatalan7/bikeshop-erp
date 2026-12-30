import '../models/bank_reconciliation_models.dart';
import 'bank_autopilot.dart';
import 'bank_reconciliation_catalog_codec.dart';
import 'bank_statement_account.dart';
import 'bank_statement_codec.dart';
import 'bank_statement_repeats.dart';
import 'bank_transfer_notices.dart';

/// What the review needs of one statement, read from its file or rebuilt
/// from the rows an earlier import saved.
class BankStatementEvidence {
  const BankStatementEvidence({
    required this.fileSha256,
    required this.filename,
    required this.sourceType,
    required this.account,
    required this.movements,
    required this.firstDate,
    required this.lastDate,
    this.mailMessageId,
    this.periodFrom,
    this.periodTo,
    this.warnings = const <String>[],
    this.openingBalanceClp,
    this.closingBalanceClp,
  });

  final String fileSha256;
  final String filename;
  final String sourceType;
  final BankStatementAccount account;
  final List<BankStatementMovement> movements;
  final BankCivilDate? firstDate;
  final BankCivilDate? lastDate;
  final String? mailMessageId;
  final BankCivilDate? periodFrom;
  final BankCivilDate? periodTo;
  final List<String> warnings;
  final int? openingBalanceClp;
  final int? closingBalanceClp;
}

/// An immutable snapshot from the account-level facts RPC. The persisted
/// identity survives opening one file alone or alongside other statements.
class BankReviewFacts {
  BankReviewFacts({
    required this.context,
    this.terminals = const [],
    this.options,
    this.clearing = const {},
    this.gaps = const [],
    this.held = const {},
    this.undone = const {},
    this.statements = const [],
    this.rowIds = const {},
    this.fromDate,
    this.asOf,
  });

  final BankReconciliationContext context;
  final List<BankTerminalMatchPolicy> terminals;
  final BankReconciliationWorkspaceOptions? options;
  final Map<String, List<BankClearingDay>> clearing;
  final List<BankStatementGap> gaps;
  final Set<String> held;

  /// Undo prevents any new automatic choice, but still asks a person.
  final Set<String> undone;
  final List<BankStatementEvidence> statements;
  final Map<String, String> rowIds;
  final BankCivilDate? fromDate;
  final BankCivilDate? asOf;

  static String key(String sha, BankStatementMovement movement) =>
      '$sha:${movement.persistedRowId}';

  factory BankReviewFacts.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> rows(String field) => [
          for (final row in (json[field] as List? ?? const []))
            Map<String, dynamic>.from(row as Map),
        ];
    int money(Object? value) {
      final parsed = num.parse(value.toString());
      if (parsed != parsed.round()) throw const FormatException();
      return parsed.toInt();
    }

    final catalog = json['catalog'] as Map;
    const codec = BankReconciliationCatalogCodec();
    final context = codec.context(catalog);
    // Silently dropping an undecodable rival could manufacture uniqueness.
    if (context.candidates.length != (catalog['candidates'] as List).length) {
      throw const FormatException('invalid_candidates');
    }
    final held = <String>{
      for (final key in (json['held'] as List? ?? const [])) key as String
    };
    final undone = <String>{};
    final groups = <String, List<BankStatementMovement>>{};
    final ids = <String, String>{};
    final mail = <String>{};
    for (final row in rows('rows')) {
      final sha = row['file_sha256'] as String;
      final m = BankStatementCodec.movementFromRow(row);
      final source = key(sha, m);
      if (ids.containsKey(source)) {
        throw const FormatException('duplicate_source');
      }
      ids[source] = (row['id'] ?? row['row_id']) as String;
      if (row['undone'] == true) undone.add(source);
      if (row['held_by_person'] == true || undone.contains(source)) {
        held.add(source);
      }
      if (row['mailed'] == true) mail.add(sha);
      groups.putIfAbsent(sha, () => []).add(m);
    }
    final clearing = <String, List<BankClearingDay>>{};
    for (final day in rows('clearing')) {
      clearing.putIfAbsent(day['account_id'] as String, () => []).add(
          BankClearingDay(
              on: _civilDate(day['on'])!,
              debitClp: money(day['debit'] ?? 0),
              creditClp: money(day['credit'] ?? 0)));
    }
    return BankReviewFacts(
      context: context.copyWith(
        rules: rows('rules').map(ruleFromRow).toList(),
        candidates: BankTransferNotices.tie(
          context.candidates,
          notices: rows('notices').map(codec.notice).nonNulls.toList(),
          settled: context.reconciledRows,
        ),
      ),
      held: held,
      undone: undone,
      rowIds: ids,
      clearing: clearing,
      asOf: _civilDate(json['as_of']),
      fromDate: _civilDate(json['from_date']),
      statements: [
        for (final entry in groups.entries)
          BankStatementEvidence(
            fileSha256: entry.key,
            filename: 'cartola.pdf',
            sourceType: 'pdf_text',
            account: const BankStatementAccount(),
            firstDate: null,
            lastDate: null,
            movements: entry.value
              ..sort((a, b) => a.ordinal.compareTo(b.ordinal)),
            mailMessageId: mail.contains(entry.key) ? 'mailed' : null,
          )
      ],
      gaps: [
        for (final gap in rows('gaps'))
          BankStatementGap(
              after: _civilDate(gap['after'])!,
              before: _civilDate(gap['before'])!,
              closingClp: money(gap['closing'] ?? 0),
              openingClp: money(gap['opening'] ?? 0))
      ],
      terminals: rows('terminals').map(terminal).toList(),
      options: workspace(json['erp_account_id'] as String, rows('accounts'),
          rows('payment_methods'), rows('suppliers')),
    );
  }

  static BankReconciliationWorkspaceOptions workspace(
      String erpAccountId,
      Iterable<Map> accountRows,
      Iterable<Map> methodRows,
      Iterable<Map> supplierRows) {
    final accounts = <BankReconciliationLedgerAccountOption>[];
    for (final raw in accountRows) {
      final row = Map<String, dynamic>.from(raw);
      final id = row['id']?.toString().trim() ?? '';
      final code = row['code']?.toString().trim() ?? '';
      final name = row['name']?.toString().trim() ?? '';
      final type = row['type']?.toString().trim() ?? '';
      if (id.isEmpty || id == erpAccountId || code.isEmpty || name.isEmpty) {
        continue;
      }
      accounts.add(
        BankReconciliationLedgerAccountOption(
          accountId: id,
          code: code,
          name: name,
          type: type,
          category: row['category']?.toString(),
        ),
      );
    }

    final methods = <BankReconciliationPaymentMethodOption>[];
    for (final raw in methodRows) {
      final row = Map<String, dynamic>.from(raw);
      final id = row['id']?.toString().trim() ?? '';
      final code = row['code']?.toString().trim() ?? '';
      final name = row['name']?.toString().trim() ?? '';
      final accountId = row['account_id']?.toString().trim() ?? '';
      if (id.isEmpty || code.isEmpty || name.isEmpty || accountId.isEmpty) {
        continue;
      }
      methods.add(
        BankReconciliationPaymentMethodOption(
          paymentMethodId: id,
          code: code,
          name: name,
          accountId: accountId,
        ),
      );
    }
    return BankReconciliationWorkspaceOptions(
      accounts: accounts,
      paymentMethods: methods,
      suppliers: <BankReconciliationSupplierOption>[
        for (final raw in supplierRows)
          if ((raw['id']?.toString().trim() ?? '').isNotEmpty &&
              (raw['name']?.toString().trim() ?? '').isNotEmpty)
            BankReconciliationSupplierOption(
              supplierId: raw['id'].toString().trim(),
              name: raw['name'].toString().trim(),
            ),
      ],
    );
  }

  static BankTerminalMatchPolicy terminal(Map<String, dynamic> term) {
    final code = term['payment_method_code'] as String;
    final effectiveFrom = _civilDate(term['effective_from'])!;
    return BankTerminalMatchPolicy(
      profileId: term['profile_id'].toString(),
      providerCode: term['provider_code']?.toString() ?? 'other',
      providerName: term['provider_name']?.toString() ?? 'Proveedor',
      terminalName: term['terminal_name']?.toString() ?? 'Terminal',
      descriptorPatterns: (term['descriptor_patterns'] as List? ?? const [])
          .map((item) => item.toString())
          .toList(growable: false),
      paymentMethodCode: code,
      instrument: _instrument(term['instrument']),
      commissionRateBps: (term['commission_rate_bps'] as num?)?.toInt() ?? 0,
      commissionVatBps: (term['commission_vat_bps'] as num?)?.toInt() ?? 0,
      settlementBusinessDays:
          (term['settlement_business_days'] as num?)?.toInt() ?? 0,
      bookingGraceBusinessDays:
          (term['booking_grace_business_days'] as num?)?.toInt() ?? 0,
      amountToleranceClp: (term['amount_tolerance_clp'] as num?)?.toInt() ?? 0,
      effectiveFrom: effectiveFrom,
      effectiveTo: _civilDate(term['effective_to']),
      clearingAccountId: term['clearing_account_id']?.toString(),
      clearingSince: _civilDate(term['clearing_since']),
    );
  }

  static BankPaymentInstrument _instrument(Object? value) =>
      switch (value?.toString()) {
        'debit' => BankPaymentInstrument.debit,
        'credit' => BankPaymentInstrument.credit,
        'prepaid' => BankPaymentInstrument.prepaid,
        _ => BankPaymentInstrument.unknown,
      };

  static BankCivilDate? _civilDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? null : BankCivilDate.fromDateTime(parsed);
  }

  static BankReconciliationRule ruleFromRow(Map<String, dynamic> row) =>
      BankReconciliationRule(
        ruleId: (row['id'] ?? row['rule_id']).toString(),
        pattern: row['pattern'].toString(),
        direction: row['direction'] == 'credit'
            ? BankMovementDirection.credit
            : BankMovementDirection.debit,
        action: row['action'] == 'create_expense'
            ? BankReconciliationActionKind.createExpense
            : BankReconciliationActionKind.classifyAccount,
        accountId: row['account_id'].toString(),
        description: row['description'].toString(),
      );
}
