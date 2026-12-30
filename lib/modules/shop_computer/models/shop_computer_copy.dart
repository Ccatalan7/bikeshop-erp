import '../../../shared/utils/shop_time.dart';
import '../../hr/models/staff_clock.dart';
import 'shop_computer.dart';

/// Las palabras de la pantalla de entrada y del cambio de cuenta: etiquetas, horas y
/// estados. Las horas, siempre las del taller.
abstract final class ShopCopy {
  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];
  static const _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _hour(DateTime at) => '${at.hour}:${_two(at.minute)}';

  static String clock(DateTime at) => _hour(shopTime(at));

  /// «martes 29 de diciembre».
  static String day(DateTime now) {
    final at = shopTime(now);
    return '${_weekdays[at.weekday - 1]} ${at.day} de ${_months[at.month - 1]}';
  }

  /// Los días del taller entre dos momentos: 0 es el mismo.
  static int _daysTo(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  /// Debajo del nombre: si está, si ya se fue, qué día no marcó su salida, o cuándo
  /// suele llegar.
  static String underName(ShopPerson person, DateTime now) {
    if (person.forgot case final forgot?) {
      return 'Sin salida ${forgot.day(now)}';
    }
    final today = shopTime(now);
    if (person.since case final since?) {
      final at = shopTime(since);
      // Una entrada de otro día es una salida que se olvidó: lleva la fecha.
      return _daysTo(at, today) == 0
          ? 'Desde ${_hour(at)}'
          : 'Desde ${_two(at.day)}-${_two(at.month)} ${_hour(at)}';
    }
    if (person.left case final left?) return 'Salió ${clock(left)}';
    if (person.comesAt case final comes? when comes.isAfter(now)) {
      final at = shopTime(comes);
      final weekday = _weekdays[at.weekday - 1];
      return switch (_daysTo(today, at)) {
        0 => 'Suele llegar a las ${_hour(at)}',
        1 => 'Mañana, cerca de las ${_hour(at)}',
        _ => '${weekday[0].toUpperCase()}${weekday.substring(1)}, '
            'cerca de las ${_hour(at)}',
      };
    }
    return 'Sin entrada hoy';
  }

  /// «Entrada de Ciro · 10:43», y la salida de otro día que se cerró con ella.
  static String entered(ShopPerson person, ClockMark mark, DateTime now) => [
        'Entrada de ${person.firstName} · ${clock(mark.at!)}',
        if (mark.leftSaid(now) case final before?) before,
      ].join('\n');

  /// Debajo de la fecha: quién cerró, o a qué hora se abre y se cierra.
  static String underDay(ShopComputer computer, DateTime now) {
    final closedAt = computer.closedAt;
    if (computer.closedBy case final by?
        when closedAt != null &&
            _daysTo(shopTime(closedAt), shopTime(now)) == 0) {
      return 'Cerró $by';
    }
    final opens = computer.opens, closes = computer.closes;
    if (opens == null || closes == null) return 'Cerrado hoy';
    if (!now.isBefore(closes)) return 'Cerró a las ${clock(closes)}';
    return now.difference(opens).inMinutes < 90
        ? 'Abre ${clock(opens)}'
        : 'Cierra ${clock(closes)}';
  }

  /// «hoy 10:43», «ayer 18:20», «el 12 de diciembre».
  static String moment(DateTime when, DateTime now) {
    final at = shopTime(when);
    return switch (_daysTo(at, shopTime(now))) {
      0 => 'hoy ${_hour(at)}',
      1 => 'ayer ${_hour(at)}',
      _ => 'el ${at.day} de ${_months[at.month - 1]}',
    };
  }

  /// «3 pestañas», «1 borrador».
  static String count(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';
}
