// The exam of the bank's criterion over the movements a person already
// decided. It only reads a file of facts and prints; it posts nothing.
//
// The facts are the company's real books: they go to a private folder, never
// into the repository, a test or another model.
//
//   bash scripts/db/query.sh production --file tool/bank_engine/exam_facts.sql \
//     --format json --max-rows 0 > <private folder>/facts.json
//   dart run tool/bank_engine/exam.dart <private folder>/facts.json replay
//   dart run tool/bank_engine/exam.dart <private folder>/facts.json hidden
//   dart run tool/bank_engine/exam.dart <private folder>/facts.json forget
//   dart run tool/bank_engine/exam.dart <private folder>/facts.json notices
//   dart run tool/bank_engine/exam.dart <private folder>/facts.json confirmed
//
// replay: every day, with only what was registered by then, what would it
//   close, and is it what the person decided?
// hidden: take away the operation that is the right answer. Anything the
//   engine closes with instead is a mistake.
// forget: the replay after losing 20, 40 and 60 % of the operations at random,
//   as when the shop has not written them down yet.
// notices: is the sale a person chose ever ruled out by a bank notice? And how
//   many of the others with its amount are? The first has to be zero.
// confirmed: the replay as if somebody had confirmed each notice from the
//   phone, in the evening, with the sale they later chose. What a person
//   already answered should not be asked again: it also says how many are.
//
// A criterion that passes the first one can fail the other two: the first
// version did (2026-12-20). What matters is `different`, not `open`, and each
// one is read with the note the person left. On 2026-12-20 the only ones were
// seven card deposits of August and September that a person had excluded for
// lack of an exact group of sales; in December the books took them from the
// card account, as the engine would.
import 'dart:convert';
import 'dart:io';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_autopilot.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_catalog_codec.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_repeats.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_transfer_notices.dart';

typedef _Json = Map<String, dynamic>;

BankCivilDate? _day(Object? value) {
  final at = DateTime.tryParse('${value ?? ''}');
  return at == null ? null : BankCivilDate(at.year, at.month, at.day);
}

DateTime? _at(Object? value) => value == null ? null : DateTime.parse('$value');

BankMovementDirection _direction(Object? value) => switch (value) {
      'debit' => BankMovementDirection.debit,
      'credit' => BankMovementDirection.credit,
      _ => BankMovementDirection.unknown,
    };

String _key(BankReconciliationCandidate candidate) {
  final kind = switch (candidate.targetKind) {
    BankReconciliationTargetKind.salesPayment => 'sales_payment',
    BankReconciliationTargetKind.purchasePayment => 'purchase_payment',
    BankReconciliationTargetKind.expensePayment => 'expense_payment',
    BankReconciliationTargetKind.expense => 'expense',
    BankReconciliationTargetKind.journalEntry => 'journal_entry',
  };
  return '$kind:${candidate.targetId}';
}

class _Row {
  _Row(this.json, this.movement, this.arrived);

  final _Json json;
  final BankStatementMovement movement;
  final DateTime arrived;

  String get id => json['id'] as String;
  String? get action => json['action'] as String?;
  List<_Json> get allocations =>
      (json['allocations'] as List? ?? const []).cast<_Json>();
  Set<String> get targets =>
      {for (final a in allocations) '${a['kind']}:${a['id']}'};

  String? get accountId {
    final snapshot = json['snapshot'] as Map?;
    return (snapshot?['counterpart_account_id'] ?? snapshot?['account_id'])
        as String?;
  }

  DateTime? get decidedAt =>
      json['disposition'] == null || json['disposition'] == 'pending'
          ? null
          : _at(json['decided_at']);
  bool decidedBy(DateTime at) => decidedAt != null && !decidedAt!.isAfter(at);
}

class _Operation {
  _Operation(this.json, this.candidate, this.created, this.deleted);

  final _Json json;
  final BankReconciliationCandidate candidate;
  final DateTime created;
  final DateTime? deleted;

  bool knownAt(DateTime at) =>
      !created.isAfter(at) && (deleted == null || deleted!.isAfter(at));
}

/// One closing of the engine and the movement it closed.
typedef _Closing = ({_Row row, BankAutopilotDecision decision, DateTime at});

class _Exam {
  _Exam(_Json facts) : clearing = (facts['clearing'] as List).cast<_Json>() {
    const codec = BankReconciliationCatalogCodec();
    final mails = [for (final at in facts['mails'] as List) DateTime.parse(at)]
      ..sort();
    for (final json in (facts['rows'] as List).cast<_Json>()) {
      final movement = _movement(json);
      // Uploaded by hand: it could have been known with the next mail.
      final arrived = _at(json['mail_at']) ??
          mails.firstWhere(
              (m) => m.isAfter(movement.bookingDate!.addDays(1).utcDate),
              orElse: () => DateTime.parse(json['import_at'] as String));
      final row = _Row(json, movement, arrived);
      statements.putIfAbsent(json['import_id'] as String, () => []).add(row);
      // The same movement in another statement is not a second one.
      if ((json['snapshot'] as Map?)?['settled_elsewhere'] != true) {
        rows.add(row);
      }
    }

    final catalog = (facts['operations'] as List).cast<_Json>();
    final payments = {
      for (final o in catalog)
        if (o['target_kind'] != 'journal_entry') o['target_id']
    };
    for (final json in catalog) {
      // What the reconciliation itself created was not there to be found, and
      // the entry of a payment is that payment.
      if (json['generated'] == true) continue;
      if (json['target_kind'] == 'journal_entry' &&
          (const {
                'sales_payments',
                'purchase_payments',
                'expense_payments',
                'payment_terminal_settlements'
              }.contains(json['source_module']) ||
              payments.contains(json['source_reference']))) {
        continue;
      }
      final candidate =
          codec.candidate({...json, 'noted_at': json['created_at']});
      if (candidate == null) continue;
      operations.add(_Operation(json, candidate,
          DateTime.parse(json['created_at']), _at(json['deleted_at'])));
    }

    final since = facts['clearing_since'] as Map? ?? const {};
    final profiles = {for (final p in facts['terminals'] as List) p['id']: p};
    for (final term in facts['terms'] as List) {
      final profile = profiles[term['terminal_profile_id']];
      if (term['method_active'] == false || profile == null) continue;
      final account = profile['clearing_account_id'];
      terminals.add(BankTerminalMatchPolicy(
        profileId: term['terminal_profile_id'],
        providerCode: profile['provider_code'],
        providerName: profile['provider_name'],
        terminalName: profile['terminal_name'],
        descriptorPatterns: [
          for (final p in profile['descriptor_patterns'] as List) '$p'
        ],
        paymentMethodCode: term['method_code'],
        instrument: codec.instrument(term['instrument']),
        commissionRateBps: term['commission_rate_bps'],
        commissionVatBps: term['commission_vat_bps'],
        settlementBusinessDays: term['settlement_business_days'],
        bookingGraceBusinessDays: term['booking_grace_business_days'],
        amountToleranceClp: term['amount_tolerance_clp'],
        effectiveFrom: _day(term['effective_from'])!,
        effectiveTo: _day(term['effective_to']),
        clearingAccountId: account,
        clearingSince: _day(since[account]),
      ));
    }
    for (final rule in facts['rules'] as List? ?? const []) {
      rules.add((
        BankReconciliationRule(
          ruleId: rule['id'],
          pattern: rule['pattern'],
          direction: _direction(rule['direction']),
          action: rule['action'] == 'create_expense'
              ? BankReconciliationActionKind.createExpense
              : BankReconciliationActionKind.classifyAccount,
          accountId: rule['account_id'],
          description: rule['description'],
        ),
        DateTime.parse(rule['created_at']),
      ));
    }
    notices.addAll((facts['notices'] as List? ?? const [])
        .cast<_Json>()
        .map(codec.notice)
        .nonNulls);
    end = DateTime.parse(facts['read_at'] as String);
  }

  /// Each notice with the payment its movement was reconciled with, noted
  /// five hours after the notice came: by then nothing else ties the two.
  List<_Row> confirm({bool telling = true}) {
    final confirmed = <_Row>[];
    final used = <String>{};
    for (final row in rows) {
      final target = row.targets.length == 1 ? row.targets.single : '';
      final sale = operations.indexWhere((o) => _key(o.candidate) == target);
      if (row.action != 'associate_existing' ||
          sale < 0 ||
          !target.startsWith('sales_payment:')) {
        continue;
      }
      final index = notices.indexWhere((notice) =>
          !used.contains(notice.id) &&
          BankTransferNotices.announces(notice, row.movement));
      if (index < 0) continue;
      final notice = notices[index];
      used.add(notice.id);
      confirmed.add(row);
      if (telling) {
        notices[index] = BankTransferNotice(
          id: notice.id,
          amountClp: notice.amountClp,
          receivedAt: notice.receivedAt,
          bankDay: notice.bankDay,
          payer: notice.payer,
          paymentId: operations[sale].candidate.targetId,
        );
      }
      final noted = notice.receivedAt.add(const Duration(hours: 5));
      final json = {
        ...operations[sale].json,
        'occurred_on': notice.receivedAt.toIso8601String().substring(0, 10),
        'noted_at': noted.toIso8601String(),
      };
      operations[sale] = _Operation(
          json,
          const BankReconciliationCatalogCodec().candidate(json)!,
          noted,
          operations[sale].deleted);
    }
    return confirmed;
  }

  static const _engine = BankAutopilot();

  /// The server closes the movements of these days. The open ones before
  /// them still compete: without those, the younger of two equal amounts
  /// looked like the only one on its last day. An operation is looked for up
  /// to 45 days back, and whoever else may own it, around the operation.
  static const _window = Duration(days: 120);
  static const _rivals = Duration(days: 45 + BankAutopilot.twinDays);

  final rows = <_Row>[];
  final statements = <String, List<_Row>>{};
  final operations = <_Operation>[];
  final terminals = <BankTerminalMatchPolicy>[];
  final rules = <(BankReconciliationRule, DateTime)>[];
  final notices = <BankTransferNotice>[];
  final List<_Json> clearing;
  late final DateTime end;

  static BankStatementMovement _movement(_Json json) => BankStatementMovement(
        sourceRowId: json['id'],
        ordinal: json['ordinal'],
        bookingDate: _day(json['booking_date']),
        description: json['description'],
        normalizedDescription: json['normalized_description'],
        counterpartyObserved: json['counterparty_observed'],
        documentNumber: json['document_number'],
        direction: _direction(json['direction']),
        amountClp: (json['amount'] as num?)?.round(),
        balanceClp: (json['balance'] as num?)?.round(),
        warningCodes: [
          for (final c in json['warning_codes'] as List? ?? const []) '$c'
        ],
        sourcePage: json['source_page'],
        sourceLineStart: json['source_line_start'],
        sourceLineEnd: json['source_line_end'],
      );

  /// The operations of the dates the open rows can look at, with the notices
  /// that had come by then.
  List<BankReconciliationCandidate> _known(
      DateTime at,
      List<_Row> open,
      Set<String> taken,
      List<BankReconciledRow> settled,
      bool Function(_Operation) keeps) {
    final days = [for (final row in open) row.movement.bookingDate!]..sort();
    final from = days.first.addDays(-45), to = days.last.addDays(10);
    return BankTransferNotices.tie(
      [
        for (final operation in operations)
          if (operation.knownAt(at) &&
              keeps(operation) &&
              !taken.contains(_key(operation.candidate)) &&
              operation.candidate.occurredOn.compareTo(from) >= 0 &&
              operation.candidate.occurredOn.compareTo(to) <= 0)
            operation.candidate
      ],
      notices: [
        for (final notice in notices)
          if (!notice.receivedAt.isAfter(at)) notice
      ],
      settled: settled,
    );
  }

  BankReconciledRow _done(_Row row) => BankReconciledRow(
        importId: row.json['import_id'],
        fileSha256: '${row.json['sha']}',
        sourceRowId: row.id,
        bookingDate: row.movement.bookingDate,
        direction: row.movement.direction,
        amountClp: row.movement.amountClp,
        disposition: BankReconciliationDisposition.reconciled,
        action: 'associate_existing',
        description: row.movement.description,
      );

  /// Every day and on every arrival, knowing only what was there. [lost]
  /// is the share of the operations nobody has written down.
  (List<_Closing>, Map<String, String>) replay(
      {int lost = 0, int seed = 0, int days = 1}) {
    bool kept(_Operation operation) {
      if (lost == 0) return true;
      var hash = seed * 7919 + 17;
      for (final unit in operation.candidate.targetId.codeUnits) {
        hash = (hash * 31 + unit) & 0x7fffffff;
      }
      return hash % 100 >= lost;
    }

    const pause = Duration(minutes: 10);
    final moments = {for (final row in rows) row.arrived.add(pause)};
    final first =
        rows.map((row) => row.arrived).reduce((a, b) => a.isBefore(b) ? a : b);
    for (var at = first; at.isBefore(end); at = at.add(Duration(days: days))) {
      moments.add(at.add(pause));
    }
    final closed = <String, _Closing>{};
    final taken = <String>{};
    final doubts = <String, String>{};
    for (final at in moments.where((m) => m.isBefore(end)).toList()..sort()) {
      final since = at.subtract(_window);
      final waiting = [
        for (final row in rows)
          if (!row.arrived.isAfter(at) &&
              !row.movement.bookingDate!.utcDate
                  .isBefore(since.subtract(_rivals)) &&
              !closed.containsKey(row.id) &&
              !row.decidedBy(at))
            row
      ];
      final beyond = {
        for (final row in waiting)
          if (row.movement.bookingDate!.utcDate.isBefore(since)) row.id
      };
      final open = [
        for (final row in waiting)
          if (!beyond.contains(row.id)) row
      ];
      if (open.isEmpty) continue;
      final settled = [
        for (final row in rows)
          if (row.decidedBy(at) || closed.containsKey(row.id)) _done(row)
      ];
      final cards = <String, List<BankClearingDay>>{};
      for (final day in clearing) {
        if (DateTime.parse(day['created_at']).isAfter(at) ||
            const {'bank_reconciliation', 'payment_terminal_settlements'}
                .contains(day['source'])) {
          continue;
        }
        cards.putIfAbsent(day['account_id'], () => []).add(BankClearingDay(
            on: _day(day['on'])!,
            debitClp: (day['debit'] as num).round(),
            creditClp: (day['credit'] as num).round()));
      }
      final decisions = <BankPriorDecision>[
        for (final row in rows)
          if (row.decidedBy(at) &&
              const {'post_journal', 'create_expense'}.contains(row.action))
            BankPriorDecision(
                action: BankReconciliationActionKind.classifyAccount,
                direction: row.movement.direction,
                description: row.movement.description,
                amountClp: row.movement.amountClp,
                accountId: row.accountId),
      ];
      for (final (:row, :decision, at: _) in closed.values) {
        if (decision.close == BankAutopilotClose.cardDeposit) {
          cards.putIfAbsent(decision.accountId!, () => []).add(BankClearingDay(
              on: row.movement.bookingDate!,
              creditClp: row.movement.amountClp!));
        } else if (decision.close == BankAutopilotClose.rule) {
          decisions.add(BankPriorDecision(
              action: BankReconciliationActionKind.classifyAccount,
              direction: row.movement.direction,
              description: row.movement.description,
              amountClp: row.movement.amountClp,
              accountId: decision.accountId ?? decision.rule?.accountId));
        }
      }
      final result = _engine.decide(
        movements: [for (final row in waiting) row.movement],
        heldByPerson: beyond,
        terminals: terminals,
        clearing: cards,
        gaps: BankStatementGap.between([
          for (final statement in statements.values)
            if (!statement.first.arrived.isAfter(at))
              [for (final row in statement) row.movement]
        ]),
        context: BankReconciliationContext(
          candidates: _known(
              at,
              waiting,
              {
                ...taken,
                for (final row in rows)
                  if (row.decidedBy(at)) ...row.targets
              },
              settled,
              kept),
          rules: [
            for (final (rule, created) in rules)
              if (!created.isAfter(at)) rule
          ],
          decisions: decisions,
          reconciledRows: settled,
        ),
      );
      for (final row in open) {
        final decision = result[row.id]!;
        if (!decision.closes) {
          doubts[row.id] = decision.doubt!.name;
          continue;
        }
        closed[row.id] = (row: row, decision: decision, at: at);
        doubts.remove(row.id);
        for (final a in decision.proposal?.allocations ??
            const <BankReconciliationAllocationDraft>[]) {
          taken.add(_key(a.candidate));
        }
      }
    }
    return (closed.values.toList(), doubts);
  }

  /// The right operation is missing. Whatever closes the row is wrong.
  (int, List<_Closing>) hidden() {
    var cases = 0;
    final wrong = <_Closing>[];
    for (final wait in const [0, 7, 30]) {
      for (final row in rows) {
        if (row.targets.length != 1 || row.action != 'associate_existing') {
          continue;
        }
        final at = row.arrived.add(Duration(days: wait, minutes: 10));
        if (at.isAfter(end)) continue;
        // What arrived in the last weeks is still open and competes.
        final open = [
          for (final other in rows)
            if (!other.arrived.isAfter(at) &&
                at.difference(other.arrived).inDays <= 45)
              other
        ];
        if (!open.contains(row)) continue;
        final done = [
          for (final other in rows)
            if (!other.arrived.isAfter(at) && !open.contains(other)) other
        ];
        cases++;
        final settled = [for (final other in done) _done(other)];
        final decision = _engine.decide(
          movements: [for (final other in open) other.movement],
          terminals: terminals,
          clearing: {
            for (final terminal in terminals)
              if (terminal.clearingAccountId != null)
                terminal.clearingAccountId!: const <BankClearingDay>[]
          },
          context: BankReconciliationContext(
            candidates: _known(
                at,
                open,
                {for (final other in done) ...other.targets, ...row.targets},
                settled,
                (_) => true),
            rules: [
              for (final (rule, created) in rules)
                if (!created.isAfter(at)) rule
            ],
            reconciledRows: settled,
          ),
        )[row.id]!;
        if (decision.closes) wrong.add((row: row, decision: decision, at: at));
      }
    }
    return (cases, wrong);
  }

  /// Each sale a person or the engine gave to a movement, looked at when the
  /// two were known and nothing around them was decided.
  ({int pairs, int noticed, List<_Row> wrong, int others, int ruledOut})
      ruledOut() {
    var pairs = 0, noticed = 0, others = 0, ruledOut = 0;
    final wrong = <_Row>[];
    for (final row in rows) {
      if (row.targets.length != 1 || row.action != 'associate_existing') {
        continue;
      }
      final own = operations
          .where((o) => _key(o.candidate) == row.targets.single)
          .firstOrNull;
      if (own == null ||
          own.candidate.targetKind !=
              BankReconciliationTargetKind.salesPayment) {
        continue;
      }
      final at = own.created.isAfter(row.arrived) ? own.created : row.arrived;
      final done = [
        for (final other in rows)
          if (other.id != row.id && other.decidedBy(at)) other
      ];
      final sales = _known(
          at.add(const Duration(days: 1)),
          [row],
          {for (final other in done) ...other.targets},
          [for (final other in done) _done(other)],
          (_) => true);
      pairs++;
      for (final sale in sales) {
        if (sale.amountClp != row.movement.amountClp ||
            sale.direction != row.movement.direction) {
          continue;
        }
        final allowed = BankTransferNotices.allow(row.movement, sale);
        if (_key(sale) == row.targets.single) {
          if (sale.notices.isNotEmpty) noticed++;
          if (!allowed) wrong.add(row);
        } else {
          others++;
          if (!allowed) ruledOut++;
        }
      }
    }
    return (
      pairs: pairs,
      noticed: noticed,
      wrong: wrong,
      others: others,
      ruledOut: ruledOut
    );
  }
}

/// Null when it is what the person decided.
String? _difference(_Closing closing) {
  final (:row, :decision, at: _) = closing;
  if (row.action == null || row.action == 'pending') return 'unanswered';
  switch (decision.close!) {
    case BankAutopilotClose.operation:
      final chosen = {
        for (final a in decision.proposal!.allocations) _key(a.candidate)
      };
      return row.action == 'associate_existing' &&
              chosen.length == row.targets.length &&
              chosen.containsAll(row.targets)
          ? null
          : 'different: ${row.action}';
    case BankAutopilotClose.cardDeposit:
      // The person claimed a group of sales; the entry is the same.
      final grouped = row.action == 'associate_existing' &&
          row.allocations.first['match'] == 'processor_estimate';
      return grouped ||
              row.action == 'post_journal' &&
                  row.accountId == decision.accountId
          ? null
          : 'different: ${row.action}';
    case BankAutopilotClose.rule:
      return row.accountId == (decision.accountId ?? decision.rule?.accountId)
          ? null
          : 'different: ${row.action}';
  }
}

String _line(_Closing closing) =>
    '    ${closing.row.movement.bookingDate} · ${closing.row.movement.amountClp}'
    ' · ${closing.at.toIso8601String().substring(0, 16)}'
    ' · ${closing.decision.close!.name} · ${closing.decision.evidence}';

Map<String, int> _counts(Iterable<String> values) {
  final counts = <String, int>{};
  for (final value in values) {
    counts.update(value, (n) => n + 1, ifAbsent: () => 1);
  }
  return counts;
}

void _report(String title, List<_Closing> closings, int total) {
  stdout.writeln('$title: closes ${closings.length} of $total');
  final counts = <String, int>{};
  final different = <_Closing>[];
  for (final closing in closings) {
    final difference = _difference(closing);
    counts.update('${closing.decision.close!.name} · ${difference ?? 'equal'}',
        (n) => n + 1,
        ifAbsent: () => 1);
    if (difference?.startsWith('different') ?? false) different.add(closing);
  }
  for (final entry in counts.entries) {
    stdout.writeln('  ${entry.value} ${entry.key}');
  }
  for (final closing in different) {
    stdout.writeln(_line(closing));
    final note = closing.row.json['note'];
    if (note != null) stdout.writeln('      $note');
  }
}

void main(List<String> arguments) {
  if (arguments.length < 2 ||
      !const {'replay', 'hidden', 'forget', 'notices', 'confirmed'}
          .contains(arguments[1])) {
    stderr.writeln('exam.dart <facts.json> replay [days]|hidden|forget|notices|'
        'confirmed');
    exitCode = 64;
    return;
  }
  final raw = jsonDecode(File(arguments.first).readAsStringSync());
  final exam = _Exam((raw is List ? raw.single['facts'] : raw['facts'] ?? raw)
      as Map<String, dynamic>);
  switch (arguments[1]) {
    case 'replay':
      final days = int.parse(arguments.elementAtOrNull(2) ?? '1');
      final (closings, open) = exam.replay(days: days);
      _report('replay', closings, exam.rows.length);
      stdout.writeln('  open: ${_counts(open.values)}');
    case 'confirmed':
      final confirmed =
          exam.confirm(telling: arguments.elementAtOrNull(2) != 'untold');
      final (closings, open) = exam.replay();
      _report('confirmed', closings, exam.rows.length);
      final closed = {for (final closing in closings) closing.row.id};
      stdout.writeln('  of the ${confirmed.length} confirmed, '
          '${confirmed.where((row) => closed.contains(row.id)).length} closed; '
          'asked: ${_counts([
            for (final row in confirmed)
              if (!closed.contains(row.id)) open[row.id] ?? 'answered before'
          ])}');
    case 'hidden':
      final (cases, wrong) = exam.hidden();
      stdout.writeln('hidden: $cases cases, ${wrong.length} different');
      wrong.map(_line).forEach(stdout.writeln);
    case 'notices':
      final result = exam.ruledOut();
      stdout.writeln('notices: ${result.pairs} sales in the statement, '
          '${result.noticed} with their notice, '
          '${result.wrong.length} ruled out by mistake; '
          '${result.ruledOut} of the ${result.others} others with the same '
          'amount ruled out');
      for (final row in result.wrong) {
        stdout.writeln('    ${row.movement.bookingDate}');
      }
    case 'forget':
      for (final lost in const [20, 40, 60]) {
        for (final seed in const [1, 2, 3]) {
          final (closings, _) = exam.replay(lost: lost, seed: seed, days: 7);
          _report('forget $lost % · $seed', closings, exam.rows.length);
        }
      }
  }
}
