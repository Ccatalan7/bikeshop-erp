import '../models/bank_reconciliation_models.dart';

/// Chilean banking days, for acquirer settlement windows and transfers, and
/// the working days of everybody else.
///
/// Transbank credits a sale a fixed number of banking days later, and a
/// holiday (18 September, 16 July…) moves the deposit.
class BankBusinessCalendar {
  const BankBusinessCalendar() : _banks = true;

  /// For a term of the law: banks also close on 31 December, nobody else does.
  const BankBusinessCalendar.workingDays() : _banks = false;

  final bool _banks;

  static const List<(int, int)> _fixedHolidays = <(int, int)>[
    (1, 1),
    (5, 1),
    (5, 21),
    (7, 16),
    (8, 15),
    (9, 18),
    (9, 19),
    (11, 1),
    (12, 8),
    (12, 25),
  ];

  bool isBusinessDay(BankCivilDate date) {
    final weekday = date.utcDate.weekday;
    if (weekday == DateTime.saturday || weekday == DateTime.sunday) {
      return false;
    }
    if (_banks && date.month == 12 && date.day == 31) return false;
    for (final (month, day) in _fixedHolidays) {
      if (date.month == month && date.day == day) return false;
    }
    if (_isMovedHoliday(date, weekday)) return false;
    final goodFriday = _easterSunday(date.year).addDays(-2);
    return date != goodFriday;
  }

  /// The ones the law moves to a long weekend: 29 June and 12 October to a
  /// Monday (19.668), 31 October to a Friday (20.299), what is left between a
  /// holiday and the weekend (20.215, 20.983) and the solstice (21.357).
  static bool _isMovedHoliday(BankCivilDate date, int weekday) {
    bool falls(int month, int day, List<int> daysAway) => daysAway.any((away) {
          final other = date.addDays(away);
          return other.month == month && other.day == day;
        });
    return switch (weekday) {
          DateTime.monday => falls(6, 29, const [-3, 0, 1, 2, 3]) ||
              falls(10, 12, const [-3, 0, 1, 2, 3]) ||
              falls(10, 31, const [0]) ||
              falls(9, 17, const [0]) ||
              falls(1, 2, const [0]),
          DateTime.thursday => falls(10, 31, const [0]),
          DateTime.friday => falls(10, 31, const [-2, 0, 4]) ||
              falls(9, 17, const [0]) ||
              falls(9, 20, const [0]),
          _ => false,
        } ||
        falls(6, date.year % 4 < 2 ? 20 : 21, const [0]);
  }

  BankCivilDate addBusinessDays(BankCivilDate source, int count) {
    var date = source;
    var remaining = count;
    final step = count >= 0 ? 1 : -1;
    remaining = remaining.abs();
    while (remaining > 0) {
      date = date.addDays(step);
      if (isBusinessDay(date)) remaining--;
    }
    return date;
  }

  /// Banking days from [from] to [to]; negative when [to] is earlier.
  int businessDaysBetween(BankCivilDate from, BankCivilDate to) {
    if (from == to) return 0;
    final forward = from.compareTo(to) < 0;
    var date = from;
    var count = 0;
    while (date != to) {
      date = date.addDays(forward ? 1 : -1);
      if (isBusinessDay(date)) count++;
    }
    return forward ? count : -count;
  }

  static BankCivilDate _easterSunday(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = ((h + l - 7 * m + 114) % 31) + 1;
    return BankCivilDate(year, month, day);
  }
}
