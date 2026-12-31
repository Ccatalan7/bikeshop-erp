import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/services/quick_review_service.dart' show QuickReviewTask;
import '../../tasks/models/today_turn.dart';
import 'agent_today.dart';
import 'agent_today_copy.dart';

/// Qué queda a la vista en «Hoy» y qué abre su línea «14 más».
///
/// Cinco: lo que más pesa ahora. Al resolver una sube la que sigue. Medido del
/// 16 al 28 de diciembre de 2026: la lista traía unas veinte, partidas en cuatro
/// con su cuenta, y de 237 cosas hechas 5 pasaron por uno de sus botones.
@immutable
class AgentTodayPlan {
  const AgentTodayPlan._({
    required this.lead,
    required this.shown,
    required this.reviews,
    required this.rest,
    required this.restReviews,
    required this.bank,
    required this.others,
    required this.hides,
    this.splitsShop = false,
  });

  factory AgentTodayPlan.of(
    AgentToday today, {
    required TodayTurn turn,
    required DateTime now,
    List<QuickReviewTask> reviews = const [],
    Set<String> answered = const {},
    int atSight = atSight,
  }) {
    final placed = turn.placedKeys;
    final closing = today.closing;
    final hasClosing = closing != null && !closing.isEmpty;
    final cards = [
      for (final card in today.afterClosingCards)
        if (!placed.contains(card.key) && card.group != AgentTodayGroup.bank)
          card,
    ];
    // Lo de antes de cerrar, y lo que alguien le dejó a quien mira, ya va
    // primero.
    final splitsShop = today.isOwner && cards.any((card) => !_isOwners(card));
    final lead = hasClosing || turn.mine.isNotEmpty
        ? null
        : splitsShop
            ? _sorted([
                for (final card in cards)
                  if (_isOwners(card) &&
                      card.item.kind != AgentTodayKind.sourceDown)
                    card,
              ], today.byWeight ? _byWeight : (_, __) => 0)
                .firstOrNull
            : agentTodayLead(
                placed.fold(today, (list, key) => list.without(key)),
                now: now,
              );
    // Una parte que no se pudo leer se dice siempre: la lista está incompleta.
    final down = [
      for (final card in cards)
        if (card.item.kind == AgentTodayKind.sourceDown) card,
    ];
    var queue = [
      for (final card in cards)
        if (card.key != lead?.key && !down.contains(card)) card,
    ];
    // La base ya marcó las que no esperan. Las demás siguen por lo que pesan:
    // sin títulos que las separen, el orden es uno solo.
    if (today.byWeight) queue = _sorted(queue, _byWeight);
    // Lo que alguien del equipo contestó y quien mira no ha leído va primero.
    bool isAnswered(AgentTodayCard card) =>
        answered.contains(card.item.thing?.subject);
    if (answered.isNotEmpty) {
      queue = [
        ...queue.where(isAnswered),
        ...queue.where((card) => !isAnswered(card)),
      ];
    }

    final jobs = {
      for (final card in today.cards)
        for (final item in card.items)
          if (item.job?.id case final id?) id,
    };
    final bikes = [
      for (final task in reviews)
        if (!jobs.contains(task.jobId)) task,
    ];
    final bank = today.of(AgentTodayGroup.bank).length;

    final above = turn.mine.length +
        (lead == null ? 0 : 1) +
        (hasClosing
            ? closing.conversations.length +
                AgentToday.cardsFor(closing.other).length
            : 0);
    final room = max(0, atSight - above);
    if (splitsShop) {
      bool isHis(AgentTodayCard card) => _isOwners(card) || isAnswered(card);
      final his = queue.where(isHis).toList();
      return AgentTodayPlan._(
        lead: lead,
        shown: [...down, ...his.take(room)],
        reviews: const [],
        rest: [...his.skip(room), ...queue.where((card) => !isHis(card))],
        restReviews: bikes,
        bank: bank,
        others: turn.others.fold(0, (sum, one) => sum + one.cards.length),
        hides: true,
        splitsShop: true,
      );
    }
    final shown = min(room, queue.length);
    final shownBikes = min(room - shown, bikes.length);
    // Al banco se le contesta ahí mismo y ocupa lo suyo: con cinco cosas a la
    // vista espera en la línea; si quedó lugar, no.
    final waits = shown + shownBikes == room ? bank : 0;
    // Una o dos no se esconden: abrirlas cuesta lo mismo que leerlas.
    final hides =
        queue.length - shown + bikes.length - shownBikes + waits > _few;
    return AgentTodayPlan._(
      lead: lead,
      shown: [...down, ...hides ? queue.take(shown) : queue],
      reviews: hides ? bikes.sublist(0, shownBikes) : bikes,
      rest: hides ? queue.sublist(shown) : const [],
      restReviews: hides ? bikes.sublist(shownBikes) : const [],
      bank: bank,
      others: turn.others.fold(0, (sum, one) => sum + one.cards.length),
      hides: hides,
    );
  }

  /// Las que se ven sin abrir nada. En una pantalla alta caben más
  /// ([fitting]).
  static const atSight = 5;
  static const _few = 2;

  /// Cuántas caben en una pantalla de este [height]: el lugar que sobra es para la
  /// lista (dueño, 2026-12-29: «mostrando apenas 3 opciones»), hasta ocho.
  static int fitting(double height, {required bool touch, double scale = 1}) =>
      // Lo que no es lista: la barra, las pestañas, el equipo, las dos líneas
      // cerradas y la caja de abajo.
      ((height - (touch ? 420 : 320)) / ((touch ? 76 : 64) * scale))
          .floor()
          .clamp(atSight, 8);

  /// La primera, en la tarjeta oscura.
  final AgentTodayCard? lead;

  /// Las que siguen a la vista.
  final List<AgentTodayCard> shown;

  /// Bicis por revisar, a la vista si quedó lugar. Sólo las que no tienen su
  /// trabajo en la lista: dos filas por la misma bici son una cosa repetida, y
  /// el diagnóstico rápido está en la ficha de su trabajo.
  final List<QuickReviewTask> reviews;

  /// Las que abre su línea, en el mismo orden.
  final List<AgentTodayCard> rest;
  final List<QuickReviewTask> restReviews;

  /// Cuántas pregunta el banco. Van en su propia parte: se contestan ahí mismo.
  final int bank;

  /// Cuántas tiene un compañero que está en el taller, ya plegadas por persona.
  final int others;

  /// ¿Hay algo que abrir? Entonces el banco y lo de los compañeros van adentro.
  final bool hides;

  /// Quien lleva el negocio ve a la vista lo que sólo él puede hacer, el banco
  /// incluido; lo del taller va entero en su línea. Mirando la lista de verdad
  /// del 29 de diciembre, tres de sus cinco eran contar la caja, armar un
  /// presupuesto y cobrar una bici, y él no está en el taller.
  final bool splitsShop;

  static bool _isOwners(AgentTodayCard card) =>
      card.items.any((item) => item.forOwner);

  /// Cuántas dice la línea.
  int get hidden => hides
      ? rest.length + restReviews.length + (splitsShop ? 0 : bank) + others
      : 0;

  static int _byWeight(AgentTodayCard a, AgentTodayCard b) {
    final top = _top(b) - _top(a);
    return top != 0 ? top : _score(b) - _score(a);
  }

  static int _top(AgentTodayCard card) =>
      card.items.any((item) => item.isTop) ? 1 : 0;

  /// Lo que viene en camino no pesa: va al final.
  static int _score(AgentTodayCard card) => card.items
      .map((item) => item.weight?.score ?? -1)
      .fold(-1, (most, score) => score > most ? score : most);
}

/// De qué son las que no están a la vista: `1 viene hoy`, `5 en el taller`.
/// Primero la gente, que no se debería descubrir tarde: quien espera una
/// respuesta y quien viene hoy. Después, de lo que más hay.
List<String> agentTodayRestSorts(AgentTodayPlan plan, {required DateTime now}) {
  final counts = <_Sort, int>{};
  void add(_Sort? sort, [int count = 1]) {
    if (sort != null && count > 0) {
      counts[sort] = (counts[sort] ?? 0) + count;
    }
  }

  for (final card in plan.rest) {
    add(_comesToday(card.item, now) ? _Sort.visit : _sortOf(card.item));
  }
  add(_Sort.review, plan.restReviews.length);
  if (!plan.splitsShop) add(_Sort.bank, plan.bank);
  add(_Sort.others, plan.others);
  int rank(_Sort sort) => switch (sort) {
        _Sort.waiting => 1001,
        _Sort.visit => 1000,
        _ => counts[sort]!,
      };
  // Si empatan, en el orden de [_Sort].
  return [
    for (final sort in _sorted([
      for (final sort in _Sort.values)
        if (counts.containsKey(sort)) sort,
    ], (a, b) => rank(b) - rank(a)))
      '${counts[sort]} ${counts[sort] == 1 ? sort.one : sort.many}',
  ];
}

/// Los que empatan quedan como venían.
List<T> _sorted<T>(List<T> list, int Function(T a, T b) compare) {
  final placed = list.indexed.toList()
    ..sort((a, b) {
      final order = compare(a.$2, b.$2);
      return order != 0 ? order : a.$1 - b.$1;
    });
  return [for (final (_, item) in placed) item];
}

enum _Sort {
  waiting('por contestar'),
  workshop('en el taller'),
  pickup('para retirar'),
  visit('viene hoy', 'vienen hoy'),
  comes('por venir'),
  quote('presupuesto', 'presupuestos'),
  payment('pago', 'pagos'),
  transferIn('transferencia', 'transferencias'),
  bank('del banco'),
  web('pedido web', 'pedidos web'),
  chat('leída en un chat', 'leídas en un chat'),
  box('caja por ingresar', 'cajas por ingresar'),
  buy('por comprar'),
  count('por contar'),
  task('tarea', 'tareas'),
  review('por revisar'),
  coming('en camino'),
  others('la tiene otro', 'las tiene otro');

  const _Sort(this.one, [String? many]) : many = many ?? one;

  final String one;
  final String many;
}

bool _comesToday(AgentTodayItem item, DateTime now) {
  final visit = item.visit;
  if (visit == null) return false;
  final today = shopTime(now);
  final from = shopTime(visit.from);
  return from.year == today.year &&
      from.month == today.month &&
      from.day == today.day;
}

_Sort? _sortOf(AgentTodayItem item) => switch (item.kind) {
      AgentTodayKind.jobReply ||
      AgentTodayKind.chatReply ||
      AgentTodayKind.notDelivered =>
        _Sort.waiting,
      AgentTodayKind.jobWorkshop ||
      AgentTodayKind.jobDiagnose ||
      AgentTodayKind.jobPaused ||
      AgentTodayKind.jobLines =>
        _Sort.workshop,
      AgentTodayKind.jobPickup ||
      AgentTodayKind.jobUnclaimed ||
      AgentTodayKind.webPickup =>
        _Sort.pickup,
      AgentTodayKind.visit => _Sort.comes,
      AgentTodayKind.jobQuote ||
      AgentTodayKind.jobNoAnswer ||
      AgentTodayKind.jobOpenQuote ||
      AgentTodayKind.webQuote =>
        _Sort.quote,
      AgentTodayKind.orderPay ||
      AgentTodayKind.orderNote ||
      AgentTodayKind.freightPay ||
      AgentTodayKind.billDue ||
      AgentTodayKind.billUnclear =>
        _Sort.payment,
      AgentTodayKind.transferIn => _Sort.transferIn,
      AgentTodayKind.webStock ||
      AgentTodayKind.webTransfer ||
      AgentTodayKind.webReceipt ||
      AgentTodayKind.webPrepare =>
        _Sort.web,
      AgentTodayKind.ask => _Sort.chat,
      AgentTodayKind.orderEnter => _Sort.box,
      AgentTodayKind.partBuy ||
      AgentTodayKind.partWhich ||
      AgentTodayKind.stockBuy ||
      AgentTodayKind.stockShort =>
        _Sort.buy,
      AgentTodayKind.cashCount ||
      AgentTodayKind.stockCount ||
      AgentTodayKind.stockCheck =>
        _Sort.count,
      AgentTodayKind.task || AgentTodayKind.tasksOld => _Sort.task,
      AgentTodayKind.orderComing => _Sort.coming,
      // Un resumen o un aviso: se cuenta, sin nombrarlo.
      AgentTodayKind.priceReview ||
      AgentTodayKind.weekReview ||
      AgentTodayKind.monthReview ||
      AgentTodayKind.appBehind ||
      AgentTodayKind.questions ||
      AgentTodayKind.sourceDown ||
      AgentTodayKind.bankClosed ||
      AgentTodayKind.bankQuestion ||
      AgentTodayKind.bankUnread ||
      AgentTodayKind.bankCommission ||
      AgentTodayKind.bankMissing =>
        null,
    };

/// Algo que ya pasó hoy: lo que alguien hizo o lo que se movió solo.
typedef AgentTodayPast = ({
  DateTime at,
  AgentTodayDone? done,
  AgentTodayEvent? event,
});

/// Lo hecho y lo automático en una sola historia, lo último arriba.
List<AgentTodayPast> agentTodayPast(AgentToday today) => _sorted([
      for (final done in today.done)
        (at: done.actedAt ?? done.at, done: done, event: null),
      for (final event in today.events)
        (at: event.at, done: null, event: event),
    ], (a, b) => b.at.compareTo(a.at));
