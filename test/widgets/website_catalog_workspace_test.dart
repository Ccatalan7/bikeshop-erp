import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_search_controller.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_search_models.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_web_controller.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_web_models.dart';
import 'package:vinabike_erp/modules/website/catalog/catalog_web_service.dart';
import 'package:vinabike_erp/modules/website/catalog/website_catalog_workspace.dart';
import 'package:vinabike_erp/public_store/widgets/catalog_price_list_view.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/pinned_clock.dart';

/// The store catalog (2026-10-10) on the sizes and themes it is used in,
/// with rows shaped like `catalog_web_items_v1`'s: every tab draws without a
/// layout error, the detail shows the real store card, and a switch is a
/// catalog command.
void main() {
  pinShopNow();
  Map<String, dynamic> row(
    String id,
    String name, {
    String kind = 'product',
    String state = 'venta',
    String? block,
    List<String> issues = const [],
    num price = 14000,
    num cost = 5000,
    int stock = 3,
    bool webOn = true,
    String priceMode = 'exact',
    String category = 'c-acc',
    String? brand = 'INBIKE',
    String? suggestedBrand,
  }) =>
      {
        'id': id,
        'name': name.toUpperCase(),
        'website_name': name,
        'sku': 'SKU-$id',
        'kind': kind,
        'category_id': category,
        'category_name': category == 'c-srv' ? 'Frenos' : 'Accesorios',
        'brand_id': 'b1',
        'brand': brand,
        'price': price,
        'web_price': price,
        'cost': cost,
        'tax_rate': 19,
        'min_web_price': (cost * 1.19).ceil(),
        'image_url': null,
        'has_description': true,
        'web_on': webOn,
        'is_active': true,
        'price_mode': priceMode,
        'stock': stock,
        'available': kind == 'service' ? null : stock,
        'block': block,
        'state': state,
        'sold_counter_12m': 4,
        'used_jobs_12m': 0,
        'sold_total_12m': 4,
        'issues': issues,
        'suggested_brand_id':
            suggestedBrand == null ? null : 'b-$suggestedBrand',
        'suggested_brand': suggestedBrand,
      };

  final rows = [
    row('p1', 'Bolso triangular para cuadro'),
    row('p2', 'Cámara aro 29 válvula auto', stock: 0, state: 'agotado'),
    row('p3', 'Maza trasera 36 rayos',
        state: 'falta', block: 'missing_image', issues: ['missing_image']),
    row('p4', 'Capuchón piola',
        kind: 'consumable', state: 'taller', webOn: false),
    row('p5', 'Extractor de cono',
        price: 29990,
        cost: 26990,
        state: 'falta',
        block: 'below_cost',
        issues: ['below_cost']),
    row('p6', 'Llanta Vision aro 26 doble pared',
        brand: 'Andes Industrial',
        suggestedBrand: 'Vision',
        issues: ['brand_in_name']),
    {
      ...row('p7', 'Disco de freno Shimano SM-RT56',
          brand: 'Shimano',
          suggestedBrand: 'Shimano',
          issues: ['brand_in_name']),
      'brand_id': null,
    },
    // Off the web with stock (2026-12-11): what «Ocultos con stock» lists.
    row('p8', 'Horquilla Suntour XCT30 aro 29',
        state: 'oculto', webOn: false, stock: 1, price: 89990),
    row('p9', 'Luz trasera Giyo', state: 'oculto', webOn: false, stock: 0),
    row('s1', 'Purgado de frenos hidráulicos',
        kind: 'service', price: 18000, cost: 0, category: 'c-srv'),
    row('s2', 'Restauración',
        kind: 'service',
        price: 0,
        cost: 0,
        priceMode: 'quote',
        category: 'c-srv'),
  ];

  ThemeData theme(Brightness brightness) => AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      );

  late _FakeCatalogService service;
  late CatalogWebController controller;
  late CatalogSearchController searches;

  setUp(() {
    // Una copia: una prueba puede cambiar lo que lee el catálogo.
    service = _FakeCatalogService([...rows]);
    TenantService tenants() => TenantService.testing(
          currentUserId: () => 'user-1',
          profileLookup: (_) async => [
            {'tenant_id': 'tenant-1', 'role': 'admin', 'permissions': {}},
          ],
        );
    controller = CatalogWebController(
      service: service,
      tenantService: tenants(),
      saveSettings: (_) async {},
    );
    searches = CatalogSearchController(
      service: service,
      tenantService: tenants(),
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
    CatalogWorkspaceTab tab = CatalogWorkspaceTab.products,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme(brightness),
      home: Scaffold(
        body: WebsiteCatalogWorkspace(
          initialTab: tab,
          controller: controller,
          searchController: searches,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final (label, size) in [
    ('desktop', const Size(1600, 1000)),
    ('phone', const Size(390, 844)),
  ]) {
    for (final dark in [false, true]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('every tab draws on $label, $mode', (tester) async {
        await pump(
          tester,
          size: size,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        expect(find.text('Bolso triangular para cuadro'), findsWidgets);
        for (final tab in [
          'Por resolver',
          'Servicios',
          'Categorías',
          'Destacados',
          'Búsquedas',
        ]) {
          final target = find.bySemanticsLabel(RegExp('^$tab'));
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: '$tab on $label $mode');
        }
      });
    }
  }

  test('what the supplier brings is on sale and says so', () {
    CatalogWebItem item(String state, int stock, {String kind = 'product'}) =>
        CatalogWebItem.fromRow(
            row('x', 'Casco', state: state, stock: stock, kind: kind));
    expect(item('venta', 0).soldOnOrder, isTrue);
    expect(item('venta', 0).reason, 'A pedido, con el plazo del proveedor');
    expect(item('venta', 3).soldOnOrder, isFalse);
    expect(item('agotado', 0).soldOnOrder, isFalse);
    expect(item('venta', 0, kind: 'service').soldOnOrder, isFalse);
  });

  testWidgets('«En venta» lists what comes on order after what is here',
      (tester) async {
    service.rows.add(row('p10', 'Aro del proveedor', stock: 0));
    await pump(tester, size: const Size(1600, 1000));
    expect(find.text('A pedido'), findsOneWidget);
    double top(String name) => tester.getTopLeft(find.text(name).first).dy;
    expect(top('Aro del proveedor'),
        greaterThan(top('Bolso triangular para cuadro')));
  });

  testWidgets('a search without results is answered with a group\'s word',
      (tester) async {
    await pump(
      tester,
      size: const Size(1600, 1000),
      tab: CatalogWorkspaceTab.searches,
    );
    expect(find.text('«bujes delanteros»'), findsOneWidget);
    expect(find.text('Existen 3, agotados'), findsOneWidget);
    expect(find.text('cubo'), findsOneWidget, reason: 'the store\'s own word');
    expect(find.bySemanticsLabel(RegExp('^Búsquedas, 2')), findsOneWidget);

    await tester.tap(find.text('Es una palabra de…').first);
    await tester.pumpAndSettle();
    expect(find.text('¿Qué buscaban con «bujes delanteros»?'), findsOneWidget);
    await tester.tap(find.widgetWithText(RadioListTile<String>, 'Maza'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar a Maza'));
    await tester.pumpAndSettle();

    final added = service.addCalls.single;
    expect(added.concept, 'maza');
    expect(added.words, ['bujes delanteros']);
    expect(added.miss, 'bujes delanteros');
    expect(
      find.textContaining('«bujes delanteros» ahora encuentra 12 productos'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'on the phone the searches and the words take turns, and a '
      'store word comes out', (tester) async {
    await pump(
      tester,
      size: const Size(390, 844),
      brightness: Brightness.dark,
      tab: CatalogWorkspaceTab.searches,
    );
    expect(find.text('«bujes delanteros»'), findsOneWidget);
    await tester.tap(find.text('Palabras (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Palabras del buscador'), findsOneWidget);
    final remove = find.byTooltip('Quitar «cubo»');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(service.removeCalls.single, (concept: 'maza', word: 'cubo'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a product detail shows the ladder and the store card',
      (tester) async {
    await pump(tester, size: const Size(1600, 1000));
    await tester.tap(find.text('Bolso triangular para cuadro').first);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Vender en la web'), findsOneWidget);
    expect(find.text('Así se ve en vinabike.cl'), findsOneWidget);
  });

  // El taller, 2026-12-23: «me gusta empezar desde abajo y cada vez que
  // modifico un producto el scroller se sube hacia el principio solo». Abrir el
  // panel cambiaba la lista de lugar en el árbol y se armaba de nuevo.
  testWidgets('opening, changing and closing a product keeps the list in place',
      (tester) async {
    service.rows
      ..clear()
      ..addAll([
        for (var i = 1; i <= 120; i++)
          row('m$i', 'Producto ${'$i'.padLeft(3, '0')}', stock: i),
      ]);
    await pump(tester, size: const Size(1600, 1000));
    ScrollPosition list() => tester
        .state<ScrollableState>(find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ))
        .position;

    list().jumpTo(list().maxScrollExtent);
    await tester.pumpAndSettle();
    final before = list().pixels;
    expect(before, greaterThan(5000));

    // Abrir desde abajo, pasar a otro y cerrar.
    await tester.tap(find.text('Producto 118'));
    await tester.pumpAndSettle();
    expect(find.text('Vender en la web'), findsOneWidget);
    expect(list().pixels, before);

    await tester.tap(find.text('Producto 116'));
    await tester.pumpAndSettle();
    expect(list().pixels, before);

    // Guardar vuelve a leer el catálogo: el producto cambia y la lista queda.
    service.rows[115] = {
      ...service.rows[115],
      'web_price': 9990,
      'price': 9990,
    };
    await controller.load(quiet: true);
    await tester.pumpAndSettle();
    expect(find.text(r'$ 9.990'), findsWidgets);
    expect(list().pixels, before);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Vender en la web'), findsNothing);
    expect(list().pixels, before);
  });

  testWidgets('on the phone the detail opens as a sheet', (tester) async {
    await pump(tester, size: const Size(390, 844));
    await tester.tap(find.text('Bolso triangular para cuadro').first);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Vender en la web'), findsOneWidget);
  });

  testWidgets('on the phone /servicios opens as the real page', (tester) async {
    await pump(
      tester,
      size: const Size(390, 844),
      tab: CatalogWorkspaceTab.services,
    );
    await tester.tap(find.text('Ver /servicios'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(CatalogPriceListView), findsOneWidget);
    // A quoted service reads «A cotizar» on the page, as in the store.
    expect(find.text('A cotizar'), findsWidgets);
  });

  testWidgets('a brand in the name is one tap, with an undo', (tester) async {
    await pump(
      tester,
      size: const Size(1600, 1000),
      tab: CatalogWorkspaceTab.resolve,
    );
    expect(find.text('La marca está en el nombre'), findsWidgets);
    expect(find.textContaining('Andes Industrial → Vision'), findsOneWidget);
    expect(find.textContaining('Shimano escrita sin enlazar'), findsOneWidget);

    final use = find.bySemanticsLabel(
        RegExp(r'^Usar Vision: Llanta Vision aro 26 doble pared'));
    await tester.ensureVisible(use);
    await tester.pumpAndSettle();
    await tester.tap(use);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(service.brandCalls, [
      ['p6']
    ]);
    expect(find.text('Ahora es Vision.'), findsOneWidget);
    expect(find.text('Deshacer'), findsOneWidget);
  });

  testWidgets('a service switch is a catalog command', (tester) async {
    await pump(
      tester,
      size: const Size(1600, 1000),
      tab: CatalogWorkspaceTab.services,
    );
    expect(find.text('Así se ve /servicios'), findsOneWidget);

    await tester.tap(
      find.bySemanticsLabel('Vender Purgado de frenos hidráulicos en la web'),
    );
    await tester.pumpAndSettle();

    expect(service.webSaleCalls, hasLength(1));
    expect(service.webSaleCalls.single.ids, ['s1']);
    expect(service.webSaleCalls.single.on, isFalse);
  });

  // 2026-10-25: 78 categories of the header menu were hidden and the menu
  // did not draw them; the note only counted the top ones. The same day a
  // menu group («Para ti») was left with one row because its categories
  // had one or two for sale: every one with something for sale is shown,
  // and its page keeps itself out of Google.
  testWidgets('the hidden categories of the menu are said and shown in one tap',
      (tester) async {
    await pump(
      tester,
      size: const Size(1600, 1000),
      tab: CatalogWorkspaceTab.categories,
    );
    expect(
      find.textContaining('2 categorías del menú no se muestran'),
      findsOneWidget,
    );
    expect(
      find.textContaining('se ve en el menú, pero no se ofrece a Google'),
      findsOneWidget,
    );

    await tester.tap(find.text('Mostrar las 2 del menú con algo a la venta'));
    await tester.pumpAndSettle();

    expect(service.visibilityCalls, hasLength(1));
    expect(
      service.visibilityCalls.single,
      {'c-acc', 'c-cam', 'c-can', 'c-gua'},
    );
  });

  testWidgets('a category search ignores the accent', (tester) async {
    await pump(
      tester,
      size: const Size(1600, 1000),
      tab: CatalogWorkspaceTab.categories,
    );
    await tester.enterText(
        find.widgetWithText(TextField, 'Buscar categoría'), 'camaras');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Cámaras'), findsWidgets);
    expect(find.text('Accesorios'), findsNothing);
  });

  // 2026-12-11: 150 products were hidden with stock, one by one, while
  // someone looked for them on the shelf. Turning «Vender en la web» off on
  // a product with stock opens the row that asks why; «Stock mal contado»
  // is a count that keeps the page in Google (canvas approved that day).
  Future<void> openBand(WidgetTester tester) async {
    await pump(tester, size: const Size(1600, 1000));
    await tester.tap(find.text('Bolso triangular para cuadro').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Apagando · 3 u en stock'), findsOneWidget);
  }

  testWidgets('turning the web off with stock asks why; the count keeps it',
      (tester) async {
    await openBand(tester);
    expect(find.text('Stock mal contado'), findsOneWidget);
    expect(
        find.textContaining(
            '−3 u · Regularización por conteo · Queda Agotado · sigue en Google'),
        findsOneWidget);
    expect(service.webSaleCalls, isEmpty, reason: 'nothing is hidden yet');

    await tester.tap(find.text('Corregir stock'));
    await tester.pumpAndSettle();

    expect(service.countCalls, hasLength(1));
    final count = service.countCalls.single.counts.single;
    expect((count.productId, count.seen, count.count), ('p1', 3, 0));
    expect(service.countCalls.single.show, isFalse);
    expect(service.webSaleCalls, isEmpty, reason: 'it stays on sale');
    expect(find.text('Apagando · 3 u en stock'), findsNothing);
  });

  testWidgets('«Ocultar igual» hides it with «Stock mal contado»',
      (tester) async {
    await openBand(tester);
    await tester.tap(find.text('Ocultar igual'));
    await tester.pumpAndSettle();

    expect(service.webSaleCalls.single.ids, ['p1']);
    expect(service.webSaleCalls.single.on, isFalse);
    expect(service.webSaleCalls.single.reason, CatalogHiddenReason.stockWrong);
    expect(service.countCalls, isEmpty);
  });

  testWidgets('«No se vende en la web» shows the parecidos and hides with it',
      (tester) async {
    await openBand(tester);
    await tester.tap(find.text('No se vende en la web'));
    await tester.pumpAndSettle();

    expect(find.text('Horquilla RockShox Judy Silver TK 29″'), findsOneWidget);
    expect(find.textContaining('Ficha 410 · sale de Google en días'),
        findsOneWidget);
    await tester.tap(find.text('Ocultar'));
    await tester.pumpAndSettle();

    expect(service.webSaleCalls.single.reason, CatalogHiddenReason.notForWeb);
  });

  testWidgets('«Cancelar» leaves it on sale', (tester) async {
    await openBand(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(service.webSaleCalls, isEmpty);
    expect(service.countCalls, isEmpty);
    expect(find.text('Apagando · 3 u en stock'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
        '«Ocultos» is «Ocultos con stock», counted in the row '
        '(${dark ? 'dark' : 'light'})', (tester) async {
      await pump(
        tester,
        size: const Size(1600, 1000),
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Ocultos: 2')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ocultos con stock'), findsOneWidget);
      expect(find.text('58 vistas'), findsOneWidget);
      expect(find.text('21 nov'), findsOneWidget);
      expect(find.text('Sin ventas'), findsOneWidget);
      expect(find.text('Luz trasera Giyo'), findsNothing,
          reason: 'without stock it waits in «Sin stock»');

      await tester.enterText(find.byType(TextField).last, '0');
      await tester.pumpAndSettle();
      expect(find.text('−1 · Regularización por conteo · Queda Agotado'),
          findsOneWidget);
      await tester.tap(find.text('Corregir y mostrar'));
      await tester.pumpAndSettle();

      final call = service.countCalls.single;
      expect(
          (call.counts.single.productId, call.counts.single.count), ('p8', 0));
      expect(call.show, isTrue);
    });
  }

  testWidgets('on the phone a hidden row opens its count', (tester) async {
    await pump(tester, size: const Size(390, 844));
    final tab = find.bySemanticsLabel(RegExp(r'^Ocultos: 2'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Ocultos con stock'), findsOneWidget);
    await tester.tap(find.text('Horquilla Suntour XCT30 aro 29'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corregir y mostrar'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(service.countCalls.single.counts.single.count, 0);
    expect(service.countCalls.single.show, isTrue);
  });

  testWidgets('«Dejar de vender» on a selection with stock counts each one',
      (tester) async {
    await pump(tester, size: const Size(1600, 1000));
    await tester.tap(find.bySemanticsLabel(
        RegExp(r'^Seleccionar Bolso triangular para cuadro')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dejar de vender'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
        find.descendant(
            of: find.byType(Dialog), matching: find.text('1 seleccionado')),
        findsOneWidget);
    await tester.tap(find.text('Corregir 1'));
    await tester.pumpAndSettle();

    final count = service.countCalls.single.counts.single;
    expect((count.productId, count.seen, count.count), ('p1', 3, 0),
        reason: 'a count in a batch starts at 0');
    expect(service.webSaleCalls, isEmpty);
  });
}

class _FakeCatalogService extends CatalogWebService {
  _FakeCatalogService(this.rows)
      : super(SupabaseClient('http://localhost:54321', 'test-anon-key'));

  final List<Map<String, dynamic>> rows;
  final webSaleCalls =
      <({List<String> ids, bool on, CatalogHiddenReason? reason})>[];
  final countCalls = <({List<CatalogStockCount> counts, bool show})>[];
  final brandCalls = <List<String>>[];
  final addCalls = <({String concept, List<String> words, String? miss})>[];
  final removeCalls = <({String concept, String word})>[];

  @override
  Future<List<CatalogSearchMiss>> loadSearchMisses(String tenantId) async => [
        for (final row in [
          {
            'term': 'bujes delanteros',
            'typed': 'bujes delanteros',
            'searches': 4,
            'out_of_stock': 0,
            'first_seen_at': '2026-10-20T12:00:00Z',
            'last_seen_at': '2026-10-24T12:00:00Z',
            'state': 'open',
          },
          {
            'term': 'camara 650b',
            'typed': 'cámara 650b',
            'searches': 2,
            'out_of_stock': 3,
            'first_seen_at': '2026-10-22T12:00:00Z',
            'last_seen_at': '2026-10-23T12:00:00Z',
            'state': 'open',
          },
          {
            'term': 'ferrari',
            'typed': 'ferrari',
            'searches': 1,
            'out_of_stock': 0,
            'first_seen_at': '2026-10-21T12:00:00Z',
            'last_seen_at': '2026-10-21T12:00:00Z',
            'state': 'ignored',
          },
        ])
          CatalogSearchMiss.fromRow(row),
      ];

  @override
  Future<List<CatalogSearchConcept>> loadSearchVocabulary(
          String tenantId) async =>
      [
        CatalogSearchConcept.fromRow(const {
          'concept': 'camara',
          'label': 'Cámara',
          'kind': 'part',
          'terms': ['camara', 'camaras', 'tube'],
          'own_terms': <String>[],
          'broader': <String>[],
          'phrases': ['camara de aire'],
          'own_phrases': <String>[],
          'shared': true,
        }),
        CatalogSearchConcept.fromRow(const {
          'concept': 'maza',
          'kind': 'part',
          'terms': ['maza', 'mazas', 'buje', 'bujes', 'hub'],
          'own_terms': ['cubo'],
          'broader': <String>[],
          'phrases': <String>[],
          'own_phrases': <String>[],
          'shared': true,
        }),
      ];

  @override
  Future<CatalogSearchWordsResult> addSearchWords({
    required String tenantId,
    required String concept,
    required List<String> words,
    String? missTerm,
    String? label,
  }) async {
    addCalls.add((concept: concept, words: words, miss: missTerm));
    return CatalogSearchWordsResult(
      concept: concept,
      added: words,
      already: const [],
      created: false,
      finds: 12,
      listed: 12,
    );
  }

  @override
  Future<bool> removeSearchWord({
    required String tenantId,
    required String concept,
    required String word,
  }) async {
    removeCalls.add((concept: concept, word: word));
    return true;
  }

  @override
  Future<void> closeSearchMiss({
    required String tenantId,
    required String term,
    required bool ignored,
  }) async {}

  @override
  Future<List<Map<String, dynamic>>> applyBrandFromName({
    required String tenantId,
    required Iterable<String> productIds,
  }) async {
    brandCalls.add(productIds.toList());
    return [
      for (final id in productIds)
        {
          'id': id,
          'previous_brand_id': 'b1',
          'previous_brand': 'Andes Industrial',
          'brand_id': 'b-Vision',
        },
    ];
  }

  @override
  Future<({List<CatalogWebItem> items, List<CatalogCategoryCount> categories})>
      loadItemsWithCounts(String tenantId) async => (
            items: [for (final row in rows) CatalogWebItem.fromRow(row)],
            categories: _categoryCounts,
          );

  @override
  Future<({Map<String, String> services, Map<String, String> categories})>
      loadServiceTexts(String tenantId) async => (
            services: {'s1': 'Cambio de aceite y ajuste de manillas.'},
            categories: const <String, String>{},
          );

  @override
  Future<CatalogRules> loadRules(String tenantId) async => const CatalogRules();

  List<CatalogCategoryCount> get _categoryCounts => [
        CatalogCategoryCount.fromRow(const {
          'category_id': 'c-acc',
          'name': 'Accesorios',
          'parent_id': null,
          'full_path': 'Accesorios',
          'level': 0,
          'sort_order': 1,
          'show_on_website': true,
          'subcategories': 0,
          'selling': 1,
          'out_of_stock': 1,
          'needs_attention': 2,
          'selling_direct': 1,
        }),
        CatalogCategoryCount.fromRow(const {
          'category_id': 'c-cam',
          'name': 'Cámaras',
          'parent_id': null,
          'full_path': 'Cámaras',
          'level': 0,
          'sort_order': 3,
          'show_on_website': true,
          'subcategories': 0,
          'selling': 1,
          'out_of_stock': 0,
          'needs_attention': 0,
          'selling_direct': 1,
        }),
        // In the header menu, hidden: the menu does not draw it.
        CatalogCategoryCount.fromRow(const {
          'category_id': 'c-can',
          'name': 'Candados',
          'parent_id': null,
          'full_path': 'Candados',
          'level': 0,
          'sort_order': 4,
          'show_on_website': false,
          'subcategories': 0,
          'selling': 5,
          'out_of_stock': 2,
          'needs_attention': 0,
          'selling_direct': 5,
        }),
        // In the menu with one for sale: shown too, its page out of Google.
        CatalogCategoryCount.fromRow(const {
          'category_id': 'c-gua',
          'name': 'Guantes',
          'parent_id': null,
          'full_path': 'Guantes',
          'level': 0,
          'sort_order': 5,
          'show_on_website': false,
          'subcategories': 0,
          'selling': 1,
          'out_of_stock': 0,
          'needs_attention': 0,
          'selling_direct': 1,
        }),
        CatalogCategoryCount.fromRow(const {
          'category_id': 'c-srv',
          'name': 'Frenos',
          'parent_id': null,
          'full_path': 'Frenos',
          'level': 0,
          'sort_order': 2,
          'show_on_website': false,
          'subcategories': 0,
          'selling': 0,
          'out_of_stock': 0,
          'needs_attention': 0,
          'selling_direct': 0,
        }),
      ];

  @override
  Future<Set<String>> loadMenuCategoryIds(String tenantId) async =>
      const {'c-can', 'c-cam', 'c-gua'};

  final visibilityCalls = <Set<String>>[];

  @override
  Future<void> replaceCategoryVisibility({
    required String tenantId,
    required Iterable<String> visibleCategoryIds,
  }) async {
    visibilityCalls.add(visibleCategoryIds.toSet());
  }

  @override
  Future<List<String>> loadFeaturedIds(String tenantId) async => const ['p1'];

  @override
  Future<List<int>> loadFeaturedBlockLimits(String tenantId) async => const [6];

  @override
  Future<List<CatalogFeaturedSuggestion>> loadFeaturedSuggestions(
    String tenantId, {
    int limit = 16,
    int minStock = 2,
  }) async =>
      [
        CatalogFeaturedSuggestion.fromRow(const {
          'product_id': 'p1',
          'name': 'Bolso triangular para cuadro',
          'web_price': 14000,
          'available': 3,
          'sold_total_12m': 4,
          'margin_pct': 40,
        }),
      ];

  @override
  Future<CatalogStockCorrectionResult> correctStock({
    required String tenantId,
    required List<CatalogStockCount> counts,
    bool show = false,
  }) async {
    countCalls.add((counts: counts, show: show));
    return CatalogStockCorrectionResult.fromJson({
      'adjusted': counts.where((count) => count.delta != 0).length,
      'unchanged': counts.where((count) => count.delta == 0).length,
      'units_out': counts.fold<int>(
          0, (sum, count) => count.delta < 0 ? sum - count.delta : sum),
      'units_in': counts.fold<int>(
          0, (sum, count) => count.delta > 0 ? sum + count.delta : sum),
      'moved': const [],
      'not_counted': const [],
      'shown': show ? counts.length : 0,
    });
  }

  @override
  Future<Map<String, CatalogHiddenDetail>> loadHiddenDetails(
          String tenantId) async =>
      {
        'p8': CatalogHiddenDetail.fromRow(const {
          'id': 'p8',
          'hidden_since': '2026-11-21T14:46:19Z',
          'hidden_since_exact': false,
          'reason': null,
          'google_impressions_21d': 58,
          'google_clicks_21d': 3,
          'last_sale_at': null,
        }),
        'p9': CatalogHiddenDetail.fromRow(const {
          'id': 'p9',
          'hidden_since': '2026-12-05T16:06:21Z',
          'hidden_since_exact': true,
          'reason': 'not_for_web',
          'google_impressions_21d': 0,
          'google_clicks_21d': 0,
          'last_sale_at': '2026-05-11T17:58:19Z',
        }),
      };

  @override
  Future<List<CatalogSimilarItem>> loadSimilarForSale({
    required String tenantId,
    required String sku,
  }) async =>
      const [
        CatalogSimilarItem(
          name: 'Horquilla RockShox Judy Silver TK 29″',
          price: 436990,
          inStock: false,
        ),
      ];

  @override
  Future<CatalogWebSaleResult> setWebSale({
    required String tenantId,
    required Iterable<String> productIds,
    required bool on,
    CatalogHiddenReason? reason,
  }) async {
    webSaleCalls.add((ids: productIds.toList(), on: on, reason: reason));
    return CatalogWebSaleResult(
      changed: productIds.length,
      skippedConsumables: 0,
      skippedInactive: 0,
      skippedUntaxed: 0,
    );
  }
}
