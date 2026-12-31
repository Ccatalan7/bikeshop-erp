import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/inventory/models/stock_count.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_controller.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

import '../support/fake_stock_count_service.dart';
import '../support/pinned_clock.dart';

void main() {
  pinShopNow();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lo que contesta la base', () {
    test('la hoja trae el grupo, lo que hay que contar y lo agotado aparte',
        () {
      final sheet = StockCountSheet.fromMap({
        'group': {'key': 'need:camara:26', 'label': 'Cámara 26'},
        'items': [
          {'id': 'a', 'name': 'Cámara   Alfa', 'seen': 6, 'sku': 'ALF'},
          {
            'id': 'b',
            'name': 'Cámara Beta',
            'seen': -1,
            'jobs': [
              {'number': 'PG-1', 'who': 'Ana', 'quantity': 1, 'booked': false},
              {'number': 'PG-2', 'quantity': 0, 'booked': true},
            ],
          },
          {'id': 'sin-ficha', 'name': 'Sin cifra'},
        ],
        'idle': [
          {'id': 'f', 'name': 'Cámara Zeta', 'seen': 0},
        ],
        'next': [
          {'key': 'need:cadena:8', 'label': 'Cadena de 8 v', 'products': 4},
        ],
      });
      expect(sheet.group!.label, 'Cámara 26');
      expect([for (final item in sheet.items) (item.name, item.seen)],
          [('Cámara Alfa', 6), ('Cámara Beta', -1)]);
      expect(sheet.items.last.jobs.single.who, 'Ana');
      expect(sheet.idle.single.id, 'f');
      expect(sheet.next.single.products, 4);
    });

    test('sin nada que contar no inventa un grupo', () {
      final sheet = StockCountSheet.fromMap(
          {'group': null, 'items': [], 'idle': [], 'next': []});
      expect(sheet.group, isNull);
      expect(sheet.items, isEmpty);
      expect(() => StockCountSheet.fromMap(null), throwsFormatException);
    });

    test('lo guardado dice qué cambió, qué se movió y qué ya no existe', () {
      final saved = StockCountSaved.fromMap({
        'saved': 2,
        'before': 5,
        'after': 6,
        'changed': [
          {'id': 'a', 'name': 'Alfa', 'seen': 6, 'count': 4},
        ],
        'moved': [
          {'id': 'c', 'name': 'Gama', 'seen': 1},
        ],
        'gone': ['z'],
        'shown': 1,
        'next': [],
      });
      expect((saved.saved, saved.before, saved.after), (2, 5, 6));
      expect(saved.changed.single.count, 4);
      expect(saved.moved, {'c': 1});
      expect(saved.gone, {'z'});
      expect(saved.shown, 1);
      expect(() => StockCountSaved.fromMap({}), throwsFormatException);
    });

    test('un número muy lejos de la ficha, para cualquier lado', () {
      StockCountItem item(int seen) =>
          StockCountItem(id: 'x', name: 'X', seen: seen);
      expect(item(3).isFar(33), isTrue, reason: 'un dedo de más');
      expect(item(47).isFar(4), isTrue, reason: 'un dedo de menos');
      expect(item(3).isFar(9), isFalse);
      expect(item(40).isFar(52), isFalse);
      expect(item(-2).isFar(9), isFalse);
      expect(item(-2).isFar(10), isTrue);
      expect(item(6).isFar(0), isFalse, reason: 'no hay ninguna: es lo normal');
    });
  });

  test('la diferencia que es de un trabajo abierto, para cada lado', () {
    StockCountItem item(List<(int, bool)> jobs) => StockCountItem(
          id: 'x',
          name: 'X',
          seen: 4,
          jobs: [
            for (final (index, (quantity, booked)) in jobs.indexed)
              StockCountJob(
                  number: 'PG-$index', quantity: quantity, booked: booked),
          ],
        );
    final open = item([(1, false), (2, true)]);
    expect(open.apartOf(4), 0, reason: 'calza: no hay nada que explicar');
    expect(open.apartOf(3), 1, reason: 'una ya está puesta, sin facturar');
    expect(open.apartOf(1), 1, reason: 'faltan tres y sólo una es de alguien');
    expect(open.apartOf(5), -1, reason: 'una facturada sigue en el estante');
    expect(open.apartOf(9), -2);
    expect(item([]).apartOf(0), 0);
  });

  test('leer no se repite solo como escritura, y guardar lleva su llave', () {
    final base = Uri.parse('https://x.invalid/rest/v1/rpc/');
    expect(classifyRequest('POST', base.resolve('stock_count_v1')).effect,
        RequestEffect.read);
    final save = classifyRequest('POST', base.resolve('stock_count_save_v1'),
        body: '{"p_operation_key":"envio-1","p_counts":[]}'.codeUnits);
    expect(save.effect, RequestEffect.keyedCommand);
    expect(save.label, 'Conteo de la bodega');
  });

  group('contar', () {
    late FakeStockCountService service;
    late DateTime now;
    final open = <StockCountController>[];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      RecordIdentities.resetForTest();
      FormDrafts.store = SharedPreferencesFormDraftStore();
      FormDrafts.currentUserId = () => 'persona-prueba';
      service = FakeStockCountService();
      now = DateTime(2026, 12, 17, 12);
    });
    tearDown(() {
      for (final controller in open) {
        controller.dispose();
      }
      open.clear();
      FormDrafts.currentUserId = () => null;
    });

    Future<StockCountController> start({String? group}) async {
      final controller =
          StockCountController(service: service, clock: () => now);
      open.add(controller);
      await controller.open(group: group);
      return controller;
    }

    StockCountItem item(StockCountController controller, String id) =>
        controller.itemOf(id)!;

    Future<void> settled() =>
        Future<void>.delayed(const Duration(milliseconds: 460));

    test('se guarda sólo lo que se escribió', () async {
      final controller = await start();
      expect(controller.canSave, isFalse);
      controller
        ..setCount(item(controller, 'a'), 5)
        ..setCount(item(controller, 'b'), 0);
      expect(controller.written, 2);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.counts, {'a': (6, 5), 'b': (3, 0)});
      expect(controller.isDone, isTrue);
      expect((controller.saved!.before, controller.saved!.after), (9, 5));
      expect(controller.next.first.key, FakeStockCountService.second);
    });

    test('un número muy lejos pide un segundo toque, y cambiarlo lo borra',
        () async {
      final controller = await start();
      controller.setCount(item(controller, 'b'), 33);
      expect(await controller.save(), isFalse);
      expect(service.sent, isEmpty);
      expect(controller.isAsking(item(controller, 'b')), isTrue);
      controller.setCount(item(controller, 'b'), 3);
      expect(controller.isAskingAny, isFalse);
      controller.setCount(item(controller, 'b'), 34);
      expect(await controller.save(), isFalse, reason: 'es otro número');
      expect(await controller.save(), isTrue);
      expect(service.sent.single.counts, {'b': (3, 34)});
    });

    test(
        'lo que falta y es de un trabajo se confirma, y no se descuenta dos veces',
        () async {
      final controller = await start(group: FakeStockCountService.second);
      controller.setCount(item(controller, 'h'), 3);
      expect(await controller.save(), isFalse);
      expect(controller.apartOf(item(controller, 'h')), 1);
      expect(controller.isFarAny, isFalse);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.counts, {'h': (4, 4)});
      expect(service.apart, {'h': 1});
      expect(controller.saved!.changed, isEmpty);
    });

    test('si no está en la bici, se descuenta', () async {
      final controller = await start(group: FakeStockCountService.second);
      final chain = item(controller, 'h');
      controller.setCount(chain, 3);
      await controller.save();
      controller.setApart(chain, false);
      expect(controller.apartOf(chain), 0);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.counts, {'h': (4, 3)});
      expect(service.apart, isEmpty);
    });

    test('otro número vuelve a preguntar', () async {
      final controller = await start(group: FakeStockCountService.second);
      final chain = item(controller, 'h');
      controller.setCount(chain, 3);
      await controller.save();
      controller
        ..setApart(chain, false)
        ..setCount(chain, 6);
      expect(controller.apartOf(chain), -2,
          reason: 'sobran dos, y son de una factura');
      expect(await controller.save(), isFalse);
      expect(await controller.save(), isTrue);
      expect(service.sent.single.counts, {'h': (4, 4)});
      expect(service.apart, {'h': -2});
    });

    test('lo que se vendió mientras contaban se cuenta de nuevo', () async {
      final controller = await start();
      controller
        ..setCount(item(controller, 'a'), 5)
        ..setCount(item(controller, 'c'), 2);
      service.stock['c'] = 1;
      await controller.save();
      expect(controller.isDone, isFalse);
      expect(controller.isRecounting, isTrue);
      expect([for (final item in controller.items) (item.id, item.seen)],
          [('c', 1)]);
      expect(controller.countOf(controller.items.single), isNull);
      controller.setCount(controller.items.single, 1);
      await controller.save();
      expect(controller.isDone, isTrue);
      expect((controller.saved!.saved, controller.saved!.after), (2, 6));
      expect(service.sent.last.counts, {'c': (1, 1)});
      expect(service.sent.last.key, isNot(service.sent.first.key));
    });

    test('si la respuesta se pierde, repetir no cuenta dos veces', () async {
      final controller = await start();
      controller
        ..setCount(item(controller, 'a'), 5)
        ..setCount(item(controller, 'b'), 3);
      service.loseAnswer = true;
      expect(await controller.save(), isFalse);
      expect(controller.saveError, isStateError);
      expect(controller.countOf(item(controller, 'a')), 5,
          reason: 'lo escrito sigue ahí');
      expect(await controller.save(), isTrue);
      expect(service.sent.last.key, service.sent.first.key);
      expect(controller.saved!.changed.single.seen, 6);
      expect(controller.isRecounting, isFalse);
    });

    test('un doble toque manda uno', () async {
      final controller = await start();
      controller.setCount(item(controller, 'a'), 5);
      final first = controller.save();
      expect(await controller.save(), isFalse);
      controller.setCount(item(controller, 'a'), 1);
      expect(controller.countOf(item(controller, 'a')), 5,
          reason: 'lo que va viajando no cambia');
      expect(await first, isTrue);
      expect(service.sent, hasLength(1));
    });

    test('a medias, lo escrito sigue ahí al volver', () async {
      final controller = await start();
      controller
        ..setCount(item(controller, 'a'), 5)
        ..setCount(item(controller, 'c'), 2)
        ..setCount(item(controller, 'f'), 1);
      await settled();
      service.stock['c'] = 1;
      now = now.add(const Duration(hours: 3));
      final later = await start();
      expect(later.countOf(item(later, 'a')), 5);
      expect(later.countOf(item(later, 'c')), isNull,
          reason: 'se vendió una: ese número ya no dice nada');
      expect(later.countOf(item(later, 'f')), 1);
      expect(later.isIdleOpen, isTrue);
    });

    test('al otro día se parte de cero, y con otra llave', () async {
      final controller = await start();
      controller.setCount(item(controller, 'a'), 5);
      await settled();
      service.loseAnswer = true;
      expect(await controller.save(), isFalse);
      expect(controller.saveError, isStateError);
      now = now.add(const Duration(hours: 20));
      final later = await start();
      expect(later.written, 0);
      later.setCount(item(later, 'a'), 4);
      await later.save();
      expect(service.sent.last.key, isNot(service.sent.first.key));
    });

    test('cambiar de grupo no pierde lo escrito en el anterior', () async {
      final controller = await start();
      controller.setCount(item(controller, 'a'), 5);
      await controller.open(group: FakeStockCountService.second);
      expect(controller.group!.label, 'Cadena de 8 v');
      expect(controller.written, 0);
      await controller.open(group: FakeStockCountService.first);
      expect(controller.countOf(item(controller, 'a')), 5);
    });

    test('un grupo que ya no existe abre el que toca', () async {
      final controller = await start(group: 'category:borrada');
      expect(service.opened, ['category:borrada', null]);
      expect(controller.group!.key, FakeStockCountService.first);
    });

    test('una ficha archivada no detiene a las demás', () async {
      final controller = await start();
      controller
        ..setCount(item(controller, 'a'), 5)
        ..setCount(item(controller, 'b'), 3);
      service.archived.add('b');
      expect(await controller.save(), isTrue);
      expect(controller.saved!.saved, 1);
      expect(controller.isDone, isTrue);
    });

    test('si todo lo escrito ya no existe, la hoja se lee de nuevo', () async {
      final controller = await start();
      controller.setCount(item(controller, 'b'), 3);
      service.archived.add('b');
      await controller.save();
      expect(controller.isDone, isFalse);
      expect(controller.itemOf('b'), isNull);
      expect(controller.items, isNotEmpty);
    });

    test('sin conexión se dice, y se puede reintentar', () async {
      service.readFailure = StateError('sin red');
      final controller = await start(group: FakeStockCountService.second);
      expect(controller.error, isNotNull);
      service.readFailure = null;
      await controller.retry();
      expect(controller.error, isNull);
      expect(controller.group!.key, FakeStockCountService.second);
    });
  });
}
