import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import 'catalog_hide_band.dart';
import 'catalog_ui_parts.dart';
import 'catalog_web_controller.dart';
import 'catalog_web_models.dart';

/// «Ocultos» as «Ocultos con stock» (canvas approved 2026-12-11): what is
/// off the web with stock, since when, why, how often Google still shows
/// its page and its last sale, with the count in the same row. «Corregir y
/// mostrar» applies the count (adjustment and journal entry) and puts it
/// back on sale: agotado, a pedido or with its real stock, and in Google.
class CatalogHiddenView extends StatefulWidget {
  const CatalogHiddenView({
    super.key,
    required this.controller,
    required this.rows,
    required this.selected,
    required this.openId,
    required this.onToggle,
    required this.onOpen,
  });

  final CatalogWebController controller;

  /// The hidden goods that match the search.
  final List<CatalogWebItem> rows;
  final Set<String> selected;
  final String? openId;
  final ValueChanged<String> onToggle;
  final ValueChanged<CatalogWebItem> onOpen;

  @override
  State<CatalogHiddenView> createState() => _CatalogHiddenViewState();
}

/// The «Motivo» filter: none picked, a reason, or «Sin motivo».
enum _ReasonFilter { none, stockWrong, notForWeb }

class _CatalogHiddenViewState extends State<CatalogHiddenView> {
  bool _withStock = true;
  String? _batch;
  _ReasonFilter? _reason;
  final Map<String, int> _counts = {};
  String? _expanded;
  final Set<String> _working = {};

  static const _others = 'otros';

  @override
  void initState() {
    super.initState();
    if (widget.controller.hiddenDetails == null) {
      widget.controller.loadHiddenDetails();
    }
  }

  CatalogHiddenDetail? _detail(CatalogWebItem item) =>
      widget.controller.hiddenDetail(item.id);

  static String _dayKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// The days a batch was hidden: the ones with five or more, up to four,
  /// in date order; the rest are «Otros».
  List<(String, DateTime, int)> _batches(List<CatalogWebItem> rows) {
    final byDay = <String, (DateTime, int)>{};
    for (final item in rows) {
      final since = _detail(item)?.hiddenSince;
      if (since == null) continue;
      final key = _dayKey(since);
      final current = byDay[key];
      byDay[key] = (since, (current?.$2 ?? 0) + 1);
    }
    final big = byDay.entries.where((entry) => entry.value.$2 >= 5).toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final kept = big.take(4).toList()
      ..sort((a, b) => a.value.$1.compareTo(b.value.$1));
    return [
      for (final entry in kept) (entry.key, entry.value.$1, entry.value.$2)
    ];
  }

  bool _inBatch(CatalogWebItem item, Set<String> batchKeys) {
    if (_batch == null) return true;
    final since = _detail(item)?.hiddenSince;
    final key = since == null ? null : _dayKey(since);
    if (_batch == _others) return key == null || !batchKeys.contains(key);
    return key == _batch;
  }

  bool _hasReason(CatalogWebItem item, _ReasonFilter? filter) {
    if (filter == null) return true;
    final reason = _detail(item)?.reason;
    return switch (filter) {
      _ReasonFilter.none => reason == null,
      _ReasonFilter.stockWrong => reason == CatalogHiddenReason.stockWrong,
      _ReasonFilter.notForWeb => reason == CatalogHiddenReason.notForWeb,
    };
  }

  Future<void> _correct(CatalogWebItem item) async {
    final count = _counts[item.id];
    if (count == null || _working.contains(item.id)) return;
    setState(() => _working.add(item.id));
    try {
      final result = await widget.controller.correctStock([
        CatalogStockCount(productId: item.id, seen: item.stock, count: count),
      ], show: true);
      if (!mounted) return;
      setState(() {
        if (result.moved.isEmpty) _counts.remove(item.id);
        if (_expanded == item.id) _expanded = null;
      });
      showCatalogMessage(context, result.describe());
    } catch (error) {
      if (mounted) showCatalogMessage(context, catalogErrorMessage(error));
    } finally {
      if (mounted) setState(() => _working.remove(item.id));
    }
  }

  Future<void> _action(CatalogWebItem item, String action) async {
    if (action == 'open') return widget.onOpen(item);
    setState(() => _working.add(item.id));
    try {
      final controller = widget.controller;
      final message = switch (action) {
        'sell' =>
          (await controller.setWebSale([item.id], on: true)).describe(on: true),
        'stock_wrong' => (await controller.setWebSale([item.id],
                on: false, reason: CatalogHiddenReason.stockWrong))
            .describe(on: false),
        _ => (await controller.setWebSale([item.id],
                on: false, reason: CatalogHiddenReason.notForWeb))
            .describe(on: false),
      };
      if (mounted) showCatalogMessage(context, message);
    } catch (error) {
      if (mounted) showCatalogMessage(context, catalogErrorMessage(error));
    } finally {
      if (mounted) setState(() => _working.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 900;
        final withStock = [
          for (final item in widget.rows)
            if (item.stock > 0) item,
        ];
        final withoutStock = [
          for (final item in widget.rows)
            if (item.stock <= 0) item,
        ];
        final scope = _withStock ? withStock : withoutStock;
        final batches = _batches(scope);
        final batchKeys = {for (final batch in batches) batch.$1};
        final reasonScope = [
          for (final item in scope)
            if (_inBatch(item, batchKeys)) item,
        ];
        final rows = [
          for (final item in reasonScope)
            if (_hasReason(item, _reason)) item,
        ]..sort((a, b) {
            final byGoogle = (_detail(b)?.googleImpressions21d ?? 0)
                .compareTo(_detail(a)?.googleImpressions21d ?? 0);
            if (byGoogle != 0) return byGoogle;
            return (b.stock * b.webPrice).compareTo(a.stock * a.webPrice);
          });
        final batchScope = [
          for (final item in scope)
            if (_hasReason(item, _reason)) item,
        ];
        final pad = EdgeInsets.symmetric(horizontal: compact ? 12 : 20);
        final header = _Heading(
          withStock: _withStock,
          rows: rows,
          inGoogle: rows
              .where((item) => (_detail(item)?.googleImpressions21d ?? 0) > 0)
              .length,
          detailsReady: widget.controller.hiddenDetails != null,
          compact: compact,
        );
        final filters = _Filters(
          compact: compact,
          groups: [
            _FilterGroup('Stock', [
              _Chip(
                  'Con stock ${withStock.length}',
                  _withStock,
                  () => setState(() {
                        _withStock = true;
                        _batch = null;
                      })),
              _Chip(
                  'Sin stock ${withoutStock.length}',
                  !_withStock,
                  () => setState(() {
                        _withStock = false;
                        _batch = null;
                      })),
            ]),
            if (batches.isNotEmpty)
              _FilterGroup('Ocultado', [
                for (final (key, day, _) in batches)
                  _Chip(
                    '${catalogShortDate(day)} ${batchScope.where((item) => _detail(item)?.hiddenSince != null && _dayKey(_detail(item)!.hiddenSince!) == key).length}',
                    _batch == key,
                    () => setState(() => _batch = _batch == key ? null : key),
                  ),
                _Chip(
                  'Otros ${batchScope.where((item) {
                    final since = _detail(item)?.hiddenSince;
                    return since == null || !batchKeys.contains(_dayKey(since));
                  }).length}',
                  _batch == _others,
                  () => setState(
                      () => _batch = _batch == _others ? null : _others),
                ),
              ]),
            _FilterGroup('Motivo', [
              for (final (filter, label) in const [
                (_ReasonFilter.none, 'Sin motivo'),
                (_ReasonFilter.stockWrong, 'Stock mal contado'),
                (_ReasonFilter.notForWeb, 'No se vende en la web'),
              ])
                _Chip(
                  '$label ${reasonScope.where((item) => _hasReason(item, filter)).length}',
                  _reason == filter,
                  () => setState(
                      () => _reason = _reason == filter ? null : filter),
                ),
            ]),
          ],
        );
        final error = widget.controller.hiddenDetailsError;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: pad.copyWith(top: 6), child: header),
            const SizedBox(height: 12),
            filters,
            if (error != null)
              Padding(
                padding: pad.copyWith(top: 8),
                child: Text(
                  'Google, fecha y última venta sin leer · ${catalogErrorMessage(error)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: VinabikeThemeRoles.of(context).warning.accent,
                      ),
                ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: rows.isEmpty
                  ? const CatalogEmpty(
                      title: 'Nada por aquí',
                      body: 'Ningún producto oculto con estos filtros.',
                    )
                  : compact
                      ? _CompactList(
                          rows: rows,
                          detail: _detail,
                          counts: _counts,
                          expanded: _expanded,
                          working: _working,
                          selected: widget.selected,
                          onExpand: (item) => setState(() => _expanded =
                              _expanded == item.id ? null : item.id),
                          onCount: (item, value) =>
                              setState(() => _counts[item.id] = value),
                          onCorrect: _correct,
                          onToggle: widget.onToggle,
                          onOpen: widget.onOpen,
                        )
                      : _Table(
                          rows: rows,
                          detail: _detail,
                          counts: _counts,
                          working: _working,
                          selected: widget.selected,
                          openId: widget.openId,
                          onCount: (item, value) => setState(() {
                            if (value == null) {
                              _counts.remove(item.id);
                            } else {
                              _counts[item.id] = value;
                            }
                          }),
                          onCorrect: _correct,
                          onAction: _action,
                          onToggle: widget.onToggle,
                          onOpen: widget.onOpen,
                        ),
            ),
          ],
        );
      }),
    );
  }
}

String _signed(int delta) => delta > 0 ? '+$delta' : '−${-delta}';

/// What «Corregir y mostrar» does with [count] over [stock].
String _showOutcome(int stock, int count) {
  final delta = count - stock;
  if (delta == 0) return 'Sin diferencia · vuelve a la venta';
  final after = count == 0 ? 'Queda Agotado' : 'Queda con $count';
  return '${_signed(delta)} · Regularización por conteo · $after';
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.withStock,
    required this.rows,
    required this.inGoogle,
    required this.detailsReady,
    required this.compact,
  });

  final bool withStock;
  final List<CatalogWebItem> rows;
  final int inGoogle;
  final bool detailsReady;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final units = rows.fold<int>(0, (sum, item) => sum + item.stock);
    final value =
        rows.fold<double>(0, (sum, item) => sum + item.stock * item.webPrice);
    final figures = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 18,
      runSpacing: 4,
      children: [
        Text(
          withStock ? 'Ocultos con stock' : 'Ocultos sin stock',
          style: (compact
                  ? theme.textTheme.titleLarge
                  : theme.textTheme.headlineSmall)
              ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        Text(
          withStock
              ? '${rows.length} ${rows.length == 1 ? 'producto' : 'productos'} · $units u · ${catalogMoney(value)}'
              : '${rows.length} ${rows.length == 1 ? 'producto' : 'productos'}',
          style: figures,
        ),
        if (detailsReady) Text('$inGoogle en Google · 21 días', style: figures),
      ],
    );
  }
}

class _FilterGroup {
  const _FilterGroup(this.label, this.chips);

  final String label;
  final List<_Chip> chips;
}

class _Chip {
  const _Chip(this.label, this.selected, this.onTap);

  final String label;
  final bool selected;
  final VoidCallback onTap;
}

class _Filters extends StatelessWidget {
  const _Filters({required this.groups, required this.compact});

  final List<_FilterGroup> groups;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget chip(_Chip chip) => Semantics(
          button: true,
          selected: chip.selected,
          label: chip.label,
          onTap: chip.onTap,
          excludeSemantics: true,
          child: Material(
            color: chip.selected ? scheme.onSurface : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: chip.selected
                  ? BorderSide.none
                  : BorderSide(color: scheme.outlineVariant),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: chip.onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: compact ? 40 : 34),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      chip.label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: chip.selected
                            ? scheme.surface
                            : scheme.onSurfaceVariant,
                        fontWeight:
                            chip.selected ? FontWeight.w800 : FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    final children = [
      for (final group in groups)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CatalogBandLabel(group.label),
            const SizedBox(width: 8),
            for (final c in group.chips) ...[chip(c), const SizedBox(width: 6)],
          ],
        ),
    ];
    if (compact) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final child in children) ...[child, const SizedBox(width: 16)],
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(spacing: 22, runSpacing: 10, children: children),
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({
    required this.rows,
    required this.detail,
    required this.counts,
    required this.working,
    required this.selected,
    required this.openId,
    required this.onCount,
    required this.onCorrect,
    required this.onAction,
    required this.onToggle,
    required this.onOpen,
  });

  final List<CatalogWebItem> rows;
  final CatalogHiddenDetail? Function(CatalogWebItem) detail;
  final Map<String, int> counts;
  final Set<String> working;
  final Set<String> selected;
  final String? openId;
  final void Function(CatalogWebItem, int?) onCount;
  final ValueChanged<CatalogWebItem> onCorrect;
  final void Function(CatalogWebItem, String) onAction;
  final ValueChanged<String> onToggle;
  final ValueChanged<CatalogWebItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final head = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.9,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
            child: Row(children: [
              const SizedBox(width: 44),
              Expanded(flex: 36, child: Text('PRODUCTO', style: head)),
              _Cell(5, Text('STOCK', style: head, textAlign: TextAlign.right)),
              _Cell(8, Text('VALOR', style: head, textAlign: TextAlign.right)),
              _Cell(7, Text('OCULTADO', style: head)),
              _Cell(10, Text('GOOGLE · 21 D', style: head)),
              _Cell(8, Text('ÚLTIMA VENTA', style: head)),
              _Cell(22, Text('CONTEO', style: head)),
            ]),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: ListView.separated(
              itemCount: rows.length + 1,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: scheme.outlineVariant),
              itemBuilder: (context, index) {
                if (index == rows.length) {
                  return Padding(
                    padding: const EdgeInsets.all(14),
                    child: Center(
                      child: Text(
                        '${rows.length} ${rows.length == 1 ? 'producto' : 'productos'} · más vistos en Google primero',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  );
                }
                final item = rows[index];
                return _TableRow(
                  item: item,
                  detail: detail(item),
                  count: counts[item.id],
                  working: working.contains(item.id),
                  selected: selected.contains(item.id),
                  open: openId == item.id,
                  onCount: (value) => onCount(item, value),
                  onCorrect: () => onCorrect(item),
                  onAction: (action) => onAction(item, action),
                  onToggle: () => onToggle(item.id),
                  onOpen: () => onOpen(item),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.flex, this.child);

  final int flex;
  final Widget child;

  @override
  Widget build(BuildContext context) => Expanded(
        flex: flex,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: child,
        ),
      );
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.item,
    required this.detail,
    required this.count,
    required this.working,
    required this.selected,
    required this.open,
    required this.onCount,
    required this.onCorrect,
    required this.onAction,
    required this.onToggle,
    required this.onOpen,
  });

  final CatalogWebItem item;
  final CatalogHiddenDetail? detail;
  final int? count;
  final bool working;
  final bool selected;
  final bool open;
  final ValueChanged<int?> onCount;
  final VoidCallback onCorrect;
  final ValueChanged<String> onAction;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final numbers = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final edited = count != null;
    final since = detail?.hiddenSince;
    final impressions = detail?.googleImpressions21d ?? 0;
    final clicks = detail?.googleClicks21d ?? 0;
    final lastSale = detail?.lastSaleAt;
    return Material(
      color: edited || open ? scheme.surfaceContainerHigh : Colors.transparent,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: Checkbox(
                  value: selected,
                  onChanged: (_) => onToggle(),
                  semanticLabel: 'Seleccionar ${item.displayName}',
                ),
              ),
              Expanded(
                flex: 36,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CatalogThumb(item: item, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.displayName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (item.sku.isNotEmpty) item.sku,
                              item.categoryName ?? 'Sin categoría',
                              if (detail?.reason != null) detail!.reason!.label,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _Cell(
                  5,
                  Text('${item.stock}',
                      textAlign: TextAlign.right, style: numbers)),
              _Cell(
                  8,
                  Text(catalogMoney(item.stock * item.webPrice),
                      textAlign: TextAlign.right,
                      style: numbers?.copyWith(fontWeight: FontWeight.w700))),
              _Cell(
                7,
                since == null
                    ? Text('—', style: muted)
                    : Tooltip(
                        message: detail!.hiddenSinceExact
                            ? 'Ocultado'
                            : 'Último cambio',
                        child: Text(catalogShortDate(since), style: muted),
                      ),
              ),
              _Cell(
                10,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '$impressions ${impressions == 1 ? 'vista' : 'vistas'}',
                        style: numbers),
                    Text('$clicks ${clicks == 1 ? 'clic' : 'clics'}',
                        style: muted),
                  ],
                ),
              ),
              _Cell(
                8,
                Text(
                  lastSale == null ? 'Sin ventas' : catalogShortDate(lastSale),
                  style: lastSale == null
                      ? muted
                      : muted?.copyWith(
                          color: scheme.onSurface,
                        ),
                ),
              ),
              _Cell(
                22,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _CountField(
                          value: count,
                          hint: '${item.stock}',
                          edited: edited,
                          label: 'Conteo de ${item.sku}',
                          enabled: !working,
                          onChanged: onCount,
                        ),
                        if (edited)
                          VbButton(
                            label: 'Corregir y mostrar',
                            density: VbDensity.comfortable,
                            busy: working,
                            onPressed: onCorrect,
                          )
                        else
                          _RowMenu(
                            enabled: !working,
                            onSelected: onAction,
                          ),
                      ],
                    ),
                    if (edited) ...[
                      const SizedBox(height: 6),
                      Text(_showOutcome(item.stock, count!), style: muted),
                    ],
                    if (working && !edited)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Guardando…',
                            style: muted?.copyWith(color: roles.info.accent)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The count of one row: empty shows the system stock; a number typed
/// shows «Corregir y mostrar».
class _CountField extends StatefulWidget {
  const _CountField({
    required this.value,
    required this.hint,
    required this.edited,
    required this.label,
    required this.enabled,
    required this.onChanged,
  });

  final int? value;
  final String hint;
  final bool edited;
  final String label;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  State<_CountField> createState() => _CountFieldState();
}

class _CountFieldState extends State<_CountField> {
  late final _text =
      TextEditingController(text: widget.value?.toString() ?? '');

  @override
  void didUpdateWidget(_CountField old) {
    super.didUpdateWidget(old);
    if (widget.value != int.tryParse(_text.text)) {
      _text.text = widget.value?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: widget.edited
          ? BorderSide(color: scheme.primary, width: 1.5)
          : BorderSide(color: scheme.outlineVariant),
    );
    return Semantics(
      label: widget.label,
      textField: true,
      child: SizedBox(
        width: 68,
        height: 38,
        child: TextField(
          controller: _text,
          enabled: widget.enabled,
          textAlign: TextAlign.right,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(5),
          ],
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.hint,
            filled: true,
            fillColor: scheme.surfaceContainerHigh,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: border,
            enabledBorder: border,
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: scheme.primary, width: 2),
            ),
          ),
          onChanged: (text) => widget.onChanged(int.tryParse(text)),
        ),
      ),
    );
  }
}

class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.enabled, required this.onSelected});

  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'Más acciones',
      enabled: enabled,
      onSelected: onSelected,
      itemBuilder: (context) => const [
        PopupMenuItem(value: 'sell', child: Text('Vender en la web')),
        PopupMenuItem(value: 'open', child: Text('Abrir ficha')),
        PopupMenuDivider(),
        PopupMenuItem(
            value: 'stock_wrong', child: Text('Motivo: Stock mal contado')),
        PopupMenuItem(
            value: 'not_for_web', child: Text('Motivo: No se vende en la web')),
      ],
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant),
        ),
        alignment: Alignment.center,
        child: Icon(Icons.more_horiz, size: 18, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _CompactList extends StatelessWidget {
  const _CompactList({
    required this.rows,
    required this.detail,
    required this.counts,
    required this.expanded,
    required this.working,
    required this.selected,
    required this.onExpand,
    required this.onCount,
    required this.onCorrect,
    required this.onToggle,
    required this.onOpen,
  });

  final List<CatalogWebItem> rows;
  final CatalogHiddenDetail? Function(CatalogWebItem) detail;
  final Map<String, int> counts;
  final String? expanded;
  final Set<String> working;
  final Set<String> selected;
  final ValueChanged<CatalogWebItem> onExpand;
  final void Function(CatalogWebItem, int) onCount;
  final ValueChanged<CatalogWebItem> onCorrect;
  final ValueChanged<String> onToggle;
  final ValueChanged<CatalogWebItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final item = rows[index];
        final info = detail(item);
        final open = expanded == item.id;
        final count = counts[item.id] ?? 0;
        final impressions = info?.googleImpressions21d ?? 0;
        final since = info?.hiddenSince;
        final muted = theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        );
        return Material(
          color: open
              ? scheme.surfaceContainerHigh
              : selected.contains(item.id)
                  ? roles.selectionContainer
                  : scheme.surface,
          child: InkWell(
            onTap: () => onExpand(item),
            onLongPress: () => onToggle(item.id),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: roles.hairline)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CatalogThumb(item: item, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700, height: 1.3)),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (item.sku.isNotEmpty) item.sku,
                            item.categoryName ?? 'Sin categoría',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted,
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: '${item.stock} u',
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            TextSpan(
                              text: [
                                '',
                                catalogMoney(item.stock * item.webPrice),
                                '$impressions ${impressions == 1 ? 'vista' : 'vistas'}',
                                if (since != null) catalogShortDate(since),
                              ].join(' · '),
                            ),
                          ]),
                          style: muted?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (open) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              CatalogCountStepper(
                                value: count,
                                edited: true,
                                height: 48,
                                semanticLabel:
                                    'Conteo real de ${item.displayName}',
                                onChanged: working.contains(item.id)
                                    ? null
                                    : (value) => onCount(item, value),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: VbButton(
                                  label: 'Corregir y mostrar',
                                  density: VbDensity.touch,
                                  expand: true,
                                  busy: working.contains(item.id),
                                  onPressed: () {
                                    onCount(item, count);
                                    onCorrect(item);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(_showOutcome(item.stock, count), style: muted),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: VbButton(
                              label: 'Abrir ficha',
                              variant: VbButtonVariant.text,
                              density: VbDensity.touch,
                              onPressed: () => onOpen(item),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!open)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, top: 14),
                      child: Icon(Icons.chevron_right,
                          color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
