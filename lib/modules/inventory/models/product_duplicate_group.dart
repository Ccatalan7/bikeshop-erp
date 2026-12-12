/// Fichas que parecen el mismo producto (`product_duplicate_groups_v1`).
class ProductDuplicateGroups {
  const ProductDuplicateGroups({
    required this.sure,
    required this.review,
    required this.merged,
    required this.dismissed,
    required this.groups,
  });

  final int sure;
  final int review;
  final int merged;
  final int dismissed;
  final List<ProductDuplicateGroup> groups;

  int get pending => sure + review;

  static const empty = ProductDuplicateGroups(
    sure: 0,
    review: 0,
    merged: 0,
    dismissed: 0,
    groups: [],
  );

  factory ProductDuplicateGroups.fromJson(Map<String, dynamic> json) {
    final counts = json['counts'] is Map
        ? Map<String, dynamic>.from(json['counts'] as Map)
        : const <String, dynamic>{};
    int count(String key) => (counts[key] as num?)?.toInt() ?? 0;
    return ProductDuplicateGroups(
      sure: count('sure'),
      review: count('review'),
      merged: count('merged'),
      dismissed: count('dismissed'),
      groups: [
        for (final item in (json['groups'] as List? ?? const []))
          if (item is Map)
            ProductDuplicateGroup.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

enum ProductDuplicateStatus { pending, merged, dismissed }

class ProductDuplicateGroup {
  const ProductDuplicateGroup({
    required this.id,
    required this.sure,
    required this.status,
    required this.products,
    this.missing,
    this.note,
    this.decidedAt,
    this.mergeId,
  });

  final String id;

  /// La unión que cerró el grupo (para separarla).
  final String? mergeId;

  /// Revisado y seguro (`sure`); si no, falta un dato (`missing`).
  final bool sure;
  final ProductDuplicateStatus status;
  final String? missing;
  final String? note;
  final DateTime? decidedAt;

  /// La primera es la ficha que se propone que quede.
  final List<ProductDuplicateMember> products;

  ProductDuplicateMember? get proposedSurvivor =>
      products.isEmpty ? null : products.first;

  /// Las fichas que siguen vivas (no unidas a otra).
  List<ProductDuplicateMember> get live =>
      products.where((p) => !p.isMerged).toList(growable: false);

  String get title => proposedSurvivor?.name ?? '';

  /// En un grupo unido: las fichas archivadas en la que quedó.
  List<ProductDuplicateMember> get merged =>
      products.where((p) => p.isMerged).toList(growable: false);

  /// En un grupo unido: la ficha que quedó.
  ProductDuplicateMember? get keptProduct {
    for (final product in products) {
      if (!product.isMerged) return product;
    }
    return proposedSurvivor;
  }

  bool get canSeparate =>
      status == ProductDuplicateStatus.merged &&
      (mergeId ?? '').isNotEmpty &&
      merged.isNotEmpty;

  int get stock => products.fold<int>(0, (sum, p) => sum + p.stock);

  int get soldUnits => products.fold<int>(0, (sum, p) => sum + p.soldUnits);

  List<String> get suppliers {
    final names = <String>[];
    for (final product in products) {
      final name = (product.supplierName ?? '').trim();
      if (name.isNotEmpty && !names.contains(name)) names.add(name);
    }
    return names;
  }

  ({double min, double max})? get priceRange {
    final prices = [
      for (final p in products)
        if (p.price != null && p.price! > 0) p.price!,
    ];
    if (prices.isEmpty) return null;
    prices.sort();
    return (min: prices.first, max: prices.last);
  }

  factory ProductDuplicateGroup.fromJson(Map<String, dynamic> json) {
    return ProductDuplicateGroup(
      id: json['id']?.toString() ?? '',
      sure: json['confidence'] == 'sure',
      status: switch (json['status']) {
        'merged' => ProductDuplicateStatus.merged,
        'dismissed' => ProductDuplicateStatus.dismissed,
        _ => ProductDuplicateStatus.pending,
      },
      missing: (json['missing'] as String?)?.trim(),
      note: (json['note'] as String?)?.trim(),
      decidedAt: DateTime.tryParse(json['decided_at']?.toString() ?? ''),
      mergeId: (json['merge_id'] as String?)?.trim(),
      products: [
        for (final item in (json['products'] as List? ?? const []))
          if (item is Map)
            ProductDuplicateMember.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

class ProductDuplicateMember {
  const ProductDuplicateMember({
    required this.id,
    required this.sku,
    required this.name,
    required this.stock,
    required this.soldUnits,
    this.brand,
    this.supplierName,
    this.imageUrl,
    this.cost,
    this.price,
    this.websitePrice,
    this.isActive = true,
    this.mergedIntoProductId,
    this.lastSoldAt,
    this.taxRate,
    this.urlPath,
    this.survivor = false,
  });

  final String id;
  final String sku;
  final String name;
  final String? brand;
  final String? supplierName;
  final String? imageUrl;
  final int stock;
  final double? cost;
  final double? price;
  final double? websitePrice;
  final bool isActive;
  final String? mergedIntoProductId;
  final int soldUnits;
  final DateTime? lastSoldAt;
  final double? taxRate;
  final String? urlPath;

  /// En la vista previa de la unión: es la ficha que queda.
  final bool survivor;

  bool get isMerged => (mergedIntoProductId ?? '').isNotEmpty;

  factory ProductDuplicateMember.fromJson(Map<String, dynamic> json) {
    double? number(String key) {
      final value = json[key];
      if (value is num) return value.toDouble();
      return value == null ? null : double.tryParse(value.toString());
    }

    return ProductDuplicateMember(
      id: json['id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      brand: json['brand']?.toString(),
      supplierName: json['supplier_name']?.toString(),
      imageUrl: json['image_url']?.toString(),
      stock: (number('stock') ?? 0).round(),
      cost: number('cost'),
      price: number('price'),
      websitePrice: number('website_price'),
      isActive: json['is_active'] as bool? ?? true,
      mergedIntoProductId: json['merged_into_product_id']?.toString(),
      soldUnits: (number('sold_units') ?? 0).round(),
      lastSoldAt: DateTime.tryParse(json['last_sold_at']?.toString() ?? ''),
      taxRate: number('tax_rate'),
      urlPath: json['url_path']?.toString(),
      survivor: json['survivor'] as bool? ?? false,
    );
  }
}

/// Lo que resultaría de unir estas fichas (`product_merge_preview_v1`).
class ProductMergePreview {
  const ProductMergePreview({
    required this.survivorId,
    required this.memberIds,
    required this.products,
    required this.stock,
    required this.urlAliases,
    required this.supplierAliases,
    required this.sales,
    required this.purchases,
    required this.counts,
    this.averageCost,
    this.blocker,
  });

  final String survivorId;
  final List<String> memberIds;
  final List<ProductDuplicateMember> products;
  final int stock;
  final double? averageCost;
  final int urlAliases;
  final int supplierAliases;
  final int sales;
  final int purchases;
  final int counts;

  /// Por qué no se pueden unir (null = se pueden).
  final String? blocker;

  ProductDuplicateMember? get survivor {
    for (final product in products) {
      if (product.id == survivorId) return product;
    }
    return null;
  }

  factory ProductMergePreview.fromJson(Map<String, dynamic> json) {
    final history = json['history'] is Map
        ? Map<String, dynamic>.from(json['history'] as Map)
        : const <String, dynamic>{};
    int count(Map<String, dynamic> map, String key) =>
        (map[key] as num?)?.toInt() ?? 0;
    final average = json['average_cost'];
    return ProductMergePreview(
      survivorId: json['survivor_id']?.toString() ?? '',
      memberIds: [
        for (final id in (json['member_ids'] as List? ?? const []))
          id.toString(),
      ],
      products: [
        for (final item in (json['products'] as List? ?? const []))
          if (item is Map)
            ProductDuplicateMember.fromJson(Map<String, dynamic>.from(item)),
      ],
      stock: (json['stock'] as num?)?.round() ?? 0,
      averageCost: average is num
          ? average.toDouble()
          : double.tryParse(average?.toString() ?? ''),
      urlAliases: (json['url_aliases'] as num?)?.toInt() ?? 0,
      supplierAliases: (json['supplier_aliases'] as num?)?.toInt() ?? 0,
      sales: count(history, 'sales'),
      purchases: count(history, 'purchases'),
      counts: count(history, 'counts'),
      blocker: (json['blocker'] as String?)?.trim(),
    );
  }
}

/// El resultado de `merge_products_v1`.
class ProductMergeResult {
  const ProductMergeResult({
    required this.mergeId,
    required this.survivorId,
    required this.memberCount,
    required this.stock,
    this.costAfter,
    this.priceAfter,
  });

  final String mergeId;
  final String survivorId;
  final int memberCount;
  final int stock;
  final double? costAfter;
  final double? priceAfter;

  factory ProductMergeResult.fromJson(Map<String, dynamic> json) {
    double? number(String key) {
      final value = json[key];
      if (value is num) return value.toDouble();
      return value == null ? null : double.tryParse(value.toString());
    }

    return ProductMergeResult(
      mergeId: json['merge_id']?.toString() ?? '',
      survivorId: json['survivor_id']?.toString() ?? '',
      memberCount: (json['member_ids'] as List?)?.length ?? 0,
      stock: (number('stock') ?? 0).round(),
      costAfter: number('cost_after'),
      priceAfter: number('price_after'),
    );
  }
}

/// El resultado de `unmerge_products_v1`.
class ProductUnmergeResult {
  const ProductUnmergeResult({
    required this.memberCount,
    required this.unitsBack,
    required this.survivorStock,
    required this.dismissed,
  });

  final int memberCount;

  /// Unidades que volvieron a las fichas separadas.
  final int unitsBack;
  final int survivorStock;

  /// true: «No son el mismo producto»; false: vuelve a «Por revisar».
  final bool dismissed;

  factory ProductUnmergeResult.fromJson(Map<String, dynamic> json) {
    var units = 0;
    for (final item in (json['stock_moved'] as List? ?? const [])) {
      if (item is Map) units += (item['quantity'] as num?)?.toInt() ?? 0;
    }
    return ProductUnmergeResult(
      memberCount: (json['member_ids'] as List?)?.length ?? 0,
      unitsBack: units,
      survivorStock: (json['survivor_stock'] as num?)?.toInt() ?? 0,
      dismissed: json['decision'] == 'dismiss',
    );
  }
}
