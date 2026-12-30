import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/website/models/online_order_transfer.dart';
import 'package:vinabike_erp/modules/website/models/website_models.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/modules/website/widgets/online_order_transfer_flow.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El adaptador del 2026-12-23: se contó, quedó «por confirmar» y nadie volvió.
void main() {
  setUpAll(() => initializeDateFormatting('es'));

  testWidgets('contar lo único que lleva el pedido lo confirma ahí mismo',
      (tester) async {
    final service = _Service();
    await _pump(tester, service, items: 1);
    expect(find.text('Stock por confirmar'), findsOneWidget);

    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    // Vacío o corto, sólo se guarda: no promete lo que no hay.
    expect(find.text('Guardar y confirmar'), findsNothing);
    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(find.text('Guardar y confirmar'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Guardar'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1');
    await tester.pump();
    // Quien lo toca ve a quién le llega la cuenta.
    expect(
      find.text(
          'Al confirmar, datos de transferencia a cliente@example.invalid'),
      findsNWidgets(2),
    );
    await tester.tap(find.text('Guardar y confirmar'));
    await tester.pumpAndSettle();

    expect(service.calls, ['contar 5→1', 'confirmar']);
    expect(find.textContaining('Stock confirmado'), findsOneWidget);
  });

  testWidgets('«Sólo guardar» corrige el stock y no le escribe al cliente',
      (tester) async {
    final service = _Service();
    await _pump(tester, service, items: 1);
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.pump();
    await tester.tap(find.text('Sólo guardar'));
    await tester.pumpAndSettle();
    expect(service.calls, ['contar 5→3']);
    expect(find.text('Stock por confirmar'), findsOneWidget);
  });

  testWidgets('con más de un producto, contar uno no confirma los demás',
      (tester) async {
    final service = _Service();
    await _pump(tester, service, items: 2);
    await tester.tap(find.text('Contar').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '4');
    await tester.pump();
    expect(find.text('Guardar y confirmar'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(service.calls, ['contar 5→4']);
  });

  testWidgets('si al guardar el stock había cambiado, no confirma',
      (tester) async {
    final service = _Service()..countError = 'stock_moved';
    await _pump(tester, service, items: 1);
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1');
    await tester.pump();
    await tester.tap(find.text('Guardar y confirmar'));
    await tester.pumpAndSettle();
    expect(service.calls, ['contar 5→1']);
    expect(
        find.text('El stock cambió. Hay que contar de nuevo.'), findsOneWidget);
  });
}

Future<void> _pump(WidgetTester tester, _Service service,
    {required int items}) async {
  service.items = items;
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.vinabike,
      brightness: Brightness.light,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: OnlineOrderTransferFlow(
          order: _order(items),
          service: service,
          manual: null,
          builder: (panel, action) => Column(
            children: [
              if (panel != null) panel,
              if (action != null) Text(action.label),
            ],
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

OnlineOrder _order(int items) => OnlineOrder.fromJson({
      'id': 'order-1',
      'tenant_id': 'tenant-1',
      'order_number': 'WEB-1',
      'customer_email': 'cliente@example.invalid',
      'customer_name': 'Cliente',
      'subtotal': 4202,
      'tax_amount': 798,
      'total': 5000,
      'status': 'confirmed',
      'payment_status': 'pending',
      'payment_method': 'transfer',
      'created_at': '2026-12-22T20:53:00Z',
      'updated_at': '2026-12-22T20:53:00Z',
      'online_order_items': [
        for (var i = 1; i <= items; i++)
          {
            'id': 'line-$i',
            'order_id': 'order-1',
            'product_id': 'product-$i',
            'product_name': 'Repuesto $i',
            'quantity': 1,
            'unit_price': 5000,
            'subtotal': 5000,
          },
      ],
    });

class _Service extends Fake implements WebsiteService {
  final calls = <String>[];
  int items = 1;
  String? countError;
  int _stock = 5;

  OnlineOrderTransfer _state({DateTime? confirmedAt, String? error}) =>
      OnlineOrderTransfer(
        active: true,
        confirmedAt: confirmedAt,
        error: error,
        shelf: [
          for (var i = 1; i <= items; i++)
            (name: 'Repuesto $i', productId: 'product-$i', stock: _stock),
        ],
      );

  @override
  Future<OnlineOrderTransfer?> getOrderTransfer(OnlineOrder order) async =>
      _state();

  @override
  Future<OnlineOrderTransfer?> countOrderProduct(
    OnlineOrder order, {
    required String productId,
    required int seen,
    required int count,
  }) async {
    calls.add('contar $seen→$count');
    _stock = count;
    return _state(error: countError);
  }

  @override
  Future<OnlineOrderTransfer?> confirmOrderStock(
    OnlineOrder order, {
    required bool notifyShortage,
  }) async {
    calls.add(notifyShortage ? 'avisar' : 'confirmar');
    return _state(confirmedAt: DateTime.utc(2026, 12, 24, 12));
  }
}
