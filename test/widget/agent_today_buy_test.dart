import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_buy.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_cash_ahead_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «Pedir a un proveedor» en la barra real: cuánto es, si cabe en el mes, cada
/// cosa con su cantidad y el pedido escrito en su chat, sin mandarlo.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeStockNeedsService shop;
  late FakeCashAheadService cash;
  late AgentTodayBar bar;

  Map<String, Object?> buy({
    String supplier = 'norte',
    String name = 'Distribuidora Norte',
  }) =>
      {
        'key': 'stock:buy:$supplier:2026-W53',
        'kind': 'stock_buy',
        'group': 'first',
        'count': 2,
        'net': 27500,
        'payable': 32725,
        'needs': const <Object?>[],
        'turn': {
          'supplier_id': supplier,
          'supplier': name,
          'gone': 1,
          'units': 11,
          'days': 46,
          'every_days': 45,
          'last_on': '2026-11-13',
        },
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [buy(), ...FakeAgentTodayService.defaultItems()])
      ..isOwner = true;
    shop = FakeStockNeedsService()
      ..orderOffers = [
        FakeStockNeedsService.offer(
            'adaptador-valvula', 'ADAPTADOR DE VALVULA ANDINA'),
      ];
    cash = FakeCashAheadService();
    openBuyNeeds = () => StockNeedsController(
        service: shop, parts: JobPartsService(gateway: FakeJobPartsGateway()));
    buyMonthService = cash;
    SupplierDuesService.shared = SupplierDuesService(
        gateway: FakeSupplierDuesGateway([dueMoney('plata')]));
    bar = AgentTodayBar(service);
  });

  tearDown(() {
    openBuyNeeds = StockNeedsController.new;
    buyMonthService = null;
    SupplierDuesService.shared = SupplierDuesService();
  });

  final action = AgentTodayBar.action;
  final amount = find.byKey(const ValueKey('agent-today-buy-amount'));
  Finder part(String name) => find.byKey(ValueKey('agent-today-buy-$name'));
  String shown(WidgetTester tester) =>
      tester.widget<Text>(amount).textSpan!.toPlainText();

  /// Pedir es del taller: quien lleva el negocio abre primero su línea, y ahí se
  /// toca la fila.
  Future<void> open(WidgetTester tester, {String supplier = 'norte'}) async {
    final key = 'stock:buy:$supplier:2026-W53';
    if (AgentTodayBar.run(key).evaluate().isNotEmpty) {
      return bar.tap(tester, AgentTodayBar.run(key));
    }
    final row = find.byKey(ValueKey('agent-today-$key'));
    if (row.evaluate().isEmpty) {
      await bar.tap(tester, find.byKey(const ValueKey('agent-today-rest')));
    }
    await bar.tap(tester, row);
  }

  /// El chat ocupa la barra: al volver, la ficha se monta de nuevo.
  Future<void> comeBack(WidgetTester tester) async {
    bar.toolbar.close();
    await tester.pumpAndSettle();
    expect(find.byType(AgentTodayBuy), findsNothing);
    bar.toolbar.openTool(ToolbarTool.aiAssistant);
    await bar.unfold(tester);
  }

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la fila al pedido escrito: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await bar.pump(tester, size: size, brightness: brightness);
        await open(tester);
        expect(find.text('Pedir a'), findsOneWidget);
        // 8 × 2.500 y 3 × 2.500, con IVA.
        expect(shown(tester), r'$32.725  con IVA');
        expect(find.textContaining('Cabe', findRichText: true), findsOneWidget);
        expect(find.text('No queda · salen 4 al mes'), findsOneWidget);
        await captureFrame('pedir-1-ficha-$name');
        expect(tester.takeException(), isNull);

        // Tocarla la abre, y la cantidad se cambia ahí mismo.
        await bar.tap(tester, find.text('Cámara 27.5, válvula auto'));
        await captureFrame('pedir-2-cantidad-$name');
        expect(tester.takeException(), isNull);
        await bar.tap(tester, find.byIcon(Icons.add).first);
        expect(shown(tester), r'$35.700  con IVA');

        await bar.tap(tester, part('more'));
        expect(find.text('Adaptador de válvula'), findsOneWidget);
        await captureFrame('pedir-3-sumar-$name');
        expect(tester.takeException(), isNull);

        await bar.tap(tester, action);
        expect(bar.toolbar.chats, ['chat-norte proveedor']);
        final draft = bar.chats.getConversationDraft('chat-norte')!;
        expect(draft.body, startsWith('Hola Alex'));
        expect(draft.body, contains('9 × '));
        expect(draft.body, contains(r'$6.000 a favor'));
        expect(draft.subtitle, 'Sin enviar');
        expect(shop.commands.single, startsWith('ask norte'));

        await comeBack(tester);
        expect(find.text('Escrito en su chat'), findsOneWidget);
        expect(find.text('Abrir su chat'), findsOneWidget);
        await captureFrame('pedir-4-escrito-$name');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('cuando sale por su chat, queda pedido y se sigue',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    await bar.tap(tester, action);
    // La base lo ve salir: ya no falta, viene.
    shop
      ..cart.clear()
      ..needs = [
        for (final need in FakeStockNeedsService.defaultNeeds())
          if ((need['buy']! as Map)['supplier_id'] == 'norte')
            {...need, 'suggest': 0, 'topup': 0}
          else
            need,
      ];
    service.items.removeWhere((row) => row['kind'] == 'stock_buy');
    await comeBack(tester);
    expect(find.text('Pedido a Distribuidora Norte'), findsOneWidget);
    expect(find.text('Enviado por su chat'), findsOneWidget);
    expect(find.textContaining('Siguiente: '), findsOneWidget);
  });

  testWidgets('pedido por otro lado: «Ya lo pedí», y se deshace',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    await bar.tap(tester, AgentTodayBar.more);
    await captureFrame('pedir-opciones');
    await bar.tap(tester, part('ordered'));
    expect(shop.commands.single, startsWith('ask norte'));
    expect(shop.commands.single, isNot(contains('chat-norte')));
    expect(find.text('Pedido a Distribuidora Norte'), findsOneWidget);
    expect(bar.toolbar.chats, isEmpty);
    await bar.tap(tester, find.text('Deshacer'));
    expect(shop.commands.last, startsWith('cancel'));
    expect(find.text('Escribirle el pedido'), findsOneWidget);
  });

  testWidgets('sin chat se compra en su carro', (tester) async {
    service.items = [
      buy(supplier: 'afuera', name: 'Tienda de afuera'),
      ...FakeAgentTodayService.defaultItems(),
    ];
    await bar.pump(tester);
    await open(tester, supplier: 'afuera');
    expect(find.text('Escribirle el pedido'), findsNothing);
    await bar.tap(tester, action);
    expect(bar.workspaces.opened, ['/purchases/cart/afuera']);
  });

  testWidgets('sumar algo que ese proveedor también vende cambia el total',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    await bar.tap(tester, part('more'));
    await bar.tap(tester, part('offer-adaptador-valvula'));
    // 5 × 350 más, con IVA.
    expect(shown(tester), r'$34.808  con IVA');
    expect(find.text('Sale del pedido a Tienda de afuera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quien no ve el presupuesto pide igual', (tester) async {
    cash.loadFailure = StateError('sin permiso');
    await bar.pump(tester);
    await open(tester);
    expect(find.textContaining('Cabe', findRichText: true), findsNothing);
    expect(find.text('Escribirle el pedido'), findsOneWidget);
  });

  testWidgets('lo que ya estaba preparado para ese chat no se pierde',
      (tester) async {
    await bar.pump(tester);
    bar.chats.setConversationDraft('chat-norte', 'Alex, te llamo a las 5');
    await open(tester);
    await bar.tap(tester, action);
    final body = bar.chats.getConversationDraft('chat-norte')!.body;
    expect(body, startsWith('Alex, te llamo a las 5\n\nHola Alex'));
  });

  testWidgets('si no carga, se dice y se reintenta', (tester) async {
    shop.loadError = StateError('sin red');
    await bar.pump(tester);
    await open(tester);
    expect(find.text('No cargó el pedido'), findsOneWidget);
    expect(shown(tester), startsWith(r'$32.725'), reason: 'lo de la fila');
    shop.loadError = null;
    await bar.tap(tester, find.text('Reintentar'));
    expect(find.text('No cargó el pedido'), findsNothing);
    expect(find.text('Escribirle el pedido'), findsOneWidget);
  });

  testWidgets('si no se guardó, sigue por hacer y se dice sobre el botón',
      (tester) async {
    await bar.pump(tester);
    await open(tester);
    shop.writeError = StateError('sin red');
    await bar.tap(tester, action);
    expect(find.text('No se pudo preparar'), findsOneWidget);
    expect(bar.toolbar.chats, isEmpty);
    expect(find.text('Escribirle el pedido'), findsOneWidget);
  });

  testWidgets('en un teléfono chico con letra grande nada se corta',
      (tester) async {
    await bar.pump(tester,
        size: const Size(360, 760),
        textScale: 1.35,
        brightness: Brightness.dark);
    await open(tester);
    await bar.tap(tester, find.text('Cámara 27.5, válvula auto'));
    expect(tester.takeException(), isNull);
    await captureFrame('pedir-letra-grande');
    await bar.tap(tester, part('more'));
    expect(tester.takeException(), isNull);
  });
}
