import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/inventory/models/catalog_page.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/inventory/services/product_import_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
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
  Future<String> getTenantId() async => tenant;
}

Map<String, dynamic> _row(String id) => {
      'id': id,
      'tenant_id': 't1',
      'name': 'Rueda',
      'sku': 'RU-$id',
      'cost': 1,
      'price': 2,
      'inventory_qty': 7,
    };

Map<String, dynamic> _page() => {
      'tenant_id': 't1',
      'page': 3,
      'total': 201,
      'rows': [
        {..._row('a'), 'is_set': true, 'effective_qty': 3}
      ],
      'components': [
        {..._row('b'), 'parent_set_id': 'a', 'quantity_in_set': 2}
      ],
      'inventory_cost': 7,
      'low_stock': 0,
      'out_of_stock': 0,
      'published': 3,
      'missing_profile': 0,
      'services_total': 10,
      'services_missing': 1,
    };

class _Database extends DatabaseService {
  _Database()
      : super(
            client: SupabaseClient('http://localhost:54321', 'test-key',
                httpClient:
                    MockClient((_) async => throw StateError('No network'))));

  final requests = <Map<String, dynamic>>[];
  final reads = <String>[];
  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> mappings = [];
  List<Map<String, dynamic>> quantities = [];
  Future<dynamic> Function() respond = () async => _page();

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    expect(functionName, 'inventory_catalog_page_v1');
    expect(params!.keys, ['p_query']);
    final query = params['p_query'] as Map<String, dynamic>;
    expect(query.containsKey('tenant_id'), isFalse);
    requests.add(query);
    return respond();
  }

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
    reads.add(table);
    expect(fetchAll, isTrue);
    expect(where, 'tenant_id=t1');
    if (table == 'products') {
      expect(orderBy, 'id');
      return [...products];
    }
    if (table == 'service_product_profile_mappings') {
      expect(orderBy, 'product_id');
      expect(selectColumns, 'tenant_id,product_id,status');
      expect(where, 'tenant_id=t1');
      return mappings;
    }
    expect(table, 'product_set_components');
    return quantities;
  }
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

void main() {
  test('pedir la página es una lectura incluso si se corta la conexión', () {
    final safety = classifyRequest(
        'POST',
        Uri.parse(
            'https://example.invalid/rest/v1/rpc/inventory_catalog_page_v1'));
    expect(safety.effect, RequestEffect.read);
  });

  late _Tenant tenant;
  late _Database db;
  late _Changes changes;
  late InventoryService service;

  setUp(() {
    tenant = _Tenant();
    db = _Database();
    changes = _Changes();
    service = InventoryService(db, tenant, tableChanges: changes);
  });

  tearDown(() async {
    service.dispose();
    await db.supabase.dispose();
    db.dispose();
    tenant.dispose();
  });

  test('el respaldo sólo toma perfiles activos del taller actual', () async {
    db.mappings = [
      {'tenant_id': 't1', 'product_id': 'a', 'status': 'active'},
      {'tenant_id': 't1', 'product_id': 'b', 'status': 'pending'},
    ];
    expect(await service.getCatalogMappedServices(), {'a'});
    db.mappings.add({'tenant_id': 't2', 'product_id': 'c', 'status': 'active'});
    await expectLater(service.getCatalogMappedServices(),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('pide una página, sin guardar la página como catálogo completo',
      () async {
    const query =
        CatalogQuery(search: 'Piñones 16', stock: StockFilter.inStock);
    final page = await service.getCatalogPage(query, page: 3);
    expect(db.requests.single, query.toJson(page: 3));
    expect(db.requests.single['terms'], ['pinon', '16']);
    expect(page.total, 201);
    expect(page.rows.single.availableStockQuantity, 3);
    expect(page.components.single.id, 'b');
    expect(page.quantities, {'b': 2});
    expect(page.servicesMissing, 1);
    expect(db.reads, isEmpty);
    expect(service.hasListProductsCache, isFalse);
  });

  test(
      'marcar todo pide sólo los ID sin perder la selección vacía del asistente',
      () async {
    const query = CatalogQuery(search: 'Rueda', ids: []);
    db.respond = () async => {'tenant_id': 't1', 'ids': []};
    expect(await service.getCatalogIds(query), isEmpty);
    expect(db.requests.single, query.toJson(idsOnly: true));
    expect(db.requests.single['ids'], isEmpty);
    expect(db.requests.single.containsKey('terms'), isFalse);
    expect(db.reads, isEmpty);
  });

  test(
      'el lector pide una coincidencia exacta sin filtros, y tolera una base anterior',
      () async {
    db.respond = () async => {
          'tenant_id': 't1',
          'rows': [_row('a')]
        };
    expect((await service.findCatalogBarcode('ru-A'))?.id, 'a');
    expect(db.requests.single, {'barcode': 'ru-A', 'page_size': 1});
    expect(db.reads, isEmpty);

    db.respond = () async => throw StateError('RPC no instalada');
    db.products = [
      {..._row('b'), 'barcode': 'A1B2', 'is_active': false}
    ];
    expect((await service.findCatalogBarcode('a1b2'))?.id, 'b');
    expect(await service.findCatalogBarcode('a1'), isNull);
  });

  test('rechaza otro taller en la cabecera, en los padres o en las piezas',
      () async {
    for (final field in ['rows', 'components']) {
      db.respond = () async => {
            ..._page(),
            field: [
              {..._row('x'), 'tenant_id': 't2'}
            ]
          };
      await expectLater(service.getCatalogPage(const CatalogQuery(), page: 1),
          throwsA(isA<AuthorityScopeChangedException>()));
    }
    db.respond = () async => {
          'tenant_id': 't2',
          'ids': ['a']
        };
    await expectLater(service.getCatalogIds(const CatalogQuery()),
        throwsA(isA<AuthorityScopeChangedException>()));
    await expectLater(service.findCatalogBarcode('ru-a'),
        throwsA(isA<AuthorityScopeChangedException>()));
    expect(db.reads, isEmpty);
  });

  test('una consulta en vuelo no cruza un cambio de usuario ni de taller',
      () async {
    db.respond = () async {
      tenant.currentAuthUserId = 'u2';
      return _page();
    };
    await expectLater(service.getCatalogPage(const CatalogQuery(), page: 1),
        throwsA(isA<AuthorityScopeChangedException>()));
    db.respond = () async {
      tenant.tenant = 't2';
      return {
        'tenant_id': 't1',
        'ids': ['a']
      };
    };
    await expectLater(service.getCatalogIds(const CatalogQuery()),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('el catálogo de respaldo resuelve todas las cantidades en lote',
      () async {
    db.products = [
      for (final id in ['c', 'a']) ...[
        {..._row(id), 'is_set': true},
        {..._row('$id-1'), 'parent_set_id': id},
        {..._row('$id-2'), 'parent_set_id': id},
      ],
    ];
    db.quantities = [
      {'tenant_id': 't1', 'component_product_id': 'a-1', 'quantity_in_set': 2},
      {'tenant_id': 't1', 'component_product_id': 'c-2', 'quantity_in_set': 3},
    ];
    final products = await service.getProductsForList();
    expect(products.where((p) => p.isSet).map((p) => p.availableStockQuantity),
        [3, 2]);
    expect(service.cachedListQuantities, {'a-1': 2, 'c-2': 3});
    expect(db.reads, ['products', 'product_set_components']);
    expect(db.requests, isEmpty);
    service.invalidateProductsCache();
    expect(service.cachedListQuantities, isEmpty);
  });

  test('el retorno conserva una foto de los filtros y de la selección', () {
    final selected = {'a', 'b'};
    final matched = <String>[];
    service.saveListState(
        brandId: 'marca',
        missingProfile: true,
        matchedIds: matched,
        selectedIds: selected,
        cards: true,
        currentPage: 3,
        scrollOffset: 150);
    selected.clear();
    matched.add('x');
    expect(service.savedBrandId, 'marca');
    expect(service.savedMissingProfile, isTrue);
    expect(service.savedMatchedIds, isEmpty);
    expect(service.savedSelectedIds, {'a', 'b'});
    expect(service.savedCards, isTrue);
    expect(service.savedCurrentPage, 3);
    expect(service.savedScrollOffset, 150);
    service.clearListState();
    expect(service.savedMatchedIds, isNull);
    expect(service.savedSelectedIds, isEmpty);
    expect(service.savedCards, isFalse);
    expect(service.savedMissingProfile, isFalse);
    expect(service.savedBrandId, isNull);
    service.applyExternalSearch('resultado',
        matchedProductIds: const ['b'],
        stockFilter: InventoryExternalStockFilter.any);
    expect(service.savedMatchedIds, ['b']);
    service.saveListState(searchTerm: 'texto');
    expect(service.savedMatchedIds, isNull);
  });

  test('los avisos invalidan la copia sin releer filas y cesan al salir',
      () async {
    await service.getProductsForList();
    final seen = <String>[];
    final subscription = service.watchCatalog().listen(seen.add);
    await pumpEventQueue();
    expect(
        changes.opened.keys, unorderedEquals(InventoryService.catalogTables));
    changes.opened['products']!.debugSignal({
      'table': 'products',
      'operation': 'update',
      'count': 1,
      'rows': [
        {'id': 'x'}
      ],
    });
    await pumpEventQueue();
    expect(service.hasListProductsCache, isFalse);
    changes.reload['product_set_components']!();
    await pumpEventQueue();
    expect(seen, ['products', 'product_set_components']);
    expect(db.reads, ['products']);
    await subscription.cancel();
    expect(changes.opened.values.every((s) => s.isClosed), isTrue);
  });

  test('si la pantalla se cierra durante el alta también suelta el canal',
      () async {
    changes.pending = Completer<void>();
    final subscription =
        service.watchCatalog().listen((_) => fail('Aviso tardío'));
    await pumpEventQueue();
    expect(changes.opened, hasLength(1));
    await subscription.cancel();
    changes.pending!.complete();
    await pumpEventQueue();
    expect(changes.opened.values.single.isClosed, isTrue);
  });

  test('la exportación no entrega una fila de otro taller', () async {
    db.products = [
      {..._row('x'), 'tenant_id': 't2'}
    ];
    final export = ProductImportService(db,
        tenantService: tenant,
        createMissingSupplier: (_) async => throw StateError('unexpected'));
    await expectLater(export.exportProductsCsv(),
        throwsA(isA<AuthorityScopeChangedException>()));
  });

  test('la exportación pide todo y desempata por ID después del nombre',
      () async {
    db.products = [_row('z'), _row('a')];
    final export = ProductImportService(db,
        tenantService: tenant,
        createMissingSupplier: (_) async => throw StateError('unexpected'));
    final text = utf8.decode(await export.exportProductsCsv());
    expect(db.reads, ['products']);
    expect(text, contains('RU-a'));
    expect(text, contains('RU-z'));
    expect(text.indexOf('RU-a'), lessThan(text.indexOf('RU-z')));
  });
}
