import 'package:flutter/foundation.dart';

import 'purchase_month.dart';

// Cuánto queda para comprar este mes, cuánto hay y qué viene (`cash_ahead_v1`,
// 20261218010000). Cuánto comprar sale del registro de compras y no del saldo
// ([PurchaseMonth]). De lo que hay se descuenta lo que falta que aparezca en el
// banco ([CashWaiting], 20261231022000). Qué dice la pantalla lo pone
// `cash_ahead_copy.dart`.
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
    this.waits = false,
    this.paidOn,
    this.missing,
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

  /// La cartola todavía no puede traerlo: está en [CashAhead.waiting], y aquí
  /// sigue sólo para las versiones que no lo conocen.
  final bool waits;

  /// Alguien ya dijo que salió del banco ese día.
  final DateTime? paidOn;

  /// Hasta qué día llega la cartola que ya lo cubre y no lo trae: falta pagarlo.
  final DateTime? missing;

  /// Lo agregado a mano, la compra, el pedido o la nómina guardada.
  final String? refId;

  /// Los sueldos se pagan en Planilla, una compra en Compras. Uno que alguien ya
  /// dijo que salió del banco no se contesta otra vez.
  bool get canSettle =>
      paidOn == null &&
      (kind == CashBillKind.vat ||
          kind == CashBillKind.monthly ||
          kind == CashBillKind.planned);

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
      waits: raw['waits'] == true,
      paidOn: _day(raw['paid']),
      missing: _day(raw['missing']),
      refId: _text(raw['ref']),
    );
  }
}

/// Lo que falta que aparezca en el banco: venció después del último día de la
/// cartola, así que ya salió o se debe, y ese saldo no lo sabe.
@immutable
class CashWaiting {
  const CashWaiting({required this.items, required this.total, this.through});

  /// Por fecha.
  final List<CashBill> items;
  final int total;

  /// Hasta qué día llega la última cartola.
  final DateTime? through;

  /// Un renglón cada uno. Las semanas de sueldos son uno solo, como en «Hoy»:
  /// lleva a la más vieja.
  List<CashBill> get rows {
    final wages = [
      for (final bill in items)
        if (bill.kind == CashBillKind.wages) bill,
    ];
    return [
      for (final bill in items)
        if (bill.kind != CashBillKind.wages || wages.length == 1)
          bill
        else if (identical(bill, wages.first))
          CashBill(
            key: bill.key,
            kind: bill.kind,
            title: 'Sueldos de ${wages.length} semanas',
            amount: wages.fold(0, (sum, week) => sum + week.amount),
            on: bill.on,
            refId: bill.refId,
          ),
    ];
  }

  static CashWaiting? fromMap(Object? raw) {
    if (raw is! Map || raw['items'] is! List) return null;
    final items = [
      for (final entry in raw['items'] as List)
        if (CashBill.fromMap(entry) case final bill?) bill,
    ];
    final total = _integer(raw['total']);
    if (items.isEmpty || total == null) return null;
    return CashWaiting(
      items: items,
      total: total,
      through: _day(raw['through']),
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

/// La cuenta entera.
@immutable
class CashAhead {
  const CashAhead({
    required this.today,
    required this.funds,
    required this.total,
    required this.bills,
    this.waiting,
    this.plan,
    this.short,
    this.tight,
    this.usualIncome = 0,
    this.planned = const [],
  });

  final DateTime today;
  final CashFunds funds;

  /// La caja, el banco y las tarjetas, sumados.
  final int total;

  /// Lo que falta que aparezca en el banco. Nulo si no falta nada.
  final CashWaiting? waiting;

  /// Lo que queda de verdad: lo que ya salió o se debe no es plata que haya.
  int get available => total - (waiting?.total ?? 0);

  /// Por fecha.
  final List<CashBill> bills;

  /// El presupuesto de compra del mes. Nulo si el taller no tiene todavía compras
  /// en tres meses.
  final PurchaseMonth? plan;

  /// Cuánto falta para pagar lo que viene y guardar una semana de sueldos, con lo
  /// que hay y lo que entra, sin comprar nada.
  final int? short;

  /// La semana más justa.
  final DateTime? tight;
  final int usualIncome;
  final List<PlannedBill> planned;

  /// Por fecha y, en el mismo día, el más grande primero.
  List<CashBill> get coming => [
        for (final bill in bills)
          if (!bill.unclear && !bill.waits) bill,
      ]..sort((a, b) {
          final day = a.on.compareTo(b.on);
          return day != 0 ? day : b.amount.compareTo(a.amount);
        });

  List<CashBill> get unclear => [
        for (final bill in bills)
          if (bill.unclear && !bill.waits) bill,
      ];

  static CashAhead? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final today = _day(raw['today']);
    final total = _integer(raw['total']);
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
      waiting: CashWaiting.fromMap(raw['waiting']),
      bills: list(raw['bills'], CashBill.fromMap),
      plan: PurchaseMonth.fromMap(raw['month']),
      short: _integer(raw['short']),
      tight: _day(raw['tight']),
      usualIncome: _integer(normal['income']) ?? 0,
      planned: list(raw['planned'], PlannedBill.fromMap),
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
