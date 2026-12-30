import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';

import '../support/frame_capture.dart';
import '../support/sales_invoice_fixture.dart';

const _pc = Size(1360, 860);
const _phone = Size(412, 915);

String _page(int n) => '/sales/invoices/${invoiceId(n)}';

/// Lo que ofrece «⋯», en orden.
Future<List<String>> _more(WidgetTester tester,
    [String key = 'invoice-more']) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await settleInvoiceShop(tester);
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
  await settleInvoiceShop(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('es');
    await prepareFrameCapture();
    if (frameCaptureDir != null) await loadInvoiceShopLetters();
    await prepareInvoiceShop();
  });
  setUp(() => NewScreens.showsNew = true);

  group('la factura se mira', () {
    testWidgets('pagada: el total una vez, con qué y cuándo, y de dónde salió',
        (tester) async {
      await openInvoiceShop(tester, _page(1322));
      expect(find.text(r'$86.000'), findsOneWidget);
      expect(find.textContaining('Pagada con débito', findRichText: true),
          findsOneWidget);
      expect(find.text('Camila Rojas'), findsOneWidget);
      expect(find.text('PG-00902 · Trek Marlin 5'), findsOneWidget);
      expect(find.textContaining('×2', findRichText: true), findsOneWidget);
      expect(find.text(r'Neto $72.269 · IVA $13.731'), findsOneWidget);
      // Nada para escribir, y nada que resolver.
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('Cobrar'), findsNothing);
      expect(find.text('PDF'), findsOneWidget);
      // La referencia repetía el trabajo.
      expect(find.text('Referencia'), findsNothing);
      await closeInvoiceShop(tester);
    });

    testWidgets('la que debe lo dice, con su abono, y se cobra ahí',
        (tester) async {
      final shop = await openInvoiceShop(tester, _page(1320));
      expect(find.text('Pagada en parte'), findsOneWidget);
      expect(
          find.textContaining('Transferencia · hoy, 11:52', findRichText: true),
          findsOneWidget);
      expect(find.text(r'$30.000'), findsOneWidget);
      expect(find.text(r'descuento $2.000'), findsOneWidget);
      await tester.tap(find.text(r'Cobrar $28.000'));
      await settleInvoiceShop(tester);
      expect(shop.opened, ['${_page(1320)}/payment']);
      await closeInvoiceShop(tester);
    });

    testWidgets('de mostrador, anulada, con dos bicis y de la web',
        (tester) async {
      await openInvoiceShop(tester, _page(1321));
      expect(find.text('Mostrador'), findsOneWidget);
      expect(find.text('Venta rápida'), findsOneWidget);
      // Pagada no se edita: hoy tampoco se le puede poner cliente.
      expect(find.text('Poner cliente'), findsNothing);
      await closeInvoiceShop(tester);

      await openInvoiceShop(tester, _page(1316));
      expect(find.text('Anulada'), findsOneWidget);
      expect(find.textContaining('Se marcó dos veces'), findsOneWidget);
      await closeInvoiceShop(tester);

      await openInvoiceShop(tester, _page(1318));
      expect(find.text('Bianchi Stone 27.5'), findsOneWidget);
      expect(find.text('Royal Baby 20'), findsOneWidget);
      expect(find.text('Pagada'), findsOneWidget);
      expect(find.textContaining('Efectivo · ayer, 17:15', findRichText: true),
          findsOneWidget);
      expect(find.textContaining('Crédito · ayer, 17:16', findRichText: true),
          findsOneWidget,
          reason: 'como se dice en el mesón');
      await closeInvoiceShop(tester);
    });

    testWidgets('cada nombre lleva a lo suyo', (tester) async {
      Future<void> goes(int n, Finder what, String where) async {
        final shop = await openInvoiceShop(tester, _page(n));
        await tester.tap(what);
        await settleInvoiceShop(tester);
        expect(shop.opened.single, startsWith(where));
        await closeInvoiceShop(tester);
      }

      await goes(1322, find.text('Camila Rojas'), '/clientes/');
      await goes(1322, find.text('PG-00902 · Trek Marlin 5'), '/taller/pegas/');
      await goes(1322, find.byKey(const ValueKey('invoice-paid-with')),
          '/sales/payments?paymentId=');
      await goes(
          1320,
          find.textContaining('Transferencia · ', findRichText: true),
          '/sales/payments?paymentId=');
      await goes(
          1319, find.text('WEB-26-00031 · Envío'), '/website/orders?order=');
    });

    testWidgets('sus asientos van cerrados y dicen cuántos son',
        (tester) async {
      await openInvoiceShop(tester, _page(1322));
      expect(find.text('Contabilidad · 1 asiento'), findsOneWidget);
      expect(find.text('1201 · Clientes'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('invoice-accounting')));
      await settleInvoiceShop(tester);
      expect(find.text('1201 · Clientes'), findsOneWidget);
      await closeInvoiceShop(tester);
    });
  });

  group('todo lo que se podía hacer tiene su camino', () {
    testWidgets('en «⋯», según en qué está', (tester) async {
      Future<void> offers(int n, List<String> menu) async {
        await openInvoiceShop(tester, _page(n));
        expect(await _more(tester), menu, reason: 'FV-0$n');
        await closeInvoiceShop(tester);
      }

      await offers(1322, [
        'Conversación del equipo',
        'PDF con diagnóstico', 'Imprimir', 'Imprimir con diagnóstico', //
        'Deshacer pago', 'Devolución física', 'Nota de crédito',
      ]);
      await offers(1321, [
        'Conversación del equipo', 'Imprimir', 'Deshacer pago', //
        'Devolución física', 'Nota de crédito',
      ]);
      await offers(1320, [
        'Editar', 'Conversación del equipo', 'PDF', 'PDF con diagnóstico', //
        'Imprimir', 'Imprimir con diagnóstico', 'Deshacer pago',
        'Nota de crédito',
      ]);
      await offers(1315, [
        'Editar', 'Conversación del equipo', 'PDF', 'PDF con diagnóstico', //
        'Imprimir', 'Imprimir con diagnóstico', 'Volver a enviada',
        'Nota de crédito',
      ]);
      await offers(1313, [
        'Editar', 'Conversación del equipo', 'PDF', 'Imprimir', //
        'Volver a borrador', 'Descartar factura',
      ]);
      await offers(1312, [
        'Editar', 'Conversación del equipo', 'PDF', 'Imprimir', //
        'Eliminar borrador',
      ]);
    });

    testWidgets('los cambios de estado son los de siempre', (tester) async {
      var shop = await openInvoiceShop(tester, _page(1312));
      await tester.tap(find.text('Marcar enviada'));
      await settleInvoiceShop(tester);
      expect(shop.sent, ['estado sent']);
      await closeInvoiceShop(tester);

      shop = await openInvoiceShop(tester, _page(1313));
      await tester.tap(find.text('Confirmar'));
      await settleInvoiceShop(tester);
      expect(shop.sent, ['estado confirmed']);
      await closeInvoiceShop(tester);

      shop = await openInvoiceShop(tester, _page(1313));
      await _more(tester);
      await _choose(tester, 'Volver a borrador');
      expect(shop.sent, ['estado draft']);
      await closeInvoiceShop(tester);

      // Devuelve stock y borra su asiento: pregunta.
      shop = await openInvoiceShop(tester, _page(1315));
      await _more(tester);
      await _choose(tester, 'Volver a enviada');
      expect(shop.sent, isEmpty);
      await _choose(tester, 'Volver a enviada');
      expect(shop.sent, ['estado sent']);
      await closeInvoiceShop(tester);
    });

    testWidgets('deshacer un pago y eliminar un borrador preguntan antes',
        (tester) async {
      var shop = await openInvoiceShop(tester, _page(1318));
      await _more(tester);
      await _choose(tester, 'Deshacer el último pago');
      expect(find.text('¿Deshacer el pago?'), findsOneWidget);
      expect(find.text('Tarjeta de crédito, ayer, 17:16'), findsOneWidget,
          reason: 'cuál es');
      expect(find.text(r'$28.000'), findsWidgets);
      expect(find.text('Su movimiento del banco'), findsNothing);
      expect(shop.sent, isEmpty);
      await _choose(tester, 'Deshacer pago');
      expect(shop.sent, ['deshace pago-1']);
      expect(find.text('Pago deshecho'), findsOneWidget);
      expect(find.textContaining('Cobrar'), findsWidgets,
          reason: 'la venta vuelve a deberlo');
      await closeInvoiceShop(tester);

      shop = await openInvoiceShop(tester, _page(1312));
      await _more(tester);
      await _choose(tester, 'Eliminar borrador');
      expect(shop.sent, isEmpty);
      await _choose(tester, 'Eliminar borrador');
      expect(shop.sent, ['elimina 1312']);
      expect(find.text('Borrador eliminado'), findsOneWidget);
      await closeInvoiceShop(tester);
    });

    testWidgets('uno que el banco explica lo dice, con los que van con él',
        (tester) async {
      final shop = await openInvoiceShop(tester, _page(1318),
          prepare: (shop) => shop.inBank['pago-1'] = 2);
      await _more(tester);
      await _choose(tester, 'Deshacer el último pago');
      expect(find.text('Su movimiento del banco'), findsOneWidget);
      expect(find.text('Por aclarar'), findsOneWidget);
      expect(find.text('También explica otros 2 pagos'), findsOneWidget);
      await _choose(tester, 'Cancelar');
      expect(shop.sent, isEmpty, reason: 'y se puede dejar como está');
      await closeInvoiceShop(tester);
    });

    testWidgets('si la base no deja dice por qué, y no cambia nada',
        (tester) async {
      final shop = await openInvoiceShop(tester, _page(1319),
          prepare: (shop) => shop.stays['pago-0'] =
              'Este pago es del pedido web WEB-26-00031: se corrige en el '
                  'pedido.');
      await _more(tester);
      await _choose(tester, 'Deshacer pago');
      await _choose(tester, 'Deshacer pago');
      expect(
          find.text('No se pudo deshacer el pago: Este pago es del pedido web '
              'WEB-26-00031: se corrige en el pedido.'),
          findsOneWidget);
      expect(shop.sent, isEmpty);
      expect(find.textContaining('Cobrar'), findsNothing);
      await closeInvoiceShop(tester);
    });

    testWidgets(
        'un borrador que tuvo un pago corregido queda anulado, y se dice',
        (tester) async {
      final shop = await openInvoiceShop(tester, _page(1312),
          prepare: (shop) => shop.withHistory.add(1312));
      await _more(tester);
      await _choose(tester, 'Eliminar borrador');
      await _choose(tester, 'Eliminar borrador');
      expect(shop.sent, ['elimina 1312']);
      expect(find.text('Quedó anulada, con la historia de su pago'),
          findsOneWidget);
      expect(find.text('Anulada'), findsWidgets, reason: 'sigue a la vista');
      await closeInvoiceShop(tester);
    });

    testWidgets('editar trae el formulario de siempre, y cancelar vuelve',
        (tester) async {
      await openInvoiceShop(tester, _page(1312));
      expect(find.byType(TextField), findsNothing);
      await _more(tester);
      await _choose(tester, 'Editar');
      expect(find.text('Guardar borrador'), findsOneWidget);
      expect(find.byType(TextField), findsWidgets);
      await tester.tap(find.text('Cancelar'));
      await settleInvoiceShop(tester);
      expect(find.byKey(const ValueKey('invoice-more')), findsOneWidget);
      await closeInvoiceShop(tester);

      // Desde la lista ya se apretó «Editar»: no se pide dos veces.
      await openInvoiceShop(tester, '${_page(1312)}/edit?editar=1');
      expect(find.text('Guardar borrador'), findsOneWidget);
      await closeInvoiceShop(tester);
      await openInvoiceShop(tester, '${_page(1322)}/edit?editar=1');
      expect(find.text('Guardar borrador'), findsNothing,
          reason: 'una pagada no se edita');
      await closeInvoiceShop(tester);
    });
  });

  group('la lista', () {
    testWidgets('por día, con su total, qué fue cada una y con qué se pagó',
        (tester) async {
      await openInvoiceShop(tester, '/sales/invoices');
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('Ayer'), findsOneWidget);
      expect(find.text(r'Vendido $153.000'), findsOneWidget);
      expect(find.text('PG-00902 · Trek Marlin 5'), findsOneWidget);
      expect(find.text('Piola de freno +2'), findsOneWidget);
      expect(find.text('Efectivo + Crédito'), findsOneWidget);
      expect(find.text('Mostrador'), findsNWidgets(3));
      // Sólo se marca la que debe, y la vencida se distingue.
      expect(find.text(r'Debe $28.000'), findsOneWidget);
      expect(find.text(r'Vencida $36.000'), findsOneWidget);
      expect(find.textContaining('Pagad'), findsNothing);
      expect(find.text('FV-01316'), findsNothing, reason: 'anulada');
      await closeInvoiceShop(tester);
    });

    testWidgets('las que deben, un estado y el orden', (tester) async {
      await openInvoiceShop(tester, '/sales/invoices');
      await tester.tap(find.byKey(const ValueKey('invoice-list-owing')));
      await settleInvoiceShop(tester);
      expect(find.text('Camila Rojas'), findsNothing);
      expect(find.text('Tomás Leiva'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('invoice-list-owing')));
      await settleInvoiceShop(tester);
      expect(find.text('Camila Rojas'), findsOneWidget);

      final menu = await _more(tester, 'invoice-list-more');
      expect(menu, [
        'Nueva factura',
        'Pagadas 7', 'Confirmadas 2', 'Enviadas 1', 'Borradores 1', //
        'Anuladas 1',
        'Más nuevas primero', 'Más antiguas primero', 'Mayor monto primero',
        'Mayor deuda primero', 'Por cliente', 'Por folio', 'Actualizar',
      ]);
      await _choose(tester, 'Anuladas');
      expect(find.text('FV-01316'), findsOneWidget);
      expect(find.text('Anulada'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('invoice-list-status')));
      await settleInvoiceShop(tester);
      expect(find.text('Camila Rojas'), findsOneWidget);

      await _more(tester, 'invoice-list-more');
      await _choose(tester, 'Mayor monto primero');
      expect(find.text('Hoy'), findsNothing, reason: 'sin orden por día');
      await closeInvoiceShop(tester);
    });

    testWidgets('se busca por lo que se vendió, y se muestra lo que calzó',
        (tester) async {
      await openInvoiceShop(tester, '/sales/invoices');
      Future<void> search(String text) async {
        await tester.enterText(find.byType(TextField).first, text);
        await tester.pump(const Duration(seconds: 1));
        await settleInvoiceShop(tester);
      }

      await search('cassette');
      expect(find.text('Camila Rojas'), findsOneWidget);
      expect(find.text('Tomás Leiva'), findsNothing);
      expect(
          find.text('PG-00902 · Cassette 8 velocidades 11-34'), findsOneWidget);
      await search('orion');
      expect(find.text('PG-00897 · Oxford Orion 3'), findsOneWidget);
      await search('nada de eso');
      expect(find.text('Nada con «nada de eso»'), findsOneWidget);
      await closeInvoiceShop(tester);
    });

    testWidgets('en el computador se abre al lado, y ahí mismo se cobra',
        (tester) async {
      final shop = await openInvoiceShop(tester, '/sales/invoices');
      await tester.tap(find.text('Tomás Leiva'));
      await settleInvoiceShop(tester);
      expect(find.text(r'Cobrar $28.000'), findsOneWidget);
      expect(find.text('Camila Rojas'), findsOneWidget,
          reason: 'la lista sigue ahí');
      await tester.tap(find.text(r'Cobrar $28.000'));
      await settleInvoiceShop(tester);
      expect(find.text('Camila Rojas'), findsOneWidget,
          reason: 'y también al cobrar');
      await tester
          .tap(find.byKey(const ValueKey('payment-charge-method-card_debit')));
      await settleInvoiceShop(tester);
      await tester.tap(find.byKey(const ValueKey('payment-charge-submit')));
      await settleInvoiceShop(tester);
      expect(shop.sent, ['cobra 28000 card_debit taxIncluded'],
          reason: 'el comando de siempre, una vez');
      // Vuelve sola a la factura, y de ahí se cierra.
      expect(find.byKey(const ValueKey('invoice-more')), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await settleInvoiceShop(tester);
      expect(find.byKey(const ValueKey('invoice-more')), findsNothing);
      expect(shop.opened, isEmpty);
      await closeInvoiceShop(tester);
    });

    testWidgets('en el teléfono, dos renglones y se abre entera',
        (tester) async {
      await openInvoiceShop(tester, '/sales/invoices', size: _phone);
      expect(find.text('FV-01322 · PG-00902 · Trek Marlin 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Camila Rojas'));
      await settleInvoiceShop(tester);
      expect(find.textContaining('Pagada con débito', findRichText: true),
          findsOneWidget);
      await closeInvoiceShop(tester);
    });
  });

  // Las dos pantallas, como están y como quedan, con los mismos datos.
  for (final look in const ['antes', 'despues']) {
    for (final (name, size) in [('computador', _pc), ('telefono', _phone)]) {
      for (final brightness in Brightness.values) {
        testWidgets('$look, $name, ${brightness.name}', (tester) async {
          if (frameCaptureDir == null) return;
          NewScreens.showsNew = look == 'despues';
          Future<void> shot(String what, String location,
              [Future<void> Function()? then]) async {
            await openInvoiceShop(tester, location,
                size: size,
                brightness: brightness,
                prepare: (shop) => shop.inBank['pago-1'] = 2);
            await then?.call();
            await captureFrame('$look-$what-$name-${brightness.name}');
            await closeInvoiceShop(tester);
          }

          await shot('facturas', '/sales/invoices');
          await shot('factura-pagada', _page(1322));
          await shot('factura-debe', _page(1320));
          if (look == 'antes') return;
          await shot('factura-mas', _page(1322), () => _more(tester));
          await shot('facturas-mas', '/sales/invoices',
              () => _more(tester, 'invoice-list-more'));
          await shot('factura-dos-bicis', _page(1318));
          await shot('deshacer-pago', _page(1318), () async {
            await _more(tester);
            await _choose(tester, 'Deshacer el último pago');
          });
          if (size == _phone) return;
          await shot('facturas-al-lado', '/sales/invoices', () async {
            await tester.tap(find.text('Tomás Leiva'));
            await settleInvoiceShop(tester);
          });
        });
      }
    }
  }
}
