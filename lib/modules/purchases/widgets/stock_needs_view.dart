import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../../../shared/guides/app_guide.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/models/cash_ahead_copy.dart';
import '../../accounting/models/purchase_month.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../inventory/services/inventory_service.dart';
import '../models/part_grade.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import '../services/stock_needs_controller.dart';
import 'stock_cart_add.dart';
import 'stock_count_form.dart';
import 'stock_events.dart';
import 'stock_forecast_view.dart';
import 'stock_need_row.dart';
import 'stock_order_actions.dart';
import 'stock_order_panel.dart';

/// Lo que no puede faltar: la lista por necesidad y el pedido que sale de ella.
/// Es la misma en la página de Compras y en la barra derecha; sólo cambia el
/// ancho.
class StockNeedsView extends StatefulWidget {
  const StockNeedsView({
    super.key,
    required this.controller,
    required this.search,
    this.cashService,
    this.showsTitle = true,
    this.showsSearch = true,
    this.clock = DateTime.now,
  });

  final StockNeedsController controller;
  final CashAheadService? cashService;

  /// De quien lo muestra: en el teléfono la búsqueda vive en la barra de
  /// arriba de la app.
  final TextEditingController search;
  final bool showsTitle;
  final bool showsSearch;
  final DateTime Function() clock;

  static const String title = 'Lo que no puede faltar';
  static const String searchHint = 'Cámara, cadena, marca…';

  @override
  State<StockNeedsView> createState() => _StockNeedsViewState();
}

class _StockNeedsViewState extends State<StockNeedsView>
    with WidgetsBindingObserver, StockOrderActions
    implements StockNeedActions {
  /// Desde este ancho caben la lista y el pedido lado a lado.
  static const double _sideBySide = 1120;
  static const double _panelWidth = 384;

  StockNeedsController get _controller => widget.controller;

  @override
  StockNeedsController get stockNeeds => widget.controller;

  late RowSearch _query;
  String? _openKey;

  /// Las partes cerradas que alguien abrió.
  final _open = <StockNeedGroup>{};

  /// En una pantalla angosta, el pedido ocupa la página.
  bool _showsOrder = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_changed);
    _query = RowSearch(widget.search.text);
    widget.search.addListener(_searchChanged);
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_changed);
    widget.search.removeListener(_searchChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_controller.load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _searchChanged() {
    setState(() {
      _query = RowSearch(widget.search.text);
      // Quien busca vuelve a la lista.
      _showsOrder = false;
    });
  }

  // ── Lo que hace cada fila ────────────────────────────────────────────────

  @override
  DateTime get now => widget.clock().toUtc();

  @override
  StockNeedBuy? buyOf(StockNeed need) => _controller.buyOf(need);

  @override
  int quantityOf(StockNeed need) => _controller.quantityOf(need);

  @override
  bool isBusy(StockNeed need) => _controller.isBusy(need.key);

  @override
  bool hasNoTax(String? supplierId) =>
      supplierId != null && _controller.supplier(supplierId)?.noTax == true;

  @override
  void toggleOrder(StockNeed need) => _controller.toggle(need);

  @override
  void setQuantity(StockNeed need, int quantity) =>
      _controller.setQuantity(need, quantity);

  @override
  void pick(StockNeed need, StockNeedProduct product) =>
      _controller.pick(need, product);

  @override
  Future<void> check(StockNeed need, StockSeen seen) async =>
      _tellIfFailed(await _controller.check(need, seen));

  @override
  Future<void> decide(
    StockNeed need, {
    StockRhythm? rhythm,
    int? minUnits,
  }) async =>
      _tellIfFailed(await _controller.decide(
        need,
        rhythm: rhythm,
        minUnits: minUnits,
      ));

  @override
  Future<void> cancelAsk(StockNeed need, StockAsk ask) async =>
      _tellIfFailed(await _controller.cancelAsks(need.key, [ask.id]));

  @override
  void openLate(StockLateOrder order) =>
      unawaited(_push('/purchases/box/${order.id}'));

  /// Se cierra el pedido entero, no sólo lo de esta fila: el aviso lo nombra.
  @override
  Future<void> closeLate(StockNeed need, StockLateOrder order) async {
    final error = await _controller.closeOrder(need.key, order.id);
    if (error != null) return _tellIfFailed(error);
    stockToast(
      ['Pedido cerrado', if (order.supplier != null) order.supplier!]
          .join(' · '),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async => _tellIfFailed(
            await _controller.closeOrder(need.key, order.id, reopen: true)),
      ),
    );
  }

  @override
  Future<bool> grade(
    StockNeed need,
    StockNeedProduct product, {
    required bool own,
    double? value,
    String? reason,
  }) async {
    final error = await _controller.grade(
      need,
      brandId: product.brandId,
      productId: own ? product.id : null,
      value: value,
      reason: reason,
    );
    _tellIfFailed(error);
    return error == null;
  }

  @override
  Future<PartGradeRecord?> gradeRecord(
    StockNeed need,
    StockNeedProduct product, {
    required bool own,
  }) =>
      _controller.gradeRecord(
        need,
        brandId: own ? null : product.brandId,
        productId: own ? product.id : null,
      );

  @override
  void openProduct(String productId) =>
      unawaited(_push('/inventory/products/$productId/edit'));

  @override
  void count(StockNeedProduct product, BuildContext anchor) {
    final inventory = context.read<InventoryService>();
    unawaited(showVbSurface<void>(
      anchorContext: anchor,
      title: 'Contar',
      minWidth: 280,
      maxWidth: 320,
      builder: (_) => StockCountForm(
        product: product,
        onSave: (counted) async {
          try {
            // La cantidad de recién, no la de la lista: pudo venderse una.
            final fresh = await inventory.getProductById(product.id);
            final stock = fresh?.inventoryQty ?? product.stock;
            final difference = counted - stock;
            if (difference != 0) {
              await inventory.applyStockAdjustment(
                productId: product.id,
                quantity: difference.abs(),
                type: difference > 0 ? 'IN' : 'OUT',
                reasonType: 'count',
                adjustmentOrigin: 'manual_service',
              );
            }
            unawaited(_controller.load());
            return null;
          } catch (error) {
            debugPrint('[StockNeeds] count failed: $error');
            return error;
          }
        },
      ),
    ));
  }

  Future<void> _push(String route) async {
    WorkspaceManager? workspaces;
    try {
      workspaces = context.read<WorkspaceManager>();
    } on ProviderNotFoundException {
      workspaces = null;
    }
    if (workspaces != null) {
      await workspaces.pushActiveWorkspace<void>(route);
    } else {
      await context.push<void>(route);
    }
    if (mounted) unawaited(_controller.load());
  }

  void _tellIfFailed(Object? error) {
    if (error != null) stockToast('No se guardó');
  }

  // ── Página ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_showsOrder,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _showsOrder = false);
        },
        child: _buildBody(context),
      );

  Widget _buildBody(BuildContext context) {
    if (_controller.needs == null) {
      return Center(
        child: _controller.error == null
            ? const BrandedLoading()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 30,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  const Text('No cargó'),
                  const SizedBox(height: 14),
                  VbButton(
                    label: 'Reintentar',
                    variant: VbButtonVariant.secondary,
                    onPressed: () => unawaited(_controller.load()),
                  ),
                ],
              ),
      );
    }
    final roles = VinabikeThemeRoles.of(context);
    final orders = _controller.orders;
    final known = orders.every((o) => o.hasTotal);
    final amount = StockOrder.payableOf(orders);
    return PurchaseBudget(
      service: widget.cashService,
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      amount: amount,
      onOpen: () => unawaited(_push('/accounting/available')),
      clock: widget.clock,
      builder: (context, budget, plan) => LayoutBuilder(
        builder: (context, constraints) {
          // Sólo si todo junto se pasa se marca dónde.
          final over = plan == null || plan.fits(amount) ? null : plan;
          final beside = constraints.maxWidth >= _sideBySide;
          final listWidth = beside
              ? constraints.maxWidth - _panelWidth
              : constraints.maxWidth;
          final panel = StockOrderPanel(
            orders: orders,
            onOpen: openStockCart,
            onAdded: _controller.editInOrder,
            onTake: _controller.take,
            month: plan,
            onChoose: () => chooseStockSupplier(
                context, _controller.suppliers, openStockCart),
            isBusy: (id) => _controller.isBusy(id) || _controller.cartBusy,
            onQuantity: _controller.setQuantity,
            onJob: _controller.toggleJob,
            onWrite: writeStockOrder,
            onOrdered: markStockOrdered,
            buyOf: aliPurchaseOf,
            budget: known && orders.any((o) => o.isNotEmpty) ? budget : null,
          );
          if (!beside && _showsOrder) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showsOrder = false),
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Lista'),
                    ),
                  ),
                ),
                Expanded(child: panel),
              ],
            );
          }
          final events = _controller.forecastEnabled
              ? StockEventsButton(controller: _controller, now: now)
              : null;
          final list = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showsTitle)
                _Header(search: widget.search, events: events)
              else if (widget.showsSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 10),
                  child: Row(children: [
                    Expanded(child: _SearchField(search: widget.search)),
                    const AppGuideButton(AppGuide.purchases, compact: true),
                    if (events != null) events else const SizedBox(width: 12),
                  ]),
                ),
              if (widget.showsTitle || widget.showsSearch)
                Divider(height: 1, thickness: 1, color: roles.hairline),
              if (_controller.isStale)
                _Stale(onRetry: () => unawaited(_controller.load())),
              Expanded(
                  child: _buildList(context,
                      width: listWidth,
                      orders: orders,
                      over: over,
                      // Sin encabezado propio, los eventos van en la primera línea.
                      trailing: widget.showsTitle || widget.showsSearch
                          ? null
                          : events)),
              if (!beside) _OrderBar(orders: orders, onOpen: _openOrder),
            ],
          );
          if (!beside) return list;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: list),
              Container(
                width: _panelWidth,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  border: Border(left: BorderSide(color: roles.hairline)),
                ),
                child: panel,
              ),
            ],
          );
        },
      ),
    );
  }

  void _openOrder() => setState(() => _showsOrder = true);

  Widget _buildList(BuildContext context,
      {required double width,
      required List<StockOrder> orders,
      required PurchaseMonth? over,
      Widget? trailing}) {
    final wide = width >= StockNeedColumns.wide;
    // Todo el pedido comparte una sola caja: la búsqueda filtra después del
    // corte, sin adelantar lo que queda oculto.
    final allGroups = stockGroups(_controller.needs!);
    final missing = allGroups
        .where((entry) => entry.$1 == StockNeedGroup.missing)
        .firstOrNull;
    final cut = _controller.forecastEnabled && over != null && missing != null
        ? StockNeedsController.firstOverBudget(
            orders, missing.$2, (payable) => !over.fits(payable))
        : null;
    final searching = _query.isNotEmpty;
    // Quien busca quiere ver lo que hay, esté donde esté.
    final groups = searching
        ? [
            for (final (group, needs) in allGroups)
              if ([
                for (final need in needs)
                  if (need.matches(_query)) need
              ]
                  case final found when found.isNotEmpty)
                (group, found),
          ]
        : allGroups;
    final children = <Widget>[];
    void addRows(List<StockNeed> needs) {
      for (final need in needs) {
        if (need.key == cut) {
          final tone = VinabikeThemeRoles.of(context).info;
          children.add(Padding(
            padding: EdgeInsets.symmetric(
                horizontal: StockNeedColumns.gutterOf(wide: wide), vertical: 4),
            child: Row(children: [
              Expanded(child: Divider(color: tone.border)),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(purchaseCutLabel(over!),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tone.accent))),
              Expanded(child: Divider(color: tone.border)),
            ]),
          ));
        }
        children.add(StockNeedRow(
          key: ValueKey('stock-need-${need.key}'),
          need: need,
          actions: this,
          forecast: _controller.forecastEnabled && _openKey == need.key
              ? StockForecastView(
                  key: ValueKey(_controller.forecastIdentity(need)),
                  controller: _controller,
                  need: need,
                  now: now,
                )
              : null,
          wide: wide,
          open: _openKey == need.key,
          onToggle: () => setState(
            () => _openKey = _openKey == need.key ? null : need.key,
          ),
        ));
      }
    }

    for (final (index, (group, needs)) in groups.indexed) {
      // Lo que no hay que pedir ni mirar hoy no estorba; si es lo único que
      // hay, se muestra.
      final folds = !searching && group.folds && groups.length > 1;
      final open = !folds || _open.contains(group);
      children.add(_GroupTitle(
        title: group.label,
        count: needs.length,
        note: group.note,
        wide: wide,
        trailing: index == 0 ? trailing : null,
        expanded: folds ? open : null,
        onTap: folds
            ? () => setState(() =>
                _open.contains(group) ? _open.remove(group) : _open.add(group))
            : null,
      ));
      if (open) addRows(needs);
    }
    if (children.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Text(
            searching ? 'Sin resultados' : 'Nada por aquí',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide) const _TableHeader(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _controller.load,
            child: ListView(
              key: PageStorageKey('stock-needs-$searching'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 32),
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

/// El título, los eventos y la búsqueda en una línea.
class _Header extends StatelessWidget {
  const _Header({required this.events, required this.search});

  final Widget? events;
  final TextEditingController search;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: StockNeedColumns.gutter, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  StockNeedsView.title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
            const AppGuideButton(AppGuide.purchases),
            if (events != null) events!,
            const SizedBox(width: 16),
            SizedBox(width: 230, child: _SearchField(search: search)),
          ],
        ),
      );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.search});

  final TextEditingController search;

  @override
  Widget build(BuildContext context) => VbSearchField(
        fieldKey: const ValueKey('stock-needs-search'),
        controller: search,
        hint: StockNeedsView.searchHint,
        onClear: search.clear,
        semanticLabel: 'Buscar',
      );
}

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget cell(String text, double width) => SizedBox(
          width: width,
          child: Text(text, textAlign: TextAlign.right, style: style),
        );
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          StockNeedColumns.gutter,
          12,
          StockNeedColumns.gutter,
          0,
        ),
        child: Row(
          children: [
            const Spacer(),
            cell('Se vende', StockNeedColumns.pace),
            cell('Hay', StockNeedColumns.have),
            cell('Viene', StockNeedColumns.coming),
            SizedBox(
              width: StockNeedColumns.lasts,
              child: Padding(
                padding: const EdgeInsets.only(left: 26),
                child: Text('Alcanza', style: style),
              ),
            ),
            cell('Pedir', StockNeedColumns.order),
          ],
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle({
    required this.title,
    required this.count,
    required this.wide,
    this.note,
    this.trailing,
    this.expanded,
    this.onTap,
  });

  final String title;
  final int count;
  final bool wide;
  final String? note;
  final Widget? trailing;

  /// Nulo si no se abre ni se cierra.
  final bool? expanded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gutter = StockNeedColumns.gutterOf(wide: wide);
    final content = Padding(
      padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              note ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.6, color: scheme.onSurfaceVariant),
            ),
          ),
          if (trailing != null) trailing!,
          if (expanded case final open?)
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
    if (onTap == null) return Semantics(header: true, child: content);
    return Semantics(
      expanded: expanded,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: content,
        ),
      ),
    );
  }
}

/// En una pantalla angosta, el pedido en una línea al pie, con lo que se paga.
class _OrderBar extends StatelessWidget {
  const _OrderBar({required this.orders, required this.onOpen});

  final List<StockOrder> orders;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final filled = orders.where((order) => order.isNotEmpty).length;

    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      filled == 0
                          ? 'Pedido'
                          : orders.every((o) => o.hasTotal)
                              ? jobStepMoney(
                                  StockOrder.payableOf(orders).toDouble())
                              : 'Faltan precios',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      filled == 1 ? '1 proveedor' : '$filled proveedores',
                      style: TextStyle(
                        fontSize: 12.6,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              VbButton(label: 'Ver el pedido', onPressed: onOpen),
            ],
          ),
        ),
      ),
    );
  }
}

/// La lista se quedó con lo que leyó antes.
class _Stale extends StatelessWidget {
  const _Stale({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final warning = VinabikeThemeRoles.of(context).warning;
    return Semantics(
      liveRegion: true,
      child: Container(
        color: warning.container,
        padding: const EdgeInsets.fromLTRB(StockNeedColumns.gutter, 4, 12, 4),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 17, color: warning.onContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'No se actualizó',
                style: TextStyle(fontSize: 13, color: warning.onContainer),
              ),
            ),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.text,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
