import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_sale.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_purchase_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// La franja del ERP sobre la confirmación de AliExpress. Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  AliPurchaseStep step(String key, double paid, {String? sku = '9'}) =>
      AliPurchaseStep(
        key: key,
        title: 'Cosa $key',
        itemId: '100500000$key',
        skuId: sku == null ? null : '1200000$key',
        url: Uri.parse('https://www.aliexpress.com/item/100500000$key.html'),
        packs: 1,
        units: 1,
        paid: paid,
      );
  List<AliPurchaseStep> things() =>
      [step('1', 71000), step('2', 42000), step('3', 35000)];
  AliSale sale({bool codes = true, bool open = true}) => AliSale(
        startsOn: DateTime(2027),
        endsOn: DateTime(2027, 1, 7),
        off: 0.1,
        open: open,
        coupons: [
          if (codes) (code: 'INV13', off: 13000, over: 98000),
        ],
      );

  late AliPurchaseRun run;
  late List<Uri> visited;
  Future<void> pump(
    WidgetTester tester, {
    bool phone = false,
    Brightness brightness = Brightness.light,
  }) async {
    visited = [];
    tester.view
      ..physicalSize = phone ? const Size(412, 260) : const Size(1246, 160)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ListenableBuilder(
            listenable: run,
            builder: (_, __) => AliPurchaseStrip(run: run, go: visited.add),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'compra-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        run = AliPurchaseRun(things(), sale: sale(), missing: 1);
        await pump(tester, phone: phone, brightness: brightness);
        expect(find.text('Cupón INV13'), findsOneWidget);
        // El descuento, como lo escribe la página: sin IVA.
        expect(
            find.text(phone
                ? r'−$13.000 · hasta el 7 ene · 1 queda fuera'
                : r'−$13.000 · hasta el 7 de enero · 1 queda fuera'),
            findsOneWidget);
        // Lo que debería decir la página con el cupón puesto.
        expect(
            find.bySemanticsLabel(r'Total cerca de $132.530'), findsOneWidget);
        expect(find.text('Copiar cupón'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$name-cupon');

        run.bought(AliRunState.reading);
        await tester.pump();
        expect(find.text('Leyendo la compra'), findsOneWidget);
        expect(find.text('Copiar cupón'), findsNothing);
        run.bought(AliRunState.unpaid, total: 132530);
        await tester.pump();
        expect(find.text('Pedido sin pagar'), findsOneWidget);
        expect(find.bySemanticsLabel(r'Total $132.530'), findsOneWidget);
        await captureFrame('$name-sin-pagar');
        run.bought(AliRunState.done,
            orderId: 'pedido', ref: 'AE020127', total: 132530);
        await tester.pump();
        expect(find.text('Compra registrada'), findsOneWidget);
        expect(find.text('AE020127 · 3 productos'), findsOneWidget);
        expect(find.bySemanticsLabel(r'Total $132.530'), findsOneWidget);
        expect(find.text('Ver la compra'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$name-registrada');
      });
    }
  }

  testWidgets('si la página no abre la compra, se intenta otra vez',
      (tester) async {
    run = AliPurchaseRun(things(), sale: sale());
    await pump(tester);
    run.opened(false);
    await tester.pump();
    expect(find.text('AliExpress no abrió la compra'), findsOneWidget);
    expect(find.textContaining('Total'), findsNothing);
    await tester.tap(find.text('Reintentar'));
    expect(visited, [run.url]);
    run.opened(true);
    await tester.pump();
    expect(find.text('Cupón INV13'), findsOneWidget);
  });

  testWidgets('la que AliExpress no entrega se sigue leyendo sola',
      (tester) async {
    run = AliPurchaseRun(things());
    await pump(tester);
    run.bought(AliRunState.unread);
    await tester.pump();
    expect(find.text('Compra por leer'), findsOneWidget);
    expect(find.text('Ver la compra'), findsNothing);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets('el cupón se copia, y sin cupón no se ofrece', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    run = AliPurchaseRun(things(), sale: sale());
    await pump(tester);
    await tester.tap(find.text('Copiar cupón'));
    await tester.pump();
    expect(copied, ['INV13']);
    expect(find.text('Copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Copiar cupón'), findsOneWidget);

    // No alcanza para el código: se compra igual, a su precio.
    run = AliPurchaseRun([things().last], sale: sale());
    await pump(tester);
    expect(find.text('Compra en AliExpress'), findsOneWidget);
    expect(find.text('1 producto · hasta el 7 de enero'), findsOneWidget);
    expect(find.bySemanticsLabel(r'Total cerca de $35.000'), findsOneWidget);
    expect(find.text('Copiar cupón'), findsNothing);

    // La campaña partió y sus códigos todavía no se leen.
    run = AliPurchaseRun(things(), sale: sale(codes: false));
    await pump(tester);
    expect(find.text('Cupón de la campaña'), findsOneWidget);
    expect(find.textContaining('en la portada de AliExpress'), findsOneWidget);
    expect(find.text('Copiar cupón'), findsNothing);

    // Antes de que empiece se paga sin cupón.
    run = AliPurchaseRun(things(), sale: sale(open: false));
    await pump(tester);
    expect(find.text('Compra en AliExpress'), findsOneWidget);
    expect(find.text('3 productos'), findsOneWidget);
    expect(find.bySemanticsLabel(r'Total cerca de $164.444'), findsOneWidget);
  });

  testWidgets('lo que no se sabe qué opción es queda afuera y se dice',
      (tester) async {
    run = AliPurchaseRun([...things(), step('4', 9000, sku: null)]);
    await pump(tester);
    expect(find.text('3 productos · 1 queda fuera'), findsOneWidget);
    expect(find.bySemanticsLabel(r'Total cerca de $148.000'), findsOneWidget);
  });
}
