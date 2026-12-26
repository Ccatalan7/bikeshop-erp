// flutter test --no-pub --dart-define=CUSTOMER_PARITY_SQL=/tmp/directory.sql \
//   test/unit/customer_directory_page_parity_test.dart
// Run the result on the offline shape with 20261227000000 applied.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/models/google_review.dart';
import 'package:vinabike_erp/modules/crm/services/customer_directory.dart';
import 'package:vinabike_erp/modules/crm/services/customer_directory_page.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/shared/services/list_reader.dart';

typedef _Json = Map<String, dynamic>;
String _id(int n) => 'cd850000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
String? _date(DateTime? d) =>
    d?.toUtc().toIso8601String().replaceFirst('.000Z', '+00:00');
String _day(int day) => _date(DateTime.utc(2026, 8, day))!;

_Json _person(int n, String name,
        {String? phone, String? rut, String? email}) =>
    {
      'id': _id(n),
      'name': name,
      'phone': phone,
      'rut': rut,
      'email': email,
    };
_Json _bike(int n, int owner, String brand, String model,
        {bool active = true}) =>
    {
      'id': _id(n),
      'customer_id': _id(owner),
      'brand': brand,
      'model': model,
      'serial_number': 'Z-${n + 1000}',
      'is_active': active,
      'created_at': _day(n - 30),
    };
_Json _review(int n, int? owner,
        {int? stars,
        int? day,
        String? comment,
        String precision = 'time',
        String source = 'google'}) =>
    {
      'id': _id(n),
      'customer_id': owner == null ? null : _id(owner),
      'source': source,
      'author_name': source == 'google' ? 'Persona $n' : null,
      'stars': stars,
      'comment': comment,
      'reviewed_at': day == null ? null : _day(day),
      'reviewed_precision': precision,
      'match_basis': owner == null ? null : 'person',
    };
_Json _job(int n, int owner, int day,
        {String status = 'PENDIENTE',
        int? bike,
        bool delivery = false,
        bool closed = false,
        bool deleted = false,
        bool component = false,
        String? notes}) =>
    {
      'id': _id(n),
      'customer_id': _id(owner),
      'job_number': 'PG-${1000 + n}',
      'status': status,
      'arrival_date': _day(day),
      'intake_kind': component ? 'component' : 'bike',
      if (bike != null) 'bike_id': _id(bike),
      if (closed) 'completed_at': _day(day + 2),
      if (delivery) 'delivered_at': _day(day + 3),
      if (deleted) 'deleted_at': _day(day + 1),
      if (notes != null) 'notes': notes,
      if (delivery) ...{
        'status_id': _id(90),
        'job_status': {
          'id': _id(90),
          'name': 'Retirado',
          'code': 'RETIRADO',
          'color': '#FF0000',
          'triggers_delivery': true
        },
      },
    };
_Json _bill(int n, int? owner, String status, int balance, {int paid = 0}) => {
      'id': _id(n),
      'customer_id': owner == null ? null : _id(owner),
      'date': _day(n - 60),
      'invoice_number': 'FV-${n + 1000}',
      'status': status,
      'balance': balance,
      'paid_amount': paid,
      'total': paid + balance,
    };

final _fixture = {
  'customers': [
    _person(11, 'Fícha activa',
        phone: '+56 9 0000 0011',
        rut: '00.000.011-K',
        email: 'a@example.invalid'),
    _person(12, 'Órbita', phone: '56900000012', rut: '00000012K'),
    _person(13, 'O\u0301rbita dos'),
    _person(14, 'Test Bodega'),
    _person(15, 'Archivo'),
    _person(16, 'Piñón'),
    _person(17, 'Pie'),
    _person(18, 'Pie'),
    _person(19, 'Taller'),
    _person(20, ''),
    _person(21, 'Taller especial'),
    _person(22, 'Ensayo'),
    _person(23, 'Pilar de sillín'),
    _person(24, 'Pieza'),
  ],
  'bikes': [
    _bike(31, 11, 'Marca', 'Relámpago'),
    _bike(32, 11, 'Test', 'Mixta'),
    _bike(33, 12, 'Serie', 'Piñón'),
    _bike(34, 12, 'Serie', 'Vieja', active: false),
    _bike(35, 13, 'Test', 'Prueba'),
    _bike(36, 14, 'Serie', 'Serie'),
    _bike(37, 17, 'Alta', 'Sobremesa'),
    _bike(38, 17, 'Serie', 'Secundaria'),
  ],
  'jobs': [
    _job(41, 11, 4, bike: 32),
    _job(42, 11, 7, bike: 31, status: 'ENTREGADO', closed: true),
    _job(43, 12, 3, bike: 34),
    _job(44, 13, 9, bike: 35),
    _job(45, 14, 10, bike: 36),
    _job(46, 15, 6, deleted: true),
    _job(47, 16, 6, component: true),
    _job(48, 17, 14, bike: 37, delivery: true),
    _job(49, 18, 3),
    _job(50, 19, 4, status: 'CANCELADO'),
    _job(51, 20, 11, notes: '[test]'),
    _job(52, 21, 2, status: 'FINALIZADO', closed: true),
    _job(53, 22, 2, notes: 'dummy'),
  ],
  'links': [
    for (final n in [31, 32])
      {
        'id': _id(n + 100),
        'job_id': _id(41),
        'bike_id': _id(n),
        'order_index': n - 31
      },
  ],
  'invoices': [
    _bill(61, 11, 'sent', 70, paid: 10),
    _bill(62, 12, 'confirmed', 90),
    _bill(63, 11, 'overdue', 20, paid: 8),
    _bill(64, 14, 'paid', 9, paid: 91),
    _bill(65, 11, 'cancelled', 8, paid: 4),
    _bill(66, null, 'sent', 3),
    _bill(67, 23, 'draft', 100, paid: 2),
    _bill(68, 19, 'anulada', 100),
    _bill(69, 16, 'enviado', 31),
    _bill(70, 17, 'emitida', 41),
    _bill(71, 22, 'vencida', 12),
    _bill(72, null, 'confirmada', 88),
    _bill(73, 19, 'pagada', 0, paid: 45),
  ],
  // Dos el mismo día, una que sólo tiene el mes, una anotada por el equipo y
  // una que no se sabe de quién es.
  'reviews': [
    _review(81, 17, stars: 5, day: 4, comment: 'Quedó suave.'),
    _review(82, 11, stars: 4, day: 4),
    _review(83, 14, stars: 1, day: 2, precision: 'month'),
    _review(84, 19, source: 'person'),
    _review(85, null, stars: 5, day: 9, comment: 'De nadie.'),
  ],
};
final _reviews = {
  for (final row in _fixture['reviews']!)
    if (row['customer_id'] != null)
      row['customer_id'] as String: GoogleReview.fromJson(row),
};
final _bills = _fixture['invoices']!.map(Invoice.fromJson).toList();
List<CustomerDirectoryEntry> _directoryWith(
        Map<String, GoogleReview> reviews) =>
    buildCustomerDirectory(
      customers: _fixture['customers']!.map(Customer.fromJson).toList(),
      jobs: _fixture['jobs']!.map(MechanicJob.fromJson).toList(),
      bikes: _fixture['bikes']!.map(Bike.fromJson).toList(),
      jobBikesByJobId: {
        _id(41): _fixture['links']!.map(MechanicJobBike.fromJson).toList()
      },
      invoices: _bills,
      reviewsByCustomerId: reviews,
    );
final _directory = _directoryWith(_reviews);
final _unassigned = _bills.reversed
    .where((b) => b.customerId == null && invoiceIsOwed(b))
    .toList();

_Json _expected(CustomerDirectoryPage p) => {
      'tenant_id': _id(1),
      'page': p.page,
      'total': p.total,
      'elsewhere': p.elsewhere,
      'all_count': p.allCount,
      'active_count': p.activeCount,
      'workshop_count': p.workshopCount,
      'owed_count': p.owedCount,
      'reviewed_count': p.reviewedCount,
      // Las cifras del local no dependen de la vista ni de la búsqueda.
      'google_reviews': {'total': 4, 'without_customer': 1, 'average': 3.8},
      'owed_total': p.owedTotal,
      'owed_invoice_count': p.owedInvoiceCount,
      'oldest_owed': _date(p.oldestOwed),
      'unassigned_count': p.unassignedCount,
      'unassigned_oldest': _date(p.unassignedOldest),
      'unassigned_total': p.unassignedTotal,
      'unassigned_numbers':
          p.unassignedNumbers.isEmpty ? null : p.unassignedNumbers,
      'rows': [
        for (final r in p.rows)
          {
            'tenant_id': _id(1),
            'customer': {
              'id': r.customer.id,
              'name': r.customer.name,
              'phone': r.customer.phone
            },
            'bikes': [
              for (final b in r.bikes)
                {
                  'id': b.id,
                  'brand': b.brand,
                  'model': b.model,
                  'color': b.color,
                  'bike_type': null
                }
            ],
            'main_bike_id': r.mainBike?.id,
            'has_activity': r.hasActivity,
            'last_visit_at': _date(r.lastVisitAt),
            'paid': r.paid,
            'review': r.review == null
                ? null
                : {
                    'stars': r.review!.stars,
                    'comment': r.review!.comment,
                    'reviewed_at': _date(r.review!.reviewedAt),
                    'reviewed_precision': r.review!.precision.name,
                  },
            'owed_invoices': [
              for (final i in r.owedInvoices)
                {
                  'id': i.id,
                  'invoice_number': i.invoiceNumber,
                  'date': _date(i.date),
                  'balance': i.balance,
                  'total': i.total,
                  'paid_amount': i.paidAmount,
                }
            ],
            'workshop_job': r.workshopJob == null
                ? null
                : {
                    'id': r.workshopJob!.id,
                    'job_number': r.workshopJob!.jobNumber,
                    'arrival_date': _date(r.workshopJob!.arrivalDate),
                    'status': r.workshopJob!.status.dbValue,
                    'job_status': null,
                  },
          },
      ],
    };

class _Reader extends Fake implements ListReader {
  _Reader({this.failBills = false, this.offline = false});
  final bool failBills, offline;
  final reads = <String>[];
  @override
  Future<_Json> read(String rpc, _Json query) async {
    expect(rpc, 'customer_directory_page_v1');
    if (offline) throw StateError('offline');
    throw const PostgrestException(message: 'No RPC', code: 'PGRST202');
  }

  @override
  Future<List<_Json>> readAll(String table, {required String columns}) async {
    reads.add(table);
    if (failBills && table == 'sales_invoices') throw StateError('invoices');
    final source = switch (table) {
      'mechanic_job_bikes' => 'links',
      'mechanic_jobs' => 'jobs',
      'sales_invoices' => 'invoices',
      _ => table,
    };
    if (table == 'job_statuses') {
      return [
        _fixture['jobs']!
            .firstWhere((j) => j['job_status'] != null)['job_status'] as _Json
      ];
    }
    return _fixture[source]!;
  }
}

void main() {
  test('Con actividad, visita descendente, 50 por página y cifras globales',
      () {
    const q = CustomerDirectoryQuery();
    expect(q.toJson(1), {'page': 1, 'page_size': 50, 'view': 'active'});
    final first = q.filter(_directory, _unassigned, pageSize: 2);
    expect(first.rows.map((r) => r.customer.id), [_id(17), _id(19)]);
    expect(first.total, 12);
    expect(first.allCount, 14);
    // La enviada (61, 66, 69) no está asentada: no se debe (2026-12-23).
    expect(first.owedCount, 3);
    expect(first.owedTotal, 210);
    expect(first.owedInvoiceCount, 4);
    expect(first.unassignedCount, 1);
    expect(first.workshopCount, 4);
    final empty = q.filter([], [], page: 999, pageSize: 1);
    expect(empty.page, 1);
    expect(empty.owedTotal, 0);
    expect(empty.total, 0);
  });
  test(
      'por palabra, teléfono y RUT en ambos sentidos y coincidencias fuera de la vista',
      () {
    for (final (n, query) in [
      (11, '900000011'),
      (11, '00000011k'),
      (12, '00.000.012-K'),
      (12, '+56 9 0000 0012'),
      (11, 'fciha'),
      (11, 'relamapxo'),
      (11, 'mixta PG1041 a@example.invalid FV1063')
    ]) {
      final rows = CustomerDirectoryQuery(search: query)
          .filter(_directory, _unassigned)
          .rows;
      expect(rows.map((r) => r.customer.id), contains(_id(n)), reason: query);
    }
    final outside = const CustomerDirectoryQuery(search: 'archivo')
        .filter(_directory, _unassigned);
    expect(outside.total, 0);
    expect(outside.elsewhere, 1);
  });
  test(
      'la falta de la función conserva el resultado y si falla leer facturas se avisa',
      () async {
    const q = CustomerDirectoryQuery(view: CustomerListView.owed);
    final result = await CustomerDirectoryReader(_Reader()).fetch(q, 1);
    // Una base anterior tampoco sabe quién dejó su reseña.
    expect(_expected(result),
        _expected(q.filter(_directoryWith(const {}), _unassigned)));
    final failed =
        await CustomerDirectoryReader(_Reader(failBills: true)).fetch(q, 1);
    expect(failed.invoicesFailed, isTrue);
    final offline = _Reader(offline: true);
    await expectLater(
        CustomerDirectoryReader(offline).fetch(q, 1), throwsStateError);
    expect(offline.reads, isEmpty);
  });
  test(
      'paridad de vistas, búsquedas, páginas y totales, incluido el orden de los empates',
      () {
    const path = String.fromEnvironment('CUSTOMER_PARITY_SQL');
    final cases = StringBuffer();
    var count = 0;
    for (final view in CustomerListView.values) {
      for (final text in const [
        '',
        '   ',
        'orbita',
        'Órbita dos',
        'Piñón',
        'ficha',
        'fciha',
        'relamapgo',
        'relamapxo',
        '00000011K',
        '00.000.011-k',
        '00.000.012-K',
        '900000011',
        '+56 9 0000 0012',
        '9000-0011',
        'PG1041',
        'FV1062',
        'Z1032 piñón',
        'serie',
        'test',
        'mixta pg1041 ficha',
        'a@example.invalid',
        'archivo',
        'FV-1073',
        'pie',
        'ta',
        'P',
        '1',
        'K',
        '0',
        '5',
        'XX',
        '%',
        '[',
        '*',
        '--',
        'bici que no existe'
      ]) {
        final query = CustomerDirectoryQuery(search: text, view: view);
        for (final (page, size) in [(1, 1), (2, 2), (4, 3), (1, 50), (80, 4)]) {
          final block =
              query.filter(_directory, _unassigned, page: page, pageSize: size);
          final expected = _expected(block);
          expect(_expected(CustomerDirectoryPage.fromJson(expected)), expected);
          count++;
          cases
            ..write(jsonEncode(query.toJson(page, pageSize: size)))
            ..write('\t')
            ..writeln(jsonEncode(expected));
        }
      }
    }
    expect(count, 925);
    if (path.isEmpty) return;
    final template = File('test/fixtures/customer_directory_page_parity.sql')
        .readAsStringSync();
    File(path).writeAsStringSync(template
        .replaceFirst('-- @fixture', jsonEncode(_fixture))
        .replaceFirst('-- @cases', cases.toString().trimRight())
        .replaceFirst('-- @count', count.toString()));
    stdout.writeln(
        '$count pedidos de Clientes con sus filas, resúmenes y búsqueda.');
  });
}
