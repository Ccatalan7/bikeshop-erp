import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_cart.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';

import '../support/fake_job_parts_gateway.dart';
import '../support/fake_stock_needs_service.dart';

void main() {
  late FakeStockNeedsService store;
  late StockNeedsController left, right;

  StockNeedsController session(FakeStockNeedsService service) {
    final parts = JobPartsService(gateway: FakeJobPartsGateway());
    addTearDown(parts.dispose);
    final c = StockNeedsController(service: service, parts: parts);
    addTearDown(c.dispose);
    return c;
  }

  const key = 'camara:27.5:auto';
  const item = {
    'item_id': '1234567',
    'variant_key': 'sku:789',
    'title': 'Cámaras',
    'price': 1250,
    'currency': 'CLP',
    'shipping': 300,
    'pack_size': 2,
    'verdict': 'match'
  };
  const line = StockCartLine(
      kind: 'listing',
      supplierId: 'ali',
      quantity: 4,
      listing: item,
      needKey: key);
  Future<void> tick() => Future<void>.delayed(Duration.zero);
  setUp(() async {
    store = FakeStockNeedsService();
    left = session(store);
    right = session(store);
    await Future.wait([left.load(), right.load()]);
  });

  test(
      'el cálculo se renueva sin escribir, una edición se conserva tras cerrar',
      () async {
    expect(store.cart, isEmpty);
    final n = left.needFor(key)!;
    store.needs.firstWhere((r) => r['key'] == key)['suggest'] = 15;
    store.notifyCart();
    await tick();
    expect(left.quantityOf(left.needFor(key)!), 15);
    left.setQuantity(n, 5);
    await tick();
    expect(store.saves.single.quantity, 5);
    expect(right.quantityOf(right.needFor(key)!), 5);
    final fresh = session(store);
    await fresh.load();
    expect(fresh.quantityOf(fresh.needFor(key)!), 5);
    right.toggle(right.needFor(key)!);
    await tick();
    expect(left.quantityOf(left.needFor(key)!), 0);
    expect(store.cart.values.single.quantity, 0);
  });

  test('dos personas agregan la misma variante. Sólo una fija el total',
      () async {
    store.actor = 'Luz';
    final first = left.saveChoice(line);
    store.actor = 'Nico';
    final second = right.saveChoice(line.edit(units: 10));
    expect(await first, isNull);
    final collision = await second;
    expect(collision?.actor, 'Luz');
    expect(collision?.quantity, 4);
    expect(store.cart.values.single.quantity, 4);
    expect(
        await right
            .saveChoice(line.edit(units: 6, expected: collision!.revision)),
        isNull);
    await tick();
    expect(left.listingLine('ali', '1234567', 'sku:789')?.quantity, 6);
    expect(store.cart.values.single.actor, 'Nico');
    expect(store.saves, hasLength(2));
    expect(store.subscribers, hasLength(2));
  });

  test('no se mezcla otra variante y una propuesta se reduce una vez',
      () async {
    await left.saveChoice(line);
    await left.saveListing(
        supplierId: 'ali',
        listing: {...item, 'variant_key': 'sku:123'},
        quantity: 2,
        revision: 0,
        needKey: key);
    final n = left.needFor(key)!;
    expect(left.quantityOf(n), n.suggest - 6);
    final order = left.orders.singleWhere((o) => o.supplierId == 'ali');
    expect(order.count, 2);
    expect(order.units, 6);
    expect(order.toOrder, isEmpty);
    expect(await left.ask(order, inChat: false), isNull);
    expect(order.payable.round(), 4350);
    expect(store.commands, isEmpty);
    left.setQuantity(n, 3);
    await tick();
    expect(left.quantityOf(n), 3, reason: 'La decisión explícita queda aparte');
    final changed = left.orders.singleWhere((o) => o.supplierId == 'ali');
    expect(await left.removeLines(changed.added), isTrue);
    await tick();
    expect(right.orders.any((o) => o.supplierId == 'ali'), isFalse);
    expect(right.quantityOf(right.needFor(key)!), 3);
  });

  test('sólo se rebaja lo que calza y tiene unidades confirmadas', () async {
    final n = left.needFor(key)!;
    for (final spec in [
      {'verdict': 'unknown'},
      {'verdict': 'conflict'},
      {'pack_size': null}
    ]) {
      final previous = left.listingLine('ali', '1234567', 'sku:789');
      await left.saveListing(
          supplierId: 'ali',
          listing: {...item, ...spec},
          quantity: 4,
          revision: previous?.revision ?? 0,
          needKey: key);
      expect(left.quantityOf(n), n.suggest);
    }
  });

  test('un operador no borra la cantidad que el otro acaba de elegir',
      () async {
    final stale = left.orders.first.lines.first.edit;
    await right.editLine(stale, 4);
    expect(await left.editLine(stale, 0), isFalse);
    expect(left.takeNotice(), contains('4 · Leo'));
    expect(await left.removeLines([stale]), isFalse);
    expect(store.cart.values.single.quantity, 4);
    expect(left.quantityOf(left.needFor(stale.needKey)!), 4);
  });

  test('sin conexión se revierte la edición y se conserva el total del equipo',
      () async {
    final stale = left.orders.first.lines.first.edit;
    store.writeError = StateError('sin red');
    expect(await left.editLine(stale, 1), isFalse);
    expect(left.takeNotice(), contains('No se guardó'));
    expect(left.quantityOf(left.needFor(stale.needKey)!), stale.quantity);
    expect(store.saves, isEmpty);
    store.writeError = null;
    await Future.wait([
      left.editLine(stale, 2),
      left.editLine(stale, 3),
      left.editLine(stale, 4)
    ]);
    await tick();
    expect(store.saves.map((l) => l.quantity), [2, 4]);
    expect(right.quantityOf(right.needFor(stale.needKey)!), 4);
  });

  test('un borrador se refresca sólo al entrar un mensaje en ese chat',
      () async {
    expect(store.chats, isEmpty);
    const pending = StockCartLine(
        kind: 'need',
        needKey: key,
        supplierId: 'norte',
        pendingChatId: 'chat-1',
        quantity: 3,
        revision: 1);
    store.cart[pending.key] = pending;
    store.notifyCart();
    await tick();
    expect(store.chats, hasLength(2));
    final loaded = store.loads;
    for (final fn in store.chats) {
      fn('otro');
    }
    await tick();
    expect(store.loads, loaded);
    store.cart.clear();
    for (final fn in store.chats) {
      fn('chat-1');
    }
    await tick();
    expect(store.loads, loaded + 2);
    expect(store.chats, isEmpty);
  });

  test('otro taller no recibe las decisiones ni el aviso', () async {
    final separate = FakeStockNeedsService()..tenant = 'otro';
    final other = session(separate);
    await other.load();
    await left.saveChoice(line);
    await tick();
    expect(separate.loads, 1);
    expect(other.listingLine('ali', '1234567', 'sku:789'), isNull);
  });

  test(
      'el pedido guarda revisión y no se atribuye una ficha a la necesidad sola',
      () async {
    await left.saveChoice(const StockCartLine(
        kind: 'need', supplierId: 'norte', needKey: 'disco:160', quantity: 3));
    final order = left.orders.singleWhere((o) => o.supplierId == 'norte');
    final l = order.toOrder.firstWhere((l) => l.needKey == 'disco:160');
    expect(l.checked, {
      'kind': 'need',
      'supplier_id': 'norte',
      'need_key': 'disco:160',
      'quantity': 3,
      'revision': 1
    });
    expect(order.message(), contains('3 × Disco de 160 mm'));
    expect(order.message(), isNot(contains('null ×')));
  });

  test('a quien no cobra IVA aparte se le paga justo su costo', () async {
    // Lo que falta traer de AliExpress decía $115.191: sumaba otro 19 %.
    const buy = StockNeedBuy(
        productId: 'p-1', name: 'Disco', supplierId: 'ali', cost: 9679.9);
    await left.saveChoice(const StockCartLine(
        kind: 'product',
        supplierId: 'ali',
        productId: 'p-1',
        buy: buy,
        quantity: 10));
    await tick();
    final ali = right.orders.singleWhere((o) => o.supplierId == 'ali');
    expect(ali.payable.round(), 96799);
    final norte = right.orders.singleWhere((o) => o.supplierId == 'norte');
    expect(norte.noTax, isFalse);
    expect(norte.payable, closeTo(norte.net * 1.19, 0.001));
    expect(
        StockOrder.payableOf([ali, norte]), (96799 + norte.net * 1.19).round());
    // El corte de «No alcanza» sale de la misma cuenta que el panel.
    final needs = right.needs!.where((n) => n.suggest > 0).toList();
    final all = StockOrder.payableOf(right.orders);
    expect(
        StockNeedsController.firstOverBudget(
            right.orders, needs, (amount) => amount > all),
        isNull);
    expect(
        StockNeedsController.firstOverBudget(
            right.orders, needs, (amount) => amount >= all),
        isNotNull);
  });

  test(
      'no se usa un costo inventado y sólo se abren fotos propias de la tienda',
      () {
    StockCartLine listing(Map<String, dynamic> fields) => StockCartLine(
        kind: 'listing',
        quantity: 4,
        supplierId: 'ali',
        listing: {...item, ...fields});
    expect(line.listedTotal, 2800);
    expect(listing({'currency': 'USD'}).net, isNull);
    expect(listing({'shipping': null}).listedTotal, isNull);
    expect(listing({'pack_size': null}).listedTotal, isNull);
    expect(listing({'pack_size': 3}).listedTotal, isNull);
    expect(
        listing({'photo_url': 'https://ae.alicdn.com/x'}).photoUrl, isNotNull);
    expect(listing({'photo_url': 'https://ae.alicdn.com.invalid/x'}).photoUrl,
        isNull);
    expect(
        listing({'photo_url': 'https://foo@ae.alicdn.com/x'}).photoUrl, isNull);
  });

  test(
      'una ficha manual cubre la propuesta una vez y el mensaje no duplica unidades',
      () async {
    final n = left.needFor(key)!;
    final buy = n.buy!;
    final manual = StockCartLine(
        kind: 'product',
        supplierId: 'norte',
        productId: buy.productId,
        buy: buy,
        quantity: 3);
    await left.saveChoice(manual);
    await tick();
    final draft = right.orders.singleWhere((o) => o.supplierId == 'norte');
    expect(draft.quantities[buy.productId], n.suggest);
    expect(
        draft.toOrder.where((l) => l.productId == buy.productId), hasLength(2));
    expect(draft.message().split(buy.name), hasLength(2));
    expect(draft.message(), contains('${n.suggest} × ${buy.name}'));
    await right.editLine(right.productLine('norte', buy.productId)!, n.suggest);
    await tick();
    expect(await left.ask(draft, inChat: true), isNull,
        reason: 'la foto anterior quedó obsoleta');
    expect(store.commands, isEmpty);
    final updated = left.orders.singleWhere((o) => o.supplierId == 'norte');
    expect(updated.toOrder.where((l) => l.productId == buy.productId),
        hasLength(1));
    expect(updated.extras.where((l) => l.need.key == key), isEmpty);
    expect(await left.ask(updated, inChat: true), isNotNull);
    expect(store.commands.single, contains('${buy.productId}×${n.suggest}'));
  });

  test('lo elegido vale lo que AliExpress cobra hoy, no lo que decía la página',
      () {
    StockCartLine line(
            {String currency = 'USD', Map<String, Object?>? official}) =>
        StockCartLine.fromMap({
          'kind': 'listing',
          'quantity': 4,
          'revision': 1,
          'supplier_id': 'ali',
          'listing': {
            'item_id': '1005000000000999',
            'variant_key': 'sku:99',
            'title': 'Disco',
            'pack_size': 2,
            'price': 4100,
            'shipping': 300,
            'currency': currency,
            'verdict': 'match',
          },
          if (official != null) 'official': official,
        });
    const today = {
      'state': 'ok',
      'item_id': '1005000000000999',
      'sku_id': '99',
      'units': 2,
      'pack_cost': 7100,
      'list_cost': 9600,
      'shipping_cost': 0,
    };
    expect(line(official: today).net, 14200);
    expect(line(official: today).edit(units: 6).net, 21300);
    // Sin cotizar: en pesos sirve lo que decía la página; en otra moneda, no.
    expect(line().net, isNull);
    expect(line(currency: 'CLP').net, 8500);
    // Sin stock no hay precio de hoy.
    expect(
        line(currency: 'CLP', official: {...today, 'state': 'out_of_stock'})
            .net,
        8500);
    final order = StockOrder(
        supplierId: 'ali',
        supplier: 'AliExpress',
        lines: const [],
        extras: const [],
        added: [line(official: today)],
        noTax: true);
    expect(order.payable, 14200);
    expect(order.payableWithoutDiscount, 19200);
  });
}
