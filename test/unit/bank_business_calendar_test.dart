import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_business_calendar.dart';

/// The holidays that fall from Monday to Friday, as «MM-DD».
String _weekdayHolidays(int year, BankBusinessCalendar calendar) => [
      for (var date = BankCivilDate(year, 1, 1);
          date.year == year;
          date = date.addDays(1))
        if (date.utcDate.weekday < DateTime.saturday &&
            !calendar.isBusinessDay(date))
          '$date'.substring(5),
    ].join(' ');

void main() {
  const everybody = BankBusinessCalendar.workingDays();

  test('los feriados de cada año, con los que la ley mueve', () {
    // 2026 y 2027, los de `chile_public_holidays`; 2023 a 2025, los que hubo.
    expect(
        _weekdayHolidays(2023, everybody),
        '01-02 04-07 05-01 06-21 06-26 08-15 09-18 09-19 10-09 10-27 11-01 '
        '12-08 12-25');
    expect(
        _weekdayHolidays(2024, everybody),
        '01-01 03-29 05-01 05-21 06-20 07-16 08-15 09-18 09-19 09-20 10-31 '
        '11-01 12-25');
    expect(
        _weekdayHolidays(2025, everybody),
        '01-01 04-18 05-01 05-21 06-20 07-16 08-15 09-18 09-19 10-31 12-08 '
        '12-25');
    expect(_weekdayHolidays(2026, everybody),
        '01-01 04-03 05-01 05-21 06-29 07-16 09-18 10-12 12-08 12-25');
    expect(_weekdayHolidays(2027, everybody),
        '01-01 03-26 05-21 06-21 06-28 07-16 09-17 10-11 11-01 12-08');
  });

  test('los bancos además cierran el 31 de diciembre', () {
    expect(_weekdayHolidays(2026, const BankBusinessCalendar()),
        '${_weekdayHolidays(2026, everybody)} 12-31');
    expect(
        const BankBusinessCalendar()
            .addBusinessDays(const BankCivilDate(2026, 12, 30), 1),
        const BankCivilDate(2027, 1, 4));
    expect(everybody.addBusinessDays(const BankCivilDate(2026, 12, 30), 1),
        const BankCivilDate(2026, 12, 31));
  });
}
