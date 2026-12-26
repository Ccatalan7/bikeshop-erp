import 'package:supabase_flutter/supabase_flutter.dart';

import '../catalog/catalog_web_models.dart' show CatalogReasons;

/// One screenful of what a search of the catalog found, and how many it
/// found in all.
class WebsiteEditorProductPage {
  const WebsiteEditorProductPage({
    this.products = const <Map<String, dynamic>>[],
    this.total = 0,
  });

  final List<Map<String, dynamic>> products;
  final int total;
}

/// What a picker of products asks for while it is written in and scrolled.
typedef WebsiteEditorProductSearch = Future<WebsiteEditorProductPage> Function({
  required String query,
  required bool inStock,
  required int offset,
});

/// The shop's products as the site's editor reads them: the chosen ones by
/// their id, and the rest as they are searched, a screenful at a time.
///
/// Never the whole catalog. Until 2026-12-10 every control that chose a
/// product downloaded it on being touched (600 kB), cut at 2.000 rows with
/// 1.863 in it: what came after the cut would have been missing from every
/// list without a word.
class WebsiteEditorCatalog {
  WebsiteEditorCatalog({
    required this.tenantId,
    this.guard,
    SupabaseClient? client,
  }) : _client = client ?? Supabase.instance.client;

  /// How many products a search answers at a time.
  static const int screenful = 40;

  /// What a list of products shows of each.
  static const String productColumns =
      'id,name,sku,brand,price,image_url,category_id,is_active,is_published,'
      'show_on_website,stock_quantity,inventory_qty,product_type,track_stock';

  final String tenantId;

  /// Asked before and after every read: it throws once whoever asked has
  /// lost the document the answer was for.
  final void Function()? guard;
  final SupabaseClient _client;

  static final RegExp _id = RegExp(
    r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// The products with these ids, whatever state they are in and in no
  /// order. One the catalog no longer has is simply not among them.
  Future<List<Map<String, dynamic>>> byIds(Iterable<String> ids) async {
    final asked = <String>{
      for (final id in ids)
        if (_id.hasMatch(id)) id,
    }.toList(growable: false);
    final found = <Map<String, dynamic>>[];
    // In stretches: the ids travel in the address of the request.
    for (var at = 0; at < asked.length; at += 100) {
      guard?.call();
      final rows = await _client
          .from('products')
          .select(productColumns)
          .eq('tenant_id', tenantId)
          .inFilter('id', asked.skip(at).take(100).toList(growable: false));
      guard?.call();
      found.addAll(await _withStates(rows));
    }
    return found;
  }

  /// [rows] with where each stands in the store, as the server decides it
  /// (`catalog_web_states_v1`, the rule «Catálogo» and the store follow).
  ///
  /// The editor used to read only the «Vender en la web» switch: on
  /// 2026-12-26 it took for shown 215 products the store does not sell (no
  /// photo, under their cost), and for sold out 153 it does.
  Future<List<Map<String, dynamic>>> _withStates(
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return rows;
    final answer = await _client.rpc<dynamic>(
      'catalog_web_states_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_product_ids': [for (final row in rows) row['id'].toString()],
      },
    );
    guard?.call();
    final states = <String, Map<String, dynamic>>{
      for (final state in answer as List)
        (state as Map)['product_id'].toString():
            Map<String, dynamic>.from(state),
    };
    return [
      for (final row in rows)
        {
          ...row,
          'web_state': states[row['id'].toString()]?['state'],
          'web_block': states[row['id'].toString()]?['block'],
        },
    ];
  }

  /// The product a link names, by its id or by its SKU.
  Future<Map<String, dynamic>?> byReference(String reference) async {
    guard?.call();
    final row = await _client
        .from('products')
        .select(productColumns)
        .eq('tenant_id', tenantId)
        .eq(_id.hasMatch(reference) ? 'id' : 'sku', reference)
        .limit(1)
        .maybeSingle();
    guard?.call();
    return row == null ? null : (await _withStates([row])).single;
  }

  /// The active products that answer [query], by their name.
  Future<WebsiteEditorProductPage> search({
    String query = '',
    bool inStock = false,
    int offset = 0,
    int limit = screenful,
    String columns = productColumns,
  }) async {
    guard?.call();
    var asked = _client
        .from('products')
        .select(columns)
        .eq('tenant_id', tenantId)
        .eq('is_active', true);
    final written = query.trim();
    if (_id.hasMatch(written)) {
      asked = asked.eq('id', written);
    } else {
      for (final condition in conditions(written)) {
        asked = asked.or(condition);
      }
    }
    // A service and what keeps no stock always have some.
    if (inStock) {
      asked = asked.or(
        'track_stock.is.false,product_type.eq.service,inventory_qty.gt.0,'
        'and(inventory_qty.is.null,stock_quantity.gt.0)',
      );
    }
    final answer = await asked
        .order('name', ascending: true)
        .order('id', ascending: true)
        .range(offset, offset + limit - 1)
        .count(CountOption.exact);
    guard?.call();
    final rows = List<Map<String, dynamic>>.from(answer.data);
    return WebsiteEditorProductPage(
      // Who asks for its own columns (the photos) does not show the state.
      products: columns == productColumns ? await _withStates(rows) : rows,
      total: answer.count,
    );
  }

  /// The catalog's categories, by their name.
  Future<List<Map<String, dynamic>>> categories() async {
    guard?.call();
    final rows = await _client
        .from('product_categories')
        .select('id,name')
        .eq('tenant_id', tenantId)
        .order('name', ascending: true);
    guard?.call();
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Why the store does not show the product, in a word or two; null when its
  /// page is there.
  static String? hidden(Map<String, dynamic> product) =>
      switch (product['web_block']?.toString()) {
        null => null,
        'inactive' => 'Inactivo',
        'web_off' => 'No publicado',
        'workshop_consumable' => 'Consumible del taller',
        final block => CatalogReasons.blockShort(block),
      };

  /// Why the product cannot be bought: [hidden], or sold out.
  static String? notSelling(Map<String, dynamic> product) =>
      hidden(product) ??
      (product['web_state'] == 'agotado' ? 'Sin stock' : null);

  /// What a search asks of a product, a condition for each of its words: they
  /// may come in any order, in its name (the shop's or the one its customers
  /// see), its SKU, its brand or its category.
  static List<String> conditions(String query) => <String>[
        for (final word in query
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .take(8))
          <String>[
            for (final column in const <String>[
              'name',
              'website_name',
              'sku',
              'brand',
              'category_name',
            ])
              '$column.imatch."${pattern(word)}"',
          ].join(','),
      ];

  static const List<String> _sameLetters = <String>[
    'aáàäâã',
    'eéèëê',
    'iíìïî',
    'oóòöôõ',
    'uúùüû',
    'nñ',
    'cç',
  ];
  static final RegExp _plain = RegExp(r'[\p{L}\p{N}_-]', unicode: true);

  /// One word as the pattern it is looked for with: an accent more or less is
  /// the same word, and a sign is only that sign («27.5» is not «2705»).
  static String pattern(String word) {
    final pattern = StringBuffer();
    for (final rune in word.toLowerCase().runes) {
      final letter = String.fromCharCode(rune);
      final same = _sameLetters.where((letters) => letters.contains(letter));
      if (same.isNotEmpty) {
        pattern.write('[${same.first}]');
      } else if (_plain.hasMatch(letter)) {
        pattern.write(letter);
      } else if ('"\\[]^'.contains(letter)) {
        // What would close the quote or the class it would go in.
        pattern.write('.');
      } else {
        pattern.write('[$letter]');
      }
    }
    return pattern.toString();
  }
}
