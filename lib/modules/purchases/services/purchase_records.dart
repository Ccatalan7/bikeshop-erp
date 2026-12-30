import 'package:uuid/uuid.dart';

import '../../../shared/services/document_accounting_context_service.dart';
import '../models/purchase_invoice.dart';
import '../models/purchase_receipt.dart';
import '../models/purchase_receipt_resolution.dart';
import 'purchase_credit_note_service.dart';
import 'purchase_receipt_resolution_service.dart';
import 'purchase_receiving_service.dart';

/// Lo que se lee aparte de una compra para mostrarla: sus pagos y asientos, sus
/// recepciones y las fotos. Cada lectura es un viaje y salen todas juntas
/// (`async-data-loading-contract.md`): la que falle no deja la compra sin mostrar.
class PurchaseRecords {
  const PurchaseRecords();

  Future<DocumentAccountingContext> accounting(PurchaseInvoice purchase) =>
      DocumentAccountingContextService().loadPurchaseInvoice(
        invoiceId: purchase.id!,
        invoiceNumber: purchase.invoiceNumber,
      );

  Future<List<PurchaseReceiptRecord>> receipts(String purchaseId) =>
      PurchaseReceivingService().getHistory(purchaseId);

  Future<PurchaseReceiptFulfillment> arrivals(PurchaseInvoice purchase) =>
      PurchaseReceivingService().getFulfillment(purchase);

  Future<List<PurchaseReceiptResolutionCase>> cases(String purchaseId) =>
      PurchaseReceiptResolutionService().getCasesForInvoice(purchaseId);

  /// Cuántos productos quedaron bajo cero.
  Future<int> voidReceipt(String receiptId, String reason) =>
      PurchaseReceivingService().voidReceipt(
        receiptId: receiptId,
        reason: reason,
        idempotencyKey: const Uuid().v4(),
      );

  Future<Map<String, String>> photos(Iterable<String> productIds) =>
      PurchaseReceivingService().getProductImageUrls(productIds);

  /// Si el taller recibe por líneas y si hace notas de crédito.
  Future<({bool receives, bool credits})> abilities() async {
    final (mode, credits) = await (
      PurchaseReceivingService().getControlMode(),
      PurchaseCreditNoteService().isEnabled(),
    ).wait;
    return (receives: mode.acceptsCommands, credits: credits);
  }
}
