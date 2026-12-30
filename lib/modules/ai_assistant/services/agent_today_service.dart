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

  /// Quién tiene cada fila, y si alguien decidió algo desde [since].
  Future<AgentTodayMarks> marksSince(DateTime since) async {
    final marks = AgentTodayMarks.fromMap(await _supabase.rpc(
        'agent_today_marks_v1',
        params: {'p_since': since.toUtc().toIso8601String()}));
    if (marks == null) {
      throw const FormatException('agent_today_marks_v1 sin respuesta');
    }
    return marks;
  }

  Future<List<QuickReviewTask>> quickReviews() =>
      QuickReviewService.shared.today();

  /// Lo que se decide de una fila vale para las iguales que lleva dentro
  /// ([AgentTodayItem.same]); abrirla o usar su botón es sólo de ella.
  Future<void> mark(
    AgentTodayItem item,
    AgentTodayDecision decision, {
    DateTime? until,
    String? note,
  }) async {
    final keys = switch (decision) {
      AgentTodayDecision.opened || AgentTodayDecision.acted => [item.key],
      _ => item.allKeys,
    };
    for (final key in keys) {
      await _supabase.rpc('agent_today_mark_v1', params: {
        'p_key': key,
        'p_kind': item.kind.code,
        'p_decision': decision.code,
        'p_until': until?.toUtc().toIso8601String(),
        // Por qué no corresponde: con eso la lista aprende qué no mostrar.
        if (note != null) 'p_note': note,
      });
    }
  }

  /// La deja esperando que pase algo; la base la trae de vuelta cuando pasa, o
  /// en su tope (20261231211000).
  Future<void> waitFor(List<AgentTodayItem> items, AgentTodayWait wait) =>
      _supabase.rpc('agent_today_wait_v1', params: {
        'p_items': [
          for (final item in items)
            for (final key in item.allKeys)
              {'key': key, 'kind': item.kind.code},
        ],
        'p_wait': wait.toMap(),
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
