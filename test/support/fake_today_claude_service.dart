import 'package:vinabike_erp/modules/ai_assistant/models/today_claude.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/today_claude_service.dart';
import 'package:vinabike_erp/shared/services/whatsapp_send_receipt.dart';

/// Responde como `today_claude_take_v1` y las de al lado (20261231218000) sin una
/// base.
class FakeTodayClaudeService implements TodayClaudeService {
  final asked = <({List<TodayClaudeAsk> asks, String? note})>[];
  final dropped = <String>[];
  final added = <({String id, Set<int> without})>[];
  final takenOut = <String>[];
  final sent = <({String jobId, String? chatId})>[];

  /// Por qué no toma cada una, por su llave.
  final refusals = <String, String>{};
  int total = 0;
  Object? error;
  JobQuoteSendResult answer = JobQuoteSendResult.fromResponse(
      const {'ok': true, 'accepted': true, 'message_id': 'm1'});

  @override
  Future<TodayClaudeTaken> take(
    List<TodayClaudeAsk> asks, {
    String? note,
  }) async {
    if (error case final error?) throw error;
    asked.add((asks: asks, note: note));
    return TodayClaudeTaken(
      works: [
        for (final ask in asks)
          if (!refusals.containsKey(ask.key))
            TodayClaudeWork(
              id: 'w-${ask.key}',
              key: ask.key,
              kind: ask.kind,
              state: TodayClaudeState.working,
            ),
      ],
      refused: [
        for (final ask in asks)
          if (refusals[ask.key] case final why?) why,
      ],
    );
  }

  @override
  Future<void> drop(List<String> workIds) async {
    if (error case final error?) throw error;
    dropped.addAll(workIds);
  }

  @override
  Future<int> addToJob(String workId, {Set<int> without = const {}}) async {
    if (error case final error?) throw error;
    added.add((id: workId, without: without));
    return total;
  }

  @override
  Future<void> takeOut(String workId) async {
    if (error case final error?) throw error;
    takenOut.add(workId);
  }

  @override
  Future<JobQuoteSendResult> sendQuote(String jobId, {String? chatId}) async {
    sent.add((jobId: jobId, chatId: chatId));
    return answer;
  }
}
