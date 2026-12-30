import 'package:flutter/material.dart';

import '../../../shared/services/document_accounting_context_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/record_sheet.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_more_menu.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../sales/models/sales_invoice_reading.dart'
    show invoiceDay, invoiceLongDate, invoiceMethodName;
import '../models/purchase_invoice.dart';
import '../models/purchase_reading.dart';
import '../models/purchase_receipt.dart';
import 'supplier_avatar.dart';

/// Una compra para mirarla (2026-12-29): a quién, cuánto, con qué se pagó, si
/// llegó, y qué traía con su foto y a cuánto salió cada una.
///
/// La misma hoja que la factura de venta (`SalesInvoiceView`): el total una sola
/// vez, un botón —el que la resuelve— y lo demás en «⋯». Los campos aparecen sólo
/// al editar, y eso es del formulario.
///
/// Sólo dibuja: los comandos son de `PurchasePanel`.
class PurchaseSheetView extends StatelessWidget {
  const PurchaseSheetView({
    super.key,
    required this.purchase,
    required this.actions,
    required this.now,
    required this.onAction,
    this.accounting,
    this.receipts,
    this.photos = const {},
    this.costsBefore = const {},
    this.logo,
    this.busy = false,
    this.onBack,
    this.onClose,
    this.onSupplier,
    this.onPayment,
    this.onReceipt,
    this.onCredit,
    this.onProduct,
    this.onRetry,
    this.mail,
  });

  /// Desde aquí van dos columnas.
  static const double wideMin = 860;

  /// Con menos, la fecha va corta para que quepa en su línea.
  static const double _longDateMin = 480;

  final PurchaseInvoice purchase;
  final PurchaseActions actions;
  final DateTime now;
  final ValueChanged<PurchaseAction> onAction;

  /// Los pagos, los gastos de su despacho y los asientos. Nulo mientras se leen.
  final DocumentAccountingContext? accounting;

  /// Sus recepciones, la última primero. Nulo mientras se leen.
  final List<PurchaseReceiptRecord>? receipts;

  /// La foto de cada producto, por su id.
  final Map<String, String> photos;

  /// A cuánto se compró lo mismo la vez anterior, si cambió.
  final Map<String, double> costsBefore;
  final String? logo;

  /// Un comando corriendo: nada se aprieta dos veces.
  final bool busy;
  final VoidCallback? onBack;
  final VoidCallback? onClose;
  final VoidCallback? onSupplier;
  final ValueChanged<DocumentPaymentRecord>? onPayment;
  final ValueChanged<PurchaseReceiptRecord>? onReceipt;
  final VoidCallback? onCredit;
  final ValueChanged<PurchaseInvoiceItem>? onProduct;

  /// Algo de lo que la rodea no se leyó: sus pagos, sus recepciones.
  final VoidCallback? onRetry;

  /// Los correos de la compra, con el margen que les toca.
  final Widget Function(EdgeInsets padding)? mail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= wideMin;
      final edge = box.maxWidth >= 600 ? 24.0 : 16.0;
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
      final summary = _Summary(view: this, inset: inset);
      final lines = _Lines(view: this, inset: inset);
      final page = SingleChildScrollView(
        key: PageStorageKey('purchase-${purchase.id}'),
        padding: const EdgeInsets.only(top: 16, bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              child:
                  _Header(view: this, longDate: box.maxWidth >= _longDateMin),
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
            if (onRetry != null)
              Padding(
                padding: EdgeInsets.fromLTRB(edge, 12, edge - 8, 0),
                child: Row(children: [
                  Expanded(
                    child: Text('No se leyeron todos sus pagos y recepciones',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  VbButton(
                    label: 'Reintentar',
                    variant: VbButtonVariant.text,
                    onPressed: onRetry,
                  ),
                ]),
              ),
            if (accounting != null)
              RecordAccounting(
                posted: const {
                  PurchaseInvoiceStatus.confirmed,
                  PurchaseInvoiceStatus.received,
                  PurchaseInvoiceStatus.paid,
                }.contains(purchase.status),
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

/// Cómo se ve cada estado: sólo se pinta lo que pide algo.
({Color color, IconData? icon}) purchaseToneStyle(
    BuildContext context, PurchaseTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final roles = VinabikeThemeRoles.of(context);
  return switch (tone) {
    PurchaseTone.plain => (color: scheme.onSurface, icon: null),
    PurchaseTone.quiet => (color: scheme.onSurfaceVariant, icon: null),
    PurchaseTone.pending => (color: roles.warning.onContainer, icon: null),
    PurchaseTone.late => (color: scheme.error, icon: Icons.schedule),
    PurchaseTone.gone => (color: scheme.error, icon: Icons.block),
  };
}

// ───────────── Arriba ─────────────

/// De quién es, con su logo, y qué papel es. El proveedor se toca.
class _Header extends StatelessWidget {
  const _Header({required this.view, required this.longDate});

  final PurchaseSheetView view;
  final bool longDate;

  static IconData _icon(PurchaseAction action) => switch (action) {
        PurchaseAction.send => Icons.send_outlined,
        PurchaseAction.confirm => Icons.check_circle_outline,
        PurchaseAction.pay => Icons.payments_outlined,
        PurchaseAction.receive => Icons.inventory_2_outlined,
        PurchaseAction.resolve => Icons.rule,
        PurchaseAction.edit => Icons.edit_outlined,
        PurchaseAction.task => Icons.add_task,
        PurchaseAction.pdf => Icons.picture_as_pdf_outlined,
        PurchaseAction.giveBack => Icons.local_shipping_outlined,
        PurchaseAction.creditNote => Icons.receipt_long_outlined,
        PurchaseAction.backToDraft ||
        PurchaseAction.backToSent ||
        PurchaseAction.backToConfirmed ||
        PurchaseAction.backToPaid ||
        PurchaseAction.undoPayment ||
        PurchaseAction.undoReceipt =>
          Icons.undo,
        PurchaseAction.delete => Icons.delete_outline,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final purchase = view.purchase;
    final supplier = purchaseSupplier(purchase);
    final payments = view.accounting?.payments
            .where((payment) =>
                payment.sourceType != DocumentPaymentSourceType.expense)
            .length ??
        0;
    final who = Row(children: [
      SupplierAvatar(name: supplier, size: 44, imageUrl: view.logo),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                supplier,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              [
                [purchaseDocumentName(purchase), purchase.invoiceNumber]
                    .where((part) => part.trim().isNotEmpty)
                    .join(' '),
                longDate
                    ? invoiceLongDate(purchase.date,
                            now: view.now, clock: false)
                        .toLowerCase()
                    : invoiceDay(purchase.date, now: view.now),
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ]);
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
        child: view.onSupplier == null
            ? who
            : Tooltip(
                message: 'Ver el proveedor',
                waitDuration: const Duration(milliseconds: 600),
                child: InkWell(
                  key: const ValueKey('purchase-supplier'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: view.onSupplier,
                  child: who,
                ),
              ),
      ),
      const SizedBox(width: 4),
      VbMoreMenu(
        key: const ValueKey('purchase-more'),
        enabled: !view.busy,
        actions: [
          for (final (index, group)
              in view.actions.menu.where((group) => group.isNotEmpty).indexed)
            for (final (place, action) in group.indexed)
              VbMoreAction(
                purchaseActionLabel(action, purchase, payments: payments),
                () => view.onAction(action),
                icon: _icon(action),
                startsGroup: index > 0 && place == 0,
                isDestructive: action == PurchaseAction.delete,
                counts: 'compra:${action.name}',
              ),
        ],
      ),
      if (view.onClose != null)
        IconButton(
          onPressed: view.onClose,
          icon: const Icon(Icons.close),
          tooltip: 'Cerrar',
        ),
    ]);
  }
}

// ───────────── Cuánto, cómo se pagó y si llegó ─────────────

class _Summary extends StatelessWidget {
  const _Summary({required this.view, required this.inset});

  final PurchaseSheetView view;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final purchase = view.purchase;
    final gone = purchase.status == PurchaseInvoiceStatus.cancelled;
    final all = view.accounting?.payments;
    final payments = [
      for (final payment in all ?? const <DocumentPaymentRecord>[])
        if (payment.sourceType != DocumentPaymentSourceType.expense) payment,
    ];
    final expenses = [
      for (final payment in all ?? const <DocumentPaymentRecord>[])
        if (payment.sourceType == DocumentPaymentSourceType.expense) payment,
    ];
    final money = purchaseMoneyState(purchase, now: view.now);
    // Un solo pago por todo: se dice junto al estado, sin repetir el monto.
    final whole = payments.length == 1 &&
            !purchaseOwes(purchase) &&
            (payments.single.amount - purchase.paidAmount).abs() < 1
        ? payments.single
        : null;
    final goods = purchaseGoodsState(purchase);
    final receipts = [
      for (final receipt in view.receipts ?? const <PurchaseReceiptRecord>[])
        if (receipt.canVoid) receipt,
    ];
    final voided = [
      for (final receipt in view.receipts ?? const <PurchaseReceiptRecord>[])
        if (!receipt.canVoid) receipt,
    ];
    // Una recepción: va en la línea de lo que llegó. Varias, cada una en la suya.
    final arrival = receipts.length == 1 ? receipts.single : null;
    final main = view.actions.main;
    final owes = purchaseOwes(purchase);
    final due = purchase.dueDate;
    final reference = purchase.reference?.trim() ?? '';
    final notes = purchase.notes?.trim() ?? '';
    final transport = purchaseTransport(purchase);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        recordInset(
          inset,
          Text(
            jobStepMoney(purchase.total),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -.5,
              color: gone ? scheme.onSurfaceVariant : scheme.onSurface,
              decoration: gone ? TextDecoration.lineThrough : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        // Las líneas van netas: aquí se dice cuánto del total es IVA.
        recordInset(
          inset,
          Text(
            purchase.ivaAmount >= 1
                ? 'Incluye IVA ${jobStepMoney(purchase.ivaAmount)}'
                : 'Sin IVA',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 8),
        _StateRow(
          key: const ValueKey('purchase-money'),
          inset: inset,
          text:
              whole == null ? money.text : _with(money.text, whole.methodName),
          detail: whole == null ? null : invoiceDay(whole.date, now: view.now),
          tone: money.tone,
          onTap: whole == null || view.onPayment == null
              ? null
              : () => view.onPayment!(whole),
        ),
        if (goods != null)
          _StateRow(
            key: const ValueKey('purchase-goods'),
            inset: inset,
            text: goods.text,
            detail: switch (arrival?.receivedAt ??
                (goods.tone == PurchaseTone.plain
                    ? purchase.receivedDate
                    : null)) {
              final at? => invoiceDay(at, now: view.now),
              null => null,
            },
            tone: goods.tone,
            onTap: arrival == null || view.onReceipt == null
                ? null
                : () => view.onReceipt!(arrival),
          ),
        if (main != null) ...[
          const SizedBox(height: 16),
          recordInset(
            inset,
            VbButton(
              key: ValueKey('purchase-${main.name}'),
              label: purchaseActionLabel(main, purchase),
              density: VbDensity.touch,
              expand: true,
              prominent: true,
              busy: view.busy,
              onPressed: () => view.onAction(main),
            ),
          ),
        ],
        const SizedBox(height: 16),
        RecordFacts(inset: inset, children: [
          if (all == null && purchase.paidAmount > 0)
            RecordFactRow(
                inset: inset, label: 'Pagos', value: '…', quiet: true),
          if (whole == null)
            for (final payment in payments)
              RecordFactRow(
                inset: inset,
                label: 'Pago',
                value: '${invoiceMethodName(payment.methodName)} · '
                    '${invoiceDay(payment.date, now: view.now)}',
                amount: jobStepMoney(payment.amount),
                onTap: view.onPayment == null
                    ? null
                    : () => view.onPayment!(payment),
              ),
          if (purchase.supplierCreditReceived >= 1)
            RecordFactRow(
                inset: inset,
                label: 'Pagado con saldo a favor',
                value: '',
                amount: jobStepMoney(purchase.supplierCreditReceived)),
          if (receipts.length > 1)
            for (final receipt in receipts)
              RecordFactRow(
                inset: inset,
                label: 'Llegó',
                value: '${purchaseUnits(receipt.acceptedQuantity)} · '
                    '${invoiceDay(receipt.receivedAt, now: view.now)}',
                onTap: view.onReceipt == null
                    ? null
                    : () => view.onReceipt!(receipt),
              ),
          for (final receipt in voided)
            RecordFactRow(
              inset: inset,
              label: 'Recepción anulada',
              value: receipt.voidReason?.trim() ?? '',
              quiet: true,
              onTap: view.onReceipt == null
                  ? null
                  : () => view.onReceipt!(receipt),
            ),
          if (purchase.creditedAmount >= 1)
            RecordFactRow(
                inset: inset,
                label: 'Nota de crédito',
                value: '',
                amount: '−${jobStepMoney(purchase.creditedAmount)}',
                onTap: view.onCredit),
          if (purchase.supplierCreditBalance >= 1)
            RecordFactRow(
                inset: inset,
                label: 'Nos debe',
                value: '',
                amount: jobStepMoney(purchase.supplierCreditBalance)),
          for (final expense in expenses)
            RecordFactRow(
              inset: inset,
              label: 'Despacho',
              value: transport.isEmpty
                  ? invoiceDay(expense.date, now: view.now)
                  : transport,
              // No va en el total: lo cobra quien la trajo.
              amount: '+${jobStepMoney(expense.amount)}',
              onTap: view.onPayment == null
                  ? null
                  : () => view.onPayment!(expense),
            ),
          if (expenses.isEmpty && transport.isNotEmpty)
            RecordFactRow(inset: inset, label: 'Despacho', value: transport)
          else if (all != null &&
              expenses.isEmpty &&
              purchaseLacksTransport(purchase))
            RecordFactRow(
                inset: inset,
                label: 'Despacho',
                value: 'Sin anotar',
                quiet: true),
          if (owes && due != null)
            RecordFactRow(
                inset: inset,
                label: due.isBefore(view.now) ? 'Venció' : 'Vence',
                value: invoiceDay(due, now: view.now)),
          if (reference.isNotEmpty && reference != purchase.invoiceNumber)
            RecordFactRow(inset: inset, label: 'Referencia', value: reference),
          if (notes.isNotEmpty)
            RecordFactRow(inset: inset, label: 'Nota', value: notes),
        ]),
        if (view.mail case final mail?)
          mail(EdgeInsets.fromLTRB(inset, 16, inset, 0)),
      ],
    );
  }

  static String _with(String state, String method) {
    final name = invoiceMethodName(method);
    return name.isEmpty
        ? state
        : '$state con ${name[0].toLowerCase()}${name.substring(1)}';
  }
}

/// «Pagada con transferencia · 21 dic» y, debajo, «Recibida · 23 dic». Se toca y
/// abre el pago o la recepción.
class _StateRow extends StatelessWidget {
  const _StateRow({
    super.key,
    required this.inset,
    required this.text,
    required this.tone,
    this.detail,
    this.onTap,
  });

  final double inset;
  final String text;
  final String? detail;
  final PurchaseTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = purchaseToneStyle(context, tone);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: onTap == null ? 32 : 40),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(children: [
            if (style.icon != null) ...[
              Icon(style.icon, size: 18, color: style.color),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: text,
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700, color: style.color)),
                if (detail != null)
                  TextSpan(
                      text: ' · $detail',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant)),
              ])),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right,
                  size: 20, color: scheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

// ───────────── Qué traía ─────────────

class _Lines extends StatelessWidget {
  const _Lines({required this.view, required this.inset});

  final PurchaseSheetView view;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final purchase = view.purchase;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    if (purchase.items.isEmpty) {
      return recordInset(inset, Text('Sin productos', style: quiet));
    }
    final lines = purchase.items
        .fold<double>(0, (sum, item) => sum + item.netAmountClamped);
    final extra = purchase.additionalCosts
        .fold<double>(0, (sum, cost) => sum + cost.amount);
    // Las líneas van netas y el total con IVA: lo que las separa se dice.
    final net = purchase.total - purchase.ivaAmount;
    final off = lines + extra - net;
    final adjusted = off.abs() >= 2 || purchase.additionalCosts.isNotEmpty;
    Widget sum(String label, String amount, {bool closes = false}) {
      final style = theme.textTheme.bodyLarge?.copyWith(
          fontWeight: closes ? FontWeight.w600 : null,
          fontFeatures: const [FontFeature.tabularFigures()]);
      return Padding(
        padding: EdgeInsets.fromLTRB(inset, 10, inset, 0),
        child: Row(children: [
          Expanded(child: Text(label, style: style)),
          Text(amount, style: style),
        ]),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in purchase.items) ...[
          _LineRow(
            inset: inset,
            item: item,
            photo: view.photos[item.productId],
            before: view.costsBefore[item.productId],
            onTap: view.onProduct == null || item.productId.isEmpty
                ? null
                : () => view.onProduct!(item),
          ),
          Divider(height: 1, color: hair, indent: inset, endIndent: inset),
        ],
        for (final cost in purchase.additionalCosts)
          sum(cost.label, jobStepMoney(cost.amount)),
        if (off.abs() >= 2)
          sum(off > 0 ? 'Descuento' : 'Ajuste',
              '${off > 0 ? '−' : ''}${jobStepMoney(off.abs())}'),
        // Una sola línea ya es su neto, y sin IVA el neto es el total de arriba.
        if (purchase.ivaAmount >= 1 && (purchase.items.length > 1 || adjusted))
          sum('Neto', jobStepMoney(net), closes: true),
      ],
    );
  }
}

/// La foto del producto sobre blanco, también de noche; sin foto, su lugar.
class PurchaseProductPhoto extends StatelessWidget {
  const PurchaseProductPhoto({super.key, this.url, this.size = 44});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final url = this.url?.trim() ?? '';
    final empty = Icon(Icons.inventory_2_outlined,
        size: size * .42, color: roles.faintForeground);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: url.isEmpty ? scheme.surfaceContainerLow : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: roles.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        child: url.isEmpty
            ? empty
            : Image.network(url,
                fit: BoxFit.contain, errorBuilder: (_, __, ___) => empty),
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.inset,
    required this.item,
    this.photo,
    this.before,
    this.onTap,
  });

  final double inset;
  final PurchaseInvoiceItem item;
  final String? photo;
  final double? before;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    final cost = purchaseUnitCost(item);
    final many = item.quantity != 1;
    final before = this.before;
    final detail = [
      if (many) '${jobStepMoney(cost)} c/u',
      if (before != null)
        '${cost > before ? 'subió de' : 'bajó de'} ${jobStepMoney(before)}',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset, vertical: 10),
        child: Row(children: [
          PurchaseProductPhoto(url: photo),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(children: [
                  if (many)
                    TextSpan(
                        text: '${purchaseQuantity(item.quantity)} × ',
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  TextSpan(
                      text: purchaseItemName(item),
                      style: theme.textTheme.bodyLarge),
                ])),
                if (detail.isNotEmpty) Text(detail, style: quiet),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(jobStepMoney(item.netAmountClamped),
              style: theme.textTheme.bodyLarge?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }
}
