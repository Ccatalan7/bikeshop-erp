import '../../../shared/services/list_pager.dart';
import '../../../shared/utils/row_search.dart';
import '../utils/category_subtree.dart';
import '../utils/product_row_search.dart';
import '../utils/product_set_inventory_projection.dart';
import 'inventory_models.dart';

enum StockFilter { all, inStock, lowStock, outOfStock }

/// One snapshot of the controls. A complete assistant selection, including
/// the empty selection, takes precedence over its display text.
class CatalogQuery {
  const CatalogQuery({
    this.services = false,
    this.categoryId,
    this.supplierId,
    this.brandId,
    this.stock = StockFilter.all,
    this.missingProfile = false,
    this.published = false,
    this.merchant = false,
    this.includeInactive = false,
    this.ids,
    this.search = '',
    this.sort = ProductSortOption.nameAsc,
  });

  final bool services, missingProfile, published, merchant, includeInactive;
  final String? categoryId, supplierId, brandId;
  final StockFilter stock;
  final List<String>? ids;
  final String search;
  final ProductSortOption sort;

  static const size = 100;

  Map<String, dynamic> toJson({
    int page = 1,
    int pageSize = size,
    bool idsOnly = false,
  }) =>
      {
        'page': page,
        'page_size': pageSize,
        'sort': sort.name,
        if (idsOnly) 'ids_only': true,
        if (services) 'services': true,
        if (categoryId?.isNotEmpty == true) 'category_id': categoryId,
        if (supplierId?.isNotEmpty == true) 'supplier_id': supplierId,
        if (!services && brandId != null) 'brand_id': brandId,
        if (!services && stock != StockFilter.all) 'stock': stock.name,
        if (missingProfile) 'missing_profile': true,
        if (published) 'published': true,
        if (!services && merchant) 'merchant': true,
        if (includeInactive) 'include_inactive': true,
        if (ids != null)
          'ids': ids
        else if (search.isNotEmpty)
          'terms': productSearchTerms(search),
      };

  /// Local fallback, bulk edit and the reference for SQL parity. Keep prices,
  /// child stock and category resolution identical to the inventory screen.
  List<Product> filter(
    List<Product> products, {
    required Map<String, String?> categoryParents,
    required Map<String, String> categoryNames,
    required Map<String, String> brandNames,
    required Set<String> mapped,
    required Map<String, int> quantities,
  }) {
    final categories = categoryId?.isNotEmpty == true
        ? categorySubtreeIds(categoryId!, parentById: categoryParents)
        : null;
    final brand = brandNames[brandId]?.toLowerCase();
    final exact = ids?.toSet();
    final words = RowSearch.terms(productSearchTerms(search));
    final sets = <String?, int>{};
    int available(Product p) => !p.isSet
        ? p.inventoryQty
        : sets.putIfAbsent(
            p.id,
            () => projectProductSetAvailability(
                  setProduct: p,
                  allProducts: products,
                  quantityInSetByComponentId: quantities,
                ).completeSetsAvailable);

    final rows = products.where((p) {
      if (p.isService != services || p.isSetComponent) return false;
      if (categories != null && !categories.contains(p.categoryId)) {
        return false;
      }
      if (supplierId?.isNotEmpty == true && p.supplierId != supplierId) {
        return false;
      }
      if (missingProfile && (!p.isService || mapped.contains(p.id))) {
        return false;
      }
      if (!services && stock != StockFilter.all) {
        if (!p.tracksInventory) return false;
        final n = available(p);
        if (stock == StockFilter.outOfStock ? n > 0 : n <= 0) return false;
        if (stock == StockFilter.lowStock && n > p.minStockLevel) return false;
      }
      if (published && !p.isPublished) return false;
      if (!services && merchant && !p.isGoogleMerchant) return false;
      if (!services &&
          brandId != null &&
          p.brandId != brandId &&
          (brand == null || (p.brand ?? '').toLowerCase() != brand)) {
        return false;
      }
      if (!includeInactive && !p.isActive) return false;
      if (exact != null) return exact.contains(p.id);
      return words.isEmpty ||
          words.matches([
            p.name,
            p.sku,
            p.supplierCode,
            p.brand,
            p.model,
            p.categoryName?.isNotEmpty == true
                ? p.categoryName
                : categoryNames[p.categoryId],
            p.barcode,
            ...p.alternateCodes,
          ]);
    }).toList();
    rows.sort((a, b) {
      final order = switch (sort) {
        ProductSortOption.createdAtDesc => b.createdAt.compareTo(a.createdAt),
        ProductSortOption.createdAtAsc => a.createdAt.compareTo(b.createdAt),
        ProductSortOption.nameAsc => a.name.compareTo(b.name),
        ProductSortOption.nameDesc => b.name.compareTo(a.name),
        ProductSortOption.skuAsc => a.sku.compareTo(b.sku),
        ProductSortOption.skuDesc => b.sku.compareTo(a.sku),
        ProductSortOption.priceDesc => b.price.compareTo(a.price),
        ProductSortOption.priceAsc => a.price.compareTo(b.price),
        ProductSortOption.stockDesc => available(b).compareTo(available(a)),
        ProductSortOption.stockAsc => available(a).compareTo(available(b)),
      };
      return order != 0 ? order : (a.id ?? '').compareTo(b.id ?? '');
    });
    return rows;
  }
}

/// The totals belong to the entire filter. Components support expansion and
/// the stock badges, and never occupy a slot in the requested page.
class CatalogPage implements ListBlock<Product> {
  const CatalogPage({
    required this.page,
    required this.total,
    required this.rows,
    this.components = const [],
    this.quantities = const {},
    this.published = 0,
    this.missingProfile = 0,
    this.servicesTotal = 0,
    this.servicesMissing = 0,
    this.inventoryCost = 0,
    this.lowStock = 0,
    this.outOfStock = 0,
  });

  @override
  final int page, total;
  final int published, missingProfile, servicesTotal, servicesMissing;
  final int lowStock, outOfStock;
  final double inventoryCost;
  @override
  final List<Product> rows;
  final List<Product> components;
  final Map<String, int> quantities;

  factory CatalogPage.fromJson(Map<String, dynamic> json) {
    final children = (json['components'] as List).cast<Map<String, dynamic>>();
    final rows = (json['rows'] as List).cast<Map<String, dynamic>>();
    return CatalogPage(
      page: json['page'] as int,
      total: json['total'] as int,
      rows: rows
          .map((row) => Product.fromJson({
                ...row,
                if (row['is_set'] == true)
                  'full_sets_available': row['effective_qty'],
              }))
          .toList(growable: false),
      components: children.map(Product.fromJson).toList(growable: false),
      quantities: {
        for (final c in children) c['id'] as String: c['quantity_in_set'] as int
      },
      published: json['published'] as int,
      missingProfile: json['missing_profile'] as int,
      servicesTotal: json['services_total'] as int,
      servicesMissing: json['services_missing'] as int,
      inventoryCost: (json['inventory_cost'] as num).toDouble(),
      lowStock: json['low_stock'] as int,
      outOfStock: json['out_of_stock'] as int,
    );
  }
}
