import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import 'catalog_hide_band.dart';
import 'catalog_ui_parts.dart';
import 'catalog_web_controller.dart';
import 'catalog_web_models.dart';

/// «Dejar de vender» on a selection that has stock: the same question as
/// the single row, with a count per product that starts at 0 (approved
/// 2026-12-11: «en lote el conteo parte en 0»). Returns the message to show
/// after it worked, or null when it was cancelled.
Future<String?> showCatalogHideBatch(
  BuildContext context, {
  required CatalogWebController controller,
  required List<CatalogWebItem> items,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  final panel = CatalogHideBatchPanel(controller: controller, items: items);
  if (wide) {
    return showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: panel,
        ),
      ),
    );
  }
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) =>
        FractionallySizedBox(heightFactor: 0.95, child: panel),
  );
}

class CatalogHideBatchPanel extends StatefulWidget {
  const CatalogHideBatchPanel({
    super.key,
    required this.controller,
    required this.items,
  });

  final CatalogWebController controller;
  final List<CatalogWebItem> items;

  @override
  State<CatalogHideBatchPanel> createState() => _CatalogHideBatchPanelState();
}

class _CatalogHideBatchPanelState extends State<CatalogHideBatchPanel> {
  CatalogHiddenReason _reason = CatalogHiddenReason.stockWrong;
  late final List<CatalogWebItem> _counted = [
    for (final item in widget.items)
      if (item.kind.sellsGoods && item.stock > 0) item,
  ]..sort((a, b) => (b.stock * b.webPrice).compareTo(a.stock * a.webPrice));
  late final List<CatalogWebItem> _empty = [
    for (final item in widget.items)
      if (!(item.kind.sellsGoods && item.stock > 0)) item,
  ];
  late final Map<String, int> _counts = {
    for (final item in _counted) item.id: 0,
  };
  bool _all = false;
  bool _busy = false;

  int get _units => _counted.fold(0, (sum, item) => sum + item.stock);
  double get _value =>
      _counted.fold(0.0, (sum, item) => sum + item.stock * item.webPrice);

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final message = await action();
      if (mounted) Navigator.of(context).pop(message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      showCatalogMessage(context, catalogErrorMessage(error));
    }
  }

  Future<String> _correct() async {
    final controller = widget.controller;
    final result = await controller.correctStock([
      for (final item in _counted)
        CatalogStockCount(
          productId: item.id,
          seen: item.stock,
          count: _counts[item.id] ?? 0,
        ),
    ]);
    final parts = [result.describe()];
    if (_empty.isNotEmpty) {
      final hidden = await controller.setWebSale(
        _empty.map((item) => item.id),
        on: false,
      );
      parts.add('${hidden.changed} sin stock fuera de la web');
    }
    return parts.where((part) => part.isNotEmpty).join(' · ');
  }

  Future<String> _hide(CatalogHiddenReason reason) async {
    final result = await widget.controller.setWebSale(
      widget.items.map((item) => item.id),
      on: false,
      reason: reason,
    );
    return result.describe(on: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stockWrong = _reason == CatalogHiddenReason.stockWrong;
    final total = widget.items.length;
    final out = _counted.fold<int>(0, (sum, item) {
      final delta = (_counts[item.id] ?? 0) - item.stock;
      return delta < 0 ? sum - delta : sum;
    });
    final gained = _counted.fold<int>(0, (sum, item) {
      final delta = (_counts[item.id] ?? 0) - item.stock;
      return delta > 0 ? sum + delta : sum;
    });
    final soldOut =
        _counted.where((item) => (_counts[item.id] ?? 0) == 0).length;
    final rows = _all ? _counted : _counted.take(6).toList();
    final figures = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final strong = TextStyle(
      color: scheme.onSurface,
      fontWeight: FontWeight.w800,
    );
    return LayoutBuilder(builder: (context, constraints) {
      final narrow = constraints.maxWidth < 560;
      // A dialog is as tall as what it says; on a phone the sheet keeps the
      // buttons at the bottom.
      final scroll = SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            narrow ? 16 : 24, narrow ? 4 : 20, narrow ? 16 : 24, 12),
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
                      const CatalogBandLabel('Dejar de vender en la web'),
                      const SizedBox(height: 6),
                      Text(
                        total == 1 ? '1 seleccionado' : '$total seleccionados',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text.rich(
                        TextSpan(children: [
                          const TextSpan(text: 'Con stock '),
                          TextSpan(text: '${_counted.length}', style: strong),
                          const TextSpan(text: '  ·  '),
                          TextSpan(text: '$_units', style: strong),
                          const TextSpan(text: ' u  ·  Precio de venta '),
                          TextSpan(text: catalogMoney(_value), style: strong),
                        ]),
                        style: figures,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const CatalogBandLabel('Motivo'),
            const SizedBox(height: 8),
            CatalogReasonOptions(
              value: _reason,
              stacked: narrow,
              plural: true,
              onChanged:
                  _busy ? null : (reason) => setState(() => _reason = reason),
            ),
            if (stockWrong) ...[
              const SizedBox(height: 16),
              const CatalogBandLabel('Conteo real'),
              const SizedBox(height: 8),
              _CountTable(
                rows: rows,
                counts: _counts,
                narrow: narrow,
                busy: _busy,
                onChanged: (id, value) => setState(() => _counts[id] = value),
                more: _all ? null : _counted.length - rows.length,
                onShowAll: () => setState(() => _all = true),
              ),
              if (_empty.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '+${_empty.length} sin stock: salen de la web',
                  style: figures,
                ),
              ],
            ],
            const SizedBox(height: 14),
            CatalogBandLegend(rows: [
              if (stockWrong) ...[
                (
                  'Corregir stock',
                  [
                    if (out > 0) '−$out u',
                    if (gained > 0) '+$gained u',
                    'Regularización por conteo',
                    if (soldOut > 0)
                      '$soldOut ${soldOut == 1 ? 'queda Agotado' : 'quedan Agotados'}',
                    'siguen en Google',
                  ].join(' · '),
                ),
                (
                  'Ocultar igual',
                  '$total ${total == 1 ? 'sale' : 'salen'} de Google · quedan en Ocultos con stock',
                ),
              ] else
                (
                  'Ocultar',
                  'Fichas 410 · salen de Google en días',
                ),
            ]),
          ],
        ),
      );
      return Column(
        mainAxisSize: narrow ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (narrow) Expanded(child: scroll) else Flexible(child: scroll),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: EdgeInsets.fromLTRB(
                narrow ? 16 : 24, 12, narrow ? 16 : 24, narrow ? 16 : 20),
            child: CatalogBandActions(
              narrow: narrow,
              busy: _busy,
              primary:
                  stockWrong ? 'Corregir ${_counted.length}' : 'Ocultar $total',
              secondary: stockWrong ? 'Ocultar $total igual' : null,
              onPrimary: () => _run(stockWrong
                  ? _correct
                  : () => _hide(CatalogHiddenReason.notForWeb)),
              onSecondary: () =>
                  _run(() => _hide(CatalogHiddenReason.stockWrong)),
              onCancel: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      );
    });
  }
}

class _CountTable extends StatelessWidget {
  const _CountTable({
    required this.rows,
    required this.counts,
    required this.narrow,
    required this.busy,
    required this.onChanged,
    required this.more,
    required this.onShowAll,
  });

  final List<CatalogWebItem> rows;
  final Map<String, int> counts;
  final bool narrow;
  final bool busy;
  final void Function(String id, int value) onChanged;

  /// How many are not drawn yet; null once all are.
  final int? more;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final head = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.9,
    );
    final numbers = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!narrow)
            Container(
              color: scheme.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Row(
                children: [
                  Expanded(child: Text('PRODUCTO', style: head)),
                  SizedBox(
                      width: 72,
                      child: Text('SISTEMA',
                          style: head, textAlign: TextAlign.right)),
                  const SizedBox(width: 12),
                  SizedBox(width: 140, child: Text('CONTEO', style: head)),
                  SizedBox(
                      width: 64,
                      child: Text('AJUSTE',
                          style: head, textAlign: TextAlign.right)),
                ],
              ),
            ),
          for (final item in rows) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: _CountRow(
                item: item,
                count: counts[item.id] ?? 0,
                narrow: narrow,
                busy: busy,
                numbers: numbers,
                onChanged: (value) => onChanged(item.id, value),
              ),
            ),
          ],
          if (more != null && more! > 0) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$more más',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  VbButton(
                    label: 'Ver los ${rows.length + more!}',
                    variant: VbButtonVariant.text,
                    onPressed: onShowAll,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow({
    required this.item,
    required this.count,
    required this.narrow,
    required this.busy,
    required this.numbers,
    required this.onChanged,
  });

  final CatalogWebItem item;
  final int count;
  final bool narrow;
  final bool busy;
  final TextStyle? numbers;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final delta = count - item.stock;
    final name = Row(
      children: [
        CatalogThumb(item: item, size: 36),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              Text(
                narrow ? '${item.sku} · sistema ${item.stock}' : item.sku,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
    final stepper = CatalogCountStepper(
      value: count,
      height: narrow ? 48 : 36,
      edited: delta != 0,
      semanticLabel: 'Conteo real de ${item.displayName}',
      onChanged: busy ? null : onChanged,
    );
    final adjust = Text(
      delta == 0 ? '0' : (delta > 0 ? '+$delta' : '−${-delta}'),
      textAlign: TextAlign.right,
      style: numbers,
    );
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          name,
          const SizedBox(height: 8),
          Row(
            children: [
              stepper,
              const Spacer(),
              adjust,
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: name),
        SizedBox(
          width: 72,
          child:
              Text('${item.stock}', textAlign: TextAlign.right, style: numbers),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 140,
          child: Align(alignment: Alignment.centerLeft, child: stepper),
        ),
        SizedBox(width: 64, child: adjust),
      ],
    );
  }
}
