import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/inventory/models/inventory_models.dart';
import 'package:vinabike_erp/modules/inventory/models/stock_adjustment.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_needs_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_stock_needs_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

class _Messaging extends MessagingService {
  @override
  Future<String?> getSupplierPrimaryContactGreeting(String supplierId) async =>
      'Ana';
}

class _Inventory extends InventoryService {
  _Inventory(super.db, super.tenantService);

  int stock = 0;
  final adjustments = <String>[];

  @override
  Future<Product?> getProductById(String id) async => Product(
        id: id,
        tenantId: 'taller',
        name: 'Producto',
        sku: id,
        price: 1,
        cost: 1,
        inventoryQty: stock,
        isActive: true,
      );

  @override
  Future<StockAdjustmentDetail> applyStockAdjustment({
    required String productId,
    required int quantity,
    required String type,
    required String reasonType,
    String? note,
    DateTime? effectiveAt,
    String? adjustmentOrigin,
  }) async {
    adjustments.add('$type $quantity $productId $reasonType');
    return StockAdjustmentDetail.fromJson({
      'id': 'a1',
      'product_id': productId,
      'product_name': 'Producto',
      'adjustment_type': 'count_gain',
      'reference_number': 'AJ-1',
      'quantity': quantity,
      'stock_before': stock,
      'stock_after': stock + quantity,
      'reason': 'Conteo',
      'adjustment_date': '2026-12-16T13:32:00Z',
      'created_at': '2026-12-16T13:32:00Z',
    });
  }
}

/// Compras › Lo que no puede faltar.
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

  late FakeStockNeedsService service;
  late StockNeedsController controller;
  late ChatProvider chats;
  late RightToolbarService toolbar;
  late _Inventory inventory;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 1000),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = FakeStockNeedsService();
    controller = StockNeedsController(service: service);
    chats = ChatProvider();
    toolbar = RightToolbarService();
    inventory = _Inventory(DatabaseService(), TenantService());
    addTearDown(controller.dispose);
    addTearDown(chats.dispose);
    addTearDown(toolbar.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<InventoryService>.value(value: inventory),
          Provider<MessagingService>.value(value: _Messaging()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: StockNeedsPage(
              controller: controller,
              includeWorkspaceShell: false,
              clock: () => DateTime.utc(2026, 12, 16, 13, 32),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String key) => find.byKey(ValueKey('stock-need-$key'));

  /// La cifra de la columna no dice «neto»; quien la oye sí lo escucha.
  Finder read(String money) => find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == money);

  Future<void> open(WidgetTester tester, String key) async {
    await tester.ensureVisible(row(key));
    await tester.tapAt(tester.getTopLeft(row(key)) + const Offset(30, 20));
    await tester.pumpAndSettle();
  }

  testWidgets('lo que falta va primero y el pedido ya viene armado',
      (tester) async {
    await pump(tester);
    expect(find.text('Falta'), findsOneWidget);
    expect(find.text('Justo'), findsOneWidget);
    expect(find.text('Por mirar'), findsOneWidget);
    expect(
      tester.getTopLeft(row('camara:27.5:auto')).dy,
      lessThan(tester.getTopLeft(row('cadena:6-8')).dy),
    );
    // Lo que está bien queda cerrado, con su cuenta.
    expect(row('camara:29:auto'), findsNothing);
    await tester.tap(find.text('Bien'));
    await tester.pumpAndSettle();
    expect(row('camara:29:auto'), findsOneWidget);

    expect(find.text('Distribuidora Norte'), findsOneWidget);
    // Cada proveedor, neto; el total, lo que se paga, como en el presupuesto.
    expect(find.text('\$34.510 con IVA', findRichText: true), findsOneWidget);
    expect(find.text('\$27.500 neto', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el número de la tabla y el del pedido son el mismo',
      (tester) async {
    await pump(tester);
    await tester.tap(
        find.bySemanticsLabel('Sumar 6 de Cadena de 6 a 8 v al pedido').first);
    await tester.pumpAndSettle();
    expect(find.text('\$46.700 neto', findRichText: true), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Más: Cadena de 6 a 8 v').first);
    await tester.pumpAndSettle();
    expect(
        find.bySemanticsLabel('Pedir 7 de Cadena de 6 a 8 v'), findsOneWidget);
  });

  testWidgets('al que no cobra IVA aparte se le paga lo que dice',
      (tester) async {
    await pump(tester, size: const Size(960, 900));
    // 29.000 netos, todo con IVA.
    expect(find.text('\$34.510'), findsOneWidget);
    for (final entry in [
      service.needs.first['buy']! as Map<String, Object?>,
      (service.needs.first['products']! as List).first as Map<String, Object?>,
    ]) {
      entry
        ..['supplier_id'] = 'ali'
        ..['supplier'] = 'AliExpress';
    }
    await controller.load();
    await tester.pumpAndSettle();
    // 20.000 de AliExpress y 9.000 netos de los demás.
    expect(find.text('\$30.710'), findsOneWidget);
    await open(tester, 'camara:27.5:auto');
    expect(find.text('AliExpress · 27 oct'), findsOneWidget);
    expect(read('\$2.500'), findsOneWidget);
    await tester.tap(find.text('Ver el pedido'));
    await tester.pumpAndSettle();
    expect(find.text('\$20.000', findRichText: true), findsWidgets);
    expect(find.text('\$20.000 neto', findRichText: true), findsNothing);
    expect(find.text('\$7.500 neto', findRichText: true), findsOneWidget);
  });

  testWidgets('tocar una la abre con lo que sirve para lo mismo',
      (tester) async {
    await pump(tester);
    await open(tester, 'camara:27.5:auto');
    expect(find.text('Sirven para lo mismo'), findsOneWidget);
    expect(find.text('Cámara Dos 27.5 × 1.95/2.25'), findsOneWidget);
    expect(find.text('Tienda de afuera · 3 jun 2025'), findsOneWidget);
    // De hace más de un año: hay que confirmarlo.
    expect(read('\$2.100 neto, por confirmar'), findsOneWidget);
    expect(find.text('≈ \$2.100'), findsOneWidget);
    expect(find.text('Se pide'), findsOneWidget);
    // La que nunca se compró no tiene a quién pedírsela.
    expect(find.text('Pedir éste'), findsOneWidget);
    await tester.tap(find.text('Pedir éste'));
    await tester.pumpAndSettle();
    expect(controller.buyOf(controller.needs!.first)!.productId, 'otra');

    await tester.tap(find.text('A pedido'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'decide camara:27.5:auto order null');
    // De vuelta manda el cálculo, no un «siempre» puesto a mano.
    await tester.tap(find.text('Se repone'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'decide camara:27.5:auto null null');
  });

  testWidgets('lo pedido se ve y se puede sacar si no viene', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Bien'));
    await tester.pumpAndSettle();
    await open(tester, 'neumatico:26:mtb:economico');
    expect(
        find.text('2 pedidas · Distribuidora Norte · 15 dic'), findsOneWidget);
    expect(find.text('Para salir del apuro'), findsOneWidget);
    await tester.ensureVisible(find.text('No viene'));
    await tester.tap(find.text('No viene'));
    await tester.pumpAndSettle();
    expect(service.commands.single, 'cancel ask-1');
    expect(find.text('No viene'), findsNothing);
  });

  testWidgets('«Escribirle el pedido» lo deja en su chat, sin enviarlo',
      (tester) async {
    await pump(tester);
    expect(find.text('Escribirle el pedido'), findsOneWidget,
        reason: 'el proveedor sin chat sólo ofrece «Ya lo pedí»');
    await tester.tap(find.text('Escribirle el pedido'));
    await tester.pumpAndSettle();
    expect(service.commands.single,
        'ask norte p-camara:27.5:auto×8 p-camara:29:francesa×3 chat-norte');
    final draft = chats.getConversationDraft('chat-norte')!;
    expect(draft.title, 'Pedido a Distribuidora Norte');
    expect(draft.body, startsWith('Hola Ana, '));
    expect(toolbar.activeTool, ToolbarTool.supplierMessages);

    // Al salir el mensaje, la lista vuelve a leerse.
    final loads = service.loads;
    service.arrive({'p-camara:27.5:auto': 8, 'p-camara:29:francesa': 3});
    chats.clearConversationDraft('chat-norte');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(service.loads, greaterThan(loads));
    expect(find.text('Escribirle el pedido'), findsNothing);
  });

  testWidgets('lo que quedó debiendo se ve en su pedido y sale escrito',
      (tester) async {
    final before = SupplierDuesService.shared;
    SupplierDuesService.shared = SupplierDuesService(
      gateway: FakeSupplierDuesGateway([
        dueMoney('plata'),
        duePiece('biela', 'Biela izquierda'),
        duePiece('otra', 'Cadena', supplier: 'otro-proveedor'),
      ]),
    );
    addTearDown(() => SupplierDuesService.shared = before);
    await pump(tester);
    final owed = find.byKey(const ValueKey('stock-order-owed-norte'));
    expect(find.descendant(of: owed, matching: find.text('Nos debe')),
        findsOneWidget);
    expect(find.text('\$6.000 a favor'), findsOneWidget);
    expect(find.text('1 biela izquierda'), findsOneWidget);
    expect(find.text('1 cadena'), findsNothing, reason: 'es de otro');
    // No suma ni resta en el pedido: el proveedor dice cómo lo descuenta.
    expect(find.text('\$27.500 neto', findRichText: true), findsOneWidget);
    await captureFrame('pedido-debe');
    final write = find.text('Escribirle el pedido').first;
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(
        chats.getConversationDraft('chat-norte')!.body,
        contains('Quedaron de antes \$6.000 a favor (factura 9001) y 1 biela '
            'izquierda que faltó en la factura 9002'));
  });

  testWidgets('«Ya lo pedí» lo anota y se puede deshacer', (tester) async {
    await pump(tester);
    await tester.ensureVisible(find.text('Ya lo pedí').last);
    await tester.tap(find.text('Ya lo pedí').last);
    await tester.pumpAndSettle();
    expect(
        service.commands.single, 'ask afuera p-adaptador-valvula×5 sin chat');
    expect(find.text('Tienda de afuera'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'cancel nuevo-p-adaptador-valvula');
  });

  testWidgets('un insumo se marca mirando el estante', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Nada: Piola de freno'));
    await tester.pumpAndSettle();
    expect(service.commands.single, 'check piola:freno none');
  });

  testWidgets('contar guarda la diferencia contra el stock de ahora',
      (tester) async {
    await pump(tester);
    await open(tester, 'camara:29:francesa');
    // La lista decía dos; recién se vendió una.
    inventory.stock = 1;
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    expect(find.text('ERP 2'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('stock-count-field')), '4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(inventory.adjustments, ['IN 3 p-camara:29:francesa count']);
    expect(find.byKey(const ValueKey('stock-count-field')), findsNothing);
  });

  testWidgets('buscar mira en toda la lista, también en lo cerrado',
      (tester) async {
    await pump(tester);
    await tester.enterText(
        find.byKey(const ValueKey('stock-needs-search')), 'cadena');
    await tester.pumpAndSettle();
    expect(row('cadena:6-8'), findsOneWidget);
    expect(row('cadena:12'), findsOneWidget);
    expect(row('camara:27.5:auto'), findsNothing);
    await tester.enterText(
        find.byKey(const ValueKey('stock-needs-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Sin resultados'), findsOneWidget);
  });

  testWidgets('si no carga se puede repetir', (tester) async {
    await pump(tester);
    service.loadError = StateError('sin red');
    await controller.load();
    await tester.pumpAndSettle();
    expect(find.text('No se actualizó'), findsOneWidget);
    expect(row('camara:27.5:auto'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('No se actualizó'), findsNothing);
  });

  for (final (name, size, brightness, scale) in [
    ('escritorio', const Size(1280, 1000), Brightness.light, 1.0),
    ('escritorio angosto', const Size(960, 900), Brightness.dark, 1.0),
    ('tableta', const Size(800, 1100), Brightness.light, 1.0),
    ('teléfono', const Size(390, 844), Brightness.dark, 1.0),
    ('teléfono con letra grande', const Size(390, 844), Brightness.light, 1.5),
  ]) {
    testWidgets('en $name nada se corta', (tester) async {
      await pump(tester, size: size, brightness: brightness, textScale: scale);
      expect(tester.takeException(), isNull);
      await open(tester, 'camara:27.5:auto');
      expect(tester.takeException(), isNull);
      if (size.width < 1120) {
        // El pedido ocupa la página y «Lista» vuelve.
        await tester.tap(find.text('Ver el pedido'));
        await tester.pumpAndSettle();
        expect(find.text('Distribuidora Norte'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Lista'));
        await tester.pumpAndSettle();
        expect(find.text('Ver el pedido'), findsOneWidget);
      }
    });
  }
}
