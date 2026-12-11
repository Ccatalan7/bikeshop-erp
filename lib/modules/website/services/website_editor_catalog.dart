import 'package:supabase_flutter/supabase_flutter.dart';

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
      found.addAll(List<Map<String, dynamic>>.from(rows));
    }
    return found;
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
    return row;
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
    // The same as [hasStock], asked of the server.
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
    return WebsiteEditorProductPage(
      products: List<Map<String, dynamic>>.from(answer.data),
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

  /// Whether there is any of it to sell. A service has no stock to run out of.
  static bool hasStock(Map<String, dynamic> product) =>
      product['track_stock'] == false ||
      product['product_type']?.toString() == 'service' ||
      ((product['inventory_qty'] ?? product['stock_quantity'] ?? 0) as num) > 0;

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
