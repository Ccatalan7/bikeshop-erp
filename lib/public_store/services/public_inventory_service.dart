import 'package:flutter/foundation.dart' hide Category;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';
import 'package:vinabike_public_core/modules/website/models/website_tyre_sizes.dart';
import 'package:vinabike_public_core/public_store/models/public_product_brand_names.dart';
import 'package:vinabike_public_core/public_store/models/public_catalog_facets.dart';
import 'package:vinabike_public_core/public_store/models/public_product_identity_columns.dart';
import '../../shared/models/product.dart';
import '../../shared/models/public_product_visibility_policy.dart';
import '../../shared/services/public_catalog_client.dart';
import '../../modules/inventory/models/category_models.dart';
import 'public_product_snapshot_cache.dart';

export 'package:vinabike_public_core/public_store/models/public_catalog_facets.dart';

void _publicInventoryDebugLog(String message) {
  if (kDebugMode || const bool.fromEnvironment('STORE_PERF_LOGS')) {
    debugPrint(message);
  }
}

@visibleForTesting
List<Map<String, dynamic>> mergePublicProductEnrichmentRows({
  required List<Map<String, dynamic>> baseRows,
  required Iterable<List<Map<String, dynamic>>> enrichmentLayers,
}) {
  final baseById = <String, Map<String, dynamic>>{
    for (final row in baseRows)
      if (row['id'] != null) row['id'].toString(): row,
  };
  final mergedById = <String, Map<String, dynamic>>{
    for (final row in baseRows)
      if (row['id'] != null)
        row['id'].toString(): Map<String, dynamic>.from(row),
  };

  for (final layer in enrichmentLayers) {
    for (final row in layer) {
      final id = row['id']?.toString();
      if (id == null || !mergedById.containsKey(id)) continue;
      final base = baseById[id]!;
      final changedFields = <String, dynamic>{
        for (final entry in row.entries)
          if (entry.key != 'id' &&
              (!base.containsKey(entry.key) || base[entry.key] != entry.value))
            entry.key: entry.value,
      };
      mergedById[id] = <String, dynamic>{
        ...mergedById[id]!,
        ...changedFields,
      };
    }
  }

  return baseRows.map((row) {
    final id = row['id']?.toString();
    return id == null
        ? Map<String, dynamic>.from(row)
        : mergedById[id] ?? Map<String, dynamic>.from(row);
  }).toList(growable: false);
}

class PublicProductPage {
  final List<Product> products;
  final int totalCount;

  const PublicProductPage({
    required this.products,
    required this.totalCount,
  });
}

/// Immutable synchronous view of the category cache with explicit freshness.
class PublicCategoryCacheSnapshot {
  const PublicCategoryCacheSnapshot({
    required this.categories,
    required this.isFresh,
  });

  /// Unmodifiable copy; callers can never mutate the cache through it.
  final List<Category> categories;

  /// False once the cache TTL elapsed or the freshness monitor invalidated
  /// it. The list is still the best thing to paint, but it is not an answer:
  /// continue the origin revalidation and reconcile.
  final bool isFresh;
}

class PublicCategoryCountSnapshot {
  final Map<String, int> directCountsByCategoryId;
  final int totalCount;

  const PublicCategoryCountSnapshot({
    required this.directCountsByCategoryId,
    required this.totalCount,
  });
}

// The facet models, their row parser and `publicSpecFiltersForRpc` live in
// vinabike_public_core since 2026-10-05 (public_catalog_facets.dart): the HTML
// storefront reads the same rows with the same rule.

/// Public-facing inventory service for the storefront
///
/// This service does NOT require authentication - it works for anonymous users.
/// Instead of using the authenticated user's tenant_id, it accepts tenant_id
/// as a parameter (from subdomain detection).
///
/// Use this service ONLY in public store pages (product catalog, product detail).
/// For admin/authenticated pages, use the regular InventoryProvider.
///
/// Example usage:
/// ```dart
/// final tenantId = context.read<PublicStoreTenantProvider>().tenantId;
/// if (tenantId != null) {
///   final products = await publicInventoryService.getProductsForTenant(
///     tenantId: tenantId,
///   );
/// }
/// ```
class PublicInventoryService extends ChangeNotifier {
  final SupabaseClient _supabase = Supabase.instance.client;

  // Cache products and categories to reduce DB calls
  final Map<String, List<Product>> _productsCache = {};
  final Map<String, List<Category>> _categoriesCache = {};
  final Map<String, DateTime> _cacheTimestamps = {};

  // Prevent duplicate concurrent fetches per tenant
  final Map<String, Future<List<Category>>> _categoriesInFlight = {};
  final Map<String, int> _categoryCacheGenerations = {};
  final Map<String, Future<PublicProductPage>> _productPagesInFlight = {};
  int _productPageGeneration = 0;
  final PublicProductSnapshotCache<Product> _productSnapshots =
      PublicProductSnapshotCache<Product>();

  // Cache duration: 5 minutes
  static const _cacheDuration = Duration(minutes: 5);

  /// Check if cache is still valid
  bool _isCacheValid(String key) {
    final timestamp = _cacheTimestamps[key];
    if (timestamp == null) return false;
    return DateTime.now().difference(timestamp) < _cacheDuration;
  }

  /// Check if products cache exists and is valid for tenant
  bool hasProductsCache(String tenantId) {
    final cacheKey = 'products_$tenantId';
    return _isCacheValid(cacheKey) && _productsCache.containsKey(cacheKey);
  }

  List<Product> getCachedProductsForTenant(String tenantId) {
    final cacheKey = 'products_$tenantId';
    return List<Product>.unmodifiable(_productsCache[cacheKey] ?? const []);
  }

  Map<String, dynamic> _cleanRpcParams(Map<String, dynamic> params) {
    final cleaned = <String, dynamic>{};
    for (final entry in params.entries) {
      final value = entry.value;
      if (value == null) continue;
      if (value is Iterable && value.isEmpty) continue;
      cleaned[entry.key] = value;
    }
    return cleaned;
  }

  Product? getCachedProductForIdentifier({
    required String tenantId,
    required String productIdentifier,
  }) {
    return getCachedProductSnapshotForIdentifier(
      tenantId: tenantId,
      productIdentifier: productIdentifier,
    )?.value;
  }

  PublicProductSnapshotValue<Product>? getCachedProductSnapshotForIdentifier({
    required String tenantId,
    required String productIdentifier,
  }) {
    if (productIdentifier.startsWith('sku:')) {
      return _productSnapshots.peekSnapshotBySku(
        tenantId: tenantId,
        sku: productIdentifier.substring(4),
      );
    }
    return _productSnapshots.peekSnapshotById(
      tenantId: tenantId,
      id: productIdentifier,
    );
  }

  /// Seeds a detail transition from a trusted public projection already
  /// rendered elsewhere in the storefront (for example a persisted cart).
  ///
  /// The detail page still performs an origin revalidation before treating
  /// the projection as authoritative for SEO or purchase decisions.
  void primeProductSnapshotForNavigation({
    required String tenantId,
    required Product product,
  }) {
    _cacheProductSnapshots(
      tenantId: tenantId,
      products: [product],
      originValidated: false,
    );
  }

  void _cacheProductSnapshots({
    required String tenantId,
    required Iterable<Product> products,
    bool originValidated = true,
  }) {
    for (final product in products) {
      _productSnapshots.put(
        tenantId: tenantId,
        id: product.id,
        sku: product.sku,
        value: product,
        originValidated: originValidated,
      );
    }
  }

  /// The main public catalog RPC predates checkout tax classification and does
  /// not expose it. Hydrate only the requested public product IDs through the
  /// narrow allowlisted RPC; if that contract is unavailable, keep products
  /// visible but leave `taxRate` null so checkout fails closed.
  Future<List<Map<String, dynamic>>> _attachCheckoutTaxRates({
    required String tenantId,
    required List<Map<String, dynamic>> rows,
  }) async {
    if (rows.isEmpty) return rows;

    final productIds = rows
        .map((row) => row['id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (productIds.isEmpty) return rows;

    try {
      final response = await _supabase.rpc(
        'get_public_product_tax_classifications',
        params: {
          'p_tenant_id': tenantId,
          'p_product_ids': productIds,
        },
      );
      final taxRatesById = <String, Object?>{};
      for (final raw in response as List) {
        final row = Map<String, dynamic>.from(raw as Map);
        final id = row['id']?.toString();
        if (id != null && id.isNotEmpty) {
          taxRatesById[id] = row['tax_rate'];
        }
      }

      return rows.map((row) {
        final id = row['id']?.toString();
        if (id == null || !taxRatesById.containsKey(id)) return row;
        return <String, dynamic>{
          ...row,
          'tax_rate': taxRatesById[id],
        };
      }).toList();
    } catch (error) {
      debugPrint(
        '⚠️ PublicInventoryService: tax classification unavailable; '
        'checkout will stay blocked: $error',
      );
      return rows;
    }
  }

  /// Resolves the canonical catalog brand for the public product projection.
  ///
  /// The public product RPC still exposes the legacy denormalized `brand`
  /// column. Merchant and static SEO resolve `brand_id` through
  /// `product_brands`, so the live storefront must do the same before a
  /// [Product] reaches the detail page, cart or checkout.
  Future<List<Map<String, dynamic>>> _attachCanonicalBrandNames({
    required String tenantId,
    required List<Map<String, dynamic>> rows,
  }) async {
    if (rows.isEmpty) return rows;
    final brandIds = rows
        .map((row) => row['brand_id']?.toString().trim() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (brandIds.isEmpty) return rows;

    try {
      final response = await _supabase
          .from('product_brands')
          .select('id,name,tenant_id,is_active')
          .inFilter('id', brandIds)
          .eq('is_active', true);
      final canonicalNames = canonicalPublicProductBrandNames(
        rows: (response as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList(growable: false),
        tenantId: tenantId,
        requestedBrandIds: brandIds,
      );
      if (canonicalNames.isEmpty) return rows;

      return rows.map((row) {
        final brandId = row['brand_id']?.toString().trim() ?? '';
        final canonicalName = canonicalNames[brandId];
        return canonicalName == null
            ? row
            : <String, dynamic>{...row, 'brand': canonicalName};
      }).toList(growable: false);
    } catch (error) {
      debugPrint(
        '⚠️ PublicInventoryService: canonical brand unavailable; '
        'using the catalog fallback: $error',
      );
      return rows;
    }
  }

  Future<List<Map<String, dynamic>>> _attachSetIdentity({
    required String tenantId,
    required List<Map<String, dynamic>> rows,
    bool deriveAvailability = false,
  }) async {
    if (rows.isEmpty) return rows;
    final ids = rows
        .map((row) => row['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return rows;

    try {
      final response = await PublicCatalogClient.instance
          .from('products')
          .select(publicProductIdentityColumns)
          .eq('tenant_id', tenantId)
          .inFilter('id', ids);
      final identityById = <String, Map<String, dynamic>>{
        for (final raw in response as List)
          if (raw['id'] != null)
            raw['id'].toString(): Map<String, dynamic>.from(raw as Map),
      };
      final enriched = rows
          .map((row) => <String, dynamic>{
                ...row,
                ...?identityById[row['id']?.toString()],
              })
          .toList(growable: false);

      if (!deriveAvailability) return enriched;
      for (final row in enriched.where((row) => row['is_set'] == true)) {
        final preview = await _supabase.rpc(
          'preview_product_stock_impact',
          params: {
            'p_product_id': row['id'],
            'p_quantity': 1,
          },
        );
        final payload = preview is Map
            ? Map<String, dynamic>.from(preview)
            : preview is List && preview.length == 1 && preview.first is Map
                ? Map<String, dynamic>.from(preview.first as Map)
                : null;
        final available = (payload?['available_quantity'] as num?)?.toInt();
        if (available != null) {
          row['inventory_qty'] = available;
          row['stock_quantity'] = available;
          row['full_sets_available'] = available;
        }
      }
      return enriched;
    } catch (error) {
      debugPrint(
        '⚠️ PublicInventoryService: set identity unavailable: $error',
      );
      return rows;
    }
  }

  Future<List<Map<String, dynamic>>> _enrichPublicProductRows({
    required String tenantId,
    required List<Map<String, dynamic>> rows,
  }) async {
    if (rows.isEmpty) return rows;

    // Tax, set/public identity, and canonical brand all depend only on the
    // base product rows. Start them together instead of paying three
    // additional network round trips in sequence on every catalog page.
    final layers = await Future.wait<List<Map<String, dynamic>>>([
      _attachCheckoutTaxRates(
        tenantId: tenantId,
        rows: rows,
      ),
      _attachSetIdentity(
        tenantId: tenantId,
        rows: rows,
      ),
      _attachCanonicalBrandNames(
        tenantId: tenantId,
        rows: rows,
      ),
    ]);

    return mergePublicProductEnrichmentRows(
      baseRows: rows,
      enrichmentLayers: layers,
    );
  }

  Future<PublicProductPage> getProductPageForTenant({
    required String tenantId,
    List<String>? categoryIds,
    List<String>? productIds,
    String? sku,
    String? searchQuery,
    ProductType? productType,
    PublicProductVisibilityPolicy? policy,
    bool onlyInStock = true,
    bool applyAvailabilityFacet = false,
    List<String>? brandIds,
    Map<String, Iterable<String>>? specFilters,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'name',
    int limit = 20,
    int offset = 0,
  }) {
    final requestKey = _productPageRequestKey(
      tenantId: tenantId,
      categoryIds: categoryIds,
      productIds: productIds,
      sku: sku,
      searchQuery: searchQuery,
      productType: productType,
      policy: policy,
      onlyInStock: onlyInStock,
      applyAvailabilityFacet: applyAvailabilityFacet,
      brandIds: brandIds,
      specFilters: specFilters,
      minPrice: minPrice,
      maxPrice: maxPrice,
      sortBy: sortBy,
      limit: limit,
      offset: offset,
    );
    final pending = _productPagesInFlight[requestKey];
    if (pending != null) return pending;

    final generation = _productPageGeneration;
    late final Future<PublicProductPage> future;
    future = _fetchProductPageForTenant(
      tenantId: tenantId,
      categoryIds: categoryIds,
      productIds: productIds,
      sku: sku,
      searchQuery: searchQuery,
      productType: productType,
      policy: policy,
      onlyInStock: onlyInStock,
      applyAvailabilityFacet: applyAvailabilityFacet,
      brandIds: brandIds,
      specFilters: specFilters,
      minPrice: minPrice,
      maxPrice: maxPrice,
      sortBy: sortBy,
      limit: limit,
      offset: offset,
    ).then((page) {
      if (_productPageGeneration == generation) {
        _cacheProductSnapshots(
          tenantId: tenantId,
          products: page.products,
        );
      }
      return page;
    }).whenComplete(() {
      if (identical(_productPagesInFlight[requestKey], future)) {
        _productPagesInFlight.remove(requestKey);
      }
    });
    _productPagesInFlight[requestKey] = future;
    return future;
  }

  String _productPageRequestKey({
    required String tenantId,
    required List<String>? categoryIds,
    required List<String>? productIds,
    required String? sku,
    required String? searchQuery,
    required ProductType? productType,
    required PublicProductVisibilityPolicy? policy,
    required bool onlyInStock,
    required bool applyAvailabilityFacet,
    required List<String>? brandIds,
    required Map<String, Iterable<String>>? specFilters,
    required double? minPrice,
    required double? maxPrice,
    required String sortBy,
    required int limit,
    required int offset,
  }) {
    final categories = [...?categoryIds]..sort();
    final products = [...?productIds]..sort();
    final brands = [...?brandIds]..sort();
    final specs = publicSpecFiltersForRpc(specFilters);
    final policyEntries = policy?.toSettings().entries.toList() ?? [];
    policyEntries.sort((a, b) => a.key.compareTo(b.key));
    return <Object?>[
      tenantId.trim(),
      categories.join(','),
      products.join(','),
      sku?.trim().toUpperCase(),
      searchQuery?.trim().toLowerCase(),
      productType?.name,
      policyEntries.map((entry) => '${entry.key}=${entry.value}').join(','),
      onlyInStock,
      applyAvailabilityFacet,
      brands.join(','),
      specs == null
          ? ''
          : specs.entries
              .map((entry) => '${entry.key}=${entry.value.join(',')}')
              .join(';'),
      minPrice,
      maxPrice,
      sortBy,
      limit,
      offset,
    ].map((value) => Uri.encodeComponent(value?.toString() ?? '')).join('|');
  }

  /// What a visitor pays today for each of [productIds], by id
  /// ([WebsiteCatalogPrice.priceOfRow]), as the HTML storefront reads it for
  /// the words that carry a price (`{precio}`): the products by id whatever
  /// their stock, each with its offer without stock, so what is sold with a
  /// dispatch time has its price and what is only sold out has none. One
  /// the cart does not take today is missing.
  Future<Map<String, double>> getCatalogPricesForTenant({
    required String tenantId,
    required List<String> productIds,
  }) async {
    final ids = {
      for (final id in productIds)
        if (id.trim().isNotEmpty) id.trim(),
    }.toList(growable: false);
    if (ids.isEmpty) return const {};
    final response = await _supabase.rpc(
      'get_public_products',
      params: {
        'p_tenant_id': tenantId,
        'p_product_ids': ids,
        'p_only_in_stock': false,
        'p_sort_by': 'name',
        'p_limit': ids.length,
        'p_offset': 0,
      },
    );
    final rows = [
      for (final row in response as List) Map<String, dynamic>.from(row as Map),
    ];
    final goods = [
      for (final row in rows)
        if (row['product_type'] != 'service' && row['id'] != null)
          row['id'].toString(),
    ];
    Map<String, dynamic> offers = const {};
    if (goods.isNotEmpty) {
      try {
        final read = await _supabase.rpc(
          'get_public_sold_out_offers_v1',
          params: {'p_tenant_id': tenantId, 'p_product_ids': goods},
        );
        if (read is Map) offers = Map<String, dynamic>.from(read);
      } catch (e) {
        // As the storefront: a failed read offers nothing without stock.
        debugPrint('PublicInventoryService: sold-out offers unavailable: $e');
      }
    }
    final prices = <String, double>{};
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null) continue;
      final price = WebsiteCatalogPrice.priceOfRow(row, offer: offers[id]);
      if (price != null) prices[id] = price;
    }
    return prices;
  }

  Future<PublicProductPage> _fetchProductPageForTenant({
    required String tenantId,
    List<String>? categoryIds,
    List<String>? productIds,
    String? sku,
    String? searchQuery,
    ProductType? productType,
    PublicProductVisibilityPolicy? policy,
    bool onlyInStock = true,
    // `onlyInStock` is also a legacy canonical-policy input. Keep this
    // separate so a missing visitor filter does not accidentally become an
    // additional availability restriction in the faceted facade.
    bool applyAvailabilityFacet = false,
    List<String>? brandIds,
    Map<String, Iterable<String>>? specFilters,
    double? minPrice,
    double? maxPrice,
    String sortBy = 'name',
    int limit = 20,
    int offset = 0,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final specs = publicSpecFiltersForRpc(specFilters);
      final hasProfessionalFacets = applyAvailabilityFacet ||
          brandIds?.isNotEmpty == true ||
          specs != null ||
          minPrice != null ||
          maxPrice != null;
      // v2 adds the technical-spec filters (2026-09-16); v1 stays for
      // clients built before it.
      final response = await _supabase.rpc(
        hasProfessionalFacets
            ? 'get_public_products_faceted_v2'
            : 'get_public_products',
        params: _cleanRpcParams(hasProfessionalFacets
            ? {
                'p_tenant_id': tenantId,
                'p_category_ids': categoryIds,
                'p_search_term': searchQuery?.trim(),
                'p_product_type': productType?.name,
                'p_only_in_stock': applyAvailabilityFacet && onlyInStock,
                'p_brand_ids': brandIds,
                'p_spec_filters': specs,
                'p_min_price': minPrice,
                'p_max_price': maxPrice,
                'p_sort_by': sortBy,
                'p_limit': limit,
                'p_offset': offset,
              }
            : {
                'p_tenant_id': tenantId,
                'p_category_ids': categoryIds,
                'p_product_ids': productIds,
                'p_sku': sku,
                'p_search_term': searchQuery?.trim(),
                'p_product_type': productType?.name,
                'p_only_in_stock': onlyInStock,
                'p_sort_by': sortBy,
                'p_limit': limit,
                'p_offset': offset,
              }),
      );

      final rows = (response as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final enrichedRows = await _enrichPublicProductRows(
        tenantId: tenantId,
        rows: rows,
      );
      final products = enrichedRows.map(Product.fromJson).toList();
      final totalCount = rows.isEmpty
          ? 0
          : (rows.first['total_count'] as num?)?.toInt() ?? products.length;

      _publicInventoryDebugLog(
          '⏱️ [PublicInventory] Product page RPC: ${sw.elapsedMilliseconds}ms (${products.length}/$totalCount products)');
      return PublicProductPage(products: products, totalCount: totalCount);
    } catch (e) {
      debugPrint(
          '❌ PublicInventoryService: Error fetching product page: $e (${sw.elapsedMilliseconds}ms)');
      // A transport/schema/RPC failure is not a legitimate zero-result page.
      // Let the storefront render an explicit retry state instead of telling
      // the visitor that no products match. This is especially important
      // during database-first rollout of the additive faceted RPC.
      rethrow;
    }
  }

  Future<PublicCatalogFacetSnapshot> getCatalogFacetsForTenant({
    required String tenantId,
    List<String>? categoryIds,
    String? searchQuery,
    ProductType? productType,
    bool onlyInStock = true,
    // True only when the visitor explicitly selected the availability facet.
    bool applyAvailabilityFacet = false,
    List<String>? brandIds,
    Map<String, Iterable<String>>? specFilters,
    double? minPrice,
    double? maxPrice,
  }) async {
    final optionLabels = _specOptionLabelsForTenant(tenantId);
    try {
      final response = await _supabase.rpc(
        'get_public_product_facets_v2',
        params: _cleanRpcParams({
          'p_tenant_id': tenantId,
          'p_category_ids': categoryIds,
          'p_search_term': searchQuery?.trim(),
          'p_product_type': productType?.name,
          'p_only_in_stock': applyAvailabilityFacet && onlyInStock,
          'p_brand_ids': brandIds,
          'p_spec_filters': publicSpecFiltersForRpc(specFilters),
          'p_min_price': minPrice,
          'p_max_price': maxPrice,
        }),
      );

      return PublicCatalogFacetSnapshot.fromRows(
        response as List,
        optionDisplayByKey: await optionLabels,
      );
    } catch (error) {
      debugPrint(
        '⚠️ PublicInventoryService: professional catalog facets unavailable: '
        '$error',
      );
      return const PublicCatalogFacetSnapshot.unavailable();
    }
  }

  final Map<String, Future<Map<String, Map<String, String>>>>
      _specOptionLabels = {};

  /// Visible names of option values by spec key and option label
  /// (`get_public_spec_option_labels_v1`, 20261002130000). A filter keeps the
  /// option's label, which shared links cite; the visitor reads its name.
  /// Empty from a server without the function: the label is shown.
  Future<Map<String, Map<String, String>>> _specOptionLabelsForTenant(
    String tenantId,
  ) =>
      _specOptionLabels.putIfAbsent(tenantId, () async {
        try {
          final response = await _supabase.rpc(
            'get_public_spec_option_labels_v1',
            params: {'p_tenant_id': tenantId},
          );
          return publicSpecOptionDisplayFromRows(response as List);
        } catch (error) {
          debugPrint(
            '⚠️ PublicInventoryService: option names unavailable: $error',
          );
          // A failure is not an answer: the next facet load asks again.
          _specOptionLabels.remove(tenantId);
          return const {};
        }
      });

  Future<PublicCategoryCountSnapshot> getCategoryCountsForTenant({
    required String tenantId,
    ProductType? productType,
    PublicProductVisibilityPolicy? policy,
    bool onlyInStock = true,
  }) async {
    try {
      final response = await _supabase.rpc(
        'get_public_product_category_counts',
        params: _cleanRpcParams({
          'p_tenant_id': tenantId,
          'p_product_type': productType?.name,
          'p_only_in_stock': onlyInStock,
        }),
      );

      final counts = <String, int>{};
      var total = 0;
      for (final row in response as List) {
        final map = Map<String, dynamic>.from(row as Map);
        final count = (map['product_count'] as num?)?.toInt() ?? 0;
        total += count;
        final categoryId = map['category_id']?.toString();
        if (categoryId != null && categoryId.isNotEmpty) {
          counts[categoryId] = count;
        }
      }

      return PublicCategoryCountSnapshot(
        directCountsByCategoryId: counts,
        totalCount: total,
      );
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error fetching counts: $e');
      return const PublicCategoryCountSnapshot(
        directCountsByCategoryId: {},
        totalCount: 0,
      );
    }
  }

  /// Check if categories cache exists and is valid for tenant
  bool hasCategoriesCache(String tenantId) {
    final cacheKey = 'categories_$tenantId';
    return _isCacheValid(cacheKey) && _categoriesCache.containsKey(cacheKey);
  }

  /// Get products for specific tenant (public access)
  ///
  /// Parameters:
  /// - [tenantId]: The tenant ID (from subdomain detection)
  /// - [categoryId]: Optional - filter by category
  /// - [searchQuery]: Optional - search by name or SKU
  /// - [onlyInStock]: Show only products with inventory_qty > 0 (default: true)
  /// - [minPrice]: Optional - filter products with price >= minPrice
  /// - [maxPrice]: Optional - filter products with price <= maxPrice
  /// - [limit]: Max number of results (null uses a bounded public fallback)
  /// - [offset]: Pagination offset (default: 0)
  /// - [includeUnpublished]: Admin/editor preview bypass for unpublished items
  ///
  /// Returns list of products or empty list on error
  Future<List<Product>> getProductsForTenant({
    required String tenantId,
    String? categoryId,
    String? searchQuery,
    bool onlyInStock = true,
    PublicProductVisibilityPolicy? policy,
    double? minPrice,
    double? maxPrice,
    int? limit,
    int offset = 0,
    bool includeUnpublished = false,
    bool rethrowErrors = false,
  }) async {
    final sw = Stopwatch()..start();
    try {
      if (!includeUnpublished) {
        final page = await getProductPageForTenant(
          tenantId: tenantId,
          categoryIds:
              categoryId == null || categoryId.isEmpty ? null : [categoryId],
          searchQuery: searchQuery,
          policy: policy,
          onlyInStock: onlyInStock,
          sortBy: 'name',
          limit: limit ?? 100,
          offset: offset,
        );
        var products = page.products;
        if (minPrice != null) {
          products = products.where((p) => p.price >= minPrice).toList();
        }
        if (maxPrice != null) {
          products = products.where((p) => p.price <= maxPrice).toList();
        }
        return products;
      }

      // Check cache first (only if no filters/pagination applied)
      final cacheKey = 'products_$tenantId';
      if (categoryId == null &&
          searchQuery == null &&
          onlyInStock &&
          minPrice == null &&
          maxPrice == null &&
          offset == 0 &&
          limit == null &&
          !includeUnpublished &&
          _isCacheValid(cacheKey)) {
        _publicInventoryDebugLog(
            '⏱️ [PublicInventory] Products from cache: ${sw.elapsedMilliseconds}ms');
        return _productsCache[cacheKey] ?? [];
      }
      // Build base query
      var query = PublicCatalogClient.instance
          .from('products')
          .select(Product.storefrontPreviewSelect)
          .eq('tenant_id', tenantId);

      if (!includeUnpublished) {
        query = query
            .eq('is_active', true)
            .eq('is_published', true)
            .eq('show_on_website', true);
      }

      // Filter by stock if requested (RLS only filters is_active=true)
      // NOTE: We avoid applying a stock filter at the SQL level when
      // searchQuery is present due to PostgREST's single `or=` query param.
      // We'll filter in-memory after fetching to keep services/non-stock items
      // visible.
      if (onlyInStock &&
          !includeUnpublished &&
          (searchQuery == null || searchQuery.isEmpty)) {
        // IMPORTANT: services and non-stock-tracked items must NEVER be
        // filtered out by stock constraints.
        // PostgREST supports only one `or=` param, so we include all
        // “in-stock” conditions in a single OR group.
        query = query.or(
          'product_type.eq.service,track_stock.eq.false,stock_quantity.gt.0',
        );
      }

      // Apply additional filters

      if (categoryId != null && categoryId.isNotEmpty) {
        query = query.eq('category_id', categoryId);
      }

      if (searchQuery != null && searchQuery.isNotEmpty) {
        // Search in name, SKU, or description
        query = query.or('name.ilike.%$searchQuery%,'
            'sku.ilike.%$searchQuery%,'
            'description.ilike.%$searchQuery%');
      }

      if (minPrice != null) {
        query = query.gte('price', minPrice);
      }

      if (maxPrice != null) {
        query = query.lte('price', maxPrice);
      }

      // Apply ordering and pagination last
      var orderedQuery = query.order('name', ascending: true);

      // Only apply range if limit is specified
      final response = limit != null
          ? await orderedQuery.range(offset, offset + limit - 1)
          : await orderedQuery;

      _publicInventoryDebugLog(
          '⏱️ [PublicInventory] Products query: ${sw.elapsedMilliseconds}ms');

      final rows = (response as List)
          .map((json) => Map<String, dynamic>.from(json as Map))
          .toList();
      final setAwareRows = await _attachSetIdentity(
        tenantId: tenantId,
        rows: rows,
        deriveAvailability: true,
      );
      final brandAwareRows = await _attachCanonicalBrandNames(
        tenantId: tenantId,
        rows: setAwareRows,
      );
      var products = brandAwareRows.map(Product.fromJson).toList();
      if (onlyInStock) {
        products = products
            .where(
              (product) =>
                  !product.tracksInventory ||
                  product.availableStockQuantity > 0,
            )
            .toList(growable: false);
      }

      if (searchQuery != null && searchQuery.isNotEmpty) {
        final effectivePolicy = policy ?? const PublicProductVisibilityPolicy();
        return products.where(effectivePolicy.allowsProduct).toList();
      }

      _publicInventoryDebugLog(
          '⏱️ [PublicInventory] Products total: ${sw.elapsedMilliseconds}ms (${products.length} products)');

      // Cache results if no filters (default view)
      if (categoryId == null &&
          searchQuery == null &&
          onlyInStock &&
          minPrice == null &&
          maxPrice == null &&
          offset == 0 &&
          limit == null &&
          !includeUnpublished) {
        _productsCache[cacheKey] = products;
        _cacheTimestamps[cacheKey] = DateTime.now();
      }

      return products;
    } catch (e) {
      debugPrint(
          '⏱️ [PublicInventory] Products ERROR: ${sw.elapsedMilliseconds}ms - $e');
      if (rethrowErrors) rethrow;
      return [];
    }
  }

  /// Synchronous snapshot of the already-loaded category list.
  ///
  /// For paint-time derivations only — a breadcrumb trail, a label. A visitor
  /// reaching a product page has almost always been through the catalog, so
  /// the categories are already here; deriving the trail from this snapshot
  /// means the full breadcrumb paints in the first frame instead of morphing
  /// from a short crumb into the real one when the network answer lands.
  ///
  /// [PublicCategoryCacheSnapshot.isFresh] is explicit so the caller can
  /// paint the retained list immediately AND still run an origin
  /// revalidation when the cache has been invalidated. Availability decisions
  /// still require their route-owned origin checks. The shared storefront
  /// navigation may retain this as its last-known-good publication projection
  /// during SWR, but only after bootstrap established the origin snapshot; an
  /// absent snapshot must fail closed for category destinations.
  PublicCategoryCacheSnapshot? cachedCategoriesForTenant({
    required String tenantId,
  }) {
    final cacheKey = 'categories_$tenantId';
    final categories = _categoriesCache[cacheKey];
    if (categories == null) return null;
    return PublicCategoryCacheSnapshot(
      categories: List.unmodifiable(categories),
      isFresh: _isCacheValid(cacheKey),
    );
  }

  /// Get categories for specific tenant (public access)
  ///
  /// Parameters:
  /// - [tenantId]: The tenant ID (from subdomain detection)
  ///
  /// Returns list of categories or empty list on error
  Future<List<Category>> getCategoriesForTenant({
    required String tenantId,
    bool forceRefresh = false,
  }) async {
    final sw = Stopwatch()..start();
    final cacheKey = 'categories_$tenantId';
    final staleFallback = _categoriesCache[cacheKey];
    Future<List<Category>>? ownedFuture;
    try {
      if (forceRefresh) {
        _invalidateCategoryCacheKey(cacheKey);
      }

      // Check cache first
      if (_isCacheValid(cacheKey)) {
        _publicInventoryDebugLog(
            '⏱️ [PublicInventory] Categories from cache: ${sw.elapsedMilliseconds}ms');
        return _categoriesCache[cacheKey] ?? [];
      }

      // Avoid duplicate requests if multiple widgets trigger it on startup
      final inFlight = _categoriesInFlight[cacheKey];
      if (inFlight != null) {
        ownedFuture = inFlight;
        _publicInventoryDebugLog(
            '⏳ [PublicInventory] Categories already loading; awaiting in-flight request');
        return await inFlight;
      }

      final future = _fetchCategoriesForTenant(
        tenantId: tenantId,
        cacheKey: cacheKey,
        generation: _categoryCacheGenerations[cacheKey] ?? 0,
        sw: sw,
      );
      ownedFuture = future;
      _categoriesInFlight[cacheKey] = future;
      return await future;
    } catch (e) {
      debugPrint(
          '❌ PublicInventoryService: Error fetching categories: $e (${sw.elapsedMilliseconds}ms)');
      if (forceRefresh) rethrow;
      return staleFallback ?? const [];
    } finally {
      if (ownedFuture != null &&
          identical(_categoriesInFlight[cacheKey], ownedFuture)) {
        _categoriesInFlight.remove(cacheKey);
      }
    }
  }

  Future<List<Category>> _fetchCategoriesForTenant({
    required String tenantId,
    required String cacheKey,
    required int generation,
    required Stopwatch sw,
  }) async {
    final response = await _supabase
        .from('product_categories')
        // Only fetch what the public store needs (smaller payload = faster).
        .select(
            'id,tenant_id,name,full_path,parent_id,level,description,image_url,show_on_website,sort_order')
        .eq('tenant_id', tenantId)
        .eq('is_active', true)
        .order('sort_order', ascending: true)
        .order('name', ascending: true);

    _publicInventoryDebugLog(
        '⏱️ [PublicInventory] Categories query: ${sw.elapsedMilliseconds}ms');

    final categories = (response as List)
        .map(
            (json) => Category.fromJson(Map<String, dynamic>.from(json as Map)))
        .toList();

    _publicInventoryDebugLog(
        '✅ PublicInventoryService: Found ${categories.length} categories (${sw.elapsedMilliseconds}ms)');

    // Cache results
    if ((_categoryCacheGenerations[cacheKey] ?? 0) == generation) {
      _categoriesCache[cacheKey] = categories;
      _cacheTimestamps[cacheKey] = DateTime.now();
      notifyListeners();
    }

    return categories;
  }

  void _invalidateCategoryCacheKey(String cacheKey) {
    _categoryCacheGenerations[cacheKey] =
        (_categoryCacheGenerations[cacheKey] ?? 0) + 1;
    _categoriesCache.remove(cacheKey);
    _cacheTimestamps.remove(cacheKey);
    _categoriesInFlight.remove(cacheKey);
  }

  /// Get single product by ID (public access)
  ///
  /// Parameters:
  /// - [productId]: The product ID
  /// - [tenantId]: The tenant ID (for verification)
  ///
  /// Returns product or null if not found/error
  Future<Product?> getProductById({
    required String productId,
    required String tenantId,
    PublicProductVisibilityPolicy? policy,
    bool rethrowErrors = false,
  }) async {
    try {
      _publicInventoryDebugLog(
          '🔍 PublicInventoryService: Fetching product $productId for tenant $tenantId');

      final page = await getProductPageForTenant(
        tenantId: tenantId,
        productIds: [productId],
        policy: policy,
        onlyInStock: false,
        limit: 1,
      );

      if (page.products.isEmpty) {
        debugPrint('⚠️ PublicInventoryService: Product $productId not found');
        return null;
      }

      final product = page.products.first;
      _publicInventoryDebugLog(
          '✅ PublicInventoryService: Found product: ${product.name}');
      return product;
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error fetching product: $e');
      if (rethrowErrors) rethrow;
      return null;
    }
  }

  /// Get single product by SKU (public access)
  ///
  /// Parameters:
  /// - [sku]: The product SKU (case-insensitive)
  /// - [tenantId]: The tenant ID (for verification)
  ///
  /// Returns product or null if not found/error
  Future<Product?> getProductBySku({
    required String sku,
    required String tenantId,
    PublicProductVisibilityPolicy? policy,
    bool rethrowErrors = false,
  }) async {
    try {
      _publicInventoryDebugLog(
          '🔍 PublicInventoryService: Fetching product by SKU $sku for tenant $tenantId');

      final page = await getProductPageForTenant(
        tenantId: tenantId,
        sku: sku,
        policy: policy,
        onlyInStock: false,
        limit: 1,
      );

      if (page.products.isEmpty) {
        debugPrint(
            '⚠️ PublicInventoryService: Product with SKU $sku not found');
        return null;
      }

      final product = page.products.first;
      _publicInventoryDebugLog(
          '✅ PublicInventoryService: Found product by SKU: ${product.name}');
      return product;
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error fetching product by SKU: $e');
      if (rethrowErrors) rethrow;
      return null;
    }
  }

  /// Get featured products for specific tenant (public access)
  ///
  /// Parameters:
  /// - [tenantId]: The tenant ID (from subdomain detection)
  /// - [limit]: Max number of featured products (default: 10)
  ///
  /// Returns list of featured products or empty list on error
  Future<List<Product>> getFeaturedProductsForTenant({
    required String tenantId,
    int limit = 10,
    PublicProductVisibilityPolicy? policy,
  }) async {
    try {
      _publicInventoryDebugLog(
          '🔍 PublicInventoryService: Fetching featured products for tenant: $tenantId');

      final response = await _supabase.rpc(
        'get_public_featured_products',
        params: _cleanRpcParams({
          'p_tenant_id': tenantId,
          'p_limit': limit,
        }),
      );

      final rows = (response as List)
          .map((json) => Map<String, dynamic>.from(json as Map))
          .toList();
      final enrichedRows = await _enrichPublicProductRows(
        tenantId: tenantId,
        rows: rows,
      );
      final products = enrichedRows.map(Product.fromJson).toList();
      _cacheProductSnapshots(
        tenantId: tenantId,
        products: products,
      );

      _publicInventoryDebugLog(
          '✅ PublicInventoryService: Found ${products.length} featured products');
      return products;
    } catch (e) {
      debugPrint(
          '❌ PublicInventoryService: Error fetching featured products: $e');
      return [];
    }
  }

  /// The showcase (20261130230000): what can be bought on the site today,
  /// with a photo, one card per model, in [order]: `trending` («Lo más
  /// visto»: Chile's views, interest, sales and newness) or `newest` («Recién
  /// llegados»); with [categoryId], of that category and its children. The
  /// HTML store reads the same function (`BlockProductList`).
  Future<List<Product>> getShowcaseProductsForTenant({
    required String tenantId,
    String order = 'trending',
    String? categoryId,
    int limit = 16,
  }) async {
    try {
      final category = categoryId?.trim() ?? '';
      final response = await _supabase.rpc(
        'get_public_showcase_products_v1',
        params: _cleanRpcParams({
          'p_tenant_id': tenantId,
          'p_order': order == 'newest' ? 'newest' : 'trending',
          if (category.isNotEmpty) 'p_category_ids': [category],
          'p_limit': limit,
        }),
      );
      final rows = (response as List)
          .map((json) => Map<String, dynamic>.from(json as Map))
          .toList();
      final enrichedRows = await _enrichPublicProductRows(
        tenantId: tenantId,
        rows: rows,
      );
      final products = enrichedRows.map(Product.fromJson).toList();
      _cacheProductSnapshots(tenantId: tenantId, products: products);
      return products;
    } catch (e) {
      debugPrint(
          '❌ PublicInventoryService: Error fetching showcase products: $e');
      return [];
    }
  }

  /// What the products of [categoryIds] say they fit, by product
  /// (`get_public_product_size_fits_v1`, 2026-12-31), for the products block
  /// chosen by size; the HTML store reads the same function. Empty when it
  /// cannot be read: the block then lists its category as any other.
  Future<Map<String, WebsiteProductSizes>> getProductSizesForTenant({
    required String tenantId,
    required List<String> categoryIds,
  }) async {
    try {
      final rows = await _supabase.rpc(
        'get_public_product_size_fits_v1',
        params: {'p_tenant_id': tenantId, 'p_category_ids': categoryIds},
      );
      return WebsiteProductSizes.byProduct(rows as List);
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error fetching sizes: $e');
      return const {};
    }
  }

  /// Get product count for specific tenant
  ///
  /// Useful for pagination
  Future<int> getProductCountForTenant({
    required String tenantId,
    String? categoryId,
    String? searchQuery,
    PublicProductVisibilityPolicy? policy,
  }) async {
    try {
      final page = await getProductPageForTenant(
        tenantId: tenantId,
        categoryIds:
            categoryId == null || categoryId.isEmpty ? null : [categoryId],
        searchQuery: searchQuery,
        policy: policy,
        limit: 1,
      );
      final count = page.totalCount;

      _publicInventoryDebugLog(
          '📊 PublicInventoryService: Product count = $count');
      return count;
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error counting products: $e');
      return 0;
    }
  }

  /// Clear cache for specific tenant
  ///
  /// Call this when products/categories are updated
  void markCacheStale({String? tenantId}) {
    _productPageGeneration++;
    _productPagesInFlight.clear();
    _productSnapshots.markOriginStale(tenantId: tenantId);

    if (tenantId != null) {
      _cacheTimestamps.remove('products_$tenantId');
      _cacheTimestamps.remove('categories_$tenantId');
    } else {
      _cacheTimestamps.clear();
    }

    // Consumers revalidate in the background while retaining their current
    // visual state. This is the normal SWR invalidation path.
    notifyListeners();
  }

  /// Destructively clears retained values. Reserve this for tenant changes or
  /// explicit editor resets; ordinary freshness pulses use [markCacheStale].
  void clearProductCache({String? tenantId}) {
    _productPageGeneration++;
    _productPagesInFlight.clear();
    if (tenantId != null) {
      _productsCache.remove('products_$tenantId');
      _productSnapshots.clear(tenantId: tenantId);
      _cacheTimestamps.remove('products_$tenantId');
      _publicInventoryDebugLog(
          '🗑️ PublicInventoryService: Cleared product cache for tenant $tenantId');
    } else {
      _productsCache.clear();
      _productSnapshots.clear();
      _cacheTimestamps
          .removeWhere((cacheKey, _) => cacheKey.startsWith('products_'));
      _publicInventoryDebugLog(
          '🗑️ PublicInventoryService: Cleared all product caches');
    }
    notifyListeners();
  }

  /// Destructively clears retained values. Reserve this for tenant changes or
  /// explicit editor resets; ordinary freshness pulses use [markCacheStale].
  void clearCache({String? tenantId}) {
    _productPageGeneration++;
    _productPagesInFlight.clear();
    if (tenantId != null) {
      _productsCache.remove('products_$tenantId');
      _productSnapshots.clear(tenantId: tenantId);
      _cacheTimestamps.remove('products_$tenantId');
      _invalidateCategoryCacheKey('categories_$tenantId');
      _publicInventoryDebugLog(
          '🗑️ PublicInventoryService: Cleared cache for tenant $tenantId');
    } else {
      _productsCache.clear();
      _productSnapshots.clear();
      final categoryKeys = <String>{
        ..._categoriesCache.keys,
        ..._categoriesInFlight.keys,
        ..._categoryCacheGenerations.keys,
      };
      for (final cacheKey in categoryKeys) {
        _categoryCacheGenerations[cacheKey] =
            (_categoryCacheGenerations[cacheKey] ?? 0) + 1;
      }
      _categoriesCache.clear();
      _categoriesInFlight.clear();
      _cacheTimestamps.clear();
      _publicInventoryDebugLog('🗑️ PublicInventoryService: Cleared all cache');
    }
    notifyListeners();
  }

  /// Refresh products for specific tenant
  ///
  /// Forces a cache refresh
  Future<List<Product>> refreshProductsForTenant({
    required String tenantId,
  }) async {
    clearProductCache(tenantId: tenantId);
    return getProductsForTenant(tenantId: tenantId);
  }

  /// Refresh categories for specific tenant
  ///
  /// Forces a cache refresh
  Future<List<Category>> refreshCategoriesForTenant({
    required String tenantId,
  }) async {
    // Explicit refresh is still SWR: retain the last authoritative projection
    // until its replacement arrives so header/footer category navigation never
    // vanishes between an editor save and the origin response. A pre-save
    // request is detached by generation: it may finish, but cannot publish
    // over the post-save answer or be reused as that answer.
    final cacheKey = 'categories_$tenantId';
    _categoryCacheGenerations[cacheKey] =
        (_categoryCacheGenerations[cacheKey] ?? 0) + 1;
    _categoriesInFlight.remove(cacheKey);
    _cacheTimestamps.remove(cacheKey);
    return getCategoriesForTenant(tenantId: tenantId);
  }

  /// Search products using fuzzy matching (RPC) for live preview
  ///
  /// Uses server-side pg_trgm for typo tolerance
  Future<List<Product>> searchProductsFuzzy({
    required String tenantId,
    required String searchTerm,
    int limit = 10,
    PublicProductVisibilityPolicy? policy,
  }) async {
    if (searchTerm.trim().isEmpty) return [];

    try {
      _publicInventoryDebugLog(
          '🔍 PublicInventoryService: Fuzzy search for "$searchTerm"');

      final response = await _supabase.rpc(
        'search_public_products',
        params: _cleanRpcParams({
          'p_search_term': searchTerm,
          'p_tenant_id': tenantId,
          'p_limit': limit,
        }),
      );

      final rows = (response as List)
          .map((json) => Map<String, dynamic>.from(json as Map))
          .toList();
      final enrichedRows = await _enrichPublicProductRows(
        tenantId: tenantId,
        rows: rows,
      );
      final products = enrichedRows.map(Product.fromJson).toList();
      final visibleProducts = policy == null
          ? products
          : products.where(policy.allowsProduct).toList();
      _cacheProductSnapshots(
        tenantId: tenantId,
        products: visibleProducts,
      );

      _publicInventoryDebugLog(
          '✅ PublicInventoryService: Found ${visibleProducts.length} matches for "$searchTerm"');
      return visibleProducts;
    } catch (e) {
      debugPrint('❌ PublicInventoryService: Error in fuzzy search: $e');
      // Fallback to the visibility-filtered storefront query if the public RPC
      // is not deployed yet.
      return getProductsForTenant(
        tenantId: tenantId,
        searchQuery: searchTerm,
        policy: policy,
        limit: limit,
      );
    }
  }
}
