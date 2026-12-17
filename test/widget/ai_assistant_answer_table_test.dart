import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_answer_body.dart';

/// La tabla del chat del asistente (R-86, 2026-12-14): cada columna en su
/// ancho, y cuando no cabe, partida en líneas o deslizándose.
void main() {
  const four = '''
La más barata está en Andes.

| Proveedor | Cámara 29 | Precio neto | Stock |
|---|---|---|---|
| Andes | Best 1.75/2.4 | **\$1.790** | — |
| Droppbike | Ritech 1.75/2.20 | \$2.290 | 1.738 |
| Derman | 1.95 | \$2.690 | Sí |

¿Te armo la compra?''';

  const six = '''
| Proveedor | Cámara 29 | Precio neto | Stock | Válvula | Código |
|---|---|---|---|---|---|
| Andes | Best 1.75/2.4 | **\$1.790** | — | Auto 48 mm | 18476 |
| Droppbike | Ritech 1.75/2.20 | \$2.290 | 1.738 | Auto 48 mm | IM07377 |''';

  Future<void> pump(
    WidgetTester tester,
    String text, {
    required double width,
    double scale = 1,
    Brightness brightness = Brightness.dark,
    void Function(String? href)? onOpenLink,
  }) =>
      tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness, useMaterial3: true),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: AIAssistantAnswerBody(
                    text: text,
                    onOpenLink: onOpenLink,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Finder cell(String text) => find.text(text, findRichText: true);
  final sliding = find.byKey(const ValueKey<String>('ai-answer-table-fade'));

  testWidgets('cabe: las cifras alineadas a la derecha, sin deslizar',
      (tester) async {
    await pump(tester, four, width: 620);
    expect(tester.takeException(), isNull);
    expect(sliding, findsNothing);
    expect(find.byType(MarkdownBody), findsNWidgets(2));
    expect(find.textContaining('|'), findsNothing);

    // Las cifras de una columna terminan en el mismo punto, y los nombres
    // empiezan en el mismo.
    for (final prices in <List<String>>[
      <String>[r'$1.790', r'$2.290', r'$2.690'],
      <String>['—', '1.738', 'Sí'],
    ]) {
      expect(
        prices.map((text) => tester.getRect(cell(text)).right.round()).toSet(),
        hasLength(1),
      );
    }
    expect(
      <String>['Andes', 'Droppbike', 'Derman']
          .map((text) => tester.getRect(cell(text)).left.round())
          .toSet(),
      hasLength(1),
    );
  });

  testWidgets('sólo la cifra que gana lleva el color, y lo que falta se apaga',
      (tester) async {
    await pump(tester, four, width: 620);
    final scheme = Theme.of(tester.element(cell('Andes'))).colorScheme;
    Color? colorOf(String text) {
      Color? found;
      final rich = tester.widget<RichText>(find.descendant(
        of: cell(text),
        matching: find.byType(RichText),
        matchRoot: true,
      ));
      rich.text.visitChildren((span) {
        if (span is TextSpan && (span.text ?? '').isNotEmpty) {
          found = span.style?.color ?? found;
        }
        return true;
      });
      return found ?? rich.text.style?.color;
    }

    expect(colorOf(r'$1.790'), scheme.primary);
    expect(colorOf(r'$2.290'), isNot(scheme.primary));
    expect(colorOf('—'), scheme.onSurfaceVariant);
  });

  testWidgets('en un ancho cómodo una tabla corta no se estira entera',
      (tester) async {
    await pump(
      tester,
      '| Mes | Ventas |\n|---|---|\n| Enero | \$1.200.000 |',
      width: 1200,
    );
    // Un valor separado de su fila cuesta leerlo.
    final gap = tester.getRect(cell(r'$1.200.000')).left -
        tester.getRect(cell('Enero')).right;
    expect(gap, lessThan(220));
  });

  testWidgets('en el teléfono, un texto largo se parte y las cifras no',
      (tester) async {
    const long = '''
| Proveedor | Cámara 29 | Precio neto |
|---|---|---|
| Andes | Vittoria Standard 1.95/2.50 | \$2.390 |
| Derman | Rallex 2.10/2.3 válvula auto 48 | \$2.846 |''';
    await pump(tester, long, width: 520);
    expect(sliding, findsNothing);
    expect(tester.takeException(), isNull);
    final name = tester.getSize(cell('Vittoria Standard 1.95/2.50'));
    final price = tester.getSize(cell(r'$2.390'));
    expect(name.height, greaterThan(price.height * 1.5));
  });

  // «dame un análisis financiero del negocio», 2026-12-16: en el panel la tabla
  // se deslizaba por ocho puntos y lo cortado era justo el resultado.
  testWidgets('en el panel las columnas se juntan antes de deslizarse',
      (tester) async {
    const months = '''
| Mes | Vendido sin IVA | Cobrado | Resultado |
|---|---|---|---|
| Ago | \$1.507.380 | \$1.060.400 | \$183.595 |
| Sep | \$1.592.469 | \$1.864.490 | **\$232.599** |
| Oct (al 16) | \$1.155.829 | \$1.547.700 | -\$29.059 |''';
    await pump(tester, months, width: 1200);
    final line = tester.getSize(cell('Vendido sin IVA')).height;
    final figure = tester.getSize(cell(r'$1.592.469')).height;

    // De ancha a angosta: entera, con el título en dos líneas, y recién
    // entonces deslizándose.
    final seen = <String>[];
    for (var width = 1200.0; width >= 260; width -= 10) {
      await pump(tester, months, width: width);
      expect(tester.takeException(), isNull, reason: 'a $width');
      expect(tester.getSize(cell(r'$1.592.469')).height, figure);
      final slides = sliding.evaluate().isNotEmpty;
      final title = tester.getRect(cell('Vendido sin IVA'));
      final result = tester.getRect(cell('Resultado'));
      if (!slides) {
        expect(result.right, lessThanOrEqualTo(width), reason: 'a $width');
        expect(title.bottom, moreOrLessEquals(result.bottom, epsilon: 1));
      }
      final state = slides
          ? 'se desliza'
          : title.height > line
              ? 'título en dos líneas'
              : 'entera';
      if (seen.isEmpty || seen.last != state) seen.add(state);
    }
    expect(seen, <String>['entera', 'título en dos líneas', 'se desliza']);
  });

  testWidgets('si no cabe, se desliza y la primera columna se queda',
      (tester) async {
    await pump(tester, six, width: 420);
    expect(tester.takeException(), isNull);
    expect(sliding, findsOneWidget);

    final provider = tester.getRect(cell('Andes'));
    final code = tester.getRect(cell('18476'));
    expect(code.left, greaterThan(420));
    // Las dos mitades comparten el alto de cada fila.
    expect(
      tester.getRect(cell('Ritech 1.75/2.20')).center.dy,
      moreOrLessEquals(tester.getRect(cell('Droppbike')).center.dy, epsilon: 1),
    );

    await tester.dragFrom(
      tester.getRect(sliding).centerLeft + const Offset(20, 0),
      const Offset(-1600, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(cell('Andes')), provider);
    expect(tester.getRect(cell('18476')).right, lessThanOrEqualTo(420));
    expect(tester.takeException(), isNull);
  });

  testWidgets('con letra grande no se corta ni se sale', (tester) async {
    for (final scale in <double>[1.3, 2, 3]) {
      for (final width in <double>[340, 460, 800]) {
        await pump(tester, four, width: width, scale: scale);
        expect(tester.takeException(), isNull, reason: '×$scale en $width');
      }
    }
  });

  testWidgets('quien escucha la pantalla oye la fila entera', (tester) async {
    final handle = tester.ensureSemantics();
    for (final width in <double>[620, 420]) {
      await pump(tester, six, width: width);
      expect(
        find.bySemanticsLabel(
          r'Andes. Cámara 29: Best 1.75/2.4. Precio neto: $1.790. '
          'Stock: sin dato. Válvula: Auto 48 mm. Código: 18476.',
        ),
        findsOneWidget,
        reason: '$width',
      );
    }
    handle.dispose();
  });

  testWidgets('un enlace de la tabla se abre', (tester) async {
    final opened = <String?>[];
    await pump(
      tester,
      '| Fuente | Dato |\n|---|---|\n'
      '| [Ficha](https://proveedor.example/9) | 12 mm |',
      width: 500,
      onOpenLink: opened.add,
    );
    await tester.tap(cell('Ficha'));
    expect(opened, <String>['https://proveedor.example/9']);
  });

  testWidgets('mientras se escribe, la tabla crece por filas', (tester) async {
    Widget live(String text) => MaterialApp(
          home: Scaffold(body: AIAssistantAnswerBody(text: text, live: true)),
        );
    await tester.pumpWidget(live('Comparo.\n\n| Proveedor | Precio |'));
    expect(find.textContaining('|', findRichText: true), findsNothing);
    await tester.pumpWidget(
      live('Comparo.\n\n| Proveedor | Precio |\n|---|---|\n| Andes | \$1.7'),
    );
    expect(cell('Proveedor'), findsOneWidget);
    expect(cell('Andes'), findsNothing);
    await tester.pumpWidget(
      live('Comparo.\n\n| Proveedor | Precio |\n|---|---|\n'
          '| Andes | \$1.790 |\n| RBX'),
    );
    expect(cell('Andes'), findsOneWidget);
    expect(cell('RBX'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
