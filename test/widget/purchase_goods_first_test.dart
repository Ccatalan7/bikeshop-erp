import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/frame_capture.dart';
import '../support/pinned_clock.dart';
import '../support/purchase_shop.dart';
import '../support/real_fonts.dart';

/// Una compra con mercadería o pagos adentro no vuelve atrás sin sacarlos: la
/// ventana es una sola y las tres pantallas la usan.
const _pc = Size(1440, 900);
const _phone = Size(412, 915);

/// La 7 está confirmada y recibida. Con [later], en dos entregas. [paid]: con qué,
/// cuánto y cuándo.
PurchaseShop _shop({
  bool later = false,
  bool arrived = true,
  String status = 'confirmed',
  List<(String, double?, DateTime)> paid = const [],
}) {
  final shop = PurchaseShop();
  shop.purchases[7] = FixturePurchase(7,
      supplier: 'Bodega Central',
      number: '88120',
      on: shopClockToUtc(2026, 11, 5),
      status: status,
      prepaid: false,
      paid: paid,
      items: [
        bought('Freno hidráulico trasero', 2, 21400),
        bought('Cable de cambio', 10, 900),
      ],
      received: arrived ? shopClockToUtc(2026, 11, 6, 16) : null,
      later: later ? (shopClockToUtc(2026, 11, 9, 16), 4) : null);
  return shop;
}

final _transfer = ('Transferencia', 20000.0, shopClockToUtc(2026, 11, 7, 12));
final _cash = ('Efectivo', 5000.0, shopClockToUtc(2026, 11, 8, 12));

/// Las tres pantallas desde donde se vuelve atrás.
final _surfaces = <String, Future<void> Function(WidgetTester, PurchaseShop)>{
  'la factura nueva': (tester, shop) async {
    await openPurchaseShop(tester, '/purchases/${purchaseId(7)}', shop: shop);
    await tester.tap(find.byKey(const ValueKey('purchase-more')));
    await settlePurchaseShop(tester);
    await tester.tap(find.text('Volver a enviada'));
    await settlePurchaseShop(tester);
  },
  'la factura de siempre': (tester, shop) async {
    await openPurchaseShop(tester, '/purchases/${purchaseId(7)}',
        shop: shop, asBefore: true);
    await tester.tap(find.text('Volver a enviado'));
    await settlePurchaseShop(tester);
  },
  'la lista de siempre': (tester, shop) async {
    await openPurchaseShop(tester, '/purchases', shop: shop, asBefore: true);
    await tester.tap(find.text('Bodega Central').first);
    await settlePurchaseShop(tester);
    await tester.ensureVisible(find.text('Volver a enviado'));
    await tester.tap(find.text('Volver a enviado'));
    await settlePurchaseShop(tester);
  },
};

Finder get _takeOut => find.byKey(const ValueKey('purchase-goods-out'));

/// Lo que dice la ventana, no la compra que está detrás.
Finder _says(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await settlePurchaseShop(tester);
}

void main() {
  pinShopNow();
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('es');
    await prepareFrameCapture();
    // Con la letra de prueba, el doble de ancha, las pantallas de siempre no caben.
    await loadRealFonts();
    await loadPurchaseShopLetters();
    await preparePurchaseShop();
  });

  for (final MapEntry(key: where, value: goBack) in _surfaces.entries) {
    group(where, () {
      testWidgets('dice qué entró, la saca y vuelve sola', (tester) async {
        final shop = _shop()..shortAfter = 1;
        await goBack(tester, shop);
        expect(find.text('La mercadería ya entró'), findsOneWidget);
        expect(find.text('12 unidades'), findsOneWidget);
        expect(find.text('REC-07, 6 nov'), findsOneWidget);
        expect(find.text('1 producto'), findsOneWidget,
            reason: 'lo que queda bajo cero se sabe antes de aceptar');
        expect(find.text('Se borra'), findsOneWidget);
        expect(shop.sent, isEmpty, reason: 'mirar no cambia nada');
        await _tap(tester, _takeOut);
        expect(shop.sent, ['saca rec-7 y queda sent']);
        expect(find.text('La mercadería ya entró'), findsNothing);
        expect(
            find.textContaining('12 unidades fuera del stock, 1 producto bajo '
                'cero hasta recibirla de nuevo'),
            findsOneWidget);
        await closePurchaseShop(tester);
      });

      testWidgets('pagada en parte, deshace el pago y vuelve', (tester) async {
        final shop = _shop(arrived: false, paid: [_transfer]);
        await goBack(tester, shop);
        expect(find.text('Está pagada en parte'), findsOneWidget);
        expect(find.text('Se deshace el pago'), findsOneWidget);
        expect(find.text('Transferencia, 7 nov'), findsOneWidget);
        expect(find.text('Sale del stock'), findsNothing);
        await _tap(tester, find.text('Deshacer el pago'));
        expect(shop.sent, ['saca  y deshace pago-0 y queda sent']);
        expect(
            find.textContaining(r'pago de $20.000 deshecho'), findsOneWidget);
        await closePurchaseShop(tester);
      });

      testWidgets('se puede dejar como está', (tester) async {
        final shop = _shop();
        await goBack(tester, shop);
        await _tap(tester, find.text('Cancelar'));
        expect(find.text('La mercadería ya entró'), findsNothing);
        expect(shop.sent, isEmpty);
        expect(shop.purchases[7]!.status, 'confirmed');
        await closePurchaseShop(tester);
      });
    });
  }

  group('la ventana', () {
    final goBack = _surfaces['la factura nueva']!;

    /// La pregunta de siempre, sin mercadería de por medio.
    Future<void> asksAsBefore(WidgetTester tester, PurchaseShop shop) async {
      await goBack(tester, shop);
      expect(find.text('La mercadería ya entró'), findsNothing);
      expect(find.text('Se borra su asiento contable.'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('purchase-accept')));
    }

    testWidgets('mientras se decide no hay nada andando', (tester) async {
      await goBack(tester, _shop());
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await closePurchaseShop(tester);
    });

    testWidgets('con dos entregas salen las dos, y cada una se ve',
        (tester) async {
      final shop = _shop(later: true);
      await goBack(tester, shop);
      expect(find.text('12 unidades'), findsOneWidget);
      expect(find.text('REC-07-2, 9 nov'), findsOneWidget);
      expect(find.text('REC-07, 6 nov'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('Bajo cero, ya vendidos'), findsNothing);
      await _tap(tester, find.text('Anular las 2 recepciones'));
      expect(shop.sent, ['saca rec-7-2, rec-7 y queda sent']);
      expect(find.text('Volvió a enviada: 12 unidades fuera del stock'),
          findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('si la base no deja dice por qué, y no se movió nada',
        (tester) async {
      final shop = _shop(later: true);
      shop.stays['rec-7'] =
          'Void posted supplier returns before voiding this purchase receipt';
      await goBack(tester, shop);
      await _tap(tester, _takeOut);
      expect(
          find.text('No se pudo volver atrás: tiene una devolución al '
              'proveedor, que se anula primero'),
          findsOneWidget);
      expect(shop.sent, isEmpty);
      expect(shop.purchases[7]!.inside, hasLength(2));
      shop.stays.clear();
      await _tap(tester, _takeOut);
      expect(shop.sent, ['saca rec-7-2, rec-7 y queda sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('sólo saca lo que la persona vio', (tester) async {
      final shop = _shop();
      await goBack(tester, shop);
      // Otra persona recibe una segunda entrega con la ventana abierta.
      shop.purchases[7]!.arrivals
          .add(Arrival('rec-7-2', 'REC-07-2', shopClockToUtc(2026, 12, 29), 4));
      await _tap(tester, _takeOut);
      expect(shop.sent, isEmpty);
      expect(find.text('Cambió mientras tanto: esto es lo que hay ahora'),
          findsOneWidget);
      expect(find.text('REC-07-2, hoy'), findsOneWidget);
      await _tap(tester, find.text('Anular las 2 recepciones'));
      expect(shop.sent, ['saca rec-7-2, rec-7 y queda sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('si otra persona ya la anuló, sólo queda volver',
        (tester) async {
      final shop = _shop();
      await goBack(tester, shop);
      shop.purchases[7]!.arrivals.single.voided = 'Era de otra factura';
      await _tap(tester, _takeOut);
      expect(find.text('Ya no tiene nada adentro'), findsOneWidget);
      expect(find.text('Sale del stock'), findsNothing);
      await _tap(tester, find.text('Volver a enviada'));
      expect(shop.sent, ['saca  y queda sent']);
      expect(find.text('Volvió a enviada'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('con mercadería y dos pagos, dice cada cosa y deshace todo',
        (tester) async {
      final shop = _shop(paid: [_transfer, _cash])..inBank.add('pago-0');
      await goBack(tester, shop);
      expect(find.text('Ya entró y está pagada en parte'), findsOneWidget);
      expect(find.text('12 unidades'), findsOneWidget);
      expect(find.text('Se deshacen 2 pagos'), findsOneWidget);
      expect(_says(r'$25.000'), findsOneWidget);
      expect(_says('Efectivo, 8 nov'), findsOneWidget);
      expect(_says(r'$5.000'), findsOneWidget);
      expect(find.text('Su movimiento del banco'), findsOneWidget);
      expect(find.text('Por aclarar'), findsOneWidget);
      await _tap(tester, find.text('Deshacer todo'));
      expect(shop.sent, ['saca rec-7 y deshace pago-1, pago-0 y queda sent']);
      expect(
          find.text(r'Volvió a enviada: 12 unidades fuera del stock, 2 pagos '
              r'por $25.000 deshechos'),
          findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('lo transferido antes no se deshace: vuelve a quedar a favor',
        (tester) async {
      final shop = _shop(
          arrived: false, paid: [('Transferido antes', 20000, _transfer.$3)]);
      await goBack(tester, shop);
      expect(find.text('Vuelve a quedar a favor'), findsOneWidget);
      expect(find.text('Se deshace el pago'), findsNothing);
      await _tap(tester, find.text('Volver a enviada'));
      expect(find.text(r'Volvió a enviada: $20.000 a favor'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('un pago anotado con la ventana abierta no se deshace callado',
        (tester) async {
      final paid = <(String, double?, DateTime)>[];
      final shop = _shop(paid: paid);
      await goBack(tester, shop);
      paid.add(_transfer);
      await _tap(tester, _takeOut);
      expect(shop.sent, isEmpty);
      expect(find.text('Cambió mientras tanto: esto es lo que hay ahora'),
          findsOneWidget);
      expect(find.text('Se deshace el pago'), findsOneWidget);
      await _tap(tester, find.text('Deshacer todo'));
      expect(shop.sent, ['saca rec-7 y deshace pago-0 y queda sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('si el asiento del pago no está claro, lo dice',
        (tester) async {
      final shop = _shop(paid: [_transfer]);
      shop.stays['pago-0'] = 'Purchase payment has no recognized settlement '
          'journal; correction stopped for accounting review';
      await goBack(tester, shop);
      await _tap(tester, _takeOut);
      expect(
          find.text('No se pudo volver atrás: el asiento de su pago no está '
              'claro: se revisa en Contabilidad'),
          findsOneWidget);
      expect(shop.sent, isEmpty);
      await closePurchaseShop(tester);
    });

    testWidgets('sin nada adentro no pregunta por la mercadería',
        (tester) async {
      final shop = _shop();
      shop.purchases[7]!.arrivals.single.voided = 'Era de otra factura';
      await asksAsBefore(tester, shop);
      expect(shop.sent, ['estado sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('apagada en el taller, vuelve como antes', (tester) async {
      final shop = _shop()..goodsFirst = false;
      await asksAsBefore(tester, shop);
      expect(shop.sent, ['estado sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('con una base anterior, también', (tester) async {
      final shop = _shop()..goodsFirst = null;
      await asksAsBefore(tester, shop);
      expect(shop.sent, ['estado sent']);
      await closePurchaseShop(tester);
    });

    testWidgets('recibirla de nuevo propone el día en que llegó',
        (tester) async {
      final shop = _shop(later: true);
      await goBack(tester, shop);
      await _tap(tester, _takeOut);
      await _tap(tester, find.text('Confirmar'));
      await _tap(tester, find.text('Recibir'));
      expect(find.textContaining('06/11/2026'), findsOneWidget);
      await closePurchaseShop(tester);
    });
  });

  group('deshacer un pago pregunta lo mismo', () {
    final asks = <String, Future<void> Function(WidgetTester, PurchaseShop)>{
      'en la factura nueva': (tester, shop) async {
        await openPurchaseShop(tester, '/purchases/${purchaseId(7)}',
            shop: shop);
        await _tap(tester, find.byKey(const ValueKey('purchase-more')));
        await _tap(tester, find.textContaining('Deshacer'));
      },
      'en la factura de siempre': (tester, shop) async {
        await openPurchaseShop(tester, '/purchases/${purchaseId(7)}',
            shop: shop, asBefore: true);
        await _tap(tester, find.text('Deshacer pago'));
      },
      'en la lista de siempre': (tester, shop) async {
        await openPurchaseShop(tester, '/purchases',
            shop: shop, asBefore: true);
        await _tap(tester, find.text('Bodega Central').first);
        await tester.ensureVisible(find.text('Deshacer pago'));
        await _tap(tester, find.text('Deshacer pago'));
      },
    };
    for (final MapEntry(key: where, value: ask) in asks.entries) {
      testWidgets(where, (tester) async {
        final shop = _shop(status: 'paid', paid: [
          ('Transferencia', 56642, _transfer.$3),
          _cash,
        ])
          ..inBank.add('pago-1');
        await ask(tester, shop);
        expect(find.text('¿Deshacer el pago?'), findsOneWidget);
        expect(find.text('Efectivo, 8 nov'), findsOneWidget,
            reason: 'el último');
        expect(find.text('Por aclarar'), findsOneWidget);
        await _tap(tester, find.byKey(const ValueKey('undo-payment')));
        expect(shop.sent, ['deshace pago-1']);
        expect(find.text('Pago deshecho'), findsOneWidget);
        expect(shop.purchases[7]!.status, 'confirmed');
        await closePurchaseShop(tester);
      });

      testWidgets('$where, y si la base no deja dice por qué', (tester) async {
        final shop =
            _shop(status: 'paid', paid: [('Transferencia', null, _transfer.$3)])
              ..stays['pago-0'] = 'Esta compra ya no está.';
        await ask(tester, shop);
        await _tap(tester, find.byKey(const ValueKey('undo-payment')));
        expect(
            find.text('No se pudo deshacer el pago: Esta compra ya no está.'),
            findsOneWidget);
        await closePurchaseShop(tester);
      });
    }

    testWidgets('si no se pueden leer los pagos, lo dice en palabras',
        (tester) async {
      final shop =
          _shop(status: 'paid', paid: [('Transferencia', null, _transfer.$3)]);
      await openPurchaseShop(tester, '/purchases/${purchaseId(7)}', shop: shop);
      shop.down.add('/purchase_payments');
      await _tap(tester, find.byKey(const ValueKey('purchase-more')));
      await _tap(tester, find.textContaining('Deshacer'));
      expect(
          find.text('No se pudo deshacer el pago: No se pudieron cargar los '
              'pagos de la factura: sin red'),
          findsOneWidget);
      expect(shop.sent, isEmpty);
      await closePurchaseShop(tester);
    });

    testWidgets('sin saber del banco se pregunta igual', (tester) async {
      final shop =
          _shop(status: 'paid', paid: [('Transferencia', null, _transfer.$3)])
            ..goodsFirst = null;
      await asks['en la factura nueva']!(tester, shop);
      expect(find.text('Pago del 7 nov'), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('undo-payment')));
      expect(shop.sent, ['deshace pago-0']);
      await closePurchaseShop(tester);
    });
  });

  for (final (name, size) in [('computador', _pc), ('telefono', _phone)]) {
    for (final brightness in Brightness.values) {
      testWidgets('captura, $name, ${brightness.name}', (tester) async {
        if (frameCaptureDir == null) return;
        await openPurchaseShop(tester, '/purchases/${purchaseId(7)}',
            shop: _shop(later: true, paid: [_transfer, _cash])
              ..shortAfter = 1
              ..inBank.add('pago-0'),
            size: size,
            brightness: brightness);
        await _tap(tester, find.byKey(const ValueKey('purchase-more')));
        await _tap(tester, find.text('Volver a enviada'));
        await captureFrame('compra-atras-$name-${brightness.name}');
        await _tap(tester, find.text('Cancelar'));
        await _tap(tester, find.byKey(const ValueKey('purchase-more')));
        await _tap(tester, find.text('Deshacer el último pago'));
        await captureFrame('deshacer-pago-$name-${brightness.name}');
        await closePurchaseShop(tester);
      });
    }
  }
}
