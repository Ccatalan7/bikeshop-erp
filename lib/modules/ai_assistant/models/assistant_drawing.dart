/// Lo que el asistente elige dibujar dentro de una respuesta (2026-12-16): un
/// corte del negocio en la forma que mejor lo explica, cuánto falta para una
/// meta, y una cuenta con supuestos que se mueven.
///
/// El servidor ya revisó que las cifras salieran del ERP y que la forma le
/// quedara a los datos (`_shared/ai_agent/drawings.ts`).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'assistant_formula.dart';
import 'business_cut.dart';

enum AssistantDrawingKind {
  /// Un valor por fecha u hora, también bajo cero.
  bars('barras'),

  /// Cómo avanzan dos o tres cosas a la vez.
  lines('lineas'),

  /// Quién pesa más.
  ranking('ranking'),

  /// Cómo un total termina en otro.
  waterfall('cascada'),

  /// De qué se compone un total.
  parts('partes'),

  /// Qué día y a qué hora.
  map('mapa');

  const AssistantDrawingKind(this.code);

  final String code;
}

@immutable
class AssistantDrawing {
  const AssistantDrawing({
    required this.kind,
    required this.title,
    required this.cut,
    this.note,
    this.series,
    this.highlight,
    this.cumulative = false,
  });

  final AssistantDrawingKind kind;

  /// La conclusión, dicha por el asistente.
  final String title;
  final BusinessCut cut;

  /// Algo que hay que saber para leerlo.
  final String? note;

  /// Las series que se dibujan, la protagonista primero; nulo son todas.
  final List<String>? series;

  /// La fila en que parte la lectura.
  final String? highlight;

  /// Cada punto suma los anteriores.
  final bool cumulative;

  static AssistantDrawing? _parse(Map<Object?, Object?> raw) {
    final kind = AssistantDrawingKind.values
        .where((one) => one.code == raw['tipo'])
        .firstOrNull;
    final title = raw['titulo'];
    final written = raw['corte'];
    if (kind == null || title is! String || written is! Map) return null;
    final cut = written['measure'] is String
        ? BusinessCut.tryParse(written)
        : BusinessCut.tryParseWritten(written);
    if (cut == null || cut.rows.isEmpty) return null;
    if (kind == AssistantDrawingKind.map && cut.series.isEmpty) return null;
    final series = raw['series'];
    return AssistantDrawing(
      kind: kind,
      title: title,
      cut: cut,
      note: raw['nota'] is String ? raw['nota'] as String : null,
      series: series is List && series.isNotEmpty
          ? <String>[for (final one in series) '$one']
          : null,
      highlight: raw['destaca'] is String ? raw['destaca'] as String : null,
      cumulative: raw['acumulado'] == true,
    );
  }

  /// El `grafico` de las respuestas anteriores a la 1.0.123: una o dos series
  /// con las cifras puestas. Se dibuja con lo mismo que los demás.
  static AssistantDrawing? tryParseChart(String body) {
    final raw = _object(body);
    final title = raw?['titulo'];
    final labels = raw?['etiquetas'];
    final written = raw?['series'];
    if (title is! String ||
        labels is! List ||
        labels.length < 2 ||
        written is! List ||
        written.isEmpty) {
      return null;
    }
    final names = <String>[];
    final values = <List<double?>>[];
    for (final one in written.take(2)) {
      final list = one is Map ? one['valores'] : null;
      if (list is! List ||
          list.length != labels.length ||
          list.any((value) => value != null && value is! num)) {
        return null;
      }
      names.add('${(one as Map)['nombre'] ?? ''}');
      values.add(<double?>[
        for (final value in list) (value as num?)?.toDouble(),
      ]);
    }
    if (values.every((one) => one.every((value) => value == null))) {
      return null;
    }
    final several = names.length > 1;
    final step = raw!['por'];
    final unit = '${raw['unidad'] ?? ''}';
    return AssistantDrawing(
      kind: raw['tipo'] == 'lineas'
          ? AssistantDrawingKind.lines
          : AssistantDrawingKind.bars,
      title: title,
      cut: BusinessCut(
        unit: switch (unit) { r'$' => 'clp', '%' => 'percent', _ => unit },
        series: <BusinessCutChoice>[
          if (several || raw['tipo'] == 'lineas')
            for (final (index, name) in names.indexed)
              BusinessCutChoice(key: '$index', label: name),
        ],
        rows: <BusinessCutRow>[
          for (final (at, label) in labels.indexed)
            BusinessCutRow(
              key: '$at',
              label: '$label',
              longLabel: _chartLabel('$label', step is String ? step : ''),
              value: values.first[at] ?? 0,
              parts: several || raw['tipo'] == 'lineas'
                  ? <double?>[for (final one in values) one[at]]
                  : const <double?>[],
            ),
        ],
      ),
    );
  }

  static String _chartLabel(String label, String step) {
    final numbered = int.tryParse(label) != null;
    return switch (step) {
      'semana' when !numbered => 'semana del $label',
      _ when numbered && step.isNotEmpty => '$step $label',
      _ => label,
    };
  }
}

/// Cuánto va y cuánto falta.
@immutable
class AssistantGoal {
  const AssistantGoal({
    required this.title,
    required this.unit,
    required this.value,
    required this.target,
    required this.valueName,
    required this.targetName,
    this.note,
  });

  final String title;
  final String unit;
  final double value;
  final double target;
  final String valueName;
  final String targetName;
  final String? note;

  static AssistantGoal? _parse(Map<Object?, Object?> raw) {
    final value = raw['valor'];
    final target = raw['meta'];
    if (raw['titulo'] is! String ||
        raw['unidad'] is! String ||
        raw['nombreValor'] is! String ||
        raw['nombreMeta'] is! String ||
        value is! num ||
        target is! num ||
        target <= 0) {
      return null;
    }
    return AssistantGoal(
      title: raw['titulo'] as String,
      unit: raw['unidad'] as String,
      value: value.toDouble(),
      target: target.toDouble(),
      valueName: raw['nombreValor'] as String,
      targetName: raw['nombreMeta'] as String,
      note: raw['nota'] is String ? raw['nota'] as String : null,
    );
  }
}

/// «¿Y si…?»: una cuenta que se recalcula al mover sus supuestos.
@immutable
class AssistantSimulator {
  const AssistantSimulator({
    required this.title,
    required this.controls,
    required this.results,
  });

  final String title;
  final List<AssistantSimulatorControl> controls;

  /// El primero es el que se pregunta.
  final List<AssistantSimulatorResult> results;

  static AssistantSimulator? tryParse(String body) {
    final raw = _object(body);
    final controls = raw?['controles'];
    final results = raw?['resultados'];
    if (raw?['titulo'] is! String ||
        controls is! List ||
        controls.isEmpty ||
        results is! List ||
        results.isEmpty) {
      return null;
    }
    final movable = <AssistantSimulatorControl>[];
    for (final one in controls) {
      final control = AssistantSimulatorControl._parse(one);
      if (control == null) return null;
      movable.add(control);
    }
    final outcome = <AssistantSimulatorResult>[];
    for (final one in results) {
      final result = AssistantSimulatorResult._parse(
        one,
        movable.map((control) => control.id),
      );
      if (result == null) return null;
      outcome.add(result);
    }
    return AssistantSimulator(
      title: raw!['titulo'] as String,
      controls: movable,
      results: outcome,
    );
  }
}

@immutable
class AssistantSimulatorControl {
  const AssistantSimulatorControl({
    required this.id,
    required this.name,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.unit,
  });

  final String id;
  final String name;

  /// Donde parte.
  final double value;
  final double min;
  final double max;
  final double step;
  final String unit;

  int get divisions => ((max - min) / step).round().clamp(1, 400);

  static AssistantSimulatorControl? _parse(Object? raw) {
    if (raw is! Map ||
        raw['id'] is! String ||
        raw['nombre'] is! String ||
        raw['unidad'] is! String) {
      return null;
    }
    final numbers = <Object?>[
      raw['valor'],
      raw['min'],
      raw['max'],
      raw['paso'],
    ];
    if (numbers.any((one) => one is! num)) return null;
    final [value, min, max, step] = <double>[
      for (final one in numbers) (one! as num).toDouble(),
    ];
    if (min >= max || step <= 0 || value < min || value > max) return null;
    return AssistantSimulatorControl(
      id: raw['id'] as String,
      name: raw['nombre'] as String,
      value: value,
      min: min,
      max: max,
      step: step,
      unit: raw['unidad'] as String,
    );
  }
}

@immutable
class AssistantSimulatorResult {
  const AssistantSimulatorResult({
    required this.name,
    required this.formula,
    required this.unit,
    this.before,
  });

  final String name;
  final AssistantFormula formula;
  final String unit;

  /// Cómo está hoy.
  final double? before;

  static AssistantSimulatorResult? _parse(Object? raw, Iterable<String> ids) {
    if (raw is! Map ||
        raw['nombre'] is! String ||
        raw['formula'] is! String ||
        raw['unidad'] is! String) {
      return null;
    }
    final formula = AssistantFormula.tryParse(raw['formula'] as String, ids);
    final before = raw['antes'];
    if (formula == null || before != null && before is! num) return null;
    return AssistantSimulatorResult(
      name: raw['nombre'] as String,
      formula: formula,
      unit: raw['unidad'] as String,
      before: (before as num?)?.toDouble(),
    );
  }
}

/// Un bloque `dibujo`: un [AssistantDrawing], un [AssistantGoal] o nada.
Object? parseAssistantDrawing(String body) {
  final raw = _object(body);
  if (raw == null) return null;
  return raw['tipo'] == 'meta'
      ? AssistantGoal._parse(raw)
      : AssistantDrawing._parse(raw);
}

Map<Object?, Object?>? _object(String body) {
  try {
    final raw = jsonDecode(body);
    return raw is Map ? raw : null;
  } on FormatException {
    return null;
  }
}
