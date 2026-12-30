import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/shop_computer_controller.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_clock_panel.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_computer_gate.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_mark_entry.dart';
import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_computer.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';

/// El reloj control del computador del taller: marcar la entrada pide confirmarse, y
/// marcar la salida ofrece la cuenta a quien sigue. Todo inventado.
void main() {
  // Miércoles 16 de diciembre de 2026, 14:00 en el taller.
  final start = DateTime.utc(2026, 12, 16, 17);
  final opened = DateTime.utc(2026, 12, 16, 13, 43);

  setUpAll(prepareFrameCapture);

  late DateTime now;
  late Duration idle;
  late FakeShopVault vault;
  late FakeShopBase base;
  late FakeShopSessions sessions;
  late ShopComputerController shop;
  late FakeTodayHandoffService handoffs;
  late FakeAgentTodayService service;
  late AgentTodayController today;
  late WorkspaceManager workspaces;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = start;
    idle = Duration.zero;
    TodayHandoffService.shared = handoffs = FakeTodayHandoffService();
    service = FakeAgentTodayService();
    today = AgentTodayController(service: service);
    addTearDown(UnsavedWork.reset);
  });

  ShopPerson person(String id, String name,
          {bool here = true, bool account = true, ForgottenExit? forgot}) =>
      ShopPerson(
        employeeId: 'e-$id',
        firstName: name,
        name: '$name Ejemplo',
        userId: account ? id : null,
        since: here ? opened : null,
        forgot: forgot,
      );

  /// El martes 15 entró a las 10:10 y se fue sin marcar.
  final forgot = ForgottenExit(
    since: DateTime.utc(2026, 12, 15, 13, 10),
    out: DateTime.utc(2026, 12, 15, 22),
  );

  /// Aurora le pasa lo suyo a Benito.
  Map<String, Object?> team() => {
        'day': '2026-12-16',
        'people': [
          {
            'employee_id': 'e-aurora',
            'name': 'Aurora',
            'here': false,
            'day': '2026-12-17',
            'next': {'employee_id': 'e-benito', 'day': '2026-12-16'},
          },
          {
            'employee_id': 'e-benito',
            'name': 'Benito',
            'here': true,
            'until': '2026-12-16T22:00:00Z',
            'day': '2026-12-16',
          },
        ],
      };

  void withPending() {
    service
      ..team = team()
      ..items = [
        for (final item in service.items)
          if (item['key'] == 'job:job-4:job_workshop' ||
              item['key'] == service.items.first['key'])
            {
              ...item,
              'thing': {
                'subject': 'cosa:${item['key']}',
                'work': 'fix',
                'turn': true,
              },
            },
      ];
  }

  Future<void> settle(WidgetTester tester) async {
    for (var turn = 0; turn < 8; turn++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    List<ShopPerson> crew, {
    Brightness brightness = Brightness.light,
    String desk = 'aurora',
    Widget? panel,
  }) async {
    tester.view
      ..physicalSize = const Size(1180, 800) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    vault = FakeShopVault(secret_: 'secreto');
    sessions = FakeShopSessions(vault)
      ..current = FakeShopSessions.session(desk);
    base = FakeShopBase(now: () => now)
      ..caller = (() => sessions.current?.user.id)
      ..crew = crew
      ..desk = desk
      ..how = ShopEntry.phone
      ..deskSince = opened
      ..confirmedAt = opened;
    base.inside[desk] = opened;
    shop = ShopComputerController(
      gateway: base,
      vault: vault,
      sessions: sessions,
      deviceKey: () async => 'este-equipo',
      idleFor: () => idle,
      now: () => now,
    );
    final appearance =
        AppearanceService(companySettingsLoader: (_) async => []);
    addTearDown(appearance.dispose);
    workspaces = WorkspaceManager(sessionIdentity: 'salida-prueba')
      ..addWorkspace(initialRoute: '/taller/pegas', title: 'Trabajos')
      ..addWorkspace(initialRoute: '/clientes', title: 'Clientes');
    await today.refresh();
    await tester.pumpWidget(MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider<ShopComputerController?>.value(value: shop),
        ChangeNotifierProvider<AppearanceService>.value(value: appearance),
        ChangeNotifierProvider<WorkspaceManager?>.value(value: workspaces),
        ChangeNotifierProvider<RightToolbarService>(
            create: (_) => RightToolbarService()),
        ChangeNotifierProvider<AgentTodayController>.value(value: today),
      ],
      child: ShopComputerGate(
        handover: FakeShopHandover([]),
        child: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.vinabike, brightness: brightness),
          home: Scaffold(
            body: Row(children: [
              const Expanded(child: SizedBox.expand()),
              SizedBox(
                width: 380,
                child: panel ?? ShopClockPanel(shop: shop),
              ),
            ]),
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  Finder row(String name) => find.byKey(ValueKey('shop-clock-e-$name'));
  Future<void> mark(WidgetTester tester, String name) async {
    await tester.tap(find.descendant(
        of: row(name), matching: find.textContaining('Marcar')));
    await settle(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    shop.dispose();
    today.dispose();
    await tester.pump(const Duration(seconds: 7));
  }

  testWidgets('la salida: un botón pasa lo que queda y cambia de cuenta',
      (tester) async {
    withPending();
    UnsavedWork.watch('un cliente a medias', () => true, lostAs: () => null);
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    await captureFrame('reloj-taller');
    await mark(tester, 'aurora');
    expect(base.calls, contains('mark out e-aurora'));
    expect(find.text('Salida registrada'), findsOneWidget);
    expect(find.text('Aurora · 14:00'), findsOneWidget);
    expect(find.text('Guardado para Aurora'), findsOneWidget);
    expect(find.text('3 pestañas · 1 borrador'), findsOneWidget);
    expect(find.text('Pasar 2 y cambiar a Benito'), findsOneWidget);
    expect(base.asks, 0, reason: 'nada se pide mientras no lo toque');
    await captureFrame('salida-pasar-y-cambiar');

    await tester.tap(find.text('Pasar 2 y cambiar a Benito'));
    await settle(tester);
    expect(handoffs.sent.single.employeeId, 'e-benito');
    expect(handoffs.sent.single.items, hasLength(2));
    expect(find.text('Salida registrada'), findsNothing);
    expect(shop.entering?.person.userId, 'benito');
    expect(base.asks, 1);
    await end(tester);
  });

  testWidgets('sólo cambiar no pasa nada; dejarlo abierto no cambia nada',
      (tester) async {
    withPending();
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    await mark(tester, 'aurora');
    await tester.tap(find.text('Sólo cambiar'));
    await settle(tester);
    expect(handoffs.sent, isEmpty);
    expect(shop.entering?.person.userId, 'benito');
    await end(tester);

    today = AgentTodayController(service: service);
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    await mark(tester, 'aurora');
    await tester.tap(find.text('Dejarlo abierto'));
    await settle(tester);
    expect(find.text('Salida registrada'), findsNothing);
    expect(shop.entering, isNull);
    expect(shop.computer.desk?.userId, 'aurora');
    // A los dos minutos sigue abierto: dijo que todavía lo ocupa.
    now = start.add(const Duration(minutes: 5));
    idle = const Duration(minutes: 4);
    await tester.pump(const Duration(seconds: 31));
    expect(shop.covers, isFalse);
    now = start.add(const Duration(minutes: 20));
    idle = const Duration(minutes: 16);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(shop.covers, isTrue, reason: 'un rato largo sin nadie');
    await end(tester);
  });

  testWidgets('si algo no se pudo pasar, se ve antes de cambiar',
      (tester) async {
    withPending();
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    final key = service.items.first['key']! as String;
    handoffs.skips[key] =
        TodaySkipped(key: key, reason: TodaySkipReason.values.first);
    await mark(tester, 'aurora');
    await tester.tap(find.text('Pasar 2 y cambiar a Benito'));
    await settle(tester);
    expect(shop.entering, isNull);
    expect(find.text('1 a Benito'), findsOneWidget);
    expect(find.text('Salida registrada'), findsOneWidget);
    await end(tester);
  });

  testWidgets('sin pendientes, el botón es el cambio', (tester) async {
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    await mark(tester, 'aurora');
    expect(find.text('Cambiar a Benito'), findsOneWidget);
    expect(find.text('OK'), findsNothing);
    await captureFrame('salida-cambiar');
    await tester.tap(find.text('Cambiar a Benito'));
    await settle(tester);
    expect(base.asks, 1);
    await end(tester);
  });

  testWidgets('no queda nadie: se cierra', (tester) async {
    await pump(tester, [
      person('aurora', 'Aurora'),
      person('benito', 'Benito', here: false),
    ]);
    await mark(tester, 'aurora');
    expect(find.text('No queda nadie en el taller'), findsOneWidget);
    expect(find.textContaining('Cambiar'), findsNothing);
    await captureFrame('salida-cerrar');
    await tester.tap(find.text('Cerrar el computador'));
    await settle(tester);
    expect(shop.covers, isTrue);
    expect(find.byKey(const ValueKey('shop-lock')), findsOneWidget);
    await end(tester);
  });

  testWidgets('queda alguien sin cuenta: se ve por qué no hay cambio',
      (tester) async {
    await pump(
        tester,
        [
          person('aurora', 'Aurora'),
          person('ciro', 'Ciro', account: false),
        ],
        brightness: Brightness.dark);
    await mark(tester, 'aurora');
    expect(find.text('Queda Ciro'), findsOneWidget);
    expect(find.text('Sin cuenta'), findsOneWidget);
    expect(find.textContaining('Cambiar'), findsNothing);
    await captureFrame('salida-sin-cuenta-oscuro');
    await tester.tap(find.byKey(const ValueKey('today-check-out-close')));
    await settle(tester);
    expect(shop.covers, isFalse);
    // Lo está usando quien no puede entrar: no se le cierra solo.
    now = start.add(const Duration(hours: 1));
    idle = const Duration(minutes: 40);
    await tester.pump(const Duration(seconds: 31));
    expect(shop.covers, isFalse);
    // Lo delicado se cerró al salir Aurora.
    expect(shop.opensSensitive, isFalse);
    await end(tester);
  });

  testWidgets('sale otro y la cuenta es de quien sigue: sólo la hora',
      (tester) async {
    await pump(tester, [
      person('aurora', 'Aurora'),
      person('ciro', 'Ciro', account: false),
    ]);
    await mark(tester, 'ciro');
    expect(find.text('Salida registrada'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    expect(find.byKey(const ValueKey('today-check-out-other')), findsNothing);
    await tester.tap(find.text('OK'));
    await settle(tester);
    expect(shop.covers, isFalse);
    await end(tester);
  });

  testWidgets('la entrada queda marcada aunque entre después', (tester) async {
    await pump(tester, [
      person('aurora', 'Aurora'),
      person('benito', 'Benito', here: false),
    ]);
    await mark(tester, 'benito');
    expect(base.calls, contains('mark in e-benito'));
    expect(find.text('Entrada 14:00'), findsOneWidget);
    expect(find.text('47'), findsOneWidget);
    await captureFrame('entrada-marcada');
    await tester.tap(find.text('Entrar después'));
    await settle(tester);
    expect(shop.computer.desk?.userId, 'aurora');
    expect(shop.computer.employee('e-benito')?.isHere, isTrue);
    await end(tester);
  });

  testWidgets('la entrada de quien no tiene cuenta no pide nada',
      (tester) async {
    await pump(tester, [
      person('aurora', 'Aurora'),
      person('ciro', 'Ciro', here: false, account: false),
    ]);
    await mark(tester, 'ciro');
    expect(find.text('Entrada de Ciro · 14:00'), findsOneWidget);
    expect(base.asks, 0);
    await end(tester);
  });

  testWidgets('si no se registró, se dice y no se ofrece nada', (tester) async {
    await pump(
        tester, [person('aurora', 'Aurora'), person('benito', 'Benito')]);
    base.offline = true;
    await mark(tester, 'aurora');
    expect(find.text('Aurora: no se registró la salida'), findsOneWidget);
    expect(find.text('Salida registrada'), findsNothing);
    await end(tester);
  });

  testWidgets('en «Hoy», quien entró sin marcar la marca ahí mismo',
      (tester) async {
    await pump(
      tester,
      [person('aurora', 'Aurora', here: false), person('benito', 'Benito')],
      panel: const Padding(
        padding: EdgeInsets.all(12),
        child: Column(children: [ShopMarkEntry()]),
      ),
    );
    expect(find.text('Sin entrada hoy'), findsOneWidget);
    await captureFrame('hoy-marcar');
    await tester.tap(find.text('Marcar 14:00'));
    await settle(tester);
    expect(base.calls, contains('mark in e-aurora'));
    expect(find.text('Sin entrada hoy'), findsNothing);
    expect(base.asks, 0);
    await end(tester);
  });

  testWidgets('quien se fue ayer sin marcar: su entrada cierra las dos',
      (tester) async {
    await pump(tester, [
      person('aurora', 'Aurora'),
      person('benito', 'Benito', here: false, forgot: forgot),
      person('ciro', 'Ciro', here: false, account: false, forgot: forgot),
    ]);
    expect(find.text('Sin salida ayer'), findsNWidgets(2));
    await captureFrame('reloj-taller-salida-de-ayer');
    await mark(tester, 'benito');
    expect(find.text('Benito · entró a las 10:10'), findsOneWidget);
    await tester.tap(find.text('Guardar y entrar'));
    await settle(tester);
    expect(base.calls, contains('mark in e-benito 2026-12-15T22:00:00.000Z'));
    // Y sigue a entrar con su cuenta, como siempre.
    expect(find.text('Entrada 14:00'), findsOneWidget);
    await tester.tap(find.text('Entrar después'));
    await settle(tester);

    await mark(tester, 'ciro');
    await tester.tap(find.text('Entrar sin la hora'));
    await settle(tester);
    expect(base.calls.last, 'mark in e-ciro');
    expect(find.text('Entrada de Ciro · 14:00\nSalida de ayer: sin hora'),
        findsOneWidget);
    await end(tester);
  });

  testWidgets('en «Hoy» también, y cancelar no marca nada', (tester) async {
    await pump(
      tester,
      [
        person('aurora', 'Aurora', here: false, forgot: forgot),
        person('benito', 'Benito'),
      ],
      panel: const Padding(
        padding: EdgeInsets.all(12),
        child: Column(children: [ShopMarkEntry()]),
      ),
    );
    await tester.tap(find.text('Marcar 14:00'));
    await settle(tester);
    expect(find.text('Salida de ayer'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancelar'));
    await settle(tester);
    expect(base.calls.where((call) => call.startsWith('mark')), isEmpty);
    expect(find.text('Sin entrada hoy'), findsOneWidget);

    await tester.tap(find.text('Marcar 14:00'));
    await settle(tester);
    await tester.tap(find.text('Guardar y entrar'));
    await settle(tester);
    expect(base.calls.last, 'mark in e-aurora 2026-12-15T22:00:00.000Z');
    expect(find.text('Sin entrada hoy'), findsNothing);
    await end(tester);
  });
}
