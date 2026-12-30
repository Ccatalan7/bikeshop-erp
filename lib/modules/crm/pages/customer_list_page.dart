import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/list_pager.dart';
import '../../../shared/services/list_reader.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/bike_directory_entries.dart';
import '../../bikeshop/widgets/bike_module_style.dart';
import '../../bikeshop/widgets/bike_portrait.dart';
import '../../sales/services/sales_service.dart';
import '../models/google_review.dart';
import '../services/customer_directory_page.dart';
import '../services/customer_directory.dart';
import '../services/customer_service.dart';
import '../services/google_reviews_service.dart';
import '../widgets/google_review_widgets.dart';

final NumberFormat _count = NumberFormat.decimalPattern('es_CL');

/// La lista de clientes (`/clientes`), rediseñada el 2026-10-03 desde el
/// lienzo que aprobó el dueño.
///
/// Abre en **Con actividad** —quien tiene una bici, un trabajo o una
/// factura—, los que vinieron hace menos primero, porque los importados de
/// Zoho sin nada tapaban a los clientes reales. Cada fila dice su bici, si
/// tiene algo en el taller, cuándo vino y cuánto ha pagado. **En el taller**
/// y **Por cobrar** se abren también desde sus contadores de arriba; **Con
/// reseña** son los que ya la dejaron en Google (2026-12-26), y **Todos** queda
/// por nombre. Usa todo el ancho en escritorio; en teléfono, filas
/// compactas con la búsqueda en la cabecera.
class CustomerListPage extends StatefulWidget {
  const CustomerListPage({super.key});

  @override
  State<CustomerListPage> createState() => _CustomerListPageState();
}

class _CustomerListPageState extends State<CustomerListPage> {
  static const int _pageSize = CustomerDirectoryQuery.size;

  final _searchController = TextEditingController();
  final _scroll = ScrollController();
  late final _reader = CustomerDirectoryReader(
    ListReader(context.read<DatabaseService>(), context.read<TenantService>()),
  );
  late final _pager = ListPager<CustomerDirectoryQuery, CustomerDirectoryPage,
      CustomerDirectoryEntry>(
    pageSize: _pageSize,
    fetch: (query, page) => _reader.fetch(query, page, visible: _isVisible),
    changed: _received,
    failed: _failed,
    idle: _idle,
  );
  late final _refresh = ListRefresh(pager: _pager, refresh: _load);
  StreamSubscription<String>? _subscription;
  Listenable? _localChanges;
  String? _error;
  // Keep the rows, headings and totals of the same response together until
  // the new filter succeeds. A failed request can be retried on page one.
  CustomerListView _requestedView = CustomerListView.active;
  String _typed = '';
  bool _resetOnReceive = false;
  CustomerListView get _view => _pager.shown?.view ?? _requestedView;
  String get _query => _pager.shown?.search ?? _typed;
  int _visible = _pageSize;

  CustomerDirectoryPage? get _page => _pager.current;
  bool get _invoicesFailed => _page?.invoicesFailed ?? false;
  DateTime get _today => DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = Visibility.of(context) && TickerMode.of(context);
    if (visible && _subscription == null) {
      _subscription = _reader.watch().listen((_) => _refresh.notice());
      _localChanges = Listenable.merge([
        context.read<CustomerService>().customerRevision,
        context.read<SalesService>().invoiceRevision,
      ])
        ..addListener(_localChange);
    }
    _refresh.setVisible(visible);
  }

  void _localChange() {
    _reader.invalidate();
    _refresh.local();
  }

  bool _isVisible() => mounted && _refresh.visible;
  void _idle() => _refresh.idle();

  @override
  void dispose() {
    _localChanges?.removeListener(_localChange);
    _subscription?.cancel();
    _refresh.dispose();
    _pager.dispose();
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _received() {
    if (_resetOnReceive) {
      _resetOnReceive = false;
      _visible = _pageSize;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    setState(() {
      _error = null;
    });
  }

  void _failed(Object error) {
    if (error is AuthorityScopeChangedException) {
      setState(() {
        _pager.clear();
        _error = null;
      });
      return;
    }
    if (!_refresh.visible) {
      _refresh.notice();
      return;
    }
    setState(() {
      _error = 'No pudimos actualizar los clientes.';
    });
  }

  Future<void> _load(
      {bool forceRefresh = false, Duration delay = Duration.zero}) {
    if (forceRefresh) _reader.invalidate();
    if (!_refresh.visible) {
      _refresh.local();
      return Future.value();
    }
    return _pager.request(
        CustomerDirectoryQuery(view: _requestedView, search: _typed),
        _resetOnReceive ? 1 : _pager.target,
        delay: delay);
  }

  void _resetFilter({bool typing = false}) {
    setState(() {
      _resetOnReceive = true;
      _error = null;
    });
    unawaited(_load(
        delay: typing ? const Duration(milliseconds: 250) : Duration.zero));
  }

  void _setQuery(String value) {
    if (_typed == value.trim()) return;
    _typed = value.trim();
    _resetFilter(typing: _typed.isNotEmpty);
  }

  void _clearQuery() {
    _searchController.clear();
    _setQuery('');
  }

  void _setView(CustomerListView view) {
    if (view == _requestedView && _error == null) return;
    _requestedView = view;
    _resetFilter();
  }

  void _openCustomer(CustomerDirectoryEntry row) {
    final id = row.customer.id;
    if (id != null && id.isNotEmpty) context.push('/clientes/$id');
  }

  void _openInvoices() => context.push('/sales/invoices');

  Future<void> _openLooseReviews(BuildContext anchorContext) async {
    final changed = await showReviewsWithoutCustomer(
      anchorContext: anchorContext,
      service: GoogleReviewsService(context.read<DatabaseService>()),
    );
    if (changed && mounted) await _load(forceRefresh: true);
  }

  void _newCustomer() => context.push('/clientes/nuevo');

  int? _countOf(CustomerListView view) => switch (view) {
        CustomerListView.active => _page?.activeCount,
        CustomerListView.workshop => _page?.workshopCount,
        CustomerListView.owed => _page?.owedCount,
        CustomerListView.reviewed => _page?.reviewedCount,
        CustomerListView.all => _page?.allCount,
      };

  String get _summary {
    final page = _page;
    if (page == null) return _error == null ? 'Cargando…' : 'Sin actualizar';
    return '${_count.format(page.allCount)} registrados · '
        '${_count.format(page.activeCount)} con actividad';
  }

  String _ago(DateTime date) {
    final days = calendarDaysBetween(date, _today);
    if (days <= 0) return 'hoy';
    if (days == 1) return 'ayer';
    if (days < 31) return 'hace $days días';
    if (days < 365) {
      final months = days ~/ 30;
      return months <= 1 ? 'hace 1 mes' : 'hace $months meses';
    }
    final years = days ~/ 365;
    return years == 1 ? 'hace 1 año' : 'hace $years años';
  }

  // ── Página ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    return MainLayout(
      title: 'Clientes',
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: 'Clientes',
              // Con la lista, las pestañas ya dicen cuántos son.
              contextLine: _page == null ? _summary : null,
              search: MainLayoutCompactSearch(
                controller: _searchController,
                onChanged: _setQuery,
                onClear: _clearQuery,
                hintText: 'Nombre, teléfono o bici',
              ),
              actions: [
                IconButton(
                  tooltip: 'Nuevo cliente',
                  onPressed: _newCustomer,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                ),
              ],
            )
          : null,
      body: BikeModuleTheme(
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: compact ? _buildCompact(context) : _buildWide(context),
        ),
      ),
    );
  }

  Widget _buildWide(BuildContext context) {
    final theme = Theme.of(context);
    final page = _page;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Clientes',
                          style: BikeModuleText.title(context, size: 40)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _summary,
                      style: TextStyle(
                        fontSize: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _CountTile(
                count: page?.workshopCount,
                title: 'En el taller',
                detail: 'con trabajo abierto',
                selected: _view == CustomerListView.workshop,
                onTap: () => _setView(CustomerListView.workshop),
              ),
              const SizedBox(width: 12),
              _CountTile(
                count: _invoicesFailed ? null : page?.owedCount,
                title: 'Por cobrar',
                detail: _invoicesFailed || page == null
                    ? 'sin leer'
                    : jobStepMoney(page.owedTotal),
                warn: !_invoicesFailed && (page?.owedCount ?? 0) > 0,
                selected: _view == CustomerListView.owed,
                onTap: () => _setView(CustomerListView.owed),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Actualizar',
                onPressed: () => _load(forceRefresh: true),
                icon: const Icon(Icons.refresh),
              ),
              const SizedBox(width: 8),
              VbButton(
                label: 'Nuevo cliente',
                icon: Icons.add,
                density: VbDensity.comfortable,
                onPressed: _newCustomer,
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: _buildSearchField(context)),
              const SizedBox(width: 12),
              SizedBox(width: 680, child: _buildViewSelector(short: false)),
            ],
          ),
          if (_error != null || _invoicesFailed) ...[
            const SizedBox(height: 12),
            _buildErrorBanner(context),
          ],
          const SizedBox(height: 16),
          Expanded(child: _buildWideList(context)),
        ],
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      key: const ValueKey('customer-list-search'),
      controller: _searchController,
      onChanged: _setQuery,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: const Icon(Icons.search, size: 20),
        hintText: 'Nombre, teléfono, RUT o bicicleta',
        filled: true,
        fillColor: theme.colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        suffixIcon: _typed.isEmpty
            ? null
            : IconButton(
                tooltip: 'Limpiar búsqueda',
                onPressed: _clearQuery,
                icon: const Icon(Icons.close, size: 18),
              ),
      ),
    );
  }

  Widget _buildViewSelector({required bool short}) {
    String label(CustomerListView view) {
      final number = _countOf(view);
      final count =
          number == null || (view == CustomerListView.owed && _invoicesFailed)
              ? '—'
              : _count.format(number);
      final name = switch (view) {
        CustomerListView.active => short ? 'Activos' : 'Con actividad',
        CustomerListView.workshop => short ? 'Taller' : 'En el taller',
        CustomerListView.owed => short ? 'Deben' : 'Por cobrar',
        CustomerListView.reviewed => short ? 'Reseña' : 'Con reseña',
        CustomerListView.all => 'Todos',
      };
      return '$name $count';
    }

    return VbSegmented<CustomerListView>(
      groupLabel: 'Mostrar',
      density: short ? null : VbDensity.comfortable,
      value: _view,
      onChanged: _setView,
      options: [
        for (final view in CustomerListView.values)
          VbSegmentedOption(value: view, label: label(view)),
      ],
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final message = _error != null
        ? (_page == null
            ? _error!
            : '${_error!} Lo que ves puede estar desactualizado.')
        : 'No pudimos leer las facturas: lo pagado y lo que se debe no se '
            'muestran.';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        decoration: BoxDecoration(
          color: roles.warning.container,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: roles.warning.border),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 18, color: roles.warning.onContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message,
                  style: TextStyle(color: roles.warning.onContainer)),
            ),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.text,
              icon: Icons.refresh,
              onPressed: () => _load(forceRefresh: true),
            ),
          ],
        ),
      ),
    );
  }

  // ── Escritorio ───────────────────────────────────────────────────────────

  Widget _buildWideList(BuildContext context) {
    final theme = Theme.of(context);
    final page = _page;
    if (page == null) {
      return _error == null && _refresh.visible
          ? const Center(child: BrandedLoading())
          : const SizedBox.shrink();
    }
    final owedView = _view == CustomerListView.owed;
    final unassigned = owedView && _query.isEmpty && page.unassignedCount > 0;
    final visible = _visible.clamp(0, page.total);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (owedView && _query.isEmpty && !_invoicesFailed)
              _OwedSummary(page: page, today: _today),
            if (_view == CustomerListView.reviewed && _query.isEmpty)
              _ReviewSummary(
                  page: page, compact: false, onOpenLoose: _openLooseReviews),
            if (visible > 0 || unassigned)
              switch (_view) {
                CustomerListView.owed => const _OwedHeaderRow(),
                CustomerListView.reviewed => const _ReviewHeaderRow(),
                _ => const _ActivityHeaderRow(),
              },
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.zero,
                itemCount: visible + (unassigned ? 1 : 0) + 1,
                itemBuilder: (context, index) {
                  if (visible == 0 && !unassigned) {
                    return _buildEmpty(context, elsewhere: page.elsewhere);
                  }
                  if (index < visible) return _row(index, compact: false);
                  if (index == visible && unassigned) {
                    return _UnassignedOwedRow(
                        page: page,
                        today: _today,
                        ago: _ago,
                        compact: false,
                        onOpen: _openInvoices);
                  }
                  return _buildFooter(context,
                      shown: page.total, elsewhere: page.elsewhere);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _orderText() => switch (_view) {
        CustomerListView.active => 'los que vinieron hace menos, primero',
        CustomerListView.workshop => 'lo que más espera, primero',
        CustomerListView.owed => 'el saldo más alto primero',
        CustomerListView.reviewed => 'la más nueva primero',
        CustomerListView.all => 'por nombre',
      };

  Widget _buildFooter(
    BuildContext context, {
    required int shown,
    required int elsewhere,
  }) {
    final theme = Theme.of(context);
    final visible = _visible < shown ? _visible : shown;
    final parts = [
      _query.isEmpty
          ? '${_count.format(visible)} de ${_count.format(shown)} · ${_orderText()}'
          : '${_count.format(visible)} de ${_count.format(shown)} que coinciden',
      if (_query.isEmpty &&
          _view == CustomerListView.active &&
          _page!.allCount > _page!.activeCount)
        'Los ${_count.format(_page!.allCount - _page!.activeCount)} sin bicis, '
            'trabajos ni facturas están en «Todos».',
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
            top: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              parts.join('. '),
              style: TextStyle(
                  fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          if (elsewhere > 0) ...[
            const SizedBox(width: 12),
            VbButton(
              label: '${_count.format(elsewhere)} más en «Todos»',
              variant: VbButtonVariant.text,
              onPressed: () => _setView(CustomerListView.all),
            ),
          ],
          if (_visible < shown) ...[
            const SizedBox(width: 12),
            VbButton(
              label: 'Ver más',
              variant: VbButtonVariant.secondary,
              onPressed: () => setState(() => _visible += _pageSize),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, {required int elsewhere}) {
    final theme = Theme.of(context);
    final message = _query.isNotEmpty
        ? 'Ningún cliente de esta vista coincide con «$_query».'
        : switch (_view) {
            CustomerListView.active => 'Todavía no hay clientes con actividad.',
            CustomerListView.workshop =>
              'Ningún cliente tiene algo en el taller ahora.',
            CustomerListView.owed => _invoicesFailed
                ? 'No pudimos leer las facturas.'
                : 'Nadie debe nada.',
            CustomerListView.reviewed =>
              'Todavía no se reconoce la reseña de ningún cliente.',
            CustomerListView.all => 'Todavía no hay clientes.',
          };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 16, color: theme.colorScheme.onSurfaceVariant),
          ),
          if (_query.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (elsewhere > 0)
                  VbButton(
                    label: 'Ver ${_count.format(elsewhere)} en «Todos»',
                    onPressed: () => _setView(CustomerListView.all),
                  ),
                VbButton(
                  label: 'Limpiar búsqueda',
                  variant: VbButtonVariant.secondary,
                  onPressed: _clearQuery,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(int index, {required bool compact}) {
    if (_refresh.visible && !_resetOnReceive) _pager.visit(index);
    final row = _pager.row(index);
    if (row == null) return SizedBox(height: compact ? 64 : 66);
    final owed = _view == CustomerListView.owed;
    if (_view == CustomerListView.reviewed && row.review != null) {
      return _ReviewRow(
          row: row,
          review: row.review!,
          compact: compact,
          divider: index > 0 || !compact,
          today: _today,
          ago: _ago,
          invoicesKnown: !_invoicesFailed,
          onOpen: () => _openCustomer(row));
    }
    if (compact) {
      return _CompactRow(
          row: row,
          owedView: owed,
          divider: index > 0,
          today: _today,
          ago: _ago,
          onOpen: () => _openCustomer(row));
    }
    return owed
        ? _OwedWideRow(
            row: row,
            today: _today,
            ago: _ago,
            onOpen: () => _openCustomer(row))
        : _ActivityWideRow(
            row: row,
            today: _today,
            ago: _ago,
            invoicesKnown: !_invoicesFailed,
            onOpen: () => _openCustomer(row));
  }

  Widget _buildCompact(BuildContext context) {
    final theme = Theme.of(context);
    final page = _page;
    if (page == null && _error == null) {
      return _refresh.visible
          ? const Center(child: BrandedLoading())
          : const SizedBox.shrink();
    }
    final owedView =
        _view == CustomerListView.owed && _query.isEmpty && !_invoicesFailed;
    final visible = _visible.clamp(0, page?.total ?? 0);
    final unassigned = owedView && (page?.unassignedCount ?? 0) > 0;
    return RefreshIndicator(
      onRefresh: () => _load(forceRefresh: true),
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildViewSelector(short: true),
                      if (_error != null || _invoicesFailed) ...[
                        const SizedBox(height: 12),
                        _buildErrorBanner(context),
                      ],
                      if (page != null &&
                          owedView &&
                          (visible > 0 || unassigned))
                        Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 2),
                            child: _OwedSummaryText(page: page, today: _today)),
                      if (page != null &&
                          _view == CustomerListView.reviewed &&
                          _query.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _ReviewSummary(
                              page: page,
                              compact: true,
                              onOpenLoose: _openLooseReviews),
                        ),
                    ]),
              )),
          if (page != null)
            if (visible == 0 && !unassigned)
              SliverToBoxAdapter(
                  child: _buildEmpty(context, elsewhere: page.elsewhere))
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: DecoratedSliver(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  sliver: SliverList.builder(
                      itemCount: visible + (unassigned ? 1 : 0) + 1,
                      itemBuilder: (context, index) {
                        if (index < visible) return _row(index, compact: true);
                        if (index == visible && unassigned) {
                          return _UnassignedOwedRow(
                              page: page,
                              today: _today,
                              ago: _ago,
                              compact: true,
                              onOpen: _openInvoices);
                        }
                        if (_visible >= page.total && page.elsewhere == 0) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_visible < page.total)
                                    VbButton(
                                        label: 'Ver más',
                                        variant: VbButtonVariant.secondary,
                                        expand: true,
                                        onPressed: () => setState(
                                            () => _visible += _pageSize)),
                                  if (page.elsewhere > 0)
                                    VbButton(
                                        label:
                                            '${_count.format(page.elsewhere)} más en «Todos»',
                                        variant: VbButtonVariant.text,
                                        expand: true,
                                        onPressed: () =>
                                            _setView(CustomerListView.all)),
                                ]));
                      }),
                ),
              ),
        ],
      ),
    );
  }
}

// ── Piezas ─────────────────────────────────────────────────────────────────

String _initials(String name) {
  final words =
      name.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  if (words.isEmpty) return '?';
  return words
      .take(2)
      .map((word) => word.characters.first)
      .join()
      .toUpperCase();
}

String? _phoneOf(CustomerDirectoryEntry row) {
  final phone = row.customer.phone?.trim();
  if (phone == null || phone.isEmpty) return null;
  return ChileanUtils.formatPhone(phone);
}

String _bikeName(Bike bike) {
  final parts = [bike.brand, bike.model]
      .whereType<String>()
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);
  return parts.isEmpty ? 'Bicicleta sin nombre' : parts.join(' ');
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          shape: BoxShape.circle,
        ),
        child: Text(
          _initials(name),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// «En el taller 15 · con trabajo abierto» y «Por cobrar 11 · $436.550»:
/// cuentan y abren su vista.
class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.count,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
    this.warn = false,
  });

  final int? count;
  final String title;
  final String detail;
  final bool selected;
  final bool warn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final background = selected && warn
        ? roles.warning.container
        : selected
            ? roles.selectionContainer
            : theme.colorScheme.surface;
    final border = selected && warn
        ? roles.warning.border
        : selected
            ? roles.accentBorder
            : theme.colorScheme.outlineVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title: ${count ?? 'sin leer'}, $detail',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minWidth: 150, minHeight: 58),
            padding: const EdgeInsets.fromLTRB(14, 8, 18, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  count == null ? '—' : _count.format(count),
                  style: BikeModuleText.figure(context, size: 30)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: warn ? FontWeight.w700 : FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: warn
                            ? roles.warning.onContainer
                            : roles.faintForeground,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Las columnas de «Con actividad», «En el taller» y «Todos».
class _ActivityGrid extends StatelessWidget {
  const _ActivityGrid({
    required this.customer,
    required this.bike,
    required this.now,
    required this.when,
    required this.paid,
    required this.trailing,
  });

  final Widget customer;
  final Widget bike;
  final Widget now;
  final Widget when;
  final Widget paid;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(flex: 14, child: customer),
        const SizedBox(width: 20),
        Expanded(flex: 17, child: bike),
        const SizedBox(width: 20),
        Expanded(flex: 15, child: now),
        const SizedBox(width: 20),
        SizedBox(width: 140, child: when),
        const SizedBox(width: 16),
        SizedBox(width: 110, child: paid),
        const SizedBox(width: 12),
        SizedBox(width: 20, child: trailing),
      ],
    );
  }
}

class _ActivityHeaderRow extends StatelessWidget {
  const _ActivityHeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = BikeModuleText.label(context);
    Text label(String text, {TextAlign align = TextAlign.start}) =>
        Text(text.toUpperCase(), style: style, textAlign: align);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 13, 24, 13),
        child: _ActivityGrid(
          customer: label('Cliente'),
          bike: label('Bicicleta'),
          now: label('Ahora'),
          when: label('Última visita'),
          paid: label('Pagado', align: TextAlign.end),
          trailing: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _ActivityWideRow extends StatelessWidget {
  const _ActivityWideRow({
    required this.row,
    required this.today,
    required this.ago,
    required this.invoicesKnown,
    required this.onOpen,
  });

  final CustomerDirectoryEntry row;
  final DateTime today;
  final String Function(DateTime) ago;
  final bool invoicesKnown;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final customer = row.customer;
    final phone = _phoneOf(row);
    final bike = row.mainBike;
    final job = row.workshopJob;
    final last = row.lastVisitAt;
    final extraBikes = row.bikes.length - 1;
    final bikeMeta = bike == null
        ? null
        : [
            if (bike.color?.trim().isNotEmpty == true)
              bike.color!.trim()[0].toUpperCase() +
                  bike.color!.trim().substring(1),
            if (bike.bikeType != null) bike.bikeType!.displayName,
            if (extraBikes > 0)
              extraBikes == 1 ? '+1 bici' : '+$extraBikes bicis',
          ].join(' · ');
    final name = customer.name.trim().isEmpty
        ? 'Cliente sin nombre'
        : customer.name.trim();
    final semantics = [
      name,
      phone ?? 'sin teléfono',
      bike == null ? 'sin bicicleta' : _bikeName(bike),
      if (job != null)
        'en el taller, ${job.jobNumber ?? ''} ${jobStatusLabel(job)}',
      if (last != null) 'última visita ${bikeFullDate(last)}',
      if (row.review != null) _reviewWords(row.review!),
    ].join(', ');

    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            constraints: const BoxConstraints(minHeight: 66),
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            child: _ActivityGrid(
              customer: Row(
                children: [
                  _Avatar(name: name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _NameWithReview(name: name, row: row),
                        Text(
                          phone ?? 'Sin teléfono',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 13,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: phone == null
                                ? roles.faintForeground
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              bike: Row(
                children: [
                  _BikeTile(bike: bike),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (bike == null)
                          Text('Sin bicicleta',
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: roles.faintForeground))
                        else
                          _BikeName(bike: bike),
                        if (bikeMeta != null && bikeMeta.isNotEmpty)
                          Text(bikeMeta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, color: roles.faintForeground)),
                      ],
                    ),
                  ),
                ],
              ),
              now: job == null
                  ? Text('Sin trabajo abierto',
                      style: TextStyle(
                          fontSize: 13.5, color: roles.faintForeground))
                  : Row(
                      children: [
                        if (job.jobNumber != null) ...[
                          Text(job.jobNumber!,
                              style: BikeModuleText.code(context)),
                          const SizedBox(width: 12),
                        ],
                        Flexible(
                          child: BikeJobStatusDot(
                            label: jobStatusLabel(job),
                            color: jobStatusColor(job),
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
              when: last == null
                  ? Text('Sin visitas',
                      style: TextStyle(
                          fontSize: 13.5, color: roles.faintForeground))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(bikeShortDate(last, today: today),
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()])),
                        Text(ago(last),
                            style: TextStyle(
                                fontSize: 12.5, color: roles.faintForeground)),
                      ],
                    ),
              paid: Text(
                !invoicesKnown
                    ? '—'
                    : row.paid > 0.5
                        ? jobStepMoney(row.paid)
                        : '—',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: row.paid > 0.5 && invoicesKnown
                      ? theme.colorScheme.onSurface
                      : roles.faintForeground,
                ),
              ),
              trailing: Icon(Icons.chevron_right,
                  size: 20, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}

class _BikeTile extends StatelessWidget {
  const _BikeTile({required this.bike});

  static const double width = 66;
  static const double height = 44;

  final Bike? bike;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bike = this.bike;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(9),
        border: bike == null
            ? Border.all(color: theme.colorScheme.outlineVariant)
            : null,
      ),
      child: bike == null ? null : BikePortrait(bike: bike),
    );
  }
}

class _BikeName extends StatelessWidget {
  const _BikeName({required this.bike});

  final Bike bike;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = bike.brand?.trim() ?? '';
    final model = bike.model?.trim() ?? '';
    if (brand.isEmpty && model.isEmpty) {
      return const Text('Bicicleta sin nombre',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
    }
    return Text.rich(
      TextSpan(children: [
        if (brand.isNotEmpty)
          TextSpan(
            text: model.isEmpty ? brand : '$brand ',
            style: TextStyle(
              fontWeight: model.isEmpty ? FontWeight.w600 : FontWeight.w500,
              color: model.isEmpty
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (model.isNotEmpty) TextSpan(text: model),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

// ── Con reseña ─────────────────────────────────────────────────────────────

String _reviewWords(GoogleReview review) => review.stars == null
    ? 'dejó su reseña'
    : 'dejó su reseña, ${googleReviewStarsText(review.stars!)}';

/// El nombre, con «★ 5» si ya dejó su reseña en Google.
class _NameWithReview extends StatelessWidget {
  const _NameWithReview({required this.name, required this.row});

  final String name;
  final CustomerDirectoryEntry row;

  @override
  Widget build(BuildContext context) {
    final review = row.review;
    final text = Text(name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
    return review == null
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              const SizedBox(width: 6),
              GoogleReviewMark(review),
            ],
          );
  }
}

/// «51 reseñas en Google · 4,6», y las que no se sabe de quién son.
class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary({
    required this.page,
    required this.compact,
    required this.onOpenLoose,
  });

  final CustomerDirectoryPage page;
  final bool compact;
  final Future<void> Function(BuildContext) onOpenLoose;

  @override
  Widget build(BuildContext context) {
    final totals = page.googleReviews;
    if (totals == null || totals.total == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final average = totals.average;
    final loose = totals.withoutCustomer;
    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(14, 6, 6, 6)
          : const EdgeInsets.fromLTRB(24, 10, 14, 10),
      decoration: BoxDecoration(
        color: googleReviewPaper(context),
        borderRadius: compact ? BorderRadius.circular(12) : null,
        border: compact
            ? Border.all(color: theme.colorScheme.outlineVariant)
            : Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Row(
        children: [
          if (average != null) ...[
            Icon(Icons.star_rounded, size: 22, color: roles.rating),
            const SizedBox(width: 5),
            Text(
              NumberFormat('0.0', 'es_CL').format(average),
              style: BikeModuleText.figure(context, size: 20)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 12),
          ],
          Flexible(
            child: Text(
              totals.total == 1
                  ? '1 reseña en Google'
                  : '${_count.format(totals.total)} reseñas en Google',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: compact ? 14 : 15,
                  color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          SizedBox(width: compact ? 2 : 8),
          if (loose > 0)
            Builder(
              builder: (anchor) => VbButton(
                label: '$loose sin cliente',
                trailingIcon: Icons.chevron_right,
                semanticLabel: loose == 1
                    ? 'Ver la reseña sin cliente'
                    : 'Ver las $loose reseñas sin cliente',
                variant: VbButtonVariant.text,
                onPressed: () => unawaited(onOpenLoose(anchor)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReviewGrid extends StatelessWidget {
  const _ReviewGrid({
    required this.customer,
    required this.review,
    required this.when,
    required this.paid,
    required this.trailing,
  });

  final Widget customer;
  final Widget review;
  final Widget when;
  final Widget paid;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(flex: 14, child: customer),
          const SizedBox(width: 20),
          Expanded(flex: 32, child: review),
          const SizedBox(width: 20),
          SizedBox(width: 140, child: when),
          const SizedBox(width: 16),
          SizedBox(width: 110, child: paid),
          const SizedBox(width: 12),
          SizedBox(width: 20, child: trailing),
        ],
      );
}

class _ReviewHeaderRow extends StatelessWidget {
  const _ReviewHeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = BikeModuleText.label(context);
    Text label(String text, {TextAlign align = TextAlign.start}) =>
        Text(text.toUpperCase(), style: style, textAlign: align);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 13, 24, 13),
        child: _ReviewGrid(
          customer: label('Cliente'),
          review: label('Reseña'),
          when: label('Fecha'),
          paid: label('Pagado', align: TextAlign.end),
          trailing: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.row,
    required this.review,
    required this.compact,
    required this.divider,
    required this.today,
    required this.ago,
    required this.invoicesKnown,
    required this.onOpen,
  });

  final CustomerDirectoryEntry row;
  final GoogleReview review;
  final bool compact;
  final bool divider;
  final DateTime today;
  final String Function(DateTime) ago;
  final bool invoicesKnown;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final name = row.customer.name.trim().isEmpty
        ? 'Cliente sin nombre'
        : row.customer.name.trim();
    final phone = _phoneOf(row);
    final at = review.reviewedAt;
    final date = googleReviewDate(review, today: today);
    final comment = review.comment;
    final muted = TextStyle(fontSize: 13, color: roles.faintForeground);
    final stars = review.stars == null
        ? Text('Ya la dejó', style: muted.copyWith(fontSize: 14))
        : GoogleStars(review.stars!, size: compact ? 15 : 17);
    final quote = comment == null
        ? null
        : Text(
            googleReviewQuote(comment),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: compact ? 13.5 : 14.5,
                height: 1.35,
                color: theme.colorScheme.onSurface),
          );
    final person = Text(name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
    final Widget content = compact
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Avatar(name: name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: person),
                        const SizedBox(width: 10),
                        Text(date, style: muted),
                      ],
                    ),
                    const SizedBox(height: 2),
                    stars,
                    if (quote != null) ...[const SizedBox(height: 3), quote],
                  ],
                ),
              ),
            ],
          )
        : _ReviewGrid(
            customer: Row(
              children: [
                _Avatar(name: name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      person,
                      Text(phone ?? 'Sin teléfono',
                          maxLines: 1,
                          style: muted.copyWith(fontFeatures: const [
                            FontFeature.tabularFigures()
                          ])),
                    ],
                  ),
                ),
              ],
            ),
            review: Row(
              children: [
                stars,
                if (quote != null) ...[
                  const SizedBox(width: 14),
                  Expanded(child: quote),
                ],
              ],
            ),
            when: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(date,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()])),
                if (at != null) Text(ago(at), style: muted),
              ],
            ),
            paid: Text(
              invoicesKnown && row.paid > 0.5 ? jobStepMoney(row.paid) : '—',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: row.paid > 0.5 && invoicesKnown
                    ? theme.colorScheme.onSurface
                    : roles.faintForeground,
              ),
            ),
            trailing: Icon(Icons.chevron_right,
                size: 20, color: theme.colorScheme.onSurfaceVariant),
          );
    return Semantics(
      button: true,
      label: [
        name,
        _reviewWords(review),
        if (date.isNotEmpty) date,
        if (comment != null) comment,
      ].join(', '),
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 64 : 66),
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 14 : 24, vertical: 10),
            decoration: BoxDecoration(
              border: divider
                  ? Border(top: BorderSide(color: roles.hairline))
                  : null,
            ),
            alignment: Alignment.centerLeft,
            child: content,
          ),
        ),
      ),
    );
  }
}

// ── Por cobrar ─────────────────────────────────────────────────────────────

({String total, String detail}) _owedSummary(
    CustomerDirectoryPage page, DateTime today) {
  final oldest = page.oldestOwed;
  final facturas = page.owedInvoiceCount == 1
      ? '1 factura'
      : '${page.owedInvoiceCount} facturas';
  final clientes =
      page.owedCount == 1 ? '1 cliente' : '${page.owedCount} clientes';
  final age = oldest == null
      ? ''
      : ' · la más antigua, hace ${calendarDaysBetween(oldest, today)} días';
  final detail = page.unassignedCount == 0
      ? 'en $facturas de $clientes'
      : 'en $facturas: ${page.owedInvoiceCount - page.unassignedCount} de $clientes y '
          '${page.unassignedCount} sin cliente';
  return (total: jobStepMoney(page.owedTotal), detail: '$detail$age');
}

class _OwedSummary extends StatelessWidget {
  const _OwedSummary({
    required this.page,
    required this.today,
  });

  final CustomerDirectoryPage page;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final summary = _owedSummary(page, today);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Text(
            summary.total,
            style: BikeModuleText.figure(context, size: 28).copyWith(
              fontWeight: FontWeight.w600,
              color: roles.warning.onContainer,
            ),
          ),
          Text(
            summary.detail,
            style: TextStyle(
                fontSize: 15, color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _OwedSummaryText extends StatelessWidget {
  const _OwedSummaryText({
    required this.page,
    required this.today,
  });

  final CustomerDirectoryPage page;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final summary = _owedSummary(page, today);
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: '${summary.total}  ',
          style: BikeModuleText.figure(context, size: 22).copyWith(
            fontWeight: FontWeight.w600,
            color: roles.warning.onContainer,
          ),
        ),
        TextSpan(
          text: summary.detail,
          style: TextStyle(
              fontSize: 14, color: theme.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class _OwedGrid extends StatelessWidget {
  const _OwedGrid({
    required this.customer,
    required this.invoices,
    required this.since,
    required this.owed,
    required this.trailing,
  });

  final Widget customer;
  final Widget invoices;
  final Widget since;
  final Widget owed;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(flex: 14, child: customer),
        const SizedBox(width: 20),
        Expanded(flex: 20, child: invoices),
        const SizedBox(width: 20),
        SizedBox(width: 170, child: since),
        const SizedBox(width: 16),
        SizedBox(width: 140, child: owed),
        const SizedBox(width: 12),
        SizedBox(width: 20, child: trailing),
      ],
    );
  }
}

class _OwedHeaderRow extends StatelessWidget {
  const _OwedHeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = BikeModuleText.label(context);
    Text label(String text, {TextAlign align = TextAlign.start}) =>
        Text(text.toUpperCase(), style: style, textAlign: align);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 13, 24, 13),
        child: _OwedGrid(
          customer: label('Cliente'),
          invoices: label('Facturas'),
          since: label('Debe desde'),
          owed: label('Saldo', align: TextAlign.end),
          trailing: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// «FV-00948 · abonó $45.000 de $90.000», o los números de sus facturas.
String _owedInvoicesText(CustomerDirectoryEntry row) {
  final invoices = row.owedInvoices;
  if (invoices.length == 1) {
    final invoice = invoices.single;
    if (invoice.paidAmount > 0.5) {
      return '${invoice.invoiceNumber} · abonó '
          '${jobStepMoney(invoice.paidAmount)} de '
          '${jobStepMoney(invoice.total)}';
    }
    return invoice.invoiceNumber;
  }
  return invoices.map((invoice) => invoice.invoiceNumber).join(' · ');
}

/// «Bici en el taller · PG-00505» o «3 facturas».
String _owedSubtitle(CustomerDirectoryEntry row) {
  final job = row.workshopJob;
  if (job != null) {
    return job.jobNumber == null
        ? 'Bici en el taller'
        : 'Bici en el taller · ${job.jobNumber}';
  }
  final count = row.owedInvoices.length;
  return count == 1 ? '1 factura' : '$count facturas';
}

class _OwedWideRow extends StatelessWidget {
  const _OwedWideRow({
    required this.row,
    required this.today,
    required this.ago,
    required this.onOpen,
  });

  final CustomerDirectoryEntry row;
  final DateTime today;
  final String Function(DateTime) ago;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final name = row.customer.name.trim().isEmpty
        ? 'Cliente sin nombre'
        : row.customer.name.trim();
    final since = row.owedSince!;
    final days = calendarDaysBetween(since, today);
    return Semantics(
      button: true,
      label: '$name, debe ${jobStepMoney(row.owed)}, '
          '${_owedInvoicesText(row)}, desde ${bikeFullDate(since)}',
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            constraints: const BoxConstraints(minHeight: 66),
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            child: _OwedGrid(
              customer: Row(
                children: [
                  _Avatar(name: name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(_owedSubtitle(row),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, color: roles.faintForeground)),
                      ],
                    ),
                  ),
                ],
              ),
              invoices: Text(
                _owedInvoicesText(row),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BikeModuleText.code(context),
              ),
              since: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(bikeFullDate(since),
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()])),
                  Text(
                    ago(since),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: days >= 90
                          ? roles.warning.onContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              owed: Text(
                jobStepMoney(row.owed),
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: roles.warning.onContainer,
                ),
              ),
              trailing: Icon(Icons.chevron_right,
                  size: 20, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Teléfono ───────────────────────────────────────────────────────────────

class _CompactRow extends StatelessWidget {
  const _CompactRow({
    required this.row,
    required this.owedView,
    required this.divider,
    required this.today,
    required this.ago,
    required this.onOpen,
  });

  final CustomerDirectoryEntry row;
  final bool owedView;
  final bool divider;
  final DateTime today;
  final String Function(DateTime) ago;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final name = row.customer.name.trim().isEmpty
        ? 'Cliente sin nombre'
        : row.customer.name.trim();
    final phone = _phoneOf(row);
    final bike = row.mainBike;
    final job = row.workshopJob;
    final last = row.lastVisitAt;

    final String subtitle;
    final Widget trailing;
    if (owedView) {
      subtitle = _owedInvoicesText(row);
      final since = row.owedSince!;
      trailing = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(jobStepMoney(row.owed),
              style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: roles.warning.onContainer)),
          Text(ago(since),
              style: TextStyle(fontSize: 12.5, color: roles.faintForeground)),
        ],
      );
    } else {
      final bikeText = bike == null ? null : _bikeName(bike);
      subtitle = [
        bikeText ?? (phone == null ? 'Sin bici ni teléfono' : null),
        phone ?? (bikeText == null ? null : 'sin teléfono'),
      ].whereType<String>().join(' · ');
      trailing = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            last == null ? '—' : bikeShortDate(last, today: today),
            style: TextStyle(
                fontSize: 13,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          if (job == null)
            Text('Al día',
                style: TextStyle(fontSize: 13, color: roles.faintForeground))
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: BikeJobStatusDot(
                label: jobStatusLabel(job),
                color: jobStatusColor(job),
              ),
            ),
        ],
      );
    }

    return Semantics(
      button: true,
      label: owedView
          ? '$name, debe ${jobStepMoney(row.owed)}, $subtitle'
          : [
              name,
              subtitle,
              if (job != null) 'en el taller, ${jobStatusLabel(job)}',
              if (last != null) 'última visita ${bikeFullDate(last)}',
              if (row.review != null) _reviewWords(row.review!),
            ].join(', '),
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              border: divider
                  ? Border(top: BorderSide(color: roles.hairline))
                  : null,
            ),
            child: Row(
              children: [
                _Avatar(name: name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _NameWithReview(name: name, row: row),
                      Text(subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13, color: roles.faintForeground)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Las facturas por cobrar que no tienen cliente: se ven y abren la lista de
/// facturas, para asignarlas o cobrarlas allá.
class _UnassignedOwedRow extends StatelessWidget {
  const _UnassignedOwedRow({
    required this.page,
    required this.today,
    required this.ago,
    required this.compact,
    required this.onOpen,
  });

  final CustomerDirectoryPage page;
  final DateTime today;
  final String Function(DateTime) ago;
  final bool compact;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final total = page.unassignedTotal;
    final oldest = page.unassignedOldest!;
    final numbers = page.unassignedNumbers;
    final title = page.unassignedCount == 1
        ? '1 factura sin cliente'
        : '${page.unassignedCount} facturas sin cliente';
    final icon = ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Icon(Icons.receipt_long_outlined,
            size: 18, color: theme.colorScheme.onSurfaceVariant),
      ),
    );
    final amount = Text(
      jobStepMoney(total),
      textAlign: TextAlign.end,
      style: TextStyle(
        fontSize: compact ? 14.5 : 16,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: roles.warning.onContainer,
      ),
    );
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        Text(compact ? numbers : 'Ábrelas en Facturas para asignarlas',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: roles.faintForeground)),
      ],
    );
    final content = compact
        ? Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(child: name),
              const SizedBox(width: 10),
              amount,
            ],
          )
        : _OwedGrid(
            customer: Row(
              children: [
                icon,
                const SizedBox(width: 12),
                Expanded(child: name),
              ],
            ),
            invoices: Text(numbers,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: BikeModuleText.code(context)),
            since: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(bikeFullDate(oldest),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()])),
                Text(ago(oldest),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: calendarDaysBetween(oldest, today) >= 90
                            ? roles.warning.onContainer
                            : theme.colorScheme.onSurfaceVariant)),
              ],
            ),
            owed: amount,
            trailing: Icon(Icons.chevron_right,
                size: 20, color: theme.colorScheme.onSurfaceVariant),
          );
    return Semantics(
      button: true,
      label: '$title, ${jobStepMoney(total)}, $numbers. Abre Facturas.',
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            constraints: BoxConstraints(minHeight: compact ? 64 : 66),
            padding: EdgeInsets.fromLTRB(
                compact ? 14 : 24, 10, compact ? 14 : 24, 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}
