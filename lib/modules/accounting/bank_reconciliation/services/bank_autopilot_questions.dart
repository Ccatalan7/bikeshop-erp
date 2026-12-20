import '../models/bank_reconciliation_models.dart';
import 'bank_autopilot.dart';
import 'bank_counterparty_identity.dart';
import 'bank_reconciliation_advisor.dart';
import 'bank_reconciliation_engine.dart';
import 'bank_reconciliation_matcher.dart';
import 'bank_review_facts.dart';
import 'bank_statement_codec.dart';
import 'bank_statement_rule_text.dart';

/// Explains the decision. An option is the same action the app would send
/// for the corresponding explicit choice, never an inferred approval.
abstract final class BankAutopilotQuestions {
  static Map<String, dynamic> decide(Map<String, dynamic> input) {
    final facts = BankReviewFacts.fromJson(input);
    final decisions = <Map<String, dynamic>>[];
    final questions = <Map<String, dynamic>>[];
    final result = {'decisions': decisions, 'questions': questions};
    if (facts.statements.isEmpty) return result;
    final review = const BankReconciliationEngine()
        .review(statements: facts.statements, facts: facts, forQuestions: true);
    for (final row in review.draft.rows) {
      final sha = row.sourceFileSha256 ?? review.draft.fileSha256;
      final key = BankReviewFacts.key(sha, row.movement);
      final decision = review.decisions[row.movement.sourceRowId];
      final undone = facts.undone.contains(key);
      // An undo keeps the row off limits to automation but returns the
      // choice to accounting. A saved draft stays with its author.
      if (decision == null ||
          (!undone &&
              (facts.held.contains(key) ||
                  decision.doubt == BankAutopilotDoubt.heldByPerson))) {
        continue;
      }
      final id = facts.rowIds[key]!;
      if (!undone && decision.closes && row.isResolved) {
        decisions.add({
          'row_id': id,
          'kind': decision.close!.name,
          'evidence': decision.evidence,
          if (decision.rule != null) 'rule_id': decision.rule!.ruleId,
          'action': BankStatementCodec.action(row, id),
        });
      } else {
        questions.add(_question(id, row, decision, facts));
      }
    }
    return result;
  }

  static String _money(int amount) =>
      '\$${amount.toString().replaceAllMapped(RegExp(r"(?<=\d)(?=(\d{3})+$)"), (_) => ".")}';
  static String _date(BankCivilDate date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

  static Map<String, dynamic> _question(
    String id,
    BankReconciliationRowDraft row,
    BankAutopilotDecision decision,
    BankReviewFacts facts,
  ) {
    final movement = row.movement;
    final doubt = decision.doubt;
    final observed = movement.counterpartyObserved?.trim() ?? '';
    final printed = movement.description
        .replaceFirst(
            RegExp(r'^(?:(?:app-)?traspaso (?:a|de)|pago)\s*:\s*',
                caseSensitive: false),
            '')
        .trim();
    final who = observed.isNotEmpty
        ? observed
        : printed.isNotEmpty
            ? printed
            : movement.description;
    final suggestion = row.suggestion;
    final resolution = suggestion?.resolution;
    final salary = resolution?.payroll;
    final rule = decision.rule;

    Map<String, dynamic> ask(String title, String detail,
            [List<Map<String, dynamic>> options = const []]) =>
        {
          'row_id': id,
          'reason': doubt?.name ?? 'incomplete_rule',
          'title': title,
          'detail': detail,
          'options': options.take(4).toList(),
        };
    Map<String, dynamic>? choice(
        String label, BankReconciliationResolutionDraft? value) {
      if (value == null) return null;
      final selected = row.copyWith(resolution: value, clearSelection: true);
      if (!selected.isResolved) return null;
      return {
        'label': label,
        'action': BankStatementCodec.action(selected, id)
      };
    }

    if (doubt == BankAutopilotDoubt.unreadable) {
      return ask(who, 'Datos incompletos');
    }
    final card = row.isCardDeposit ||
        movement.direction == BankMovementDirection.credit &&
            BankReconciliationMatcher.policiesFor(movement, facts.terminals)
                .isNotEmpty;
    if (card && decision.rivals.isEmpty) {
      return ask(
          'Abono de tarjetas',
          switch (doubt) {
            BankAutopilotDoubt.cardNotCovered =>
              'Faltan ventas con tarjeta por registrar',
            BankAutopilotDoubt.cardBeforeClearing =>
              'Las ventas de esos días entraron directo al banco',
            BankAutopilotDoubt.cardSaleInBank =>
              'Hay una venta con tarjeta registrada directo en el banco',
            BankAutopilotDoubt.severalPossible => 'Varias cuentas de tarjetas',
            BankAutopilotDoubt.heldByPerson => 'Conciliación deshecha',
            _ => 'Sin respaldo suficiente',
          },
          [
            // The shop registers some sales days later. The look that finds
            // them closes the deposit, so waiting is an answer.
            if (doubt == BankAutopilotDoubt.cardNotCovered)
              {'label': 'Esperar (7 días)', 'wait_days': 7},
          ]);
    }
    String document(BankReconciliationCandidate c) =>
        c.documentNumber ?? c.label;
    // Whose it is answers the question as much as its date. A counter sale
    // is in nobody's name.
    String named(BankReconciliationCandidate c) {
      final name = c.counterparty?.trim() ?? '';
      return BankCounterpartyIdentity.isPlaceholder(name) ||
              document(c).contains(name)
          ? document(c)
          : '${document(c)} · $name';
    }

    final rivals = {
      for (final candidate in decision.rivals) candidate.identity: candidate,
      if (decision.rivals.isEmpty)
        for (final proposal in row.proposals)
          if (proposal.allocations.length == 1 &&
              !proposal.allocations.single.candidate.isAcquirerSale)
            proposal.allocations.single.candidate.identity:
                proposal.allocations.single.candidate,
    }.values;
    final equal = rivals
        .where((c) =>
            c.direction == movement.direction &&
            c.amountClp == movement.amountClp)
        .toList();

    // A one-tap answer can never use the manual editor's fee tolerance.
    // Use the groups the matcher and the third-party finder already found.
    final groups = <List<BankReconciliationCandidate>>[];
    for (final proposal in row.proposals) {
      if (proposal.allocations.length < 2 ||
          proposal.targetTotalClp != movement.amountClp ||
          (proposal.matchKind != BankReconciliationMatchKind.direct &&
              proposal.matchKind != BankReconciliationMatchKind.thirdParty)) {
        continue;
      }
      final members = proposal.allocations.map((a) => a.candidate).toList();
      if (members.every(
              (c) => c.direction == movement.direction && !c.isAcquirerSale) &&
          members.map((c) => c.identity).toSet().length == members.length) {
        groups.add(members);
      }
    }
    if (equal.isNotEmpty || groups.isNotEmpty) {
      Map<String, dynamic> link(
          String label, List<BankReconciliationCandidate> members) {
        final proposal = BankReconciliationProposal.manual(
            sourceRowId: movement.sourceRowId,
            movementAmountClp: movement.amountClp!,
            candidates: members)!;
        final selected = BankReconciliationRowDraft(
          movement: movement,
          proposals: [proposal],
          selectDefault: false,
          selectedProposalId:
              BankReconciliationRowDraft.proposalIdentity(proposal),
        );
        return {
          'label': label,
          'action': BankStatementCodec.action(selected, id)
        };
      }

      final options = <Map<String, dynamic>>[
        for (final candidate in equal.take(4))
          link(
              equal.length == 1 && groups.isEmpty
                  ? 'Es esa'
                  : '${named(candidate)} · ${_date(candidate.occurredOn)}',
              [candidate]),
        for (final group in groups.take(4))
          link(group.map(document).join(' + '), group),
      ];
      if (equal.isEmpty) {
        return ask(
            who, '${groups.first.length} operaciones suman esto', options);
      }
      if (equal.length > 1 || groups.isNotEmpty) {
        final noun = equal.every((c) =>
                c.targetKind == BankReconciliationTargetKind.salesPayment)
            ? 'ventas'
            : 'operaciones';
        return ask(
            who,
            groups.isEmpty
                ? '${equal.length} $noun por este monto'
                : 'Varias opciones por este monto',
            options);
      }
      final candidate = equal.single;
      final conflict =
          BankCounterpartyIdentity.compare(who, candidate.identityNames)
                  .strength ==
              BankIdentityStrength.conflict;
      final why = switch (doubt) {
        BankAutopilotDoubt.statementGap => 'Falta una cartola',
        BankAutopilotDoubt.heldByPerson => 'Conciliación deshecha',
        BankAutopilotDoubt.twinMovements => 'Otro movimiento igual',
        BankAutopilotDoubt.otherName => 'Otro nombre',
        BankAutopilotDoubt.farWithoutName => 'Fecha distante',
        _ when card => 'Asiento registrado',
        _ => conflict
            ? 'Otro nombre'
            : candidate.occurredOn.daysUntil(movement.bookingDate!).abs() >
                    BankAutopilot.nearDays
                ? 'Fecha distante'
                : 'Coincidencia dudosa',
      };
      return ask(card ? 'Abono de tarjetas' : who, '${named(candidate)} · $why',
          options);
    }

    if (rule != null) {
      if (doubt == BankAutopilotDoubt.ruleOutOfRange) {
        final matches = facts.context.decisions.where((d) =>
            d.direction == rule.direction &&
            d.accountId == rule.accountId &&
            BankStatementRuleText.matches(
                rule.pattern, BankCounterpartyIdentity.tokens(d.description)));
        final largest = matches.fold<int>(0,
            (max, item) => (item.amountClp ?? 0) > max ? item.amountClp! : max);
        final action = const BankReconciliationAdvisor()
            .ruleSuggestion(movement, rule, facts.options)
            ?.resolution;
        return ask(rule.description, 'Antes hasta ${_money(largest)}', [
          if (choice('Es eso', action) case final option?) option,
        ]);
      }
      if (doubt == BankAutopilotDoubt.heldByPerson) {
        final action = const BankReconciliationAdvisor()
            .ruleSuggestion(movement, rule, facts.options)
            ?.resolution;
        final option = choice('Es eso', action);
        if (option != null) {
          return ask(rule.description, 'Conciliación deshecha', [option]);
        }
      }
      return ask(rule.description, 'Cuenta o medio pendiente');
    }
    if (suggestion?.salaryAfterClose case final employee?) {
      return ask('Sueldo de $employee', 'Se paga al cerrar la semana', [
        {'label': 'Esperar', 'wait_days': 7},
      ]);
    }
    if (salary != null) {
      final missing = salary.owedAfterClp;
      final period = salary.periodLabel.isEmpty
          ? salary.voucherNumber
          : salary.periodLabel;
      // A partial payment is fine when the whole transfer goes to it.
      // Nómina can also suggest rounding an overpayment down.
      if (salary.amountClp != movement.amountClp) {
        return ask('Sueldo de ${salary.employeeName}',
            '$period · Otro monto · ${_money(salary.amountClp)}');
      }
      return ask('Sueldo de ${salary.employeeName}',
          missing > 0 ? '$period · faltan ${_money(missing)}' : period, [
        if (choice('Es eso', resolution) case final option?) option,
      ]);
    }

    if (rivals.isNotEmpty) {
      final amounts = rivals.take(4).map((candidate) =>
          '${document(candidate)} · ${_money(candidate.amountClp)}');
      return ask(who, 'Otro monto · ${amounts.join(" · ")}');
    }

    if (movement.direction == BankMovementDirection.debit &&
        resolution != null &&
        (resolution.action == BankReconciliationActionKind.createExpense ||
            resolution.action ==
                BankReconciliationActionKind.classifyAccount)) {
      final pattern = BankStatementRuleText.patternOf(movement);
      final times = facts.context.decisions
          .where((item) =>
              item.direction == movement.direction &&
              item.accountId == resolution.accountId &&
              item.action == resolution.action &&
              pattern.isNotEmpty &&
              BankStatementRuleText.matches(
                  pattern, BankCounterpartyIdentity.tokens(item.description)))
          .length;
      final account = facts.options?.account(resolution.accountId);
      final text = resolution.description?.trim() ?? '';
      final canTeach = BankStatementRuleText.canTeach(movement) &&
          pattern.length <= 120 &&
          text.length >= 2 &&
          text.length <= 200;
      final once = choice(canTeach ? 'Sólo esta vez' : 'Es eso', resolution);
      if (times > 0 && account != null && once != null) {
        return ask(who, '${account.name} · $times antes', [
          if (canTeach)
            {
              'label': 'Siempre',
              'action': once['action'],
              'rule': {
                'pattern': pattern,
                'direction': movement.direction.name,
                'action': once['action']['action'],
                'account_id': account.accountId,
                'description': text,
              }
            },
          once,
        ]);
      }
    }
    if (suggestion?.kind == BankSuggestionKind.purchase &&
        suggestion?.confidence == BankReconciliationConfidence.medium) {
      final supplier = facts.context.parties
          .where((p) =>
              p.kind == BankCounterpartyKind.supplier &&
              BankCounterpartyIdentity.compare(who, p.names).isStrong)
          .firstOrNull;
      return ask('${supplier?.displayName ?? who} sin factura',
          'Cierra al ingresar la compra', [
        {'label': 'Esperar (7 días)', 'wait_days': 7},
      ]);
    }
    if (movement.direction == BankMovementDirection.credit) {
      return ask(who, 'Sin venta por este monto', [
        if (suggestion?.kind == BankSuggestionKind.sale &&
            resolution?.action == BankReconciliationActionKind.classifyAccount)
          if (choice('Venta sin registrar', resolution) case final option?)
            option,
      ]);
    }
    return ask(who, 'Nada registrado parecido');
  }
}
