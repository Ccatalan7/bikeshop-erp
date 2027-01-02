import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_buy.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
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

  /// Lo que se compra en AliExpress, con lo que cobra hoy. Todo inventado.
  Map<String, Object?> ali(String key, String label, int units,
      {int pack = 1,
      double price = 0,
      int have = 0,
      double perMonth = 4,
      bool known = true}) {
    final need = FakeStockNeedsService.need(key, label,
        suggest: units, have: have, perMonth: perMonth, state: 'none');
    need['buy'] = {
      ...need['buy']! as Map,
      'supplier_id': 'ali',
      'supplier': 'AliExpress',
      if (known)
        'ali': {
          'state': 'ok',
          'item_id': '10050000000${units}1',
          'sku_id': '12000000$units',
          'units': pack,
          'pack_cost': price,
          'shipping_cost': 0,
          'unit_cost': price / pack,
          'stock': 90,
        },
    };
    return need;
  }

  for (final (screen, size, brightness) in [
    ('computador', AgentTodayBar.desktop, Brightness.light),
    ('telefono', AgentTodayBar.phone, Brightness.dark),
  ]) {
    testWidgets('en AliExpress se compra de una vez, con su cupón: $screen',
        (tester) async {
      service.items = [
        buy(supplier: 'ali', name: 'AliExpress'),
        ...FakeAgentTodayService.defaultItems(),
      ];
      shop
        ..orderOffers = const []
        ..needs = [
          ali('maza', 'Maza trasera 32', 1, price: 40000, perMonth: 1),
          ali('disco', 'Disco de 160 mm', 4, pack: 2, price: 9000, have: 1),
          // Pidieron dos y el paquete trae cuatro.
          ali('pastillas', 'Pastillas B01', 2, pack: 4, price: 6000),
          ali('collerin', 'Collerín 28,6', 2, known: false),
        ]
        ..sale = {
          'starts_on': '2027-01-01',
          'ends_on': '2027-01-07',
          'off': 0.1,
          'open': true,
          'coupons': [
            {'code': 'INV5', 'off': 5000, 'over': 45000},
            {'code': 'INV12', 'off': 12000, 'over': 60000},
          ],
        };
      await bar.pump(tester, size: size, brightness: brightness);
      await open(tester, supplier: 'ali');
      // 40.000, dos pares a 9.000 y un paquete a 6.000, menos 5.000 y su IVA.
      expect(shown(tester), r'$58.050');
      expect(find.textContaining('3 cosas'), findsOneWidget);
      expect(find.text(r'Cupón INV5 de $5.950 hasta el 7 de enero'),
          findsOneWidget);
      expect(find.descendant(of: part('pastillas'), matching: find.text('4')),
          findsOneWidget);
      // Dos pares más llegan al cupón grande y salen menos que uno solo.
      expect(
          find.descendant(
              of: part('boost'),
              matching: find.text(r'2 más por $670 · el cupón pasa a $14.280')),
          findsOneWidget);
      expect(find.descendant(of: part('apart'), matching: find.text('1')),
          findsOneWidget);
      expect(
          find.descendant(
              of: part('apart'), matching: find.text('Collerín 28,6')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('pedir-aliexpress-$screen');

      await bar.tap(tester, part('boost'));
      expect(shown(tester), r'$58.720');
      expect(part('boost'), findsNothing);
      expect(shop.saves.single.quantity, 6);

      // Se abre su confirmación con todo adentro.
      await bar.tap(tester, action);
      final run = aliPurchaseRun(bar.workspaces.workspaces.last)!;
      expect(
          run.url.toString(),
          contains('multiProducts=1005000000011:120000001:1,'
              '1005000000041:120000004:3,1005000000021:120000002:1'));
      expect(run.left, 1);
      expect(find.text('Comprar en AliExpress'), findsOneWidget);

      // Pagada y registrada: lo que traía ya no falta.
      shop
        ..cart.clear()
        ..needs = [shop.needs.last];
      run.bought(AliRunState.done, orderId: 'compra', total: 58720);
      await tester.pumpAndSettle();
      expect(find.text('Comprado en AliExpress'), findsOneWidget);
      expect(find.text('Registrado en Compras'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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
