// Las pantallas de «El mesón». Cada una se compara con lo que decía cuando se
// escribió la guía, y de aquí salen sus imágenes: docs/guides/README.md.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/accounting/pages/cash_count_page.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_controller.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/shared/services/barcode_scanner_service.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/widgets/quick_sale_panel.dart';

import '../../support/fake_cash_count_service.dart';
import '../../support/frame_capture.dart';
import 'historia.dart';

/// La caja de las pruebas con los nombres de esta historia.
Map<String, Object?> _till() {
  var raw = jsonEncode(cashContextRaw());
  const names = {
    'Courier Prueba': 'Envíos del Sur',
    'Mayorista Prueba': 'Mayorista Norte',
    'BRUNO SINTETICO': 'AMPARO LILLO',
    'Camila Prueba': 'Leonor Paz',
    'FV-1"': 'FV-00917"',
  };
  names.forEach((from, to) => raw = raw.replaceAll(from, to));
  return jsonDecode(raw) as Map<String, Object?>;
}

void main() {
  setUpAll(prepareFrameCapture);

  group('vender', () {
    /// Venta Rápida, del ancho que tiene en la barra derecha.
    Future<void> open(WidgetTester tester) async {
      sizeTo(tester, const Size(400, 720));
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<InventoryService>(create: (_) => Shelf()),
          ChangeNotifierProvider<PaymentMethodService>(
              create: (_) => Methods()),
          ChangeNotifierProvider<SalesService>(create: (_) => Sales()),
          ChangeNotifierProvider<TenantService>(create: (_) => Shop()),
          ChangeNotifierProvider<BarcodeScannerService>(
              create: (_) => Scanner()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: const Scaffold(body: SafeArea(child: QuickSalePanel())),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'camara 29');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('se busca, se cobra y queda lista', (tester) async {
      await open(tester);
      await guide.screen(tester, 'v-buscar');
      await press(
          tester, find.text('Cámara 29 x 1.95/2.40, válvula de auto').first);
      await guide.screen(tester, 'v-carro');
      await press(tester, find.text('Cobrar').last);
      await press(tester, find.text('Efectivo'));
      final paid = find.byType(TextField).last;
      await tester.enterText(paid, '10000');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await guide.screen(tester, 'v-efectivo');
      await press(tester, find.text('Confirmar Pago'));
      expect(find.text('¡Venta completada!'), findsOneWidget);
    });

    testWidgets('con tarjeta el IVA se pone solo', (tester) async {
      await open(tester);
      await press(
          tester, find.text('Cámara 29 x 1.95/2.40, válvula de auto').first);
      await press(tester, find.text('Cobrar').last);
      await press(tester, find.text('Tarjeta de débito'));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await guide.screen(tester, 'v-tarjeta');
    });
  });

  group('contar la caja', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      RecordIdentities.resetForTest();
      FormDrafts.store = SharedPreferencesFormDraftStore();
      FormDrafts.currentUserId = () => 'persona-prueba';
    });
    tearDown(() => FormDrafts.currentUserId = () => null);

    Finder key(String value) => find.byKey(ValueKey(value));

    testWidgets('se cuenta, se explica y se guarda', (tester) async {
      sizeTo(tester, const Size(1200, 1000));
      DateTime closing() => DateTime.utc(2026, 12, 28, 21, 50);
      final service = FakeCashCountService(context: _till());
      final controller = CashCountController(service: service, clock: closing);
      addTearDown(controller.dispose);
      final router = GoRouter(initialLocation: '/', routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
                onPressed: () => context.push(CashCountPage.route),
                child: const Text('Caja')),
          ),
        ),
        GoRoute(
          path: CashCountPage.route,
          builder: (context, _) => CashCountPage(
              controller: controller,
              includeWorkspaceShell: false,
              clock: closing),
        ),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        theme: lightTheme,
      ));
      await tester.tap(find.text('Caja'));
      await tester.pumpAndSettle();
      for (final (piece, many) in const [(20000, 3), (100, 1)]) {
        await tester.enterText(key('cash-piece-$piece'), '$many');
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await guide.screen(tester, 'k-contar');
      await tester.ensureVisible(key('cash-done'));
      await tester.pumpAndSettle();
      await tester.tap(key('cash-done'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      await guide.screen(tester, 'k-falta');
    });
  });
}
