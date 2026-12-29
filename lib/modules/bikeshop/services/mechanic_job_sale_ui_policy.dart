import '../../sales/models/sales_models.dart';
import '../models/bikeshop_models.dart';

bool isMechanicJobSaleFullyPaid(MechanicJob job, Invoice? invoice) {
  if (!job.isSaleWorkflow) return false;
  if (invoice == null) return job.isPaid;
  if (invoice.status == InvoiceStatus.paid) return true;
  if (invoice.status == InvoiceStatus.cancelled) return false;
  if (invoice.total > 0) return invoice.amountDue <= 0.01;
  // Una factura sin total todavía: manda el del trabajo.
  return job.totalCost > 0.01 && invoice.amountReceived >= job.totalCost - 0.01;
}

bool isMechanicJobSaleActive(MechanicJob job, Invoice? invoice) {
  return job.isSaleWorkflow &&
      job.status != JobStatus.cancelado &&
      !isMechanicJobSaleFullyPaid(job, invoice);
}

String mechanicJobSalePaymentLabel(MechanicJob job, Invoice? invoice) {
  if (isMechanicJobSaleFullyPaid(job, invoice)) return 'Pagado';
  if ((invoice?.amountReceived ?? 0) > 0.01) return 'Abono parcial';
  return 'Cobro pendiente';
}
