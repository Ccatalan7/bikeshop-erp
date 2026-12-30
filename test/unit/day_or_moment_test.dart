import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/day_or_moment.dart';

void main() {
  test('un pago con hora la muestra, en la de Chile', () {
    // 15:14 UTC en verano chileno (−3).
    expect(dayOrMoment(DateTime.utc(2026, 12, 30, 15, 14)), '30/12/2026 12:14');
    // En invierno (−4).
    expect(dayOrMoment(DateTime.utc(2026, 7, 1, 20, 5, 3)), '01/07/2026 16:05');
  });

  test('uno que sólo tiene día no inventa la hora', () {
    // Medianoche y mediodía de Chile, en verano y en invierno.
    expect(dayOrMoment(DateTime.utc(2026, 12, 16, 3)), '16/12/2026');
    expect(dayOrMoment(DateTime.utc(2026, 12, 14, 15)), '14/12/2026');
    expect(dayOrMoment(DateTime.utc(2026, 7, 1, 4)), '01/07/2026');
  });

  test('los guardados a medianoche UTC conservan su día', () {
    // En Chile es el 13 a las 21:00: antes se leía con un día menos.
    expect(dayOrMoment(DateTime.utc(2026, 10, 14)), '14/10/2026');
  });

  test('un segundo después de medianoche ya es una hora', () {
    expect(
      dayOrMoment(DateTime.utc(2026, 12, 16, 3, 0, 21)),
      '16/12/2026 00:00',
    );
  });
}
