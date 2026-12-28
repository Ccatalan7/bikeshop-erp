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

  test('lo que se pagó con saldo a favor no se muestra como deuda', () {
    // 600 del banco y 400 que el proveedor debía de antes (20261229020000).
    final invoice = PurchaseInvoice.fromJson({
      'id': 'x',
      'invoice_number': 'X-1',
      'date': '2026-09-01',
      'status': 'paid',
      'total': 1000,
      'paid_amount': 600,
      'supplier_credit_received': 400,
      'balance': 0,
    });
    expect(invoice.owed, 0);
    expect(invoice.settledWithoutPaying, 400);
    expect(invoice.supplierCreditReceived, 400);
    expect(purchaseInvoiceIsPaid(invoice), isTrue);
    expect(purchaseInvoiceIsPaid(_invoice('confirmed')), isFalse);
    expect(purchaseInvoiceIsPaid(_invoice('draft', balance: 0)), isFalse);
    expect(_invoice('confirmed').owed, 1000);
    expect(_invoice('confirmed', balance: 0.4).owed, 0, reason: 'redondeo');
    expect(_invoice('confirmed').settledWithoutPaying, 0);
  });
}
