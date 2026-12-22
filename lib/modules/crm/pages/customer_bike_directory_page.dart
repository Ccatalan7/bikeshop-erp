import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../bikeshop/services/bike_directory_entries.dart';
import '../../bikeshop/services/bike_search.dart';
import '../../bikeshop/services/bike_type_review.dart';
import '../../bikeshop/services/bikeshop_service.dart';
import '../../bikeshop/widgets/bike_module_style.dart';
import '../../bikeshop/widgets/bike_portrait.dart';
import '../../bikeshop/widgets/bike_type_review_action.dart';
import '../models/crm_models.dart';
import '../services/customer_service.dart';

/// Directorio de bicicletas (`/taller/bicicletas`).
///
/// Rediseño aprobado por el dueño el 2026-10-02: «Todas» es la vista por
/// defecto, las más recientes primero; «En el taller» es la segunda, por
/// etapa y con lo que más espera arriba. Cada fila abre la bici en su propia
/// página.
class CustomerBikeDirectoryPage extends StatefulWidget {
  const CustomerBikeDirectoryPage({super.key, this.today});

  /// Para pruebas: la fecha con que se cuentan los días de espera.
  final DateTime? today;

  @override
  State<CustomerBikeDirectoryPage> createState() =>
      _CustomerBikeDirectoryPageState();
}

typedef _DirectoryBikes = ({
  List<Bike> bikes,
  Map<String, BikeTypeDoubt> doubts,
  bool reviewFailed
});

enum _DirectoryView { all, workshop }

/// Más de dos semanas esperando se marca.
const int _longWaitDays = 14;

String _shortDate(DateTime date, DateTime today) =>
    bikeShortDate(date, today: today);

String _waitLabel(int days) => switch (days) {
      0 => 'Hoy',
      1 => '1 día',
      _ => '$days días',
    };

class _CustomerBikeDirectoryPageState extends State<CustomerBikeDirectoryPage> {
  final TextEditingController _searchController = TextEditingController();

  List<Bike> _bikes = const [];
  Map<String, Customer> _customersById = const {};
  List<MechanicJob> _jobs = const [];
  Map<String, List<MechanicJobBike>> _jobBikes = const {};
  List<BikeDirectoryEntry> _rows = const [];

  bool _reviewOnly = false;
  Map<String, BikeTypeDoubt> _typeDoubts = const {};
  Map<String, Map<String, dynamic>> _facts = const {};
  final _savingTypes = <String>{};
  bool _isLoading = true;
  String? _error;

  /// Sólo publica la carga más reciente (dos «Actualizar» seguidos).
  int _loadGeneration = 0;
  int _imageRefresh = 0;
  String _query = '';
  _DirectoryView _view = _DirectoryView.all;

  DateTime get _today => widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _hydrateFromCache();
    unawaited(_load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _hydrateFromCache() {
    final bikeshop = context.read<BikeshopService>();
    final customers = context.read<CustomerService>();
    _bikes = List.of(bikeshop.cachedBikes);
    _customersById = _indexCustomers(customers.cachedListCustomers);
    _jobs = List.of(bikeshop.cachedJobs);
    _jobBikes = bikeshop.cachedAllJobBikes;
    _facts = bikeshop.cachedBikeSearchFacts;
    _rebuildRows();
    _isLoading = _bikes.isEmpty;
  }

  Map<String, Customer> _indexCustomers(List<Customer> customers) => {
        for (final customer in customers)
          if (customer.id != null && customer.id!.isNotEmpty)
            customer.id!: customer,
      };

  void _rebuildRows() {
    _rows = buildBikeDirectoryEntries(
      bikes: _bikes,
      customersById: _customersById,
      jobs: _jobs,
      jobBikesByJobId: _jobBikes,
      typeDoubts: _typeDoubts,
      factsByBikeId: _facts,
    );
  }

  /// Sin la ficha técnica la lista funciona igual: sólo no se encuentra por
  /// frenos ni velocidades.
  Future<Map<String, Map<String, dynamic>>> _readFacts(BikeshopService service,
      {bool forceRefresh = false}) async {
    try {
      return await service.getBikeSearchFacts(forceRefresh: forceRefresh);
    } on AuthorityScopeChangedException {
      rethrow;
    } catch (error) {
      debugPrint('Bike facts load failed: $error');
      return _facts;
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final generation = ++_loadGeneration;
    setState(() {
      _error = null;
      if (forceRefresh) _imageRefresh++;
      if (_bikes.isEmpty) _isLoading = true;
    });
    try {
      final bikeshop = context.read<BikeshopService>();
      final customers = context.read<CustomerService>();
      final results = await Future.wait<Object>([
        _readBikes(bikeshop, forceRefresh: forceRefresh),
        customers.getCustomersForList(forceRefresh: forceRefresh),
        bikeshop.getJobs(forceRefresh: forceRefresh),
        bikeshop.getAllJobBikes(
          forceRefresh: forceRefresh,
          rethrowErrors: true,
        ),
        _readFacts(bikeshop, forceRefresh: forceRefresh),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        final loaded = results[0] as _DirectoryBikes;
        _bikes = loaded.bikes;
        _typeDoubts = loaded.doubts;
        if (loaded.reviewFailed) {
          _error = 'Sin conexión a los tipos por revisar';
        }
        _customersById = _indexCustomers(results[1] as List<Customer>);
        _jobs = results[2] as List<MechanicJob>;
        _jobBikes = results[3] as Map<String, List<MechanicJobBike>>;
        _facts = results[4] as Map<String, Map<String, dynamic>>;
        _rebuildRows();
        _isLoading = false;
      });
    } catch (error) {
      debugPrint('Bike directory load failed: $error');
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = 'Sin conexión al directorio';
        _isLoading = false;
      });
    }
  }

  void _setQuery(String value) {
    setState(() {
      _query = value.trim();
    });
  }

  void _clearQuery() {
    _searchController.clear();
    _setQuery('');
  }

  Future<_DirectoryBikes> _readBikes(BikeshopService service,
      {bool forceRefresh = false}) async {
    final bikes = await service.getBikes(forceRefresh: forceRefresh);
    try {
      return (
        bikes: bikes,
        doubts: await service.pendingTypeReviews(bikes),
        reviewFailed: false
      );
    } on AuthorityScopeChangedException {
      rethrow;
    } catch (_) {
      // Una lectura de perfiles fallida no impide abrir el directorio.
      return (
        bikes: bikes,
        doubts: <String, BikeTypeDoubt>{},
        reviewFailed: true
      );
    }
  }

  Future<void> _confirmType(Bike bike, BikeType type) async {
    final id = bike.id!;
    if (!_savingTypes.add(id)) return;
    try {
      final saved =
          await context.read<BikeshopService>().confirmBikeType(bike, type);
      if (!mounted ||
          !_bikes.any((b) => b.id == id && b.tenantId == saved.tenantId)) {
        return;
      }
      setState(() {
        ++_loadGeneration;
        _bikes = [
          for (final item in _bikes)
            if (item.id == id) saved else item
        ];
        _typeDoubts = Map.of(_typeDoubts)..remove(id);
        if (_typeDoubts.isEmpty) _reviewOnly = false;
        _rebuildRows();
      });
    } finally {
      _savingTypes.remove(id);
    }
  }

  Future<void> _openBike(Bike bike) async {
    final id = bike.id;
    if (id == null || id.isEmpty) return;
    await context.push('/taller/bicicletas/$id');
    if (!mounted || !_typeDoubts.containsKey(id)) return;
    // Al volver de una revisión se conserva la posición, la vista y la búsqueda.
    final generation = ++_loadGeneration;
    try {
      final loaded = await _readBikes(context.read<BikeshopService>());
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _bikes = loaded.bikes;
        _typeDoubts = loaded.doubts;
        if (!loaded.reviewFailed && _typeDoubts.isEmpty) _reviewOnly = false;
        _error =
            loaded.reviewFailed ? 'Sin conexión a los tipos por revisar' : null;
        _rebuildRows();
      });
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = 'Actualización pendiente');
      }
    }
  }

  void _openOwner(Customer owner) {
    final id = owner.id;
    if (id == null || id.isEmpty) return;
    context.push('/clientes/$id');
  }

  int get _activeCount => _rows.where((row) => row.bike.isActive).length;
  int get _workshopCount => _rows.where((row) => row.inWorkshop).length;

  BikeType? _type;
  BikeWorkshopStage? _stage;
  bool get _inShop => _view == _DirectoryView.workshop;

  void _setView(_DirectoryView view) => setState(() {
        _view = view;
        _stage = null;
      });

  void _setStage(BikeWorkshopStage? stage) => setState(() {
        _view = _DirectoryView.workshop;
        _stage = stage;
      });

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _stage = null;
      _type = null;
      _reviewOnly = false;
    });
  }

  static const _searchKey = ValueKey('bike-directory-search');

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final found = selectDirectoryRows(_rows,
        query: _query,
        type: _type,
        workshop: _inShop,
        stage: _stage,
        reviewOnly: _reviewOnly);
    final filtering =
        _reviewOnly || _query.isNotEmpty || _stage != null || _type != null;
    final summary = filtering
        ? (found.length == 1 ? '1 resultado' : '${found.length} resultados')
        : '$_activeCount registradas · $_workshopCount en el taller';
    return MainLayout(
      title: 'Bicicletas registradas',
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: 'Bicicletas',
              touchTargets: true,
              contextLine: filtering ? summary : null,
              search: MainLayoutCompactSearch(
                fieldKey: _searchKey,
                controller: _searchController,
                onChanged: _setQuery,
                onClear: _clearQuery,
                hintText: 'Marca, dueño, aro 29, plegable…',
              ),
            )
          : null,
      body: BikeImageScope(
        tenantId: _bikes.firstOrNull?.tenantId,
        refresh: _imageRefresh,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: LayoutBuilder(builder: (context, box) {
            final gutter = box.maxWidth < 600 ? 12.0 : 24.0;
            final width = box.maxWidth - gutter * 2;
            final board = width >= 1000 &&
                _inShop &&
                _stage == null &&
                _query.isEmpty &&
                found.isNotEmpty;
            final table = width >= 960 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            final header =
                _controls(context, width, compact, filtering, summary);
            final results = BikeDirectoryResults(
              rows: found,
              workshop: _inShop,
              today: _today,
              table: table,
              board: board,
              showGroups: _inShop && _stage == null && _query.isEmpty,
              search: _query.isEmpty
                  ? null
                  : BikeSearch(_query).among(found.map((row) => row.search)),
              filtering: filtering,
              loading: _isLoading && _rows.isEmpty,
              onOpen: _openBike,
              onConfirm: _confirmType,
              onOwner: _openOwner,
              onClear: _clearFilters,
              onRefresh: () => _load(forceRefresh: true),
              scrollHeader: compact || box.maxHeight < 430 ? header : null,
              selection: (_query, _type, _stage, _view, _reviewOnly),
            );
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (results.scrollHeader == null) header,
                    Expanded(child: results),
                  ]),
            );
          }),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, double width, bool compact,
      bool filtering, String summary) {
    final scheme = Theme.of(context).colorScheme;
    final roomy =
        width >= 1030 && MediaQuery.textScalerOf(context).scale(14) <= 17;
    final selector = VbSegmented<_DirectoryView>(
      groupLabel: 'Mostrar',
      density: VbDensity.touch,
      value: _view,
      onChanged: _setView,
      options: [
        VbSegmentedOption(
            value: _DirectoryView.all, label: 'Todas $_activeCount'),
        VbSegmentedOption(
            value: _DirectoryView.workshop,
            label: 'En el taller $_workshopCount'),
      ],
    );
    final types = {
      for (final row in _rows)
        if (row.bike.bikeType case final type?) type
    };
    final review = Semantics(
        selected: _reviewOnly,
        child: OutlinedButton.icon(
            key: const ValueKey('bike-filter-review'),
            style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: _reviewOnly ? scheme.primary : scheme.surface,
                foregroundColor:
                    _reviewOnly ? scheme.onPrimary : scheme.onSurface,
                side: BorderSide(
                    color:
                        _reviewOnly ? scheme.primary : scheme.outlineVariant),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12))),
            icon: Icon(_reviewOnly ? Icons.check : Icons.fact_check_outlined,
                size: 19),
            label: Text('Tipo por revisar · ${_typeDoubts.length}'),
            onPressed: () => setState(() => _reviewOnly = !_reviewOnly)));
    final showReview = _typeDoubts.isNotEmpty || _reviewOnly;
    final inline = roomy && !compact && width >= 1210;
    final filters = Row(children: [
      Expanded(
          child: _FilterMenu<BikeType>(
        title: 'Tipo',
        value: _type,
        options: {
          for (final type in BikeType.values)
            if (types.contains(type)) type: type.displayName
        },
        onSelect: (value) => setState(() => _type = value),
      )),
      const SizedBox(width: 8),
      Expanded(
          child: _FilterMenu<BikeWorkshopStage>(
        title: 'Etapa',
        value: _stage,
        options: {
          for (final stage in BikeWorkshopStage.values) stage: stage.label
        },
        onSelect: _setStage,
      )),
      if (filtering)
        IconButton(
            tooltip: 'Limpiar filtros',
            onPressed: _clearFilters,
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
            icon: const Icon(Icons.filter_alt_off_outlined)),
    ]);
    return Padding(
        padding: EdgeInsets.only(top: compact ? 10 : 18, bottom: 14),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!compact) ...[
            Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Semantics(
                        header: true,
                        child: const Text('Bicicletas registradas',
                            style: TextStyle(
                                fontFamily: 'Manrope',
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.8))),
                    Text(summary,
                        style: TextStyle(
                            color: scheme.onSurfaceVariant, fontSize: 14)),
                  ])),
              if (roomy)
                for (final stage in BikeWorkshopStage.values) ...[
                  const SizedBox(width: 10),
                  _StageCounter(
                      stage: stage,
                      rows: _rows.where((e) => e.stage == stage).toList(),
                      today: _today,
                      selected: _stage == stage,
                      onTap: () => _setStage(_stage == stage ? null : stage)),
                ],
              IconButton(
                  tooltip: 'Actualizar',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _load(forceRefresh: true),
                  style:
                      IconButton.styleFrom(minimumSize: const Size.square(48))),
            ]),
            const SizedBox(height: 16),
          ],
          if (roomy && !compact)
            Row(children: [
              Expanded(child: _buildSearchField(context)),
              const SizedBox(width: 12),
              if (showReview && inline) ...[review, const SizedBox(width: 12)],
              SizedBox(width: 340, child: filters),
              const SizedBox(width: 12),
              SizedBox(width: 302, child: selector)
            ])
          else ...[
            if (!compact) ...[
              _buildSearchField(context),
              const SizedBox(height: 10)
            ],
            if (width >= 680)
              Row(children: [
                Expanded(child: selector),
                const SizedBox(width: 12),
                Expanded(child: filters)
              ])
            else ...[selector, const SizedBox(height: 8), filters],
          ],
          if (showReview && !inline) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: review)
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            _buildErrorBanner(context)
          ],
        ]));
  }

  Widget _buildSearchField(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      key: _searchKey,
      controller: _searchController,
      onChanged: _setQuery,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        constraints: const BoxConstraints(minHeight: 48),
        prefixIcon: const Icon(Icons.search, size: 20),
        hintText: 'Marca, dueño, color, aro 29, plegable, serie o PG',
        filled: true,
        fillColor: theme.colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Limpiar búsqueda',
                onPressed: _clearQuery,
                icon: const Icon(Icons.close, size: 18),
              ),
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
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
              child: Text(
                _error!,
                style: TextStyle(color: roles.warning.onContainer),
              ),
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
}

class _FilterMenu<T extends Object> extends StatelessWidget {
  const _FilterMenu(
      {required this.title,
      required this.options,
      required this.value,
      required this.onSelect});
  final String title;
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T?> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = value != null;
    return Material(
      color: active ? colors.secondaryContainer : colors.surface,
      shape: RoundedRectangleBorder(
          side: BorderSide(
              color: active ? colors.primary : colors.outlineVariant),
          borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<int>(
        key: ValueKey('bike-filter-$title'),
        tooltip: 'Filtrar por ${title.toLowerCase()}',
        position: PopupMenuPosition.under,
        onSelected: (i) =>
            onSelect(i == 0 ? null : options.keys.elementAt(i - 1)),
        itemBuilder: (_) => [
          CheckedPopupMenuItem(
              value: 0,
              checked: !active,
              height: 48,
              child: Text(
                  title == 'Tipo' ? 'Todos los tipos' : 'Todas las etapas')),
          for (final (i, entry) in options.entries.indexed)
            CheckedPopupMenuItem(
                key: ValueKey('bike-filter-option-${entry.key}'),
                value: i + 1,
                checked: value == entry.key,
                height: 48,
                child: Text(entry.value)),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Expanded(
                child: Text(options[value] ?? title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: active
                            ? colors.onSecondaryContainer
                            : colors.onSurface))),
            Icon(Icons.expand_more,
                size: 20,
                color: active
                    ? colors.onSecondaryContainer
                    : colors.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// The same rows and actions at all widths. Build only the visible cards.
class BikeDirectoryResults extends StatelessWidget {
  const BikeDirectoryResults(
      {super.key,
      required this.rows,
      required this.today,
      required this.workshop,
      required this.table,
      required this.board,
      required this.showGroups,
      required this.filtering,
      required this.loading,
      required this.onOpen,
      required this.onOwner,
      required this.onClear,
      required this.onRefresh,
      this.onConfirm,
      this.scrollHeader,
      this.search,
      required this.selection});
  final List<BikeDirectoryEntry> rows;

  /// Lo que se está buscando, para mostrar en cada fila por qué apareció.
  final BikeSearch? search;
  final DateTime today;
  final bool workshop, table, board, showGroups, filtering, loading;
  final void Function(Bike) onOpen;
  final void Function(Customer) onOwner;
  final VoidCallback onClear;
  final Future<void> Function() onRefresh;
  final Widget? scrollHeader;
  final Object selection;
  final ReviewBikeType? onConfirm;
  Widget? _reviewFor(BikeDirectoryEntry row) {
    final doubt = row.typeDoubt;
    if (doubt == null) return null;
    return BikeTypeReviewAction(
        key: ValueKey('bike-review-${row.bike.id}'),
        bike: row.bike,
        doubt: doubt,
        onConfirm: onConfirm);
  }

  @override
  Widget build(BuildContext context) {
    if (board && scrollHeader == null) {
      return _WorkshopBoard(
          groups: groupInWorkshop(rows),
          today: today,
          onOpen: onOpen,
          reviewFor: _reviewFor);
    }
    final counts = <BikeWorkshopStage, int>{};
    if (showGroups) {
      for (final row in rows) {
        if (row.stage case final stage?) {
          counts[stage] = (counts[stage] ?? 0) + 1;
        }
      }
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: ValueKey(selection),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (scrollHeader != null) SliverToBoxAdapter(child: scrollHeader),
          if (loading)
            const SliverFillRemaining(
                hasScrollBody: false, child: Center(child: BrandedLoading()))
          else if (rows.isEmpty)
            SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.pedal_bike,
                          size: 40,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant),
                      const SizedBox(height: 12),
                      Text(
                          filtering
                              ? 'Sin coincidencias'
                              : workshop
                                  ? 'Taller vacío'
                                  : 'Sin bicicletas',
                          style: Theme.of(context).textTheme.titleMedium),
                      if (filtering) ...[
                        const SizedBox(height: 12),
                        VbButton(
                            label: 'Limpiar filtros',
                            onPressed: onClear,
                            density: VbDensity.touch)
                      ],
                    ]))
          else ...[
            if (table)
              SliverToBoxAdapter(child: _WideHeaderRow(workshopView: workshop)),
            SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final stage = row.stage;
                  final group = showGroups &&
                      stage != null &&
                      (index == 0 || rows[index - 1].stage != stage);
                  return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (group)
                            Padding(
                                padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                                child: Semantics(
                                    header: true,
                                    child: Text(
                                        '${stage.label}  ·  ${counts[stage]}',
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800)))),
                          Material(
                            key: ValueKey('bike-row-${row.bike.id}'),
                            color: Theme.of(context).colorScheme.surface,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                    color: VinabikeThemeRoles.of(context)
                                        .hairline)),
                            clipBehavior: Clip.antiAlias,
                            child: table
                                ? _WideRow(
                                    row: row,
                                    hit: search?.match(row.search),
                                    review: _reviewFor(row),
                                    workshopView: workshop,
                                    today: today,
                                    onOpen: () => onOpen(row.bike),
                                    onOpenOwner: row.owner == null
                                        ? null
                                        : () => onOwner(row.owner!))
                                : _CompactRow(
                                    row: row,
                                    hit: search?.match(row.search),
                                    review: _reviewFor(row),
                                    workshopView: workshop,
                                    today: today,
                                    onOpen: () => onOpen(row.bike)),
                          )
                        ],
                      ));
                }),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

class _WideHeaderRow extends StatelessWidget {
  const _WideHeaderRow({required this.workshopView});

  final bool workshopView;

  @override
  Widget build(BuildContext context) {
    final style = BikeModuleText.label(context);
    Text label(String text, {TextAlign align = TextAlign.start}) =>
        Text(text.toUpperCase(), style: style, textAlign: align);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 13, 24, 13),
        child: _WideGrid(
          tile: const SizedBox.shrink(),
          bike: label('Bicicleta'),
          owner: label('Dueño'),
          job: label(workshopView ? 'Trabajo' : 'Último trabajo'),
          when: label(workshopView ? 'Tiempo' : 'Última visita'),
          last: label(workshopView ? 'Monto' : 'Visitas', align: TextAlign.end),
          trailing: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Las mismas columnas para la cabecera y cada fila, repartidas en todo el
/// ancho: lo que crece es el texto (bici, dueño y lo que se pidió).
class _WideGrid extends StatelessWidget {
  const _WideGrid({
    required this.tile,
    required this.bike,
    required this.owner,
    required this.job,
    required this.when,
    required this.last,
    required this.trailing,
  });

  final Widget tile;
  final Widget bike;
  final Widget owner;
  final Widget job;
  final Widget when;
  final Widget last;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 154, child: tile),
        const SizedBox(width: 20),
        Expanded(flex: 23, child: bike),
        const SizedBox(width: 20),
        Expanded(flex: 19, child: owner),
        const SizedBox(width: 20),
        Expanded(flex: 24, child: job),
        const SizedBox(width: 20),
        SizedBox(width: 106, child: when),
        const SizedBox(width: 16),
        SizedBox(width: 84, child: last),
        const SizedBox(width: 12),
        SizedBox(width: 20, child: trailing),
      ],
    );
  }
}

/// «MTB hardtail · Negro · Aro 29». Al buscar, lo que calzó va destacado.
class _BikeSubtitle extends StatelessWidget {
  const _BikeSubtitle(
      {required this.bike, required this.hit, required this.style});

  final Bike bike;
  final BikeSearchHit? hit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final color = bike.color?.trim() ?? '';
    final parts = <(String, bool)>[
      if (bikeTypeLabel(bike) case final type?) (type, hit?.type ?? false),
      if (color.isNotEmpty) (_capitalize(color), hit?.color ?? false),
      if (wheelSizeLabel(bike.wheelSize) case final wheel?)
        (wheel, hit?.wheel ?? false),
      if (!bike.isActive) ('Archivada', false),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    final found = TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontWeight: FontWeight.w800);
    return Text.rich(
      TextSpan(children: [
        for (final (index, (text, matched)) in parts.indexed) ...[
          if (index > 0) const TextSpan(text: ' · '),
          TextSpan(text: text, style: matched ? found : null),
        ],
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// El dato que calzó y que la fila no muestra: «Freno de disco hidráulico».
class _MatchReason extends StatelessWidget {
  const _MatchReason(this.hit);

  final BikeSearchHit hit;

  @override
  Widget build(BuildContext context) {
    if (hit.evidence.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        hit.evidence.join('  ·  '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

String _capitalize(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

Widget _bikeName(BuildContext context, Bike bike, {double size = 17}) {
  final brand = bike.brandText;
  final model = bike.modelText;
  return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (brand.isNotEmpty && model.isNotEmpty)
          Text(brand.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800)),
        Text(
            model.isNotEmpty
                ? model
                : brand.isNotEmpty
                    ? brand
                    : 'Sin modelo',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontFamily: 'Manrope',
                fontWeight: FontWeight.w800,
                fontSize: size,
                height: 1.2,
                letterSpacing: -.35)),
      ]);
}

bool _isClosed(MechanicJob job) =>
    jobStatusPhase(job) == StatusPhase.complete && !_isOpenJob(job);

/// Terminado sigue en el taller; entregado y cancelado ya no piden nada.
bool _isOpenJob(MechanicJob job) {
  final code =
      job.customStatus?.code.trim().toUpperCase() ?? job.status.dbValue;
  return !(code == 'ENTREGADO' ||
      code == 'CANCELADO' ||
      code == 'RETIRO_SIN_SERVICIO' ||
      job.deliveredAt != null);
}

class _WideRow extends StatelessWidget {
  const _WideRow({
    required this.row,
    required this.hit,
    required this.review,
    required this.workshopView,
    required this.today,
    required this.onOpen,
    required this.onOpenOwner,
  });

  final BikeDirectoryEntry row;
  final BikeSearchHit? hit;
  final Widget? review;
  final bool workshopView;
  final DateTime today;
  final VoidCallback onOpen;
  final VoidCallback? onOpenOwner;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final job = workshopView ? row.workshopJob : row.latestJob;
    final days = row.waitingDays(today);
    final faint = TextStyle(fontSize: 13, color: roles.faintForeground);

    final Widget whenCell;
    final Widget lastCell;
    if (workshopView && row.inWorkshop) {
      final late = (days ?? 0) >= _longWaitDays;
      whenCell = Text(
        days == null ? '—' : _waitLabel(days),
        style: TextStyle(
          fontSize: 14,
          fontWeight: late ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
          color:
              late ? roles.warning.accent : theme.colorScheme.onSurfaceVariant,
        ),
      );
      final amount = row.workshopJob?.totalCost ?? 0;
      lastCell = Text(
        amount > 0 ? jobStepMoney(amount) : '—',
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: 14,
          fontWeight: amount > 0 ? FontWeight.w600 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
          color:
              amount > 0 ? theme.colorScheme.onSurface : roles.faintForeground,
        ),
      );
    } else {
      final last = row.lastVisitAt;
      final ago = last == null ? null : calendarDaysBetween(last, today);
      whenCell = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            last == null ? 'Sin visitas' : _shortDate(last, today),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: last == null
                  ? roles.faintForeground
                  : theme.colorScheme.onSurface,
            ),
          ),
          if (ago != null)
            Text(
              switch (ago) {
                0 => 'hoy',
                1 => 'ayer',
                < 60 => 'hace $ago días',
                < 730 => 'hace ${ago ~/ 30} meses',
                _ => 'hace ${ago ~/ 365} años',
              },
              style: faint,
            ),
        ],
      );
      lastCell = Text(
        row.visits == 0 ? '—' : '${row.visits}',
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: row.visits == 0
              ? roles.faintForeground
              : theme.colorScheme.onSurface,
        ),
      );
    }

    final request = job?.clientRequest?.trim();
    final phone = ChileanUtils.formatPhone(row.owner?.phone);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onOpen,
        child: Container(
          constraints: const BoxConstraints(minHeight: 78),
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
          child: _WideGrid(
            tile: SizedBox(height: 118, child: BikePortrait(bike: row.bike)),
            bike: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _bikeName(context, row.bike, size: 19),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: _BikeSubtitle(bike: row.bike, hit: hit, style: faint),
                ),
                if (hit case final hit?) _MatchReason(hit),
                if (review != null) review!,
              ],
            ),
            owner: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onOpenOwner == null)
                  Text('Sin dueño',
                      style:
                          TextStyle(fontSize: 14, color: roles.faintForeground))
                else
                  _OwnerLink(name: row.owner!.name, onTap: onOpenOwner!),
                if (phone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Text(
                      phone,
                      maxLines: 1,
                      style: faint.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            job: job == null
                ? Text('Sin trabajos',
                    style:
                        TextStyle(fontSize: 13.5, color: roles.faintForeground))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(job.jobNumber ?? '—',
                              style: BikeModuleText.code(context)),
                          const SizedBox(width: 12),
                          Flexible(
                            child: BikeJobStatusDot(
                              label: jobStatusLabel(job),
                              color: jobStatusColor(job),
                              muted: _isClosed(job),
                            ),
                          ),
                        ],
                      ),
                      if (request != null && request.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            bikeRequestAsSentence(request),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
            when: whenCell,
            last: lastCell,
            trailing: Icon(Icons.chevron_right,
                size: 20, color: roles.faintForeground),
          ),
        ),
      ),
    );
  }
}

/// Una etapa del taller en la cabecera: cuántas bicis hay y cuántas llevan
/// demasiado. Lleva a «En el taller».
class _StageCounter extends StatelessWidget {
  const _StageCounter({
    required this.stage,
    required this.rows,
    required this.today,
    required this.selected,
    required this.onTap,
  });

  final BikeWorkshopStage stage;
  final List<BikeDirectoryEntry> rows;
  final DateTime today;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final late =
        rows.where((row) => (row.waitingDays(today) ?? 0) >= _longWaitDays);
    final lateCount = late.length;
    return Semantics(
      button: true,
      label: '${stage.label}: ${rows.length}'
          '${lateCount > 0 ? ', $lateCount con $_longWaitDays días o más' : ''}',
      excludeSemantics: true,
      selected: selected,
      onTap: onTap,
      child: Material(
        color: switch (stage) {
          BikeWorkshopStage.toStart => roles.warning.container,
          BikeWorkshopStage.inProgress => roles.info.container,
          BikeWorkshopStage.readyForPickup => roles.success.container,
        },
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? roles.accentBorder
                : theme.colorScheme.outlineVariant,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minWidth: 132, minHeight: 60),
            padding: const EdgeInsets.fromLTRB(14, 8, 16, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${rows.length}',
                  style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: switch (stage) {
                        BikeWorkshopStage.toStart => roles.warning.onContainer,
                        BikeWorkshopStage.inProgress => roles.info.onContainer,
                        BikeWorkshopStage.readyForPickup =>
                          roles.success.onContainer,
                      }),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      stage.label,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      lateCount > 0
                          ? '$lateCount con $_longWaitDays+ días'
                          : 'Al día',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            lateCount > 0 ? FontWeight.w700 : FontWeight.w500,
                        color: lateCount > 0
                            ? roles.warning.accent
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

/// «En el taller» en escritorio: una columna por etapa, como un tablero.
class _WorkshopBoard extends StatelessWidget {
  const _WorkshopBoard({
    required this.groups,
    required this.reviewFor,
    required this.today,
    required this.onOpen,
  });

  final List<({BikeWorkshopStage stage, List<BikeDirectoryEntry> rows})> groups;
  final DateTime today;
  final void Function(Bike bike) onOpen;
  final Widget? Function(BikeDirectoryEntry row) reviewFor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final stage in BikeWorkshopStage.values) ...[
          if (stage != BikeWorkshopStage.values.first)
            const SizedBox(width: 16),
          Expanded(
            child: Builder(builder: (context) {
              final rows = [
                for (final group in groups)
                  if (group.stage == stage) ...group.rows,
              ];
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: roles.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Semantics(
                        header: true,
                        child: Row(
                          children: [
                            Text(stage.label,
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            Text(
                              '${rows.length}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: rows.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text('Sin bicicletas',
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: roles.faintForeground)),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              itemCount: rows.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) => _BoardCard(
                                row: rows[index],
                                review: reviewFor(rows[index]),
                                today: today,
                                onOpen: () => onOpen(rows[index].bike),
                              ),
                            ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

class _BoardCard extends StatelessWidget {
  const _BoardCard({
    required this.row,
    required this.review,
    required this.today,
    required this.onOpen,
  });

  final BikeDirectoryEntry row;
  final Widget? review;
  final DateTime today;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final job = row.workshopJob!;
    final days = row.waitingDays(today) ?? 0;
    final late = days >= _longWaitDays;
    final request = job.clientRequest?.trim();
    final owner = row.owner?.name.trim();
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: late ? roles.warning.border : theme.colorScheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                      width: 124,
                      height: 100,
                      child: BikePortrait(bike: row.bike)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _bikeName(context, row.bike),
                        const SizedBox(height: 2),
                        Text(
                          owner == null || owner.isEmpty ? 'Sin dueño' : owner,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (review != null) review!,
              if (request != null && request.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  bikeRequestAsSentence(request),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(job.jobNumber ?? '—',
                      style: BikeModuleText.code(context)),
                  const SizedBox(width: 10),
                  Flexible(
                    child: BikeJobStatusDot(
                      label: jobStatusLabel(job),
                      color: jobStatusColor(job),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: late
                          ? roles.warning.container
                          : theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _waitLabel(days),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: late
                            ? roles.warning.onContainer
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OwnerLink extends StatelessWidget {
  const _OwnerLink({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: 'Abrir cliente',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
          child: Text(
            name.trim().isEmpty ? 'Cliente sin nombre' : name.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: theme.colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _CompactRow extends StatelessWidget {
  const _CompactRow(
      {required this.row,
      required this.hit,
      required this.review,
      required this.workshopView,
      required this.today,
      required this.onOpen});
  final BikeDirectoryEntry row;
  final BikeSearchHit? hit;
  final Widget? review;
  final bool workshopView;
  final DateTime today;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final job = workshopView ? row.workshopJob : row.latestJob;
    final days = row.waitingDays(today);
    final late = workshopView && (days ?? 0) >= _longWaitDays;
    final last = row.lastVisitAt;
    final detail = workshopView && days != null
        ? _waitLabel(days)
        : last == null
            ? 'Sin visitas'
            : _shortDate(last, today);
    final muted = TextStyle(
        fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return InkWell(
        onTap: onOpen,
        child: LayoutBuilder(builder: (context, box) {
          final tablet = box.maxWidth >= 560;
          final w = tablet ? 156.0 : (box.maxWidth * .33).clamp(94.0, 132.0);
          return Padding(
              padding: EdgeInsets.all(tablet ? 16 : 12),
              child: Row(children: [
                SizedBox(
                    width: w,
                    height: w * 2 / 3 + 18,
                    child: BikePortrait(bike: row.bike)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      _bikeName(context, row.bike, size: tablet ? 20 : 17),
                      _BikeSubtitle(bike: row.bike, hit: hit, style: muted),
                      if (hit case final hit?) _MatchReason(hit),
                      const SizedBox(height: 6),
                      Text(row.owner?.name ?? 'Sin dueño',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Row(children: [
                        if (job != null) ...[
                          Flexible(
                              child: BikeJobStatusDot(
                                  label: jobStatusLabel(job),
                                  color: jobStatusColor(job),
                                  muted: _isClosed(job),
                                  fontSize: 12)),
                          const SizedBox(width: 8),
                        ],
                        Text(detail,
                            style: late
                                ? muted.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: roles.warning.accent)
                                : muted),
                      ]),
                      if (review != null) review!,
                    ])),
                if (tablet) ...[
                  const SizedBox(width: 16),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(job?.jobNumber ?? 'Sin trabajos',
                            style: BikeModuleText.code(context)),
                        if (job?.clientRequest?.trim().isNotEmpty == true)
                          Text(bikeRequestAsSentence(job!.clientRequest!),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: muted),
                      ])),
                  Icon(Icons.chevron_right, color: roles.faintForeground),
                ],
              ]));
        }));
  }
}
