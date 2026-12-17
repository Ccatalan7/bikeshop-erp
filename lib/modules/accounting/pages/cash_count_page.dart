import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../../ai_assistant/models/agent_today_copy.dart' show agentTodayDate;
import '../../../shared/utils/shop_time.dart';
import '../models/cash_count_copy.dart';
import '../services/cash_count_controller.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../widgets/cash_count_view.dart';
import '../widgets/cash_page_header.dart';

/// Contabilidad › Caja › Contar: lo que hay, al cerrar.
class CashCountPage extends StatefulWidget {
  const CashCountPage({
    super.key,
    this.controller,
    this.includeWorkspaceShell = true,
    this.clock = DateTime.now,
  });

  /// Costuras de prueba: los datos, la página sin el marco del ERP y la hora.
  final CashCountController? controller;
  final bool includeWorkspaceShell;
  final DateTime Function() clock;

  static const String route = '/accounting/cash/count';
  static const String cashRoute = '/accounting/cash';

  @override
  State<CashCountPage> createState() => _CashCountPageState();
}

class _CashCountPageState extends State<CashCountPage> {
  late final CashCountController _controller =
      widget.controller ?? CashCountController(clock: widget.clock);
  final GlobalKey _view = GlobalKey(debugLabel: 'cash-count');
  StreamSubscription<Object?>? _accounting;
  Timer? _rereading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Una venta o un gasto que se anota al lado cambia lo que debería haber.
    _accounting ??= _projections()?.signals.listen((_) {
      _rereading?.cancel();
      _rereading = Timer(const Duration(milliseconds: 600), () {
        if (mounted && !_controller.isSaving) unawaited(_controller.load());
      });
    });
  }

  FinancialProjectionRefreshCoordinator? _projections() {
    try {
      return context.read<FinancialProjectionRefreshCoordinator>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void dispose() {
    _rereading?.cancel();
    unawaited(_accounting?.cancel());
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  /// Va por pasos: lo dice el espacio que le queda a la página, no la ventana.
  bool get _stepped =>
      (_view.currentContext?.size?.width ?? CashCountView.wideMin) <
      CashCountView.wideMin;

  void _close() {
    // Por pasos, atrás desde la diferencia vuelve a los billetes.
    if (_stepped && _controller.isExplaining) return _controller.recount();
    ReturnNavigation.close(context, fallbackRoute: CashCountPage.cashRoute);
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final count = await _controller.save();
      final failed = [for (final item in count.failed) item.title];
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text([
            cashSavedLabel(count),
            if (failed.isNotEmpty) 'sin anotar: ${failed.join(', ')}',
          ].join(' · ')),
          duration: Duration(seconds: failed.isEmpty ? 4 : 9),
        ));
      if (!mounted) return;
      ReturnNavigation.close(
        context,
        fallbackRoute: CashCountPage.cashRoute,
        result: count,
      );
    } catch (error) {
      debugPrint('[CashCount] save failed: $error');
      if (!mounted) return;
      showSaveFailure(context, error, failed: 'No se guardó el conteo');
    }
  }

  void _sell() =>
      context.read<RightToolbarService>().openTool(ToolbarTool.quickSale);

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
    if (mounted) unawaited(_controller.load());
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final today = shopTime(widget.clock());
    final day = agentTodayDate(today);
    final body = CashCountView(
      key: _view,
      controller: _controller,
      onSave: () => unawaited(_save()),
      onSell: _sell,
      onOpenRoute: (route) => unawaited(_open(route)),
      clock: widget.clock,
      header: compact
          ? null
          : CashPageHeader(
              title: CashCountView.title,
              detail: day,
              onBack: _close,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: CashCountView.title,
      onBackPressed: compact ? _close : null,
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: CashCountView.title,
              contextLine: day,
            )
          : null,
      body: body,
    );
  }
}
