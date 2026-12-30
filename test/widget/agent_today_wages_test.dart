import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_pay_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_wages.dart';
import 'package:vinabike_erp/modules/hr/services/wages_sheet_service.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_wages_sheet_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Los sueldos de una semana en la barra real, de la fila a quedar anotados, sin
/// salir de «Hoy». Las personas y los montos son inventados.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  final today = agentTodayPayDay(DateTime.now().toUtc());
  DateTime day(int daysAgo) => today.subtract(Duration(days: daysAgo));
  String on(DateTime day) => day.toIso8601String().substring(0, 10);

  // La semana que se paga es la última que cerró; la de antes sirve para dos.
  final monday = day(today.weekday - 1 + 7);
  final before = monday.subtract(const Duration(days: 7));
  DateTime closes(DateTime monday) => monday.add(const Duration(days: 5));

  late FakeAgentTodayService service;
  late FakeWagesSheetService wages;
  late AgentTodayBar bar;

  String keyOf(DateTime monday) => 'bill:wages:${on(monday)}';

  Map<String, Object?> row(
    DateTime monday,
    String id, {
    int amount = 285000,
    DateTime? due,
    List<Map<String, Object?>> same = const [],
  }) =>
      {
        'key': keyOf(monday),
        'kind': 'bill_due',
        'group': 'first',
        'audience': 'owner',
        'bill': {
          'key': 'wages:${on(monday)}',
          'kind': 'wages',
          'title':
              same.isEmpty ? 'Sueldos de la semana' : 'Sueldos de 2 semanas',
          'amount': amount,
          'on': on(due ?? monday.add(const Duration(days: 7))),
          'ref': id,
        },
        if (same.isNotEmpty) 'same': same,
      };

  Map<String, Object?> person(
    String line,
    String name,
    int toPay, {
    String? how = 'transfer',
    int advance = 0,
  }) =>
      {
        'line': line,
        'name': name,
        'total': toPay + advance,
        'due': toPay + advance,
        'to_pay': toPay,
        if (advance > 0)
          'advances': [
            {'id': 'a1', 'amount': advance, 'on': on(monday)}
          ],
        if (how != null) 'how': how,
        if (how != null)
          'how_name': how == 'cash' ? 'Efectivo' : 'Transferencia',
      };

  Map<String, Object?> week(
    DateTime monday,
    String id,
    List<Map<String, Object?>> people, {
    bool isOn = true,
  }) =>
      {
        'on': isOn,
        'id': id,
        'number': 'NOM-1',
        'version': 3,
        'status': 'draft',
        'from': on(monday),
        'to': on(monday.add(const Duration(days: 6))),
        'closes': on(closes(monday)),
        'people': people,
      };

  final three = [
    person('l1', 'Camila Rojas', 120000),
    person('l2', 'Matías Soto', 105000, advance: 30000),
    person('l3', 'Elena Díaz', 60000, how: 'cash'),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [row(monday, 'v1'), ...FakeAgentTodayService.defaultItems()])
      ..isOwner = true;
    wages = FakeWagesSheetService({'v1': week(monday, 'v1', three)});
    // La fila se va cuando no queda nadie, como en la base.
    wages
      ..onNoted = (() {
        if (wages.weeks['v1'] case final week?
            when (week['people']! as List)
                .every((person) => (person as Map)['due'] == 0)) {
          service.items.removeWhere((item) => item['key'] == keyOf(monday));
        }
      })
      ..onUndone = (() {
        if (service.items.every((item) => item['key'] != keyOf(monday))) {
          service.items.insert(0, row(monday, 'v1'));
        }
      });
    WagesSheetService.shared = wages;
  });

  tearDown(() => WagesSheetService.shared = WagesSheetService());

  Future<void> open(
    WidgetTester tester, {
    Size size = AgentTodayBar.desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    DateTime? of,
  }) async {
    bar = AgentTodayBar(service);
    await bar.pump(tester,
        size: size, brightness: brightness, textScale: textScale);
    final key = keyOf(of ?? monday);
    final row = find.byKey(ValueKey('agent-today-$key'));
    await bar.tap(
        tester, row.evaluate().isEmpty ? AgentTodayBar.run(key) : row);
    expect(find.byType(AgentTodayWages), findsOneWidget);
  }

  final action = AgentTodayBar.action;
  Finder part(String name) => find.byKey(ValueKey('agent-today-wages-$name'));
  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(AgentTodayWages), matching: finder);
  final undo = find.byKey(const ValueKey('agent-today-sheet-undo'));

  /// Lo que se mandó, sin la llave.
  List<String> sent() =>
      [for (final note in wages.noted) note.split(' · ').last];
  Set<String> keys() =>
      {for (final note in wages.noted) note.split(' · ').first};

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la fila a quedar anotados: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await open(tester, size: size, brightness: brightness);
        expect(find.text('Por pagar'), findsOneWidget);
        expect(find.textContaining('Sueldos del '), findsWidgets);
        expect(
            find.textContaining(r'$285.000', findRichText: true), findsWidgets);
        expect(inSheet(find.text('Camila Rojas')), findsOneWidget);
        // Lo que ya recibió se descuenta, y se ve cuánto.
        expect(find.text('Transferencia · adelanto\u00A0−\u2060\$30.000'),
            findsOneWidget);
        expect(inSheet(find.text(r'$105.000')), findsOneWidget);
        expect(inSheet(find.byType(FilledButton)), findsOneWidget,
            reason: 'un solo botón con relleno, además de «⋯»');
        await captureFrame('sueldos-1-ficha-$name');

        await bar.tap(tester, action);
        expect(find.text(r'Anotar $285.000'), findsOneWidget);
        expect(find.text('Transferencias'), findsOneWidget);
        await captureFrame('sueldos-2-anotar-$name');
        await bar.tap(tester, part('handed'));
        await captureFrame('sueldos-3-fecha-$name');

        await bar.tap(tester, action);
        expect(
            sent(),
            [
              'Camila Rojas 120000 ${on(today)}',
              'Matías Soto 105000 ${on(today)}',
              'Elena Díaz 60000 ${on(closes(monday))}',
            ],
            reason: 'el efectivo se entrega al cerrar la semana');
        expect(find.text(r'Pago anotado · $285.000'), findsOneWidget);
        expect(find.text('3 personas'), findsOneWidget);
        expect(find.text('Por llegar'), findsOneWidget);
        await captureFrame('sueldos-4-anotada-$name');
        expect(bar.workspaces.opened, isEmpty,
            reason: 'nunca se salió de aquí');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('el monto de una transferencia se copia; el del efectivo no',
      (tester) async {
    await open(tester);
    await bar.tap(tester, part('l2'));
    expect(bar.copied, ['105000'], reason: 'lo que falta, sin el adelanto');
    expect(find.descendant(of: part('l2'), matching: find.byIcon(Icons.check)),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.descendant(of: part('l2'), matching: find.byIcon(Icons.check)),
        findsNothing);
    expect(
        find.descendant(
            of: part('l3'), matching: find.byIcon(Icons.copy_rounded)),
        findsNothing);
    expect(find.descendant(of: part('l3'), matching: find.byType(InkWell)),
        findsNothing);
  });

  testWidgets('se paga a uno ahora y al resto después', (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, part('pick-l1'));
    await bar.tap(tester, part('pick-l2'));
    expect(find.text(r'Anotar $60.000'), findsOneWidget);
    // Sólo el efectivo: un solo día, con su nombre de siempre.
    expect(find.text('Fecha'), findsOneWidget);
    expect(part('sent'), findsNothing);
    await bar.tap(tester, action);
    expect(sent(), ['Elena Díaz 60000 ${on(closes(monday))}']);
    expect(find.text(r'Pago anotado · $60.000'), findsOneWidget);
    expect(find.descendant(of: part('left'), matching: find.text(r'$225.000')),
        findsOneWidget);
    expect(find.text('Cartola'), findsNothing,
        reason: 'el efectivo no pasa por el banco');
    await captureFrame('sueldos-5-falta-computador');

    // Queda anotado quién ya está.
    await bar.tap(tester, undo);
    expect(wages.undone, keys().toList());
    expect(find.text(r'Ya se pagó'), findsOneWidget);
  });

  testWidgets('a nadie marcado no se anota nada', (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    for (final line in ['l1', 'l2', 'l3']) {
      await bar.tap(tester, part('pick-$line'));
    }
    expect(
        tester
            .widget<FilledButton>(find.descendant(
                of: action, matching: find.byType(FilledButton)))
            .onPressed,
        isNull);
    expect(wages.noted, isEmpty);
  });

  testWidgets('un corte no paga dos veces, y deshacer es otra anotación',
      (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    wages.failures.add(WagesProblem.unknown);
    await bar.tap(tester, action);
    expect(find.text('No se pudo guardar'), findsOneWidget);
    await bar.tap(tester, action);
    expect(keys(), hasLength(1), reason: 'la misma llave en el reintento');
    expect(find.text(r'Pago anotado · $285.000'), findsOneWidget);

    await bar.tap(tester, undo);
    expect(find.text('Ya se pagó'), findsOneWidget);
    await bar.tap(tester, action);
    await bar.tap(tester, action);
    expect(keys(), hasLength(2));
    expect(find.text(r'Pago anotado · $285.000'), findsOneWidget);
  });

  testWidgets('la semana cambió mientras se miraba: montos nuevos y a mirar',
      (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    wages.failures.add(WagesProblem.changed);
    wages.weeks['v1'] = week(monday, 'v1', [
      person('l1', 'Camila Rojas', 130000),
      person('l3', 'Elena Díaz', 60000, how: 'cash'),
    ]);
    await bar.tap(tester, action);
    expect(find.text('La semana cambió · montos al día'), findsOneWidget);
    expect(inSheet(find.text(r'$130.000')), findsOneWidget);
    expect(
        find.textContaining(r'$190.000', findRichText: true), findsOneWidget);
    expect(find.text('Ya se pagó'), findsOneWidget,
        reason: 'no se anota lo que no se ha visto');
    await captureFrame('sueldos-6-cambio-computador');
  });

  testWidgets('otro la pagó recién', (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    wages.failures.add(WagesProblem.alreadyPaid);
    await bar.tap(tester, action);
    expect(find.text('Ya estaba pagada'), findsOneWidget);
    expect(undo, findsNothing);
  });

  testWidgets('lo que ya salió en la cartola no se deshace', (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, action);
    wages.failures.add(WagesProblem.inBank);
    await bar.tap(tester, undo);
    expect(find.text('Ya salió en la cartola'), findsOneWidget);
    expect(find.text(r'Pago anotado · $285.000'), findsOneWidget);
  });

  testWidgets('sin saber cómo se le paga a alguien, se ve en Nóminas',
      (tester) async {
    wages.weeks['v1'] = week(monday, 'v1', [
      person('l1', 'Camila Rojas', 120000),
      person('l2', 'Matías Soto', 105000, how: null),
    ]);
    await open(tester);
    expect(find.text('Falta elegir cómo se paga'), findsOneWidget);
    expect(find.text('Ya se pagó'), findsNothing);
    await bar.tap(tester, action);
    expect(bar.workspaces.opened, ['/hr/payroll?voucher=v1']);
  });

  testWidgets('con la base de antes, o apagado, se paga en Nóminas',
      (tester) async {
    wages.weeks.clear();
    await open(tester);
    expect(find.textContaining(r'$285.000', findRichText: true), findsWidgets,
        reason: 'lo que decía la fila');
    expect(find.text('Abrir en Nóminas'), findsOneWidget);
    await bar.tap(tester, action);
    expect(bar.workspaces.opened, ['/hr/payroll?voucher=v1']);
    // Al volver se pregunta de nuevo, por si ya se puede.
    wages.weeks['v1'] = week(monday, 'v1', three, isOn: false);
    await bar.tap(tester, action);
    expect(inSheet(find.text('Camila Rojas')), findsOneWidget);
    expect(find.text('Abrir en Nóminas'), findsOneWidget);
    expect(wages.noted, isEmpty);
  });

  testWidgets('la semana que corre se mira y no se anota', (tester) async {
    final running = day(today.weekday - 1);
    service.items = [
      row(running, 'v2', due: today.add(const Duration(days: 8))),
    ];
    wages.weeks['v2'] = {
      ...week(running, 'v2', three),
      'closes': on(today.add(const Duration(days: 1))),
    };
    await open(tester, of: running);
    expect(inSheet(find.text('Camila Rojas')), findsOneWidget);
    expect(find.text('Ya se pagó'), findsNothing);
    expect(action, findsNothing);
  });

  testWidgets('dos semanas en una fila se anotan de a una', (tester) async {
    service.items = [
      row(before, 'v0', amount: 465000, same: [
        {
          'key': keyOf(monday),
          'on': on(monday.add(const Duration(days: 7))),
          'amount': 285000,
        },
      ]),
      ...FakeAgentTodayService.defaultItems(),
    ];
    wages.weeks['v0'] = week(before, 'v0', [
      person('m1', 'Camila Rojas', 120000),
      person('m2', 'Elena Díaz', 60000, how: 'cash'),
    ]);
    wages.onNoted = () => service.items
      ..removeWhere((item) => item['key'] == keyOf(before))
      ..insert(0, row(monday, 'v1'));
    await open(tester, of: before);
    expect(find.textContaining('Sueldos de 2 semanas'), findsNothing,
        reason: 'la ficha es de una sola');
    expect(find.text('Sueldos ${agentTodayWagesWeek(keyOf(before))}'),
        findsOneWidget);
    expect(
        find.textContaining(r'$180.000', findRichText: true), findsOneWidget);
    expect(find.descendant(of: part('also'), matching: find.text(r'$285.000')),
        findsOneWidget);
    await captureFrame('sueldos-7-dos-semanas-computador');

    await bar.tap(tester, action);
    await bar.tap(tester, action);
    expect(find.text(r'Pago anotado · $180.000'), findsOneWidget);
    // La que sigue es la otra semana, apenas la lista se relee.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(
        find.text('Siguiente: Sueldos ${agentTodayWagesWeek(keyOf(monday))}'),
        findsOneWidget);
    await bar.tap(tester, AgentTodayBar.next);
    expect(inSheet(find.text('Matías Soto')), findsOneWidget);
    expect(find.text('Ya se pagó'), findsOneWidget);
  });

  testWidgets('a una sola persona no se le pregunta a quién', (tester) async {
    wages.weeks['v1'] =
        week(monday, 'v1', [person('l1', 'Camila Rojas', 120000)]);
    await open(tester);
    await bar.tap(tester, action);
    expect(part('pick-l1'), findsNothing);
    expect(find.text('Fecha'), findsOneWidget);
    await bar.tap(tester, action);
    expect(find.text('Camila Rojas'), findsOneWidget,
        reason: 'el recibo dice a quién');
  });

  testWidgets('si ya recibió todo como adelanto, se anota sin plata ni día',
      (tester) async {
    wages.weeks['v1'] =
        week(monday, 'v1', [person('l1', 'Camila Rojas', 0, advance: 120000)]);
    await open(tester);
    expect(find.text('Transferencia · adelanto\u00A0−\u2060\$120.000'),
        findsOneWidget);
    await bar.tap(tester, action);
    expect(find.text('Anotar'), findsOneWidget);
    expect(find.text('Fecha'), findsNothing);
    await bar.tap(tester, action);
    expect(sent(), ['Camila Rojas 0 ${on(closes(monday))}']);
    expect(find.text('Cartola'), findsNothing);
  });

  testWidgets('se puede decir otro día para las transferencias',
      (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, part('sent'));
    await bar.tap(tester, find.text('Ayer').last);
    await bar.tap(tester, action);
    expect(sent().first, 'Camila Rojas 120000 ${on(day(1))}');
    expect(sent().last, 'Elena Díaz 60000 ${on(closes(monday))}');
  });

  testWidgets('con letra grande cabe todo', (tester) async {
    await open(tester, size: AgentTodayBar.phone, textScale: 1.6);
    await captureFrame('sueldos-8-letra-grande-telefono');
    await bar.tap(tester, action);
    await captureFrame('sueldos-9-letra-grande-anotar-telefono');
    await bar.tap(tester, action);
    expect(tester.takeException(), isNull);
    expect(wages.noted, hasLength(3));
  });
}
