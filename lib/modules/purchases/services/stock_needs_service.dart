import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/stock_need.dart';

/// Lee y decide lo que no puede faltar (20261216190000 y 20261216193000).
/// Ajustar un stock va por el comando de siempre del inventario.
class StockNeedsService {
  StockNeedsService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<StockNeeds> load() async {
    final needs = StockNeeds.fromMap(await _supabase.rpc('stock_needs_v1'));
    if (needs == null) throw const FormatException('stock_needs_v1 sin lista');
    return needs;
  }

  /// Sin ritmo, mínimo ni nota vuelve a lo calculado.
  Future<void> decide(
    String key, {
    StockRhythm? rhythm,
    int? minUnits,
    String? note,
  }) =>
      _supabase.rpc('stock_need_decide_v1', params: {
        'p_key': key,
        'p_rhythm': rhythm?.code,
        'p_min_units': minUnits,
        'p_note': note,
      });

  Future<void> check(String key, StockSeen seen) =>
      _supabase.rpc('stock_need_check_v1', params: {
        'p_key': key,
        'p_seen': seen.code,
      });

  /// Anota lo pedido. Con un chat cuenta desde que sale el mensaje; sin chat,
  /// al tiro. Devuelve los ids, para deshacerlo con [cancelAsks].
  Future<List<String>> ask(
    String supplierId,
    Map<String, int> quantities, {
    String? conversationId,
  }) async {
    final ids = await _supabase.rpc('stock_need_ask_v1', params: {
      'p_supplier_id': supplierId,
      'p_lines': [
        for (final MapEntry(key: productId, value: quantity)
            in quantities.entries)
          {'product_id': productId, 'quantity': quantity},
      ],
      'p_conversation_id': conversationId,
    });
    return [
      if (ids is List)
        for (final id in ids) id.toString()
    ];
  }

  Future<void> cancelAsks(List<String> ids) =>
      _supabase.rpc('stock_need_ask_cancel_v1', params: {'p_ids': ids});
}
