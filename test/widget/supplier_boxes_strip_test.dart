import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
              onEnter: (box) => opened.add(box.id),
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
    final service = FakeSupplierBoxService()..waiting = [];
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
    service.waiting = [service.waiting.last];
    SupplierBoxService.changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('Caja de Repuestos Uno'), findsNothing);
    expect(find.text('Ingresar'), findsOneWidget);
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
