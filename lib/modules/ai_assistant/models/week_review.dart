import 'package:flutter/foundation.dart';

import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;

// La semana que terminó contra lo normal (`agent_today_week_internal`,
// 20261217010000). La base decide qué es lo normal; acá se lee y se nombra.

enum WeekMeasure {
  collected('collected', 'Cobrado'),
  arrived('arrived', 'Entraron'),
  delivered('delivered', 'Se entregaron'),
  webVisits('web_visits', 'Visitas a la web'),
  webContacts('web_contacts', 'Escribieron desde la web'),
  instagramPublished('instagram_published', 'Publicado en Instagram'),
  instagramFollowers('instagram_followers', 'Seguidores');

  const WeekMeasure(this.code, this.label);

  final String code;
  final String label;

  static WeekMeasure? fromCode(Object? code) {
    for (final measure in values) {
      if (measure.code == code) return measure;
    }
    return null;
  }
}

@immutable
class WeekReviewLine {
  const WeekReviewLine({
    required this.measure,
    required this.now,
    this.usual,
    this.change,
    this.weeks = const [],
  });

  final WeekMeasure measure;
  final double now;

  /// La semana del medio de las ocho anteriores. Nulo si todavía no hay cuatro.
  final double? usual;

  /// Contra la semana anterior: lo que se junta, como los seguidores.
  final double? change;

  /// De la más antigua a la que terminó. Nula la que no se medía.
  final List<double?> weeks;

  /// Cuánto se aleja de lo normal: −0,25 es un cuarto menos.
  double? get gap => switch (usual) {
        final usual? when usual > 0 => now / usual - 1,
        _ => null,
      };

  /// Bastante menos que lo normal. Una cuenta necesita además tres de
  /// diferencia: seis en vez de ocho pasa cualquier semana.
  bool get isLow =>
      (gap ?? 0) <= -0.2 &&
      (measure == WeekMeasure.collected || usual! - now >= 3);

  String get figure => weekFigure(measure, now);

  String? get usualFigure => switch (usual) {
        final usual? => weekFigure(measure, usual),
        _ => null,
      };

  String? get changeFigure => switch (change?.round()) {
        null => null,
        0 => 'igual',
        final int more when more > 0 => '+$more',
        final int less => '−${-less}',
      };

  static WeekReviewLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final measure = WeekMeasure.fromCode(raw['key']);
    final now = _number(raw['now']);
    if (measure == null || now == null) return null;
    return WeekReviewLine(
      measure: measure,
      now: now,
      usual: _number(raw['usual']),
      change: _number(raw['change']),
      weeks: [
        if (raw['weeks'] case final List weeks)
          for (final week in weeks) _number(week),
      ],
    );
  }
}

@immutable
class WeekReview {
  const WeekReview({
    required this.from,
    required this.to,
    required this.lines,
    this.holidays = 0,
  });

  /// Lunes y domingo, sin hora.
  final DateTime from;
  final DateTime to;
  final int holidays;
  final List<WeekReviewLine> lines;

  WeekReviewLine? of(WeekMeasure measure) {
    for (final line in lines) {
      if (line.measure == measure) return line;
    }
    return null;
  }

  /// `7 al 13 de diciembre · un feriado`.
  String get span {
    final days = from.month == to.month
        ? '${from.day} al ${to.day} de ${_months[to.month - 1]}'
        : '${from.day} de ${_months[from.month - 1]} al '
            '${to.day} de ${_months[to.month - 1]}';
    return switch (holidays) {
      0 => days,
      1 => '$days · un feriado',
      _ => '$days · $holidays feriados',
    };
  }

  static WeekReview? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = DateTime.tryParse(raw['from']?.toString() ?? '');
    final to = DateTime.tryParse(raw['to']?.toString() ?? '');
    if (from == null || to == null) return null;
    final lines = [
      if (raw['lines'] case final List list)
        for (final entry in list)
          if (WeekReviewLine.fromMap(entry) case final line?) line,
    ];
    if (lines.isEmpty) return null;
    return WeekReview(
      from: from,
      to: to,
      holidays: _number(raw['holidays'])?.toInt() ?? 0,
      lines: lines,
    );
  }
}

/// `$454.000`, `1.208`, `9`.
String weekFigure(WeekMeasure measure, double value) {
  if (measure == WeekMeasure.collected) return jobStepMoney(value);
  final digits = value.round().toString();
  return digits.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]}.',
  );
}

/// `25 % bajo lo normal`. Nada si está cerca de lo normal.
String? weekGap(WeekReviewLine line) {
  final gap = line.gap;
  if (gap == null || gap.abs() < 0.1) return null;
  final percent = (gap.abs() * 100).round();
  return '$percent % ${gap < 0 ? 'bajo' : 'sobre'} lo normal';
}

const _months = [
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

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
