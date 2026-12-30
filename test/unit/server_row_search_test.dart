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
  Object? Function(http.Request)? page;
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
    page = null;
    answer = const <Object>[];
    db = DatabaseService(
      client: SupabaseClient(
        'http://127.0.0.1:54321',
        'test-publishable-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode(page?.call(request) ?? answer),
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

  test(
      'primeros clientes y páginas de búsqueda acotadas, sin llenar la copia de Trabajos',
      () async {
    final service = CustomerService(db, _Tenant(null));
    addTearDown(service.dispose);
    await service.searchCustomers('   ', activeOnly: true);
    expect(asked()['tenant_id'], ['eq.tenant-1']);
    expect(asked()['is_active'], ['eq.true']);
    expect(asked()['order'], ['name.asc.nullslast,id.asc.nullslast']);
    expect(asked()['limit'], ['50']);
    expect(asked()['search_text'], isNull);
    requests.clear();
    await service.searchCustomers('óvalo', offset: 50);
    expect(asked()['order'], ['name.asc.nullslast,id.asc.nullslast']);
    expect(asked()['is_active'], isNull);
    expect(asked()['search_text'], ['match.ovalo']);
    expect(asked()['offset'], ['50']);
    expect(asked()['limit'], ['50']);
    expect(service.hasCustomersCache, isFalse);
    expect(service.hasListCustomersCache, isFalse);
  });

  test('los clientes de trabajos se agrupan por id y taller, nunca un IN vacío',
      () async {
    final service = CustomerService(db, _Tenant(null));
    addTearDown(service.dispose);
    await service.getCustomerNamesByIds(['']);
    expect(requests, isEmpty);
    await service
        .getCustomerNamesByIds(['c0', for (int i = 0; i < 81; ++i) 'c$i']);
    expect(requests, hasLength(2));
    for (final request in requests) {
      expect(request.url.queryParameters['tenant_id'], 'eq.tenant-1');
      expect(request.url.queryParameters['id'], startsWith('in.'));
      expect(request.url.queryParameters['select'], 'id,tenant_id,name');
    }
    expect(requests.last.url.queryParameters['id'], 'in.("c80")');
  });

  test('Compartir cuenta con datos mínimos más allá del primer millar',
      () async {
    final service = CustomerService(db, _Tenant(null));
    addTearDown(service.dispose);
    page = (request) {
      final params = request.url.queryParameters;
      expect(params['order'], 'id.asc.nullslast');
      expect(params['select'], 'id,tenant_id,phone');
      expect(params['is_active'], 'eq.true');
      final from = int.parse(params['offset']!);
      return [
        for (int i = from; i < from + 1000 && i <= 1000; i++)
          {
            'id': 'c$i',
            'tenant_id': 'tenant-1',
            'phone': i == 0 ? null : 'tel-$i'
          },
        if (from > 0) {'id': 'ajeno', 'tenant_id': 'otro', 'phone': 'otro'},
      ];
    };
    final phones = await service.activeCustomerPhones('tenant-1');
    expect(requests, hasLength(2));
    expect(phones.length, 1000);
    expect(phones['c1000'], 'tel-1000');
    expect(phones.containsKey('ajeno'), isFalse);
  });

  test('al traer todas las filas los empates de fecha se resuelven por id',
      () async {
    await db.select('sales_invoices',
        orderBy: 'date', descending: true, fetchAll: true);
    expect(asked()['order'], ['date.desc.nullslast,id.asc.nullslast']);
  });

  test('primero lo que lo dice en su nombre, y de eso lo que hay', () async {
    Map<String, Object?> row(String id, String name, int stock) => {
          'id': id,
          'tenant_id': 'tenant-1',
          'name': name,
          'sku': '692711629$id',
          'price': 7000,
          'cost': 2000,
          'stock_quantity': stock,
          'inventory_qty': stock,
          'product_type': 'product',
          'is_active': true,
        };
    // Como las manda la base: por abecedario.
    answer = [
      row('1', 'CAMARA 20 X 2.30 V/AUTO', 9),
      row('2', 'CAMARA 29 X 1.50 V/AMERICANA', 0),
      row('3', 'Cámara 29 X 1.75 V/Francesa', 0),
      row('4', 'CAMARA 29 X 2.10 V/AMERICANA', 3),
    ];
    final found = await InventoryService(db: db).searchProducts('cámaras 29');
    expect([for (final product in found) product.id], ['4', '2', '3', '1']);
    // «cámaras» también encuentra «Cámara 29».
    expect(asked()['search_text'], ['match.camara', 'match.29']);

    // Con un tope chico no se corta por abecedario antes de ordenar.
    requests.clear();
    final first =
        await InventoryService(db: db).searchProducts('cámara 29', limit: 1);
    expect(first.single.id, '4');
    expect(asked()['limit'], ['200']);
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
