import 'dart:math' as math;

import '../../modules/accounting/models/dashboard_metrics.dart';
import '../../modules/accounting/services/financial_reports_service.dart';
import '../utils/shop_time.dart';
import 'home_range.dart';

/// Lo que entró y salió en un mes del taller.
class HomeMonthTotals {
  const HomeMonthTotals({
    required this.month,
    required this.income,
    required this.expense,
    required this.running,
  });

  /// El primer día del mes.
  final DateTime month;
  final double income;
  final double expense;

  /// Es el mes en curso: termina hoy, no a fin de mes.
  final bool running;

  double get result => income - expense;
}

/// Una barra del gráfico: un mes, un día o un tramo de dos horas.
class HomeMoneyPoint {
  const HomeMoneyPoint({
    required this.from,
    required this.to,
    required this.unit,
    required this.income,
    required this.expense,
    required this.running,
    this.hour,
  });

  /// El primer y el último día que cubre (los dos incluidos).
  final DateTime from;
  final DateTime to;
  final HomeChartUnit unit;
  final double income;

  /// Null en las horas: los gastos del libro llevan fecha, no hora.
  final double? expense;
  final bool running;

  /// La hora en que parte el tramo (09, 11…); null en un tramo por hora es lo
  /// que no tiene hora (un ajuste del libro).
  final int? hour;

  DateTime get month => DateTime(from.year, from.month);

  /// Lo que se lee bajo la barra.
  String get label => switch (unit) {
        HomeChartUnit.month => homeMonthShort(from.month),
        HomeChartUnit.day => '${from.day}',
        HomeChartUnit.hour =>
          hour == null ? 'Sin hora' : '${hour!.toString().padLeft(2, '0')} h',
      };

  /// Lo que dice su ayuda y su lectura: «Julio 2026», «Jue 17 dic», «Hoy ·
  /// 09–11 h».
  String name({required DateTime today}) {
    switch (unit) {
      case HomeChartUnit.month:
        return homeMonthLong(from);
      case HomeChartUnit.day:
        return homeWeekdayDay(from);
      case HomeChartUnit.hour:
        final day = _sameDay(from, today)
            ? 'Hoy'
            : _sameDay(from, today.subtract(const Duration(days: 1)))
                ? 'Ayer'
                : homeWeekdayDay(from);
        if (hour == null) return '$day · sin hora';
        final h = hour!;
        return '$day · ${h.toString().padLeft(2, '0')}–${h + 2} h';
    }
  }
}

const _weekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// «Jue 17 dic».
String homeWeekdayDay(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${homeDayShort(day)}';

/// Lee del libro las cifras del Inicio.
///
/// Los mismos servicios de siempre: las barras por mes y por día, y los
/// movimientos de un período. Un día se separa por hora con la hora de cada
/// venta o cobro; los gastos no se separan porque el libro les pone fecha y no
/// hora.
class HomeMoneyLoader {
  const HomeMoneyLoader(this._reports);

  final FinancialReportsService _reports;

  /// Los últimos [count] meses hasta el actual, el más viejo primero.
  Future<List<HomeMonthTotals>> months({
    required int count,
    required bool cash,
    required DateTime today,
  }) async {
    final rows = await _reports.getIncomeExpenseTimeseries(
      months: count.clamp(1, 120),
      isCashFlow: cash,
    );
    return [
      for (final row in rows)
        HomeMonthTotals(
          month: DateTime(row.periodStart.year, row.periodStart.month),
          income: row.income,
          expense: row.expense,
          running: row.periodStart.year == today.year &&
              row.periodStart.month == today.month,
        ),
    ];
  }

  /// Cuántos meses hay que pedir para cubrir desde [from] hasta [today].
  static int monthsSince(DateTime from, DateTime today) =>
      math.max(1, (today.year - from.year) * 12 + today.month - from.month + 1);

  /// Las barras de un tramo. [months] sirve las de seis y doce meses sin pedir
  /// nada más.
  Future<List<HomeMoneyPoint>> points(
    HomeChartWindow window, {
    required bool cash,
    required DateTime today,
    List<HomeMonthTotals>? months,
  }) async {
    switch (window.unit) {
      case HomeChartUnit.month:
        final aligned = window.from.day == 1 && _sameDay(window.to, today);
        if (aligned && months != null) {
          final fromMonth = DateTime(window.from.year, window.from.month);
          final covered = months.where((m) => !m.month.isBefore(fromMonth));
          if (covered.isNotEmpty && covered.first.month == fromMonth) {
            return [
              for (final m in covered) _monthPoint(m, window, today),
            ];
          }
        }
        return _monthsFromDays(window, cash: cash, today: today);
      case HomeChartUnit.day:
        final days = await _days(window, cash: cash);
        return [
          for (final day in days)
            HomeMoneyPoint(
              from: day.periodStart,
              to: day.periodStart,
              unit: HomeChartUnit.day,
              income: day.income,
              expense: day.expense,
              running: _sameDay(day.periodStart, today),
            ),
        ];
      case HomeChartUnit.hour:
        return _hours(window.from, cash: cash, today: today);
    }
  }

  /// Los gastos (o pagos) de un mes: lo que reparte el anillo.
  Future<List<PeriodDetailItem>> monthExpenses(
    DateTime month, {
    required bool cash,
    required DateTime today,
  }) {
    final first = DateTime(month.year, month.month);
    final next = DateTime(month.year, month.month + 1);
    // En caja son instantes del reloj del taller; en devengado, la fecha del
    // asiento, que viaja sin zona.
    return _reports.getExpensePeriodDetails(
      startDate:
          cash ? shopClockToUtc(first.year, first.month, first.day) : first,
      endDate: cash ? shopClockToUtc(next.year, next.month, next.day) : next,
      isCashFlow: cash,
    );
  }

  HomeMoneyPoint _monthPoint(
    HomeMonthTotals month,
    HomeChartWindow window,
    DateTime today,
  ) {
    final last = DateTime(month.month.year, month.month.month + 1, 0);
    return HomeMoneyPoint(
      from: month.month,
      to: last.isAfter(today) ? DateTime(today.year, today.month, today.day) : last,
      unit: HomeChartUnit.month,
      income: month.income,
      expense: month.expense,
      running: month.running,
    );
  }

  Future<List<MonthlyIncomeExpensePoint>> _days(
    HomeChartWindow window, {
    required bool cash,
  }) {
    // Fechas sin zona: la base corta los días por la fecha, no por el instante.
    return _reports.getIncomeExpenseDailyTimeseries(
      startDate: DateTime(window.from.year, window.from.month, window.from.day),
      endDate:
          DateTime(window.to.year, window.to.month, window.to.day, 23, 59, 59),
      isCashFlow: cash,
    );
  }

  /// Un tramo a elección de más de un mes: los días de cada mes, sumados. Un
  /// mes cortado por el tramo suma sólo sus días.
  Future<List<HomeMoneyPoint>> _monthsFromDays(
    HomeChartWindow window, {
    required bool cash,
    required DateTime today,
  }) async {
    final days = await _days(window, cash: cash);
    final byMonth = <DateTime, List<MonthlyIncomeExpensePoint>>{};
    for (final day in days) {
      byMonth
          .putIfAbsent(
            DateTime(day.periodStart.year, day.periodStart.month),
            () => [],
          )
          .add(day);
    }
    final months = byMonth.keys.toList()..sort();
    return [
      for (final month in months)
        HomeMoneyPoint(
          from: byMonth[month]!.first.periodStart,
          to: byMonth[month]!.last.periodStart,
          unit: HomeChartUnit.month,
          income: byMonth[month]!.fold<double>(0, (sum, d) => sum + d.income),
          expense: byMonth[month]!.fold<double>(0, (sum, d) => sum + d.expense),
          running: month.year == today.year && month.month == today.month,
        ),
    ];
  }

  /// Un día, de dos en dos horas desde las 9 hasta las 21, con lo que se vendió
  /// antes o después si lo hubo.
  Future<List<HomeMoneyPoint>> _hours(
    DateTime day, {
    required bool cash,
    required DateTime today,
  }) async {
    final next = DateTime(day.year, day.month, day.day + 1);
    final items = await _reports.getIncomePeriodDetails(
      startDate: shopClockToUtc(day.year, day.month, day.day),
      endDate: shopClockToUtc(next.year, next.month, next.day),
      isCashFlow: cash,
    );
    return homeHourPoints(day, items, today: today);
  }
}

/// Reparte los movimientos de un día en tramos de dos horas (9–11, 11–13…).
List<HomeMoneyPoint> homeHourPoints(
  DateTime day,
  List<PeriodDetailItem> items, {
  required DateTime today,
}) {
  int blockOf(int hour) => 9 + 2 * ((hour - 9) / 2).floor();
  final sums = <int, double>{};
  var untimed = 0.0;
  var hasUntimed = false;
  for (final item in items) {
    final at = item.occurredAt;
    if (at == null) {
      untimed += item.amount;
      hasUntimed = true;
      continue;
    }
    final block = blockOf(shopTime(at).hour);
    sums[block] = (sums[block] ?? 0) + item.amount;
  }
  var first = 9;
  var last = 19;
  for (final block in sums.keys) {
    first = math.min(first, block);
    last = math.max(last, block);
  }
  final date = DateTime(day.year, day.month, day.day);
  final now = shopTime(DateTime.now());
  final isToday = _sameDay(date, today);
  return [
    for (var block = first; block <= last; block += 2)
      HomeMoneyPoint(
        from: date,
        to: date,
        unit: HomeChartUnit.hour,
        hour: block,
        income: sums[block] ?? 0,
        expense: null,
        running: isToday && now.hour >= block && now.hour < block + 2,
      ),
    if (hasUntimed)
      HomeMoneyPoint(
        from: date,
        to: date,
        unit: HomeChartUnit.hour,
        income: untimed,
        expense: null,
        running: false,
      ),
  ];
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
