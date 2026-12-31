import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/shared/services/ali_listing_advisor.dart';
import 'package:vinabike_erp/shared/services/aliexpress_listing.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/ali_listing_bar.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';
import '../support/real_fonts.dart';

void main() {
  pinShopNow();
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  final now = DateTime.utc(2026, 12, 20, 15);
  final uri = Uri.parse('https://es.aliexpress.com/item/123456789.html');
  const data = {
    'item_id': '123456789',
    'title': 'Disco de freno · 160 o 180 mm',
    'variant': '160 mm · 2 piezas',
    'variant_key': 'sku:12345',
    'incomplete': false,
    'price': 4600,
    'currency': 'CLP',
    'shipping': 400,
    'store': 'Tienda de prueba',
    'rating': 4.7,
    'sold': '425 vendidos',
    'delivery': '28 dic - 4 ene',
  };
  final page = AliExpressListing.parse(uri, data, now: now)!;
  const opinion = AliListingAdvice(
    needKey: 'rotor',
    verdict: 'match',
    reason: '160 mm · 6 pernos',
    unitsPerPack: 2,
    facts: [
      {
        'key': 'rotor_diameter_mm',
        'label': 'Diámetro',
        'value': 160,
        'unit': 'mm',
        'state': 'match',
        'source': 'variant',
        'quote': '160 mm'
      }
    ],
    rows: [
      (
        label: 'Diámetro',
        wanted: '160 mm',
        found: '160 mm',
        state: 'match',
        source: 'variant',
        quote: '160 mm'
      ),
      (
        label: 'Fijación',
        wanted: '6 pernos',
        found: '6 pernos',
        state: 'match',
        source: 'photo:1',
        quote: '6 BOLTS'
      ),
      (
        label: 'Espesor',
        wanted: null,
        found: '1,8 mm',
        state: 'info',
        source: 'property:3',
        quote: 'Thickness: 1.8 mm'
      ),
    ],
    packEvidence: {'source': 'variant', 'quote': '2 piezas'},
  );
  const clash = AliListingAdvice(
    needKey: 'rotor',
    verdict: 'conflict',
    reason: 'Disco de 180 mm',
    rows: [
      (
        label: 'Diámetro',
        wanted: '160 mm',
        found: '180 mm',
        state: 'conflict',
        source: 'variant',
        quote: 'HS1-180MM'
      ),
      (
        label: 'Fijación',
        wanted: '6 pernos',
        found: null,
        state: 'unknown',
        source: null,
        quote: null
      ),
    ],
  );
  const doubt = AliListingAdvice(
      needKey: 'rotor',
      verdict: 'unknown',
      reason: 'Diámetro · Fijación',
      unitsPerPack: 1);
  late FakeStockNeedsService service;
  late StockNeedsController cart;
  late JobPartsService parts;
  setUp(() {
    parts = JobPartsService(gateway: FakeJobPartsGateway());
    service = FakeStockNeedsService(needs: [
      FakeStockNeedsService.need('rotor', 'Disco de freno 160 mm',
          family: 'Frenos', have: 4, perMonth: 2),
      FakeStockNeedsService.need('otro', 'Disco de freno 180 mm',
          family: 'Frenos'),
    ]);
    cart = StockNeedsController(service: service, parts: parts);
  });
  tearDown(() {
    cart.dispose();
    parts.dispose();
  });

  Future<void> pump(
    WidgetTester tester, {
    bool phone = false,
    Brightness brightness = Brightness.light,
    AliExpressListing? use,
    AliListingAdvice advice = opinion,
    bool same = true,
    List<String?>? requested,
    String match = 'purchase',
    String? hint,
    String? desired,
    String? sku,
    Map<String, Object?> known = const {},
    double scale = 1,
  }) async {
    tester.view
      ..physicalSize = phone ? const Size(412, 915) : const Size(1440, 560)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final listing = use ?? page;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: Column(children: [
          Expanded(
              child: ColoredBox(
                  color: brightness == Brightness.light
                      ? const Color(0xffe4ebf3)
                      : const Color(0xff131a22),
                  child: Center(child: Text(listing.title)))),
          AliListingBar(
            key: ValueKey(listing.descriptionKey),
            listing: listing,
            controller: cart,
            intent: (
              itemId: listing.itemId,
              variant: desired,
              skuId: sku,
              needKey: hint
            ),
            identify: (_) async => {
              'supplier_id': 'ali',
              'need_key': 'rotor',
              'match': match,
              'product_id': 'ficha',
              ...known,
            },
            advise: (key) async {
              requested?.add(key);
              return advice;
            },
            verify: (_) async => same,
          ),
        ]),
      )),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  // La página estaba en dólares y sin envío; el ERP ya la tiene cotizada.
  const official = {
    'pack_size': 2,
    'official': {
      'state': 'ok',
      'item_id': '1005000000000999',
      'sku_id': '99',
      'units': 2,
      'pack_cost': 7100,
      'shipping_cost': 0,
      'stock': 40,
    },
  };
  for (final phone in [false, true]) {
    testWidgets(
        'una pieza que el ERP ya revisó calza y va con su precio oficial · $phone',
        (tester) async {
      await pump(tester,
          phone: phone, match: 'find', known: official, advice: doubt);
      expect(find.text('Calza'), findsOneWidget);
      expect(find.text('La misma pieza'), findsOneWidget);
      expect(find.text('2 por paquete'), findsOneWidget);
      expect(find.textContaining(r'$3.550 c/u · con envío'), findsOneWidget);
      expect(find.textContaining('USD'), findsNothing);
      await captureFrame(
          'lector-otra-tienda-${phone ? 'telefono' : 'escritorio'}');
    });
  }

  testWidgets('lo que el aviso contradice no lo da por bueno nadie',
      (tester) async {
    await pump(tester,
        match: 'find',
        known: official,
        advice: const AliListingAdvice(
            needKey: 'rotor', verdict: 'conflict', reason: 'Es de 180 mm'));
    expect(find.text('No calza'), findsOneWidget);
    // Ni lo que se reconoció por el título.
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, match: 'title', known: official, advice: doubt);
    expect(find.text('Falta saber'), findsOneWidget);
  });

  testWidgets('la opción se compara por su número, no por cómo está escrita',
      (tester) async {
    await pump(tester,
        desired: 'Color: otra manera de decirlo',
        sku: page.variantKey.substring('sku:'.length));
    expect(find.textContaining('Elegir · '), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await pump(tester, desired: 'Color: 180 mm', sku: '777');
    expect(find.text('Elegir · Color: 180 mm'), findsOneWidget);
    // La página casi siempre dice el código de las propiedades; el número lo
    // sabe la base.
    final coded = AliExpressListing.parse(
        uri, {...data, 'variant_key': 'props:14:29'},
        now: now)!;
    for (final (known, shown) in [
      ({'sku_id': '777'}, findsNothing),
      ({'sku_id': '778'}, findsOneWidget),
      (const <String, Object?>{}, findsOneWidget),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester,
          use: coded, desired: 'Color: 180 mm', sku: '777', known: known);
      expect(find.text('Elegir · Color: 180 mm'), shown);
    }
  });

  testWidgets('sin elegir nada en la página ya dice cuál es', (tester) async {
    await pump(tester,
        phone: true,
        desired: 'Color: 180 mm',
        sku: '777',
        use: AliExpressListing.parse(uri, {...data, 'incomplete': true},
            now: now));
    expect(find.text('Elegir · Color: 180 mm'), findsOneWidget);
    expect(service.loads, 0);
  });

  testWidgets(
      'la compra y la búsqueda mandan, el título deja proponer al lector',
      (tester) async {
    final keys = <String?>[];
    for (final (type, hint) in [
      ('purchase', 'otro'),
      ('title', 'otro'),
      ('title', null)
    ]) {
      await pump(tester, match: type, hint: hint, requested: keys);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(keys, ['rotor', 'otro', null]);
  });

  testWidgets('distingue la variante buscada de la elegida en teléfono oscuro',
      (tester) async {
    await pump(tester,
        phone: true, brightness: Brightness.dark, desired: '180 mm · 1 pieza');
    expect(find.text('Elegir · 180 mm · 1 pieza'), findsOneWidget);
    expect(find.text('Elegida · 160 mm · 2 piezas'), findsOneWidget);
    await captureFrame('variante-distinta');
  });

  for (final phone in [true, false]) {
    testWidgets('muestra diferencias sin cambiar el calce · teléfono $phone',
        (tester) async {
      const detail = 'Espesor: 1,8 mm (3), 2 mm (2)';
      await pump(tester,
          phone: phone,
          brightness: phone ? Brightness.dark : Brightness.light,
          advice: const AliListingAdvice(
              needKey: 'rotor',
              verdict: 'match',
              reason: '160 mm',
              unitsPerPack: 2,
              choices: [(description: detail, confirm: '2,3 mm')]));
      expect(find.text('Calza'), findsOneWidget);
      expect(find.textContaining(detail, findRichText: true), findsOneWidget);
      expect(find.textContaining('2,3 mm por confirmar', findRichText: true),
          findsOneWidget);
      await captureFrame(phone ? 'medidas-telefono' : 'medidas-escritorio');
    });
  }
  for (final phone in [true, false]) {
    for (final mode in Brightness.values) {
      final name = 'lector-${phone ? 'telefono' : 'escritorio'}-${mode.name}';
      testWidgets(name, (tester) async {
        await pump(tester, phone: phone, brightness: mode);
        expect(find.text('Calza'), findsOneWidget);
        expect(find.text('Al carro'), findsOneWidget);
        expect(find.textContaining('2.500 c/u · con envío'), findsOneWidget);
        await captureFrame(name);
        await tester.tap(find.text('Calza'));
        await tester.pumpAndSettle();
        expect(find.text('Variante · «160 mm»'), findsOneWidget);
        expect(find.text('Hace falta'), findsOneWidget);
        // «Propiedad 3» no le dice nada a nadie.
        expect(
            find.text('Ficha del aviso · «Thickness: 1.8 mm»'), findsOneWidget);
        expect(find.text('28 dic – 4 ene 2027'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('detalle-$name');
      });
    }
  }

  for (final phone in [true, false]) {
    testWidgets('un aviso que no calza dice qué falta y qué trae · $phone',
        (tester) async {
      await pump(tester,
          phone: phone,
          brightness: phone ? Brightness.light : Brightness.dark,
          advice: clash);
      await tester.tap(find.text('No calza'));
      await tester.pumpAndSettle();
      expect(find.text('160 mm'), findsOneWidget);
      expect(find.text('180 mm'), findsOneWidget);
      expect(find.text('Variante · «HS1-180MM»'), findsOneWidget);
      expect(find.text('No lo dice'), findsOneWidget);
      await captureFrame('detalle-choque-${phone ? 'telefono' : 'escritorio'}');
    });
  }

  testWidgets('las unidades por paquete se escriben una vez', (tester) async {
    await pump(tester,
        phone: true,
        advice: const AliListingAdvice(verdict: 'unknown', reason: 'Montaje'));
    await tester.tap(find.text('Unidades por paquete'));
    await tester.pumpAndSettle();
    await captureFrame('paquete-telefono');
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '4');
    await tester.pump();
    await tester.tap(find.text('Usar'));
    await tester.pumpAndSettle();
    expect(find.text('4 por paquete'), findsOneWidget);
  });

  // Se pedían las dos: la de siempre y la que se encontró después.
  for (final phone in [false, true]) {
    testWidgets('parte con lo que falta y reemplaza la del carro · $phone',
        (tester) async {
      service.needs[0] = FakeStockNeedsService.need(
          'rotor', 'Disco de freno 160 mm',
          family: 'Frenos', have: 0, perMonth: 2, suggest: 6, cost: 3150);
      await cart.load();
      await service.saveCart(const StockCartLine(
          kind: 'need', quantity: 4, supplierId: 'ali', needKey: 'rotor'));
      await cart.load();
      await pump(tester, phone: phone);
      expect(find.text('Paquetes · 4 u.'), findsOneWidget);
      expect(find.text('Reemplaza las 4 del carro'), findsOneWidget);
      expect(find.text(r'Antes $3.150 c/u'), findsOneWidget);
      await captureFrame(
          'franja-reemplaza-${phone ? 'telefono' : 'escritorio'}');
      await tester.tap(find.text('Al carro'));
      await tester.pumpAndSettle();
      expect(service.saves.last.quantity, 4);
      expect(find.textContaining('Reemplaza'), findsNothing);
      expect(cart.quantityOf(cart.needFor('rotor')!), 0);
    });
  }

  testWidgets('la que no calza no reemplaza nada', (tester) async {
    service.needs[0] = FakeStockNeedsService.need(
        'rotor', 'Disco de freno 160 mm',
        family: 'Frenos', have: 0, perMonth: 2, suggest: 6);
    await service.saveCart(const StockCartLine(
        kind: 'need', quantity: 4, supplierId: 'ali', needKey: 'rotor'));
    await pump(tester, advice: clash);
    expect(find.textContaining('Reemplaza'), findsNothing);
  });

  testWidgets(
      'Dos personas, el segundo ve el total y confirma antes de reemplazarlo',
      (tester) async {
    await pump(tester, phone: true);
    await tester.tap(find.byTooltip('Sumar uno'));
    await tester.pumpAndSettle();
    expect(find.text('Paquetes · 4 u.'), findsOneWidget);
    expect(find.textContaining('2.400 c/u'), findsOneWidget);
    service.actor = 'Sol';
    await service.saveCart(StockCartLine(
        kind: 'listing',
        quantity: 6,
        supplierId: 'ali',
        needKey: 'rotor',
        listing: {...page.toLine(), 'pack_size': 2}));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ya está · 6 · Sol'), findsOneWidget);
    expect(service.saves, hasLength(1));
    await tester.tap(find.text('Confirmar total'));
    await tester.pumpAndSettle();
    expect(service.saves.last.quantity, 4);
    expect(service.saves.last.productId, 'ficha');
    final line = service.saves.last.listing!;
    expect(line['pack_size'], 2);
    expect(line['evidence']['facts'].single['quote'], '160 mm');
  });

  testWidgets(
      'No calza se guarda. Cambiar de necesidad no hereda la ficha anterior',
      (tester) async {
    final keys = <String?>[];
    await pump(tester,
        phone: true,
        requested: keys,
        advice: const AliListingAdvice(
            verdict: 'conflict', reason: 'Otro anclaje'));
    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disco de freno 180 mm'));
    await tester.pumpAndSettle();
    expect(keys, ['rotor', 'otro']);
    expect(find.text('No calza'), findsOneWidget);
    await tester.tap(find.text('Al carro'));
    await tester.pumpAndSettle();
    final line = service.saves.single;
    expect(line.needKey, 'otro');
    expect(line.productId, isNull);
    expect(line.packSize, isNull);
    expect(line.listedTotal, isNull);
    expect(line.listing!['verdict'], 'conflict');
  });

  testWidgets('Cambió la variante o el precio. No guarda datos obsoletos',
      (tester) async {
    await pump(tester, phone: true, same: false);
    await tester.tap(find.text('Al carro'));
    await tester.pumpAndSettle();
    expect(service.saves, isEmpty);
    expect(find.textContaining('Cambió la publicación'), findsOneWidget);
  });

  testWidgets('Sin selección completa no hay lectura ni escritura',
      (tester) async {
    await pump(tester,
        phone: true,
        use: AliExpressListing.parse(uri, {...data, 'incomplete': true},
            now: now));
    expect(service.loads, 0);
    expect(find.text('Elige la variante en AliExpress'), findsOneWidget);
    expect(find.text('Al carro'), findsNothing);
  });

  testWidgets('Sin red permite reintentar sin crear otra línea',
      (tester) async {
    service.loadError = StateError('Sin red');
    await pump(tester, phone: true, scale: 1.4);
    expect(find.text('Carro sin conexión'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.byTooltip('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Al carro'), findsOneWidget);
    expect(service.saves, isEmpty);
  });
}
