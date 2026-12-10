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

/// The store catalog (2026-10-10) on the sizes and themes it is used in,
/// with rows shaped like `catalog_web_items_v1`'s: every tab draws without a
/// layout error, the detail shows the real store card, and a switch is a
/// catalog command.
void main() {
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
    service = _FakeCatalogService(rows);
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
}

class _FakeCatalogService extends CatalogWebService {
  _FakeCatalogService(this.rows)
      : super(SupabaseClient('http://localhost:54321', 'test-anon-key'));

  final List<Map<String, dynamic>> rows;
  final webSaleCalls = <({List<String> ids, bool on})>[];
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
  Future<CatalogWebSaleResult> setWebSale({
    required String tenantId,
    required Iterable<String> productIds,
    required bool on,
  }) async {
    webSaleCalls.add((ids: productIds.toList(), on: on));
    return CatalogWebSaleResult(
      changed: productIds.length,
      skippedConsumables: 0,
      skippedInactive: 0,
      skippedUntaxed: 0,
    );
  }
}
