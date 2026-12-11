import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase/supabase.dart';
import 'package:vinabike_erp/modules/website/services/website_editor_catalog.dart';

const _one = '11111111-1111-4111-8111-111111111111';
const _two = '22222222-2222-4222-8222-222222222222';

/// The shop's catalog answering [rows] to whatever it is asked, with what it
/// was asked in [asked].
WebsiteEditorCatalog _catalog(
  List<Uri> asked, {
  List<Map<String, dynamic>> rows = const [],
  int total = 0,
  void Function()? guard,
}) =>
    WebsiteEditorCatalog(
      tenantId: 'taller',
      guard: guard,
      client: SupabaseClient(
        'http://localhost:54321',
        'clave-de-prueba',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          asked.add(request.url);
          return http.Response(
            jsonEncode(rows),
            200,
            headers: {
              'content-type': 'application/json',
              'content-range': '0-${rows.isEmpty ? 0 : rows.length - 1}/$total',
            },
            request: request,
          );
        }),
      ),
    );

/// Whether [pattern] finds it in [text], as Postgres does (`~*`).
bool _finds(String pattern, String text) =>
    RegExp(pattern, caseSensitive: false, unicode: true).hasMatch(text);

void main() {
  test('a search asks for a screenful of the shop, word by word', () async {
    final asked = <Uri>[];
    final page = await _catalog(
      asked,
      rows: const [
        {'id': _one, 'name': 'Cámara Maxxis 29'},
      ],
      total: 1809,
    ).search(query: '  camara 29 ', inStock: true, offset: 40);

    expect(page.total, 1809);
    expect(page.products.single['name'], 'Cámara Maxxis 29');

    final query = asked.single.queryParametersAll;
    expect(query['tenant_id'], ['eq.taller']);
    expect(query['is_active'], ['eq.true']);
    expect(query['offset'], ['40']);
    expect(query['limit'], ['40']);
    // A condition for each word, and one for the stock: they all count.
    expect(query['or'], hasLength(3));
    expect(query['or']!.first, startsWith('(name.imatch."[cç][aáàäâã]m'));
    expect(query['or']![1], contains('sku.imatch."29"'));
    expect(query['or']!.last, contains('inventory_qty.gt.0'));
  });

  test('a search without words asks for the whole shop, a screenful', () async {
    final asked = <Uri>[];
    await _catalog(asked).search();
    final query = asked.single.queryParametersAll;
    expect(query['or'], isNull);
    expect(query['limit'], ['40']);
    expect(query['offset'], ['0']);
  });

  test('an id is looked for as what it is', () async {
    final asked = <Uri>[];
    await _catalog(asked).search(query: _one);
    expect(asked.single.queryParametersAll['id'], ['eq.$_one']);
    expect(asked.single.queryParametersAll['or'], isNull);
  });

  test('a word is found with or without its accents, and a sign is a sign', () {
    final camara = WebsiteEditorCatalog.pattern('camara');
    expect(_finds(camara, 'CÁMARA MAXXIS'), isTrue);
    expect(_finds(WebsiteEditorCatalog.pattern('Cámara'), 'camara'), isTrue);
    expect(_finds(WebsiteEditorCatalog.pattern('pina'), 'Piña'), isTrue);

    final size = WebsiteEditorCatalog.pattern('27.5');
    expect(_finds(size, 'Neumático 27.5'), isTrue);
    expect(_finds(size, 'Neumático 2705'), isFalse);
    expect(_finds(WebsiteEditorCatalog.pattern('(x1)'), 'Maza (X1)'), isTrue);

    // What would break the request is looked for as any sign at all.
    for (final sign in ['"', r'\', '[', ']', '^']) {
      expect(WebsiteEditorCatalog.pattern(sign), '.');
    }
    expect(_finds(WebsiteEditorCatalog.pattern('29"'), 'Aro 29"'), isTrue);
  });

  test('the chosen ones are asked for by their id, and only the real ones',
      () async {
    final asked = <Uri>[];
    final found = await _catalog(
      asked,
      rows: const [
        {'id': _one, 'name': 'Cadena'},
      ],
    ).byIds([_one, 'no-es-un-id', _two, _one]);
    expect(found.single['name'], 'Cadena');
    expect(asked.single.queryParametersAll['tenant_id'], ['eq.taller']);
    expect(asked.single.queryParametersAll['id'], ['in.("$_one","$_two")']);

    asked.clear();
    expect(await _catalog(asked).byIds(['no-es-un-id']), isEmpty);
    expect(asked, isEmpty);
  });

  test('a long list of chosen ones is asked for in stretches', () async {
    final asked = <Uri>[];
    await _catalog(asked).byIds([
      for (var i = 0; i < 230; i++)
        '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
    ]);
    expect(asked, hasLength(3));
  });

  test('a link names a product by its id or by its SKU', () async {
    final asked = <Uri>[];
    await _catalog(asked).byReference(_one);
    await _catalog(asked).byReference('MAX-29');
    expect(asked.first.queryParametersAll['id'], ['eq.$_one']);
    expect(asked.last.queryParametersAll['sku'], ['eq.MAX-29']);
  });

  test('whoever lost its document gets no answer', () async {
    var asks = 0;
    final catalog = _catalog([], guard: () {
      if (++asks > 1) throw StateError('otro documento');
    });
    await expectLater(catalog.search(), throwsStateError);
  });

  test('a service and what keeps no stock always have some', () {
    bool has(Map<String, dynamic> product) =>
        WebsiteEditorCatalog.hasStock(product);
    expect(has({'product_type': 'service', 'inventory_qty': 0}), isTrue);
    expect(has({'track_stock': false, 'inventory_qty': 0}), isTrue);
    expect(has({'inventory_qty': 2}), isTrue);
    expect(has({'stock_quantity': 2}), isTrue);
    // What the shop counts wins over the old figure.
    expect(has({'inventory_qty': 0, 'stock_quantity': 2}), isFalse);
    expect(has(const {}), isFalse);
  });
}
