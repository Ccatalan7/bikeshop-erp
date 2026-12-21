import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_total_summary.dart';

// «Total» en la tabla y en la tarjeta del teléfono dice qué es el monto en la
// fase en que va el trabajo.
void main() {
  String? caption({
    JobPhase? phase = JobPhase.workshop,
    double amount = 47000,
    double? invoiceTotal,
    double paid = 0,
    bool quotation = false,
    bool standalone = false,
    bool approved = false,
    bool warranty = false,
    bool cancelled = false,
  }) =>
      JobTotalSummary.of(
        phase: phase,
        amount: amount,
        invoiceTotal: invoiceTotal,
        invoicePaid: paid,
        isQuotation: quotation,
        isStandaloneQuotation: standalone,
        approved: approved,
        coveredWarranty: warranty,
        cancelled: cancelled,
      )?.caption;

  test('sin monto la celda queda vacía', () {
    expect(JobTotalSummary.of(phase: JobPhase.reception, amount: 0), isNull);
  });

  test('una garantía sin evaluar todavía no es por cobrar', () {
    String? pending({bool cancelled = false}) => JobTotalSummary.of(
          phase: JobPhase.reception,
          amount: 16000,
          pendingWarranty: true,
          cancelled: cancelled,
        )?.caption;
    expect(pending(), 'Sin evaluar');
    expect(pending(cancelled: true), isNull);
  });

  test('nadie lo aprobó: es un presupuesto, en cualquier fase', () {
    for (final phase in JobPhase.values) {
      expect(caption(phase: phase, quotation: true), 'Presupuesto');
    }
    expect(caption(quotation: true, standalone: true), 'Cotizado');
  });

  test('en el taller, lo aprobado; en la entrega, lo que falta cobrar', () {
    expect(caption(quotation: true, approved: true), 'Aprobado');
    expect(caption(invoiceTotal: 47000, approved: true), 'Aprobado');
    expect(
        caption(phase: JobPhase.handover, invoiceTotal: 47000), 'Por cobrar');
    expect(
      caption(phase: JobPhase.handover, quotation: true, approved: true),
      'Por cobrar',
    );
  });

  test('pagado o con un abono, en la fase que sea', () {
    expect(caption(invoiceTotal: 47000, paid: 47000), 'Pagado');
    final partial = JobTotalSummary.of(
      phase: JobPhase.handover,
      amount: 47000,
      invoiceTotal: 47000,
      invoicePaid: 20000,
    )!;
    expect(partial.amountLabel, '\$47.000');
    expect(partial.caption, 'Saldo \$27.000');
    expect(partial.detail, contains('Pagado \$20.000'));
  });

  test('una garantía cubierta no se cobra y un cancelado no debe', () {
    expect(caption(warranty: true, invoiceTotal: 47000), 'Garantía');
    expect(caption(phase: null, cancelled: true), isNull);
    expect(
        caption(phase: null, cancelled: true, quotation: true), 'Presupuesto');
  });

  test('manda el total de la factura si la hay', () {
    final summary = JobTotalSummary.of(
      phase: JobPhase.handover,
      amount: 47000,
      invoiceTotal: 45000,
    )!;
    expect(summary.amountLabel, '\$45.000');
  });
}
