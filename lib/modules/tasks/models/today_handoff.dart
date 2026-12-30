import 'package:flutter/foundation.dart';

// Quién tiene cada cosa de «Hoy» (20261231080000). Se reparte la fila viva y no
// una copia: la base guarda la cosa y lo que hay que hacerle, durante un turno
// y con una nota, y la cierra sola cuando avanza. Aquí sólo se lee.
//
// Contrato: docs/architecture/repartir-y-traspaso.md.

/// Qué cosa es una fila y qué hay que hacerle. No cambia cuando cambia su
/// llave: la misma bici pasa por varias en un día.
@immutable
class TodayThing {
  const TodayThing({
    required this.subject,
    required this.work,
    this.base,
    this.isForThisShift = false,
    this.isStarted = false,
  });

  final String subject;
  final String work;

  /// Lo que pedía igual debajo de [work]: el cliente escribió, y la bici sigue
  /// por terminar.
  final String? base;

  /// Es de hoy y le toca a quien está: se ofrece ya marcada al repartir.
  final bool isForThisShift;

  /// Está a medias: ahí quien se va sabe algo que el otro no.
  final bool isStarted;

  Map<String, String> toMap() => {'subject': subject, 'work': work};

  static TodayThing? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final subject = _text(raw['subject']);
    final work = _text(raw['work']);
    if (subject == null || work == null) return null;
    return TodayThing(
      subject: subject,
      work: work,
      base: _text(raw['base']),
      isForThisShift: raw['turn'] == true,
      isStarted: raw['started'] == true,
    );
  }
}

/// Quién la tiene, o de quién quedó, con lo que le dejaron dicho.
@immutable
class TodayHolder {
  const TodayHolder({
    required this.name,
    this.id,
    this.employeeId,
    this.userId,
    this.byName,
    this.at,
    this.day,
    this.note,
    this.work,
    this.isAlways = false,
  });

  /// Nulo en el responsable de siempre de una tarea: no se devuelve desde aquí.
  final String? id;
  final String? employeeId;
  final String? userId;
  final String name;
  final String? byName;
  final DateTime? at;

  /// El día de su turno.
  final DateTime? day;
  final String? note;

  /// Qué le dejaron hacer.
  final String? work;

  /// Es el responsable de siempre de la tarea, no de un turno.
  final bool isAlways;

  static TodayHolder? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    if (name == null) return null;
    return TodayHolder(
      id: _text(raw['id']),
      employeeId: _text(raw['employee_id']),
      userId: _text(raw['user_id']),
      name: name,
      byName: _text(raw['by_name']),
      at: _instant(raw['at']),
      day: _day(raw['for_day']),
      note: _text(raw['note']),
      work: _text(raw['work']),
      isAlways: raw['always'] == true,
    );
  }
}

/// Un turno que viene: qué día, desde y hasta qué hora suele estar.
@immutable
class TodayShift {
  const TodayShift({required this.day, this.from, this.until});

  final DateTime day;
  final DateTime? from;
  final DateTime? until;

  static TodayShift? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final day = _day(raw['day']);
    if (day == null) return null;
    return TodayShift(
      day: day,
      from: _instant(raw['from']),
      until: _instant(raw['until']),
    );
  }
}

/// Alguien con cuenta, como lo dicen sus marcas del reloj control.
@immutable
class TodayPerson {
  const TodayPerson({
    required this.employeeId,
    required this.name,
    this.userId,
    this.isMe = false,
    this.isHere = false,
    this.isRemote = false,
    this.isMechanic = false,
    this.until,
    this.leavesAt,
    this.day,
    this.shifts = const [],
    this.cannot = const {},
    this.nextId,
    this.nextDay,
    this.given = 0,
    this.left = 0,
  });

  final String employeeId;
  final String? userId;
  final String name;

  /// La cuenta con que se lee es la suya. En el computador del taller puede
  /// estar otra persona: [TodayTeam.viewer].
  final bool isMe;
  final bool isHere;

  /// Nunca marca (quien manda, a distancia).
  final bool isRemote;

  /// Repara: las bicis que no tiene nadie son suyas.
  final bool isMechanic;

  /// Hasta qué hora se cuenta con que esté hoy, si está.
  final DateTime? until;

  /// A qué hora suele irse un día como hoy, aunque ya haya pasado.
  final DateTime? leavesAt;

  /// Para qué día le quedaría lo que se le deje ahora.
  final DateTime? day;

  /// Los próximos días que suele venir.
  final List<TodayShift> shifts;

  /// Lo que su cuenta no puede abrir; `owner`, lo que sólo ve quien manda.
  final Set<String> cannot;

  /// A quién le toca lo que deje, y para qué día. Nulo: sigue siendo quien está.
  final String? nextId;
  final DateTime? nextDay;

  /// Cuántas cosas le dejaron para hoy, y cuántas le quedan.
  final int given;
  final int left;

  /// Su turno de [day] ya partió y no hay ninguna marca suya.
  bool isUnmarked(DateTime day, {required DateTime now}) =>
      !isHere &&
      !isRemote &&
      shifts.any((shift) =>
          shift.day == day &&
          !(shift.from?.isAfter(now) ?? false) &&
          (shift.until?.isAfter(now) ?? true));

  static TodayPerson? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['employee_id']);
    final name = _text(raw['name']);
    if (id == null || name == null) return null;
    final next = raw['next'];
    final given = raw['given'];
    return TodayPerson(
      employeeId: id,
      userId: _text(raw['user_id']),
      name: name,
      isMe: raw['me'] == true,
      isHere: raw['here'] == true,
      isRemote: raw['remote'] == true,
      isMechanic: raw['mechanic'] == true,
      until: _instant(raw['until']),
      leavesAt: _instant(raw['leaves']),
      day: _day(raw['day']),
      shifts: [
        if (raw['days'] case final List list)
          for (final entry in list)
            if (TodayShift.fromMap(entry) case final shift?) shift,
      ],
      cannot: {
        if (raw['cannot'] case final List list)
          for (final kind in list) '$kind',
      },
      nextId: next is Map ? _text(next['employee_id']) : null,
      nextDay: next is Map ? _day(next['day']) : null,
      given: given is Map ? _count(given['all']) : 0,
      left: given is Map ? _count(given['open']) : 0,
    );
  }
}

/// Quién está en el taller y quién sigue. Nulo en [AgentToday] mientras
/// repartir esté apagado: la lista es la de siempre.
@immutable
class TodayTeam {
  const TodayTeam({
    required this.day,
    this.people = const [],
    this.atDeskId,
    this.isDeskUnknown = false,
  });

  final DateTime day;
  final List<TodayPerson> people;

  /// A quienes se les puede pasar algo: los del taller. Quien manda a distancia
  /// mira y reparte, pero no va en la lista (dueño, 2026-12-29: «sácame a mí de
  /// la lista»).
  List<TodayPerson> get crew => [
        for (final person in people)
          if (!person.isRemote) person,
      ];

  /// Quién está frente al computador del taller, que no siempre es de quien es
  /// la cuenta (`shop_person_at_internal`).
  final String? atDeskId;

  /// La cuenta es de alguien que no está, y hay más de una persona: no se
  /// adivina quién mira.
  final bool isDeskUnknown;

  /// Con quién se cuenta a esta hora: quien marcó y, mientras no marque nadie,
  /// quien tiene su turno ahora. La entrada se suele escribir al cerrar: a las
  /// 12:30 no había ninguna en 21 de 76 días (2026-12-30).
  bool countsOn(TodayPerson person, {required DateTime now}) =>
      person.isHere ||
      (person.isUnmarked(day, now: now) &&
          !people.any((other) => other.isHere));

  TodayPerson? person(String? employeeId) {
    if (employeeId == null) return null;
    for (final person in people) {
      if (person.employeeId == employeeId) return person;
    }
    return null;
  }

  /// Quién mira. En un teléfono, el dueño de la cuenta; en el computador, quien
  /// está. Nulo si no se sabe.
  TodayPerson? viewer({required bool phone}) {
    if (!phone) {
      if (isDeskUnknown) return null;
      if (person(atDeskId) case final desk?) return desk;
    }
    for (final person in people) {
      if (person.isMe) return person;
    }
    return null;
  }

  static TodayTeam? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final day = _day(raw['day']);
    if (day == null) return null;
    final desk = raw['person'];
    return TodayTeam(
      day: day,
      people: [
        if (raw['people'] case final List list)
          for (final entry in list)
            if (TodayPerson.fromMap(entry) case final person?) person,
      ],
      atDeskId: desk is Map ? _text(desk['employee_id']) : null,
      isDeskUnknown: desk is Map &&
          desk['away'] == true &&
          _text(desk['employee_id']) == null,
    );
  }
}

/// Una cosa que se deja, como la recibe la base. [heldId] dice de quién se
/// sabía que era al elegirla: si entremedio la tomó otra persona, no se pisa.
@immutable
class TodayHandoffItem {
  const TodayHandoffItem({
    required this.key,
    this.thing,
    this.note,
    this.heldId,
  });

  final String key;
  final TodayThing? thing;
  final String? note;
  final String? heldId;

  Map<String, Object?> toMap() => {
        'key': key,
        if (thing != null) 'thing': thing!.toMap(),
        if (note case final note?) 'note': note,
        if (heldId case final id?) 'was': id,
      };
}

/// Por qué una cosa no quedó.
enum TodaySkipReason {
  /// Ya se hizo, o dejó de estar en la lista.
  gone('gone'),

  /// La tomó o la repartió otra persona mientras tanto.
  taken('taken'),

  /// Su cuenta no puede abrirla.
  noAccess('no_access'),

  /// Es una tarea personal.
  private('private');

  const TodaySkipReason(this.code);
  final String code;
}

@immutable
class TodaySkipped {
  const TodaySkipped({required this.key, required this.reason, this.name});

  final String key;
  final TodaySkipReason reason;

  /// Quién la tiene, si la tomó otra persona.
  final String? name;
}

/// En qué quedó un traspaso.
@immutable
class TodayHandoffResult {
  const TodayHandoffResult({
    required this.handoffId,
    this.left = const [],
    this.skipped = const [],
  });

  final String handoffId;

  /// Las llaves que quedaron.
  final List<String> left;
  final List<TodaySkipped> skipped;

  static TodayHandoffResult fromMap(Map<Object?, Object?> raw) =>
      TodayHandoffResult(
        handoffId: '${raw['handoff']}',
        left: [
          if (raw['left'] case final List list)
            for (final entry in list)
              if (entry is Map)
                if (_text(entry['key']) case final key?) key,
        ],
        skipped: [
          if (raw['skipped'] case final List list)
            for (final entry in list)
              if (entry is Map)
                if (_text(entry['key']) case final key?)
                  TodaySkipped(
                    key: key,
                    reason: TodaySkipReason.values.firstWhere(
                      (reason) => reason.code == entry['reason'],
                      orElse: () => TodaySkipReason.gone,
                    ),
                    name: _text(entry['name']),
                  ),
        ],
      );
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int _count(Object? value) => value is num ? value.toInt() : 0;

DateTime? _instant(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toUtc();

/// Un día del taller, sin hora: pasarlo a UTC lo corre al anterior.
DateTime? _day(Object? value) => DateTime.tryParse(value?.toString() ?? '');
