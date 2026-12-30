import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/services/database_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../models/category_models.dart' as models;

class CategoryService extends ChangeNotifier {
  final DatabaseService _db;
  final TenantService _tenantService;

  // ============================================================
  // CACHING - Avoid refetching on every page navigation
  // ============================================================
  List<models.Category>? _cachedCategories;
  DateTime? _categoriesCacheTime;
  static const Duration _cacheMaxAge = Duration(minutes: 5);
  final AuthorityCacheScope _cacheScope = AuthorityCacheScope();
  late final AuthorityScopedLoad<List<models.Category>> _categoriesLoad =
      AuthorityScopedLoad<List<models.Category>>(_cacheScope);

  // Public getters for cached data (instant access)
  List<models.Category> get cachedCategories => _cachedCategories ?? [];
  bool get hasCategoriesCache => _cachedCategories != null;
  ErpAuthorityScopeKey? get authorityScope => _cacheScope.key;

  bool _isCacheValid(DateTime? cacheTime) {
    if (cacheTime == null) return false;
    return DateTime.now().difference(cacheTime) < _cacheMaxAge;
  }

  void invalidateCategoriesCache() {
    _cacheScope.invalidate();
    _categoriesLoad.detach();
    _cachedCategories = null;
    _categoriesCacheTime = null;
  }

  CategoryService(this._db, this._tenantService);

  void bindAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    if (!_cacheScope.bind(userId: userId, tenantId: tenantId)) return;
    _clearAuthorityOwnedState();
  }

  AuthorityScopeResolution _resolveAuthorityScope({
    required String? userId,
    required String? tenantId,
  }) {
    final resolution = _cacheScope.resolve(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution.didChange) _clearAuthorityOwnedState();
    return resolution;
  }

  void _clearAuthorityOwnedState() {
    final hadCache = _cachedCategories != null;
    _categoriesLoad.detach();
    _cachedCategories = null;
    _categoriesCacheTime = null;
    if (hadCache) notifyListeners();
  }

  Future<bool> _ensureAuthorityScope() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) {
      _resolveAuthorityScope(userId: null, tenantId: null);
      return false;
    }

    final tenantId = await _tenantService.getTenantId();
    if (Supabase.instance.client.auth.currentUser?.id != userId) return false;
    if (tenantId == null || tenantId.isEmpty) {
      _resolveAuthorityScope(userId: null, tenantId: null);
      return false;
    }
    final resolution = _resolveAuthorityScope(
      userId: userId,
      tenantId: tenantId,
    );
    if (resolution == AuthorityScopeResolution.rejectedTenantChange) {
      throw const AuthorityScopeChangedException();
    }
    return resolution.isAccepted;
  }

  // Category operations
  Future<List<models.Category>> getCategories({
    String? searchTerm,
    bool? activeOnly,
    bool forceRefresh = false,
  }) async {
    if (!await _ensureAuthorityScope()) {
      throw const AuthorityScopeChangedException();
    }
    final isFilteredQuery =
        (searchTerm != null && searchTerm.isNotEmpty) || activeOnly == true;

    if (!forceRefresh &&
        !isFilteredQuery &&
        _isCacheValid(_categoriesCacheTime) &&
        _cachedCategories != null) {
      return _cachedCategories!;
    }

    if (isFilteredQuery) {
      final lease = _cacheScope.capture();
      if (lease == null) throw const AuthorityScopeChangedException();
      final categories = await _loadCategories(
        searchTerm: searchTerm,
        activeOnly: activeOnly,
        expectedTenantId: lease.scope.tenantId,
      );
      if (!_cacheScope.owns(lease)) {
        throw const AuthorityScopeChangedException();
      }
      return categories;
    }

    return _categoriesLoad.run(
      load: (lease) => _loadCategories(
        expectedTenantId: lease.scope.tenantId,
      ),
      publish: (categories, _) {
        _cachedCategories = categories;
        _categoriesCacheTime = DateTime.now();
      },
    );
  }

  Future<List<models.Category>> _loadCategories({
    String? searchTerm,
    bool? activeOnly,
    required String expectedTenantId,
  }) async {
    List<Map<String, dynamic>> data;
    if (searchTerm != null && searchTerm.isNotEmpty) {
      final nameResults =
          await _db.searchRecords('product_categories', 'name', searchTerm);
      final descResults = await _db.searchRecords(
        'product_categories',
        'description',
        searchTerm,
      );
      final ids = <int>{};
      data = [...nameResults, ...descResults]
          .where((item) => ids.add(item['id']))
          .toList();
    } else {
      data = await _db.select('product_categories');
    }

    var categories =
        data.map((json) => models.Category.fromJson(json)).toList();
    if (categories.any((category) => category.tenantId != expectedTenantId)) {
      throw StateError(
        'Category query returned data outside the authority tenant',
      );
    }
    if (activeOnly == true) {
      categories = categories.where((category) => category.isActive).toList();
    }
    categories.sort((a, b) => a.fullPath.compareTo(b.fullPath));
    return categories;
  }

  Future<models.Category?> getCategoryById(String id) async {
    try {
      final data = await _db.selectById('product_categories', id);
      return data != null ? models.Category.fromJson(data) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching category: $e');
      rethrow;
    }
  }

  Future<models.Category?> getCategoryByName(String name) async {
    try {
      final data = await _db.select('product_categories', where: 'name=$name');
      return data.isNotEmpty ? models.Category.fromJson(data.first) : null;
    } catch (e) {
      if (kDebugMode) print('Error fetching category by name: $e');
      rethrow;
    }
  }

  Future<models.Category> createCategory(models.Category category) async {
    try {
      // Check if full_path already exists
      final existingCategory = await getCategoryByPath(category.fullPath);
      if (existingCategory != null) {
        throw Exception(
            'Ya existe una categoría con esta ruta: ${category.fullPath}');
      }

      // Category already has tenant_id from the form - no need to add it again
      final data = await _db.insert(
          'product_categories', category.toPersistencePayload());
      invalidateCategoriesCache();
      notifyListeners(); // ✅ Notify listeners to refresh UI
      return models.Category.fromJson(data);
    } catch (e) {
      if (kDebugMode) print('Error creating category: $e');
      rethrow;
    }
  }

  Future<models.Category> updateCategory(models.Category category) async {
    try {
      if (category.id == null) {
        throw Exception('Category ID is required for update');
      }

      // Check if full_path already exists (excluding current category)
      final existingCategory = await getCategoryByPath(category.fullPath);
      if (existingCategory != null && existingCategory.id != category.id) {
        throw Exception(
            'Ya existe una categoría con esta ruta: ${category.fullPath}');
      }

      final updatedCategory = category.copyWith(updatedAt: DateTime.now());
      await _db.update('product_categories', category.id!,
          updatedCategory.toPersistencePayload());
      invalidateCategoriesCache();
      notifyListeners(); // ✅ Notify listeners to refresh UI
      return updatedCategory;
    } catch (e) {
      if (kDebugMode) print('Error updating category: $e');
      rethrow;
    }
  }

  Future<void> deleteCategory(String id) async {
    try {
      // Check if category is in use by products
      final productsUsingCategory =
          await _db.select('products', where: 'category_id=$id');
      if (productsUsingCategory.isNotEmpty) {
        throw Exception(
            'No se puede eliminar la categoría porque está siendo utilizada por ${productsUsingCategory.length} producto(s)');
      }

      // Check if category has subcategories
      final subcategories = await getSubcategories(id);
      if (subcategories.isNotEmpty) {
        throw Exception(
            'No se puede eliminar la categoría porque tiene ${subcategories.length} subcategoría(s)');
      }

      await _db.delete('product_categories', id);
      invalidateCategoriesCache();
      notifyListeners(); // ✅ Notify listeners to refresh UI
    } catch (e) {
      if (kDebugMode) print('Error deleting category: $e');
      rethrow;
    }
  }

  Future<void> toggleCategoryStatus(String id) async {
    try {
      final category = await getCategoryById(id);
      if (category == null) {
        throw Exception('Category not found');
      }

      final updatedCategory = category.copyWith(
        isActive: !category.isActive,
        updatedAt: DateTime.now(),
      );

      await updateCategory(updatedCategory);
    } catch (e) {
      if (kDebugMode) print('Error toggling category status: $e');
      rethrow;
    }
  }

  // Get category statistics
  Future<Map<String, dynamic>> getCategoryAnalytics() async {
    try {
      final categories = await getCategories();
      final totalCategories = categories.length;
      final activeCategories = categories.where((c) => c.isActive).length;

      // Get product count per category
      final categoryProductCounts = <String, int>{};
      for (final category in categories) {
        final products =
            await _db.select('products', where: 'category_id=${category.id}');
        categoryProductCounts[category.id!] = products.length;
      }

      return {
        'total_categories': totalCategories,
        'active_categories': activeCategories,
        'inactive_categories': totalCategories - activeCategories,
        'category_product_counts': categoryProductCounts,
      };
    } catch (e) {
      if (kDebugMode) print('Error getting category analytics: $e');
      return {};
    }
  }

  // Initialize default categories (migration helper)
  Future<void> initializeDefaultCategories() async {
    try {
      final existingCategories = await getCategories();
      if (existingCategories.isNotEmpty) {
        if (kDebugMode) {
          print('Categories already exist, skipping initialization');
        }
        return;
      }

      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        throw Exception('User does not have a tenant_id. Cannot proceed.');
      }

      final defaultCategories = [
        models.Category(
            tenantId: tenantId,
            name: 'Bicicletas',
            fullPath: 'Bicicletas',
            description: 'Bicicletas completas de todos los tipos'),
        models.Category(
            tenantId: tenantId,
            name: 'Repuestos',
            fullPath: 'Repuestos',
            description: 'Piezas y componentes para bicicletas'),
        models.Category(
            tenantId: tenantId,
            name: 'Accesorios',
            fullPath: 'Accesorios',
            description: 'Accesorios y complementos para ciclistas'),
        models.Category(
            tenantId: tenantId,
            name: 'Ropa',
            fullPath: 'Ropa',
            description: 'Vestimenta y equipamiento para ciclistas'),
        models.Category(
            tenantId: tenantId,
            name: 'Herramientas',
            fullPath: 'Herramientas',
            description: 'Herramientas para mantenimiento y reparación'),
        models.Category(
            tenantId: tenantId,
            name: 'Mantenimiento',
            fullPath: 'Mantenimiento',
            description: 'Productos para mantenimiento y limpieza'),
        models.Category(
            tenantId: tenantId,
            name: 'Otros',
            fullPath: 'Otros',
            description: 'Productos diversos no clasificados'),
      ];

      for (final category in defaultCategories) {
        await createCategory(category);
      }

      if (kDebugMode) print('Default categories initialized successfully');
    } catch (e) {
      if (kDebugMode) print('Error initializing default categories: $e');
      rethrow;
    }
  }

  // ============================================================================
  // HIERARCHICAL CATEGORY METHODS
  // ============================================================================

  /// Get root categories (level 0) - filtered by tenant_id
  Future<List<models.Category>> getRootCategories() async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        if (kDebugMode) print('No tenant_id found for getRootCategories');
        return [];
      }

      // Use direct Supabase query to filter by both level AND tenant_id
      final data = await Supabase.instance.client
          .from('product_categories')
          .select()
          .eq('tenant_id', tenantId)
          .eq('level', 0)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);

      return (data as List)
          .map((json) =>
              models.Category.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching root categories: $e');
      rethrow;
    }
  }

  /// Get direct children of a category - filtered by tenant_id
  Future<List<models.Category>> getSubcategories(String parentId) async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        if (kDebugMode) print('No tenant_id found for getSubcategories');
        return [];
      }

      // Use direct Supabase query to filter by both parent_id AND tenant_id
      final data = await Supabase.instance.client
          .from('product_categories')
          .select()
          .eq('tenant_id', tenantId)
          .eq('parent_id', parentId)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);

      return (data as List)
          .map((json) =>
              models.Category.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching subcategories: $e');
      rethrow;
    }
  }

  /// Get category by full path - filtered by tenant_id
  Future<models.Category?> getCategoryByPath(String fullPath) async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        if (kDebugMode) print('No tenant_id found for getCategoryByPath');
        return null;
      }

      final data = await Supabase.instance.client
          .from('product_categories')
          .select()
          .eq('tenant_id', tenantId)
          .eq('full_path', fullPath)
          .limit(1);

      if ((data as List).isEmpty) return null;
      return models.Category.fromJson(
          Map<String, dynamic>.from(data.first as Map));
    } catch (e) {
      if (kDebugMode) print('Error fetching category by path: $e');
      rethrow;
    }
  }

  /// Build breadcrumbs from a category's full path
  List<models.CategoryBreadcrumb> buildBreadcrumbs(models.Category category) {
    final parts = category.breadcrumbs;
    final breadcrumbs = <models.CategoryBreadcrumb>[];

    // Add "All Categories" as root
    breadcrumbs.add(models.CategoryBreadcrumb(
      name: 'Todas las Categorías',
      categoryId: null,
      level: -1,
    ));

    // Add each level
    for (int i = 0; i < parts.length; i++) {
      breadcrumbs.add(models.CategoryBreadcrumb(
        name: parts[i],
        categoryId: category.id, // Will be resolved when navigating
        level: i,
      ));
    }

    return breadcrumbs;
  }

  /// Import categories from Excel format (single column with slashes)
  /// Format: ["Accesorios", "Accesorios / Asientos", "Accesorios / Asientos / Postes de asiento"]
  Future<Map<String, dynamic>> importCategoriesFromList(
      List<String> paths) async {
    try {
      int created = 0;
      int skipped = 0;
      int errors = 0;
      final Map<String, String> pathToIdMap = {}; // full_path -> id

      // Sort paths by depth (fewer slashes first)
      final sortedPaths = paths.toList()
        ..sort((a, b) {
          final aDepth = '/'.allMatches(a).length;
          final bDepth = '/'.allMatches(b).length;
          return aDepth.compareTo(bDepth);
        });

      for (final fullPath in sortedPaths) {
        try {
          final trimmedPath = fullPath.trim();
          if (trimmedPath.isEmpty) {
            skipped++;
            continue;
          }

          // Check if already exists
          final existing = await getCategoryByPath(trimmedPath);
          if (existing != null) {
            pathToIdMap[trimmedPath] = existing.id!;
            skipped++;
            continue;
          }

          // Parse path - use ' / ' (space-slash-space) as delimiter to avoid splitting on embedded slashes
          // Example: "Mantenimiento / Abrillantadores/Renovadores" should split into:
          //   ["Mantenimiento", "Abrillantadores/Renovadores"] (NOT ["Mantenimiento", "Abrillantadores", "Renovadores"])
          final parts = trimmedPath.split(' / ').map((s) => s.trim()).toList();
          final level = parts.length - 1;
          final name = parts.last;

          // Find parent ID (if not root)
          String? parentId;
          if (level > 0) {
            final parentPath = parts.sublist(0, parts.length - 1).join(' / ');
            parentId = pathToIdMap[parentPath];
            if (parentId == null) {
              // Parent doesn't exist yet, try to find it
              final parentCategory = await getCategoryByPath(parentPath);
              if (parentCategory != null) {
                parentId = parentCategory.id;
                pathToIdMap[parentPath] = parentId!;
              } else {
                throw Exception('Parent category not found: $parentPath');
              }
            }
          }

          final tenantId = await _tenantService.getTenantId();
          if (tenantId == null) {
            throw Exception('User does not have a tenant_id. Cannot proceed.');
          }

          // Create category
          final category = models.Category(
            tenantId: tenantId,
            name: name,
            fullPath: trimmedPath,
            parentId: parentId,
            level: level,
          );

          final createdCategory = await createCategory(category);
          pathToIdMap[trimmedPath] = createdCategory.id!;
          created++;
        } catch (e) {
          if (kDebugMode) print('Error importing category "$fullPath": $e');
          errors++;
        }
      }

      return {
        'created': created,
        'skipped': skipped,
        'errors': errors,
        'total': paths.length,
      };
    } catch (e) {
      if (kDebugMode) print('Error importing categories: $e');
      rethrow;
    }
  }

  // ============================================================================
  // WEBSITE CATEGORY VISIBILITY METHODS
  // ============================================================================

  /// Get root categories that are visible on website
  Future<List<models.Category>> getWebsiteCategories() async {
    try {
      final tenantId = await _tenantService.getTenantId();
      if (tenantId == null) {
        if (kDebugMode) print('No tenant_id found for getWebsiteCategories');
        return [];
      }

      final data = await Supabase.instance.client
          .from('product_categories')
          .select()
          .eq('tenant_id', tenantId)
          .eq('level', 0)
          .eq('show_on_website', true)
          .eq('is_active', true)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);

      return (data as List)
          .map((json) =>
              models.Category.fromJson(Map<String, dynamic>.from(json as Map)))
          .toList();
    } catch (e) {
      if (kDebugMode) print('Error fetching website categories: $e');
      rethrow;
    }
  }
}
