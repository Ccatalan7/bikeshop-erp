import 'package:supabase_flutter/supabase_flutter.dart';

import '../../bikeshop/services/quick_review_service.dart';
import '../../purchases/models/stock_need.dart' show StockSeen;
import '../models/agent_today.dart';

/// Lee «Hoy» y anota lo que una persona hizo con cada cosa (20261216150000).
/// Las acciones mismas van por el comando de siempre de cada módulo.
class AgentTodayService {
  AgentTodayService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<AgentToday> load() async {
    final today = AgentToday.fromMap(await _supabase.rpc('agent_today_v1'));
    if (today == null) {
      throw const FormatException('agent_today_v1 sin un día');
    }
    return today;
  }

  Future<List<QuickReviewTask>> quickReviews() =>
      QuickReviewService.shared.today();

  Future<void> mark(
    AgentTodayItem item,
    AgentTodayDecision decision, {
    DateTime? until,
  }) =>
      _supabase.rpc('agent_today_mark_v1', params: {
        'p_key': item.key,
        'p_kind': item.kind.code,
        'p_decision': decision.code,
        'p_until': until?.toUtc().toIso8601String(),
      });

  /// Vuelve a abrir algo que se dio por hecho solo y no lo estaba. Claude no
  /// lo cierra otra vez.
  Future<void> reopen(String reopenId) =>
      _supabase.rpc('agent_open_reopen_v1', params: {'p_verdict_id': reopenId});

  /// Lo que se vio en el estante de un insumo.
  Future<void> checkShelf(String needKey, StockSeen seen) =>
      _supabase.rpc('stock_need_check_v1', params: {
        'p_key': needKey,
        'p_seen': seen.code,
      });
}
