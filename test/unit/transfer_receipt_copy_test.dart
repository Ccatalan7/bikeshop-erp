import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/receipt_option.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/models/transfer_receipt_copy.dart';

import '../support/fake_transfer_receipt_service.dart';

NotedReceipt noted(Map<String, Object?> more) => NotedReceipt.fromMap({
      'id': 'uno',
      'amount': 118300,
      'on': '2026-12-28',
      'payee': 'ZENON LARGO PINO',
      'kind': 'wages',
      'party': {'kind': 'employee', 'id': 'tomas', 'name': 'Zenón Largo'},
      ...more,
    })!;

void main() {
  setUpAll(() => initializeDateFormatting('es_CL'));

  test('cuándo se transfirió', () {
    final today = d(12, 28);
    expect(receiptWhen(d(12, 28), today: today, time: '12:32'), 'Hoy 12:32');
    expect(receiptWhen(d(12, 27), today: today, time: '18:04'), 'Ayer 18:04');
    expect(receiptWhen(d(12, 21), today: today), '21 dic');
  });

  test('a qué corresponde, con lo que ayuda a decidir', () {
    String said(ReceiptOption option, int amount, {bool among = false}) => [
          receiptOptionTitle(option),
          receiptOptionDetail(option, readingOf('x', amount), among: among),
        ].nonNulls.join(' | ');

    expect(said(WagesOption(week(tomas, d(12, 21))), 118300),
        'Sueldo del 21 al 27 dic');
    expect(
        said(WagesOption(week(tomas, d(12, 28), due: 118300, advanced: 40000)),
            78300),
        r'Sueldo del 28 dic al 3 ene | $118.300 − $40.000 de anticipo');
    expect(said(WagesOption(week(tomas, d(12, 14))), 118300, among: true),
        'Sueldo del 14 al 20 dic | Terminó 8 días antes');
    expect(said(const AdvanceOption(tomas), 50000),
        'Anticipo de sueldo | Se descuenta del sueldo que viene');
    expect(said(SupplyOption(order), 164900),
        'Pedido 48213 | Compra por ingresar');
    expect(said(SupplyOption(order), 90000),
        r'Pedido 48213 | $164.900 · Compra por ingresar');
    expect(said(const SupplierOption(rodados), 90000), 'Compra por ingresar');
    expect(said(BillOption(rent(12)), 420000),
        r'Arriendo del local · diciembre | La última $420.000 · 13 nov');
    expect(said(ExpenseOption(party: ana, account: ana.account), 15000),
        'Un gasto | Aseo del local');
    expect(said(const ExpenseOption(), 15000), 'Un gasto');
  });

  test('el nombre del banco se dice sólo si no se entiende que es el mismo',
      () {
    expect(receiptOtherName(readingOf('ZENON LARGO PINO', 1), 'Zenón Largo'),
        isNull);
    expect(
        receiptOtherName(
            readingOf('IMPORTADORA AUSTRAL SPA', 1), 'Rodados del Sur'),
        'IMPORTADORA AUSTRAL SPA');
    expect(receiptOtherName(readingOf('Quien sea', 1), null), isNull);
  });

  test('cómo quedó', () {
    final wages = noted({
      'detail': {'from': '2026-12-21', 'to': '2026-12-27'},
    });
    expect(notedReceiptTitle(wages), 'Sueldo del 21 al 27 dic');
    expect(notedReceiptHeadline(wages, today: d(12, 28)), (
      title: 'Pago anotado',
      detail: r'$118.300 a Zenón Largo · hoy',
    ));
    expect(notedReceiptBank(wages), 'Por llegar');
    expect(
        notedReceiptBank(noted({'bank_on': '2026-12-29'})), 'Salió el 29 dic');
    expect(
        notedReceiptHeadline(noted({'kind': 'linked'}), today: d(12, 28)).title,
        'Comprobante guardado');
    expect(
        notedReceiptTitle(noted({
          'kind': 'bill',
          'detail': {'label': 'Arriendo del local', 'month': '2026-12-01'},
        })),
        'Arriendo del local · diciembre');
  });

  test('el que ya estaba dice quién y cuándo', () {
    final again = noted({
      'already': true,
      'by': 'Bruno',
      // A mediodía en cualquier huso cercano: es el mismo día.
      'at': '2026-12-28T15:33:00Z',
    });
    final headline = notedReceiptHeadline(again, today: d(12, 28));
    expect(headline.title, 'Ya estaba anotado');
    expect(headline.detail, startsWith('Bruno · Hoy '));
  });
}
