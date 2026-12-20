part of 'bank_reconciliation_page.dart';

/// The period and balance printed on the last statement, not the sum of
/// selected movements. A missing closing balance stays unknown.
class _StatementSummary extends StatelessWidget {
  const _StatementSummary({
    required this.draft,
    required this.automatic,
    required this.remaining,
  });

  final BankReconciliationPreparedDraft draft;
  final bool automatic;
  final int remaining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sources = draft.sources;
    BankCivilDate? first;
    BankCivilDate? last;
    int? closing;
    for (final source in sources) {
      final from = source.periodFrom ?? source.firstDate;
      final to = source.periodTo ?? source.lastDate;
      if (from != null && (first == null || from.compareTo(first) < 0)) {
        first = from;
      }
      if (to != null && (last == null || to.compareTo(last) >= 0)) {
        last = to;
        closing = source.closingBalanceClp;
      }
    }
    BankStatementMovement? tail;
    for (final row in draft.rows) {
      final movement = row.movement;
      final date = movement.bookingDate;
      if (date == null) continue;
      if (first == null || date.compareTo(first) < 0) first = date;
      if (last == null || date.compareTo(last) > 0) {
        last = date;
        closing = null;
      }
      final previous = tail;
      if (previous == null ||
          date.compareTo(previous.bookingDate!) > 0 ||
          date == previous.bookingDate && movement.ordinal > previous.ordinal) {
        tail = movement;
      }
    }
    if (sources.length == 1) closing ??= sources.first.closingBalanceClp;
    closing ??= tail?.balanceClp;
    final period = bankPeriod(first?.toString(), last?.toString());
    final label = period.isEmpty ? 'Cartola' : 'Cartola del $period';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            if (automatic) Text('Automático', style: theme.textTheme.bodySmall),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('En el banco', style: theme.textTheme.labelMedium),
            FittedBox(fit: BoxFit.scaleDown, child: VbMoneyText(closing)),
            if (remaining > 0)
              Text(
                  remaining == 1
                      ? 'falta 1 en el libro'
                      : 'faltan $remaining en el libro',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.end),
          ]),
        ),
      ],
    );
  }
}

class _SavedRules extends StatefulWidget {
  const _SavedRules({required this.client, required this.onRemoved});
  final BankReviewClient client;
  final VoidCallback onRemoved;

  @override
  State<_SavedRules> createState() => _SavedRulesState();
}

class _SavedRulesState extends State<_SavedRules> {
  List<BankSavedRule>? _rules;
  String? _deleting;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rules = await widget.client.rules();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudieron cargar las reglas.');
    }
  }

  Future<void> _remove(BankSavedRule rule) async {
    if (_deleting != null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('¿Quitar esta regla?'),
        content: Text('${rule.pattern} → ${rule.account}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar')),
          FilledButton(
            key: const ValueKey('bank-reconciliation-confirm-remove-rule'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _deleting = rule.id;
      _error = null;
    });
    final onRemoved = widget.onRemoved;
    try {
      await widget.client.deleteRule(rule.id);
      onRemoved();
      if (!mounted) return;
      setState(() => _rules = _rules!.where((r) => r.id != rule.id).toList());
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo quitar la regla.');
    } finally {
      if (mounted) setState(() => _deleting = null);
    }
  }

  static String _date(DateTime at) {
    final date = shopTime(at);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rules = _rules;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('Reglas guardadas'),
      content: SizedBox(
        width: 520,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        style: TextStyle(color: theme.colorScheme.error))),
              if (rules == null && _error == null)
                const LinearProgressIndicator()
              else if (rules != null && rules.isEmpty)
                const Text('Sin reglas guardadas')
              else if (rules != null)
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: rules.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (context, i) {
                      final rule = rules[i];
                      return Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(rule.pattern,
                                    style: theme.textTheme.titleSmall),
                                Text(
                                    '${rule.account} · desde ${_date(rule.createdAt)}',
                                    style: theme.textTheme.bodySmall),
                              ]),
                          TextButton(
                            key: ValueKey(
                                'bank-reconciliation-remove-rule-${rule.id}'),
                            onPressed:
                                _deleting == null ? () => _remove(rule) : null,
                            child: Text(
                                _deleting == rule.id ? 'Quitando…' : 'Quitar'),
                          )
                        ],
                      );
                    },
                  ),
                ),
            ]),
      ),
      actions: [
        if (_rules == null && _error != null)
          TextButton(onPressed: _load, child: const Text('Reintentar')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar')),
      ],
    );
  }
}

/// What the ledger actually did. Do not name an actor or give a time the
/// server did not return.
class _ReviewEvidence extends StatelessWidget {
  const _ReviewEvidence({required this.status});
  final BankRowStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final when = status.undoneAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (status.automatic)
          Text('Conciliado solo', style: theme.textTheme.labelLarge),
        if (status.evidence case final evidence?)
          Text(evidence, style: theme.textTheme.bodyMedium),
        if (status.undone && !status.automatic)
          Text(
              [
                status.undoneBy == null
                    ? 'Conciliación deshecha'
                    : 'Deshecho por ${status.undoneBy}',
                if (when != null) _SavedSessionCard._moment(shopTime(when))
              ].join(' · '),
              style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// One line of a bank list. The right column holds one button of the shared
/// width and the figure under it, so every line ends in the same place.
class _BankLine extends StatelessWidget {
  const _BankLine({
    super.key,
    required this.icon,
    required this.content,
    required this.footer,
    required this.first,
    required this.last,
    required this.onTap,
    this.tapKey,
    this.semanticLabel,
    this.button,
    this.selected = false,
  });

  final IconData icon;

  /// Receives whether there is room for a column of its own with the date.
  final Widget Function(bool wide) content;
  final Widget footer;
  final bool first;
  final bool last;
  final VoidCallback? onTap;
  final Key? tapKey;
  final String? semanticLabel;
  final Widget Function(bool touch)? button;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Material(
        color: selected ? colors.secondaryContainer : colors.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.vertical(
            top: first ? const Radius.circular(12) : Radius.zero,
            bottom: last ? const Radius.circular(12) : Radius.zero),
        child: Semantics(
          selected: selected,
          button: true,
          label: semanticLabel,
          child: InkWell(
            key: tapKey,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                  vertical: touch ? 8 : 10, horizontal: 14),
              child: LayoutBuilder(builder: (context, constraints) {
                final room = constraints.maxWidth;
                final column = MediaQuery.textScalerOf(context)
                    .scale(AIRowButton.columnWidth)
                    .clamp(AIRowButton.columnWidth, 168.0)
                    .clamp(0.0, room * .48)
                    .toDouble();
                return Row(children: [
                  Icon(selected ? Icons.chevron_right : icon,
                      size: 19, color: colors.onSurfaceVariant),
                  const SizedBox(width: 13),
                  Expanded(child: content(room >= 640)),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: column,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (button != null) ...[
                          button!(touch),
                          const SizedBox(height: 3),
                        ],
                        FittedBox(fit: BoxFit.scaleDown, child: footer),
                      ],
                    ),
                  ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// The list and the compact resolver address the same printed movement.
/// Keep the bank's own words and the evidence separate and make the whole
/// line the link to the editor, leaving the right column for the action.
class _ReviewLine extends StatelessWidget {
  const _ReviewLine({
    super.key,
    required this.row,
    required this.status,
    required this.question,
    required this.waiting,
    required this.first,
    required this.last,
    required this.selected,
    required this.onResolve,
    required this.onUndo,
  });

  final BankReconciliationRowDraft row;
  final BankRowStatus status;
  final Map<String, dynamic>? question;
  final bool waiting;
  final bool first;
  final bool last;
  final bool selected;
  final VoidCallback onResolve;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final movement = row.movement;
    final date = movement.bookingDate;
    final id = movement.sourceRowId;
    final amount = movement.amountClp;
    final ready = row.isResolved && !row.isSettled;
    final undone = status.undone && !row.isSettled;
    final title = bankDisplayTitle(
        question?['title']?.toString() ?? movement.description);
    final dateLabel = date == null ? 'Sin fecha' : _dayMonth(date);
    final local = row.selectedProposal?.allocations
            .map((a) => a.candidate.label)
            .join(' · ') ??
        row.suggestion?.title;
    final why = status.evidence ??
        question?['detail']?.toString() ??
        row.settled?.summary ??
        (question == null ? local : null);
    final detail = waiting
        ? 'Se está mirando de nuevo'
        : why?.isNotEmpty == true
            ? why!
            : switch (movement.direction) {
                BankMovementDirection.debit => 'Cargo',
                BankMovementDirection.credit => 'Abono',
                BankMovementDirection.unknown => 'Dirección incierta',
              };
    final icon = switch (status.closeKind) {
      'cardDeposit' => Icons.credit_card_outlined,
      'rule' => Icons.repeat,
      'operation' => Icons.person_outline,
      _ when row.isSettled => Icons.check,
      _ => Icons.help_outline,
    };
    final signed = amount == null
        ? '—'
        : bankMoney(amount.abs(), direction: movement.direction.name);
    final quiet =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final (String label, VoidCallback? action)? button = status.canUndo
        ? ('Deshacer', onUndo)
        : row.isSettled || waiting
            ? null
            : (ready ? 'Cambiar' : 'Aclarar', onResolve);
    return _BankLine(
      icon: icon,
      first: first,
      last: last,
      selected: selected,
      onTap: onResolve,
      tapKey: ValueKey('bank-reconciliation-resolve-$id'),
      semanticLabel: status.automatic
          ? 'Conciliado automáticamente · $dateLabel'
          : dateLabel,
      content: (wide) {
        final text = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(wide ? detail : '$dateLabel · $detail', style: quiet),
            if (undone) _ReviewEvidence(status: status),
            if (ready || (row.isSettled && !status.automatic))
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _ResolutionStatus(row: row)),
            if (!movement.isComplete) const Text('Lectura incompleta'),
          ],
        );
        if (!wide) return text;
        return Row(children: [
          SizedBox(width: 72, child: Text(dateLabel, style: quiet)),
          Expanded(child: text),
        ]);
      },
      button: button == null
          ? null
          : (touch) => AIRowButton(
                key: status.canUndo
                    ? ValueKey('bank-reconciliation-undo-$id')
                    : null,
                label: button.$1,
                busy: false,
                touch: touch,
                width: AIRowButton.columnWidth,
                semanticLabel: '${button.$1} · $title · $signed',
                onPressed: button.$2,
              ),
      footer: Text(signed,
          style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}
