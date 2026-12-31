import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/device_identity.dart';
import '../../../shared/services/new_screens.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../accounting/bank_reconciliation/widgets/bank_question_panel.dart';
import '../../bikeshop/models/job_next_step.dart' show JobStepCode;
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/pages/quick_review_page.dart' show openQuickReview;
import '../../bikeshop/services/quick_review_service.dart'
    show QuickReviewTask, quickReviewDays;
import '../../messaging/widgets/today_ask.dart';
import '../../messaging/widgets/today_asks_me.dart';
import '../../messaging/widgets/today_since.dart';
import '../../tasks/models/today_handoff.dart';
import '../../shop_computer/widgets/shop_mark_entry.dart';
import '../../tasks/models/today_turn.dart';
import '../../tasks/widgets/today_claude_face.dart';
import '../../tasks/widgets/today_faces.dart';
import '../../tasks/widgets/today_person_day.dart';
import '../../tasks/widgets/today_say_box.dart';
import '../../tasks/widgets/today_turn_sections.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_plan.dart';
import '../models/agent_today_sheet_copy.dart' show agentTodayShownLine;
import '../models/today_claude.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_card.dart';
import 'agent_today_closing.dart';
import 'agent_today_manual.dart';
import 'agent_today_proof.dart';
import 'agent_today_return.dart';
import 'agent_today_runner.dart';
import 'agent_today_sheet_view.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

part 'agent_today_bank.dart';
part 'agent_today_reviews.dart';
part 'agent_today_lines.dart';

/// «Hoy»: lo que toca hacer en el taller, en orden y con su botón listo
/// (dueño, 2026-12-16: «una sección activa, que no que se le tenga que estar
/// preguntando… con las acciones listas para simplemente aprobarlas»).
///
/// A la vista van cinco, lo que toca ahora arriba; una línea dice cuántas más
/// hay y de qué, y otra lo que ya se hizo ([AgentTodayPlan]). Un trabajo es una
/// sola tarjeta con todo lo suyo. Tocar una fila abre su ficha
/// ([AgentTodaySheetView]) encima de la lista. Las filas salen de
/// `agent_today_v1` y `quick_review_today_v1`; los textos, de [agentTodayLine];
/// los botones, de [runAgentTodayAction].
class AgentTodayView extends StatefulWidget {
  const AgentTodayView({
    super.key,
    this.clock = DateTime.now,
    this.bankClient,
    this.open = false,
    this.showsProof = false,
  });

  final BankReviewClient? bankClient;

  final DateTime Function() clock;

  /// Encima va la ficha de la cosa que se abrió.
  final bool open;

  /// Encima va el comprobante que se está anotando.
  final bool showsProof;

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

  /// Su ficha, con las demás de [among] a una flecha.
  void _open(
    AgentTodayItem item,
    List<String> among, {
    AgentTodaySheetStep? step,
  }) {
    _today.sheet.open(item, among: among, step: step);
    context.read<RightToolbarService>().selectAssistantTab(AssistantTab.item);
  }

  /// Con [inPlace], lo que pasó se dice en el lugar de la fila.
  void _run(
    AgentTodayItem item,
    AgentTodayButton button,
    BuildContext anchor, {
    List<String> among = const [],
    bool inPlace = false,
  }) {
    // Un presupuesto que salió no vuelve: antes de mandarlo se ve qué lleva.
    final sends = button.step == JobStepCode.sendQuote ||
        button.step == JobStepCode.resendQuote;
    if (sends || button.action == AgentTodayAction.openHere) {
      return _open(item, among);
    }
    unawaited(runAgentTodayAction(
      context,
      item: item,
      button: button,
      anchorContext: anchor,
      tell: inPlace ? agentTodayTellsRow(context, item, among: among) : null,
    ));
  }

  /// El botón de una ficha: ella misma dice en qué quedó.
  void _runInSheet(
    AgentTodayItem item,
    AgentTodayButton button,
    BuildContext anchor,
  ) =>
      unawaited(runAgentTodayAction(
        context,
        item: item,
        button: button,
        anchorContext: anchor,
        tell: agentTodayTellsSheet(context, item),
      ));

  /// [among]: el recorrido desde aquí, en el orden en que se ve.
  AgentTodayHandlers _handlers(
    AgentTodayController controller, {
    required DateTime now,
    required List<String> among,
    String? viewerId,
    bool isShort = false,
    bool isQuiet = false,
    String? passingKey,
    ValueChanged<AgentTodayCard>? onFace,
    Set<String> chosen = const {},
    ValueChanged<AgentTodayCard>? onChoose,
  }) =>
      AgentTodayHandlers(
        now: now,
        passingKey: passingKey,
        onFace: onFace,
        chosen: chosen,
        onChoose: onChoose,
        isShort: isShort,
        isQuiet: isQuiet,
        viewerId: viewerId,
        touch: MediaQuery.sizeOf(context).width < 900,
        lastKey: controller.sheet.item?.key,
        doingOf: controller.doingOf,
        isBusy: controller.isBusy,
        onOpen: (item) => _open(item, among),
        onMore: (item) => _open(item, among, step: AgentTodaySheetStep.more),
        onRun: (item, button, anchor) =>
            _run(item, button, anchor, among: among, inPlace: isShort),
      );
}

/// Las paradas de unas tarjetas, una por cada cosa con ficha.
List<String> _stops(Iterable<AgentTodayCard> cards) => [
      for (final card in cards)
        for (final item in card.items)
          if (agentTodayHasSheet(item)) item.key,
    ];

class _AgentTodayViewState extends State<AgentTodayView>
    with _TodayRows<AgentTodayView>, WatchesTodayAsks<AgentTodayView> {
  bool _showsRest = false;
  bool _showsPast = false;
  bool _showsCalm = false;
  bool _showsDone = false;
  bool _showsEvents = false;
  bool _showsStatement = false;
  bool _showsReturns = false;
  bool _showsManual = false;

  /// De quién se miran las cosas. Nulo: todas.
  String? _whoseId;

  /// La que tiene abierto a quién pasársela, y las elegidas para pasar juntas.
  String? _passingKey;
  final _chosen = <String>{};

  void _toggleFace(AgentTodayCard card) =>
      setState(() => _passingKey = _passingKey == card.key ? null : card.key);

  void _toggleChosen(AgentTodayCard card) => setState(() {
        _passingKey = null;
        if (!_chosen.remove(card.key)) _chosen.add(card.key);
      });

  /// Con cinco a la vista, o la de siempre, por partes. Nulo mientras no se
  /// sabe.
  bool? _isShort = NewScreens.shared.known('hoy');

  /// La del manual en que alguien está escribiendo: la lista se puede poner al
  /// día, pero ella no cambia por otra.
  ShopManualAsk? _writing;

  @override
  void initState() {
    super.initState();
    unawaited(NewScreens.shared.isOn('hoy').then((isShort) {
      if (mounted && isShort != _isShort) setState(() => _isShort = isShort);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AgentTodayController>();
    final today = _isShort == null ? null : controller.today;
    final proof = widget.showsProof ? controller.proof : null;
    final hasSheet = widget.open && controller.sheet.item != null;
    final covered = hasSheet || proof != null;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Stack(fit: StackFit.expand, children: [
        // La lista queda montada debajo: al volver está en la misma fila.
        Offstage(
          offstage: covered,
          child: TickerMode(
            enabled: !covered,
            child: ExcludeFocus(
              excluding: covered,
              child: today != null
                  ? _isShort!
                      ? _shortList(context, controller, today)
                      : _list(context, controller, today)
                  : controller.loadError == null
                      ? const Center(child: BrandedLoading(size: 96))
                      : _Empty(
                          icon: Icons.cloud_off_outlined,
                          title: 'No cargó',
                          action: 'Reintentar',
                          onAction: () => unawaited(controller.refresh()),
                        ),
            ),
          ),
        ),
        if (hasSheet)
          AgentTodaySheetView(now: widget.clock().toUtc(), onRun: _runInSheet),
        if (proof != null)
          AgentTodayProof(
            proof: proof,
            onClose: () {
              context.read<RightToolbarService>().closeAssistantPage();
              controller.closeProof();
            },
          ),
      ]),
    );
  }

  /// Cinco a la vista, lo que toca ahora arriba. Lo demás, en una línea que
  /// dice cuántas son y de qué; lo hecho y lo automático, en otra al final
  /// (dueño, 2026-12-29: «que esté a la vista lo que precisamente tiene que
  /// estar a la vista… pero que se entienda dónde están las cosas»).
  Widget _shortList(
    BuildContext context,
    AgentTodayController controller,
    AgentToday read,
  ) {
    final now = widget.clock().toUtc();
    // Lo recién resuelto ocupa su lugar: la lista releída puede traer su paso
    // siguiente justo bajo el dedo.
    final receipt = controller.sheet.receiptAt(now);
    final today = receipt == null ? read : read.without(receipt.item.key);
    final turn = TodayTurn.of(today,
        phone: DeviceIdentity.isPhone, now: now, answered: todayAnswered);
    final plan = AgentTodayPlan.of(today,
        turn: turn,
        now: now,
        reviews: controller.reviews,
        answered: todayAnswered,
        // Con el equipo en una línea sobra alto: es para la lista.
        atSight: turn.team == null
            ? AgentTodayPlan.atSight
            : AgentTodayPlan.fitting(
                MediaQuery.sizeOf(context).height,
                touch: MediaQuery.sizeOf(context).width < 900,
                scale: MediaQuery.textScalerOf(context).scale(1),
              ));
    final next = turn.leavingTo(now: now);
    // Lo que quien sigue no puede abrir no se le ofrece.
    final leaving = next == null
        ? 0
        : TodayTurn.suggested(today, giver: turn.viewer)
            .where((card) => TodayTurn.canTake(next, card))
            .length;
    void handOff() => context
        .read<RightToolbarService>()
        .selectAssistantTab(AssistantTab.handoff);
    final closing = switch (today.closing) {
      final block? when !block.isEmpty => block,
      _ => null,
    };
    final lead = plan.lead;
    final team = switch (turn.team) {
      // Con alguien más a quien pasarle algo.
      final team?
          when team.crew
              .any((person) => person.employeeId != turn.viewer?.employeeId) =>
        team,
      _ => null,
    };
    // Lo que ya no está en la lista se suelta solo.
    final cardsByKey = {for (final card in today.cards) card.key: card};
    final chosen = {
      for (final key in _chosen)
        if (cardsByKey.containsKey(key)) key,
    };
    AgentTodayHandlers handlersOf(Iterable<AgentTodayCard> order) =>
        _handlers(controller,
            now: now,
            // En la lista de alguien, lo suyo no dice de quién es.
            viewerId: (team?.person(_whoseId) ?? turn.viewer)?.employeeId,
            isShort: true,
            passingKey: _passingKey,
            onFace: team == null ? null : _toggleFace,
            chosen: chosen,
            onChoose: team == null ? null : _toggleChosen,
            among: _stops(order));
    // En el orden en que se ve; después de las cinco se sigue con las demás.
    final handlers = handlersOf([
      if (closing != null) ...AgentToday.cardsFor(closing.waiting),
      if (closing != null) ...AgentToday.cardsFor(closing.other),
      ...turn.mine,
      if (lead != null) lead,
      ...plan.shown,
      ...plan.rest,
      for (final other in turn.others) ...other.cards,
    ]);

    final done = receipt == null
        ? null
        : _ReceiptRow(
            key: ValueKey(('agent-today-receipt', receipt.at)),
            receipt: receipt,
            title: receipt.title ??
                agentTodayShownLine(receipt.item, read, now: now).title,
            left: AgentTodayReceipt.lasts - now.difference(receipt.at),
            touch: handlers.touch,
            sheet: controller.sheet,
          );
    // Va después de la que tenía encima; si era la primera, arriba de todo.
    final (:shown, :rest) = _receiptPlace(plan, receipt);
    final isOpen = !plan.hides || _showsRest;
    final restRows = [
      ..._cardRows(plan.rest, handlers, receipt: done, at: rest),
      for (final task in plan.restReviews)
        _reviewRow(context, controller, task, now, handlers.touch,
            isNamed: true),
    ];
    // El banco trae sus propias preguntas y su título: lo demás va debajo.
    final hasBank = plan.bank > 0 && (isOpen || plan.splitsShop);
    final restLine = _OpensLine(
      key: const ValueKey('agent-today-rest'),
      icon: plan.splitsShop ? Icons.storefront_outlined : null,
      title:
          plan.splitsShop ? '${plan.hidden} del taller' : '${plan.hidden} más',
      facts: agentTodayRestSorts(plan, now: now),
      open: _showsRest,
      touch: handlers.touch,
      onToggle: () => setState(() => _showsRest = !_showsRest),
    );
    final first = [
      ..._cardRows(plan.shown, handlers,
          receipt: done,
          at: shown ?? (lead == null && rest == null ? 0 : null)),
      for (final task in plan.reviews)
        _reviewRow(context, controller, task, now, handlers.touch,
            isNamed: true),
      if (controller.reviewsFailed)
        _reviewsDown(context, controller, handlers.touch),
      if (plan.hides && !plan.splitsShop) restLine,
      if (isOpen && !hasBank && !plan.splitsShop) ...restRows,
    ];
    final after = [
      if (hasBank)
        _TodayBank(
          key: const ValueKey('agent-today-bank'),
          items: today.of(AgentTodayGroup.bank),
          compact: closing != null || first.isNotEmpty || lead != null,
          client: widget.bankClient ?? _bankClient,
          handlers: handlers,
        ),
      if (hasBank && restRows.isNotEmpty && !plan.splitsShop) ...[
        AISurfaceTitle(title: 'Lo demás', trailing: '${restRows.length}'),
        AISurface.rows(children: _ruled(restRows)),
      ],
      if (isOpen) ...[
        if (turn.others.isNotEmpty)
          TodayOthers(
            key: const ValueKey('agent-today-others'),
            turn: turn,
            handlers: handlers,
          ),
        if (today.later > 0 && today.returns == null)
          _later(context, today.later),
      ],
    ];
    final past = today.done.isEmpty && today.events.isEmpty
        ? const <Widget>[]
        : _past(context, today, now);
    final last = _grouped([
      if (plan.splitsShop) _ruled([restLine, if (_showsRest) ...restRows]),
      past,
      // También la que se acaba de dejar, aunque su aviso siga en su lugar.
      _returns(read, handlers),
      if (today.statement case final waiting?)
        [
          AgentTodayProofDrop(
            open: _showsStatement,
            touch: handlers.touch,
            rows: _ruled([
              _OpensLine(
                key: const ValueKey('agent-today-statement'),
                icon: Icons.account_balance_outlined,
                title: agentTodayStatementTitle(waiting),
                facts: [agentTodayStatementTotal(waiting)],
                open: _showsStatement,
                touch: handlers.touch,
                onToggle: () =>
                    setState(() => _showsStatement = !_showsStatement),
              ),
              if (_showsStatement)
                ..._statement(context, controller, waiting, now, isShort: true),
            ]),
          ),
        ],
      _photos(today, touch: handlers.touch),
      _manual(today, touch: handlers.touch),
    ]);

    final canHandOff = leaving == 0 && turn.offersAnytime;
    final whose = team?.person(_whoseId);
    final his =
        team == null ? const <TodayClaudeWork>[] : todayClaudeHas(today.cards);
    final showsHis = _whoseId == todayClaudeId && his.isNotEmpty;
    bool isOf(AgentTodayCard card, TodayPerson person) => todayBelongsTo(
          card,
          person: person,
          viewer: turn.viewer,
          viewerIsOwner: today.isOwner,
        );
    // En la lista de una persona, lo recién resuelto también sigue en su lugar.
    final cards = _withReceipt(receipt, today, read);
    Widget? receiptOf(AgentTodayCard card) =>
        card.key == receipt?.item.key ? done : null;
    final hisCards = [
      for (final card in cards)
        if (card.item.claude?.isHis ?? false) card,
    ];
    final list = RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        key: const PageStorageKey('agent-today'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          if (team == null)
            _Header(
              today: today,
              now: now,
              // En el computador del taller, quien está; no la cuenta abierta.
              name: turn.viewer?.name ?? _name(controller, today),
              reviews: controller.reviews.length,
              showsProgress: false,
              onHandOff: canHandOff ? handOff : null,
            )
          else
            // El equipo en una línea y la lista al tiro: el saludo y la fecha
            // no resolvían nada y ocupaban su lugar.
            Padding(
              padding: EdgeInsets.fromLTRB(
                  0, handlers.touch ? 5 : 10, 0, handlers.touch ? 5 : 10),
              child: Row(children: [
                Expanded(
                  child: TodayTeamStrip(
                    key: const ValueKey('agent-today-team'),
                    team: team,
                    viewer: turn.viewer,
                    selectedId: showsHis ? todayClaudeId : whose?.employeeId,
                    claude: his,
                    now: now,
                    counts: {
                      for (final person in team.crew)
                        person.employeeId: today.cards
                            .where((card) => isOf(card, person))
                            .length,
                    },
                    onSelect: (id) => setState(() => _whoseId = id),
                  ),
                ),
                if (canHandOff)
                  IconButton(
                    key: const ValueKey('today-handoff-link'),
                    tooltip: 'Pasar pendientes',
                    visualDensity: VisualDensity.standard,
                    constraints: BoxConstraints.tightFor(
                        width: handlers.touch ? 48 : 34,
                        height: handlers.touch ? 48 : 34),
                    padding: EdgeInsets.zero,
                    onPressed: handOff,
                    icon: Icon(Icons.swap_horiz,
                        size: 21,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
              ]),
            ),
          const ShopMarkEntry(),
          TodayAsksMe(touch: handlers.touch, clock: widget.clock),
          // Está desde antes de tocar a alguien: así ya sabe qué cabe hoy.
          if (team != null)
            TodayPersonDay(
              key: const ValueKey('agent-today-day'),
              today: today,
              person: whose,
              now: now,
              shop: cards,
              cards: [
                for (final card in cards)
                  if (whose != null && isOf(card, whose)) card,
              ],
              handlersOf: handlersOf,
              receiptOf: receiptOf,
              list: (cards, handlers) => _whoseList(
                cards,
                whose!.isMe ? 'Lo tuyo, al día' : '${whose.name}, al día',
                handlers,
                receiptOf,
              ),
            ),
          if (showsHis)
            ..._whoseList(
              hisCards,
              'Claude, al día',
              handlersOf(hisCards),
              receiptOf,
            )
          else if (whose == null) ...[
            if (leaving > 0) ...[
              TodayHandoffStrip(
                viewer: turn.viewer!,
                next: next!,
                count: leaving,
                onOpen: handOff,
              ),
              const SizedBox(height: 10),
            ],
            if (closing != null) ...[
              AgentTodayClosingBlock(
                closing: closing,
                day: today.day,
                handlers: handlers,
              ),
              const SizedBox(height: 10),
            ],
            if (turn.mine.isNotEmpty) ...[
              TodayMine(
                key: const ValueKey('agent-today-mine'),
                turn: turn,
                handlers: handlers,
              ),
              const SizedBox(height: 10),
            ],
            if (lead != null) ...[
              if (done != null && shown == null && rest == null) ...[
                AISurface(child: done),
                const SizedBox(height: 10),
              ],
              AgentTodayLeadCard(
                key: ValueKey('agent-today-lead-${lead.key}'),
                card: lead,
                handlers: handlers,
              ),
              if (first.isNotEmpty) const SizedBox(height: 8),
            ],
            if (first.isNotEmpty) AISurface.rows(children: _ruled(first)),
            if (today.cards.isEmpty &&
                controller.reviews.isEmpty &&
                !controller.reviewsFailed &&
                done == null)
              const _Empty(icon: Icons.done_all, title: 'Nada pendiente'),
            if (plan.splitsShop && lead == null && first.isEmpty && !hasBank)
              const _Empty(icon: Icons.done_all, title: 'Lo tuyo, al día'),
            ...after,
            if (last.isNotEmpty) ...[
              const SizedBox(height: 10),
              AISurface.rows(children: last),
            ],
            // Lo que ya pasó, con lo que ya está hecho.
            TodaySinceBlock(
              touch: handlers.touch,
              clock: widget.clock,
              margin: const EdgeInsets.only(top: 10),
            ),
          ],
        ],
      ),
    );
    if (team == null) return list;
    return TodayFaceColumn(
      child: LayoutBuilder(
        builder: (context, constraints) => Column(children: [
          Expanded(child: list),
          // Abajo, lo que se dice; con varias elegidas, a quién pasárselas.
          Offstage(
            offstage: chosen.isNotEmpty,
            child: TodaySayBox(
              key: const ValueKey('agent-today-say'),
              today: today,
              clock: widget.clock,
              room: constraints.maxHeight,
            ),
          ),
          if (chosen.isNotEmpty)
            _ChosenBar(
              cards: [for (final key in chosen) cardsByKey[key]!],
              onClose: () => setState(_chosen.clear),
              clock: widget.clock,
            ),
        ]),
      ),
    );
  }

  /// Sólo lo de una persona.
  List<Widget> _whoseList(
    List<AgentTodayCard> cards,
    String empty,
    AgentTodayHandlers handlers,
    Widget? Function(AgentTodayCard card) receiptOf,
  ) =>
      [
        if (cards.isEmpty)
          _Empty(icon: Icons.done_all, title: empty)
        else
          AISurface.rows(
            key: const ValueKey('agent-today-whose'),
            children: _ruled([
              for (final card in cards)
                receiptOf(card) ??
                    AgentTodayCardRows(card: card, handlers: handlers),
            ]),
          ),
      ];

  static int _indexOf(List<AgentTodayCard> cards, String key) =>
      cards.indexWhere((card) => card.items.any((item) => item.key == key));

  /// Las de [today] con la recién resuelta todavía en su lugar, como era. Si
  /// [read] la trae con su paso siguiente, ese lugar es el suyo; si no, va
  /// después de la que tenía encima.
  static List<AgentTodayCard> _withReceipt(
    AgentTodayReceipt? receipt,
    AgentToday today,
    AgentToday read,
  ) {
    final cards = [...today.cards];
    if (receipt == null) return cards;
    var place = _indexOf(read.cards, receipt.item.key);
    for (final key in receipt.before) {
      if (place >= 0) break;
      final above = _indexOf(cards, key);
      if (above >= 0) place = above + 1;
    }
    return cards
      ..insert(place.clamp(0, cards.length), AgentTodayCard(receipt.item));
  }

  /// Después de cuántas de las que están a la vista, o de las demás, va lo recién
  /// resuelto. Los dos nulos: arriba de todo.
  ({int? shown, int? rest}) _receiptPlace(
    AgentTodayPlan plan,
    AgentTodayReceipt? receipt,
  ) {
    int? after(List<AgentTodayCard> cards, String key) {
      final at = _indexOf(cards, key);
      return at < 0 ? null : at + 1;
    }

    for (final key in receipt?.before ?? const <String>[]) {
      if (_showsRest ? after(plan.rest, key) : null case final at?) {
        return (shown: null, rest: at);
      }
      if (after(plan.shown, key) case final at?) {
        return (shown: at, rest: null);
      }
      if (plan.lead?.items.any((item) => item.key == key) ?? false) {
        return (shown: 0, rest: null);
      }
    }
    return (shown: null, rest: null);
  }

  List<Widget> _cardRows(
    List<AgentTodayCard> cards,
    AgentTodayHandlers handlers, {
    required Widget? receipt,
    required int? at,
  }) =>
      [
        for (final (index, card) in cards.indexed) ...[
          if (receipt != null && at == index) receipt,
          AgentTodayCardRows(card: card, handlers: handlers),
        ],
        if (receipt != null && at != null && at >= cards.length) receipt,
      ];

  /// Varios grupos en un solo bloque, con una línea entre uno y otro.
  List<Widget> _grouped(List<List<Widget>> groups) {
    final shown = [
      for (final group in groups)
        if (group.isNotEmpty) group,
    ];
    return [
      for (final (index, group) in shown.indexed) ...[
        if (index > 0) const AISurfaceRule(),
        ...group,
      ],
    ];
  }

  /// Una línea entre dos filas.
  List<Widget> _ruled(List<Widget> rows) => [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const AISurfaceRule(),
          row,
        ],
      ];

  Widget _later(BuildContext context, int count) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
        child: Text(
          '$count para el próximo día',
          style: TextStyle(
            fontSize: 12.8,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  /// Las que se dejaron y vuelven solas, con lo que espera cada una.
  List<Widget> _returns(AgentToday today, AgentTodayHandlers handlers) {
    final waiting = today.returnCards;
    return [
      if (waiting.isNotEmpty)
        _OpensLine(
          key: const ValueKey('agent-today-returns'),
          icon: Icons.update,
          title: 'Vuelven solas',
          facts: ['${waiting.length}'],
          open: _showsReturns,
          touch: handlers.touch,
          onToggle: () => setState(() => _showsReturns = !_showsReturns),
        ),
      if (waiting.isNotEmpty && _showsReturns) ...[
        const AISurfaceRule(),
        AgentTodayReturns(
          cards: waiting,
          now: handlers.now,
          touch: handlers.touch,
          onOpen: handlers.onOpen,
        ),
      ],
    ];
  }

  /// Los pagos que va a contestar la próxima cartola: no se preguntan ni
  /// cuentan. Tocar uno lleva a anotarlo a mano (dueño, 2026-12-29: «yo no tengo
  /// tiempo para hacer eso»).
  List<Widget> _statement(
    BuildContext context,
    AgentTodayController controller,
    AgentTodayStatementWait waiting,
    DateTime now, {
    required bool isShort,
  }) {
    final handlers = _handlers(controller,
        now: now,
        isShort: isShort,
        isQuiet: true,
        among: [for (final item in waiting.items) item.key]);
    return [
      for (final item in waiting.items)
        AgentTodayCardRows(card: AgentTodayCard(item), handlers: handlers),
      if (agentTodayStatementThrough(waiting) case final through?)
        Padding(
          padding: EdgeInsets.fromLTRB(
              AISurface.inset + agentTodayIndentOf(context),
              10,
              AISurface.inset,
              12),
          child: Text(
            through,
            style: TextStyle(
              fontSize: 12.8,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
  }

  /// Lo hecho y lo que se hizo solo, en una sola historia que se abre.
  List<Widget> _past(BuildContext context, AgentToday today, DateTime now) {
    final done = today.done.length;
    final alone = today.events.length;
    final automatic = alone == 1 ? '1 automática' : '$alone automáticas';
    return [
      _OpensLine(
        key: const ValueKey('agent-today-past'),
        icon: Icons.check,
        tone: VinabikeThemeRoles.of(context).success.accent,
        title: switch (done) {
          0 => automatic,
          1 => '1 hecha hoy',
          _ => '$done hechas hoy',
        },
        facts: [if (done > 0 && alone > 0) automatic],
        open: _showsPast,
        touch: MediaQuery.sizeOf(context).width < 900,
        onToggle: () => setState(() => _showsPast = !_showsPast),
      ),
      if (_showsPast) ...[
        const AISurfaceRule(),
        const SizedBox(height: 5),
        for (final past in agentTodayPast(today))
          if (past.done case final done?)
            _doneLine(context, done, now, inHistory: true)
          else
            _eventLine(context, past.event!, now, inHistory: true),
        const SizedBox(height: 5),
      ],
    ];
  }

  /// La de siempre, por partes. Se borra cuando la corta se queda.
  Widget _list(
    BuildContext context,
    AgentTodayController controller,
    AgentToday today,
  ) {
    final now = widget.clock().toUtc();
    // Lo suyo va arriba, lo de un compañero que está queda en una línea, y
    // abajo sigue lo demás.
    final turn = TodayTurn.of(today,
        phone: DeviceIdentity.isPhone, now: now, answered: todayAnswered);
    final open = turn.placedKeys
        .fold(today, (AgentToday list, key) => list.without(key));
    final next = turn.leavingTo(now: now);
    // Lo que quien sigue no puede abrir no se le ofrece.
    final leaving = next == null
        ? 0
        : TodayTurn.suggested(today, giver: turn.viewer)
            .where((card) => TodayTurn.canTake(next, card))
            .length;
    void handOff() => context
        .read<RightToolbarService>()
        .selectAssistantTab(AssistantTab.handoff);
    final closing = today.closing;
    final hasClosing = closing != null && !closing.isEmpty;
    final first = hasClosing || turn.mine.isNotEmpty
        ? null
        : agentTodayLead(open, now: now);
    final bank = today.of(AgentTodayGroup.bank);
    final lead =
        bank.isEmpty || first?.group == AgentTodayGroup.first ? first : null;
    final remaining = open.afterClosingCards;
    final handlers = _handlers(controller,
        now: now,
        viewerId: turn.viewer?.employeeId,
        // En el orden en que se ve.
        among: _stops([
          if (hasClosing) ...AgentToday.cardsFor(closing.waiting),
          if (hasClosing) ...AgentToday.cardsFor(closing.other),
          ...turn.mine,
          if (lead != null) lead,
          for (final group in AgentTodayGroup.values) ...[
            if (group == AgentTodayGroup.calm)
              for (final other in turn.others) ...other.cards,
            for (final card in remaining)
              if (card.group == group && card.key != lead?.key) card,
          ],
        ]));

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
      if (group == AgentTodayGroup.calm && turn.others.isNotEmpty) {
        sections.add(TodayOthers(
          key: const ValueKey('agent-today-others'),
          turn: turn,
          handlers: handlers,
        ));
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

    final last = [
      if (today.done.isNotEmpty) _doneToday(context, today, now),
      if (today.events.isNotEmpty) _onItsOwn(context, today, now),
      if (today.returnCards case final waiting when waiting.isNotEmpty)
        _Disclosure(
          key: const ValueKey('agent-today-returns'),
          icon: Icons.update,
          title: 'Vuelven solas',
          trailing: '${waiting.length}',
          open: _showsReturns,
          onToggle: () => setState(() => _showsReturns = !_showsReturns),
          children: [
            AgentTodayReturns(
              cards: waiting,
              now: now,
              touch: handlers.touch,
              onOpen: handlers.onOpen,
            ),
          ],
        ),
      if (today.statement case final waiting?)
        _Disclosure(
          key: const ValueKey('agent-today-statement'),
          icon: Icons.account_balance_outlined,
          title: waiting.items.length == 1
              ? 'Espera la cartola'
              : 'Esperan la cartola',
          trailing: '${waiting.items.length} · '
              '${agentTodayStatementTotal(waiting)}',
          open: _showsStatement,
          onToggle: () => setState(() => _showsStatement = !_showsStatement),
          children:
              _statement(context, controller, waiting, now, isShort: false),
        ),
    ];
    final photos = _photos(today, touch: handlers.touch);
    final manual = _manual(today, touch: handlers.touch);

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
            // En el computador del taller, quien está; no la cuenta abierta.
            name: turn.viewer?.name ?? _name(controller, today),
            reviews: controller.reviews.length,
            onHandOff: leaving > 0 || !turn.offersAnytime ? null : handOff,
          ),
          TodaySinceBlock(touch: handlers.touch, clock: widget.clock),
          const ShopMarkEntry(),
          TodayAsksMe(touch: handlers.touch, clock: widget.clock),
          if (leaving > 0) ...[
            TodayHandoffStrip(
              viewer: turn.viewer!,
              next: next!,
              count: leaving,
              onOpen: handOff,
            ),
            if (hasClosing) const SizedBox(height: 12),
          ],
          if (hasClosing)
            AgentTodayClosingBlock(
              closing: closing,
              day: today.day,
              handlers: handlers,
            ),
          if (turn.mine.isNotEmpty)
            TodayMine(
              key: const ValueKey('agent-today-mine'),
              turn: turn,
              handlers: handlers,
            ),
          if (lead != null && leaving > 0) const SizedBox(height: 12),
          if (lead != null) ...[
            AgentTodayLeadCard(
              key: ValueKey('agent-today-lead-${lead.key}'),
              card: lead,
              handlers: handlers,
            ),
            TodayAskInList(
                item: lead.item, now: now, touch: handlers.touch, boxed: true),
          ],
          if (today.cards.isEmpty &&
              controller.reviews.isEmpty &&
              !controller.reviewsFailed)
            const _Empty(icon: Icons.done_all, title: 'Nada pendiente'),
          ...sections,
          if (today.later > 0 && today.returns == null)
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
          if (last.isNotEmpty || photos.isNotEmpty || manual.isNotEmpty) ...[
            const SizedBox(height: 20),
            AISurface.rows(children: _grouped([_ruled(last), photos, manual])),
          ],
        ],
      ),
    );
  }

  /// Las fotos que le faltan a la tienda: una línea al final, que lleva a sacarlas.
  /// No es una fila: no apura, y le sale igual a todos los que están en el local.
  List<Widget> _photos(AgentToday today, {required bool touch}) {
    final photos = today.photos;
    if (photos == null) return const [];
    return [
      _OpensLine(
        key: const ValueKey('agent-today-photos'),
        icon: Icons.photo_camera_outlined,
        title: photos.left == 1
            ? 'Sacar una foto para la tienda'
            : 'Sacar ${photos.left} fotos para la tienda',
        facts: const [],
        below: photos.waiting == 1
            ? '1 producto con stock, sin foto'
            : '${photos.waiting} productos con stock, sin foto',
        touch: touch,
        onToggle: () => unawaited(context
            .read<WorkspaceManager>()
            .pushActiveWorkspace<void>('/inventory/photos')
            .whenComplete(_today.refreshSoon)),
      ),
    ];
  }

  /// Lo que falta en el manual: una línea al final, que se abre. No es algo por
  /// hacer, y abierta entre los trabajos los dejaba más abajo que la pantalla
  /// (dueño, 2026-12-30: «¿por qué va primero que las verdaderas tareas? es
  /// súper invasiva»). Dice cuál es, y no cuántas faltan: «3 por contestar» no
  /// la contestó nadie en dos semanas. Cerrarla mientras se escribe no bota lo
  /// escrito.
  List<Widget> _manual(AgentToday today, {required bool touch}) {
    final unfinished = _writing ?? AgentTodayManual.unfinished;
    final ask = unfinished ?? today.manual;
    if (ask == null) return const [];
    return [
      _OpensLine(
        key: const ValueKey('agent-today-manual'),
        icon: Icons.menu_book_outlined,
        title: ask.short ?? 'Manual del taller',
        facts: [if (ask.short == null) '${ask.left} por contestar'],
        below: unfinished != null && !_showsManual
            ? 'Sin guardar'
            : ask.short == null
                ? null
                : 'Falta en el manual',
        open: _showsManual,
        touch: touch,
        onToggle: () {
          setState(() => _showsManual = !_showsManual);
          // Queda quién la abrió: sin eso no se sabe si llega.
          if (!_showsManual) return;
          for (final item in today.items) {
            if (item.manual == null) continue;
            context.read<AgentTodayController>().opened(item);
          }
        },
      ),
      if (_showsManual || _writing != null)
        Offstage(
          key: ValueKey('agent-today-manual-${ask.id}'),
          offstage: !_showsManual,
          child: AgentTodayManual(
            ask: ask,
            touch: touch,
            onHold: (writing) =>
                setState(() => _writing = writing ? ask : null),
          ),
        ),
    ];
  }

  Widget _doneToday(BuildContext context, AgentToday today, DateTime now) {
    return _Disclosure(
      key: const ValueKey('agent-today-done'),
      icon: Icons.check,
      tone: VinabikeThemeRoles.of(context).success.accent,
      title: 'Hecho hoy',
      trailing: '${today.done.length}',
      open: _showsDone,
      onToggle: () => setState(() => _showsDone = !_showsDone),
      children: [
        for (final done in today.done) _doneLine(context, done, now),
      ],
    );
  }

  Widget _onItsOwn(BuildContext context, AgentToday today, DateTime now) {
    return _Disclosure(
      key: const ValueKey('agent-today-events'),
      icon: Icons.bolt_outlined,
      title: 'Automático',
      trailing: '${today.events.length}',
      open: _showsEvents,
      onToggle: () => setState(() => _showsEvents = !_showsEvents),
      children: [
        for (final event in today.events) _eventLine(context, event, now),
      ],
    );
  }

  /// [inHistory]: la hora va en su columna, a la derecha.
  Widget _doneLine(
    BuildContext context,
    AgentTodayDone done,
    DateTime now, {
    bool inHistory = false,
  }) {
    final controller = context.read<AgentTodayController>();
    final title = agentTodayDoneText(done);
    final change = RecordChange(
      id: done.key,
      at: done.actedAt ?? done.at,
      aspect: 'done',
      actor: done.actor,
    );
    final at = agentTodayClock(change.at);
    // Con su prueba, la hora es la del dato.
    final proof = agentTodayProof(done, now: now);
    final opensAgain = done.reopenId != null;
    return _PastLine(
      key: ValueKey('agent-today-done-${done.key}'),
      text: title,
      actor: change.byAnother ? change.actor : null,
      onTap: change.byAnother
          ? (anchor) =>
              _openChange(anchor, change, title: title, jobId: done.jobId)
          : null,
      detail: proof ?? (inHistory && !opensAgain ? null : at),
      time: inHistory && !opensAgain ? at : null,
      actionLabel: opensAgain ? 'Volver a abrir' : null,
      onAction: controller.isBusy(done.key)
          ? null
          : () => unawaited(reopenAgentTodayItem(context, done)),
    );
  }

  Widget _eventLine(
    BuildContext context,
    AgentTodayEvent event,
    DateTime now, {
    bool inHistory = false,
  }) {
    final at = agentTodayWhen(event.at, now: now);
    final detail = [
      if (!inHistory) at,
      if (event.text case final text?) text,
    ].join(' · ');
    return _PastLine(
      text: agentTodayEventText(event),
      // Entre lo que hizo la gente, la seña dice que fue solo. Bajo «Automático»
      // ya lo dice el título, y «Claude respondió», quién.
      actor: inHistory ||
              (event.actor.kind == ChangeActorKind.claude &&
                  event.what != 'reply')
          ? event.actor
          : null,
      detail: detail.isEmpty ? null : detail,
      time: inHistory ? at.replaceFirst('hoy ', '') : null,
      onTap: event.what == 'reply'
          ? switch (event.conversationId) {
              null => null,
              final chat => (_) =>
                  context.read<RightToolbarService>().openChat(chat),
            }
          : (anchor) => _openChange(
                anchor,
                RecordChange(
                  id: event.undoId ?? '${event.what}:${event.at}',
                  at: event.at,
                  aspect: 'event',
                  what: event.type == 'approved' ? 'approve' : event.type,
                  quote: event.quote,
                  chatId: event.conversationId,
                  undoId: event.undoId,
                  actor: event.actor,
                ),
                title: agentTodayEventText(event),
                jobId: event.jobId,
              ),
    );
  }

  /// Algo que ya pasó: quién lo hizo o qué lo movió, la frase del chat, y
  /// «Deshacer» mientras siga siendo lo último.
  void _openChange(
    BuildContext anchor,
    RecordChange change, {
    required String title,
    String? jobId,
  }) =>
      unawaited(showChangeCard(
        anchor: anchor,
        change: change,
        kind: ChangeKind.job,
        recordId: jobId,
        clock: widget.clock,
        onUndone: () =>
            unawaited(context.read<AgentTodayController>().refresh()),
        fieldLabel: title,
      ));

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
    final handlers = _handlers(controller,
        now: widget.clock().toUtc(), among: _stops(shown));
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
    this.onHandOff,
    this.showsProgress = true,
  });

  /// «0 de 6» medía cuatro partes que ya no están.
  final bool showsProgress;
  final AgentToday today;
  final int reviews;
  final DateTime now;
  final String? name;

  /// Pasar pendientes a cualquier hora. Nulo si ya se ofrece abajo, si no hay a
  /// quién, o si está apagado.
  final VoidCallback? onHandOff;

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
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
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (onHandOff != null)
                AILink(
                  key: const ValueKey('today-handoff-link'),
                  label: 'Pasar pendientes',
                  touch: MediaQuery.sizeOf(context).width < 900,
                  color: scheme.onSurface,
                  onPressed: onHandOff,
                ),
            ],
          ),
          if (showsProgress && total > 0) ...[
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
              padding: EdgeInsets.only(
                left: AISurface.inset + agentTodayIndentOf(context),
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
    required this.trailing,
    required this.open,
    required this.onToggle,
    required this.children,
    this.tone,
  });

  final IconData icon;
  final String title;
  final String trailing;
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
                    trailing,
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
            const AgentTodayRule(),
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
    this.actor,
    this.detail,
    this.time,
    this.onTap,
    this.actionLabel,
    this.onAction,
  });

  final String text;

  /// La hora en su propia columna: el renglón mide menos y se busca de corrido.
  final String? time;

  /// Quién lo hizo, en el margen.
  final ChangeActor? actor;
  final String? detail;
  final void Function(BuildContext anchor)? onTap;

  /// «Volver a abrir», en lo que Claude dio por hecho.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return InkWell(
      onTap: onTap == null ? null : () => onTap!(context),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AISurface.inset,
          // Con el dedo, un renglón de una línea también mide lo suyo.
          vertical: time != null
              ? (touch ? 13 : 7)
              : touch
                  ? 8
                  : 10,
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // En la línea del ícono que encabeza la parte.
                  SizedBox(
                    width: agentTodayIndentOf(context),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        width: 19,
                        margin: EdgeInsets.only(
                          left: TodayFaceColumn.of(context) ? 7.5 : 0,
                        ),
                        padding: const EdgeInsets.only(top: 1),
                        child:
                            Center(heightFactor: 1, child: ChangeSign(actor)),
                      ),
                    ),
                  ),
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
                  if (time case final time?)
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        time,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.4,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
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

/// Las elegidas, y a quién pasárselas.
class _ChosenBar extends StatelessWidget {
  const _ChosenBar({
    required this.cards,
    required this.onClose,
    required this.clock,
  });

  final List<AgentTodayCard> cards;
  final VoidCallback onClose;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('agent-today-chosen'),
      color: scheme.surface,
      elevation: 10,
      shadowColor: scheme.shadow.withValues(alpha: .35),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: Text(
                  cards.length == 1 ? '1 elegida' : '${cards.length} elegidas',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('agent-today-chosen-close'),
                tooltip: 'Soltar',
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ]),
            TodayAssignPanel(cards: cards, onPassed: onClose, clock: clock),
          ]),
        ),
      ),
    );
  }
}
