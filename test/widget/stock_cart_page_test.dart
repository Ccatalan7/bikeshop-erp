import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_cart_page.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_match_sheet.dart';
import 'package:vinabike_erp/shared/services/aliexpress_listing.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/fake_ali_account_service.dart';
import '../support/fake_cash_ahead_service.dart';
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
  late StockNeedsController c;
  late FakeStockNeedsService shop;
  Future<void> pump(WidgetTester tester,
      {bool phone = false,
      Brightness brightness = Brightness.light,
      String supplier = 'ali'}) async {
    tester.view
      ..physicalSize = phone ? const Size(412, 915) : const Size(1250, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    final sample = [
      ('Pastillas orgánicas', 'B01S · Resina', 4.9, 9, 6, 1400, 'match'),
      ('Disco de freno 160 mm', '160 mm · 6 pernos', 3.6, 7, 4, 3150, 'match'),
      ('Pastillas de resina', 'Negro', 0.7, 0, 2, 5320, 'unknown'),
      ('Adaptador de válvula', 'Presta a auto', 1.0, 4, 20, 280, 'match'),
      ('Luz delantera 1.000 lm', 'Negra', 0.8, 11, 4, 4200, 'match'),
      ('Sillín de paseo', 'Negro', 1.2, 16, 2, 5150, 'unknown'),
      ('Válvula tubeless 44 mm', '60 mm', 0.4, 15, 2, 1950, 'conflict'),
    ];
    shop = FakeStockNeedsService(needs: [
      for (final (i, s) in sample.indexed)
        FakeStockNeedsService.need('n$i', s.$1,
            have: s.$4, perMonth: s.$3, byEye: i == 3, product: s.$1),
      FakeStockNeedsService.need('otra', 'Terminal de funda', byEye: true),
    ]);
    for (final (i, s) in sample.indexed) {
      shop.actor = i % 2 == 0 ? 'Sol' : 'Vale';
      await shop.saveCart(StockCartLine(
          kind: 'listing',
          supplierId: 'ali',
          quantity: s.$5,
          needKey: 'n$i',
          listing: {
            'item_id': '1000098$i',
            'variant_key': 'sku:$i',
            'title': s.$1,
            'variant': s.$2,
            'url': 'https://www.aliexpress.com/item/1000098$i.html',
            'pack_size': i == 0 ? 2 : 1,
            'price': s.$6 * (i == 0 ? 2 : 1),
            'shipping': 200,
            'currency': 'CLP',
            'arrives_from': '2026-12-30',
            'arrives_to': '2027-01-03',
            'verdict': s.$7,
            if (i == 2) 'reason': 'Qué cáliper',
            if (i == 6) 'reason': 'Largo',
          }));
    }
    c = StockNeedsController(service: shop, parts: parts);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.pacific, brightness: brightness),
        home: StockCartPage(
            supplierId: supplier,
            controller: c,
            cashService: FakeCashAheadService(),
            aliAccount: FakeAliAccountService(
                const {'state': 'none', 'can_connect': true}),
            includeWorkspaceShell: false)));
    await tester.pumpAndSettle();
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pump(tester, phone: phone, brightness: brightness);
        expect(find.text('Carro de AliExpress'), findsOneWidget);
        expect(find.text('Conectar'), findsOneWidget);
        expect(find.text('Ya hay para más de un año'), findsOneWidget);
        expect(find.text('Sacar los tres'), findsOneWidget);
        expect(find.text('Ya lo pedí'), findsNothing);
        expect(tester.takeException(), isNull);
        await captureFrame(name);
        if (phone) {
          // Todo es de AliExpress: el botón dice lo que se hace ahí.
          await tester.tap(find.text('Comprar'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Abrir en AliExpress'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  /// Algo que se compra en AliExpress, con lo que cobra hoy si se sabe.
  Map<String, Object?> need(String key, String label, String name, int units,
      double cost, Map<String, Object?>? ali,
      {double perMonth = 4, int have = 1}) {
    final need = FakeStockNeedsService.need(key, label,
        suggest: units, perMonth: perMonth, have: have, product: name);
    need['buy'] = {
      ...need['buy']! as Map,
      'name': name,
      'cost': cost,
      'supplier_id': 'ali',
      'supplier': 'AliExpress',
      if (ali != null)
        'ali': {
          'state': 'ok',
          'item_id': '10050000000001$units',
          'sku_id': '$units',
          'units': 1,
          'shipping_cost': 0,
          'arrives_from': '2027-01-09',
          'arrives_to': '2027-01-17',
          'bought_on': '2026-09-28',
          'variant': 'Opción inventada',
          'store': 'Tienda inventada',
          'rating': 4.8,
          ...ali,
        },
    };
    return need;
  }

  /// Lo que ya se compró allá, con lo que cobra hoy. Todo inventado.
  Future<FakeAliAccountService> pumpToday(WidgetTester tester,
      {bool phone = false,
      Brightness brightness = Brightness.light,
      bool elsewhere = false,
      List<Map<String, Object?>>? needs,
      Map<String, Object?>? sale,
      WorkspaceManager? spaces}) async {
    tester.view
      ..physicalSize = phone ? const Size(412, 915) : const Size(1250, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    // La misma cosa en otra publicación (20261229100000).
    Map<String, Object?> other(int units, int packs, double pack) => {
          'other': {
            'item_id': '1005000000000999',
            'sku_id': '99',
            'units': units,
            'packs': packs,
            'pack_cost': pack,
            'shipping_cost': 0,
            'stock': 40,
            'variant': 'La misma opción',
            'store': 'Otra tienda inventada',
            'rating': 4.7,
            'sold': 900,
          },
        };

    shop = FakeStockNeedsService(
        needs: needs ??
            [
              need('pastillas', 'Pastillas B01', 'Pastillas semimetálicas B01',
                  8, 1375, {
                'units': 4,
                'pack_cost': 5000,
                'shipping_cost': 1000,
                'unit_cost': 1375,
                'paid': 1200,
              }),
              need('disco', 'Disco de 160 mm', 'Disco de freno 160 mm', 6,
                  2900, {
                'units': 2,
                'pack_cost': 5800,
                // Sin lo que AliExpress suele descontar al pagar.
                'list_cost': 8200,
                'free_over': 9000,
                'unit_cost': 2900,
                'paid': 3500,
                if (elsewhere) ...other(2, 3, 5000),
              }),
              need('freno', 'Freno hidráulico trasero',
                  'Freno hidráulico trasero', 1, 20500, {
                'share': 0.5,
                'pack_cost': 41000,
                'unit_cost': 20500,
                'paid': 20400,
              }),
              need('adaptador', 'Adaptador de válvula',
                  'Adaptador presta a auto', 10, 298, {
                'state': 'out_of_stock',
                'units': 10,
                'paid': 298,
                if (elsewhere) ...other(10, 1, 3150),
              }),
              need(
                  'maza',
                  'Maza trasera 32',
                  'Maza trasera 32 perforaciones',
                  1,
                  43000,
                  elsewhere ? {'state': null, ...other(1, 1, 38500)} : null),
            ]);
    c = StockNeedsController(service: shop, parts: parts);
    addTearDown(c.dispose);
    final account = FakeAliAccountService({
      'state': 'active',
      'until': DateTime.now()
          .toUtc()
          .add(const Duration(days: 40))
          .toIso8601String(),
      'can_connect': true,
      'prices': true,
      'read_at': DateTime.now().toUtc().toIso8601String(),
      if (sale != null) 'sale': sale,
    });
    final app = MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.pacific, brightness: brightness),
        home: StockCartPage(
            supplierId: 'ali',
            controller: c,
            cashService: FakeCashAheadService(),
            aliAccount: account,
            includeWorkspaceShell: false));
    await tester.pumpWidget(spaces == null
        ? app
        : ChangeNotifierProvider.value(value: spaces, child: app));
    await tester.pumpAndSettle();
    return account;
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-hoy-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pumpToday(tester, phone: phone, brightness: brightness);
        // 11.000 + 17.400 + 41.000 + 2.980 + 43.000: paquetes enteros, y lo
        // que no se puede volver a comprar, con su última compra.
        expect(find.text(r'$115.380'), findsWidgets);
        for (final moved in ['Subió 15 %', 'Bajó 17 %']) {
          expect(find.bySemanticsLabel(RegExp('$moved desde la última compra')),
              findsOneWidget);
        }
        expect(find.textContaining('Sin stock'), findsOneWidget);
        expect(find.text('Conectar'), findsNothing);
        if (!phone) {
          expect(find.textContaining('2 paquetes de 4 · Llega 9–17 ene'),
              findsOneWidget);
          expect(find.textContaining('Viene en juego'), findsOneWidget);
          expect(find.textContaining('Precios de AliExpress · hoy '),
              findsOneWidget);
          // Se abre lo que hoy se puede comprar: ni lo agotado ni lo que
          // nunca se compró allá.
          expect(find.byIcon(Icons.open_in_new), findsNWidgets(3));
        }
        expect(tester.takeException(), isNull);
        await captureFrame(name);
      });
    }
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-otra-tienda-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pumpToday(tester,
            phone: phone, brightness: brightness, elsewhere: true);
        // Lo que falta sale $2.400 menos; lo agotado y lo que nunca se compró
        // allá, sin decir cuánto se gana.
        expect(
            find.bySemanticsLabel(RegExp(r'^\$2\.400 menos\. Otra tienda '
                r'inventada · 4,7 · 900\+ vendidos · 3 paquetes de 2\. '
                r'\$15\.000\. Ver la publicación$')),
            findsOneWidget);
        expect(
            find.bySemanticsLabel(RegExp(r'^En otra publicación\. .*\$3\.150')),
            findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'^En AliExpress\. .*\$38\.500')),
            findsOneWidget);
        // El total del carro sigue siendo el de lo que hay en el carro.
        expect(find.text(r'$115.380'), findsWidgets);
        expect(tester.takeException(), isNull);
        await captureFrame(name);
      });
    }
  }

  /// Fechas alrededor de hoy: el carro compara con el calendario del taller.
  Map<String, Object?> campaign(
          {int from = -2, int to = 4, bool codes = true}) =>
      {
        'name': 'Inventada',
        'starts_on': _day(from),
        'ends_on': _day(to),
        'open': from <= 0,
        'off': 0.1,
        if (!codes) 'expected': true,
        if (codes)
          'coupons': [
            {'code': 'INV13', 'over': 98000, 'off': 13000},
            {'code': 'INV16', 'over': 120000, 'off': 16000},
          ],
      };

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-cupon-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        final spaces = WorkspaceManager();
        addTearDown(spaces.dispose);
        final box = find.byKey(const ValueKey('ali-coupon'));
        Finder inBox(String text) =>
            find.descendant(of: box, matching: find.textContaining(text));

        // Falta para la campaña: cuándo es, y cuánto saldría hoy.
        await pumpToday(tester,
            phone: phone,
            brightness: brightness,
            spaces: spaces,
            sale: campaign(from: 3, to: 9, codes: false));
        expect(box, findsOneWidget);
        expect(inBox('Con cupón'), findsOneWidget);
        expect(inBox('Hoy, sin cupón'), findsOneWidget);
        expect(inBox(r'cerca de $128.200'), findsOneWidget);
        expect(find.text('Copiar'), findsNothing);
        expect(find.text(phone ? 'Comprar' : 'Comprar en AliExpress'),
            findsOneWidget);
        expect(find.byIcon(Icons.open_in_new), findsNothing);
        if (!phone) {
          expect(find.textContaining('Llega, si se paga el '), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await captureFrame('$name-espera');

        // Abierta: el código, y cuánto falta para el que sigue.
        await tester.pumpWidget(const SizedBox());
        await pumpToday(tester,
            phone: phone,
            brightness: brightness,
            spaces: spaces,
            sale: campaign());
        expect(inBox('INV13'), findsOneWidget);
        expect(inBox(r'−$13.000'), findsOneWidget);
        expect(inBox(r'El que sigue, −$16.000'), findsOneWidget);
        expect(inBox('sin cupón'), findsNothing);
        expect(tester.takeException(), isNull);
        await captureFrame(name);
      });
    }
  }

  testWidgets('la campaña partió y sus códigos todavía no se leen',
      (tester) async {
    await pumpToday(tester, sale: campaign(codes: false));
    expect(find.text('Campaña esperada'), findsOneWidget);
    expect(find.text('en la portada de AliExpress'), findsOneWidget);
    expect(find.text(r'cerca de $128.200'), findsOneWidget);
    await captureFrame('carro-cupon-sin-codigos');
  });

  testWidgets('sin campaña cerca no hay recuadro', (tester) async {
    await pumpToday(tester);
    expect(find.byKey(const ValueKey('ali-coupon')), findsNothing);
  });

  testWidgets('comprar lleva cada cosa con su opción y sus paquetes',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, sale: campaign());
    await tester.tap(find.text('Comprar en AliExpress'));
    await tester.pump();
    final tab = spaces.workspaces.last;
    final run = aliPurchaseRun(tab)!;
    expect([
      for (final step in run.steps)
        (step.key, step.variant, step.packs, step.units, step.paid)
    ], [
      ('need:pastillas', 'Opción inventada', 2, 8, 11000),
      ('need:disco', 'Opción inventada', 3, 6, 17400),
      ('need:freno', 'Opción inventada', 1, 1, 41000),
    ]);
    // Lo agotado y lo que nunca se compró allá no tienen dónde.
    expect(run.missing, 2);
    expect(spaces.activeWorkspace, same(tab));
    expect(run.sale?.open, isTrue);
    expect(tab.initialRoute, contains('skuId%3D8'));
  });

  testWidgets('lo que sólo está en otra publicación se compra ahí',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, elsewhere: true, sale: campaign());
    await tester.tap(find.text('Comprar en AliExpress'));
    await tester.pump();
    final run = aliPurchaseRun(spaces.workspaces.last)!;
    expect(run.missing, 0);
    expect([
      for (final step in run.steps)
        (step.key, step.store, step.skuId, step.packs, step.units, step.paid)
    ], [
      ('need:pastillas', 'Tienda inventada', '8', 2, 8, 11000),
      // Conviene la otra, pero la del carro es la de siempre.
      ('need:disco', 'Tienda inventada', '6', 3, 6, 17400),
      ('need:freno', 'Tienda inventada', '1', 1, 1, 41000),
      ('need:adaptador', 'Otra tienda inventada', '99', 1, 10, 3150),
      ('need:maza', 'Otra tienda inventada', '99', 1, 1, 38500),
    ]);
  });

  /// Lo que se compró allá sin que quedara en qué publicación, y lo que encontró
  /// la búsqueda (20261231238000). Todo inventado: 11.000 de lo de siempre,
  /// 23.500 y 3.600 de lo encontrado, y con el costo de antes, lo que está en
  /// duda y lo que no apareció.
  List<Map<String, Object?>> foundNeeds({bool on = true}) {
    Map<String, Object?> listing(String item, Map<String, Object?> over) => {
          'item_id': item,
          'sku_id': '7',
          'units': 1,
          'packs': 1,
          'shipping_cost': 0,
          'stock': 40,
          'variant': 'Negra, 32 perforaciones',
          'store': 'Otra tienda inventada',
          'rating': 4.7,
          'reviews': 150,
          'sold': 900,
          'arrives_from': '2027-01-09',
          'arrives_to': '2027-01-17',
          ...over,
        };
    return [
      need('pastillas', 'Pastillas B01', 'Pastillas semimetálicas B01', 8,
          1375, {
        'units': 4,
        'pack_cost': 5000,
        'shipping_cost': 1000,
        'unit_cost': 1375,
        'paid': 1200,
      }),
      need('maza', 'Maza delantera 32', 'Maza delantera 32 perforaciones', 1,
          19000, {
        'state': null,
        'other': listing('1005000000000501', {
          'pack_cost': 23500,
          if (on) 'counts': true,
        }),
      }),
      need('piola', 'Terminal de piola', 'Terminal de piola', 20, 200, {
        'state': null,
        'other': listing('1005000000000502', {
          'units': 10,
          'packs': 2,
          'pack_cost': 1800,
          'variant': 'Plateado, 10 piezas',
          if (on) 'counts': true,
        }),
      }),
      need('a01', 'Pastillas A01', 'Pastillas A01', 4, 1000, {
        'state': null,
        if (on)
          'maybe': listing('1005000000000503', {
            'pack_cost': 1600,
            'variant': 'Color: A03, 1 par; Envíos desde: China Mainland',
            'doubt': 'modelo',
          }),
      }),
      need('collar', 'Collarín 28,6', 'Collarín 28,6', 1, 3900, null),
    ];
  }

  Map buyIn(String key) =>
      shop.needs.firstWhere((n) => n['key'] == key)['buy']! as Map;

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-encontrado-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pumpToday(tester,
            phone: phone, brightness: brightness, needs: foundNeeds());
        expect(find.text(r'$46.000'), findsWidgets);
        expect(find.textContaining('Por confirmar'), findsNWidgets(2));
        // La dudosa dice qué falta y cuánto saldría; no está en el total.
        expect(
            find.bySemanticsLabel(RegExp(r'^En duda · el modelo\. Otra tienda '
                r'inventada · 4,7 · 150 reseñas\. \$6\.400\. Comparar$')),
            findsOneWidget);
        expect(
            find.byKey(const ValueKey('cart-match-need:collar')), findsNothing);
        expect(
            find.bySemanticsLabel(RegExp('Subió 24 % desde la última compra')),
            findsOneWidget);
        expect(find.textContaining('En AliExpress'), findsNothing);
        if (!phone) {
          expect(find.textContaining('2 paquetes de 10 · Llega 9–17 ene'),
              findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await captureFrame(name);

        await tester
            .tap(find.byKey(const ValueKey('cart-match-need:a01')).first);
        await tester.pumpAndSettle();
        final sheet = find.byType(AliMatchView);
        Finder inSheet(String text) =>
            find.descendant(of: sheet, matching: find.text(text));
        for (final fact in [
          'Pastillas A01',
          'En el taller',
          'En AliExpress',
          'A03, 1 par',
          'Falta saber',
          'El modelo',
          'Por 4',
          r'$6.400',
          'Envío incluido',
          r'$1.600',
          r'Antes $1.000 · 27 oct',
          // 6.250 con IVA son 5.252: quedan 3.652.
          'Deja',
          r'$3.652',
          r'Se vende a $6.250',
          '9–17 ene',
          'Otra tienda inventada',
          '4,7 de 5 · 150 reseñas · 900+ vendidos',
          'No es',
          'Es la misma',
        ]) {
          expect(inSheet(fact), findsOneWidget, reason: fact);
        }
        expect(tester.takeException(), isNull);
        await captureFrame('$name-comparar');
      });
    }
  }

  testWidgets('con el interruptor apagado se ve igual que antes',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds(on: false));
    // 11.000 + 19.000 + 4.000 + 4.000 + 3.900: el costo de cada última compra.
    expect(find.text(r'$41.900'), findsWidgets);
    expect(find.textContaining('Por confirmar'), findsNothing);
    expect(find.textContaining('En duda'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^En AliExpress\. .*\$23\.500')),
        findsOneWidget);
  });

  testWidgets('comprar lleva a lo encontrado, y lo dudoso queda sin dónde',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, needs: foundNeeds());
    await tester.tap(find.text('Comprar en AliExpress'));
    await tester.pump();
    final run = aliPurchaseRun(spaces.workspaces.last)!;
    expect([
      for (final step in run.steps)
        (step.key, step.itemId, step.packs, step.paid, step.toConfirm)
    ], [
      ('need:pastillas', '100500000000018', 2, 11000, false),
      ('need:maza', '1005000000000501', 1, 23500, true),
      ('need:piola', '1005000000000502', 2, 3600, true),
    ]);
    expect(run.missing, 2);
  });

  testWidgets('se confirma mirando las dos fotos, y queda la de siempre',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (item, same) => buyIn('a01')['ali'] = {
          'state': 'ok',
          'item_id': item,
          'sku_id': '7',
          'units': 1,
          'pack_cost': 1600,
          'shipping_cost': 0,
          'paid': 1000,
        };
    final line = find.byKey(const ValueKey('cart-match-need:a01'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(shop.finds, [('p-a01', '1005000000000503', true)]);
    expect(find.byType(AliMatchView), findsNothing);
    expect(line, findsNothing);
    expect(find.text('Confirmada'), findsOneWidget);
    // 46.000 y lo que faltaba: 6.400 en vez de 4.000.
    expect(find.text(r'$48.400'), findsWidgets);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(shop.finds.last, ('p-a01', '1005000000000503', null));
  });

  testWidgets('la que no es se descarta y no vuelve', (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => (buyIn('maza')['ali']! as Map).remove('other');
    final line = find.byKey(const ValueKey('cart-match-need:maza'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.text('Falta saber'), findsNothing);
    // Se lleva una: lo que cuesta va una sola vez.
    expect(find.text('Cada una'), findsNothing);
    expect(
        find.text(r'Envío incluido · Antes $19.000 · 27 oct'), findsOneWidget);
    await captureFrame('carro-encontrado-comparar-segura');
    await tester.tap(find.text('No es'));
    await tester.pumpAndSettle();
    expect(shop.finds, [('p-maza', '1005000000000501', false)]);
    expect(find.text('Descartada'), findsOneWidget);
    expect(line, findsNothing);
    // Vuelve al costo de su última compra: 19.000 en vez de 23.500.
    expect(find.text(r'$41.500'), findsWidgets);
  });

  testWidgets('con su precio de verdad puede dejar de convenir, y se dice',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => shop.needs = [
          for (final n in shop.needs)
            if (n['key'] == 'maza') {...n, 'suggest': 0, 'state': 'ok'} else n
        ];
    await tester.tap(find.byKey(const ValueKey('cart-match-need:maza')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.text(r'Confirmada · Ya no conviene a $23.500 c/u'),
        findsOneWidget);
    expect(find.text(r'$22.500'), findsWidgets);
    await captureFrame('carro-encontrado-ya-no-conviene');
  });

  testWidgets('si cambia cuántas conviene, dice de cuántas a cuántas',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => shop.needs = [
          for (final n in shop.needs)
            if (n['key'] == 'piola') {...n, 'suggest': 10} else n
        ];
    await tester.tap(find.byKey(const ValueKey('cart-match-need:piola')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmada · De 20 a 10'), findsOneWidget);
  });

  testWidgets('si no se guarda, la comparación sigue abierta y lo dice',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.writeError = StateError('sin red');
    await tester.tap(find.byKey(const ValueKey('cart-match-need:maza')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsOneWidget);
    expect(find.text('No se guardó'), findsOneWidget);
    expect(find.textContaining('Confirmada'), findsNothing);
    shop.writeError = null;
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsNothing);
    expect(shop.finds, hasLength(1));
  });

  testWidgets('en una pantalla baja los botones siguen a la vista',
      (tester) async {
    await pumpToday(tester, phone: true, needs: foundNeeds());
    tester.view.physicalSize = const Size(360, 560);
    await tester.pumpAndSettle();
    final line = find.byKey(const ValueKey('cart-match-need:a01'));
    await tester.scrollUntilVisible(line, 120,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.text('Es la misma').hitTestable(), findsOneWidget);
    expect(find.text('No es').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desde la comparación se abre la publicación con su opción',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, needs: foundNeeds());
    await tester.tap(find.byKey(const ValueKey('cart-match-need:a01')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver en AliExpress'));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsNothing);
    expect(shop.finds, isEmpty, reason: 'Mirarla no la confirma');
    expect(aliListingIntent(spaces.workspaces.last), (
      itemId: '1005000000000503',
      variant: 'Color: A03, 1 par; Envíos desde: China Mainland',
      skuId: '7',
      needKey: 'a01',
    ));
  });

  testWidgets('la inicial va sólo en lo que cambió una persona',
      (tester) async {
    await pumpToday(tester);
    // Todo como lo propuso el programa: ninguna línea lleva marca.
    expect(find.byTooltip(RegExp('^Leo')), findsNothing);
    expect(find.byTooltip('Sugerido'), findsNothing);
    final line = c.orders.firstWhere((o) => o.supplierId == 'ali').lines.first;
    await c.editInOrder(line.edit, line.edit.quantity + 1);
    await tester.pumpAndSettle();
    // La línea y el encabezado, que junta a quienes tocaron el pedido.
    expect(find.byTooltip(RegExp('^Leo')), findsNWidgets(2));
  });

  testWidgets('en el teléfono el total abre el detalle', (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, phone: true, spaces: spaces, sale: campaign());
    await tester.tap(find.text(r'$115.380').last);
    await tester.pumpAndSettle();
    expect(find.text('Este pedido'), findsWidgets);
    expect(find.text('Ya lo pedí'), findsOneWidget);
    // El cupón y comprar están en la pantalla de atrás.
    expect(find.byKey(const ValueKey('ali-coupon')), findsOneWidget);
    expect(find.text('Comprar en AliExpress'), findsNothing);
    await captureFrame('carro-cupon-telefono-detalle');
  });

  testWidgets('en la web cada publicación se abre aparte', (tester) async {
    final spaces = WorkspaceManager()..openPageOutside = (_) {};
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, sale: campaign());
    expect(find.text('Comprar en AliExpress'), findsNothing);
    expect(find.byIcon(Icons.open_in_new), findsNWidgets(3));
  });

  testWidgets(
      'la otra publicación se abre con su opción, y se calla si no conviene',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, elsewhere: true, spaces: spaces);
    final line = find.byKey(const ValueKey('cart-other-need:disco'));
    expect(line, findsOneWidget);
    await tester.tap(line);
    await tester.pump();
    final opened = spaces.workspaces.last;
    expect(aliListingIntent(opened), (
      itemId: '1005000000000999',
      variant: 'La misma opción',
      skuId: '99',
      needKey: 'disco',
    ));
    // Con un solo paquete la diferencia es de $800.
    for (var i = 0; i < 2; i++) {
      await tester
          .tap(find.bySemanticsLabel('Menos: Disco de freno 160 mm').first);
      await tester.pumpAndSettle();
    }
    expect(line, findsNothing);
  });

  testWidgets('se suma de a un paquete y el detalle dice de dónde sale',
      (tester) async {
    final account = await pumpToday(tester);
    await tester.tap(find.bySemanticsLabel('Más: Pastillas semimetálicas B01'));
    await tester.pumpAndSettle();
    expect(c.orders.first.lines.first.quantity, 12);
    expect(find.text(r'$16.000'), findsOneWidget);
    await tester.tap(find.text('Pastillas semimetálicas B01').first);
    await tester.pumpAndSettle();
    for (final fact in [
      'Opción inventada',
      '3 paquetes de 4 · Llega 9–17 ene',
      r'12 unidades · $16.000',
      r'Hoy $1.333 c/u',
      r'Envío $1.000',
      'Tienda inventada · 4,8 de 5',
    ]) {
      expect(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.text(fact)),
          findsOneWidget,
          reason: fact);
    }
    expect(find.textContaining(r'Antes $1.200 c/u · 28 sep'), findsOneWidget);
    expect(find.textContaining('Sin descuentos '), findsNothing);
    await captureFrame('carro-hoy-detalle');
    expect(find.text('Abrir en AliExpress'), findsNWidgets(2));
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disco de freno 160 mm').first);
    await tester.pumpAndSettle();
    for (final fact in [
      r'Hoy $2.900 c/u',
      r'Sin descuentos $4.100 c/u',
      r'Envío gratis desde $9.000',
    ]) {
      expect(find.text(fact), findsOneWidget, reason: fact);
    }
    await captureFrame('carro-hoy-detalle-descuento');
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    account.afterReading = [
      {...account.answer!, 'reading': true},
      {...account.answer!},
    ];
    final loads = shop.loads;
    await tester.tap(find.byTooltip('Leer los precios de ahora'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Leyendo precios de AliExpress'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Leyendo precios de AliExpress'), findsNothing);
    expect(shop.loads, loads + 1, reason: 'La lista trae los precios nuevos');
  });

  testWidgets('el total es lo que se paga, con o sin IVA aparte',
      (tester) async {
    for (final (supplier, shown, label) in [
      ('ali', r'$10.000', 'Este pedido'),
      ('norte', r'$11.900', 'Este pedido, con IVA'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, supplier: supplier);
      await c.removeLines(
          [for (final o in c.orders) ...o.added.where((l) => l.quantity > 0)]);
      await c.saveChoice(StockCartLine(
          kind: 'product',
          supplierId: supplier,
          productId: 'p-1',
          buy: StockNeedBuy(
              productId: 'p-1',
              name: 'Pieza de prueba',
              supplierId: supplier,
              boughtOn: DateTime(2026, 11, 3),
              cost: 5000),
          quantity: 2));
      await tester.pumpAndSettle();
      // El total grande, el subtotal, la línea y el presupuesto dicen lo mismo.
      expect(find.text(shown), findsNWidgets(4), reason: supplier);
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('purchase-budget')),
              matching: find.text(label)),
          findsOneWidget);
    }
  });

  testWidgets(
      'un paquete se edita en unidades físicas y sacar los tres es conjunto',
      (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Más: Pastillas orgánicas'));
    await tester.pumpAndSettle();
    expect(c.orders.first.added.first.quantity, 8);
    await tester.tap(find.text('Sacar los tres'));
    await tester.pumpAndSettle();
    expect(find.text('Ya hay para más de un año'), findsNothing);
    expect(c.orders.first.count, 4);
    expect(shop.cart.values.where((l) => l.quantity == 0), hasLength(3));
    expect(shop.commands, isEmpty);
  });

  testWidgets(
      'agregar una necesidad a un proveedor vacío y después cambiar el total',
      (tester) async {
    await pump(tester, phone: true, supplier: 'norte');
    expect(find.text('Carro vacío'), findsOneWidget);
    expect(find.text('Conectar'), findsNothing,
        reason: 'La cuenta va sólo en su carro');
    await tester.tap(find.text('Agregar al carro'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'terminal');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminal de funda'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Al carro'));
    await tester.pumpAndSettle();
    expect(shop.cart['need:otra']?.quantity, 1);
    await tester.tap(find.byTooltip('Agregar al carro'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'terminal');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminal de funda').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ya está en el carro · 1'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Más: Terminal de funda').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar total'));
    await tester.pumpAndSettle();
    expect(shop.cart['need:otra']?.quantity, 2);
  });
}

String _day(int offset) {
  final now = shopTime(shopNow());
  return DateTime.utc(now.year, now.month, now.day + offset)
      .toIso8601String()
      .substring(0, 10);
}
