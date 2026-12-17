import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_answer_blocks.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/assistant_drawing.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/assistant_figures.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/assistant_formula.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/business_cut.dart';

/// Lo que manda el servidor y lo que entiende la app, con el mismo archivo que
/// prueba `_shared/ai_agent/drawings_test.ts`. Todo inventado.
void main() {
  final contract = jsonDecode(
    File('test/fixtures/assistant_drawings.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final answers = <List<AIAssistantAnswerBlock>>[
    for (final answer in contract['answers'] as List)
      parseAIAssistantAnswer((answer as Map)['drawn'] as String),
  ];
  AssistantDrawing drawing(int at) =>
      answers[at].whereType<AIAssistantAnswerDrawing>().single.drawing;

  test('cada respuesta del servidor se dibuja', () {
    expect(
      [
        for (final answer in answers)
          answer
              .map((block) => switch (block) {
                    AIAssistantAnswerDrawing(:final drawing) =>
                      drawing.kind.name,
                    AIAssistantAnswerGoal() => 'goal',
                    AIAssistantAnswerSimulator() => 'simulator',
                    AIAssistantAnswerText() => 'text',
                    _ => 'otra cosa',
                  })
              .join(' '),
      ],
      [
        'text bars',
        'lines',
        'bars',
        'lines',
        'ranking',
        'waterfall',
        'parts',
        'map',
        'goal',
        'parts',
        'simulator',
      ],
    );
  });

  test('el dibujo trae lo que eligió el asistente y el corte entero', () {
    final result = drawing(0);
    expect(result.title, 'Septiembre salvó el trimestre');
    expect(result.note, 'Octubre va hasta el día 16');
    expect(result.highlight, '2026-09');
    expect(result.cut.isLive, isTrue);
    expect(result.cut.rows.map((row) => row.value),
        [-120000, -40000, 300000, -50000]);
    expect(result.cut.rows.last.partial, isTrue);

    expect(drawing(1).series, ['Servicio', 'Componentes']);
    expect(drawing(1).cut.rows.first.parts, [300000, 170000, 30000]);
    expect(drawing(2).series, isNull);
    expect(drawing(3).cumulative, isTrue);
    expect(drawing(3).cut.previousPeriod, '1 sept – 5 sept');
    expect(drawing(4).cut.restGroups, 3);
    expect(drawing(6).cut.isResultInParts, isTrue);
    expect(drawing(7).cut.series.map((one) => one.label).last, 'sábado');

    // Lo que escribió el asistente se dibuja, pero no tiene nada detrás.
    expect(drawing(9).cut.isLive, isFalse);
    expect(drawing(9).cut.rows.map((row) => row.value), [350000, 650000]);

    final goal = answers[8].whereType<AIAssistantAnswerGoal>().single.goal;
    expect([goal.value, goal.target, goal.unit], [300000, 600000, 'clp']);
  });

  test('la cuenta da lo mismo que en el servidor', () {
    for (final one in contract['formulas'] as List) {
      final {'formula': formula, 'values': values, 'result': result} =
          one as Map;
      final numbers = <String, double>{
        for (final MapEntry(:key, :value) in (values as Map).entries)
          '$key': (value as num).toDouble(),
      };
      final parsed =
          AssistantFormula.tryParse(formula as String, numbers.keys.toList());
      expect(parsed?.evaluate(numbers), closeTo((result as num), 1e-9),
          reason: formula);
    }
    for (final formula in contract['refused'] as List) {
      expect(
        AssistantFormula.tryParse(formula as String, const ['alza']),
        isNull,
        reason: formula,
      );
    }
    final simulator =
        answers[10].whereType<AIAssistantAnswerSimulator>().single.simulator;
    final main = simulator.results.first;
    expect(main.before, 300000);
    expect(main.formula.evaluate({'alza': 10, 'pierde': 0}),
        closeTo(325000, 0.01));
    expect(main.formula.evaluate({'alza': 0, 'pierde': 0}), 300000);
    // Dividir por cero no es un número, y no bota la app.
    expect(
      AssistantFormula.tryParse('1/alza', const ['alza'])!
          .evaluate({'alza': 0}).isFinite,
      isFalse,
    );
  });

  test('lo que no se entiende entero no se dibuja', () {
    String fenced(String piece, Object body) =>
        '```$piece\n${body is String ? body : jsonEncode(body)}\n```';
    Map<String, Object?> cut() =>
        (jsonDecode(jsonEncode((contract['cuts'] as Map)['top'])) as Map)
            .cast<String, Object?>();
    for (final body in <Object>[
      'nada',
      {'tipo': 'torta', 'titulo': 'x', 'corte': cut()},
      {'tipo': 'ranking', 'corte': cut()},
      {'tipo': 'ranking', 'titulo': 'x', 'corte': 'sold-category'},
      {'tipo': 'ranking', 'titulo': 'x', 'corte': cut()..['rows'] = []},
      {
        'tipo': 'ranking',
        'titulo': 'x',
        'corte': cut()
          ..['rows'] = [
            {'key': 'a', 'label': 'A', 'value': 'mucho'},
          ],
      },
      // Un mapa sin su segunda división.
      {'tipo': 'mapa', 'titulo': 'x', 'corte': cut()},
      {'tipo': 'meta', 'titulo': 'x', 'unidad': 'clp', 'valor': 1, 'meta': 0},
    ]) {
      expect(parseAIAssistantAnswer(fenced('dibujo', body)), isEmpty,
          reason: '$body');
    }
    expect(
      parseAIAssistantAnswer(fenced('simulador', {
        'titulo': 'x',
        'controles': [
          {
            'id': 'alza',
            'nombre': 'Alza',
            'unidad': 'percent',
            'valor': 40,
            'min': 0,
            'max': 30,
            'paso': 1,
          },
        ],
        'resultados': [
          {'nombre': 'Queda', 'unidad': 'clp', 'formula': '1+alza'},
        ],
      })),
      isEmpty,
    );
  });

  test('un dibujo espera a la respuesta entera', () {
    final text = (contract['answers'] as List).first['drawn'] as String;
    expect(
      parseAIAssistantAnswer(text, live: true).map((one) => one.runtimeType),
      [AIAssistantAnswerText],
    );
  });

  test('lo que se pide al abrir una fila o al mirarlo distinto', () {
    final months = drawing(1).cut;
    expect(months.ask(), {
      'measure': 'sold',
      'by': 'month',
      'split': 'group',
      'start': '2026-08-01',
      'end': '2026-10-16',
      'compare': 'none',
      'filters': <Object>[],
    });
    expect(months.ask(by: 'week', split: () => null, limit: 6), {
      'measure': 'sold',
      'by': 'week',
      'split': null,
      'start': '2026-08-01',
      'end': '2026-10-16',
      'compare': 'none',
      'filters': <Object>[],
      'limit': 6,
    });
    final map = drawing(7).cut;
    expect(
      map.askInside(map.rows[1], part: map.series.last)['into'],
      {'key': '12', 'split': '6'},
    );
    // Lo comparado no pasa hacia adentro.
    final days = drawing(3).cut;
    expect(days.askInside(days.rows[1])['compare'], 'none');
    // El corte tiene que caber en lo que acepta la base (4.000 bytes).
    expect(jsonEncode(map.askInside(map.rows[1])).length, lessThan(600));
  });

  test('una fila con todas sus letras', () {
    final result = drawing(0).cut;
    expect(result.longLabel(result.rows.first), 'julio');
    expect(result.longLabel(result.rows.last), 'octubre, al 16');
    final days = drawing(3).cut;
    expect(days.longLabel(days.rows[0]), 'jue 1 oct');
    BusinessCut cut(String by, String key, {String start = '2026-01-01'}) =>
        BusinessCut(
          measure: 'sold',
          by: by,
          start: start,
          end: '2026-10-16',
          today: '2026-10-16',
          rows: [
            BusinessCutRow(key: key, label: '14 sept', value: 1, partial: true),
          ],
        );
    final week = cut('week', '2026-09-14');
    expect(week.longLabel(week.rows.single), 'semana del 14 sept');
    final old = cut('month', '2025-12');
    expect(old.longLabel(old.rows.single), 'diciembre 2025');
    final since = cut('month', '2026-01', start: '2026-01-17');
    expect(since.longLabel(since.rows.single), 'enero, desde el 17');
  });

  test('las cifras, como se escriben aquí', () {
    expect(cutAmount(1201700, 'clp'), r'$1.201.700');
    expect(cutAmount(-29059.4, 'clp'), r'−$29.059');
    expect(cutAmount(-0.2, 'clp'), r'$0');
    expect(cutAmount(12.5, 'percent'), '12,5 %');
    expect(cutShare(0.526), '53 %');
    expect(cutShare(0.0017), '<1 %', reason: 'algo no es nada');
    expect(cutShare(0), '0 %');
    expect(cutAmount(7.04, 'hours'), '7 h');
    expect(cutAmount(3, 'días'), '3 días');
    expect(cutTick(0, 'clp'), r'$0');
    expect(cutTick(250000, 'clp'), r'$250 mil');
    expect(cutTick(-1500000, 'clp'), r'−$1,5 M');
    expect(cutTick(12, 'count'), '12');
    expect(cutTotal(1, measure: 'jobs', unit: 'count'), '1 trabajo');
    expect(cutTotal(16, measure: 'jobs', unit: 'count'), '16 trabajos');
    expect(cutTotal(3, measure: 'tickets', unit: 'count'), '3 ventas');
  });

  test('la hora de un documento, sólo cuando sirve', () {
    BusinessCutRecord at(String? at) => BusinessCutRecord(
        kind: 'sales_invoice', id: 'x', title: 'FV-1', at: at);
    expect(at('2026-09-05T17:05').when(withTime: true), '5 sept, 17:05');
    expect(at('2026-09-05T17:05').when(withTime: false), '5 sept');
    // Hasta el 21 de julio de 2026 se guardaba corrida; sin hora, es medianoche.
    expect(at('2026-07-21T17:05').when(withTime: true), '21 jul');
    expect(at('2026-09-05T00:00').when(withTime: true), '5 sept');
    expect(at('2026-09-05').when(withTime: true), '5 sept');
    expect(at(null).when(withTime: true), isNull);
  });

  test('el gráfico de una respuesta anterior se sigue dibujando', () {
    AssistantDrawing chart(Map<String, Object?> body) =>
        (parseAIAssistantAnswer('```grafico\n${jsonEncode(body)}\n```').single
                as AIAssistantAnswerDrawing)
            .drawing;
    final days = chart({
      'titulo': 'Vendido por día',
      'tipo': 'barras',
      'unidad': r'$',
      'por': 'día',
      'etiquetas': ['1 dic', '2 dic'],
      'series': [
        {
          'nombre': '1 dic a 2 dic',
          'valores': [100, 200],
        },
      ],
    });
    expect(days.kind, AssistantDrawingKind.bars);
    expect(days.cut.unit, 'clp');
    expect(days.cut.series, isEmpty);
    expect(days.cut.isLive, isFalse);
    expect(days.cut.longLabel(days.cut.rows.last), '2 dic');

    final both = chart({
      'titulo': 'Acumulado',
      'tipo': 'lineas',
      'unidad': r'$',
      'por': 'día',
      'etiquetas': ['1', '2'],
      'series': [
        {
          'nombre': 'Diciembre',
          'valores': [100, null],
        },
        {
          'nombre': 'Noviembre',
          'valores': [80, 90],
        },
      ],
    });
    expect(both.kind, AssistantDrawingKind.lines);
    expect(both.cut.rows.last.parts, [null, 90]);
    expect(both.cut.longLabel(both.cut.rows.last), 'día 2');
    expect(parseAIAssistantAnswer('```grafico\n{"titulo":"x"}\n```'), isEmpty);
  });
}
