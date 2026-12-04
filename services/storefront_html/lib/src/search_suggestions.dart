import 'dart:convert';
import 'dart:io';

import 'package:jaspr/server.dart' show Request, Response;
import 'package:vinabike_public_core/modules/website/models/website_catalog_query.dart';
import 'package:vinabike_public_core/modules/website/models/website_menu_brands.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/models/public_product_model.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/public_product_brand_names.dart';
import 'package:vinabike_public_core/public_store/utils/product_url.dart';
import 'package:vinabike_public_core/shared/models/product.dart';

import 'css_values.dart';
import 'product_card.dart';
import 'public_reads.dart';
import 'storefront_shell.dart';

/// How many products and services the header's search suggests.
const searchSuggestedProducts = 6;
const searchSuggestedServices = 3;
const searchSuggestedCategories = 5;
const searchSuggestedBrands = 4;

/// The longest term the search reads; more is cut.
const searchTermMaxLength = 80;

/// `POST /buscar/sin-resultados` with `q=<what was searched>` (2026-10-24):
/// the page's beacon for a search it showed nothing for, handed to the base
/// (`catalog_search_miss_record_v1`), which searches again and keeps it only
/// if the whole store lists nothing. The ERP shows them in «Búsquedas» of
/// the store catalog. Answers 204 whatever happens: a visitor's page never
/// waits on it nor learns anything from it.
const searchMissPath = '/buscar/sin-resultados';

Future<Response> searchMissResponse(
  Request request, {
  required PublicReads reads,
}) async {
  const headers = {'cache-control': 'no-store', 'x-robots-tag': 'noindex'};
  final bytes = <int>[];
  try {
    await for (final chunk in request.read()) {
      bytes.addAll(chunk);
      if (bytes.length > 1024) return Response(413, headers: headers);
    }
  } on Object {
    return Response(400, headers: headers);
  }
  var term = '';
  try {
    term =
        (Uri.splitQueryString(utf8.decode(bytes, allowMalformed: true))['q'] ??
                '')
            .trim();
  } on FormatException {
    term = '';
  }
  if (term.length >= 2 && term.length <= searchTermMaxLength) {
    try {
      await reads.recordSearchMiss(term);
    } on Object catch (error) {
      // Only the kind: the term is the visitor's.
      stderr.writeln('search miss not kept: ${error.runtimeType}');
    }
  }
  return Response(204, headers: headers);
}

/// What `/buscar?q=` reads (2026-10-24): the shell (for the categories'
/// names and paths), and the catalog's own search, once for the products
/// with its category facet and once for the workshop's services.
typedef SearchSuggestionReads = ({
  StorefrontShell shell,
  CatalogReads products,
  CatalogReads services,
});

/// The header's search while the visitor types, as JSON for the page
/// script: the products and services the catalog's search ranks first (its
/// relevance, accents and typos are the database's,
/// `get_public_products_faceted_v2`), the categories where those products
/// are and their brands, and how many products «Ver todos» leads to.
///
/// [withOutOfStock] («Incluir agotados») lists what is out of stock too (the
/// database puts what can be bought now first, 20261024060000), and «Ver
/// todos», each category and each brand keep it (`stock=all`): their counts
/// include it.
///
/// [fixed] is what the search looked for instead of a misspelt [term]
/// (2026-10-28, «kasco» is «casco»): the box says so, marks those words and
/// names the categories by them. [outOfStock] is how many more products
/// there are out of stock when «Incluir agotados» is off, so the box offers
/// them instead of ending the search.
Map<String, Object?> searchSuggestionsJson(
  String term,
  SearchSuggestionReads? reads, {
  required String tenantId,
  bool withOutOfStock = false,
  String? fixed,
  int outOfStock = 0,
}) {
  final all = Uri(
    path: '/productos',
    queryParameters: {'q': term, if (withOutOfStock) 'stock': 'all'},
  ).toString();
  if (reads == null) {
    return {
      'q': term,
      'all': all,
      'total': 0,
      'products': const [],
      'services': const [],
      'categories': const [],
      'brands': const [],
    };
  }
  final productRows = rowsOf(reads.products.products);
  final found = _items(reads.products, productRows, tenantId: tenantId);
  final serviceRows = rowsOf(reads.services.products);
  return {
    'q': term,
    'all': all,
    'total': searchSuggestionsTotal(reads.products),
    if (fixed != null && fixed.isNotEmpty) 'fixed': fixed,
    if (outOfStock > 0) 'agotados': outOfStock,
    'products': found,
    'services': [
      for (final item in _items(
        reads.services,
        serviceRows,
        tenantId: tenantId,
      ))
        {...item, 'out': false},
    ],
    'categories': _categories(
      reads.shell,
      reads.products,
      fixed ?? term,
      withOutOfStock: withOutOfStock,
    ),
    'brands': _brands(
      reads.products,
      fixed ?? term,
      tenantId: tenantId,
      withOutOfStock: withOutOfStock,
    ),
  };
}

/// How many products a suggestion's search lists in all.
int searchSuggestionsTotal(CatalogReads products) {
  final rows = rowsOf(products.products);
  return rows.isEmpty
      ? 0
      : (rows.first['total_count'] as num?)?.toInt() ?? rows.length;
}

List<Map<String, Object?>> _items(
  CatalogReads reads,
  List<Map<String, dynamic>> rows, {
  required String tenantId,
}) {
  final thumbnails = PublicImageThumbnail.byUrl(reads.thumbnails);
  final brandNames = canonicalPublicProductBrandNames(
    rows: rowsOf(reads.brandRows),
    tenantId: tenantId,
    requestedBrandIds: [
      for (final row in rows)
        if ((row['brand_id'] ?? '').toString().isNotEmpty)
          row['brand_id'].toString(),
    ],
  );
  return [
    for (final row in rows)
      if (PublicCommerceProductProjection.fromJson(
            row,
            resolvedBrand: brandNames[(row['brand_id'] ?? '').toString()],
          )
          case final commerce)
        if (PublicProductModelSummary.fromRow(row) case final model)
          {
            'id': commerce.sku.isNotEmpty ? commerce.sku : commerce.id,
            // One suggestion per model (20261120230000): its name and «2
            // colores · 3 tallas», «Desde $X» when its sizes cost different
            // amounts; the link goes to the variant that sells best.
            'name': (model?.name.trim().isNotEmpty ?? false)
                ? model!.name.trim()
                : commerce.title,
            if (model != null && model.label.isNotEmpty)
              'variants': model.label,
            'brand': commerce.brand,
            'value': commerce.price.round(),
            'price': switch (model) {
              final group? when group.pricesVary =>
                'Desde ${publicPrice(group.priceMin!)}',
              _ => commerce.price > 0 ? publicPrice(commerce.price) : '',
            },
            'path': publicProductPath(Product.fromJson(row)),
            'img': switch (commerce.imageUrls) {
              [] => '',
              [final first, ...] => thumbnails[first]?.smallestUrl ?? first,
            },
            // What the supplier brings is bought like what is on the shelf
            // and shows no tag (2026-11-20).
            'out': !commerce.purchasable,
          },
  ];
}

/// Where the products found are (the listing's category facet, which counts
/// the categories that hold them), up to [searchSuggestedCategories]. A
/// public category whose own name holds every word of [term] comes first
/// and leads to itself: «frenos» → Frenos, although its products sit in
/// Pastillas and the rest; a category of the workshop's services, with no
/// product found below it, is not one. One whose name holds some of the
/// words comes next («neumatico 29» → Neumáticos before Cámaras). Those and
/// the others lead to themselves filtered by the search, most products first
/// («cadena» → Lubricantes, 7).
///
/// A product found in an unpublished category counts in the nearest
/// published one above it, the one whose page lists it. Until 2026-11-01 it
/// counted nowhere: «sillin» offered «Asientos 2» while the box listed nine,
/// the other seven in Asiento and Collerín, unpublished, below Asientos, and
/// «tija» or «parches» offered no category at all. A category the words do
/// not name still counts only what is not in a more specific published one
/// below it: counting its whole branch put the broadest first («shimano» →
/// Componentes 58 above Shifters 14). Between equal counts, the one that
/// holds them itself comes first.
///
/// With «Incluir agotados» ([withOutOfStock]) a category counts what is out
/// of stock too, so its link keeps the search and `stock=all`: until
/// 2026-12-04 «Llantas 18» for «weinmann» opened the 9 in stock.
List<Map<String, Object?>> _categories(
  StorefrontShell shell,
  CatalogReads products,
  String term, {
  required bool withOutOfStock,
}) {
  final words = _words(term);
  if (words.isEmpty) return const [];
  // 2: the name holds every word; 1: some; 0: none.
  int named(String name) {
    final theirs = _words(name, singular: false);
    final hits = words
        .where((word) => theirs.any((their) => their.startsWith(word)))
        .length;
    return hits == words.length ? 2 : (hits > 0 ? 1 : 0);
  }

  final counts = <String, int>{
    for (final row in rowsOf(products.facets))
      if (row['facet_key'] == 'category' &&
          (row['value_id'] ?? '').toString().isNotEmpty)
        row['value_id'].toString(): (row['item_count'] as num?)?.toInt() ?? 0,
  };
  // The nearest published category at or above [id]: where the products
  // found in it are offered.
  String? offeredIn(String id) {
    final seen = <String>{};
    String? current = id;
    while (current != null && seen.add(current)) {
      if (shell.isPublishedCategory(current)) return current;
      current = shell.parentOf(current);
    }
    return null;
  }

  final own = <String, int>{};
  for (final MapEntry(:key, :value) in counts.entries) {
    if (offeredIn(key) case final id?) own[id] = (own[id] ?? 0) + value;
  }
  final ranked =
      [
        for (final id in shell.categories.keys)
          if (shell.isPublishedCategory(id))
            if (named(shell.categoryName(id)) case final match)
              if (match == 2
                      ? shell
                            .subtreeOf(id)
                            .fold<int>(0, (sum, x) => sum + (counts[x] ?? 0))
                      : own[id] ?? 0
                  case final count when count > 0)
                (
                  id: id,
                  name: shell.categoryName(id),
                  count: count,
                  match: match,
                  holds: counts[id] ?? 0,
                ),
      ]..sort((a, b) {
        final byMatch = b.match.compareTo(a.match);
        if (byMatch != 0) return byMatch;
        final byCount = b.count.compareTo(a.count);
        return byCount != 0 ? byCount : b.holds.compareTo(a.holds);
      });
  return [
    for (final category in ranked.take(searchSuggestedCategories))
      {
        'name': category.name,
        'parent': switch (shell.parentOf(category.id)) {
          final parent? => shell.categoryName(parent),
          null => '',
        },
        'count': category.count,
        'path': category.match == 2 && !withOutOfStock
            ? shell.categoryPath(category.id)
            : Uri(
                path: shell.categoryPath(category.id),
                queryParameters: {
                  'q': term,
                  if (withOutOfStock) 'stock': 'all',
                },
              ).toString(),
      },
  ];
}

/// Whose the products found are (2026-12-04, the owner with «weinmann» in
/// the box: «que encuentre la marca en sí… que uno pueda seleccionar la
/// marca y te lleve a todos los productos de esa marca»), from the same read
/// as the categories, with each brand's logo from «Inventario › Marcas».
///
/// A brand the words name comes alone, the one they name whole first, and
/// leads to its own page, `/productos?brand=<id>`, the one the menu «Marcas»
/// opens («weinmann» → Weinmann, «rock shox» → RockShox: the words joined
/// are the start of its name joined). Named among other words («llanta
/// weinmann») it leads to itself filtered by the search. When the words
/// name none, the brands with most products found come, up to
/// [searchSuggestedBrands], each filtered by the search («casco» → Radical
/// Mountain 5, Xcool 3, Smith 2). A word that only joins others never names
/// a brand («con» is not Continental), and what no shopper knows as a brand
/// (`isPublicProductBrand`: «Genérico», a country, the supplier) is never
/// offered. With «Incluir agotados» every link keeps the search and
/// `stock=all`, as its count includes what is out of stock.
List<Map<String, Object?>> _brands(
  CatalogReads products,
  String term, {
  required String tenantId,
  required bool withOutOfStock,
}) {
  final words = [
    for (final word in _words(term))
      if (!_joiningWords.contains(word)) word,
  ];
  if (words.isEmpty) return const [];
  final typed = words.join();
  // 2: the name holds every word, or the words joined start it joined;
  // 1: it holds some; 0: none.
  int named(String name) {
    final theirs = _words(name, singular: false);
    if (theirs.join().startsWith(typed)) return 2;
    final hits = words
        .where((word) => theirs.any((their) => their.startsWith(word)))
        .length;
    return hits == words.length ? 2 : (hits > 0 ? 1 : 0);
  }

  final ranked =
      [
        for (final row in rowsOf(products.facets))
          if (row['facet_key'] == 'brand' &&
              (row['value_id'] ?? '').toString().isNotEmpty)
            if ((row['value_label'] ?? '').toString().trim() case final name
                when isPublicProductBrand(name))
              if ((row['item_count'] as num?)?.toInt() ?? 0 case final count
                  when count > 0)
                (
                  id: row['value_id'].toString(),
                  name: name,
                  logo: (row['value_image'] ?? '').toString().trim(),
                  count: count,
                  match: named(name),
                ),
      ]..sort((a, b) {
        final byMatch = b.match.compareTo(a.match);
        if (byMatch != 0) return byMatch;
        final byCount = b.count.compareTo(a.count);
        return byCount != 0
            ? byCount
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  final offered = ranked.any((brand) => brand.match > 0)
      ? ranked.where((brand) => brand.match > 0)
      : ranked;
  return [
    for (final brand in offered)
      if (_brandPath(
            brand.id,
            search: brand.match == 2 && !withOutOfStock ? '' : term,
            withOutOfStock: withOutOfStock,
          )
          case final path?)
        {
          'name': brand.name,
          'count': brand.count,
          'path': path,
          // The badge's ground is the logo itself, as the menu's
          // (`menuBrandBadge`): a logo drawn on a box of color fills it.
          if (cssImageUrl(brand.logo) case final ground?) ...{
            'logo': brand.logo,
            'ground': ground,
          },
          'initials': websiteMenuBrandInitials(brand.name),
        },
  ].take(searchSuggestedBrands).toList();
}

/// The catalog filtered by one brand, as its filter writes it
/// (`WebsiteCatalogQuery`, the menu's `/productos?brand=<id>`), or null for
/// an id that is no brand's.
String? _brandPath(
  String id, {
  required String search,
  required bool withOutOfStock,
}) {
  try {
    return Uri(
      path: '/productos',
      queryParameters: WebsiteCatalogQuery(
        searchQuery: search,
        brandIds: [id],
        stock: withOutOfStock ? WebsiteCatalogStockFilter.all : null,
      ).toQueryParameters(),
    ).toString();
  } on ArgumentError {
    return null;
  }
}

/// The words that only join others: they ask nothing of the search
/// (`get_public_products_without_inventory_reservations`, and
/// `searchOverlayScript` does not mark them), so they name no brand.
const _joiningWords = {
  'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'para', 'con', 'en', 'un', //
  'una', 'unos', 'unas', 'por', 'al', 'mi', 'su', 'que',
};

/// The words of [text] without accents or case; a searched word loses a
/// plural «s» so it is the start of the singular too.
List<String> _words(String text, {bool singular = true}) => [
  for (final word in productUrlSlug(text).split('-'))
    if (word.isNotEmpty)
      singular && word.length > 3 && word.endsWith('s')
          ? word.substring(0, word.length - 1)
          : word,
];
