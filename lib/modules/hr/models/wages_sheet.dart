import 'package:flutter/foundation.dart';

// A quién se le paga una semana guardada y en qué quedó, como lo dicen
// `wages_sheet_v1` y `wages_paid_v1` (20261231126000). Los días van sin hora y
// en UTC, como las fechas de una cuenta por pagar.

DateTime? _day(Object? raw) {
  final date = raw is String ? DateTime.tryParse(raw) : null;
  return date == null ? null : DateTime.utc(date.year, date.month, date.day);
}

int _money(Object? raw) => raw is num ? raw.round() : 0;

/// Una persona de la semana.
@immutable
class WagesPerson {
  const WagesPerson({
    required this.line,
    required this.name,
    required this.total,
    required this.due,
    required this.toPay,
    this.advanced = 0,
    this.how,
    this.howName,
  });

  /// Su línea en la nómina.
  final String line;
  final String name;

  /// Lo que ganó, lo que falta de eso y lo que hay que entregarle hoy, con lo
  /// que ya recibió descontado.
  final int total;
  final int due;
  final int toPay;

  /// Lo que ya recibió como adelanto y se descuenta de esta semana.
  final int advanced;

  /// `transfer`, `cash`. Nulo: nadie ha dicho cómo se le paga.
  final String? how;
  final String? howName;

  bool get isCash => how == 'cash';

  /// Ya no se le debe nada de esta semana.
  bool get isPaid => due <= 0;

  static WagesPerson? fromMap(Object? raw) {
    if (raw is! Map || raw['line'] is! String) return null;
    return WagesPerson(
      line: raw['line'] as String,
      name: (raw['name'] as String? ?? '').trim(),
      total: _money(raw['total']),
      due: _money(raw['due']),
      toPay: _money(raw['to_pay']),
      advanced: [
        for (final advance in raw['advances'] as List? ?? const [])
          if (advance is Map) _money(advance['amount']),
      ].fold(0, (sum, amount) => sum + amount),
      how: raw['how'] as String?,
      howName: raw['how_name'] as String?,
    );
  }
}

@immutable
class WagesSheet {
  const WagesSheet({
    required this.id,
    required this.version,
    required this.from,
    required this.to,
    required this.closes,
    required this.people,
    this.isOn = true,
  });

  /// La nómina guardada y su versión: si alguien la guarda de nuevo, lo que se
  /// miraba ya no vale.
  final String id;
  final int version;
  final DateTime from;
  final DateTime to;

  /// El último día que se trabajó: antes de ése, lo que se entrega es un
  /// adelanto.
  final DateTime closes;
  final List<WagesPerson> people;

  /// Se puede anotar desde aquí. Si no, se paga en Nóminas.
  final bool isOn;

  /// A quién le falta.
  Iterable<WagesPerson> get unpaid => people.where((person) => !person.isPaid);

  int get toPay => people.fold(0, (sum, person) => sum + person.toPay);

  /// A quien no tiene cómo se le paga no se le puede anotar.
  bool get lacksHow =>
      unpaid.any((person) => person.how == null && person.toPay > 0);

  static WagesSheet? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = _day(raw['from']);
    final to = _day(raw['to']);
    if (raw['id'] is! String || from == null || to == null) return null;
    return WagesSheet(
      id: raw['id'] as String,
      version: _money(raw['version']),
      from: from,
      to: to,
      closes: _day(raw['closes']) ?? to,
      isOn: raw['on'] != false,
      people: [
        for (final person in raw['people'] as List? ?? const [])
          if (WagesPerson.fromMap(person) case final person?) person,
      ],
    );
  }
}

/// En qué quedó: cuánto se anotó, y cuánto falta si no era la semana entera.
@immutable
class WagesReceipt {
  const WagesReceipt({
    required this.key,
    required this.amount,
    required this.people,
    this.left = 0,
  });

  /// La llave con que se anotó: con ella se deshace.
  final String key;
  final int amount;
  final int people;
  final int left;

  static WagesReceipt? fromMap(Object? raw) {
    if (raw is! Map || raw['key'] is! String) return null;
    return WagesReceipt(
      key: raw['key'] as String,
      amount: _money(raw['amount']),
      people: _money(raw['people']),
      left: _money(raw['left']),
    );
  }
}
