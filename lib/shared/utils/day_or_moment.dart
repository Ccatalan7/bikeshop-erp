import 'package:timezone/timezone.dart' as tz;

import 'chilean_utils.dart';
import 'store_zone.dart';

/// Cuándo fue algo que a veces sólo tiene día: «16/12/2026» o
/// «30/12/2026 12:14».
///
/// Un pago que se anota después guarda su día y ninguna hora. Queda a
/// medianoche o a mediodía de Chile y se leía «16/12/2026 00:00», una hora que
/// nadie anotó. Los de proveedores hasta octubre de 2026 quedaron a medianoche
/// UTC, que en Chile es la noche anterior: se leían con un día menos.
String dayOrMoment(DateTime when) {
  final utc = when.toUtc();
  if (_isExactly(utc, 0)) {
    return ChileanUtils.formatDate(DateTime(utc.year, utc.month, utc.day));
  }
  final here = tz.TZDateTime.from(utc, shopLocation());
  final day = DateTime(here.year, here.month, here.day, here.hour, here.minute);
  return _isExactly(here, 0) || _isExactly(here, 12)
      ? ChileanUtils.formatDate(day)
      : ChileanUtils.formatDateTime(day);
}

bool _isExactly(DateTime moment, int hour) =>
    moment.hour == hour &&
    moment.minute == 0 &&
    moment.second == 0 &&
    moment.millisecond == 0 &&
    moment.microsecond == 0;
