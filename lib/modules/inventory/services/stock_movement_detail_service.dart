import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/stock_movement_detail.dart';

/// Lee un movimiento de la bodega con su documento
/// (`stock_movement_detail_v1`, 20261214140000). Guarda lo leído mientras viva
/// la lista que lo abre: volver a una fila no espera otra vez al servidor.
class StockMovementDetailService {
  StockMovementDetailService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  final Map<String, StockMovementDetail> _loaded = {};
  final Map<String, Future<StockMovementDetail>> _loading = {};

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  /// Lo ya leído, o null.
  StockMovementDetail? peek(String movementId) => _loaded[movementId];

  Future<StockMovementDetail> load(String movementId) {
    final ready = _loaded[movementId];
    if (ready != null) return Future.value(ready);
    return _loading.putIfAbsent(movementId, () async {
      try {
        return _loaded[movementId] = await fetch(movementId);
      } finally {
        _loading.remove(movementId);
      }
    });
  }

  /// Un documento se abrió y pudo cambiar: lo guardado ya no vale.
  void forget() => _loaded.clear();

  Future<StockMovementDetail> fetch(String movementId) async {
    final result = await _db.rpc(
      'stock_movement_detail_v1',
      params: {'p_movement_id': movementId},
    );
    return StockMovementDetail.fromJson(
      Map<String, dynamic>.from(result as Map),
    );
  }
}
