import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/document_accounting_context_service.dart';
import '../../../shared/services/inventory_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/pdf_save.dart';
import '../../../shared/utils/purchase_document_pdf_generator.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../bikeshop/widgets/task_form_dialog.dart';
import '../../inventory/widgets/product_detail_sheet.dart';
import '../../inventory/widgets/product_editor_dialog.dart';
import '../../mail/work/mail_record_history.dart';
import '../../sales/models/sales_invoice_reading.dart' show invoiceDay;
import '../../settings/services/appearance_service.dart';
import '../models/purchase_credit_note.dart';
import '../models/purchase_invoice.dart';
import '../models/purchase_reading.dart';
import '../models/purchase_receipt.dart';
import '../models/purchase_supplier_return.dart';
import '../pages/purchase_credit_note_page.dart';
import '../pages/purchase_receiving_page.dart';
import '../pages/purchase_supplier_return_page.dart';
import '../services/purchase_credit_note_service.dart';
import '../services/purchase_records.dart';
import '../services/purchase_service.dart';
import '../services/purchase_supplier_return_service.dart';
import 'purchase_goods_first.dart';
import 'purchase_sheet_view.dart';

/// El logo que un proveedor tiene en su ficha, si ya se leyó.
String? purchaseSupplierLogo(PurchaseService service,
    {String? id, String? name}) {
  for (final supplier in service.cachedSuppliers) {
    if (id != null && id.isNotEmpty
        ? supplier.id == id
        : supplier.name == name) {
      return supplier.imageUrl;
    }
  }
  return null;
}

/// Una compra que se mira, con sus comandos: la misma en su página, al lado de la
/// lista y en el teléfono.
///
/// Los comandos son los de siempre (`PurchaseService` y los de recepción,
/// devolución y nota de crédito). Se dibuja con lo que ya sabe la lista y se
/// completa al leerla: abrir una no espera.
class PurchasePanel extends StatefulWidget {
  const PurchasePanel({
    super.key,
    required this.purchaseId,
    this.known,
    this.onBack,
    this.onClose,
    this.onDeleted,
    this.records = const PurchaseRecords(),
    this.clock = DateTime.now,
  });

  final String purchaseId;

  /// Su fila en la lista: trae lo que llegó y quién la trajo, que la factura no
  /// guarda. Nula mientras la lista se lee.
  final PurchaseInvoice? known;
  final VoidCallback? onBack;
  final VoidCallback? onClose;
  final VoidCallback? onDeleted;
  final PurchaseRecords records;
  final DateTime Function() clock;

  @override
  State<PurchasePanel> createState() => _PurchasePanelState();
}

class _PurchasePanelState extends State<PurchasePanel> {
  /// La factura entera, cuando llega.
  PurchaseInvoice? _whole;

  /// Lo que llegó, leído aparte: tras recibir, o si la lista no la tiene.
  PurchaseReceiptFulfillment? _arrivals;
  DocumentAccountingContext? _accounting;
  List<PurchaseReceiptRecord>? _receipts;
  Map<String, String> _photos = const {};
  ({bool receives, bool credits}) _abilities =
      (receives: false, credits: false);
  int _ask = 0;
  bool _busy = false;

  /// Hay una pregunta abierta: mientras la persona contesta no anda nada.
  bool _asking = false;
  bool _receiving = false;

  /// La factura no se pudo leer, o ya no está.
  String? _error;

  /// Algo de lo que la rodea no se leyó.
  bool _isPartial = false;

  PurchaseService get _service => context.read<PurchaseService>();

  PurchaseInvoice? get _shown {
    final whole = _whole, known = widget.known;
    if (whole == null) return known;
    return whole.copyWith(
      receiptFulfillment: _arrivals ?? known?.receiptFulfillment,
      transportCarriers: known?.transportCarriers,
      freightInInvoice: known?.freightInInvoice,
      sourceDocumentKindLabel: known?.sourceDocumentKindLabel,
      sourceDocumentWorkflowKind: known?.sourceDocumentWorkflowKind,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    unawaited(widget.records.abilities().then((abilities) {
      if (mounted) setState(() => _abilities = abilities);
    }, onError: (Object error) {
      debugPrint('[Purchase] abilities: $error');
    }));
  }

  @override
  void didUpdateWidget(PurchasePanel old) {
    super.didUpdateWidget(old);
    if (widget.purchaseId != old.purchaseId) {
      _whole = null;
      _arrivals = null;
      _accounting = null;
      _receipts = null;
      _photos = const {};
      _receiving = false;
      _error = null;
      unawaited(_read());
      return;
    }
    // Otra persona la cambió: la lista ya lo sabe.
    final known = widget.known, before = old.known, whole = _whole;
    if (known == null || before == null || whole == null || _busy) return;
    if (known.updatedAt.isAfter(before.updatedAt) &&
        known.updatedAt.isAfter(whole.updatedAt)) {
      unawaited(_read());
    }
  }

  /// La factura y lo que la rodea, en un solo tiempo: sus pagos, sus recepciones y
  /// las fotos parten con lo que ya sabe la lista.
  Future<void> _read() async {
    final ask = ++_ask;
    void put(VoidCallback change) {
      if (mounted && ask == _ask) setState(change);
    }

    final known = _shown;
    _isPartial = false;
    if (known != null) _readAround(known, put);
    try {
      final whole =
          await _service.fetchPurchaseInvoice(widget.purchaseId, refresh: true);
      if (!mounted || ask != _ask) return;
      if (whole == null) {
        put(() => _error = 'Esta compra ya no está');
        return;
      }
      put(() {
        _whole = whole;
        _error = null;
      });
      // El asiento se busca por número: sólo si cambió hay que volver a leer.
      if (known == null || known.invoiceNumber != whole.invoiceNumber) {
        _readAround(whole, put);
      }
      if (widget.known == null) {
        final arrivals = await widget.records.arrivals(whole);
        put(() => _arrivals = arrivals);
      }
    } catch (error) {
      debugPrint('[Purchase] ${widget.purchaseId} not read: $error');
      put(() => _shown == null
          ? _error = 'No se pudo leer la compra'
          : _isPartial = true);
    }
  }

  void _readAround(PurchaseInvoice purchase, void Function(VoidCallback) put) {
    void lost(String what, Object error) {
      debugPrint('[Purchase] $what: $error');
      put(() => _isPartial = true);
    }

    unawaited(widget.records.accounting(purchase).then(
        (accounting) => put(() => _accounting = accounting),
        onError: (Object error) => lost('accounting', error)));
    unawaited(widget.records.receipts(widget.purchaseId).then(
        (receipts) => put(() => _receipts = receipts),
        onError: (Object error) => lost('receipts', error)));
    unawaited(widget.records
        .photos(purchase.items.map((item) => item.productId))
        .then((photos) => put(() => _photos = photos),
            onError: (Object error) =>
                debugPrint('[Purchase] photos: $error')));
  }

  /// Después de un comando: la factura como quedó, con todo lo suyo.
  Future<void> _refresh() async {
    try {
      final whole =
          await _service.getPurchaseInvoice(widget.purchaseId, refresh: true);
      if (!mounted || whole == null) return;
      final arrivals = await widget.records.arrivals(whole);
      if (!mounted) return;
      setState(() {
        _whole = whole;
        _arrivals = arrivals;
      });
      final ask = ++_ask;
      _isPartial = false;
      _readAround(whole, (change) {
        if (mounted && ask == _ask) setState(change);
      });
    } catch (error) {
      debugPrint('[Purchase] refresh: $error');
      if (mounted) setState(() => _isPartial = true);
    }
  }

  void _retry() {
    unawaited(_refresh());
    // Quién la trajo viene en su fila.
    if (widget.known == null) {
      unawaited(_service.getPurchaseInvoicesForList().then((_) {},
          onError: (Object error) => debugPrint('[Purchase] row: $error')));
    }
  }

  // ───────────── Comandos ─────────────

  void _say(String text, {bool failed = false}) {
    if (!mounted) return;
    final tone = failed ? VinabikeThemeRoles.of(context).danger : null;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(text,
          style: tone == null ? null : TextStyle(color: tone.onAccent)),
      backgroundColor: tone?.accent,
    ));
  }

  Future<void> _run(Future<void> Function() command,
      {required String failed}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await command();
    } catch (error) {
      debugPrint('[Purchase] $failed: $error');
      _say('$failed: ${purchaseRefusal(error)}', failed: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<T> _waitFor<T>(Future<T> Function() answer) async {
    setState(() => _asking = true);
    try {
      return await answer();
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  Future<bool> _asks(String title, String text, String accept,
          {bool danger = false}) async =>
      await _waitFor<bool?>(() => showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: Text(text),
              actions: [
                VbButton(
                  label: 'Cancelar',
                  variant: VbButtonVariant.text,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
                VbButton(
                  key: const ValueKey('purchase-accept'),
                  label: accept,
                  variant: danger
                      ? VbButtonVariant.destructive
                      : VbButtonVariant.primary,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          )) ??
      false;

  Future<void> _setStatus(PurchaseInvoiceStatus next, String done) =>
      _run(() async {
        final whole =
            await _service.updateInvoiceStatus(widget.purchaseId, next);
        if (!mounted) return;
        if (whole != null) setState(() => _whole = whole);
        await _refresh();
        _say(done);
      }, failed: 'No se pudo cambiar el estado');

  /// Volver atrás una que ya se contabilizó o entró al stock pregunta primero; con
  /// mercadería o pagos adentro, ofrece sacarlos y vuelve en la misma operación.
  Future<void> _back(PurchaseInvoiceStatus next, String to) => _run(() async {
        final from = _shown!.status;
        final step = await _waitFor(() => stepBackTakingGoodsOut(context,
            service: _service,
            purchaseId: widget.purchaseId,
            from: from,
            to: next,
            clock: widget.clock));
        if (!mounted) return;
        if (step != null) {
          if (!step.isDone) return;
          await _refresh();
          _say(
              ['Volvió a $to', if (step.text.isNotEmpty) step.text].join(': '));
          return;
        }
        final undoes = switch (from) {
          PurchaseInvoiceStatus.received => 'Lo que entró sale del stock.',
          PurchaseInvoiceStatus.confirmed => 'Se borra su asiento contable.',
          _ => null,
        };
        if (undoes != null &&
            !await _asks('¿Volver a $to?', undoes, 'Volver a $to')) {
          return;
        }
        if (!mounted) return;
        final whole =
            await _service.updateInvoiceStatus(widget.purchaseId, next);
        if (!mounted) return;
        if (whole != null) setState(() => _whole = whole);
        await _refresh();
        _say('Volvió a $to');
      }, failed: 'No se pudo volver a $to');

  Future<void> _pay() async {
    final paid = await context
        .push<bool>('/purchases/invoices/${widget.purchaseId}/payment');
    if (paid == true && mounted) await _refresh();
  }

  Future<void> _receive() => _run(() async {
        final (:receives, credits: _) = await widget.records.abilities();
        if (!mounted) return;
        if (!receives) {
          await _service.updateInvoiceStatus(
              widget.purchaseId, PurchaseInvoiceStatus.received);
          if (!mounted) return;
          await _refresh();
          _say('Recibida: ya está en el stock');
          return;
        }
        final whole =
            await _service.getPurchaseInvoice(widget.purchaseId, refresh: true);
        if (whole == null) throw StateError('no se leyó la compra completa');
        final arrivals = await widget.records.arrivals(whole);
        if (!mounted) return;
        setState(() {
          _whole = whole;
          _arrivals = arrivals;
          _receiving = !arrivals.isClosed;
        });
        if (arrivals.isClosed) _say('Ya estaba recibida: no se anotó nada');
      }, failed: 'No se pudo abrir la recepción');

  Future<void> _received(PurchaseReceiptResult result) async {
    await _refresh();
    if (!mounted) return;
    setState(() => _receiving = false);
    final open = _arrivals?.unresolvedDifferenceQuantity ?? 0;
    if (open <= 0) {
      _say('Recepción ${result.receiptNumber} registrada');
      return;
    }
    final now = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Quedaron ${purchaseUnits(open)} por aclarar'),
        content: const Text(
            'Lo que llegó bien ya está en el stock. Lo que falta '
            'se cierra con otra entrega, una nota de crédito o una pérdida.'),
        actions: [
          VbButton(
            label: 'Después',
            variant: VbButtonVariant.text,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          VbButton(
            label: 'Resolver ahora',
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (now == true && mounted) await _resolve();
  }

  Future<void> _resolve() => _run(() async {
        final cases = await widget.records.cases(widget.purchaseId);
        if (!mounted) return;
        for (final one in cases) {
          if (!one.isOpen) continue;
          await _openReceipt(one.purchaseReceiptId);
          return;
        }
        await _refresh();
        _say('No queda nada por aclarar');
      }, failed: 'No se pudieron abrir las diferencias');

  Future<void> _openReceipt(String id) async {
    await context.push('/purchases/receipts/${Uri.encodeComponent(id)}');
    if (mounted) await _refresh();
  }

  Future<void> _giveBack() async {
    final result = await Navigator.of(context).push(
        MaterialPageRoute<PurchaseSupplierReturnResult>(
            builder: (_) => PurchaseSupplierReturnPage(
                invoice: _shown!, service: PurchaseSupplierReturnService())));
    if (!mounted) return;
    await _refresh();
    if (result != null) _say('Devolución ${result.returnNumber} registrada');
  }

  Future<void> _creditNote() async {
    final result = await Navigator.of(context).push(
        MaterialPageRoute<PurchaseCreditNoteResult>(
            builder: (_) => PurchaseCreditNotePage(
                invoice: _shown!, service: PurchaseCreditNoteService())));
    if (!mounted) return;
    await _refresh();
    if (result != null) _say('${result.number} registrada');
  }

  Future<void> _edit() async {
    await context.push('/purchases/${widget.purchaseId}?edit=true');
    if (mounted) await _refresh();
  }

  Future<void> _undoPayment() => _run(() async {
        final last = await _waitFor(() => askToUndoPurchasePayment(context,
            service: _service,
            purchaseId: widget.purchaseId,
            clock: widget.clock));
        if (last == null || !mounted) return;
        await _service.undoPayment(widget.purchaseId, last.id!);
        if (!mounted) return;
        await _refresh();
        _say('Pago deshecho');
      }, failed: 'No se pudo deshacer el pago');

  /// Lo que entró con la última recepción sale del stock. No se borra: queda
  /// anulada, con su motivo.
  Future<void> _undoReceipt() => _run(() async {
        final receipts =
            _receipts ?? await widget.records.receipts(widget.purchaseId);
        if (!mounted) return;
        final last = receipts.where((receipt) => receipt.canVoid).firstOrNull;
        if (last == null) {
          await _refresh();
          _say('No hay recepciones para anular');
          return;
        }
        final reason = await _waitFor(() => showDialog<String>(
              context: context,
              builder: (_) => _WhyDialog(
                title: '¿Anular la recepción?',
                text: 'Salen del stock ${purchaseUnits(last.acceptedQuantity)} '
                    'que entraron (${invoiceDay(last.receivedAt, now: widget.clock())}).',
                accept: 'Anular recepción',
              ),
            ));
        if (reason == null || !mounted) return;
        final below = await widget.records.voidReceipt(last.id, reason);
        if (!mounted) return;
        await _refresh();
        _say(
            'Recepción anulada: ${goodsOutText(last.acceptedQuantity, below)}');
      }, failed: 'No se pudo anular la recepción');

  Future<void> _delete() async {
    final purchase = _shown!;
    final yes = await _asks(
        '¿Eliminar el borrador?',
        '${purchaseSupplier(purchase)}, ${jobStepMoney(purchase.total)}. '
            'Se borra y no vuelve.',
        'Eliminar borrador',
        danger: true);
    if (!yes) return;
    await _run(() async {
      final left = await _service.deletePurchaseInvoice(widget.purchaseId);
      _say(purchaseDeletedText(left));
      left == null ? widget.onDeleted?.call() : await _refresh();
    }, failed: 'No se pudo eliminar el borrador');
  }

  Future<void> _pdf() => _run(() async {
        final purchase = _shown!;
        final bytes = await PurchaseDocumentPdfGenerator.generateBytes(
          purchase,
          appearanceService: context.read<AppearanceService>(),
          inventoryService: context.read<InventoryService>(),
        );
        final saved = await saveOrSharePdf(
          bytes: bytes,
          fileName:
              PurchaseDocumentPdfGenerator.fileNameFor(purchase.invoiceNumber),
        );
        if (saved.readablePath case final path?) _say('PDF guardado en: $path');
      }, failed: 'No se pudo hacer el PDF');

  void _task() {
    final purchase = _shown!;
    unawaited(showDialog<void>(
      context: context,
      builder: (_) => TaskFormDialog(
        prefillPurchaseInvoiceId: purchase.id,
        prefillPurchaseInvoiceNumber: purchase.invoiceNumber,
        prefillSupplierId: purchase.supplierId,
        prefillSupplierName: purchase.supplierName,
      ),
    ));
  }

  void _do(PurchaseAction action) {
    final direct = _shown?.sourceDocumentWorkflowKind == 'direct_purchase';
    unawaited(switch (action) {
      PurchaseAction.send =>
        _setStatus(PurchaseInvoiceStatus.sent, 'Marcada como enviada'),
      PurchaseAction.confirm => _setStatus(PurchaseInvoiceStatus.confirmed,
          direct ? 'Compra confirmada' : 'Confirmada'),
      PurchaseAction.pay => _pay(),
      PurchaseAction.receive => _receive(),
      PurchaseAction.resolve => _resolve(),
      PurchaseAction.edit => _edit(),
      PurchaseAction.task => Future.sync(_task),
      PurchaseAction.pdf => _pdf(),
      PurchaseAction.giveBack => _giveBack(),
      PurchaseAction.creditNote => _creditNote(),
      PurchaseAction.backToDraft =>
        _back(PurchaseInvoiceStatus.draft, 'borrador'),
      PurchaseAction.backToSent => _back(PurchaseInvoiceStatus.sent, 'enviada'),
      PurchaseAction.backToConfirmed =>
        _back(PurchaseInvoiceStatus.confirmed, 'confirmada'),
      PurchaseAction.backToPaid => _back(PurchaseInvoiceStatus.paid, 'pagada'),
      PurchaseAction.undoPayment => _undoPayment(),
      PurchaseAction.undoReceipt => _undoReceipt(),
      PurchaseAction.delete => _delete(),
    });
  }

  // ───────────── A dónde lleva cada nombre ─────────────

  void _openProduct(PurchaseInvoiceItem item) =>
      unawaited(showProductDetailSheet(
        context: context,
        productId: item.productId,
        onEdit: () => unawaited(showProductEditorDialog(
            context: context, productId: item.productId)),
      ));

  void _openPayment(DocumentPaymentRecord payment) {
    if (payment.id.isEmpty) return;
    final id = Uri.encodeComponent(payment.id);
    context.push(payment.sourceType == DocumentPaymentSourceType.expense
        ? '/accounting/expenses/$id'
        : '/purchases/payments?paymentId=$id');
  }

  @override
  Widget build(BuildContext context) {
    final purchase = _shown;
    if (purchase == null || _error != null) {
      return _error == null
          ? const Center(child: BrandedLoading())
          : _Unread(
              text: _error!,
              onRetry: () {
                setState(() => _error = null);
                unawaited(_read());
              },
              onLeave: widget.onBack ?? widget.onClose,
            );
    }
    if (_receiving) {
      return PurchaseReceivingWorkspace(
        key: ValueKey('receiving-${widget.purchaseId}'),
        invoice: purchase,
        onCancel: () => setState(() => _receiving = false),
        onCompleted: _received,
      );
    }
    final service = context.watch<PurchaseService>();
    final supplier = purchase.supplierId?.trim() ?? '';
    return PurchaseSheetView(
      purchase: purchase,
      actions: PurchaseActions.of(purchase,
          receives: _abilities.receives, credits: _abilities.credits),
      now: widget.clock(),
      onAction: _do,
      accounting: _accounting,
      receipts: _receipts,
      photos: _photos,
      costsBefore: purchaseCostsBefore(purchase, service.listInvoices),
      logo: purchaseSupplierLogo(service,
          id: supplier, name: purchase.supplierName),
      busy: _busy && !_asking,
      onBack: widget.onBack,
      onClose: widget.onClose,
      onSupplier: supplier.isEmpty
          ? null
          : () => context.push('/purchases/suppliers/$supplier'),
      onPayment: _openPayment,
      onReceipt: (receipt) => unawaited(_openReceipt(receipt.id)),
      onCredit: () => unawaited(_creditNote()),
      onProduct: _openProduct,
      onRetry: _isPartial ? _retry : null,
      // Los correos en que llegó: sin ninguno no ocupan lugar.
      mail: (padding) => MailRecordHistory(
        recordType: 'purchase_invoice',
        recordId: widget.purchaseId,
        maxRows: 2,
        padding: padding,
      ),
    );
  }
}

/// Pregunta y pide el motivo, que queda guardado. Sin motivo no se acepta.
class _WhyDialog extends StatefulWidget {
  const _WhyDialog(
      {required this.title, required this.text, required this.accept});

  final String title;
  final String text;
  final String accept;

  @override
  State<_WhyDialog> createState() => _WhyDialogState();
}

class _WhyDialogState extends State<_WhyDialog> {
  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  void _accept() {
    final why = _why.text.trim();
    if (why.isNotEmpty) Navigator.of(context).pop(why);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.text),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('purchase-why'),
                controller: _why,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _accept(),
                decoration: const InputDecoration(labelText: 'Motivo'),
              ),
            ],
          ),
        ),
        actions: [
          VbButton(
            label: 'Cancelar',
            variant: VbButtonVariant.text,
            onPressed: () => Navigator.of(context).pop(),
          ),
          ListenableBuilder(
            listenable: _why,
            builder: (context, _) => VbButton(
              key: const ValueKey('purchase-accept'),
              label: widget.accept,
              variant: VbButtonVariant.destructive,
              onPressed: _why.text.trim().isEmpty ? null : _accept,
            ),
          ),
        ],
      );
}

/// La compra no se pudo leer, o ya no está.
class _Unread extends StatelessWidget {
  const _Unread({required this.text, required this.onRetry, this.onLeave});

  final String text;
  final VoidCallback onRetry;
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            if (onLeave != null)
              VbButton(
                  label: 'Volver',
                  variant: VbButtonVariant.text,
                  onPressed: onLeave),
            VbButton(
                label: 'Reintentar',
                variant: VbButtonVariant.secondary,
                onPressed: onRetry),
          ]),
        ]),
      );
}
