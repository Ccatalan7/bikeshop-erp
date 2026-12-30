import '../../accounting/bank_reconciliation/models/bank_reconciliation_models.dart'
    show BankCivilDate;
import '../../accounting/bank_reconciliation/services/bank_business_calendar.dart';

/// Días hábiles que da la ley para reclamar un servicio mal hecho.
const int serviceClaimLegalBusinessDays = 30;

/// Hasta cuándo el cliente puede reclamar un servicio mal hecho, sea cual sea
/// la garantía del taller: 30 días hábiles desde que se le entregó la bici
/// (Ley 19.496, art. 41, «en todo caso»).
///
/// Se cuentan de lunes a viernes sin feriados, con el calendario del banco
/// pero con el 31 de diciembre, que sólo es feriado para los bancos. Si el
/// plazo legal contara los sábados vencería antes: así el taller, como mucho, atiende un reclamo que pudo rechazar, y
/// nunca rechaza uno que la ley le obliga a atender.
DateTime serviceClaimLegalDeadline(DateTime deliveredAt) {
  final local = deliveredAt.toLocal();
  final end = const BankBusinessCalendar.workingDays().addBusinessDays(
    BankCivilDate.fromDateTime(local),
    serviceClaimLegalBusinessDays,
  );
  return DateTime(end.year, end.month, end.day, 23, 59, 59);
}

/// El plazo legal de un servicio entregado en [deliveredAt], si todavía corre
/// en [now]; nulo si no hay entrega o si ya pasó.
DateTime? openServiceClaimLegalDeadline(DateTime? deliveredAt, DateTime now) {
  if (deliveredAt == null) return null;
  final deadline = serviceClaimLegalDeadline(deliveredAt);
  return now.isAfter(deadline) ? null : deadline;
}
