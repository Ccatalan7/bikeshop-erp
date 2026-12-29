import '../../../shared/utils/shop_time.dart';
import '../models/agent_today.dart';

/// Próximo cambio que puede hacer la BASE sin que nadie escriba. La hora
/// local del equipo no determina ni el día del taller ni cuánto dura ese día.
/// Las filas que aún no entrega la RPC (p. ej. una tarea a más de 36 h) y
/// los avisos perdidos quedan cubiertos por la red del controlador.
DateTime nextAgentTodayRead(AgentToday today, DateTime from) {
  final shop = shopTime(from);
  var next = shopClockToUtc(shop.year, shop.month, shop.day + 1);
  void consider(DateTime? at) {
    if (at != null && at.isAfter(from) && at.isBefore(next)) next = at;
  }

  // «Después» vuelve a la apertura. Caja, la agenda de cierre y el límite
  // del último trabajador usan el horario de ese día, incluidos los sábados.
  if (today.transferActive) consider(today.nextTransferAt);
  consider(today.opensAt);
  consider(today.closing?.nextOpensAt);
  final close = today.closing?.closesAt ?? today.closesAt;
  if (close != null) {
    consider(close.subtract(const Duration(minutes: 45)));
    consider(close.subtract(const Duration(minutes: 30)));
    consider(close);
    consider(close.add(const Duration(hours: 1)));
  }

  for (final event in today.events) {
    consider(event.at.add(const Duration(hours: 24)));
  }
  for (final item in today.items) {
    consider(item.visit?.to.add(const Duration(hours: 1)));
    consider(item.job?.deadline?.subtract(const Duration(days: 1)));
    consider(item.missing?.sentAt?.add(const Duration(days: 4)));
    consider(item.loose?.leftAt?.add(const Duration(days: 30)));
    consider(item.chat?.at.add(const Duration(days: 10)));
    consider(item.ask?.at?.add(const Duration(days: 21)));
    consider(item.said?.at?.add(const Duration(days: 21)));
    switch (item.kind) {
      case AgentTodayKind.task:
        final due = item.task?.due;
        consider(due?.subtract(const Duration(hours: 12)));
        consider(due?.add(const Duration(days: 3)));
        consider(due?.add(const Duration(days: 30)));
      case AgentTodayKind.chatReply:
      case AgentTodayKind.jobReply:
        consider(item.chat?.at.add(const Duration(days: 6)));
      case AgentTodayKind.notDelivered:
        consider(item.delivery?.at?.add(const Duration(days: 10)));
      case AgentTodayKind.jobPickup:
        consider(item.chat?.at.add(const Duration(hours: 72)));
      case AgentTodayKind.orderEnter:
        consider(item.order?.arrivedAt?.add(const Duration(days: 3)));
      case AgentTodayKind.orderComing
          when item.order?.state == 'ordered' || item.order?.state == 'ready':
      case AgentTodayKind.orderPay:
      case AgentTodayKind.orderNote:
        consider(item.order?.orderedAt?.add(const Duration(days: 30)));
      case AgentTodayKind.webQuote:
        consider(item.web?.at?.add(const Duration(days: 5)));
        consider(item.web?.at?.add(const Duration(days: 90)));
      case AgentTodayKind.partWhich:
        consider(item.job?.since?.add(const Duration(days: 1)));
      case AgentTodayKind.freightPay:
        consider(item.freight?.at?.add(const Duration(days: 2)));
      default:
        break;
    }
  }
  return next;
}
