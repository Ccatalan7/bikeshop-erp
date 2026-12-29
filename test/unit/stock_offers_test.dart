import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/models/purchase_month.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need_copy.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_offer.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';

/// Lo que falta, viene de otro proveedor, y el del pedido que sale también vende.
void main() {
  late FakeStockNeedsService shop;
  late StockNeedsController c;

  const key = 'adaptador-valvula';
  final row = FakeStockNeedsService.offer(key, 'ADAPTADOR VALVULA ANDINA');
  Future<void> tick() => Future<void>.delayed(Duration.zero);

  StockNeedsController session() {
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    final controller = StockNeedsController(service: shop, parts: parts);
    addTearDown(controller.dispose);
    return controller;
  }

  StockOrder? order(String supplier) =>
      c.orders.where((o) => o.supplierId == supplier).firstOrNull;

  setUp(() async {
    shop = FakeStockNeedsService()..orderOffers = [row];
    c = session();
    await c.load();
    await tick();
  });

  group('cómo se lee', () {
    StockOffer offer(Map<String, Object?> changes) =>
        StockOffer.fromMap({...row, ...changes})!;

    test('una fila sin cantidad, producto o proveedor no se ofrece', () {
      expect(StockOffer.fromMap({...row, 'units': 0}), isNull);
      expect(StockOffer.fromMap({...row, 'key': null}), isNull);
      expect(StockOffer.fromMap({...row, 'buy': null}), isNull);
      expect(
          StockOffer.fromMap({
            ...row,
            'buy': {...row['buy']! as Map, 'supplier_id': null},
          }),
          isNull);
      expect(StockOffer.fromMap('nada'), isNull);
    });

    test('el precio dice la diferencia, y sin compra se confirma', () {
      expect(stockOfferPrice(offer({})), r'+$50 c/u');
      expect(stockOfferPrice(offer({'usual_cost': 480})), r'−$130 c/u');
      expect(stockOfferPrice(offer({'usual_cost': 350})), 'Mismo precio');
      expect(stockOfferPrice(offer({'usual_cost': null})), 'Sin comparar');
      // El de la ficha de algo que nunca se le ha comprado no compara.
      final never = offer({'cost_on': null});
      expect(never.dearer, isNull);
      expect(stockOfferPrice(never), 'Por confirmar');
    });

    test('la nota se compara sólo si es otra', () {
      Map<String, Object?> graded(double? value) => {
            'grade': value == null ? null : {'value': value}
          };
      final same = offer(graded(3));
      expect((stockOfferGrade(same), same.better), ('3', 0));
      final worse = offer({...graded(3), 'usual_grade': 4.5});
      expect((stockOfferGrade(worse), worse.better), ('3 en vez de 4,5', -1));
      final better = offer(graded(4));
      expect((stockOfferGrade(better), better.better), ('4 en vez de 3', 1));
      final alone = offer({...graded(4), 'usual_grade': null});
      expect((stockOfferGrade(alone), alone.better), ('4', 0));
      expect(stockOfferGrade(offer(graded(null))), isNull);
    });

    test('lo que queda y cuánto antes llega', () {
      expect(stockOfferSooner(offer({})), 'llega 12 días antes');
      expect(stockOfferSooner(offer({}), named: true),
          'llega 12 días antes que Tienda de afuera');
      expect(stockLeft(c.needFor(key)!), 'No queda');
      expect(stockLeft(c.needFor('camara:29:francesa')!), 'Quedan 2');
      expect(stockLeft(c.needFor('neumatico:26:mtb:economico')!), 'No queda');
      expect(stockComing(c.needFor('neumatico:26:mtb:economico')!), 'vienen 2');
      expect(stockComing(c.needFor(key)!), isNull);
    });
  });

  test('va en el pedido del que también lo vende y no suma hasta tomarla', () {
    final north = order('norte')!;
    expect(north.offers.single.need.key, key);
    expect(north.offers.single.offer.units, 5);
    expect(north.net, 27500);
    expect(order('afuera')!.offers, isEmpty);
    expect(order('afuera')!.lines.single.need.key, key,
        reason: 'Mientras nadie la toma sigue en el de siempre');
  });

  test('tomarla la pasa entera a ese pedido', () async {
    c.take(order('norte')!.offers.single);
    await tick();
    final north = order('norte')!;
    final line = north.lines.singleWhere((l) => l.need.key == key);
    expect(line.buy.productId, 'p-norte-adaptador-valvula');
    expect(line.quantity, 5);
    expect(north.net, 27500 + 5 * 350);
    expect(north.offers, isEmpty);
    expect(order('afuera'), isNull);
    expect(shop.saves.single.supplierId, 'norte');
    expect(shop.commands, isEmpty, reason: 'Sumarla no es pedirla');
  });

  test('sacarla de ahí la devuelve a su proveedor', () async {
    c.take(order('norte')!.offers.single);
    await tick();
    final taken =
        order('norte')!.lines.singleWhere((l) => l.need.key == key).edit;
    expect(await c.editInOrder(taken, 0), isTrue);
    await tick();
    final back = order('afuera')!.lines.single;
    expect(back.need.key, key);
    expect(back.quantity, 5);
    expect(back.buy.productId, 'p-$key');
    expect(back.decision, isNull, reason: 'Vuelve a lo que propone la lista');
    expect(shop.cart, isEmpty);
    expect(order('norte')!.lines.where((l) => l.need.key == key), isEmpty);
    expect(order('norte')!.offers, hasLength(1));
    expect(c.takeNotice(), 'Sale del pedido a Tienda de afuera');
    expect(c.takeNotice(), 'Vuelve al pedido a Tienda de afuera');
    expect(c.takeNotice(), isNull);
  });

  test('si otra persona la cambió antes, se ve y no se suelta', () async {
    c.take(order('norte')!.offers.single);
    await tick();
    final taken =
        order('norte')!.lines.singleWhere((l) => l.need.key == key).edit;
    // Llega otra cantidad sin que esta pantalla se haya enterado.
    shop.subscribers.clear();
    final other = session();
    await other.load();
    other.setQuantity(other.needFor(key)!, 9);
    await tick();
    expect(await c.editInOrder(taken, 0), isFalse);
    await tick();
    expect(shop.released, isEmpty);
    expect(order('norte')!.lines.singleWhere((l) => l.need.key == key).quantity,
        9);
    c.takeNotice();
    expect(c.takeNotice(), 'La línea ya cambió');
  });

  test('sin conexión sigue donde estaba', () async {
    c.take(order('norte')!.offers.single);
    await tick();
    shop.writeError = StateError('sin red');
    final taken =
        order('norte')!.lines.singleWhere((l) => l.need.key == key).edit;
    expect(await c.editInOrder(taken, 0), isFalse);
    expect(order('norte')!.lines.where((l) => l.need.key == key), hasLength(1));
    c.takeNotice();
    expect(c.takeNotice(), 'No se guardó el cambio');
  });

  test('sacar algo de su propio proveedor es no pedirlo', () async {
    final own = order('afuera')!.lines.single.edit;
    expect(await c.editInOrder(own, 0), isTrue);
    await tick();
    expect(shop.released, isEmpty);
    expect(order('afuera')!.lines, isEmpty);
    expect(c.quantityOf(c.needFor(key)!), 0);
    expect(order('norte')!.offers, isEmpty,
        reason: 'Lo que ya se decidió no se ofrece');
    expect(c.takeNotice(), isNull);
  });

  test('una cantidad cambiada en el pedido sigue en ese pedido', () async {
    c.take(order('norte')!.offers.single);
    await tick();
    final taken =
        order('norte')!.lines.singleWhere((l) => l.need.key == key).edit;
    expect(await c.editInOrder(taken, 2), isTrue);
    await tick();
    expect(order('norte')!.lines.singleWhere((l) => l.need.key == key).quantity,
        2);
    expect(order('afuera'), isNull);
  });

  test('lo que otra persona ya decidió deja de ofrecerse', () async {
    final other = session();
    await other.load();
    await tick();
    final loads = shop.offerLoads;
    other.setQuantity(other.needFor(key)!, 9);
    await tick();
    await tick();
    expect(c.quantityOf(c.needFor(key)!), 9);
    expect(order('norte')!.offers, isEmpty);
    expect(shop.offerLoads, loads,
        reason: 'Cambiar el carro no vuelve a calcular las ofertas');
  });

  test('sólo lo que cabe en lo que queda del mes, con su IVA', () {
    PurchaseMonth month(int left) => PurchaseMonth(
        month: DateTime.utc(2026, 12), left: left, bought: 0, ordered: 0);
    final north = order('norte')!;
    // 27.500 del pedido y 1.750 de la oferta, con IVA.
    final both = ((27500 + 1750) * 1.19).round();
    expect(north.offersWithin(month(both)), hasLength(1));
    expect(north.offersWithin(month(both - 1)), isEmpty);
    expect(north.offersWithin(null), hasLength(1),
        reason: 'Quien no ve el presupuesto la ve igual');
  });

  test('si las ofertas no cargan, el pedido sigue igual', () async {
    shop.offersError = StateError('sin red');
    c = session();
    await c.load();
    await tick();
    expect(c.error, isNull);
    expect(order('norte')!.lines, hasLength(2));
    expect(order('norte')!.offers, isEmpty);
  });
}
