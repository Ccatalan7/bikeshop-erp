import '../../../shared/models/record_change.dart';
import '../models/conversation.dart';
import '../models/message.dart';

/// Whether [message] was written by Viñabike — by anyone on the team — and
/// not by the customer or supplier on the other end of the conversation.
///
/// **Por qué (dueño, 2026-10-08).** «Todos los trabajadores deberíamos ser
/// Viñabike - (nombre del usuario) y todos ir con nuestros mensajes a la
/// derecha». La burbuja se decidía con `sender_id == yo`: lo que escribía un
/// compañero —o el mismo dueño desde otra cuenta— caía a la izquierda con su
/// nombre, sin checks, como un chat de grupo. Con un cliente o un proveedor
/// hay dos lados, Viñabike y el contacto; un chat interno sigue siendo de
/// personas.
bool isWrittenByBusiness(
  Message message,
  Conversation conversation, {
  bool Function(String userId)? isStaffUser,
}) {
  if (message.isMe) return true;
  if (!conversation.isSupport) return false;
  if (message.type == 'system') return false;
  final direction = message.metadata['message_direction']?.toString();
  if (direction == 'outbound') return true;
  if (direction == 'inbound') return false;
  // El portal web no marca dirección: quien escribe es un miembro del equipo
  // o el cliente con su propia cuenta.
  final senderId = message.senderId;
  if (senderId == null || senderId.isEmpty) return false;
  return isStaffUser?.call(senderId) ?? false;
}

/// Lo que llegó del otro lado, para contar la ventana de 24 horas. El portal
/// web no marca dirección: ahí un mensaje sin persona es del cliente. Uno que
/// salió del taller nunca lo es, aunque no diga quién lo escribió: así llega lo
/// que se contesta desde la app de Instagram (R-203).
bool cameFromContact({
  required String? direction,
  required String? senderId,
  required String? type,
  required String content,
}) {
  if (direction == 'inbound') return true;
  if (direction == 'outbound') return false;
  return senderId == null && type != 'system' && content.trim().isNotEmpty;
}

/// Quién puso un mensaje que nadie del taller escribió: Claude, que contestó
/// solo, o un aviso del taller, la respuesta a un botón o el pedido de una
/// reseña (`system`). Salen con la cuenta de quien los prendió o de quien movió
/// el trabajo, y su nombre ahí no es cierto. El presupuesto y un cambio por
/// aprobar los manda alguien. `null`: lo escribió una persona.
ChangeActor? nobodyTyped(Map<String, dynamic> metadata) {
  final source = metadata['source']?.toString();
  final clientId = metadata['client_message_id']?.toString() ?? '';
  if (source == 'claude_after_hours' || clientId.startsWith('after-hours:')) {
    return const ChangeActor(kind: ChangeActorKind.claude);
  }
  final alone = switch (source) {
    'workshop_notice' => !const {
        'workshop_quote_ready',
        'workshop_change_approval',
      }.contains(metadata['template_purpose']?.toString()),
    'workshop_card_reply' ||
    'workshop_quote_confirmation' ||
    'review_request' =>
      true,
    _ => false,
  };
  return alone ? const ChangeActor(kind: ChangeActorKind.system) : null;
}

/// Lo mandó Claude solo, porque nadie había contestado (20261211234457): sale
/// con la cuenta de quien lo prendió, pero en el chat no lo firma esa persona.
bool isClaudeAfterHoursReply(Message message) =>
    nobodyTyped(message.metadata)?.kind == ChangeActorKind.claude;

/// Un aviso que salió solo.
bool wentOutByItself(Message message) =>
    nobodyTyped(message.metadata)?.kind == ChangeActorKind.system;

/// La firma de esa respuesta dentro del chat.
const String claudeAfterHoursAuthorLabel = 'Claude';

/// How a teammate's message is signed inside the chat: «Viñabike · Diego».
String businessAuthorLabel(String? displayName) {
  final name = displayName?.trim() ?? '';
  if (name.isEmpty) return 'Viñabike';
  final first = name.split(RegExp(r'\s+')).first;
  return 'Viñabike · $first';
}
