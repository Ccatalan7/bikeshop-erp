import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/stock_count.dart';

/// Lo que se contó de un producto. [apart], lo de un trabajo abierto: está en
/// una bici sin facturar, o es negativo y ya se facturó.
typedef StockCount = ({StockCountItem item, int shelf, int apart});

/// Lee y guarda los conteos de la bodega (20261218014700).
class StockCountService {
  StockCountService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sube con cada conteo: «Hoy» y lo que falta pedir se leen de nuevo.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// La hoja de [group]; sin él, la que toca.
  Future<StockCountSheet> sheet({String? group}) async =>
      StockCountSheet.fromMap(await _supabase.rpc<Object?>(
        'stock_count_v1',
        params: {'p_group': group},
      ));

  /// Guarda lo contado. Con la misma [operationKey], un segundo envío no cuenta
  /// dos veces.
  Future<StockCountSaved> save({
    required String operationKey,
    required String group,
    required List<StockCount> counts,
  }) async {
    final saved = StockCountSaved.fromMap(await _supabase.rpc<Object?>(
      'stock_count_save_v1',
      params: {
        'p_group': group,
        'p_counts': [
          for (final counted in counts)
            {
              'id': counted.item.id,
              'seen': counted.item.seen,
              'count': counted.shelf + counted.apart,
              if (counted.apart != 0) 'apart': counted.apart,
            },
        ],
        'p_operation_key': operationKey,
      },
    ));
    changes.value++;
    return saved;
  }
}
