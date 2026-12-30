part of 'agent_today_view.dart';

/// Una sección de la lista, en el mismo desplazamiento que las urgencias.
/// «Aclarar» lleva el teclado y la vista al comienzo de las preguntas.
class _TodayBank extends StatefulWidget {
  const _TodayBank({
    super.key,
    required this.items,
    required this.compact,
    required this.client,
    required this.handlers,
  });

  final List<AgentTodayItem> items;
  final bool compact;
  final BankReviewClient client;
  final AgentTodayHandlers handlers;

  @override
  State<_TodayBank> createState() => _TodayBankState();
}

class _TodayBankState extends State<_TodayBank> {
  final _questions = GlobalKey();
  final _heading = FocusNode(skipTraversal: true);
  bool _all = false;
  String? _firstImport;

  @override
  void dispose() {
    _heading.dispose();
    super.dispose();
  }

  void _clarify(AgentTodayItem statement) {
    final target = _questions.currentContext;
    final id = statement.bank['import_id']?.toString();
    if (target == null ||
        !widget.items.any((row) =>
            row.kind == AgentTodayKind.bankQuestion &&
            row.bank['import_id'] == id)) {
      // Puede no haber pregunta, por ejemplo si hay un borrador.
      openBankFromToday(context, statement);
      return;
    }
    if (id != _firstImport) setState(() => _firstImport = id);
    _heading.requestFocus();
    unawaited(Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final statements =
        items.where((item) => item.kind == AgentTodayKind.bankClosed).toList();
    final open =
        items.where((item) => item.kind == AgentTodayKind.bankQuestion);
    final questions = [
      for (final item in open)
        if (item.bank['import_id'] == _firstImport) item,
      for (final item in open)
        if (item.bank['import_id'] != _firstImport) item,
    ];
    final others = items
        .where((item) =>
            item.kind == AgentTodayKind.bankMissing ||
            item.kind == AgentTodayKind.bankUnread ||
            item.kind == AgentTodayKind.bankCommission)
        .toList();
    final shown =
        questions.length > 8 && !_all ? questions.take(6).toList() : questions;
    final featured = !widget.compact && statements.isNotEmpty;
    final compact = statements.skip(featured ? 1 : 0).toList();
    final actions = [...compact, ...others];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (featured)
          _StatementSummary(
            item: statements.first,
            handlers: widget.handlers,
            compact: false,
            clarify: () => _clarify(statements.first),
          ),
        if (actions.isNotEmpty) ...[
          AISurfaceTitle(title: 'Banco', trailing: '${actions.length}'),
          AISurface.rows(children: [
            for (final (i, item) in actions.indexed) ...[
              if (i > 0) const AISurfaceRule(),
              _bankRow(context, item, widget.handlers, widget.client,
                  clarify: () => _clarify(item)),
            ],
          ]),
        ],
        if (questions.isNotEmpty) ...[
          Focus(
            key: _questions,
            focusNode: _heading,
            child: AISurfaceTitle(
              title: featured || actions.isNotEmpty ? 'Por aclarar' : 'Banco',
              trailing: featured || actions.isNotEmpty
                  ? '${questions.length}'
                  : '${questions.length} por aclarar',
            ),
          ),
          AISurface.rows(children: [
            for (final (index, item) in shown.indexed) ...[
              if (index > 0) const AgentTodayRule(),
              _bankRow(context, item, widget.handlers, widget.client),
            ],
            if (shown.length < questions.length) ...[
              const AgentTodayRule(),
              _More(
                label: 'Ver ${questions.length - shown.length} más',
                touch: widget.handlers.touch,
                onTap: () => setState(() => _all = true),
              ),
            ],
          ]),
        ],
      ],
    );
  }
}

/// La misma pregunta tiene los mismos botones aquí, dentro del chat y en
/// Conciliación. Un cambio de posición al contestar conserva el estado de
/// las demás filas.
Widget _bankRow(BuildContext context, AgentTodayItem item,
    AgentTodayHandlers handlers, BankReviewClient client,
    {VoidCallback? clarify}) {
  final data = item.bank;
  void open() => openBankFromToday(context, item);
  if (item.kind == AgentTodayKind.bankClosed) {
    return _StatementSummary(
        item: item,
        handlers: handlers,
        compact: true,
        clarify: clarify ?? open);
  }
  if (item.kind == AgentTodayKind.bankUnread ||
      item.kind == AgentTodayKind.bankMissing) {
    final line = agentTodayLine(item, now: handlers.now);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: AISurface.inset, vertical: 10),
      child: Row(children: [
        AgentTodayLineIcon(line.icon),
        Expanded(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(line.title,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(line.label,
                style:
                    TextStyle(fontSize: 12.8, color: scheme.onSurfaceVariant)),
          ],
        )),
        const SizedBox(width: 8),
        AIRowButton(
            label: 'Abrir',
            busy: false,
            touch: handlers.touch,
            semanticLabel: item.kind == AgentTodayKind.bankMissing
                ? 'Abrir la venta'
                : 'Abrir cartola sin leer',
            onPressed: open,
            width: handlers.buttonWidth),
      ]),
    );
  }
  final controller = context.read<AgentTodayController>();
  return BankQuestionPanel(
    key: ValueKey('agent-today-bank-${data['row_id'] ?? item.key}'),
    data: data,
    client: client,
    onOpen: open,
    commission: item.kind == AgentTodayKind.bankCommission,
    buttonWidth: handlers.buttonWidth,
    refreshToken: controller.reads,
    onAnswered: (receipt) => controller.bankAnswered(item, receipt),
    onUndone: controller.bankUndone,
  );
}

class _StatementSummary extends StatelessWidget {
  const _StatementSummary({
    required this.item,
    required this.handlers,
    required this.compact,
    required this.clarify,
  });

  final AgentTodayItem item;
  final AgentTodayHandlers handlers;
  final bool compact;
  final VoidCallback clarify;

  @override
  Widget build(BuildContext context) {
    final data = item.bank;
    final closed = data['closed'];
    int count(dynamic value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    int number(String key) => closed is Map ? count(closed[key]) : 0;
    final movements = count(data['movements']);
    final pending = count(data['pending']);
    final auto = number('cardDeposit') + number('operation') + number('rule');
    final reconciled = auto + number('person') + number('elsewhere');
    final title = agentTodayLine(item, now: handlers.now).title;
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final surface = compact
        ? scheme.surface
        : roles.brightness == Brightness.dark
            ? shell.raised
            : shell.canvas;
    final ink = compact ? scheme.onSurface : shell.foreground;
    final muted = compact
        ? scheme.onSurfaceVariant
        : Color.lerp(shell.mutedForeground, ink, 0.48)!;
    final line = compact ? roles.hairline : Color.lerp(surface, muted, 0.18)!;
    final height = handlers.touch ? 48.0 : 40.0;
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(11));
    final small =
        TextStyle(color: muted, fontSize: 12.5, fontWeight: FontWeight.w600);
    final detail = TextStyle(color: muted, fontSize: 13.2);
    final rows = [
      (number('cardDeposit'), 'Abono de tarjetas', 'Abonos de tarjetas'),
      (
        number('operation'),
        'Pago con su venta o compra',
        'Pagos con su venta o compra'
      ),
      (number('rule'), 'Cargo con regla', 'Cargos con regla'),
      (number('person'), 'Por una persona', 'Por una persona'),
      (number('elsewhere'), 'En otra cartola', 'En otra cartola'),
    ];
    final body = Padding(
      padding: const EdgeInsets.all(AISurface.inset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(title, style: small)),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    movements == 1 ? '1 movimiento' : '$movements movimientos',
                    style: small,
                    textAlign: TextAlign.end)),
          ]),
          const SizedBox(height: 7),
          Text(
              '${reconciled == 1 ? '1 conciliado' : '$reconciled conciliados'} · $pending por aclarar',
              style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 15 : 18.5,
                  height: 1.25,
                  letterSpacing: -0.3)),
          if (!compact && reconciled > 0) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: line),
            for (final (n, one, many) in rows)
              if (n > 0) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(children: [
                    ConstrainedBox(
                        constraints: BoxConstraints(
                            minWidth:
                                MediaQuery.textScalerOf(context).scale(18)),
                        child: Text('$n',
                            style: small.copyWith(
                                color: ink,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                    const SizedBox(width: 8),
                    Expanded(child: Text(n == 1 ? one : many, style: detail)),
                  ]),
                ),
                Divider(height: 1, color: line),
              ],
          ],
          const SizedBox(height: 13),
          Wrap(spacing: 9, runSpacing: 8, children: [
            if (pending > 0)
              FilledButton(
                onPressed: clarify,
                style: FilledButton.styleFrom(
                  minimumSize: Size(0, height),
                  backgroundColor: compact ? scheme.primary : ink,
                  foregroundColor: compact ? scheme.onPrimary : surface,
                  visualDensity: VisualDensity.standard,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: shape,
                  textStyle: aiButtonText(context, 14, FontWeight.w700),
                ),
                child: Text('Aclarar $pending'),
              ),
            OutlinedButton(
              onPressed: () =>
                  openBankFromToday(context, item, solos: auto > 0),
              style: OutlinedButton.styleFrom(
                minimumSize: Size(0, height),
                foregroundColor: ink,
                side: BorderSide(color: Color.lerp(surface, muted, 0.55)!),
                visualDensity: VisualDensity.standard,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: shape,
                textStyle: aiButtonText(context, 14, FontWeight.w600),
              ),
              child: Text(switch (auto) {
                0 => 'Ver cartola',
                1 => 'Ver el conciliado',
                _ => 'Ver los $auto'
              }),
            ),
          ]),
        ],
      ),
    );
    if (compact) return body;
    return Material(
      key: const ValueKey('agent-today-bank-summary'),
      color: surface,
      borderRadius: BorderRadius.circular(16),
      child: body,
    );
  }
}
