import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_purchase_run.dart';
import 'package:vinabike_erp/modules/purchases/models/ali_sale.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_account_service.dart';
import 'package:vinabike_erp/modules/purchases/services/ali_purchase_tabs.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

/// La compra que el ERP abre en AliExpress con todo adentro. Todo inventado.
void main() {
  AliPurchaseStep step(String key,
          {int packs = 1,
          double? paid = 50000,
          String? sku,
          String? product,
          int units = 1}) =>
      AliPurchaseStep(
        key: key,
        title: 'Cosa $key',
        itemId: '100500000$key',
        skuId: sku ?? '1200000$key',
        productId: product,
        url: Uri.parse('https://www.aliexpress.com/item/100500000$key.html'),
        packs: packs,
        units: units,
        paid: paid,
      );
  AliSale sale({bool open = true, bool codes = true}) => AliSale(
        startsOn: DateTime(2027),
        endsOn: DateTime(2027, 1, 7),
        off: 0.1,
        open: open,
        coupons: [if (codes) (code: 'INV13', off: 13000, over: 98000)],
      );
  final now = DateTime(2027, 1, 2, 12);

  group('la dirección', () {
    test('lleva cada opción con sus paquetes, tal como la página la entiende',
        () {
      // Con «%3A» en vez de «:» la página abre vacía.
      expect(
          aliCheckoutUrl([step('1', packs: 2), step('2')]).toString(),
          'https://www.aliexpress.com/p/trade/confirm.html?multiProducts='
          '1005000001:12000001:2,1005000002:12000002:1&orderFrom=BUY_NOW');
    });

    test('dos líneas de la misma opción van juntas', () {
      expect(
          aliCheckoutUrl([step('1'), step('2'), step('1', packs: 3)])
              .toString(),
          contains(
              'multiProducts=1005000001:12000001:4,1005000002:12000002:1&'));
    });

    test('sin saber qué opción es, no va', () {
      expect(step('1', sku: 'props:14:29').exact, isFalse);
      expect(step('1', packs: 0).exact, isFalse);
      expect(aliCheckoutUrl([step('1', sku: '')]), isNull);
      expect(aliCheckoutUrl([step('1', sku: ''), step('2')]).toString(),
          contains('multiProducts=1005000002:12000002:1&'));
    });

    test('se reconoce en el computador y en el teléfono, y nada más', () {
      bool is_(String url) => isAliCheckout(Uri.parse(url));
      expect(
          is_('https://www.aliexpress.com/p/trade/confirm.html?a=1'), isTrue);
      expect(is_('https://es.aliexpress.com/p/trade/confirm.html'), isTrue);
      expect(is_('https://m.aliexpress.com/s/placeorder/index?a=1'), isTrue);
      expect(is_('https://www.aliexpress.com/p/order/index.html'), isFalse);
      expect(
          is_('https://aliexpress.com.otra.cl/p/trade/confirm.html'), isFalse);
      expect(isAliCheckout(null), isFalse);
    });
  });

  group('el total', () {
    test('es el que dice la página, con el cupón que alcanza', () {
      final run = AliPurchaseRun(
          [step('1', paid: 70000), step('2', paid: 50000)],
          sale: sale(), missing: 1);
      // $120.000 son $100.840 sin IVA; el cupón baja $13.000 más su IVA.
      expect(run.coupon?.code, 'INV13');
      expect(run.total, 120000 - 13000 * 1.19);
      expect(run.left, 1);
    });

    test('sin llegar al mínimo no baja nada', () {
      final run = AliPurchaseRun([step('1', paid: 100000)], sale: sale());
      expect(run.coupon, isNull);
      expect(run.total, 100000);
    });

    test('lo que no se sabe qué opción es no suma y queda fuera', () {
      final run = AliPurchaseRun([step('1'), step('2', sku: '')], sale: sale());
      expect(run.total, 50000);
      expect(run.left, 1);
    });

    test('antes de la campaña se paga sin cupón', () {
      final run =
          AliPurchaseRun([step('1', paid: 90000)], sale: sale(open: false));
      expect(run.total, 100000);
      expect(run.coupon, isNull);
      expect(AliPurchaseRun([step('1', paid: 90000)]).total, 90000);
      expect(AliPurchaseRun([step('1', paid: null)]).total, isNull);
    });
  });

  group('en qué va', () {
    test('si la página no abrió se dice, y vuelve al abrirla de nuevo', () {
      final run = AliPurchaseRun([step('1')]);
      var said = 0;
      run.addListener(() => said++);
      run.opened(true);
      expect(said, 0);
      run.opened(false);
      expect(run.state, AliRunState.failed);
      run.opened(true);
      expect(run.state, AliRunState.confirming);
      expect(said, 2);
    });

    test('ya pagada no vuelve atrás', () {
      final run = AliPurchaseRun([step('1')])
        ..bought(AliRunState.unpaid)
        ..opened(false);
      expect(run.state, AliRunState.unpaid);
      run
        ..bought(AliRunState.done, orderId: 'caja', ref: 'AE1', total: 48000)
        ..bought(AliRunState.unread);
      expect(run.state, AliRunState.done);
      expect((run.orderId, run.ref, run.total), ('caja', 'AE1', 48000));
    });

    AliPurchase found(AliPurchaseState state) => AliPurchase(
          number: '8200000000000001',
          state: state,
          orderId: state == AliPurchaseState.ready ? 'caja' : null,
          ref: 'AE1',
          total: 48000,
        );

    test('lo pagado se sigue hasta que el ERP lo tiene', () async {
      final answers = [
        found(AliPurchaseState.unpaid),
        found(AliPurchaseState.reading),
        found(AliPurchaseState.ready),
      ];
      final run = AliPurchaseRun([step('1')]);
      final states = <AliRunState>[];
      run.addListener(() => states.add(run.state));
      await followAliPurchase(run, found(AliPurchaseState.reading),
          account: _Account((_) => answers.removeAt(0)), every: Duration.zero);
      expect(states, [
        AliRunState.reading,
        AliRunState.unpaid,
        AliRunState.reading,
        AliRunState.done,
      ]);
      expect(run.orderId, 'caja');
    });

    test('un pedido anulado no es la compra, y no se sigue para siempre',
        () async {
      final run = AliPurchaseRun([step('1')]);
      await followAliPurchase(run, found(AliPurchaseState.cancelled),
          account: _Account((_) => throw StateError('no se pregunta más')),
          every: Duration.zero);
      expect(run.state, AliRunState.unread);

      var asked = 0;
      final slow = AliPurchaseRun([step('1')]);
      await followAliPurchase(slow, found(AliPurchaseState.reading),
          account: _Account((_) {
        asked++;
        return found(AliPurchaseState.reading);
      }), every: Duration.zero, looks: 3);
      expect((asked, slow.state), (3, AliRunState.unread));
    });
  });

  group('la pestaña', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
    });
    Future<WorkspaceManager> spaces() async {
      final spaces = WorkspaceManager();
      addTearDown(spaces.dispose);
      // Las pestañas guardadas se leen al partir.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return spaces;
    }

    test('la misma compra sigue en la suya; otra parte en otra', () async {
      final tabs = await spaces(), account = _Account();
      bool open(List<AliPurchaseStep> steps) =>
          openAliPurchase(tabs, steps, sale: sale(), account: account);
      expect(open(const []), isFalse);
      expect(open([step('1', sku: '')]), isFalse);
      final cart = tabs.activeWorkspace!;
      final before = tabs.workspaces.length;
      expect(open([step('1'), step('2')]), isTrue);
      final tab = tabs.activeWorkspace!;
      final run = aliPurchaseRun(tab)!;
      expect(tabs.workspaces.length, before + 1);
      expect(
          Uri.decodeFull(tab.initialRoute),
          contains(
              'multiProducts=1005000001:12000001:1,1005000002:12000002:1'));

      tabs.switchToWorkspaceById(cart.id);
      expect(open([step('1'), step('2')]), isTrue);
      expect(tabs.activeWorkspace, same(tab));

      // Cambió una cantidad: es otra compra, y la anterior se suelta.
      tabs.switchToWorkspaceById(cart.id);
      expect(open([step('1', packs: 2), step('2')]), isTrue);
      expect(tabs.activeWorkspace, isNot(same(tab)));
      expect(run.ended, isTrue);
    });

    test('la que ya se pagó no se abre de nuevo; la de otro día parte de cero',
        () {
      for (final state in [
        AliRunState.unpaid,
        AliRunState.reading,
        AliRunState.unread,
        AliRunState.done,
      ]) {
        final run = AliPurchaseRun([step('1')], now: now)..bought(state);
        expect(run.isFresh(now.add(const Duration(hours: 2))), isTrue,
            reason: '$state: abrirla otra vez sería pagarla dos veces');
        expect(run.isFresh(now.add(const Duration(hours: 4))), isFalse);
      }
      // La que AliExpress no abrió se intenta otra vez.
      final failed = AliPurchaseRun([step('1')], now: now)..opened(false);
      expect(failed.isFresh(now), isFalse);
    });

    test('abierta otra vez, cuenta con los precios de ahora', () async {
      final tabs = await spaces(), account = _Account();
      bool open(double paid, int missing) =>
          openAliPurchase(tabs, [step('1', paid: paid)],
              missing: missing, account: account);
      open(20000, 0);
      final tab = tabs.activeWorkspace!;
      expect(
          (aliPurchaseRun(tab)!.total, aliPurchaseRun(tab)!.left), (20000, 0));
      open(25000, 1);
      expect(tabs.activeWorkspace, same(tab));
      expect(
          (aliPurchaseRun(tab)!.total, aliPurchaseRun(tab)!.left), (25000, 1));
    });

    test('queda anotado de qué producto es cada opción', () async {
      final tabs = await spaces(), account = _Account();
      openAliPurchase(tabs,
          [step('1', product: 'p-1', packs: 2, units: 8), step('2', sku: '')],
          account: account);
      await Future<void>.delayed(Duration.zero);
      expect([
        for (final step in account.noted)
          (step.productId, step.skuId, step.units)
      ], [
        ('p-1', '12000001', 8)
      ]);
    });

    test('si no se pudo anotar, la compra se abre igual', () async {
      final tabs = await spaces();
      final account = _Account()..noteError = StateError('sin red');
      expect(openAliPurchase(tabs, [step('1')], account: account), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(aliPurchaseRun(tabs.activeWorkspace), isNotNull);
    });

    test('en la web se abre aparte y no hay pestaña que acompañar', () async {
      final tabs = await spaces();
      final opened = <Uri>[];
      tabs.openPageOutside = opened.add;
      final before = tabs.workspaces.length;
      expect(openAliPurchase(tabs, [step('1')], account: _Account()), isTrue);
      expect(opened.single.path, '/p/trade/confirm.html');
      expect(tabs.workspaces.length, before);
    });
  });
}

class _Account extends AliAccountService {
  _Account([this._answer]);

  final AliPurchase Function(String number)? _answer;
  List<AliPurchaseStep> noted = const [];
  Object? noteError;

  @override
  Future<void> noteCheckout(Iterable<AliPurchaseStep> steps) async {
    if (noteError case final error?) throw error;
    noted = steps.toList();
  }

  @override
  Future<AliPurchase> purchase(String number) async => _answer!(number);
}
