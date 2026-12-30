import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../modules/accounting/services/financial_projection_refresh_coordinator.dart';
import '../../modules/accounting/services/financial_reports_service.dart';
import '../home/answer_order.dart';
import '../home/home_deliveries.dart';
import '../home/home_finance_controller.dart';
import '../home/home_money.dart';
import '../home/home_operations_controller.dart';
import '../home/home_queues.dart';
import '../home/home_range.dart';
import '../home/worker_weeks.dart';
import '../home/widgets/home_attention_band.dart';
import '../home/widgets/home_finance_view.dart';
import '../home/widgets/home_operations_view.dart';
import '../home/widgets/worker_weeks_view.dart';
import '../models/current_user_profile.dart';
import '../services/current_user_profile_service.dart';
import '../services/database_service.dart';
import '../services/strategic_dashboard_service.dart';
import '../utils/responsive_viewport.dart';
import '../widgets/main_layout.dart';

/// Las tres vistas del Inicio.
enum HomeView { finance, shop, products }

/// El Inicio (dueño, 2026-12-18: el lienzo de GPT, «está mejor de lo que ya
/// había antes»): arriba lo que hay que atender hoy y debajo Finanzas, Taller y
/// Productos. Sin saludo ni grilla de módulos.
///
/// Finanzas es de quien administra la contabilidad del taller: sin esa
/// autoridad la pestaña no aparece y el Inicio abre en Taller. A quien trabaja
/// ahí sin administrarla, lo primero que se le muestra es su semana
/// ([homeOpensOnWorkerWeeks]).
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  HomeQueues? _queues;
  bool _queuesFailed = false;
  final _queuesOrder = AnswerOrder();
  bool _queuesAsked = false;
  HomeView? _view;
  HomeFinanceController? _finance;
  HomeOperationsController? _operations;
  WorkerWeeksController? _work;
  String? _workOwner;
  AppLifecycleListener? _workLifecycle;
  FinancialProjectionRefreshCoordinator? _coordinator;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;
  bool _surfaceActive = true;
  bool _queuesStale = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final coordinator = _readCoordinator();
    if (!identical(coordinator, _coordinator)) {
      _coordinator = coordinator;
      unawaited(_signals?.cancel());
      _signals = coordinator.signals.listen(_onProjectionChanged);
      _finance?.dispose();
      _operations?.dispose();
      _finance = null;
      _operations = null;
      if (_view != null) _ensureViewLoaded(_view!);
    }
    final wasActive = _surfaceActive;
    _surfaceActive = TickerMode.of(context);
    if (!_queuesAsked) {
      unawaited(_loadQueues());
    } else if (!wasActive && _surfaceActive && _queuesStale) {
      // De vuelta al Inicio desde otra pestaña del espacio de trabajo.
      unawaited(_loadQueues());
      unawaited(_work?.resume());
    } else if (wasActive && !_surfaceActive) {
      _queuesStale = true;
    }
  }

  FinancialProjectionRefreshCoordinator _readCoordinator() {
    try {
      return context.read<FinancialProjectionRefreshCoordinator>();
    } on ProviderNotFoundException {
      return FinancialProjectionRefreshCoordinator.fallback;
    }
  }

  @override
  void dispose() {
    unawaited(_signals?.cancel());
    _finance?.dispose();
    _operations?.dispose();
    _dropWork();
    super.dispose();
  }

  void _dropWork() {
    _workLifecycle?.dispose();
    _work?.dispose();
    _workLifecycle = null;
    _work = null;
    _workOwner = null;
  }

  /// Las semanas de quien está en la app, o `null` si su Inicio es otro. Se
  /// leen de nuevo al volver a la app: en el teléfono queda abierta de un día
  /// para otro.
  WorkerWeeksController? _workController(CurrentUserProfile? profile) {
    if (!homeOpensOnWorkerWeeks(profile)) {
      if (_work != null) _dropWork();
      return null;
    }
    final owner = '${profile!.tenantId}/${profile.employee!.id}';
    if (_work != null && _workOwner == owner) return _work;
    _dropWork();
    final work = _work = WorkerWeeksController(
      load: WorkerWeeksService(context.read<DatabaseService>()).load,
    );
    _workOwner = owner;
    _workLifecycle =
        AppLifecycleListener(onResume: () => unawaited(work.resume()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(work.load()));
    return work;
  }

  /// Lo que falta cobrar cambia con un pago; un taller nuevo, con todo.
  void _onProjectionChanged(FinancialProjectionRefreshSignal signal) {
    if (!mounted) return;
    if (signal.changes.contains(FinancialProjectionChangeKind.tenantScope)) {
      _queuesOrder.drop();
      setState(() => _queues = null);
    }
    if (_surfaceActive) {
      unawaited(_loadQueues());
    } else {
      _queuesStale = true;
    }
  }

  Future<void> _loadQueues() async {
    final request = _queuesOrder.ask();
    _queuesAsked = true;
    _queuesStale = false;
    if (_queuesFailed) setState(() => _queuesFailed = false);
    try {
      final queues =
          await HomeQueuesService(context.read<DatabaseService>()).load();
      if (!mounted || !_queuesOrder.show(request)) return;
      setState(() {
        _queues = queues;
        _queuesFailed = false;
      });
    } catch (error) {
      if (!mounted || !_queuesOrder.isLast(request)) return;
      debugPrint('Home queues failed: $error');
      setState(() => _queuesFailed = true);
    }
  }

  /// Un trabajo se abre encima del Inicio; al volver, la franja se lee de nuevo.
  Future<void> _openJob(String jobId) async {
    if (jobId.isEmpty) return;
    await context.push('/taller/pegas/$jobId');
    if (mounted) unawaited(_loadQueues());
  }

  HomeFinanceController _financeController() {
    final existing = _finance;
    if (existing != null) return existing;
    final preferences = HomePreferencesService(context.read<DatabaseService>());
    return _finance = HomeFinanceController(
      loader: HomeMoneyLoader(context.read<FinancialReportsService>()),
      loadPreferences: preferences.load,
      saveRange: preferences.saveChartRange,
      saveBasis: preferences.saveMoneyBasis,
      today: StrategicDashboardService.businessToday,
      coordinator: _coordinator,
    );
  }

  HomeOperationsController _operationsController() {
    return _operations ??= HomeOperationsController(
      loadMetrics: (window) =>
          StrategicDashboardService(context.read<DatabaseService>())
              .load(window: window),
      loadDeliveries: (today) =>
          HomeDeliveriesService(context.read<DatabaseService>())
              .load(today: today),
      today: StrategicDashboardService.businessToday,
      coordinator: _coordinator,
    );
  }

  void _ensureViewLoaded(HomeView view) {
    switch (view) {
      case HomeView.finance:
        unawaited(_financeController().start());
      case HomeView.shop:
      case HomeView.products:
        _operationsController().ensureLoaded();
    }
  }

  void _select(HomeView view) {
    if (_view == view) return;
    setState(() => _view = view);
    _ensureViewLoaded(view);
  }

  @override
  Widget build(BuildContext context) {
    final (profile, arriving) = _readProfile(context);
    final views = homeViewsFor(profile, arriving: arriving);
    final work = _workController(profile);
    var view = views == null ? null : _view;
    if (views != null && (view == null || !views.contains(view))) {
      view = views.first;
      _view = view;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureViewLoaded(_view!);
      });
    }
    final compactShell = ResponsiveViewport.usesCompactShell(context);
    final today = StrategicDashboardService.businessToday();

    return MainLayout(
      title: 'Inicio',
      compactHeader: MainLayoutCompactHeader(
        title: 'Inicio',
        contextLine: _shortDate(today),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final layout = width >= 900
            ? HomeLayout.wide
            : width >= 670
                ? HomeLayout.medium
                : HomeLayout.phone;
        final phone = layout == HomeLayout.phone;
        // Todo el ancho, sin un máximo: el dueño estira la ventana y el
        // Inicio la ocupa entera (2026-12-18).
        final side = phone ? 12.0 : (width * 0.02).clamp(20.0, 32.0);
        final financeController = views?.contains(HomeView.finance) ?? false
            ? _financeController()
            : null;
        final operations = _operationsController();

        final Widget content;
        switch (view) {
          case null:
            content = const SizedBox.shrink();
          case HomeView.finance:
            content = HomeFinanceView(
              userId: profile?.userId,
              controller: financeController!,
              layout: layout,
              viewportHeight: MediaQuery.sizeOf(context).height,
            );
          case HomeView.shop:
            content = HomeWorkshopView(
              controller: operations,
              queues: _queues,
              layout: layout,
            );
          case HomeView.products:
            content = HomeProductsView(controller: operations, layout: layout);
        }

        // Los selectores de Finanzas viven en la tarjeta del gráfico; Taller y
        // Productos sólo dicen su período.
        final Widget? controls = view == null || view == HomeView.finance
            ? null
            : HomeOperationsPeriod(controller: operations);

        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              _loadQueues(),
              if (work != null) work.load(),
              if (view == HomeView.finance) financeController!.refresh(),
              if (view != null && view != HomeView.finance) operations.load(),
            ]);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              side,
              compactShell ? 12 : 26,
              side,
              phone ? 24 : 32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compactShell) ...[
                  _Heading(today: today),
                  const SizedBox(height: 16),
                ],
                if (work != null) ...[
                  WorkerWeeksView(controller: work),
                  SizedBox(height: phone ? 14 : 18),
                ],
                HomeAttentionBand(
                  queues: _queues,
                  compact: phone,
                  failed: _queuesFailed,
                  onRetry: _loadQueues,
                  onOpenJob: (id) => unawaited(_openJob(id)),
                ),
                SizedBox(height: phone ? 8 : 10),
                if (views != null && view != null)
                  _ViewBar(
                    views: views,
                    selected: view,
                    phone: phone,
                    onSelect: _select,
                    controls: controls,
                  ),
                SizedBox(height: phone ? 14 : 18),
                content,
              ],
            ),
          ),
        );
      }),
    );
  }

  /// Quién abrió el ERP, y si todavía viene en camino.
  static (CurrentUserProfile?, bool) _readProfile(BuildContext context) {
    try {
      final session = context.watch<CurrentUserProfileService>();
      return (session.profile, session.isLoading);
    } on ProviderNotFoundException {
      return (null, false);
    }
  }
}

/// Las vistas del Inicio de quien lo abrió. Nulo mientras no se sabe quién es:
/// a un mecánico le partía en Finanzas un instante y la base le negaba los
/// números (2026-12-30). Si no se pudo saber, se ofrece todo y la base decide
/// (42501 → «Lo ve quien…»).
@visibleForTesting
List<HomeView>? homeViewsFor(
  CurrentUserProfile? profile, {
  required bool arriving,
}) {
  if (profile == null && arriving) return null;
  return [
    if (profile?.canAccessAccounting ?? true) HomeView.finance,
    HomeView.shop,
    HomeView.products,
  ];
}

const _weekdaysLong = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];

const _monthsLong = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// «Viernes 18 de diciembre de 2026».
String _longDate(DateTime day) =>
    '${_weekdaysLong[day.weekday - 1]} ${day.day} de ${_monthsLong[day.month - 1]} de ${day.year}';

/// «Vie 18 dic 2026».
String _shortDate(DateTime day) =>
    '${_weekdaysLong[day.weekday - 1].substring(0, 3)} ${homeDayShort(day)} ${day.year}';

class _Heading extends StatelessWidget {
  const _Heading({required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Inicio',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 27,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          _longDate(today),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ViewBar extends StatelessWidget {
  const _ViewBar({
    required this.views,
    required this.selected,
    required this.phone,
    required this.onSelect,
    required this.controls,
  });

  final List<HomeView> views;
  final HomeView selected;
  final bool phone;
  final ValueChanged<HomeView> onSelect;
  final Widget? controls;

  static String _label(HomeView view) => switch (view) {
        HomeView.finance => 'Finanzas',
        HomeView.shop => 'Taller',
        HomeView.products => 'Productos',
      };

  void _step(int delta) {
    final index = views.indexOf(selected);
    final next = (index + delta) % views.length;
    onSelect(views[next < 0 ? next + views.length : next]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tabs = Semantics(
      container: true,
      label: 'Vistas de Inicio',
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        },
        child: Row(
          mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (final view in views)
              phone
                  ? Expanded(child: _tab(context, view))
                  : Padding(
                      padding: const EdgeInsets.only(right: 26),
                      child: _tab(context, view),
                    ),
          ],
        ),
      ),
    );

    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
            child: tabs,
          ),
          if (controls != null) ...[
            const SizedBox(height: 12),
            Center(child: controls!),
          ],
        ],
      );
    }
    // Una línea fina de lado a lado; la pestaña elegida la subraya.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          tabs,
          const Spacer(),
          if (controls != null) Flexible(child: controls!),
        ],
      ),
    );
  }

  Widget _tab(BuildContext context, HomeView view) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = view == selected;
    return Semantics(
      selected: active,
      button: true,
      label: _label(view),
      excludeSemantics: true,
      onTap: () => onSelect(view),
      child: InkWell(
        onTap: () => onSelect(view),
        borderRadius: BorderRadius.circular(6),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: phone ? 48 : 44),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: phone ? 4 : 2),
                child: Text(
                  _label(view),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: phone ? 15 : 14.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    letterSpacing: -0.1,
                    color: active ? scheme.onSurface : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Positioned(
                left: phone ? 18 : 0,
                right: phone ? 18 : 0,
                bottom: 0,
                height: 3,
                child: AnimatedOpacity(
                  opacity: active ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
