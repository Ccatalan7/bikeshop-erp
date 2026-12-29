import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/mechanic_job_visibility_policy.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/shared/utils/test_records.dart';

void main() {
  MechanicJob bikeJob({
    JobStatus status = JobStatus.pendiente,
    JobStatusCustom? customStatus,
    String customerId = 'customer-1',
    String? bikeId = 'bike-1',
    JobType jobType = JobType.service,
    JobWorkflowKind? workflowKind,
    QuotationStatus? quotationStatus,
    DateTime? quotationValidUntil,
    String? invoiceId,
    bool isInvoiced = false,
    bool isPaid = false,
    bool isWarrantyJob = false,
    double totalCost = 0,
    DateTime? deletedAt,
    String? clientRequest,
  }) {
    return MechanicJob(
      id: 'job-1',
      tenantId: 'tenant-1',
      customerId: customerId,
      bikeId: bikeId,
      jobType: jobType,
      workflowKind: workflowKind,
      status: status,
      customStatus: customStatus,
      quotationStatus: quotationStatus,
      quotationValidUntil: quotationValidUntil,
      invoiceId: invoiceId,
      isInvoiced: isInvoiced,
      isPaid: isPaid,
      isWarrantyJob: isWarrantyJob,
      totalCost: totalCost,
      deletedAt: deletedAt,
      clientRequest: clientRequest,
    );
  }

  Invoice invoice({
    InvoiceStatus status = InvoiceStatus.confirmed,
    double total = 10000,
    double paidAmount = 0,
  }) {
    return Invoice(
      id: 'invoice-1',
      tenantId: 'tenant-1',
      invoiceNumber: 'FV-1',
      date: DateTime.utc(2026, 8, 27),
      status: status,
      total: total,
      paidAmount: paidAmount,
    );
  }

  test('completed bicycle remains in workshop until delivery', () {
    expect(
      isMechanicJobBikeInWorkshop(bikeJob(status: JobStatus.finalizado)),
      isTrue,
    );
    expect(
      isMechanicJobBikeInWorkshop(bikeJob(status: JobStatus.entregado)),
      isFalse,
    );
    expect(
      isMechanicJobBikeInWorkshop(bikeJob(status: JobStatus.cancelado)),
      isFalse,
    );
  });

  test('custom delivery status removes bicycle from workshop', () {
    final deliveredStatus = JobStatusCustom(
      tenantId: 'tenant-1',
      name: 'Retirada',
      code: 'retirada',
      triggersDelivery: true,
    );

    expect(
      isMechanicJobBikeInWorkshop(
        bikeJob(customStatus: deliveredStatus),
      ),
      isFalse,
    );
  });

  test('test fixtures never count as customer bicycles in workshop', () {
    final job = bikeJob();

    expect(
      isMechanicJobBikeInWorkshop(job, bikeName: 'Test 1'),
      isFalse,
    );
    expect(
      isMechanicJobBikeInWorkshop(job, customerName: 'Test Taller'),
      isFalse,
    );
    expect(
      isMechanicJobBikeInWorkshop(
        job.copyWith(notes: '[test fixture:drivetrain]'),
      ),
      isFalse,
    );
  });

  // Los mismos ejemplos que `tests_stay_out_of_the_notice_center.sql`: la base
  // y la app tienen que contestar igual.
  test('un nombre de prueba se reconoce, y uno parecido no lo es', () {
    for (final name in ['Test', '  TEST taller ', 'Prueba', 'prueba interna']) {
      expect(isTestName(name), isTrue, reason: name);
    }
    for (final name in ['Testarossa', 'Ana Test', '', null]) {
      expect(isTestName(name), isFalse, reason: '$name');
    }
  });

  test('«Prueba» marca un trabajo igual que «Test»; una prueba de ruta no', () {
    expect(
      mechanicJobMatchesTestFixture(bikeJob(), customerName: 'Prueba'),
      isTrue,
    );
    expect(
      mechanicJobMatchesTestFixture(
        bikeJob().copyWith(notes: '[PRUEBA recepción]'),
        customerName: 'Ana',
      ),
      isTrue,
    );
    expect(
      mechanicJobMatchesTestFixture(
        bikeJob(clientRequest: 'Hacer prueba de ruta'),
        customerName: 'Ana',
      ),
      isFalse,
    );
  });

  test('non-bike work never becomes a workshop bicycle', () {
    expect(
      isMechanicJobBikeInWorkshop(bikeJob(bikeId: null)),
      isFalse,
    );
  });

  test('selector activo conserva trabajos en curso y finalizados sin entregar',
      () {
    expect(isMechanicJobOperationallyActive(bikeJob()), isTrue);
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(status: JobStatus.finalizado, isPaid: true),
      ),
      isTrue,
    );
  });

  test('selector activo excluye cancelados, archivados y fixtures de prueba',
      () {
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(status: JobStatus.cancelado),
      ),
      isFalse,
    );
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(deletedAt: DateTime.utc(2026, 8, 27)),
      ),
      isFalse,
    );
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(clientRequest: '[test fixture:tasks]'),
      ),
      isFalse,
    );
  });

  test('con includeTestFixtures una prueba activa se ofrece y la cancelada no',
      () {
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(),
        customerName: 'Test Taller',
        includeTestFixtures: true,
      ),
      isTrue,
    );
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(status: JobStatus.cancelado),
        customerName: 'Test Taller',
        includeTestFixtures: true,
      ),
      isFalse,
    );
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(deletedAt: DateTime.utc(2026, 8, 27)),
        customerName: 'Test Taller',
        includeTestFixtures: true,
      ),
      isFalse,
    );
  });

  test('selector activo excluye entregados pagados pero conserva impagos', () {
    final delivered = bikeJob(
      status: JobStatus.entregado,
      invoiceId: 'invoice-1',
      isInvoiced: true,
      totalCost: 10000,
    );
    expect(
      isMechanicJobOperationallyActive(delivered, invoice: invoice()),
      isTrue,
    );
    expect(
      isMechanicJobOperationallyActive(
        delivered.copyWith(isPaid: true),
        invoice: invoice(),
      ),
      isTrue,
      reason: 'la factura vinculada es la autoridad cuando existe',
    );
    expect(
      isMechanicJobOperationallyActive(
        delivered,
        invoice: invoice(status: InvoiceStatus.paid, paidAmount: 10000),
      ),
      isFalse,
    );
  });

  test('selector activo excluye cotizaciones cerradas y ventas pagadas', () {
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(
          jobType: JobType.quotation,
          workflowKind: JobWorkflowKind.quotation,
          bikeId: null,
          quotationStatus: QuotationStatus.rejected,
        ),
      ),
      isFalse,
    );
    expect(
      isMechanicJobOperationallyActive(
        bikeJob(
          jobType: JobType.sale,
          workflowKind: JobWorkflowKind.sale,
          invoiceId: 'invoice-1',
          totalCost: 10000,
        ),
        invoice: invoice(paidAmount: 10000),
      ),
      isFalse,
    );
  });

  test('an open warranty is one until it is finished, rejected or not', () {
    MechanicJob warranty(JobStatus status, {bool isWarrantyJob = true}) =>
        bikeJob(
          status: status,
          jobType: JobType.warranty,
          workflowKind: JobWorkflowKind.warranty,
          isWarrantyJob: isWarrantyJob,
        );
    expect(isMechanicJobOpenWarranty(warranty(JobStatus.enCurso)), isTrue);
    expect(
      isMechanicJobOpenWarranty(
          warranty(JobStatus.enCurso, isWarrantyJob: false)),
      isTrue,
      reason: 'una garantía rechazada sigue abierta hasta terminarse',
    );
    for (final done in [
      JobStatus.finalizado,
      JobStatus.entregado,
      JobStatus.cancelado,
    ]) {
      expect(isMechanicJobOpenWarranty(warranty(done)), isFalse);
    }
    expect(isMechanicJobOpenWarranty(bikeJob()), isFalse);
  });

  group('Sin pagar y Por cobrar (2026-12-07)', () {
    test('a cancelled job or invoice owes nothing', () {
      final cancelledJob = bikeJob(
        status: JobStatus.cancelado,
        invoiceId: 'invoice-1',
        isInvoiced: true,
        totalCost: 10000,
      );
      expect(mechanicJobAmountOwed(cancelledJob, invoice: invoice()), 0);
      expect(
        mechanicJobAmountOwed(
          bikeJob(invoiceId: 'invoice-1', isInvoiced: true, totalCost: 10000),
          invoice: invoice(status: InvoiceStatus.cancelled),
        ),
        0,
      );
    });

    test('a zero-cost warranty and a proposal owe nothing', () {
      final warranty = bikeJob(
        status: JobStatus.entregado,
        invoiceId: 'invoice-1',
        isInvoiced: true,
        isWarrantyJob: true,
      );
      expect(
        isMechanicJobAwaitingPayment(warranty, invoice: invoice(total: 0)),
        isFalse,
      );
      final proposal = bikeJob(
        workflowKind: JobWorkflowKind.quotation,
        invoiceId: 'invoice-1',
        isInvoiced: true,
        totalCost: 10000,
      );
      expect(
          isMechanicJobAwaitingPayment(proposal, invoice: invoice()), isFalse);
    });

    test('owes the balance of a live invoice, a draft included', () {
      final job = bikeJob(
        status: JobStatus.entregado,
        invoiceId: 'invoice-1',
        isInvoiced: true,
        totalCost: 10000,
      );
      expect(
          mechanicJobAmountOwed(job, invoice: invoice(paidAmount: 4000)), 6000);
      expect(
        mechanicJobAmountOwed(job,
            invoice: invoice(status: InvoiceStatus.draft)),
        10000,
      );
      expect(
        mechanicJobAmountOwed(job,
            invoice: invoice(status: InvoiceStatus.paid, paidAmount: 10000)),
        0,
      );
    });

    test('a credit note lowers what is owed, and a refund puts it back', () {
      // Los montos de la base: una nota de crédito de 3.000 sobre 10.000 y un
      // abono de 4.000 del que se devolvieron 1.000.
      final credited = Invoice.fromJson(const {
        'id': 'invoice-1',
        'tenant_id': 'tenant-1',
        'date': '2026-12-29T12:00:00Z',
        'status': 'confirmed',
        'total': 10000,
        'credited_amount': 3000,
        'paid_amount': 4000,
        'refunded_amount': 1000,
        'balance': 4000,
      });
      expect(credited.amountDue, credited.balance);
      expect(
        mechanicJobAmountOwed(
          bikeJob(invoiceId: 'invoice-1', isInvoiced: true, totalCost: 10000),
          invoice: credited,
        ),
        4000,
      );
      // Un pago de más no es una deuda negativa.
      expect(credited.copyWith(paidAmount: 20000).amountDue, 0);
    });

    test('an overpaid invoice does not owe a negative amount', () {
      final job = bikeJob(invoiceId: 'invoice-1', isInvoiced: true);
      expect(
        mechanicJobAmountOwed(job,
            invoice: invoice(total: 6000, paidAmount: 18000)),
        0,
      );
    });

    test('without the invoice loaded, the job flags decide', () {
      expect(mechanicJobAmountOwed(bikeJob(totalCost: 10000)), 0);
      expect(
        mechanicJobAmountOwed(bikeJob(isInvoiced: true, totalCost: 10000)),
        10000,
      );
      expect(
        mechanicJobAmountOwed(
            bikeJob(isInvoiced: true, isPaid: true, totalCost: 10000)),
        0,
      );
    });
  });
}
