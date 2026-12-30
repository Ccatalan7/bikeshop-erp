import 'dart:async';

import 'package:vinabike_erp/modules/messaging/models/chat_reply_sheet.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_reply_service.dart';

/// Contesta como `chat_reply_*_v1` (20261231128000) y anota lo que se manda, sin
/// que salga nada. Los chats son inventados.
class FakeChatReplyService extends ChatReplyService {
  FakeChatReplyService(this.chats);

  /// Cada chat por su id. Sin él, esta base no lo sabe leer.
  final Map<String, Map<String, Object?>> chats;

  /// Lo que propone Claude. Nulo: nada.
  Map<String, Object?>? proposal;

  /// Lo detiene mientras la escribe.
  Completer<void>? writing;
  int asked = 0;

  /// En qué queda cada envío, en orden. Sin nada, sale.
  final List<ChatReplySent> results = [];

  /// Sin conexión: el envío no contesta hasta que se complete.
  Completer<ChatReplySent>? held;

  /// `llave · texto`.
  final List<String> sent = [];
  void Function()? onSent;

  @override
  Future<ChatReplySheet?> load(String conversationId) async =>
      ChatReplySheet.fromMap(chats[conversationId]);

  @override
  Future<ChatReplyProposal?> propose(
    String conversationId, {
    required bool Function() isWanted,
  }) async {
    asked++;
    await writing?.future;
    return isWanted() ? ChatReplyProposal.fromMap(proposal) : null;
  }

  @override
  Future<ChatReplySent> send(
    ChatReplySheet sheet,
    String text, {
    required String key,
  }) async {
    sent.add('$key · $text');
    final result = held == null
        ? (results.isEmpty ? ChatReplySent.sent : results.removeAt(0))
        : await held!.future;
    if (result == ChatReplySent.sent) onSent?.call();
    return result;
  }
}
