import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

// Mientras el catálogo no está cargado busca la base. Le preguntaba con la
// tilde exacta: de 47 piñones volvían 2 y la pantalla los mostraba como todos
// (2026-12-19).

class _Tenant extends TenantService {
  _Tenant(this.id)
      : super.testing(
          currentUserId: () => 'user-1',
          profileLookup: (_) async => const [],
        );

  final String? id;

  @override
  Future<String?> getTenantId() async => id;
}

void main() {
  final requests = <http.Request>[];
  late Object? answer;
  late DatabaseService db;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
      httpClient: MockClient((_) async => http.Response('[]', 500)),
    );
  });

  setUp(() {
    requests.clear();
    answer = const <Object>[];
    db = DatabaseService(
      client: SupabaseClient(
        'http://127.0.0.1:54321',
        'test-publishable-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(answer),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
            request: request,
          );
        }),
      ),
      tenantService: _Tenant('tenant-1'),
    );
  });

  Map<String, List<String>> asked() => requests.single.url.queryParametersAll;

  test('una consulta: cada palabra, el taller y el tope', () async {
    await db.searchRows(
      'products',
      RowSearch('Piñón shimano'),
      orderBy: 'name',
      limit: 80,
      equals: const {'product_type': 'product'},
    );
    expect(requests.single.url.path, '/rest/v1/products');
    expect(asked()['search_text'], ['match.pinon', 'match.shimano']);
    expect(asked()['tenant_id'], ['eq.tenant-1']);
    expect(asked()['product_type'], ['eq.product']);
    expect(asked()['order']!.single, startsWith('name.asc'));
    expect(asked()['limit'], ['80']);
  });

  test('sin nada escrito no pregunta', () async {
    expect(await db.searchRows('products', RowSearch(' '), orderBy: 'name'),
        isEmpty);
    expect(requests, isEmpty);
  });

  test('clientes: una lectura, y también por teléfono', () async {
    // Sin taller no se abre el canal en vivo del servicio.
    final service = CustomerService(db, _Tenant(null));
    answer = const [
      {'id': 'c', 'tenant_id': 'tenant-1', 'name': 'José', 'rut': ''}
    ];
    final found = await service.getCustomers(searchTerm: 'jose 98765');
    expect(found.single.name, 'José');
    expect(requests.single.url.path, '/rest/v1/customers');
    expect(asked()['search_text']!.first, 'match.jose');
    expect(
      RegExp(asked()['search_text']!.last.substring('match.'.length))
          .hasMatch('+56 9 8765 4321'),
      isTrue,
    );
  });

  test('un repuesto que no existe no baja el catálogo entero', () async {
    final service = InventoryService(db: db);
    final found = await service.searchProducts('piñon inexistente',
        productType: ProductType.service);
    expect(found, isEmpty);
    expect(requests.single.url.path, '/rest/v1/products');
    expect(asked()['product_type'], ['eq.service']);
    expect(asked()['search_text'], ['match.pinon', 'match.inexistente']);
  });
}
