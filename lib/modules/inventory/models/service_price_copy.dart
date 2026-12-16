import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import 'service_price.dart';

// Qué dice «Precios de servicios»: cifras y estados, sin frases.

/// `6,8 al mes`, `3 al mes`.
String servicePerMonth(ServicePrice service) {
  final text = service.perMonth.toStringAsFixed(1);
  final short = text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  return '${short.replaceAll('.', ',')} al mes';
}

/// `+$20.100`, `−$4.000`; `Sólo la lista` cuando ya se cobra eso o más.
String servicePriceGain(ServicePrice service, double next) {
  final gain = service.gainAt(next);
  if (gain > 0) return '+${jobStepMoney(gain)}';
  if (gain < 0) return '−${jobStepMoney(-gain)}';
  return 'Sólo la lista';
}

/// `+$31.500 al mes`, para el total de una tanda. Nada si no suma ni resta.
String? servicePricesTotal(double gain) => switch (gain) {
      > 0 => '+${jobStepMoney(gain)} al mes',
      < 0 => '−${jobStepMoney(-gain)} al mes',
      _ => null,
    };

String servicePricesCount(int count) =>
    count == 1 ? '1 precio' : '$count precios';

/// `31 de 40 ventas sobre la lista`. Sólo cuando dice algo.
String? serviceOverList(ServicePrice service) {
  if (service.times < 3) return null;
  if (service.above * 2 > service.times) {
    return '${service.above} de ${service.times} ventas sobre la lista';
  }
  if (service.below * 2 > service.times) {
    return '${service.below} de ${service.times} ventas bajo la lista';
  }
  return null;
}

/// `16 dic`, y con año cuando no es de éste. [date] es un día o una hora UTC.
String serviceDay(DateTime date, {required DateTime now}) {
  final day = date.isUtc ? shopTime(date) : date;
  final text = '${day.day} ${_months[day.month - 1]}';
  return day.year == shopTime(now).year ? text : '$text ${day.year}';
}

/// Los talleres que ya se anotaron, con el último enlace de cada uno.
List<ServiceMarketPrice> serviceShops(Iterable<ServicePrice> services) {
  final shops = <String, ServiceMarketPrice>{};
  for (final service in services) {
    for (final other in service.market) {
      final known = shops[other.shop.toLowerCase()];
      if (known == null ||
          (other.readOn != null &&
              (known.readOn == null || other.readOn!.isAfter(known.readOn!)))) {
        shops[other.shop.toLowerCase()] = other;
      }
    }
  }
  return shops.values.toList()
    ..sort((a, b) => a.shop.toLowerCase().compareTo(b.shop.toLowerCase()));
}

const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];
