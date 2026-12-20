import '../models/bank_reconciliation_models.dart';
import 'bank_autopilot.dart';
import 'bank_reconciliation_advisor.dart';
import 'bank_reconciliation_matcher.dart';
import 'bank_reconciliation_third_party.dart';
import 'bank_review_facts.dart';
import 'bank_statement_account.dart';
import 'bank_statement_codec.dart';
import 'bank_statement_repeats.dart';

class BankReview {
  const BankReview(this.draft, this.decisions);

  final BankReconciliationPreparedDraft draft;
  final Map<String, BankAutopilotDecision> decisions;
}

/// Both callers use the same ranking, decisions, suggestions and payloads.
/// The app can display one file while the other open rows keep competing.
class BankReconciliationEngine {
  const BankReconciliationEngine({
    BankReconciliationMatcher matcher = const BankReconciliationMatcher(),
    BankReconciliationAdvisor advisor = const BankReconciliationAdvisor(),
  })  : _matcher = matcher,
        _advisor = advisor;

  final BankReconciliationMatcher _matcher;
  final BankReconciliationAdvisor _advisor;

  BankReview review({
    required List<BankStatementEvidence> statements,
    required BankReviewFacts facts,
    List<String> unread = const [],
    List<BankStatementGap> additionalGaps = const [],
    bool forQuestions = false,
  }) {
    final context = facts.context;
    final options = facts.options;
    final terminalPolicies = facts.terminals;
    final gaps = [...facts.gaps, ...additionalGaps];
    if (statements.isEmpty) throw const FormatException('missing_statements');
    if (BankStatementAccount.differ(
        statements.map((statement) => statement.account))) {
      throw const BankReconciliationServiceException(
        'Las cartolas son de cuentas bancarias distintas. Concilia cada '
        'cuenta por separado.',
      );
    }

    // Unique ids across files; a movement two overlapping statements print
    // is reviewed once.
    final multiple = statements.length > 1;
    final entries = <(BankStatementMovement, String, int)>[];

    final duplicates = <String, Map<String, BankStatementMovement>>{};
    final printed = <BankStatementPrint>[];
    final primary = <String>[];
    var repeated = 0;
    final visible = {for (final s in statements) s.fileSha256};
    final hidden = <BankStatementMovement>[];
    final files = [
      ...statements,
      for (final other in facts.statements)
        if (!visible.contains(other.fileSha256)) other,
    ];
    final serverOrder = {
      for (final (index, s) in facts.statements.indexed) s.fileSha256: index
    };
    final canonical = <String, BankStatementMovement>{};
    final priority = <String, int>{};
    final held = <String>{};
    final previouslySettled = {
      for (final row in context.reconciledRows)
        '${row.fileSha256}:${row.sourceRowId}'
    };
    for (var index = 0; index < files.length; index++) {
      final statement = files[index];
      final show = index < statements.length;
      final rank = serverOrder[statement.fileSha256] ?? (files.length + index);
      final here = <BankStatementPrint>[
        for (final movement in statement.movements)
          BankStatementPrint.of(
            movement,
            statement: statement.fileSha256,
            mailed: statement.mailMessageId != null,
          ),
      ];
      final repeats = BankStatementRepeats.pair(here: here, earlier: printed);
      for (var row = 0; row < here.length; row++) {
        final m = statement.movements[row];
        final key = BankReviewFacts.key(statement.fileSha256, m);
        final other = repeats[row];
        final id = !show
            ? key
            : multiple
                ? '${statement.fileSha256.substring(0, 12)}:${m.sourceRowId}'
                : m.sourceRowId;
        final movement = id == m.sourceRowId ? m : m.withSourceRowId(id);
        final owner = other != null && !previouslySettled.contains(key)
            ? primary[other]
            : id;
        // The display can choose a different file order, or show just one.
        // Keep the server's representative of a repeated movement and its
        // full identifier for tie-breaking between deposits on the same day.
        if (rank < (priority[owner] ?? (rank + 1))) {
          priority[owner] = rank;
          canonical[owner] = m.withSourceRowId(key);
        }
        if (facts.held.contains(key)) held.add(owner);
        if (owner != id) {
          if (show) {
            duplicates.putIfAbsent(statement.fileSha256, () => {})[owner] =
                movement;
            repeated++;
          }
          continue;
        }
        printed.add(here[row]);
        primary.add(id);
        if (!show) {
          hidden.add(movement);
          continue;
        }
        entries.add((movement, statement.fileSha256, index));
      }
    }
    entries.sort((left, right) {
      final leftDate = left.$1.bookingDate;
      final rightDate = right.$1.bookingDate;
      if (leftDate != null && rightDate != null) {
        final byDate = leftDate.compareTo(rightDate);
        if (byDate != 0) return byDate;
      }
      final byFile = left.$3.compareTo(right.$3);
      return byFile != 0 ? byFile : left.$1.ordinal.compareTo(right.$1.ordinal);
    });
    final movements = [for (final entry in entries) entry.$1];
    final dated = movements
        .map((movement) => movement.bookingDate)
        .whereType<BankCivilDate>()
        .toList(growable: false)
      ..sort();
    final sources = <BankStatementSource>[
      for (final statement in statements)
        BankStatementSource(
          fileSha256: statement.fileSha256,
          filename: statement.filename,
          sourceType: statement.sourceType,
          accountFingerprint: statement.account.fingerprint,
          accountEnding: statement.account.ending,
          firstDate: statement.firstDate,
          lastDate: statement.lastDate,
          movementCount: statement.movements.length,
          periodFrom: statement.periodFrom,
          periodTo: statement.periodTo,
          repeated: duplicates[statement.fileSha256] ?? const {},
          mailMessageId: statement.mailMessageId,
          openingBalanceClp: statement.openingBalanceClp,
          closingBalanceClp: statement.closingBalanceClp,
        ),
    ];
    final first = statements.first;
    if (movements.isEmpty) {
      // Nothing moved in any of them: there is nothing to review.
      return BankReview(
          BankReconciliationPreparedDraft(
            fileSha256: first.fileSha256,
            filename: first.filename,
            sourceType: first.sourceType,
            accountFingerprint: first.account.fingerprint,
            parserName: BankStatementCodec.parserName,
            parserVersion: BankStatementCodec.parserVersion,
            rows: const <BankReconciliationRowDraft>[],
            extractionWarnings: unread,
            sources: sources,
          ),
          const {});
    }
    if (dated.isEmpty && facts.rowIds.isEmpty) {
      throw const BankReconciliationServiceException(
        'La cartola no contiene fechas contables legibles.',
      );
    }

    // What an earlier review settled is shown as done and never decided
    // again: rows of this statement applied in an earlier sitting, and
    // movements an overlapping statement of the account already settled.
    final settled = settledMovements(
      entries,
      context.reconciledRows,
      mailed: <String>{
        for (final statement in statements)
          if (statement.mailMessageId != null) statement.fileSha256,
      },
    );
    final open = <BankStatementMovement>[
      for (final movement in movements)
        if (!settled.containsKey(movement.sourceRowId)) movement,
      ...hidden,
    ];
    BankStatementMovement canonicalOf(BankStatementMovement m) =>
        canonical[m.sourceRowId]!;
    open.sort((a, b) =>
        canonicalOf(a).sourceRowId.compareTo(canonicalOf(b).sourceRowId));
    // Only the app shows alternative combinations of card sales. Questions
    // use the actual assignment made inside decide, before those deposits
    // could be added back into a second match.
    final ranking = forQuestions ? _DecisionRanking(_matcher) : null;
    final byKey = BankAutopilot(matcher: ranking ?? _matcher).decide(
      movements: open.map(canonicalOf).toList(),
      context: context,
      terminals: terminalPolicies,
      clearing: facts.clearing,
      heldByPerson: {for (final id in held) canonical[id]!.sourceRowId},
      gaps: gaps,
    );
    final decisions = {
      for (final m in open)
        if (byKey[canonicalOf(m).sourceRowId] case final decision?)
          m.sourceRowId: decision
    };
    final match = ranking == null
        ? _matcher.analyze(
            movements: open,
            candidates: context.candidates,
            terminalPolicies: terminalPolicies,
          )
        : BankReconciliationMatchResult(proposals: {
            for (final m in open)
              if (ranking.result?.proposals[canonicalOf(m).sourceRowId]
                  case final proposals?)
                m.sourceRowId: proposals,
          });
    final suggestions = _advisor.suggest(
      movements: open,
      proposals: match.proposals,
      context: context,
      options: options,
      terminals: terminalPolicies,
    );
    // Several operations one transfer to somebody else settled; not where a
    // salary or a known booking already explains the movement.
    final thirdParty = const BankThirdPartyFinder().find(
      movements: open,
      proposals: match.proposals,
      candidates: context.candidates,
      skipSourceRowIds: <String>{
        for (final entry in suggestions.entries)
          if (entry.value.confidence == BankReconciliationConfidence.high)
            entry.key,
      },
    );
    // A transfer somebody else paid, beyond doubt, is accepted with the safe
    // suggestions: it selects the association.
    final allSuggestions = <String, BankReconciliationSuggestion>{
      ...suggestions,
    };
    for (final entry in thirdParty.entries) {
      final proposal = entry.value;
      if (proposal.confidence != BankReconciliationConfidence.high ||
          proposal.allocations.length != 1 ||
          allSuggestions.containsKey(entry.key)) {
        continue;
      }
      final candidate = proposal.allocations.single.candidate;
      final incoming = candidate.direction == BankMovementDirection.credit;
      allSuggestions[entry.key] = BankReconciliationSuggestion(
        kind: BankSuggestionKind.otherPayer,
        confidence: BankReconciliationConfidence.high,
        title: '${candidate.label} · '
            '${incoming ? 'la pagó otra persona' : 'la recibió otra persona'}',
        reasons: proposal.reasons,
        resolution: const BankReconciliationResolutionDraft(
          action: BankReconciliationActionKind.associateExisting,
        ),
        proposalId: BankReconciliationRowDraft.proposalIdentity(proposal),
      );
    }

    BankReconciliationRowDraft rowFor(
        (BankStatementMovement, String, int) entry) {
      final movement = entry.$1;
      final id = movement.sourceRowId;
      final decision = decisions[id];
      final chosen = decision?.proposal?.selected(sourceRowId: id);
      final chosenId = chosen == null
          ? null
          : BankReconciliationRowDraft.proposalIdentity(chosen);
      final resolution = switch (decision?.close) {
        BankAutopilotClose.cardDeposit => BankReconciliationResolutionDraft(
            action: BankReconciliationActionKind.classifyAccount,
            accountId: decision!.accountId,
            description: 'Abono de tarjetas',
            reference: movement.documentNumber,
          ),
        BankAutopilotClose.rule => _advisor
            .ruleSuggestion(movement, decision!.rule!, options)
            ?.resolution,
        _ => null,
      };
      return BankReconciliationRowDraft(
        movement: movement,
        selectDefault: false,
        selectedProposalId: chosenId,
        resolution: resolution,
        proposals: [
          if (chosen != null) chosen,
          for (final p
              in match.proposals[id] ?? const <BankReconciliationProposal>[])
            if (BankReconciliationRowDraft.proposalIdentity(p) != chosenId &&
                !_sameOperations(p, thirdParty[id]))
              p,
          if (thirdParty[id] case final extra?) extra,
          if (allSuggestions[id]?.proposal case final extra?) extra,
        ],
        suggestion: allSuggestions[id],
        sourceFileSha256: multiple ? entry.$2 : null,
        settled: settled[id],
      );
    }

    final still = statements.where((item) => item.movements.isEmpty).length;
    return BankReview(
        BankReconciliationPreparedDraft(
          fileSha256: first.fileSha256,
          filename: multiple ? '${statements.length} cartolas' : first.filename,
          sourceType: first.sourceType,
          accountFingerprint: first.account.fingerprint,
          parserName: BankStatementCodec.parserName,
          parserVersion: BankStatementCodec.parserVersion,
          rows: [for (final entry in entries) rowFor(entry)],
          candidateCatalog: context.candidates,
          extractionWarnings: <String>[
            ...unread,
            for (final statement in statements) ...statement.warnings,
            if (repeated > 0)
              '$repeated movimiento(s) aparecen en dos cartolas que se traslapan; '
                  'se revisan una sola vez.',
            if (still > 0)
              still == 1
                  ? 'Una cartola no trae movimientos: el saldo no cambió.'
                  : '$still cartolas no traen movimientos: el saldo no cambió.',
          ],
          sources: sources,
          context: context,
          insights: forQuestions
              ? const []
              : <BankReconciliationInsight>[
                  for (final gap in gaps) _gapInsight(gap),
                  ..._settledInsights(settled.values),
                  ...match.insights,
                  ..._advisor.insights(allSuggestions),
                ],
        ),
        decisions);
  }

  static String _dayMonthYear(BankCivilDate date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  static BankReconciliationInsight _gapInsight(BankStatementGap gap) =>
      BankReconciliationInsight(
        title: 'Falta una cartola entre el ${_dayMonthYear(gap.after)} y el '
            '${_dayMonthYear(gap.before)}',
        body: 'Saldo al terminar una: ${_pesos(gap.closingClp)}. Saldo al '
            'empezar la siguiente: ${_pesos(gap.openingClp)}.',
      );

  static String _pesos(int value) {
    final digits = value.abs().toString().replaceAllMapped(
          RegExp(r'(?<=\d)(?=(\d{3})+$)'),
          (_) => '.',
        );
    return '${value < 0 ? '-' : ''}\$$digits';
  }

  static bool _sameOperations(
    BankReconciliationProposal proposal,
    BankReconciliationProposal? other,
  ) {
    if (other == null || proposal.isSelectedByDefault) return false;
    final mine = proposal.allocations.map((item) => item.candidate.identity);
    final theirs = other.allocations.map((item) => item.candidate.identity);
    return mine.toSet().containsAll(theirs) && theirs.toSet().containsAll(mine);
  }

  /// Which movements an earlier review settled: the rows of this statement
  /// it decided, and those an overlapping statement of the account did.
  static Map<String, BankSettledMovement> settledMovements(
    List<(BankStatementMovement, String, int)> entries,
    List<BankReconciledRow> reconciled, {
    Set<String> mailed = const <String>{},
  }) {
    final byStatementRow = <String, BankReconciledRow>{
      for (final row in reconciled) '${row.fileSha256}|${row.sourceRowId}': row,
    };
    final settled = <String, BankSettledMovement>{};
    // Each statement repeats an earlier movement once, on its own.
    final here = <String, List<(BankStatementPrint, String)>>{};
    for (final (movement, sha, _) in entries) {
      final own = byStatementRow['$sha|${movement.persistedRowId}'];
      if (own != null) {
        settled[movement.sourceRowId] = _settledFrom(own, sameStatement: true);
        // Decided here for its own sake: it repeats nobody. One noted as
        // settled elsewhere still takes the movement it repeats.
        if (!own.settledElsewhere) continue;
      }
      here.putIfAbsent(sha, () => []).add((
        BankStatementPrint.of(
          movement,
          statement: sha,
          mailed: mailed.contains(sha),
        ),
        movement.sourceRowId,
      ));
    }
    final earlier = <BankStatementPrint>[
      for (final row in reconciled) BankStatementPrint.settled(row),
    ];
    for (final rows in here.values) {
      final repeats = BankStatementRepeats.pair(
        here: <BankStatementPrint>[for (final (print, _) in rows) print],
        earlier: earlier,
      );
      for (final MapEntry(key: index, value: other) in repeats.entries) {
        settled.putIfAbsent(
          rows[index].$2,
          () => _settledFrom(reconciled[other], sameStatement: false),
        );
      }
    }
    return settled;
  }

  static BankSettledMovement _settledFrom(
    BankReconciledRow row, {
    required bool sameStatement,
  }) {
    final note = row.note?.trim();
    final summary = row.labels.isNotEmpty
        ? row.labels.join(' + ')
        : row.settledElsewhere
            ? 'Conciliado en otra cartola'
            : row.disposition == BankReconciliationDisposition.ignored
                ? (note == null || note.isEmpty
                    ? 'Excluido'
                    : 'Excluido: $note')
                : 'Conciliado';
    return BankSettledMovement(
      sameStatement: sameStatement,
      summary: summary,
      disposition: row.disposition,
      excluded: row.disposition == BankReconciliationDisposition.ignored &&
          !row.settledElsewhere,
      decidedOn: row.decidedOn,
    );
  }

  static List<BankReconciliationInsight> _settledInsights(
    Iterable<BankSettledMovement> settled,
  ) {
    final same = settled.where((item) => item.sameStatement).length;
    final other = settled.length - same;
    return <BankReconciliationInsight>[
      if (same > 0)
        BankReconciliationInsight(
          title: same == 1
              ? '1 movimiento ya se aplicó'
              : '$same movimientos ya se aplicaron',
          body: 'Se aplicaron en una revisión anterior de esta cartola. Se '
              'muestran como conciliados y no se vuelven a tocar; lo que '
              'quedó pendiente se resuelve ahora.',
        ),
      if (other > 0)
        BankReconciliationInsight(
          title: other == 1
              ? '1 movimiento ya estaba conciliado en otra cartola'
              : '$other movimientos ya estaban conciliados en otra cartola',
          body: 'Aparecen también en una cartola que ya aplicaste. Al aplicar '
              'ésta quedan registrados como conciliados allá, sin crear ni '
              'asociar nada dos veces.',
        ),
    ];
  }
}

/// Captures only this review's ranking, using the matcher's real inputs and
/// preserving its order. With only card deposits, the autopilot never needs
/// an assignment and there is no ranking to reuse.
final class _DecisionRanking extends BankReconciliationMatcher {
  _DecisionRanking(this.matcher);
  final BankReconciliationMatcher matcher;
  BankReconciliationMatchResult? result;

  @override
  BankReconciliationMatchResult analyze({
    required List<BankStatementMovement> movements,
    required List<BankReconciliationCandidate> candidates,
    List<BankTerminalMatchPolicy> terminalPolicies = const [],
  }) =>
      result = matcher.analyze(
        movements: movements,
        candidates: candidates,
        terminalPolicies: terminalPolicies,
      );
}
