import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/inventory/models/product_set_conversion.dart';
import 'package:vinabike_erp/modules/inventory/pages/product_set_conversion_page.dart';
import 'package:vinabike_erp/modules/inventory/services/product_set_conversion_service.dart';
import 'package:vinabike_erp/modules/inventory/widgets/product_set_conversion_panel.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/real_fonts.dart';

/// «Convertir en juego» (lienzo aprobado el 2026-12-12): armar el juego en la
/// ficha manda las piezas del borrador; unir manda el juego elegido; la ficha
/// ofrece «Unir con N un.» cuando ya existe el mismo juego.
class _FakeConversionService extends ProductSetConversionService {
  _FakeConversionService({this.withSameSet = false});

  final bool withSameSet;
  final List<Map<String, Object?>> builds = [];
  final List<Map<String, Object?>> joins = [];

  static const _set = {
    'id': 'set-1',
    'sku': 'S-100',
    'name': 'Juego Herraduras Prueba',
    'full_sets': 0,
    'same_name': true,
    'similarity': 1,
    'brand': 'Prueba',
    'price': 15000,
    'pieces': [
      {
        'id': 'f',
        'sku': 'S-100-F',
        'name': 'Delantera',
        'label': 'Delantero',
        'quantity_in_set': 1,
        'stock': 0
      },
      {
        'id': 'r',
        'sku': 'S-100-R',
        'name': 'Trasera',
        'label': 'Trasero',
        'quantity_in_set': 1,
        'stock': 0
      },
    ],
  };

  @override
  Future<ProductSetConversionPreview> preview({
    required String productId,
    String? setId,
    List<Map<String, dynamic>>? pieces,
    String? query,
  }) async {
    return ProductSetConversionPreview.fromJson({
      'product': {
        'id': productId,
        'sku': 'P-1',
        'name': 'Juego Herraduras Prueba',
        'brand': 'Prueba',
        'stock': 4,
        'average_cost': 8990,
        'price': 24000,
        'is_active': true,
        'updated_at': '2026-12-12T20:00:00+00:00',
      },
      'value': 35960,
      'history': {'sales': 0, 'purchases': 1},
      'last_purchase': {
        'invoice_number': '53976',
        'supplier_name': 'Proveedor'
      },
      'candidates': withSameSet ? [_set] : const [],
      if (setId != null)
        'selected_set': {
          ..._set,
          'blocker': null,
          'split': [
            {
              'product_id': 'f',
              'sku': 'S-100-F',
              'name': 'Delantera',
              'label': 'Delantero',
              'quantity_in_set': 1,
              'stock': 0,
              'unit_cost': 4495
            },
            {
              'product_id': 'r',
              'sku': 'S-100-R',
              'name': 'Trasera',
              'label': 'Trasero',
              'quantity_in_set': 1,
              'stock': 0,
              'unit_cost': 4495
            },
          ],
        },
      'sku_conflicts': const [],
    });
  }

  @override
  Future<ProductSetConversionResult> buildHere({
    required String productId,
    required String setType,
    required List<Map<String, dynamic>> pieces,
    required String operationKey,
    String? expectedUpdatedAt,
  }) async {
    builds.add({
      'product': productId,
      'set_type': setType,
      'pieces': pieces,
      'key': operationKey,
      'expected': expectedUpdatedAt,
    });
    return ProductSetConversionResult.fromJson({
      'conversion_id': 'c1',
      'mode': 'build_here',
      'set_product_id': productId,
      'sets_moved': 4,
      'full_sets_available': 4,
      'value_in': 35960,
      'pieces': const [],
    });
  }

  @override
  Future<ProductSetConversionResult> joinExisting({
    required String productId,
    required String setId,
    required String operationKey,
    String? expectedUpdatedAt,
  }) async {
    joins.add({'product': productId, 'set': setId, 'key': operationKey});
    return ProductSetConversionResult.fromJson({
      'conversion_id': 'c2',
      'mode': 'join_existing',
      'set_product_id': setId,
      'sets_moved': 4,
      'full_sets_available': 4,
      'value_in': 35960,
      'pieces': const [],
    });
  }
}

/// La página se abre con push sobre la ficha, como en el ERP: al convertir
/// vuelve a quien la abrió (ReturnNavigation).
Future<void> _pumpRouted(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(1440, 960),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text('Ficha del producto')),
      ),
      GoRoute(
        path: '/convertir',
        builder: (_, __) => Scaffold(body: page),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp.router(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.light,
      ),
      routerConfig: router,
    ),
  ));
  router.push('/convertir');
  await tester.pumpAndSettle();
}

Widget _host(Widget child, {Size size = const Size(1440, 960)}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.light,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(loadRealFonts);

  testWidgets('armar el juego en la ficha manda las piezas del borrador',
      (tester) async {
    final service = _FakeConversionService();
    await _pumpRouted(
      tester,
      ProductSetConversionPage(
        productId: 'p1',
        service: service,
        includeWorkspaceShell: false,
      ),
    );

    // Izquierdo y derecho, con el código de la ficha y la mitad del costo.
    expect(find.text('Izquierdo'), findsOneWidget);
    expect(find.text('Derecho'), findsOneWidget);
    expect(find.text('P-1-L'), findsWidgets);
    expect(find.text('4 → 0'), findsOneWidget);
    expect(find.textContaining(r'$4.495'), findsWidgets);

    await tester.enterText(find.byKey(ProductSetConversionPage.pieceNameKey(0)),
        'Herradura izquierda');
    await tester.tap(find.byKey(ProductSetConversionPage.confirmKey));
    await tester.pumpAndSettle();

    expect(service.builds, hasLength(1));
    final build = service.builds.single;
    expect(build['set_type'], 'leftRight');
    expect(build['expected'], '2026-12-12T20:00:00+00:00');
    final pieces = build['pieces']! as List;
    expect(pieces, hasLength(2));
    expect((pieces[0] as Map)['name'], 'Herradura izquierda');
    expect((pieces[0] as Map)['sku'], 'P-1-L');
    expect((pieces[0] as Map)['cost_ratio'], 0.5);
    expect((pieces[1] as Map)['price'], 12000.0);
    // Vuelve a la ficha que la abrió.
    expect(find.text('Ficha del producto'), findsOneWidget);
  });

  testWidgets('cambiar un porcentaje reparte el resto en la otra pieza',
      (tester) async {
    await _pumpRouted(
      tester,
      ProductSetConversionPage(
        productId: 'p1',
        service: _FakeConversionService(),
        includeWorkspaceShell: false,
      ),
    );

    await tester.enterText(
        find.byKey(ProductSetConversionPage.piecePercentKey(0)), '60');
    await tester.pump();
    final other = tester.widget<TextField>(
        find.byKey(ProductSetConversionPage.piecePercentKey(1)));
    expect(other.controller!.text, '40');
    // $8.990 al 60 y 40: $5.394 y $3.596.
    expect(find.text(r'$5.394'), findsWidgets);
    expect(find.text(r'$3.596'), findsWidgets);
  });

  testWidgets('unir a un juego que ya existe manda el juego elegido',
      (tester) async {
    final service = _FakeConversionService(withSameSet: true);
    await _pumpRouted(
      tester,
      ProductSetConversionPage(
        productId: 'p1',
        initialSetId: 'set-1',
        service: service,
        includeWorkspaceShell: false,
      ),
    );

    expect(find.text('MISMO PRODUCTO'), findsOneWidget);
    expect(find.text('LAS 4 UNIDADES PASAN A SUS PIEZAS'), findsOneWidget);
    expect(find.text('Unir al juego S-100'), findsOneWidget);

    await tester.tap(find.byKey(ProductSetConversionPage.confirmKey));
    await tester.pumpAndSettle();
    expect(service.joins.single['set'], 'set-1');
    expect(find.text('Ficha del producto'), findsOneWidget);
  });

  testWidgets('en el teléfono el botón queda abajo y las piezas en tarjetas',
      (tester) async {
    await _pumpRouted(
      tester,
      ProductSetConversionPage(
        productId: 'p1',
        service: _FakeConversionService(),
        includeWorkspaceShell: false,
      ),
      size: const Size(390, 844),
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(ProductSetConversionPage.confirmKey), findsOneWidget);
    expect(
        find.byKey(ProductSetConversionPage.pieceNameKey(1)), findsOneWidget);
    final button =
        tester.getSize(find.byKey(ProductSetConversionPage.buildModeKey));
    expect(button.height, greaterThanOrEqualTo(48));
  });

  testWidgets('la ficha ofrece unir cuando ya existe el mismo juego',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? opened;
    var openedBuild = false;
    await tester.pumpWidget(_host(
      Padding(
        padding: const EdgeInsets.all(24),
        child: ProductSetConversionPanel(
          productId: 'p1',
          service: _FakeConversionService(withSameSet: true),
          onConvert: ({String? setId}) {
            if (setId == null) {
              openedBuild = true;
            } else {
              opened = setId;
            }
          },
        ),
      ),
      size: const Size(900, 600),
    ));
    await tester.pumpAndSettle();

    expect(find.text('YA EXISTE EL JUEGO'), findsOneWidget);
    expect(find.text('Unir con 4 un.'), findsOneWidget);
    await tester.tap(find.byKey(ProductSetConversionPanel.joinKey));
    expect(opened, 'set-1');
    await tester.tap(find.byKey(ProductSetConversionPanel.buildOtherKey));
    expect(openedBuild, isTrue);
  });

  testWidgets(
      'sin juego parecido, la ficha muestra unidades, valor y convertir',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(
      Padding(
        padding: const EdgeInsets.all(24),
        child: ProductSetConversionPanel(
          productId: 'p1',
          service: _FakeConversionService(),
          onConvert: ({String? setId}) {},
        ),
      ),
      size: const Size(900, 600),
    ));
    await tester.pumpAndSettle();

    expect(find.text('NO ES JUEGO'), findsOneWidget);
    expect(find.text('4 un.'), findsOneWidget);
    expect(find.text(r'$35.960'), findsOneWidget);
    expect(find.byKey(ProductSetConversionPanel.convertKey), findsOneWidget);
  });
}
