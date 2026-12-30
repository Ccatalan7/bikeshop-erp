import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../ai_assistant/widgets/agent_today_card.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../messaging/providers/chat_provider.dart';
import '../models/today_day_fit.dart';
import '../models/today_handoff.dart';
import '../services/today_day_fit_service.dart';

/// El día de quien está, al tocar su cara en el equipo de «Hoy»: cuántas bicis
/// alcanzan a quedar listas, y las que no, con «Mañana». Después de eso se
/// ofrece avisarle al cliente: el mensaje queda escrito en su chat y lo manda
/// una persona.
///
/// Sin horas por trabajo: medido con los del taller, se equivocan en casi tres
/// (docs/architecture/metricas-de-operacion-del-taller.md «Qué cabe hoy»).
class TodayPersonDay extends StatefulWidget {
  const TodayPersonDay({
    super.key,
    required this.today,
    required this.person,
    required this.now,
    required this.shop,
    required this.cards,
    required this.handlersOf,
    required this.receiptOf,
    required this.list,
  });

  final AgentToday today;

  /// Nulo mientras no se toca a nadie: sólo se averigua qué cabe.
  final TodayPerson? person;

  final DateTime now;

  /// Las del taller en su orden: la que tiene otra persona también ocupa el día.
  final List<AgentTodayCard> shop;

  /// Lo que tiene esa persona.
  final List<AgentTodayCard> cards;

  /// Lo que hace cada fila, y a cuál se pasa desde su ficha: en el orden en que
  /// se ven.
  final AgentTodayHandlers Function(Iterable<AgentTodayCard> order) handlersOf;

  /// El aviso de la recién resuelta, que va en su lugar. Nulo: está por hacer.
  final Widget? Function(AgentTodayCard card) receiptOf;

  /// Las filas de siempre: todo lo suyo, o lo que no es una bici por terminar.
  final List<Widget> Function(
    List<AgentTodayCard> cards,
    AgentTodayHandlers handlers,
  ) list;

  @override
  State<TodayPersonDay> createState() => _TodayPersonDayState();
}

/// Una que se dejó para otro día: sigue en su lugar, con lo que se puede hacer.
class _Moved {
  _Moved(this.card, this.bike, this.at);

  final AgentTodayCard card;
  final AgentTodayItem bike;
  final int at;
  bool isUndoing = false;
  bool isTelling = false;
  String? problem;
}

class _TodayPersonDayState extends State<TodayPersonDay>
    with AutomaticKeepAliveClientMixin<TodayPersonDay> {
  /// Cuántas alcanzan cambia de a poco.
  static const _fresh = Duration(minutes: 10);

  WorkshopDayFit? _fit;
  DateTime? _askedAt;
  final _moved = <String, _Moved>{};

  /// Bajar por la lista no lo pregunta de nuevo ni suelta lo recién movido.
  @override
  bool get wantKeepAlive => true;

  DateTime get _now => widget.now;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(TodayPersonDay old) {
    super.didUpdateWidget(old);
    if (old.person?.employeeId != widget.person?.employeeId) _moved.clear();
    _refresh();
  }

  void _refresh() {
    final asked = _askedAt;
    if (asked != null && _now.difference(asked) < _fresh) return;
    final team = widget.today.team;
    if (team == null ||
        !team.people.any((person) => team.countsOn(person, now: _now))) {
      return;
    }
    if (!widget.today.cards.any((card) => workshopBikeOf(card) != null)) return;
    _askedAt = _now;
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final fit = await TodayDayFitService.shared.load();
      if (mounted) setState(() => _fit = fit);
    } catch (error) {
      // Sin saber qué cabe, la lista es la de siempre.
      debugPrint('[TodayDay] $error');
    }
  }

  Future<void> _wait(AgentTodayCard card, AgentTodayItem bike, int at) async {
    final today = context.read<AgentTodayController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _moved[card.key] = _Moved(card, bike, at));
    final error = await today.markAll(card.items, AgentTodayDecision.later);
    if (error == null || !mounted) return;
    setState(() => _moved.remove(card.key));
    _say(messenger, 'No se pudo guardar');
  }

  Future<void> _undo(_Moved moved) async {
    if (moved.isUndoing) return;
    final today = context.read<AgentTodayController>();
    setState(() {
      moved
        ..isUndoing = true
        ..problem = null;
    });
    final error =
        await today.markAll(moved.card.items, AgentTodayDecision.back);
    // La fila ya está de vuelta cuando ésta se va.
    if (error == null) await today.refresh(quiet: true);
    if (!mounted) return;
    setState(() {
      moved.isUndoing = false;
      if (error == null) {
        _moved.remove(moved.card.key);
      } else {
        moved.problem = 'No se pudo deshacer';
      }
    });
  }

  /// Deja el mensaje escrito en su chat y lo abre. Si ya había algo escrito, se
  /// suma; tocarlo otra vez no lo repite.
  Future<void> _tell(_Moved moved) async {
    if (moved.isTelling) return;
    final chats = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final bike = moved.bike;
    setState(() => moved.isTelling = true);
    try {
      final customer = switch (bike.customerId) {
        final id? => await TodayDayFitService.shared.customer(id),
        null => null,
      };
      final chatId = bike.conversationId ??
          (customer == null
              ? null
              : await chats.openWhatsAppConversationForHandoff(
                  phoneNumber: customer.phone,
                  contactName: customer.name,
                  customerId: bike.customerId,
                  contextType: 'job',
                  contextId: bike.job?.id,
                ));
      if (chatId == null) return _say(messenger, 'No se le puede escribir');
      final text = todayWaitsMessage(
        greeting: customer?.greeting ?? bike.customerFirstName,
        bike: bike.job?.bike,
      );
      chats.addConversationDraft(chatId, text, title: 'Hoy no alcanza');
      toolbar.openChat(chatId);
    } catch (error) {
      debugPrint('[TodayDay] chat: $error');
      _say(messenger, 'No se abrió el chat');
    } finally {
      if (mounted) setState(() => moved.isTelling = false);
    }
  }

  void _say(ScaffoldMessengerState? messenger, String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final person = widget.person;
    if (person == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _day(context, person) ??
          widget.list(widget.cards, widget.handlersOf(widget.cards)),
    );
  }

  /// Nulo si no hay nada que decir de su día.
  List<Widget>? _day(BuildContext context, TodayPerson person) {
    final fit = _fit;
    final team = widget.today.team;
    if (fit == null || team == null || !team.countsOn(person, now: _now)) {
      return null;
    }
    final left = todayLeftText(fit.closesAt, now: _now);
    if (left == null) return null;
    final plan = WorkshopDayPlan.of(fit, widget.shop);
    bool isTheirs(AgentTodayCard card) =>
        todayDoesBike(card, person: person, team: team, now: _now);
    final fits = plan.fits.where(isTheirs).toList();
    final waits = plan.waits.where(isTheirs).toList();
    // La que ya volvió a la lista es una fila como las demás.
    final listed = {for (final card in widget.shop) card.key};
    final moved = [
      for (final one in _moved.values)
        if (!listed.contains(one.card.key)) one,
    ]..sort((a, b) => a.at.compareTo(b.at));
    if (fits.isEmpty && waits.isEmpty && moved.isEmpty) return null;

    final rest = [
      for (final card in widget.cards)
        if (workshopBikeOf(card) == null) card,
    ];
    final handlers = widget.handlersOf([...fits, ...waits, ...rest]);

    /// Cuántas quedan, sin la recién resuelta.
    String? count(List<AgentTodayCard> cards) {
      final left = cards.where((card) => widget.receiptOf(card) == null).length;
      return left == 0 ? null : '$left';
    }

    final next = todayNextDayLabel(fit, now: _now);
    // La que se acaba de dejar para otro día no se va de su lugar.
    final shown = <Object>[...waits];
    for (final one in moved) {
      shown.insert(one.at.clamp(0, shown.length), one);
    }
    final late = [
      for (final (index, row) in shown.indexed)
        if (row is _Moved)
          _MovedRow(
            key: ValueKey('today-day-moved-${row.card.key}'),
            moved: row,
            when: next == 'Mañana' ? 'para mañana' : 'para el ${_lower(next)}',
            handlers: handlers,
            onTell:
                row.bike.conversationId == null && row.bike.customerId == null
                    ? null
                    : () => unawaited(_tell(row)),
            onUndo: () => unawaited(_undo(row)),
          )
        else if (row is AgentTodayCard)
          widget.receiptOf(row) ??
              AgentTodayCardRows(
                card: row,
                handlers: handlers,
                buttonOf: (item) => item.kind != AgentTodayKind.jobWorkshop
                    ? null
                    : AIRowButton(
                        key: ValueKey('today-day-wait-${row.key}'),
                        label: next,
                        busy: handlers.isBusy(item.key),
                        touch: handlers.touch,
                        width: handlers.buttonWidth,
                        semanticLabel: '$next: '
                            '${agentTodayLine(item, now: _now).title}',
                        onPressed: () => unawaited(_wait(row, item, index)),
                      ),
              ),
    ];
    return [
      AISurfaceTitle(title: plan.title, trailing: left),
      if (fits.isNotEmpty)
        AISurface.rows(
          key: const ValueKey('today-day-fits'),
          children: _ruled([
            for (final card in fits)
              widget.receiptOf(card) ??
                  AgentTodayCardRows(card: card, handlers: handlers),
          ]),
        ),
      if (late.isNotEmpty) ...[
        AISurfaceTitle(
          title: 'No alcanzan hoy',
          trailing: count(waits),
        ),
        AISurface.rows(
          key: const ValueKey('today-day-waits'),
          children: _ruled(late),
        ),
      ],
      if (rest.isNotEmpty) ...[
        AISurfaceTitle(title: 'Lo demás', trailing: count(rest)),
        ...widget.list(rest, handlers),
      ],
    ];
  }

  static String _lower(String text) =>
      '${text[0].toLowerCase()}${text.substring(1)}';

  static List<Widget> _ruled(List<Widget> rows) => [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          row,
        ],
      ];
}

/// Quedó para otro día: avisarle al cliente, o deshacerlo.
class _MovedRow extends StatelessWidget {
  const _MovedRow({
    super.key,
    required this.moved,
    required this.when,
    required this.handlers,
    required this.onTell,
    required this.onUndo,
  });

  final _Moved moved;

  /// `para mañana`.
  final String when;
  final AgentTodayHandlers handlers;

  /// Nulo si no hay cómo escribirle.
  final VoidCallback? onTell;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final title = agentTodayLine(moved.bike, now: handlers.now).title;
    Widget button(
      String label, {
      required String name,
      required bool busy,
      required VoidCallback onPressed,
    }) =>
        AIRowButton(
          key: ValueKey('today-day-$name-${moved.card.key}'),
          label: label,
          busy: busy,
          touch: handlers.touch,
          width: handlers.buttonWidth,
          background: Color.lerp(tone.container, tone.accent, .16),
          foreground: tone.onContainer,
          semanticLabel: '$label: $title',
          onPressed: onPressed,
        );
    return Semantics(
      liveRegion: true,
      container: true,
      child: ColoredBox(
        color: tone.container,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            agentTodayRow(
              context,
              icon: Icons.check,
              iconColor: tone.accent,
              title: title,
              facts: [
                if (moved.problem case final problem?)
                  AgentTodayFact(problem, urgent: true)
                else
                  AgentTodayFact(when, step: true),
              ],
              touch: handlers.touch,
              showAllText: false,
              button: null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AISurface.inset, 0, AISurface.inset, 10),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (onTell case final tell?)
                    button('Avisarle',
                        name: 'tell', busy: moved.isTelling, onPressed: tell),
                  button('Deshacer',
                      name: 'undo', busy: moved.isUndoing, onPressed: onUndo),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
