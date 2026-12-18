import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_engine.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_entry.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_index.dart';
import 'package:vinabike_erp/shared/services/global_search/global_search_query.dart';

/// El buscador encuentra las categorías del inventario.
///
/// El caso lo reportó el dueño (2026-11-02): «neumaticos» traía 124 productos
/// y 5 trabajos, y ninguna categoría. Desde el 2026-12-18 las filas y sus
/// cuentas las arma el servidor (`global_search_v1`, con su prueba en
/// `supabase/tests/the_search_asks_the_server.sql`); acá se prueba cómo se
/// leen y cómo se ordenan.
void main() {
  Map<String, dynamic> category(
    String id,
    String name, {
    String? parentPath,
    int products = 0,
    int services = 0,
  }) =>
      <String, dynamic>{
        'id': id,
        'name': name,
        'full_path': parentPath == null ? name : '$parentPath / $name',
        'parent_path': parentPath,
        'image_url': null,
        'updated_at': '2026-10-01T12:00:00Z',
        'product_count': products,
        'service_count': services,
      };

  final rows = <String, Map<String, dynamic>>{
    'componentes': category('componentes', 'Componentes', products: 4),
    'ruedas': category('ruedas', 'Ruedas',
        parentPath: 'Componentes', products: 4),
    'neumaticos': category('neumaticos', 'Neumáticos',
        parentPath: 'Componentes / Ruedas', products: 3),
    'servicio-ruedas': category('servicio-ruedas', 'Ruedas',
        parentPath: 'Servicio', services: 2),
    'regulador': category('regulador', 'Regulador tensión',
        parentPath: 'Componentes / Cambios'),
  };

  GlobalSearchEntry entryFor(String id) =>
      globalSearchCategoryEntry(rows[id]!);

  final tire = globalSearchProductEntry(<String, dynamic>{
    'id': 'p-cst275',
    'name': 'Neumatico CST AT 27.5x2.10 C1820',
    'sku': '25262',
    'category_name': 'Neumáticos',
    'stock_quantity': 3,
    'is_service': false,
    'is_active': true,
  });

  test('«neumaticos» contesta primero con la categoría', () {
    final outcome = rankGlobalSearch(
      query: GlobalSearchQuery.parse('neumaticos'),
      entries: <GlobalSearchEntry>[tire, entryFor('neumaticos')],
    );
    expect(outcome.groups.first.kind, GlobalSearchKind.category);
    expect(outcome.groups.first.kind.groupTitle, 'Categorías');
    expect(outcome.flattened.first.entry.id, 'category:neumaticos');
  });

  test('dice dónde está y cuánto guarda, como lo mostrará la lista', () {
    expect(entryFor('neumaticos').subtitle,
        'Componentes / Ruedas · 3 productos');
    expect(entryFor('ruedas').subtitle, 'Componentes · 4 productos');
    expect(entryFor('componentes').subtitle, '4 productos');
  });

  test('abre la lista de productos filtrada por ella', () {
    expect(entryFor('neumaticos').route,
        '/inventory/products?category=neumaticos');
  });

  test('una categoría de servicios abre la lista de servicios', () {
    final entry = entryFor('servicio-ruedas');
    expect(entry.subtitle, 'Servicio · 2 servicios');
    expect(entry.route, '/inventory/services?category=servicio-ruedas');
  });

  test('una categoría vacía lo dice', () {
    expect(entryFor('regulador').subtitle,
        'Componentes / Cambios · Sin productos');
  });

  test('«ruedas» trae las dos Ruedas y el lugar las distingue', () {
    final outcome = rankGlobalSearch(
      query: GlobalSearchQuery.parse('ruedas'),
      entries: <GlobalSearchEntry>[
        entryFor('ruedas'),
        entryFor('servicio-ruedas'),
      ],
    );
    final group = outcome.groups.first;
    expect(group.kind, GlobalSearchKind.category);
    expect(
      group.results.map((result) => result.entry.subtitle).toSet(),
      {'Componentes · 4 productos', 'Servicio · 2 servicios'},
    );
  });

  test('«categoría neumáticos» también la encuentra', () {
    final outcome = rankGlobalSearch(
      query: GlobalSearchQuery.parse('categoría neumáticos'),
      entries: <GlobalSearchEntry>[tire, entryFor('neumaticos')],
    );
    expect(outcome.flattened.first.entry.id, 'category:neumaticos');
  });
}
