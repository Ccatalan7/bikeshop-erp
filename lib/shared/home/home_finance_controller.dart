import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../modules/accounting/models/dashboard_metrics.dart';
import '../../modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'answer_order.dart';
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
/// El tramo y la base parten en lo que la persona marcó con la estrella en ese
/// taller; sin estrella, seis meses en efectivo.
///
/// Cada lectura lleva su número: una respuesta lenta de un tramo, una base o un
/// mes anterior no pisa lo que se está mirando. Un cambio de la plata (una
/// venta, un pago, un gasto) llega por [FinancialProjectionRefreshCoordinator]
/// y vuelve a pedir todo sin borrar lo que se ve ni botar lo que viene en camino
/// ([AnswerOrder]); uno de taller borra antes de pedir, para no mostrar lo de
/// otro taller.
class HomeFinanceController extends ChangeNotifier {
  HomeFinanceController({
    required HomeMoneyLoader loader,
    required Future<HomePreferences> Function() loadPreferences,
    required Future<void> Function(HomeRangePreference range) saveRange,
    required Future<void> Function(HomeMoneyBasis basis) saveBasis,
    required DateTime Function() today,
    FinancialProjectionRefreshCoordinator? coordinator,
  })  : _loader = loader,
        _loadPreferences = loadPreferences,
        _saveRange = saveRange,
        _saveBasis = saveBasis,
        _today = today {
    final source = coordinator ?? FinancialProjectionRefreshCoordinator.fallback;
    _signals = source.signals.listen(_onProjectionChanged);
  }

  final HomeMoneyLoader _loader;
  final Future<HomePreferences> Function() _loadPreferences;
  final Future<void> Function(HomeRangePreference range) _saveRange;
  final Future<void> Function(HomeMoneyBasis basis) _saveBasis;
  final DateTime Function() _today;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;

  bool _disposed = false;
  bool _started = false;

  // Lo que se pidió.
  HomeMoneyBasis basis = HomeMoneyBasis.fallback;
  HomeChartRange range = HomeChartRange.fallback;
  DateTime? customFrom;
  DateTime? customTo;
  DateTime? _selectedMonth;

  /// Lo marcado con la estrella.
  HomePreferences favorites = const HomePreferences();
  bool preferenceReady = false;

  // Lo elegido a mano antes de que llegue la estrella le gana a la estrella.
  bool _rangeChosen = false;
  bool _basisChosen = false;

  // Se cumple cuando la estrella llegó o falló. Los meses y el anillo se piden
  // a la vez que ella y la esperan antes de mostrarse: su base puede ser otra.
  Completer<void> _preferenceSettled = Completer<void>();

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

  int _preferenceRequest = 0;
  int _pointsRequest = 0;
  final _monthsOrder = AnswerOrder();
  final _spendingOrder = AnswerOrder();
  Timer? _spendingDebounce;

  /// Lo cobrado y pagado, en vez de lo facturado.
  bool get cash => basis == HomeMoneyBasis.cash;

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

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _begin();
  }

  /// Primera lectura de un taller: las estrellas, los meses y el anillo del
  /// mes, a la vez. Los meses y el anillo salen con la base de siempre; si la
  /// estrella dice la otra, se piden de nuevo y los primeros no se muestran.
  Future<void> _begin() async {
    final request = ++_preferenceRequest;
    _releasePreference();
    final settled = _preferenceSettled = Completer<void>();
    preferenceReady = false;
    _rangeChosen = false;
    _basisChosen = false;
    favorites = const HomePreferences();
    range = favorites.range.range;
    customFrom = null;
    customTo = null;
    basis = favorites.basis;
    unawaited(_loadMonths());
    unawaited(_loadSpending());
    HomePreferences? loaded;
    try {
      loaded = await _loadPreferences();
    } catch (error) {
      if (_disposed || request != _preferenceRequest) return;
      if (_isDenied(error)) {
        _deny();
        settled.complete();
        return;
      }
      debugPrint('Home preferences failed: $error');
    }
    if (_disposed || request != _preferenceRequest) return;
    if (loaded != null) {
      favorites = loaded;
      if (!_rangeChosen) {
        range = loaded.range.range;
        if (range == HomeChartRange.custom) {
          customFrom = loaded.range.from;
          customTo = loaded.range.to;
        }
      }
      if (!_basisChosen && loaded.basis != basis) {
        basis = loaded.basis;
        unawaited(_loadMonths());
        unawaited(_loadSpending());
      }
    }
    preferenceReady = true;
    settled.complete();
    _notify();
    await _loadPoints();
  }

  void _releasePreference() {
    if (!_preferenceSettled.isCompleted) _preferenceSettled.complete();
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
    _rangeChosen = true;
    range = next;
    if (next == HomeChartRange.custom) {
      customFrom = from;
      customTo = to;
    }
    _notify();
    if (_monthsNeeded > (months?.length ?? 0)) unawaited(_loadMonths());
    unawaited(_loadPoints());
  }

  /// Deja [next] como tramo por defecto de esta persona.
  Future<void> pinRange(HomeRangePreference next) async {
    final before = favorites.range;
    favorites = favorites.copyWith(range: next);
    _notify();
    try {
      await _saveRange(next);
    } catch (error) {
      favorites = favorites.copyWith(range: before);
      _notify();
      rethrow;
    }
  }

  /// Deja [next] como base por defecto de esta persona.
  Future<void> pinBasis(HomeMoneyBasis next) async {
    final before = favorites.basis;
    favorites = favorites.copyWith(basis: next);
    _notify();
    try {
      await _saveBasis(next);
    } catch (error) {
      favorites = favorites.copyWith(basis: before);
      _notify();
      rethrow;
    }
  }

  void chooseBasis(HomeMoneyBasis next) {
    _basisChosen = true;
    if (basis == next) return;
    basis = next;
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
    final request = _monthsOrder.ask();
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
      if (!_preferenceSettled.isCompleted) await _preferenceSettled.future;
      final isLast = _monthsOrder.isLast(request);
      final isEnough = isLast || asked.count >= _monthsNeeded;
      if (_disposed || asked.cash != cash || !isEnough) return;
      if (!_monthsOrder.show(request)) return;
      months = loaded;
      if (isLast) loadingMonths = false;
      _notify();
      if (_pointsFromMonths && preferenceReady) unawaited(_loadPoints());
    } catch (error) {
      if (_disposed || !_monthsOrder.isLast(request)) return;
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
    final request = _spendingOrder.ask();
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
      if (!_preferenceSettled.isCompleted) await _preferenceSettled.future;
      final isLast = _spendingOrder.isLast(request);
      final isSame = askedMonth == selectedMonth && askedCash == cash;
      if (_disposed || !(isLast || isSame)) return;
      if (!_spendingOrder.show(request)) return;
      spending = HomeSpending.of(askedMonth, items, cash: askedCash);
      if (isLast) loadingSpending = false;
      _notify();
    } catch (error) {
      if (_disposed || !_spendingOrder.isLast(request)) return;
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
      _monthsOrder.drop();
      _spendingOrder.drop();
      months = null;
      points = null;
      spending = null;
      accessDenied = false;
      _notify();
      // Las estrellas son de la persona en cada taller.
      unawaited(_begin());
      return;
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
    _releasePreference();
    _spendingDebounce?.cancel();
    unawaited(_signals?.cancel());
    _signals = null;
    super.dispose();
  }
}
