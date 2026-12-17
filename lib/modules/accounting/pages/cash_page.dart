import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../models/cash_count.dart';
import '../services/cash_count_service.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../widgets/cash_freight_recorder.dart';
import '../widgets/cash_history_view.dart';
import '../widgets/cash_page_header.dart';
import 'cash_count_page.dart';

/// Contabilidad › Caja: cuánto efectivo hay, sin preguntarlo.
class CashPage extends StatefulWidget {
  const CashPage({
    super.key,
    this.service,
    this.includeWorkspaceShell = true,
    this.clock = DateTime.now,
  });

  /// Costuras de prueba: los datos, la página sin el marco del ERP y la hora.
  final CashCountService? service;
  final bool includeWorkspaceShell;
  final DateTime Function() clock;

  static const String route = CashCountPage.cashRoute;

  @override
  State<CashPage> createState() => _CashPageState();
}

class _CashPageState extends State<CashPage> with WidgetsBindingObserver {
  late final CashCountService _service = widget.service ?? CashCountService();
  CashHistory? _history;
  Object? _error;
  String? _recording;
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

  /// Un conteo son varios asientos juntos: se lee una vez.
  void _reread() {
    _rereading?.cancel();
    _rereading = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final read = ++_reads;
    CashHistory? history;
    Object? failure;
    try {
      history = await _service.history();
    } catch (error) {
      debugPrint('[Cash] load failed: $error');
      failure = error;
    }
    if (!mounted || read != _reads) return;
    setState(() {
      _history = history ?? _history;
      _error = failure;
    });
  }

  Future<void> _recordFreight(CashHint freight) async {
    final order = freight.freightOrder;
    if (order == null || _recording != null) return;
    setState(() => _recording = freight.key);
    await recordCashFreight(context, order, service: _service);
    if (!mounted) return;
    // La fila sale con la lectura que sigue, no antes de saber que quedó.
    await _load();
    if (mounted) setState(() => _recording = null);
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
    final body = CashHistoryView(
      history: _history,
      error: _error,
      onRefresh: _load,
      onCount: () => unawaited(_open(CashCountPage.route)),
      onOpenRoute: (route) => unawaited(_open(route)),
      onRecordFreight: (freight) => unawaited(_recordFreight(freight)),
      recording: _recording,
      clock: widget.clock,
      header: compact
          ? null
          : CashPageHeader(
              title: CashHistoryView.title,
              onBack: opened ? _close : null,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: CashHistoryView.title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? const MainLayoutCompactHeader(title: CashHistoryView.title)
          : null,
      body: body,
    );
  }
}
