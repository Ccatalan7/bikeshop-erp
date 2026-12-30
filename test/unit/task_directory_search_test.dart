import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

class _Tasks extends TaskService {
  _Tasks(super.client, super.tenantService);

  @override
  Future<void> init({bool forceRefresh = false}) async {}

  @override
  Future<void> fetchTasks() async {}
}

Future<_Tasks> _tasks(
    Future<http.Response> Function(http.Request) respond) async {
  final client = SupabaseClient(
    'http://127.0.0.1:54321',
    'test-anon-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient(respond),
  );
  addTearDown(client.dispose);
  String encoded(Map<String, dynamic> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final header = encoded({'alg': 'none', 'typ': 'JWT'});
  final payload =
      encoded({'sub': 'operator', 'exp': 4102444800, 'role': 'authenticated'});
  await client.auth.recoverSession(jsonEncode({
    'access_token': '$header.$payload.signature',
    'expires_in': 3600,
    'refresh_token': 'test-refresh-token',
    'token_type': 'bearer',
    'user': {
      'id': 'operator',
      'app_metadata': {},
      'user_metadata': {},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  }));
  final service = _Tasks(
      client,
      TenantService.testing(
        currentUserId: () => 'operator',
        profileLookup: (_) async => [
          {'tenant_id': 'shop'}
        ],
      ));
  addTearDown(service.dispose);
  return service;
}

http.Response _reply(http.Request request, Object data, [int code = 200]) =>
    http.Response(jsonEncode(data), code,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        request: request);

void main() {
  test('clientes activos por texto y restauración puntual fuera de la página',
      () async {
    final calls = <Uri>[];
    final service = await _tasks((request) async {
      final url = request.url;
      calls.add(url);
      final id = url.queryParameters['id'] == 'eq.chosen' ? 'chosen' : 'first';
      return _reply(request, [
        {'tenant_id': 'shop', 'id': id, 'name': 'Taller $id'}
      ]);
    });
    final results = await service.fetchLinkTargets(TaskContextKind.customer,
        selectedId: 'chosen');
    expect(results.map((e) => e.id), ['chosen', 'first']);
    expect(calls, hasLength(2));
    expect(calls.first.queryParameters['limit'], '60');
    expect(calls.first.queryParameters['order'], startsWith('name.asc'),
        reason: 'son los 60 primeros por nombre: al revés eran los de la V a '
            'la Y, y el resto no salía');
    expect(calls.last.queryParameters['id'], 'eq.chosen');
    expect(calls.last.queryParameters['limit'], '1');
    await service.fetchLinkTargets(TaskContextKind.customer,
        query: 'órbita 00000012k');
    expect(calls, hasLength(3));
    expect(calls.last.queryParametersAll['search_text'], hasLength(2));
    expect(calls.last.queryParameters['limit'], '60');
    for (final url in calls) {
      expect(url.path, '/rest/v1/customers');
      expect(url.queryParameters['tenant_id'], 'eq.shop');
      expect(url.queryParameters['is_active'], 'eq.true');
    }
  });

  test('venta por folio, sin perder la elegida ni aceptar otro taller',
      () async {
    final calls = <Map<String, dynamic>>[];
    var otherShop = false;
    final service = await _tasks((request) async {
      if (request.url.path.endsWith('/rpc/sales_invoice_page_v1')) {
        calls.add(jsonDecode(request.body)['p_query'] as Map<String, dynamic>);
        return _reply(request, {
          'tenant_id': 'shop',
          'rows': [
            {
              'id': 'invoice',
              'tenant_id': otherShop ? 'other' : 'shop',
              'invoice_number': 'FV-1001'
            },
          ],
        });
      }
      expect(request.url.queryParameters['id'], 'eq.chosen');
      return _reply(request, [
        {'id': 'chosen', 'tenant_id': 'shop', 'invoice_number': 'FV-9001'},
      ]);
    });
    final results = await service.fetchLinkTargets(TaskContextKind.salesInvoice,
        selectedId: 'chosen');
    expect(results.map((e) => e.id), ['chosen', 'invoice']);
    await service.fetchLinkTargets(TaskContextKind.salesInvoice,
        query: 'fv1001');
    expect(calls.last['patterns'], RowSearch('fv1001').patterns);
    for (final query in calls) {
      expect(query['scope'], 'task');
      expect(query['page_size'], 60);
    }
    otherShop = true;
    await expectLater(service.fetchLinkTargets(TaskContextKind.salesInvoice),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('una venta sigue siendo localizable sin la nueva función', () async {
    final service = await _tasks((request) async {
      if (request.url.path.endsWith('/rpc/sales_invoice_page_v1')) {
        return _reply(request, {'message': 'missing', 'code': 'PGRST202'}, 404);
      }
      return _reply(request, [
        {'id': 'skip', 'tenant_id': 'shop', 'invoice_number': 'FV-1001'},
        {'id': 'keep', 'tenant_id': 'shop', 'invoice_number': 'FV-1002'},
      ]);
    });
    final results = await service.fetchLinkTargets(TaskContextKind.salesInvoice,
        query: 'fv1002');
    expect(results.single.id, 'keep');
  });
}
