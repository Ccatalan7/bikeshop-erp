import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/product.dart' as shared_product;
import '../../../shared/services/database_service.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/inventory_service.dart' as shared_inventory;
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_date_range_picker.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../../sales/models/sales_models.dart';
import '../../sales/services/sales_service.dart';
import '../models/dashboard_metrics.dart';
import '../models/period_detail_breakdown.dart';
import '../services/financial_reports_service.dart';
import 'period_detail_view.dart';

/// El detalle de una barra de ventas o gastos: cobros, ventas, pagos o gastos
/// de un período, con su desglose y la factura en línea.
///
/// Es el dueño del período, el modo, el filtro, lo desplegado y la factura
/// abierta; [PeriodDetailView] sólo dibuja. Lo abre el gráfico del Inicio
/// (una barra, una cifra o una categoría) en una hoja al costado o a pantalla
/// completa en el teléfono, y [onClose] la cierra.
class PeriodDetailPanel extends StatefulWidget {
  const PeriodDetailPanel({
    super.key,
    required this.range,
    required this.income,
    required this.isCashFlow,
    required this.onClose,
    this.bucketKey,
    this.maxBuckets = 5,
  });

  /// El período que se abre; las flechas y el calendario lo cambian después.
  final DateTimeRange range;

  /// Ingresos (ventas o cobros) o gastos (gastos o pagos).
  final bool income;
  final bool isCashFlow;
  final VoidCallback onClose;

  /// El grupo que se abre filtrado (una categoría del anillo), si hay.
  final String? bucketKey;

  /// Cuántos grupos muestra antes de juntar el resto en «Otras cuentas»: el
  /// mismo número que el anillo que lo abrió, para que una categoría exista
  /// en los dos.
  final int maxBuckets;

  @override
  State<PeriodDetailPanel> createState() => _PeriodDetailPanelState();
}

class _PeriodDetailPanelState extends State<PeriodDetailPanel> {
  late DateTimeRange _detailRange;
  List<PeriodDetailItem>? _detailItems;
  bool _isLoadingDetails = false;
  bool _detailFailed = false;
  // Cada carga lleva su número: una respuesta lenta de un período anterior no
  // pisa la del período que el operador está mirando.
  int _detailRequest = 0;
  PeriodDetailMode _detailViewMode = PeriodDetailMode.movements;
  String? _selectedBucketKey;
  Set<DateTime> _expandedDays = const {};
  String? _selectedDetailKey;
  Invoice? _selectedInvoice;
  bool _isLoadingInvoiceDetails = false;
  String? _invoiceDetailError;
  Map<String, String?> _invoiceProductImagesById = const {};
  Map<String, String?> _invoiceProductImagesBySku = const {};

  PeriodDetailKind get _detailKind {
    final cash = widget.isCashFlow;
    if (widget.income) {
      return cash
          ? PeriodDetailKind.incomeCash
          : PeriodDetailKind.incomeAccrual;
    }
    return cash
        ? PeriodDetailKind.expenseCash
        : PeriodDetailKind.expenseAccrual;
  }

  @override
  void initState() {
    super.initState();
    _detailRange = widget.range;
    _selectedBucketKey = widget.bucketKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _changeDetailRange(_detailRange);
    });
  }

  @override
  void didUpdateWidget(covariant PeriodDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Cambiar de caja a devengado cambia qué es un movimiento: el detalle
    // abierto se vuelve a pedir con la base nueva.
    if (oldWidget.isCashFlow != widget.isCashFlow ||
        oldWidget.income != widget.income) {
      _changeDetailRange(_detailRange);
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = _detailRange;
    return PeriodDetailView(
      kind: _detailKind,
      range: range,
      today: DateTime.now(),
      items: _detailItems,
      isLoading: _isLoadingDetails,
      hasError: _detailFailed,
      mode: _detailViewMode,
      selectedBucketKey: _selectedBucketKey,
      expandedDays: _expandedDays,
      maxBuckets: widget.maxBuckets,
      onBack: widget.onClose,
      onPickRange: _openDetailPeriodPicker,
      onStepRange: _stepDetailRange,
      onModeChanged: _setDetailViewMode,
      onBucketSelected: _setBucketFilter,
      onToggleDay: _toggleDay,
      onRetry: () => _changeDetailRange(range),
      canOpenItem: (item) => widget.income && _isInvoiceBackedIncome(item),
      onOpenItem: _openInvoiceDetailInline,
      openItemKey: _selectedDetailKey,
      loadingItemKey: _isLoadingInvoiceDetails ? _selectedDetailKey : null,
      expandedItemBuilder: (item) => _buildInlineInvoiceDetail(context, item),
    );
  }

  Widget _buildInlineInvoiceDetail(
    BuildContext context,
    PeriodDetailItem item,
  ) {
    final isPayment = item.sourceType == 'sales_payment';
    if (_isLoadingInvoiceDetails) {
      return const SizedBox.shrink();
    }

    if (_invoiceDetailError != null) {
      return Container(
        margin: const EdgeInsets.fromLTRB(54, 2, 8, 12),
        padding: const EdgeInsets.all(14),
        decoration: _inlineDetailDecoration(context),
        child: Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 18,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _invoiceDetailError!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (isPayment)
              VbButton(
                label: 'Ver cobro',
                variant: VbButtonVariant.text,
                onPressed: () => _openReceivedPayment(item),
              ),
          ],
        ),
      );
    }

    final invoice = _selectedInvoice;
    if (invoice == null) return const SizedBox.shrink();

    return _InlineInvoiceDetailPanel(
      invoice: invoice,
      paymentAmount: isPayment ? item.amount : null,
      productImagesById: _invoiceProductImagesById,
      productImagesBySku: _invoiceProductImagesBySku,
      decoration: _inlineDetailDecoration(context),
      onClose: _clearInlineInvoiceDetail,
      onOpenPayment: isPayment ? () => _openReceivedPayment(item) : null,
      onOpenInvoice: () => context.push('/sales/invoices/${invoice.id}'),
    );
  }

  BoxDecoration _inlineDetailDecoration(BuildContext context) {
    return BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
  }

  /// Abre o cambia el período del detalle y lo pide. El filtro por método se
  /// conserva si el período nuevo lo tiene; los días abiertos y la factura en
  /// línea no, porque eran de otro período.
  Future<void> _changeDetailRange(DateTimeRange range) async {
    final request = ++_detailRequest;
    setState(() {
      _detailRange = range;
      _isLoadingDetails = true;
      _detailFailed = false;
      _expandedDays = const {};
      _clearInlineInvoiceDetailState();
    });

    try {
      final reportsService = context.read<FinancialReportsService>();
      final isCashFlow = widget.isCashFlow;
      final start = DateTime(range.start.year, range.start.month, range.start.day);
      final next = DateTime(range.end.year, range.end.month, range.end.day + 1);
      // Cobros, ventas y pagos son instantes: el día empieza a medianoche en
      // el reloj del taller, no en la zona del equipo (un Mac en hora del
      // Pacífico corría el día cinco horas). Un gasto devengado se corta por
      // la fecha del asiento, que viaja sin zona.
      DateTime shopMidnight(DateTime day) =>
          shopClockToUtc(day.year, day.month, day.day);
      final instants = widget.income || isCashFlow;

      final items = widget.income
          ? await reportsService.getIncomePeriodDetails(
              startDate: shopMidnight(start),
              endDate: shopMidnight(next),
              isCashFlow: isCashFlow,
            )
          : await reportsService.getExpensePeriodDetails(
              startDate: instants ? shopMidnight(start) : start,
              endDate: instants ? shopMidnight(next) : next,
              isCashFlow: isCashFlow,
            );

      if (!mounted || request != _detailRequest) return;
      setState(() {
        _detailItems = items;
        _isLoadingDetails = false;
        final breakdown = PeriodDetailBreakdown.of(
          items,
          _detailKind,
          maxBuckets: widget.maxBuckets,
        );
        if (breakdown.bucket(_selectedBucketKey) == null) {
          _selectedBucketKey = null;
        }
      });
    } catch (error) {
      if (!mounted || request != _detailRequest) return;
      // Antes un error se veía como «No hay transacciones»: un período vacío
      // y uno que no cargó no pueden verse igual.
      debugPrint('Accounting dashboard detail load failed: $error');
      setState(() {
        _detailItems = null;
        _isLoadingDetails = false;
        _detailFailed = true;
      });
    }
  }

  Future<void> _openDetailPeriodPicker(BuildContext anchorContext) async {
    final currentRange = _detailRange;
    final today = DateUtils.dateOnly(DateTime.now());
    // El detalle no depende del rango del gráfico: se puede mirar cualquier
    // día de los últimos tres años, nunca uno futuro.
    final firstDate = DateTime(today.year - 3, 1, 1);
    final pickedRange = await showVbDateRangePicker(
      anchorContext: anchorContext,
      initialRange: currentRange,
      firstDate: firstDate,
      lastDate: today,
      today: today,
      presets: vbReportDateRangePresets(today),
    );

    if (pickedRange == null || !mounted) return;
    await _changeDetailRange(pickedRange);
  }

  void _stepDetailRange(int direction) {
    final next = periodDetailStep(_detailRange, direction, DateTime.now());
    if (next == null) return;
    _changeDetailRange(next);
  }

  void _setDetailViewMode(PeriodDetailMode mode) {
    setState(() {
      _detailViewMode = mode;
      _expandedDays = const {};
      _clearInlineInvoiceDetailState();
    });
  }

  void _setBucketFilter(String? key) {
    setState(() {
      _selectedBucketKey = key;
      _clearInlineInvoiceDetailState();
    });
  }

  void _toggleDay(DateTime day) {
    setState(() {
      final next = {..._expandedDays};
      if (!next.remove(day)) next.add(day);
      _expandedDays = next;
      _clearInlineInvoiceDetailState();
    });
  }

  String _detailKeyFor(PeriodDetailItem item) {
    return PeriodDetailView.itemKey(item);
  }

  bool _isInvoiceBackedIncome(PeriodDetailItem item) {
    return item.sourceType == 'sales_invoice' ||
        item.sourceType == 'sales_payment';
  }

  /// «Ver cobro»: un cobro abre su propia ficha, nunca la factura.
  void _openReceivedPayment(PeriodDetailItem item) {
    if (item.sourceType == 'sales_payment') {
      context.push('/sales/payments/${item.id}');
      return;
    }
  }

  /// Tocar un movimiento despliega ahí mismo lo que se vendió: las líneas de
  /// la factura del cobro (o de la venta), con foto, cantidad y precio. Es lo
  /// que responde «¿qué me pagaron?»; la ficha del cobro y la factura quedan
  /// como acciones explícitas del panel.
  Future<void> _openInvoiceDetailInline(PeriodDetailItem item) async {
    final detailKey = _detailKeyFor(item);

    if (_selectedDetailKey == detailKey &&
        (_selectedInvoice != null || _invoiceDetailError != null)) {
      setState(_clearInlineInvoiceDetailState);
      return;
    }

    final databaseService = context.read<DatabaseService>();
    final salesService = context.read<SalesService>();
    final inventoryService = context.read<shared_inventory.InventoryService>();

    setState(() {
      _selectedDetailKey = detailKey;
      _selectedInvoice = null;
      _isLoadingInvoiceDetails = true;
      _invoiceDetailError = null;
      _invoiceProductImagesById = const {};
      _invoiceProductImagesBySku = const {};
    });

    try {
      final invoiceId = await _resolveSalesInvoiceId(item, databaseService);
      if (invoiceId == null || invoiceId.isEmpty) {
        if (!mounted || _selectedDetailKey != detailKey) return;
        setState(() {
          _isLoadingInvoiceDetails = false;
          _invoiceDetailError =
              'No se encontró una factura vinculada a esta transacción.';
        });
        return;
      }

      final invoice = await salesService.fetchInvoice(invoiceId);
      if (invoice == null) {
        if (!mounted || _selectedDetailKey != detailKey) return;
        setState(() {
          _isLoadingInvoiceDetails = false;
          _invoiceDetailError = 'No se pudo cargar la factura vinculada.';
        });
        return;
      }

      final imageMaps = await _loadInvoiceItemImages(
        invoice,
        inventoryService,
      );

      if (!mounted || _selectedDetailKey != detailKey) return;
      setState(() {
        _selectedInvoice = invoice;
        _isLoadingInvoiceDetails = false;
        _invoiceDetailError = null;
        _invoiceProductImagesById = imageMaps.byId;
        _invoiceProductImagesBySku = imageMaps.bySku;
      });
    } catch (_) {
      if (!mounted || _selectedDetailKey != detailKey) return;
      setState(() {
        _isLoadingInvoiceDetails = false;
        _invoiceDetailError = 'No se pudo abrir el detalle de la factura.';
      });
    }
  }

  Future<String?> _resolveSalesInvoiceId(
    PeriodDetailItem item,
    DatabaseService databaseService,
  ) async {
    if (item.sourceType == 'sales_invoice') {
      return item.id;
    }

    if (item.sourceType == 'sales_payment') {
      final payment = await databaseService.selectById(
        'sales_payments',
        item.id,
        selectColumns: 'invoice_id',
      );
      return payment?['invoice_id']?.toString();
    }

    return null;
  }

  Future<({Map<String, String?> byId, Map<String, String?> bySku})>
      _loadInvoiceItemImages(
    Invoice invoice,
    shared_inventory.InventoryService inventoryService,
  ) async {
    final productIds = invoice.items
        .map((item) => item.productId?.trim())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    final productSkus = invoice.items
        .map((item) => item.productSku?.trim())
        .whereType<String>()
        .where((sku) => sku.isNotEmpty)
        .toSet();

    final byId = <String, String?>{};
    final bySku = <String, String?>{};

    if (productIds.isNotEmpty) {
      final products = await inventoryService.getProductsByIds(productIds);
      for (final product in products) {
        byId[product.id] = _bestProductImageUrl(product);
        if (product.sku.trim().isNotEmpty) {
          bySku[product.sku.trim().toLowerCase()] = _bestProductImageUrl(
            product,
          );
        }
      }
    }

    final missingSkus = productSkus
        .where((sku) => !bySku.containsKey(sku.toLowerCase()))
        .toList(growable: false);
    for (final sku in missingSkus) {
      final product = await inventoryService.getProductBySku(sku);
      if (product != null) {
        bySku[sku.toLowerCase()] = _bestProductImageUrl(product);
      }
    }

    return (byId: byId, bySku: bySku);
  }

  String? _bestProductImageUrl(shared_product.Product product) {
    final optimized = product.imageUrlOptimized?.trim();
    if (optimized != null && optimized.isNotEmpty) return optimized;

    final primary = product.imageUrl?.trim();
    if (primary != null && primary.isNotEmpty) return primary;

    for (final imageUrl in product.imageUrls) {
      final trimmed = imageUrl.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }

    return null;
  }

  void _clearInlineInvoiceDetail() {
    setState(_clearInlineInvoiceDetailState);
  }

  void _clearInlineInvoiceDetailState() {
    _selectedDetailKey = null;
    _selectedInvoice = null;
    _isLoadingInvoiceDetails = false;
    _invoiceDetailError = null;
    _invoiceProductImagesById = const {};
    _invoiceProductImagesBySku = const {};
  }
}

/// Lo que se vendió en un cobro o una venta, desplegado bajo su fila: las
/// líneas de la factura con foto, cantidad y precio, y los totales. En un cobro
/// dice además cuánto de la factura cubre ese cobro.
class _InlineInvoiceDetailPanel extends StatelessWidget {
  final Invoice invoice;
  final double? paymentAmount;
  final Map<String, String?> productImagesById;
  final Map<String, String?> productImagesBySku;
  final BoxDecoration decoration;
  final VoidCallback onClose;
  final VoidCallback? onOpenPayment;
  final VoidCallback onOpenInvoice;

  const _InlineInvoiceDetailPanel({
    required this.invoice,
    required this.paymentAmount,
    required this.productImagesById,
    required this.productImagesBySku,
    required this.decoration,
    required this.onClose,
    required this.onOpenPayment,
    required this.onOpenInvoice,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final payment = paymentAmount;
    final coversAll = payment != null && (payment - invoice.total).abs() < 1;

    return Container(
      margin: const EdgeInsets.fromLTRB(54, 2, 8, 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoice.invoiceNumber.isEmpty
                          ? 'Factura'
                          : 'Factura ${invoice.invoiceNumber}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if ((invoice.customerName ?? '').trim().isNotEmpty)
                          invoice.customerName!.trim(),
                        _compactSpanishWeekdayDate(invoice.date),
                        _invoiceStatusLabel(invoice.status),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: roles.neutral.accent,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Cerrar detalle',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (invoice.items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Esta factura no tiene líneas registradas.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: roles.neutral.accent,
                ),
              ),
            )
          else
            for (var i = 0; i < invoice.items.length; i++) ...[
              if (i > 0) Divider(height: 10, color: roles.hairline),
              _InvoiceItemDetailRow(
                item: invoice.items[i],
                imageUrl: _imageUrlForItem(invoice.items[i]),
              ),
            ],
          const SizedBox(height: 10),
          Divider(height: 1, color: roles.hairline),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final totals = ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _InvoiceTotalLine(
                      label: 'Neto',
                      amount: invoice.subtotal,
                    ),
                    if (invoice.ivaAmount > 0)
                      _InvoiceTotalLine(
                        label: 'IVA',
                        amount: invoice.ivaAmount,
                      ),
                    _InvoiceTotalLine(
                      label: 'Total factura',
                      amount: invoice.total,
                      isStrong: true,
                    ),
                    if (payment != null && !coversAll)
                      _InvoiceTotalLine(
                        label: 'Este cobro',
                        amount: payment,
                        isStrong: true,
                      ),
                    if (invoice.balance > 0)
                      _InvoiceTotalLine(
                        label: 'Saldo por cobrar',
                        amount: invoice.balance,
                        color: roles.warning.accent,
                        isStrong: true,
                      ),
                  ],
                ),
              );
              final actions = Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (onOpenPayment != null)
                    VbButton(
                      label: 'Ver cobro',
                      icon: Icons.receipt_outlined,
                      variant: VbButtonVariant.secondary,
                      onPressed: onOpenPayment,
                    ),
                  VbButton(
                    label: 'Ver factura',
                    icon: Icons.open_in_new_rounded,
                    variant: VbButtonVariant.text,
                    onPressed: onOpenInvoice,
                  ),
                ],
              );
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(alignment: Alignment.centerRight, child: totals),
                    const SizedBox(height: 10),
                    actions,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: actions),
                  const SizedBox(width: 16),
                  totals,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String? _imageUrlForItem(InvoiceItem item) {
    final productId = item.productId?.trim();
    if (productId != null && productId.isNotEmpty) {
      final imageUrl = productImagesById[productId]?.trim();
      if (imageUrl != null && imageUrl.isNotEmpty) return imageUrl;
    }

    final sku = item.productSku?.trim().toLowerCase();
    if (sku != null && sku.isNotEmpty) {
      final imageUrl = productImagesBySku[sku]?.trim();
      if (imageUrl != null && imageUrl.isNotEmpty) return imageUrl;
    }

    return null;
  }

  String _invoiceStatusLabel(InvoiceStatus status) {
    switch (status) {
      case InvoiceStatus.draft:
        return 'Borrador';
      case InvoiceStatus.sent:
        return 'Enviada';
      case InvoiceStatus.confirmed:
        return 'Confirmada';
      case InvoiceStatus.paid:
        return 'Pagada';
      case InvoiceStatus.overdue:
        return 'Vencida';
      case InvoiceStatus.cancelled:
        return 'Anulada';
    }
  }
}

class _InvoiceItemDetailRow extends StatelessWidget {
  final InvoiceItem item;
  final String? imageUrl;

  const _InvoiceItemDetailRow({
    required this.item,
    required this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final title = (item.productName ?? '').trim().isNotEmpty
        ? item.productName!.trim()
        : ((item.description ?? '').trim().isNotEmpty
            ? item.description!.trim()
            : 'Línea sin nombre');
    final subtitleParts = <String>[
      '${_formatQuantity(item.quantity)} × '
          '${VbMoneyText.formatClp(item.unitPrice)}',
      item.isService ? 'Servicio' : 'Producto',
      if ((item.productSku ?? '').trim().isNotEmpty) item.productSku!.trim(),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 40,
              height: 40,
              color: theme.colorScheme.surfaceContainerHigh,
              child: imageUrl == null || imageUrl!.isEmpty
                  ? Icon(
                      item.isService
                          ? Icons.handyman_outlined
                          : Icons.inventory_2_outlined,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    )
                  : ImageService.buildProductImage(
                      imageUrl: imageUrl,
                      size: 40,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: roles.neutral.accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          VbMoneyText(item.lineTotal),
        ],
      ),
    );
  }

  String _formatQuantity(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2);
  }
}

class _InvoiceTotalLine extends StatelessWidget {
  final String label;
  final double amount;
  final bool isStrong;
  final Color? color;

  const _InvoiceTotalLine({
    required this.label,
    required this.amount,
    this.isStrong = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      fontWeight: isStrong ? FontWeight.w700 : FontWeight.w500,
      color: color ??
          (isStrong ? theme.colorScheme.onSurface : roles.neutral.accent),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          if (color == null)
            VbMoneyText(amount)
          else
            Text(
              VbMoneyText.formatClp(amount),
              style: labelStyle?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

String _compactSpanishWeekdayDate(DateTime date) {
  final weekday = DateFormat('EEE', 'es_CL').format(date).replaceAll('.', '');
  final day = DateFormat('d', 'es_CL').format(date);
  final monthRaw = DateFormat('MMM', 'es_CL').format(date).replaceAll('.', '');
  final month = monthRaw.isEmpty
      ? monthRaw
      : '${monthRaw[0].toUpperCase()}${monthRaw.substring(1)}';

  return '$weekday $day $month';
}
