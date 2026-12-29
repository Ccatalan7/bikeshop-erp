import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_answer_blocks.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/assistant_drawing.dart';

/// Las tablas de la respuesta del asistente (R-86, 2026-12-14).
void main() {
  const answer = '''
La más barata está en **Andes**, a \$1.790 neto.

| Proveedor | Cámara 29 | Precio neto | Stock |
|---|---|---|---|
| Andes | Best 1.75/2.4 | **\$1.790** | — |
| Droppbike | Ritech 1.75/2.20 | \$2.290 | 1.738 |
| Derman | 1.95 | \$2.690 | Sí |

Andes no dice cuántas le quedan.''';

  List<String> shape(List<AIAssistantAnswerBlock> blocks) => <String>[
        for (final block in blocks)
          switch (block) {
            AIAssistantAnswerText(:final markdown) => 'texto: $markdown',
            AIAssistantAnswerTable(:final columns, :final rows) =>
              'tabla ${columns.length}x${rows.length}',
            AIAssistantAnswerOptions(:final labels) =>
              'opciones: ${labels.join(' / ')}',
            AIAssistantAnswerMessage(:final to, :final text) =>
              'mensaje para $to: $text',
            AIAssistantAnswerLivePiece(:final piece, :final amount) =>
              'en vivo: ${[piece.name, if (amount != null) amount].join(' ')}',
            AIAssistantAnswerDrawing(:final drawing) =>
              '${drawing.kind.name}: ${drawing.title} '
                  '(${drawing.cut.rows.length})',
            AIAssistantAnswerGoal(:final goal) => 'meta: ${goal.title}',
            AIAssistantAnswerSimulator(:final simulator) =>
              'cuenta: ${simulator.title}',
          },
      ];

  AIAssistantAnswerTable tableOf(String text, {bool live = false}) =>
      parseAIAssistantAnswer(text, live: live)
          .whereType<AIAssistantAnswerTable>()
          .single;

  test('separa el texto de la tabla, en su orden', () {
    expect(shape(parseAIAssistantAnswer(answer)), <String>[
      'texto: La más barata está en **Andes**, a \$1.790 neto.',
      'tabla 4x3',
      'texto: Andes no dice cuántas le quedan.',
    ]);
    // Sin tabla, la respuesta es la de siempre.
    expect(
      shape(parseAIAssistantAnswer('Hay **2** cadenas.\n\n- una\n- otra')),
      <String>['texto: Hay **2** cadenas.\n\n- una\n- otra'],
    );
    expect(parseAIAssistantAnswer(''), isEmpty);
  });

  test('las piezas salen del texto, cada una en su lugar', () {
    const chart = '{"titulo":"Vendido por día","tipo":"barras","unidad":"\$",'
        '"etiquetas":["1 dic","2 dic"],"series":[{"nombre":"1 dic a 2 dic",'
        '"valores":[100,null]}]}';
    const text = 'Vas bien.\n\n```grafico\n$chart\n```\n\n```hoy\n```\n\n'
        '```mensaje\n{"para":"Ana","conversacion":"c-1","texto":"Hola"}\n```\n\n'
        '```pedido\n```\n\n```opciones\nCon noviembre\n\nPor cliente\n```';
    expect(shape(parseAIAssistantAnswer(text)), <String>[
      'texto: Vas bien.',
      'bars: Vendido por día (2)',
      'en vivo: today',
      'mensaje para Ana: Hola',
      'en vivo: order',
      'opciones: Con noviembre / Por cliente',
    ]);
    // Mientras se escribe, sólo el texto.
    expect(shape(parseAIAssistantAnswer(text, live: true)), <String>[
      'texto: Vas bien.',
    ]);
    for (final half in <String>['Vas bien.\n\n`', 'Vas bien.\n```opc']) {
      expect(shape(parseAIAssistantAnswer(half, live: true)), <String>[
        'texto: Vas bien.',
      ]);
    }
    expect(aiAssistantAnswerOptions(text), ['Con noviembre', 'Por cliente']);
    expect(
      aiAssistantAnswerPieces,
      [
        'opciones',
        'grafico',
        'dibujo',
        'simulador',
        'mensaje',
        'pedido',
        'hoy',
        'disponible',
        'documentos',
      ],
    );
  });

  test('lo disponible trae la compra por la que preguntaron, o nada', () {
    List<String> read(String body) =>
        shape(parseAIAssistantAnswer('Alcanza.\n\n```disponible\n$body```'));
    expect(read('300000\n'), ['texto: Alcanza.', 'en vivo: funds 300000']);
    for (final body in ['', '0\n', '-5\n', 'trescientas lucas\n']) {
      expect(read(body), ['texto: Alcanza.', 'en vivo: funds'], reason: body);
    }
  });

  test('un gráfico que no se entiende entero no se dibuja', () {
    AssistantDrawing? read(String body) => AssistantDrawing.tryParseChart(body);
    String body({Object labels = '["a","b"]', Object values = '[1,2]'}) =>
        '{"titulo":"T","tipo":"lineas","por":"día","unidad":"%",'
        '"etiquetas":$labels,"series":[{"nombre":"N","valores":$values}]}';
    final good = read(body())!;
    expect((good.kind, good.cut.unit), (AssistantDrawingKind.lines, 'percent'));
    expect(good.cut.rows.map((row) => row.parts.single), <double?>[1, 2]);
    expect(read('ventas-2026-12-01'), isNull);
    expect(read(body(labels: '["a"]', values: '[1]')), isNull);
    expect(read(body(values: '[1]')), isNull);
    expect(read(body(values: '["1","2"]')), isNull);
    expect(read(body(values: '[null,null]')), isNull);
    // Y el código sigue siendo código.
    expect(
      shape(parseAIAssistantAnswer('```\nSELECT 1\n```')),
      <String>['texto: ```\nSELECT 1\n```'],
    );
  });

  test('las columnas de cifras van a la derecha; la primera, nunca', () {
    expect(
      tableOf(answer).columns.map((column) => column.alignEnd),
      <bool>[false, false, true, true],
    );
    // Lo que el modelo marcó manda.
    expect(
      tableOf('| Mes | Nota |\n|---|---:|\n| Enero | buena |')
          .columns
          .map((column) => column.alignEnd),
      <bool>[false, true],
    );
    expect(
      tableOf('| Mes | Ventas |\n|:--|:--|\n| Enero | \$1.200.000 |')
          .columns
          .last
          .alignEnd,
      isFalse,
    );
  });

  test('qué es una cifra, qué es un dato que falta y qué va en negrita', () {
    AIAssistantTableCell cell(String text) =>
        tableOf('| A | B |\n|---|---|\n| x | $text |').rows.single.last;
    for (final figure in <String>[
      r'$1.790',
      '1.738',
      '12,5 %',
      '48 mm',
      '374 un.',
      r'~$2.000',
      r'US$14',
    ]) {
      expect(cell(figure).isFigure, isTrue, reason: figure);
    }
    for (final words in <String>['Sí', '1.75/2.4', 'Auto 48 mm', r'$1 x 2']) {
      expect(cell(words).isFigure, isFalse, reason: words);
    }
    for (final missing in <String>['—', '-', '', 'n/d', 's/i']) {
      expect(cell(missing).isMissing, isTrue, reason: '«$missing»');
    }
    expect(cell(r'**$1.790**').isStrong, isTrue);
    expect(cell(r'desde **$1.790**').isStrong, isFalse);
    expect(cell(r'desde **$1.790**').text, r'desde $1.790');
  });

  test('una fila a la que le faltan o le sobran celdas no rompe la tabla', () {
    final table = tableOf('''
| Proveedor | Precio | Stock |
| --- | --- | --- |
| RBX | \$2.290 |
| MKR | \$2.450 | 50 | de más |
| Derman \\| mayorista | \$2.690 | Sí<br>hoy |''');
    expect(
      table.rows.map((row) => row.map((cell) => cell.text).toList()),
      <List<String>>[
        <String>['RBX', r'$2.290', ''],
        <String>['MKR', r'$2.450', '50'],
        <String>['Derman | mayorista', r'$2.690', 'Sí hoy'],
      ],
    );
  });

  test('un enlace en una celda guarda su dirección y se lee como texto', () {
    final cell = tableOf(
      '| Fuente | Dato |\n|---|---|\n'
      '| [Ficha](https://proveedor.example/9) | `IM07377` |',
    ).rows.single;
    expect(cell.first.text, 'Ficha');
    expect(cell.first.spans.single.href, 'https://proveedor.example/9');
    expect(cell.last.text, 'IM07377');
  });

  test('una barra en el texto o dentro de código no es una tabla', () {
    expect(
      shape(parseAIAssistantAnswer('Precio | Stock\nson dos datos.')),
      <String>['texto: Precio | Stock\nson dos datos.'],
    );
    const code = '```\n| a | b |\n|---|---|\n| 1 | 2 |\n```';
    expect(shape(parseAIAssistantAnswer(code)), <String>['texto: $code']);
  });

  test('mientras se escribe nunca se ven las barras', () {
    // Se arma letra por letra, como llega del servidor.
    var rows = 0;
    for (var end = 1; end <= answer.length; end += 1) {
      final blocks = parseAIAssistantAnswer(
        answer.substring(0, end),
        live: true,
      );
      for (final block in blocks) {
        if (block is AIAssistantAnswerText) {
          expect(block.markdown, isNot(contains('|')), reason: 'letra $end');
        } else if (block is AIAssistantAnswerTable) {
          // Sólo filas completas, y nunca una menos que antes.
          expect(block.rows.length, greaterThanOrEqualTo(rows));
          rows = block.rows.length;
          for (final row in block.rows) {
            expect(row.take(3).every((cell) => cell.text.isNotEmpty), isTrue);
          }
        }
      }
    }
    expect(rows, 3);
    expect(shape(parseAIAssistantAnswer(answer, live: true)),
        shape(parseAIAssistantAnswer(answer)));
  });

  test('terminada, una fila sin su última barra también cuenta', () {
    const text = '| Mes | Ventas |\n|---|---|\n| Enero | \$10.000';
    expect(tableOf(text).rows.single.last.text, r'$10.000');
    expect(tableOf(text, live: true).rows, isEmpty);
  });
}
