import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_answer_blocks.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_document_link.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_reference.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_document_index.dart';

/// Un documento que nombra el asistente se toca y abre su registro (2026-12-29).
void main() {
  List<String> named(String text) => <String>[
        for (final (_, _, link) in AIAssistantDocumentLink.within(text))
          link.label,
      ];

  test('reconoce los folios del ERP y las compras por su número', () {
    expect(
      named('El GTO-09171 y el gto-09172 son de la compra 98394, Derman; '
          'la Factura N° 534 está pagada. Trabajo PG-00764, pedido '
          'WEB-26-00025, cotización COT-26-00001, INV-25-00001, FV-01376, '
          'FC-00021, PED-202608-47947 y AE131126-2.'),
      <String>[
        'GTO-09171',
        'GTO-09172',
        'compra 98394',
        'factura 534',
        'PG-00764',
        'WEB-26-00025',
        'COT-26-00001',
        'INV-25-00001',
        'FV-01376',
        'FC-00021',
        'PED-202608-47947',
        'AE131126-2',
      ],
    );
  });

  test('un modelo, una medida o un monto no son un documento', () {
    for (final text in <String>[
      // Piñones de SRAM: un folio lleva sus cinco cifras.
      'piñón PG-1230 y PG-1130',
      'la compra 500 mm',
      'compra 12 cámaras',
      'una factura 1.200 más cara',
      'https://ejemplo.cl/PG-00764',
      'el AE0187',
      'documento 13812553',
      'recompra 13394',
    ]) {
      expect(named(text), isEmpty, reason: text);
    }
  });

  test('en el texto quedan como enlaces los que existen, y nada más', () {
    const text = 'Deja **GTO-09166**, de la compra 98394, y no GTO-09999. '
        'Mira [GTO-09170](https://ejemplo.cl/x) y `GTO-09171`.';
    expect(
      AIAssistantDocumentLink.linked(
          text, (link) => link.number != 'GTO-09999'),
      'Deja **[GTO-09166](documento:GTO-09166)**, de la '
      '[compra 98394](documento:compra%2098394), y no GTO-09999. '
      'Mira [GTO-09170](https://ejemplo.cl/x) y `GTO-09171`.',
    );
    expect(AIAssistantDocumentLink.linked(text, (_) => false), text);
  });

  test('el enlace vuelve a ser el mismo documento, y sólo un documento', () {
    for (final label in <String>['GTO-09166', 'compra 98394', 'factura 534']) {
      final (_, _, link) = AIAssistantDocumentLink.within(label).single;
      final back = AIAssistantDocumentLink.fromHref(link.href)!;
      expect((back.noun, back.number), (link.noun, link.number));
    }
    for (final href in <String?>[
      null,
      '',
      'https://ejemplo.cl',
      'documento:',
      'documento:/taller/pegas',
      'documento:ver%20GTO-09166',
    ]) {
      expect(AIAssistantDocumentLink.fromHref(href), isNull, reason: href);
    }
  });

  test('en una tabla la celda abre su documento y lo demás no cambia', () {
    final table = parseAIAssistantAnswer(
      '| Gasto | Total |\n|---|---|\n'
      '| **GTO-09166** | \$13.150 |\n'
      '| Gasto GTO-09167 (N552) | \$8.910 |\n',
    ).whereType<AIAssistantAnswerTable>().single;
    final first = table.rows[0][0];
    expect(first.text, 'GTO-09166');
    expect(first.isStrong, isTrue);
    expect(first.spans.single.href, 'documento:GTO-09166');
    final second = table.rows[1][0];
    expect(second.text, 'Gasto GTO-09167 (N552)');
    expect(
      <String?>[for (final span in second.spans) span.href],
      <String?>[null, 'documento:GTO-09167', null],
    );
    expect(table.columns[1].alignEnd, isTrue, reason: 'the figures as always');

    // Sólo queda como enlace el que existe.
    final opened = table.opening((link) => link.number == 'GTO-09167');
    expect(opened.rows[0][0].spans.single.href, isNull);
    expect(opened.rows[0][0].isStrong, isTrue);
    expect(opened.rows[1][0].spans[1].href, 'documento:GTO-09167');
    expect(opened.rows[1][0].text, 'Gasto GTO-09167 (N552)');
  });

  AIAssistantReference expense(int n) => AIAssistantReference(
        kind: AIAssistantReferenceKind.expense,
        id: '00000000-0000-4000-8000-00000000000$n',
        label: 'GTO-0916$n',
      );
  AIAssistantDocumentLink link(String text) =>
      AIAssistantDocumentLink.within(text).single.$3;

  test('se pregunta una vez por cada número, todos juntos', () async {
    final asked = <List<String>>[];
    final index = AIAssistantDocumentIndex(lookUp: (names) async {
      asked.add(names);
      return {'GTO-09161': expense(1)};
    });
    addTearDown(index.dispose);
    var changes = 0;
    index.addListener(() => changes++);
    index
      ..learn('Sobra GTO-09161 y no GTO-09162.')
      ..learn('El GTO-09161, de la compra 98394.');
    await pumpEventQueue();
    expect(asked, [
      ['GTO-09161', 'GTO-09162', 'compra 98394']
    ]);
    expect(index[link('gto-09161')]?.id, expense(1).id);
    expect(index[link('GTO-09162')], isNull);
    expect(changes, 1);
    index.learn('Otra vez GTO-09161 y GTO-09162.');
    await pumpEventQueue();
    expect(asked, hasLength(1), reason: 'what is known is not asked again');
  });

  test('si la base no contesta se pregunta otra vez; otra cuenta parte de cero',
      () async {
    var fails = true;
    final index = AIAssistantDocumentIndex(lookUp: (names) async {
      if (fails) throw StateError('sin red');
      return {'GTO-09161': expense(1)};
    });
    addTearDown(index.dispose);
    index.learn('GTO-09161');
    await pumpEventQueue();
    expect(index[link('GTO-09161')], isNull);
    fails = false;
    index.learn('GTO-09161');
    await pumpEventQueue();
    expect(index[link('GTO-09161')], isNotNull);
    index.clear();
    expect(index[link('GTO-09161')], isNull);
  });
}
