import 'package:flutter/foundation.dart' show kDebugMode;

import '../models/bikeshop_models.dart';
import '../../sales/models/sales_models.dart';
import 'mechanic_job_sale_ui_policy.dart';

bool isMechanicJobCurrentlyDelivered(MechanicJob job) {
  return job.status == JobStatus.entregado ||
      job.customStatus?.triggersDelivery == true ||
      job.customStatus?.code.trim().toLowerCase() == 'entregado';
}

/// Los trabajos de prueba se ofrecen como activos al elegir un trabajo sólo
/// en la app de depuración, para probar contra ellos sin tocar trabajos
/// reales; la app publicada nunca los ofrece (dueño, 2026-10-01).
const bool kWorkshopTestJobsSelectable = kDebugMode;

/// Canonical eligibility for every UI that promises "Trabajos activos".
///
/// This deliberately matches the default Activos scope of the Jobs table:
/// completed work remains operational until delivery, and a delivered job
/// remains active while its invoice is still unpaid. Historical, cancelled,
/// closed quotation, paid sale and completed warranty records do not qualify.
/// A test fixture never qualifies unless [includeTestFixtures]; then it is
/// judged by the same rules as real work.
///
/// La base tiene esta misma regla en `workshop_active_jobs_internal_v1`
/// (`20261206234000`): con ella el asistente cuenta y busca «trabajos
/// activos». El 2026-12-06 contaba con una regla propia y le dijo al dueño 17
/// con 14 en esta tabla. Si esta regla cambia, la de la base cambia en la
/// misma tarea, con su caso en `supabase/tests/ai_assistant_business_snapshot.sql`
/// (R-24 de `docs/development/AGENT_ROOT_FIX_PLAN.md`).
bool isMechanicJobOperationallyActive(
  MechanicJob job, {
  Invoice? invoice,
  String? customerName,
  String? bikeName,
  String? bikeBrand,
  String? bikeModel,
  String? bikeSerialNumber,
  bool includeTestFixtures = false,
}) {
  if (job.deletedAt != null) return false;
  if (!includeTestFixtures &&
      mechanicJobMatchesTestFixture(
        job,
        customerName: customerName,
        bikeName: bikeName,
        bikeBrand: bikeBrand,
        bikeModel: bikeModel,
        bikeSerialNumber: bikeSerialNumber,
      )) {
    return false;
  }

  if (job.isSaleWorkflow) {
    return isMechanicJobSaleActive(job, invoice);
  }

  if (job.isStandaloneQuotation &&
      (job.effectiveQuotationStatus == QuotationStatus.rejected ||
          job.effectiveQuotationStatus == QuotationStatus.expired)) {
    return false;
  }

  if (job.status == JobStatus.cancelado) return false;

  final isDelivered = isMechanicJobCurrentlyDelivered(job);
  final isInvoiced = job.invoiceId != null || job.isInvoiced;
  final isPaid =
      invoice != null ? invoice.status == InvoiceStatus.paid : job.isPaid;
  if (isDelivered && isInvoiced && isPaid) return false;

  final isFinishedWarranty = job.isWarrantyJob &&
      isDelivered &&
      (job.totalCost <= 0 || (isInvoiced && isPaid));
  return !isFinishedWarranty;
}

/// Lo que el trabajo todavía le debe al taller: el saldo de su factura
/// vigente, o su total si está marcado facturado y no hay factura cargada.
///
/// No deben nada un trabajo o una factura anulados, una propuesta
/// (presupuesto o cotización suelta), lo ya pagado y una garantía en $0. Es la
/// única regla de «Sin pagar» y de «Por cobrar» en Trabajos. Hasta el
/// 2026-12-07 esas dos cifras sumaban las facturas de los trabajos anulados:
/// con los datos de esa noche, «Sin pagar» mostraba 32 trabajos y sólo 3 le
/// debían algo al taller, y su «Por cobrar» era 7,5 veces lo debido.
double mechanicJobAmountOwed(MechanicJob job, {Invoice? invoice}) {
  if (job.deletedAt != null) return 0;
  if (job.status == JobStatus.cancelado) return 0;
  if (job.workflowKind == JobWorkflowKind.quotation) return 0;
  if (invoice != null) {
    if (invoice.status == InvoiceStatus.cancelled ||
        invoice.status == InvoiceStatus.paid) {
      return 0;
    }
    final owed = invoice.total - invoice.paidAmount;
    return owed > 0.01 ? owed : 0;
  }
  if (job.invoiceId == null && !job.isInvoiced) return 0;
  if (job.isPaid) return 0;
  return job.totalCost > 0.01 ? job.totalCost : 0;
}

/// Si el trabajo aparece en «Sin pagar»: le debe algo al taller.
bool isMechanicJobAwaitingPayment(MechanicJob job, {Invoice? invoice}) {
  return mechanicJobAmountOwed(job, invoice: invoice) > 0;
}

/// Una garantía todavía abierta: la cifra «Garantías» de Trabajos, en el
/// escritorio y en el teléfono. La base la cuenta igual en
/// `workshop_active_jobs_internal_v1` (`is_open_warranty`).
///
/// Mira el tipo del trabajo y no `isWarrantyJob`, que queda en falso cuando la
/// garantía se rechaza. Hasta el 2026-12-11 el teléfono miraba esa marca y
/// dejaba fuera las rechazadas sin terminar.
bool isMechanicJobOpenWarranty(MechanicJob job) {
  if (!job.isWarrantyWorkflow) return false;
  final customStatus = job.customStatus;
  if (customStatus != null) {
    return customStatus.phase != StatusPhase.complete;
  }
  return job.status != JobStatus.finalizado &&
      job.status != JobStatus.entregado &&
      job.status != JobStatus.cancelado;
}

bool mechanicJobMatchesTestFixture(
  MechanicJob job, {
  String? customerName,
  String? bikeName,
  String? bikeBrand,
  String? bikeModel,
  String? bikeSerialNumber,
}) {
  final normalizedCustomerName = customerName?.trim().toLowerCase() ?? '';
  if (_startsWithTest(normalizedCustomerName)) return true;

  final normalizedBikeName = bikeName?.trim().toLowerCase() ?? '';
  if (_startsWithTest(normalizedBikeName)) return true;

  final auditText = [
    job.jobNumber,
    job.clientRequest,
    job.diagnosis,
    job.workPerformed,
    job.notes,
    bikeBrand,
    bikeModel,
    bikeSerialNumber,
  ].whereType<String>().join(' ').toLowerCase();

  return auditText.contains('[test') ||
      auditText.contains('test perfil') ||
      auditText.contains('test data') ||
      auditText.contains('sandbox') ||
      auditText.contains('dummy');
}

bool isMechanicJobBikeInWorkshop(
  MechanicJob job, {
  String? customerName,
  String? bikeName,
  String? bikeBrand,
  String? bikeModel,
  String? bikeSerialNumber,
}) {
  final bikeId = job.bikeId?.trim();
  if (bikeId == null || bikeId.isEmpty) return false;
  return isMechanicJobIntakeInWorkshop(
    job,
    customerName: customerName,
    bikeName: bikeName,
    bikeBrand: bikeBrand,
    bikeModel: bikeModel,
    bikeSerialNumber: bikeSerialNumber,
  );
}

/// La misma regla que [isMechanicJobBikeInWorkshop] cuando la bici se sabe por
/// `mechanic_job_bikes` y no por `mechanic_jobs.bike_id`.
///
/// Medido en producción el 2026-12-09, de 669 trabajos vivos: 53 de diciembre
/// de 2025 a mayo de 2026 tienen la bici sólo en la cabecera, sin filas por
/// bici; 29 no tienen bici (ventas, componentes y cotizaciones sueltas); y
/// ninguno tiene en la cabecera una bici que no esté entre sus filas (eran 50
/// el 2026-10-02). El directorio de bicicletas une las dos fuentes y juzga el
/// trabajo con esto.
bool isMechanicJobIntakeInWorkshop(
  MechanicJob job, {
  String? customerName,
  String? bikeName,
  String? bikeBrand,
  String? bikeModel,
  String? bikeSerialNumber,
}) {
  if (job.deletedAt != null || !job.isBikeIntake) return false;
  if (job.status == JobStatus.cancelado ||
      job.customStatus?.code.trim().toUpperCase() == 'CANCELADO' ||
      isMechanicJobCurrentlyDelivered(job)) {
    return false;
  }

  return !mechanicJobMatchesTestFixture(
    job,
    customerName: customerName,
    bikeName: bikeName,
    bikeBrand: bikeBrand,
    bikeModel: bikeModel,
    bikeSerialNumber: bikeSerialNumber,
  );
}

bool _startsWithTest(String value) =>
    value == 'test' || value.startsWith('test ');
