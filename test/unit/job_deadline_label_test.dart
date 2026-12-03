import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_deadline_label.dart';

void main() {
  test('a delivery reads in the team\'s own time, whatever the database sent',
      () {
    // La base manda UTC: las 10:00 acordadas no se leen como otra hora.
    final agreed = DateTime(2026, 12, 3, 10).toUtc();
    expect(agreed.isUtc, isTrue);
    expect(jobDeadlineLabel(agreed), '03/12/2026 · 10:00');
    expect(jobDeadlineLabel(DateTime(2026, 12, 3, 10)), '03/12/2026 · 10:00');
  });

  test('a day picked in the calendar is only the day', () {
    // Medianoche de aquí, como la guarda el formulario y como vuelve en UTC.
    expect(jobDeadlineLabel(DateTime(2026, 12, 5)), '05/12/2026');
    expect(jobDeadlineLabel(DateTime(2026, 12, 5).toUtc()), '05/12/2026');
    expect(jobDeadlineLabel(null), isNull);
  });
}
