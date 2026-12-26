import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/services/website_destination_audit_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

const _tenantId = '7e300917-0000-4000-8000-0000000000f2';
const _full = '7e300917-0000-4000-8000-0000000000c1';
const _empty = '7e300917-0000-4000-8000-0000000000c2';
const _hidden = '7e300917-0000-4000-8000-0000000000c3';
const _outOfStock = '7e300917-0000-4000-8000-0000000000c4';
const _noPhoto = '7e300917-0000-4000-8000-0000000000d1';

Map<String, dynamic> _category(
  String id,
  String name, {
  bool seen = true,
  int selling = 0,
  int outOfStock = 0,
}) =>
    {
      'category_id': id,
      'name': name,
      'parent_id': null,
      'full_path': name,
      'level': 0,
      'sort_order': 0,
      'show_on_website': seen,
      'subcategories': 0,
      'selling': selling,
      'selling_direct': selling,
      'out_of_stock': outOfStock,
      'needs_attention': 0,
    };

Map<String, dynamic> _link(String label, String value, {String? type}) => {
      'id': 'nav-$label',
      'label': label,
      'menu_location': 'header',
      'link_type': type ?? 'category',
      'link_value': value,
      'is_visible': true,
      'parent_id': null,
    };

void main() {
  test('each link says what it leads to, and only what is wrong is wrong',
      () async {
    final asked = <String>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final what = request.url.pathSegments.last;
        asked.add(what);
        final Object answer = switch (what) {
          'website_pages' => [
              {
                'id': 'p-1',
                'slug': 'promo',
                'title': 'Promo',
                'is_home': false,
                'is_published': false,
                'template': 'default',
              },
            ],
          'website_navigation' => [
              _link('Llena', '/productos?category=$_full'),
              _link('Vacía', '/productos?category=$_empty'),
              _link('Oculta', '/productos?category=$_hidden'),
              _link('Agotada', '/productos?category=$_outOfStock'),
              _link('Borrada', '/productos?category=${_full}9'),
              _link('Shimano', '/productos?brand=$_full', type: 'page'),
              _link('Promo', '/pagina/promo', type: 'page'),
              _link('Casco', '/productos/$_noPhoto', type: 'page'),
            ],
          'tenants' => [
              {'subdomain': 'tienda', 'custom_domain': 'tienda.test'},
            ],
          'catalog_category_counts_v1' => [
              _category(_full, 'Llena', selling: 12),
              _category(_empty, 'Vacía'),
              _category(_hidden, 'Oculta', seen: false, selling: 3),
              _category(_outOfStock, 'Agotada', outOfStock: 4),
            ],
          // Marked for the web, and the store does not sell it.
          'products' => {
              'id': _noPhoto,
              'name': 'Casco',
              'is_active': true,
              'is_published': true,
              'show_on_website': true,
            },
          'catalog_web_states_v1' => [
              {
                'product_id': _noPhoto,
                'state': 'falta',
                'block': 'missing_image',
              },
            ],
          _ => const <Object>[],
        };
        return http.Response(
          jsonEncode(answer),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );

    final audit = await WebsiteDestinationAuditService(
      client: client,
      tenantService: TenantService.testing(
        currentUserId: () => 'user-a',
        profileLookup: (_) async => const [
          {'tenant_id': _tenantId, 'role': 'admin', 'permissions': null},
        ],
      ),
    ).load();

    expect(
      {for (final item in audit.items) item.title: item.message},
      {
        'Llena': '',
        'Vacía': 'Sin productos',
        'Oculta': 'Categoría oculta',
        'Agotada': 'Sin productos',
        'Borrada': 'La categoría ya no existe',
        'Shimano': '',
        'Promo': 'Página oculta',
        'Casco': 'Sin foto',
      },
    );
    // The products are counted by the server, never read to be counted: only
    // the one a link names is read.
    expect(asked, contains('catalog_category_counts_v1'));
    expect(asked.where((what) => what == 'products'), hasLength(1));
  });
}
