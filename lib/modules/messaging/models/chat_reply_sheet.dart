import 'package:flutter/foundation.dart';

import 'message.dart';

// Lo que se necesita para contestar un chat sin salir de «Hoy», como lo dicen
// `chat_reply_sheet_v1` y `chat_reply_propose_v1` (20261231128000).

String? _text(Object? raw) {
  final text = raw is String ? raw.trim() : '';
  return text.isEmpty ? null : text;
}

DateTime? _instant(Object? raw) =>
    raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

/// Un mensaje del chat y quién lo dijo.
@immutable
class ChatReplyMessage {
  const ChatReplyMessage({
    required this.message,
    required this.fromCustomer,
    this.by,
    this.isAutomatic = false,
    this.isSticker = false,
  });

  /// Con su foto o su audio, como lo lee el chat.
  final Message message;
  final bool fromCustomer;

  /// Quién del taller lo escribió. Nulo si fue el cliente o salió solo.
  final String? by;
  final bool isAutomatic;
  final bool isSticker;

  bool get isAudio => isAudioMessage(message.type, message.metadata);
  bool get isPhoto => message.type == 'image' && !isSticker;

  /// Un audio se lee por lo que dijo.
  String? get text => _text(message.transcript) ?? _text(message.content);

  static ChatReplyMessage? fromMap(Object? raw) {
    if (raw is! Map || raw['id'] is! String || raw['created_at'] is! String) {
      return null;
    }
    return ChatReplyMessage(
      message: Message.fromJson(raw.cast<String, dynamic>()),
      fromCustomer: raw['from_customer'] == true,
      by: _text(raw['by']),
      isAutomatic: raw['automatic'] == true,
      isSticker: raw['sticker'] == true,
    );
  }
}

/// Algo del catálogo que Claude miró para contestar.
@immutable
class ChatReplyProduct {
  const ChatReplyProduct({required this.name, this.price, this.left});

  final String name;
  final int? price;

  /// Cuántos quedan. Nulo: es un servicio, o no se le lleva la cuenta.
  final int? left;

  static ChatReplyProduct? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    return name == null
        ? null
        : ChatReplyProduct(
            name: name,
            price: (raw['price'] as num?)?.round(),
            left: (raw['left'] as num?)?.round(),
          );
  }
}

/// La respuesta que Claude deja escrita. La lee, la cambia y la manda una
/// persona.
@immutable
class ChatReplyProposal {
  const ChatReplyProposal({
    this.text,
    this.products = const [],
    this.isWriting = false,
  });

  /// Nulo: no hay nada que proponer, o todavía la escribe.
  final String? text;
  final List<ChatReplyProduct> products;
  final bool isWriting;

  /// Donde falta algo que sólo sabe quien la manda.
  static final blank = RegExp('_{2,}');

  static ChatReplyProposal? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return ChatReplyProposal(
      text: raw['state'] == 'ready' ? _text(raw['text']) : null,
      isWriting: raw['state'] == 'writing',
      products: [
        for (final product in raw['products'] as List? ?? const [])
          if (ChatReplyProduct.fromMap(product) case final product?) product,
      ],
    );
  }
}

@immutable
class ChatReplySheet {
  const ChatReplySheet({
    required this.conversationId,
    required this.channel,
    this.phone,
    this.name,
    this.inboundAt,
    this.until,
    this.canWrite = true,
    this.messages = const [],
    this.proposes = false,
    this.proposal,
  });

  final String conversationId;

  /// `whatsapp`, `instagram`, `facebook_messenger` o `website_portal`.
  final String channel;

  /// A qué número sale, si es por WhatsApp.
  final String? phone;
  final String? name;

  /// Su último mensaje.
  final DateTime? inboundAt;

  /// Hasta cuándo el canal deja escribirle libremente. Nulo: no tiene límite.
  final DateTime? until;
  final bool canWrite;
  final List<ChatReplyMessage> messages;

  /// Se le puede pedir a Claude una respuesta.
  final bool proposes;
  final ChatReplyProposal? proposal;

  bool get isWhatsApp => channel == 'whatsapp';
  bool get isMeta => channel == 'instagram' || channel == 'facebook_messenger';

  /// Pasaron las 24 horas: sólo sale una plantilla, desde el chat.
  bool isClosed(DateTime now) =>
      !canWrite ||
      (isWhatsApp && phone == null) ||
      ((isWhatsApp || isMeta) && !(until?.isAfter(now) ?? false));

  static ChatReplySheet? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final channel = _text(raw['channel']);
    if (id == null || channel == null) return null;
    return ChatReplySheet(
      conversationId: id,
      channel: channel,
      phone: _text(raw['phone']),
      name: _text(raw['name']),
      inboundAt: _instant(raw['inbound_at']),
      until: _instant(raw['until']),
      canWrite: raw['can_write'] != false,
      messages: [
        for (final message in raw['messages'] as List? ?? const [])
          if (ChatReplyMessage.fromMap(message) case final message?) message,
      ],
      proposes: raw['proposes'] == true,
      proposal: ChatReplyProposal.fromMap(raw['proposal']),
    );
  }
}
