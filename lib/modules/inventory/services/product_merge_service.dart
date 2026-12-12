import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/product_cost_card.dart';
import '../models/product_duplicate_group.dart';

/// Lectura de la tarjeta de costo, unión de fichas repetidas y su vuelta. Todo
/// pasa por funciones de la base (20261212000000, 20261212001000 y
/// 20261212003000): la app no escribe stock, costo ni códigos por su cuenta.
class ProductMergeService {
  ProductMergeService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  /// Sube cada vez que se une, se separa o se descarta un grupo. La franja de
  /// la lista y «Fichas repetidas» se recargan con esto, no con la vuelta de
  /// la navegación (que según el espacio de trabajo no siempre se espera).
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  @protected
  static void notifyChanged() => changes.value++;

  Future<ProductCostCard> loadCostCard(String productId) async {
    final result = await _db.rpc(
      'product_cost_card_v1',
      params: {'p_product_id': productId},
    );
    return ProductCostCard.fromJson(_map(result));
  }

  Future<ProductDuplicateGroups> loadDuplicateGroups() async {
    final result = await _db.rpc('product_duplicate_groups_v1');
    return ProductDuplicateGroups.fromJson(_map(result));
  }

  Future<ProductMergePreview> preview({
    required String survivorId,
    required List<String> memberIds,
  }) async {
    final result = await _db.rpc(
      'product_merge_preview_v1',
      params: {'p_survivor_id': survivorId, 'p_member_ids': memberIds},
    );
    return ProductMergePreview.fromJson(_map(result));
  }

  /// Une [memberIds] en [survivorId]. [websitePrice] null = igual a tienda.
  /// [operationKey] la hace idempotente: un reintento no une dos veces.
  Future<ProductMergeResult> merge({
    required String survivorId,
    required List<String> memberIds,
    required double? price,
    required double? websitePrice,
    required String operationKey,
  }) async {
    final result = await _db.rpc(
      'merge_products_v1',
      params: {
        'p_survivor_id': survivorId,
        'p_member_ids': memberIds,
        'p_price': price,
        'p_website_price': websitePrice,
        'p_operation_key': operationKey,
      },
    );
    final merged = ProductMergeResult.fromJson(_map(result));
    notifyChanged();
    return merged;
  }

  /// Separa [memberIds] de la unión [mergeId] (null = todas). [dismiss]: no
  /// son el mismo producto; si no, el grupo vuelve a «Por revisar» con
  /// [missing]. [operationKey] la hace idempotente.
  Future<ProductUnmergeResult> unmerge({
    required String mergeId,
    required List<String>? memberIds,
    required bool dismiss,
    required String operationKey,
    String? missing,
  }) async {
    final result = await _db.rpc(
      'unmerge_products_v1',
      params: {
        'p_merge_id': mergeId,
        'p_member_ids': memberIds,
        'p_decision': dismiss ? 'dismiss' : 'review',
        'p_missing': missing,
        'p_note': dismiss ? 'No son el mismo producto' : null,
        'p_operation_key': operationKey,
      },
    );
    final separated = ProductUnmergeResult.fromJson(_map(result));
    notifyChanged();
    return separated;
  }

  Future<void> dismissGroup(String groupId, {String? note}) async {
    await _db.rpc(
      'product_duplicate_group_dismiss_v1',
      params: {'p_group_id': groupId, 'p_note': note},
    );
    notifyChanged();
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw StateError('Respuesta inesperada de la base');
  }
}
