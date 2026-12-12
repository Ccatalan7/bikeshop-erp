import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/inventory/services/product_merge_service.dart';
import 'package:vinabike_erp/modules/inventory/services/product_set_conversion_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

// 2026-12-12: después de unir la ficha vieja del TX50 a su juego, la lista de
// productos seguía mostrando la ficha con 4 unidades y el juego en 0. «Unir» y
// «Convertir en juego» escriben con su propio comando, y la copia de 5
// minutos de la lista no se enteraba.

class _Tenant extends TenantService {
  _Tenant()
      : super.testing(
          currentUserId: () => 'user-1',
          profileLookup: (_) async => const [],
        );

  @override
  Future<String?> getTenantId() async => 'tenant-1';
}

class _Database extends DatabaseService {
  int productReads = 0;

  @override
  Future<List<Map<String, dynamic>>> select(
    String table, {
    String? selectColumns,
    String? where,
    List<String>? whereIn,
    String? orderBy,
    bool descending = false,
    int? limit,
    int? offset,
    bool fetchAll = false,
  }) async {
    if (table == 'products') productReads++;
    return const [];
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
      httpClient: MockClient((request) async => http.Response('[]', 500)),
    );
  });

  test('la lista se relee después de convertir una ficha en juego', () async {
    final db = _Database();
    final service = InventoryService(db, _Tenant());
    addTearDown(service.dispose);

    await service.getProductsForList();
    await service.getProductsForList();
    expect(db.productReads, 1, reason: 'sin cambios, la copia sirve');

    ProductSetConversionService.changes.value++;
    expect(service.hasListProductsCache, isFalse);

    await service.getProductsForList();
    expect(db.productReads, 2);
  });

  test('la lista se relee después de unir o separar fichas', () async {
    final db = _Database();
    final service = InventoryService(db, _Tenant());
    addTearDown(service.dispose);

    await service.getProductsForList();
    ProductMergeService.changes.value++;

    await service.getProductsForList();
    expect(db.productReads, 2);
  });

  test('un servicio cerrado deja de escuchar', () async {
    final db = _Database();
    final service = InventoryService(db, _Tenant());

    await service.getProductsForList();
    service.dispose();

    // Después de dispose, avisar no lo toca: la copia que tenía sigue igual.
    ProductSetConversionService.changes.value++;
    ProductMergeService.changes.value++;
    expect(service.hasListProductsCache, isTrue);
  });
}
