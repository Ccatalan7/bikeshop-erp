import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart_row.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';

/// El pedido de AliExpress es una compra: qué va en ella, qué queda aparte y qué
/// conviene sumar para el cupón que sigue. Todo inventado.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> listing(
          {String state = 'ok',
          int pack = 1,
          double price = 10000,
          double shipping = 0,
          Map<String, Object?>? other}) =>
      {
        'state': state,
        'item_id': '1005000000000001',
        'sku_id': '12000001',
        'units': pack,
        'pack_cost': price,
        'shipping_cost': shipping,
        'unit_cost': price / pack,
        'stock': 90,
        if (other != null) 'other': other,
      };

  Map<String, Object?> need(String key, int units,
      {Map<String, Object?>? ali,
      double cost = 7000,
      double perMonth = 4,
      int have = 0,
      int topup = 0,
      String supplier = 'ali'}) {
    final need = FakeStockNeedsService.need(key, 'Cosa $key',
        suggest: units,
        topup: topup,
        have: have,
        perMonth: perMonth,
        state: units > 0 ? 'none' : 'ok');
    need['buy'] = {
      ...need['buy']! as Map,
      'cost': cost,
      'supplier_id': supplier,
      'supplier': supplier == 'ali' ? 'AliExpress' : 'Distribuidora Norte',
      if (ali != null) 'ali': ali,
    };
    return need;
  }

  Map<String, Object?> campaign(List<(String, num, num)> codes) => {
        'starts_on': '2027-01-01',
        'ends_on': '2027-01-07',
        'off': 0.1,
        'open': true,
        'coupons': [
          for (final (code, off, over) in codes)
            {'code': code, 'off': off, 'over': over},
        ],
      };

  late FakeStockNeedsService shop;
  Future<StockNeedsController> load(List<Map<String, Object?>> needs,
      {Map<String, Object?>? sale,
      List<Map<String, Object?>> jobs = const []}) async {
    shop = FakeStockNeedsService(needs: needs)..sale = sale;
    final parts = JobPartsService(gateway: FakeJobPartsGateway([...jobs]));
    final controller = StockNeedsController(service: shop, parts: parts);
    addTearDown(parts.dispose);
    addTearDown(controller.dispose);
    await controller.load();
    return controller;
  }

  StockOrder of(StockNeedsController c, String supplier) =>
      c.orders.firstWhere((order) => order.supplierId == supplier);
  List<String> keys(Iterable<StockOrderLine> lines) =>
      [for (final line in lines) line.need.key];

  test('lo que no tiene dónde comprarse va aparte y no se suma', () async {
    final c = await load([
      need('maza', 1, ali: listing(price: 40000)),
      need('collarin', 2),
      need('disco', 2, ali: listing(state: 'out_of_stock')),
      need('camara', 3, supplier: 'norte'),
    ]);
    final order = of(c, 'ali');
    expect(keys(order.lines), ['maza']);
    expect([for (final line in order.apart) line.needKey],
        unorderedEquals(['collarin', 'disco']));
    expect(order.payable, 40000);
    expect(order.hasTotal, isTrue);
    final rows = stockCartRows(order,
        needFor: c.needFor, now: DateTime.utc(2027, 1, 2, 15));
    expect({
      for (final row in rows)
        if (row.isOut) row.need!.key: row.blocked,
    }, {
      'collarin': 'Sin publicación',
      'disco': 'Sin stock',
    });
    // A los demás proveedores se les pide todo.
    expect(keys(of(c, 'norte').lines), ['camara']);
    expect(of(c, 'norte').apart, isEmpty);
  });

  test('si nada se puede comprar ahí, el pedido es como cualquiera', () async {
    final order = of(await load([need('collarin', 2)]), 'ali');
    expect(keys(order.lines), ['collarin']);
    expect(order.apart, isEmpty);
    expect(order.payable, 14000);
  });

  test('agotada donde siempre, va en la otra con su paquete y su precio',
      () async {
    final c = await load([
      need('disco', 3,
          ali: listing(state: 'out_of_stock', other: {
            'item_id': '1005000000000777',
            'sku_id': '12000777',
            'units': 2,
            'packs': 2,
            'pack_cost': 9000,
            'shipping_cost': 500,
            'stock': 30,
          })),
    ]);
    final order = of(c, 'ali');
    expect(order.lines.single.units, 4, reason: 'Viene de a dos');
    expect(order.payable, 18500);
    final step =
        aliPurchaseSteps(c, order, now: DateTime.utc(2027, 1, 2, 15)).single;
    expect((step.itemId, step.skuId, step.packs, step.units),
        ('1005000000000777', '12000777', 2, 4));
  });

  test('de una publicación no se compra más de lo que le queda', () async {
    Map<String, Object?> two({Map<String, Object?>? other}) =>
        {...listing(pack: 2, price: 9000, other: other), 'stock': 2};
    final other = {
      'item_id': '1005000000000777',
      'sku_id': '12000777',
      'units': 2,
      'pack_cost': 9500,
      'shipping_cost': 0,
      'stock': 30,
    };
    final maza = need('maza', 1, ali: listing(price: 40000));
    final enough = of(await load([maza, need('disco', 4, ali: two())]), 'ali');
    expect((enough.payable, enough.apart.length), (58000, 0));
    // Tres paquetes no hay: en la otra, si existe; si no, aparte y con su motivo.
    final there =
        of(await load([maza, need('disco', 6, ali: two(other: other))]), 'ali');
    expect((there.payable, there.apart.length), (68500, 0));
    final c = await load([maza, need('disco', 6, ali: two())]);
    final out = of(c, 'ali');
    expect((out.payable, out.apart.single.needKey), (40000, 'disco'));
    expect(
        stockCartRows(out,
                needFor: c.needFor, now: DateTime.utc(2027, 1, 2, 15))
            .last
            .blocked,
        'Quedan 4 en AliExpress');
  });

  test('la publicación elegida que se agotó deja de cubrir lo que falta',
      () async {
    final c = await load([need('disco', 4, ali: listing(price: 9000))]);
    StockCartLine chosen(String state) => StockCartLine.fromMap({
          'id': 'elegida',
          'kind': 'listing',
          'supplier_id': 'ali',
          'need_key': 'disco',
          'quantity': 4,
          'revision': 1,
          'listing': const {
            'item_id': '1005000000000303',
            'variant_key': 'sku:12000303',
            'title': 'Disco elegido',
            'pack_size': 1,
            'price': 8000,
            'shipping': 0,
            'currency': 'CLP',
            'verdict': 'match',
          },
          'official': {
            ...listing(price: 8000),
            'state': state,
            'item_id': '1005000000000303',
          },
        });
    Future<StockOrder> having(String state) async {
      final line = chosen(state);
      shop.cart
        ..clear()
        ..[line.key] = line;
      await c.load();
      return of(c, 'ali');
    }

    final bought = await having('ok');
    expect((bought.lines.length, bought.added.length), (0, 1));
    final gone = await having('out_of_stock');
    expect(keys(gone.lines), ['disco']);
    expect(gone.apart.single.title, 'Disco elegido');
    // De la que no se alcanzó a leer no se sabe: no se pide dos veces.
    final unread = await having('unread');
    expect(unread.lines, isEmpty);
  });

  group('el cupón que sigue', () {
    final sale = campaign([('A', 5000, 45000), ('B', 12000, 55000)]);

    test('se ofrece lo que menos suma y nada que quede guardado', () async {
      final c = await load([
        need('maza', 1, ali: listing(price: 40000), perMonth: 1),
        need('disco', 4, ali: listing(pack: 2, price: 9000), have: 1),
      ], sale: sale);
      final order = of(c, 'ali');
      // 58.000 con IVA son 48.739 sin él: alcanza el primero.
      expect((order.coupon?.code, order.payable), ('A', 58000 - 5950));
      final boost = order.boost!;
      expect((boost.line.need.key, boost.units, boost.coupon.code),
          ('disco', 2, 'B'));
      // 67.000 menos 14.280, contra lo que ya se pagaba.
      expect(boost.more, closeTo(52720 - 52050, 0.01));
      expect(
          stockBoostWords(boost), r'2 más por $670 · el cupón pasa a $14.280');
      await c.addBoost(order, boost);
      expect(of(c, 'ali').lines.last.quantity, 6);
      expect(of(c, 'ali').payable, 52720);
      expect(of(c, 'ali').boost, isNull);
    });

    test('no se infla el pedido: ni con lo caro ni con lo que no rota',
        () async {
      // Sale lo mismo que el descuento, o dura más de ocho meses.
      for (final thing in [
        need('maza', 1, ali: listing(price: 58000), perMonth: 0.1),
        need('disco', 1, ali: listing(price: 58000), perMonth: 30),
      ]) {
        final order = of(await load([thing], sale: sale), 'ali');
        expect(order.coupon?.code, 'A');
        expect(order.boost, isNull, reason: '${thing['key']}');
      }
    });

    test('un total justo en el mínimo alcanza el código', () async {
      // 11.900 con IVA son 10.000, y partido en dos la cuenta da 9.999,99….
      final exact = campaign([('A', 1000, 10000)]);
      final order = of(
          await load([
            need('a', 1, ali: listing(price: 1020 * 1.19)),
            need('b', 1, ali: listing(price: 8980 * 1.19)),
          ], sale: exact),
          'ali');
      expect(order.coupon?.code, 'A');
      expect(order.payable, closeTo(10710, 0.01));
    });

    test('si hoy nada se puede comprar, no se ofrece sumar nada', () async {
      final order = of(
          await load([
            need('collarin', 1, cost: 50000),
            need('disco', 0, ali: listing(price: 9000), topup: 1),
          ], sale: sale),
          'ali');
      expect(order.apart, isEmpty);
      expect(order.boost, isNull);
    });

    test('sin campaña abierta no hay nada que alcanzar', () async {
      final order =
          of(await load([need('maza', 1, ali: listing(price: 58000))]), 'ali');
      expect(order.boost, isNull);
      expect(order.coupon, isNull);
    });
  });

  test('el repuesto de un trabajo va en la compra, o aparte si no hay dónde',
      () async {
    Map<String, Object?> bought([Map<String, Object?>? ali]) => {
          'supplier_id': 'ali',
          'supplier': 'AliExpress',
          'cost': 7000,
          if (ali != null) 'ali': ali,
        };
    final c = await load([
      need('maza', 1, ali: listing(price: 40000)),
    ], jobs: [
      partsJob('t1', parts: [
        jobPart('freno', 'Freno hidráulico',
            buy: bought(listing(price: 21000))),
        jobPart('palanca', 'Palanca de freno', buy: bought()),
      ]),
    ]);
    final order = of(c, 'ali');
    expect([for (final job in order.jobs) job.part.id], ['freno']);
    expect([for (final line in order.apart) line.jobPartId], ['palanca']);
    expect(order.payable, 61000);
    expect(aliPurchaseSteps(c, order, now: DateTime.utc(2027, 1, 2, 15)).length,
        2);
    // Necesita tres y el paquete trae dos: llegan cuatro, y eso se cuenta.
    final pads = of(
        await load([
          need('maza', 1, ali: listing(price: 40000)),
        ], jobs: [
          partsJob('t2', parts: [
            jobPart('pastillas', 'Pastillas',
                quantity: 3, buy: bought(listing(pack: 2, price: 5000))),
          ]),
        ]),
        'ali');
    expect((pads.jobs.single.quantity, pads.jobs.single.units), (3, 4));
    expect((pads.units, pads.payable), (5, 50000));
    // Sacarlo del pedido lo saca de la compra, y se puede devolver.
    c.toggleJob(order.jobs.single);
    await pumpEventQueue();
    final without = of(c, 'ali');
    expect(without.jobs.single.included, isFalse);
    expect(without.payable, 40000);
    expect(
        aliPurchaseSteps(c, without, now: DateTime.utc(2027, 1, 2, 15))
            .single
            .title,
        'Cosa maza');
  });

  test('cuando la compra queda registrada, el pedido se lee de nuevo',
      () async {
    final c = await load([need('maza', 1, ali: listing(price: 40000))]);
    final order = of(c, 'ali');
    final run = AliPurchaseRun(
        aliPurchaseSteps(c, order, now: DateTime.utc(2027, 1, 2, 15)));
    addTearDown(run.dispose);
    final loads = shop.loads;
    run.bought(AliRunState.reading);
    run.bought(AliRunState.unpaid);
    await pumpEventQueue();
    expect(shop.loads, loads, reason: 'Sin pagar todavía falta');
    shop.needs = [need('maza', 0, ali: listing(price: 40000), have: 1)];
    run.bought(AliRunState.done, orderId: 'compra');
    await pumpEventQueue();
    expect(shop.loads, loads + 1);
    expect(c.orders.where((o) => o.isNotEmpty), isEmpty);
  });
}
