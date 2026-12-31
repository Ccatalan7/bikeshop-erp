import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_forecast.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need_copy.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_order_panel.dart'
    show stockOrderJobDetail;
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/fake_supplier_dues_gateway.dart';

/// Lo que no puede faltar: «hay productos que simplemente se compran para
/// clientes… pero hay cosas que sí o sí no pueden faltar» (dueño, 2026-12-16).
void main() {
  late FakeStockNeedsService service;
  late StockNeedsController stock;

  setUp(() async {
    service = FakeStockNeedsService();
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    stock = StockNeedsController(service: service, parts: parts);
    addTearDown(stock.dispose);
    await stock.load();
  });

  StockNeed need(String key) =>
      stock.needs!.firstWhere((need) => need.key == key);

  test('cada cosa va en su grupo, lo que no queda primero', () {
    final groups = stockGroups(
      stock.needs!.where((need) => need.rhythm == StockRhythm.always),
    );
    expect(
      [
        for (final (group, needs) in groups)
          '${group.label}: ${needs.map((need) => need.key).join(' ')}',
      ],
      [
        'Falta: camara:27.5:auto adaptador-valvula camara:29:francesa',
        'Justo: cadena:6-8',
        'Por mirar: piola:freno',
        'Sobra: eje:trasero:perforado',
        'Bien: camara:29:auto parche disco:160 neumatico:26:mtb:economico',
      ],
    );
    expect(stockGroupOf(need('cadena:12')), StockNeedGroup.gone,
        reason: 'lo que se compra a pedido no falta: no queda');
  });

  test('en Falta manda el margen esperado aunque otra se haya agotado',
      () async {
    expect(stock.forecastEnabled, isFalse);
    service.forecastEnabled = true;
    service.needs[0]['worth'] = '0.18';
    service.needs[1]['worth'] = 0.95;
    service.needs[2]['worth'] = 0.18;
    await stock.load();
    expect(stock.forecastEnabled, isTrue);
    final ranked = stockGroups(stock.needs!).first.$2;
    expect(ranked.map((n) => n.key),
        ['camara:29:francesa', 'camara:27.5:auto', 'adaptador-valvula']);
    final result = StockNeeds(needs: ranked, forecastEnabled: true)
        .withNeed(ranked.last.copyWith(seen: StockSeen.low));
    expect(result.needs.last.worth, 0.18);
    expect(result.forecastEnabled, isTrue);
  });

  test('hasta dónde alcanza con IVA y compras elegidas fuera de Falta', () {
    final ranked = stockGroups(stock.needs!).first.$2;
    String? cut(int budget) => StockNeedsController.firstOverBudget(
        stock.orders, ranked, (total) => total > budget);
    expect(cut(23799), 'camara:27.5:auto');
    expect(cut(23800), 'adaptador-valvula');
    expect(cut(34510), isNull);
    stock.toggle(need('cadena:6-8'));
    expect(cut(34510), 'camara:27.5:auto');
    stock.toggle(ranked.first);
    expect(cut(34510), isNull);
  });

  test('un costo desconocido no equivale a cero pesos', () async {
    (service.needs.first['buy'] as Map).remove('cost');
    await stock.load();
    expect(
        StockNeedsController.firstOverBudget(stock.orders,
            stockGroups(stock.needs!).first.$2, (total) => total > 1),
        isNull);
  });

  test('detalle: distingue la semana en cero, el evento y la ficha sin dato',
      () {
    final data = StockForecast.fromMap(const {
      'key': 'need',
      'every_days': 9,
      'lead_days': 3,
      'per_month': '0.75',
      'raw_per_month': 2.3,
      'weeks': [
        {'from': '2026-12-10', 'units': 0, 'stockout': true},
        {'from': '2026-12-17', 'units': 5, 'event': 'Cicletada'},
      ],
      'fit': {
        'products': 4,
        'facts': [
          {
            'key': 'diameter',
            'label': 'Diámetro',
            'value': '180',
            'unit': 'mm',
            'matches': 3,
            'written': 3,
            'decisive': true,
          }
        ],
        'missing': [
          {'product_id': 'p', 'name': 'Disco'}
        ]
      },
      'events': [
        {
          'name': 'Cicletada',
          'day': '2027-12-19',
          'order_by': '2027-12-03',
          'units': 3
        }
      ],
    });
    expect(data.weeks.first.stockout, isTrue);
    expect(data.weeks.first.event, isNull);
    expect(data.weeks.last.event, 'Cicletada');
    expect(data.fit.facts.single.written, 3);
    expect(data.fit.facts.single.decisive, isTrue);
    expect(data.fit.missing.single.id, 'p');
    expect(data.events.single.orderBy, DateTime(2027, 12, 3));
    expect(data.perMonth, .75);
    expect(data.rawPerMonth, 2.3);
    expect(data.everyDays + data.leadDays, 12);
  });

  test('cuánto alcanza se dice en semanas, meses o años', () {
    expect(
        <double>[0, 0.1, 0.25, 0.9, 1.6, 2.4, 14, 41].map(stockLasts).toList(),
        [
          'Nada',
          'Días',
          '1 semana',
          '4 semanas',
          '7 semanas',
          '2 meses',
          '14 meses',
          '3 años'
        ]);
    expect(stockLasts(null), isNull);
    expect([2.2, 3.0, 0.3].map(stockNumber), ['2,2', '3', '0,3']);
  });

  test('cada cuánto se vende se dice como se habla', () {
    expect([
      for (final n in [8.8, 3.0, 2.35, 1.0, 0.7, 0.52, 0.26, 0.09, 0.0])
        stockPace(n)
    ], [
      '9 al mes',
      '3 al mes',
      '2,4 al mes',
      '1 al mes',
      'cada 6 semanas',
      'cada 2 meses',
      'cada 4 meses',
      'una al año',
      '—',
    ]);
  });

  StockNeed sells(double perMonth,
          {int have = 0,
          double coming = 0,
          double cost = 1000,
          bool eye = false}) =>
      StockNeed.fromMap({
        'key': 'k',
        'label': 'K',
        'by_eye': eye,
        'per_month': perMonth,
        'have': have,
        'coming': coming,
        'buy': {'product_id': 'p', 'name': 'P', 'cost': cost, 'price': 2380},
      })!;

  test('cuándo vuelve la plata: lo que hay, y las que pagan el costo', () {
    // Se vende a 2.000 netos: con dos se paga lo que costaron cuatro.
    expect(sells(4).returnsIn(4), 0.5);
    expect(sells(4, have: 2, coming: 4).returnsIn(4), 2);
    expect(sells(.25).returnsIn(1), 4);
    expect(sells(4).returnsIn(0), isNull);
    expect(sells(0).returnsIn(1), isNull);
    expect(sells(4, cost: 2000).returnsIn(1), isNull,
        reason: 'lo que no deja nada no vuelve');
    expect(sells(4, eye: true).returnsIn(1), isNull);
  });

  test('por qué espera, en una línea', () {
    String why(StockNeed need) => stockWaits(need, 40000).split(':').first;
    expect(why(sells(.1, cost: 1500)), 'Caro y lento');
    expect(why(sells(.1, cost: 900)), 'Se vende poco');
    expect(why(sells(2, cost: 1500)), 'Lo demás vuelve antes');
    expect(why(sells(.1, have: 1, cost: 1500)), 'Todavía queda');
    expect(why(sells(.1, coming: 1)), 'Ya viene');
    expect(stockWaits(sells(.1), null),
        'Se vende poco: espera con el mes apretado');
  });

  test('una fecha lleva el año sólo cuando no es de éste', () {
    final now = DateTime.utc(2026, 12, 16, 13, 32);
    expect(stockDay(DateTime.parse('2026-10-27'), now: now), '27 oct');
    expect(stockDay(DateTime.parse('2025-06-03'), now: now), '3 jun 2025');
    // De noche en Chile ya es el otro día en UTC: manda el reloj del taller.
    expect(
        stockDay(DateTime.parse('2026-12-16T01:30:00Z'), now: now), '15 dic');
    expect(stockSeenAgo(DateTime.utc(2026, 12, 13, 15), now: now),
        'visto hace 3 días');
  });

  test('un nombre a gritos baja la voz sin tocar medidas ni modelos', () {
    expect(stockProductName('CAMARA UNO 27.5X1.75/2.4 AV 48MM'),
        'Camara UNO 27.5X1.75/2.4 AV 48MM');
    expect(stockProductName('Cámara Dos 29 FV48'), 'Cámara Dos 29 FV48');
  });

  group('el pedido', () {
    test('se arma solo con lo que falta, por proveedor', () {
      expect(
        [
          for (final order in stock.orders)
            '${order.supplier} ${order.net.round()}: '
                '${order.lines.map((line) => '${line.quantity} ${line.need.key}').join(', ')}'
                ' + ${order.extras.map((line) => '${line.quantity} ${line.need.key}').join(', ')}',
        ],
        [
          'Distribuidora Norte 27500: 8 camara:27.5:auto, 3 camara:29:francesa'
              ' + 6 cadena:6-8',
          'Tienda de afuera 1500: 5 adaptador-valvula + ',
        ],
      );
    });

    test('sumar, sacar y cambiar la cantidad', () {
      stock.toggle(need('cadena:6-8'));
      expect(stock.quantityOf(need('cadena:6-8')), 6);
      stock.toggle(need('camara:27.5:auto'));
      expect(stock.quantityOf(need('camara:27.5:auto')), 0);
      expect(stock.orders.first.extras.map((line) => line.need.key),
          contains('camara:27.5:auto'),
          reason: 'lo que se sacó queda a la vista para volver a sumarlo');
      stock.setQuantity(need('camara:29:francesa'), -4);
      expect(stock.quantityOf(need('camara:29:francesa')), 0);
      stock.toggle(need('camara:29:auto'));
      expect(stock.quantityOf(need('camara:29:auto')), 1,
          reason: 'algo que no falta parte en uno');
    });

    test('elegir otro producto lo pasa a su proveedor', () {
      final camera = need('camara:27.5:auto');
      stock.pick(camera, camera.products[1]);
      final outside = stock.orders.first;
      expect(outside.supplier, 'Tienda de afuera',
          reason: 'y ahora su pedido es el más grande');
      expect(outside.lines.map((line) => line.buy.productId), contains('otra'));
      stock.pick(camera, camera.products[2]);
      expect(stock.buyOf(camera)!.productId, 'otra',
          reason: 'sin proveedor no se puede pedir');
    });

    test('el mensaje trae cada línea como la base la reconoce', () {
      final message = stock.orders.first.message(greeting: 'Ana');
      expect(message, startsWith('Hola Ana, ¿me puede reservar esto'));
      expect(
          message,
          contains(
              '• 8 × CAMARA UNO 27.5X1.75/2.4 AV 48MM (SKU-camara:27.5:auto)'));
      // `stock_need_ask_sent_internal` (20261216193000) busca esto mismo.
      expect(RegExp(r'\d+ × ').allMatches(message), hasLength(2));
      expect(stock.orders.last.message(), startsWith('Hola, ¿me puede'));
    });

    test('lo que quedó debiendo va al final, y no parece otra línea', () {
      final message = stock.orders.first.message(
        dues: SupplierDue.listFrom([
          dueMoney('a'),
          duePiece('b', 'Biela izquierda'),
        ]),
      );
      expect(
          message,
          endsWith('\n\nQuedaron de antes \$6.000 a favor (factura 9001) y 1 '
              'biela izquierda que faltó en la factura 9002: ¿los puede '
              'considerar en este pedido?\n\n¿Me confirma si lo tiene y el '
              'total? Gracias.'));
      expect(RegExp(r'\d+ × ').allMatches(message), hasLength(2));
    });

    test('«Ya lo pedí» lo pasa a lo que viene', () async {
      stock.setQuantity(need('adaptador-valvula'), 10);
      final ids = await stock.ask(stock.orders.last, inChat: false);
      expect(service.commands, ['ask afuera p-adaptador-valvula×10 sin chat']);
      expect(need('adaptador-valvula').incoming, 10);
      expect(
          stock.orders.map((order) => order.supplier), ['Distribuidora Norte']);
      await stock.cancelAsks('afuera', ids!);
      expect(service.commands.last, 'cancel nuevo-p-adaptador-valvula');
    });

    test('escrito en el chat sigue en el pedido hasta que sale', () async {
      stock.setQuantity(need('camara:27.5:auto'), 12);
      await stock.ask(stock.orders.first, inChat: true);
      expect(service.commands.single,
          'ask norte p-camara:27.5:auto×12 p-camara:29:francesa×3 chat-norte');
      await stock.load();
      expect(stock.orders.first.lines, hasLength(2));
      service.arrive({'p-camara:27.5:auto': 12, 'p-camara:29:francesa': 3});
      await stock.load();
      expect(
          stock.orders.where((order) => order.lines.isNotEmpty).single.supplier,
          'Tienda de afuera',
          reason: 'la cantidad que alguien había puesto no lo vuelve a pedir');
    });
  });

  group('a cuánto sale hoy', () {
    final now = DateTime.utc(2026, 12, 29, 23);
    StockNeedBuy buy(Map<String, Object?> costs) => StockNeedBuy.fromMap({
          'product_id': 'p',
          'name': 'Cámara',
          'cost': 3800,
          'bought_on': '2026-10-30',
          'supplier': 'Distribuidora Norte',
          ...costs,
        })!;

    test('el precio dice de dónde y de cuándo es, y lo que se pagó antes', () {
      final file = buy({
        'cost_from': 'file',
        'cost_on': '2026-12-29',
        'paid': 3000,
      });
      expect(stockCostSource(file, now: now), 'Su archivo · hoy');
      expect(file.paidBefore, 3000);
      expect(stockChange(file.change), '27 %');
      expect(
          stockCostSource(buy({'cost_from': 'store', 'cost_on': '2026-12-28'}),
              now: now),
          'Su tienda · ayer');
      expect(
          stockCostSource(buy({'cost_from': 'quote', 'cost_on': '2026-12-22'}),
              now: now),
          'Su cotización · 22 dic');
      // Sin nada más nuevo, manda la compra, y ella misma es lo de antes.
      expect(stockCostSource(buy({}), now: now), 'Última compra · 30 oct');
      expect(buy({}).paidBefore, 3800);
      expect(buy({}).change, isNull);
      expect(
          stockCostSource(buy({'bought_on': null}), now: now), 'Por confirmar');
      expect(buy({'bought_on': null}).paidBefore, isNull);
    });

    test('un cambio chico no se marca', () {
      expect(stockChange(0.02), isNull);
      expect(stockChange(-0.05), '5 %');
      expect(stockChange(null), isNull);
    });

    test('de hace más de un año, o sin fecha, hay que confirmarlo', () {
      expect(stockCostIsFresh(DateTime(2026, 2), now: now), isTrue);
      expect(stockCostIsFresh(DateTime(2025, 6), now: now), isFalse);
      expect(stockCostIsFresh(null, now: now), isFalse);
      // Se compró hace dos años y su archivo dice cuánto es hoy.
      final known = buy({
        'bought_on': '2024-10-30',
        'cost_from': 'file',
        'cost_on': '2026-12-29',
      });
      expect(stockCostIsFresh(known.costOn, now: now), isTrue);
    });

    test('igual o mejor por menos cuenta con el precio de hoy, si lo tiene',
        () {
      Map<String, Object?> product(String id, double cost, String on,
              [Map<String, Object?> costs = const {}]) =>
          {
            'id': id,
            'name': id,
            'cost': cost,
            'bought_on': on,
            'supplier_id': 'norte',
            'brand_id': 'marca-$id',
            'grade': {'value': 4},
            ...costs,
          };
      Map<String, double> savings(Map<String, Object?> costs) {
        final need = StockNeed.fromMap({
          'key': 'k',
          'label': 'K',
          'buy': {'product_id': 'cara', 'name': 'cara', 'cost': 3000},
          'products': [
            product('cara', 3000, '2026-10-30'),
            product('otra', 2000, '2024-01-10', costs),
          ],
        })!;
        return stockSavings(need, need.buy, now: now);
      }

      expect(savings({}), isEmpty, reason: 'un costo de 2024 no compara');
      const today = {'cost_from': 'file', 'cost_on': '2026-12-29'};
      expect(savings(today), {'otra': 1000});
      expect(savings({...today, 'gone': true}), isEmpty);
    });
  });

  group('lo que su proveedor no tiene o ya debe', () {
    const tube = 'camara:27.5:auto';
    Future<void> put(Map<String, Object?> need) async {
      // Una lectura que ya partió traería la lista de antes.
      await pumpEventQueue();
      service.needs = [need, ...service.needs.skip(1)];
      await stock.load();
    }

    Map<String, Object?> missing(
            {Map<String, Object?> costs = const {},
            List<Map<String, Object?>> late = const [],
            int suggest = 8,
            int topup = 0}) =>
        FakeStockNeedsService.need(tube, 'Cámara 27.5, válvula auto',
            have: 0,
            perMonth: 3.7,
            suggest: suggest,
            topup: topup,
            costs: costs,
            late: late);

    List<String> inOrder(String supplier) => [
          for (final order in stock.orders)
            if (order.supplierId == supplier)
              for (final line in order.lines) line.need.key,
        ];
    List<String> extras(String supplier) => [
          for (final order in stock.orders)
            if (order.supplierId == supplier)
              for (final line in order.extras) line.need.key,
        ];

    test('sigue faltando y no va sola en su pedido', () async {
      await put(missing(costs: {'gone': true}));
      expect(stockGroupOf(need(tube)), StockNeedGroup.missing);
      expect(stockHeld(need(tube)), 'Distribuidora Norte hoy no tiene');
      expect(stock.quantityOf(need(tube)), 0);
      expect(inOrder('norte'), ['camara:29:francesa']);
      expect(extras('norte'), ['cadena:6-8'],
          reason: 'ofrecérsela a quien no la tiene no sirve');
      // Ni lo que todavía alcanza.
      await put(missing(costs: {'gone': true}, suggest: 0, topup: 6));
      expect(extras('norte'), ['cadena:6-8']);
    });

    test('si dejó de traer la marca, la nombra', () async {
      await put(missing(costs: {'gone': true, 'gone_brand': 'Andina'}));
      expect(stockHeld(need(tube)), 'Distribuidora Norte ya no trae Andina');
      expect(stock.quantityOf(need(tube)), 0);
      expect(need(tube).products.first.asBuy?.goneBrand, 'Andina',
          reason: 'elegida a mano, lo sigue diciendo');
    });

    test('pedírsela igual lo decide una persona, y sacarla la deja como estaba',
        () async {
      await put(missing(costs: {'gone': true}));
      stock.toggle(need(tube));
      await Future<void>.delayed(Duration.zero);
      expect(stock.quantityOf(need(tube)), 8);
      expect(inOrder('norte'), [tube, 'camara:29:francesa']);
      stock.toggle(need(tube));
      await Future<void>.delayed(Duration.zero);
      // Un cero guardado diría que no se pide, y no volvería cuando le llegue.
      expect(service.cart, isEmpty);
      expect(stock.quantityOf(need(tube)), 0);
      expect(stock.takeNotice(), isNull, reason: 'no estaba en ningún pedido');
      await put(missing());
      expect(inOrder('norte'), contains(tube));
    });

    test('otro que la vende la ofrece, y dice por qué', () async {
      service.orderOffers = [
        FakeStockNeedsService.offer(tube, 'Cámara Dos 27.5',
            supplier: 'afuera',
            usual: 'Distribuidora Norte',
            sooner: 30,
            units: 6),
      ];
      await put(missing(costs: {'gone': true}));
      await Future<void>.delayed(Duration.zero);
      StockOrder outside() =>
          stock.orders.firstWhere((order) => order.supplierId == 'afuera');
      final offered = outside().offers.single;
      expect(stockOfferWhy(offered, named: true),
          'Distribuidora Norte hoy no tiene');
      await stock.take(offered);
      expect(inOrder('afuera'), contains(tube));
      expect(stock.takeNotice(), isNull,
          reason: 'no sale de ningún otro pedido');
      // Sacarla de ahí la vuelve a dejar como estaba.
      final taken =
          outside().lines.firstWhere((line) => line.need.key == tube).edit;
      expect(await stock.editInOrder(taken, 0), isTrue);
      expect(service.cart, isEmpty);
      expect(stock.takeNotice(), isNull);
      expect(outside().offers, hasLength(1));
      // Si el de siempre la tiene, lo que importa es cuándo llega.
      await put(missing());
      expect(stockOfferWhy(outside().offers.single), 'llega 30 días antes');
    });

    test('una caja atrasada dice cuántas, de quién y desde cuándo', () async {
      Map<String, Object?> late(String id, num units,
              {String supplier = 'Distribuidora Norte',
              String on = '2026-12-10'}) =>
          {
            'order_id': id,
            'units': units,
            'supplier': supplier,
            'asked_on': on,
            'due_on': '2026-12-17',
          };
      final now = DateTime.utc(2026, 12, 29, 23);
      await put(missing(late: [late('pedido-1', 5), late('pedido-2', 3)]));
      expect(need(tube).held, isTrue);
      expect(stockHeld(need(tube), now: now),
          '8 atrasadas · Distribuidora Norte · 10 dic');
      expect(stockHeld(need(tube)), '8 atrasadas · Distribuidora Norte');
      expect(stockLate(1, null, null), '1 atrasada');
      expect(stock.quantityOf(need(tube)), 0,
          reason: 'no se le pide solo de nuevo a quien la debe');
      expect(need(tube).incoming, 0);
      // Si la debe otro, a éste se le pide.
      await put(
          missing(late: [late('pedido-1', 5, supplier: 'Tienda de afuera')]));
      expect(stockHeld(need(tube), now: now), isNull);
      expect(stock.quantityOf(need(tube)), 8);
    });

    test('«No viene» la vuelve a pedir, y se puede deshacer', () async {
      await put(missing(late: [
        {
          'order_id': 'pedido-1',
          'units': 5,
          'supplier': 'Distribuidora Norte',
          'asked_on': '2026-12-10',
        }
      ]));
      expect(await stock.closeOrder(tube, 'pedido-1'), isNull);
      expect(need(tube).late, isEmpty);
      expect(inOrder('norte'), contains(tube));
      expect(await stock.closeOrder(tube, 'pedido-1', reopen: true), isNull);
      expect(inOrder('norte'), isNot(contains(tube)));
      expect(service.commands, ['close pedido-1', 'reopen pedido-1']);
      service.writeError = StateError('sin red');
      expect(await stock.closeOrder(tube, 'pedido-1'), isNotNull);
    });
  });

  test('lo que espera un trabajo va primero en el pedido a ese proveedor',
      () async {
    final parts = JobPartsService(
      gateway: FakeJobPartsGateway([
        partsJob('j1', who: 'Marina', parts: [
          jobPart('volante', 'Volante 46D', buy: partBuy(cost: 13000)),
          // Lo que ya viene, o no se sabe a quién comprar, no se pide aquí.
          jobPart('manilla', 'Manilla', step: 'ordered', order: partOrder()),
          jobPart('pata', 'Una pata', inCatalog: false),
        ]),
        partsJob('j2', who: 'Mateo', parts: [
          // El mismo producto que ya falta para tener.
          jobPart('camara', 'Cámara 27.5',
              quantity: 2, buy: partBuy(cost: 2500))
            ..['product'] = {'id': 'p-camara:27.5:auto', 'sku': 'SKU-C'},
        ]),
      ]),
    );
    addTearDown(parts.dispose);
    final stock = StockNeedsController(service: service, parts: parts);
    addTearDown(stock.dispose);
    await stock.load();
    final order = stock.orders.first;
    expect(
        StockNeedsController.firstOverBudget(stock.orders,
            stockGroups(stock.needs!).first.$2, (total) => total > 34510),
        'camara:27.5:auto',
        reason: 'primero los repuestos apartados para trabajos');
    expect(order.supplier, 'Distribuidora Norte');
    expect(
        [for (final line in order.jobs) line.part.id], ['volante', 'camara']);
    expect(order.quantities['p-volante'], 1);
    expect(order.quantities['p-camara:27.5:auto'], 10,
        reason: 'las 8 para tener y las 2 del trabajo se piden juntas');
    final message = order.message(greeting: 'Ana');
    expect(message, contains('• 1 × Volante 46D (SKU-volante)'));
    expect('• 10 × '.allMatches(message), hasLength(1));
    expect(message.indexOf('Volante'), lessThan(message.indexOf('10 ×')));

    final before = order.net;
    stock.toggleJob(order.jobs.first);
    expect(stock.orders.first.net, before - 13000);
    expect(stock.orders.first.message(), isNot(contains('Volante')));
    stock.toggleJob(stock.orders.first.jobs.first);
    await stock.ask(stock.orders.first, inChat: false);
    expect(service.commands.last, contains('p-volante×1'));
    expect(service.commands.last, contains('p-camara:27.5:auto×10'));
  });

  test('lo que quizás ya se pidió no va solo: lo suma una persona', () async {
    final parts = JobPartsService(
      gateway: FakeJobPartsGateway([
        partsJob('j1', who: 'Marina', parts: [
          jobPart('neumatico', 'Neumático Andino 29',
              buy: partBuy(cost: 13000), heard: partHeard()),
        ]),
      ]),
    );
    addTearDown(parts.dispose);
    final stock = StockNeedsController(service: service, parts: parts);
    addTearDown(stock.dispose);
    await stock.load();
    StockOrderJobLine line() => stock.orders
        .firstWhere((order) => order.supplierId == 'norte')
        .jobs
        .single;
    expect(line().included, isFalse);
    expect(stock.orders.first.message(), isNot(contains('Andino')));
    expect(stockOrderJobDetail(line().job, line().part),
        'Marina · pedido por confirmar');
    stock.toggleJob(line());
    expect(line().included, isTrue);
    expect(stock.orders.first.message(), contains('Andino'));
    stock.toggleJob(line());
    expect(line().included, isFalse);
  });

  test('lo visto en el estante se marca al tiro, y vuelve si no se guardó',
      () async {
    service.writeError = StateError('sin red');
    final failed = stock.check(need('piola:freno'), StockSeen.none);
    expect(need('piola:freno').seen, StockSeen.none);
    expect(await failed, isNotNull);
    expect(need('piola:freno').seen, isNull);
    service.writeError = null;
    expect(await stock.check(need('piola:freno'), StockSeen.none), isNull);
    expect(need('piola:freno').suggest, 18);
  });

  test('si no carga, lo dice; si ya había algo, se queda', () async {
    service.loadError = StateError('sin red');
    await stock.load();
    expect(stock.needs, isNotEmpty);
    expect(stock.isStale, isTrue);
    final fresh = StockNeedsController(service: service);
    addTearDown(fresh.dispose);
    await fresh.load();
    expect(fresh.needs, isNull);
    expect(fresh.error, isNotNull);
  });

  test('buscar no distingue tildes y mira también los productos', () {
    final search = RowSearch('CÁMARA 27.5');
    expect(stock.needs!.where((need) => need.matches(search)), hasLength(1));
    final group = need('camara:27.5:auto');
    expect(group.matches(RowSearch('Cámara Dos')), isTrue);
    expect(group.matches(RowSearch('dos VALVULA 27.5')), isTrue);
    expect(group.matches(RowSearch('dos VALVULA ausente')), isFalse);
  });
}
