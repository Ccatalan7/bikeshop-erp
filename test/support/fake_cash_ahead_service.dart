import 'package:vinabike_erp/modules/accounting/models/cash_ahead.dart';
import 'package:vinabike_erp/modules/accounting/models/purchase_month.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_ahead_service.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_service.dart';

/// La cuenta de una prueba: lo que devuelve la base, y lo que se le mandó.
class FakeCashAheadService extends CashAheadService {
  FakeCashAheadService([Map<String, Object?>? raw])
      : raw = raw ?? cashAheadRaw();

  Map<String, Object?> raw;

  /// Los errores de los próximos envíos, en orden. Nulo es que llegó.
  final List<Object?> failures = [];
  Object? loadFailure;
  int reads = 0;
  final List<String> sent = [];

  /// El gasto que deja un pago de la caja.
  String? expenseId;

  @override
  Future<CashAhead> load() async {
    reads++;
    if (loadFailure case final failure?) throw failure;
    return CashAhead.fromMap(raw)!;
  }

  @override
  Future<PurchaseMonth?> loadForBuying() async => (await load()).plan;

  Future<void> _send(String what) async {
    sent.add(what);
    final failure = failures.isEmpty ? null : failures.removeAt(0);
    if (failure != null) throw failure;
    CashCountService.changes.value++;
  }

  @override
  Future<void> save(PlannedBill bill, {bool active = true}) => _send(
      '${active ? 'guardar' : 'quitar'} ${bill.label} ${bill.amount} '
      '${bill.firstOn.toIso8601String().substring(0, 10)} ${bill.everyMonths}');

  @override
  Future<BillSettlement> settle(
    String key, {
    required int amount,
    required DateTime paidOn,
    required BillSource source,
  }) async {
    await _send('pagado $key $amount '
        '${paidOn.toIso8601String().substring(0, 10)} ${source.code}');
    (raw['bills']! as List).removeWhere((bill) => (bill as Map)['key'] == key);
    return BillSettlement(key: key, expenseId: expenseId);
  }

  @override
  Future<void> undo(String key) => _send('deshacer $key');
}

/// Un taller inventado, el jueves 17 de diciembre.
Map<String, Object?> cashAheadRaw() => {
      'today': '2026-12-17',
      'total': 429000,
      'funds': {
        'cash': 100000,
        'cash_at': '2026-12-16T22:00:00+00:00',
        'bank': 280000,
        'bank_at': '2026-12-16',
        'cards': 49000,
        'cards_from': '2026-12-15',
        'cards_to': '2026-12-16',
        'outside': 30000,
      },
      'normal': {
        'income': 510000,
        'wages': 100000,
        'others': 10000,
        'purchases': 90000,
      },
      'month': purchaseMonthRaw(),
      'bills': [
        _bill('vat:2026-10', 'vat', 'IVA de octubre', 20000, '2026-11-20',
            estimated: true, unclear: true),
        _bill(
            'planned:p1:2026-12-20', 'planned', 'Contador', 10000, '2026-12-20',
            ref: 'p1'),
        _bill('vat:2026-11', 'vat', 'IVA de noviembre', 90000, '2026-12-20',
            estimated: true),
        _bill('wages:2026-12-14', 'wages', 'Sueldos', 100000, '2026-12-21',
            estimated: true),
        _bill(
            'purchase:c1', 'purchase', 'Mayorista Prueba', 30000, '2026-12-22',
            ref: 'c1'),
        _bill('wages:2026-12-21', 'wages', 'Sueldos', 100000, '2026-12-28',
            estimated: true),
        _bill('wages:2026-12-28', 'wages', 'Sueldos', 100000, '2027-01-04',
            estimated: true),
        _bill('planned:p2:2027-01-05', 'planned', 'Máquina nueva', 1400000,
            '2027-01-05',
            ref: 'p2'),
      ],
      'planned': [
        {
          'id': 'p1',
          'label': 'Contador',
          'amount': 10000,
          'first_on': '2026-12-20',
          'every': 1,
        },
        {
          'id': 'p2',
          'label': 'Máquina nueva',
          'amount': 1400000,
          'first_on': '2027-01-05',
        },
      ],
    };

/// El mismo taller el martes 29, con la cartola del 16: tres pagos que esa
/// cartola no puede traer, y la semana que venció ayer (20261231022000). Con
/// [weeks] en dos, tampoco trae ésa.
Map<String, Object?> cashAheadWaitingRaw({int weeks = 1}) {
  final waiting = [
    _bill('planned:p1:2026-12-20', 'planned', 'Contador', 10000, '2026-12-20',
        ref: 'p1'),
    _bill('vat:2026-11', 'vat', 'IVA de noviembre', 90000, '2026-12-21',
        estimated: true),
    _bill('wages:2026-12-14', 'wages', 'Sueldos', 120000, '2026-12-21',
        ref: 'v1'),
    if (weeks > 1)
      _bill('wages:2026-12-21', 'wages', 'Sueldos', 80000, '2026-12-28',
          ref: 'v2'),
  ];
  final total =
      waiting.fold<int>(0, (sum, bill) => sum + (bill['amount']! as int));
  return {
    ...cashAheadRaw(),
    'today': '2026-12-29',
    'total': 1000000,
    'waiting': {'total': total, 'through': '2026-12-16', 'items': waiting},
    'available': 1000000 - total,
    'funds': {
      'cash': 100000,
      'cash_at': '2026-12-16T22:00:00+00:00',
      'bank': 280000,
      'bank_at': '2026-12-16',
      'cards': 620000,
      'cards_from': '2026-12-15',
      'cards_to': '2026-12-29',
    },
    // Lo que espera sigue aquí, marcado, para las versiones de antes.
    'bills': [
      {...waiting[0], 'unclear': true, 'waits': true},
      {...waiting[1], 'unclear': true, 'waits': true},
      _bill('wages:2026-12-21', 'wages', 'Sueldos', 80000, '2026-12-28',
          ref: 'v2')
        ..addAll({if (weeks > 1) 'waits': true}),
      _bill('wages:2026-12-28', 'wages', 'Sueldos', 100000, '2027-01-04',
          estimated: true),
      _bill('planned:p2:2027-01-05', 'planned', 'Máquina nueva', 1400000,
          '2027-01-05',
          ref: 'p2'),
      _bill('wages:2027-01-04', 'wages', 'Sueldos', 100000, '2027-01-11',
          estimated: true),
    ],
  };
}

Map<String, Object?> _bill(
  String key,
  String kind,
  String title,
  int amount,
  String on, {
  bool estimated = false,
  bool unclear = false,
  String? ref,
}) =>
    {
      'key': key,
      'kind': kind,
      'title': title,
      'amount': amount,
      'on': on,
      if (estimated) 'estimated': true,
      if (unclear) 'unclear': true,
      if (ref != null) 'ref': ref,
    };

/// La cuarta parte de lo que entra. En diciembre van $1.400.000 de $2.700.000, con
/// $230.000 comprados y $97.000 pedidos: quedan $348.000.
Map<String, Object?> purchaseMonthRaw({int left = 348000}) => {
      'month': '2026-12-01',
      'share': 25.0,
      'share_months': 12,
      'income': 1400000,
      'expected': 2700000,
      'budget': 327000 + left,
      'bought': 230000,
      'ordered': 97000,
      'left': left,
      'week': 152000,
      'next': {'month': '2027-01-01', 'budget': 650000},
      'history': [
        for (final (month, income, bought) in [
          ('2025-12-01', 2600000, 700000),
          ('2026-01-01', 2400000, 300000),
          ('2026-02-01', 2200000, 900000),
          ('2026-03-01', 2800000, 800000),
          ('2026-04-01', 2000000, 600000),
          ('2026-05-01', 2000000, 200000),
          ('2026-06-01', 1700000, 400000),
          ('2026-07-01', 1600000, 200000),
          ('2026-08-01', 2000000, 300000),
          ('2026-09-01', 2100000, 900000),
          ('2026-10-01', 2800000, 500000),
          ('2026-11-01', 2500000, 875000),
          ('2026-12-01', 1400000, 230000),
        ])
          {'month': month, 'income': income, 'bought': bought},
      ],
    };
