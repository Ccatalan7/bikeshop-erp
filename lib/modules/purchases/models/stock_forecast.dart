import 'package:flutter/foundation.dart';

typedef StockWeek = ({
  DateTime from,
  double units,
  String? event,
  bool stockout
});
typedef StockFitFact = ({
  String key,
  String label,
  String value,
  String? unit,
  int matches,
  int written,
  bool decisive,
});
typedef StockEventOrder = ({
  String name,
  DateTime day,
  DateTime orderBy,
  int units
});
typedef StockCandidate = ({
  String key,
  String label,
  DateTime from,
  double units,
  int receipts
});

/// Sólo se lee al abrir una fila. Los días son fechas civiles del taller.
@immutable
class StockForecast {
  StockForecast.fromMap(Map raw)
      : key = raw['key'] as String,
        supplierId = raw['supplier_id'] as String?,
        everyDays = _int(raw['every_days']),
        leadDays = _int(raw['lead_days']),
        perMonth = _number(raw['per_month']),
        rawPerMonth = _number(raw['raw_per_month']),
        weeks = [
          for (final w in _rows(raw['weeks']))
            (
              from: _date(w['from']),
              units: _number(w['units']),
              event: w['event'] as String?,
              stockout: w['stockout'] == true
            ),
        ],
        events = [
          for (final e in _rows(raw['events']))
            (
              name: e['name'] as String,
              day: _date(e['day']),
              orderBy: _date(e['order_by']),
              units: _int(e['units'])
            ),
        ],
        fit = StockFit.fromMap(raw['fit'] ?? const {});

  final String key;
  final String? supplierId;
  final double perMonth;
  final double rawPerMonth;
  final int everyDays;
  final int leadDays;
  final List<StockWeek> weeks;
  final List<StockEventOrder> events;
  final StockFit fit;
}

/// Una elección entre fichas. No participa en el veredicto de toda la familia.
@immutable
class StockFitDifference {
  const StockFitDifference(this.options);
  final List<StockFitFact> options;

  String get description => '${options.first.label}: ${options.map((f) => [
        f.value,
        if (f.unit?.isNotEmpty == true) f.unit,
        '(${f.matches})'
      ].join(' ')).join(', ')}';

  static StockFitDifference? parse(Map field) {
    final options = [
      for (final row in _rows(field['readings']))
        if (row['value'] != null && _int(row['matches']) > 0)
          (
            key: field['key'] as String,
            label: field['label'] as String,
            value: row['value'].toString(),
            unit: field['unit'] as String?,
            matches: _int(row['matches']),
            written: 0,
            decisive: false,
          ),
    ];
    return options.length < 2 ? null : StockFitDifference(options);
  }
}

@immutable
class StockFit {
  StockFit.fromMap(Map raw)
      : products = _int(raw['products']),
        facts = [
          for (final f in _rows(raw['facts']))
            (
              key: f['key'] as String,
              label: f['label'] as String,
              value: f['value'].toString(),
              unit: f['unit'] as String?,
              matches: _int(f['matches']),
              written: _int(f['written']),
              decisive: f['decisive'] == true
            ),
        ],
        differs = [
          for (final field in _rows(raw['differs']))
            if (StockFitDifference.parse(field) case final choice?) choice,
        ],
        missing = [
          for (final f in _rows(raw['missing']))
            (id: f['product_id'] as String, name: f['name'] as String),
        ];

  final int products;
  final List<StockFitFact> facts;
  final List<StockFitDifference> differs;
  final List<({String id, String name})> missing;
}

@immutable
class StockEvents {
  StockEvents.fromMap(Map raw)
      : events = [for (final e in _rows(raw['events'])) StockEvent.fromMap(e)],
        candidates = [
          for (final c in _rows(raw['candidates']))
            (
              key: c['key'] as String,
              label: c['label'] as String,
              from: _date(c['from']),
              units: _number(c['units']),
              receipts: _int(c['receipts'])
            ),
        ];

  final List<StockEvent> events;
  final List<StockCandidate> candidates;
}

@immutable
class StockEvent {
  const StockEvent({
    this.id,
    required this.name,
    required this.day,
    required this.startsOn,
    required this.endsOn,
    required this.annual,
    required this.source,
    this.original,
  });

  factory StockEvent.fromMap(Map raw) => StockEvent(
        id: raw['id'] as String,
        name: raw['name'] as String,
        day: _date(raw['day']),
        startsOn: _date(raw['starts_on']),
        endsOn: _date(raw['ends_on']),
        annual: raw['annual'] == true,
        source: raw['source'] as String? ?? '',
        original: raw['original_day'] == null
            ? null
            : (
                day: _date(raw['original_day']),
                startsOn: _date(raw['original_starts_on']),
                endsOn: _date(raw['original_ends_on']),
              ),
      );

  final String? id;
  final String name;
  final DateTime day;
  final DateTime startsOn;
  final DateTime endsOn;
  final bool annual;
  final String source;

  /// Una repetición se muestra en el año que corresponde pero al editar
  /// importa la fecha de la fila original, también los 29 de febrero.
  final ({DateTime day, DateTime startsOn, DateTime endsOn})? original;

  Map<String, Object?> get params => {
        'p_name': name.trim(),
        'p_day': _iso(day),
        'p_starts_on': _iso(startsOn),
        'p_ends_on': _iso(endsOn),
        'p_annual': annual,
        'p_source': source.trim().isEmpty ? 'Equipo' : source.trim(),
        if (id != null) 'p_id': id,
      };
}

Iterable<Map> _rows(Object? rows) =>
    rows is List ? rows.whereType<Map>() : const [];
DateTime _date(Object? value) => DateTime.parse(value as String);
String _iso(DateTime day) => day.toIso8601String().substring(0, 10);
double _number(Object? value) => double.parse((value ?? 0).toString());
int _int(Object? value) => _number(value).round();
