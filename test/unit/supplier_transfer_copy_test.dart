import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_due.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_quote_copy.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_transfer_copy.dart';

import '../support/fake_supplier_dues_gateway.dart';

/// Lo que se le escribe a un proveedor antes y después de transferirle. Lo manda
/// una persona.
void main() {
  final quote = SupplierQuote.fromMap(supplierQuote('a', missing: [
    {'name': 'Funda de cambio', 'quantity': 1}
  ]));
  final dues = SupplierDue.listFrom([
    {
      'id': 'plata',
      'supplier_id': 'norte',
      'supplier': 'Distribuidora Norte',
      'kind': 'money',
      'state': 'open',
      'amount': 6000,
      'reason': 'missing',
      'invoice': {'id': 'c1', 'number': '9001'},
    },
    {
      'id': 'pieza',
      'supplier_id': 'norte',
      'supplier': 'Distribuidora Norte',
      'kind': 'goods',
      'state': 'open',
      'item': 'Biela izquierda',
      'quantity': 1,
      'reason': 'missing',
    },
  ]);
  final advance = SupplierAdvance(
    id: 'a1',
    supplierId: 'norte',
    amount: 78760,
    on: DateTime(2026, 12, 29),
    ref: '400123',
  );

  test('un solo mensaje, con lo de esta cotización y lo de antes aparte', () {
    final text = supplierTransferQuestion(
        quote: quote, pieces: [dues.last], greeting: 'Alex')!;
    final parts = text.split('\n\n');
    expect(parts, hasLength(2));
    expect(parts.first, startsWith('Hola Alex, buen día. En la cotización'));
    expect(parts.last, startsWith('Quedaron de antes 1 biela izquierda'));
  });

  test('sólo con lo de antes también saluda; sin nada que falte, no hay nada',
      () {
    expect(supplierTransferQuestion(quote: null, pieces: [dues.last]),
        startsWith('Hola, buen día. Quedaron de antes'));
    expect(
        supplierTransferQuestion(
            quote: null, pieces: [dues.last], greeted: true),
        startsWith('Quedaron de antes'));
    expect(supplierTransferQuestion(quote: null, pieces: const []), isNull);
  });

  test('el comprobante dice por qué se le pagó menos de lo que pidió', () {
    expect(supplierTransferProofText(advance, greeting: 'Alex'),
        r'Hola Alex, ya está la transferencia por $78.760 (400123). Adjunto el comprobante. Gracias.');
    expect(
        supplierTransferProofText(advance, discounted: [dues.first]),
        r'Hola, ya está la transferencia por $78.760 (400123), descontando '
        r'los $6.000 a favor de la factura 9001. Adjunto el comprobante. '
        'Gracias.');
  });

  test('cuánto subió, en neto', () {
    expect(
        supplierQuoteLineRise(
            const SupplierQuoteLine(name: 'Volante', was: 18000, now: 19827)),
        r'subió $1.827');
    expect(supplierQuoteLineRise(const SupplierQuoteLine(name: 'Volante')),
        'subió');
  });
}
