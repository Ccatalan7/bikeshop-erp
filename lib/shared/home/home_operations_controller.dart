import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../modules/accounting/services/financial_projection_refresh_coordinator.dart';
import '../models/strategic_dashboard_metrics.dart';
import '../services/strategic_dashboard_service.dart';
import 'answer_order.dart';
import 'home_deliveries.dart';

/// El estado de las pestañas Taller y Productos: los últimos 31 días de
/// `get_strategic_dashboard_metrics` y las entregas por día.
///
/// No pide nada hasta que se abre una de las dos; después, un cambio de la
/// plata (una venta mueve productos) vuelve a pedirlas sin borrar lo que se ve.
class HomeOperationsController extends ChangeNotifier {
  HomeOperationsController({
    required Future<StrategicDashboardMetrics> Function(
      StrategicDashboardDateWindow window,
    ) loadMetrics,
    required Future<HomeDeliveries> Function(DateTime today) loadDeliveries,
    required DateTime Function() today,
    FinancialProjectionRefreshCoordinator? coordinator,
  })  : _loadMetrics = loadMetrics,
        _loadDeliveries = loadDeliveries,
        _today = today {
    final source = coordinator ?? FinancialProjectionRefreshCoordinator.fallback;
    _signals = source.signals.listen(_onProjectionChanged);
  }

  final Future<StrategicDashboardMetrics> Function(
    StrategicDashboardDateWindow window,
  ) _loadMetrics;
  final Future<HomeDeliveries> Function(DateTime today) _loadDeliveries;
  final DateTime Function() _today;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;

  static const int days = 31;

  bool _disposed = false;
  bool _wanted = false;

  StrategicDashboardMetrics? metrics;
  HomeDeliveries? deliveries;
  bool loading = false;
  bool failed = false;
  final _order = AnswerOrder();

  DateTime get today {
    final now = _today();
    return DateTime(now.year, now.month, now.day);
  }

  StrategicDashboardDateWindow get window => StrategicDashboardDateWindow(
        startDate: DateTime(today.year, today.month, today.day - (days - 1)),
        endDate: today,
      );

  /// La primera vez que se abre Taller o Productos.
  void ensureLoaded() {
    if (_wanted) return;
    _wanted = true;
    unawaited(load());
  }

  Future<void> load() async {
    if (_disposed) return;
    final request = _order.ask();
    loading = true;
    failed = false;
    _notify();
    final asked = window;
    try {
      final results = await Future.wait<Object>([
        _loadMetrics(asked),
        _loadDeliveries(asked.endDate),
      ]);
      if (_disposed || !_order.show(request)) return;
      metrics = results[0] as StrategicDashboardMetrics;
      deliveries = results[1] as HomeDeliveries;
      if (_order.isLast(request)) loading = false;
      _notify();
    } catch (error) {
      if (_disposed || !_order.isLast(request)) return;
      debugPrint('Home operations failed: $error');
      loading = false;
      failed = true;
      _notify();
    }
  }

  void _onProjectionChanged(FinancialProjectionRefreshSignal signal) {
    if (_disposed || !_wanted) return;
    if (signal.changes.contains(FinancialProjectionChangeKind.tenantScope)) {
      _order.drop();
      metrics = null;
      deliveries = null;
      _notify();
    }
    unawaited(load());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_signals?.cancel());
    _signals = null;
    super.dispose();
  }
}
