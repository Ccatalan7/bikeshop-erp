import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/models/website_block_registry.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/widgets/premium_product_card.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_content_presenters.dart';
import 'package:vinabike_erp/modules/website/widgets/website_block_renderer.dart';
import 'package:vinabike_erp/modules/website/widgets/website_editor_chrome_geometry.dart';
import 'package:vinabike_erp/modules/website/widgets/website_figure_block_content.dart';
import 'package:vinabike_erp/modules/website/widgets/website_product_size_picker.dart';
import 'package:vinabike_erp/modules/website/widgets/website_table_block_content.dart';
import 'package:vinabike_erp/public_store/services/public_inventory_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/public_product_visibility_policy.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';

import '../support/website_block_panel.dart';

/// What the guide «Medidas de neumáticos» needed the editor to have
/// (2026-12-31), on the app's own canvas, which iPhone and Windows still
/// edit with: the blocks «Imagen» and «Tabla», and the products block as a
/// list or chosen by size. The HTML store draws the same
/// (`services/storefront_html/test/guide_blocks_test.dart`), from the same
/// core.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    WebsiteService.setSharedPreferences(await SharedPreferences.getInstance());
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'guide-blocks-test-key',
    );
  });

  Future<void> show(
    WidgetTester tester,
    String type,
    Map<String, dynamic> data, {
    double width = 1440,
    bool edit = false,
    PublicInventoryService? inventory,
    void Function(String route)? onNavigate,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PublicInventoryService>(
            create: (_) => inventory ?? PublicInventoryService(),
          ),
          ChangeNotifierProvider<WebsiteService>(
            create: (_) => WebsiteService(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Builder(
                builder: (context) => WebsiteBlockRenderer.build(
                  context: context,
                  blockType: type,
                  data: data,
                  effectiveViewport: WebsiteViewport.fromLogicalWidth(width),
                  primaryColor: const Color(0xFF123F68),
                  accentColor: const Color(0xFFFF6F00),
                  previewMode: true,
                  contentPresenters:
                      edit ? const WebsiteBlockContentPresenters() : null,
                  onNavigate: onNavigate ?? (_) {},
                  isNavigationEligible: (_) => true,
                  tenantId: 'taller',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNull);
  }

  group('«Imagen»', () {
    const figure = <String, dynamic>{
      'image': 'https://cdn.example/neumatico.webp',
      'image_alt': 'El costado de un neumático',
      'aspect': 'panorama',
      'marks': [
        {'label': 'Aro', 'x': 40, 'y': 60, 'text': 'El diámetro.'},
        {'label': 'Orilla', 'x': 4, 'y': 60, 'text': 'Lo de más afuera.'},
        {'label': 'Ancho', 'x': 60, 'y': 60},
      ],
      'caption': 'Dibujo a escala.',
    };

    testWidgets(
        'puts each name on its part, and on a phone, closer, on the '
        'same one', (tester) async {
      await show(tester, 'figure', figure);
      final wide = tester.getRect(find.byKey(
        WebsiteFigureBlockContent.pictureKey,
      ));
      expect(wide.width / wide.height, closeTo(3, .01));
      expect(
        tester.getCenter(find.byKey(WebsiteFigureBlockContent.nameKey(0))).dx,
        closeTo(wide.left + wide.width * .4, .5),
      );
      expect(
        find.byKey(WebsiteFigureBlockContent.nameKey(1)),
        findsOneWidget,
      );
      expect(find.text('El diámetro.'), findsOneWidget);
      // The caption starts where what each part is does.
      expect(
        tester.getTopLeft(find.text('Dibujo a escala.')).dx,
        tester.getTopLeft(find.text('El diámetro.')).dx,
      );

      await show(tester, 'figure', figure, width: 384);
      final phone = tester.getRect(find.byKey(
        WebsiteFigureBlockContent.pictureKey,
      ));
      expect(phone.width / phone.height, closeTo(1.4, .01));
      // 40 % of the picture, in the window a phone shows of it.
      const window = 1.4 / 3;
      expect(
        tester.getCenter(find.byKey(WebsiteFigureBlockContent.nameKey(0))).dx,
        closeTo(phone.width * (.4 - (.5 - window / 2)) / window, .5),
      );
      // The one at the edge is left out of the picture and still explained.
      expect(find.byKey(WebsiteFigureBlockContent.nameKey(1)), findsNothing);
      expect(find.text('Lo de más afuera.'), findsOneWidget);
    });

    testWidgets('without a picture says so only in the editor', (tester) async {
      await show(tester, 'figure', const {'image': ''});
      expect(find.text('Elige la imagen en el panel.'), findsNothing);
      await show(tester, 'figure', const {'image': ''}, edit: true);
      expect(find.text('Elige la imagen en el panel.'), findsOneWidget);
    });
  });

  group('«Tabla»', () {
    // How a table writes the first cell of a row of data.
    String oneLine(String text) => text.replaceAll(' ', '\u00A0');

    const comparison = <String, dynamic>{
      'title': 'Las dos válvulas',
      'first_column': 'names',
      'columns': [
        {'label': ''},
        {'label': 'De auto', 'image': 'https://cdn.example/auto.webp'},
        {'label': 'Francesa', 'image': 'https://cdn.example/francesa.webp'},
      ],
      'rows': 'Agujero de la llanta | 8,5 mm | 6,5 mm\n'
          'Se infla con | Cualquier bombín | Bombín para francesa',
    };

    testWidgets(
        'compares side by side, the name of the row over it on a '
        'phone', (tester) async {
      await show(tester, 'table', comparison);
      expect(find.byType(Table), findsOneWidget);
      // The same line on a desktop.
      expect(
        (tester.getTopLeft(find.text('Agujero de la llanta')).dy -
                tester.getTopLeft(find.text('8,5 mm')).dy)
            .abs(),
        lessThan(4),
      );

      await show(tester, 'table', comparison, width: 384);
      final name = tester.getRect(find.text('Agujero de la llanta'));
      final car = tester.getRect(find.text('8,5 mm'));
      final presta = tester.getRect(find.text('6,5 mm'));
      expect(car.top, greaterThanOrEqualTo(name.bottom));
      expect(car.top, presta.top);
      expect(presta.left, greaterThan(car.right));
      expect(tester.getSize(find.byType(Image).first).height, 136);
    });

    testWidgets('of data keeps its columns on a phone', (tester) async {
      await show(
        tester,
        'table',
        const {
          'columns': [
            {'label': 'Dice'},
            {'label': 'En mm'},
          ],
          'rows': '29 x 2.25 | 57-622\n700 x 35C | 37-622',
        },
        width: 384,
      );
      expect(
        (tester.getCenter(find.text(oneLine('700 x 35C'))).dy -
                tester.getCenter(find.text('37-622')).dy)
            .abs(),
        lessThan(4),
      );
      final table = tester.getRect(
        find.byKey(WebsiteTableBlockContent.tableKey),
      );
      expect((table.left, table.right), (16, 384 - 16));
    });

    testWidgets('gives each column the room of what it says, the last one too',
        (tester) async {
      await show(
        tester,
        'table',
        const {
          'columns': [
            {'label': 'Dice'},
            {'label': 'Mide'},
            {'label': 'Va en'},
          ],
          'rows': '700 x 35C | 37-622 | Ruta',
        },
        width: 384,
      );
      // Squeezed, the last one wrote a letter per line (2026-12-31).
      for (final cell in [oneLine('700 x 35C'), '37-622', 'Ruta']) {
        expect(tester.getSize(find.text(cell)).height, lessThan(30));
      }
      // The first one is as wide as the measure it says.
      expect(
        tester.getRect(find.text('37-622')).left,
        greaterThan(tester.getRect(find.text(oneLine('700 x 35C'))).right),
      );
    });
  });

  group('«Productos»', () {
    const bySize = <String, dynamic>{
      'title': 'Cámaras',
      'productSource': 'category',
      'categoryId': 'camaras',
      'bySize': true,
      'sizeShown': '26 x 2.10',
      'layout': 'grid',
      'itemsPerRow': 4,
      'maxProducts': 4,
      'showPrice': true,
      'showViewAll': true,
      'viewAllText': 'Todas las cámaras',
      'viewAllLink': '/productos',
    };

    Finder cell(String strip, String value) =>
        find.byKey(WebsiteProductSizePicker.cellKey(strip, value));
    List<String> shown(WidgetTester tester) => [
          for (final card in tester.widgetList<PremiumProductCard>(
            find.byType(PremiumProductCard),
          ))
            card.name,
        ];

    testWidgets('as a list is a row each, the price in one line',
        (tester) async {
      await show(
        tester,
        'products',
        const {
          'title': 'Bombines',
          'productSource': 'category',
          'categoryId': 'camaras',
          'layout': 'list',
          'maxProducts': 4,
          'showViewAll': false,
        },
        inventory: _Tubes(),
      );
      expect(find.byType(GridView), findsNothing);
      final cards = find.byType(PremiumProductCard);
      expect(cards, findsNWidgets(4));
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      expect(second.top, closeTo(first.bottom, 1.5));
      expect((second.left, second.width), (first.left, first.width));
      expect(
        tester.getRect(find.textContaining(r'$').at(0)).right,
        tester.getRect(find.textContaining(r'$').at(1)).right,
      );
    });

    testWidgets(
        'chosen by size shows what fits it, and asks for what is not '
        'there', (tester) async {
      final asked = <String>[];
      final inventory = _Tubes();
      await show(
        tester,
        'products',
        bySize,
        inventory: inventory,
        onNavigate: asked.add,
      );
      // The whole category is read: any of them may be the one.
      expect(inventory.limits, [WebsiteProductsBlockContract.sizePool]);
      expect(shown(tester), ['Cámara 26 ancha', 'Cámara 26 ancha francesa']);
      expect(find.text('2 productos en stock'), findsOneWidget);
      expect(find.text('En milímetros termina en 559'), findsOneWidget);
      // The way to the whole category goes under the rows.
      expect(
        tester.getTopLeft(find.text('Todas las cámaras')).dy,
        greaterThan(
          tester.getBottomLeft(find.byType(PremiumProductCard).last).dy,
        ),
      );

      await tester.tap(cell('valvula', 'francesa'));
      await tester.pump();
      expect(shown(tester), ['Cámara 26 ancha francesa']);

      await tester.tap(cell('valvula', 'todas'));
      await tester.pump();
      await tester.tap(cell('aro', '700'));
      await tester.pump();
      // It opens with the first width one of them fits.
      expect(find.text('700 x 28C'), findsOneWidget);
      expect(shown(tester), ['Cámara 700']);

      await tester.tap(cell('ancho', '700x23C'));
      await tester.pump();
      expect(shown(tester), isEmpty);
      expect(find.text('Sin stock'), findsOneWidget);
      // Without the shop's WhatsApp there is nobody to ask.
      expect(find.byKey(WebsiteProductSizePicker.askKey), findsNothing);
      expect(asked, isEmpty);
    });

    testWidgets('a phone puts the sizes in rows of cells to touch',
        (tester) async {
      await show(tester, 'products', bySize, width: 384, inventory: _Tubes());
      final sizes = WebsiteTyreSizes.byWheel['26']!;
      final cells = [
        for (final size in sizes) tester.getRect(cell('ancho', size.key)),
      ];
      final perRow = WebsiteSizeFinder.phoneCells(sizes);
      expect(cells.first.height, greaterThanOrEqualTo(48));
      expect(cells[perRow - 1].top, cells.first.top);
      expect(cells[perRow].left, cells.first.left);
      expect(cells[perRow].top, closeTo(cells.first.bottom, .1));
      for (final cell in cells) {
        expect(cell.width, closeTo(cells.first.width, .1));
        expect(cell.right, lessThanOrEqualTo(384 - 16));
      }
    });

    testWidgets('in Edit a size is not picked: the click is the block\'s',
        (tester) async {
      await show(tester, 'products', bySize, edit: true, inventory: _Tubes());
      await tester.tap(cell('aro', '700'), warnIfMissed: false);
      await tester.pump();
      expect(find.text('26 x 2.10'), findsOneWidget);
    });

    testWidgets(
        'without what each one fits it lists its category as any '
        'other', (tester) async {
      await show(
        tester,
        'products',
        bySize,
        inventory: _Tubes(sizes: const {}),
      );
      expect(find.byType(WebsiteProductSizePicker), findsNothing);
      expect(find.byType(GridView), findsOneWidget);
      expect(find.byType(PremiumProductCard), findsNWidgets(4));
    });
  });

  group('the panel of «Productos»', () {
    WebsiteEditModeProvider providerFor(Map<String, dynamic> data) {
      final provider = WebsiteEditModeProvider()
        ..enterEditMode(
          <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'products-block',
              'block_type': 'products',
              'block_data': data,
              'is_visible': true,
              'sort_order': 0,
            },
          ],
          const <String, dynamic>{},
        )
        ..selectBlock('products-block')
        ..setDevicePreviewMode(DevicePreviewMode.desktop)
        ..reportRenderedBlockViewport(
          'products-block',
          WebsiteViewport.desktop,
        );
      addTearDown(provider.dispose);
      return provider;
    }

    Future<WebsiteEditModeProvider> open(
      WidgetTester tester,
      Map<String, dynamic> data,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final provider = providerFor(data);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.pacific,
            brightness: Brightness.light,
          ),
          home: ChangeNotifierProvider<WebsiteEditModeProvider>.value(
            value: provider,
            child: WebsiteEditorChromeScope(
              editorWidth: 390,
              canvasWidth: WebsiteEditorChromeGeometry.canvasWidthFor(390),
              child: Consumer<WebsiteEditModeProvider>(
                builder: (context, watched, _) => Scaffold(
                  body: WebsiteBlockPanel(editProvider: watched),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      return provider;
    }

    Map<String, dynamic> dataOf(WebsiteEditModeProvider provider) =>
        Map<String, dynamic>.from(provider.blocks.single['block_data'] as Map);

    testWidgets(
        '«Elegir por medida» is offered for a category, says the size '
        'it opens with and hides what then does nothing', (tester) async {
      final provider = await open(tester, <String, dynamic>{
        'title': 'Cámaras',
        'productSource': 'category',
        'categoryId': 'camaras',
        'layout': 'grid',
        'itemsPerRow': 4,
        'maxProducts': 8,
        'showViewAll': false,
      });
      final toggle = find.descendant(
        of: find.byKey(const Key('products-by-size-toggle')),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(find.byKey(const Key('products-size-shown')), findsNothing);
      expect(
        find.byKey(const Key('products-max-products-slider')),
        findsOneWidget,
      );

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(dataOf(provider)['bySize'], isTrue);
      expect(find.byKey(const Key('products-size-shown')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('products-size-shown')),
          matching: find.text('29 x 2.25'),
        ),
        findsOneWidget,
      );
      for (final gone in [
        'products-max-products-slider',
        'products-rotate-toggle',
      ]) {
        expect(find.byKey(Key(gone)), findsNothing, reason: gone);
      }

      provider.undo();
      await tester.pumpAndSettle();
      expect(dataOf(provider)['bySize'], isNot(isTrue));
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Lista» is one of the layouts, without columns to choose',
        (tester) async {
      final provider = await open(tester, <String, dynamic>{
        'title': 'Bombines',
        'productSource': 'featured',
        'layout': 'grid',
        'itemsPerRow': 4,
        'maxProducts': 8,
        'showViewAll': false,
      });
      expect(find.byKey(const Key('products-by-size-toggle')), findsNothing);
      await tester.ensureVisible(find.text('Lista'));
      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();
      expect(dataOf(provider)['layout'], 'list');
      expect(find.text('Productos por fila'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Tubes of a category: what each one fits, but for the last, whose sheet
/// says nothing.
class _Tubes extends PublicInventoryService {
  _Tubes({Map<String, WebsiteProductSizes>? sizes}) : _sizes = sizes;

  final Map<String, WebsiteProductSizes>? _sizes;
  final limits = <int>[];

  static final _products = [
    for (final (index, name) in const [
      'Cámara 26 ancha',
      'Cámara 26 ancha francesa',
      'Cámara 26 x 1 3/8',
      'Cámara 29',
      'Cámara 700',
      'Cámara sin medida',
    ].indexed)
      Product(
        id: 'c${index + 1}',
        name: name,
        sku: 'C${index + 1}',
        price: 4990.0 + index * 1000,
        cost: 0,
        stockQuantity: 3,
        category: ProductCategory.other,
        categoryName: 'Cámaras',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
  ];

  @override
  Future<PublicProductPage> getProductPageForTenant({
    required String tenantId,
    List<String>? categoryIds,
    List<String>? productIds,
    String? sku,
    String? searchQuery,
    ProductType? productType,
    PublicProductVisibilityPolicy? policy,
    bool onlyInStock = true,
    bool applyAvailabilityFacet = false,
    List<String>? brandIds,
    Map<String, Iterable<String>>? specFilters,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'name',
    int limit = 20,
    int offset = 0,
  }) async {
    limits.add(limit);
    return PublicProductPage(
      products: _products.take(limit).toList(),
      totalCount: _products.length,
    );
  }

  @override
  Future<Map<String, WebsiteProductSizes>> getProductSizesForTenant({
    required String tenantId,
    required List<String> categoryIds,
  }) async =>
      _sizes ??
      WebsiteProductSizes.byProduct([
        for (final (id, rim, min, max, valve) in const [
          ('c1', 559, 47, 57, 'Auto (Schrader / americana)'),
          ('c2', 559, 50, 60, 'Francesa (Presta)'),
          ('c3', 590, 35, 40, 'Auto (Schrader / americana)'),
          ('c4', 622, 47, 57, 'Francesa (Presta)'),
          ('c5', 622, 28, 45, 'Francesa (Presta)'),
        ])
          {
            'product_id': id,
            'rim_mm': rim,
            'width_min_mm': min,
            'width_max_mm': max,
            'valve': valve,
          },
      ]);
}
