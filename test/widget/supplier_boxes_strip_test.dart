import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_service.dart';
import 'package:vinabike_erp/modules/purchases/widgets/supplier_boxes_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_supplier_box_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Las cajas sin ingresar, sobre la lista de compras.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  Future<List<String>> pump(
    WidgetTester tester,
    FakeSupplierBoxService service, {
    Size size = const Size(1180, 420),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: Scaffold(
          body: SingleChildScrollView(
            child: SupplierBoxesStrip(
              service: service,
              clock: () => DateTime.utc(2026, 12, 17, 15),
              onOpen: opened.add,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('cada una con cuándo llegó, cuánto trae y su botón',
      (tester) async {
    final opened = await pump(tester, FakeSupplierBoxService());
    expect(find.text('En el taller, sin ingresar'), findsOneWidget);
    expect(find.text('Caja de Repuestos Uno'), findsOneWidget);
    expect(find.text('llegó ayer · 3 productos'), findsOneWidget);
    expect(find.text('llegó el 1 de octubre'), findsOneWidget,
        reason: 'el correo no trajo el detalle');
    expect(find.text('\$43.316'), findsOneWidget);
    final buttons = find.text('Ingresar');
    expect(
        tester.getCenter(buttons.first).dx, tester.getCenter(buttons.last).dx);
    await tester.tap(buttons.first);
    expect(opened, [FakeSupplierBoxService.first]);
    await captureFrame('cajas-compras');
  });

  testWidgets('sin ninguna, o si no carga, no ocupa lugar', (tester) async {
    final service = FakeSupplierBoxService()..here = [];
    await pump(tester, service);
    expect(tester.getSize(find.byType(SupplierBoxesStrip)).height, 0);
    service.readFailure = StateError('sin red');
    await pump(tester, service);
    expect(tester.takeException(), isNull);
    expect(find.text('En el taller, sin ingresar'), findsNothing);
  });

  testWidgets('la que se ingresa sale sola', (tester) async {
    final service = FakeSupplierBoxService();
    await pump(tester, service);
    service.here = [service.here.last];
    SupplierBoxService.changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('Caja de Repuestos Uno'), findsNothing);
    expect(find.text('Ingresar'), findsOneWidget);
  });

  testWidgets('lo que viene en camino dice cuándo llega', (tester) async {
    final service = FakeSupplierBoxService()
      ..here = []
      ..coming = [
        SupplierBoxComing(
          id: 'atrasado',
          supplier: 'Comercial Dos',
          orderedAt: DateTime.utc(2026, 12, 1, 18),
          arrivesOn: DateTime.utc(2026, 12, 14),
          lateDays: 3,
        ),
        SupplierBoxComing(
          id: 'manana',
          supplier: 'Repuestos Uno',
          ref: 'P-7',
          orderedAt: DateTime.utc(2026, 12, 16, 18),
          arrivesOn: DateTime.utc(2026, 12, 18),
          total: 43316,
          lines: 3,
        ),
        SupplierBoxComing(
          id: 'en-linea',
          supplier: 'AliExpress',
          ref: 'AE131226',
          orderedAt: DateTime.utc(2026, 12, 13, 18),
          arrivesOn: DateTime.utc(2027, 1, 2),
          total: 287096,
          lines: 17,
          isOnline: true,
        ),
      ];
    final opened = await pump(tester, service);
    expect(find.text('En el taller, sin ingresar'), findsNothing);
    expect(find.text('En camino'), findsOneWidget);
    expect(find.text('AliExpress · AE131226'), findsOneWidget);
    expect(find.text('Atrasado 3 días · pedido el 1 de diciembre'),
        findsOneWidget);
    expect(
        find.text('Llega mañana · pedido ayer · 3 productos'), findsOneWidget);
    expect(
        find.text('Llega el 2 de enero de 2027 · pedido el 13 de diciembre · '
            '17 productos'),
        findsOneWidget);
    await captureFrame('cajas-compras-en-camino');
    await tester.tap(find.byKey(const ValueKey('box-see-en-linea')));
    expect(opened, ['en-linea']);
  });

  testWidgets('en el teléfono, con letra grande', (tester) async {
    await pump(tester, FakeSupplierBoxService(),
        size: const Size(360, 640), textScale: 1.5);
    expect(tester.takeException(), isNull);
    expect(find.text('llegó ayer · 3 productos · \$43.316'), findsOneWidget);
    await captureFrame('cajas-compras-tel');
  });

  testWidgets('en oscuro', (tester) async {
    await pump(tester, FakeSupplierBoxService(), brightness: Brightness.dark);
    await captureFrame('cajas-compras-oscuro');
  });
}
