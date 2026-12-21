import 'job_stage.dart';

/// Lo que la cola «Revisar una vez» (B4.3, como en el lienzo) encuentra en un
/// trabajo activo que no calza con su etapa. Cada uno se arregla con un
/// control que la fila ya tiene: el sí con «Registrar aprobación ▾» del menú
/// de estado, la factura con su chip, el retiro con «Entregado».
enum JobReviewFinding {
  /// Un presupuesto en el taller, o terminado, sin aprobación registrada.
  noApproval('Falta aprobación'),

  /// Terminado, o entregado, con un total y sin factura.
  noInvoice('Revisar: sin factura'),

  /// Entregado con la factura en borrador: nadie la confirmó ni la cobró.
  /// La columna Factura dice «Borrador»; la etiqueta corta cabe en el estado.
  draftInvoiceDelivered('Revisar: borrador'),

  /// Cancelado con la factura confirmada o pagada: tiene pagos que devolver,
  /// o su anulación no se pudo hacer (flujo del trabajo, bloque 4).
  cancelledWithInvoice('Revisar: con factura'),

  /// Treinta días o más para retirar: o la vinieron a buscar y nadie lo
  /// marcó, o sigue en el local.
  pickupPending('Revisar: ¿la retiraron?');

  const JobReviewFinding(this.label);

  final String label;
}

/// Desde cuántos días en «Para retirar» un trabajo entra a la cola: los
/// recordatorios al cliente van antes (B6.2); desde los 30, en rojo arriba,
/// como en el lienzo.
const jobReviewPickupDays = 30;

/// El hallazgo de un trabajo activo, o nulo si calza con su etapa. Una venta
/// o una cotización sin objeto recibido no tienen etapas del taller.
JobReviewFinding? jobReviewFindingFor({
  required JobStage? stage,
  required String? statusCode,
  required bool isQuotationWorkflow,
  required bool isStandaloneQuotation,
  required bool isSaleWorkflow,
  required bool hasApproval,
  required bool quotationApproved,
  required bool hasInvoice,
  required bool invoiceIsDraft,
  required bool invoiceIsPosted,
  required double total,
  required DateTime? statusUpdatedAt,
  required DateTime now,
}) {
  if (isSaleWorkflow || isStandaloneQuotation) return null;
  final code = (statusCode ?? '').trim().toUpperCase();

  if (stage == JobStage.closed) {
    if (code == 'CANCELADO') {
      return invoiceIsPosted ? JobReviewFinding.cancelledWithInvoice : null;
    }
    if (code != 'ENTREGADO') return null;
    if (hasInvoice) {
      return invoiceIsDraft ? JobReviewFinding.draftInvoiceDelivered : null;
    }
    if (total <= 0) return null;
    // Sin factura porque nadie anotó la aprobación: se nombra la causa, la misma
    // que pide «Sigue».
    return isQuotationWorkflow && !hasApproval && !quotationApproved
        ? JobReviewFinding.noApproval
        : JobReviewFinding.noInvoice;
  }

  // «Retiro sin servicio» es que el cliente no aprobó: ni el sí ni la
  // factura se esperan ahí.
  final withoutService = code == 'RETIRO_SIN_SERVICIO';
  final inWorkshopOrDone =
      stage == JobStage.workshop || stage == JobStage.readyForPickup;
  if (inWorkshopOrDone &&
      !withoutService &&
      isQuotationWorkflow &&
      !hasApproval &&
      !quotationApproved &&
      total > 0) {
    return JobReviewFinding.noApproval;
  }

  if (stage == JobStage.readyForPickup) {
    if (!withoutService && !hasInvoice && total > 0) {
      return JobReviewFinding.noInvoice;
    }
    final since = statusUpdatedAt;
    if (since != null && now.difference(since).inDays >= jobReviewPickupDays) {
      return JobReviewFinding.pickupPending;
    }
  }
  return null;
}
