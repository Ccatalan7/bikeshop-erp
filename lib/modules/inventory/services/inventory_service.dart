import 'dart:async';
import 'package:flutter/foundation.dart';
import '../utils/product_row_search.dart';
import '../../../shared/utils/row_search.dart';
import '../../../shared/models/stock_adjustment_origin.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/models/product.dart' show PurchaseTreatment;
import '../models/catalog_page.dart';
import '../models/inventory_models.dart';
import '../utils/product_set_inventory_projection.dart';
import '../models/product_removal.dart';
import '../models/product_spec_member_profile.dart';
import '../models/stock_adjustment.dart';
import 'product_merge_service.dart';
import 'product_set_conversion_service.dart';
import 'service_prices_service.dart';

enum InventoryExternalStockFilter {
  any(0),
  inStock(1),
  lowStock(2),
  outOfStock(3);

  const InventoryExternalStockFilter(this.productListIndex);

  final int productListIndex;
}

typedef _FullCatalog = ({
  List<Product> rows,
  Map<String, int> quantities,
});

class InventoryService extends ChangeNotifier {
  static final RegExp _aliExpressSkuPattern =
      RegExp(r'^AE(\d+)$', caseSensitive: false);

  final DatabaseService _db;
  final TenantService _tenantService;
  final TenantTableChanges _tableChanges;
  final _catalogWatches = <StreamController<String>>{};
  final _catalogScope = AuthorityCacheScope();
  late final _listLoad = AuthorityScopedLoad<_FullCatalog>(_catalogScope);

  // ============================================================
  // CACHING - Avoid refetching on every page navigation
  // ============================================================
  List<Product>? _cachedProducts;
  DateTime? _productsCacheTime;
  List<Product>? _cachedListProducts;
  DateTime? _listProductsCacheTime;
  static const Duration _cacheMaxAge = Duration(minutes: 5);
  bool _isLoadingProducts = false;
  Map<String, int> _cachedListQuantities = const {};
  Map<String, int> get cachedListQuantities => _cachedListQuantities;

  // Public getters for cached data (instant access)
  List<Product> get cachedProducts => _cachedProducts ?? [];
  bool get hasProductsCache => _cachedProducts != null;
  List<Product> get cachedListProducts => _cachedListProducts ?? [];
  bool get hasListProductsCache => _cachedListProducts != null;

  // ============================================================
  // PRODUCT LIST PAGE STATE - Preserve across navigation
  // ============================================================
  bool _pendingStateRestore = false; // Only true when returning from edit
  DateTime? _lastListStateSavedAt;
  // Grace window: short enough that navigating to another module resets state,
  // but long enough to survive router rebuilds during within-module navigation
  static const Duration _listStateGraceWindow = Duration(seconds: 30);
  String? savedSearchTerm;
  int savedCurrentPage = 1;
  double savedScrollOffset = 0;
  String? savedCategoryId;
  String? savedSupplierId;
  String? savedBrandId;
  bool savedMissingProfile = false;
  List<String>? savedMatchedIds;
  Set<String> savedSelectedIds = const {};
  bool savedCards = false;
  int? savedCatalogScopeIndex;
  int savedStockFilterIndex = 0; // Store index for StockFilter enum
  bool savedFilterWebPublished = false;
  bool savedFilterGoogleMerchant = false;
  bool savedShowInactive = false;
  int savedSortOptionIndex = 2; // Default: nameAsc (index 2)

  /// Returns true if we should restore state (returning from edit)
  bool get shouldRestoreState => _pendingStateRestore;
  bool get hasRecentSavedState {
    if (_pendingStateRestore) return true;
    if (_lastListStateSavedAt == null) return false;
    // Grace window to survive router/workspace rebuilds during navigation
    return DateTime.now().difference(_lastListStateSavedAt!) <
        _listStateGraceWindow;
  }

  // ============================================================
  // EXTERNAL EVENTS (e.g., from AI Assistant)
  // ============================================================
  final _externalSearchController = StreamController<String>.broadcast();
  Stream<String> get externalSearchStream => _externalSearchController.stream;

  /// Exact product IDs from a complete server-projected assistant result.
  /// Null means the server reported more rows than its bounded projection and
  /// the product list must apply the visible query locally instead.
  List<String>? aiMatchedProductIds;
  int? aiStockFilterIndex;

  void applyExternalSearch(
    String term, {
    List<String>? matchedProductIds,
    required InventoryExternalStockFilter stockFilter,
  }) {
    aiMatchedProductIds = matchedProductIds == null
        ? null
        : List<String>.unmodifiable(matchedProductIds);
    aiStockFilterIndex = stockFilter.productListIndex;
    saveListState(
      searchTerm: term,
      stockFilterIndex: stockFilter.productListIndex,
      matchedIds: aiMatchedProductIds,
    );
    _externalSearchController.add(term);
  }

  @override
  void dispose() {
    ProductMergeService.changes.removeListener(invalidateProductsCache);
    ProductSetConversionService.changes.removeListener(invalidateProductsCache);
    ServicePricesService.changes.removeListener(invalidateProductsCache);
    _externalSearchController.close();
    _listLoad.detach();
    for (final watch in _catalogWatches.toList()) {
      unawaited(watch.close());
    }
    super.dispose();
  }

  void saveListState({
    String? searchTerm,
    int? currentPage,
    double? scrollOffset,
    String? categoryId,
    String? supplierId,
    String? brandId,
    bool missingProfile = false,
    List<String>? matchedIds,
    Set<String> selectedIds = const {},
    bool cards = false,
    int? catalogScopeIndex,
    int? stockFilterIndex,
    bool? filterWebPublished,
    bool? filterGoogleMerchant,
    bool? showInactive,
    int? sortOptionIndex,
  }) {
    _pendingStateRestore = true; // Mark that we should restore on next visit
    _lastListStateSavedAt = DateTime.now();
    savedSearchTerm = searchTerm;
    savedCurrentPage = currentPage ?? 1;
    savedScrollOffset = scrollOffset ?? 0;
    savedCategoryId = categoryId;
    savedSupplierId = supplierId;
    savedBrandId = brandId;
    savedMissingProfile = missingProfile;
    savedMatchedIds = matchedIds == null ? null : List.unmodifiable(matchedIds);
    savedSelectedIds = Set.unmodifiable(selectedIds);
    savedCards = cards;
    savedCatalogScopeIndex = catalogScopeIndex;
    savedStockFilterIndex = stockFilterIndex ?? 0;
    savedFilterWebPublished = filterWebPublished ?? false;
    savedFilterGoogleMerchant = filterGoogleMerchant ?? false;
    savedShowInactive = showInactive ?? false;
    savedSortOptionIndex = sortOptionIndex ?? 2;
  }

  /// Call after restoring state to prevent restoring on subsequent visits
  void markStateRestored() {
    _pendingStateRestore = false;
    // Don't update _lastListStateSavedAt - let the grace window expire naturally
    // so navigating to another module for 30+ seconds will clear state
  }

  void clearListState() {
    _pendingStateRestore = false;
    _lastListStateSavedAt = null;
    savedSearchTerm = null;
    savedCurrentPage = 1;
    savedScrollOffset = 0;
    savedCategoryId = null;
    savedSupplierId = null;
    savedBrandId = null;
    savedMissingProfile = false;
    savedMatchedIds = null;
    savedSelectedIds = const {};
    savedCards = false;
    savedCatalogScopeIndex = null;
    savedStockFilterIndex = 0;
    savedFilterWebPublished = false;
    savedFilterGoogleMerchant = false;
    savedShowInactive = false;
    savedSortOptionIndex = 2;
    aiMatchedProductIds = null;
    aiStockFilterIndex = null;
  }

  bool _isCacheValid(DateTime? cacheTime) {
    if (cacheTime == null) return false;
    return DateTime.now().difference(cacheTime) < _cacheMaxAge;
  }

  void invalidateProductsCache() {
    _cachedProducts = null;
    _productsCacheTime = null;
    _listLoad.detach();
    _cachedListProducts = null;
    _cachedListQuantities = const {};
    _listProductsCacheTime = null;
  }

  void _updateCachedProductStock(String productId, int stockAfter) {
    void updateCache(List<Product>? cache) {
      if (cache == null) return;
      final index = cache.indexWhere((product) => product.id == productId);
      if (index < 0) return;
      cache[index] = cache[index].copyWith(
        inventoryQty: stockAfter,
        updatedAt: DateTime.now(),
      );
    }

    updateCache(_cachedProducts);
    updateCache(_cachedListProducts);
  }

  void _updateCachedProductImageFingerprint(
    String productId,
    Map<String, dynamic>? imageFingerprint,
  ) {
    void updateCache(List<Product>? cache) {
      if (cache == null) return;
      final index = cache.indexWhere((product) => product.id == productId);
      if (index < 0) return;
      cache[index] = cache[index].copyWith(
        imageFingerprint: imageFingerprint,
        imageFingerprintHasValue: true,
      );
    }

    updateCache(_cachedProducts);
    updateCache(_cachedListProducts);
  }

  Future<void> storeProductImageFingerprint({
    required String productId,
    required Map<String, dynamic> imageFingerprint,
  }) async {
    try {
      await _db.update(
        'products',
        productId,
        {'image_fingerprint': imageFingerprint},
        applyTimestamps: false,
      );
      _updateCachedProductImageFingerprint(productId, imageFingerprint);
    } catch (e) {
      if (kDebugMode) {
        print('Error storing product image fingerprint: $e');
      }
    }
  }

  InventoryService(this._db, this._tenantService,
      {TenantTableChanges? tableChanges})
      : _tableChanges = tableChanges ?? TenantTableChanges.instance {
    // «Unir» y «Convertir en juego» cambian el stock, el costo y el estado
    // de varias fichas en un comando que no pasa por este servicio: la
    // copia de la lista deja de servir en ese momento (2026-12-12: el TX50
    // seguía con 4 unidades y su juego en 0 después de unirlos).
    ProductMergeService.changes.addListener(invalidateProductsCache);
    ProductSetConversionService.changes.addListener(invalidateProductsCache);
    // Lo mismo los precios que se aprueban juntos.
    ServicePricesService.changes.addListener(invalidateProductsCache);
  }

  // Product operations
  Future<List<Product>> getProducts({
    String? searchTerm,
    String? categoryId,
    bool? lowStockOnly,
    bool forceRefresh = false,
  }) async {
    try {
      // Check if this is a filtered query
      final isFilteredQuery = (searchTerm != null && searchTerm.isNotEmpty) ||
          categoryId != null ||
          lowStockOnly == true;

      // Return cached data if valid and not a filtered query
      if (!forceRefresh &&
          !isFilteredQuery &&
          _isCacheValid(_productsCacheTime) &&
          _cachedProducts != null) {
        debugPrint(
            '📦 [InventoryService] Using cached products (${_cachedProducts!.length} items)');
        return _cachedProducts!;
      }

      // Prevent concurrent fetches
      if (_isLoadingProducts && !isFilteredQuery) {
        debugPrint('⏳ [InventoryService] Already loading products, waiting...');
        while (_isLoadingProducts) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        if (_cachedProducts != null && !isFilteredQuery) {
          return _cachedProducts!;
        }
      }

      if (!isFilteredQuery) _isLoadingProducts = true;

      List<Map<String, dynamic>> data;

      if (searchTerm != null && searchTerm.isNotEmpty) {
        var products = await searchProductPreviews(searchTerm, limit: 200);
        if (categoryId != null) {
          products = products.where((p) => p.categoryId == categoryId).toList();
        }
        if (lowStockOnly == true) {
          products = products.where((p) => p.isLowStock).toList();
        }
        return products..sort((a, b) => a.name.compareTo(b.name));
      } else {
        // Select with JOIN to get category name - fetch ALL products with pagination
        data = await _db.select('products', fetchAll: true);
      }

      List<Product> products = await _hydrateSetAvailability(
        data.map((json) => Product.fromJson(json)).toList(),
      );

      // Apply filters
      if (categoryId != null) {
        products = products.where((p) => p.categoryId == categoryId).toList();
      }

      if (lowStockOnly == true) {
        products = products.where((p) => p.isLowStock).toList();
      }

      final sortedProducts = products..sort((a, b) => a.name.compareTo(b.name));

      // Cache only unfiltered results
      if (!isFilteredQuery) {
        _cachedProducts = sortedProducts;
        _productsCacheTime = DateTime.now();
        if (!kReleaseMode) {
          debugPrint(
              '✅ [InventoryService] Cached ${sortedProducts.length} products');
        }
        _isLoadingProducts = false;
      }

      return sortedProducts;
    } catch (e) {
      _isLoadingProducts = false;
      if (!kReleaseMode) {
        debugPrint('Error fetching products: $e');
      }
      rethrow;
    }
  }

  Future<List<Product>> searchProductPreviews(
    String searchTerm, {
    int limit = 50,
  }) async {
    final trimmed = searchTerm.trim();
    if (trimmed.isEmpty) {
      final products = await getProductsForList();
      return products.take(limit).toList(growable: false);
    }

    final search = RowSearch.terms(productSearchTerms(trimmed));
    if (search.isEmpty) return const [];

    final cachedSource = _isCacheValid(_productsCacheTime)
        ? _cachedProducts
        : _isCacheValid(_listProductsCacheTime)
            ? _cachedListProducts
            : null;
    if (cachedSource != null && cachedSource.isNotEmpty) {
      return _filterProducts(cachedSource, search, limit);
    }

    try {
      final rows = await _db.searchRows(
        'products',
        search,
        orderBy: 'name',
        limit: limit,
        selectColumns: Product.listPreviewSelect,
      );
      return await _hydrateSetAvailability(
        rows.map((json) => Product.fromJson(json)).toList(),
      )
        ..sort((a, b) => a.name.compareTo(b.name));
    } catch (e) {
      if (!kReleaseMode) {
        debugPrint('⚠️ [InventoryService] Product preview search failed: $e');
      }
    }

    // The database did not answer: still preview-width, but filtered here.
    final products = await getProductsForList();
    return _filterProducts(products, search, limit);
  }

  /// The RPC resolves its own workshop. A response may arrive after the
  /// operator changed, even for a request that only asked for identifiers.
  Future<ErpAuthorityScopeKey> _catalogAuthority() async {
    final user = _tenantService.currentAuthUserId;
    final tenant = await _tenantService.getTenantId();
    if (user != _tenantService.currentAuthUserId) {
      throw const AuthorityScopeChangedException();
    }
    final resolution = _catalogScope.resolve(userId: user, tenantId: tenant);
    if (resolution.didChange) invalidateProductsCache();
    final scope = _catalogScope.key;
    if (!resolution.isAccepted || scope == null) {
      throw const AuthorityScopeChangedException();
    }
    return scope;
  }

  Future<Map<String, dynamic>> _catalogResponse(
      Map<String, dynamic> query) async {
    final scope = await _catalogAuthority();
    final raw =
        await _db.rpc('inventory_catalog_page_v1', params: {'p_query': query});
    if (scope != await _catalogAuthority()) {
      throw const AuthorityScopeChangedException();
    }
    final response = _rpcJsonMap(raw);
    if (response['tenant_id'] != scope.tenantId) {
      throw const AuthorityScopeChangedException();
    }
    for (final key in const ['rows', 'components']) {
      final rows = response[key] as List?;
      if (rows != null &&
          rows.any((row) => row['tenant_id'] != scope.tenantId)) {
        throw const AuthorityScopeChangedException();
      }
    }
    return response;
  }

  Future<CatalogPage> getCatalogPage(CatalogQuery query,
          {required int page}) async =>
      CatalogPage.fromJson(await _catalogResponse(query.toJson(page: page)));

  Future<Set<String>> getCatalogIds(CatalogQuery query) async {
    final response = await _catalogResponse(query.toJson(idsOnly: true));
    return Set<String>.from(response['ids'] as List);
  }

  /// Full filtered scopes for bulk edit or for an older database. The
  /// ordinary page request already includes the counts and matching rows.
  Future<Set<String>> getCatalogMappedServices() async {
    final scope = await _catalogAuthority();
    final rows = await _db.select(
      'service_product_profile_mappings',
      selectColumns: 'tenant_id,product_id,status',
      where: 'tenant_id=${scope.tenantId}',
      orderBy: 'product_id',
      fetchAll: true,
    );
    if (scope != await _catalogAuthority() ||
        rows.any((row) => row['tenant_id'] != scope.tenantId)) {
      throw const AuthorityScopeChangedException();
    }
    return {
      for (final row in rows)
        if (row['status'] == 'active') row['product_id'] as String,
    };
  }

  /// The scanner searches all records, including hidden set components.
  Future<Product?> findCatalogBarcode(String barcode) async {
    if (barcode.trim().isEmpty) return null;
    try {
      final response =
          await _catalogResponse({'barcode': barcode, 'page_size': 1});
      final rows = response['rows'] as List;
      return rows.isEmpty ? null : Product.fromJson(_rpcJsonMap(rows.single));
    } on AuthorityScopeChangedException {
      rethrow;
    } catch (_) {
      final code = barcode.toLowerCase();
      for (final product in await getProductsForList(forceRefresh: true)) {
        if (product.sku.toLowerCase() == code ||
            product.barcode?.toLowerCase() == code) {
          return product;
        }
      }
      return null;
    }
  }

  static const catalogTables = <String>{
    'products',
    'product_set_components',
    'product_categories',
    'product_brands',
    'service_product_profile_mappings',
  };

  /// Re-query the active page, not the changed row. An edit outside the page
  /// can change its membership, its order or the total shown in the header.
  Stream<String> watchCatalog() {
    final subscriptions = <TenantTableChangeSubscription>[];
    late final StreamController<String> controller;
    bool active() => controller.hasListener && !controller.isClosed;
    Future<void> listen() async {
      try {
        final scope = await _catalogAuthority();
        for (final table in catalogTables) {
          if (!active()) return;
          void changed() {
            if (!active() ||
                scope != _catalogScope.key ||
                scope.userId != _tenantService.currentAuthUserId) {
              return;
            }
            invalidateProductsCache();
            controller.add(table);
          }

          final subscription = await _tableChanges.listen(
            client: _db.supabase,
            tenantId: scope.tenantId,
            table: table,
            readRows: false,
            onChange: (_) => changed(),
            onReload: changed,
          );
          if (!active()) {
            await subscription.unsubscribe();
            return;
          }
          subscriptions.add(subscription);
        }
      } catch (error) {
        if (active() && kDebugMode) debugPrint('Catalog watch: $error');
      }
    }

    controller = StreamController<String>(
      onListen: () {
        _catalogWatches.add(controller);
        unawaited(listen());
      },
      onCancel: () async {
        _catalogWatches.remove(controller);
        await Future.wait(subscriptions.map((s) => s.unsubscribe()));
      },
    );
    return controller.stream;
  }

  /// Only explicit whole-catalog actions and the compatibility path use this
  /// cache. Never publish a single page as a complete catalog.
  Future<List<Product>> getProductsForList({
    bool forceRefresh = false,
  }) async {
    await _catalogAuthority();
    if (!forceRefresh &&
        _isCacheValid(_listProductsCacheTime) &&
        _cachedListProducts != null) {
      return _cachedListProducts!;
    }
    final catalog = await _listLoad.run(
      load: _readFullCatalog,
      publish: (result, _) {
        _cachedListProducts = result.rows;
        _cachedListQuantities = result.quantities;
        _listProductsCacheTime = DateTime.now();
      },
    );
    return catalog.rows;
  }

  Future<_FullCatalog> _readFullCatalog(AuthorityCacheLease lease) async {
    final data = await _db.select(
      'products',
      selectColumns: Product.listPreviewSelect,
      where: 'tenant_id=${lease.scope.tenantId}',
      orderBy: 'id',
      fetchAll: true,
    );
    if (data.any((row) => row['tenant_id'] != lease.scope.tenantId)) {
      throw const AuthorityScopeChangedException();
    }
    final rows = data.map(Product.fromJson).toList();
    final children = <String, List<Product>>{};
    for (final row in rows) {
      if (row.isSetComponent) {
        (children[row.parentSetId!] ??= []).add(row);
      }
    }
    final quantities = children.isEmpty
        ? const <String, int>{}
        : await _componentQuantities(lease.scope.tenantId);
    if (lease.scope != await _catalogAuthority()) {
      throw const AuthorityScopeChangedException();
    }
    for (var i = 0; i < rows.length; i++) {
      final parent = rows[i];
      if (!parent.isSet) continue;
      final projection = projectProductSetAvailability(
        setProduct: parent,
        allProducts: children[parent.id] ?? const [],
        quantityInSetByComponentId: quantities,
      );
      rows[i] =
          parent.copyWith(fullSetsAvailable: projection.completeSetsAvailable);
    }
    rows.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id!.compareTo(b.id!);
    });
    return (rows: rows, quantities: Map<String, int>.unmodifiable(quantities));
  }

  Future<Product?> getProductById(String id) async {
    try {
      final data = await _db.selectById('products', id);
      if (data == null) return null;
      final hydrated = await _hydrateSetAvailability([Product.fromJson(data)]);
      return hydrated.single;
    } catch (e) {
      if (kDebugMode) print('Error fetching product: $e');
      rethrow;
    }
  }

  Future<List<Product>> _hydrateSetAvailability(
    List<Product> products,
  ) async {
    return Future.wait(products.map((product) async {
      if (!product.isSet || product.id == null) return product;
      try {
        final composition = await getProductSetComposition(product.id!);
        return product.copyWith(
          fullSetsAvailable: composition.fullSetsAvailable,
        );
      } catch (error) {
        if (!kReleaseMode) {
          debugPrint(
            'No se pudo proyectar disponibilidad del juego ${product.id}: $error',
          );
        }
        return product;
      }
    }));
  }

  /// A set's components, read by `parent_set_id` instead of loading the whole
  /// catalog.
  Future<List<Product>> getSetComponents(String setId) async {
    try {
      final data = await _db.select('products', where: 'parent_set_id=$setId');
      return data.map((json) => Product.fromJson(json)).toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching set components: $e');
      rethrow;
    }
  }

  Future<Product?> getProductBySku(String sku) async {
    try {
      final data = await _db.select('products', where: 'sku=$sku');
      return data.isNotEmpty ? Product.fromJson(data.first) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching product by SKU: $e');
      rethrow;
    }
  }

  bool isAliExpressSupplierName(String? supplierName) {
    final normalized = supplierName?.trim().toLowerCase() ?? '';
    return normalized.contains('aliexpress');
  }

  Future<String> getNextAliExpressSku({
    String? supplierId,
    String? supplierName,
    bool forceRefresh = true,
  }) async {
    if (!isAliExpressSupplierName(supplierName)) {
      throw Exception('El proveedor seleccionado no usa la secuencia AE');
    }

    final products = await getProducts(forceRefresh: forceRefresh);
    var maxSequence = 0;

    void collectSequence(Product product) {
      final match = _aliExpressSkuPattern.firstMatch(product.sku.trim());
      if (match == null) return;

      final sequence = int.tryParse(match.group(1) ?? '0') ?? 0;
      if (sequence > maxSequence) {
        maxSequence = sequence;
      }
    }

    for (final product in products) {
      final matchesSupplier = supplierId != null &&
          supplierId.isNotEmpty &&
          product.supplierId == supplierId;
      final matchesAliExpressName =
          isAliExpressSupplierName(product.supplierName);

      if (matchesSupplier || matchesAliExpressName) {
        collectSequence(product);
      }
    }

    if (maxSequence == 0) {
      for (final product in products) {
        collectSequence(product);
      }
    }

    return 'AE${(maxSequence + 1).toString().padLeft(4, '0')}';
  }

  /// Reserves the canonical AE namespace in the database. Every creation
  /// surface must reserve immediately before insert; previewing the next SKU
  /// alone is intentionally not an allocation.
  Future<List<String>> reserveAliExpressSkus({
    required int count,
    required String operationKey,
    required String supplierId,
    required String supplierName,
  }) async {
    final response = await _db.rpc(
      'reserve_aliexpress_skus',
      params: {
        'p_count': count,
        'p_operation_key': operationKey.trim(),
        'p_supplier_id': supplierId.trim(),
        'p_supplier_name': supplierName.trim(),
      },
    );
    if (response is! Map) {
      throw const FormatException(
          'La reserva AE devolvió una respuesta inválida.');
    }
    final rawSkus = response['skus'];
    if (rawSkus is! List) {
      throw const FormatException('La reserva AE no devolvió SKUs.');
    }
    final skus = rawSkus
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (skus.length != count) {
      throw const FormatException('La cantidad reservada de SKUs no coincide.');
    }
    return skus;
  }

  Future<Product> createProduct(Product product) async {
    try {
      // Check if SKU already exists
      final existingProduct = await getProductBySku(product.sku);
      if (existingProduct != null) {
        throw Exception('Ya existe un producto con este SKU');
      }

      // Add tenant_id to product data
      final productData = _tenantService.addTenantId(product.toJson());

      final data = await _db.insert('products', productData);

      invalidateProductsCache();
      notifyListeners();
      return Product.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating product: $e');
      rethrow;
    }
  }

  Future<Product> updateProduct(Product product) async {
    try {
      // Check if SKU already exists (excluding current product)
      final existingProducts =
          await _db.select('products', where: 'sku=${product.sku}');
      final duplicates = existingProducts
          .where((p) => p['id']?.toString() != product.id)
          .toList();
      if (duplicates.isNotEmpty) {
        throw Exception('Ya existe otro producto con este SKU');
      }

      final updatedProduct = product.copyWith(updatedAt: DateTime.now());
      if (product.id == null) {
        throw Exception('ID de producto inválido');
      }

      final productData = updatedProduct.toJson(includeNulls: true);

      // Stock must change only through explicit stock-adjustment workflows.
      productData.remove('inventory_qty');
      productData.remove('stock_quantity');

      final data = await _db.update('products', product.id!, productData);
      invalidateProductsCache();
      notifyListeners();
      return Product.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error updating product: $e');
      rethrow;
    }
  }

  Future<ProductSetAggregateSaveResult> saveProductSetAggregate({
    required Map<String, dynamic> parent,
    required List<Map<String, dynamic>> components,
    required String operationKey,
    Map<String, dynamic>? specCommand,
  }) async =>
      (await saveProductSetAggregateWithContext(
              parent: parent,
              components: components,
              operationKey: operationKey,
              specCommand: specCommand))
          .aggregate;

  Future<
      ({
        ProductSetAggregateSaveResult aggregate,
        Map<String, dynamic>? editorContext
      })> saveProductSetAggregateWithContext({
    required Map<String, dynamic> parent,
    required List<Map<String, dynamic>> components,
    required String operationKey,
    Map<String, dynamic>? specCommand,
  }) async {
    final cleanOperationKey = operationKey.trim();
    if (cleanOperationKey.isEmpty) {
      throw ArgumentError.value(
        operationKey,
        'operationKey',
        'No puede estar vacío.',
      );
    }
    if (components.isEmpty) {
      throw ArgumentError.value(
        components,
        'components',
        'Un juego debe tener al menos un componente.',
      );
    }

    final response = await _db.rpc(
      specCommand == null
          ? 'save_product_set_aggregate'
          : _productSpecSaveRpc(specCommand),
      params: specCommand == null
          ? {
              'p_parent': parent,
              'p_components': components,
              'p_operation_key': cleanOperationKey,
            }
          : {
              ...specCommand,
              'p_product': parent,
              'p_components': components,
              'p_operation_key': cleanOperationKey,
            },
    );
    final receipt = _rpcJsonMap(response);
    final editorContext = decodeProductSpecSavedEditorContext(receipt,
        withMembers: specCommand?.containsKey('p_member_profiles') == true);
    final result = ProductSetAggregateSaveResult.fromJson(
      specCommand == null
          ? receipt
          : Map<String, dynamic>.from(receipt['set'] as Map),
    );
    invalidateProductsCache();
    notifyListeners();
    return (aggregate: result, editorContext: editorContext);
  }

  Future<Product> saveProductWithSpecs({
    required Product product,
    required Map<String, dynamic> specCommand,
    required String operationKey,
  }) async =>
      (await saveProductWithSpecsAndContext(
              product: product,
              specCommand: specCommand,
              operationKey: operationKey))
          .product;

  Future<({Product product, Map<String, dynamic>? editorContext})>
      saveProductWithSpecsAndContext({
    required Product product,
    required Map<String, dynamic> specCommand,
    required String operationKey,
  }) async {
    final payload = product.toJson(includeNulls: true)
      ..remove('inventory_qty')
      ..remove('stock_quantity')
      ..remove('created_at')
      ..remove('updated_at')
      ..remove('tenant_id');
    final result =
        _rpcJsonMap(await _db.rpc(_productSpecSaveRpc(specCommand), params: {
      ...specCommand,
      'p_product': payload,
      'p_operation_key': operationKey,
    }));
    final editorContext = decodeProductSpecSavedEditorContext(result,
        withMembers: specCommand.containsKey('p_member_profiles'));
    invalidateProductsCache();
    notifyListeners();
    return (
      product:
          Product.fromJson(Map<String, dynamic>.from(result['product'] as Map)),
      editorContext: editorContext,
    );
  }

  // Both standalone products and stock sets use the same aggregate protocol.
  // Absence is an old client preserving profiles; an explicit command is v2.
  static String _productSpecSaveRpc(Map<String, dynamic> command) =>
      command.containsKey('p_member_profiles')
          ? 'save_product_with_specs_v2'
          : 'save_product_with_specs_v1';

  Future<ProductSetCompositionSnapshot> getProductSetComposition(
    String setProductId,
  ) async {
    final normalizedId = setProductId.trim();
    if (normalizedId.isEmpty) {
      throw ArgumentError.value(
        setProductId,
        'setProductId',
        'No puede estar vacío.',
      );
    }
    final response = await _db.rpc(
      'get_product_set_composition',
      params: {'p_set_product_id': normalizedId},
    );
    return ProductSetCompositionSnapshot.fromJson(_rpcJsonMap(response));
  }

  Future<Map<String, int>> _componentQuantities(String tenant) async {
    final rows = await _db.select(
      'product_set_components',
      selectColumns: 'tenant_id,component_product_id,quantity_in_set',
      where: 'tenant_id=$tenant',
      orderBy: 'component_product_id',
      fetchAll: true,
    );
    final quantities = <String, int>{};
    for (final row in rows) {
      if (row['tenant_id'] != tenant) {
        throw const AuthorityScopeChangedException();
      }
      final componentId = row['component_product_id']?.toString() ?? '';
      final quantity = (row['quantity_in_set'] as num?)?.round() ?? 1;
      if (componentId.isEmpty || quantity < 1) continue;
      quantities[componentId] = quantity;
    }
    return quantities;
  }

  static Map<String, dynamic> _rpcJsonMap(dynamic response) {
    if (response is Map) {
      return Map<String, dynamic>.from(response);
    }
    if (response is List && response.length == 1 && response.first is Map) {
      return Map<String, dynamic>.from(response.first as Map);
    }
    throw const FormatException(
      'La base de datos devolvió una respuesta inválida.',
    );
  }

  Future<StockAdjustmentDetail> applyStockAdjustment({
    required String productId,
    required int quantity,
    required String type,
    required String reasonType,
    String? note,
    DateTime? effectiveAt,
    String? adjustmentOrigin,
  }) async {
    try {
      final response = await _db.rpc(
        'apply_inventory_stock_adjustment',
        params: {
          'p_product_id': productId,
          'p_quantity': quantity,
          'p_type': type.trim().toUpperCase(),
          'p_reason_type': reasonType,
          'p_note': note,
          'p_effective_at':
              (effectiveAt ?? DateTime.now()).toUtc().toIso8601String(),
          'p_adjustment_origin':
              adjustmentOrigin ?? StockAdjustmentOrigin.productForm.value,
        },
      );

      final result = Map<String, dynamic>.from(response as Map);
      final adjustmentId = result['adjustment_id']?.toString();
      if (adjustmentId == null || adjustmentId.isEmpty) {
        throw Exception(
            'La respuesta del ajuste no incluyó un identificador válido.');
      }

      final loadedDetail = await getStockAdjustmentDetails(adjustmentId);
      final detail = StockAdjustmentDetail.fromJson({
        'id': loadedDetail.id,
        'operation_id': result['operation_id'],
        'product_id': loadedDetail.productId,
        'product_name': loadedDetail.productName,
        'product_sku': loadedDetail.productSku,
        'adjustment_type': loadedDetail.adjustmentType,
        'reference_number': loadedDetail.referenceNumber,
        'quantity': loadedDetail.quantity,
        'stock_before': loadedDetail.stockBefore,
        'stock_after': loadedDetail.stockAfter,
        'reason': loadedDetail.reason,
        'adjustment_origin': loadedDetail.adjustmentOrigin,
        'adjustment_date': loadedDetail.adjustmentDate.toIso8601String(),
        'created_at': loadedDetail.createdAt.toIso8601String(),
        'created_by': loadedDetail.createdBy,
        'created_by_email': loadedDetail.createdByEmail,
        'unit_cost': loadedDetail.unitCost,
        'inventory_value': loadedDetail.inventoryValue,
        'journal_entry_id': loadedDetail.journalEntryId,
        'journal_entry_number': loadedDetail.journalEntryNumber,
        'journal_entry_date': loadedDetail.journalEntryDate?.toIso8601String(),
        'journal_entry_description': loadedDetail.journalEntryDescription,
        'counterpart_account_code': loadedDetail.counterpartAccountCode,
        'counterpart_account_name': loadedDetail.counterpartAccountName,
        'counterpart_debit': loadedDetail.counterpartDebit,
        'counterpart_credit': loadedDetail.counterpartCredit,
      });
      _updateCachedProductStock(productId, detail.stockAfter);
      notifyListeners();
      return detail;
    } catch (e) {
      if (kDebugMode) {
        print('Error applying stock adjustment: $e');
      }
      rethrow;
    }
  }

  Future<StockAdjustmentDetail> getStockAdjustmentDetails(
    String adjustmentId,
  ) async {
    try {
      final response = await _db.rpc(
        'get_stock_adjustment_details',
        params: {'p_adjustment_id': adjustmentId},
      );

      return StockAdjustmentDetail.fromJson(
        Map<String, dynamic>.from(response as Map),
      );
    } catch (e) {
      if (kDebugMode) {
        print('Error fetching stock adjustment details: $e');
      }
      rethrow;
    }
  }

  Future<Product> convertProductInventoryToNonStock({
    required String productId,
    required PurchaseTreatment targetPurchaseTreatment,
    required ProductType targetProductType,
    required String reason,
  }) async {
    try {
      final dynamic result = await _db.rpc(
        'convert_product_inventory_to_non_stock',
        params: {
          'p_product_id': productId,
          'p_target_purchase_treatment': targetPurchaseTreatment.dbValue,
          'p_target_product_type': targetProductType.name,
          'p_reason': reason,
        },
      );

      Map<String, dynamic> productJson;
      if (result is Map && result['product'] is Map) {
        productJson = Map<String, dynamic>.from(result['product'] as Map);
      } else if (result is Map) {
        productJson = Map<String, dynamic>.from(result);
      } else {
        throw Exception('Respuesta inválida al convertir el producto');
      }

      invalidateProductsCache();
      notifyListeners();
      return Product.fromJson(productJson);
    } catch (e) {
      if (kDebugMode) {
        print('Error converting product inventory to non-stock: $e');
      }
      rethrow;
    }
  }

  Future<Product> restoreProductConversionState({
    required String productId,
    required String reason,
    required bool restoreInventory,
    String? conversionReference,
  }) async {
    try {
      final dynamic result = await _db.rpc(
        'restore_product_conversion_state',
        params: {
          'p_product_id': productId,
          'p_reason': reason,
          'p_restore_inventory': restoreInventory,
          'p_conversion_reference': conversionReference,
        },
      );

      Map<String, dynamic> productJson;
      if (result is Map && result['product'] is Map) {
        productJson = Map<String, dynamic>.from(result['product'] as Map);
      } else if (result is Map) {
        productJson = Map<String, dynamic>.from(result);
      } else {
        throw Exception('Respuesta inválida al restaurar el producto');
      }

      invalidateProductsCache();
      notifyListeners();
      return Product.fromJson(productJson);
    } catch (e) {
      if (kDebugMode) {
        print('Error restoring product conversion state: $e');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getProductConversionStatus({
    required String productId,
  }) async {
    try {
      final dynamic result = await _db.rpc(
        'get_product_conversion_status',
        params: {'p_product_id': productId},
      );

      if (result is Map) {
        return Map<String, dynamic>.from(result);
      }

      throw Exception('Respuesta inválida al consultar estado de conversión');
    } catch (e) {
      if (kDebugMode) {
        print('Error loading product conversion status: $e');
      }
      rethrow;
    }
  }

  /// «Eliminar»: deletes a product with no history and archives (inactive) one
  /// with sales, purchases, stock movements, jobs or its IVA record, which the
  /// base refuses to delete (`delete_or_archive_product_v1`).
  Future<ProductRemoval> removeProduct(String id) async {
    try {
      if (id.isEmpty) {
        throw Exception('ID de producto inválido');
      }
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) throw Exception('No tenant found');
      final removal = ProductRemoval.fromRpc(await _db.rpc(
        'delete_or_archive_product_v1',
        params: {'p_tenant_id': tenantId, 'p_product_id': id},
      ));
      invalidateProductsCache();
      notifyListeners();
      return removal;
    } catch (e) {
      if (kDebugMode) print('Error removing product: $e');
      rethrow;
    }
  }

  // Stock operations
  Future<void> adjustStock({
    required String productId,
    required int newQuantity,
    required String reason,
    double? unitCost,
  }) async {
    try {
      final product = await getProductById(productId);
      if (product == null) {
        throw Exception('Producto no encontrado');
      }

      final difference = newQuantity - product.inventoryQty;
      if (difference == 0) return; // No change needed

      await _db.adjustStock(
        productId,
        difference.abs(),
        difference > 0 ? 'IN' : 'OUT',
        reason,
      );

      notifyListeners();
    } catch (e) {
      if (kDebugMode) print('Error adjusting stock: $e');
      rethrow;
    }
  }

  // Stock movement history
  Future<List<StockMovement>> getStockMovements({
    String? productId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      String? whereClause;
      if (productId != null && productId.isNotEmpty) {
        whereClause = 'product_id=$productId';
      }

      final data =
          await _db.select('stock_movements_with_products', where: whereClause);
      List<StockMovement> movements =
          data.map((json) => StockMovement.fromJson(json)).toList();

      // Apply date filters
      if (startDate != null) {
        movements = movements
            .where((m) =>
                m.date.isAfter(startDate.subtract(const Duration(days: 1))))
            .toList();
      }
      if (endDate != null) {
        movements = movements
            .where((m) => m.date.isBefore(endDate.add(const Duration(days: 1))))
            .toList();
      }

      return movements..sort((a, b) => b.date.compareTo(a.date));
    } catch (e) {
      if (kDebugMode) print('Error fetching stock movements: $e');
      // Fallback to basic stock movements if view doesn't exist
      try {
        final data = await _db.select('stock_movements');
        return data.map((json) => StockMovement.fromJson(json)).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
      } catch (e2) {
        if (kDebugMode) print('Error fetching basic stock movements: $e2');
        return [];
      }
    }
  }

  // Analytics and reports
  Future<Map<String, dynamic>> getInventoryAnalytics() async {
    try {
      final products = await getProducts();
      final totalProducts = products.length;
      final lowStockProducts = products.where((p) => p.isLowStock).length;
      final outOfStockProducts = products.where((p) => p.isOutOfStock).length;

      // Calculate total inventory value
      final totalValue =
          products.fold(0.0, (sum, product) => sum + product.inventoryValue);

      // Category distribution (now by category ID)
      final categoryDistribution = <String, int>{};
      for (final product in products) {
        if (product.categoryId != null) {
          categoryDistribution[product.categoryId!] =
              (categoryDistribution[product.categoryId!] ?? 0) + 1;
        }
      }

      return {
        'total_products': totalProducts,
        'low_stock_count': lowStockProducts,
        'out_of_stock_count': outOfStockProducts,
        'total_inventory_value': totalValue,
        'category_distribution': categoryDistribution,
      };
    } catch (e) {
      if (kDebugMode) print('Error getting inventory analytics: $e');
      return {};
    }
  }

  Future<List<Product>> getLowStockProducts() async {
    try {
      return await getProducts(lowStockOnly: true);
    } catch (e) {
      if (kDebugMode) print('Error fetching low stock products: $e');
      return [];
    }
  }

  List<Product> _filterProducts(
    Iterable<Product> products,
    RowSearch search,
    int limit,
  ) {
    final filtered = products.where((product) {
      return search.matches([
        product.name,
        product.sku,
        product.brand ?? '',
        product.model ?? '',
        product.barcode ?? '',
        product.categoryName ?? '',
        product.supplierCode ?? '',
        product.tags.join(' '),
        // Los códigos de las fichas unidas encuentran la que quedó.
        ...product.alternateCodes,
      ]);
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    return filtered.take(limit).toList(growable: false);
  }
}
