/// Un corte del negocio: qué se mide, por dónde se corta, en qué fechas y sus
/// filas (20261217090000). Viene dentro de un dibujo del asistente y vuelve a
/// salir de `business_cut_v1` cada vez que se abre una fila o se mira de otra
/// forma.
///
/// Cómo se llama cada cosa lo dice la base (`measureLabel`, `byLabel`,
/// `period`, `views`, `tabs`…): una dimensión nueva aparece aquí sin publicar
/// la app.
library;

import 'package:flutter/foundation.dart';

@immutable
class BusinessCut {
  const BusinessCut({
    required this.rows,
    this.measure,
    this.by = '',
    this.split,
    this.start = '',
    this.end = '',
    this.today = '',
    this.compare = 'none',
    this.previousPeriod,
    this.filters = const <BusinessCutFilter>[],
    this.total = 0,
    this.previousTotal,
    this.series = const <BusinessCutChoice>[],
    this.restGroups = 0,
    this.restValue = 0,
    this.records = const <BusinessCutRecord>[],
    this.measureLabel = '',
    this.byLabel = '',
    this.period = '',
    this.unit = 'count',
    this.recordUnit = 'none',
    this.views = const <BusinessCutChoice>[],
    this.measures = const <BusinessCutChoice>[],
    this.tabs = const <BusinessCutChoice>[],
    this.periods = const <BusinessCutPeriod>[],
  });

  /// Nulo si las cifras las escribió el asistente: se dibujan, pero no hay nada
  /// que abrir detrás.
  final String? measure;
  final String by;
  final String? split;

  /// Fechas de Chile, `AAAA-MM-DD`.
  final String start;
  final String end;
  final String today;
  final String compare;
  final String? previousPeriod;
  final List<BusinessCutFilter> filters;
  final double total;
  final double? previousTotal;

  /// La segunda división: cada fila trae una parte por serie.
  final List<BusinessCutChoice> series;
  final List<BusinessCutRow> rows;

  /// Los grupos que no caben y cuánto suman.
  final int restGroups;
  final double restValue;

  /// Los documentos que hay detrás, cuando se mira uno por uno.
  final List<BusinessCutRecord> records;

  final String measureLabel;
  final String byLabel;
  final String period;

  /// `clp`, `percent`, `count`, `units`, `hours` o lo que haya escrito el
  /// asistente («días»).
  final String unit;
  final String recordUnit;

  /// De qué otras formas se mira, qué más se mide, y las fechas de siempre.
  final List<BusinessCutChoice> views;
  final List<BusinessCutChoice> measures;
  final List<BusinessCutPeriod> periods;

  /// Cómo se mira por dentro lo que se acaba de abrir.
  final List<BusinessCutChoice> tabs;

  bool get isLive => measure != null;
  bool get isByTime => by == 'day' || by == 'week' || by == 'month';

  /// En orden de calendario o de reloj; lo demás va de mayor a menor.
  bool get isOrdered => isByTime || by == 'weekday' || by == 'hour';

  /// En qué se fue lo vendido: todo lo que sigue a la primera fila resta.
  bool get isResultInParts => measure == 'result' && by == 'part';

  /// Lo que se le pide a la base para volver a leer este corte, cambiando sólo
  /// lo que se diga.
  Map<String, Object?> ask({
    String? measure,
    String? by,
    String? Function()? split,
    String? start,
    String? end,
    String? compare,
    int? limit,
  }) =>
      <String, Object?>{
        'measure': measure ?? this.measure,
        'by': by ?? this.by,
        'split': split == null ? this.split : split(),
        'start': start ?? this.start,
        'end': end ?? this.end,
        'compare': compare ?? this.compare,
        'filters': <Map<String, Object?>>[
          for (final filter in filters)
            <String, Object?>{'by': filter.by, 'key': filter.key},
        ],
        if (limit != null) 'limit': limit,
      };

  /// Lo que hay detrás de [row], o de una de sus partes.
  Map<String, Object?> askInside(
    BusinessCutRow row, {
    BusinessCutChoice? part,
    int? limit,
  }) =>
      <String, Object?>{
        ...ask(limit: limit),
        'compare': 'none',
        'into': <String, Object?>{
          'key': row.key,
          if (row.kind != null) 'kind': row.kind,
          if (part != null) 'split': part.key,
        },
      };

  /// La fila con todas sus letras: «noviembre», «semana del 14 dic».
  String longLabel(BusinessCutRow row) {
    if (!isLive) return row.longLabel ?? row.label;
    final date = DateTime.tryParse(by == 'month' ? '${row.key}-01' : row.key);
    if (date == null || !isByTime) return row.label;
    switch (by) {
      case 'month':
        final name = cutMonths[date.month - 1];
        final year = row.key.substring(0, 4);
        final whole = today.startsWith(year) ? name : '$name $year';
        if (!row.partial) return whole;
        if (end.startsWith(row.key)) return '$whole, al ${_day(end)}';
        return start.startsWith(row.key)
            ? '$whole, desde el ${_day(start)}'
            : whole;
      case 'week':
        return 'semana del ${row.label}';
      default:
        return '${_weekdays[date.weekday - 1]} ${row.label}';
    }
  }

  static int _day(String date) => int.tryParse(date.substring(8)) ?? 1;

  /// Un corte de la base. Lo que no se entiende entero no se dibuja.
  static BusinessCut? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final rows = _list(raw['rows'], BusinessCutRow._parse);
    final series = _list(raw['series'], BusinessCutChoice._parse);
    final records = _list(raw['records'], BusinessCutRecord._parse);
    final total = raw['total'];
    if (rows == null ||
        series == null ||
        records == null ||
        raw['measure'] is! String ||
        raw['by'] is! String ||
        raw['start'] is! String ||
        raw['end'] is! String ||
        total is! num) {
      return null;
    }
    for (final row in rows) {
      if (series.isNotEmpty && row.parts.length != series.length) return null;
    }
    return BusinessCut(
      measure: raw['measure'] as String,
      by: raw['by'] as String,
      split: _text(raw['split']),
      start: raw['start'] as String,
      end: raw['end'] as String,
      today: _text(raw['today']) ?? raw['end'] as String,
      compare: _text(raw['compare']) ?? 'none',
      previousPeriod: _text(raw['previousPeriod']),
      filters: _list(raw['filters'], BusinessCutFilter._parse) ??
          const <BusinessCutFilter>[],
      total: total.toDouble(),
      previousTotal: _number(raw['previousTotal']),
      series: series,
      rows: rows,
      restGroups: _number(raw['restGroups'])?.toInt() ?? 0,
      restValue: _number(raw['restValue']) ?? 0,
      records: records,
      measureLabel: _text(raw['measureLabel']) ?? '',
      byLabel: _text(raw['byLabel']) ?? '',
      period: _text(raw['period']) ?? '',
      unit: _text(raw['unit']) ?? 'count',
      recordUnit: _text(raw['recordUnit']) ?? 'none',
      views: _list(raw['views'], BusinessCutChoice._parse) ??
          const <BusinessCutChoice>[],
      measures: _list(raw['measures'], BusinessCutChoice._parse) ??
          const <BusinessCutChoice>[],
      tabs: _list(raw['tabs'], BusinessCutChoice._parse) ??
          const <BusinessCutChoice>[],
      periods: _list(raw['periods'], BusinessCutPeriod._parse) ??
          const <BusinessCutPeriod>[],
    );
  }

  /// Las cifras que escribió el asistente: sin fechas ni nada que abrir.
  static BusinessCut? tryParseWritten(Map<Object?, Object?> raw) {
    final rows = _list(raw['rows'], BusinessCutRow._parse);
    final series = _list(raw['series'], BusinessCutChoice._parse);
    final unit = _text(raw['unit']);
    if (rows == null || rows.isEmpty || series == null || unit == null) {
      return null;
    }
    for (final row in rows) {
      if (series.isNotEmpty && row.parts.length != series.length) return null;
    }
    return BusinessCut(
      rows: rows,
      series: series,
      unit: unit,
      total: rows.fold<double>(0, (sum, row) => sum + row.value),
    );
  }
}

@immutable
class BusinessCutRow {
  const BusinessCutRow({
    required this.key,
    required this.label,
    required this.value,
    this.longLabel,
    this.previous,
    this.partial = false,
    this.estimated = false,
    this.opens = false,
    this.parts = const <double?>[],
    this.kind,
  });

  final String key;
  final String label;
  final double value;

  /// Sólo en cifras escritas: «Día 16» para la etiqueta «16».
  final String? longLabel;

  /// Lo mismo, en el período con que se compara.
  final double? previous;

  /// Va a medias: hoy, el mes que corre, una semana cortada.
  final bool partial;

  /// Lo anotado no alcanza y la base lo calculó.
  final bool estimated;
  final bool opens;

  /// Cuánto es de cada serie.
  final List<double?> parts;

  /// Qué es la fila cuando el corte no alcanza a decirlo: una cuenta contable.
  final String? kind;

  static BusinessCutRow? _parse(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['value'];
    if (raw['key'] is! String || raw['label'] is! String || value is! num) {
      return null;
    }
    final parts = raw['parts'];
    if (parts != null &&
        (parts is! List || parts.any((one) => one != null && one is! num))) {
      return null;
    }
    return BusinessCutRow(
      key: raw['key'] as String,
      label: raw['label'] as String,
      value: value.toDouble(),
      previous: _number(raw['previous']),
      partial: raw['partial'] == true,
      estimated: raw['estimated'] == true,
      opens: raw['opens'] == true,
      parts: <double?>[
        if (parts is List)
          for (final one in parts) (one as num?)?.toDouble(),
      ],
      kind: _text(raw['kind']),
    );
  }
}

/// Un documento detrás de una fila.
@immutable
class BusinessCutRecord {
  const BusinessCutRecord({
    required this.kind,
    required this.id,
    required this.title,
    this.detail,
    this.at,
    this.value,
  });

  /// `sales_invoice`, `expense`, `purchase_invoice`, `workshop_job`, `shift` o
  /// `journal_entry`.
  final String kind;
  final String id;
  final String title;
  final String? detail;

  /// `AAAA-MM-DD` o `AAAA-MM-DDTHH:MM`, hora de Chile.
  final String? at;
  final double? value;

  /// «16 dic» o, si el documento trae una hora que sirve, «16 dic, 17:05».
  String? when({required bool withTime}) {
    final date = at == null ? null : DateTime.tryParse(at!);
    if (date == null) return null;
    final day = '${date.day} ${_shortMonths[date.month - 1]}';
    final time = at!.length >= 16 ? at!.substring(11, 16) : '00:00';
    // Antes del 22 de julio de 2026 la app guardaba la hora corrida.
    final trusted =
        time != '00:00' && date.isAfter(DateTime(2026, 7, 21, 23, 59));
    return withTime && trusted ? '$day, $time' : day;
  }

  static BusinessCutRecord? _parse(Object? raw) {
    if (raw is! Map ||
        raw['kind'] is! String ||
        raw['id'] is! String ||
        raw['title'] is! String) {
      return null;
    }
    return BusinessCutRecord(
      kind: raw['kind'] as String,
      id: raw['id'] as String,
      title: raw['title'] as String,
      detail: _text(raw['detail']),
      at: _text(raw['at']),
      value: _number(raw['value']),
    );
  }
}

/// Algo que se puede elegir, con su nombre: una medida, una forma de cortar o
/// una serie.
@immutable
class BusinessCutChoice {
  const BusinessCutChoice({required this.key, required this.label});

  final String key;
  final String label;

  static BusinessCutChoice? _parse(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'] ?? raw['by'];
    final label = raw['label'];
    return key is String && label is String
        ? BusinessCutChoice(key: key, label: label)
        : null;
  }
}

@immutable
class BusinessCutFilter {
  const BusinessCutFilter({
    required this.by,
    required this.key,
    required this.label,
  });

  final String by;
  final String key;
  final String label;

  static BusinessCutFilter? _parse(Object? raw) {
    if (raw is! Map || raw['by'] is! String || raw['key'] is! String) {
      return null;
    }
    return BusinessCutFilter(
      by: raw['by'] as String,
      key: raw['key'] as String,
      label: _text(raw['label']) ?? raw['key'] as String,
    );
  }
}

@immutable
class BusinessCutPeriod {
  const BusinessCutPeriod({
    required this.label,
    required this.start,
    required this.end,
  });

  final String label;
  final String start;
  final String end;

  static BusinessCutPeriod? _parse(Object? raw) {
    if (raw is! Map ||
        raw['label'] is! String ||
        raw['start'] is! String ||
        raw['end'] is! String) {
      return null;
    }
    return BusinessCutPeriod(
      label: raw['label'] as String,
      start: raw['start'] as String,
      end: raw['end'] as String,
    );
  }
}

const List<String> cutMonths = <String>[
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
const List<String> _shortMonths = <String>[
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sept',
  'oct',
  'nov',
  'dic',
];
const List<String> _weekdays = <String>[
  'lun',
  'mar',
  'mié',
  'jue',
  'vie',
  'sáb',
  'dom',
];

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

double? _number(Object? value) => value is num ? value.toDouble() : null;

/// Todas se entienden o ninguna sirve.
List<T>? _list<T>(Object? raw, T? Function(Object? one) parse) {
  if (raw == null) return <T>[];
  if (raw is! List) return null;
  final parsed = <T>[];
  for (final one in raw) {
    final item = parse(one);
    if (item == null) return null;
    parsed.add(item);
  }
  return parsed;
}
