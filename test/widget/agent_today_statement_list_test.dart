import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_ahead_copy.dart';
import 'package:vinabike_erp/modules/accounting/services/bill_sheet_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_bill.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_bill_sheet_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/today_jobs_fixture.dart' show todayAt;
import '../support/today_shop_day_fixture.dart';

/// Lo que la próxima cartola va a contestar no se pregunta: queda en una línea
/// cerrada, en las dos listas de «Hoy» (dueño, 2026-12-29: «va acumulando muchas
/// cosas que hay que saldarlas manualmente día a día, pero yo no tengo tiempo
/// para hacer eso»).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  DateTime day(int days) {
    final today = shopTime(DateTime.now().toUtc());
    return DateTime.utc(today.year, today.month, today.day + days);
  }

  String iso(int days) => day(days).toIso8601String().split('T').first;

  Map<String, Object?> bill(
    String key,
    String title,
    int amount,
    int on, {
    String kind = 'planned',
    bool estimated = false,
    List<Map<String, Object?>> same = const [],
  }) =>
      {
        'key': 'bill:$key',
        'kind': kind == 'wages' ? 'bill_due' : 'bill_unclear',
        'group': 'calm',
        'audience': 'owner',
        'bill': {
          'key': key,
          'kind': kind,
          'title': title,
          'amount': amount,
          'on': iso(on),
          if (estimated) 'estimated': true,
        },
        if (same.isNotEmpty) 'same': same,
      };

  late FakeAgentTodayService service;
  late AgentTodayBar bar;

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(items: todayShopRows())
      ..byWeight = true
      ..isOwner = true
      ..hours = (todayAt(0, 10, 30), todayAt(0, 19))
      ..done = todayShopDone()
      ..events = todayShopAlone()
      ..statement = (
        through: iso(-13),
        items: [
          bill('planned:1', 'Contador', 42000, -9),
          bill('vat:1', 'IVA del mes', 87300, -8, kind: 'vat', estimated: true),
          bill('wages:1', 'Sueldos de 2 semanas', 262000, -8,
              kind: 'wages',
              same: [
                {'key': 'bill:wages:2', 'on': iso(-1), 'amount': 131000},
              ]),
        ],
      );
    bar = AgentTodayBar(service);
    BillSheetService.shared = FakeBillSheetService();
  });
  tearDown(() => BillSheetService.shared = BillSheetService());

  final line = find.byKey(const ValueKey('agent-today-statement'));
  Finder inLine(String text) =>
      find.descendant(of: line, matching: find.text(text));
  Finder row(String key) => find.byKey(ValueKey('agent-today-bill:$key'));

  final list = find
      .descendant(
          of: find.byType(AgentTodayView), matching: find.byType(Scrollable))
      .first;

  /// Se abre y se cierra tocando su nombre: en la de siempre, la misma pieza
  /// trae sus filas.
  Future<void> toggle(WidgetTester tester) => bar.tap(tester,
      find.descendant(of: line, matching: find.textContaining('la cartola')));

  /// Al final de la lista, que sólo arma lo que se ve.
  Future<void> open(WidgetTester tester) async {
    await tester.scrollUntilVisible(line, 300, scrollable: list);
    await toggle(tester);
  }

  for (final isShort in [true, false]) {
    group(isShort ? 'la lista corta' : 'la de siempre', () {
      setUp(() => NewScreens.showsNew = isShort);
      tearDown(() => NewScreens.showsNew = true);

      testWidgets('una línea cerrada dice cuántos y cuánto; abierta, cada uno',
          (tester) async {
        await bar.pump(tester, size: const Size(412, 3000));
        final urgent = bar.today.today!.urgent;
        if (isShort) {
          expect(inLine(r'3 esperan la cartola · $391.300'), findsOneWidget);
        } else {
          expect(inLine('Esperan la cartola'), findsOneWidget);
          expect(inLine(r'3 · $391.300'), findsOneWidget);
        }
        // Debajo de lo que ya se hizo, y sin contar en el número.
        expect(
            tester.getTopLeft(line).dy,
            greaterThan(
                tester.getTopLeft(find.textContaining('utomátic').last).dy));
        expect(find.text('Contador'), findsNothing);

        await open(tester);
        expect(row('planned:1'), findsOneWidget);
        expect(
            find.text(
                '\$42.000 · venció el ${aheadDay(day(-9), today: day(0))}'),
            findsOneWidget);
        expect(find.textContaining(r'$87.300 · estimado'), findsOneWidget);
        expect(find.text('Cartola hasta el ${aheadShortDay(day(-13))}'),
            findsOneWidget);
        // Nada que apurar: ni botones ni más cosas en el número.
        expect(find.text('Ya se pagó'), findsNothing);
        expect(find.text('Pagar'), findsNothing);
        expect(bar.today.today!.urgent, urgent);
        expect(tester.takeException(), isNull);

        await toggle(tester);
        expect(find.text('Contador'), findsNothing);
      });

      testWidgets('tocar uno lleva a anotarlo a mano', (tester) async {
        await bar.pump(tester, size: const Size(412, 3000));
        await open(tester);
        await bar.tap(tester, row('planned:1'));
        expect(find.byType(AgentTodayBill), findsOneWidget);
        expect(find.text('Ya se pagó'), findsOneWidget);
        expect(find.text('Ya no está pendiente'), findsNothing);
        expect(bar.workspaces.opened, isEmpty);
      });

      testWidgets('su ficha no lo da por resuelto, y sacarlo se deshace',
          (tester) async {
        await bar.pump(tester, size: const Size(412, 3000));
        await open(tester);
        // Dos semanas juntas tienen algo más que decir.
        await bar.tap(tester, row('wages:1'));
        final sheet = find.byType(AgentTodaySheetView);
        expect(sheet, findsOneWidget);
        expect(find.text('Ya no está pendiente'), findsNothing);
        expect(find.descendant(of: sheet, matching: find.text('Pagar')),
            findsOneWidget);
        // Ya espera: no se deja para después.
        await bar.tap(
            tester, find.byKey(const ValueKey('agent-today-sheet-more')));
        expect(find.text('Después'), findsNothing);
        expect(find.text('Pasar a alguien'), findsNothing);
        await bar.tap(tester, find.text('No corresponde'));
        await bar.tap(tester, find.text('Otra cosa'));
        await tester.enterText(
            find.byKey(const ValueKey('agent-today-sheet-reason')), 'ya fue');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(service.marks, contains('dismissed bill:wages:1'));

        bar.toolbar.closeAssistantPage();
        await tester.pumpAndSettle();
        expect(row('wages:1'), findsNothing);
        expect(
            inLine(
                isShort ? r'2 esperan la cartola · $129.300' : r'2 · $129.300'),
            findsOneWidget);
      });

      testWidgets('sin nada esperando no hay línea', (tester) async {
        service.statement = null;
        await bar.pump(tester, size: const Size(412, 3000));
        expect(line, findsNothing);
        expect(find.textContaining('artola'), findsNothing);
      });

      testWidgets('con letra grande cabe', (tester) async {
        await bar.pump(tester, size: const Size(360, 3000), textScale: 1.6);
        await open(tester);
        expect(tester.takeException(), isNull);
      });

      for (final (screen, size) in [
        ('telefono', const Size(412, 892)),
        ('computador', AgentTodayBar.desktop),
      ]) {
        for (final brightness in Brightness.values) {
          testWidgets('captura: $screen, ${brightness.name}', (tester) async {
            await bar.pump(tester, size: size, brightness: brightness);
            await open(tester);
            await tester.drag(list, const Offset(0, -900));
            await tester.pumpAndSettle();
            await captureFrame(
                'b5-cartola-${isShort ? 'corta' : 'siempre'}-$screen-${brightness.name}');
          });
        }
      }
    });
  }
}
