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

  test('el encabezado cuadra con los nueve trabajos activos sin pagos', () {
    JobTotalSummary? terminado(double total) => JobTotalSummary.of(
          phase: JobPhase.handover,
          amount: total,
          invoiceTotal: total,
          approved: true,
        );
    JobTotalSummary? presupuesto(double amount, {bool approved = false}) =>
        JobTotalSummary.of(
          phase: JobPhase.workshop,
          amount: amount,
          isQuotation: true,
          approved: approved,
        );

    // Cuatro facturas confirmadas, dos presupuestos aprobados, un borrador
    // aprobado y un presupuesto. El noveno trabajo todavía no tiene monto.
    final rows = {
      'Luz Luna': terminado(45000),
      'Paz Pino': presupuesto(45000, approved: true),
      'Nico Nube': terminado(14000),
      'Eva Mar': presupuesto(10000),
      'Lía Sol': terminado(52000),
      'Ema Coral': JobTotalSummary.of(
        phase: JobPhase.workshop,
        amount: 18000,
        invoiceTotal: 18000,
        approved: true,
      ),
      'René Roble': presupuesto(85000, approved: true),
      'Beto Brisa': terminado(58000),
      'Caro Cielo': JobTotalSummary.of(phase: JobPhase.reception, amount: 0),
    };
    expect(rows, hasLength(9));
    final totals = JobListTotals.fromRows(rows.values.toList().reversed);
    expect(totals.byCaption.keys, ['Por cobrar', 'Aprobado', 'Presupuesto']);
    expect(totals.byCaption, {
      'Por cobrar': 169000,
      'Aprobado': 148000,
      'Presupuesto': 10000,
    });
    expect(totals.total, 327000);
    expect(totals.total,
        rows.values.nonNulls.map((row) => row.amount).reduce((a, b) => a + b));
  });

  test('cada fila aporta sólo lo que muestra, incluso con abonos o garantía',
      () {
    final totals = JobListTotals.fromRows([
      JobTotalSummary.of(phase: null, amount: 8000, coveredWarranty: true),
      JobTotalSummary.of(phase: null, amount: 6000, pendingWarranty: true),
      JobTotalSummary.of(
          phase: null,
          amount: 5000,
          isQuotation: true,
          isStandaloneQuotation: true),
      JobTotalSummary.of(
          phase: null, amount: 35000, invoiceTotal: 30000, invoicePaid: 32000),
      JobTotalSummary.of(
          phase: JobPhase.handover,
          amount: 47000,
          invoiceTotal: 47000,
          invoicePaid: 20000),
      JobTotalSummary.of(phase: null, amount: 4000, cancelled: true),
    ]);
    expect(totals.byCaption, {
      'Pagado': 30000,
      'Cotizado': 5000,
      'Sin evaluar': 6000,
      'Garantía': 8000,
      'Con abono': 47000,
      'Cancelado': 4000,
    });
    expect(totals.byCaption.keys.take(3), ['Pagado', 'Con abono', 'Cotizado']);
    expect(totals.total, 100000);
    expect(totals.balance, 27000);
  });

  test('suma los pesos que se ven y omite las etiquetas en cero', () {
    final totals = JobListTotals.fromRows(const [
      JobTotalSummary(amount: 1000.6, caption: 'Aprobado'),
      JobTotalSummary(amount: 1000.6, caption: 'Aprobado'),
      JobTotalSummary(amount: 0, caption: 'Pagado'),
      null,
    ]);
    expect(totals.byCaption, {'Aprobado': 2002});
    expect(JobListTotals.fromRows([null]).byCaption, isEmpty);
  });
}
