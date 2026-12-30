import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/guides/app_guide.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/open_record_scope.dart';
import '../models/purchase_invoice.dart';
import '../models/purchase_reading.dart';
import '../models/supplier_box.dart';
import '../services/purchase_records.dart';
import '../services/purchase_service.dart';
import '../services/supplier_box_service.dart';
import '../widgets/purchase_list_view.dart';
import '../widgets/purchase_panel.dart';
import 'supplier_box_page.dart';

/// Las compras por mes (`/purchases`), rehechas el 2026-12-29: antes, dos títulos,
/// dos «+», cuatro tarjetas de cifras y la factura con botones que no hacían nada.
///
/// En el computador la compra se abre al lado; en el teléfono, en su página.
/// Contrato: docs/architecture/canonical-ui-surfaces.md («Purchase invoice list»).
///
/// Sale con `company_settings.new_screens` = «compras»; si no, la de siempre
/// (`PurchaseInvoiceListPage`).
class PurchasesPage extends StatefulWidget {
  const PurchasesPage({
    super.key,
    this.records = const PurchaseRecords(),
    this.boxes,
    this.clock = DateTime.now,
  });

  final PurchaseRecords records;

  @visibleForTesting
  final SupplierBoxService? boxes;
  final DateTime Function() clock;

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  static const _paneKey = 'purchase_list_pane';
  static const double _minPane = 360;
  static const double _maxPane = 640;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final SupplierBoxService _boxService =
      widget.boxes ?? SupplierBoxService();
  SupplierBoxes _boxes = (here: const [], coming: const []);
  PurchaseFilter? _filter;
  PurchaseSort _sort = PurchaseSort.newest;
  String _typed = '';
  String? _openId;
  bool _failed = false;
  double _pane = 420;

  @override
  void initState() {
    super.initState();
    _search.addListener(_type);
    SupplierBoxService.changes.addListener(_readBoxes);
    unawaited(_readPane());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_read());
      unawaited(_readBoxes());
      unawaited(_readLogos());
    });
  }

  @override
  void dispose() {
    SupplierBoxService.changes.removeListener(_readBoxes);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _read({bool refresh = false}) async {
    if (_failed) setState(() => _failed = false);
    try {
      await context
          .read<PurchaseService>()
          .getPurchaseInvoicesForList(forceRefresh: refresh);
    } on AuthorityScopeChangedException {
      // La sesión terminó de abrirse a media lectura: se lee con ella.
      if (mounted) await _read(refresh: refresh);
    } catch (error) {
      debugPrint('[Purchases] not loaded: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _refresh() async {
    await (_read(refresh: true), _readBoxes()).wait;
  }

  Future<void> _readBoxes() async {
    try {
      final boxes = await _boxService.waiting();
      if (mounted) setState(() => _boxes = boxes);
    } catch (error) {
      // La lista sirve igual sin esto.
      debugPrint('[Purchases] boxes: $error');
    }
  }

  Future<void> _readLogos() async {
    try {
      await context.read<PurchaseService>().getSuppliers();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('[Purchases] logos: $error');
    }
  }

  Future<void> _readPane() async {
    final saved = (await SharedPreferences.getInstance()).getDouble(_paneKey);
    if (mounted && saved != null) {
      setState(() => _pane = saved.clamp(_minPane, _maxPane));
    }
  }

  void _type() {
    if (_search.text == _typed) return;
    setState(() => _typed = _search.text);
    _toTop();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _choose(PurchaseFilter? filter) {
    setState(() => _filter = filter);
    _toTop();
  }

  void _clear() {
    _search.clear();
    _choose(null);
  }

  void _open(PurchaseInvoice purchase) {
    final id = purchase.id;
    if (id == null || id.isEmpty) return;
    if (ResponsiveViewport.usesCompactShell(context)) {
      context.push('/purchases/$id');
    } else {
      setState(() => _openId = _openId == id ? null : id);
    }
  }

  void _new() => context.push('/purchases/new?prepayment=true');

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final scheme = Theme.of(context).colorScheme;
    final service = context.watch<PurchaseService>();
    final list = service.hasListInvoicesCache || service.listInvoices.isNotEmpty
        ? PurchaseList.of(service.listInvoices,
            now: widget.clock(), search: _typed, filter: _filter, sort: _sort)
        : null;
    final openId = compact ? null : _openId;
    PurchaseListView view({bool beside = false}) => PurchaseListView(
          list: list,
          boxes: _boxes,
          now: widget.clock(),
          search: _search,
          filter: _filter,
          sort: _sort,
          logoOf: (name) => purchaseSupplierLogo(service, name: name),
          onFilter: _choose,
          onSort: (sort) {
            setState(() => _sort = sort);
            _toTop();
          },
          onClear: _clear,
          onOpen: _open,
          onOpenBox: (id) => context.push(SupplierBoxPage.routeOf(id)),
          onNew: _new,
          onRefresh: _refresh,
          controller: _scroll,
          selectedId: openId,
          failed: _failed,
          beside: beside,
          shellHeader: compact,
        );
    return MainLayout(
      title: 'Facturas de compra',
      compactHeader: compact
          ? MainLayoutCompactHeader(
              // Con los cinco íconos al lado, «Facturas de compra» salía cortado.
              title: 'Compras',
              contextLine: purchaseListSaid(list, failed: _failed),
              touchTargets: true,
              search: MainLayoutCompactSearch(
                fieldKey: const ValueKey('purchases-search'),
                controller: _search,
                onChanged: (_) {},
                onClear: _search.clear,
                hintText: purchaseSearchHint,
              ),
              actions: [
                const AppGuideButton.onBar(AppGuide.purchases),
                PurchaseListMenu(
                  list: list,
                  filter: _filter,
                  sort: _sort,
                  onFilter: _choose,
                  onSort: (sort) {
                    setState(() => _sort = sort);
                    _toTop();
                  },
                  onRefresh: _refresh,
                ),
              ],
            )
          : null,
      body: ColoredBox(
        color: openId == null ? scheme.surface : Colors.transparent,
        child: openId == null
            ? Stack(children: [
                view(),
                if (compact)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.extended(
                      key: const ValueKey('purchases-new'),
                      heroTag: null,
                      onPressed: _new,
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva compra'),
                    ),
                  ),
              ])
            : _split(openId, service, view(beside: true)),
      ),
    );
  }

  /// La lista al lado de la compra abierta; el borde entre las dos se arrastra.
  Widget _split(String id, PurchaseService service, Widget list) {
    void close() => setState(() => _openId = null);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: _pane,
          child: ColoredBox(
              color: Theme.of(context).colorScheme.surface, child: list),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: (details) => setState(() {
              _pane = (_pane + details.delta.dx).clamp(_minPane, _maxPane);
            }),
            onHorizontalDragEnd: (_) async =>
                (await SharedPreferences.getInstance())
                    .setDouble(_paneKey, _pane),
            child: SizedBox(
              width: 9,
              child: VerticalDivider(
                  width: 9, color: VinabikeThemeRoles.of(context).hairline),
            ),
          ),
        ),
        Expanded(
          child: OpenRecordScope(
            route: '/purchases/$id',
            child: PurchasePanel(
              purchaseId: id,
              known: _knownPurchase(service, id),
              records: widget.records,
              clock: widget.clock,
              onClose: close,
              onDeleted: close,
            ),
          ),
        ),
      ],
    );
  }
}

PurchaseInvoice? _knownPurchase(PurchaseService service, String id) {
  for (final purchase in service.listInvoices) {
    if (purchase.id == id) return purchase;
  }
  return null;
}

/// Una compra en su página (`/purchases/:id`): desde el teléfono, un aviso, la
/// ficha del proveedor o un chat. Editar es del formulario (`?edit=true`).
class PurchasePage extends StatefulWidget {
  const PurchasePage({
    super.key,
    required this.purchaseId,
    this.records = const PurchaseRecords(),
    this.clock = DateTime.now,
  });

  final String purchaseId;
  final PurchaseRecords records;
  final DateTime Function() clock;

  @override
  State<PurchasePage> createState() => _PurchasePageState();
}

class _PurchasePageState extends State<PurchasePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readRow());
    });
  }

  /// Su fila de la lista trae lo que llegó y quién la trajo; y las demás, a cuánto
  /// se compró lo mismo antes.
  Future<void> _readRow() async {
    final service = context.read<PurchaseService>();
    try {
      await (service.getPurchaseInvoicesForList(), service.getSuppliers()).wait;
    } catch (error) {
      debugPrint('[Purchase] row: $error');
    }
  }

  void _leave() => ReturnNavigation.close(context, fallbackRoute: '/purchases');

  @override
  Widget build(BuildContext context) {
    final service = context.watch<PurchaseService>();
    return MainLayout(
      title: 'Compra',
      child: PurchasePanel(
        purchaseId: widget.purchaseId,
        known: _knownPurchase(service, widget.purchaseId),
        records: widget.records,
        clock: widget.clock,
        onBack: _leave,
        onDeleted: _leave,
      ),
    );
  }
}
