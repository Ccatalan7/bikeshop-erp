import '../models/message.dart';

/// Con qué nombre viaja, junto al saludo, lo que la persona quería decir.
const String unsentTextKey = 'pending_text';

/// Lo que alguien del taller escribió y todavía no sale. [key]: con qué mensaje
/// viajó. [answered]: el cliente ya contestó, así que se puede enviar.
typedef UnsentText = ({String key, String text, bool answered});

/// Pasadas las 24 horas WhatsApp sólo deja salir un mensaje autorizado, y lo
/// que se escribió espera a que contesten. Viaja con ese mensaje para que lo vea
/// cualquiera del taller en cualquier computador: hasta el 2026-12-30 vivía en
/// la memoria del que lo escribió, y al cerrar el programa el cliente
/// contestaba y nadie sabía qué se le quería decir.
///
/// Deja de esperar cuando una persona escribe algo después. Lo que sale solo
/// (un aviso, la reseña, Claude de noche) no cuenta.
///
/// [written] tiene lo recién enviado desde aquí, por su `client_message_id`:
/// entre que el servidor recibe el mensaje y termina de mandarlo, todavía no
/// trae el texto.
UnsentText? unsentAfterGreeting(
  List<Message> messages, {
  Map<String, String> written = const {},
}) {
  String textOf(Message message) =>
      message.metadata[unsentTextKey]?.toString().trim() ??
      written[message.metadata['client_message_id']] ??
      '';

  Message? last;
  for (final message in messages) {
    final counts = textOf(message).isNotEmpty || _isByAPerson(message);
    if (counts &&
        (last == null || !message.createdAt.isBefore(last.createdAt))) {
      last = message;
    }
  }
  if (last == null) return null;
  final text = textOf(last);
  if (text.isEmpty || last.metadata['external_status'] == 'failed') return null;
  final sentAt = last.createdAt;
  return (
    key: last.metadata['client_message_id']?.toString() ?? last.id,
    text: text,
    answered: messages.any((message) =>
        message.metadata['message_direction'] == 'inbound' &&
        message.createdAt.isAfter(sentAt)),
  );
}

/// Lo escribió alguien del taller, aquí o en el teléfono. Una plantilla y lo que
/// manda el sistema llevan su nombre o su fuente.
bool _isByAPerson(Message message) {
  final metadata = message.metadata;
  if (message.type == 'system') return false;
  if (!message.isMe && metadata['message_direction'] != 'outbound') {
    return false;
  }
  if (metadata['template_name'] != null) return false;
  final source = metadata['source'];
  return source == null || source == 'flutter_erp' || source == 'meta_app';
}
