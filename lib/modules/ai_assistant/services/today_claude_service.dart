import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../models/today_claude.dart';

/// Lo que se le pasa a Claude desde «Hoy», y lo que se hace con lo que dejó
/// (20261231218000).
class TodayClaudeService {
  TodayClaudeService({SupabaseClient? client}) : _client = client;

  static TodayClaudeService shared = TodayClaudeService();

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Le pasa [asks]. La base dice cuáles tomó y por qué no las demás. Repetirlo
  /// no lo hace dos veces.
  Future<TodayClaudeTaken> take(
    List<TodayClaudeAsk> asks, {
    String? note,
  }) async {
    final answer = await _supabase.rpc('today_claude_take_v1', params: {
      'p_items': [for (final ask in asks) ask.toMap(note: note)],
    });
    return TodayClaudeTaken.fromMap(answer as Map, asks);
  }

  /// Se le quitan: la fila vuelve a ser de todos.
  Future<void> drop(List<String> workIds) =>
      _supabase.rpc('today_claude_drop_v1', params: {'p_ids': workIds});

  /// Deja en el trabajo lo que armó, sin las líneas de [without] (desde 1).
  Future<int> addToJob(String workId, {Set<int> without = const {}}) async {
    final answer = await _supabase.rpc('today_claude_quote_add_v1', params: {
      'p_work_id': workId,
      'p_without': without.toList()..sort(),
    });
    return ((answer as Map)['total'] as num?)?.round() ?? 0;
  }

  /// Las saca del trabajo, mientras nadie las haya cambiado ni mandado.
  Future<void> takeOut(String workId) => _supabase
      .rpc('today_claude_quote_undo_v1', params: {'p_work_id': workId});

  /// El presupuesto de siempre, a su cliente: la única vía por la que sale uno.
  Future<JobQuoteSendResult> sendQuote(String jobId, {String? chatId}) =>
      WhatsAppService().sendJobQuote(jobId: jobId, conversationId: chatId);
}
