import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../../ai_assistant/models/today_claude_copy.dart';
import 'today_handoff.dart';

/// La lista de «Hoy» partida por persona: lo de quien mira va primero, lo de un
/// compañero que está ahora queda en una línea, y lo demás sigue en su lugar.
///
/// Lo de alguien que no está nunca se pliega: quien está tiene que verlo.
/// Tampoco lo que tiene hora y ya toca: el reloj control dice que marcó, no que
/// alguien esté mirando.
@immutable
class TodayTurn {
  const TodayTurn._({
    this.team,
    this.viewer,
    this.mine = const [],
    this.others = const [],
  });

  factory TodayTurn.of(
    AgentToday today, {
    required bool phone,
    required DateTime now,
    Set<String> answered = const {},
  }) {
    final team = today.team;
    if (team == null) return const TodayTurn._();
    final viewer = team.viewer(phone: phone);
    final mine = <AgentTodayCard>[];
    final others = <String, List<AgentTodayCard>>{};
    for (final card in today.afterClosingCards) {
      final holder = card.item.assignee;
      if (holder == null || !canHand(card)) continue;
      if (viewer != null && holder.employeeId == viewer.employeeId) {
        mine.add(card);
        continue;
      }
      final person = team.person(holder.employeeId);
      final isNow = holder.day == null || holder.day == team.day;
      // La fila pide otra cosa que la que le dejaron: el cliente escribió. Eso
      // lo puede contestar cualquiera, así que se queda a la vista.
      final isTheirs = holder.work == card.item.thing?.work;
      if (person != null &&
          person.isHere &&
          isNow &&
          isTheirs &&
          // Contestó lo que quien mira le preguntó: queda a la vista.
          !answered.contains(card.item.thing?.subject) &&
          !isDue(card, now: now)) {
        others.putIfAbsent(person.employeeId, () => []).add(card);
      }
    }
    return TodayTurn._(
      team: team,
      viewer: viewer,
      mine: mine,
      others: [
        for (final person in team.people)
          if (others[person.employeeId] case final cards?)
            (person: person, cards: cards),
      ],
    );
  }

  final TodayTeam? team;
  final TodayPerson? viewer;
  final List<AgentTodayCard> mine;
  final List<({TodayPerson person, List<AgentTodayCard> cards})> others;

  /// ¿Se comprometió a una hora y ya toca, o pasó? Quien viene está por llegar.
  static bool isDue(AgentTodayCard card, {required DateTime now}) =>
      card.items.any((item) {
        final deadline = item.job?.deadline;
        return agentTodayIsDueNow(item, now: now) ||
            (deadline != null &&
                _hasClock(deadline) &&
                !now.isBefore(deadline.subtract(_soon)));
      });

  /// Un plazo a las 0:00 es un día sin hora.
  static bool _hasClock(DateTime at) {
    final local = shopTime(at);
    return local.hour != 0 || local.minute != 0;
  }

  static const _soon = Duration(minutes: 45);

  /// ¿Hay a quién pasarle cosas ahora? Con otra persona en el taller, o para
  /// quien manda a distancia. Quien está solo las pasa de a una, desde su
  /// ficha, y al irse se le ofrece.
  bool get offersAnytime {
    final viewer = this.viewer;
    return viewer != null &&
        (viewer.isRemote ||
            team!.people.any((person) =>
                person.isHere && person.employeeId != viewer.employeeId));
  }

  /// Las que ya tienen su parte arriba o plegada: no se repiten abajo.
  Set<String> get placedKeys => {
        for (final card in mine)
          for (final item in card.items) item.key,
        for (final other in others)
          for (final card in other.cards)
            for (final item in card.items) item.key,
      };

  /// ¿Se le puede dejar a alguien? Lo del banco, las preguntas del manual y lo
  /// que viene en camino, no.
  static bool canHand(AgentTodayCard card) =>
      card.item.thing != null &&
      !card.item.kind.isBank &&
      card.item.kind != AgentTodayKind.questions &&
      card.item.kind != AgentTodayKind.sourceDown &&
      card.item.kind != AgentTodayKind.appBehind &&
      card.group != AgentTodayGroup.coming;

  /// ¿La cuenta de [person] puede abrirla?
  static bool canTake(TodayPerson person, AgentTodayCard card) =>
      !card.items.any((item) =>
          person.cannot.contains(item.kind.code) ||
          (item.forOwner && person.cannot.contains('owner')));

  /// Lo que se ofrece ya marcado cuando se va [giver]: lo de este turno que no
  /// tiene otra persona.
  static List<AgentTodayCard> suggested(
    AgentToday today, {
    required TodayPerson? giver,
  }) =>
      [
        for (final card in today.cards)
          if (canHand(card) &&
              card.item.thing!.isForThisShift &&
              !isAnothers(card, giver: giver))
            card,
      ];

  /// ¿La tiene alguien que no es [giver]?
  static bool isAnothers(AgentTodayCard card, {required TodayPerson? giver}) {
    final holder = card.item.assignee;
    return holder != null && holder.employeeId != giver?.employeeId;
  }

  /// Cuánto antes de su hora se ofrece pasarlas. Con las marcas de 60 días,
  /// alcanza a verse en 57 de 66 salidas; las demás las toma el reloj control.
  static const _before = Duration(minutes: 20);

  /// Se sigue ofreciendo a quien se queda un rato más.
  static const _after = Duration(minutes: 75);

  /// A quién le toca, si a quien mira le queda poco de turno.
  TodayPerson? leavingTo({required DateTime now}) {
    final viewer = this.viewer;
    final next = team?.person(viewer?.nextId);
    if (viewer == null || next == null || !viewer.isHere) return null;
    bool near(DateTime? at) =>
        at != null &&
        !now.isBefore(at.subtract(_before)) &&
        now.isBefore(at.add(_after));
    return near(viewer.leavesAt) || near(viewer.until) ? next : null;
  }
}

/// Las cosas de [cards] como las recibe la base: cada una con lo que lleva
/// dentro, y de quién se sabía que era.
List<TodayHandoffItem> todayHandoffItems(
  Iterable<AgentTodayCard> cards, {
  String? Function(AgentTodayCard card)? noteOf,
}) =>
    [
      for (final card in cards)
        for (final item in card.items) ...[
          TodayHandoffItem(
            key: item.key,
            thing: item.thing,
            note: item.key == card.item.key ? noteOf?.call(card) : null,
            heldId: item.assignee?.id,
          ),
          for (final other in item.same) TodayHandoffItem(key: other.key),
        ],
    ];

const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

int _daysTo(DateTime day, DateTime now) {
  final today = shopTime(now);
  return DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
}

/// `hoy`, `mañana`, `jueves 31`.
String todayDayName(DateTime day, {required DateTime now}) =>
    switch (_daysTo(day, now)) {
      0 => 'hoy',
      1 => 'mañana',
      _ => '${_weekdays[day.weekday - 1]} ${day.day}',
    };

/// Cuándo podría hacerlas: `hoy hasta las 19:00`, `mañana 10:45`, `a distancia`.
/// [short], donde no cabe: `hasta las 19:00`.
String todayPersonWhen(
  TodayPerson person, {
  required DateTime day,
  required DateTime now,
  bool short = false,
}) {
  if (person.isRemote) return 'a distancia';
  if (_daysTo(day, now) == 0 && person.isHere) {
    final until = person.until;
    return [
      if (!short || until == null) 'hoy',
      if (until != null) 'hasta las ${agentTodayClock(until)}',
    ].join(' ');
  }
  final shift =
      person.shifts.where((shift) => shift.day == day).firstOrNull?.from;
  return [
    todayDayName(day, now: now),
    // A una hora que ya pasó no va a llegar.
    if (shift != null && shift.isAfter(now)) agentTodayClock(shift),
  ].join(' ');
}

/// Lo mismo en lo justo, al lado de su nombre: a qué hora llega, hasta cuándo está
/// o qué día viene.
String todayPersonSoon(
  TodayPerson person, {
  required DateTime day,
  required DateTime now,
}) {
  if (person.isRemote) return 'a distancia';
  if (_daysTo(day, now) != 0) return todayDayName(day, now: now);
  if (person.isHere) {
    final until = person.until;
    return until == null ? 'está' : 'hasta ${agentTodayClock(until)}';
  }
  final from =
      person.shifts.where((shift) => shift.day == day).firstOrNull?.from;
  return from == null || !from.isAfter(now) ? 'hoy' : agentTodayClock(from);
}

/// Los datos de una fila para decidir si se pasa: primero qué falta, si el
/// título no lo dice, y la plata sólo donde de eso se trata.
List<AgentTodayFact> todayHandFacts(
  AgentTodayItem item, {
  required AgentTodayLine line,
}) =>
    [
      if (item.kind == AgentTodayKind.jobQuote)
        AgentTodayFact(line.label, step: true),
      for (final fact in line.facts)
        if (!fact.money ||
            !const {
              AgentTodayKind.jobWorkshop,
              AgentTodayKind.jobDiagnose,
              AgentTodayKind.jobPaused,
            }.contains(item.kind))
          fact,
    ];

/// Lo que agrega a la fila que alguien la tenga, o que haya quedado de alguien.
/// En la parte de quien mira sobra: ahí ya dice de quién es.
List<AgentTodayFact> todayHolderFacts(
  AgentTodayItem item, {
  required String? viewerId,
  required DateTime now,
}) {
  if (todayClaudeFact(item) case final his?) return [his];
  if (item.assignee case final holder?) {
    if (viewerId != null && holder.employeeId == viewerId) return const [];
    final day = holder.day;
    final when = day == null || _daysTo(day, now) <= 0
        ? ''
        : ' ${todayDayName(day, now: now)}';
    return [AgentTodayFact('la tiene ${holder.name}$when')];
  }
  if (item.leftBy?.day case final day?) {
    final days = -_daysTo(day, now);
    return [
      AgentTodayFact(
        days <= 1 ? 'quedó de ayer' : 'quedó del ${_weekdays[day.weekday - 1]}',
        urgent: true,
      ),
    ];
  }
  return const [];
}

/// De quién viene lo que tiene quien mira: `De Ana, 13:40`. Nulo si no la
/// tiene, o si la tomó por su cuenta.
String? todayGivenBy(
  AgentTodayItem item, {
  required String? viewerId,
  required DateTime now,
}) {
  final holder = item.assignee;
  final by = holder?.byName;
  if (holder == null ||
      by == null ||
      by == holder.name ||
      holder.employeeId != viewerId) {
    return null;
  }
  final at = holder.at;
  return at == null
      ? 'De $by'
      : 'De $by, ${agentTodayWhen(at, now: now).replaceFirst('hoy ', '')}';
}

/// Una tarea que alguien tiene por un turno, como la ve quien mira. Tareas y
/// «Hoy» dicen lo mismo porque leen lo mismo; su responsable de siempre no
/// cambia.
@immutable
class TaskTurn {
  const TaskTurn({required this.holder, required this.isMine});

  final TodayHolder holder;

  /// La tiene quien mira: la trabaja igual que su responsable.
  final bool isMine;

  /// La seña en la fila: `de Ana` a quien la recibió, `la tiene Beto` a los
  /// demás. Con [amongHis], entre las de Beto, sólo de quién viene. Si es para
  /// otro día, lo dice.
  String sign({required DateTime now, bool amongHis = false}) {
    final by = holder.byName == holder.name ? null : holder.byName;
    return [
      if (isMine || amongHis)
        by == null ? 'para este turno' : 'de $by'
      else
        'la tiene ${holder.name}',
      if (_later(now) case final day?) day,
    ].join(' ');
  }

  /// Su línea en el detalle: `Este turno: Beto, de Ana`.
  String line({required DateTime now}) {
    final day = _later(now);
    final by = holder.byName == holder.name ? null : holder.byName;
    return '${day == null ? 'Este turno' : '${day[0].toUpperCase()}${day.substring(1)}'}: '
        '${holder.name}${by == null ? '' : ', de $by'}';
  }

  /// ¿Es para otro día? Con la fecha del taller, no la de este aparato.
  bool isLater({required DateTime now}) => _later(now) != null;

  String? _later(DateTime now) => switch (holder.day) {
        final day? when _daysTo(day, now) > 0 => todayDayName(day, now: now),
        _ => null,
      };
}

/// Las tareas que alguien tiene en este turno, por su id. Vacío si está apagado.
Map<String, TaskTurn> todayTaskTurns(
  AgentToday? today, {
  required bool phone,
  required String? userId,
}) {
  final team = today?.team;
  if (today == null || team == null) return const {};
  final viewer = team.viewer(phone: phone);
  return {
    for (final item in today.items)
      if (item.thing?.subject case final subject?
          when subject.startsWith('task:'))
        if (item.assignee case final holder? when !holder.isAlways)
          subject.substring(5): TaskTurn(
            holder: holder,
            isMine: viewer == null
                ? holder.userId != null && holder.userId == userId
                : holder.employeeId == viewer.employeeId,
          ),
  };
}

/// La nota que va con la fila: la de quien la dejó, también si no alcanzó.
String? todayNoteOf(AgentTodayItem item) =>
    item.assignee?.note ?? item.leftBy?.note;

/// Por qué una cosa no quedó.
String todaySkipText(TodaySkipped skipped, {required String to}) =>
    switch (skipped.reason) {
      TodaySkipReason.gone => 'ya está hecha',
      TodaySkipReason.taken =>
        skipped.name == null ? 'ya la tiene otro' : 'la tiene ${skipped.name}',
      TodaySkipReason.noAccess => '$to no puede abrirla',
      TodaySkipReason.private => 'es personal',
    };
