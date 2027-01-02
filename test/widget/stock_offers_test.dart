import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_parts_forms.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_cart_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_needs_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_cash_ahead_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «También lo vende»: lo que falta y viene de otro, en el pedido que sale.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  late FakeStockNeedsService shop;
  late FakeCashAheadService cash;
  late StockNeedsController c;
  final search = TextEditingController();
  tearDownAll(search.dispose);

  Map<String, Object?> need(String key, String label, int suggest,
          {int have = 0, double coming = 0, double perMonth = 2}) =>
      FakeStockNeedsService.need(key, label,
          supplier: 'afuera',
          state: have == 0 ? 'none' : 'low',
          have: have,
          coming: coming,
          perMonth: perMonth,
          suggest: suggest,
          cost: 2400,
          product: 'PIEZA $label');

  /// Un pedido que sale con dos cosas, y cinco de otro que también vende.
  List<Map<String, Object?>> needs() => [
        ...FakeStockNeedsService.defaultNeeds().take(2),
        need('patin', 'Patín de freno V-Brake', 6, perMonth: 4.1),
        need('camara:26:auto', 'Cámara 26 delgada, válvula auto', 4,
            have: 1, coming: 2),
        need('collarin', 'Collarín de 31,8 mm', 2, perMonth: 0.8),
        need('puno', 'Puños', 3, have: 1),
        need('parrilla', 'Parrilla trasera', 1, perMonth: 0.6),
      ];
  List<Map<String, Object?>> offers({bool due = true}) => [
        FakeStockNeedsService.offer('patin', 'PATIN V-BRAKE 70MM ANDINA',
            cost: 1850,
            units: 6,
            sooner: 18,
            usualCost: 1690,
            usualGrade: 4.5,
            due: due),
        FakeStockNeedsService.offer(
            'camara:26:auto', 'CAMARA 26X1.95 AV 48MM RUTA SUR',
            cost: 2190,
            units: 4,
            sooner: 9,
            usualCost: 2400,
            brand: 'Ruta Sur',
            grade: 4,
            due: due),
        FakeStockNeedsService.offer('collarin', 'COLLARIN 31.8 ALUMINIO',
            cost: 2900,
            units: 2,
            sooner: 9,
            brand: null,
            grade: null,
            costOn: null,
            due: due),
        FakeStockNeedsService.offer('puno', 'PUÑO CAUCHO NEGRO',
            cost: 2400, units: 3, sooner: 9, usualCost: 2400, due: due),
        FakeStockNeedsService.offer('parrilla', 'PARRILLA TRASERA ALUMINIO',
            cost: 9900, units: 1, sooner: 9, usualCost: 8500, due: due),
      ];

  Future<void> pump(
    WidgetTester tester,
    Widget Function() page, {
    Size size = const Size(1250, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool due = true,
    int? left,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    shop = FakeStockNeedsService(needs: needs())
      ..orderOffers = offers(due: due);
    cash = FakeCashAheadService();
    if (left != null) cash.raw['month'] = purchaseMonthRaw(left: left);
    c = StockNeedsController(service: shop, parts: parts);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: page(),
    ));
    await tester.pumpAndSettle();
  }

  Widget cart() => StockCartPage(
      supplierId: 'norte',
      controller: c,
      cashService: cash,
      includeWorkspaceShell: false);
  Widget needsView() => Scaffold(
        body: StockNeedsView(
          controller: c,
          cashService: cash,
          search: search,
          clock: () => DateTime.utc(2026, 12, 17, 15),
        ),
      );
  Finder offer(String key) => find.byKey(ValueKey('cart-offer-$key'));
  Finder group(String title) => find.textContaining(title, findRichText: true);

  for (final (name, size) in [
    ('escritorio', const Size(1250, 900)),
    ('telefono', const Size(412, 1000)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('el carro la ofrece en $name ${brightness.name}',
          (tester) async {
        await pump(tester, cart, size: size, brightness: brightness);
        expect(group('También lo vende  5'), findsOneWidget);
        expect(offer('patin'), findsOneWidget);
        expect(
            find.textContaining('No queda · llega 18 días antes'
                '${name == 'escritorio' ? ' que Tienda de afuera' : ''}'),
            findsOneWidget);
        expect(find.textContaining('Queda 1 · vienen 2 · llega 9 días antes'),
            findsOneWidget);
        expect(find.text(r'+$160 c/u'), findsOneWidget);
        expect(find.text(r'−$210 c/u'), findsOneWidget);
        expect(find.text('Por confirmar'), findsOneWidget);
        expect(find.textContaining('3,5 en vez de 4,5'), findsOneWidget);
        expect(find.textContaining('4 en vez de 3'), findsOneWidget);
        // Tres a la vista; el resto, si las pide.
        expect(offer('puno'), findsNothing);
        expect(tester.takeException(), isNull);
        await captureFrame('oferta-carro-$name-${brightness.name}');
      });
    }
  }

  testWidgets('sumarla la pone en el pedido y sacarla la devuelve',
      (tester) async {
    await pump(tester, cart);
    String total() =>
        tester.widget<Text>(find.byKey(const ValueKey('cart-total'))).data!;
    Finder row(String key) => find.byKey(ValueKey('cart-need:$key'));
    expect(total(), r'$32.725', reason: '27.500 y su IVA');
    await tester
        .tap(find.descendant(of: offer('patin'), matching: find.text('+6')));
    await tester.pumpAndSettle();
    expect(offer('patin'), findsNothing);
    expect(row('patin'), findsOneWidget);
    // 27.500 y seis de 1.850, con IVA.
    expect(total(), r'$45.934');
    expect(shop.saves.single.supplierId, 'norte');
    expect(shop.commands, isEmpty);
    expect(find.text('Sale del pedido a Tienda de afuera'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // Cuál de las suyas es, en su detalle.
    await tester.tap(find.descendant(
        of: row('patin'), matching: find.text('Patín de freno V-Brake')));
    await tester.pumpAndSettle();
    expect(find.text('Patin V-brake 70MM Andina'), findsOneWidget);
    await tester.tap(find.text('Sacar del carro'));
    await tester.pumpAndSettle();
    expect(find.text('Vuelve al pedido a Tienda de afuera'), findsOneWidget);
    expect(row('patin'), findsNothing);
    expect(offer('patin'), findsOneWidget);
    expect(shop.cart, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('lo que nunca se le compró sigue por confirmar en el carro',
      (tester) async {
    await pump(tester, cart);
    await tester
        .tap(find.descendant(of: offer('collarin'), matching: find.text('+2')));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('cart-need:collarin')),
            matching: find.text(r'≈ $6.902')),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('las que no caben en el mes no se ofrecen', (tester) async {
    // Queda para el pedido y la más barata, no para las demás.
    await pump(tester, cart, left: 32725 + 7000);
    expect(offer('patin'), findsNothing);
    expect(offer('collarin'), findsOneWidget);
    expect(offer('camara:26:auto'), findsNothing);
  });

  testWidgets('ver el resto', (tester) async {
    await pump(tester, cart);
    await tester.ensureVisible(find.text('Ver 2 más'));
    await tester.tap(find.text('Ver 2 más'));
    await tester.pumpAndSettle();
    expect(offer('puno'), findsOneWidget);
    expect(offer('parrilla'), findsOneWidget);
    expect(find.text('Mismo precio'), findsOneWidget);
    expect(find.text('Ver 2 más'), findsNothing);
  });

  testWidgets('en Compras va sólo en el pedido que ya sale', (tester) async {
    await pump(tester, needsView, size: const Size(1440, 1300));
    expect(find.text('También lo vende'), findsOneWidget);
    expect(find.byKey(const ValueKey('stock-offer-patin')), findsOneWidget);
    await captureFrame('oferta-compras-escritorio');

    await tester.pumpWidget(const SizedBox());
    await pump(tester, needsView, size: const Size(1440, 1300), due: false);
    expect(find.text('También lo vende'), findsNothing,
        reason: 'A ése todavía no le toca pedido');
  });

  testWidgets('el pedido que se abre de un trabajo también la ofrece',
      (tester) async {
    Widget page() => Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 396,
              child: JobPartsOrder(
                supplierId: 'norte',
                touch: false,
                onDone: () {},
                controller: c,
                cashService: cash,
              ),
            ),
          ),
        );
    await pump(tester, page, size: const Size(396, 760), due: false);
    expect(find.text('También lo vende'), findsOneWidget);
    await captureFrame('oferta-pedido-de-un-trabajo');
    await tester.tap(
        find.bySemanticsLabel('Sumar 6 de Patín de freno V-Brake al pedido'));
    await tester.pumpAndSettle();
    expect(shop.saves.single.supplierId, 'norte');
    expect(shop.saves.single.quantity, 6);
  });

  testWidgets('con letra grande y pantalla angosta nada se corta',
      (tester) async {
    await pump(tester, cart, size: const Size(384, 1400), textScale: 1.3);
    expect(group('También lo vende'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // El precio crece lo mismo que el renglón que lo lleva.
    expect(tester.getSize(find.text(r'+$160 c/u')).height, lessThan(24));
    await captureFrame('oferta-carro-telefono-letra-grande');
  });
}
