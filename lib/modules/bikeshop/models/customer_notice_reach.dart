import 'job_stage.dart';

/// El número al que la base manda los avisos del taller por WhatsApp, igual
/// que `normalize_whatsapp_phone`: sólo los dígitos; lo que empieza en «56»
/// queda igual, un celular de nueve dígitos que parte en 9 suma «56» y uno
/// de ocho suma «569». Nulo sin dígitos.
String? workshopNoticePhone(String? raw) {
  if (raw == null) return null;
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  if (digits.startsWith('56')) return digits;
  if (digits.length == 9 && digits.startsWith('9')) return '56$digits';
  if (digits.length == 8) return '569$digits';
  return digits;
}

final _chileanMobile = RegExp(r'^569[0-9]{8}$');

/// Si el aviso del taller le llega por WhatsApp: un celular chileno. Sin él la
/// base lo omite con `no_mobile` (27 avisos en los 30 días hasta el
/// 2026-12-07, todos de clientes con el teléfono vacío).
bool reachesByWorkshopWhatsapp(String? phone) =>
    _chileanMobile.hasMatch(workshopNoticePhone(phone) ?? '');

/// «Sin celular» en la fila de un trabajo en Recepción (B6.3): es cuando
/// todavía se le puede pedir el número en el mesón. Sólo para lo que el
/// taller avisa: una bici o un componente recibido, con su cliente; ni una
/// venta ni una cotización suelta.
bool jobRowShowsMissingMobile({
  required JobStage? stage,
  required bool hasCustomer,
  required String? customerPhone,
  required bool isSaleWorkflow,
  required bool isStandaloneQuotation,
}) {
  if (stage != JobStage.reception) return false;
  if (!hasCustomer || isSaleWorkflow || isStandaloneQuotation) return false;
  return !reachesByWorkshopWhatsapp(customerPhone);
}
