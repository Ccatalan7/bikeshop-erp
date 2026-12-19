import '../services/database_service.dart';

/// Los tramos del gráfico de ventas y gastos del Inicio (dueño, 2026-12-18).
///
/// El tramo decide sólo lo que dibuja el gráfico; las cifras y los gastos por
/// categoría son del mes en curso o del que se toque.
enum HomeChartRange {
  today('today', 'Hoy'),
  yesterday('yesterday', 'Ayer'),
  week('week', 'Últimos 7 días'),
  month('month', 'Este mes'),
  previous('previous', 'Mes pasado'),
  six('six', 'Últimos 6 meses'),
  year('year', 'Últimos 12 meses'),
  custom('custom', 'Personalizado');

  const HomeChartRange(this.code, this.label);

  /// Lo que guarda `home_preferences.chart_range`.
  final String code;
  final String label;

  /// El tramo por defecto mientras nadie marque otro con la estrella.
  static const HomeChartRange fallback = HomeChartRange.six;

  static HomeChartRange? fromCode(String? code) {
    for (final range in values) {
      if (range.code == code) return range;
    }
    return null;
  }

  /// Lo que dice el botón en el teléfono, donde cabe poco.
  String shortLabel(DateTime today) => switch (this) {
        HomeChartRange.today => 'Hoy',
        HomeChartRange.yesterday => 'Ayer',
        HomeChartRange.week => '7 días',
        HomeChartRange.month => homeMonthShort(today.month),
        HomeChartRange.previous =>
          homeMonthShort(DateTime(today.year, today.month - 1).month),
        HomeChartRange.six => '6 meses',
        HomeChartRange.year => '12 meses',
        HomeChartRange.custom => 'Fechas',
      };
}

/// De qué es cada barra.
enum HomeChartUnit { hour, day, month }

/// Las fechas de un tramo (las dos incluidas) y de qué es cada barra.
class HomeChartWindow {
  const HomeChartWindow({
    required this.from,
    required this.to,
    required this.unit,
  });

  final DateTime from;
  final DateTime to;
  final HomeChartUnit unit;

  int get days => to.difference(from).inDays + 1;

  /// Un día es por hora; hasta un mes, por día; más, por mes.
  static HomeChartUnit unitFor(DateTime from, DateTime to) {
    final days = _day(to).difference(_day(from)).inDays + 1;
    if (days <= 1) return HomeChartUnit.hour;
    if (days <= 31) return HomeChartUnit.day;
    return HomeChartUnit.month;
  }

  factory HomeChartWindow.of(
    HomeChartRange range, {
    required DateTime today,
    DateTime? customFrom,
    DateTime? customTo,
  }) {
    final day = _day(today);
    switch (range) {
      case HomeChartRange.today:
        return HomeChartWindow(from: day, to: day, unit: HomeChartUnit.hour);
      case HomeChartRange.yesterday:
        final yesterday = DateTime(day.year, day.month, day.day - 1);
        return HomeChartWindow(
          from: yesterday,
          to: yesterday,
          unit: HomeChartUnit.hour,
        );
      case HomeChartRange.week:
        return HomeChartWindow(
          from: DateTime(day.year, day.month, day.day - 6),
          to: day,
          unit: HomeChartUnit.day,
        );
      case HomeChartRange.month:
        return HomeChartWindow(
          from: DateTime(day.year, day.month),
          to: day,
          unit: HomeChartUnit.day,
        );
      case HomeChartRange.previous:
        return HomeChartWindow(
          from: DateTime(day.year, day.month - 1),
          to: DateTime(day.year, day.month, 0),
          unit: HomeChartUnit.day,
        );
      case HomeChartRange.six:
        return HomeChartWindow(
          from: DateTime(day.year, day.month - 5),
          to: day,
          unit: HomeChartUnit.month,
        );
      case HomeChartRange.year:
        return HomeChartWindow(
          from: DateTime(day.year, day.month - 11),
          to: day,
          unit: HomeChartUnit.month,
        );
      case HomeChartRange.custom:
        var from = _day(customFrom ?? DateTime(day.year, day.month));
        var to = _day(customTo ?? day);
        if (to.isAfter(day)) to = day;
        if (from.isAfter(to)) from = to;
        return HomeChartWindow(from: from, to: to, unit: unitFor(from, to));
    }
  }

  /// «17 dic», «1–17 dic», «1 jul – 17 dic» o «1 dic 25 – 17 dic».
  String get label => homeDateSpan(from, to);
}

/// El tramo que una persona dejó con la estrella.
class HomeRangePreference {
  const HomeRangePreference({required this.range, this.from, this.to});

  static const HomeRangePreference fallback =
      HomeRangePreference(range: HomeChartRange.fallback);

  final HomeChartRange range;

  /// Sólo en el tramo a elección.
  final DateTime? from;
  final DateTime? to;

  factory HomeRangePreference.fromJson(Map<String, dynamic> json) {
    final range = HomeChartRange.fromCode(json['chartRange']?.toString());
    if (range == null) return fallback;
    if (range != HomeChartRange.custom) {
      return HomeRangePreference(range: range);
    }
    final from = homeParseDate(json['from']);
    final to = homeParseDate(json['to']);
    if (from == null || to == null || from.isAfter(to)) return fallback;
    return HomeRangePreference(range: range, from: from, to: to);
  }

  @override
  bool operator ==(Object other) =>
      other is HomeRangePreference &&
      other.range == range &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(range, from, to);
}

/// La base contable de Finanzas: lo cobrado y pagado, o lo facturado.
enum HomeMoneyBasis {
  cash('cash', 'Efectivo', 'Cobros y pagos'),
  accrual('accrual', 'Devengado', 'Ventas sin IVA y gastos facturados');

  const HomeMoneyBasis(this.code, this.label, this.description);

  /// Lo que guarda `home_preferences.money_basis`.
  final String code;
  final String label;
  final String description;

  /// La base mientras nadie marque otra con la estrella. El Inicio parte en
  /// efectivo desde siempre; el del 18-12 partía en devengado y el dueño lo
  /// devolvió (2026-12-19).
  static const HomeMoneyBasis fallback = HomeMoneyBasis.cash;

  static HomeMoneyBasis? fromCode(String? code) {
    for (final basis in values) {
      if (basis.code == code) return basis;
    }
    return null;
  }
}

/// Lo que una persona dejó por defecto en su Inicio, cada cosa con su
/// estrella: el tramo del gráfico y la base contable.
class HomePreferences {
  const HomePreferences({
    this.range = HomeRangePreference.fallback,
    this.basis = HomeMoneyBasis.fallback,
  });

  final HomeRangePreference range;
  final HomeMoneyBasis basis;

  factory HomePreferences.fromJson(Map<String, dynamic> json) =>
      HomePreferences(
        range: HomeRangePreference.fromJson(json),
        basis: HomeMoneyBasis.fromCode(json['moneyBasis']?.toString()) ??
            HomeMoneyBasis.fallback,
      );

  HomePreferences copyWith({
    HomeRangePreference? range,
    HomeMoneyBasis? basis,
  }) =>
      HomePreferences(range: range ?? this.range, basis: basis ?? this.basis);
}

class HomePreferencesService {
  const HomePreferencesService(this._database);

  final DatabaseService _database;

  Future<HomePreferences> load() async {
    final result = await _database.rpc('home_preferences_v1');
    if (result is! Map) return const HomePreferences();
    return HomePreferences.fromJson(
      result.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  Future<void> saveMoneyBasis(HomeMoneyBasis basis) async {
    await _database.rpc(
      'home_money_basis_set_v1',
      params: {'p_basis': basis.code},
    );
  }

  Future<void> saveChartRange(HomeRangePreference preference) async {
    final custom = preference.range == HomeChartRange.custom;
    await _database.rpc(
      'home_chart_range_set_v1',
      params: {
        'p_range': preference.range.code,
        'p_from': custom ? homeDateParam(preference.from!) : null,
        'p_to': custom ? homeDateParam(preference.to!) : null,
      },
    );
  }
}

const _monthsShort = [
  'Ene',
  'Feb',
  'Mar',
  'Abr',
  'May',
  'Jun',
  'Jul',
  'Ago',
  'Sep',
  'Oct',
  'Nov',
  'Dic',
];

const _monthsLong = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

/// «Dic».
String homeMonthShort(int month) => _monthsShort[(month - 1) % 12];

/// «Diciembre 2026».
String homeMonthLong(DateTime month) =>
    '${_monthsLong[month.month - 1]} ${month.year}';

/// «17 dic».
String homeDayShort(DateTime day) =>
    '${day.day} ${homeMonthShort(day.month).toLowerCase()}';

/// Un tramo de días escrito como lo lee el taller.
String homeDateSpan(DateTime from, DateTime to) {
  final a = _day(from);
  final b = _day(to);
  if (a == b) return homeDayShort(a);
  if (a.year == b.year && a.month == b.month) {
    return '${a.day}–${homeDayShort(b)}';
  }
  final aText = a.year == b.year
      ? homeDayShort(a)
      : '${homeDayShort(a)} ${a.year % 100}';
  return '$aText – ${homeDayShort(b)}';
}

/// «2026-12-18», para la base.
String homeDateParam(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

DateTime? homeParseDate(Object? value) {
  final text = value?.toString();
  if (text == null || text.length < 10) return null;
  final parsed = DateTime.tryParse(text.substring(0, 10));
  return parsed == null ? null : DateTime(parsed.year, parsed.month, parsed.day);
}

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);
