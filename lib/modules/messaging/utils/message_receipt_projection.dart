import '../models/conversation.dart';
import '../models/message.dart';

const Map<String, int> _receiptRank = {
  'queued': 1,
  'accepted': 2,
  'sent': 3,
  'delivered': 4,
  'read': 5,
  // Terminal outcomes: a late, weaker read model must not hide them either.
  'failed': 6,
  'outcome_unknown': 6,
};

/// Order in which a provider receipt can advance. Unknown or absent is 0.
int receiptRank(String? status) =>
    _receiptRank[status?.trim().toLowerCase()] ?? 0;

String? _receiptOf(Message message) =>
    message.metadata['external_status']?.toString();

/// Un estado que sólo mueve los vistos. Un fallo trae su motivo en el mensaje.
bool isPlainReceipt(String status) =>
    const {'accepted', 'sent', 'delivered', 'read'}.contains(status);

/// El mensaje con el visto que dice la señal, sin leerlo otra vez (2026-12-31:
/// un WhatsApp que sale se leía cuatro veces sólo por sus vistos).
///
/// Null si hay que leerlo: falló, todavía no trae el número que le puso el
/// proveedor, o el estado no avanzó y entonces cambió otra cosa.
Message? paintedReceipt(Message message, String status) {
  final known = message.metadata['external_message_id']?.toString() ?? '';
  if (known.isEmpty ||
      !isPlainReceipt(status) ||
      receiptRank(status) <= receiptRank(_receiptOf(message))) {
    return null;
  }
  return message.withMetadata({...message.metadata, 'external_status': status});
}

/// Lo mismo en la fila de la bandeja, si ése es su último mensaje.
Conversation paintedInboxReceipt(Conversation chat, String status) =>
    projectLatestMessageReceipt(
      chat,
      Message(
        id: chat.lastMessageId ?? '',
        conversationId: chat.id,
        senderId: chat.lastMessageSenderId,
        content: chat.lastMessageContent ?? '',
        type: chat.lastMessageType ?? 'text',
        metadata: {
          ...chat.lastMessageMetadata,
          'message_direction': chat.lastMessageDirection,
          'external_status': status,
        },
        createdAt: chat.lastMessageAt ?? chat.updatedAt,
        messageSequence: chat.lastMessageSequence,
        isMe: chat.lastMessageIsMine,
      ),
    );

/// Una lectura que salió antes del último visto no lo devuelve.
Message keepStrongerReceipt(Message read, Message? shown) {
  final status = shown == null ? null : _receiptOf(shown);
  return status != null &&
          isPlainReceipt(status) &&
          receiptRank(status) > receiptRank(_receiptOf(read))
      ? read.withMetadata({...read.metadata, 'external_status': status})
      : read;
}

/// Projects the authoritative latest message into one inbox row without
/// changing conversation activity ordering or unrelated unread/context state.
///
/// A read model can answer late. An older latest message, or the same message
/// with a weaker receipt, never moves the tile backwards: the owner watched a
/// tile go 1 → 2 → 1 → 2 checks while a reload started before "delivered"
/// landed after it (2026-09-03).
Conversation projectLatestMessageReceipt(
  Conversation conversation,
  Message latestMessage,
) {
  if (conversation.id != latestMessage.conversationId) return conversation;

  final currentSequence = conversation.lastMessageSequence;
  final nextSequence = latestMessage.messageSequence;
  if (currentSequence != null &&
      nextSequence != null &&
      nextSequence < currentSequence) {
    return conversation;
  }

  final incomingStatus = latestMessage.metadata['external_status']?.toString();
  final keepsCurrentReceipt = conversation.lastMessageId == latestMessage.id &&
      receiptRank(conversation.lastMessageExternalStatus) >
          receiptRank(incomingStatus);

  return Conversation(
    id: conversation.id,
    type: conversation.type,
    channel: conversation.channel,
    isGroup: conversation.isGroup,
    counterpartyType: conversation.counterpartyType,
    status: conversation.status,
    title: conversation.title,
    contextType: conversation.contextType,
    contextId: conversation.contextId,
    updatedAt: conversation.updatedAt,
    lastMessageAt: latestMessage.createdAt,
    staffLastReadAt: conversation.staffLastReadAt,
    staffLastReadMessageSequence: conversation.staffLastReadMessageSequence,
    lastMessageId: latestMessage.id,
    lastMessageSequence: latestMessage.messageSequence,
    lastMessageContent: latestMessage.content,
    lastMessageType: latestMessage.type,
    lastMessageMetadata: keepsCurrentReceipt
        ? conversation.lastMessageMetadata
        : latestMessage.metadata,
    lastMessageIsMine: latestMessage.isMe,
    lastMessageSenderId: latestMessage.senderId,
    lastMessageDirection:
        latestMessage.metadata['message_direction']?.toString(),
    lastMessageExternalStatus: keepsCurrentReceipt
        ? conversation.lastMessageExternalStatus
        : incomingStatus,
    unreadCount: conversation.unreadCount,
    participantIds: conversation.participantIds,
    createdBy: conversation.createdBy,
    creatorName: conversation.creatorName,
    contextHint: conversation.contextHint,
    taskThreadContexts: conversation.taskThreadContexts,
  );
}
