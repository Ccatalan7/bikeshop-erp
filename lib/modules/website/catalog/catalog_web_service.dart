import 'package:supabase_flutter/supabase_flutter.dart';

import 'catalog_search_models.dart';
import 'catalog_web_models.dart';

/// What `catalog_set_web_sale_v1` reports: how many changed and why the
/// others did not.
class CatalogWebSaleResult {
  const CatalogWebSaleResult({
    required this.changed,
    required this.skippedConsumables,
    required this.skippedInactive,
    required this.skippedUntaxed,
  });

  factory CatalogWebSaleResult.fromJson(Map<String, dynamic> json) {
    int read(String key) => int.tryParse(json[key]?.toString() ?? '') ?? 0;
    return CatalogWebSaleResult(
      changed: read('changed'),
      skippedConsumables: read('skipped_consumables'),
      skippedInactive: read('skipped_inactive'),
      skippedUntaxed: read('skipped_untaxed'),
    );
  }

  final int changed;
  final int skippedConsumables;
  final int skippedInactive;
  final int skippedUntaxed;

  /// One sentence for the operator.
  String describe({required bool on}) {
    final verb = on ? 'a la venta' : 'fuera de la web';
    final parts = <String>[
      changed == 1
          ? '1 producto quedó $verb.'
          : '$changed productos quedaron $verb.',
      if (skippedConsumables > 0)
        '$skippedConsumables consumible${skippedConsumables == 1 ? '' : 's'} del taller no se ${skippedConsumables == 1 ? 'vende' : 'venden'} online.',
      if (skippedInactive > 0)
        '$skippedInactive inactivo${skippedInactive == 1 ? '' : 's'} omitido${skippedInactive == 1 ? '' : 's'}.',
      if (skippedUntaxed > 0)
        '$skippedUntaxed sin clasificación de IVA: clasifícalos en «Por resolver».',
    ];
    return parts.join(' ');
  }
}

/// What `catalog_correct_stock_v1` reports.
class CatalogStockCorrectionResult {
  const CatalogStockCorrectionResult({
    required this.adjusted,
    required this.unchanged,
    required this.unitsOut,
    required this.unitsIn,
    required this.moved,
    required this.notCounted,
    required this.shown,
    required this.showSkipped,
  });

  factory CatalogStockCorrectionResult.fromJson(Map<String, dynamic> json) {
    int read(String key) => int.tryParse('${json[key] ?? ''}') ?? 0;
    List<String> ids(String key) => [
          for (final id in (json[key] as List?) ?? const []) id.toString(),
        ];
    return CatalogStockCorrectionResult(
      adjusted: read('adjusted'),
      unchanged: read('unchanged'),
      unitsOut: read('units_out'),
      unitsIn: read('units_in'),
      moved: ids('moved'),
      notCounted: ids('not_counted'),
      shown: read('shown'),
      showSkipped: read('show_skipped_consumables') +
          read('show_skipped_inactive') +
          read('show_skipped_untaxed'),
    );
  }

  /// Counts applied, each with its adjustment and journal entry.
  final int adjusted;

  /// Counts equal to the stock: nothing to adjust.
  final int unchanged;
  final int unitsOut;
  final int unitsIn;

  /// Products whose stock changed since the screen was drawn: left alone.
  final List<String> moved;

  /// Products that do not count stock.
  final List<String> notCounted;

  /// Put back on sale («Corregir y mostrar»).
  final int shown;

  /// Counted but not put back on sale (inactive, untaxed, consumable).
  final int showSkipped;

  /// Labels and figures for the message after the count.
  String describe() {
    final units = [
      if (unitsOut > 0) '−$unitsOut u',
      if (unitsIn > 0) '+$unitsIn u',
    ];
    return [
      if (adjusted > 0)
        '${adjusted == 1 ? '1 conteo' : '$adjusted conteos'} · ${units.join(' · ')}',
      if (unchanged > 0) '$unchanged sin diferencia',
      if (shown > 0) '$shown a la venta',
      if (showSkipped > 0) '$showSkipped no salen a la venta',
      if (moved.isNotEmpty)
        '${moved.length} con stock nuevo: ${moved.length == 1 ? 'no se corrigió' : 'no se corrigieron'}',
      if (notCounted.isNotEmpty) '${notCounted.length} sin stock que contar',
    ].join(' · ');
  }
}

/// The ERP side of the catalog rule: every read and write goes through the
/// `catalog_*` RPCs, which check the tenant and the editor permission.
class CatalogWebService {
  CatalogWebService([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// The catalog rows (`catalog_web_items_v1`) and the «Categorías» counts
  /// worked out from those same rows, in one call: each product's web state
  /// is computed once per opening (R-39).
  Future<({List<CatalogWebItem> items, List<CatalogCategoryCount> categories})>
      loadItemsWithCounts(String tenantId) async {
    final result = await _client.rpc(
      'catalog_web_items_with_counts_v1',
      params: {'p_tenant_id': tenantId},
    );
    final body = Map<String, dynamic>.from(result as Map);
    return (
      items: [
        for (final row in body['items'] as List? ?? const [])
          CatalogWebItem.fromRow(Map<String, dynamic>.from(row as Map)),
      ],
      categories: [
        for (final row in body['categories'] as List? ?? const [])
          CatalogCategoryCount.fromRow(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }

  /// The services' «qué incluye» and the categories' texts, which the
  /// /servicios preview draws (the catalog rows do not carry long text).
  Future<({Map<String, String> services, Map<String, String> categories})>
      loadServiceTexts(String tenantId) async {
    final results = await Future.wait<Object?>([
      _client
          .from('products')
          .select('id,website_description,description')
          .eq('tenant_id', tenantId)
          .eq('product_type', 'service'),
      _client
          .from('product_categories')
          .select('id,description')
          .eq('tenant_id', tenantId)
          .eq('is_active', true),
    ]);
    String text(Map row, String a, [String? b]) {
      for (final key in [a, if (b != null) b]) {
        final value = row[key]?.toString() ?? '';
        if (value.trim().isNotEmpty) return value;
      }
      return '';
    }

    return (
      services: {
        for (final row in results[0] as List)
          (row as Map)['id'].toString():
              text(row, 'website_description', 'description'),
      },
      categories: {
        for (final row in results[1] as List)
          (row as Map)['id'].toString(): text(row, 'description'),
      },
    );
  }

  Future<CatalogRules> loadRules(String tenantId) async {
    final rows = await _client
        .from('website_settings')
        .select('key,value')
        .eq('tenant_id', tenantId)
        .inFilter('key', CatalogRules.keys);
    final settings = <String, String>{
      for (final row in rows as List)
        (row as Map)['key'].toString(): row['value']?.toString() ?? '',
    };
    return CatalogRules.fromSettings(settings);
  }

  /// What keeps [productId] out of the store, with the rule's code; null when
  /// it has its page.
  Future<String?> loadWebBlock({
    required String tenantId,
    required String productId,
  }) async {
    final rows = await _client.rpc<dynamic>(
      'catalog_web_states_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_product_ids': [productId],
      },
    );
    if (rows is! List || rows.isEmpty) {
      throw StateError('catalog_web_states_v1 did not name the product');
    }
    return (rows.first as Map)['block'] as String?;
  }

  /// «Vender en la web» on or off; off keeps [reason] in the same write
  /// (`catalog_set_web_sale_v2`, 20261211233000).
  Future<CatalogWebSaleResult> setWebSale({
    required String tenantId,
    required Iterable<String> productIds,
    required bool on,
    CatalogHiddenReason? reason,
  }) async {
    final result = await _client.rpc('catalog_set_web_sale_v2', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds.toSet().toList(),
      'p_on': on,
      'p_reason': on ? null : reason?.code,
    });
    return CatalogWebSaleResult.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  /// Notes why a product that is already off the web was hidden: the
  /// product form hides it by saving, then notes the reason
  /// (`catalog_note_hidden_reason_v1`, 20261211234500).
  Future<bool> noteHiddenReason({
    required String tenantId,
    required String productId,
    required CatalogHiddenReason reason,
  }) async {
    final result = await _client.rpc('catalog_note_hidden_reason_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_id': productId,
      'p_reason': reason.code,
    });
    return result == true;
  }

  /// Applies counts typed in the catalog: the count adjustment, with its
  /// journal entry, only where the stock is still the one seen. [show] puts
  /// the counted products back on sale.
  Future<CatalogStockCorrectionResult> correctStock({
    required String tenantId,
    required List<CatalogStockCount> counts,
    bool show = false,
  }) async {
    final result = await _client.rpc('catalog_correct_stock_v1', params: {
      'p_tenant_id': tenantId,
      'p_counts': [for (final count in counts) count.toJson()],
      'p_show': show,
    });
    return CatalogStockCorrectionResult.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  /// Since when, why, Google in 21 days and the last sale of every product
  /// off the web (`catalog_hidden_details_v1`).
  Future<Map<String, CatalogHiddenDetail>> loadHiddenDetails(
      String tenantId) async {
    final result = await _client.rpc('catalog_hidden_details_v1', params: {
      'p_tenant_id': tenantId,
    });
    return {
      for (final row in (result as List?) ?? const [])
        if (row is Map)
          row['id'].toString():
              CatalogHiddenDetail.fromRow(Map<String, dynamic>.from(row)),
    };
  }

  /// What the retired page of [sku] would offer instead: the store's own
  /// read (`get_public_retired_product_v1`), with a photo, as the page
  /// shows them.
  Future<List<CatalogSimilarItem>> loadSimilarForSale({
    required String tenantId,
    required String sku,
  }) async {
    final result = await _client.rpc('get_public_retired_product_v1', params: {
      'p_tenant_id': tenantId,
      'p_sku': sku,
    });
    if (result is! Map) return const [];
    String? text(Object? value) {
      final s = value?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    double number(Object? value) => double.tryParse('${value ?? ''}') ?? 0;
    final items = <CatalogSimilarItem>[];
    for (final row in (result['related'] as List?) ?? const []) {
      if (row is! Map) continue;
      final urls = row['website_image_urls'];
      final image = text(row['website_image_url_optimized']) ??
          text(row['website_image_url']) ??
          (urls is List && urls.isNotEmpty ? text(urls.first) : null) ??
          text(row['image_url_optimized']) ??
          text(row['image_url']);
      if (image == null) continue;
      final webPrice = number(row['website_price']);
      items.add(CatalogSimilarItem(
        name: text(row['website_name']) ?? text(row['name']) ?? '',
        price: webPrice > 0 ? webPrice : number(row['price']),
        inStock: number(row['inventory_qty']) > 0 ||
            number(row['stock_quantity']) > 0,
        imageUrl: image,
      ));
    }
    return items;
  }

  /// Copies the real barcode in the SKU to the GTIN; null copies every
  /// candidate. Returns the products changed, for an undo.
  Future<List<String>> copySkuToGtin({
    required String tenantId,
    Iterable<String>? productIds,
  }) async {
    final result = await _client.rpc('catalog_copy_sku_to_gtin_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds?.toSet().toList(),
    });
    final ids = (result as Map)['product_ids'] as List? ?? const [];
    return [for (final id in ids) id.toString()];
  }

  Future<void> undoSkuToGtin({
    required String tenantId,
    required Iterable<String> productIds,
  }) async {
    await _client.rpc('catalog_undo_sku_to_gtin_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds.toSet().toList(),
    });
  }

  /// Gives each product the brand its name carries; the base works the
  /// suggestion out again. Returns what changed, for an undo.
  Future<List<Map<String, dynamic>>> applyBrandFromName({
    required String tenantId,
    required Iterable<String> productIds,
  }) async {
    final result =
        await _client.rpc('catalog_apply_brand_from_name_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds.toSet().toList(),
    });
    final changed = (result as Map)['changed'] as List? ?? const [];
    return [
      for (final entry in changed) Map<String, dynamic>.from(entry as Map),
    ];
  }

  /// Puts the previous brand back where nobody changed it since.
  Future<int> restoreBrands({
    required String tenantId,
    required List<Map<String, dynamic>> changed,
  }) async {
    final result = await _client.rpc('catalog_restore_brands_v1', params: {
      'p_tenant_id': tenantId,
      'p_changed': changed,
    });
    return ((result as Map)['restored'] as num?)?.toInt() ?? 0;
  }

  Future<void> setClearance({
    required String tenantId,
    required String productId,
    required DateTime? until,
  }) async {
    await _client.rpc('catalog_set_clearance_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_id': productId,
      'p_until': until == null
          ? null
          : '${until.year.toString().padLeft(4, '0')}-'
              '${until.month.toString().padLeft(2, '0')}-'
              '${until.day.toString().padLeft(2, '0')}',
    });
  }

  Future<void> setPriceMode({
    required String tenantId,
    required String productId,
    required CatalogPriceMode mode,
  }) async {
    await _client.rpc('catalog_set_price_mode_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_id': productId,
      'p_mode': mode.code,
    });
  }

  /// [rate] is 19 (afecto) or 0 (exento).
  Future<int> classifyTax({
    required String tenantId,
    required Iterable<String> productIds,
    required int rate,
  }) async {
    final result = await _client.rpc('catalog_classify_tax_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds.toSet().toList(),
      'p_rate': rate,
    });
    return int.tryParse((result as Map)['classified']?.toString() ?? '') ?? 0;
  }

  /// [toConsumable] true makes it workshop supply; false, a product for sale.
  Future<void> convertItem({
    required String tenantId,
    required String productId,
    required bool toConsumable,
  }) async {
    await _client.rpc('catalog_convert_item_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_id': productId,
      'p_target': toConsumable ? 'workshop_consumable' : 'inventory',
      'p_reason': null,
    });
  }

  Future<void> dismissIssue({
    required String tenantId,
    required String productId,
    required String issue,
    bool dismissed = true,
  }) async {
    await _client.rpc('catalog_dismiss_issue_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_id': productId,
      'p_issue': issue,
      'p_dismissed': dismissed,
    });
  }

  Future<int> archiveEmptyRecords({
    required String tenantId,
    required Iterable<String> productIds,
  }) async {
    final result =
        await _client.rpc('catalog_archive_empty_records_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds.toSet().toList(),
    });
    return int.tryParse((result as Map)['archived']?.toString() ?? '') ?? 0;
  }

  /// The categories the header menu places (`website_navigation`), so
  /// «Categorías» can say which of them the store hides: a menu row of a
  /// hidden category is not drawn (`PublicCategoryNavigationProjection`).
  Future<Set<String>> loadMenuCategoryIds(String tenantId) async {
    final rows = await _client
        .from('website_navigation')
        .select('link_value')
        .eq('tenant_id', tenantId)
        .eq('menu_location', 'header')
        .eq('link_type', 'category');
    final uuid = RegExp(
      r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
      caseSensitive: false,
    );
    return {
      for (final row in rows as List)
        if (uuid.firstMatch((row as Map)['link_value']?.toString() ?? '')
            case final match?)
          match.group(0)!.toLowerCase(),
    };
  }

  Future<void> replaceCategoryVisibility({
    required String tenantId,
    required Iterable<String> visibleCategoryIds,
  }) async {
    await _client.rpc('replace_website_category_visibility', params: {
      'p_tenant_id': tenantId,
      'p_visible_category_ids': visibleCategoryIds.toSet().toList(),
    });
  }

  Future<List<CatalogFeaturedSuggestion>> loadFeaturedSuggestions(
    String tenantId, {
    int limit = 16,
    int minStock = 2,
  }) async {
    final rows = await _client.rpc('catalog_featured_suggestions_v1', params: {
      'p_tenant_id': tenantId,
      'p_limit': limit,
      'p_min_stock': minStock,
    });
    return [
      for (final row in rows as List)
        CatalogFeaturedSuggestion.fromRow(
          Map<String, dynamic>.from(row as Map),
        ),
    ];
  }

  /// The featured products in their order (`featured_products`).
  Future<List<String>> loadFeaturedIds(String tenantId) async {
    final rows = await _client
        .from('featured_products')
        .select('product_id,order_index,active')
        .eq('tenant_id', tenantId)
        .eq('active', true)
        .order('order_index', ascending: true);
    return [
      for (final row in rows as List) (row as Map)['product_id'].toString(),
    ];
  }

  /// How many products each visible «Productos» block that reads
  /// «Destacados» shows (its `maxProducts`, 8 when unset): the featured
  /// tab tells which picks are on the page and which wait in reserve.
  Future<List<int>> loadFeaturedBlockLimits(String tenantId) async {
    final rows = await _client
        .from('website_blocks')
        .select('block_data')
        .eq('tenant_id', tenantId)
        .eq('block_type', 'products')
        .eq('is_visible', true);
    return [
      for (final row in rows as List)
        if ((row as Map)['block_data'] case final Map data
            when data['productSource'] == 'featured')
          int.tryParse(data['maxProducts']?.toString() ?? '') ?? 8,
    ];
  }

  Future<void> replaceFeatured({
    required String tenantId,
    required List<String> productIds,
  }) async {
    await _client.rpc('catalog_replace_featured_v1', params: {
      'p_tenant_id': tenantId,
      'p_product_ids': productIds,
    });
  }

  /// «Búsquedas» (20261024070000): what visitors searched and did not find.
  Future<List<CatalogSearchMiss>> loadSearchMisses(String tenantId) async {
    final rows = await _client.rpc(
      'catalog_search_misses_v1',
      params: {'p_tenant_id': tenantId},
    );
    return [
      for (final row in rows as List)
        CatalogSearchMiss.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// The search's words, shared and the store's own, by concept.
  Future<List<CatalogSearchConcept>> loadSearchVocabulary(
    String tenantId,
  ) async {
    final rows = await _client.rpc(
      'catalog_search_vocabulary_v1',
      params: {'p_tenant_id': tenantId},
    );
    return [
      for (final row in rows as List)
        CatalogSearchConcept.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// Adds the store's [words] to [concept] (creating the store's own when
  /// no concept has that name); with [missTerm], closes that search.
  Future<CatalogSearchWordsResult> addSearchWords({
    required String tenantId,
    required String concept,
    required List<String> words,
    String? missTerm,
    String? label,
  }) async {
    final result = await _client.rpc(
      'catalog_search_add_words_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_concept': concept,
        'p_words': words,
        'p_kind': 'part',
        'p_miss_term': missTerm,
        'p_label': label,
      },
    );
    return CatalogSearchWordsResult.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }

  Future<bool> removeSearchWord({
    required String tenantId,
    required String concept,
    required String word,
  }) async {
    final result = await _client.rpc(
      'catalog_search_remove_word_v1',
      params: {'p_tenant_id': tenantId, 'p_concept': concept, 'p_word': word},
    );
    return (result as Map?)?['removed'] == true;
  }

  /// «Ignorar» a search, or ([ignored] false) open it again.
  Future<void> closeSearchMiss({
    required String tenantId,
    required String term,
    required bool ignored,
  }) async {
    await _client.rpc(
      'catalog_search_miss_close_v1',
      params: {'p_tenant_id': tenantId, 'p_term': term, 'p_ignored': ignored},
    );
  }
}
