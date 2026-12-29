import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/widgets/supplier_dues_strip.dart';
import 'package:vinabike_erp/modules/messaging/widgets/supplier_quote_strip.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_supplier_dues_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Lo que cotizó un proveedor, arriba de su chat.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  late FakeSupplierDuesGateway gateway;
  late SupplierDuesService service;
  SupplierQuote? asked;

  Map<String, Object?> withGaps() => supplierQuote(
        'a',
        total: 212450,
        missing: [
          {'name': 'Luz delantera USB 350 lúmenes', 'quantity': 3}
        ],
        less: [
          {'name': 'Cámara aro 29 válvula auto', 'asked': 48, 'quantity': 30}
        ],
        extra: [
          {'name': 'Bombín plástico', 'quantity': 2}
        ],
        raised: [
          {'name': 'Volante 1 velocidad 46T', 'was': 12800, 'now': 13700}
        ],
      );

  setUp(() {
    gateway = FakeSupplierDuesGateway([], quotes: [withGaps()]);
    service = SupplierDuesService(gateway: gateway);
    asked = null;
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
            SupplierQuoteStrip(
              supplierId: supplier,
              compact: compact,
              service: service,
              now: DateTime.utc(2026, 12, 29, 18),
              onAsk: (quote) => asked = quote,
            ),
            SupplierDuesStrip(
              supplierId: supplier,
              compact: compact,
              service: service,
              now: DateTime.utc(2026, 12, 29, 18),
              onRemind: (_) {},
            ),
            const Expanded(child: Center(child: Text('Mensajes'))),
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  final strip = find.byKey(const ValueKey('supplier-quote-strip'));
  final toggle = find.byKey(const ValueKey('supplier-quote-toggle'));
  final drop = find.byKey(const ValueKey('supplier-quote-drop'));
  Finder line(String text) => find.textContaining(text, findRichText: true);

  testWidgets('dice cuánto pide y qué falta, y deja escrita la pregunta',
      (tester) async {
    await pump(tester);
    expect(find.text('Cotización 400123 · mar 29'), findsOneWidget);
    expect(
        line('\$212.450 · falta 1 de 7 · 1 en menor cantidad'), findsOneWidget);
    expect(find.text('No aparece'), findsNothing);
    await captureFrame('cotizacion-cerrada');
    await tester.tap(find.text('Preguntar'));
    expect(asked!.id, 'a');
  });

  testWidgets('el detalle compara línea a línea', (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    for (final text in [
      'No aparece',
      'Luz delantera USB 350 lúmenes',
      'Menor cantidad',
      '30 de 48',
      'No estaba en el pedido',
      'Bombín plástico',
      'Subió · precio neto',
      'antes \$12.800',
      '\$13.700',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await captureFrame('cotizacion-abierta');
  });

  testWidgets('la que no corresponde se saca, y se deshace', (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(drop);
    await tester.pumpAndSettle();
    expect(strip, findsNothing);
    expect(gateway.dropped, ['a drop']);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(strip, findsOneWidget);
    expect(gateway.dropped, ['a drop', 'a back']);
  });

  testWidgets('si no se pudo guardar, sigue ahí', (tester) async {
    await pump(tester);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    gateway.failure = StateError('sin conexión');
    await tester.tap(drop);
    await tester.pumpAndSettle();
    expect(strip, findsOneWidget);
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('si viene todo no hay nada que preguntar', (tester) async {
    gateway.quotes = [supplierQuote('a')];
    await pump(tester);
    expect(line('\$63.760 · viene todo'), findsOneWidget);
    expect(find.text('Preguntar'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(drop, findsOneWidget);
    await captureFrame('cotizacion-viene-todo');
  });

  testWidgets('sin cotización, o en el chat de otro, no ocupa lugar',
      (tester) async {
    await pump(tester, supplier: 'sur');
    expect(strip, findsNothing);
    gateway.quotes = [];
    await service.load();
    await tester.pumpAndSettle();
    await pump(tester);
    expect(strip, findsNothing);
  });

  testWidgets('la base avisa y la franja aparece sola', (tester) async {
    gateway.quotes = [];
    await pump(tester);
    expect(strip, findsNothing);
    gateway.quotes = [withGaps()];
    gateway.changed!();
    await tester.pumpAndSettle();
    expect(strip, findsOneWidget);
  });

  for (final (name, size, compact, scale) in [
    ('telefono', const Size(384, 780), true, 1.0),
    ('telefono-letra-grande', const Size(360, 780), true, 1.5),
    ('escritorio', const Size(980, 700), false, 1.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('cabe con lo que nos debe: $name ${brightness.name}',
          (tester) async {
        gateway.rows = [dueMoney('plata', lacks: true)];
        await pump(tester,
            size: size,
            compact: compact,
            brightness: brightness,
            textScale: scale);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Nos debe'), findsOneWidget);
        final ask = find.byKey(const ValueKey('supplier-quote-ask'));
        final remind = find.byKey(const ValueKey('supplier-dues-remind'));
        if (scale == 1) {
          expect(tester.getSize(ask), tester.getSize(remind));
          expect(tester.getTopLeft(ask).dx, tester.getTopLeft(remind).dx);
        }
        await captureFrame('cotizacion-$name-${brightness.name}');
        if (!compact) return;
        await tester.scrollUntilVisible(drop, 60,
            scrollable:
                find.descendant(of: strip, matching: find.byType(Scrollable)));
        for (final control in [ask, toggle, drop]) {
          expect(tester.getSize(control).height, greaterThanOrEqualTo(48));
        }
      });
    }
  }
}
