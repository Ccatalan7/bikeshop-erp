/// Lo que dijo una nota de voz, transcrito por la base a los pocos segundos
/// de llegar (`metadata.transcript`, migración 20261230020000).
String? audioTranscript(Map<String, dynamic> metadata) {
  final heard = metadata['transcript'];
  final text = heard is Map ? heard['text']?.toString().trim() : null;
  return text == null || text.isEmpty ? null : text;
}

/// Un audio, venga como venga guardado: `type` dice «file» y el formato, el
/// resto.
bool isAudioMessage(String? type, Map<String, dynamic> metadata) =>
    type == 'audio' ||
    (metadata['content_type'] ?? metadata['contentType'])
            ?.toString()
            .toLowerCase()
            .startsWith('audio/') ==
        true;

class Message {
  final String id;
  final String conversationId;
  final String? senderId;
  final String content;
  final String type; // 'text', 'image', 'file', 'system'
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final int? messageSequence;
  final String? threadRootMessageId;
  final bool isMe; // Helper for UI

  Message({
    required this.id,
    required this.conversationId,
    this.senderId,
    required this.content,
    required this.type,
    required this.metadata,
    required this.createdAt,
    this.messageSequence,
    this.threadRootMessageId,
    this.isMe = false,
  });

  /// Lo que dijo, si es una nota de voz que ya se transcribió.
  String? get transcript => audioTranscript(metadata);

  /// La transcripción puede tener palabras mal entendidas.
  bool get transcriptDoubtful {
    final heard = metadata['transcript'];
    return heard is Map && heard['quality'] != null;
  }

  /// Salió de la caja y el servidor todavía no dice nada de él.
  bool get isLeaving =>
      messageSequence == null &&
      id.startsWith('temp-') &&
      metadata['pending'] != false &&
      metadata['external_status'] == null;

  /// El mismo mensaje con otros datos (un visto que avanzó).
  Message withMetadata(Map<String, dynamic> metadata) => Message(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        content: content,
        type: type,
        metadata: metadata,
        createdAt: createdAt,
        messageSequence: messageSequence,
        threadRootMessageId: threadRootMessageId,
        isMe: isMe,
      );

  bool get isThreadReply => threadRootMessageId != null;
  bool get isTopLevelMessage => threadRootMessageId == null;

  /// Row shape [Message.fromJson] reads back, for the on-device history.
  Map<String, dynamic> toJson() => {
        'id': id,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'content': content,
        'type': type,
        'metadata': metadata,
        'created_at': createdAt.toUtc().toIso8601String(),
        'message_sequence': messageSequence,
        'thread_root_message_id': threadRootMessageId,
      };

  factory Message.fromJson(Map<String, dynamic> json, {String? currentUserId}) {
    final metadata = Map<String, dynamic>.from(
      (json['metadata'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
    final externalStatus = json['external_status'];
    if (externalStatus != null) {
      metadata['external_status'] = externalStatus;
    }
    final externalProvider = json['external_provider'];
    if (externalProvider != null) {
      metadata['external_provider'] = externalProvider;
    }
    final messageDirection = json['message_direction'];
    if (messageDirection != null) {
      metadata['message_direction'] = messageDirection;
    }
    final externalMessageId = json['external_message_id'];
    if (externalMessageId != null) {
      metadata['external_message_id'] = externalMessageId;
    }

    return Message(
      id: json['id'],
      conversationId: json['conversation_id'],
      senderId: json['sender_id'],
      content: json['content'] ?? '',
      type: json['type'] ?? 'text',
      metadata: metadata,
      createdAt: DateTime.parse(json['created_at']).toLocal(),
      messageSequence: switch (json['message_sequence']) {
        int value => value,
        num value => value.toInt(),
        final value when value != null => int.tryParse(value.toString()),
        _ => null,
      },
      threadRootMessageId: json['thread_root_message_id']?.toString() ??
          metadata['thread_root_message_id']?.toString(),
      isMe: currentUserId != null && json['sender_id'] == currentUserId,
    );
  }
}

/// Canonical order inside one conversation.
///
/// Server messages use their durable per-conversation sequence. Lo que está
/// saliendo ([Message.isLeaving]) va después de todo lo guardado: su hora es la
/// del teléfono, y con el reloj atrasado aparecía arriba de lo que estaba
/// contestando. Other rows without a sequence fall back deterministically to
/// timestamp and ID.
int compareMessageTimelineOrder(Message a, Message b) {
  if (a.conversationId == b.conversationId) {
    final one = a.messageSequence, other = b.messageSequence;
    if (one != null && other != null) {
      final sequenceOrder = one.compareTo(other);
      if (sequenceOrder != 0) return sequenceOrder;
    } else if (one != null && b.isLeaving) {
      return -1;
    } else if (other != null && a.isLeaving) {
      return 1;
    }
  }

  final timestampOrder = a.createdAt.compareTo(b.createdAt);
  if (timestampOrder != 0) return timestampOrder;
  return a.id.compareTo(b.id);
}
