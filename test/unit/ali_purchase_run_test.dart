import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_sale.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

/// Una compra inventada: por dónde va, qué se agregó y cuánto debería dar.
void main() {
  AliPurchaseStep step(String key, {int packs = 1, double? paid = 50000}) =>
      AliPurchaseStep(
        key: key,
        title: 'Cosa $key',
        itemId: '100500000$key',
        skuId: '9$key',
        url: Uri.parse('https://www.aliexpress.com/item/100500000$key.html'),
        packs: packs,
        units: packs,
        paid: paid,
      );
  AliSale sale({bool open = true}) => AliSale(
        startsOn: DateTime(2027),
        endsOn: DateTime(2027, 1, 7),
        off: 0.1,
        open: open,
        coupons: const [(code: 'INV13', off: 13000, over: 98000)],
      );
  final now = DateTime(2027, 1, 2, 12);

  test('una por una, y al final el carro de la página', () {
    final run = AliPurchaseRun([step('1'), step('2'), step('3')],
        sale: sale(), missing: 1);
    expect(run.url, run.steps.first.url);
    expect(run.next(), run.steps[1].url);
    expect(run.next(taken: false), run.steps[2].url);
    expect(run.next(), AliPurchaseRun.cart);
    expect(run.step, isNull);
    expect([for (var i = 0; i < 3; i++) run.markOf(i)],
        [AliStepMark.taken, AliStepMark.skipped, AliStepMark.taken]);
    // La saltada no suma, y se dice junto a la que no tiene publicación.
    expect(run.total, 100000);
    expect(run.left, 2);
    // $100.000 son $93.371 sin cupón ni IVA: no llega a los $98.000.
    expect(run.coupon, isNull);
    run
      ..follow('1005000002')
      ..next();
    expect(run.step, isNull);
    expect(run.total, 150000);
    expect(run.left, 1);
    expect(run.coupon?.code, 'INV13');
  });

  test('sin campaña abierta no hay cupón que restar', () {
    final run =
        AliPurchaseRun([step('1', paid: 90000)], sale: sale(open: false))
          ..next();
    expect(run.total, 100000);
    expect(run.coupon, isNull);
    expect((AliPurchaseRun([step('1', paid: 90000)])..next()).total, 90000);
    expect((AliPurchaseRun([step('1', paid: null)])..next()).total, isNull);
    expect((AliPurchaseRun([step('1')])..next(taken: false)).total, isNull);
  });

  test('volver a una publicación la deja a la vista', () {
    final run = AliPurchaseRun([step('1'), step('2'), step('3')])
      ..next()
      ..next();
    run.follow('1005000001');
    expect(run.index, 0);
    run.follow('5550001');
    expect(run.index, 0, reason: 'Otra página no cambia nada');
    // Sigue por la que falta, no por la que ya se agregó.
    expect(run.next(), run.steps[2].url);
  });

  test('la misma publicación con dos opciones no se confunde sola', () {
    final one = step('1');
    final two = AliPurchaseStep(
        key: 'otra',
        title: 'La otra opción',
        itemId: one.itemId,
        skuId: '92',
        url: one.url,
        packs: 1,
        units: 1);
    final run = AliPurchaseRun([one, two])..next();
    run.follow(one.itemId);
    expect(run.step?.key, 'otra');
  });

  test('si el carro cambió, lo ya agregado no se pide de nuevo', () {
    final first = AliPurchaseRun([step('1'), step('2'), step('3')], now: now)
      ..next(now: now)
      ..next(now: now, taken: false);
    AliPurchaseRun again(Duration later) =>
        AliPurchaseRun([step('1'), step('2'), step('3', packs: 2), step('4')],
            after: first, now: now.add(later));
    final next = again(const Duration(minutes: 40));
    expect(next.index, 1, reason: 'La saltada se ofrece otra vez');
    expect(next.markOf(0), AliStepMark.taken);
    expect(next.markOf(2), AliStepMark.pending);
    // Lo de otro día es otra compra.
    expect(again(const Duration(hours: 4)).index, 0);
    expect(again(const Duration(hours: 4)).markOf(0), AliStepMark.pending);
    // Con más paquetes que antes, falta agregar.
    final more = AliPurchaseRun([step('1', packs: 3)], after: first, now: now);
    expect(more.markOf(0), AliStepMark.pending);
  });

  test('la misma compra sigue en su pestaña', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final spaces = WorkspaceManager();
    addTearDown(spaces.dispose);
    // Las pestañas guardadas se leen al partir.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final steps = [step('1'), step('2')];
    expect(canGuideAliPurchase(spaces), isTrue);
    expect(openAliPurchase(spaces, const []), isFalse);
    final cart = spaces.activeWorkspace!;
    final before = spaces.workspaces.length;
    expect(openAliPurchase(spaces, steps, sale: sale()), isTrue);
    final tab = spaces.activeWorkspace!;
    final run = aliPurchaseRun(tab)!..next();
    expect(spaces.workspaces.length, before + 1);
    spaces.switchToWorkspaceById(cart.id);
    expect(openAliPurchase(spaces, [step('1'), step('2')]), isTrue);
    expect(spaces.activeWorkspace, same(tab));
    expect(run.index, 1);
    // Otro carro parte en otra pestaña, con lo agregado ya marcado.
    spaces.switchToWorkspaceById(cart.id);
    expect(openAliPurchase(spaces, [step('1'), step('5')]), isTrue);
    expect(spaces.activeWorkspace, isNot(same(tab)));
    expect(aliPurchaseRun(spaces.activeWorkspace)!.step!.key, '5');
    expect(run.ended, isTrue);
    // En la web no hay navegador propio.
    spaces.openPageOutside = (_) {};
    expect(canGuideAliPurchase(spaces), isFalse);
    expect(canGuideAliPurchase(null), isFalse);
  });
}
