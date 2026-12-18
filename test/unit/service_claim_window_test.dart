import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/service_claim_window.dart';

void main() {
  test('treinta días hábiles sin fines de semana ni feriados', () {
    // Miércoles 2 de diciembre: salta el 8 y el 25 de diciembre y el 1 de enero.
    expect(
      serviceClaimLegalDeadline(DateTime(2026, 12, 2, 18)),
      DateTime(2027, 1, 18, 23, 59, 59),
    );
  });

  test('el plazo legal corre después de los 14 días del taller', () {
    final delivered = DateTime(2026, 12, 2, 18);
    final shopExpired = delivered.add(const Duration(days: 20));
    expect(
      openServiceClaimLegalDeadline(delivered, shopExpired),
      DateTime(2027, 1, 18, 23, 59, 59),
    );
    expect(
      openServiceClaimLegalDeadline(delivered, DateTime(2027, 1, 19, 9)),
      isNull,
    );
    expect(openServiceClaimLegalDeadline(null, shopExpired), isNull);
  });
}
