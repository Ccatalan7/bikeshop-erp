import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/purchase_invoice.dart';

PurchaseInvoice _invoice(String status, {double balance = 1000}) =>
    PurchaseInvoice.fromJson({
      'id': 'x',
      'invoice_number': 'X-1',
      'date': '2026-09-01',
      'status': status,
      'total': 1000,
      'balance': balance,
    });

void main() {
  test('se le debe al proveedor sólo lo que está en el libro con saldo', () {
    for (final status in ['confirmed', 'received', 'paid']) {
      expect(purchaseInvoiceIsOwed(_invoice(status)), isTrue, reason: status);
    }
    for (final status in ['draft', 'sent', 'cancelled']) {
      expect(purchaseInvoiceIsOwed(_invoice(status)), isFalse, reason: status);
    }
    expect(purchaseInvoiceIsOwed(_invoice('paid', balance: 0)), isFalse);
  });
}
