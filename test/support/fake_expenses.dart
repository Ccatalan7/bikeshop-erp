import 'dart:async';

import 'package:vinabike_erp/modules/accounting/models/expense_page.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

/// Un gasto inventado, en la forma en que lo guarda la base.
class FakeExpense {
  const FakeExpense(
    this.day,
    this.total, {
    required this.kind,
    this.notes,
    this.supplier,
    this.method = 'Efectivo',
    this.document,
    this.owes = 0,
    this.state,
  });

  final DateTime day;
  final int total;

  /// El código de su cuenta.
  final String kind;
  final String? notes;
  final String? supplier;
  final String method;
  final String? document;
  final int owes;
  final String? state;
}

const fakeExpenseKinds = {
  'sueldos': 'Sueldos',
  '6201': 'Arriendo de Locales',
  '6402': 'Gastos por Transporte',
  '5102': 'Repuestos de talleres locales',
  '7001': 'Insumos de Taller',
  '6205': 'Suministros de Oficina',
  '6207': 'Servicios Digitales',
  '6202-02': 'Luz',
};

DateTime _d(int month, int day) => DateTime(2026, month, day);

/// Tres meses de un taller inventado, al 29 de diciembre.
final fakeExpenses = <FakeExpense>[
  FakeExpense(_d(12, 28), 4950,
      kind: '7001',
      notes: 'X1 ALCOHOL ISOPROPILICO',
      supplier: 'Ferretería El Roble'),
  for (final (name, total, method) in const [
    ('Ana Soto', 148000, 'Transferencia'),
    ('Beto Rojas', 96500, 'Transferencia'),
    ('Carla Pinto', 54000, 'Efectivo'),
  ])
    FakeExpense(_d(12, 27), total,
        kind: 'sueldos',
        notes: 'Pago de salario: $name',
        supplier: name,
        method: method),
  FakeExpense(_d(12, 23), 12400,
      kind: '6402',
      notes: 'Entrega / transporte compra 8841 · Ciclo Norte',
      supplier: 'Transportes del Sur',
      document: '1377'),
  FakeExpense(_d(12, 22), 35000,
      kind: '5102', notes: 'x1 Cadena 10V', supplier: 'Taller Amigo'),
  FakeExpense(_d(12, 19), 6500,
      kind: '7001', notes: '+DESOXIDANTE\n+CEPILLO METALICO'),
  FakeExpense(_d(12, 15), 420000,
      kind: '6201',
      notes: 'Arriendo de diciembre',
      supplier: 'Inmobiliaria Los Aromos',
      method: 'Transferencia'),
  for (final (name, total) in const [
    ('Ana Soto', 140500),
    ('Beto Rojas', 99000)
  ])
    FakeExpense(_d(12, 13), total,
        kind: 'sueldos',
        notes: 'Pago de salario: $name',
        supplier: name,
        method: 'Transferencia'),
  FakeExpense(_d(12, 10), 1200,
      kind: '6205', notes: 'Lavaloza', supplier: 'Almacén Capri'),
  FakeExpense(_d(12, 2), 9870,
      kind: '6207',
      notes: 'Publicidad en Instagram',
      supplier: 'Meta',
      method: 'Tarjeta de Crédito/Débito'),
  FakeExpense(_d(11, 30), 38600,
      kind: '6202-02',
      notes: 'Luz de noviembre',
      supplier: 'Compañía de Luz',
      method: 'Transferencia'),
  for (final (name, total) in const [
    ('Ana Soto', 133000),
    ('Beto Rojas', 91000)
  ])
    FakeExpense(_d(11, 29), total,
        kind: 'sueldos',
        notes: 'Pago de salario: $name',
        supplier: name,
        method: 'Transferencia'),
  FakeExpense(_d(11, 24), 13310,
      kind: '6402',
      notes: 'Entrega / transporte compra 8790 · Ciclo Norte',
      supplier: 'Transportes del Sur'),
  FakeExpense(_d(11, 20), 8290,
      kind: '7001',
      notes: 'Extractor de pernos',
      supplier: 'Ferretería El Roble'),
  FakeExpense(_d(11, 13), 420000,
      kind: '6201',
      notes: 'Arriendo de noviembre',
      supplier: 'Inmobiliaria Los Aromos',
      method: 'Transferencia'),
  FakeExpense(_d(11, 11), 26400,
      kind: '5102',
      notes: '2x cámara 29\n2x cámara 20',
      supplier: 'Taller Amigo'),
  FakeExpense(_d(10, 30), 1000, kind: '6205', notes: 'Bolsas de basura'),
  FakeExpense(_d(10, 14), 420000,
      kind: '6201',
      notes: 'Arriendo de octubre',
      supplier: 'Inmobiliaria Los Aromos',
      method: 'Transferencia'),
];

/// Contesta como `expenses_page_v1` sobre gastos inventados: las mismas llaves,
/// los sueldos de un día juntos y los totales sólo para quien lleva la
/// contabilidad.
class FakeExpenseBase {
  FakeExpenseBase({List<FakeExpense>? expenses, this.books = true})
      : expenses = [...expenses ?? fakeExpenses];

  final List<FakeExpense> expenses;
  final bool books;
  final asked = <Map<String, dynamic>>[];
  bool fails = false;
  Completer<void>? hold;

  static final today = DateTime(2026, 12, 29);

  Future<ExpensePage> fetch(ExpensePageQuery query, int page) async {
    final request = query.toJson(page);
    asked.add(request);
    await hold?.future;
    if (fails) throw StateError('sin conexión');
    return ExpensePage.fromJson(answer(query, page));
  }

  Map<String, dynamic> answer(ExpensePageQuery query, int page,
      {int size = ExpensePageQuery.size}) {
    final search = RowSearch(query.search);
    final all = expenses.toList()..sort((a, b) => b.day.compareTo(a.day));
    final matched = [
      for (final one in all)
        if ((query.from == null || !one.day.isBefore(query.from!)) &&
            (query.to == null || !one.day.isAfter(query.to!)) &&
            (!query.owed || one.owes > 0) &&
            search.matches([
              one.notes,
              one.supplier,
              one.method,
              one.document,
              '${one.total}',
              fakeExpenseKinds[one.kind],
            ]))
          one,
    ];
    final found = [
      for (final one in matched)
        if (query.kind == null || one.kind == query.kind) one,
    ];
    double sum(Iterable<FakeExpense> of) => of
        .where((one) => one.state != 'void')
        .fold(0, (total, one) => total + one.total);
    final lines = <String, List<FakeExpense>>{};
    for (final one in found) {
      final together = one.kind == 'sueldos' &&
          found.where((o) => o.kind == 'sueldos' && o.day == one.day).length >
              1;
      lines
          .putIfAbsent(
              together
                  ? 'sueldos-${_day(one.day)}'
                  : 'g-${expenses.indexOf(one)}',
              () => [])
          .add(one);
    }
    final keys = lines.keys.toList();
    String month(FakeExpense one) => _day(one.day).substring(0, 7);
    final months = {for (final one in found) month(one)};
    final kinds = {for (final one in matched) one.kind}.toList()
      ..sort((a, b) => sum(matched.where((o) => o.kind == b))
          .compareTo(sum(matched.where((o) => o.kind == a))));
    final owed = all.where((one) => one.owes > 0);
    return {
      'tenant_id': 'shop',
      'page': page,
      'total': keys.length,
      'books': books,
      'today': _day(today),
      'all': all.length,
      'count': found.length,
      'sum': books ? sum(found) : null,
      'owed': {
        'count': owed.length,
        'total': owed.fold(0, (total, one) => total + one.owes),
      },
      'months': [
        for (final key in months)
          {
            'month': '$key-01',
            'count': found.where((one) => month(one) == key).length,
            if (books) 'total': sum(found.where((one) => month(one) == key)),
            if (books && key == '2026-11')
              'by_now': sum(found.where(
                  (one) => month(one) == key && one.day.day <= today.day)),
          },
      ],
      'kinds': [
        for (final kind in kinds)
          {
            'id': kind,
            'name': fakeExpenseKinds[kind],
            'count': matched.where((one) => one.kind == kind).length,
            if (books) 'total': sum(matched.where((one) => one.kind == kind)),
          },
      ],
      'rows': [
        for (final (index, key)
            in keys.indexed.skip((page - 1) * size).take(size))
          {
            'tenant_id': 'shop',
            'key': key,
            'day': _day(lines[key]!.first.day),
            'opens': index == 0 ||
                month(lines[key]!.first) !=
                    month(lines[keys[index - 1]]!.first),
            'closes': index == keys.length - 1 ||
                month(lines[key]!.first) !=
                    month(lines[keys[index + 1]]!.first),
            'total': sum(lines[key]!),
            'items': [
              for (final one in lines[key]!)
                {
                  'id': 'g-${expenses.indexOf(one)}',
                  'number': 'GTO-${expenses.indexOf(one)}',
                  if (one.notes != null) 'notes': one.notes,
                  if (one.supplier != null) 'supplier': one.supplier,
                  if (one.document != null) 'document': one.document,
                  'kind': fakeExpenseKinds[one.kind],
                  'method': one.method,
                  'total': one.total,
                  if (one.owes > 0) 'owes': one.owes,
                  if (one.state != null) 'state': one.state,
                },
            ],
          },
      ],
    };
  }

  static String _day(DateTime day) => day.toIso8601String().substring(0, 10);
}
