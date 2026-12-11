import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/website/services/website_editor_catalog.dart';
import 'package:vinabike_erp/modules/website/widgets/website_product_picker.dart';

Map<String, dynamic> _product(int number, {String? name, int stock = 3}) => {
      'id': 'p$number',
      'name': name ?? 'Producto ${number.toString().padLeft(3, '0')}',
      'sku': 'SKU-$number',
      'price': 1000 * number,
      'is_active': true,
      'is_published': true,
      'inventory_qty': stock,
    };

typedef _Question = ({String query, bool inStock, int offset});

void main() {
  setUpAll(() => initializeDateFormatting('es_CL'));

  late List<_Question> asked;
  List<String>? answer;
  var answered = false;

  Future<void> open(
    WidgetTester tester,
    Future<WebsiteEditorProductPage> Function(_Question) search, {
    List<String> selectedIds = const [],
    List<Map<String, dynamic>> selected = const [],
    bool single = false,
  }) async {
    asked = [];
    answer = null;
    answered = false;
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answer = await showWebsiteProductPicker(
                  context: context,
                  search: (
                      {required query, required inStock, required offset}) {
                    final question =
                        (query: query, inStock: inStock, offset: offset);
                    asked.add(question);
                    return search(question);
                  },
                  selectedIds: selectedIds,
                  selected: selected,
                  single: single,
                );
                answered = true;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Future<WebsiteEditorProductPage> shop(_Question question) async {
    const total = 95;
    return WebsiteEditorProductPage(
      products: [
        for (var i = question.offset;
            i < total && i < question.offset + WebsiteEditorCatalog.screenful;
            i++)
          _product(i),
      ],
      total: total,
    );
  }

  testWidgets('it asks the shop for a screenful, and for more at its end',
      (tester) async {
    await open(tester, shop);
    expect(asked, [(query: '', inStock: false, offset: 0)]);
    expect(find.text('95 productos'), findsOneWidget);

    await tester.fling(
      find.byType(ListView),
      const Offset(0, -4000),
      6000,
    );
    await tester.pumpAndSettle();
    await tester.fling(
      find.byType(ListView),
      const Offset(0, -6000),
      8000,
    );
    await tester.pumpAndSettle();
    expect(asked.map((question) => question.offset), [0, 40, 80]);
    expect(find.text('Producto 094'), findsOneWidget);
  });

  testWidgets('what is written is asked once it stops being written',
      (tester) async {
    await open(tester, shop);
    asked.clear();
    final field = find.byKey(const Key('products-search'));
    await tester.enterText(field, 'ca');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'cadena');
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, isEmpty);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(asked, [(query: 'cadena', inStock: false, offset: 0)]);

    await tester.tap(find.byKey(const Key('products-stock-filter')));
    await tester.pumpAndSettle();
    expect(asked.last, (query: 'cadena', inStock: true, offset: 0));
  });

  testWidgets('the chosen ones come first and can be let go', (tester) async {
    await open(
      tester,
      shop,
      selectedIds: const ['p90', 'ya-no-existe'],
      selected: [_product(90)],
    );
    // Far down the shop's list, and first here.
    expect(
      tester.getTopLeft(find.text('Producto 090')).dy,
      lessThan(tester.getTopLeft(find.text('Producto 000')).dy),
    );
    expect(find.text('95 productos · 2 elegidos'), findsOneWidget);

    await tester.tap(find.text('Producto 090'));
    await tester.tap(find.text('Producto 001'));
    await tester.pump();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    // The one the catalog no longer has stays until it is taken out.
    expect(answer, ['ya-no-existe', 'p1']);
  });

  testWidgets('a single one is the one that is touched', (tester) async {
    await open(tester, shop, single: true);
    expect(find.text('Aplicar'), findsNothing);
    await tester.tap(find.text('Producto 002'));
    await tester.pumpAndSettle();
    expect(answer, ['p2']);
  });

  testWidgets('closing it chooses nothing', (tester) async {
    await open(tester, shop, selectedIds: const ['p1']);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(answered, isTrue);
    expect(answer, isNull);
  });

  testWidgets('without an answer it says so and can be asked again',
      (tester) async {
    var works = false;
    await open(tester, (question) async {
      if (!works) throw StateError('sin conexión');
      return shop(question);
    });
    expect(find.text('No se pudo buscar'), findsOneWidget);
    works = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Producto 000'), findsOneWidget);
  });

  testWidgets('an answer to what is no longer asked is dropped',
      (tester) async {
    await open(tester, (question) async {
      if (question.query == 'lenta') {
        await Future<void>.delayed(const Duration(seconds: 2));
        return WebsiteEditorProductPage(
          products: [_product(7, name: 'Respuesta vieja')],
          total: 1,
        );
      }
      return WebsiteEditorProductPage(
        products: [_product(8, name: 'Respuesta nueva')],
        total: 1,
      );
    });
    final field = find.byKey(const Key('products-search'));
    await tester.enterText(field, 'lenta');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(field, 'nueva');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Respuesta nueva'), findsOneWidget);
    expect(find.text('Respuesta vieja'), findsNothing);
  });
}
