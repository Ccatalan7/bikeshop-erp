import 'cash_ahead.dart';
import 'cash_count_copy.dart';

// Con qué palabras se muestra lo que viene: etiquetas, cifras y estados.

const List<String> _months = [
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

const List<String> _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// `diciembre`, y con su año si no es el de [today].
String aheadMonth(DateTime month, {required DateTime today}) =>
    '${_months[month.month - 1]}'
    '${month.year == today.year ? '' : ' de ${month.year}'}';

/// `jueves 17 de diciembre`.
String aheadLongDay(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${day.day} de ${_months[day.month - 1]}';

/// `20 de enero`, y con su año si no es el de [today] ni el que empieza.
String aheadDay(DateTime day, {required DateTime today}) {
  final far = day.difference(today).inDays.abs() > 180;
  return '${day.day} de ${_months[day.month - 1]}${far ? ' de ${day.year}' : ''}';
}

/// `24 ene`.
String aheadShortDay(DateTime day) =>
    '${day.day} ${_months[day.month - 1].substring(0, 3)}';

/// Cuándo se paga: `hoy`, `mañana`, `domingo 20`, `20 de enero`.
String aheadWhen(DateTime day, {required DateTime today}) {
  final days = day.difference(today).inDays;
  if (days == 0) return 'hoy';
  if (days == 1) return 'mañana';
  if (days > 1 && days < 7) return '${_weekdays[day.weekday - 1]} ${day.day}';
  return aheadDay(day, today: today);
}

/// `$366 mil`, `$1.063 mil`: la etiqueta de una barra. Siempre en miles, para
/// que se comparen de un vistazo.
String aheadRound(int amount) {
  final sign = amount < 0 ? '−' : '';
  final value = amount.abs();
  return value < 1000
      ? '$sign${cashMoney(value)}'
      : '$sign${cashMoney((value / 1000).round())} mil';
}

/// Lo que va a quedar, sin falsa precisión: `$170.000` y no `$169.891`. Es una
/// proyección, y al peso cambia con cada minuto que pasa.
String aheadAbout(int amount) =>
    cashMoney((amount / 1000).round().abs() * 1000);

/// `Del 18 al 24 de enero`, `Del 28 de diciembre al 3 de enero`.
String aheadWeekTitle(CashWeek week) => week.from == week.to
    ? aheadLongDay(week.to)
    : week.from.month == week.to.month
        ? 'Del ${week.from.day} al ${week.to.day} de ${_months[week.to.month - 1]}'
        : 'Del ${week.from.day} de ${_months[week.from.month - 1]} '
            'al ${week.to.day} de ${_months[week.to.month - 1]}';

/// De qué son las tarjetas por abonar: `Ventas del 15 y 16`.
String? aheadCardsDetail(CashFunds funds) {
  final from = funds.cardsFrom;
  final to = funds.cardsTo;
  if (from == null || to == null) return null;
  final days = to.difference(from).inDays;
  if (days == 0) return 'Ventas del ${aheadShortDay(to)}';
  final start = from.month == to.month ? '${from.day}' : aheadShortDay(from);
  return 'Ventas del $start ${days == 1 ? 'y' : 'al'} ${aheadShortDay(to)}';
}

/// Lo que se sabe de un pago que viene, además de su monto.
List<String> aheadBillFacts(
  CashBill bill, {
  required DateTime today,
  PlannedBill? planned,
}) {
  final repeat = BillRepeat.of(planned?.everyMonths);
  return [
    _billWhen(bill, today: today),
    if (bill.kind == CashBillKind.purchase) 'compra por pagar',
    if (bill.kind == CashBillKind.order) 'por transferir',
    if (bill.estimated) 'estimado',
    if (planned != null && repeat != BillRepeat.once)
      repeat.label.toLowerCase(),
  ];
}

/// Una compra vencida se debe desde antes: la fecha no se disfraza de hoy.
String _billWhen(CashBill bill, {required DateTime today}) {
  final when = bill.on.isBefore(today)
      ? 'venció el ${aheadDay(bill.on, today: today)}'
      : aheadWhen(bill.on, today: today);
  return '${when[0].toUpperCase()}${when.substring(1)}';
}

/// Los sueldos de varias semanas son un solo renglón: lo de la próxima cuando
/// se sabe cuánto es, y si no, el promedio.
List<String> aheadWagesFacts(List<CashBill> wages, {required DateTime today}) {
  final next = wages.first;
  final later = wages.skip(1).firstOrNull;
  final every = wages.every((bill) => bill.on.weekday == next.on.weekday)
      ? 'cada ${_weekdays[next.on.weekday - 1]}'
      : 'cada semana';
  final known =
      !next.estimated || (later != null && later.amount != next.amount);
  if (!known) {
    return [
      '${every[0].toUpperCase()}${every.substring(1)}',
      'promedio de seis semanas',
    ];
  }
  return [
    _billWhen(next, today: today),
    next.estimated ? 'según las horas marcadas' : 'nómina guardada',
    if (later != null) 'después $every',
  ];
}

/// Cómo queda una compra: el estado, y la cifra que lo prueba.
({String state, String detail}) aheadSpendLabel(
  SpendOutcome outcome, {
  required DateTime today,
}) {
  final day = aheadDay(outcome.week.to, today: today);
  if (outcome.upTo case final upTo?) {
    return switch (outcome.state) {
      SpendState.enough => (
          state: 'Alcanza',
          detail: outcome.thisWeek > 0
              ? 'quedan ${cashMoney(outcome.thisWeek)} esta semana'
              : 'se lleva lo de esta semana',
        ),
      _ => (state: 'No alcanza', detail: 'hasta ${cashMoney(upTo)}'),
    };
  }
  return switch (outcome.state) {
    // Una compra que cabe en esta semana no baja lo de las que vienen: con ella
    // puesta, repetir la cifra semanal se leía como si no se hubiera restado.
    SpendState.enough => (
        state: 'Alcanza',
        detail: outcome.thisWeek > 0
            ? 'quedan ${cashMoney(outcome.thisWeek)} esta semana'
            : '${cashMoney(outcome.perWeek)} a la semana desde el lunes',
      ),
    SpendState.tight => (
        state: 'Justo',
        detail: 'al $day quedan ${aheadAbout(outcome.left)}',
      ),
    SpendState.short => (
        state: 'No alcanza',
        detail: 'al $day faltan ${aheadAbout(outcome.left)}',
      ),
  };
}

/// La temporada que la cuenta lleva, si cambia: `Enero vende 12 % menos`.
String? aheadSeason(List<CashWeek> weeks) {
  for (final week in weeks) {
    if (week.season.abs() < 5) continue;
    // El mes de la semana es el de su jueves.
    final middle = week.to.subtract(const Duration(days: 3));
    final month = _months[middle.month - 1];
    return '${month[0].toUpperCase()}${month.substring(1)} vende '
        '${week.season.abs()} % ${week.season < 0 ? 'menos' : 'más'}';
  }
  return null;
}

/// Lo que se ve al anotar un pago.
String aheadSettledLabel(BillSource source, String title) => switch (source) {
      BillSource.none => '$title · no se debía',
      BillSource.bank => '$title · pagado, llega con la cartola',
      _ => '$title · pagado',
    };
