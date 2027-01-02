import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_cart_page.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/ali_match_sheet.dart';
import 'package:vinabike_erp/modules/purchases/widgets/purchase_choice.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_cart_detail.dart';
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
        expect(
            find.textContaining('Ya hay para más de un año'), findsOneWidget);
        expect(find.text('Sacar los tres'), findsOneWidget);
        expect(find.text('Ya lo pedí'), findsNothing);
        // Lo que no se sabe si calza va primero, y dice qué falta saber.
        expect(
            find.textContaining('Falta saber · Qué cáliper'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame(name);
        await tester.tap(find.text('Pastillas de resina').first);
        await tester.pumpAndSettle();
        expect(find.byType(StockCartDetail), findsOneWidget);
        expect(find.text('Ver en AliExpress'), findsOneWidget);
        expect(find.text('Sacar del carro'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$name-detalle');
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
          'sku_id': '12000000$units',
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
            'sku_id': '120000099',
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
    if (sale?['open'] == true && sale?['coupons'] != null) shop.sale = sale;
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

  /// El total grande, o el de abajo en el teléfono.
  Finder total(bool phone) => find.descendant(
      of: phone
          ? find.byKey(const ValueKey('cart-sheet'))
          : find.byKey(const ValueKey('cart-total')),
      matching: find.byType(Text),
      matchRoot: true);
  void expectTotal(WidgetTester tester, String amount, {bool phone = false}) =>
      expect(tester.widget<Text>(total(phone).first).data, amount);

  /// Lo de una fila, por su clave.
  Finder inRow(String key, Finder what) =>
      find.descendant(of: find.byKey(ValueKey('cart-$key')), matching: what);

  testWidgets(
      'el plazo es del pedido y sólo se avisa en la fila sobre tres meses',
      (tester) async {
    await pumpToday(tester, needs: [
      need('a', 'Cadena', 'Cadena', 2, 1500, {'pack_cost': 1500}),
      need('b', 'Maza', 'Maza', 1, 3000, {'pack_cost': 3000}),
      need('c', 'Piola', 'Piola', 4, 250, {'pack_cost': 250}),
    ]);
    expect(find.textContaining('La plata vuelve'), findsNothing);
    shop.payback = {
      'ali': {
        'payable': 7000,
        'months': 1.4,
        'lines': {
          'a': [2, 3],
          'b': [1, 8],
          'c': [4, 0.7]
        },
      }
    };
    await c.load();
    await tester.pumpAndSettle();
    final order = c.orders.single;
    expect(order.payback?.lines['b'], (quantity: 1, months: 8.0));
    expect(StockOrder.payableOf(c.orders), 7000);
    expectTotal(tester, r'$7.000');
    expect(find.text('La plata vuelve en 6 semanas'), findsOneWidget);
    expect(
        inRow('need:a', find.textContaining('la plata vuelve')), findsNothing);
    expect(
        inRow('need:b', find.textContaining(' · la plata vuelve en 8 meses')),
        findsOneWidget);
    c.setQuantity(c.needFor('b')!, 2);
    await tester.pumpAndSettle();
    expect(find.textContaining('La plata vuelve'), findsNothing);
    expect(find.textContaining('la plata vuelve'), findsNothing);
  });

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-hoy-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pumpToday(tester, phone: phone, brightness: brightness);
        // 11.000 + 17.400 + 41.000: paquetes enteros. Lo agotado y lo que nunca se
        // compró allá no tienen dónde, y no se suman.
        expectTotal(tester, r'$69.400', phone: phone);
        expect(find.text('Conectar'), findsNothing);
        if (!phone) {
          expect(
              inRow('need:pastillas', find.text('subió 15 %')), findsOneWidget);
          expect(inRow('need:disco', find.text('bajó 17 %')), findsOneWidget);
          expect(inRow('need:pastillas', find.text(r'$1.375')), findsOneWidget);
          expect(find.textContaining('Precios de hoy '), findsOneWidget);
        } else {
          expect(inRow('need:pastillas', find.text(r'$1.375 c/u')),
              findsOneWidget);
        }
        // «Quedan 1 · salen 4 al mes», y para cuánto alcanza con éstas.
        expect(inRow('need:pastillas', find.text('Queda 1 · salen 4 al mes')),
            findsOneWidget);
        expect(
            inRow('need:pastillas', find.text('para 2 meses')), findsOneWidget);
        await tester.scrollUntilVisible(
            find.byKey(const ValueKey('cart-need:maza')), 160,
            scrollable: find.byType(Scrollable).first);
        expect(find.textContaining('No va en esta compra'), findsOneWidget);
        expect(inRow('need:adaptador', find.textContaining('Sin stock')),
            findsOneWidget);
        expect(inRow('need:maza', find.textContaining('Sin publicación')),
            findsOneWidget);
        expect(find.text('Buscar ›'), findsNWidgets(2));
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
        // Por menos en otra: se dice bajo su total, sin otra fila.
        expect(inRow('need:disco', find.text(r'en otra $15.000 ›')),
            findsOneWidget);
        expect(
            find.bySemanticsLabel(RegExp(r'^\$2\.400 menos en otra '
                r'publicación, a \$15\.000')),
            findsOneWidget);
        // Lo agotado se compra en la otra, a lo que cobra ésa; y lo que nunca se
        // supo dónde no cuenta hasta que se diga.
        expect(inRow('need:adaptador', find.text(r'$3.150')), findsOneWidget);
        expect(inRow('need:adaptador', find.text('en otra tienda ›')),
            findsOneWidget);
        expectTotal(tester, r'$72.550', phone: phone);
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
            {'code': 'INV5', 'over': 40000, 'off': 5000},
            {'code': 'INV9', 'over': 65000, 'off': 9000},
          ],
      };

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'carro-cupon-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        final spaces = WorkspaceManager();
        addTearDown(spaces.dispose);
        Future<void> bill() async {
          if (!phone) return;
          await tester.tap(find.byKey(const ValueKey('cart-sheet')));
          await tester.pumpAndSettle();
        }

        // Falta para la campaña: cuándo es, y cuánto saldría hoy.
        await pumpToday(tester,
            phone: phone,
            brightness: brightness,
            spaces: spaces,
            sale: campaign(from: 3, to: 9, codes: false));
        await bill();
        expect(find.textContaining('Con cupón, '), findsOneWidget);
        // $69.400 son con el 10 % que se espera: hoy, $77.111.
        expect(find.text(r'$77.111'), findsOneWidget);
        expect(find.text(r'−$7.711'), findsOneWidget);
        expect(find.textContaining('si se paga el '), findsOneWidget);
        expect(find.text('Comprar en AliExpress'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('$name-espera');

        // Abierta: cada cosa a su precio y el cupón aparte, como en la página.
        await tester.pumpWidget(const SizedBox());
        await pumpToday(tester,
            phone: phone,
            brightness: brightness,
            spaces: spaces,
            sale: campaign());
        // 11.000 + 24.600 + 41.000, menos 5.000 y su IVA.
        expectTotal(tester, r'$70.650', phone: phone);
        await captureFrame(name);
        await bill();
        expect(find.text(r'$76.600'), findsOneWidget);
        expect(find.text('INV5'), findsOneWidget);
        expect(find.text(r'−$5.950'), findsOneWidget);
        expect(find.text(r'$70.650'), findsWidgets);
        expect(tester.takeException(), isNull);
        if (phone) await captureFrame('$name-boleta');
      });
    }
  }

  testWidgets('un cupón más grande se alcanza con algo que igual hace falta',
      (tester) async {
    await pumpToday(tester, sale: campaign());
    // $76.600 son $64.370 sin IVA: faltan $750 para el que sigue. Cuatro pares de
    // pastillas más valen $5.000, y el cupón sube $4.760.
    final card = find.byKey(const ValueKey('cart-boost'));
    expect(find.descendant(of: card, matching: find.text('Pastillas B01')),
        findsOneWidget);
    expect(
        find.descendant(
            of: card,
            matching: find.text(r'4 más por $240 · el cupón pasa a $10.710')),
        findsOneWidget);
    await captureFrame('carro-cupon-sumar');
    await tester.tap(find.text('Sumar'));
    await tester.pumpAndSettle();
    expect(shop.cart['need:pastillas']?.quantity, 12);
    expectTotal(tester, r'$70.890');
    expect(find.text('INV9'), findsOneWidget);
    expect(card, findsNothing, reason: 'No hay otro más grande');
  });

  testWidgets('el código se copia al tocarlo', (tester) async {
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
    await pumpToday(tester, sale: campaign());
    await tester.tap(find.byKey(const ValueKey('cart-coupon')));
    await tester.pump();
    expect(copied, ['INV5']);
    expect(find.text('Copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('INV5'), findsOneWidget);
  });

  testWidgets('la campaña partió y sus códigos todavía no se leen',
      (tester) async {
    await pumpToday(tester, sale: campaign(codes: false));
    expect(find.textContaining('Cupón, hasta el '), findsOneWidget);
    expect(find.text('Código en la portada de AliExpress'), findsOneWidget);
    expect(find.text(r'$77.111'), findsOneWidget);
    await captureFrame('carro-cupon-sin-codigos');
  });

  testWidgets('sin campaña cerca no se habla de cupón', (tester) async {
    await pumpToday(tester);
    expect(find.textContaining('upón'), findsNothing);
    expect(find.text('3 productos · 15 unidades'), findsOneWidget);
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
      // A su precio de la página: el cupón va aparte.
      ('need:disco', 'Opción inventada', 3, 6, 24600),
      ('need:freno', 'Opción inventada', 1, 1, 41000),
    ]);
    // Lo agotado y lo que nunca se compró allá no tienen dónde.
    expect(run.missing, 2);
    expect(spaces.activeWorkspace, same(tab));
    expect(Uri.decodeFull(tab.initialRoute),
        contains('100500000000018:120000008:2,100500000000016:120000006:3'));
    // Lo que dice la franja es lo que dice el carro.
    expect(run.total, closeTo(70650, 1));
    expect(run.coupon?.code, 'INV5');
  });

  testWidgets('lo agotado se compra en la otra publicación que se conoce',
      (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, elsewhere: true, sale: campaign());
    await tester.tap(find.text('Comprar en AliExpress'));
    await tester.pump();
    final run = aliPurchaseRun(spaces.workspaces.last)!;
    expect(run.missing, 1, reason: 'La maza todavía no se confirma');
    expect([
      for (final step in run.steps)
        (step.key, step.store, step.skuId, step.packs, step.units, step.paid)
    ], [
      ('need:pastillas', 'Tienda inventada', '120000008', 2, 8, 11000),
      // Conviene la otra, pero la del carro es la de siempre.
      ('need:disco', 'Tienda inventada', '120000006', 3, 6, 24600),
      ('need:freno', 'Tienda inventada', '120000001', 1, 1, 41000),
      ('need:adaptador', 'Otra tienda inventada', '120000099', 1, 10, 3150),
    ]);
  });

  /// Lo que se compró allá sin que quedara en qué publicación, y lo que encontró
  /// la búsqueda (20261231238000). Todo inventado: 11.000 de lo de siempre,
  /// 23.500 y 3.600 de lo encontrado, y con el costo de antes, lo que está en
  /// duda y lo que no apareció.
  List<Map<String, Object?>> foundNeeds({bool on = true}) {
    Map<String, Object?> listing(String item, Map<String, Object?> over) => {
          'item_id': item,
          'sku_id': '120000007',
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
        // 11.000 + 23.500 + 3.600. La dudosa y la que no apareció no van.
        expectTotal(tester, r'$38.100', phone: phone);
        expect(find.textContaining('Por confirmar'), findsOneWidget);
        expect(find.text('Comparar las 2 ›'), findsOneWidget);
        if (!phone) {
          expect(inRow('need:maza', find.text('subió 24 %')), findsOneWidget);
        }
        await tester.scrollUntilVisible(
            find.byKey(const ValueKey('cart-need:collar')), 160,
            scrollable: find.byType(Scrollable).first);
        expect(inRow('need:a01', find.textContaining('En duda · el modelo')),
            findsOneWidget);
        expect(inRow('need:a01', find.text('Comparar ›')), findsOneWidget);
        expect(inRow('need:collar', find.text('Buscar ›')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame(name);

        await tester.tap(inRow('need:a01', find.text('Comparar ›')));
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

  testWidgets('con el interruptor apagado lo encontrado no se compra',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds(on: false));
    expectTotal(tester, r'$11.000');
    expect(find.textContaining('Por confirmar'), findsNothing);
    expect(find.textContaining('En duda'), findsNothing);
    expect(find.textContaining('No va en esta compra'), findsOneWidget);
    expect(find.text('Buscar ›'), findsNWidgets(4));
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
    expect(run.total, 38100);
  });

  testWidgets('las que faltan confirmar se comparan una tras otra',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    await tester.tap(find.text('Comparar las 2 ›'));
    await tester.pumpAndSettle();
    Finder inSheet(String text) => find.descendant(
        of: find.byType(AliMatchView), matching: find.text(text));
    expect(inSheet('Maza delantera 32 perforaciones'), findsOneWidget);
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(inSheet('Terminal de piola'), findsOneWidget);
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsNothing);
    expect(shop.finds, [
      ('p-maza', '1005000000000501', true),
      ('p-piola', '1005000000000502', true),
    ]);
    // Cerrar una sin contestar corta: no aparece la siguiente.
    await tester.tap(find.text('Comparar las 2 ›'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsNothing);
    expect(shop.finds, hasLength(2));
  });

  testWidgets('se confirma mirando las dos fotos, y queda la de siempre',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (item, same) => buyIn('a01')['ali'] = {
          'state': 'ok',
          'item_id': item,
          'sku_id': '120000007',
          'units': 1,
          'pack_cost': 1600,
          'shipping_cost': 0,
          'paid': 1000,
        };
    final line = find.byKey(const ValueKey('cart-need:a01'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(shop.finds, [('p-a01', '1005000000000503', true)]);
    expect(find.byType(AliMatchView), findsNothing);
    expect(inRow('need:a01', find.text('Comparar ›')), findsNothing);
    expect(find.text('Confirmada'), findsOneWidget);
    // Ya tiene dónde: 38.100 y sus 6.400.
    expectTotal(tester, r'$44.500');
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(shop.finds.last, ('p-a01', '1005000000000503', null));
  });

  testWidgets('la que no es se descarta y no vuelve', (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => (buyIn('maza')['ali']! as Map).remove('other');
    final line = find.byKey(const ValueKey('cart-need:maza'));
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.text('Falta saber'), findsNothing);
    // Se lleva una: lo que cuesta va una sola vez.
    expect(
        find.descendant(
            of: find.byType(AliMatchView), matching: find.text('Cada una')),
        findsNothing);
    expect(
        find.text(r'Envío incluido · Antes $19.000 · 27 oct'), findsOneWidget);
    await captureFrame('carro-encontrado-comparar-segura');
    await tester.tap(find.text('No es'));
    await tester.pumpAndSettle();
    expect(shop.finds, [('p-maza', '1005000000000501', false)]);
    expect(find.text('Descartada'), findsOneWidget);
    // Sin otra donde comprarla, queda fuera: 23.500 menos.
    expect(inRow('need:maza', find.text('Buscar ›')), findsOneWidget);
    expectTotal(tester, r'$14.600');
  });

  testWidgets('con su precio de verdad puede dejar de convenir, y se dice',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => shop.needs = [
          for (final n in shop.needs)
            if (n['key'] == 'maza') {...n, 'suggest': 0, 'state': 'ok'} else n
        ];
    await tester.tap(find.byKey(const ValueKey('cart-need:maza')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.text(r'Confirmada · Ya no conviene a $23.500 c/u'),
        findsOneWidget);
    expectTotal(tester, r'$14.600');
    await captureFrame('carro-encontrado-ya-no-conviene');
  });

  testWidgets('si cambia cuántas conviene, dice de cuántas a cuántas',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.onFind = (_, same) => shop.needs = [
          for (final n in shop.needs)
            if (n['key'] == 'piola') {...n, 'suggest': 10} else n
        ];
    await tester.tap(find.byKey(const ValueKey('cart-need:piola')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Es la misma'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmada · De 20 a 10'), findsOneWidget);
  });

  testWidgets('si no se guarda, la comparación sigue abierta y lo dice',
      (tester) async {
    await pumpToday(tester, needs: foundNeeds());
    shop.writeError = StateError('sin red');
    await tester.tap(find.byKey(const ValueKey('cart-need:maza')));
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
    final line = find.byKey(const ValueKey('cart-need:a01'));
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
    await tester.tap(find.byKey(const ValueKey('cart-need:a01')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver en AliExpress'));
    await tester.pumpAndSettle();
    expect(find.byType(AliMatchView), findsNothing);
    expect(shop.finds, isEmpty, reason: 'Mirarla no la confirma');
    expect(aliListingIntent(spaces.workspaces.last), (
      itemId: '1005000000000503',
      variant: 'Color: A03, 1 par; Envíos desde: China Mainland',
      skuId: '120000007',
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
    expect(find.byTooltip(RegExp('^Leo')), findsOneWidget);
  });

  testWidgets('en el teléfono el total abre la boleta', (tester) async {
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    await pumpToday(tester, phone: true, spaces: spaces, sale: campaign());
    expect(find.text('Comprar'), findsOneWidget);
    expect(find.textContaining('con cupón INV5'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cart-sheet')));
    await tester.pumpAndSettle();
    expect(find.text('Resumen'), findsOneWidget);
    expect(find.text('Comprar en AliExpress'), findsOneWidget);
    expect(find.text('Ya lo pedí'), findsOneWidget);
    expect(find.text('Traer una compra'), findsOneWidget);
    await captureFrame('carro-boleta-telefono');
  });

  testWidgets('en la web la compra se abre aparte', (tester) async {
    final opened = <Uri>[];
    final spaces = WorkspaceManager()..openPageOutside = opened.add;
    addTearDown(spaces.dispose);
    await pumpToday(tester, spaces: spaces, sale: campaign());
    await tester.tap(find.text('Comprar en AliExpress'));
    await tester.pump();
    expect(opened.single.path, '/p/trade/confirm.html');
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
      skuId: '120000099',
      needKey: 'disco',
    ));
    // Con un solo paquete la diferencia es de $800.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.bySemanticsLabel('Menos: Disco de 160 mm').first);
      await tester.pumpAndSettle();
    }
    expect(line, findsNothing);
  });

  testWidgets('se suma de a un paquete y el detalle dice de dónde sale',
      (tester) async {
    final account = await pumpToday(tester);
    await tester.tap(find.bySemanticsLabel('Más: Pastillas B01'));
    await tester.pumpAndSettle();
    expect(c.orders.first.lines.first.quantity, 12);
    expect(inRow('need:pastillas', find.text(r'$16.000')), findsOneWidget);
    await tester.tap(find.text('Pastillas B01').first);
    await tester.pumpAndSettle();
    Finder inDetail(String text) => find.descendant(
        of: find.byType(PurchaseChoice), matching: find.textContaining(text));
    for (final fact in [
      'Pastillas semimetálicas B01',
      'Opción inventada',
      '3 paquetes de 4',
      'alcanza para 3 meses',
      r'12 unidades · $1.333 cada una',
      r'Antes $1.200 cada una, 28 sep',
      'Leo · 20 dic',
      'Tienda inventada · llega 9–17 ene',
      '4,8 ★',
    ]) {
      expect(inDetail(fact), findsOneWidget, reason: fact);
    }
    expect(inDetail('sin cupón'), findsNothing);
    await captureFrame('carro-hoy-detalle');
    expect(find.text('Ver en AliExpress'), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disco de 160 mm').first);
    await tester.pumpAndSettle();
    for (final fact in [
      r'sin cupón $4.100',
      r'envío gratis desde $9.000',
    ]) {
      expect(inDetail(fact), findsOneWidget, reason: fact);
    }
    await captureFrame('carro-hoy-detalle-descuento');
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    account.afterReading = [
      {...account.answer!, 'reading': true},
      {...account.answer!},
    ];
    final loads = shop.loads;
    await tester.tap(find.byTooltip('Leer los precios de ahora'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Leyendo precios'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Leyendo precios'), findsNothing);
    expect(shop.loads, loads + 1, reason: 'La lista trae los precios nuevos');
  });

  testWidgets('el total es lo que se paga, con o sin IVA aparte',
      (tester) async {
    for (final (supplier, shown, lines) in [
      ('ali', r'$10.000', ['1 producto · 2 unidades']),
      ('norte', r'$11.900', ['1 producto', r'$10.000', 'IVA', r'$1.900']),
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
      expectTotal(tester, shown);
      for (final line in lines) {
        expect(find.text(line), findsOneWidget, reason: '$supplier: $line');
      }
      expect(find.byKey(const ValueKey('purchase-budget')), findsOneWidget);
    }
  });

  testWidgets('sacar se ve en la cantidad: la última es un tarro de basura',
      (tester) async {
    await pumpToday(tester);
    final row = find.byKey(const ValueKey('cart-need:freno'));
    await tester.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.delete_outline)));
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expectTotal(tester, r'$28.400');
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
