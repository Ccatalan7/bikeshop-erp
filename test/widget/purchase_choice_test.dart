import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_card.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/pages/stock_cart_page.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/purchase_choice.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_ali_account_service.dart';
import '../support/fake_cash_ahead_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';
import '../support/real_fonts.dart';

/// Cómo se elige una cosa de AliExpress (20270102100000 y 20270102120000). Marcas,
/// tiendas y cifras inventadas.
void main() {
  pinShopNow();
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });
  late FakeStockNeedsService shop;
  late StockNeedsController c;

  Map<String, Object?> option(String item, String? brand,
          {int units = 10,
          int packs = 1,
          double pack = 14280,
          double rating = 4.8,
          int reviews = 2591,
          double grade = 3,
          double shipping = 0,
          bool trusted = true,
          String material = 'resina',
          String? doubt,
          int? arrived}) =>
      {
        'item_id': item,
        'sku_id': '1$item',
        'units': units,
        'packs': packs,
        'pack_cost': pack * 0.9,
        'list_cost': pack,
        'shipping_cost': shipping,
        'brand': brand,
        'material': material,
        'rating': rating,
        'reviews': reviews,
        'sold': 5000,
        'grade': grade,
        'store': 'Tienda $item',
        'trusted': trusted ? true : null,
        'doubt': doubt,
        'arrived': arrived,
      };

  Future<void> pump(WidgetTester tester,
      {bool phone = false,
      Brightness brightness = Brightness.light,
      Map<String, Object?> maza = const {}}) async {
    tester.view
      ..physicalSize = phone ? const Size(412, 915) : const Size(1250, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    Map<String, Object?> need(String key, String label, int units, double unit,
        Map<String, Object?> ali) {
      final need = FakeStockNeedsService.need(key, label,
          have: 7, perMonth: 5, suggest: units);
      need['buy'] = {
        ...need['buy']! as Map,
        'name': label,
        'cost': unit,
        'supplier_id': 'ali',
        'supplier': 'AliExpress',
        'ali': {'state': 'ok', ...ali},
      };
      return need;
    }

    shop = FakeStockNeedsService(needs: [
      need('pastillas', 'Pastillas de disco B01', 8, 1428, {
        'item_id': '200',
        'sku_id': '1200',
        'units': 10,
        'pack_cost': 14280,
        'shipping_cost': 0,
        'unit_cost': 1428,
        'rating': 4.8,
        'store': 'Tienda 200',
        'variant': 'Color: Resin 10Pairs',
        'brand': 'Delta',
        'why': '2 más por lo mismo',
        'usual': {'brand': 'Alfa', 'unit_cost': 1785},
      }),
      need('maza', 'Maza trasera 32', 1, 49028, {
        'item_id': '700',
        'sku_id': '1700',
        'units': 1,
        'pack_cost': 49028,
        'shipping_cost': 0,
        'unit_cost': 49028,
        ...maza,
      }),
    ])
      ..plan = {
        'saves': 3570,
        'offers': [
          {'need': 'maza', 'option': '800:1800', 'saves': 11186, 'brand': 'Tau'}
        ],
      }
      ..cards = {
        'pastillas': {
          'must': ['Forma B01S, de 2 pistones', 'Sin aletas'],
          'avoid': ['Formas A, G y D'],
          'options': [
            option('200', 'Delta', arrived: 1),
            option('100', 'Alfa',
                units: 4,
                packs: 2,
                pack: 7140,
                rating: 4.9,
                reviews: 75,
                grade: 3.5,
                material: 'semimetálica'),
            option('101', 'Alfa',
                units: 4, packs: 2, pack: 5900, shipping: 4000),
            option('300', null, pack: 12614, trusted: false, reviews: 201),
            option('301', 'Gama', pack: 12900, trusted: false),
            option('400', 'Zeta', trusted: false, doubt: 'compuesto'),
          ],
          'lessons': [
            {'id': 'l1', 'says': 'Sirve Delta', 'by': 'Sol', 'source': 'team'},
            {'id': 'l2', 'says': 'De a 10 sale menos', 'source': 'claude'},
          ],
          // Lo que pasó en una compra contradice lo que dijo alguien.
          'alerts': [
            {'action': 'alert', 'id': 'l1', 'reason': 'Faltó 1 par en octubre'}
          ],
          'sold': [
            {'brand': 'Alfa', 'units': 57},
            {'brand': 'Beta', 'units': 6},
          ],
          'paid': [
            {'packs': 1, 'lines': 7, 'off': 0.045},
            {'packs': 3, 'lines': 14, 'off': 0.189},
          ],
        },
      };
    c = StockNeedsController(service: shop, parts: parts);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.pacific, brightness: brightness),
        home: StockCartPage(
            supplierId: 'ali',
            controller: c,
            cashService: FakeCashAheadService(),
            aliAccount: FakeAliAccountService(
                const {'state': 'none', 'can_connect': true}),
            includeWorkspaceShell: false)));
    await tester.pumpAndSettle();
  }

  Finder inside(String text) => find.descendant(
      of: find.byType(PurchaseChoice), matching: find.textContaining(text));
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Pastillas de disco B01').first);
    await tester.pumpAndSettle();
  }

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final name =
          'eleccion-${phone ? 'telefono' : 'escritorio'}-${brightness.name}';
      testWidgets(name, (tester) async {
        await pump(tester, phone: phone, brightness: brightness);
        // La fila dice por qué es ésa, y cuál otra conviene mirar.
        expect(
            find.text('En vez de Alfa · 2 más por lo mismo ›'), findsOneWidget);
        expect(
            find.text(r'Tau también calza, $11.186 menos ›'), findsOneWidget);
        await captureFrame('$name-carro');
        await open(tester);
        for (final text in [
          'Delta · resina',
          '4,8 ★ · 2.591 reseñas · 5.000+ vendidas',
          'Resin 10Pairs',
          r'En vez de Alfa, a $1.785 cada una',
          // Una por publicación, sin la que ya se compra.
          'También calzan  5',
          'Marca nueva',
          'con envío',
          'Alfa se vende más',
          '57 de 63 en el año',
          'Tienda 200 cumple',
          'De a 3 o más baja otro 19 %',
          'Sirve Delta',
          'Faltó 1 par en octubre',
        ]) {
          expect(inside(text), findsWidgets, reason: text);
        }
        expect(tester.takeException(), isNull);
        await captureFrame(name);
      });
    }
  }

  testWidgets('usar otra la deja dicha, cierra y trae la compra de nuevo',
      (tester) async {
    await pump(tester);
    await open(tester);
    final loads = shop.loads;
    await tester.tap(find.bySemanticsLabel('Usar Alfa').first);
    await tester.pumpAndSettle();
    expect(shop.said, [('pastillas', '100', PurchaseSay.use)]);
    expect(find.byType(PurchaseChoice), findsNothing);
    expect(shop.loads, loads + 1);
  });

  testWidgets('lo que no sirve se dice ahí mismo y se puede olvidar',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tester.tap(find.byTooltip('Más de Alfa').first);
    await tester.pumpAndSettle();
    expect(find.text('No comprar en Tienda 100'), findsOneWidget);
    await tester.tap(find.text('No comprar Alfa'));
    await tester.pumpAndSettle();
    expect(shop.said, [('pastillas', '100', PurchaseSay.notThisBrand)]);
    expect(find.byType(PurchaseChoice), findsOneWidget);
    await tester.tap(find.byTooltip('Olvidar').first);
    await tester.pumpAndSettle();
    expect(shop.retired, ['l1']);
    expect(inside('Sirve Delta'), findsNothing);
  });

  testWidgets('si no se guarda, sigue abierta y lo dice', (tester) async {
    await pump(tester);
    await open(tester);
    shop.writeError = StateError('sin red');
    await tester.tap(find.bySemanticsLabel('Usar Alfa').first);
    await tester.pumpAndSettle();
    expect(find.byType(PurchaseChoice), findsOneWidget);
    expect(shop.said, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('en prueba, la ficha no compara nada', () {
    final card = PurchaseCard.fromMap({
      'key': 'pastillas',
      'mode': 'shadow',
      'must': ['Forma B01S'],
      'options': [option('100', 'Alfa')],
      'lessons': [
        {'id': 'l1', 'says': 'Sirve Alfa', 'source': 'team'}
      ],
    })!;
    expect(card.isEmpty, isTrue);
    expect(card.lessons, isEmpty);
  });

  // Lo que se lee tiene que ser lo que se abre.
  testWidgets('si hoy se compra en otra tienda, muestra ésa', (tester) async {
    await pump(tester, maza: {
      'state': 'out_of_stock',
      'store': 'Tienda 700',
      'variant': 'Color: Silver',
      'other': {
        'item_id': '900',
        'sku_id': '1900',
        'units': 1,
        'pack_cost': 42000,
        'shipping_cost': 0,
        'store': 'Tienda 900',
        'variant': 'Color: Black 32H',
        'counts': true,
      },
    });
    await tester.tap(find.text('Maza trasera 32').first);
    await tester.pumpAndSettle();
    expect(inside('Tienda 900'), findsOneWidget);
    expect(inside('Black 32H'), findsOneWidget);
    expect(inside(r'$42.000'), findsWidgets);
    expect(inside('Tienda 700'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // Nunca se supo dónde se compraba: la que se eligió por calzar va lista, con su
  // marca, y nadie tiene que confirmar que sea «la misma».
  testWidgets('la elegida por calzar no pide confirmación', (tester) async {
    Map<String, Object?> only(bool fits) => {
          'item_id': null,
          'other': {
            'item_id': '900',
            'sku_id': '1900',
            'units': 1,
            'pack_cost': 42000,
            'shipping_cost': 0,
            'store': 'Tienda 900',
            'brand': 'Tau',
            'why': 'Calidad 4,5 por lo mismo',
            'counts': true,
            'fits': fits,
          },
        };
    await pump(tester, maza: only(true));
    expect(find.textContaining('Por confirmar'), findsNothing);
    expect(find.text('Tau · Calidad 4,5 por lo mismo ›'), findsOneWidget);
    expect(find.textContaining('en otra'), findsNothing);
    expect(find.textContaining('≈'), findsNothing);
    await tester.tap(find.text('Maza trasera 32').first);
    await tester.pumpAndSettle();
    expect(inside('Tau'), findsWidgets);
    expect(inside('Tienda 900'), findsOneWidget);
    expect(inside('Calidad 4,5 por lo mismo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, maza: only(false));
    expect(find.textContaining('Por confirmar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Lo que la compra entera dejó fuera no se paga sin que nadie lo pida.
  testWidgets('lo que se dejó fuera dice por qué, y «Llevar» lo suma',
      (tester) async {
    await pump(tester, maza: {
      'state': 'skipped',
      'why': r'En Chile sale $900 menos',
      'store': 'Tienda 700',
    });
    final total = find.byKey(const ValueKey('cart-total'));
    String paid() => tester
        .widget<Text>(find
            .descendant(of: total, matching: find.byType(Text), matchRoot: true)
            .first)
        .data!;
    expect(paid(), r'$14.280');
    expect(find.textContaining('No va en esta compra'), findsOneWidget);
    expect(find.textContaining(r'En Chile sale $900 menos'), findsOneWidget);
    // La base contesta que ahora sí va.
    final buy = shop.needs.last['buy']! as Map;
    buy['ali'] = {...buy['ali']! as Map, 'state': 'ok'}..remove('why');
    shop.rebuy = (_) => StockNeedBuy.fromMap(buy);
    await tester.tap(find.text('Llevar ›'));
    await tester.pumpAndSettle();
    expect(shop.saves.single.needKey, 'maza');
    expect(shop.saves.single.quantity, 1);
    expect(find.text('Llevar ›'), findsNothing);
    expect(paid(), r'$63.308');
    expect(tester.takeException(), isNull);
  });

  testWidgets('lo que se paga de menos va bajo el total', (tester) async {
    await pump(tester);
    expect(find.text(r'$3.570 menos que lo de siempre'), findsOneWidget);
  });
}
