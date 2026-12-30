import 'package:flutter/foundation.dart';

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
    );
  }

  final String employeeId;
  final String firstName;
  final String name;
  final String? jobTitle;
  final String? photoUrl;

  /// Cuándo marcó su entrada. Nulo: no está.
  final DateTime? since;

  bool get isIn => since != null;

  String get initials => [
        for (final word in name.split(RegExp(r'\s+')))
          if (word.isNotEmpty) word[0].toUpperCase(),
      ].take(2).join();
}

/// Lo que quedó marcado, con la hora de la base (`staff_clock_mark_v1`).
@immutable
class ClockMark {
  const ClockMark({
    required this.employeeId,
    required this.leaving,
    this.attendanceId,
    this.at,
  });

  factory ClockMark.fromJson(Map<String, dynamic> json) => ClockMark(
        employeeId: json['employee_id'] as String,
        leaving: json['way'] == 'out',
        attendanceId: json['attendance_id'] as String?,
        at: DateTime.tryParse(json['at'] as String? ?? ''),
      );

  final String employeeId;
  final bool leaving;
  final String? attendanceId;

  /// Nulo: se marcó la salida de alguien que no estaba adentro, y no quedó
  /// nada.
  final DateTime? at;
}
