import '../../../shared/models/record_change.dart';
import '../../../shared/services/route_share_service.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import '../providers/chat_provider.dart';
import 'message_side.dart';

/// The last line of a conversation as every surface shows it: the inbox tile
/// and the daily summary say the same words for the same message.
///
/// On 2026-10-14 the inbox said «Claudio: Foto» and the summary «Tú: Imagen
/// enviada» for one photo a colleague sent: the summary called every outbound
/// message «Tú» and printed the media placeholder as text. One owner now.
///
/// Lo que nadie del taller escribió no lleva su nombre: «Vicente: Comprobante»
/// era un aviso, y «Tú: Hola…» lo contestó Claude (2026-12-31). [signed] en
/// `false`: quien la dibuja ya pone el signo ([conversationLastTypedByNobody]).
String conversationPreviewLine(
  Conversation conv,
  ChatProvider chat, {
  String fallback = '',
  bool signed = true,
}) {
  var preview = messagePreviewText(
    type: conv.lastMessageType,
    content: conv.lastMessageContent,
    metadata: conv.lastMessageMetadata,
  );
  if (preview.isEmpty) preview = fallback;
  if (preview.contains('vinabike://app/open') ||
      preview.contains('${RouteShareService.publicHost}'
          '${RouteShareService.publicOpenPath}') ||
      RouteShareService.isShareLink(preview)) {
    preview = 'Página compartida del ERP';
  }
  if (conversationLastTypedByNobody(conv, chat) case final actor?) {
    return signed && preview.isNotEmpty && actor.kind == ChangeActorKind.claude
        ? 'Claude: $preview'
        : preview;
  }
  if (conv.lastMessageIsMine && preview.isNotEmpty) {
    return 'Tú: $preview';
  }
  if (preview.isNotEmpty && conversationLastMessageIsFromBusiness(conv, chat)) {
    final senderId = conv.lastMessageSenderId;
    final name = senderId == null ? null : chat.tenantUserDisplayName(senderId);
    final first = name?.trim().split(RegExp(r'\s+')).first;
    return '${first?.isNotEmpty == true ? first : 'Viñabike'}: $preview';
  }
  return preview;
}

/// Un mensaje en una línea: sus palabras o, si no trae, qué es. Lo usan la
/// bandeja y la ficha de un trabajo en «Hoy».
String messagePreviewText({
  required String? type,
  required String? content,
  Map<String, dynamic> metadata = const {},
}) {
  final title = metadata['title']?.toString().trim();
  final String preview;
  if (metadata['share_kind'] == 'route' || metadata['route'] != null) {
    preview = title == null || title.isEmpty
        ? 'Página compartida del ERP'
        : 'Página compartida: $title';
  } else if (isAudioMessage(type, metadata)) {
    // Una nota de voz dice lo que se habló, no el nombre de su archivo.
    preview = audioTranscript(metadata) ?? 'Nota de voz';
  } else {
    final words = content?.trim() ?? '';
    final caption = metadata['caption']?.toString().trim() ?? '';
    preview = switch (type) {
      // Una foto con texto muestra el texto: es lo que el contacto dijo.
      'image' => caption.isNotEmpty
          ? caption
          : words.isNotEmpty && !_genericMediaTexts.contains(words)
              ? words
              : 'Foto',
      'file' => metadata['filename']?.toString().trim().isNotEmpty == true
          ? 'Archivo: ${metadata['filename']}'
          : 'Archivo adjunto',
      'action_request' =>
        title == null || title.isEmpty ? 'Solicitud interactiva' : title,
      'system' => words.isEmpty ? 'Actualización del chat' : words,
      _ => words,
    };
  }
  return preview.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Claude o un aviso que salió solo, si la última línea es de ellos.
ChangeActor? conversationLastTypedByNobody(
  Conversation conv,
  ChatProvider chat,
) =>
    conversationLastMessageIsFromBusiness(conv, chat)
        ? nobodyTyped(conv.lastMessageMetadata)
        : null;

/// La última línea la escribió Viñabike —yo o un compañero—: lleva sus
/// checks y su firma, no se lee como si la hubiera escrito el contacto.
bool conversationLastMessageIsFromBusiness(
  Conversation conv,
  ChatProvider chat,
) {
  if (conv.lastMessageIsMine) return true;
  if (!conv.isSupport || conv.lastMessageType == 'system') return false;
  final direction = conv.lastMessageDirection;
  if (direction == 'outbound') return true;
  if (direction == 'inbound') return false;
  final senderId = conv.lastMessageSenderId;
  return senderId != null && chat.isTenantStaffUser(senderId);
}

const Set<String> _genericMediaTexts = {
  'Imagen enviada',
  'Imagen adjunta',
  'Imagen recibida',
  'Foto',
};
