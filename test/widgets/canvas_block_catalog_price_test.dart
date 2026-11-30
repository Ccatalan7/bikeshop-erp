import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/widgets/canvas_block.dart';
import 'package:vinabike_erp/public_store/services/public_inventory_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/models/public_product_visibility_policy.dart';

/// What the canvas asks the catalog for the price of, and what a visitor
/// pays today for each (one the cart does not take is missing).
class _Inventory extends PublicInventoryService {
  _Inventory(this.prices);

  final Map<String, double> prices;
  final List<List<String>> asked = [];
  int productReads = 0;

  @override
  Future<Map<String, double>> getCatalogPricesForTenant({
    required String tenantId,
    required List<String> productIds,
  }) async {
    asked.add(productIds);
    return {
      for (final id in productIds)
        if (prices.containsKey(id)) id: prices[id]!,
    };
  }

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
    productReads++;
    return const PublicProductPage(products: [], totalCount: 0);
  }
}

Map<String, dynamic> _layer(Map<String, dynamic> layer) => {
      'x': 0,
      'w': 600,
      'h': 40,
      ...layer,
    };

const _layers = <Map<String, dynamic>>[
  {
    'id': 't1',
    'type': 'text',
    'text': 'Frenos al día: {precio}',
    'priceProductIds': ['frenos'],
    'y': 0,
  },
  // A pack: what its products cost together, the price for the site where a
  // product has one.
  {
    'id': 'b1',
    'type': 'button',
    'label': 'Noche segura por {precio}',
    'link': '/servicios',
    'priceProductIds': ['frenos', 'luz', 'trasera'],
    'y': 60,
  },
  // A «desde»: the cheapest of the ones on sale.
  {
    'id': 't2',
    'type': 'text',
    'text': 'Luces desde {precio}.',
    'uppercase': true,
    'priceProductIds': ['luz', 'agotada', 'trasera'],
    'priceMode': 'lowest',
    'y': 120,
  },
  // A pack with a product out of stock has no price to say.
  {
    'id': 't3',
    'type': 'text',
    'text': 'Pack agotado por {precio}',
    'priceProductIds': ['luz', 'agotada'],
    'y': 180,
  },
  {
    'id': 'b2',
    'type': 'button',
    'label': 'Sin producto {precio}',
    'link': '/servicios',
    'y': 240,
  },
  {
    'id': 't4',
    'type': 'text',
    'text': r'Escrito a mano: $9.990',
    'priceProductIds': ['luz'],
    'y': 300,
  },
  {
    'id': 't5',
    'type': 'text',
    'text': 'Horquillas desde {precio}.',
    'priceProductIds': ['horquilla'],
    'y': 360,
  },
  // Two brakes, each charged on its own.
  {
    'id': 't6',
    'type': 'text',
    'text': 'Por separado {precio}',
    'priceProductIds': ['frenos', 'luz'],
    'priceQuantities': {'frenos': 2},
    'y': 420,
  },
];

Future<_Inventory> _pump(WidgetTester tester, {required bool editable}) async {
  final inventory = _Inventory({
    'frenos': 4000,
    'luz': 10000,
    'trasera': 6000,
    // Sold out and sold with a dispatch time: the cart takes it.
    'horquilla': 511990,
  });
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<PublicInventoryService>.value(value: inventory),
        ChangeNotifierProvider<WebsiteService>(create: (_) => WebsiteService()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CanvasBlock(
              tenantId: 'tenant-canvas-prices',
              editable: editable,
              accentColor: Colors.teal,
              onElementsChanged: editable ? (_) {} : null,
              data: {
                'canvasResponsiveVersion': 2,
                'blockHeight': 600.0,
                'heightMode': 'fixed',
                'elements': [for (final layer in _layers) _layer(layer)],
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return inventory;
}

/// A text or a button of a canvas takes its price from the catalog
/// (`WebsiteCatalogPrice`), as the HTML storefront draws it: read with the
/// canvas's other products, the way a visitor's page reads them.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    WebsiteService.setSharedPreferences(await SharedPreferences.getInstance());
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'canvas-prices-test-key',
    );
  });

  testWidgets(
      'a visitor reads today\'s price where the words ask for it, and '
      'nothing of the words the catalog cannot price', (tester) async {
    final inventory = await _pump(tester, editable: false);

    // One read of prices for every layer that names one, apart from the
    // cards' products: a price is said of what is sold on order too.
    expect(inventory.asked, hasLength(1));
    expect(
      inventory.asked.single.toSet(),
      {'frenos', 'luz', 'trasera', 'agotada', 'horquilla'},
    );
    expect(inventory.productReads, 0);

    expect(find.text(r'Frenos al día: $4.000'), findsOneWidget);
    expect(find.text(r'Noche segura por $20.000'), findsOneWidget);
    expect(find.text(r'LUCES DESDE $6.000.'), findsOneWidget);
    expect(find.text(r'Escrito a mano: $9.990'), findsOneWidget);
    expect(find.text(r'Horquillas desde $511.990.'), findsOneWidget);
    expect(find.text(r'Por separado $18.000'), findsOneWidget);
    expect(find.textContaining('{precio}'), findsNothing);
    expect(find.textContaining('Pack agotado'), findsNothing);
    expect(find.textContaining('Sin producto'), findsNothing);
  });

  testWidgets(
      'the editor keeps the words the catalog cannot price as written, so '
      'their layer can be found and fixed', (tester) async {
    await _pump(tester, editable: true);

    expect(find.text(r'Frenos al día: $4.000'), findsOneWidget);
    expect(find.text(r'Noche segura por $20.000'), findsOneWidget);
    expect(find.text('Pack agotado por {precio}'), findsOneWidget);
    expect(find.text('Sin producto {precio}'), findsOneWidget);
  });
}
