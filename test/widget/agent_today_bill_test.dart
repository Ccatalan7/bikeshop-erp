import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/bill_sheet_service.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_ahead_service.dart';
import 'package:vinabike_erp/modules/accounting/services/expense_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_pay_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_bill.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_bill_sheet_service.dart';
import '../support/fake_cash_ahead_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Una cuenta por pagar en la barra real, de la fila a quedar anotada, sin
/// salir de «Hoy». Los montos y los nombres son inventados.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  const key = 'bill:vat:2026-11';
  const billKey = 'vat:2026-11';
  final today = agentTodayPayDay(DateTime.now().toUtc());
  String on(int daysAgo) => today
      .subtract(Duration(days: daysAgo))
      .toIso8601String()
      .substring(0, 10);

  late FakeAgentTodayService service;
  late _Ledger ledger;
  late _Expenses expenses;
  late AgentTodayBar bar;

  Map<String, Object?> vat({int daysAgo = 9, String? missing}) => {
        'key': key,
        'kind': missing == null ? 'bill_unclear' : 'bill_due',
        'group': missing == null ? 'calm' : 'first',
        'audience': 'owner',
        'bill': {
          'key': billKey,
          'kind': 'vat',
          'title': 'IVA de noviembre',
          'amount': 90000,
          'on': on(daysAgo),
          'estimated': true,
          if (missing != null) 'missing': missing,
        },
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [vat(), ...FakeAgentTodayService.defaultItems()])
      ..isOwner = true;
    ledger = _Ledger()
      ..onSettled =
          (() => service.items.removeWhere((row) => row['key'] == key))
      ..onUndone = (() => service.items.insert(0, vat()));
    expenses = _Expenses();
    openBillLedger = () => ledger;
    BillSheetService.shared = FakeBillSheetService({
      billKey: {
        'vat': {'sales': 200000, 'purchases': 95000, 'carried': 15000},
        'last': {'amount': 88000, 'on': on(40), 'source': 'bank'},
        'outside': 30000,
      },
    });
  });

  tearDown(() {
    openBillLedger = CashAheadService.new;
    BillSheetService.shared = BillSheetService();
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = AgentTodayBar.desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<ExpenseService?>.value(value: expenses),
    ]);
    await bar.pump(tester,
        size: size, brightness: brightness, textScale: textScale);
    // Arriba, en la tarjeta de lo que toca, se entra por su botón.
    final row = find.byKey(const ValueKey('agent-today-$key'));
    await bar.tap(
        tester, row.evaluate().isEmpty ? AgentTodayBar.run(key) : row);
    expect(find.byType(AgentTodayBill), findsOneWidget);
  }

  final action = AgentTodayBar.action;
  Finder part(String name) => find.byKey(ValueKey('agent-today-bill-$name'));

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la fila a quedar anotada: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await open(tester, size: size, brightness: brightness);
        expect(find.text('No aparece pagado'), findsOneWidget);
        expect(find.text('IVA de noviembre'), findsWidgets);
        expect(
            find.textContaining(r'$90.000', findRichText: true), findsWidgets);
        // De dónde sale la cifra, con sus signos.
        expect(find.text(r'$200.000'), findsOneWidget);
        expect(find.text(r'−$95.000'), findsOneWidget);
        expect(find.text(r'−$15.000'), findsOneWidget);
        // Es una estimación: no se copia para llevarla al banco.
        expect(
            find.byKey(const ValueKey('agent-today-pay-copy')), findsNothing);
        expect(
          find.descendant(
              of: find.byType(AgentTodayBill),
              matching: find.byType(FilledButton)),
          findsOneWidget,
          reason: 'un solo botón con relleno, además de «⋯»',
        );
        await captureFrame('cuenta-1-ficha-$name');

        await bar.tap(tester, action);
        expect(find.text(r'Anotar $90.000'), findsOneWidget);
        await captureFrame('cuenta-2-anotar-$name');
        await bar.tap(tester, part('source'));
        await captureFrame('cuenta-2b-salio-$name');
        await bar.tap(tester, find.text('Lo puso otra persona'));
        await bar.tap(tester, part('day'));
        await captureFrame('cuenta-2c-fecha-$name');
        await bar.tap(tester, find.text('Ayer'));
        await bar.tap(tester, action);

        expect(ledger.sent, ['pagado $billKey 90000 ${on(1)} owner']);
        expect(find.text(r'Pago anotado · $90.000'), findsOneWidget);
        expect(find.text('Ayer · lo puso otra persona'), findsOneWidget);
        expect(find.text('Cartola'), findsNothing,
            reason: 'no salió del banco');
        await captureFrame('cuenta-3-anotada-$name');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('parte del banco, el día que vencía, y «Deshacer» la devuelve',
      (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, action);
    expect(ledger.sent, ['pagado $billKey 90000 ${on(9)} bank']);
    expect(find.text('Por llegar'), findsOneWidget);
    await bar.tap(tester, find.text('Deshacer'));
    expect(ledger.sent.last, 'deshacer $billKey');
    expect(expenses.deleted, isEmpty);
    expect(find.text('Ya se pagó'), findsOneWidget);
  });

  testWidgets('el botón de la fila abre la ficha: no anota nada',
      (tester) async {
    bar = AgentTodayBar(service);
    await bar.pump(tester);
    await bar.tap(tester, AgentTodayBar.run(key));
    expect(find.byType(AgentTodayBill), findsOneWidget);
    expect(ledger.sent, isEmpty);
    expect(bar.workspaces.opened, isEmpty);
  });

  testWidgets('si la cartola cubre ese día y no la trae, salió después',
      (tester) async {
    service.items = [vat(missing: on(3))];
    await open(tester);
    expect(find.text('No está en la cartola'), findsOneWidget);
    await bar.tap(tester, action);
    await bar.tap(tester, action);
    expect(ledger.sent, ['pagado $billKey 90000 ${on(0)} bank']);
  });

  testWidgets('de la caja deja un gasto, y deshacer lo borra primero',
      (tester) async {
    ledger.expenseId = 'gasto-1';
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, part('source'));
    await bar.tap(tester, find.text('De la caja'));
    await bar.tap(tester, action);
    expect(ledger.sent, ['pagado $billKey 90000 ${on(9)} cash']);
    await bar.tap(tester, find.text('Deshacer'));
    expect(expenses.deleted, ['gasto-1']);
    expect(ledger.sent.last, 'deshacer $billKey');
  });

  testWidgets('el efectivo por depositar se ofrece sólo si lo hay',
      (tester) async {
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, part('source'));
    expect(find.text('De lo que iba al banco'), findsOneWidget);
  });

  testWidgets('sin poder leer el detalle se anota igual', (tester) async {
    BillSheetService.shared = FakeBillSheetService();
    await open(tester);
    expect(find.text('De dónde sale'), findsNothing);
    await bar.tap(tester, action);
    await bar.tap(tester, part('source'));
    expect(find.text('De lo que iba al banco'), findsNothing);
    await bar.tap(tester, action);
    expect(ledger.sent, hasLength(1));
  });

  testWidgets('el monto se corrige ahí mismo, y si falla no se pierde',
      (tester) async {
    ledger.failures.add(StateError('sin red'));
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, part('amount'));
    await tester.enterText(
        find.byKey(const ValueKey('agent-today-transfer-amount-field')),
        '87500');
    await tester.pumpAndSettle();
    // Sin apretar «Listo»: lo escrito vale igual.
    await bar.tap(tester, action);
    expect(find.text('No se pudo anotar'), findsOneWidget);
    expect(find.text(r'Anotar $87.500'), findsOneWidget);
    await bar.tap(tester, action);
    expect(ledger.sent.last, 'pagado $billKey 87500 ${on(9)} bank');
    expect(find.text(r'Pago anotado · $87.500'), findsOneWidget);
  });

  testWidgets('si otra persona ya la anotó, lo dice y no ofrece deshacer',
      (tester) async {
    ledger.already = true;
    await open(tester);
    await bar.tap(tester, action);
    await bar.tap(tester, action);
    expect(find.text('Ya estaba anotado'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('«No se debe» también la saca de «Disponible»', (tester) async {
    await open(tester);
    await bar.tap(tester, AgentTodayBar.more);
    await captureFrame('cuenta-4-mas-computador-light');
    await bar.tap(tester, find.text('No corresponde'));
    await bar.tap(tester, find.text('No se debe'));
    expect(ledger.sent, ['pagado $billKey 90000 ${on(0)} none']);
    expect(find.text('Fuera de la lista'), findsOneWidget);
    await bar.tap(tester, find.text('Deshacer'));
    expect(ledger.sent.last, 'deshacer $billKey');
  });

  testWidgets('lo que no se estima se copia en puras cifras', (tester) async {
    service.items = [
      {
        'key': 'bill:planned:p1:x',
        'kind': 'bill_due',
        'group': 'first',
        'audience': 'owner',
        'bill': {
          'key': 'planned:p1:x',
          'kind': 'planned',
          'title': 'Contador Prueba',
          'amount': 41000,
          'on': on(0),
        },
      },
    ];
    bar = AgentTodayBar(service);
    await bar.pump(tester);
    await bar.tap(tester, AgentTodayBar.run('bill:planned:p1:x'));
    expect(find.text('Vence hoy'), findsOneWidget);
    await bar.tap(tester, find.byKey(const ValueKey('agent-today-pay-copy')));
    expect(bar.copied, ['41000']);
    // Lo de a veces: cambiarla se hace en «Disponible».
    await bar.tap(tester, AgentTodayBar.more);
    await bar.tap(tester, part('available'));
    expect(
        bar.workspaces.opened, ['/accounting/available?bill=planned%3Ap1%3Ax']);
  });

  testWidgets('con letra grande y en el teléfono no se corta nada',
      (tester) async {
    await open(tester, size: const Size(384, 820), textScale: 1.4);
    expect(tester.takeException(), isNull);
    await captureFrame('cuenta-letra-grande');
    await bar.tap(tester, action);
    await bar.tap(tester, part('source'));
    expect(tester.takeException(), isNull);
  });
}

class _Ledger extends FakeCashAheadService {
  void Function()? onSettled;
  void Function()? onUndone;
  bool already = false;

  @override
  Future<BillSettlement> settle(
    String key, {
    required int amount,
    required DateTime paidOn,
    required source,
  }) async {
    final saved =
        await super.settle(key, amount: amount, paidOn: paidOn, source: source);
    onSettled?.call();
    return BillSettlement(
        key: key, expenseId: saved.expenseId, already: already);
  }

  @override
  Future<void> undo(String key) async {
    await super.undo(key);
    onUndone?.call();
  }
}

class _Expenses extends ChangeNotifier implements ExpenseService {
  final deleted = <String>[];

  @override
  Future<void> deleteExpense(String id) async => deleted.add(id);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
