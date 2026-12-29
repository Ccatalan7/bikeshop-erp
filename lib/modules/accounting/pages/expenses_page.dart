import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/list_pager.dart';
import '../../../shared/services/list_reader.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_date_range_picker.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/expense_page.dart';
import '../services/expense_list_reader.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../widgets/expense_rows.dart';

final NumberFormat _count = NumberFormat.decimalPattern('es_CL');

/// Los gastos por mes (`/accounting/expenses`), rehechos el 2026-12-29.
///
/// Los 349 de la historia están todos pagados: las tarjetas de «Pendiente»,
/// «Programado» y «Parcial» dieron siempre $0 y los filtros de estado nunca
/// separaron nada. A la vista quedan el mes con su total y qué fue cada gasto; lo
/// que falte pagar aparece arriba sólo si existe. Contrato:
/// docs/architecture/canonical-ui-surfaces.md («Gastos»).
///
/// Sale con `company_settings.new_screens` = «gastos»; si no, la de siempre
/// (`ExpenseListPage`).
class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, this.startsEntry = false, this.fetch});

  /// Se abrió para anotar uno: el panel de la derecha parte abierto.
  final bool startsEntry;

  @visibleForTesting
  final Future<ExpensePage> Function(ExpensePageQuery query, int page)? fetch;

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final ListPager<ExpensePageQuery, ExpensePage, ExpenseRow> _pager =
      ListPager(
    pageSize: ExpensePageQuery.size,
    fetch: widget.fetch ??
        ExpenseListReader(ListReader(
                context.read<DatabaseService>(), context.read<TenantService>()))
            .fetch,
    changed: _received,
    failed: _failed,
    idle: () => _refresh.idle(),
  );
  late final ListRefresh _refresh =
      ListRefresh(pager: _pager, refresh: _load);
  StreamSubscription<FinancialProjectionRefreshSignal>? _changes;

  String _typed = '';
  ({String id, String name})? _kind;
  DateTimeRange? _range;
  bool _owed = false;

  /// Con otro filtro la lista vuelve arriba, pero sólo cuando llega.
  bool _toTop = false;
  String? _error;

  /// Los días con sus sueldos a la vista.
  final _opened = <String>{};

  static const _moving = {
    FinancialProjectionChangeKind.expense,
    FinancialProjectionChangeKind.expensePayment,
    FinancialProjectionChangeKind.payroll,
    FinancialProjectionChangeKind.revalidation,
    FinancialProjectionChangeKind.tenantScope,
  };

  ExpensePageQuery get _query => ExpensePageQuery(
        search: _typed,
        kind: _kind?.id,
        from: _range?.start,
        to: _range?.end,
        owed: _owed,
      );

  @override
  void initState() {
    super.initState();
    if (widget.startsEntry) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _new();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _changes ??= (context.read<FinancialProjectionRefreshCoordinator?>() ??
            FinancialProjectionRefreshCoordinator.fallback)
        .signals
        .listen((signal) {
      if (signal.changes.any(_moving.contains)) _refresh.notice();
    });
    _refresh.setVisible(Visibility.of(context) && TickerMode.of(context));
  }

  @override
  void dispose() {
    _changes?.cancel();
    _refresh.dispose();
    _pager.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({Duration delay = Duration.zero}) {
    if (!_refresh.visible) {
      _refresh.local();
      return Future.value();
    }
    return _pager.request(_query, _toTop ? 1 : _pager.target, delay: delay);
  }

  void _received() {
    if (_toTop) {
      _toTop = false;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    setState(() => _error = null);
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
    debugPrint('expenses page failed: $error');
    setState(() => _error = 'No se pudieron leer los gastos');
  }

  void _filter(VoidCallback change, {Duration delay = Duration.zero}) {
    setState(() {
      change();
      _toTop = true;
      _error = null;
    });
    unawaited(_load(delay: delay));
  }

  void _type(String value) {
    final text = value.trim();
    if (text == _typed) return;
    _filter(() => _typed = text,
        delay:
            text.isEmpty ? Duration.zero : const Duration(milliseconds: 250));
  }

  void _clear() {
    _search.clear();
    _filter(() {
      _typed = '';
      _kind = null;
      _range = null;
      _owed = false;
    });
  }

  void _open(ExpenseItem item) =>
      context.push('/accounting/expenses/${item.id}');

  /// En el computador se anota al lado, con la lista a la vista.
  void _new() {
    if (ResponsiveViewport.usesCompactShell(context)) {
      context.push('/accounting/expenses/new');
    } else {
      context.read<RightToolbarService>().openTool(ToolbarTool.expenses);
    }
  }

  Future<void> _chooseKind(BuildContext anchor) async {
    final page = _pager.current;
    if (page == null) return;
    final chosen = await showVbSurface<({String? id, String name})>(
      anchorContext: anchor,
      title: 'Categoría',
      minWidth: 320,
      builder: (_) => _Kinds(
        kinds: page.kinds,
        chosen: _kind?.id,
        onAccounts: page.keepsTheBooks
            ? () => context.push('/accounting/accounts')
            : null,
      ),
    );
    if (chosen == null || !mounted || chosen.id == _kind?.id) return;
    final id = chosen.id;
    _filter(() => _kind = id == null ? null : (id: id, name: chosen.name));
  }

  Future<void> _chooseDates(BuildContext anchor) async {
    final today = _pager.current?.today ?? DateUtils.dateOnly(DateTime.now());
    final chosen = await showVbDateRangePicker(
      anchorContext: anchor,
      title: 'Fechas',
      initialRange: _range ??
          DateTimeRange(start: DateTime(today.year, today.month), end: today),
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year + 1, 12, 31),
      presets: _presets(today),
      today: today,
    );
    if (chosen == null || !mounted || chosen == _range) return;
    _filter(() => _range = chosen);
  }

  static List<VbDateRangePreset> _presets(DateTime today) {
    VbDateRangePreset one(String label, DateTime start, DateTime end) =>
        VbDateRangePreset(
            label: label, range: DateTimeRange(start: start, end: end));
    final month = DateTime(today.year, today.month);
    return [
      one('Este mes', month, today),
      one('Mes anterior', DateTime(today.year, today.month - 1),
          DateTime(today.year, today.month, 0)),
      one('Últimos 3 meses', DateTime(today.year, today.month - 2), today),
      one('Este año', DateTime(today.year), today),
      one('Año anterior', DateTime(today.year - 1),
          DateTime(today.year - 1, 12, 31)),
    ];
  }

  String get _rangeName {
    final range = _range!;
    final today = _pager.current?.today ?? DateTime.now();
    for (final preset in _presets(DateUtils.dateOnly(today))) {
      if (preset.range == range) return preset.label;
    }
    String day(DateTime date, [String pattern = 'd MMM']) =>
        DateFormat(date.year == today.year ? pattern : '$pattern yyyy', 'es')
            .format(date)
            .replaceAll('.', '');
    final (:start, :end) = (start: range.start, end: range.end);
    if (DateUtils.isSameDay(start, end)) return day(start);
    return DateUtils.isSameMonth(start, end)
        ? '${start.day} – ${day(end)}'
        : '${day(start)} – ${day(end)}';
  }

  // ───────────── La página ─────────────

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final scheme = Theme.of(context).colorScheme;
    final page = _pager.current;
    return MainLayout(
      title: 'Gastos',
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: 'Gastos',
              contextLine: _said(page),
              search: MainLayoutCompactSearch(
                fieldKey: const ValueKey('expenses-search'),
                controller: _search,
                onChanged: _type,
                onClear: () => _type(''),
                hintText: 'Qué fue, proveedor o monto',
              ),
            )
          : null,
      body: ColoredBox(
        color: scheme.surface,
        child: LayoutBuilder(builder: (context, box) {
          final room = ExpenseRoom.of(box.maxWidth);
          return Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (compact) _filters(room) else _header(context, box.maxWidth),
              if (_error != null) _errorLine(context, room),
              if (_pager.shown?.isFiltered ?? false) _found(context, room),
              Expanded(child: _list(context, room, compact: compact)),
            ]),
            if (compact)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  key: const ValueKey('expenses-new'),
                  heroTag: null,
                  onPressed: _new,
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                  icon: const Icon(Icons.add),
                  label: const Text('Nuevo gasto'),
                ),
              ),
          ]);
        }),
      ),
    );
  }

  String _said(ExpensePage? page) => page == null
      ? (_error == null ? 'Cargando…' : 'Sin leer')
      : '${_count.format(page.all)} anotados';

  Widget _header(BuildContext context, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text('Gastos',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800)),
        ),
        Text(_said(_pager.current),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final search = VbSearchField(
      fieldKey: const ValueKey('expenses-search'),
      controller: _search,
      hint: 'Buscar por qué fue, proveedor o monto',
      semanticLabel: 'Buscar gastos',
      height: 42,
      onChanged: _type,
      onClear: () => _type(''),
    );
    final create = VbButton(
      key: const ValueKey('expenses-new'),
      label: 'Nuevo gasto',
      icon: Icons.add,
      density: VbDensity.comfortable,
      onPressed: _new,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: width < 860
          ? Column(children: [
              Row(children: [Expanded(child: name), create]),
              const SizedBox(height: 10),
              Row(children: [Expanded(child: search), ..._choices()]),
            ])
          : Row(children: [
              name,
              const SizedBox(width: 28),
              Expanded(child: search),
              ..._choices(),
              const SizedBox(width: 12),
              create,
            ]),
    );
  }

  Widget _filters(ExpenseRoom room) => Padding(
        padding: EdgeInsets.fromLTRB(room.side - 8, 4, room.side, 0),
        child: Wrap(children: _choices()),
      );

  /// Lo que separa los gastos de verdad: en qué, cuándo y, si hay, qué falta
  /// pagar. Con relleno, está puesto.
  List<Widget> _choices() {
    final owed = _pager.current;
    return [
      const SizedBox(width: 6),
      _Choice(
        key: const ValueKey('expenses-kind'),
        label: _kind?.name ?? 'Categoría',
        isOn: _kind != null,
        onTap: _chooseKind,
      ),
      const SizedBox(width: 6),
      _Choice(
        key: const ValueKey('expenses-dates'),
        label: _range == null ? 'Fechas' : _rangeName,
        isOn: _range != null,
        onTap: _chooseDates,
      ),
      if (_owed || (owed?.owedCount ?? 0) > 0) ...[
        const SizedBox(width: 6),
        VbButton(
          key: const ValueKey('expenses-owed'),
          label: 'Por pagar ${jobStepMoney(owed?.owedTotal ?? 0)}',
          variant: _owed ? VbButtonVariant.secondary : VbButtonVariant.text,
          onPressed: () => _filter(() => _owed = !_owed),
        ),
      ],
    ];
  }

  /// Cuántos calzan y cuánto suman.
  Widget _found(BuildContext context, ExpenseRoom room) {
    final theme = Theme.of(context);
    final page = _pager.current!;
    return Padding(
      padding: EdgeInsets.fromLTRB(room.side, 6, room.side - 8, 0),
      child: Row(children: [
        Expanded(
          child: Text(
            [
              page.count == 1
                  ? '1 gasto'
                  : '${_count.format(page.count)} gastos',
              if (page.sum != null) jobStepMoney(page.sum!),
            ].join(' · '),
            style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
        VbButton(
          key: const ValueKey('expenses-clear'),
          label: 'Limpiar',
          variant: VbButtonVariant.text,
          onPressed: _clear,
        ),
      ]),
    );
  }

  Widget _errorLine(BuildContext context, ExpenseRoom room) {
    final tone = VinabikeThemeRoles.of(context).warning;
    return Semantics(
      liveRegion: true,
      child: Container(
        color: tone.container,
        padding: EdgeInsets.fromLTRB(room.side, 4, room.side - 8, 4),
        child: Row(children: [
          Expanded(
            child: Text(
              _pager.current == null
                  ? _error!
                  : '$_error. Se ve lo último que llegó',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: tone.onContainer),
            ),
          ),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.text,
            onPressed: _load,
          ),
        ]),
      ),
    );
  }

  // ───────────── La lista ─────────────

  Widget _list(BuildContext context, ExpenseRoom room,
      {required bool compact}) {
    final page = _pager.current;
    if (page == null) {
      return _error == null && _refresh.visible
          ? const Center(child: BrandedLoading())
          : const SizedBox.shrink();
    }
    final rows = ListView.builder(
      key: const PageStorageKey('expenses'),
      controller: _scroll,
      physics: compact ? const AlwaysScrollableScrollPhysics() : null,
      padding: EdgeInsets.only(bottom: compact ? 96 : 32),
      itemCount: page.total == 0 ? 1 : page.total,
      itemBuilder: (context, index) => page.total == 0
          ? _empty(context)
          : _row(index, page: page, room: room),
    );
    return compact ? RefreshIndicator(onRefresh: _load, child: rows) : rows;
  }

  Widget _row(int index,
      {required ExpensePage page, required ExpenseRoom room}) {
    if (_refresh.visible && !_toTop) _pager.visit(index);
    final row = _pager.row(index);
    if (row == null) {
      return SizedBox(height: room == ExpenseRoom.narrow ? 64 : 47);
    }
    final view = ExpenseRowView(
      row: row,
      room: room,
      isOpen: _opened.contains(row.key),
      onToggle: () => setState(() {
        if (!_opened.remove(row.key)) _opened.add(row.key);
      }),
      onOpen: _open,
    );
    if (!row.opensMonth) return view;
    final isNow = DateUtils.isSameMonth(row.day, page.today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpenseMonthHeader(
          month: row.month,
          today: page.today,
          room: room,
          figures: page.monthOf(row.day),
          previous: isNow
              ? page.monthOf(DateTime(page.today.year, page.today.month - 1))
              : null,
          isFirst: index == 0,
        ),
        view,
      ],
    );
  }

  Widget _empty(BuildContext context) {
    final filtered = _pager.shown?.isFiltered ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
      child: Text(
        filtered ? 'Ningún gasto calza' : 'Todavía no hay gastos',
        textAlign: TextAlign.center,
        style: Theme.of(context)
            .textTheme
            .bodyLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Un filtro: en tinta, sin poner; con relleno, puesto.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.isOn,
    required this.onTap,
  });

  final String label;
  final bool isOn;
  final Future<void> Function(BuildContext anchor) onTap;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 230),
        child: Builder(
          builder: (anchor) => VbButton(
            label: label,
            trailingIcon: Icons.keyboard_arrow_down,
            variant: isOn ? VbButtonVariant.secondary : VbButtonVariant.text,
            onPressed: () => onTap(anchor),
          ),
        ),
      );
}

/// En qué se fue la plata, de más a menos, como «Gastos por categoría» de
/// Inicio.
class _Kinds extends StatelessWidget {
  const _Kinds({required this.kinds, required this.chosen, this.onAccounts});

  final List<ExpenseKind> kinds;
  final String? chosen;

  /// Sus nombres se cambian en el plan de cuentas.
  final VoidCallback? onAccounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()]);
    Widget one(String? id, String name, {int? count, double? total}) {
      final isChosen = id == chosen;
      return InkWell(
        key: ValueKey('expenses-kind-${id ?? 'all'}'),
        onTap: () => Navigator.of(context).pop((id: id, name: name)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              minHeight: vbSurfaceIsTouchHost(context) ? 48 : 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Expanded(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                        color: isChosen ? scheme.primary : null,
                        fontWeight: isChosen ? FontWeight.w700 : null)),
              ),
              if (count != null) ...[
                const SizedBox(width: 12),
                Text(_count.format(count), style: quiet),
              ],
              if (total != null)
                SizedBox(
                  width: 104,
                  child: Text(jobStepMoney(total),
                      textAlign: TextAlign.right, style: quiet),
                ),
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          one(null, 'Todas'),
          for (final kind in kinds)
            one(kind.id, kind.name, count: kind.count, total: kind.total),
          if (onAccounts != null) ...[
            const Divider(height: 13),
            InkWell(
              key: const ValueKey('expenses-accounts'),
              onTap: () {
                Navigator.of(context).pop();
                onAccounts!();
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Text('Plan de cuentas', style: quiet),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
