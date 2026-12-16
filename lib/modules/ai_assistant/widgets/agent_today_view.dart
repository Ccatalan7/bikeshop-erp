import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../bikeshop/services/job_next_step_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_questions.dart';
import 'agent_today_runner.dart';
import 'agent_today_stock.dart';
import 'agent_today_week.dart';
import 'ai_row_button.dart';

/// «Hoy»: lo que toca hacer en el taller, en orden y con su botón listo
/// (dueño, 2026-12-16: «una sección activa, que no que se le tenga que estar
/// preguntando… con las acciones listas para simplemente aprobarlas»).
///
/// Arriba va lo que toca ahora; debajo, el resto del día por partes. Tocar una
/// fila la abre ahí mismo, con lo que dijo el cliente y lo demás que se puede
/// hacer. Las filas salen de `agent_today_v1`; los textos, de
/// [agentTodayLine]; los botones, de [runAgentTodayAction].
class AgentTodayView extends StatefulWidget {
  const AgentTodayView({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  @override
  State<AgentTodayView> createState() => _AgentTodayViewState();
}

/// Las filas de «Hoy» y lo que hace cada botón: lo mismo en su pestaña y
/// dentro del chat.
mixin _TodayRows<T extends StatefulWidget> on State<T> {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final AppLifecycleListener _lifecycle;

  /// La fila abierta, una a la vez.
  String? _openKey;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _today.refreshSoon);
    _today.attach();
    // Un paso dado en la tabla, en el trabajo o en el chat cambia la lista.
    JobNextStepService.shared.addListener(_today.refreshSoon);
  }

  @override
  void dispose() {
    JobNextStepService.shared.removeListener(_today.refreshSoon);
    _lifecycle.dispose();
    _today.detach();
    super.dispose();
  }

  void _toggle(String key) =>
      setState(() => _openKey = _openKey == key ? null : key);

  void _run(AgentTodayItem item, AgentTodayButton button, BuildContext anchor) {
    if (button.action == AgentTodayAction.answerQuestions ||
        button.action == AgentTodayAction.openHere) {
      _toggle(item.key);
      return;
    }
    unawaited(runAgentTodayAction(
      context,
      item: item,
      button: button,
      anchorContext: anchor,
    ));
  }

  Widget _row(
    AgentTodayController controller,
    AgentTodayItem item, {
    required DateTime now,
    double inset = 20,
  }) =>
      _TodayRow(
        key: ValueKey('agent-today-${item.key}'),
        item: item,
        line: agentTodayLine(item, now: now),
        open: _openKey == item.key,
        busy: controller.isBusy(item.key),
        touch: MediaQuery.sizeOf(context).width < 900,
        inset: inset,
        onToggle: () => _toggle(item.key),
        onRun: (button, anchor) => _run(item, button, anchor),
        onMark: (decision) =>
            unawaited(markAgentTodayItem(context, item, decision)),
      );
}

class _AgentTodayViewState extends State<AgentTodayView>
    with _TodayRows<AgentTodayView> {
  bool _showsCalm = false;
  bool _showsDone = false;
  bool _showsEvents = false;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final today = controller.today;
    if (today == null) {
      return controller.loadError == null
          ? const Center(child: BrandedLoading(size: 96))
          : _Empty(
              icon: Icons.cloud_off_outlined,
              title: 'No cargó',
              action: 'Reintentar',
              onAction: () => unawaited(controller.refresh()),
            );
    }
    final now = widget.clock().toUtc();
    final touch = MediaQuery.sizeOf(context).width < 900;
    final lead = _lead(today, now);

    final sections = <Widget>[];
    for (final group in AgentTodayGroup.values) {
      final items = [
        for (final item in today.of(group))
          if (item.key != lead?.key) item,
      ];
      if (items.isEmpty) continue;
      final freight = group == AgentTodayGroup.coming
          ? items.fold<double>(0, (sum, item) => sum + (item.order?.due ?? 0))
          : 0.0;
      final calm = group == AgentTodayGroup.calm;
      final shown = calm && !_showsCalm && items.length > 4
          ? items.take(3).toList()
          : items;
      sections.addAll([
        _SectionTitle(
          title: agentTodayGroupTitle(group, today, now: now),
          trailing: freight > 0
              ? 'Flete ${jobStepMoney(freight)}'
              : '${items.length}',
        ),
        for (final (index, item) in shown.indexed) ...[
          if (index > 0) const _RowLine(),
          _row(controller, item, now: now),
        ],
        if (shown.length < items.length)
          _MoreButton(
            label: 'Ver ${items.length - shown.length} más',
            onTap: () => setState(() => _showsCalm = true),
          ),
      ]);
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        key: const PageStorageKey('agent-today'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          _Header(today: today, now: now, name: _name(controller, today)),
          if (lead != null)
            _LeadCard(
              key: ValueKey('agent-today-lead-${lead.key}'),
              item: lead,
              line: agentTodayLine(lead, now: now),
              busy: controller.isBusy(lead.key),
              touch: touch,
              onRun: (button, anchor) => _run(lead, button, anchor),
              onMark: (decision) =>
                  unawaited(markAgentTodayItem(context, lead, decision)),
              questions:
                  _openKey == lead.key && lead.kind == AgentTodayKind.questions,
            ),
          if (today.items.isEmpty)
            const _Empty(icon: Icons.done_all, title: 'Nada pendiente'),
          ...sections,
          if (today.later > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Text(
                today.later == 1
                    ? '1 para el próximo día'
                    : '${today.later} para el próximo día',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (today.done.isNotEmpty)
            _Disclosure(
              key: const ValueKey('agent-today-done'),
              icon: Icons.check,
              tone: VinabikeThemeRoles.of(context).success.accent,
              title: 'Hecho hoy',
              count: today.done.length,
              open: _showsDone,
              onToggle: () => setState(() => _showsDone = !_showsDone),
              children: [
                for (final done in today.done)
                  _PastLine(
                    key: ValueKey('agent-today-done-${done.key}'),
                    clock: agentTodayClock(done.at),
                    text: done.title,
                    detail: agentTodayProof(done, now: now),
                    actionLabel:
                        done.reopenId == null ? null : 'Volver a abrir',
                    onAction: controller.isBusy(done.key)
                        ? null
                        : () => unawaited(reopenAgentTodayItem(context, done)),
                  ),
              ],
            ),
          if (today.events.isNotEmpty)
            _Disclosure(
              key: const ValueKey('agent-today-events'),
              icon: Icons.bolt_outlined,
              title: 'Automático',
              count: today.events.length,
              open: _showsEvents,
              onToggle: () => setState(() => _showsEvents = !_showsEvents),
              children: [
                for (final event in today.events)
                  _PastLine(
                    clock: agentTodayWhen(event.at, now: now),
                    text: agentTodayEventText(event),
                    detail: event.text,
                    onTap: event.conversationId == null
                        ? null
                        : () => context
                            .read<RightToolbarService>()
                            .openChat(event.conversationId!),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Lo que toca ahora. Quien dijo una hora exacta y está por llegar pasa
  /// adelante; una franja («en la mañana») no, porque taparía la lista hasta
  /// que llegue.
  AgentTodayItem? _lead(AgentToday today, DateTime now) {
    for (final item in today.items) {
      if (agentTodayIsDueNow(item, now: now)) return item;
    }
    for (final item in today.items) {
      if (item.kind == AgentTodayKind.sourceDown) continue;
      if (item.group == AgentTodayGroup.first ||
          item.group == AgentTodayGroup.workshop) {
        return item;
      }
    }
    return null;
  }

  /// Quien marcó la entrada en este equipo; si no, quien tiene la sesión. La
  /// cuenta del taller no es una persona.
  String? _name(AgentTodayController controller, AgentToday today) {
    final welcomed = controller.welcomeName;
    if (welcomed != null) return welcomed;
    final profile = context.watch<CurrentUserProfileService?>()?.profile;
    final person = profile?.employee != null || today.isOwner;
    final name = person ? profile?.displayName.trim() ?? '' : '';
    return name.isEmpty ? null : name.split(RegExp(r'\s+')).first;
  }
}

/// Lo primero de «Hoy» dentro del chat del asistente (2026-12-16): las mismas
/// filas, con sus botones, y el camino a la lista entera.
class AgentTodayPeek extends StatefulWidget {
  const AgentTodayPeek({
    super.key,
    required this.onSeeAll,
    this.count = 5,
    this.clock = DateTime.now,
  });

  final VoidCallback onSeeAll;
  final int count;
  final DateTime Function() clock;

  @override
  State<AgentTodayPeek> createState() => _AgentTodayPeekState();
}

class _AgentTodayPeekState extends State<AgentTodayPeek>
    with _TodayRows<AgentTodayPeek> {
  static const double _inset = 14;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final controller = context.watch<AgentTodayController>();
    final today = controller.today;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final quiet = TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant);
    if (today == null) {
      final failed = controller.loadError != null;
      return Padding(
        padding: const EdgeInsets.fromLTRB(_inset, 4, 6, 4),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              if (failed)
                Expanded(child: Text('«Hoy» no cargó', style: quiet))
              else
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              if (failed)
                _LinkButton(
                  label: 'Reintentar',
                  touch: touch,
                  onPressed: () => unawaited(controller.refresh()),
                ),
            ],
          ),
        ),
      );
    }
    final now = widget.clock().toUtc();
    final items = [
      for (final item in today.items)
        if (item.kind != AgentTodayKind.sourceDown &&
            item.group != AgentTodayGroup.coming)
          item,
    ];
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(_inset),
        child: Text('Nada pendiente', style: quiet),
      );
    }
    final total = today.remaining;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        for (final (index, item) in items.take(widget.count).indexed) ...[
          if (index > 0) const _RowLine(inset: _inset),
          _row(controller, item, now: now, inset: _inset),
        ],
        if (items.length > widget.count) ...[
          const _RowLine(inset: _inset, indent: 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(_inset - 8, 4, _inset - 8, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _LinkButton(
                // Lo «Con calma» no cuenta en el día, pero también está allá.
                label:
                    total > widget.count ? 'Ver las $total de hoy' : 'Ver todo',
                touch: touch,
                onPressed: widget.onSeeAll,
              ),
            ),
          ),
        ] else
          const SizedBox(height: 4),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.today, required this.now, this.name});

  final AgentToday today;
  final DateTime now;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final remaining = today.remaining;
    final done = today.doneCount;
    final total = remaining + done;
    final opens = today.opensAt;
    final closes = today.closesAt;
    final hours = opens == null || closes == null
        ? 'cerrado'
        : now.isBefore(opens)
            ? 'abre ${agentTodayClock(opens)}'
            : now.isBefore(closes)
                ? 'cierra ${agentTodayClock(closes)}'
                : 'cerrado';
    final greeting = agentTodayGreeting(now);
    final title = remaining == 0 && done > 0
        ? 'Día al día'
        : name == null
            ? greeting
            : '$greeting, $name';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${agentTodayDate(shopTime(now))} · $hours',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          if (total > 0) ...[
            const SizedBox(height: 13),
            Semantics(
              label: '$done de $total',
              excludeSemantics: true,
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        for (var index = 0; index < total; index++) ...[
                          if (index > 0) const SizedBox(width: 3),
                          Expanded(
                            child: Container(
                              height: 5,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(3),
                                color: index < done
                                    ? scheme.primary
                                    : roles.hairline,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$done de $total',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que toca ahora, sobre el color del marco de la app.
class _LeadCard extends StatelessWidget {
  const _LeadCard({
    super.key,
    required this.item,
    required this.line,
    required this.busy,
    required this.touch,
    required this.onRun,
    required this.onMark,
    this.questions = false,
  });

  final AgentTodayItem item;
  final AgentTodayLine line;
  final bool busy;
  final bool touch;
  final void Function(AgentTodayButton button, BuildContext anchor) onRun;
  final ValueChanged<AgentTodayDecision> onMark;
  final bool questions;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final dark = roles.brightness == Brightness.dark;
    final surface = dark ? shell.raised : shell.canvas;
    final muted = shell.mutedForeground;
    final money = line.money == null
        ? null
        : [jobStepMoney(line.money!), line.moneyNote].nonNulls.join(' ');
    final facts = [
      for (final fact in line.facts)
        // El motivo y el monto ya van arriba.
        if (fact.text.toLowerCase() != line.label.toLowerCase() &&
            (money == null || !fact.text.contains(money)))
          fact.text,
    ].join(' · ');
    final height = touch ? 48.0 : 40.0;
    final buttonText = aiButtonText(context, touch ? 15 : 14, FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(16),
          border: dark ? Border.all(color: shell.edge) : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 15, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.15,
                          color: muted,
                        ),
                      ),
                    ),
                    if (money != null)
                      Text(
                        money,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: shell.foreground,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 9),
                child: Text(
                  line.heading ?? line.title,
                  style: TextStyle(
                    fontSize: 18.5,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: shell.foreground,
                  ),
                ),
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: Text(
                    facts,
                    style: TextStyle(fontSize: 13, height: 1.4, color: muted),
                  ),
                ),
              ],
              if (line.quote != null) ...[
                const SizedBox(height: 11),
                Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: _Quote(
                    text: line.quote!,
                    background: dark ? shell.canvas : shell.raised,
                    foreground: shell.foreground,
                  ),
                ),
              ],
              const SizedBox(height: 13),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 9,
                      runSpacing: 8,
                      children: [
                        if (line.primary != null)
                          Builder(
                            builder: (anchor) => FilledButton(
                              key: ValueKey('agent-today-run-${item.key}'),
                              onPressed: busy
                                  ? null
                                  : () => onRun(line.primary!, anchor),
                              style: FilledButton.styleFrom(
                                backgroundColor: shell.foreground,
                                foregroundColor: surface,
                                disabledBackgroundColor: muted,
                                disabledForegroundColor: surface,
                                minimumSize: Size(0, height),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 18),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                textStyle: buttonText,
                              ),
                              child: AIButtonBody(
                                label: line.primary!.label,
                                busy: busy,
                                color: surface,
                              ),
                            ),
                          ),
                        if (line.secondary != null)
                          Builder(
                            builder: (anchor) => OutlinedButton(
                              onPressed: busy
                                  ? null
                                  : () => onRun(line.secondary!, anchor),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: shell.foreground,
                                side: BorderSide(
                                  color: Color.lerp(surface, muted, 0.5)!,
                                ),
                                minimumSize: Size(0, height),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 15),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                textStyle: buttonText?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(line.secondary!.label),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _MarkMenu(item: item, color: muted, onMark: onMark),
                ],
              ),
              if (questions)
                Padding(
                  padding: const EdgeInsets.only(right: 9, top: 4),
                  child: Theme(
                    data: Theme.of(context),
                    child: const AgentTodayQuestions(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La letra del tema: un `TextStyle` suelto en un botón la pierde.
/// «Después» y «No corresponde», siempre a la vista en los tres puntos.
class _MarkMenu extends StatelessWidget {
  const _MarkMenu({
    required this.item,
    required this.color,
    required this.onMark,
  });

  final AgentTodayItem item;
  final Color color;
  final ValueChanged<AgentTodayDecision> onMark;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<AgentTodayDecision>(
      key: ValueKey('agent-today-menu-${item.key}'),
      tooltip: 'Más opciones',
      icon: Icon(Icons.more_horiz, color: color),
      onSelected: onMark,
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: AgentTodayDecision.later,
          child: Text('Dejar para después'),
        ),
        PopupMenuItem(
          value: AgentTodayDecision.dismissed,
          child: Text('No corresponde'),
        ),
      ],
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({
    super.key,
    required this.item,
    required this.line,
    required this.open,
    required this.busy,
    required this.touch,
    required this.onToggle,
    required this.onRun,
    required this.onMark,
    this.inset = 20,
  });

  final AgentTodayItem item;
  final AgentTodayLine line;

  /// El margen de los lados.
  final double inset;
  final bool open;
  final bool busy;
  final bool touch;
  final VoidCallback onToggle;
  final void Function(AgentTodayButton button, BuildContext anchor) onRun;
  final ValueChanged<AgentTodayDecision> onMark;

  bool get _expands =>
      item.kind != AgentTodayKind.sourceDown &&
      item.group != AgentTodayGroup.coming;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = line.primary;
    final due =
        item.kind == AgentTodayKind.orderComing ? item.order?.due : null;
    // Abierta, la lista ya dice lo que queda de cada cosa.
    final facts = open && item.kind == AgentTodayKind.stockShort
        ? const <AgentTodayFact>[]
        : line.facts;
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: inset,
        vertical: touch ? 11 : 9,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(line.icon, size: 19, color: scheme.onSurfaceVariant),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.title,
                  maxLines: open ? 5 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: touch ? 15 : 14,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _Facts(
                    facts: facts,
                    // En dos líneas: con una, un monto quedaba en «$9.00…».
                    maxLines: open ? 3 : 2,
                  ),
                ],
              ],
            ),
          ),
          if (due != null && due > 0) ...[
            const SizedBox(width: 10),
            Text(
              jobStepMoney(due),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (primary != null) ...[
            const SizedBox(width: 10),
            Builder(
              builder: (anchor) => AIRowButton(
                key: ValueKey('agent-today-run-${item.key}'),
                label: primary.label,
                busy: busy,
                touch: touch,
                semanticLabel: '${primary.label}: ${line.title}',
                onPressed: () => onRun(primary, anchor),
              ),
            ),
          ],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_expands)
          Semantics(
            expanded: open,
            child: InkWell(onTap: onToggle, child: content),
          )
        else
          content,
        if (open && _expands) _openBody(context),
      ],
    );
  }

  Widget _openBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (item.kind == AgentTodayKind.questions) {
      return Padding(
        padding: EdgeInsets.fromLTRB(inset + 32, 2, inset, 14),
        child: const AgentTodayQuestions(),
      );
    }
    final content = switch (item.kind) {
      AgentTodayKind.stockCheck => AgentTodayShelf(needs: item.needs),
      AgentTodayKind.stockShort => AgentTodayShortList(needs: item.needs),
      AgentTodayKind.weekReview when item.week != null =>
        AgentTodayWeek(week: item.week!),
      _ => null,
    };
    final secondary = line.secondary;
    final detail = item.ask?.detail ?? item.task?.detail;
    return Padding(
      // Los enlaces traen su propio margen: así su texto queda en la línea de
      // lo demás.
      padding: EdgeInsets.fromLTRB(inset + 24, 0, inset - 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (content != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 8, bottom: 6),
              child: content,
            ),
          if (line.quote != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 8, bottom: 6),
              child: _Quote(
                text: line.quote!,
                background: scheme.surfaceContainerHighest,
                foreground: scheme.onSurface,
              ),
            ),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 8, bottom: 4),
              child: Text(
                detail,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          Wrap(
            spacing: 2,
            children: [
              if (secondary != null)
                Builder(
                  builder: (anchor) => _LinkButton(
                    label: secondary.label,
                    touch: touch,
                    onPressed: busy ? null : () => onRun(secondary, anchor),
                  ),
                ),
              // La semana se mira y ya: no hay nada que dejar para después.
              if (item.kind == AgentTodayKind.weekReview)
                _LinkButton(
                  label: 'Listo',
                  touch: touch,
                  onPressed: () => onMark(AgentTodayDecision.done),
                )
              else ...[
                _LinkButton(
                  label: 'Después',
                  touch: touch,
                  onPressed: () => onMark(AgentTodayDecision.later),
                ),
                _LinkButton(
                  label: 'No corresponde',
                  touch: touch,
                  onPressed: () => onMark(AgentTodayDecision.dismissed),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.facts, required this.maxLines});

  final List<AgentTodayFact> facts;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final urgent = VinabikeThemeRoles.of(context).warning;
    final ink = Theme.of(context).brightness == Brightness.dark
        ? urgent.accent
        : urgent.onContainer;
    // Lo que apura se lee primero: si la línea se corta, se corta lo demás.
    final ordered = [
      for (final fact in facts)
        if (fact.urgent) fact,
      for (final fact in facts)
        if (!fact.urgent) fact,
    ];
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, fact) in ordered.indexed) ...[
            if (index > 0) const TextSpan(text: ' · '),
            TextSpan(
              text: index == 0 ? _capital(fact.text) : fact.text,
              style: fact.urgent
                  ? TextStyle(color: ink, fontWeight: FontWeight.w600)
                  : null,
            ),
          ],
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.6,
        height: 1.35,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  static String _capital(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// Lo que escribió el cliente, tal cual.
class _Quote extends StatelessWidget {
  const _Quote({
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        text,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13.2, height: 1.4, color: foreground),
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({
    required this.label,
    required this.touch,
    required this.onPressed,
  });

  final String label;
  final bool touch;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: Size(0, touch ? 48 : 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: aiButtonText(context, 13, FontWeight.w600),
      ),
      child: Text(label),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(title, style: style)),
          ),
          Text(trailing, style: style),
        ],
      ),
    );
  }
}

class _RowLine extends StatelessWidget {
  const _RowLine({this.inset = 20, this.indent = 32});

  final double inset;

  /// Hasta donde parte el texto de la fila.
  final double indent;

  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: EdgeInsets.only(left: inset + indent, right: inset),
        color: VinabikeThemeRoles.of(context).hairline,
      );
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 44, top: 2),
          child: _LinkButton(
            label: label,
            touch: MediaQuery.sizeOf(context).width < 900,
            onPressed: onTap,
          ),
        ),
      );
}

/// Una lista que se abre: lo hecho hoy, lo que se hizo solo.
class _Disclosure extends StatelessWidget {
  const _Disclosure({
    super.key,
    required this.icon,
    required this.title,
    required this.count,
    required this.open,
    required this.onToggle,
    required this.children,
    this.tone,
  });

  final IconData icon;
  final String title;
  final int count;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Container(
          height: 1,
          color: VinabikeThemeRoles.of(context).hairline,
        ),
        Semantics(
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: tone ?? scheme.onSurfaceVariant),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...children,
      ],
    );
  }
}

class _PastLine extends StatelessWidget {
  const _PastLine({
    super.key,
    required this.clock,
    required this.text,
    this.detail,
    this.onTap,
    this.actionLabel,
    this.onAction,
  });

  final String clock;
  final String text;
  final String? detail;
  final VoidCallback? onTap;

  /// «Volver a abrir», en lo que Claude dio por hecho.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(52, 5, 20, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontSize: 13.2, color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  clock,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            if (detail != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  detail!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.4,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (actionLabel case final label?)
              // El enlace trae su margen: su texto queda en la línea del resto.
              Transform.translate(
                offset: const Offset(-8, 0),
                child: _LinkButton(
                  label: label,
                  touch: MediaQuery.sizeOf(context).width < 900,
                  onPressed: onAction,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.icon,
    required this.title,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: scheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}
