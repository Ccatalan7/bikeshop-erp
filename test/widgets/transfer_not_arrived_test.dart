import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/online_order_transfer.dart';
import 'package:vinabike_erp/modules/website/models/website_models.dart';
import 'package:vinabike_erp/modules/website/widgets/transfer_not_arrived_dialog.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/utils/chilean_utils.dart';

import '../support/frame_capture.dart';

/// Una transferencia web confirmada por error: qué pasa si se dice que no llegó, y
/// cómo quedó (20261231321000).
OnlineOrder _order({
  String status = 'ready_for_pickup',
  String? invoice = 'venta-1',
  int items = 1,
  bool onOrder = false,
}) =>
    OnlineOrder.fromJson({
      'id': 'pedido-1',
      'tenant_id': 'tienda',
      'order_number': 'WEB-26-00033',
      'customer_name': 'Cliente inventado',
      'customer_email': 'cliente@example.invalid',
      'delivery_type': status == 'ready_for_pickup' ? 'pickup' : 'shipping',
      'payment_method': 'transfer',
      'payment_status': 'paid',
      'status': status,
      'sales_invoice_id': invoice,
      'subtotal': 10000,
      'tax_amount': 1900,
      'total': 11900,
      'created_at': '2026-12-15T13:00:00Z',
      'updated_at': '2026-12-15T13:00:00Z',
      'online_order_items': [
        for (var i = 0; i < items; i++)
          {
            'id': 'linea-$i',
            'order_id': 'pedido-1',
            'product_name': 'Cámara 29',
            'quantity': 1,
            'unit_price': 11900,
            'subtotal': 11900,
            if (onOrder) 'fulfillment': 'on_order',
            'created_at': '2026-12-15T13:00:00Z',
          },
      ],
    });

Future<bool?> _ask(
  WidgetTester tester,
  OnlineOrder order, {
  bool inBank = false,
  Size size = const Size(360, 740),
  Brightness brightness = Brightness.light,
  double text = 1,
  String tap = 'No llegó',
  Future<void> Function()? meanwhile,
}) async {
  bool? answer;
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike, brightness: brightness),
    builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: app!),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await askTransferNotArrived(context,
              order: order, inBank: inBank),
          child: const Text('Abrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  await meanwhile?.call();
  await tester.tap(find.text(tap));
  await tester.pumpAndSettle();
  return answer;
}

/// Cada dato con lo que tiene escrito al lado.
Finder _fact(String name, String value) => find.byWidgetPredicate((widget) {
      if (widget is! Row || widget.children.length != 3) return false;
      final [first, _, last] = widget.children;
      return first is Expanded &&
          last is ConstrainedBox &&
          (first.child as Text).data == name &&
          (last.child! as Text).data == value;
    });

void main() {
  setUpAll(prepareFrameCapture);

  for (final (name, size, text) in const [
    ('computador', Size(1280, 800), 1.0),
    ('telefono', Size(360, 740), 1.0),
    ('letra-grande', Size(360, 740), 1.3),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('dice cómo queda todo ($name, ${brightness.name})',
          (tester) async {
        final yes = await _ask(
          tester,
          _order(),
          inBank: name != 'computador',
          size: size,
          brightness: brightness,
          text: text,
          meanwhile: () async {
            expect(_fact('WEB-26-00033', ChileanUtils.formatCurrency(11900)),
                findsOneWidget);
            expect(_fact('Pedido', 'Espera su pago'), findsOneWidget);
            expect(_fact('Venta', 'Fuera de los libros'), findsOneWidget);
            expect(_fact('Producto', 'Apartado un día'), findsOneWidget);
            expect(_fact('Su movimiento del banco', 'Por aclarar'),
                name == 'computador' ? findsNothing : findsOneWidget);
            expect(_fact('Correo al cliente', 'No se envía'), findsOneWidget);
            expect(find.textContaining('devol'), findsNothing);
            await captureFrame('no-llego-$name-${brightness.name}');
          },
        );
        expect(yes, isTrue);
      });
    }
  }

  testWidgets('lo que ya salió no vuelve: la venta queda por cobrar',
      (tester) async {
    final yes = await _ask(tester, _order(status: 'shipped', items: 2),
        tap: 'Cancelar', meanwhile: () async {
      expect(_fact('Pedido', 'Despachado, sin pagar'), findsOneWidget);
      expect(_fact('Venta', 'Queda por cobrar'), findsOneWidget);
      expect(find.textContaining('Apartado'), findsNothing);
      await captureFrame('no-llego-despachado');
    });
    expect(yes, isFalse);
    await _ask(tester, _order(status: 'delivered'), meanwhile: () async {
      expect(_fact('Pedido', 'Entregado, sin pagar'), findsOneWidget);
    });
  });

  testWidgets('lo que venía a pedido espera el pago', (tester) async {
    await _ask(
        tester, _order(status: 'confirmed', invoice: null, onOrder: true),
        meanwhile: () async {
      expect(_fact('Lo que viene a pedido', 'Se pide cuando pague'),
          findsOneWidget);
      expect(find.text('Venta'), findsNothing);
    });
    await _ask(tester, _order(items: 2), meanwhile: () async {
      expect(_fact('Productos', 'Apartados un día'), findsOneWidget);
    });
  });

  test('cómo quedó, en una línea', () {
    String said(Object? raw) =>
        OnlineTransferNotArrived.fromJson(raw).describe('WEB-1');
    expect(said({'changed': true, 'sale': 'waiting'}), 'WEB-1 espera su pago');
    expect(said({'changed': true, 'sale': 'owed'}), 'WEB-1 queda por cobrar');
    expect(said({'changed': false}), 'WEB-1 ya esperaba su pago');
    expect(
        said({
          'changed': true,
          'sale': 'waiting',
          'told': ['ready_for_pickup'],
        }),
        'WEB-1 espera su pago · correo ya enviado: listo para retiro');
    expect(() => said({'sale': 'owed'}), throwsFormatException);
    expect(() => said(null), throwsFormatException);
  });
}
