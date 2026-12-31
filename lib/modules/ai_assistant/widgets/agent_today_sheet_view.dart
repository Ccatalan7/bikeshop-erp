import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../messaging/widgets/today_ask.dart';
import '../../tasks/models/today_turn.dart';
import '../../tasks/widgets/today_handoff_one.dart';
import '../../tasks/widgets/today_handoff_parts.dart' show TodayNote;
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_job_copy.dart';
import '../models/agent_today_pay_copy.dart';
import '../models/agent_today_sheet_copy.dart';
import '../models/today_claude_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_bill.dart';
import 'agent_today_buy.dart';
import 'agent_today_card.dart';
import 'agent_today_claude_quote.dart';
import 'agent_today_job.dart';
import 'agent_today_pending.dart';
import 'agent_today_reply.dart';
import 'agent_today_return.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_stock.dart';
import 'agent_today_transfer.dart';
import 'agent_today_wages.dart';
import 'agent_today_week.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

// La ficha de una cosa de «Hoy», dentro del mismo panel (dueño, 2026-12-29:
// «las navegaciones que esos botones producirían, los paneles a los cuales
// navegaría ahí mismo in-block… la forma para seguir el flujo de forma limpia»).
//
// Arriba, su nombre y las flechas para mirar las demás.
// Al medio, lo que hay que saber. Abajo, siempre a mano, el botón que la
// resuelve, y en «⋯» lo que se hace a veces. Resuelta, el botón lleva a la que
// sigue.
//
// Un solo botón a la vista (dueño, 2026-12-29: «no significa vomitar una
// infinidad de botones»). Medido ese día: de 41 toques en «Hoy», 38 fueron para
// hacer algo, 2 «No corresponde» y 1 «Después».

/// Cada tipo de fila con su ficha. Las que no tienen una propia muestran lo que
/// la lista ya sabía de ellas.
class AgentTodaySheetView extends StatelessWidget {
  const AgentTodaySheetView(
      {super.key, required this.now, required this.onRun});

  final DateTime now;
  final void Function(
    AgentTodayItem item,
    AgentTodayButton button,
    BuildContext anchor,
  ) onRun;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final item = controller.sheet.current(controller.today);
    if (item == null) return const SizedBox.shrink();
    final jobView = AgentTodayJobView.of(item);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: agentTodayShownLine(item, controller.today, now: now).title,
      child: _Seen(
        key: ValueKey('agent-today-sheet-${item.key}'),
        // Hecha en esos segundos, ya no la tiene nadie.
        onSeen: () {
          if (controller.sheet.outcome == null &&
              controller.sheet.isListed(controller.today)) {
            controller.opened(item);
          }
        },
        child: switch (item.kind) {
          AgentTodayKind.orderPay ||
          AgentTodayKind.orderNote =>
            AgentTodayTransfer(item: item, now: now),
          // Una base anterior al 2026-12-29 junta a todos los proveedores en una
          // fila: ésa abre la lista de «Compras».
          AgentTodayKind.stockBuy when item.turn != null =>
            AgentTodayBuy(item: item, now: now),
          _ when todayClaudeQuote(item) != null => AgentTodayClaudeQuote(
              item: item,
              work: todayClaudeQuote(item)!,
              now: now,
              onRun: onRun,
            ),
          _ when agentTodayNotesBill(item) =>
            AgentTodayBill(item: item, now: now),
          _ when agentTodayPaysWages(item) =>
            AgentTodayWages(item: item, now: now),
          _ when agentTodayAnswersHere(item) =>
            AgentTodayReply(item: item, now: now, onRun: onRun),
          _ when jobView != null => AgentTodayJobSheet(
              item: item, view: jobView, now: now, onRun: onRun),
          _ => _PlainSheet(item: item, now: now, onRun: onRun),
        },
      ),
    );
  }
}

/// Con unos segundos a la vista, los demás ven quién la tiene. Pasarla de largo
/// con las flechas no la toma.
class _Seen extends StatefulWidget {
  const _Seen({super.key, required this.onSeen, required this.child});

  final VoidCallback onSeen;
  final Widget child;

  @override
  State<_Seen> createState() => _SeenState();
}

class _SeenState extends State<_Seen> {
  late final _timer = Timer(const Duration(seconds: 3), () => widget.onSeen());

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// El nombre de la cosa abierta, en el encabezado de la barra. Entero: en el
/// panel del computador se cortaba justo a quién hay que transferirle.
class AgentTodaySheetTitle extends StatelessWidget {
  const AgentTodaySheetTitle({super.key, this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final item = controller.sheet.current(controller.today);
    final heading = item == null
        ? (over: null, title: 'Hoy')
        : agentTodaySheetHeading(item, controller.today, now: DateTime.now());
    final over = heading.over;
    final name = Text(
      heading.title,
      maxLines: over == null ? 2 : 1,
      overflow: over == null ? TextOverflow.ellipsis : null,
      style: style?.copyWith(height: 1.15),
    );
    // El encabezado no crece: con letra grande caben igual los dos renglones.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: over == null
          ? name
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  over,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                // Un nombre largo se achica antes que cortarse.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: name,
                ),
              ],
            ),
    );
  }
}

/// Las flechas para mirar las de al lado sin resolver ésta. Sin «2 de 6»: con el
/// avance del día y lo urgente ya eran tres cuentas distintas.
class AgentTodaySheetArrows extends StatelessWidget {
  const AgentTodaySheetArrows({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final sheet = controller.sheet;
    final before = sheet.neighbour(controller.today, -1);
    final after = sheet.neighbour(controller.today, 1);
    if (before == null && after == null) return const SizedBox.shrink();
    final touch = MediaQuery.sizeOf(context).width < 900;
    Widget arrow(IconData icon, String name, AgentTodayItem? to) => IconButton(
          key: ValueKey('agent-today-sheet-$name'),
          tooltip: name,
          visualDensity: VisualDensity.standard,
          constraints: BoxConstraints.tightFor(
              width: touch ? 44 : 28, height: touch ? 48 : 32),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          iconSize: 22,
          onPressed: to == null ? null : () => sheet.go(to),
          icon: Icon(icon),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      arrow(Icons.chevron_left, 'Anterior', before),
      arrow(Icons.chevron_right, 'Siguiente', after),
    ]);
  }
}

/// El botón grande de una ficha.
@immutable
class AgentTodaySheetAction {
  const AgentTodaySheetAction(this.label, this.onPressed, {this.busy = false});

  final String label;

  /// Recibe su lugar en la pantalla, para lo que se abre pegado a él. Nulo
  /// mientras no se puede.
  final void Function(BuildContext anchor)? onPressed;
  final bool busy;
}

/// Algo que se hace a veces con una fila de ese tipo. Va primero en «⋯».
@immutable
class AgentTodaySheetOption {
  const AgentTodaySheetOption(this.icon, this.label, this.onTap, {this.key});

  final Key? key;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// El armazón de toda ficha: lo que se lee, el pie con su botón y «⋯», y en qué
/// quedó una vez resuelta.
class AgentTodaySheetFrame extends StatefulWidget {
  const AgentTodaySheetFrame({
    super.key,
    required this.item,
    required this.now,
    required this.children,
    this.action,
    this.options = const [],
    this.after = const [],
    this.onDismissed,
    this.composer,
    this.startsAtEnd = false,
  });

  final AgentTodayItem item;
  final DateTime now;

  /// Lo que se lee, una tarjeta debajo de la otra.
  final List<Widget> children;

  /// Lo que se escribe antes de apretar el botón, pegado a él.
  final Widget? composer;

  /// Una conversación se abre en lo último que se dijo. Si cabe entera, parte de
  /// arriba como las demás.
  final bool startsAtEnd;

  /// Nulo si aquí no hay nada que apretar: se mira y se sigue.
  final AgentTodaySheetAction? action;

  /// Lo que se hace a veces con este tipo de fila, además de lo de todas.
  final List<AgentTodaySheetOption> options;

  /// Lo que queda a la vista después de resolverla.
  final List<Widget> after;

  /// Lo demás que cambia al sacarla por [String]. Devuelve cómo deshacerlo.
  final Future<Future<void> Function()?> Function(String reason)? onDismissed;

  @override
  State<AgentTodaySheetFrame> createState() => _AgentTodaySheetFrameState();
}

class _AgentTodaySheetFrameState extends State<AgentTodaySheetFrame> {
  final _reason = TextEditingController();
  bool _writesReason = false;
  bool _undoing = false;

  /// Abrirla ya cuenta como tocarla y la lista deja de preguntarlo: aquí se
  /// sigue viendo mientras se mira.
  late final _stale =
      agentTodayAsksIfStands(widget.item) ? widget.item.doubt : null;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  AgentTodayController get _today => context.read<AgentTodayController>();

  void _toList() => context.read<RightToolbarService>().closeAssistantPage();

  /// La decisión se guarda atrás: la ficha dice en qué quedó al tiro, y si no
  /// se pudo guardar vuelve a estar por hacer.
  Future<void> _mark(
    AgentTodayDecision decision, {
    required String said,
    String? detail,
    DateTime? until,
    String? note,
    AgentTodayWait? wait,
  }) async {
    final today = _today;
    final sheet = today.sheet;
    final item = widget.item;
    // «Después» deja para después todo lo de ese trabajo; «No corresponde»,
    // sólo esto.
    final items = decision == AgentTodayDecision.later
        ? today.today?.cards
                .where((card) => card.key == item.key)
                .firstOrNull
                ?.items ??
            [item]
        : [item];
    Future<void> Function()? undoRest;
    sheet.finish(AgentTodayOutcome(said, detail: detail, undo: () async {
      if (await today.markAll(items, AgentTodayDecision.back) != null) {
        return 'No se pudo deshacer';
      }
      await undoRest?.call();
      // La fila ya está de vuelta cuando la ficha se reabre.
      await today.refresh(quiet: true);
      return null;
    }));
    final error = wait == null
        ? await today.markAll(items, decision, until: until, note: note)
        : await today.waitFor(items, wait);
    if (error != null) {
      sheet.takeBack(item.key);
      if (sheet.item?.key == item.key) sheet.showProblem('No se pudo guardar');
      return;
    }
    if (note != null) undoRest = await widget.onDismissed?.call(note);
  }

  void _dismiss(String reason) => unawaited(_mark(
        AgentTodayDecision.dismissed,
        said: 'Fuera de la lista',
        detail: reason,
        note: reason,
      ));

  Future<void> _undo(AgentTodayOutcome outcome) async {
    if (_undoing) return;
    setState(() => _undoing = true);
    final sheet = _today.sheet..showProblem(null);
    final key = sheet.item?.key;
    try {
      final problem = await outcome.undo!();
      if (problem == null && key != null) sheet.takeBack(key);
      if (sheet.item?.key == key) sheet.showProblem(problem);
    } finally {
      if (mounted) setState(() => _undoing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final sheet = controller.sheet;
    // Otro la resolvió, o el trabajo ya siguió: lo que se veía queda a la vista
    // y se sigue con la próxima.
    final gone = controller.today != null &&
        !sheet.isListed(controller.today) &&
        !controller.isBusy(widget.item.key);
    final outcome = sheet.outcome ??
        (gone ? const AgentTodayOutcome('Ya no está pendiente') : null);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _content(
              // Cada paso parte de arriba; lo que se conversa no se mueve
              // porque se abra «⋯».
              key: ValueKey((
                widget.item.key,
                outcome != null,
                widget.startsAtEnd ? null : sheet.step,
              )),
              fromEnd: widget.startsAtEnd && outcome == null,
              children: outcome == null
                  ? [
                      if (sheet.step != AgentTodaySheetStep.note) ...[
                        _Whose(item: widget.item, now: widget.now),
                        if (_stale case final stale?)
                          _StillStands(
                            days: stale.days,
                            onDismiss: () =>
                                sheet.showStep(AgentTodaySheetStep.dismiss),
                          ),
                        TodayAskBox(
                          item: widget.item,
                          now: widget.now,
                          place: TodayAskPlace.talk,
                          canWrite: !widget.startsAtEnd,
                        ),
                      ],
                      ...widget.children,
                      if (!widget.startsAtEnd &&
                          sheet.step != AgentTodaySheetStep.note &&
                          sheet.step != AgentTodaySheetStep.handoff)
                        TodayAskBox(
                          item: widget.item,
                          now: widget.now,
                          place: TodayAskPlace.ask,
                        ),
                    ]
                  : [
                      _Receipt(
                        outcome: outcome,
                        onUndo: outcome.undo == null || _undoing
                            ? null
                            : () => unawaited(_undo(outcome)),
                      ),
                      if (sheet.outcome == null)
                        ...widget.children
                      else
                        ...widget.after,
                    ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sheet.notice case final notice?) _Notice(notice),
                  if (outcome == null)
                    _open(controller)
                  else
                    _resolved(controller, outcome),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content({
    required Key key,
    required bool fromEnd,
    required List<Widget> children,
  }) {
    final list = ListView(
      key: key,
      reverse: fromEnd,
      shrinkWrap: fromEnd,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      children: fromEnd ? children.reversed.toList() : children,
    );
    return fromEnd ? Align(alignment: Alignment.topCenter, child: list) : list;
  }

  /// La tarjeta entera si es la de un trabajo; suelta, sólo ella.
  AgentTodayCard _card(AgentTodayController controller) =>
      controller.today?.cards
          .where((card) => card.key == widget.item.key)
          .firstOrNull ??
      AgentTodayCard(widget.item);

  /// A quién se la deja. Trae su propio botón grande.
  Widget _handoff(AgentTodayController controller) => TodayHandoffOne(
        card: _card(controller),
        clock: () => widget.now,
        onDone: (done) => controller.sheet.finish(AgentTodayOutcome(
          done.title,
          detail: done.detail,
          undo: done.undo == null
              ? null
              : () async => await done.undo!() ? null : 'No se pudo deshacer',
        )),
      );

  Widget _open(AgentTodayController controller) {
    final sheet = controller.sheet;
    final action = widget.action;
    final step = sheet.step;
    if (step == AgentTodaySheetStep.handoff) return _handoff(controller);
    final next = action == null ? sheet.next(controller.today) : null;
    // Los datos que faltan se llenan y ya: nada que elegir alrededor.
    final hasMore = step != AgentTodaySheetStep.note;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        switch (step) {
          AgentTodaySheetStep.more => _more(controller),
          AgentTodaySheetStep.later => _later(controller),
          AgentTodaySheetStep.dismiss => _why(),
          _ => widget.composer ?? const SizedBox.shrink(),
        },
        Row(children: [
          Expanded(
            child: action != null
                ? Builder(
                    builder: (anchor) => _BigButton(
                      key: const ValueKey('agent-today-sheet-action'),
                      label: action.label,
                      busy: action.busy || controller.isBusy(widget.item.key),
                      onPressed: action.onPressed == null
                          ? null
                          : () => action.onPressed!(anchor),
                    ),
                  )
                : _BigButton(
                    key: const ValueKey('agent-today-sheet-next'),
                    label:
                        next == null ? 'Volver a la lista' : _nextLabel(next),
                    quiet: true,
                    onPressed: next == null ? _toList : () => sheet.go(next),
                  ),
          ),
          if (hasMore) ...[
            const SizedBox(width: 8),
            _MoreButton(
              isOpen: step != null,
              side: touch ? 50 : 42,
              onPressed: () {
                setState(() => _writesReason = false);
                sheet.showStep(step == null ? AgentTodaySheetStep.more : null);
              },
            ),
          ],
        ]),
      ],
    );
  }

  /// Lo que se hace a veces, en el mismo pie: nada flota sobre la ficha.
  Widget _more(AgentTodayController controller) {
    final sheet = controller.sheet;
    // Ya espera la cartola: ni se deja para después ni se le pasa a otro.
    final waits = controller.today?.waitsStatement(widget.item.key) ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final option in widget.options)
            _MoreRow(
              key: option.key,
              icon: option.icon,
              label: option.label,
              onTap: () {
                sheet.showStep(null);
                option.onTap();
              },
            ),
          if (!waits)
            _MoreRow(
              key: const ValueKey('agent-today-sheet-later'),
              icon: Icons.schedule,
              label: 'Después',
              onTap: () => sheet.showStep(AgentTodaySheetStep.later),
            ),
          if (!waits &&
              TodayHandoffOne.isAvailable(controller.today, _card(controller)))
            _MoreRow(
              key: const ValueKey('agent-today-sheet-handoff'),
              icon: Icons.person_outline,
              label: 'Pasar a alguien',
              onTap: () => sheet.showStep(AgentTodaySheetStep.handoff),
            ),
          _MoreRow(
            key: const ValueKey('agent-today-sheet-dismiss'),
            icon: Icons.do_not_disturb_alt_outlined,
            label: 'No corresponde',
            onTap: () => sheet.showStep(AgentTodaySheetStep.dismiss),
          ),
        ],
      ),
    );
  }

  Widget _resolved(AgentTodayController controller, AgentTodayOutcome outcome) {
    final sheet = controller.sheet;
    final next = sheet.next(controller.today);
    return _BigButton(
      key: const ValueKey('agent-today-sheet-next'),
      label: next == null ? 'Volver a la lista' : _nextLabel(next),
      onPressed: next == null ? _toList : () => sheet.go(next),
    );
  }

  String _nextLabel(AgentTodayItem next) => 'Siguiente: '
      '${agentTodayShownLine(next, _today.today, now: widget.now).title}';

  Widget _later(AgentTodayController controller) {
    if (widget.item.ways.isEmpty) return _untilWhen(controller);
    return AgentTodayReturnWays(
      ways: widget.item.ways,
      now: widget.now,
      onChoose: (wait) => unawaited(_mark(
        AgentTodayDecision.later,
        said: agentTodayWaitSaid(wait, now: widget.now),
        detail: agentTodayWaitLimit(wait, now: widget.now),
        wait: wait,
      )),
    );
  }

  Widget _untilWhen(AgentTodayController controller) => _Options(
        title: 'Para cuándo',
        children: [
          for (final option
              in agentTodayLaterOptions(controller.today, now: widget.now))
            AgentTodaySheetChip(
              label: option.label,
              onTap: () => unawaited(_mark(
                AgentTodayDecision.later,
                said: option.said,
                until: option.until,
              )),
            ),
        ],
      );

  Widget _why() => _Options(
        title: 'Por qué',
        children: _writesReason
            ? [_ReasonField(controller: _reason, onDone: _dismiss)]
            : [
                for (final reason in agentTodayDismissReasons(widget.item))
                  AgentTodaySheetChip(
                    label: reason,
                    onTap: () => _dismiss(reason),
                  ),
                AgentTodaySheetChip(
                  label: 'Otra cosa',
                  onTap: () => setState(() => _writesReason = true),
                ),
              ],
      );
}

class _ReasonField extends StatelessWidget {
  const _ReasonField({required this.controller, required this.onDone});

  final TextEditingController controller;
  final ValueChanged<String> onDone;

  @override
  Widget build(BuildContext context) {
    void done() {
      final text = controller.text.trim();
      onDone(text.isEmpty ? 'Otra cosa' : text);
    }

    return Row(children: [
      Expanded(
        child: TextField(
          key: const ValueKey('agent-today-sheet-reason'),
          controller: controller,
          autofocus: true,
          maxLength: 160,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => done(),
          decoration: const InputDecoration(
            labelText: 'Motivo',
            counterText: '',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
      ),
      const SizedBox(width: 8),
      AgentTodaySheetButton(label: 'Listo', onPressed: done),
    ]);
  }
}

class _Options extends StatelessWidget {
  const _Options({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 9),
            Wrap(spacing: 8, runSpacing: 8, children: children),
          ],
        ),
      );
}

/// Un solo botón grande por ficha, siempre en el mismo lugar.
class _BigButton extends StatelessWidget {
  const _BigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.quiet = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  /// Sigue el recorrido, no resuelve nada: no compite con el que sí.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = MediaQuery.sizeOf(context).width < 900;
    final fill = quiet ? AIRowButton.fillOf(scheme) : scheme.onSurface;
    final ink = quiet ? scheme.onSurface : scheme.surface;
    return Semantics(
      button: true,
      enabled: onPressed != null && !busy,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: ink,
          disabledBackgroundColor: busy ? fill : scheme.surfaceContainerHighest,
          disabledForegroundColor: busy ? ink : roles.disabledForeground,
          visualDensity: VisualDensity.standard,
          minimumSize: Size.fromHeight(touch ? 50 : 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: aiButtonText(context, touch ? 16 : 14.5, FontWeight.w700),
        ),
        child: Stack(alignment: Alignment.center, children: [
          Opacity(
            opacity: busy ? 0 : 1,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (busy)
            SizedBox.square(
              dimension: 17,
              child: CircularProgressIndicator(strokeWidth: 2, color: ink),
            ),
        ]),
      ),
    );
  }
}

/// Lo que no se pudo hacer, o lo que cambió, sobre el botón que lo reintenta.
class _Notice extends StatelessWidget {
  const _Notice(this.notice);

  final AgentTodaySheetNotice notice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = notice.isProblem ? scheme.error : scheme.onSurface;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
        child: Row(children: [
          Icon(notice.isProblem ? Icons.error_outline : Icons.info_outline,
              size: 19, color: ink),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              notice.text,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// «⋯»: lo que se hace a veces.
class _MoreButton extends StatelessWidget {
  const _MoreButton({
    required this.isOpen,
    required this.side,
    required this.onPressed,
  });

  final bool isOpen;
  final double side;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      expanded: isOpen,
      child: IconButton(
        key: const ValueKey('agent-today-sheet-more'),
        tooltip: isOpen ? 'Cerrar' : 'Más opciones',
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: AIRowButton.fillOf(scheme),
          foregroundColor: scheme.onSurface,
          visualDensity: VisualDensity.standard,
          fixedSize: Size.square(side),
          minimumSize: Size.square(side),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
        icon: Icon(isOpen ? Icons.close : Icons.more_horiz, size: 22),
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? 48 : 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(children: [
              Icon(icon, size: 21, color: scheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// De quién es ahora: quién más la tiene abierta, a quién se la dejaron y con
/// qué nota. Va primero, antes de hacer lo que otro ya está haciendo.
class _Whose extends StatelessWidget {
  const _Whose({required this.item, required this.now});

  final AgentTodayItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final today = controller.today;
    final doing = controller.doingOf(item);
    final viewerId =
        today?.team?.viewer(phone: DeviceIdentity.isPhone)?.employeeId;
    final lines = [
      if (item.wait case final wait?)
        [
          agentTodayWaitSaid(wait, now: now),
          if (agentTodayWaitLimit(wait, now: now) case final limit?) limit,
        ].join(' · '),
      if (item.returned case final returned?)
        if (agentTodayReturnedText(returned, now: now) case final text?) text,
      if (doing != null) agentTodayDoingText(doing, now: now),
      if (todayGivenBy(item, viewerId: viewerId, now: now) case final by?) by,
      for (final fact in todayHolderFacts(item, viewerId: viewerId, now: now))
        agentTodaySentence(fact.text),
    ];
    final note = todayNoteOf(item);
    if (lines.isEmpty && note == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AISurface(
        key: const ValueKey('agent-today-sheet-whose'),
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.person_outline, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in lines)
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (note != null)
                  Padding(
                    padding: EdgeInsets.only(top: lines.isEmpty ? 0 : 8),
                    child: TodayNote(note),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Nadie la ha tocado en días. Si todavía va, se hace con el botón de abajo; si
/// no, se saca de aquí, sin buscarlo en «⋯».
class _StillStands extends StatelessWidget {
  const _StillStands({required this.days, required this.onDismiss});

  final int? days;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => AgentTodaySheetCard(children: [
        AgentTodaySheetRow(
          key: const ValueKey('agent-today-sheet-stands'),
          title: agentTodaySentence(agentTodayStillText(days)),
          trailing: AILink(
            key: const ValueKey('agent-today-sheet-stands-no'),
            label: 'No corresponde',
            touch: MediaQuery.sizeOf(context).width < 900,
            onPressed: onDismiss,
          ),
        ),
      ]);
}

/// En qué quedó.
class _Receipt extends StatelessWidget {
  const _Receipt({required this.outcome, required this.onUndo});

  final AgentTodayOutcome outcome;

  /// Nulo si no se deshace desde aquí, o mientras corre.
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('agent-today-sheet-receipt'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: EdgeInsets.fromLTRB(AISurface.inset, 10,
            outcome.undo == null ? AISurface.inset : AISurface.inset - 8, 10),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          Icon(Icons.check, size: 24, color: tone.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  outcome.title,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (outcome.detail case final detail?)
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 13.3,
                      height: 1.4,
                      color: tone.onContainer,
                    ),
                  ),
              ],
            ),
          ),
          if (outcome.undo != null)
            AILink(
              key: const ValueKey('agent-today-sheet-undo'),
              label: 'Deshacer',
              touch: touch,
              color: tone.onContainer,
              onPressed: onUndo,
            )
          else
            SizedBox(height: touch ? 48 : 32),
        ]),
      ),
    );
  }
}

/// La ficha de lo que no tiene una propia: por qué está en la lista, su plata,
/// lo que se dijo en el chat, lo que falta y su contenido si es una lista.
class _PlainSheet extends StatelessWidget {
  const _PlainSheet({
    required this.item,
    required this.now,
    required this.onRun,
  });

  final AgentTodayItem item;
  final DateTime now;
  final void Function(AgentTodayItem, AgentTodayButton, BuildContext) onRun;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final line = agentTodayShownLine(item, controller.today, now: now);
    final messages = agentTodayMessages(item);
    final lack = agentTodayLack(item);
    final detail = item.ask?.detail ?? item.task?.detail;
    final busy = controller.isBusy(item.key);
    final week = item.week;
    final reasons = agentTodayReasons(item, line, now: now);
    const body = EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14);

    Widget card(Widget child, {EdgeInsets padding = body}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AISurface(padding: padding, child: child),
        );

    final primary = line.primary;
    final AgentTodaySheetAction? action;
    if (week != null) {
      // La semana se mira y ya.
      action = AgentTodaySheetAction('Listo', (_) {
        final sheet = controller.sheet;
        sheet.finish(AgentTodayOutcome('Vista', undo: () async {
          if (await controller.mark(item, AgentTodayDecision.back) != null) {
            return 'No se pudo deshacer';
          }
          await controller.refresh(quiet: true);
          return null;
        }));
        unawaited(() async {
          final error = await controller.mark(item, AgentTodayDecision.done);
          if (error != null) sheet.takeBack(item.key);
        }());
      });
    } else if (primary == null || primary.action == AgentTodayAction.openHere) {
      action = null;
    } else {
      action = AgentTodaySheetAction(agentTodaySheetActionLabel(item, primary),
          (anchor) => onRun(item, primary, anchor));
    }

    return AgentTodaySheetFrame(
      item: item,
      now: now,
      action: action,
      options: [
        if (item.part?.heard != null)
          AgentTodaySheetOption(
            Icons.close,
            'Todavía no se pide',
            () => onRun(
              item,
              const AgentTodayButton(
                  'Todavía no se pide', AgentTodayAction.notOrdered),
              context,
            ),
            key: const ValueKey('agent-today-sheet-not-ordered'),
          ),
      ],
      children: [
        if (_Why.hasAny(line, reasons))
          card(_Why(line: line, reasons: reasons)),
        if (messages.isNotEmpty)
          card(
            AgentTodayMessages(
              item: item,
              messages: messages,
              now: now,
              padding: body,
              background: scheme.surface,
              foreground: scheme.onSurface,
              muted: scheme.onSurfaceVariant,
              rule: VinabikeThemeRoles.of(context).hairline,
            ),
            padding: EdgeInsets.zero,
          ),
        if (lack != null)
          card(
            AgentTodayPendingBox(
              lack: lack,
              side: AISurface.inset,
              background: scheme.surface,
              foreground: scheme.onSurface,
              muted: scheme.onSurfaceVariant,
              touch: touch,
              onAdd: busy ? null : (button) => onRun(item, button, context),
            ),
            padding: EdgeInsets.zero,
          ),
        if (detail != null)
          card(Text(
            detail,
            style:
                TextStyle(fontSize: 14, height: 1.45, color: scheme.onSurface),
          )),
        if (item.kind == AgentTodayKind.stockCheck)
          card(AgentTodayShelf(needs: item.needs)),
        if (item.kind == AgentTodayKind.stockShort)
          card(AgentTodayShortList(needs: item.needs)),
        if (week != null) card(AgentTodayWeek(week: week)),
        if (item.same.isNotEmpty) AgentTodaySheetAlso(item: item),
        if (line.secondary case final secondary?)
          AgentTodaySheetCard(children: [
            Builder(
              builder: (anchor) => AgentTodaySheetRow(
                key: const ValueKey('agent-today-sheet-other'),
                title: _otherLabel(secondary),
                trailing: Icon(Icons.chevron_right,
                    size: 22, color: scheme.onSurfaceVariant),
                onTap: busy ? null : () => onRun(item, secondary, anchor),
              ),
            ),
          ]),
      ],
    );
  }

  /// «Abrir» a secas no dice qué se abre cuando está solo en su tarjeta.
  String _otherLabel(AgentTodayButton button) => switch (button.action) {
        AgentTodayAction.openJob => switch (item.job?.number) {
            final number? => 'Abrir $number',
            null => 'Abrir el trabajo',
          },
        AgentTodayAction.openCustomer => 'Abrir su ficha',
        AgentTodayAction.openTask => 'Abrir la tarea',
        AgentTodayAction.openParts => 'Ver sus repuestos',
        _ => button.label,
      };
}

/// Lo demás igual que va junto en la misma fila.
class AgentTodaySheetAlso extends StatelessWidget {
  const AgentTodaySheetAlso({super.key, required this.item});

  final AgentTodayItem item;

  @override
  Widget build(BuildContext context) =>
      AgentTodaySheetCard(title: 'También', children: [
        for (final other in item.same)
          AgentTodaySheetRow(
            title: other.number ??
                switch (other.on) {
                  final on? =>
                    'Del ${agentTodayDate(on).split(' ').skip(1).join(' ')}',
                  null => 'Otra igual',
                },
            value: other.amount == null ? null : jobStepMoney(other.amount!),
          ),
      ]);
}

/// Por qué está en la lista, con su plata.
class _Why extends StatelessWidget {
  const _Why({required this.line, required this.reasons});

  final AgentTodayLine line;

  /// Lo que la pone donde está y la fila no dice.
  final List<String> reasons;

  /// El nombre a secas ya está en el encabezado.
  static bool hasAny(AgentTodayLine line, List<String> reasons) =>
      _money(line) != null ||
      _facts(line).isNotEmpty ||
      reasons.isNotEmpty ||
      line.label != line.title;

  static double? _money(AgentTodayLine line) =>
      line.change == null ? line.money : null;

  /// Sin lo que ya dicen el motivo, el monto o lo que va más abajo.
  static List<AgentTodayFact> _facts(AgentTodayLine line) {
    final label = line.label.toLowerCase();
    return [
      for (final fact in line.facts)
        if ((_money(line) == null || !fact.money) &&
            !fact.inBody &&
            !label.contains(fact.text.toLowerCase()))
          fact,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final money = _money(line);
    final facts = [
      ..._facts(line),
      for (final reason in reasons) AgentTodayFact(reason),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(line.icon, size: 20, color: scheme.onSurfaceVariant),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.label,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (money != null)
                Text(
                  [jobStepMoney(money), line.moneyNote].nonNulls.join(' '),
                  style: TextStyle(
                    fontSize: 27,
                    height: 1.25,
                    letterSpacing: -0.6,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (facts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AgentTodayFacts(
                      facts: facts, urgentFirst: true, maxLines: null),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
