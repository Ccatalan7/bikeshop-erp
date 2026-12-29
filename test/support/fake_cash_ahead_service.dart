import 'package:vinabike_erp/modules/accounting/models/cash_ahead.dart';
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
  Future<CashAhead> loadForBuying() => load();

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

/// Un taller inventado, el jueves 17 de diciembre. La semana más justa es la del
/// 4 de enero, por una compra grande.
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
      'cushion': 100000,
      'budget': 41000,
      'tight': '2027-01-04',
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
      'weeks': [
        _week('2026-12-17', '2026-12-20', 255000, 5000, 100000, 579000),
        _week('2026-12-21', '2026-12-27', 510000, 10000, 130000, 949000),
        _week('2026-12-28', '2027-01-03', 510000, 10000, 100000, 1349000),
        _week('2027-01-04', '2027-01-10', 408000, 10000, 1500000, 247000,
            season: -20),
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

Map<String, Object?> _week(
  String from,
  String to,
  int income,
  int others,
  int bills,
  int balance, {
  int season = 0,
}) =>
    {
      'from': from,
      'to': to,
      'income': income,
      'others': others,
      'bills': bills,
      'balance': balance,
      'season': season,
    };
