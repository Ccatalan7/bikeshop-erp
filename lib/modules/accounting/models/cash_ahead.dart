import 'package:flutter/foundation.dart';

// Cuánto hay, qué viene y cuánto queda para comprar (`cash_ahead_v1`,
// 20261218010000). La base dice lo que queda cada semana sin comprar nada; aquí
// se resta lo que se compre. Qué dice la pantalla lo pone `cash_ahead_copy.dart`.
//
// Todas las fechas son días del taller, sin hora.

/// Lo que hay hoy en cada parte.
@immutable
class CashFunds {
  const CashFunds({
    this.cash = 0,
    this.cashAt,
    this.bank = 0,
    this.bankAt,
    this.cards = 0,
    this.cardsFrom,
    this.cardsTo,
    this.outside = 0,
  });

  final int cash;

  /// Cuándo se contó por última vez.
  final DateTime? cashAt;

  final int bank;

  /// Hasta qué día llega la última cartola.
  final DateTime? bankAt;

  /// Lo vendido con tarjeta que el banco todavía no abona.
  final int cards;
  final DateTime? cardsFrom;
  final DateTime? cardsTo;

  /// Salió de la caja para el banco y la cartola no lo muestra. No se suma.
  final int outside;

  static CashFunds fromMap(Object? raw) {
    final map = raw is Map ? raw : const {};
    return CashFunds(
      cash: _integer(map['cash']) ?? 0,
      cashAt: DateTime.tryParse(_text(map['cash_at']) ?? '')?.toUtc(),
      bank: _integer(map['bank']) ?? 0,
      bankAt: _day(map['bank_at']),
      cards: _integer(map['cards']) ?? 0,
      cardsFrom: _day(map['cards_from']),
      cardsTo: _day(map['cards_to']),
      outside: _integer(map['outside']) ?? 0,
    );
  }
}

enum CashBillKind {
  vat('vat'),

  /// Se aprendió solo: al mismo, una vez al mes y casi por lo mismo.
  monthly('monthly'),

  /// Alguien lo agregó.
  planned('planned'),
  wages('wages'),

  /// Una compra recibida que se debe.
  purchase('purchase'),

  /// Un pedido que el proveedor espera que se transfiera.
  order('order');

  const CashBillKind(this.code);

  final String code;

  static CashBillKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Un pago que viene, o uno que venció y no aparece pagado.
@immutable
class CashBill {
  const CashBill({
    required this.key,
    required this.kind,
    required this.title,
    required this.amount,
    required this.on,
    this.estimated = false,
    this.unclear = false,
    this.refId,
  });

  final String key;
  final CashBillKind kind;
  final String title;
  final int amount;
  final DateTime on;
  final bool estimated;

  /// Venció y no aparece pagado: se pregunta, y no se descuenta.
  final bool unclear;

  /// Lo agregado a mano, la compra, el pedido o la nómina guardada.
  final String? refId;

  /// Los sueldos se pagan en Planilla, una compra en Compras.
  bool get canSettle =>
      kind == CashBillKind.vat ||
      kind == CashBillKind.monthly ||
      kind == CashBillKind.planned;

  /// Dónde se resuelve lo que no se marca aquí. Los sueldos, en la nómina de
  /// esa semana; si nadie la guardó, en Nóminas.
  String? get route => switch (kind) {
        CashBillKind.purchase when refId != null => '/purchases/$refId',
        CashBillKind.order => '/purchases',
        CashBillKind.wages => Uri(
            path: '/hr/payroll',
            queryParameters: refId == null ? null : {'voucher': refId!},
          ).toString(),
        _ => null,
      };

  static CashBill? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final kind = CashBillKind.fromCode(raw['kind']);
    final amount = _integer(raw['amount']);
    final on = _day(raw['on']);
    if (key == null || kind == null || amount == null || on == null) {
      return null;
    }
    return CashBill(
      key: key,
      kind: kind,
      title: _text(raw['title']) ?? 'Pago',
      amount: amount,
      on: on,
      estimated: raw['estimated'] == true,
      unclear: raw['unclear'] == true,
      refId: _text(raw['ref']),
    );
  }
}

/// Una semana, sin comprar nada.
@immutable
class CashWeek {
  const CashWeek({
    required this.from,
    required this.to,
    required this.income,
    required this.others,
    required this.bills,
    required this.balance,
    this.season = 0,
  });

  final DateTime from;
  final DateTime to;
  final int income;

  /// Los gastos chicos de siempre.
  final int others;

  /// Lo que vence esa semana.
  final int bills;

  /// Lo que hay al terminarla.
  final int balance;

  /// Cuánto más o menos se vende que ahora, en %, como el año pasado.
  final int season;

  bool contains(DateTime day) => !day.isBefore(from) && !day.isAfter(to);

  static CashWeek? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = _day(raw['from']);
    final to = _day(raw['to']);
    final balance = _integer(raw['balance']);
    if (from == null || to == null || balance == null) return null;
    return CashWeek(
      from: from,
      to: to,
      income: _integer(raw['income']) ?? 0,
      others: _integer(raw['others']) ?? 0,
      bills: _integer(raw['bills']) ?? 0,
      balance: balance,
      season: _integer(raw['season']) ?? 0,
    );
  }
}

/// Un pago agregado a mano, para cambiarlo.
@immutable
class PlannedBill {
  const PlannedBill({
    required this.id,
    required this.label,
    required this.amount,
    required this.firstOn,
    this.everyMonths,
  });

  final String id;
  final String label;
  final int amount;
  final DateTime firstOn;

  /// Nulo si es una sola vez.
  final int? everyMonths;

  static PlannedBill? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final label = _text(raw['label']);
    final amount = _integer(raw['amount']);
    final firstOn = _day(raw['first_on']);
    if (id == null || label == null || amount == null || firstOn == null) {
      return null;
    }
    return PlannedBill(
      id: id,
      label: label,
      amount: amount,
      firstOn: firstOn,
      everyMonths: _integer(raw['every']),
    );
  }
}

/// Cada cuánto se repite un pago.
enum BillRepeat {
  once(null, 'Una vez'),
  monthly(1, 'Cada mes'),
  quarterly(3, 'Cada 3 meses'),
  halfYearly(6, 'Cada 6 meses'),
  yearly(12, 'Cada año');

  const BillRepeat(this.months, this.label);

  final int? months;
  final String label;

  static BillRepeat of(int? months) {
    for (final repeat in values) {
      if (repeat.months == months) return repeat;
    }
    return BillRepeat.monthly;
  }
}

/// De dónde salió un pago que ya se hizo.
enum BillSource {
  bank('bank', 'Del banco'),
  cash('cash', 'De la caja'),

  /// El efectivo que salió de la caja para depositarlo.
  handed('handed', 'De lo que iba al banco'),
  owner('owner', 'Lo puso otra persona'),
  none('none', 'No se debía');

  const BillSource(this.code, this.label);

  final String code;
  final String label;
}

/// Cómo queda una compra hecha hoy.
enum SpendState {
  /// Alcanza y sigue quedando una semana de sueldos.
  enough,

  /// Alcanza, pero en alguna semana queda menos que eso.
  tight,

  /// En alguna semana falta.
  short,
}

@immutable
class SpendOutcome {
  const SpendOutcome({
    required this.state,
    required this.left,
    required this.week,
    this.perWeek = 0,
    this.thisWeek = 0,
    this.upTo,
  });

  final SpendState state;

  /// Lo que queda en la semana más justa; bajo cero, lo que falta.
  final int left;
  final CashWeek week;

  /// Lo que se puede comprar por semana desde el lunes.
  final int perWeek;

  /// Lo que todavía se puede comprar esta semana. Cero si la compra se llevó
  /// más de lo que le tocaba.
  final int thisWeek;

  /// Hasta cuánto puede llegar un pedido, para quien compra sin llevar la
  /// contabilidad: se le dice el tope y no cuánto falta.
  final int? upTo;
}

/// La cuenta entera.
@immutable
class CashAhead {
  const CashAhead({
    required this.today,
    required this.funds,
    required this.total,
    required this.cushion,
    required this.bills,
    required this.weeks,
    required this.budget,
    this.short,
    this.usualIncome = 0,
    this.usualPurchases = 0,
    this.planned = const [],
    this.onlyBudget = false,
  });

  final DateTime today;
  final CashFunds funds;
  final int total;

  /// Una semana de sueldos: bajo eso no se compra.
  final int cushion;

  /// Por fecha.
  final List<CashBill> bills;
  final List<CashWeek> weeks;

  /// Lo que se puede comprar por semana.
  final int budget;

  /// Cuánto falta en la semana más justa sin comprar nada.
  final int? short;
  final int usualIncome;
  final int usualPurchases;
  final List<PlannedBill> planned;

  /// Lo que recibe quien compra sin llevar la contabilidad
  /// (`purchase_budget_v1`): cuánto a la semana y, en la única semana de
  /// [weeks], hasta cuánto puede llegar un pedido. Sin plata, pagos ni sueldos.
  final bool onlyBudget;

  /// Por fecha y, en el mismo día, el más grande primero.
  List<CashBill> get coming => [
        for (final bill in bills)
          if (!bill.unclear) bill,
      ]..sort((a, b) {
          final day = a.on.compareTo(b.on);
          return day != 0 ? day : b.amount.compareTo(a.amount);
        });

  List<CashBill> get unclear => [
        for (final bill in bills)
          if (bill.unclear) bill,
      ];

  /// Sin ventas ni plata registrada no hay cuenta que mostrar.
  bool get isEmpty =>
      !onlyBudget && total == 0 && usualIncome == 0 && bills.isEmpty;

  static int _days(DateTime from, DateTime to) =>
      to.difference(from).inDays + 1;

  /// Cuánto se compra en total hasta terminar [week], comprando [perWeek]. Con
  /// una compra hoy, esta semana no se compra nada más.
  int purchasesUntil(CashWeek week, {int spend = 0, required int perWeek}) {
    final from =
        spend > 0 ? weeks.first.to.add(const Duration(days: 1)) : today;
    final days = _days(from, week.to);
    return spend + (days <= 0 ? 0 : (perWeek * days / 7).round());
  }

  /// Lo que queda al final de cada semana comprando lo que se puede.
  List<int> leftByWeek({int spend = 0}) {
    final perWeek = spend > 0 ? (spendOutcome(spend)?.perWeek ?? 0) : budget;
    return [
      for (final week in weeks)
        week.balance - purchasesUntil(week, spend: spend, perWeek: perWeek),
    ];
  }

  /// Cómo queda el taller con una compra de [amount] hoy.
  SpendOutcome? spendOutcome(int amount) {
    if (amount <= 0 || weeks.isEmpty) return null;
    var tightest = weeks.first;
    for (final week in weeks) {
      if (week.balance < tightest.balance) tightest = week;
    }
    final left = tightest.balance - amount;
    if (left < cushion) {
      return SpendOutcome(
        state: left < 0 ? SpendState.short : SpendState.tight,
        left: left,
        week: tightest,
        upTo: onlyBudget ? tightest.balance : null,
      );
    }
    // Desde el lunes. Una compra chica deja esta semana con algo por gastar, pero
    // comprar no sube lo que queda.
    final monday = weeks.first.to.add(const Duration(days: 1));
    num perWeek = budget;
    for (final week in weeks.skip(1)) {
      final each =
          (week.balance - amount - cushion) * 7 / _days(monday, week.to);
      if (each < perWeek) perWeek = each;
    }
    final rest = budget * _days(today, weeks.first.to) / 7 - amount;
    return SpendOutcome(
      state: SpendState.enough,
      left: left,
      week: tightest,
      perWeek: (perWeek / 1000).floor() * 1000,
      thisWeek: rest > 0 ? (rest / 1000).floor() * 1000 : 0,
      upTo: onlyBudget ? tightest.balance : null,
    );
  }

  static CashAhead? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final today = _day(raw['today']);
    final onlyBudget = raw['only_budget'] == true;
    final total = onlyBudget ? 0 : _integer(raw['total']);
    if (today == null || total == null) return null;
    List<T> list<T>(Object? value, T? Function(Object?) read) => [
          if (value is List)
            for (final entry in value)
              if (read(entry) case final T item) item,
        ];
    final normal = raw['normal'] is Map ? raw['normal'] as Map : const {};
    return CashAhead(
      today: today,
      funds: CashFunds.fromMap(raw['funds']),
      total: total,
      cushion: _integer(raw['cushion']) ?? 0,
      bills: list(raw['bills'], CashBill.fromMap),
      weeks: list(raw['weeks'], CashWeek.fromMap),
      budget: _integer(raw['budget']) ?? 0,
      short: _integer(raw['short']),
      usualIncome: _integer(normal['income']) ?? 0,
      usualPurchases: _integer(normal['purchases']) ?? 0,
      planned: list(raw['planned'], PlannedBill.fromMap),
      onlyBudget: onlyBudget,
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _integer(Object? value) =>
    value is num ? value.round() : num.tryParse('${value ?? ''}')?.round();

/// Un día sin hora, siempre a medianoche UTC: restar dos da días enteros.
DateTime? _day(Object? value) {
  final day = DateTime.tryParse(_text(value) ?? '');
  return day == null ? null : DateTime.utc(day.year, day.month, day.day);
}
