import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_sale.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_purchase_strip.dart';
import 'package:vinabike_erp/shared/services/aliexpress_listing.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// La franja que lleva la compra sobre la página. Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  AliPurchaseStep step(String key, String title,
          {String? variant,
          int packs = 1,
          int units = 1,
          double paid = 20000,
          bool toConfirm = false}) =>
      AliPurchaseStep(
        key: key,
        title: title,
        itemId: '100500000$key',
        skuId: '9$key',
        variant: variant,
        store: 'Tienda inventada',
        url: Uri.parse('https://www.aliexpress.com/item/100500000$key.html'),
        packs: packs,
        units: units,
        paid: paid,
        toConfirm: toConfirm,
      );
  List<AliPurchaseStep> things() => [
        step('1', 'Maza trasera de cassette, 32 hoyos',
            variant: '32H negra', paid: 71000),
        step('2', 'Freno hidráulico trasero',
            variant: 'Trasero derecho', paid: 42000),
        step('3', 'Disco de 160 mm',
            variant: 'G3 160mm 2pcs', packs: 2, units: 4, paid: 16000),
        step('4', 'Adaptador de válvula', packs: 1, units: 10, paid: 3000),
        step('5', 'Pastillas de disco B01',
            variant: '4 pares', packs: 3, units: 12, paid: 16000),
      ];
  AliSale sale({bool codes = true, bool open = true}) => AliSale(
        startsOn: DateTime(2027),
        endsOn: DateTime(2027, 1, 7),
        off: 0.1,
        open: open,
        coupons: [
          if (codes) (code: 'INV13', off: 13000, over: 98000),
        ],
      );
  AliExpressListing page(String item, String key, {bool incomplete = false}) =>
      AliExpressListing.parse(
          Uri.parse('https://es.aliexpress.com/item/$item.html'),
          {
            'item_id': item,
            'title': 'Publicación inventada',
            'variant': 'Como la escribe la página',
            'variant_key': key,
            'incomplete': incomplete,
          },
          now: DateTime.utc(2027, 1, 2, 15))!;

  late AliPurchaseRun run;
  late List<Uri> visited;
  Future<void> pump(
    WidgetTester tester, {
    AliExpressListing? open,
    String? sku,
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
            builder: (_, __) => AliPurchaseStrip(
              run: run,
              page: open,
              go: visited.add,
              identify: (_) async => {'match': 'purchase', 'sku_id': sku},
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'compra-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        run = AliPurchaseRun(things(), sale: sale())
          ..next()
          ..next(taken: false);
        await pump(tester,
            phone: phone,
            brightness: brightness,
            open: page('1005000003', 'props:14:29'),
            sku: '93');
        expect(find.text('Disco de 160 mm'), findsOneWidget);
        expect(find.textContaining('3 de 5'), findsOneWidget);
        expect(find.text('G3 160mm 2pcs'), findsOneWidget);
        expect(find.byIcon(Icons.check), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame(name);
        await pump(tester,
            phone: phone,
            brightness: brightness,
            open: page('1005000003', 'props:14:30'),
            sku: '94');
        expect(find.byIcon(Icons.check), findsNothing);
        expect(find.bySemanticsLabel('Elegir G3 160mm 2pcs'), findsOneWidget);
        await captureFrame('$name-otra-opcion');
        for (final _ in [3, 4, 5]) {
          await tester.tap(find.text('Siguiente'));
          await tester.pumpAndSettle();
        }
        expect(visited.last, AliPurchaseRun.cart);
        expect(find.text('Cupón INV13'), findsOneWidget);
        expect(find.textContaining('1 sin agregar'), findsOneWidget);
        // Sin el freno que se saltó: 71 + 16 + 3 + 16.
        expect(find.text(r'$106.000'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$name-cupon');
      });
    }
  }

  testWidgets('la opción se confirma sólo si es la del carro', (tester) async {
    run = AliPurchaseRun(things(), sale: sale());
    await pump(tester);
    // La página todavía carga: dice cuál es, sin decir que está elegida.
    expect(find.bySemanticsLabel('Opción 32H negra'), findsOneWidget);
    // Otra publicación no confirma nada.
    await pump(tester, open: page('7770000001', 'props:1:1'), sku: '91');
    expect(find.bySemanticsLabel('Opción 32H negra'), findsOneWidget);
    // Con el número en la página no hay que preguntarle a nadie.
    await pump(tester, open: page('1005000001', 'sku:91'));
    expect(find.bySemanticsLabel('Opción 32H negra, elegida'), findsOneWidget);
    // Sin elegir todavía, dice cuál.
    await pump(tester, open: page('1005000001', 'default', incomplete: true));
    expect(find.bySemanticsLabel('Elegir 32H negra'), findsOneWidget);
  });

  for (final phone in [false, true]) {
    testWidgets(
        'la que nadie ha confirmado lo dice al comprarla'
        '${phone ? ', también en el teléfono' : ''}', (tester) async {
      run = AliPurchaseRun([
        step('1', 'Maza delantera, 32 hoyos',
            variant: '32H negra', paid: 23500, toConfirm: true),
        things()[1],
      ]);
      await pump(tester, phone: phone);
      expect(
          find.text(phone
              ? r'1 de 2 · Por confirmar · $23.500'
              : r'Por confirmar · Tienda inventada · $23.500 con descuentos'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame(
          'compra-por-confirmar-${phone ? 'telefono' : 'escritorio'}');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Por confirmar'), findsNothing);
    });
  }

  testWidgets('lo que no tiene opciones dice sólo cuántos', (tester) async {
    run = AliPurchaseRun([things()[3]]);
    await pump(tester);
    expect(find.text('Opción'), findsNothing);
    expect(find.bySemanticsLabel('Paquetes 1'), findsOneWidget);
    expect(find.textContaining('10 unidades'), findsOneWidget);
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
    void all() {
      while (run.step != null) {
        run.next();
      }
    }

    run = AliPurchaseRun(things(), sale: sale());
    all();
    await pump(tester);
    await tester.tap(find.text('Copiar cupón'));
    await tester.pump();
    expect(copied, ['INV13']);
    expect(find.text('Copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Copiar cupón'), findsOneWidget);
    expect(find.text(r'$148.000'), findsOneWidget);

    // La campaña partió y sus códigos todavía no se leen.
    run = AliPurchaseRun(things(), sale: sale(codes: false));
    all();
    await pump(tester);
    expect(find.text('Cupón de la campaña'), findsOneWidget);
    expect(find.textContaining('en la portada de AliExpress'), findsOneWidget);
    expect(find.text('Copiar cupón'), findsNothing);

    // Antes de que empiece se paga sin cupón.
    run = AliPurchaseRun(things(), sale: sale(open: false));
    all();
    await pump(tester);
    expect(find.text('Carro de AliExpress'), findsOneWidget);
    expect(find.text('5 productos'), findsOneWidget);
    expect(find.text(r'$164.444'), findsOneWidget);
  });
}
