import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:vinabike_erp/modules/accounting/models/dashboard_metrics.dart';
import 'package:vinabike_erp/modules/accounting/services/financial_reports_service.dart';
import 'package:vinabike_erp/shared/home/home_queues.dart';
import 'package:vinabike_erp/shared/models/strategic_dashboard_metrics.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';

/// Lo que el Inicio lee, con cifras de prueba (sin datos reales).

class FakeReports extends FinancialReportsService {
  FakeReports({this.failMonths})
      : super(DatabaseService(
          client: SupabaseClient(
            'http://127.0.0.1:54321',
            'test-anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        ));

  final Object? failMonths;
  int monthsRequests = 0;
  int cashMonthsRequests = 0;
  int dailyRequests = 0;
  final List<DateTime> expenseStarts = [];

  /// Lo que vende el taller de la prueba: cambia para simular otro taller.
  double incomeBase = 1000000.0;

  /// Lo que cobra, si la prueba distingue las dos bases.
  double? cashIncomeBase;

  /// Si está puesto, la serie de meses espera a que se complete: así una
  /// respuesta llega tarde, después de cambiar de taller.
  Completer<void>? monthsGate;

  @override
  Future<List<MonthlyIncomeExpensePoint>> getIncomeExpenseTimeseries({
    int months = 12,
    bool isCashFlow = false,
  }) async {
    monthsRequests++;
    if (isCashFlow) cashMonthsRequests++;
    if (failMonths != null) throw failMonths!;
    final income = (isCashFlow ? cashIncomeBase : null) ?? incomeBase;
    final gate = monthsGate;
    if (gate != null) await gate.future;
    return [
      for (var back = months - 1; back >= 0; back--)
        MonthlyIncomeExpensePoint(
          periodStart: DateTime(2026, 12 - back),
          periodEnd: DateTime(2026, 13 - back, 0),
          income: income + back,
          expense: 800000.0 + back,
        ),
    ];
  }

  @override
  Future<List<MonthlyIncomeExpensePoint>> getIncomeExpenseDailyTimeseries({
    required DateTime startDate,
    required DateTime endDate,
    bool isCashFlow = false,
  }) async {
    dailyRequests++;
    final days = <MonthlyIncomeExpensePoint>[];
    for (var d = DateTime(startDate.year, startDate.month, startDate.day);
        !d.isAfter(endDate);
        d = DateTime(d.year, d.month, d.day + 1)) {
      days.add(MonthlyIncomeExpensePoint(
        periodStart: d,
        periodEnd: d,
        income: 50000,
        expense: 20000,
      ));
    }
    return days;
  }

  @override
  Future<List<PeriodDetailItem>> getExpensePeriodDetails({
    required DateTime startDate,
    required DateTime endDate,
    bool isCashFlow = false,
  }) async {
    if (failMonths != null) throw failMonths!;
    // En efectivo llega el instante en que el taller parte el mes; en
    // devengado, la fecha del asiento. Las dos se anotan como el día del taller.
    final shop = isCashFlow
        ? tz.TZDateTime.from(startDate, tz.getLocation('America/Santiago'))
        : startDate;
    expenseStarts.add(DateTime(shop.year, shop.month, shop.day));
    return [
      PeriodDetailItem(
        id: 'g1',
        documentNumber: 'CE-1',
        description: 'Arriendo',
        secondaryText: 'Arriendo de locales',
        amount: 300000,
        transactionDate: startDate,
        sourceType: 'expense_payment',
        accountId: 'arriendo',
      ),
      PeriodDetailItem(
        id: 'g2',
        documentNumber: 'CE-2',
        description: 'Flete',
        secondaryText: 'Transporte',
        amount: 20000,
        transactionDate: startDate,
        sourceType: 'expense_payment',
        accountId: 'transporte',
      ),
    ];
  }

  @override
  Future<List<PeriodDetailItem>> getIncomePeriodDetails({
    required DateTime startDate,
    required DateTime endDate,
    bool isCashFlow = false,
  }) async =>
      const [];
}

/// La franja con un trabajo en cada fila (los números son de prueba). [part]: lo
/// que espera el último, si no es la cámara ya pedida.
HomeQueues sampleQueues({
  bool empty = false,
  int toCollect = 61000,
  Map<String, Object?>? part,
}) =>
    HomeQueues.fromJson({
      'today': '2026-12-18',
      'pickup': {
        'count': empty ? 0 : 2,
        'to_collect': empty ? 0 : toCollect,
        'jobs': empty
            ? []
            : [
                {
                  'job_id': 'j-1',
                  'number': 'PG-T0001',
                  'bike': 'Bicicleta de prueba Uno',
                  'since': '2026-12-11',
                  'days': 7,
                  'to_collect': 52000,
                },
                {
                  'job_id': 'j-2',
                  'number': 'PG-T0002',
                  'bike': 'Bicicleta de prueba Dos',
                  'since': '2026-12-18',
                  'days': 0,
                  'to_collect': 9000,
                },
              ],
      },
      'stalled': {
        'count': empty ? 0 : 1,
        'after_days': 7,
        'jobs': empty
            ? []
            : [
                {
                  'job_id': 'j-3',
                  'number': 'PG-T0003',
                  'bike': 'Bicicleta de prueba Tres',
                  'stage': 'En Pausa',
                  'since': '2026-11-28',
                  'days': 20,
                },
              ],
      },
      'approval': {'count': 0, 'amount': 0, 'jobs': []},
      'parts': {
        'count': empty ? 0 : 1,
        'jobs': empty
            ? []
            : [
                {
                  'job_id': 'j-4',
                  'number': 'PG-T0004',
                  'bike': 'Bicicleta de prueba Cuatro',
                  'since': '2026-12-14',
                  'days': 4,
                  'parts': [
                    part ??
                        {
                          'name': 'Cámara de prueba 700 x 25',
                          'short': 'cámara',
                          'step': 'ordered',
                          'supplier': 'Proveedor de prueba',
                          'asked_at': '2026-12-10T20:27:00+00:00',
                        },
                  ],
                },
              ],
      },
      'in_shop': {
        'count': 6,
        'ages': [
          {'label': '0–2 días', 'count': 4},
          {'label': '3–5 días', 'count': 1},
          {'label': '6–10 días', 'count': 0},
          {'label': '11+ días', 'count': 1},
        ],
      },
    });

/// Las métricas de 31 días, con cifras de prueba. Sin [mechanicCost], como las
/// recibe quien no ve la contabilidad.
StrategicDashboardMetrics sampleMetrics({bool mechanicCost = true}) =>
    StrategicDashboardMetrics.fromJson({
      'period': {'start': '2026-11-18', 'end': '2026-12-18', 'days': 31},
      'flow': {
        'approvalMedianHours': 3.6,
        'approvalSamples': 12,
        'startMedianHours': 10.9,
        'startSamples': 12,
        'executionMedianHours': 3.0,
        'executionSamples': 12,
        'totalMedianHours': 76.8,
        'totalSamples': 20,
        'deliveredCount': 40,
        'onTimeRate': 0.25,
        'onTimeSamples': 4,
        'approvalRate': 0.913,
        'decisionSamples': 23,
      },
      'load': {'activeCount': 13, 'overdueCount': 0, 'ageBuckets': []},
      'value': {
        'netSales': 2600000,
        'serviceSales': 1000000,
        'productSales': 1600000,
        'unclassifiedSales': 0,
        'serviceSalesShare': 0.38,
        'productSalesShare': 0.62,
        'workshopServiceSales': 950000,
        'productGrossMarginRate': 0.64,
        'businessOpenHours': 207,
        'mechanicAttendanceHours': 160,
        'mechanicCount': 2,
        'mechanicEquivalentCoverage': 0.77,
        'serviceSalesPerAttendanceHour': 5900,
        'netSalesPerAttendanceHour': 13000,
        if (mechanicCost) 'mechanicCostUsed': 490000,
        if (mechanicCost) 'laborContribution': 460000,
      },
      'inventory': {
        'soldProducts': 78,
        'unitsSold': 163,
        'stockCoverDays': 32,
        'stagnantProductCount': 419,
        'stagnantStockValue': 4199472,
        'topProducts': [
          {
            'productId': 'p1',
            'name': 'Producto de prueba A',
            'units': 9,
            'sales': 73000
          },
          {
            'productId': 'p2',
            'name': 'Producto de prueba B',
            'units': 7,
            'sales': 94000
          },
        ],
      },
      'weekly': [],
    });
