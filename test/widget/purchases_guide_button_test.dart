// Dónde se abre «Comprar y recibir»: en Compras, en lo que falta y en la caja
// que se ingresa. Sin enlace no está en ninguna parte.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_needs_page.dart';
import 'package:vinabike_erp/modules/purchases/pages/supplier_box_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_needs_view.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/guides/app_guide.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../guides/comprar_y_recibir/historia.dart' show Boxes, boxNow, needs;
import '../support/fake_stock_needs_service.dart';
import '../support/fake_supplier_box_service.dart';
import '../support/frame_capture.dart';
import '../support/purchase_shop.dart';
import '../support/real_fonts.dart';

void main() {
  setUpAll(() async {
    // Con letra de verdad, que es la que decide si el botón cabe.
    await loadRealFonts();
    await prepareFrameCapture();
    await loadPurchaseShopLetters();
    await preparePurchaseShop();
  });
  tearDown(() => AppGuideService.shared.debugSet(const {}));

  final button = find.byKey(const ValueKey('guide-purchases'));

  /// Primero sin enlace, y después con él.
  Future<void> appears(WidgetTester tester, String where) async {
    expect(button, findsNothing, reason: '$where, sin enlace');
    AppGuideService.shared
        .debugSet({AppGuide.purchases: Uri.parse('https://example.com/c')});
    await tester.pump();
    expect(button, findsOneWidget, reason: where);
    expect(tester.takeException(), isNull);
    await captureFrame('boton-$where');
    await closePurchaseShop(tester);
  }

  Widget app(Widget home) => MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => NavigationService()),
          ChangeNotifierProvider(
              create: (_) => WorkspaceManager(sessionIdentity: 'guia-boton')),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider(create: (_) => RightToolbarService()),
          ChangeNotifierProvider(create: (_) => ChatProvider()),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.vinabike, brightness: Brightness.light),
          routerConfig: GoRouter(
              routes: [GoRoute(path: '/', builder: (context, state) => home)]),
        ),
      );

  testWidgets('en el panel «Compras» de la barra derecha', (tester) async {
    tester.view
      ..physicalSize = const Size(420, 820)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller =
        StockNeedsController(service: FakeStockNeedsService(needs: needs()));
    addTearDown(controller.dispose);
    final search = TextEditingController();
    addTearDown(search.dispose);
    await tester.pumpWidget(app(Scaffold(
        body: StockNeedsView(
            controller: controller, search: search, showsTitle: false))));
    await tester.pumpAndSettle();
    await appears(tester, 'panel-de-compras');
  });

  for (final (device, size) in const [
    ('computador', Size(1440, 900)),
    ('telefono', Size(384, 820)),
  ]) {
    group('en el $device', () {
      for (final before in const [true, false]) {
        final name = 'compras-${before ? 'de-siempre' : 'nueva'}-$device';
        testWidgets(name, (tester) async {
          await openPurchaseShop(tester, '/purchases',
              size: size, asBefore: before);
          await appears(tester, name);
        });
      }

      testWidgets('lo que falta', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = StockNeedsController(
            service: FakeStockNeedsService(needs: needs()));
        addTearDown(controller.dispose);
        await tester.pumpWidget(app(StockNeedsPage(
          controller: controller,
          includeWorkspaceShell: device == 'telefono',
        )));
        await tester.pumpAndSettle();
        await appears(tester, 'lo-que-falta-$device');
      });

      testWidgets('la caja', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller =
            SupplierBoxController(service: Boxes(), clock: () => boxNow);
        addTearDown(controller.dispose);
        await tester.pumpWidget(app(SupplierBoxPage(
          orderId: FakeSupplierBoxService.first,
          controller: controller,
          includeWorkspaceShell: device == 'telefono',
        )));
        await tester.pumpAndSettle();
        await appears(tester, 'la-caja-$device');
      });
    });
  }
}
