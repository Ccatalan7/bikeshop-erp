import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/widgets/supplier_dues_strip.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_supplier_dues_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Lo que nos debe un proveedor, arriba de su chat.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeSupplierDuesGateway gateway;
  late SupplierDuesService service;
  List<SupplierDue>? reminded;

  setUp(() {
    gateway = FakeSupplierDuesGateway([
      dueMoney('plata', lacks: true),
      duePiece('biela', 'Biela izquierda'),
    ]);
    service = SupplierDuesService(gateway: gateway);
    reminded = null;
  });
  tearDown(() => service.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(420, 760),
    bool compact = false,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    String supplier = 'norte',
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            SupplierDuesStrip(
              supplierId: supplier,
              compact: compact,
              service: service,
              now: DateTime.utc(2026, 12, 28, 18),
              onRemind: (dues) => reminded = dues,
            ),
            const Expanded(child: Center(child: Text('Mensajes'))),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final toggle = find.byKey(const ValueKey('supplier-dues-toggle'));

  testWidgets('dice cuánto debe y deja escrito el recordatorio',
      (tester) async {
    await pump(tester);
    expect(find.text('Nos debe'), findsOneWidget);
    expect(find.text('\$6.000 · biela izquierda'), findsOneWidget);
    expect(find.text('Se descontó'), findsNothing);
    await captureFrame('deuda-cerrada');
    await tester.tap(find.text('Recordárselo'));
    expect([for (final due in reminded!) due.id], ['plata', 'biela']);
  });

  testWidgets('el detalle dice de qué factura es y con qué palabras',
      (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('\$6.000 a favor'), findsOneWidget);
    expect(find.text('Factura 9001 · 1 dic'), findsOneWidget);
    expect(find.text('Falta su nota de crédito'), findsOneWidget);
    expect(find.text('«te quedan \$6.000 a favor»'), findsOneWidget);
    expect(find.text('Factura 9002 · 5 dic'), findsOneWidget);
    // Los dos botones de la izquierda miden lo mismo.
    expect(
        tester
            .getSize(find.byKey(const ValueKey('supplier-due-main-plata')))
            .width,
        tester
            .getSize(find.byKey(const ValueKey('supplier-due-main-biela')))
            .width);
    await captureFrame('deuda-abierta');
  });

  testWidgets('se dice en qué quedó, y se deshace', (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('supplier-due-main-biela')));
    await tester.pumpAndSettle();
    expect(gateway.ended, ['biela arrived']);
    expect(find.text('1 biela izquierda · llegó'), findsOneWidget);
    expect(find.text('\$6.000'), findsOneWidget, reason: 'queda la plata');
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(gateway.ended.last, 'biela open');
    expect(find.text('\$6.000 · biela izquierda'), findsOneWidget);
  });

  testWidgets('lo que no se guardó sigue ahí y se dice', (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    gateway.failure = StateError('sin red');
    await tester.tap(find.byKey(const ValueKey('supplier-due-drop-plata')));
    await tester.pumpAndSettle();
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('\$6.000 a favor'), findsOneWidget);
  });

  testWidgets('la plata la cierra quien lleva la contabilidad', (tester) async {
    gateway.money = false;
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('supplier-due-main-plata')), findsNothing);
    expect(
        find.byKey(const ValueKey('supplier-due-main-biela')), findsOneWidget);
  });

  testWidgets('sin deudas no ocupa lugar', (tester) async {
    await pump(tester, supplier: 'otro');
    expect(find.byKey(const ValueKey('supplier-dues-strip')), findsNothing);
    expect(tester.getTopLeft(find.byType(Expanded).last).dy, 0);
  });

  testWidgets('en el teléfono se toca con el dedo, también con letra grande',
      (tester) async {
    await pump(tester,
        size: const Size(384, 780), compact: true, brightness: Brightness.dark);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    for (final key in ['supplier-dues-remind', 'supplier-due-main-biela']) {
      expect(tester.getSize(find.byKey(ValueKey(key))).height,
          greaterThanOrEqualTo(48));
    }
    await captureFrame('deuda-telefono-oscuro');
    await pump(tester,
        size: const Size(360, 780), compact: true, textScale: 1.6);
    expect(tester.takeException(), isNull);
  });
}
