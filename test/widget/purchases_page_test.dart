import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/frame_capture.dart';
import '../support/purchase_shop.dart';

const _pc = Size(1440, 900);
const _phone = Size(412, 915);

String _page(int n) => '/purchases/${purchaseId(n)}';

/// Lo que ofrece «⋯», en orden.
Future<List<String>> _more(WidgetTester tester,
    [String key = 'purchase-more']) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await settlePurchaseShop(tester);
  return [
    for (final item
        in tester.widgetList(find.byWidgetPredicate((w) => w is PopupMenuItem)))
      tester
          .widgetList<Text>(find.descendant(
              of: find.byWidget(item), matching: find.byType(Text)))
          .map((text) => text.data ?? '')
          .join(' '),
  ];
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await settlePurchaseShop(tester);
}

Finder _rich(String text) => find.textContaining(text, findRichText: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('es');
    await prepareFrameCapture();
    if (frameCaptureDir != null) await loadPurchaseShopLetters();
    await preparePurchaseShop();
  });

  group('la lista', () {
    testWidgets('por mes, con lo que se compró; sólo se marca lo que pide algo',
        (tester) async {
      await openPurchaseShop(tester, '/purchases');
      expect(find.text('Facturas de compra'), findsOneWidget,
          reason: 'un título');
      expect(find.text('10 anotadas'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget, reason: 'y un «+»');
      expect(find.text('Diciembre'), findsOneWidget);
      expect(find.text('Noviembre'), findsOneWidget);
      expect(find.text(r'noviembre al 29: $81.515'), findsOneWidget);
      expect(find.text('Cámara 29 x 2.10, válvula francesa'), findsNWidgets(2));
      expect(find.text(' y 2 más'), findsOneWidget);
      expect(find.text('Sin recibir'), findsOneWidget);
      expect(find.text('2 por aclarar'), findsOneWidget);
      // Se debe una parte: el total sigue siendo el de la factura.
      expect(find.text(r'Vencida $30.932'), findsOneWidget);
      expect(find.text(r'$50.932'), findsOneWidget);
      // Pagada y recibida es lo normal.
      expect(_rich('Pagada'), findsNothing);
      expect(find.text('Recibida'), findsNothing);
      await closePurchaseShop(tester);
    });

    testWidgets('lo que llegó sin ingresar y lo que viene, arriba',
        (tester) async {
      final shop = await openPurchaseShop(tester, '/purchases');
      expect(find.text('En el taller, sin ingresar'), findsOneWidget);
      expect(find.text(r'3 productos · $84.000'), findsOneWidget);
      expect(find.text('ayer'), findsOneWidget,
          reason: 'fuera de un mes, el día dice cuál es');
      expect(find.text('En camino'), findsOneWidget);
      expect(find.textContaining('Llega el 31 de diciembre · 2 productos'),
          findsOneWidget);
      // Ya pagada y su caja no llega: también es lo que falta por llegar.
      expect(find.text('2 productos · comprada el 21 de diciembre'),
          findsOneWidget);
      await tester.tap(find.text('Ingresar'));
      await settlePurchaseShop(tester);
      expect(shop.opened, ['/purchases/box/caja-1']);
      await closePurchaseShop(tester);
    });

    testWidgets('si el mes pasado ya iba entero, no se repite', (tester) async {
      final shop = PurchaseShop()..purchases.remove(6);
      await openPurchaseShop(tester, '/purchases', shop: shop);
      expect(_rich('noviembre al 29'), findsNothing);
      expect(find.text(r'$81.515'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('buscar un producto muestra cada vez que se compró y a cuánto',
        (tester) async {
      await openPurchaseShop(tester, '/purchases');
      Future<void> search(String text) async {
        await tester.enterText(find.byType(TextField).first, text);
        await settlePurchaseShop(tester);
      }

      await search('camara 29');
      expect(find.text('2 compras · costo sin IVA'), findsOneWidget);
      expect(
          find.text('12 × Cámara 29 x 2.10, válvula francesa'), findsOneWidget);
      expect(find.text(r'$2.230 c/u'), findsOneWidget);
      expect(
          find.text('10 × Cámara 29 x 2.10, válvula francesa'), findsOneWidget);
      expect(find.text(r'$2.050 c/u'), findsOneWidget);
      expect(find.text(r'$65.593'), findsNothing,
          reason: 'el total de la factura no responde eso');
      expect(find.text('Bodega Central'), findsNothing,
          reason: 'su cámara es 26: el 29 está adentro de su número, 41297');
      expect(find.text('Diciembre'), findsNothing,
          reason: 'buscando, un total del mes no diría lo que parece');
      expect(find.text('En camino'), findsNothing);
      // El número entero, desde cuatro cifras de adentro, o cómo empieza.
      for (final number in const ['41297', '1297', '41']) {
        await search(number);
        expect(find.text('1 compra'), findsOneWidget, reason: number);
        expect(find.text('Bodega Central'), findsOneWidget, reason: number);
      }
      // De quién: también lo que ya llegó, para no anotarlo de nuevo.
      await search('bodega');
      expect(find.text('3 compras'), findsOneWidget);
      expect(find.text('En el taller, sin ingresar'), findsOneWidget);
      expect(find.text('En camino'), findsNothing);
      await search('bodega camara');
      expect(find.text('8 × Cámara 26 x 1.95, válvula de auto'), findsOneWidget,
          reason: 'de quién y qué, juntos');
      await search('nada de eso');
      expect(find.text('Nada con «nada de eso»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('purchases-clear')));
      await settlePurchaseShop(tester);
      expect(find.text('Diciembre'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('lo pendiente, a un toque; lo demás, en «⋯» con cuántas hay',
        (tester) async {
      await openPurchaseShop(tester, '/purchases');
      await tester.tap(find.text('2 pendientes'));
      await settlePurchaseShop(tester);
      expect(find.text('Pendientes: 2 compras'), findsOneWidget);
      expect(find.text('Ciclo Norte'), findsNothing);
      expect(find.text('2 por aclarar'), findsOneWidget);
      expect(find.text(r'Vencida $30.932'), findsOneWidget);
      await tester.tap(find.text('2 pendientes'));
      await settlePurchaseShop(tester);
      expect(find.text('Ciclo Norte'), findsWidgets);

      expect(await _more(tester, 'purchases-more'), [
        'Sin recibir · 1', 'Por aclarar · 1', 'Por pagar · 1', //
        'Nos deben · 1', 'Sin transporte · 6',
        'Borradores · 1', 'Anuladas · 1',
        'Más nuevas primero', 'Mayor monto primero', 'Por proveedor',
        'Actualizar',
      ]);
      await _choose(tester, 'Borradores · 1');
      expect(find.text('Borradores: 1 compra'), findsOneWidget);
      expect(find.text('Asiento de niño'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('en el computador se abre al lado; en el teléfono, entera',
        (tester) async {
      final shop = await openPurchaseShop(tester, '/purchases');
      await tester.tap(find.text('Importadora Sur').first);
      await settlePurchaseShop(tester);
      expect(find.text('Resolver diferencias'), findsOneWidget);
      expect(find.text('Repuestos Andinos'), findsWidgets,
          reason: 'la lista sigue ahí');
      expect(find.byKey(const ValueKey('purchases-new')), findsNothing,
          reason: 'un solo botón con relleno');
      await tester.tap(find.byTooltip('Cerrar'));
      await settlePurchaseShop(tester);
      expect(find.text('Resolver diferencias'), findsNothing);
      expect(shop.opened, isEmpty);
      await closePurchaseShop(tester);

      await openPurchaseShop(tester, '/purchases', size: _phone);
      expect(find.text('Compras'), findsOneWidget);
      expect(find.text('Facturas de compra'), findsNothing,
          reason: 'no cabe entero junto a los íconos');
      expect(tester.takeException(), isNull);
      expect(find.text('lun 28 · 14210 · Transportes del Sur'), findsOneWidget);
      await tester.tap(find.text('Cámara 29 x 2.10, válvula francesa').first);
      await settlePurchaseShop(tester);
      expect(_rich('Pagada con transferencia'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('si no se pudo leer lo dice, y se reintenta', (tester) async {
      final shop = PurchaseShop()..isOffline = true;
      await openPurchaseShop(tester, '/purchases', shop: shop);
      expect(find.text('No se pudieron leer las compras'), findsOneWidget);
      expect(find.text('Todavía no hay compras'), findsNothing);
      shop.isOffline = false;
      await tester.tap(find.text('Reintentar'));
      await settlePurchaseShop(tester);
      expect(find.text('Diciembre'), findsOneWidget);
      await closePurchaseShop(tester);
    });
  });

  group('la compra se mira', () {
    testWidgets('cuánto, con qué se pagó, si llegó y qué traía',
        (tester) async {
      await openPurchaseShop(tester, _page(1));
      expect(find.text('Ciclo Norte'), findsOneWidget);
      expect(
          find.text('Factura 14210 · lunes 28 de diciembre'), findsOneWidget);
      expect(find.text(r'$65.593'), findsOneWidget,
          reason: 'el total, una vez');
      expect(_rich('Pagada con transferencia · ayer'), findsOneWidget);
      expect(_rich('Recibida · hoy'), findsOneWidget);
      expect(_rich('12 × Cámara 29 x 2.10'), findsOneWidget);
      expect(find.text(r'$2.230 c/u · subió de $2.050'), findsOneWidget);
      expect(find.text(r'$2.460 c/u'), findsOneWidget);
      expect(find.text('Transportes del Sur'), findsOneWidget);
      expect(find.text(r'+$6.500'), findsOneWidget,
          reason: 'su despacho no va en el total');
      expect(find.text(r'Incluye IVA $10.473'), findsOneWidget);
      expect(find.text(r'$55.120'), findsOneWidget, reason: 'las líneas suman');
      expect(find.text('Contabilidad · 1 asiento'), findsOneWidget);
      // Nada que escribir y nada que resolver.
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Recibir'), findsNothing);
      await closePurchaseShop(tester);
    });

    testWidgets('cada nombre lleva a lo suyo', (tester) async {
      Future<void> goes(int n, Finder what, String where) async {
        final shop = await openPurchaseShop(tester, _page(n));
        await tester.tap(what);
        await settlePurchaseShop(tester);
        expect(shop.opened.single, startsWith(where));
        await closePurchaseShop(tester);
      }

      await goes(1, find.byKey(const ValueKey('purchase-supplier')),
          '/purchases/suppliers/');
      await goes(1, find.byKey(const ValueKey('purchase-money')),
          '/purchases/payments?paymentId=');
      await goes(1, find.byKey(const ValueKey('purchase-goods')),
          '/purchases/receipts/rec-1');
      await goes(
          1, find.text('Transportes del Sur'), '/accounting/expenses/gasto-1');
      await goes(
          3, find.text('Resolver diferencias'), '/purchases/receipts/rec-3');
      await goes(7, find.text(r'Registrar pago $30.932'),
          '/purchases/invoices/${purchaseId(7)}/payment');
    });

    testWidgets('lo que falta va en su botón, y lo que nos deben se ve',
        (tester) async {
      await openPurchaseShop(tester, _page(2));
      expect(find.text('Recibir'), findsOneWidget);
      expect(_rich('Sin recibir'), findsOneWidget);
      expect(find.text('Sin anotar'), findsOneWidget, reason: 'su despacho');
      await closePurchaseShop(tester);

      await openPurchaseShop(tester, _page(6));
      expect(find.text('Nos debe'), findsOneWidget);
      expect(find.text(r'−$6.000'), findsOneWidget);
      await closePurchaseShop(tester);

      await openPurchaseShop(tester, _page(9));
      expect(find.text('Anulada'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('un nombre leído con un salto de línea va en una',
        (tester) async {
      await openPurchaseShop(tester, _page(10));
      expect(_rich('Rayos de acero 262 mm C/U'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('si no se leyó lo que llegó, no la da por no recibida',
        (tester) async {
      final shop = PurchaseShop()
        ..down.addAll(const ['lista', '/purchase_receipt_lines']);
      await openPurchaseShop(tester, _page(1), shop: shop);
      expect(_rich('Pagada con transferencia'), findsOneWidget);
      expect(_rich('Sin recibir'), findsNothing);
      expect(find.text('Recibir'), findsNothing);
      expect(find.text('No se leyeron todos sus pagos y recepciones'),
          findsOneWidget);
      shop.down.clear();
      await tester.tap(find.text('Reintentar'));
      await settlePurchaseShop(tester);
      expect(_rich('Recibida · hoy'), findsOneWidget);
      expect(find.text('Transportes del Sur'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('una que ya no está lo dice', (tester) async {
      await openPurchaseShop(tester, _page(99));
      expect(find.text('Esta compra ya no está'), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await settlePurchaseShop(tester);
      expect(find.text('Diciembre'), findsOneWidget);
      await closePurchaseShop(tester);
    });
  });

  group('todo lo que se podía hacer tiene su camino', () {
    testWidgets('en «⋯», según en qué está', (tester) async {
      Future<void> offers(int n, List<String> what) async {
        await openPurchaseShop(tester, _page(n));
        expect(await _more(tester), what);
        await closePurchaseShop(tester);
      }

      await offers(1, [
        'Crear tarea', 'PDF', 'Devolver al proveedor', 'Nota de crédito', //
        'Deshacer pago', 'Anular recepción',
      ]);
      // Con lo suyo en el stock y un pago también: ahí mismo ofrece sacarlos.
      await offers(7, [
        'Crear tarea', 'PDF', 'Devolver al proveedor', 'Nota de crédito', //
        'Volver a enviada', 'Deshacer pago', 'Anular recepción',
      ]);
      await offers(10, [
        'Crear tarea', 'PDF', 'Devolver al proveedor', 'Nota de crédito', //
        'Volver a pagada',
      ]);
      await offers(8, ['Editar', 'Crear tarea', 'PDF', 'Eliminar borrador']);
      await offers(9, ['Crear tarea', 'PDF']);
    });

    testWidgets('un borrador se marca, se edita y se elimina', (tester) async {
      var shop = await openPurchaseShop(tester, _page(8));
      await tester.tap(find.text('Marcar enviada'));
      await settlePurchaseShop(tester);
      expect(shop.sent, ['estado sent']);
      expect(find.text('Confirmar'), findsOneWidget,
          reason: 'queda en lo que sigue');
      await _more(tester);
      await _choose(tester, 'Editar');
      expect(shop.opened, ['${_page(8)}?edit=true']);
      await closePurchaseShop(tester);

      shop = await openPurchaseShop(tester, _page(8));
      await _more(tester);
      await _choose(tester, 'Eliminar borrador');
      expect(shop.sent, isEmpty, reason: 'pregunta antes');
      await tester.tap(find.byKey(const ValueKey('purchase-accept')));
      await settlePurchaseShop(tester);
      expect(shop.sent, ['elimina 8']);
      expect(find.text('Borrador eliminado'), findsOneWidget);
      expect(find.text('Noviembre'), findsOneWidget, reason: 'y vuelve');
      await closePurchaseShop(tester);
    });

    testWidgets(
        'un borrador que tuvo un pago corregido queda anulado, y se dice',
        (tester) async {
      final shop = await openPurchaseShop(tester, _page(8),
          shop: PurchaseShop()..withHistory.add(8));
      await _more(tester);
      await _choose(tester, 'Eliminar borrador');
      await tester.tap(find.byKey(const ValueKey('purchase-accept')));
      await settlePurchaseShop(tester);
      expect(shop.sent, ['elimina 8']);
      expect(find.text('Quedó anulada, con la historia de su pago'),
          findsOneWidget);
      expect(find.text('Borrador eliminado'), findsNothing);
      expect(find.text('Anulada'), findsWidgets, reason: 'sigue a la vista');
      await closePurchaseShop(tester);
    });

    testWidgets(
        'volver atrás una que entró al stock pregunta y dice qué deshace',
        (tester) async {
      final shop = await openPurchaseShop(tester, _page(10));
      await _more(tester);
      await _choose(tester, 'Volver a pagada');
      expect(find.text('Lo que entró sale del stock.'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await settlePurchaseShop(tester);
      expect(shop.sent, isEmpty);
      await _more(tester);
      await _choose(tester, 'Volver a pagada');
      await tester.tap(find.byKey(const ValueKey('purchase-accept')).last);
      await settlePurchaseShop(tester);
      expect(shop.sent, ['estado paid']);
      await closePurchaseShop(tester);
    });

    testWidgets('anular la recepción pide el motivo, y queda sin recibir',
        (tester) async {
      final shop = await openPurchaseShop(tester, _page(1));
      await _more(tester);
      await _choose(tester, 'Anular recepción');
      expect(find.text('Salen del stock 28 unidades que entraron (hoy).'),
          findsOneWidget);
      final accept = find.byKey(const ValueKey('purchase-accept'));
      await tester.tap(accept);
      await settlePurchaseShop(tester);
      expect(shop.sent, isEmpty, reason: 'sin motivo no se anula');
      await tester.enterText(
          find.byKey(const ValueKey('purchase-why')), 'Era de otra factura');
      await settlePurchaseShop(tester);
      await tester.tap(accept);
      await settlePurchaseShop(tester);
      expect(shop.sent, ['anula rec-1: Era de otra factura']);
      expect(_rich('Sin recibir'), findsOneWidget);
      expect(find.text('Recepción anulada'), findsOneWidget);
      expect(find.text('Era de otra factura'), findsOneWidget);
      await closePurchaseShop(tester);
    });

    testWidgets('deshacer el pago dice cuál se borra', (tester) async {
      final shop = await openPurchaseShop(tester, _page(1));
      await _more(tester);
      await _choose(tester, 'Deshacer pago');
      expect(find.text('Transferencia, ayer'), findsOneWidget);
      expect(find.text(r'$65.593'), findsWidgets);
      expect(find.text('Se borra'), findsOneWidget);
      expect(find.text('Su movimiento del banco'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('undo-payment')));
      await settlePurchaseShop(tester);
      expect(shop.sent, ['deshace pago-0']);
      await closePurchaseShop(tester);
    });

    testWidgets('recibir abre la tabla de lo que llegó en el mismo lugar',
        (tester) async {
      await openPurchaseShop(tester, '/purchases');
      await tester.tap(find.text('Repuestos Andinos').first);
      await settlePurchaseShop(tester);
      await tester.tap(find.text('Recibir'));
      await settlePurchaseShop(tester);
      expect(find.text('Neumático 29 x 2.25'), findsWidgets);
      expect(find.byKey(const ValueKey('purchase-money')), findsNothing);
      expect(find.text('Diciembre'), findsOneWidget,
          reason: 'la lista sigue ahí');
      await closePurchaseShop(tester);
    });
  });

  // Las dos pantallas, como están y como quedan, con los mismos datos.
  for (final look in const ['antes', 'despues']) {
    for (final (name, size) in [('computador', _pc), ('telefono', _phone)]) {
      for (final brightness in Brightness.values) {
        testWidgets('$look, $name, ${brightness.name}', (tester) async {
          if (frameCaptureDir == null) return;
          Future<void> shot(String what, String location,
              [Future<void> Function()? then]) async {
            await openPurchaseShop(tester, location,
                size: size, brightness: brightness, asBefore: look == 'antes');
            await then?.call();
            await captureFrame('$look-$what-$name-${brightness.name}');
            await closePurchaseShop(tester);
          }

          await shot('compras', '/purchases');
          if (look == 'antes') {
            if (size == _phone) return;
            await shot('compra-al-lado', '/purchases', () async {
              await tester.tap(find.text('Repuestos Andinos').first);
              await settlePurchaseShop(tester);
            });
            return;
          }
          await shot('compra', _page(1));
          await shot('compra-sin-recibir', _page(2));
          await shot('compra-mas', _page(1), () => _more(tester));
          await shot('compras-mas', '/purchases',
              () => _more(tester, 'purchases-more'));
          await shot('compras-buscar', '/purchases', () async {
            await tester.enterText(find.byType(TextField).first, 'camara 29');
            await settlePurchaseShop(tester);
          });
          if (size == _phone) return;
          await shot('compra-al-lado', '/purchases', () async {
            await tester.tap(find.text('Ciclo Norte').first);
            await settlePurchaseShop(tester);
          });
        });
      }
    }
  }
}
