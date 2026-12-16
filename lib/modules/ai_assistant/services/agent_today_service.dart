import 'package:supabase_flutter/supabase_flutter.dart';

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

  /// Las de hoy: la base pone hasta tres por día.
  Future<List<AgentTodayQuestion>> loadQuestions() async {
    final raw = await _supabase.rpc('shop_manual_questions_today_v1');
    return [
      if (raw is List)
        for (final entry in raw)
          if (AgentTodayQuestion.fromMap(entry) case final question?) question,
    ];
  }

  /// Sin respuesta es «no sé»: la pregunta no vuelve.
  Future<void> answerQuestion(String id, String? answer) =>
      _supabase.rpc('answer_shop_manual_question_v1', params: {
        'p_id': id,
        'p_answer': answer,
      });

  /// Lo que se vio en el estante de un insumo.
  Future<void> checkShelf(String needKey, StockSeen seen) =>
      _supabase.rpc('stock_need_check_v1', params: {
        'p_key': needKey,
        'p_seen': seen.code,
      });
}
