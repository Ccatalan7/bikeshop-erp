import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';

// «Después» espera a que pase algo (20261231211000): qué puede esperar una fila
// de «Hoy», qué espera la que se dejó y por qué volvió, con sus palabras.

/// Qué tiene que pasar para que vuelva.
enum AgentTodayWaitFor {
  /// Que conteste un cliente o un proveedor.
  reply('reply'),

  /// Que llegue la pieza que le falta al trabajo.
  part('part'),

  /// Que la cartola llegue hasta ese día.
  bank('bank'),

  /// Que venga, o que llegue el día sin que haya venido.
  visit('visit'),
  day('day');

  const AgentTodayWaitFor(this.code);

  final String code;

  static AgentTodayWaitFor? fromCode(Object? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// Una fila esperando, o una manera de dejarla. Siempre tiene un tope: pasado
/// [until] vuelve aunque no haya pasado nada.
@immutable
class AgentTodayWait {
  const AgentTodayWait({
    required this.what,
    required this.until,
    this.conversationId,
    this.who,
    this.isSupplier = false,
    this.needs = const [],
    this.part,
    this.due,
  });

  final AgentTodayWaitFor what;
  final DateTime until;
  final String? conversationId;

  /// Quién contesta, o quién viene.
  final String? who;
  final bool isSupplier;
  final List<String> needs;

  /// «la cadena». Nulo si son varias distintas.
  final String? part;

  /// Qué día viene la pieza.
  final DateTime? due;

  static AgentTodayWait? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final what = AgentTodayWaitFor.fromCode(raw['for']);
    final until = DateTime.tryParse('${raw['until']}')?.toUtc();
    if (what == null || until == null) return null;
    final needs = raw['needs'];
    return AgentTodayWait(
      what: what,
      until: until,
      conversationId: raw['conversation']?.toString(),
      who: raw['who']?.toString(),
      isSupplier: raw['supplier'] == true,
      needs: [
        if (needs is List)
          for (final need in needs) '$need'
      ],
      part: raw['what']?.toString(),
      due: DateTime.tryParse('${raw['on']}'),
    );
  }

  static List<AgentTodayWait> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (fromMap(entry) case final wait?) wait,
      ];

  Map<String, Object?> toMap() => {
        'for': what.code,
        'until': until.toIso8601String(),
        if (conversationId != null) 'conversation': conversationId,
        if (who != null) 'who': who,
        if (isSupplier) 'supplier': true,
        if (needs.isNotEmpty) 'needs': needs,
        if (part != null) 'what': part,
        if (due case final day?) 'on': day.toIso8601String().substring(0, 10),
      };
}

/// Qué pasó para que una fila volviera.
enum AgentTodayCame {
  reply('reply'),
  part('part'),

  /// La pieza ya no hace falta.
  gone('gone'),

  /// La cartola pasó por ese día y no estaba.
  bank('bank'),

  /// Llegó el tope y no pasó nada.
  late('late');

  const AgentTodayCame(this.code);

  final String code;
}

@immutable
class AgentTodayReturned {
  const AgentTodayReturned(this.wait, this.came, this.at);

  final AgentTodayWait wait;
  final AgentTodayCame came;
  final DateTime at;

  static AgentTodayReturned? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at']}')?.toUtc();
    final wait = AgentTodayWait.fromMap({...raw, 'until': raw['at']});
    final came = [
      for (final value in AgentTodayCame.values)
        if (value.code == raw['came']) value,
    ].firstOrNull;
    return at == null || wait == null || came == null
        ? null
        : AgentTodayReturned(wait, came, at);
  }
}

// Con qué palabras ---------------------------------------------------------------

const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// `mañana`, `el viernes`, `el 19 ene`.
String _day(DateTime day, DateTime now) {
  final here = shopTime(now);
  final days = DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(here.year, here.month, here.day))
      .inDays;
  return switch (days) {
    <= 0 => 'hoy',
    1 => 'mañana',
    < 7 => 'el ${_weekdays[day.weekday - 1]}',
    _ => 'el ${day.day} ${_months[day.month - 1]}',
  };
}

String _capital(String text) => '${text[0].toUpperCase()}${text.substring(1)}';

bool _isMany(String? part) =>
    part == null || part.startsWith('las ') || part.startsWith('los ');

/// `Cuando conteste Paulina`, `El sábado, si no ha venido`, `Mañana`.
String agentTodayWaitLabel(AgentTodayWait wait, {required DateTime now}) {
  final until = _capital(_day(shopTime(wait.until), now));
  return switch (wait.what) {
    AgentTodayWaitFor.reply => 'Cuando conteste ${wait.who ?? 'el cliente'}',
    AgentTodayWaitFor.part => _isMany(wait.part)
        ? 'Cuando lleguen ${wait.part ?? 'las piezas'}'
        : 'Cuando llegue ${wait.part}',
    AgentTodayWaitFor.bank => 'Cuando aparezca en el banco',
    AgentTodayWaitFor.visit => '$until, si no ha venido',
    AgentTodayWaitFor.day => until,
  };
}

/// El tope, o cuándo viene la pieza: `o el jueves`, `viene el viernes`. Nulo si
/// lo que se espera ya es un día.
String? agentTodayWaitLimit(AgentTodayWait wait, {required DateTime now}) =>
    switch ((wait.what, wait.due)) {
      (AgentTodayWaitFor.day || AgentTodayWaitFor.visit, _) => null,
      (AgentTodayWaitFor.part, final due?) =>
        '${_isMany(wait.part) ? 'vienen' : 'viene'} ${_day(due, now)}',
      _ => 'o ${_day(shopTime(wait.until), now)}',
    };

/// Lo que dice al dejarla: `Vuelve cuando conteste Paulina`.
String agentTodayWaitSaid(AgentTodayWait wait, {required DateTime now}) {
  final label = agentTodayWaitLabel(wait, now: now);
  return 'Vuelve ${label[0].toLowerCase()}${label.substring(1)}';
}

/// Por qué está de vuelta: `Contestó hace 5 min`, `Llegó la cadena`, `Todavía no
/// contesta`. Nulo si sólo esperaba un día.
String? agentTodayReturnedText(
  AgentTodayReturned returned, {
  required DateTime now,
}) {
  final AgentTodayReturned(:wait, :came, :at) = returned;
  final who = wait.isSupplier ? wait.who : null;
  final part = wait.part ?? 'las piezas';
  final isMany = _isMany(wait.part);
  return switch (came) {
    AgentTodayCame.reply =>
      '${who == null ? 'Contestó' : 'Contestó $who'} ${_ago(at, now)}',
    AgentTodayCame.part => '${isMany ? 'Llegaron' : 'Llegó'} $part',
    AgentTodayCame.gone => 'Ya no hace${isMany ? 'n' : ''} falta $part',
    AgentTodayCame.bank => 'Llegó la cartola y no está',
    AgentTodayCame.late => switch (wait.what) {
        AgentTodayWaitFor.reply =>
          who == null ? 'Todavía no contesta' : '$who todavía no contesta',
        AgentTodayWaitFor.part =>
          'Todavía no ${isMany ? 'llegan' : 'llega'} $part',
        AgentTodayWaitFor.bank => 'Todavía no aparece en el banco',
        AgentTodayWaitFor.visit => 'No ha venido',
        AgentTodayWaitFor.day => null,
      },
  };
}

String _ago(DateTime at, DateTime now) {
  final minutes = now.difference(at).inMinutes;
  if (minutes < 1) return 'recién';
  if (minutes < 60) return 'hace $minutes min';
  final there = shopTime(at);
  final here = shopTime(now);
  final days = DateTime.utc(here.year, here.month, here.day)
      .difference(DateTime.utc(there.year, there.month, there.day))
      .inDays;
  final clock = '${there.hour}:${there.minute.toString().padLeft(2, '0')}';
  return switch (days) {
    <= 0 => 'a las $clock',
    1 => 'ayer a las $clock',
    _ => 'hace $days días',
  };
}
