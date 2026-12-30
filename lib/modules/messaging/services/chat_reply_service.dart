import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/whatsapp_service.dart';
import '../models/chat_reply_sheet.dart';
import 'messaging_service.dart';
import 'meta_messaging_service.dart';

/// En qué quedó un mensaje que se mandó desde «Hoy».
enum ChatReplySent {
  sent,

  /// Se cerró la ventana de 24 horas: sólo sale una plantilla, desde el chat.
  closed,

  /// No llegó la confirmación del canal: se mira en el chat antes de repetirlo.
  unsure,
  failed,
}

/// Contestar un chat sin abrirlo: lo último que se dijo, una respuesta escrita
/// por Claude para que una persona la revise, y el envío por el mismo camino del
/// chat. Nada sale sin que alguien apriete «Enviar».
class ChatReplyService {
  ChatReplyService({
    SupabaseClient? client,
    WhatsAppService Function()? whatsApp,
    MetaMessagingService Function()? meta,
    MessagingService Function()? portal,
  })  : _client = client,
        _whatsApp = whatsApp ?? WhatsAppService.new,
        _meta = meta ?? MetaMessagingService.new,
        _portal = portal ?? MessagingService.new;

  /// Una prueba pone el suyo.
  static ChatReplyService shared = ChatReplyService();

  final SupabaseClient? _client;
  final WhatsAppService Function() _whatsApp;
  final MetaMessagingService Function() _meta;
  final MessagingService Function() _portal;

  /// Cada cuánto se pregunta si Claude ya escribió, y hasta cuándo: casi siempre
  /// son unos cinco segundos.
  static const _every = Duration(milliseconds: 1300);
  static const _patience = Duration(seconds: 30);

  Future<Object?> _ask(String command, String conversationId) =>
      (_client ?? Supabase.instance.client)
          .rpc<Object?>(command, params: {'p_conversation_id': conversationId});

  /// Nulo si no se pudo leer: se contesta en el chat, como siempre.
  Future<ChatReplySheet?> load(String conversationId) async {
    try {
      return ChatReplySheet.fromMap(
          await _ask('chat_reply_sheet_v1', conversationId));
    } catch (error) {
      debugPrint('[ChatReply] sheet not read: $error');
      return null;
    }
  }

  /// Espera a que Claude la escriba. Nulo si no propone nada, si se demora o si
  /// [isWanted] dice que ya no hace falta.
  Future<ChatReplyProposal?> propose(
    String conversationId, {
    required bool Function() isWanted,
  }) async {
    final since = DateTime.now();
    try {
      while (isWanted()) {
        final proposal = ChatReplyProposal.fromMap(
            await _ask('chat_reply_propose_v1', conversationId));
        if (proposal == null || !proposal.isWriting) return proposal;
        if (DateTime.now().difference(since) > _patience) return null;
        await Future<void>.delayed(_every);
      }
    } catch (error) {
      debugPrint('[ChatReply] no proposal: $error');
    }
    return null;
  }

  /// La llave de un envío. Empieza como las del chat: por ella la base sabe que
  /// lo escribió una persona y deja de esperar respuesta
  /// (`chat_message_class_internal`).
  static String newKey(ChatReplySheet sheet) => [
        'temp',
        if (sheet.isWhatsApp) 'wa',
        if (sheet.isMeta) 'meta',
        const Uuid().v4(),
      ].join('-');

  /// La misma [key] en cada reintento del mismo texto es un solo mensaje.
  Future<ChatReplySent> send(
    ChatReplySheet sheet,
    String text, {
    required String key,
  }) async {
    if (sheet.isWhatsApp) {
      final receipt = await _whatsApp().sendMessage(
        customerPhone: sheet.phone!,
        message: text,
        contactName: sheet.name,
        conversationId: sheet.conversationId,
        lastInboundAt: sheet.inboundAt,
        clientMessageId: key,
        // Sin ventana no se manda otra cosa en su lugar.
        allowTemplateFallback: false,
      );
      if (receipt.isSuccess) return ChatReplySent.sent;
      if (receipt.errorRequiresCustomerReply) return ChatReplySent.closed;
      return receipt.unsafeToFallback
          ? ChatReplySent.unsure
          : ChatReplySent.failed;
    }
    if (sheet.isMeta) {
      final receipt = await _meta().sendText(
        conversationId: sheet.conversationId,
        message: text,
        clientMessageId: key,
      );
      return switch (receipt.outcome) {
        MetaSendOutcome.accepted => ChatReplySent.sent,
        MetaSendOutcome.outcomeUnknown => ChatReplySent.unsure,
        MetaSendOutcome.rejected => receipt.replyWindowClosed
            ? ChatReplySent.closed
            : ChatReplySent.failed,
      };
    }
    try {
      await _portal().sendMessage(
        conversationId: sheet.conversationId,
        content: text,
        metadata: {'client_message_id': key},
      );
      return ChatReplySent.sent;
    } on PostgrestException catch (error) {
      // Ya estaba: la respuesta del primer envío se perdió en el camino.
      return error.code == '23505' ? ChatReplySent.sent : ChatReplySent.failed;
    } catch (error) {
      debugPrint('[ChatReply] portal: $error');
      return ChatReplySent.failed;
    }
  }
}
