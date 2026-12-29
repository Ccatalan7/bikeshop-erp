import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../accounting/bank_reconciliation/widgets/bank_question_panel.dart';
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/pages/quick_review_page.dart' show openQuickReview;
import '../../bikeshop/services/quick_review_service.dart'
    show QuickReviewTask, quickReviewDays;
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../services/agent_today_controller.dart';
import 'agent_today_card.dart';
import 'agent_today_closing.dart';
import 'agent_today_manual.dart';
import 'agent_today_runner.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

part 'agent_today_bank.dart';
part 'agent_today_reviews.dart';

/// «Hoy»: lo que toca hacer en el taller, en orden y con su botón listo
/// (dueño, 2026-12-16: «una sección activa, que no que se le tenga que estar
/// preguntando… con las acciones listas para simplemente aprobarlas»).
///
/// Arriba va lo que toca ahora; debajo, el resto del día por partes, cada una
/// en su superficie. Un trabajo es una sola tarjeta con todo lo suyo. Tocar una
/// fila la abre ahí mismo, con lo que se dijo en el chat y lo demás que se
/// puede hacer. Las filas salen de `agent_today_v1` y `quick_review_today_v1`; los textos, de
/// [agentTodayLine]; los botones, de [runAgentTodayAction].
class AgentTodayView extends StatefulWidget {
  const AgentTodayView({super.key, this.clock = DateTime.now, this.bankClient});

  final BankReviewClient? bankClient;

  final DateTime Function() clock;

  @override
  State<AgentTodayView> createState() => _AgentTodayViewState();
}

/// Las filas de «Hoy» y lo que hace cada botón: lo mismo en su pestaña y
/// dentro del chat.
mixin _TodayRows<T extends StatefulWidget> on State<T> {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  // Una sola instancia durante la vista, también al recargar la lista.
  late final _bankClient =
      BankReviewClient(database: context.read<DatabaseService>());

  /// La fila abierta, una a la vez.
  String? _openKey;

  @override
  void initState() {
    super.initState();
    _today.attach();
  }

  @override
  void dispose() {
    _today.detach();
    super.dispose();
  }

  void _toggle(String key) =>
      setState(() => _openKey = _openKey == key ? null : key);

  void _run(AgentTodayItem item, AgentTodayButton button, BuildContext anchor) {
    if (button.action == AgentTodayAction.openHere) {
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

  AgentTodayHandlers _handlers(
    AgentTodayController controller, {
    required DateTime now,
  }) =>
      AgentTodayHandlers(
        now: now,
        touch: MediaQuery.sizeOf(context).width < 900,
        openKey: _openKey,
        isBusy: controller.isBusy,
        onToggle: _toggle,
        onRun: _run,
        onMark: (item, decision) =>
            unawaited(markAgentTodayItem(context, item, decision)),
        onMarkCard: (card, decision) =>
            unawaited(markAgentTodayCard(context, card, decision)),
      );
}

class _AgentTodayViewState extends State<AgentTodayView>
    with _TodayRows<AgentTodayView> {
  bool _showsCalm = false;
  bool _showsDone = false;
  bool _showsEvents = false;

  /// La del manual en que alguien está escribiendo: la lista se puede poner al
  /// día, pero ella no cambia por otra.
  ShopManualAsk? _writing;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final today = controller.today;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: today != null
          ? _list(context, controller, today)
          : controller.loadError == null
              ? const Center(child: BrandedLoading(size: 96))
              : _Empty(
                  icon: Icons.cloud_off_outlined,
                  title: 'No cargó',
                  action: 'Reintentar',
                  onAction: () => unawaited(controller.refresh()),
                ),
    );
  }

  Widget _list(
    BuildContext context,
    AgentTodayController controller,
    AgentToday today,
  ) {
    final now = widget.clock().toUtc();
    final handlers = _handlers(controller, now: now);
    final closing = today.closing;
    final hasClosing = closing != null && !closing.isEmpty;
    final first = hasClosing ? null : agentTodayLead(today, now: now);
    final bank = today.of(AgentTodayGroup.bank);
    final lead =
        bank.isEmpty || first?.group == AgentTodayGroup.first ? first : null;
    final remaining = today.afterClosingCards;

    final sections = <Widget>[];
    for (final group in AgentTodayGroup.values) {
      if (group == AgentTodayGroup.pickup) {
        sections.addAll(_reviewGroup(context, controller, handlers));
      }
      if (group == AgentTodayGroup.bank) {
        if (bank.isNotEmpty) {
          sections.add(_TodayBank(
            key: const ValueKey('agent-today-bank'),
            items: bank,
            compact: hasClosing || lead != null,
            client: widget.bankClient ?? _bankClient,
            handlers: handlers,
          ));
        }
        continue;
      }
      // Cómo se hace aquí va después de lo del día y antes de lo sin apuro.
      if (group == AgentTodayGroup.calm) {
        sections.addAll(_manual(today, touch: handlers.touch));
      }
      final cards = [
        for (final card in remaining)
          if (card.group == group && card.key != lead?.key) card,
      ];
      if (cards.isEmpty) continue;
      final shown =
          group == AgentTodayGroup.calm && !_showsCalm && cards.length > 4
              ? cards.take(3).toList()
              : cards;
      sections.addAll([
        AISurfaceTitle(
          title: agentTodayGroupTitle(group, today, now: now),
          trailing: agentTodayGroupCount(group, cards, now: now),
        ),
        AISurface.rows(
          children: [
            for (final (index, card) in shown.indexed) ...[
              if (index > 0) const AISurfaceRule(),
              AgentTodayCardRows(card: card, handlers: handlers),
            ],
            if (shown.length < cards.length) ...[
              const AISurfaceRule(),
              _More(
                label: 'Ver ${cards.length - shown.length} más',
                touch: handlers.touch,
                onTap: () => setState(() => _showsCalm = true),
              ),
            ],
          ],
        ),
      ]);
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        key: const PageStorageKey('agent-today'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          _Header(
            today: today,
            now: now,
            name: _name(controller, today),
            reviews: controller.reviews.length,
          ),
          if (hasClosing)
            AgentTodayClosingBlock(
              closing: closing,
              day: today.day,
              handlers: handlers,
            ),
          if (lead != null)
            AgentTodayLeadCard(
              key: ValueKey('agent-today-lead-${lead.key}'),
              card: lead,
              handlers: handlers,
            ),
          if (today.cards.isEmpty &&
              controller.reviews.isEmpty &&
              !controller.reviewsFailed)
            const _Empty(icon: Icons.done_all, title: 'Nada pendiente'),
          ...sections,
          if (today.later > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Text(
                today.later == 1
                    ? '1 para el próximo día'
                    : '${today.later} para el próximo día',
                style: TextStyle(
                  fontSize: 12.8,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (today.done.isNotEmpty || today.events.isNotEmpty) ...[
            const SizedBox(height: 20),
            AISurface.rows(
              children: [
                if (today.done.isNotEmpty) _doneToday(context, today, now),
                if (today.done.isNotEmpty && today.events.isNotEmpty)
                  const AISurfaceRule(),
                if (today.events.isNotEmpty) _onItsOwn(context, today, now),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _manual(AgentToday today, {required bool touch}) {
    final ask = _writing ?? today.manual;
    if (ask == null) return const [];
    return [
      AISurfaceTitle(title: 'Así se hace aquí', trailing: ask.progress),
      AgentTodayManual(
        key: ValueKey('agent-today-manual-${ask.id}'),
        ask: ask,
        touch: touch,
        onHold: (writing) => setState(() => _writing = writing ? ask : null),
      ),
    ];
  }

  Widget _doneToday(BuildContext context, AgentToday today, DateTime now) {
    final controller = context.read<AgentTodayController>();
    return _Disclosure(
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
            text: done.title,
            // Con su prueba, la hora es la del dato.
            detail: agentTodayProof(done, now: now) ?? agentTodayClock(done.at),
            actionLabel: done.reopenId == null ? null : 'Volver a abrir',
            onAction: controller.isBusy(done.key)
                ? null
                : () => unawaited(reopenAgentTodayItem(context, done)),
          ),
      ],
    );
  }

  Widget _onItsOwn(BuildContext context, AgentToday today, DateTime now) {
    return _Disclosure(
      key: const ValueKey('agent-today-events'),
      icon: Icons.bolt_outlined,
      title: 'Automático',
      count: today.events.length,
      open: _showsEvents,
      onToggle: () => setState(() => _showsEvents = !_showsEvents),
      children: [
        for (final event in today.events)
          _PastLine(
            text: agentTodayEventText(event),
            detail: [
              agentTodayWhen(event.at, now: now),
              if (event.text case final text?) text,
            ].join(' · '),
            onTap: event.conversationId == null
                ? null
                : () => context
                    .read<RightToolbarService>()
                    .openChat(event.conversationId!),
          ),
      ],
    );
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
/// filas, con sus botones, y el camino a la lista entera. Si la respuesta nombra
/// algo de la lista ([answer]), van ésas, en el orden en que las dice:
/// «primero el presupuesto de…» no puede traer debajo cinco cosas distintas.
class AgentTodayPeek extends StatefulWidget {
  const AgentTodayPeek({
    super.key,
    required this.onSeeAll,
    this.answer = '',
    this.bankClient,
    this.count = 5,
    this.clock = DateTime.now,
  });

  final VoidCallback onSeeAll;

  /// La respuesta que va encima.
  final String answer;
  final BankReviewClient? bankClient;
  final int count;
  final DateTime Function() clock;

  @override
  State<AgentTodayPeek> createState() => _AgentTodayPeekState();
}

class _AgentTodayPeekState extends State<AgentTodayPeek>
    with _TodayRows<AgentTodayPeek> {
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
        padding: const EdgeInsets.fromLTRB(
          AISurface.inset,
          4,
          AISurface.inset - AILink.padding,
          4,
        ),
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
                AILink(
                  label: 'Reintentar',
                  touch: touch,
                  onPressed: () => unawaited(controller.refresh()),
                ),
            ],
          ),
        ),
      );
    }
    final handlers = _handlers(controller, now: widget.clock().toUtc());
    final cards = [
      for (final card in today.cards)
        if (card.item.kind != AgentTodayKind.sourceDown &&
            card.group != AgentTodayGroup.coming)
          card,
    ];
    final reviews = controller.reviews.length;
    if (cards.isEmpty && reviews == 0 && !controller.reviewsFailed) {
      return Padding(
        padding: const EdgeInsets.all(AISurface.inset),
        child: Text('Nada pendiente', style: quiet),
      );
    }
    final total = reviews +
        cards
            .where((card) =>
                card.group != AgentTodayGroup.calm &&
                card.group != AgentTodayGroup.bank)
            .length;
    final named = [
      for (final card in cards)
        if (card.citedAt(widget.answer) case final at?) (at, card),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final shown = named.isEmpty
        ? cards.take(widget.count).toList()
        : [for (final (_, card) in named.take(widget.count)) card];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, card) in shown.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          if (card.item.kind.isBank)
            _bankRow(
                context, card.item, handlers, widget.bankClient ?? _bankClient,
                clarify: widget.onSeeAll)
          else
            AgentTodayCardRows(card: card, handlers: handlers),
        ],
        if (named.isEmpty && cards.length < widget.count)
          ..._reviewGroup(context, controller, handlers,
              peek: widget.count - cards.length),
        if (named.isEmpty
            ? cards.length + reviews > widget.count
            : cards.length + reviews > shown.length) ...[
          const AISurfaceRule(),
          _More(
            // Lo «Con calma» no cuenta en el día, pero también está allá.
            label: total > shown.length ? 'Ver las $total de hoy' : 'Ver todo',
            touch: touch,
            onTap: widget.onSeeAll,
          ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.today,
    required this.now,
    required this.reviews,
    this.name,
  });

  final AgentToday today;
  final int reviews;
  final DateTime now;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remaining = today.remaining + reviews;
    final done = today.doneCount;
    final total = remaining + done;
    final opens = today.opensAt;
    final closes = today.closing?.closesAt ?? today.closesAt;
    final hours = opens == null || closes == null
        ? 'cerrado'
        : now.isBefore(opens)
            ? 'abre ${agentTodayClock(opens)}'
            : now.isBefore(closes)
                ? 'cierra ${agentTodayClock(closes)}'
                : today.closing != null
                    ? 'cierre ${agentTodayClock(closes)}'
                    : 'cerrado';
    final greeting = agentTodayGreeting(now);
    final title = remaining == 0 && done > 0
        ? 'Día al día'
        : name == null
            ? greeting
            : '$greeting, $name';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 16),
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
          const SizedBox(height: 3),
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
                  Expanded(child: _Progress(value: done / total)),
                  const SizedBox(width: 12),
                  Text(
                    '$done de $total',
                    style: TextStyle(
                      fontSize: 12.8,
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

/// Lo hecho del día, en una sola barra.
class _Progress extends StatelessWidget {
  const _Progress({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: still ? Duration.zero : const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, shown, _) => Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: shown,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _More extends StatelessWidget {
  const _More({
    required this.label,
    required this.touch,
    required this.onTap,
  });

  final String label;
  final bool touch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: touch ? 48 : 42,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(
                left: AISurface.inset + agentTodayTextIndent,
                right: AISurface.inset,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
        Semantics(
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset,
                vertical: 14,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 19, color: tone ?? scheme.onSurfaceVariant),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 12.8,
                      fontWeight: FontWeight.w600,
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
        if (open) ...[
          for (final child in children) ...[
            const AISurfaceRule.inner(indent: agentTodayTextIndent),
            child,
          ],
        ],
      ],
    );
  }
}

class _PastLine extends StatelessWidget {
  const _PastLine({
    super.key,
    required this.text,
    this.detail,
    this.onTap,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final String? detail;
  final VoidCallback? onTap;

  /// «Volver a abrir», en lo que Claude dio por hecho.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AISurface.inset + agentTodayTextIndent,
          touch ? 8 : 10,
          AISurface.inset,
          touch ? 8 : 10,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 13.8,
                      height: 1.3,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        detail!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.4,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (actionLabel case final label?) ...[
              const SizedBox(width: 12),
              AIRowButton(
                label: label,
                busy: onAction == null,
                touch: touch,
                width: AIRowButton.columnWidth,
                semanticLabel: '$label: $text',
                onPressed: onAction ?? () {},
              ),
            ],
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
