// flutter test --no-pub --dart-define=SALES_INVOICE_PARITY_SQL=/tmp/invoices.sql \
//   test/unit/sales_invoice_page_parity_test.dart
// Run the generated suite in the offline shape with 20261220030000 applied.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/sales/models/invoice_list_block.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';

String _id(int n) => 'ad650000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
final _now = DateTime.utc(2026, 9, 2, 13, 30);
Map<String, Object?> _row(int n, String status, int balance, int? days,
        {String? name, String? rut}) =>
    {
      'id': _id(n),
      'tenant_id': _id(1),
      'invoice_number': 'FV-${n + 7000}',
      'customer_name': name,
      'customer_rut': rut,
      'source': n.isEven ? 'mechanic_job' : 'manual_sale',
      'total': n.isEven ? 50 : 70,
      'balance': balance,
      'status': status,
      'date': _now.subtract(Duration(days: n % 3)).toIso8601String(),
      'due_date': days == null
          ? null
          : _now.add(Duration(days: days)).toIso8601String(),
    };

// Deliberately unsorted ties. Robot names and synthetic identifiers only.
final _rows = [
  _row(13, 'draft', 40, -1, name: 'Módulo Órbita'),
  _row(12, 'sent', 12, -2, name: 'Órbita', rut: '00.000.012-K'),
  _row(11, 'confirmed', 13, -1, name: 'PIÑÓN'),
  _row(17, 'cancelled', 50, -3, name: 'Órbita'),
  _row(16, 'paid', 0, -4),
  _row(15, 'overdue', 7, null, name: 'estación'),
  _row(14, 'confirmed', 31, 29),
  _row(18, 'confirmed', 10, 30, name: 'Estación'),
  _row(19, 'sent', 13, 0, name: 'Prueba'),
  _row(21, 'paid', 5, 1, name: 'Robot (Z)'),
  _row(22, 'cancelada', 1, 1),
  _row(23, 'vencido', 0, -4),
  _row(20, 'emitida', 10, -9),
];
final _invoices = _rows.map(Invoice.fromJson).toList();

Map<String, Object> _answer(InvoiceListBlock block) => {
      'page': block.page,
      'total': block.total,
      'receivable': block.receivable,
      'overdue': block.overdue,
      'due_in_30_days': block.dueIn30Days,
      'overdue_count': block.overdueCount,
      'rows': [
        for (final r in block.rows)
          [
            r.id,
            r.tenantId,
            r.invoiceNumber,
            r.customerName,
            r.customerRut,
            r.source,
            r.date.microsecondsSinceEpoch,
            r.dueDate?.microsecondsSinceEpoch,
            r.status.name,
            r.total,
            r.balance,
          ],
      ],
    };

void main() {
  test('Activas entra por fecha descendente y cuenta todo el filtro', () {
    final initial = InvoiceListQuery(now: _now);
    expect(initial.toJson(), {
      'page': 1,
      'page_size': 100,
      'sort': 'date',
      'ascending': false,
      'patterns': <String>[],
      'now': _now.toIso8601String(),
    });
    final page = initial.filter(_invoices, pageSize: 2);
    expect(page.rows.map((i) => i.id), [_id(12), _id(15)]);
    expect(page.total, 11);
    expect(page.receivable, 91);
    expect(page.overdue, 25);
    expect(page.overdueCount, 2);
    expect(page.dueIn30Days, 36);
    expect(initial.filter([]).total, 0);
    final cancelled =
        InvoiceListQuery(now: _now, status: InvoiceStatus.cancelled)
            .filter(_invoices);
    expect(cancelled.total, 2);
    expect(cancelled.receivable, 0);
    expect(cancelled.overdueCount, 0);
    expect(initial.filter(_invoices, page: 300, pageSize: 2).page, 6);
  });

  test('busca entre campos y sin separadores, sin unir dos columnas', () {
    Iterable<String?> ids(String term) =>
        InvoiceListQuery(now: _now, search: term)
            .filter(_invoices)
            .rows
            .map((i) => i.id);
    expect(ids('pinon'), [_id(11)]);
    expect(ids('órbita FV7012'), [_id(12)]);
    expect(ids('00000012k'), [_id(12)]);
    expect(ids('7012orbita'), isEmpty);
    expect(ids('prueba'), [_id(19)]);
  });

  test('paridad con SQL por búsqueda, estado, orden, dirección y página', () {
    const path = String.fromEnvironment('SALES_INVOICE_PARITY_SQL');
    final cases = StringBuffer();
    var count = 0;
    for (final search in [
      '',
      'orbita',
      'MÓDULO orbita',
      'pinon',
      '00000012k',
      '#fv7012',
      'FV-7013 modulo',
      '(Z)',
      'prueba',
      'sin resultados',
    ]) {
      for (final status in [null, ...InvoiceStatus.values]) {
        for (final sort in [
          'date',
          'invoice_number',
          'customer',
          'status',
          'total',
          'balance'
        ]) {
          for (final ascending in [false, true]) {
            final query = InvoiceListQuery(
                now: _now,
                search: search,
                status: status,
                sort: sort,
                ascending: ascending);
            for (final (page, size) in [(1, 100), (1, 2), (2, 2), (99, 4)]) {
              final result =
                  query.filter(_invoices, page: page, pageSize: size);
              expect(result.rows.length, lessThanOrEqualTo(size));
              count++;
              if (path.isEmpty) continue;
              cases
                ..write(jsonEncode(query.toJson(page: page, pageSize: size)))
                ..write('\t')
                ..writeln(jsonEncode(_answer(result)));
            }
          }
        }
      }
    }
    expect(count, 3360);
    if (path.isEmpty) return;
    final template =
        File('test/fixtures/sales_invoice_page_parity.sql').readAsStringSync();
    File(path).writeAsStringSync(template
        .replaceFirst('-- @fixture', jsonEncode(_rows))
        .replaceFirst('-- @cases', cases.toString().trimRight())
        .replaceFirst('-- @count', count.toString()));
    stdout.writeln('$count pedidos con las filas y los totales de Dart.');
  });
}
