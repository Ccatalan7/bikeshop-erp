import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../models/month_review.dart';
import '../models/month_review_copy.dart';
import '../services/cash_count_service.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../services/month_review_service.dart';
import '../widgets/cash_page_header.dart';
import '../widgets/month_review_view.dart';

/// Contabilidad › Resultado del mes: cuánto quedó, por qué y qué falta para
/// creerle.
class MonthReviewPage extends StatefulWidget {
  const MonthReviewPage({
    super.key,
    this.month,
    this.service,
    this.includeWorkspaceShell = true,
  });

  /// El mes que se abrió desde «Hoy» (`2026-11`). Sin él, el último que terminó.
  final String? month;

  /// Costuras de prueba: los datos y la página sin el marco del ERP.
  final MonthReviewService? service;
  final bool includeWorkspaceShell;

  static const String route = '/accounting/months';

  /// La página en ese mes.
  static String routeFor(DateTime month) => '$route?month=${monthCode(month)}';

  @override
  State<MonthReviewPage> createState() => _MonthReviewPageState();
}

class _MonthReviewPageState extends State<MonthReviewPage>
    with WidgetsBindingObserver {
  late final MonthReviewService _service =
      widget.service ?? MonthReviewService();
  MonthReview? _review;
  Object? _error;

  /// El que se pidió. Nulo mientras nadie elige: manda la base.
  late DateTime? _month = monthFrom(widget.month);
  int _reads = 0;
  StreamSubscription<Object?>? _accounting;
  Timer? _rereading;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CashCountService.changes.addListener(_reread);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_accounting != null) return;
    try {
      _accounting = context
          .read<FinancialProjectionRefreshCoordinator>()
          .signals
          .listen((_) => _reread());
    } on ProviderNotFoundException {
      // Sin el bus contable, la página se lee igual al volver a ella.
    }
  }

  @override
  void didUpdateWidget(MonthReviewPage old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _pick(monthFrom(widget.month));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CashCountService.changes.removeListener(_reread);
    _rereading?.cancel();
    unawaited(_accounting?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reread();
  }

  /// Un gasto son varios asientos juntos: se lee una vez.
  void _reread() {
    _rereading?.cancel();
    _rereading = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_load());
    });
  }

  void _pick(DateTime? month) {
    if (month != null && month == _month) return;
    setState(() => _month = month);
    unawaited(_load());
  }

  Future<void> _load() async {
    final read = ++_reads;
    MonthReview? review;
    Object? failure;
    try {
      review = await _service.load(month: _month);
    } catch (error) {
      debugPrint('[Month] load failed: $error');
      failure = error;
    }
    // Si mientras tanto se pidió otro mes, éste ya no se muestra.
    if (!mounted || read != _reads) return;
    final kept = _review?.detail?.month;
    setState(() {
      _review = review ?? _review;
      _error = failure;
      // El que no cargó no se queda elegido sobre las cifras de otro.
      _month = review == null ? kept ?? _month : review.detail?.month ?? _month;
    });
    if (failure != null && kept != null) {
      showSaveFailure(context, failure, failed: 'No cargó');
    }
  }

  Future<bool> _accept(DateTime month) async {
    try {
      await _service.accept(month);
    } catch (error) {
      debugPrint('[Month] accept failed: $error');
      if (mounted) showSaveFailure(context, error, failed: 'No se guardó');
      return false;
    }
    await _load();
    return true;
  }

  Future<void> _open(String route) async {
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
    if (mounted) unawaited(_load());
  }

  void _close() => ReturnNavigation.close(context, fallbackRoute: '/dashboard');

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final opened = GoRouter.maybeOf(context)?.canPop() ?? false;
    final review = _review;
    final detail = review?.detail;
    final closed =
        detail == null || detail.month != _month ? null : detail.closedAt;
    final body = MonthReviewView(
      review: review,
      selected: _month,
      error: _error,
      onPick: _pick,
      onRefresh: _load,
      onOpenRoute: (route) => unawaited(_open(route)),
      onAccept: _accept,
      header: compact
          ? null
          : CashPageHeader(
              title: MonthReviewView.title,
              detail: closed == null
                  ? null
                  : monthClosedLabel(closed, today: review!.today),
              onBack: opened ? _close : null,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: MonthReviewView.title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? const MainLayoutCompactHeader(title: MonthReviewView.title)
          : null,
      body: body,
    );
  }
}
