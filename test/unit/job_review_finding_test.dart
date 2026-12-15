import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_review_finding.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';

// B4.3: la cola «Revisar una vez», con los casos de los trabajos activos de
// producción del 2026-12-07 (sin datos del cliente: sólo su forma).
void main() {
  final now = DateTime.utc(2026, 12, 7, 13);

  JobReviewFinding? find({
    JobStage? stage = JobStage.workshop,
    String? code = 'EN_CURSO',
    bool quotation = true,
    bool standalone = false,
    bool sale = false,
    bool approval = false,
    bool quotationApproved = false,
    bool invoice = false,
    bool draft = false,
    bool posted = false,
    double total = 50000,
    int daysInStatus = 1,
  }) =>
      jobReviewFindingFor(
        stage: stage,
        statusCode: code,
        isQuotationWorkflow: quotation,
        isStandaloneQuotation: standalone,
        isSaleWorkflow: sale,
        hasApproval: approval,
        quotationApproved: quotationApproved,
        hasInvoice: invoice,
        invoiceIsDraft: draft,
        invoiceIsPosted: posted,
        total: total,
        statusUpdatedAt: now.subtract(Duration(days: daysInStatus)),
        now: now,
      );

  test('un presupuesto en el taller sin el sí (como PG-00744 y PG-00721)', () {
    expect(
        find(code: 'COMENZAR', daysInStatus: 2), JobReviewFinding.noApproval);
    expect(find(code: 'EN_PAUSA', total: 18000, daysInStatus: 8),
        JobReviewFinding.noApproval);
    expect(JobReviewFinding.noApproval.label, 'Revisar: sin el sí');
  });

  test('con el sí, o un servicio que no lo pide, calza', () {
    expect(find(approval: true), isNull);
    expect(find(quotationApproved: true), isNull);
    expect(find(quotation: false, invoice: true), isNull);
    expect(find(total: 0), isNull);
  });

  test('terminado sin factura (como PG-00743)', () {
    expect(
      find(
        stage: JobStage.readyForPickup,
        code: 'FINALIZADO',
        approval: true,
        quotationApproved: true,
        daysInStatus: 2,
      ),
      JobReviewFinding.noInvoice,
    );
  });

  test('entregado con la factura en borrador (como PG-00747)', () {
    expect(
      find(
        stage: JobStage.closed,
        code: 'ENTREGADO',
        quotation: false,
        invoice: true,
        draft: true,
        total: 8000,
      ),
      JobReviewFinding.draftInvoiceDelivered,
    );
    expect(
      find(
        stage: JobStage.closed,
        code: 'ENTREGADO',
        quotation: false,
        invoice: true,
      ),
      isNull,
    );
    expect(
      find(stage: JobStage.closed, code: 'ENTREGADO', quotation: false),
      JobReviewFinding.noInvoice,
    );
    expect(find(stage: JobStage.closed, code: 'CANCELADO'), isNull);
  });

  test('cancelado con la factura confirmada o pagada', () {
    expect(
      find(
        stage: JobStage.closed,
        code: 'CANCELADO',
        quotation: false,
        invoice: true,
        posted: true,
      ),
      JobReviewFinding.cancelledWithInvoice,
    );
    // Anulada con el trabajo, que es lo normal: calza.
    expect(
      find(
        stage: JobStage.closed,
        code: 'CANCELADO',
        quotation: false,
        invoice: true,
      ),
      isNull,
    );
  });

  test('treinta días para retirar (como PG-00658 y PG-00414)', () {
    expect(
      find(
        stage: JobStage.readyForPickup,
        code: 'RETIRO_SIN_SERVICIO',
        daysInStatus: 33,
      ),
      JobReviewFinding.pickupPending,
    );
    expect(
      find(
        stage: JobStage.readyForPickup,
        code: 'FINALIZADO',
        quotation: false,
        invoice: true,
        daysInStatus: 104,
      ),
      JobReviewFinding.pickupPending,
    );
  });

  test('antes de los treinta días, terminado con factura calza (PG-00688)', () {
    expect(
      find(
        stage: JobStage.readyForPickup,
        code: 'FINALIZADO',
        quotation: false,
        invoice: true,
        daysInStatus: 8,
      ),
      isNull,
    );
    // «Retiro sin servicio» no espera ni el sí ni la factura.
    expect(
      find(
        stage: JobStage.readyForPickup,
        code: 'RETIRO_SIN_SERVICIO',
        daysInStatus: 3,
      ),
      isNull,
    );
  });

  test('recepción, con el cliente, ventas y cotizaciones sin objeto, no', () {
    expect(find(stage: JobStage.reception, code: 'PENDIENTE'), isNull);
    expect(find(stage: JobStage.withCustomer, code: 'PRESUPUESTO'), isNull);
    expect(find(sale: true), isNull);
    expect(find(standalone: true), isNull);
  });

  test('la tabla calcula la cola con la regla y la muestra en la fila', () {
    final table = File('lib/modules/bikeshop/pages/pegas_table_page.dart')
        .readAsStringSync();
    expect(table, contains('jobReviewFindingFor('));
    expect(table, contains("'Revisar una vez · \$_reviewCount'"));
    expect(table, contains('metaText: reviewFinding?.label ??'));
    expect(table, contains('if (reviewCount == 0) _reviewOnly = false;'));
  });
}
