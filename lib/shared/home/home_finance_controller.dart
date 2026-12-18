import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../modules/accounting/models/dashboard_metrics.dart';
import '../../modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'home_money.dart';
import 'home_range.dart';
import 'widgets/home_spending.dart';

/// El estado de la pestaña Finanzas del Inicio.
///
/// El tramo decide sólo lo que dibuja el gráfico. Las cifras (ventas sin IVA,
/// gastos y resultado) y los gastos por categoría son del mes en curso o del
/// que se toque en el gráfico (dueño, 2026-12-18: «quiero saber lo del mes
/// actual, no quiero saber que del año he gastado 24 millones»).
///
/// Cada lectura lleva su número: una respuesta lenta de un tramo, una base o un
/// mes anterior no pisa lo que se está mirando. Un cambio de la plata (una
/// venta, un pago, un gasto) llega por [FinancialProjectionRefreshCoordinator]
/// y vuelve a pedir todo sin borrar lo que se ve; uno de taller borra antes de
/// pedir, para no mostrar lo de otro taller.
class HomeFinanceController extends ChangeNotifier {
  HomeFinanceController({
    required HomeMoneyLoader loader,
    required Future<HomeRangePreference> Function() loadPreference,
    required Future<void> Function(HomeRangePreference preference)
        savePreference,
    required DateTime Function() today,
    FinancialProjectionRefreshCoordinator? coordinator,
  })  : _loader = loader,
        _loadPreference = loadPreference,
        _savePreference = savePreference,
        _today = today {
    final source = coordinator ?? FinancialProjectionRefreshCoordinator.fallback;
    _signals = source.signals.listen(_onProjectionChanged);
  }

  final HomeMoneyLoader _loader;
  final Future<HomeRangePreference> Function() _loadPreference;
  final Future<void> Function(HomeRangePreference preference) _savePreference;
  final DateTime Function() _today;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;

  bool _disposed = false;
  bool _started = false;

  // Lo que se pidió.
  bool cash = false;
  HomeChartRange range = HomeChartRange.fallback;
  DateTime? customFrom;
  DateTime? customTo;
  HomeRangePreference favorite = HomeRangePreference.fallback;
  bool preferenceReady = false;
  DateTime? _selectedMonth;

  // Lo que llegó.
  List<HomeMonthTotals>? months;
  List<HomeMoneyPoint>? points;
  HomeSpending? spending;

  bool loadingMonths = false;
  bool loadingPoints = false;
  bool loadingSpending = false;
  bool monthsFailed = false;
  bool pointsFailed = false;
  bool spendingFailed = false;

  /// La base dijo que esta persona no administra la contabilidad del taller.
  bool accessDenied = false;

  int _monthsRequest = 0;
  int _pointsRequest = 0;
  int _spendingRequest = 0;
  Timer? _spendingDebounce;

  DateTime get today {
    final now = _today();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get currentMonth => DateTime(today.year, today.month);

  /// El mes de las cifras y del anillo.
  DateTime get selectedMonth => _selectedMonth ?? currentMonth;

  bool get showingCurrentMonth => selectedMonth == currentMonth;

  HomeChartWindow get window => HomeChartWindow.of(
        range,
        today: today,
        customFrom: customFrom,
        customTo: customTo,
      );

  /// Las cifras del mes elegido, si ya llegaron.
  HomeMonthTotals? get figures {
    final loaded = months;
    if (loaded == null) return null;
    for (final month in loaded) {
      if (month.month == selectedMonth) return month;
    }
    return null;
  }

  bool get loadingAny => loadingMonths || loadingPoints || loadingSpending;

  /// Lo que se pidió del tramo se sirve con los meses (seis y doce meses).
  bool get _pointsFromMonths {
    final w = window;
    return w.unit == HomeChartUnit.month &&
        w.from.day == 1 &&
        w.to == today;
  }

  int get _monthsNeeded {
    final oldest = [window.from, selectedMonth]
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return math.min(120, math.max(12, HomeMoneyLoader.monthsSince(oldest, today)));
  }

  /// Primera lectura: el tramo de la estrella, los meses y el anillo del mes, a
  /// la vez. Sólo el tramo espera a la estrella.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    unawaited(_loadMonths());
    unawaited(_loadSpending());
    try {
      final preference = await _loadPreference();
      if (_disposed) return;
      favorite = preference;
      range = preference.range;
      if (preference.range == HomeChartRange.custom) {
        customFrom = preference.from;
        customTo = preference.to;
      }
    } catch (error) {
      if (_isDenied(error)) {
        _deny();
        return;
      }
      debugPrint('Home range preference failed: $error');
    }
    if (_disposed) return;
    preferenceReady = true;
    _notify();
    await _loadPoints();
  }

  /// Todo de nuevo, sin borrar lo que se ve.
  Future<void> refresh() async {
    if (accessDenied) return;
    await Future.wait([
      _loadMonths(),
      _loadSpending(),
      if (!_pointsFromMonths) _loadPoints(),
    ]);
  }

  void chooseRange(HomeChartRange next, {DateTime? from, DateTime? to}) {
    range = next;
    if (next == HomeChartRange.custom) {
      customFrom = from;
      customTo = to;
    }
    _notify();
    if (_monthsNeeded > (months?.length ?? 0)) unawaited(_loadMonths());
    unawaited(_loadPoints());
  }

  /// Deja [preference] por defecto para esta persona y responde lo que quedó.
  Future<HomeRangePreference> pin(HomeRangePreference preference) async {
    final before = favorite;
    favorite = preference;
    _notify();
    try {
      await _savePreference(preference);
      return preference;
    } catch (error) {
      favorite = before;
      _notify();
      rethrow;
    }
  }

  void setCash(bool value) {
    if (cash == value) return;
    cash = value;
    months = null;
    points = null;
    spending = null;
    _notify();
    unawaited(refresh());
  }

  /// Las cifras y el anillo pasan al mes [month].
  void selectMonth(DateTime month) {
    final next = DateTime(month.year, month.month);
    if (next == selectedMonth) return;
    _selectedMonth = next == currentMonth ? null : next;
    _notify();
    if (figures == null && !loadingMonths) unawaited(_loadMonths());
    // Arrastrar el dedo por los meses no pide un anillo por cada uno.
    _spendingDebounce?.cancel();
    _spendingDebounce = Timer(const Duration(milliseconds: 220), () {
      unawaited(_loadSpending());
    });
  }

  void backToCurrentMonth() => selectMonth(currentMonth);

  Future<void> retry() => refresh();

  Future<void> _loadMonths() async {
    if (accessDenied) return;
    final request = ++_monthsRequest;
    final asked = (cash: cash, count: _monthsNeeded);
    loadingMonths = true;
    monthsFailed = false;
    _notify();
    try {
      final loaded = await _loader.months(
        count: asked.count,
        cash: asked.cash,
        today: today,
      );
      if (_disposed || request != _monthsRequest || asked.cash != cash) return;
      months = loaded;
      loadingMonths = false;
      _notify();
      if (_pointsFromMonths && preferenceReady) unawaited(_loadPoints());
    } catch (error) {
      if (_disposed || request != _monthsRequest) return;
      loadingMonths = false;
      if (_isDenied(error)) return _deny();
      debugPrint('Home months failed: $error');
      monthsFailed = true;
      _notify();
    }
  }

  Future<void> _loadPoints() async {
    if (accessDenied || !preferenceReady) return;
    final request = ++_pointsRequest;
    final askedCash = cash;
    final askedWindow = window;
    if (_pointsFromMonths) {
      final loaded = months;
      if (loaded == null) return;
      final built = await _loader.points(
        askedWindow,
        cash: askedCash,
        today: today,
        months: loaded,
      );
      if (_disposed || request != _pointsRequest) return;
      points = built;
      loadingPoints = false;
      pointsFailed = false;
      _notify();
      return;
    }
    loadingPoints = true;
    pointsFailed = false;
    _notify();
    try {
      final built = await _loader.points(
        askedWindow,
        cash: askedCash,
        today: today,
      );
      if (_disposed || request != _pointsRequest || askedCash != cash) return;
      points = built;
      loadingPoints = false;
      _notify();
    } catch (error) {
      if (_disposed || request != _pointsRequest) return;
      loadingPoints = false;
      if (_isDenied(error)) return _deny();
      debugPrint('Home chart points failed: $error');
      pointsFailed = true;
      _notify();
    }
  }

  Future<void> _loadSpending() async {
    if (accessDenied) return;
    final request = ++_spendingRequest;
    final askedMonth = selectedMonth;
    final askedCash = cash;
    loadingSpending = true;
    spendingFailed = false;
    _notify();
    try {
      final List<PeriodDetailItem> items = await _loader.monthExpenses(
        askedMonth,
        cash: askedCash,
        today: today,
      );
      if (_disposed || request != _spendingRequest) return;
      spending = HomeSpending.of(askedMonth, items, cash: askedCash);
      loadingSpending = false;
      _notify();
    } catch (error) {
      if (_disposed || request != _spendingRequest) return;
      loadingSpending = false;
      if (_isDenied(error)) return _deny();
      debugPrint('Home spending failed: $error');
      spendingFailed = true;
      _notify();
    }
  }

  void _onProjectionChanged(FinancialProjectionRefreshSignal signal) {
    if (_disposed || !_started) return;
    if (signal.changes.contains(FinancialProjectionChangeKind.tenantScope)) {
      // Lo de un taller nunca queda a la vista mientras carga el otro.
      months = null;
      points = null;
      spending = null;
      accessDenied = false;
      _notify();
    }
    unawaited(refresh());
  }

  static bool _isDenied(Object error) =>
      error is PostgrestException && error.code == '42501';

  void _deny() {
    accessDenied = true;
    months = null;
    points = null;
    spending = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _spendingDebounce?.cancel();
    unawaited(_signals?.cancel());
    _signals = null;
    super.dispose();
  }
}
