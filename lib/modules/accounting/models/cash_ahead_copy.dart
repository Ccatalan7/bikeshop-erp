import 'cash_ahead.dart';
import 'cash_count_copy.dart';
import 'purchase_month.dart';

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
  if (days > 1 && days < 7) return aheadWeekday(day);
  return aheadDay(day, today: today);
}

/// `domingo 20`.
String aheadWeekday(DateTime day) => '${_weekdays[day.weekday - 1]} ${day.day}';

/// `$366 mil`, `$1.063 mil`: la etiqueta de una barra. Siempre en miles, para
/// que se comparen de un vistazo.
String aheadRound(int amount) {
  final sign = amount < 0 ? '−' : '';
  final value = amount.abs();
  return value < 1000
      ? '$sign${cashMoney(value)}'
      : '$sign${cashMoney((value / 1000).round())} mil';
}

/// En miles, sin su signo: `$170.000` y no `$169.891`. Es una proyección, y al peso
/// cambia con cada venta.
String aheadAbout(int amount) =>
    cashMoney((amount / 1000).round().abs() * 1000);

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
    if (_billMissing(bill) case final missing?) missing,
    if (bill.estimated) 'estimado',
    if (planned != null && repeat != BillRepeat.once)
      repeat.label.toLowerCase(),
  ];
}

/// El banco ya dijo que no está: `no está en la cartola al 30 dic`.
String? _billMissing(CashBill bill) => switch (bill.missing) {
      final day? => 'no está en la cartola al ${aheadShortDay(day)}',
      null => null,
    };

/// Lo que se descuenta de lo que hay: `Falta que aparezcan 3 pagos`.
String aheadWaitingTitle(CashWaiting waiting) => switch (waiting.rows.length) {
      1 => 'Falta que aparezca 1 pago',
      final several => 'Falta que aparezcan $several pagos',
    };

/// Cuáles son: `Contador · IVA de noviembre · Sueldos`.
List<String> aheadWaitingFacts(CashWaiting waiting) =>
    [for (final bill in waiting.rows) bill.title];

/// Uno de ellos: cuándo venció, o qué día dijo alguien que salió del banco.
List<String> aheadWaitingBillFacts(CashBill bill, {required DateTime today}) =>
    [
      if (bill.paidOn case final day?)
        'Pagado el ${aheadDay(day, today: today)}'
      else
        _billWhen(bill, today: today),
      if (bill.estimated) 'estimado',
    ];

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
    ...aheadWeekFacts(next, today: today),
    if (later != null) 'después $every'
  ];
}

/// Una semana de sueldos que se sabe cuánto es.
List<String> aheadWeekFacts(CashBill week, {required DateTime today}) => [
      _billWhen(week, today: today),
      week.estimated ? 'según las horas marcadas' : 'nómina guardada',
      if (_billMissing(week) case final missing?) missing,
    ];

/// `dic`.
String aheadShortMonth(DateTime month) =>
    _months[month.month - 1].substring(0, 3);

/// `noviembre`, y con su año si es el mismo mes que corre, un año antes.
String purchaseMonthName(DateTime month, PurchaseMonth plan) =>
    '${_months[month.month - 1]}'
    '${month.month == plan.month.month && month != plan.month ? ' de ${month.year}' : ''}';

/// La parte de lo que entra que se compra, sin decimales: `26`.
int purchaseShare(PurchaseMonth plan) => (plan.share ?? 0).round();

/// `Para comprar en diciembre`, o `Pasado en diciembre` si ya no queda.
String purchaseLeftLabel(PurchaseMonth plan) =>
    '${plan.left < 0 ? 'Pasado' : 'Para comprar'} en '
    '${_months[plan.month.month - 1]}';

/// El mes que corre: `enero`.
String purchaseMonthOf(PurchaseMonth plan) => _months[plan.month.month - 1];

/// Dónde se corta la lista de lo que falta: `Hasta aquí cabe en diciembre`.
String purchaseCutLabel(PurchaseMonth plan) =>
    'Hasta aquí cabe en ${_months[plan.month.month - 1]}';

/// De dónde sale lo que queda: `de $797.000 · comprado $415.000 · pedido $86.000`.
List<String> purchaseBudgetFacts(PurchaseMonth plan) => [
      if (plan.budget case final budget?) 'de ${aheadAbout(budget)}',
      'comprado ${aheadAbout(plan.bought)}',
      if (plan.ordered > 0) 'pedido ${aheadAbout(plan.ordered)}',
    ];

/// Lo de un mes: `34 % de $2.881.000 que entraron`. El que corre va a medias.
List<String> purchaseTurnFacts(PurchaseTurn turn, PurchaseMonth plan) {
  final current = turn.month == plan.month;
  return [
    if (turn.percent case final percent?)
      '$percent % de ${aheadAbout(turn.income)} '
          '${current ? 'que van' : 'que entraron'}',
    if (current && plan.ordered > 0) 'pedido ${aheadAbout(plan.ordered)}',
  ];
}

/// Si una compra cabe en lo que queda del mes. No dice si hay plata: eso es otra
/// cuenta. Pasarse avisa y no impide pedir.
({bool fits, String state, String detail}) purchaseFitLabel(
  PurchaseMonth plan,
  int amount, {
  required DateTime today,
}) {
  final after = plan.left - amount;
  if (after >= 0) {
    return (
      fits: true,
      state: 'Cabe',
      detail: 'quedan ${aheadAbout(after)} para '
          '${_months[plan.month.month - 1]}',
    );
  }
  final next = DateTime.utc(plan.month.year, plan.month.month + 1);
  final soon = next.difference(today).inDays <= 7;
  return (
    fits: false,
    state: 'Se pasa',
    detail: [
      '${aheadAbout(after)} sobre el presupuesto',
      // En los últimos días también sirve saber con cuánto parte el otro.
      if (plan.nextBudget case final budget? when soon && amount <= budget)
        '${_months[next.month - 1]} parte con ${aheadAbout(budget)}',
    ].join(' · '),
  );
}

/// Lo que se ve al anotar un pago.
String aheadSettledLabel(BillSource source, String title) => switch (source) {
      BillSource.none => '$title · no se debía',
      BillSource.bank => '$title · pagado, llega con la cartola',
      _ => '$title · pagado',
    };
