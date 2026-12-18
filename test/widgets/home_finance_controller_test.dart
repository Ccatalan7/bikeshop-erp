import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz_data;

import 'package:vinabike_erp/modules/accounting/services/financial_projection_refresh_coordinator.dart';
import 'package:vinabike_erp/shared/home/home_finance_controller.dart';
import 'package:vinabike_erp/shared/home/home_money.dart';
import 'package:vinabike_erp/shared/home/home_range.dart';
import '../support/home_fakes.dart';

/// Finanzas del Inicio: el tramo decide sólo el gráfico; las cifras y el
/// anillo son del mes en curso o del que se toque (dueño, 2026-12-18).
void main() {
  setUpAll(tz_data.initializeTimeZones);
  final today = DateTime(2026, 12, 18);

  ({
    HomeFinanceController controller,
    FakeReports reports,
    List<HomeRangePreference> saved,
    FinancialProjectionRefreshCoordinator coordinator,
  }) build({
    HomeRangePreference preference = HomeRangePreference.fallback,
    Object? failPreference,
    bool failSave = false,
    Object? failMonths,
  }) {
    final reports = FakeReports(failMonths: failMonths);
    final coordinator = FinancialProjectionRefreshCoordinator(
      coalesceWindow: const Duration(milliseconds: 5),
      duplicateWindow: const Duration(milliseconds: 20),
    );
    final saved = <HomeRangePreference>[];
    final controller = HomeFinanceController(
      loader: HomeMoneyLoader(reports),
      loadPreference: () async {
        if (failPreference != null) throw failPreference;
        return preference;
      },
      savePreference: (p) async {
        if (failSave) throw StateError('sin red');
        saved.add(p);
      },
      today: () => today,
      coordinator: coordinator,
    );
    addTearDown(controller.dispose);
    addTearDown(coordinator.dispose);
    return (
      controller: controller,
      reports: reports,
      saved: saved,
      coordinator: coordinator,
    );
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 300));

  test('parte en el tramo de la estrella con las cifras del mes en curso',
      () async {
    final h = build(
      preference: const HomeRangePreference(range: HomeChartRange.year),
    );
    await h.controller.start();
    await settle();

    expect(h.controller.range, HomeChartRange.year);
    expect(h.controller.points, hasLength(12));
    expect(h.controller.points!.last.running, isTrue);
    expect(h.reports.dailyRequests, 0, reason: 'doce meses salen de los meses');
    expect(h.controller.figures!.month, DateTime(2026, 12));
    expect(h.controller.figures!.income, 1000000);
    expect(h.controller.spending!.month, DateTime(2026, 12));
    expect(h.reports.expenseStarts.single, DateTime(2026, 12));
  });

  test('sin estrella guardada, seis meses', () async {
    final h = build();
    await h.controller.start();
    await settle();
    expect(h.controller.range, HomeChartRange.six);
    expect(h.controller.points, hasLength(6));
    expect(h.controller.points!.first.from, DateTime(2026, 7));
  });

  test('el tramo cambia el gráfico y no las cifras', () async {
    final h = build();
    await h.controller.start();
    await settle();
    final before = h.controller.figures!.income;

    h.controller.chooseRange(HomeChartRange.week);
    await settle();

    expect(h.reports.dailyRequests, 1);
    expect(h.controller.points, hasLength(7));
    expect(h.controller.points!.first.from, DateTime(2026, 12, 12));
    expect(h.controller.figures!.income, before);
    expect(h.controller.selectedMonth, DateTime(2026, 12));
  });

  test('tocar un mes trae sus cifras y su anillo; «Mes actual» vuelve',
      () async {
    final h = build();
    await h.controller.start();
    await settle();

    h.controller.selectMonth(DateTime(2026, 11, 20));
    expect(h.controller.selectedMonth, DateTime(2026, 11));
    expect(h.controller.figures!.income, 1000001);
    await settle();
    expect(h.controller.spending!.month, DateTime(2026, 11));
    expect(h.reports.expenseStarts.last, DateTime(2026, 11));

    h.controller.backToCurrentMonth();
    expect(h.controller.showingCurrentMonth, isTrue);
  });

  test('arrastrar por los meses pide un solo anillo', () async {
    final h = build();
    await h.controller.start();
    await settle();
    final before = h.reports.expenseStarts.length;
    for (var month = 7; month <= 11; month++) {
      h.controller.selectMonth(DateTime(2026, month));
    }
    await settle();
    expect(h.reports.expenseStarts.length, before + 1);
    expect(h.reports.expenseStarts.last, DateTime(2026, 11));
  });

  test('la estrella se guarda; si no se puede, vuelve la de antes', () async {
    final h = build();
    await h.controller.start();
    await settle();
    await h.controller.pin(const HomeRangePreference(range: HomeChartRange.week));
    expect(h.saved.single.range, HomeChartRange.week);
    expect(h.controller.favorite.range, HomeChartRange.week);

    final failing = build(failSave: true);
    await failing.controller.start();
    await settle();
    await expectLater(
      failing.controller.pin(
        const HomeRangePreference(range: HomeChartRange.month),
      ),
      throwsStateError,
    );
    expect(failing.controller.favorite.range, HomeChartRange.six);
  });

  test('un cambio de plata vuelve a pedir sin borrar lo que se ve', () async {
    final h = build();
    await h.controller.start();
    await settle();
    final monthsBefore = h.reports.monthsRequests;

    h.coordinator.recordCommitted(const FinancialProjectionChange(
      kind: FinancialProjectionChangeKind.salesInvoice,
      origin: FinancialProjectionChangeOrigin.localCommit,
      entityId: 'venta-1',
    ));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(h.controller.points, isNotNull, reason: 'lo anterior sigue a la vista');
    await settle();
    expect(h.reports.monthsRequests, monthsBefore + 1);
  });

  // Lo que cuidaban las pruebas del tablero anterior: al cambiar de taller,
  // lo del anterior deja de verse al tiro y una respuesta suya que llega
  // tarde no vuelve a aparecer.
  test('al cambiar de taller nada del anterior queda ni vuelve', () async {
    final h = build();
    await h.coordinator.synchronizeTenant('taller-a');
    await h.controller.start();
    await settle();
    expect(h.controller.figures!.income, 1000000.0);

    // Una relectura del taller A queda en el aire…
    final late = Completer<void>();
    h.reports.monthsGate = late;
    unawaited(h.controller.refresh());
    await Future<void>.delayed(const Duration(milliseconds: 10));

    // …y en eso se cambia al taller B, que vende otra cosa.
    h.reports
      ..monthsGate = null
      ..incomeBase = 7000000.0;
    await h.coordinator.synchronizeTenant('taller-b');
    expect(h.controller.points, isNull, reason: 'se borra al cambiar');
    expect(h.controller.figures, isNull);
    await settle();
    expect(h.controller.figures!.income, 7000000.0);

    // Llega tarde la respuesta del taller A: se descarta.
    late.complete();
    await settle();
    expect(h.controller.figures!.income, 7000000.0);
  });

  test('cambiar de base vuelve a pedir todo con la base nueva', () async {
    final h = build();
    await h.controller.start();
    await settle();
    h.controller.setCash(true);
    expect(h.controller.points, isNull);
    await settle();
    expect(h.reports.cashMonthsRequests, 1);
    expect(h.controller.points, hasLength(6));
    expect(h.controller.spendingFailed, isFalse);
    expect(h.controller.spending!.month, DateTime(2026, 12));
  });

  test('sin autoridad contable dice quién lo ve y no pide más', () async {
    final h = build(
      failMonths: const PostgrestException(
        message: 'Accounting access denied',
        code: '42501',
      ),
    );
    await h.controller.start();
    await settle();
    expect(h.controller.accessDenied, isTrue);
    expect(h.controller.points, isNull);
  });
}
