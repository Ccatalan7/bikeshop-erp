// Las pantallas de «Comprar y recibir». Cada una se compara con lo que decía
// cuando se escribió la guía, y de aquí salen sus imágenes:
// docs/guides/README.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_buy.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/modules/purchases/widgets/supplier_boxes_strip.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/right_toolbar.dart';

import '../../support/agent_today_bar.dart';
import '../../support/fake_agent_today_service.dart';
import '../../support/fake_cash_ahead_service.dart';
import '../../support/fake_job_parts_gateway.dart';
import '../../support/fake_stock_needs_service.dart';
import '../../support/fake_supplier_dues_gateway.dart';
import '../../support/guide_chats.dart';
import 'historia.dart';

void main() {
  setUpAll(prepare);

  setUp(() => SharedPreferences.setMockInitialValues(
      {'right_toolbar_blur_enabled': false}));

  const size = Size(1280, 780);
  final bar = find.byType(RightToolbar);

  void owes(List<Map<String, Object?>> dues,
      {List<Map<String, Object?>> quotes = const []}) {
    SupplierDuesService.shared = SupplierDuesService(
        gateway: FakeSupplierDuesGateway(dues, quotes: quotes));
    addTearDown(() => SupplierDuesService.shared = SupplierDuesService());
  }

  Future<AgentTodayBar> today(
    WidgetTester tester,
    List<Map<String, Object?>> items, {
    Chats? chats,
  }) async {
    final service = FakeAgentTodayService(items: items)
      ..byWeight = true
      ..hours = (
        hoursAgo(3).toIso8601String(),
        todayAt(19, 0).toIso8601String(),
      );
    final host = AgentTodayBar(service,
        providers: chats == null ? const [] : supplierProviders(chats));
    await host.pump(tester, size: size);
    return host;
  }

  group('el pedido', () {
    setUp(() {
      openBuyNeeds = () => StockNeedsController(
          service: FakeStockNeedsService(needs: needs()),
          parts: JobPartsService(gateway: FakeJobPartsGateway()));
      buyMonthService = FakeCashAheadService();
    });
    tearDown(() {
      openBuyNeeds = StockNeedsController.new;
      buyMonthService = null;
    });

    testWidgets('de la fila de «Hoy» al chat del proveedor',
        skip: tooLateForToday, (tester) async {
      owes(const []);
      final chats = Chats([talk()]);
      addTearDown(chats.dispose);
      final host = await today(tester, [buyRow(), pickupRow()], chats: chats);
      await guide.screen(tester, 'h-pedir', of: bar);

      await host.tap(tester, find.byKey(const ValueKey('agent-today-$buyKey')));
      await guide.screen(tester, 'p-ficha', of: bar);
      await host.tap(tester, find.text(tube27));
      await guide.screen(tester, 'p-cantidad', of: bar);
      await host.tap(tester, find.text(tube27));

      await tester.tap(AgentTodayBar.action);
      await settle(tester);
      expect(host.toolbar.chats, ['$chat proveedor']);
      host.toolbar.openTool(ToolbarTool.supplierMessages);
      await settle(tester);
      await tester.tap(find.text(supplier).first);
      await settle(tester);
      await guide.screen(tester, 'p-escrito', of: bar);
    });
  });

  /// El chat del proveedor en la barra derecha.
  Future<void> openChat(WidgetTester tester, Talk talk) async {
    final chats = Chats([talk]);
    addTearDown(chats.dispose);
    final host = await today(tester, const [], chats: chats);
    host.toolbar.openTool(ToolbarTool.supplierMessages);
    await settle(tester);
    await tester.tap(find.text(supplier).first);
    await settle(tester);
  }

  testWidgets('lo que contestó, al lado de lo que se pidió', (tester) async {
    owes(const [], quotes: [quote()]);
    await openChat(tester, talk(quoted: true));
    await tester.tap(find.byKey(const ValueKey('supplier-quote-toggle')));
    await settle(tester);
    await guide.screen(tester, 'q-contesto', of: bar);
  });

  testWidgets('lo que faltó en la caja queda arriba de su chat',
      skip: tooLateForToday, (tester) async {
    owes([duePiece('camara', tube29, invoice: '7741')]);
    await openChat(tester, talk(arrived: true));
    await guide.screen(tester, 'd-debe', of: bar);
  });

  testWidgets('la caja que llegó sale en «Hoy»', skip: tooLateForToday,
      (tester) async {
    await today(tester, [arrivedRow(), pickupRow()]);
    await guide.screen(tester, 'h-llego', of: bar);
  });

  ThemeData theme() => AppTheme.resolve(
      preset: AppearancePresets.vinabike, brightness: Brightness.light);

  testWidgets('en Compras se ve lo que llegó y lo que viene', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 420)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 14),
          child: SupplierBoxesStrip(
              service: Boxes(), clock: () => boxNow, onOpen: (_) {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await guide.screen(tester, 'c-camino',
        of: find.byType(Scaffold), height: 290);
  });
}
