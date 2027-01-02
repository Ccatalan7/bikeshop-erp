import 'package:intl/intl.dart';

import 'bikeshop_models.dart';

/// Lo que dice una fila del taller sobre la garantía de un trabajo entregado,
/// en la tabla y en el calendario. Nulo si no se ha entregado.
///
/// El comprobante promete dos plazos y el de los repuestos dura más: vencido el
/// del trabajo, la fila dice hasta cuándo sigue el del repuesto. Hasta el
/// 2027-01-01 decía «Venció» con el repuesto todavía cubierto en el papel del
/// cliente.
String? serviceWarrantyRowText(MechanicJobServiceWarranty? warranty) {
  if (warranty == null || warranty.state == ServiceWarrantyState.notStarted) {
    return null;
  }
  if (warranty.state == ServiceWarrantyState.active) {
    final days = warranty.daysRemaining;
    if (days == null) return 'Garantía vigente';
    return days == 0 ? 'Garantía vence hoy' : 'Garantía ${days}d';
  }
  final day = DateFormat('dd/MM');
  final parts = warranty.partsOpenUntil;
  if (parts != null) return 'Repuestos hasta ${day.format(parts.toLocal())}';
  final expiry = warranty.warrantyExpiresAt;
  return expiry == null
      ? 'Garantía vencida'
      : 'Venció ${day.format(expiry.toLocal())}';
}
