import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/sales/models/invoice_list_block.dart';
import 'package:vinabike_erp/modules/sales/models/sales_invoice_reading.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

Invoice _invoice(
  InvoiceStatus status, {
  double total = 60000,
  double paid = 0,
  double credited = 0,
  double refunded = 0,
  String? source = 'quick_sale',
  String? reference,
  String? jobNumber,
  DateTime? due,
}) =>
    Invoice(
      id: 'x',
      tenantId: 't',
      invoiceNumber: 'FV-1',
      date: DateTime.utc(2026, 12, 29, 15),
      dueDate: due,
      status: status,
      total: total,
      paidAmount: paid,
      creditedAmount: credited,
      refundedAmount: refunded,
      source: source,
      reference: reference,
      jobNumber: jobNumber,
    );

void main() {
  final now = shopClockToUtc(2026, 12, 29, 17, 0);

  group('qué botón va a la vista', () {
    InvoiceActions of(InvoiceStatus status,
            {double paid = 0, String? source}) =>
        InvoiceActions.of(
            _invoice(status, paid: paid, source: source ?? 'quick_sale'));

    test('uno solo, el que la resuelve; si no hay nada que resolver, el PDF',
        () {
      expect(of(InvoiceStatus.draft).main, InvoiceAction.send);
      expect(of(InvoiceStatus.sent).main, InvoiceAction.confirm);
      expect(of(InvoiceStatus.confirmed).main, InvoiceAction.charge);
      expect(
          of(InvoiceStatus.confirmed, paid: 20000).main, InvoiceAction.charge);
      expect(of(InvoiceStatus.overdue).main, InvoiceAction.charge);
      for (final status in [InvoiceStatus.paid, InvoiceStatus.cancelled]) {
        expect(of(status, paid: 60000).main, isNull);
        expect(of(status, paid: 60000).beside, InvoiceAction.pdf);
      }
    });

    test('lo que se podía hacer en cada estado sigue estando', () {
      // Lo que ofrecían la página y la lista antes de este cambio.
      const documents = {InvoiceAction.pdf, InvoiceAction.print};
      const before = {
        InvoiceStatus.draft: {
          InvoiceAction.edit, InvoiceAction.send, InvoiceAction.delete, //
        },
        InvoiceStatus.sent: {
          InvoiceAction.edit, InvoiceAction.backToDraft,
          InvoiceAction.confirm, //
        },
        InvoiceStatus.confirmed: {
          InvoiceAction.edit, InvoiceAction.backToSent, InvoiceAction.charge, //
        },
        InvoiceStatus.overdue: {InvoiceAction.edit, InvoiceAction.charge},
        InvoiceStatus.paid: {InvoiceAction.undoPayment},
        InvoiceStatus.cancelled: {InvoiceAction.edit},
      };
      for (final MapEntry(key: status, value: wanted) in before.entries) {
        final actions = InvoiceActions.of(
            _invoice(status, paid: status == InvoiceStatus.paid ? 60000 : 0));
        expect(actions.all.toSet(), containsAll({...wanted, ...documents}),
            reason: status.name);
        expect(actions.all.length, actions.all.toSet().length,
            reason: '${status.name}: ninguna dos veces');
      }
      // Con un abono se deshace el abono, no el estado.
      final partly =
          InvoiceActions.of(_invoice(InvoiceStatus.confirmed, paid: 20000)).all;
      expect(partly, contains(InvoiceAction.undoPayment));
      expect(partly, isNot(contains(InvoiceAction.backToSent)));
    });

    test('lo del trabajo, sólo si viene de uno', () {
      final job = InvoiceActions.of(
          _invoice(InvoiceStatus.draft, source: 'mechanic_job'));
      expect(
          job.all,
          containsAll([
            InvoiceAction.pdfWithDiagnosis, InvoiceAction.printWithDiagnosis, //
          ]));
      expect(job.all, isNot(contains(InvoiceAction.delete)),
          reason: 'el borrador de un trabajo lo maneja el trabajo');
      expect(InvoiceActions.of(_invoice(InvoiceStatus.paid, paid: 60000)).all,
          isNot(contains(InvoiceAction.pdfWithDiagnosis)));
    });

    test('lo que borra va solo y al final', () {
      final menu = InvoiceActions.of(_invoice(InvoiceStatus.draft)).menu;
      expect(menu.last, [InvoiceAction.delete]);
    });
  });

  test('una venta sin nombre es de mostrador, se haya guardado como sea', () {
    for (final name in [
      null, '', ' ', 'Cliente Mostrador', 'Sin registro',
      'cliente mostrador ', //
    ]) {
      expect(
          invoiceCustomer(Invoice(
              tenantId: 't',
              invoiceNumber: 'FV-1',
              date: now,
              customerName: name)),
          isEmpty,
          reason: '«$name»');
    }
    expect(
        invoiceCustomer(Invoice(
            tenantId: 't',
            invoiceNumber: 'FV-1',
            date: now,
            customerName: ' Camila Rojas ')),
        'Camila Rojas');
  });

  group('en qué está', () {
    String says(Invoice invoice) => invoiceState(invoice, now: now).text;

    test('sólo dice que debe si se vendió y falta plata', () {
      expect(says(_invoice(InvoiceStatus.paid, paid: 60000)), 'Pagada');
      expect(says(_invoice(InvoiceStatus.confirmed)), 'Sin pagar');
      // Cuánto falta lo dice su botón.
      expect(says(_invoice(InvoiceStatus.confirmed, paid: 20000)),
          'Pagada en parte');
      expect(says(_invoice(InvoiceStatus.sent)), 'Enviada, sin confirmar');
      expect(says(_invoice(InvoiceStatus.draft)), 'Borrador');
      expect(says(_invoice(InvoiceStatus.cancelled)), 'Anulada');
      expect(says(_invoice(InvoiceStatus.confirmed, total: 0)), 'Confirmada');
    });

    test('una nota de crédito baja lo que se debe', () {
      expect(says(_invoice(InvoiceStatus.confirmed, credited: 10000)),
          'Sin pagar');
      expect(
          invoiceActionLabel(InvoiceAction.charge,
              _invoice(InvoiceStatus.confirmed, credited: 10000)),
          r'Cobrar $50.000');
      expect(
          says(_invoice(InvoiceStatus.confirmed, credited: 10000, paid: 50000)),
          'Pagada');
    });

    test('vencida, con su día', () {
      final late = _invoice(InvoiceStatus.confirmed,
          due: shopClockToUtc(2026, 12, 20, 12, 0));
      expect(says(late), 'Sin pagar · venció el 20 dic');
      expect(invoiceState(late, now: now).tone, InvoiceTone.late);
      // Una pagada no vence.
      expect(
          says(_invoice(InvoiceStatus.paid,
              paid: 60000, due: shopClockToUtc(2026, 12, 20, 12, 0))),
          'Pagada');
    });
  });

  group('de dónde salió', () {
    ({String? label, String? value}) origin(Invoice invoice,
        [InvoiceJob? job]) {
      final origin = invoiceOrigin(invoice, job: job);
      return (label: origin?.label, value: origin?.value);
    }

    test('cada una con su nombre', () {
      expect(
          origin(_invoice(InvoiceStatus.paid, source: 'mechanic_job'),
              const InvoiceJob(id: 'j', number: 'PG-7', bike: 'Trek Marlin')),
          (label: 'Trabajo', value: 'PG-7 · Trek Marlin'));
      expect(origin(_invoice(InvoiceStatus.paid)),
          (label: 'Origen', value: 'Venta rápida'));
      expect(
          origin(_invoice(InvoiceStatus.paid,
              source: 'ecommerce',
              reference: 'Pedido online #WEB-26-00031 (Envío)')),
          (label: 'Pedido web', value: 'WEB-26-00031 · Envío'));
      expect(origin(_invoice(InvoiceStatus.paid, source: null)),
          (label: null, value: null),
          reason: 'una antigua que no lo guardó');
    });

    test('la que perdió su trabajo todavía lo dice', () {
      final loose = _invoice(InvoiceStatus.paid,
          source: 'mechanic_job', reference: 'Trabajo PG-00123');
      expect(origin(loose), (label: 'Trabajo', value: 'PG-00123'));
      expect(invoiceReference(loose), isNull);
    });

    test('la referencia sale sólo si agrega algo', () {
      expect(
          invoiceReference(
              _invoice(InvoiceStatus.paid,
                  source: 'mechanic_job', reference: 'Trabajo PG-7'),
              job: const InvoiceJob(id: 'j', number: 'PG-7')),
          isNull);
      expect(
          invoiceReference(_invoice(InvoiceStatus.paid,
              source: 'manual_sale', reference: 'Trabajo PG-7')),
          'Trabajo PG-7',
          reason: 'nadie más lo dice');
      expect(
          invoiceReference(
              _invoice(InvoiceStatus.paid, reference: 'Orden de compra 118')),
          'Orden de compra 118');
      expect(invoiceReference(_invoice(InvoiceStatus.paid, reference: ' ')),
          isNull);
    });
  });

  group('cuándo y con qué', () {
    test('la hora es la del taller', () {
      expect(invoiceMoment(shopClockToUtc(2026, 12, 29, 9, 5), now: now),
          'hoy, 9:05');
      expect(invoiceMoment(shopClockToUtc(2026, 12, 28, 23, 30), now: now),
          'ayer, 23:30');
      expect(invoiceDay(shopClockToUtc(2025, 3, 2, 12, 0), now: now),
          '2 mar 2025');
      // La que sólo guardó el día no inventa una hora.
      expect(invoiceMoment(shopClockToUtc(2026, 12, 20, 0, 0), now: now),
          '20 dic');
      expect(invoiceLongDate(shopClockToUtc(2026, 12, 29, 16, 20), now: now),
          'Martes 29 de diciembre, 16:20');
      expect(invoiceDayKey(DateTime.utc(2026, 12, 30, 2)), '2026-12-29');
    });

    test('los medios, como se dicen en el mesón', () {
      expect(invoiceMethodName('Tarjeta de débito'), 'Débito');
      expect(invoiceMethodName('Tarjeta de Crédito/Débito'), 'Tarjeta',
          reason: 'la antigua no sabe cuál fue');
      expect(invoiceMethodName('Efectivo'), 'Efectivo');
      expect(invoiceQuantity(2), '2');
      expect(invoiceQuantity(1.5), '1,5');
    });
  });

  group('la lista', () {
    Map<String, dynamic> row(Map<String, dynamic> more) => {
          'id': 'a', 'tenant_id': 't', 'invoice_number': 'FV-1', //
          'date': '2026-12-29T15:00:00Z', 'status': 'paid', 'total': 1000,
          'balance': 0, ...more,
        };
    Map<String, dynamic> block(Map<String, dynamic> more,
            [Map<String, dynamic> line = const {}]) =>
        {
          'page': 1, 'total': 1, 'receivable': 0, 'overdue': 0, //
          'due_in_30_days': 0, 'overdue_count': 0, 'rows': [row(line)], ...more,
        };

    test('lee de qué fue, el día y los estados', () {
      final page = InvoiceListBlock.fromJson(block({
        'receivable_count': 3,
        'days': {
          '2026-12-29': {'n': 2, 'total': 31800.0}
        },
        'states': {'paid': 9, 'draft': 1},
      }, {
        'job_id': 'j', 'job_number': 'PG-7', 'bike': 'Trek', //
        'what': 'Cadena', 'lines': 2, 'paid_with': ['Efectivo'],
      }));
      final detail = page.details['a']!;
      expect((detail.jobNumber, detail.bike, detail.firstItem, detail.lines),
          ('PG-7', 'Trek', 'Cadena', 2));
      expect(detail.paidWith, ['Efectivo']);
      expect(page.days['2026-12-29']!.total, 31800);
      expect(page.states, {InvoiceStatus.paid: 9, InvoiceStatus.draft: 1});
      expect(page.receivableCount, 3);
    });

    test('una base que todavía no lo sabe no la bota', () {
      final page = InvoiceListBlock.fromJson(block({'days': null}));
      expect(page.details, isEmpty);
      expect(page.days, isEmpty);
      expect(page.receivableCount, isNull);
    });

    test('lo pide sólo la lista nueva', () {
      final plain = InvoiceListQuery(now: now).toJson(page: 1);
      expect(plain.keys, isNot(contains('detail')));
      expect(plain.keys, isNot(contains('owing')));
      final asked =
          InvoiceListQuery(now: now, owing: true, detail: true).toJson(page: 1);
      expect((asked['owing'], asked['detail']), (true, true));
    });
  });
}
