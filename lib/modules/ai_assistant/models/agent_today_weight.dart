import 'package:flutter/foundation.dart';

/// Por qué una cosa de «Hoy» va donde va (`agent_today_points_internal`,
/// 20261231000000). Los códigos salen de la base: uno que esta versión no
/// conoce no se muestra.
enum AgentTodayReasonCode {
  /// Alguien espera una respuesta desde [AgentTodayReason.at].
  waits('waits'),
  promised('promised'),

  /// Su bici está aquí desde [AgentTodayReason.at].
  inside('inside'),

  /// Lo que falta de trabajo ya no cabe antes de su hora: hay que tomarla ya.
  /// El tiempo que demora es una estimación; si la hora no ha pasado, todavía
  /// puede alcanzar.
  late('late'),

  /// Tiene hora: [AgentTodayReason.at]. Sin ella, dijo sólo el día («paso
  /// mañana»). [AgentTodayReason.by] es hasta cuándo se puede empezar.
  clock('clock'),
  paid('paid'),
  claim('claim'),
  agreed('agreed'),

  /// El chat dice que ya se hizo y la tabla no.
  said('said'),
  hesitates('hesitates'),
  undelivered('undelivered'),

  /// Cuántos trabajos detiene: [AgentTodayReason.number].
  blocks('blocks'),

  /// Cuántas cosas se agotaron.
  gone('gone'),
  turn('turn'),

  /// Vence, o venció.
  due('due'),
  money('money'),
  started('started'),
  arrived('arrived'),
  missing('missing'),
  comes('comes'),
  ready('ready'),
  paused('paused'),
  noAnswer('no_answer'),
  theirTurn('their_turn'),
  unrecorded('unrecorded'),
  task('task'),
  mine('mine'),

  /// Alguien se la dejó a quien mira.
  assigned('assigned'),

  /// Alguien la dejó para un turno que ya pasó ([AgentTodayReason.on]) y no se
  /// alcanzó a hacer.
  left('left'),
  read('read'),
  gain('gain'),
  routine('routine'),
  closing('closing'),

  /// Quizás ya está hecha.
  maybeDone('maybe_done'),
  expired('expired'),

  /// Lleva [AgentTodayReason.number] días a la vista y nadie la ha tocado.
  untouched('untouched');

  const AgentTodayReasonCode(this.code);

  final String code;

  static AgentTodayReasonCode? fromCode(Object? code) {
    for (final reason in values) {
      if (reason.code == code) return reason;
    }
    return null;
  }
}

/// Una razón, con lo que la muestra: una hora, un día o un número.
@immutable
class AgentTodayReason {
  const AgentTodayReason(this.code, {this.at, this.on, this.by, this.number});

  final AgentTodayReasonCode code;
  final DateTime? at;
  final DateTime? on;

  /// Hasta qué hora se puede empezar y llegar a tiempo (20261231012000): su
  /// hora menos lo que demora un trabajo de ese precio.
  final DateTime? by;
  final num? number;

  static AgentTodayReason? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final code = AgentTodayReasonCode.fromCode(raw['c']);
    if (code == null) return null;
    final number = raw['n'];
    return AgentTodayReason(
      code,
      at: DateTime.tryParse('${raw['at'] ?? ''}')?.toUtc(),
      on: DateTime.tryParse('${raw['on'] ?? ''}'),
      by: DateTime.tryParse('${raw['by'] ?? ''}')?.toUtc(),
      number: number is num ? number : num.tryParse('${number ?? ''}'),
    );
  }
}

/// Cuánto pesa y por qué. El número ordena y no se muestra: un 47 no le dice
/// nada a nadie. Lo que se lee son las razones.
@immutable
class AgentTodayWeight {
  const AgentTodayWeight(this.score, [this.why = const []]);

  final int score;

  /// Hasta tres, la que más pesó primero.
  final List<AgentTodayReason> why;

  AgentTodayReason? operator [](AgentTodayReasonCode code) {
    for (final reason in why) {
      if (reason.code == code) return reason;
    }
    return null;
  }

  static AgentTodayWeight? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final score = raw['score'];
    if (score is! num) return null;
    return AgentTodayWeight(score.round(), [
      if (raw['why'] case final List list)
        for (final entry in list)
          if (AgentTodayReason.fromMap(entry) case final reason?) reason,
    ]);
  }
}

/// Quién abrió la fila o apretó su botón hace menos de quince minutos
/// (20261231004000). Informa: no la reserva ni la cambia de lugar.
@immutable
class AgentTodayDoing {
  const AgentTodayDoing({required this.since, this.userId, this.name});

  static const lasts = Duration(minutes: 15);

  final DateTime since;
  final String? userId;

  /// Quien está frente a esa cuenta. Nulo si hay más de una persona posible.
  final String? name;

  bool isOn(DateTime now) => now.difference(since) < lasts;

  @override
  bool operator ==(Object other) =>
      other is AgentTodayDoing &&
      other.since == since &&
      other.userId == userId &&
      other.name == name;

  @override
  int get hashCode => Object.hash(since, userId, name);

  static AgentTodayDoing? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final since = DateTime.tryParse('${raw['since'] ?? ''}')?.toUtc();
    if (since == null) return null;
    final name = raw['name']?.toString().trim() ?? '';
    return AgentTodayDoing(
      since: since,
      userId: raw['user_id']?.toString(),
      name: name.isEmpty ? null : name,
    );
  }
}

/// Quién tiene cada fila y si alguien decidió algo desde la última lectura
/// (`agent_today_marks_v1`, 20261231010000): lo que se pregunta cuando otro
/// equipo abre una fila, sin leer la lista entera.
@immutable
class AgentTodayMarks {
  const AgentTodayMarks({this.decided = false, this.doing = const {}});

  /// Hecha, para después, no corresponde o de vuelta: la lista cambió.
  final bool decided;

  /// Por llave de fila. Las de quien mira no vienen.
  final Map<String, AgentTodayDoing> doing;

  static AgentTodayMarks? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final doing = raw['doing'];
    return AgentTodayMarks(
      decided: raw['decided'] == true,
      doing: {
        if (doing is Map)
          for (final entry in doing.entries)
            if (AgentTodayDoing.fromMap(entry.value) case final who?)
              '${entry.key}': who,
      },
    );
  }
}

/// Lo que quizás ya está hecho y nadie marcó: la fila lo pregunta
/// (20261231002000).
enum AgentTodayDoubtKind {
  /// Pagó hace rato y sigue en «Terminado».
  delivered('delivered'),

  /// Un pago vencido hace días que nadie anotó.
  paid('paid'),

  /// Lleva [AgentTodayDoubt.days] días a la vista y nadie la ha tocado, con
  /// alguien esperando o plata de por medio: ¿sigue pendiente? Llega una por
  /// día. La primera semana al taller; después, a quien manda.
  stale('stale');

  const AgentTodayDoubtKind(this.code);

  final String code;
}

@immutable
class AgentTodayDoubt {
  const AgentTodayDoubt(this.what, {this.at, this.days});

  final AgentTodayDoubtKind what;

  /// Cuándo pagó.
  final DateTime? at;

  /// Cuántos días lleva a la vista.
  final int? days;

  static AgentTodayDoubt? fromMap(Object? raw) {
    if (raw is! Map) return null;
    for (final kind in AgentTodayDoubtKind.values) {
      if (kind.code != raw['what']) continue;
      final days = raw['days'];
      return AgentTodayDoubt(
        kind,
        at: DateTime.tryParse('${raw['at'] ?? ''}')?.toUtc(),
        days: days is num ? days.round() : null,
      );
    }
    return null;
  }
}

/// Otra igual que quedó dentro de esta fila: la segunda cotización de la misma
/// persona, la otra semana de sueldos.
@immutable
class AgentTodaySame {
  const AgentTodaySame(this.key, {this.id, this.number, this.on, this.amount});

  final String key;
  final String? id;
  final String? number;
  final DateTime? on;
  final double? amount;

  static AgentTodaySame? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString().trim() ?? '';
    if (key.isEmpty) return null;
    final amount = raw['amount'];
    return AgentTodaySame(
      key,
      id: raw['id']?.toString(),
      number: raw['number']?.toString(),
      on: DateTime.tryParse('${raw['on'] ?? ''}'),
      amount: amount is num ? amount.toDouble() : null,
    );
  }
}
