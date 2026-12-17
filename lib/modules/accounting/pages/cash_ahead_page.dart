import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/save_failure_feedback.dart';
import '../models/cash_ahead.dart';
import '../models/cash_ahead_copy.dart';
import '../services/cash_ahead_service.dart';
import '../services/cash_count_service.dart';
import '../services/expense_service.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../widgets/cash_ahead_forms.dart';
import '../widgets/cash_ahead_view.dart';
import '../widgets/cash_page_header.dart';

/// Contabilidad › Disponible: cuánto hay, qué viene y cuánto queda para comprar.
class CashAheadPage extends StatefulWidget {
  const CashAheadPage({
    super.key,
    this.openBill,
    this.service,
    this.includeWorkspaceShell = true,
  });

  /// El pago que se abrió desde «Hoy».
  final String? openBill;

  /// Costuras de prueba: los datos y la página sin el marco del ERP.
  final CashAheadService? service;
  final bool includeWorkspaceShell;

  static const String route = '/accounting/available';

  /// La página con ese pago abierto.
  static String routeFor(String billKey) =>
      '$route?bill=${Uri.encodeQueryComponent(billKey)}';

  @override
  State<CashAheadPage> createState() => _CashAheadPageState();
}

class _CashAheadPageState extends State<CashAheadPage>
    with WidgetsBindingObserver {
  late final CashAheadService _service = widget.service ?? CashAheadService();
  CashAhead? _ahead;
  Object? _error;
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

  /// Un pago son varios asientos juntos: se lee una vez.
  void _reread() {
    _rereading?.cancel();
    _rereading = Timer(const Duration(milliseconds: 500), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    final read = ++_reads;
    CashAhead? ahead;
    Object? failure;
    try {
      ahead = await _service.load();
    } catch (error) {
      debugPrint('[Ahead] load failed: $error');
      failure = error;
    }
    if (!mounted || read != _reads) return;
    setState(() {
      _ahead = ahead ?? _ahead;
      _error = failure;
    });
  }

  Future<bool> _settle(CashBill bill, BillSettled settled) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final expenses = _expenses(context);
    final BillSettlement saved;
    try {
      saved = await _service.settle(
        bill.key,
        amount: settled.amount,
        paidOn: settled.paidOn,
        source: settled.source,
      );
    } catch (error) {
      debugPrint('[Ahead] settle failed: $error');
      if (mounted) showSaveFailure(context, error, failed: 'No se anotó');
      return false;
    }
    // La fila sale con la lectura que sigue, no antes de saber que quedó.
    await _load();
    final undoes = saved.expenseId == null || expenses != null;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(saved.already
            ? 'Ese pago ya estaba anotado'
            : aheadSettledLabel(settled.source, bill.title)),
        action: saved.already || !undoes
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () => unawaited(_undo(messenger, expenses, saved)),
              ),
      ));
    return true;
  }

  Future<void> _undo(
    ScaffoldMessengerState messenger,
    ExpenseService? expenses,
    BillSettlement saved,
  ) async {
    try {
      if (saved.expenseId case final id?) await expenses?.deleteExpense(id);
      await _service.undo(saved.key);
    } catch (error) {
      debugPrint('[Ahead] undo failed: $error');
      messenger
          .showSnackBar(const SnackBar(content: Text('No se pudo deshacer')));
    }
  }

  ExpenseService? _expenses(BuildContext context) {
    try {
      return context.read<ExpenseService>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<bool> _save(PlannedBill bill, {bool active = true}) async {
    try {
      await _service.save(bill, active: active);
    } catch (error) {
      debugPrint('[Ahead] save failed: $error');
      if (mounted) showSaveFailure(context, error, failed: 'No se guardó');
      return false;
    }
    await _load();
    return true;
  }

  Future<bool> _remove(PlannedBill bill) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!await _save(bill, active: false)) return false;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text('${bill.label} · quitado'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(_save(bill)),
        ),
      ));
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
    final today = _ahead?.today;
    final body = CashAheadView(
      ahead: _ahead,
      error: _error,
      openBill: widget.openBill,
      onRefresh: _load,
      onOpenRoute: (route) => unawaited(_open(route)),
      onSettle: _settle,
      onSave: _save,
      onRemove: _remove,
      header: compact
          ? null
          : CashPageHeader(
              title: CashAheadView.title,
              detail: today == null ? null : aheadLongDay(today),
              onBack: opened ? _close : null,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: CashAheadView.title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? const MainLayoutCompactHeader(title: CashAheadView.title)
          : null,
      body: body,
    );
  }
}
