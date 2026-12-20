import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_directory_page.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/list_reader.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';
import 'package:vinabike_erp/shared/services/tenant_broadcast_channel.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/tenant_table_changes.dart';

class _Tenant extends TenantService {
  _Tenant()
      : super.testing(
            currentUserId: () => null, profileLookup: (_) async => const []);

  @override
  String currentAuthUserId = 'u1';
  String tenant = 't1';
  @override
  Map<String, dynamic> addTenantId(Map<String, dynamic> data) =>
      {...data, 'tenant_id': tenant};

  @override
  Future<String> getTenantId() async => tenant;
}

class _Changes extends Fake implements TenantTableChanges {
  final opened = <String, TenantTableChangeSubscription>{};
  final reload = <String, void Function()>{};
  Completer<void>? pending;

  @override
  Future<TenantTableChangeSubscription> listen({
    required SupabaseClient client,
    required String tenantId,
    required String table,
    required void Function(PostgresChangePayload payload) onChange,
    PostgresChangeEvent event = PostgresChangeEvent.all,
    Map<String, String> where = const {},
    bool readRows = true,
    String columns = '*',
    void Function()? onReload,
    void Function(TenantBroadcastStatus, Object?)? onStatus,
    TableRowReader? reader,
  }) async {
    expect(tenantId, 't1');
    expect(readRows, isFalse);
    reload[table] = onReload!;
    final sub = TenantTableChangeSubscription.detached(
      dispatcher: TableChangeDispatcher(
        table: table,
        tenantId: tenantId,
        event: event,
        readRows: readRows,
        columns: columns,
        where: where,
        reader: (_, __, ___) async => throw StateError('Unnecessary row read'),
        onChange: onChange,
        onReload: onReload,
      ),
      ledger: TableChangeGapLedger(ask: (_) async => const {}),
    );
    opened[table] = sub;
    await pending?.future;
    return sub;
  }
}

class _LocalDb extends DatabaseService {
  _LocalDb(SupabaseClient client)
      : super(client: client, tenantService: _Tenant());
  @override
  Future<IdentifiedInsert> insertIdentified(
      String table, Map<String, dynamic> data,
      {bool applyTimestamps = true,
      String? selectColumns,
      String? recordId}) async {
    return IdentifiedInsert({
      ...data,
      'id': table == 'sales_invoices' ? 'i' : 'p',
      'tenant_id': 't1'
    });
  }
}

class _NoAccounting extends Fake implements AccountingService {
  @override
  Future<void> initialize() async =>
      throw StateError('proyección desactivada en la prueba');
}

void main() {
  late _Tenant tenant;
  late DatabaseService db;
  late ListReader reader;
  late SalesService sales;
  late _Changes changes;
  final calls = <Uri>[];
  late FutureOr<Object> Function(Uri) answer;
  const invoice = {
    'tenant_id': 't1',
    'id': 'i',
    'invoice_number': 'FV-00001',
    'date': '2026-01-01'
  };
  setUp(() {
    calls.clear();
    tenant = _Tenant();
    answer = (_) => [];
    db = DatabaseService(
        tenantService: tenant,
        client: SupabaseClient('http://127.0.0.1:54321', 'stub',
            httpClient: MockClient((request) async {
          calls.add(request.url);
          final rows = await answer(request.url);
          return http.Response(jsonEncode(rows), 200,
              headers: const {
                'content-type': 'application/json; charset=utf-8'
              },
              request: request);
        })));
    changes = _Changes();
    reader = ListReader(db, tenant, changes: changes);
    sales = SalesService(db, _NoAccounting(), tenant, changes: changes);
  });
  tearDown(() => sales.dispose());

  test('una caída de conexión nunca encola la pregunta como escritura', () {
    for (final rpc in ['sales_invoice_page_v1', 'customer_directory_page_v1']) {
      expect(
          classifyRequest(
                  'POST', Uri.parse('https://example.invalid/rest/v1/rpc/$rpc'))
              .effect,
          RequestEffect.read);
    }
    expect(
        ListReader.missing(
            const PostgrestException(message: 'denied', code: '42501')),
        isFalse);
    expect(ListReader.missing(TimeoutException('timeout')), isFalse);
  });
  test('rechaza tanto un id de otro taller como un cambio de operador en vuelo',
      () async {
    answer = (_) => {
          'tenant_id': 't1',
          'rows': [
            {'tenant_id': 't2'}
          ]
        };
    await expectLater(reader.read('sales_invoice_page_v1', {}),
        throwsA(isA<AuthorityScopeChangedException>()));
    answer = (_) {
      tenant.currentAuthUserId = 'u2';
      return {'tenant_id': 't1', 'rows': []};
    };
    await expectLater(reader.read('customer_directory_page_v1', {}),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('las seis fuentes sólo emiten avisos y la reconexión vence el respaldo',
      () async {
    final seen = <String>[];
    final stream = CustomerDirectoryReader(reader).watch().listen(seen.add);
    await pumpEventQueue();
    expect(
        changes.opened.keys,
        unorderedEquals([
          'customers',
          'bikes',
          'mechanic_job_bikes',
          'mechanic_jobs',
          'job_statuses',
          'sales_invoices'
        ]));
    Future<void> read() async {
      await reader.readAll('customers', columns: 'id,tenant_id');
    }

    await read();
    await read();
    expect(calls, hasLength(1));
    changes.opened['customers']!.debugSignal({
      'table': 'customers',
      'operation': 'update',
      'count': 1,
      'rows': [
        {'id': 'c'}
      ]
    });
    await pumpEventQueue();
    changes.reload['bikes']!();
    await pumpEventQueue();
    expect(seen, ['customers', 'bikes']);
    expect(calls, hasLength(1));
    await read();
    expect(calls, hasLength(2));
    await stream.cancel();
    expect(changes.opened.values.every((sub) => sub.isClosed), isTrue);
  });

  test('reconexión relee y avisa sólo si hay una copia completa para Trabajos',
      () async {
    sales.updateDependencies(db, _NoAccounting());
    await pumpEventQueue();
    final reconnect = changes.reload['sales_invoices']!;
    reconnect();
    await pumpEventQueue();
    expect(calls, isEmpty);

    answer = (_) => invoice;
    await sales.fetchInvoice('i');
    calls.clear();
    reconnect();
    await pumpEventQueue();
    expect(calls, isEmpty,
        reason: 'una factura suelta no es una copia completa');

    // The first full read may be empty. After the gap the new invoice must
    // reach a mounted listener, including one that never requested a page.
    answer = (_) => [];
    await sales.loadInvoices();
    expect(sales.cachedInvoices, isEmpty);
    calls.clear();
    final seen = <String>[];
    sales.addListener(() {
      if (!sales.isLoadingInvoices && sales.cachedInvoices.isNotEmpty) {
        seen.add(sales.cachedInvoices.single.invoiceNumber);
      }
    });
    answer = (_) => [invoice];
    reconnect();
    await pumpEventQueue();
    expect(calls, hasLength(1));
    expect(seen, ['FV-00001']);

    answer = (_) => [
          {...invoice, 'invoice_number': 'FV-00002'}
        ];
    reconnect();
    await pumpEventQueue();
    expect(calls, hasLength(2));
    expect(seen, ['FV-00001', 'FV-00002']);
    sales.clearCache();
    reconnect();
    await pumpEventQueue();
    expect(calls, hasLength(2));
  });

  test('la ficha pide todas las facturas de ese cliente aunque pasen de mil',
      () async {
    answer = (url) {
      final q = url.queryParameters;
      expect(q['tenant_id'], 'eq.t1');
      expect(q['customer_id'], 'eq.c1');
      expect(q['order'], 'date.desc.nullslast,id.asc.nullslast');
      final start = int.parse(q['offset']!);
      final limit = int.parse(q['limit']!);
      return List.generate((1001 - start).clamp(0, limit),
          (i) => {...invoice, 'customer_id': 'c1', 'id': 'i${start + i}'});
    };
    final rows = await sales.getInvoicesForCustomer(customerId: 'c1');
    expect(rows.map((r) => r.id).toSet(), hasLength(1001));
    expect(calls, hasLength(3));
    expect(sales.cachedInvoices, isEmpty);
  });

  test('un folio de chat se busca incluso si hay otra factura en memoria',
      () async {
    answer = (url) => url.queryParameters.containsKey('id')
        ? {...invoice, 'id': 'other'}
        : [invoice];
    await sales.fetchInvoice('other');
    final found =
        await sales.fetchInvoiceByNumber('FV-00001', allowShort: true);
    expect(found?.id, 'i');
    expect(calls.last.queryParameters,
        containsPair('invoice_number', 'eq.FV-00001'));
    expect(calls.last.queryParameters, containsPair('limit', '1'));
    expect(sales.invoiceRevision.value, 0);
    expect(sales.hasInvoicesCache, isFalse);
  });

  test('los extractos de tareas y de pagos jamás sustituyen una factura',
      () async {
    answer = (_) => [invoice];
    await sales.recentInvoices();
    expect(calls.single.queryParameters['limit'], '50');
    await sales.invoiceStatuses(List.generate(81, (i) => 'invoice-$i'));
    expect(calls, hasLength(3));
    expect(calls.last.queryParameters['select'], contains('paid_amount'));
    answer = (_) => [
          {'tenant_id': 't1', 'invoice': invoice}
        ];
    final headers = await sales.paymentInvoiceHeaders();
    expect(headers['i']?.invoiceNumber, 'FV-00001');
    expect(
        calls.every(
            (uri) => !(uri.queryParameters['select'] ?? '').contains('items')),
        isTrue);
    expect(sales.cachedInvoices, isEmpty);
    answer = (_) => [
          {
            'tenant_id': 't1',
            'invoice': {...invoice, 'tenant_id': 't2'}
          }
        ];
    await expectLater(sales.paymentInvoiceHeaders(),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('crear y cobrar notifican a las listas sin esperar un canal', () async {
    final local = SalesService(_LocalDb(db.supabase), _NoAccounting(), tenant,
        changes: changes);
    final visible = <int>[];
    local.invoiceRevision
        .addListener(() => visible.add(local.invoiceRevision.value));
    final date = DateTime.utc(2026, 1, 1);
    final saved = await local.saveInvoice(Invoice(tenantId: 't1', date: date));
    expect(visible, [1]);
    answer = (uri) => uri.path.endsWith('sales_invoices') ? invoice : [];
    await local.registerPayment(Payment(
        tenantId: 't1',
        invoiceId: saved.id!,
        paymentMethodId: 'm',
        amount: 1,
        date: date));
    await pumpEventQueue();
    expect(visible, [1, 2]);
    local.dispose();
  });
}
