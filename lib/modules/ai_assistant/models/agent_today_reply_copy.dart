import '../../messaging/models/chat_reply_sheet.dart';
import 'agent_today.dart';
import 'agent_today_copy.dart';

// Con qué palabras se dice un chat por contestar en su ficha de «Hoy».

/// El relleno con que se guarda un archivo sin texto: no lo escribió nadie.
final _filler = RegExp(
    r'^(imagen|foto|audio|video|documento|archivo|sticker)( (recibid|enviad|adjunt)[oa])?$',
    caseSensitive: false);

/// Lo que dice un mensaje, sin el relleno de una foto o un archivo.
String? agentTodayReplyText(ChatReplyMessage message) {
  final text = message.text;
  return text == null || _filler.hasMatch(text) ? null : text;
}

/// `hoy 10:32`, `Ana · ayer 18:20`, `Automático · el lunes 9:00`.
String agentTodayReplyStamp(ChatReplyMessage message, {required DateTime now}) {
  final at = message.message.createdAt;
  return [
    if (message.isAutomatic)
      'Automático'
    else if (!message.fromCustomer)
      message.by?.split(' ').first ?? 'Taller',
    '${agentTodayWhen(at, now: now, clock: false)} ${agentTodayClock(at)}',
  ].join(' · ');
}

/// Por dónde sale: `Enviar por WhatsApp`.
String agentTodayReplySend(ChatReplySheet sheet) => switch (sheet.channel) {
      'whatsapp' => 'Enviar por WhatsApp',
      'instagram' => 'Enviar por Instagram',
      'facebook_messenger' => 'Enviar por Messenger',
      _ => 'Enviar',
    };

/// `Quedan 40 min`: cuánto falta para que el canal ya no deje escribirle. Sólo
/// cuando apura.
String? agentTodayReplyLeft(ChatReplySheet sheet, {required DateTime now}) {
  final left = sheet.until?.difference(now);
  if (left == null || left.isNegative || left.inMinutes >= 120) return null;
  return left.inMinutes < 60
      ? 'Quedan ${left.inMinutes} min para escribirle'
      : 'Queda ${left.inMinutes ~/ 60} h para escribirle';
}

/// En qué va su bici, bajo su nombre: `En reparación · para el lunes`.
String? agentTodayReplyJob(AgentTodayJob job, {required DateTime now}) {
  final deadline = job.deadline;
  final said = [
    if (job.statusName case final name?) name,
    if (deadline != null) agentTodayDeadline(deadline, now: now).toLowerCase(),
  ].join(' · ');
  return said.isEmpty ? null : said;
}
