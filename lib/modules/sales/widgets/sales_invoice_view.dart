import 'package:flutter/material.dart';

import '../../../shared/services/document_accounting_context_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/sales_invoice_reading.dart';
import '../models/sales_models.dart';
import 'sales_corrections_menu.dart';

/// Una factura para mirarla (dueño, 2026-12-29: «que esté a la vista lo que
/// precisamente tiene que estar a la vista»).
///
/// El total una sola vez, cómo y cuándo se pagó, de quién es y de dónde salió, y
/// qué se vendió. Un botón, el que la resuelve; lo demás, en «⋯». Los campos
/// aparecen sólo al editar, y eso es de la página.
///
/// Mismo lugar para cada cosa que en «Cobrar» ([InvoiceChargeLayout]): el monto
/// a la izquierda y las líneas al lado, así que pasar de una a otra no mueve nada.
///
/// Sólo dibuja: los comandos son de `SalesInvoicePanel`.
class SalesInvoiceView extends StatelessWidget {
  const SalesInvoiceView({
    super.key,
    required this.invoice,
    required this.now,
    required this.onAction,
    required this.onCorrected,
    this.job,
    this.bikeNames = const {},
    this.accounting,
    this.busy = false,
    this.offersConversation = false,
    this.onBack,
    this.onClose,
    this.onCustomer,
    this.onPutCustomer,
    this.onOrigin,
    this.onProduct,
    this.onPayment,
  });

  /// Desde aquí van dos columnas.
  static const double wideMin = 860;

  final Invoice invoice;
  final InvoiceJob? job;

  /// El nombre de cada bici del trabajo, por su id en él.
  final Map<String, String> bikeNames;

  /// Los abonos y los asientos. Nulo mientras se leen.
  final DocumentAccountingContext? accounting;
  final DateTime now;

  /// Un comando corriendo: nada se aprieta dos veces.
  final bool busy;
  final bool offersConversation;
  final ValueChanged<InvoiceAction> onAction;

  /// Se descartó, se devolvió o se hizo una nota de crédito.
  final VoidCallback onCorrected;
  final VoidCallback? onBack;
  final VoidCallback? onClose;
  final VoidCallback? onCustomer;
  final VoidCallback? onPutCustomer;
  final VoidCallback? onOrigin;
  final ValueChanged<InvoiceItem>? onProduct;
  final ValueChanged<DocumentPaymentRecord>? onPayment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actions = InvoiceActions.of(invoice,
        fromJob: job != null, conversation: offersConversation);
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= wideMin;
      final edge = box.maxWidth >= 600 ? 24.0 : 16.0;
      // Las filas llegan a los bordes y su texto queda en la misma línea.
      final inset = wide ? 24.0 : edge;
      Widget card(Widget child) => Material(
            color: scheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: child),
          );
      final summary = _Summary(view: this, actions: actions, inset: inset);
      final lines = _Lines(view: this, inset: inset);
      final page = SingleChildScrollView(
        key: PageStorageKey('sales-invoice-${invoice.id}'),
        padding: const EdgeInsets.only(top: 16, bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              child: _Header(view: this, actions: actions),
            ),
            const SizedBox(height: 16),
            if (wide)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: edge),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: card(summary)),
                      const SizedBox(width: 20),
                      Expanded(flex: 3, child: card(lines)),
                    ]),
              )
            else ...[
              summary,
              const SizedBox(height: 24),
              lines,
            ],
            if (accounting != null)
              _Accounting(
                invoice: invoice,
                entries: accounting!.journalEntries,
                now: now,
                inset: edge,
              ),
          ],
        ),
      );
      // Una columna: la página es la hoja, del mismo color que la lista.
      return Material(
        color: wide ? Colors.transparent : scheme.surface,
        child: SizedBox.expand(child: page),
      );
    });
  }
}

/// El margen de lo que no se toca.
Widget _inset(double inset, Widget child) =>
    Padding(padding: EdgeInsets.symmetric(horizontal: inset), child: child);

/// Cómo se ve cada estado: sólo se pinta lo que pide algo.
({Color color, IconData? icon}) _tone(BuildContext context, InvoiceTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final roles = VinabikeThemeRoles.of(context);
  return switch (tone) {
    InvoiceTone.plain => (color: scheme.onSurface, icon: null),
    InvoiceTone.quiet => (color: scheme.onSurfaceVariant, icon: null),
    InvoiceTone.owing => (color: roles.warning.onContainer, icon: null),
    InvoiceTone.late => (color: scheme.error, icon: Icons.schedule),
    InvoiceTone.gone => (color: scheme.error, icon: Icons.block),
  };
}

// ───────────── Arriba ─────────────

class _Header extends StatelessWidget {
  const _Header({required this.view, required this.actions});

  final SalesInvoiceView view;
  final InvoiceActions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invoice = view.invoice;
    final beside = actions.beside;
    return Row(children: [
      if (view.onBack != null) ...[
        IconButton(
          onPressed: view.onBack,
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver',
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                invoice.invoiceNumber.isEmpty
                    ? 'Factura'
                    : invoice.invoiceNumber,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              // Sin la hora: la que importa es la del pago, y dos confunden.
              invoiceLongDate(invoice.date, now: view.now, clock: false),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      if (beside != null) ...[
        const SizedBox(width: 12),
        VbButton(
          key: ValueKey('invoice-${beside.name}'),
          label: invoiceActionLabel(beside, invoice),
          icon: Icons.picture_as_pdf_outlined,
          variant: VbButtonVariant.secondary,
          busy: view.busy,
          onPressed: () => view.onAction(beside),
        ),
      ],
      const SizedBox(width: 4),
      _More(view: view, actions: actions),
      if (view.onClose != null)
        IconButton(
          onPressed: view.onClose,
          icon: const Icon(Icons.close),
          tooltip: 'Cerrar',
        ),
    ]);
  }
}

/// Todo lo que no se usa seguido, en un solo menú. Lo que borra va al final.
class _More extends StatelessWidget {
  const _More({required this.view, required this.actions});

  final SalesInvoiceView view;
  final InvoiceActions actions;

  static IconData _icon(InvoiceAction action) => switch (action) {
        InvoiceAction.charge => Icons.payments_outlined,
        InvoiceAction.send => Icons.send_outlined,
        InvoiceAction.confirm => Icons.check_circle_outline,
        InvoiceAction.edit => Icons.edit_outlined,
        InvoiceAction.conversation => Icons.forum_outlined,
        InvoiceAction.pdf ||
        InvoiceAction.pdfWithDiagnosis =>
          Icons.picture_as_pdf_outlined,
        InvoiceAction.print ||
        InvoiceAction.printWithDiagnosis =>
          Icons.print_outlined,
        InvoiceAction.backToDraft ||
        InvoiceAction.backToSent ||
        InvoiceAction.undoPayment =>
          Icons.undo,
        InvoiceAction.delete => Icons.delete_outline,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    PopupMenuItem<VoidCallback> item(
            String label, IconData icon, VoidCallback run,
            {bool danger = false}) =>
        PopupMenuItem(
          value: run,
          height: 48,
          child: Row(children: [
            Icon(icon,
                size: 20,
                color: danger ? scheme.error : scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Flexible(
              child: Text(label,
                  style: danger ? TextStyle(color: scheme.error) : null),
            ),
          ]),
        );
    final payments = view.accounting?.payments.length ?? 0;
    return SalesCorrectionsMenu(
      invoice: view.invoice,
      onChanged: () async => view.onCorrected(),
      // Qué corrección se ofrece y qué hace cada una lo decide ese menú.
      builder: (context, corrections, open) => PopupMenuButton<VoidCallback>(
        key: const ValueKey('invoice-more'),
        tooltip: 'Más opciones',
        enabled: !view.busy,
        icon: const Icon(Icons.more_horiz),
        position: PopupMenuPosition.under,
        offset: const Offset(0, 4),
        constraints: const BoxConstraints(minWidth: 240, maxWidth: 340),
        onSelected: (run) => run(),
        itemBuilder: (_) {
          final groups = [
            for (final (index, group) in actions.menu.indexed)
              [
                for (final action in group)
                  item(
                    invoiceActionLabel(action, view.invoice,
                        payments: payments),
                    _icon(action),
                    () => view.onAction(action),
                    danger: action == InvoiceAction.delete,
                  ),
                // Las correcciones van con lo que deshace, antes de lo que borra.
                if (index == actions.menu.length - 2)
                  for (final choice in corrections)
                    item(choice.label, choice.icon, () => open(choice.value)),
              ],
          ].where((group) => group.isNotEmpty);
          return [
            for (final (index, group) in groups.indexed) ...[
              if (index > 0) const PopupMenuDivider(),
              ...group,
            ],
          ];
        },
      ),
    );
  }
}

// ───────────── Cuánto, cómo se pagó y de quién es ─────────────

class _Summary extends StatelessWidget {
  const _Summary(
      {required this.view, required this.actions, required this.inset});

  final SalesInvoiceView view;
  final InvoiceActions actions;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final invoice = view.invoice;
    final state = invoiceState(invoice, now: view.now);
    final tone = _tone(context, state.tone);
    final payments = view.accounting?.payments;
    // Un solo pago por todo: se dice junto al estado, sin repetir el monto.
    final whole = payments?.length == 1 &&
            !invoiceOwes(invoice) &&
            (payments!.single.amount - invoice.amountCharged).abs() < 1
        ? payments.single
        : null;
    final main = actions.main;
    final origin = invoiceOrigin(invoice, job: view.job);
    final reference = invoiceReference(invoice, job: view.job);
    final customer = invoiceCustomer(invoice);
    final due = invoice.dueDate;
    final owes = invoiceOwes(invoice);
    final gone = invoice.status == InvoiceStatus.cancelled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _inset(
          inset,
          Text(
            jobStepMoney(invoice.total),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -.5,
              color: gone ? scheme.onSurfaceVariant : scheme.onSurface,
              decoration: gone ? TextDecoration.lineThrough : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 4),
        _inset(
          inset,
          Row(children: [
            if (tone.icon != null) ...[
              Icon(tone.icon, size: 18, color: tone.color),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: whole == null
                  ? Text(state.text,
                      style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700, color: tone.color))
                  : _PaidWith(view: view, state: state.text, payment: whole),
            ),
            ChangeMark(recordId: invoice.id ?? '', slot: 'status'),
          ]),
        ),
        if (gone && invoice.voidReason?.trim().isNotEmpty == true) ...[
          const SizedBox(height: 6),
          _inset(
            inset,
            Text(
              [
                invoice.voidReason!.trim(),
                if (invoice.voidedAt != null)
                  invoiceMoment(invoice.voidedAt!, now: view.now),
              ].join(' · '),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
        if (main != null) ...[
          const SizedBox(height: 16),
          _inset(
            inset,
            VbButton(
              key: ValueKey('invoice-${main.name}'),
              label: invoiceActionLabel(main, invoice),
              density: VbDensity.touch,
              expand: true,
              prominent: true,
              busy: view.busy,
              onPressed: () => view.onAction(main),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _Facts(inset: inset, children: [
          if (payments == null && invoice.paidAmount > 0)
            _FactRow(inset: inset, label: 'Pagos', value: '…', quiet: true),
          if (payments != null && whole == null)
            for (final payment in payments)
              _PaymentRow(
                inset: inset,
                payment: payment,
                now: view.now,
                onTap: view.onPayment == null
                    ? null
                    : () => view.onPayment!(payment),
              ),
          if (payments != null && payments.isEmpty && invoice.paidAmount > 0)
            _FactRow(
                inset: inset,
                label: 'Pagado',
                value: '',
                amount: jobStepMoney(invoice.paidAmount)),
          if (invoice.creditedAmount >= 1)
            _FactRow(
                inset: inset,
                label: 'Nota de crédito',
                value: '',
                amount: '−${jobStepMoney(invoice.creditedAmount)}'),
          if (invoice.refundedAmount >= 1)
            _FactRow(
                inset: inset,
                label: 'Devuelto',
                value: '',
                amount: '−${jobStepMoney(invoice.refundedAmount)}'),
          if (invoice.customerCreditBalance >= 1)
            _FactRow(
                inset: inset,
                label: 'A favor',
                value: '',
                amount: jobStepMoney(invoice.customerCreditBalance)),
          _FactRow(
            inset: inset,
            label: 'Cliente',
            value: customer.isEmpty ? 'Mostrador' : customer,
            quiet: customer.isEmpty,
            action: customer.isEmpty && view.onPutCustomer != null
                ? 'Poner cliente'
                : null,
            onTap: customer.isEmpty ? view.onPutCustomer : view.onCustomer,
          ),
          if (origin != null)
            _FactRow(
              inset: inset,
              label: origin.label,
              value: origin.value,
              onTap: view.onOrigin,
            ),
          if (owes && due != null && !due.isBefore(view.now))
            _FactRow(
                inset: inset,
                label: 'Vence',
                value: invoiceDay(due, now: view.now)),
          if (reference != null)
            _FactRow(inset: inset, label: 'Referencia', value: reference),
        ]),
      ],
    );
  }
}

/// «Pagada con débito · ayer, 16:27». Se toca y abre el pago.
class _PaidWith extends StatelessWidget {
  const _PaidWith(
      {required this.view, required this.state, required this.payment});

  final SalesInvoiceView view;
  final String state;
  final DocumentPaymentRecord payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final method = invoiceMethodName(payment.methodName);
    final named = method.isEmpty
        ? state
        : '$state con ${method[0].toLowerCase()}${method.substring(1)}';
    final open = view.onPayment == null ? null : () => view.onPayment!(payment);
    return InkWell(
      key: const ValueKey('invoice-paid-with'),
      borderRadius: BorderRadius.circular(8),
      onTap: open,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(children: [
          Flexible(
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: named,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              TextSpan(
                  text: ' · ${invoiceMoment(payment.date, now: view.now)}'
                      '${payment.reference?.trim().isNotEmpty == true ? ' · ${payment.reference!.trim()}' : ''}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ])),
          ),
          if (open != null)
            Icon(Icons.chevron_right, size: 20, color: scheme.onSurfaceVariant),
        ]),
      ),
    );
  }
}

/// Un abono de varios: «Transferencia · hoy, 11:52», con su monto.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.inset,
    required this.payment,
    required this.now,
    this.onTap,
  });

  final double inset;
  final DocumentPaymentRecord payment;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final strong =
        theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600);
    final reference = payment.reference?.trim() ?? '';
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
          child: Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: invoiceMethodName(payment.methodName), style: strong),
                TextSpan(
                    text: ' · ${[
                      invoiceMoment(payment.date, now: now),
                      if (reference.isNotEmpty) reference,
                    ].join(' · ')}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ])),
            ),
            const SizedBox(width: 12),
            Text(jobStepMoney(payment.amount),
                style: strong?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()])),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right,
                  size: 20, color: scheme.onSurfaceVariant),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.inset, required this.children});

  final double inset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final hair = VinabikeThemeRoles.of(context).hairline;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final child in children) ...[
        Divider(height: 1, color: hair, indent: inset, endIndent: inset),
        child,
      ],
    ]);
  }
}

/// Un dato: qué es, cuál es y, si se toca, a dónde lleva.
class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.inset,
    required this.label,
    required this.value,
    this.amount,
    this.action,
    this.quiet = false,
    this.onTap,
  });

  final double inset;
  final String label;
  final String value;
  final String? amount;
  final String? action;
  final bool quiet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
          child: Row(children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 76),
              child: Text(label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value,
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: quiet ? null : FontWeight.w600,
                      color: quiet ? scheme.onSurfaceVariant : null)),
            ),
            if (amount != null) ...[
              const SizedBox(width: 12),
              Text(amount!,
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
            if (action != null)
              Text(action!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.primary, fontWeight: FontWeight.w600))
            else if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right,
                  size: 20, color: scheme.onSurfaceVariant),
            ],
          ]),
        ),
      ),
    );
  }
}

// ───────────── Qué se vendió ─────────────

class _Lines extends StatelessWidget {
  const _Lines({required this.view, required this.inset});

  final SalesInvoiceView view;
  final double inset;

  /// Con dos bicis o más, las líneas de cada una van juntas bajo su nombre.
  static List<({String? bike, List<InvoiceItem> items})> groups(
      Invoice invoice, Map<String, String> names) {
    final ids = {
      for (final item in invoice.items)
        if (item.jobBikeId?.isNotEmpty == true) item.jobBikeId!,
    };
    if (ids.length < 2) return [(bike: null, items: invoice.items)];
    String nameOf(String id) =>
        names[id] ??
        invoice.items
            .where((item) => item.jobBikeId == id)
            .map((item) => item.bikeName?.trim() ?? '')
            .firstWhere((name) => name.isNotEmpty, orElse: () => 'Bicicleta');
    final loose = [
      for (final item in invoice.items)
        if (item.jobBikeId?.isNotEmpty != true) item,
    ];
    return [
      for (final id in ids)
        (
          bike: nameOf(id),
          items: [
            for (final item in invoice.items)
              if (item.jobBikeId == id) item,
          ],
        ),
      if (loose.isNotEmpty) (bike: 'Sin bicicleta', items: loose),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final invoice = view.invoice;
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    if (invoice.items.isEmpty) {
      return _inset(inset, Text('Sin productos ni servicios', style: quiet));
    }
    final off =
        invoice.items.fold<double>(0, (sum, item) => sum + item.lineTotal) -
            invoice.total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group)
            in groups(invoice, view.bikeNames).indexed) ...[
          if (group.bike != null)
            Padding(
              padding:
                  EdgeInsets.fromLTRB(inset, index == 0 ? 0 : 20, inset, 4),
              child: Text(group.bike!,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          for (final item in group.items) ...[
            _LineRow(
              inset: inset,
              item: item,
              onTap: view.onProduct == null ||
                      !item.isCatalogProduct ||
                      item.productId?.isNotEmpty != true
                  ? null
                  : () => view.onProduct!(item),
            ),
            Divider(height: 1, color: hair, indent: inset, endIndent: inset),
          ],
        ],
        // Las líneas y el total siempre cuadran a la vista.
        if (off.abs() >= 1)
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
            child: Row(children: [
              Expanded(
                  child: Text(off > 0 ? 'Descuento' : 'Ajuste',
                      style: theme.textTheme.bodyLarge)),
              Text('${off > 0 ? '−' : ''}${jobStepMoney(off.abs())}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        const SizedBox(height: 12),
        _inset(
          inset,
          Text(
            invoice.ivaAmount >= 1
                ? 'Neto ${jobStepMoney(invoice.total - invoice.ivaAmount)} · '
                    'IVA ${jobStepMoney(invoice.ivaAmount)}'
                : 'Sin IVA',
            textAlign: TextAlign.end,
            style: quiet
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

class _LineRow extends StatefulWidget {
  const _LineRow({required this.inset, required this.item, this.onTap});

  final double inset;
  final InvoiceItem item;
  final VoidCallback? onTap;

  @override
  State<_LineRow> createState() => _LineRowState();
}

class _LineRowState extends State<_LineRow> {
  bool _whole = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = widget.item;
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final name = item.productName?.trim() ?? '';
    final note = item.description?.trim() ?? '';
    final many = item.quantity != 1;
    final detail = [
      if (many) '${jobStepMoney(item.unitPrice)} c/u',
      if (item.discount >= 1) 'descuento ${jobStepMoney(item.discount)}',
    ].join(' · ');
    return InkWell(
      onTap: widget.onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.inset, vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(children: [
                  TextSpan(
                      text: name.isNotEmpty
                          ? name
                          : (note.isNotEmpty ? note : 'Sin nombre'),
                      style: theme.textTheme.bodyLarge),
                  if (many)
                    TextSpan(
                        text: '  ×${invoiceQuantity(item.quantity)}',
                        style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface)),
                ])),
                if (detail.isNotEmpty) Text(detail, style: quiet),
                if (name.isNotEmpty && note.isNotEmpty && note != name)
                  // Lo que se le escribió a la línea: dos renglones, y entero
                  // si se toca.
                  GestureDetector(
                    onTap: () => setState(() => _whole = !_whole),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(note,
                          maxLines: _whole ? null : 2,
                          overflow: _whole ? null : TextOverflow.ellipsis,
                          style: quiet),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(jobStepMoney(item.lineTotal),
              style: theme.textTheme.bodyLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }
}

// ───────────── Sus asientos ─────────────

/// «Contabilidad · 2 asientos»: cerrada, y dice qué trae.
class _Accounting extends StatefulWidget {
  const _Accounting({
    required this.invoice,
    required this.entries,
    required this.now,
    required this.inset,
  });

  final Invoice invoice;
  final List<DocumentJournalEntryRecord> entries;
  final DateTime now;
  final double inset;

  @override
  State<_Accounting> createState() => _AccountingState();
}

class _AccountingState extends State<_Accounting> {
  bool _open = false;

  bool get _posted => const {
        InvoiceStatus.confirmed,
        InvoiceStatus.overdue,
        InvoiceStatus.paid,
      }.contains(widget.invoice.status);

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty && !_posted) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final label = switch (entries.length) {
      0 => 'Contabilidad · sin asientos',
      1 => 'Contabilidad · 1 asiento',
      final n => 'Contabilidad · $n asientos',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.inset, 16, widget.inset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: entries.isNotEmpty,
            expanded: _open,
            child: InkWell(
              key: const ValueKey('invoice-accounting'),
              borderRadius: BorderRadius.circular(8),
              onTap:
                  entries.isEmpty ? null : () => setState(() => _open = !_open),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  Expanded(child: Text(label, style: quiet)),
                  if (entries.isNotEmpty)
                    Icon(
                        _open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: scheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
          if (_open)
            for (final entry in entries) _Entry(entry: entry, now: widget.now),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.now});

  final DocumentJournalEntryRecord entry;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final quiet =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final figure = theme.textTheme.bodyMedium
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget amount(double value) => SizedBox(
          width: 96,
          child: Text(value.abs() < .5 ? '' : jobStepMoney(value),
              textAlign: TextAlign.end, style: figure),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                [entry.entryNumber, invoiceDay(entry.date, now: now)]
                    .where((text) => text.isNotEmpty)
                    .join(' · '),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
                width: 96,
                child: Text('Debe', textAlign: TextAlign.end, style: quiet)),
            SizedBox(
                width: 96,
                child: Text('Haber', textAlign: TextAlign.end, style: quiet)),
          ]),
          const SizedBox(height: 4),
          for (final line in entry.lines) ...[
            Divider(height: 1, color: hair),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(
                    [line.accountCode, line.accountName]
                        .where((text) => text.isNotEmpty)
                        .join(' · '),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                amount(line.debitAmount),
                amount(line.creditAmount),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
