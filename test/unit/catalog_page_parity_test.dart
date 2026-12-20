// Flutter runs the real local fallback. Export its requests and answers with
// flutter test --no-pub --dart-define=CATALOG_PARITY_SQL=/tmp/catalog.sql \
//   test/unit/catalog_page_parity_test.dart
// Pass /tmp/catalog.sql as the test to test_production_shape.sh --offline,
// applying 20261219110000 and 20261219120000. For a quick iteration only,
// add --dart-define=CATALOG_PARITY_SMOKE=true to the Flutter invocation.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/inventory/models/catalog_page.dart';
import 'package:vinabike_erp/modules/inventory/models/inventory_models.dart';
import 'package:vinabike_erp/modules/inventory/utils/product_set_inventory_projection.dart';

String _id(int n) => 'c47a1000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

final _parents = {
  _id(10): null,
  _id(11): _id(10),
  _id(12): _id(11),
  _id(13): null,
};
final _names = {
  _id(10): 'Repuestos',
  _id(11): 'Transmisión',
  _id(12): 'Dentados',
  _id(13): 'Ajustes',
};
final _brands = {_id(20): 'Métrico'};
final _mapped = {_id(121)};
final _quantities = {_id(112): 2, _id(113): 1, _id(115): 3, _id(116): 1};

Map<String, Object?> _row(
  int n,
  String name, {
  int? category = 12,
  String? categoryName,
  bool supplied = true,
  bool byBrandId = true,
  String? brand,
  bool active = true,
  bool published = true,
  bool merchant = true,
  bool service = false,
  bool consumable = false,
  bool set = false,
  int? parent,
  int? position,
  int qty = 2,
}) =>
    {
      'id': _id(n),
      'name': name,
      'sku': 'Q-$n',
      'category_id': category == null ? null : _id(category),
      'category_name': categoryName,
      'brand_id': byBrandId && !service ? _id(20) : null,
      'brand': brand,
      'supplier_id': supplied ? _id(30) : null,
      'supplier_code': 'Z-$n',
      'barcode': '88500$n',
      'model': 'Serie ${n % 3}',
      'alternate_codes': [if (n == 101) 'OC-8877'],
      'tags': [if (n == 102) 'SoloEtiqueta'],
      'is_active': active,
      'is_published': published,
      'is_google_merchant': !service && merchant,
      'product_type': service ? 'service' : 'product',
      'purchase_treatment': consumable ? 'workshop_consumable' : 'inventory',
      'stock_quantity': service || consumable ? 0 : qty,
      'min_stock_level': 2,
      'cost': 11 + n % 7,
      'price': 100 + n % 3,
      'created_at': '2020-03-0${1 + n % 4}T12:00:00Z',
      'is_set': set,
      'parent_set_id': parent == null ? null : _id(parent),
      'component_position': position,
    };

// Insert in a different order from the final id tiebreaker. Keep witnesses
// for the intersections of the most restrictive product and service filters.
final _rows = [
  _row(102, 'Piñón', qty: 0, byBrandId: false, brand: 'MÉTRICO'),
  _row(101, 'Piñón', brand: 'Anterior'),
  _row(103, 'Pin\u0303o\u0301n', category: 11, published: false, qty: 12),
  _row(104, 'Plato', category: 10, byBrandId: false, supplied: false),
  _row(105, 'Ángulo', categoryName: 'Mecánica', active: false, qty: 6),
  _row(106, 'Disco 160', merchant: false, category: null),
  _row(107, 'Neumático 29x2.4', category: 13, brand: 'Rígido'),
  _row(108, 'Cámara 16x1.75', qty: -1, categoryName: ''),
  _row(109, 'Insumo', consumable: true),
  _row(110, 'Juego sin piezas', set: true, qty: 30),
  _row(111, 'Juego bajo', set: true, qty: 50),
  _row(112, 'Pieza A', parent: 111, position: 1, qty: 5),
  _row(113, 'Pieza B', parent: 111, position: 2, qty: 7, active: false),
  _row(114, 'Juego agotado', set: true, qty: 90),
  _row(115, 'Pieza C', parent: 114, position: 1, qty: 1),
  _row(116, 'Pieza D', parent: 114, position: 2, qty: 0),
  _row(121, 'Ajuste de piñón', service: true),
  _row(122, 'Revisión de piñón', service: true),
  _row(123, 'Ajuste',
      service: true, category: 13, supplied: false, published: false),
  _row(124, 'Ajuste', service: true, active: false),
];
final _products = _rows.map(Product.fromJson).toList(growable: false);
final _services = _products.where((p) => p.isService && !p.isSetComponent);
bool _missing(Product p) => p.isService && !_mapped.contains(p.id);

List<Product> _filter(CatalogQuery query) => query.filter(
      _products,
      categoryParents: _parents,
      categoryNames: _names,
      brandNames: _brands,
      mapped: _mapped,
      quantities: _quantities,
    );

int _stock(Product p) => p.isSet
    ? projectProductSetAvailability(
        setProduct: p,
        allProducts: _products,
        quantityInSetByComponentId: _quantities,
      ).completeSetsAvailable
    : p.inventoryQty;

Map<String, Object> _answer(List<Product> filtered, int page, int size,
    {required bool services}) {
  final last = filtered.isEmpty ? 1 : (filtered.length + size - 1) ~/ size;
  final current = page.clamp(1, last);
  final rows = filtered.skip((current - 1) * size).take(size).toList();
  final sets = rows.where((p) => p.isSet).map((p) => p.id).toSet();
  final summary = summarizePhysicalInventory(
    visibleProducts: filtered,
    allProducts: _products,
  );
  return {
    'page': current,
    'total': filtered.length,
    'published': filtered.where((p) => p.isPublished).length,
    'missing_profile': filtered.where(_missing).length,
    'services_total': services ? _services.length : 0,
    'services_missing': services ? _services.where(_missing).length : 0,
    'inventory_cost': summary.inventoryCost,
    'low_stock': summary.lowStockCount,
    'out_of_stock': summary.outOfStockCount,
    'rows': [
      for (final row in rows) [row.id, row.sku, row.name, _stock(row)],
    ],
    'components': [
      for (final row in _products.where((p) => sets.contains(p.parentSetId)))
        [row.id, _quantities[row.id]],
    ],
  };
}

class _Parity {
  // Values are interned so thousands of empty pages cost a single reference.
  final _answers = <String, int>{};
  final _requests = <String, int>{};
  int visits = 0;

  void compare(CatalogQuery query,
      {int page = 1, int size = 100, bool idsOnly = false}) {
    visits++;
    final request =
        jsonEncode(query.toJson(page: page, pageSize: size, idsOnly: idsOnly));
    final filtered = _filter(query);
    final answer = jsonEncode(idsOnly
        ? {'ids': filtered.map((p) => p.id!).toList()..sort()}
        : _answer(filtered, page, size, services: query.services));
    final index = _answers.putIfAbsent(answer, () => _answers.length);
    // The UI ignores stock for services and text under an explicit AI result.
    // Deduplicate only when both the actual wire request and the answer agree.
    final existing = _requests.putIfAbsent(request, () => index);
    if (existing != index) fail('Un mismo pedido da dos respuestas: $request');
  }

  void write(String path) {
    final fixture = {
      'categories': [
        for (final entry in _parents.entries)
          {
            'id': entry.key,
            'parent_id': entry.value,
            'name': _names[entry.key]
          },
      ],
      'brand': _brands,
      'mapped': _mapped.toList(),
      'pending': _id(122),
      'quantities': _quantities,
      'products': _rows,
    };
    final template =
        File('test/fixtures/catalog_page_parity.sql').readAsStringSync();
    final sql = template
        .replaceFirst('-- @fixture', jsonEncode(fixture))
        .replaceFirst('-- @answers',
            _answers.entries.map((e) => '${e.value}\t${e.key}').join('\n'))
        .replaceFirst('-- @requests',
            _requests.entries.map((e) => '${e.value}\t${e.key}').join('\n'))
        .replaceFirst('-- @count', _requests.length.toString());
    File(path).writeAsStringSync(sql);
    stdout.writeln(
        '$visits combinaciones, ${_requests.length} peticiones distintas, '
        '${_answers.length} resultados distintos.');
  }
}

void main() {
  test('la página y su respaldo leen las mismas columnas de producto', () {
    final sql = File(
      'supabase/migrations/20261219120000_inventory_catalog_page.sql',
    ).readAsStringSync();
    final select = sql.split('details as (').last.split('from wanted w').first;
    final columns = RegExp(r'\bp\.([a-z_0-9]+)')
        .allMatches(select)
        .map((m) => m[1])
        .join(',');
    expect(select, isNot(contains('p.*')));
    expect(columns, Product.listPreviewSelect);
  });

  test('el catálogo ejerce las excepciones de la tabla', () {
    List<String?> ids(CatalogQuery q) => _filter(q).map((p) => p.id).toList();
    expect(ids(const CatalogQuery(search: 'PInONes')),
        containsAll([_id(101), _id(102)]));
    expect(ids(const CatalogQuery(search: 'soloetiqueta')), isEmpty);
    expect(ids(const CatalogQuery(search: '16')), [_id(108)]);
    expect(ids(const CatalogQuery(search: '24')), isEmpty);
    expect(ids(const CatalogQuery(search: 'dentados', includeInactive: true)),
        isNot(contains(_id(105))));
    expect(ids(const CatalogQuery(search: 'oc-8877')), [_id(101)]);
    expect(ids(const CatalogQuery(stock: StockFilter.lowStock)),
        contains(_id(111)));
    expect(ids(const CatalogQuery(stock: StockFilter.outOfStock)),
        containsAll([_id(110), _id(114)]));
    expect(ids(const CatalogQuery(stock: StockFilter.outOfStock)),
        isNot(contains(_id(109))));
    expect(ids(const CatalogQuery(services: true, missingProfile: true)),
        unorderedEquals([_id(122), _id(123)]));
  });

  test('combinaciones de filtros, órdenes, páginas y selección completa', () {
    const smoke = bool.fromEnvironment('CATALOG_PARITY_SMOKE');
    const path = String.fromEnvironment('CATALOG_PARITY_SQL');
    final report = _Parity();
    final selections = <List<String>?>[
      null,
      [],
      [
        for (final n in [101, 102, 105, 111, 112, 114, 122, 124]) _id(n)
      ],
    ];
    for (var mask = 0; mask < 512; mask++) {
      if (smoke && !const {0, 1, 255, 256, 511}.contains(mask)) continue;
      bool on(int bit) => mask & (1 << bit) != 0;
      for (final ids in selections) {
        for (final stock in StockFilter.values) {
          for (final sort in ProductSortOption.values) {
            report.compare(CatalogQuery(
              services: on(0),
              categoryId: on(1) ? _id(10) : null,
              supplierId: on(2) ? _id(30) : null,
              brandId: on(3) ? _id(20) : null,
              missingProfile: on(4),
              published: on(5),
              merchant: on(6),
              includeInactive: on(7),
              search: on(8) ? 'piñones' : '',
              ids: ids,
              stock: stock,
              sort: sort,
            ));
          }
        }
      }
    }
    expect(report.visits, smoke ? 600 : 61440);
    for (final services in [false, true]) {
      for (final sort in ProductSortOption.values) {
        final query =
            CatalogQuery(services: services, includeInactive: true, sort: sort);
        final count = _filter(query).length;
        for (var page = 1; page <= (count + 1) ~/ 2 + 1; page++) {
          report.compare(query, page: page, size: 2);
        }
        report.compare(query, size: 2, idsOnly: true);
      }
      for (final term in [
        '16',
        '24',
        'soloetiqueta',
        'OC-8877',
        'PinoNes Métrico',
        'transmision',
        'dentados',
        'mecanica',
        'z-101',
        '88500102',
        'piÑón',
        'Q-101',
        'serie 16',
        'vacio',
        '%',
        '[',
        'ab+c'
      ]) {
        report.compare(CatalogQuery(
            search: term, services: services, includeInactive: true));
      }
    }
    if (path.isNotEmpty) report.write(path);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
