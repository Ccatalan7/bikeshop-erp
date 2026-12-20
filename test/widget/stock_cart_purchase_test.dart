import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/product_spec_proposal.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_cart_proposals.dart';
import 'package:vinabike_erp/shared/services/stock_cart_purchase.dart';
import 'package:vinabike_erp/shared/services/aliexpress_daily_invoice_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(prepareFrameCapture);
  final day = DateTime(2026, 12, 20);
  Map<String, dynamic> order(String status,
          {String ref = '700001', String date = '2026-12-20'}) =>
      {
        'statusText': status,
        'orderDate': date,
        'orderNumber': ref,
        'total': 1200,
        'items': [
          {
            'itemId': '123456',
            'variantKey': 'sku:101',
            'variant': '160 mm',
            'quantity': 4,
            'sourcePurchaseQuantity': 2,
            'title': 'Privado'
          },
          {
            'itemId': '123456',
            'variantKey': 'sku:102',
            'variant': '180 mm',
            'quantity': 1
          },
          {'itemId': '123456', 'variantKey': 'sku:103', 'quantity': 0},
          {'itemId': '123456', 'quantity': 8},
        ]
      };
  test(
      'lee paquetes distintos antes de juntar la factura, sin mandar el resto del pedido',
      () {
    final payments = StockCartPurchase.payments([
      order('Pagado'),
      order('En tránsito'),
      order('Awaiting shipment', ref: '700002'),
      order('Paid', ref: '700003', date: '2026-12-19'),
    ], day);
    expect(payments.map((e) => e['ref']), ['700001', '700002']);
    expect(payments.first['items'], [
      {
        'item_id': '123456',
        'variant_key': 'sku:101',
        'variant': '160 mm',
        'packs': 2
      },
      {
        'item_id': '123456',
        'variant_key': 'sku:102',
        'variant': '180 mm',
        'packs': 1
      },
    ]);
  });
  test('la factura y la conciliación usan la misma publicación de ambos países',
      () {
    final purchase = order('Paid')
      ..['items'] = [
        {
          'itemId': '3256799813685371',
          'variantKey': 'sku:10001',
          'selectedVariant': 'R7',
          'quantity': 1,
          'unitPrice': 1200,
          'description': 'Pieza de prueba'
        }
      ];
    final p =
        StockCartPurchase.payments([purchase], day).single['items'].single;
    expect(p['item_id'], '1005000000000123');
    expect(p['variant'], 'R7');
    final invoice = AliExpressDailyInvoiceService.buildDailyInvoice(
        date: day, orders: [purchase]);
    expect(invoice['items'].single['itemId'], p['item_id']);
  });

  test('sin evidencia de pago o al anular, el pedido no se cierra', () {
    for (final label in [
      '',
      'Closed',
      'Pendiente de pago',
      'Unpaid',
      'No pagado',
      'Awaiting payment',
      'Pago cancelado',
      'Refunded',
      'Pago en revisión'
    ]) {
      expect(StockCartPurchase.payments([order(label)], day), isEmpty,
          reason: label);
    }
  });
  test(
      'el dato sólo se puede ofrecer en el control de la misma unidad y dominio',
      () {
    const p = ProductSpecProposal(
        key: 'size', value: '160', unit: 'mm', citation: 'Foto 1 · 160 mm');
    expect(p.forControl('number', 'mm', ['140', '160']), 160);
    expect(p.forControl('number', 'mm', ['140']), null);
    expect(p.forControl('number', 'cm', []), null);
    expect(p.forControl('multi_select', 'mm', []), null);
    expect(p.forControl('single_select', 'mm', ['140', '160']), '160');
  });
  PurchaseInvoiceItem line(String id, {String ref = '700001'}) =>
      PurchaseInvoiceItem(
          productId: id,
          unitCost: 100,
          sourceOrderNumbers: [ref],
          supplierListingId: '123456',
          supplierVariantKey: 'sku:101',
          selectedOption: '160 mm');
  test(
      'una caja sin código o una publicación que se desarma en varios productos no hereda la ficha',
      () {
    expect(
        StockCartProposals(supplierId: 's', items: [line('a'), line('b')])
            .sources,
        isEmpty);
    expect(
        StockCartProposals.box(
            supplierId: 's',
            reference: '700001',
            entries: const [(line: 'l', code: null, product: 'a')]).sources,
        isEmpty);
    expect(
        StockCartProposals.box(
                supplierId: 's',
                reference: '700001',
                entries: const [(line: 'l', code: '123456', product: 'a')])
            .sources
            .single['box_line'],
        'l');
  });
  for (final phone in [true, false]) {
    testWidgets(
        'el ingreso cita la foto y no guarda por cuenta propia · ${phone ? 'teléfono' : 'escritorio'}',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          phone ? const Size(412, 915) : const Size(820, 400);
      addTearDown(tester.view.reset);
      var calls = 0;
      Widget page(String? supplier) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.pacific,
              brightness: phone ? Brightness.dark : Brightness.light),
          home: Scaffold(
              body: ListView(padding: const EdgeInsets.all(16), children: [
            StockCartProposals(
                supplierId: supplier,
                items: [line('a'), line('a', ref: '700002')],
                load: (s, request) async {
                  calls++;
                  expect(request.single['refs'], ['700001', '700002']);
                  return [
                    {
                      'product_id': 'a',
                      'name': 'Disco de freno',
                      'variant': '160 mm',
                      'facts': [
                        {
                          'label': 'Diámetro',
                          'key': 'rotor_diameter_mm_value',
                          'value': 160,
                          'unit': 'mm',
                          'source': 'photo:1',
                          'quote': '160 mm'
                        },
                        {
                          'label': 'Anclaje',
                          'key': 'mount',
                          'value': '6 pernos',
                          'source': 'variant',
                          'quote': '6 bolts'
                        },
                      ]
                    }
                  ];
                })
          ])));
      await tester.pumpWidget(page('s'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Foto 1'), findsOneWidget);
      expect(find.text('Propuesta de ficha · Sin confirmar'), findsOneWidget);
      await tester.pumpWidget(page('s'));
      expect(calls, 1);
      await captureFrame(
          'ingreso-${phone ? 'telefono-dark' : 'escritorio-light'}');
      await tester.pumpWidget(page(null));
      expect(find.textContaining('Foto 1'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('un fallo de lectura no impide recibir y se puede reintentar',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StockCartProposals(
                supplierId: 's',
                items: [line('a')],
                load: (s, request) async {
                  if (++attempts == 1) {
                    throw StateError('sin conexión');
                  }
                  return [];
                }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Volver a leer las propuestas de ficha'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.byType(Card), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
