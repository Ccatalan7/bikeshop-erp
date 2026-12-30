import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/hr/widgets/payroll_format.dart';

void main() {
  test('la semana lleva el año del jueves: el cambio de año no la corre', () {
    final weeks = {
      DateTime(2026, 12, 21): 52,
      DateTime(2026, 12, 28): 53,
      DateTime(2027, 1, 1): 53,
      DateTime(2027, 1, 3): 53,
      DateTime(2027, 1, 4): 1,
      DateTime(2024, 12, 30): 1,
      DateTime(2026, 6, 29): 27,
    };
    for (final MapEntry(key: day, value: week) in weeks.entries) {
      expect(payrollIsoWeekNumber(day), week, reason: '$day');
    }
  });
}
