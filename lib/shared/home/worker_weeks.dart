import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/current_user_profile.dart';
import '../services/database_service.dart';

/// Las horas y el pago abren el Inicio de quien trabaja en el taller y no
/// administra su contabilidad (dueño, 2026-12-26). Quien la administra sigue
/// abriendo en los ingresos y gastos.
bool homeOpensOnWorkerWeeks(CurrentUserProfile? profile) =>
    profile != null && profile.employee != null && !profile.canAccessAccounting;

/// En qué va el pago de una semana.
enum WorkerWeekState { running, due, paid, none }

/// Una semana de trabajo, de lunes a domingo.
@immutable
class WorkerWeek {
  const WorkerWeek({
    required this.monday,
    required this.hours,
    required this.amount,
    required this.state,
    this.paidOn,
  });

  final DateTime monday;
  final double hours;

  /// Lo que se pagó, o lo que se espera cobrar.
  final double amount;
  final WorkerWeekState state;
  final DateTime? paidOn;

  DateTime get sunday => DateTime(monday.year, monday.month, monday.day + 6);
}

/// Lo trabajado un día de esta semana.
@immutable
class WorkerDay {
  const WorkerDay({
    required this.day,
    required this.hours,
    this.start,
    this.end,
  });

  final DateTime day;
  final double hours;
  final DateTime? start;
  final DateTime? end;
}

/// Las semanas de quien abrió la app (`my_work_weeks_v1`): sus horas y su
/// pago, y los de nadie más.
@immutable
class WorkerWeeks {
  const WorkerWeeks({
    required this.today,
    required this.rate,
    required this.days,
    required this.weeks,
    this.usualHours,
    this.openSince,
    this.advance = 0,
  });

  final DateTime today;

  /// El valor de la hora. En cero no se habla de plata.
  final double rate;
  final List<WorkerDay> days;

  /// De la más antigua a la de ahora, que va al final.
  final List<WorkerWeek> weeks;

  /// Una semana habitual, o `null` si todavía no hay costumbre.
  final double? usualHours;

  /// Desde cuándo corre el turno abierto de hoy.
  final DateTime? openSince;

  /// Anticipos que todavía no se descuentan.
  final double advance;

  WorkerWeek get current => weeks.last;

  /// La semana de la que se descuenta el anticipo: la próxima que se paga.
  WorkerWeek get nextPaid => weeks.firstWhere(
        (week) => week.state == WorkerWeekState.due,
        orElse: () => current,
      );

  bool get hasPay => rate > 0 || weeks.any((week) => week.amount > 0);

  /// Lo mismo con el turno abierto sumado hasta [now], como se va a pagar:
  /// con un decimal.
  WorkerWeeks live(DateTime now) {
    final since = openSince;
    if (since == null) return this;
    final running = now.difference(since).inMinutes / 60;
    if (running <= 0) return this;
    double tenth(double hours) => (hours * 10).round() / 10;
    final hours = tenth(current.hours + running);
    return WorkerWeeks(
      today: today,
      rate: rate,
      usualHours: usualHours,
      openSince: since,
      advance: advance,
      days: [
        for (final day in days)
          day.day == today
              ? WorkerDay(
                  day: day.day,
                  hours: tenth(day.hours + running),
                  start: day.start ?? since,
                )
              : day,
      ],
      weeks: [
        ...weeks.take(weeks.length - 1),
        WorkerWeek(
          monday: current.monday,
          hours: hours,
          amount: (hours * rate).roundToDouble(),
          state: current.state,
          paidOn: current.paidOn,
        ),
      ],
    );
  }

  /// `null` si la cuenta no tiene ficha de trabajador.
  static WorkerWeeks? fromJson(Object? json) {
    if (json is! Map) return null;
    final weeks = [
      for (final row in json['weeks'] as List? ?? const [])
        if (row is Map)
          WorkerWeek(
            monday: _day(row['monday'])!,
            hours: _number(row['hours']),
            amount: _number(row['amount']),
            state: WorkerWeekState.values.asNameMap()[row['state']] ??
                WorkerWeekState.none,
            paidOn: _day(row['paidOn']),
          ),
    ];
    if (weeks.isEmpty) return null;
    return WorkerWeeks(
      today: _day(json['today'])!,
      rate: _number(json['rate']),
      usualHours:
          json['usualHours'] == null ? null : _number(json['usualHours']),
      openSince: _moment(json['openSince']),
      advance: _number(json['advance']),
      days: [
        for (final row in json['days'] as List? ?? const [])
          if (row is Map)
            WorkerDay(
              day: _day(row['day'])!,
              hours: _number(row['hours']),
              start: _moment(row['start']),
              end: _moment(row['end']),
            ),
      ],
      weeks: weeks,
    );
  }

  static double _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  static DateTime? _moment(Object? value) =>
      value == null ? null : DateTime.tryParse('$value');

  static DateTime? _day(Object? value) {
    final parsed = _moment(value);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }
}

class WorkerWeeksService {
  const WorkerWeeksService(this._database);

  final DatabaseService _database;

  Future<WorkerWeeks?> load() async =>
      WorkerWeeks.fromJson(await _database.supabase.rpc('my_work_weeks_v1'));
}

/// Las semanas en pantalla. Con un turno abierto suman solas cada minuto.
class WorkerWeeksController extends ChangeNotifier {
  WorkerWeeksController({
    required Future<WorkerWeeks?> Function() load,
    DateTime Function()? now,
  })  : _load = load,
        _now = now ?? DateTime.now;

  final Future<WorkerWeeks?> Function() _load;
  final DateTime Function() _now;

  WorkerWeeks? _weeks;
  DateTime? _readAt;
  Timer? _minute;
  int _request = 0;
  bool _disposed = false;

  bool loading = false;
  bool failed = false;

  /// La cuenta no tiene ficha de trabajador: no hay nada que mostrar.
  bool absent = false;

  WorkerWeeks? get weeks => _weeks?.live(_now());

  /// Al volver a la app. En el computador pasa cada vez que se cambia de
  /// ventana: lo que se leyó hace menos de un minuto sirve igual.
  Future<void> resume() async {
    final readAt = _readAt;
    if (readAt != null && _now().difference(readAt).inSeconds < 60) return;
    await load();
  }

  Future<void> load() async {
    if (_disposed) return;
    final request = ++_request;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final weeks = await _load();
      if (_disposed || request != _request) return;
      _weeks = weeks;
      _readAt = _now();
      absent = weeks == null;
      _minute?.cancel();
      _minute = weeks?.openSince == null
          ? null
          : Timer.periodic(
              const Duration(minutes: 1),
              (_) => notifyListeners(),
            );
    } catch (error) {
      if (_disposed || request != _request) return;
      debugPrint('No se leyeron las semanas de trabajo: $error');
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _minute?.cancel();
    super.dispose();
  }
}
