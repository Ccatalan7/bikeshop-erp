import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/product_set_conversion.dart';

/// «Convertir en juego»: todo pasa por las funciones de la base
/// (20261212200000). La app no escribe stock, costo ni la composición del
/// juego por su cuenta.
class ProductSetConversionService {
  ProductSetConversionService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  /// Sube cada vez que una ficha se convierte: la ficha y la lista se recargan
  /// con esto.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<ProductSetConversionPreview> preview({
    required String productId,
    String? setId,
    List<Map<String, dynamic>>? pieces,
    String? query,
  }) async {
    final result = await _db.rpc(
      'product_set_conversion_preview_v1',
      params: {
        'p_product_id': productId,
        'p_set_id': setId,
        'p_pieces': pieces,
        'p_query': (query ?? '').trim().isEmpty ? null : query!.trim(),
      },
    );
    return ProductSetConversionPreview.fromJson(_map(result));
  }

  /// Arma el juego en la ficha [productId] con [pieces] en orden.
  /// [operationKey] la hace idempotente: un reintento no convierte dos veces.
  Future<ProductSetConversionResult> buildHere({
    required String productId,
    required String setType,
    required List<Map<String, dynamic>> pieces,
    required String operationKey,
    String? expectedUpdatedAt,
  }) {
    return _convert({
      'p_product_id': productId,
      'p_mode': ProductSetConversionMode.buildHere.wire,
      'p_set_id': null,
      'p_set_type': setType,
      'p_pieces': pieces,
      'p_expected_updated_at': expectedUpdatedAt,
      'p_operation_key': operationKey,
    });
  }

  /// Pasa las unidades de [productId] a las piezas del juego [setId] y la
  /// deja unida a él.
  Future<ProductSetConversionResult> joinExisting({
    required String productId,
    required String setId,
    required String operationKey,
    String? expectedUpdatedAt,
  }) {
    return _convert({
      'p_product_id': productId,
      'p_mode': ProductSetConversionMode.joinExisting.wire,
      'p_set_id': setId,
      'p_set_type': null,
      'p_pieces': null,
      'p_expected_updated_at': expectedUpdatedAt,
      'p_operation_key': operationKey,
    });
  }

  Future<ProductSetConversionResult> _convert(
    Map<String, dynamic> params,
  ) async {
    final result = await _db.rpc('convert_product_to_set_v1', params: params);
    final converted = ProductSetConversionResult.fromJson(_map(result));
    changes.value++;
    return converted;
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw StateError('Respuesta inesperada de la base');
  }
}
