import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:vinabike_erp/modules/accounting/models/dashboard_metrics.dart';
import 'package:vinabike_erp/shared/home/home_deliveries.dart';
import 'package:vinabike_erp/shared/home/home_money.dart';
import 'package:vinabike_erp/shared/home/home_range.dart';
import 'package:vinabike_erp/shared/home/widgets/home_ui.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// Los tramos del gráfico del Inicio, sus fechas y cómo se reparten las
/// entregas y las horas (dueño, 2026-12-18).
void main() {
  setUpAll(tz_data.initializeTimeZones);

  // Viernes 18 de diciembre de 2026.
  final today = DateTime(2026, 12, 18);

  group('tramos', () {
    HomeChartWindow window(HomeChartRange range, {DateTime? from, DateTime? to}) =>
        HomeChartWindow.of(range, today: today, customFrom: from, customTo: to);

    test('hoy y ayer son un día por hora', () {
      expect(window(HomeChartRange.today).from, today);
      expect(window(HomeChartRange.today).unit, HomeChartUnit.hour);
      expect(window(HomeChartRange.yesterday).from, DateTime(2026, 12, 17));
      expect(window(HomeChartRange.yesterday).to, DateTime(2026, 12, 17));
    });

    test('siete días, este mes y el pasado van por día', () {
      expect(window(HomeChartRange.week).from, DateTime(2026, 12, 12));
      expect(window(HomeChartRange.week).days, 7);
      expect(window(HomeChartRange.month).from, DateTime(2026, 12, 1));
      expect(window(HomeChartRange.month).to, today);
      expect(window(HomeChartRange.previous).from, DateTime(2026, 11, 1));
      expect(window(HomeChartRange.previous).to, DateTime(2026, 11, 30));
      for (final range in [
        HomeChartRange.week,
        HomeChartRange.month,
        HomeChartRange.previous,
      ]) {
        expect(window(range).unit, HomeChartUnit.day, reason: range.label);
      }
    });

    test('seis y doce meses van por mes y terminan hoy', () {
      expect(window(HomeChartRange.six).from, DateTime(2026, 7, 1));
      expect(window(HomeChartRange.year).from, DateTime(2026, 1, 1));
      expect(window(HomeChartRange.six).unit, HomeChartUnit.month);
      expect(window(HomeChartRange.year).to, today);
    });

    test('a elección: por día hasta un mes, por mes después, nunca futuro', () {
      expect(
        window(HomeChartRange.custom,
                from: DateTime(2026, 11, 3), to: DateTime(2026, 11, 20))
            .unit,
        HomeChartUnit.day,
      );
      expect(
        window(HomeChartRange.custom,
                from: DateTime(2026, 1, 5), to: DateTime(2026, 12, 18))
            .unit,
        HomeChartUnit.month,
      );
      expect(
        window(HomeChartRange.custom,
                from: DateTime(2026, 12, 1), to: DateTime(2027, 2, 1))
            .to,
        today,
      );
    });

    test('las fechas se escriben como las lee el taller', () {
      expect(homeDateSpan(today, today), '18 dic');
      expect(homeDateSpan(DateTime(2026, 12, 1), today), '1–18 dic');
      expect(homeDateSpan(DateTime(2026, 7, 1), today), '1 jul – 18 dic');
      expect(homeDateSpan(DateTime(2025, 12, 1), today), '1 dic 25 – 18 dic');
      expect(HomeChartRange.month.shortLabel(today), 'Dic');
      expect(HomeChartRange.previous.shortLabel(today), 'Nov');
    });

    test('la estrella guardada se lee; sin estrella, seis meses', () {
      expect(HomeRangePreference.fromJson(const {}).range, HomeChartRange.six);
      expect(
        HomeRangePreference.fromJson(const {'chartRange': 'week'}).range,
        HomeChartRange.week,
      );
      expect(
        HomeRangePreference.fromJson(const {'chartRange': 'custom'}).range,
        HomeChartRange.six,
        reason: 'a elección sin fechas no sirve',
      );
      final custom = HomeRangePreference.fromJson(const {
        'chartRange': 'custom',
        'from': '2026-11-01',
        'to': '2026-11-30',
      });
      expect(custom.range, HomeChartRange.custom);
      expect(custom.from, DateTime(2026, 11, 1));
      expect(custom.to, DateTime(2026, 11, 30));
    });

    test('la estrella de la base; sin estrella, efectivo', () {
      expect(HomePreferences.fromJson(const {}).basis, HomeMoneyBasis.cash);
      expect(
        HomePreferences.fromJson(const {'chartRange': 'year'}).basis,
        HomeMoneyBasis.cash,
        reason: 'quien sólo marcó el tramo parte en efectivo',
      );
      final both = HomePreferences.fromJson(const {
        'chartRange': 'year',
        'moneyBasis': 'accrual',
      });
      expect(both.range.range, HomeChartRange.year);
      expect(both.basis, HomeMoneyBasis.accrual);
      expect(
        HomePreferences.fromJson(const {'moneyBasis': 'otra'}).basis,
        HomeMoneyBasis.cash,
        reason: 'una base que la app no conoce no sirve',
      );
    });
  });

  group('entregas', () {
    final deliveries = HomeDeliveries(
      today: today,
      byDay: {
        DateTime(2026, 11, 18): 2,
        DateTime(2026, 11, 22): 1,
        DateTime(2026, 11, 23): 4,
        DateTime(2026, 12, 14): 3,
        DateTime(2026, 12, 18): 1,
        DateTime(2026, 10, 26): 5,
      },
    );

    test('31 días en trozos de semana; el primero parte el día 31', () {
      final chunks = deliveries.lastDays(days: 31);
      expect(chunks.first.from, DateTime(2026, 11, 18));
      expect(chunks.first.to, DateTime(2026, 11, 22));
      expect(chunks.first.count, 3);
      expect(chunks.map((c) => c.from.weekday).skip(1).toSet(), {DateTime.monday});
      expect(chunks.last.running, isTrue);
      expect(chunks.last.to, today);
      expect(chunks.fold<int>(0, (s, c) => s + c.count), 11);
    });

    test('ocho semanas enteras desde el lunes de hace siete', () {
      final weeks = deliveries.lastWeeks();
      expect(weeks, hasLength(8));
      expect(weeks.first.from, DateTime(2026, 10, 26));
      expect(weeks.first.count, 5);
      expect(weeks.last.from, DateTime(2026, 12, 14));
      expect(weeks.last.count, 4);
      expect(HomeDeliveries.firstDay(today), DateTime(2026, 10, 26));
    });
  });

  group('horas', () {
    PeriodDetailItem sale(double amount, DateTime? at) => PeriodDetailItem(
          id: '$amount',
          documentNumber: '',
          description: 'Venta',
          secondaryText: '',
          amount: amount,
          transactionDate: today,
          sourceType: 'sales_invoice',
          occurredAt: at,
        );

    test('un día se reparte de dos en dos horas por la hora del taller', () {
      final points = homeHourPoints(
        today,
        [
          sale(10000, shopClockToUtc(2026, 12, 18, 10, 15)),
          sale(5000, shopClockToUtc(2026, 12, 18, 12, 40)),
          sale(2000, shopClockToUtc(2026, 12, 18, 12, 59)),
          sale(-1000, null),
        ],
        today: DateTime(2026, 12, 17),
      );
      expect(points.first.hour, 9);
      expect(points.first.income, 10000);
      expect(points[1].hour, 11);
      expect(points[1].income, 7000);
      expect(points.where((p) => p.hour != null).last.hour, 19);
      expect(points.last.hour, isNull, reason: 'lo que no tiene hora');
      expect(points.last.income, -1000);
      expect(points.every((p) => p.expense == null), isTrue);
    });

    test('una venta de noche abre su tramo', () {
      final points = homeHourPoints(
        today,
        [sale(9000, shopClockToUtc(2026, 12, 18, 22, 5))],
        today: DateTime(2026, 12, 17),
      );
      expect(points.last.hour, 21);
      expect(points.last.income, 9000);
    });
  });

  group('plata', () {
    test('el eje sube a un número redondo', () {
      expect(homeNiceTop(2575582), 3000000);
      expect(homeNiceTop(3060747), 4000000);
      expect(homeNiceTop(64000), 80000);
      expect(homeAxisMoney(2250000), r'$2,25 M');
      expect(homeAxisMoney(750000), r'$750k');
      expect(homeAxisMoney(0), r'$0');
    });

    test('el resultado lleva su signo', () {
      expect(homeSigned(41020), r'+$41.020');
      expect(homeSigned(-757), r'−$757');
      expect(homePercent(0.414), '41,4 %');
    });
  });
}
