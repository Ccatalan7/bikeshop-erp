import 'dart:math' as math;

import 'package:flutter/foundation.dart';

// El resultado de un mes, por dentro (`month_review_v1`, 20261218013000).

/// Un mes en el gráfico: lo que quedó después de pagar todo.
@immutable
class MonthMark {
  const MonthMark({
    required this.month,
    required this.result,
    this.partial = false,
    this.estimated = false,
  });

  /// Su día primero.
  final DateTime month;
  final int result;

  /// El que va corriendo.
  final bool partial;

  /// Con arriendo o sueldos que nadie ha anotado.
  final bool estimated;

  static MonthMark? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final month = monthFrom(raw['month']);
    final result = _whole(raw['result']);
    if (month == null || result == null) return null;
    return MonthMark(
      month: month,
      result: result,
      partial: raw['partial'] == true,
      estimated: raw['estimated'] == true,
    );
  }
}

enum MonthPartKind {
  sales('sales'),
  goods('goods'),
  wages('wages'),
  rent('rent'),
  other('other');

  const MonthPartKind(this.code);

  final String code;

  /// Lo vendido suma a lo que queda; lo demás resta.
  bool get adds => this == sales;

  static MonthPartKind? of(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Una línea de una parte: repuestos, una persona, una cuenta.
@immutable
class MonthLine {
  const MonthLine({
    required this.key,
    required this.label,
    required this.value,
    this.before,
  });

  final String key;
  final String label;
  final int value;

  /// Lo del mes anterior. Nulo si no se compara.
  final int? before;

  int get change => value - (before ?? value);

  static MonthLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final label = raw['label']?.toString().trim() ?? '';
    final value = _whole(raw['value']);
    if (label.isEmpty || value == null) return null;
    return MonthLine(
      key: raw['key']?.toString() ?? label,
      label: label,
      value: value,
      before: _whole(raw['before']),
    );
  }
}

/// Lo vendido, la mercadería, los sueldos… Los montos van en positivo.
@immutable
class MonthPart {
  const MonthPart({
    required this.kind,
    required this.value,
    this.before,
    this.estimated = false,
    this.lines = const [],
  });

  final MonthPartKind kind;
  final int value;
  final int? before;
  final bool estimated;
  final List<MonthLine> lines;

  int? get change => before == null ? null : value - before!;

  /// La línea que más movió la parte, si sola explica la mitad del cambio. En
  /// un cambio chico no hay nada que explicar.
  MonthLine? get driver {
    final change = this.change;
    if (change == null || lines.length < 2) return null;
    if (change.abs() < math.max(20000, before!.abs() * 0.04)) return null;
    MonthLine? most;
    for (final line in lines) {
      final effect = line.change * change.sign;
      if (effect > 0 && effect > (most?.change.abs() ?? 0)) most = line;
    }
    return most != null && most.change.abs() * 2 >= change.abs() ? most : null;
  }

  static MonthPart? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = MonthPartKind.of(raw['key']);
    final value = _whole(raw['value']);
    if (kind == null || value == null) return null;
    return MonthPart(
      kind: kind,
      value: value,
      before: _whole(raw['before']),
      estimated: raw['estimated'] == true,
      lines: _list(raw['rows'], MonthLine.fromMap),
    );
  }
}

enum MonthCheckKind {
  /// Hasta qué día llega la cartola.
  statement('statement'),

  /// Lo que el banco muestra y nadie explicó.
  bank('bank'),

  /// Lo que faltó o sobró en la caja.
  cash('cash'),
  wages('wages'),
  rent('rent'),

  /// Un pago de ese mes que no aparece pagado, o que todavía no vence.
  bill('bill'),

  /// Lo que se vendió ese mes y deben.
  owed('owed');

  const MonthCheckKind(this.code);

  final String code;

  static MonthCheckKind? of(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Un movimiento del banco o una venta, de los que hay que mirar.
@immutable
class MonthCheckLine {
  const MonthCheckLine({
    required this.title,
    required this.amount,
    this.id,
    this.number,
    this.on,
  });

  final String title;

  /// Lo que salió del banco va en negativo.
  final int amount;

  /// La factura. Un movimiento del banco no la tiene.
  final String? id;
  final String? number;
  final DateTime? on;

  static MonthCheckLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title']?.toString().trim() ?? '';
    final amount = _whole(raw['amount']);
    if (title.isEmpty || amount == null) return null;
    return MonthCheckLine(
      title: title,
      amount: amount,
      id: _text(raw['id']),
      number: _text(raw['number']),
      on: _day(raw['on']),
    );
  }
}

/// Algo que falta para creerle al mes.
@immutable
class MonthCheck {
  const MonthCheck({
    required this.kind,
    this.waiting = false,
    this.count = 0,
    this.amount,
    this.on,
    this.billKey,
    this.title,
    this.lines = const [],
  });

  final MonthCheckKind kind;

  /// Llega solo o todavía no vence: no hay nada que hacer.
  final bool waiting;
  final int count;
  final int? amount;
  final DateTime? on;
  final String? billKey;
  final String? title;
  final List<MonthCheckLine> lines;

  static MonthCheck? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = MonthCheckKind.of(raw['key']);
    // Una base más nueva puede revisar algo que esta versión no conoce.
    if (kind == null) return null;
    return MonthCheck(
      kind: kind,
      waiting: raw['state'] == 'wait',
      count: _whole(raw['count']) ?? 0,
      amount: _whole(raw['amount']),
      on: _day(raw['on']),
      billKey: _text(raw['bill']),
      title: _text(raw['title']),
      lines: _list(raw['rows'], MonthCheckLine.fromMap),
    );
  }
}

/// Algo que se anotó en el mes después de cerrarlo.
@immutable
class MonthLate {
  const MonthLate({
    required this.id,
    required this.title,
    required this.amount,
    this.isExpense = false,
    this.on,
  });

  final String id;
  final String title;

  /// Lo que le hizo a lo que quedó.
  final int amount;
  final bool isExpense;
  final DateTime? on;

  static MonthLate? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final amount = _whole(raw['amount']);
    if (id == null || amount == null) return null;
    return MonthLate(
      id: id,
      title: _text(raw['title']) ?? 'Sin nombre',
      amount: amount,
      isExpense: raw['kind'] == 'expense',
      on: _day(raw['on']),
    );
  }
}

/// Una parte que ya no dice lo mismo que el día del cierre.
@immutable
class MonthChange {
  const MonthChange({
    required this.kind,
    required this.was,
    required this.now,
  });

  final MonthPartKind kind;
  final int was;
  final int now;

  /// Lo que le hizo a lo que quedó.
  int get effect => kind.adds ? now - was : was - now;

  static MonthChange? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = MonthPartKind.of(raw['key']);
    final was = _whole(raw['was']);
    final now = _whole(raw['now']);
    if (kind == null || was == null || now == null) return null;
    return MonthChange(kind: kind, was: was, now: now);
  }
}

/// Un mes abierto.
@immutable
class MonthDetail {
  const MonthDetail({
    required this.month,
    required this.through,
    required this.result,
    this.partial = false,
    this.before,
    this.previous,
    this.parts = const [],
    this.warehouse = 0,
    this.warehouseLines = const [],
    this.checks = const [],
    this.closedAt,
    this.changes = const [],
    this.late = const [],
  });

  final DateTime month;

  /// El último día que cuenta.
  final DateTime through;
  final bool partial;
  final int result;

  /// Lo que quedó el mes anterior. Nulo si no se compara.
  final int? before;
  final DateTime? previous;
  final List<MonthPart> parts;

  /// Conteos y stock pasado a consumible: no son de lo vendido ese mes. Con su
  /// signo, y de qué son.
  final int warehouse;
  final List<MonthLine> warehouseLines;
  final List<MonthCheck> checks;
  final DateTime? closedAt;
  final List<MonthChange> changes;
  final List<MonthLate> late;

  /// Lo que quedaba el día que cerró, si después cambió.
  int? get closedResult => changes.isEmpty
      ? null
      : result - changes.fold(0, (sum, change) => sum + change.effect);

  static MonthDetail? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final month = monthFrom(raw['month']);
    final through = _day(raw['through']);
    final result = _whole(raw['result']);
    if (month == null || through == null || result == null) return null;
    return MonthDetail(
      month: month,
      through: through,
      result: result,
      partial: raw['partial'] == true,
      before: _whole(raw['before']),
      previous: monthFrom(raw['previous']),
      parts: _list(raw['parts'], MonthPart.fromMap),
      warehouse: _whole(raw['warehouse']) ?? 0,
      warehouseLines: _list(raw['warehouse_rows'], MonthLine.fromMap),
      checks: _list(raw['checks'], MonthCheck.fromMap),
      closedAt: DateTime.tryParse(raw['closed_at']?.toString() ?? '')?.toUtc(),
      changes: _list(raw['changes'], MonthChange.fromMap),
      late: _list(raw['later'], MonthLate.fromMap),
    );
  }
}

/// Los meses, y uno abierto.
@immutable
class MonthReview {
  const MonthReview({
    required this.today,
    this.months = const [],
    this.detail,
  });

  final DateTime today;

  /// Del más viejo al más nuevo. Vacía en un taller sin ventas.
  final List<MonthMark> months;
  final MonthDetail? detail;

  static MonthReview? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final today = _day(raw['today']);
    if (today == null) return null;
    return MonthReview(
      today: today,
      months: _list(raw['months'], MonthMark.fromMap),
      detail: MonthDetail.fromMap(raw['month']),
    );
  }
}

/// `2026-11` a su día primero.
DateTime? monthFrom(Object? raw) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(raw?.toString() ?? '');
  if (match == null) return null;
  final month = int.parse(match[2]!);
  return month < 1 || month > 12
      ? null
      : DateTime.utc(int.parse(match[1]!), month);
}

/// `2026-11`, como viaja en la dirección y a la base.
String monthCode(DateTime month) => '${month.year.toString().padLeft(4, '0')}-'
    '${month.month.toString().padLeft(2, '0')}';

List<T> _list<T extends Object>(Object? raw, T? Function(Object?) read) => [
      if (raw is List)
        for (final one in raw)
          if (read(one) case final value?) value,
    ];

int? _whole(Object? raw) => raw is num ? raw.round() : null;

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _day(Object? raw) {
  final day = DateTime.tryParse(raw?.toString() ?? '');
  return day == null ? null : DateTime.utc(day.year, day.month, day.day);
}
