import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';

/// Una persona en el reloj control (`staff_clock_v1`): lo que se ve en su
/// ficha y desde cuándo está adentro. Ni sueldo ni horas.
@immutable
class ClockPerson {
  const ClockPerson({
    required this.employeeId,
    required this.firstName,
    required this.name,
    this.jobTitle,
    this.photoUrl,
    this.since,
    this.forgot,
  });

  factory ClockPerson.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    return ClockPerson(
      employeeId: json['employee_id'] as String,
      firstName: json['first_name'] as String? ?? name,
      name: name,
      jobTitle: json['job_title'] as String?,
      photoUrl: json['photo'] as String?,
      since: DateTime.tryParse(json['since'] as String? ?? ''),
      forgot: ForgottenExit.parse(json['forgot']),
    );
  }

  final String employeeId;
  final String firstName;
  final String name;
  final String? jobTitle;
  final String? photoUrl;

  /// Cuándo marcó su entrada. Nulo: no está.
  final DateTime? since;

  /// La salida que no marcó otro día. Se pone al marcar la entrada.
  final ForgottenExit? forgot;

  bool get isIn => since != null;

  String get initials => [
        for (final word in name.split(RegExp(r'\s+')))
          if (word.isNotEmpty) word[0].toUpperCase(),
      ].take(2).join();
}

/// Una jornada de otro día que quedó sin salida, y la hora que se sugiere
/// (`staff_clock_forgotten_internal`). El día del taller termina a las cuatro de
/// la mañana: antes de eso, quien sigue adentro no se ha olvidado de nada.
@immutable
class ForgottenExit {
  const ForgottenExit({required this.since, this.out, this.isUsual = false});

  static ForgottenExit? parse(Object? json) {
    final since = json is Map ? _time(json['since']) : null;
    return since == null
        ? null
        : ForgottenExit(
            since: since,
            out: _time((json as Map)['out']),
            isUsual: json['why'] == 'usual',
          );
  }

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  /// Cuándo marcó su entrada ese día.
  final DateTime since;

  /// La hora sugerida. Nula: entró después de la que suele marcar y del cierre.
  final DateTime? out;

  /// Es la que esa persona suele marcar ese día de la semana; si no, la de cierre.
  final bool isUsual;

  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];
  static const _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  static DateTime _shopDay(DateTime at) {
    final time = shopTime(at).subtract(const Duration(hours: 4));
    return DateTime.utc(time.year, time.month, time.day);
  }

  /// «martes».
  String get weekday => _weekdays[_shopDay(since).weekday - 1];

  /// «ayer», «el sábado 26», «el 12 de diciembre».
  String day(DateTime now) {
    final day = _shopDay(since);
    return switch (_shopDay(now).difference(day).inDays) {
      <= 1 => 'ayer',
      < 7 => 'el $weekday ${day.day}',
      _ => 'el ${day.day} de ${_months[day.month - 1]}',
    };
  }

  /// «Salida de ayer», «Salida del sábado 26».
  String title(DateTime now) {
    final day = this.day(now);
    return day == 'ayer' ? 'Salida de ayer' : 'Salida d$day';
  }

  /// Esa hora en esa jornada. Pasada la medianoche es la madrugada que sigue.
  DateTime at(int hour, int minute) {
    final day = _shopDay(since);
    return shopClockToUtc(
        day.year, day.month, day.day + (hour < 4 ? 1 : 0), hour, minute);
  }

  /// Si esa hora puede ser su salida: después de su entrada y antes de que ese
  /// día termine. La base comprueba lo mismo.
  bool fits(DateTime out) {
    final day = _shopDay(since);
    return out.isAfter(since) &&
        !out.isAfter(shopClockToUtc(day.year, day.month, day.day + 1, 4));
  }
}

/// Lo que quedó marcado, con la hora de la base (`staff_clock_mark_v1`).
@immutable
class ClockMark {
  const ClockMark({
    required this.employeeId,
    required this.leaving,
    this.attendanceId,
    this.at,
    this.left,
  });

  factory ClockMark.fromJson(Map<String, dynamic> json) => ClockMark(
        employeeId: json['employee_id'] as String,
        leaving: json['way'] == 'out',
        attendanceId: json['attendance_id'] as String?,
        at: DateTime.tryParse(json['at'] as String? ?? ''),
        left: switch (json['left']) {
          {'since': final String since} => (
              since: DateTime.parse(since),
              at: DateTime.tryParse(
                  (json['left'] as Map)['at'] as String? ?? ''),
            ),
          _ => null,
        },
      );

  final String employeeId;
  final bool leaving;
  final String? attendanceId;

  /// Nulo: se marcó la salida de alguien que no estaba adentro, y no quedó
  /// nada.
  final DateTime? at;

  /// La jornada de otro día que quedó cerrada con esta entrada. Sin [at], quedó
  /// sin hora y por revisar en Asistencias.
  final ({DateTime since, DateTime? at})? left;

  /// «Salida de ayer: 18:30», o nulo si no faltaba ninguna.
  String? leftSaid(DateTime now) {
    final left = this.left;
    if (left == null) return null;
    final out = left.at == null ? null : shopTime(left.at!);
    return '${ForgottenExit(since: left.since).title(now)}: '
        '${out == null ? 'sin hora' : '${out.hour}:${out.minute.toString().padLeft(2, '0')}'}';
  }
}
