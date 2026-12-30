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
    List<HomeMoneyBasis> savedBases,
    FinancialProjectionRefreshCoordinator coordinator,
  }) build({
    HomePreferences preferences = const HomePreferences(),
    Future<HomePreferences> Function()? loadPreferences,
    bool failSave = false,
    Object? failMonths,
  }) {
    final reports = FakeReports(failMonths: failMonths);
    final coordinator = FinancialProjectionRefreshCoordinator(
      coalesceWindow: const Duration(milliseconds: 5),
      duplicateWindow: const Duration(milliseconds: 20),
    );
    final saved = <HomeRangePreference>[];
    final savedBases = <HomeMoneyBasis>[];
    final controller = HomeFinanceController(
      loader: HomeMoneyLoader(reports),
      loadPreferences: loadPreferences ?? () async => preferences,
      saveRange: (range) async {
        if (failSave) throw StateError('sin red');
        saved.add(range);
      },
      saveBasis: (basis) async {
        if (failSave) throw StateError('sin red');
        savedBases.add(basis);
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
      savedBases: savedBases,
      coordinator: coordinator,
    );
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 300));

  test('parte en el tramo de la estrella con las cifras del mes en curso',
      () async {
    final h = build(
      preferences: const HomePreferences(
        range: HomeRangePreference(range: HomeChartRange.year),
      ),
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

  // 2026-12-19: el Inicio nuevo partía en devengado y el de siempre en
  // efectivo. «Siempre el default fue el efectivo» (dueño).
  test('sin estrella guardada, parte en efectivo', () async {
    final h = build();
    h.reports.cashIncomeBase = 900000.0;
    await h.controller.start();
    await settle();
    expect(h.controller.basis, HomeMoneyBasis.cash);
    expect(h.controller.favorites.basis, HomeMoneyBasis.cash);
    expect(h.controller.figures!.income, 900000.0);
    expect(h.controller.points!.last.income, 900000.0);
    expect(h.reports.monthsRequests, 1);
    expect(h.reports.cashMonthsRequests, 1);
  });

  test('con la estrella en devengado parte ahí, sin mostrar antes el efectivo',
      () async {
    final star = Completer<HomePreferences>();
    final h = build(loadPreferences: () => star.future);
    h.reports.cashIncomeBase = 900000.0;
    final shown = <double>{};
    h.controller.addListener(() {
      final figures = h.controller.figures;
      if (figures != null) shown.add(figures.income);
    });
    unawaited(h.controller.start());
    await settle();
    expect(h.controller.figures, isNull, reason: 'la base aún no se sabe');
    expect(h.controller.spending, isNull);

    star.complete(const HomePreferences(basis: HomeMoneyBasis.accrual));
    await settle();
    expect(h.controller.basis, HomeMoneyBasis.accrual);
    expect(h.controller.figures!.income, 1000000.0);
    expect(h.controller.points, hasLength(6));
    expect(h.controller.spending, isNotNull);
    expect(shown, {1000000.0});
  });

  test('si la estrella no se puede leer, seis meses en efectivo', () async {
    final h = build(loadPreferences: () async => throw StateError('sin red'));
    await h.controller.start();
    await settle();
    expect(h.controller.basis, HomeMoneyBasis.cash);
    expect(h.controller.range, HomeChartRange.six);
    expect(h.controller.figures, isNotNull);
    expect(h.controller.points, hasLength(6));
  });

  test('lo elegido a mano antes de que llegue la estrella se queda', () async {
    final star = Completer<HomePreferences>();
    final h = build(loadPreferences: () => star.future);
    unawaited(h.controller.start());
    h.controller.chooseRange(HomeChartRange.week);
    h.controller.chooseBasis(HomeMoneyBasis.cash);
    star.complete(const HomePreferences(
      range: HomeRangePreference(range: HomeChartRange.year),
      basis: HomeMoneyBasis.accrual,
    ));
    await settle();
    expect(h.controller.range, HomeChartRange.week);
    expect(h.controller.basis, HomeMoneyBasis.cash);
    expect(h.controller.points, hasLength(7));
    expect(h.controller.favorites.range.range, HomeChartRange.year);
    expect(h.controller.favorites.basis, HomeMoneyBasis.accrual);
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
    await h.controller
        .pinRange(const HomeRangePreference(range: HomeChartRange.week));
    expect(h.saved.single.range, HomeChartRange.week);
    expect(h.controller.favorites.range.range, HomeChartRange.week);

    // La base tiene su propia estrella: no cambia la del tramo ni lo que se
    // está mirando.
    await h.controller.pinBasis(HomeMoneyBasis.accrual);
    expect(h.savedBases.single, HomeMoneyBasis.accrual);
    expect(h.controller.favorites.basis, HomeMoneyBasis.accrual);
    expect(h.controller.favorites.range.range, HomeChartRange.week);
    expect(h.controller.basis, HomeMoneyBasis.cash);

    final failing = build(failSave: true);
    await failing.controller.start();
    await settle();
    await expectLater(
      failing.controller.pinRange(
        const HomeRangePreference(range: HomeChartRange.month),
      ),
      throwsStateError,
    );
    await expectLater(
      failing.controller.pinBasis(HomeMoneyBasis.accrual),
      throwsStateError,
    );
    expect(failing.controller.favorites.range.range, HomeChartRange.six);
    expect(failing.controller.favorites.basis, HomeMoneyBasis.cash);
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

  // Al abrir, el canal en vivo entra un momento después y pide releer: la
  // primera respuesta se botaba y el gráfico esperaba a la segunda.
  test('una relectura no bota la respuesta que viene en camino', () async {
    final h = build();
    final first = h.reports.monthsGate = Completer<void>();
    await h.controller.start();
    final second = h.reports.monthsGate = Completer<void>();
    h.reports.incomeBase = 1200000.0;
    h.coordinator.recordCommitted(const FinancialProjectionChange(
      kind: FinancialProjectionChangeKind.revalidation,
      origin: FinancialProjectionChangeOrigin.remoteRealtime,
    ));
    await settle();
    expect(h.reports.monthsRequests, 2);

    first.complete();
    await settle();
    expect(h.controller.figures!.income, 1000000.0);
    expect(h.controller.points, hasLength(6));
    expect(h.controller.loadingMonths, isTrue, reason: 'viene otra');

    second.complete();
    await settle();
    expect(h.controller.figures!.income, 1200000.0);
    expect(h.controller.loadingMonths, isFalse);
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

  test('al cambiar de taller mandan las estrellas de ese taller', () async {
    var star = const HomePreferences(
      range: HomeRangePreference(range: HomeChartRange.year),
      basis: HomeMoneyBasis.accrual,
    );
    final h = build(loadPreferences: () async => star);
    await h.coordinator.synchronizeTenant('taller-a');
    await h.controller.start();
    await settle();
    expect(h.controller.basis, HomeMoneyBasis.accrual);

    star = const HomePreferences();
    await h.coordinator.synchronizeTenant('taller-b');
    await settle();
    expect(h.controller.favorites.range.range, HomeChartRange.six);
    expect(h.controller.favorites.basis, HomeMoneyBasis.cash);
    expect(h.controller.range, HomeChartRange.six);
    expect(h.controller.basis, HomeMoneyBasis.cash);
    expect(h.controller.points, hasLength(6));
  });

  test('cambiar de base vuelve a pedir todo con la base nueva', () async {
    final h = build();
    h.reports.cashIncomeBase = 900000.0;
    await h.controller.start();
    await settle();
    h.controller.chooseBasis(HomeMoneyBasis.accrual);
    expect(h.controller.points, isNull);
    expect(h.controller.figures, isNull);
    await settle();
    expect(h.reports.monthsRequests, 2);
    expect(h.reports.cashMonthsRequests, 1);
    expect(h.controller.figures!.income, 1000000.0);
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
