import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_cart_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_needs_view.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/cut_text.dart';
import '../support/fake_cash_ahead_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// A cuánto sale hoy, qué no le queda al proveedor y qué se atrasó: en la lista,
/// en su detalle y en el carro. Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeStockNeedsService shop;
  late StockNeedsController c;
  late GoRouter router;
  final search = TextEditingController();

  const tube = 'camara:29:francesa';
  const pads = 'pastilla:resina';
  const chain = 'cadena:9';
  const cable = 'piola:cambio';
  const tape = 'cinta:manubrio';

  Map<String, Object?> file(double before) =>
      {'cost_from': 'file', 'cost_on': '2026-12-29', 'paid': before};

  List<Map<String, Object?>> needs({String? left}) => [
        // Su archivo dice que no le queda, o dejó de traer esa marca.
        FakeStockNeedsService.need(tube, 'Cámara 29, válvula francesa',
            state: 'none',
            have: 0,
            perMonth: 4.2,
            suggest: 6,
            cost: 2400,
            product: 'Cámara Andina 29 × 1.9/2.3 FV48',
            costs: {
              ...file(2250),
              'gone': true,
              if (left != null) 'gone_brand': left,
            },
            others: [
              {
                'id': 'camara-dos',
                'name': 'Cámara Reserva 29 × 2.1 FV48',
                'stock': 0,
                'sold': 3,
                'cost': 2650,
                'bought_on': '2025-04-18',
                'supplier_id': 'afuera',
                'supplier': 'Tienda de afuera',
              },
              {
                'id': 'camara-tres',
                'name': 'Cámara Ligera 29 FV60',
                'stock': 0,
                'cost': 3900,
                'supplier_id': 'afuera',
                'supplier': 'Tienda de afuera',
              },
            ]),
        // Lo pedido hace tres semanas no ha llegado.
        FakeStockNeedsService.need(pads, 'Pastilla de freno, resina',
            family: 'Frenos',
            state: 'low',
            have: 1,
            perMonth: 3.1,
            suggest: 5,
            cost: 3150,
            product: 'Pastilla orgánica B01S',
            late: const [
              {
                'order_id': 'pedido-8412',
                'units': 5,
                'supplier': 'Distribuidora Norte',
                'asked_on': '2026-12-07',
                'due_on': '2026-12-15',
              },
            ]),
        FakeStockNeedsService.need(chain, 'Cadena de 9 v',
            family: 'Transmisión',
            state: 'low',
            have: 1,
            perMonth: 2.4,
            suggest: 4,
            cost: 9490,
            product: 'Cadena Andina 9 v, 116 eslabones',
            costs: file(8450)),
        FakeStockNeedsService.need(cable, 'Piola de cambio',
            family: 'Transmisión',
            state: 'low',
            have: 3,
            perMonth: 6,
            suggest: 10,
            cost: 690,
            product: 'Piola de cambio inoxidable',
            costs: {
              'cost_from': 'quote',
              'cost_on': '2026-12-22',
              'paid': 740,
            }),
        // Nadie sabe a cuánto está hoy: la última compra tiene dos años.
        FakeStockNeedsService.need(tape, 'Cinta de manubrio',
            family: 'Accesorios',
            state: 'none',
            have: 0,
            perMonth: 0.6,
            suggest: 1,
            cost: 5200,
            product: 'Cinta de manubrio negra',
            costs: const {'bought_on': '2024-11-05'}),
      ];

  Widget cart() => StockCartPage(
      supplierId: 'norte',
      controller: c,
      cashService: FakeCashAheadService(),
      clock: () => DateTime.utc(2026, 12, 29, 23),
      includeWorkspaceShell: false);
  Widget list() => Scaffold(
        body: StockNeedsView(
          controller: c,
          cashService: FakeCashAheadService(),
          search: search,
          clock: () => DateTime.utc(2026, 12, 29, 23),
        ),
      );

  Future<void> pump(
    WidgetTester tester,
    Widget Function() page, {
    Size size = const Size(1440, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    List<StockCartLine> decided = const [],
    String? left,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    shop = FakeStockNeedsService(needs: needs(left: left));
    for (final line in decided) {
      await shop.saveCart(line);
    }
    c = StockNeedsController(service: shop, parts: parts);
    addTearDown(c.dispose);
    router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => page()),
      GoRoute(
        path: '/purchases/box/:id',
        builder: (_, state) =>
            Scaffold(body: Text('Caja ${state.pathParameters['id']}')),
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String key) => find.byKey(ValueKey('stock-need-$key'));
  Future<void> open(WidgetTester tester, String key) async {
    await tester.ensureVisible(row(key));
    await tester.tapAt(tester.getTopLeft(row(key)) + const Offset(30, 20));
    await tester.pumpAndSettle();
  }

  /// La que alguien pidió igual, aunque no le quede.
  StockCartLine anyway({String? left}) => StockCartLine(
      kind: 'need',
      quantity: 6,
      needKey: tube,
      supplierId: 'norte',
      supplier: 'Distribuidora Norte',
      productId: 'p-$tube',
      buy: StockNeedBuy.fromMap(needs(left: left).first['buy']));

  for (final (name, size) in [
    ('escritorio', const Size(1440, 900)),
    ('telefono', const Size(412, 1000)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('la lista en $name ${brightness.name}', (tester) async {
        await pump(tester, list, size: size, brightness: brightness);
        expect(find.text('Distribuidora Norte hoy no tiene'), findsOneWidget);
        expect(find.text('5 atrasadas · Distribuidora Norte · 7 dic'),
            findsOneWidget);
        await captureFrame('costo-lista-$name-${brightness.name}');
        await open(tester, pads);
        // Abierta lo dice su detalle, con lo que se puede hacer.
        expect(find.text('5 atrasadas · Distribuidora Norte · 7 dic'),
            findsOneWidget);
        expect(find.text('Llegó'), findsOneWidget);
        expect(find.text('No viene'), findsOneWidget);
        await captureFrame('costo-atrasada-$name-${brightness.name}');
        await open(tester, pads);
        await open(tester, tube);
        expect(find.textContaining('hoy no tiene', findRichText: true),
            findsOneWidget);
        // No va en ningún pedido: ninguna «se pide».
        expect(find.text('Se pide'), findsNothing);
        expect(find.text('Pedir éste'), findsNWidgets(3));
        expect(tester.takeException(), isNull);
        await captureFrame('costo-detalle-$name-${brightness.name}');
      });

      testWidgets('el carro en $name ${brightness.name}', (tester) async {
        await pump(tester, cart,
            size: size, brightness: brightness, decided: [anyway()]);
        // En el teléfono, bajo el total va lo de cada una.
        final wide = name == 'escritorio';
        expect(find.text('subió 12 %'), wide ? findsOneWidget : findsNothing);
        expect(find.text('bajó 7 %'), wide ? findsOneWidget : findsNothing);
        expect(find.textContaining('Hoy no tiene', findRichText: true),
            findsOneWidget);
        expect(find.text(r'≈ $6.188'), findsWidgets);
        expect(tester.takeException(), isNull);
        await captureFrame('costo-carro-$name-${brightness.name}');
        await tester.tap(find.text('Cadena de 9 v'));
        await tester.pumpAndSettle();
        expect(find.text('Cadena Andina 9 v, 116 eslabones'), findsOneWidget);
        expect(
            find.textContaining(r'$11.293 cada una  Su archivo · hoy',
                findRichText: true),
            findsOneWidget);
        expect(
            find.textContaining(r'$10.056 cada una  27 oct',
                findRichText: true),
            findsOneWidget);
        await captureFrame('costo-precio-$name-${brightness.name}');
      });
    }
  }

  testWidgets('la marca que dejó de traer se dice por su nombre',
      (tester) async {
    await pump(tester, list, left: 'Andina');
    expect(find.text('Distribuidora Norte ya no trae Andina'), findsOneWidget);
    expect(
        find.textContaining('hoy no tiene', findRichText: true), findsNothing);
    await captureFrame('costo-lista-ya-no-trae');
    await open(tester, tube);
    expect(find.textContaining('ya no trae Andina', findRichText: true),
        findsOneWidget);
    await captureFrame('costo-detalle-ya-no-trae');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, list,
        size: const Size(360, 1400), textScale: 1.3, left: 'Andina');
    expect(cutTexts(), everyElement('Cámara, cadena, marca…'));
    await captureFrame('costo-lista-ya-no-trae-telefono-letra-grande');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, cart,
        size: const Size(360, 1400),
        textScale: 1.3,
        decided: [anyway(left: 'Andina')],
        left: 'Andina');
    expect(find.textContaining('Ya no trae Andina', findRichText: true),
        findsOneWidget);
    expect(cutTexts(), isNot(contains(startsWith('Ya no trae'))));
    expect(tester.takeException(), isNull);
    await captureFrame('costo-carro-ya-no-trae-telefono-letra-grande');
  });

  testWidgets('lo que no tiene o ya debe no va solo en su pedido',
      (tester) async {
    await pump(tester, list);
    final order = c.orders.single;
    expect(
        [for (final line in order.lines) line.need.key], [chain, cable, tape]);
    expect(order.extras, isEmpty);
    // Pedírselo igual es un toque, y sacarlo lo deja como estaba.
    await tester.tap(find
        .bySemanticsLabel('Sumar 6 de Cámara 29, válvula francesa al pedido'));
    await tester.pumpAndSettle();
    expect(find.text('Distribuidora Norte hoy no tiene'), findsNothing);
    expect(c.orders.single.lines.map((line) => line.need.key), contains(tube));
    await tester
        .tap(find.bySemanticsLabel('Pedir 6 de Cámara 29, válvula francesa'));
    await tester.pumpAndSettle();
    expect(find.text('Distribuidora Norte hoy no tiene'), findsOneWidget);
    expect(shop.cart, isEmpty);
  });

  testWidgets('«No viene» cierra el pedido, vuelve a pedirse y se deshace',
      (tester) async {
    await pump(tester, list);
    await open(tester, pads);
    await tester.tap(find.text('No viene'));
    await tester.pumpAndSettle();
    expect(shop.commands.single, 'close pedido-8412');
    expect(find.text('Pedido cerrado · Distribuidora Norte'), findsOneWidget);
    expect(find.text('Llegó'), findsNothing);
    expect(c.orders.single.lines.map((line) => line.need.key), contains(pads));
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(shop.commands.last, 'reopen pedido-8412');
    expect(find.text('Llegó'), findsOneWidget);
    // El aviso se va solo: no tapa la lista hasta que alguien lo toque.
    await tester.tap(find.text('No viene'));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('si no se pudo cerrar, lo dice y sigue atrasado', (tester) async {
    await pump(tester, list);
    await open(tester, pads);
    shop.writeError = StateError('sin red');
    await tester.tap(find.text('No viene'));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('Llegó'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('«Llegó» abre lo que trae la caja', (tester) async {
    await pump(tester, list);
    await open(tester, pads);
    await tester.tap(find.text('Llegó'));
    await tester.pumpAndSettle();
    expect(find.text('Caja pedido-8412'), findsOneWidget);
    expect(shop.commands, isEmpty, reason: 'mirarla no la cierra');
  });

  testWidgets('lo que se escribió por chat y se atrasó sólo se puede soltar',
      (tester) async {
    await pump(tester, list);
    final need = shop.needs.firstWhere((need) => need['key'] == pads);
    need['asks'] = [
      {
        'id': 'ask-7',
        'quantity': 1,
        'asked_at': '2026-12-07T15:00:00Z',
        'supplier': 'Distribuidora Norte',
      },
    ];
    need['late'] = [
      {
        'order_id': 'ask-7',
        'units': 1,
        'supplier': 'Distribuidora Norte',
        'asked_on': '2026-12-07',
      },
    ];
    await c.load();
    await tester.pumpAndSettle();
    await open(tester, pads);
    expect(
        find.text('1 atrasada · Distribuidora Norte · 7 dic'), findsOneWidget);
    expect(find.text('Llegó'), findsNothing);
    await tester.tap(find.text('No viene'));
    await tester.pumpAndSettle();
    expect(shop.commands.single, 'cancel ask-7');
  });

  testWidgets('con letra grande y pantalla angosta nada se corta',
      (tester) async {
    await pump(tester, list, size: const Size(360, 1400), textScale: 1.3);
    expect(
        find.text('5 atrasadas · Distribuidora Norte · 7 dic'), findsOneWidget);
    // El ejemplo del buscador sí se puede cortar.
    const example = 'Cámara, cadena, marca…';
    expect(cutTexts(), everyElement(example));
    await open(tester, pads);
    expect(cutTexts(), everyElement(example));
    expect(tester.takeException(), isNull);
    await captureFrame('costo-lista-telefono-letra-grande');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, cart,
        size: const Size(360, 1400), textScale: 1.3, decided: [anyway()]);
    expect(cutTexts(), isNot(contains(startsWith('Hoy no tiene'))));
    expect(tester.takeException(), isNull);
    await captureFrame('costo-carro-telefono-letra-grande');
  });
}
