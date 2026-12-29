import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/document_accounting_context_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/invoice_pdf_generator.dart';
import '../../../shared/utils/pdf_save.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../inventory/widgets/product_detail_sheet.dart';
import '../../inventory/widgets/product_editor_dialog.dart';
import '../../messaging/widgets/entity_chat_sidebar.dart';
import '../models/sales_invoice_reading.dart';
import '../models/sales_models.dart';
import '../services/sales_service.dart';
import 'sales_invoice_view.dart';

/// Una factura que se mira, con sus comandos: la misma en su página, en el panel
/// de la lista y en el teléfono.
///
/// Los comandos son los de siempre (`SalesService`); cobrar y editar los abre
/// quien la muestra, porque ahí cambia de pantalla.
class SalesInvoicePanel extends StatefulWidget {
  const SalesInvoicePanel({
    super.key,
    required this.invoice,
    required this.onChanged,
    required this.onCharge,
    required this.onEdit,
    this.onDeleted,
    this.onBack,
    this.onClose,
    this.accountingService,
    this.clock = DateTime.now,
  });

  final Invoice invoice;

  /// La factura como quedó después de un comando.
  final ValueChanged<Invoice> onChanged;
  final VoidCallback onCharge;

  /// [customer]: lo que se quiere cambiar es el cliente.
  final void Function({bool customer}) onEdit;
  final VoidCallback? onDeleted;
  final VoidCallback? onBack;
  final VoidCallback? onClose;
  final DocumentAccountingContextService? accountingService;
  final DateTime Function() clock;

  @override
  State<SalesInvoicePanel> createState() => _SalesInvoicePanelState();
}

class _SalesInvoicePanelState extends State<SalesInvoicePanel> {
  static const double _chatMin = 1180;

  late final _accountingService =
      widget.accountingService ?? DocumentAccountingContextService();
  DocumentAccountingContext? _accounting;
  InvoiceJob? _job;
  String? _orderId;
  Map<String, String> _bikeNames = const {};
  int _ask = 0;
  bool _busy = false;
  bool _showsChat = false;

  Invoice get _invoice => widget.invoice;

  @override
  void initState() {
    super.initState();
    _read(whole: true);
  }

  @override
  void didUpdateWidget(SalesInvoicePanel old) {
    super.didUpdateWidget(old);
    final now = widget.invoice, before = old.invoice;
    if (now.id != before.id) {
      _accounting = null;
      _job = null;
      _orderId = null;
      _bikeNames = const {};
      _showsChat = false;
      _read(whole: true);
    } else if (now.updatedAt != before.updatedAt ||
        now.status != before.status ||
        now.paidAmount != before.paidAmount) {
      _read(whole: false);
    }
  }

  /// Lo que se lee aparte de la factura, todo junto: sus abonos y asientos, y de
  /// dónde salió. Lo que falle no deja la factura sin mostrar.
  void _read({required bool whole}) {
    final id = _invoice.id;
    if (id == null || id.isEmpty) return;
    final ask = ++_ask;
    void put(VoidCallback change) {
      if (mounted && ask == _ask) setState(change);
    }

    unawaited(_accountingService
        .loadSalesInvoice(invoiceId: id, invoiceNumber: _invoice.invoiceNumber)
        .then((value) => put(() => _accounting = value),
            onError: (Object error) {
      debugPrint('No se leyeron los pagos de la factura: $error');
      put(() => _accounting = DocumentAccountingContext.empty);
    }));
    if (!whole) return;
    unawaited(_readOrigin(id).then((origin) => put(() {
          _job = origin.job;
          _orderId = origin.order;
          _bikeNames = origin.bikes;
        })));
  }

  Future<({InvoiceJob? job, String? order, Map<String, String> bikes})>
      _readOrigin(String id) async {
    const none = (job: null, order: null, bikes: <String, String>{});
    try {
      final client = context.read<DatabaseService>().supabase;
      if (_invoice.source == 'ecommerce') {
        final row = await client
            .from('online_orders')
            .select('id')
            .eq('tenant_id', _invoice.tenantId)
            .eq('sales_invoice_id', id)
            .limit(1)
            .maybeSingle();
        return (job: null, order: row?['id'] as String?, bikes: none.bikes);
      }
      jobs() => client
          .from('mechanic_jobs')
          .select(
              'id, job_number, bike:bikes!mechanic_jobs_bike_id_fkey(brand, model), '
              'rides:mechanic_job_bikes(id, bike:bikes(brand, model))')
          .eq('tenant_id', _invoice.tenantId)
          .isFilter('deleted_at', null);
      var row = await jobs().eq('invoice_id', id).limit(1).maybeSingle();
      // Una que perdió su vínculo directo todavía lo dice en sus líneas.
      final ride = _invoice.items
          .map((item) => item.jobBikeId?.trim() ?? '')
          .firstWhere((id) => id.isNotEmpty, orElse: () => '');
      if (row == null && ride.isNotEmpty) {
        final owner = await client
            .from('mechanic_job_bikes')
            .select('job_id')
            .eq('tenant_id', _invoice.tenantId)
            .eq('id', ride)
            .maybeSingle();
        if (owner?['job_id'] case final Object job) {
          row = await jobs().eq('id', job).limit(1).maybeSingle();
        }
      }
      if (row == null) return none;
      String? named(Object? bike) {
        if (bike is! Map) return null;
        final name = [
          '${bike['brand'] ?? ''}'.trim(),
          '${bike['model'] ?? ''}'.trim()
        ].where((part) => part.isNotEmpty).join(' ');
        return name.isEmpty ? null : name;
      }

      final rides = [
        if (row['rides'] case final List<dynamic> rides)
          for (final ride in rides)
            if (ride is Map) ride,
      ];
      return (
        job: InvoiceJob(
          id: '${row['id']}',
          number: row['job_number'] as String?,
          bike: rides.length > 1
              ? '${rides.length} bicicletas'
              : named(row['bike']),
        ),
        order: null,
        bikes: {
          for (final ride in rides)
            if (named(ride['bike']) case final name?) '${ride['id']}': name,
        },
      );
    } catch (error) {
      debugPrint('No se leyó de dónde salió la factura: $error');
      return none;
    }
  }

  // ───────────── Comandos ─────────────

  void _say(String text, {bool failed = false, bool warns = false}) {
    if (!mounted) return;
    final roles = VinabikeThemeRoles.of(context);
    final tone = failed
        ? roles.danger
        : warns
            ? roles.warning
            : null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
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
      _say('$failed: $error', failed: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _ask2(String title, String text, String accept,
      {bool danger = false}) async {
    final scheme = Theme.of(context).colorScheme;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: danger
                    ? FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError)
                    : null,
                onPressed: () => Navigator.pop(context, true),
                child: Text(accept),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _refresh() async {
    final id = _invoice.id;
    if (id == null) return;
    final sales = context.read<SalesService>();
    final fresh = await sales.fetchInvoice(id, refresh: true);
    if (mounted && fresh != null) widget.onChanged(fresh);
  }

  Future<void> _setStatus(InvoiceStatus next, String done) => _run(() async {
        final sales = context.read<SalesService>();
        final id = _invoice.id!;
        final short = next == InvoiceStatus.confirmed
            ? await sales.previewNegativeStock(_invoice.items)
            : const <SalesNegativeStockWarning>[];
        final updated = await sales.updateInvoiceStatus(id, next);
        if (next == InvoiceStatus.confirmed) {
          // El asiento lo hace la base al confirmar; esto sólo lo asegura, y no
          // hace nada si ya está.
          try {
            await Supabase.instance.client.rpc(
                'ensure_sales_invoice_journal_entry',
                params: {'p_invoice_id': id});
          } catch (error) {
            debugPrint('ensure_sales_invoice_journal_entry: $error');
          }
        }
        if (!mounted) return;
        if (updated == null) {
          await _refresh();
        } else {
          widget.onChanged(updated);
        }
        _say(short.isEmpty ? done : formatSalesNegativeStockWarning(short),
            warns: short.isNotEmpty);
      }, failed: 'No se pudo cambiar el estado');

  Future<void> _backToSent() async {
    final yes = await _ask2(
        '¿Volver a enviada?',
        'Lo vendido vuelve al stock y se borra su asiento.',
        'Volver a enviada');
    if (yes) {
      await _setStatus(InvoiceStatus.sent, 'Volvió a enviada');
    }
  }

  Future<void> _undoPayment() => _run(() async {
        final sales = context.read<SalesService>();
        final id = _invoice.id!;
        await sales.loadPayments(invoiceId: id, forceRefresh: true);
        final payments = [...sales.getPaymentsForInvoice(id)]
          ..sort((a, b) => b.date.compareTo(a.date));
        if (!mounted) return;
        if (payments.isEmpty) {
          _say('No hay pagos para deshacer');
          return;
        }
        final last = payments.first;
        final yes = await _ask2(
            '¿Deshacer el pago?',
            'Se borran el pago de ${jobStepMoney(last.amount)} '
                '(${invoiceMoment(last.date, now: widget.clock())}) y su asiento.',
            'Deshacer pago',
            danger: true);
        if (!yes || !mounted) return;
        await sales.deletePayment(last.id!);
        await _refresh();
        _say('Pago deshecho');
      }, failed: 'No se pudo deshacer el pago');

  Future<void> _delete() async {
    final yes = await _ask2('¿Eliminar el borrador?',
        '${_invoice.invoiceNumber} se borra y no vuelve.', 'Eliminar borrador',
        danger: true);
    if (!yes) return;
    await _run(() async {
      final sales = context.read<SalesService>();
      final messenger = ScaffoldMessenger.of(context);
      try {
        await sales.deleteInvoice(_invoice.id!);
      } on SalesInvoiceDeletionException catch (error) {
        _say(error.message, failed: true);
        return;
      }
      widget.onDeleted?.call();
      messenger
          .showSnackBar(const SnackBar(content: Text('Borrador eliminado')));
    }, failed: 'No se pudo eliminar el borrador');
  }

  Future<void> _document(InvoicePdfExportMode mode, {required bool print}) =>
      _run(() async {
        final sales = context.read<SalesService>();
        final fresh =
            await sales.fetchInvoice(_invoice.id!, refresh: true) ?? _invoice;
        if (!mounted) return;
        final bikes =
            await InvoicePdfGenerator.resolveBikeNames(context, fresh);
        if (!mounted) return;
        final diagnosis = mode == InvoicePdfExportMode.invoiceWithDiagnosis
            ? await InvoicePdfGenerator.resolveDiagnosisNarratives(
                context, fresh, bikes)
            : const <InvoiceDiagnosisNarrative>[];
        if (!mounted) return;
        if (mode == InvoicePdfExportMode.invoiceWithDiagnosis &&
            diagnosis.isEmpty) {
          _say('El trabajo no tiene un diagnóstico escrito');
          return;
        }
        final pdf = await InvoicePdfGenerator.generateInvoicePDF(
            context, fresh, bikes,
            diagnosisNarratives: diagnosis);
        if (print) {
          await Printing.layoutPdf(
            onLayout: (PdfPageFormat format) async => pdf.save(),
            name: mode.documentNameFor(fresh.invoiceNumber),
          );
          return;
        }
        final saved = await saveOrSharePdf(
            bytes: await pdf.save(),
            fileName: mode.fileNameFor(fresh.invoiceNumber));
        if (saved.readablePath case final path?) _say('PDF guardado en: $path');
      }, failed: print ? 'No se pudo imprimir' : 'No se pudo hacer el PDF');

  void _do(InvoiceAction action) {
    switch (action) {
      case InvoiceAction.charge:
        widget.onCharge();
      case InvoiceAction.send:
        unawaited(_setStatus(InvoiceStatus.sent, 'Marcada como enviada'));
      case InvoiceAction.confirm:
        unawaited(_setStatus(
            InvoiceStatus.confirmed, 'Confirmada: se descontó del stock'));
      case InvoiceAction.edit:
        widget.onEdit();
      case InvoiceAction.conversation:
        setState(() => _showsChat = !_showsChat);
      case InvoiceAction.pdf:
        unawaited(_document(InvoicePdfExportMode.invoiceOnly, print: false));
      case InvoiceAction.pdfWithDiagnosis:
        unawaited(
            _document(InvoicePdfExportMode.invoiceWithDiagnosis, print: false));
      case InvoiceAction.print:
        unawaited(_document(InvoicePdfExportMode.invoiceOnly, print: true));
      case InvoiceAction.printWithDiagnosis:
        unawaited(
            _document(InvoicePdfExportMode.invoiceWithDiagnosis, print: true));
      case InvoiceAction.backToDraft:
        unawaited(_setStatus(InvoiceStatus.draft, 'Volvió a borrador'));
      case InvoiceAction.backToSent:
        unawaited(_backToSent());
      case InvoiceAction.undoPayment:
        unawaited(_undoPayment());
      case InvoiceAction.delete:
        unawaited(_delete());
    }
  }

  // ───────────── A dónde lleva cada nombre ─────────────

  void _openProduct(InvoiceItem item) {
    final id = item.productId!;
    unawaited(showProductDetailSheet(
      context: context,
      productId: id,
      onEdit: () =>
          unawaited(showProductEditorDialog(context: context, productId: id)),
    ));
  }

  void _openPayment(DocumentPaymentRecord payment) => context
      .push('/sales/payments?paymentId=${Uri.encodeComponent(payment.id)}');

  VoidCallback? get _openOrigin {
    if (_job case final job?) {
      return () => context.push('/taller/pegas/${job.id}');
    }
    if (_orderId case final id?) {
      return () =>
          context.push('/website/orders?order=${Uri.encodeQueryComponent(id)}');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final invoice = _invoice;
    final id = invoice.id ?? '';
    final customer = invoice.customerId?.trim() ?? '';
    final named = invoiceCustomer(invoice).isNotEmpty;
    return LayoutBuilder(builder: (context, box) {
      final roomForChat = box.maxWidth > _chatMin && id.isNotEmpty;
      final view = ChangeMarksScope(
        kind: ChangeKind.invoice,
        ids: [id],
        version: '${invoice.status.name}|${invoice.paidAmount}|'
            '${invoice.updatedAt}',
        child: SalesInvoiceView(
          invoice: invoice,
          job: _job,
          bikeNames: _bikeNames,
          accounting: _accounting,
          now: widget.clock(),
          busy: _busy,
          offersConversation: roomForChat,
          onAction: _do,
          onCorrected: () => unawaited(_refresh()),
          onBack: widget.onBack,
          onClose: widget.onClose,
          onCustomer: customer.isEmpty || !named
              ? null
              : () => context.push('/clientes/$customer'),
          onPutCustomer: !named && invoice.status != InvoiceStatus.paid
              ? () => widget.onEdit(customer: true)
              : null,
          onOrigin: _openOrigin,
          onProduct: _openProduct,
          onPayment: _openPayment,
        ),
      );
      if (!roomForChat || !_showsChat) return view;
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: view),
        EntityChatSidebar(
          entityType: 'invoice',
          entityId: id,
          entityTitle: 'Factura ${invoice.invoiceNumber}',
          startsExpanded: true,
        ),
      ]);
    });
  }
}
