import '../../../shared/utils/shop_time.dart';
import '../../accounting/models/cash_ahead.dart';
import '../../accounting/models/cash_ahead_copy.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../hr/models/wages_sheet.dart';
import 'agent_today.dart';
import 'agent_today_copy.dart' show agentTodaySentence;

// Con qué palabras se dice un pago en «Hoy»: cuándo vence, cuándo salió y qué
// semana es la de unos sueldos.

/// El día de hoy en el taller, sin hora, como las fechas de [CashBill].
DateTime agentTodayPayDay(DateTime now) {
  final clock = shopTime(now);
  return DateTime.utc(clock.year, clock.month, clock.day);
}

/// Lo que se debía ya se pagó y sólo hay que anotarlo: se resuelve en su ficha.
/// Una compra y un pedido se pagan en Compras.
bool agentTodayNotesBill(AgentTodayItem item) => item.bill?.canSettle ?? false;

/// La nómina guardada de una semana: a quién y cuánto se sabe, y se anota en su
/// ficha. Si nadie la guardó, primero se arma en Nóminas.
bool agentTodayPaysWages(AgentTodayItem item) =>
    item.bill?.kind == CashBillKind.wages && item.bill?.refId != null;

/// `Sueldos del 14 al 20 dic`: dos semanas sin pagar traen el mismo nombre desde
/// la base. La llave dice de qué lunes es.
String? agentTodayWagesTitle(CashBill bill) {
  if (bill.kind != CashBillKind.wages) return null;
  final week = agentTodayWagesWeek(bill.key);
  return week == null ? null : 'Sueldos $week';
}

/// `del 14 al 20 dic`, de `wages:2026-12-14` o de la llave de su fila.
String? agentTodayWagesWeek(String key) {
  final from = DateTime.tryParse(key.split(':').last);
  if (from == null) return null;
  final to = DateTime.utc(from.year, from.month, from.day + 6);
  final start = from.month == to.month
      ? '${from.day}'
      : aheadShortDay(DateTime.utc(from.year, from.month, from.day));
  return 'del $start al ${aheadShortDay(to)}';
}

/// `Transferencia · adelanto −$30.000`.
String agentTodayWagesHow(WagesPerson person) => [
      person.howName ?? 'Falta elegir cómo se paga',
      // El signo no se separa de su monto.
      if (person.advanced > 0)
        'adelanto\u00A0−\u2060${cashMoney(person.advanced)}',
    ].join(' · ');

/// `Venció el 21 de diciembre`, `Vence mañana`.
String agentTodayBillWhen(CashBill bill, {required DateTime today}) {
  if (bill.on.isBefore(today)) {
    return 'Venció el ${aheadDay(bill.on, today: today)}';
  }
  final when = aheadWhen(bill.on, today: today);
  return when == 'hoy' || when == 'mañana' ? 'Vence $when' : 'Vence el $when';
}

/// `Hoy`, `Ayer`, `Sábado 26`, `14 de diciembre`.
String agentTodayPaidDay(DateTime day, {required DateTime today}) =>
    switch (today.difference(day).inDays) {
      0 => 'Hoy',
      1 => 'Ayer',
      > 1 && < 7 => agentTodaySentence(aheadWeekday(day)),
      _ => aheadDay(day, today: today),
    };

/// `Hoy · del banco`.
String agentTodayPaidDetail(
  DateTime day,
  BillSource source, {
  required DateTime today,
}) =>
    [
      agentTodayPaidDay(day, today: today),
      '${source.label[0].toLowerCase()}${source.label.substring(1)}',
    ].join(' · ');

/// Cuándo salió, si nadie dice otra cosa: el día que vencía. Si la cartola ya
/// cubrió ese día y no lo trae, fue después: hoy.
DateTime agentTodayUsualPaidDay(CashBill bill, {required DateTime today}) =>
    bill.missing != null || bill.on.isAfter(today) ? today : bill.on;
