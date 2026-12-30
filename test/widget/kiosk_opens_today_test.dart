import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/hr/models/staff_clock.dart';
import 'package:vinabike_erp/modules/hr/pages/kiosk_mode_page.dart';
import 'package:vinabike_erp/modules/hr/services/hr_service.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_handoff_page.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «en la mañana en la apertura… registra la entrada un coworker, que se
/// active el sidebar, que le dé un saludo, que le presente las tareas»
/// (dueño, 2026-12-16).
void main() {
  late _Staff staff;
  late RightToolbarService toolbar;
  late AgentTodayController today;
  late FakeAgentTodayService service;

  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  setUp(() {
    staff = _Staff();
    toolbar = RightToolbarService();
    service = FakeAgentTodayService();
    today = AgentTodayController(service: service);
  });

  tearDown(() {
    staff.dispose();
    toolbar.dispose();
    today.dispose();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<HRService>.value(value: staff),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<AgentTodayController>.value(value: today),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: const Scaffold(body: KioskModePage(embedded: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> markShift(WidgetTester tester, String action) async {
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(action).last);
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, isNull,
        reason: 'primero se le confirma la hora a la persona');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('marcar la entrada abre «Hoy» con su nombre', (tester) async {
    await pump(tester);
    await markShift(tester, 'Entrar');

    expect(staff.marks, ['entrada p1']);
    expect(toolbar.activeTool, ToolbarTool.aiAssistant);
    expect(toolbar.assistantTab, AssistantTab.today);
    expect(today.welcomeName, 'Camila');
    expect(tester.takeException(), isNull);
  });

  testWidgets('marcar la salida no abre nada', (tester) async {
    staff.inside.add('p1');
    await pump(tester);
    await markShift(tester, 'Salir');

    expect(staff.marks, ['salida p1']);
    expect(toolbar.activeTool, isNull);
    expect(today.welcomeName, isNull);
  });

  /// Camila se va y sigue Beto, que está.
  Map<String, Object?> team({bool next = true}) => {
        'day': '2026-12-16',
        'people': [
          {
            'employee_id': 'p1',
            'name': 'Camila',
            'here': false,
            'day': '2026-12-17',
            if (next) 'next': {'employee_id': 'p2', 'day': '2026-12-16'},
          },
          {
            'employee_id': 'p2',
            'name': 'Beto',
            'here': true,
            'until': '2026-12-16T22:00:00Z',
            'day': '2026-12-16',
          },
        ],
      };

  Future<void> leave(WidgetTester tester) async {
    staff.inside.add('p1');
    await today.refresh();
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir').last);
    await tester.pumpAndSettle();
    expect(staff.marks, ['salida p1'],
        reason: 'la salida queda marcada antes de ofrecer nada');
    expect(find.text('Salida registrada'), findsOneWidget);
  }

  testWidgets('al marcar la salida se pasa lo que queda a quien sigue',
      (tester) async {
    final handoffs = FakeTodayHandoffService();
    TodayHandoffService.shared = handoffs;
    service
      ..team = team()
      ..items = [
        for (final item in service.items)
          if (item['key'] == 'job:job-4:job_workshop')
            {
              ...item,
              'thing': {
                'subject': 'job:job-4',
                'work': 'fix',
                'turn': true,
                'started': true,
              },
            },
      ];
    await leave(tester);
    await tester.enterText(find.byType(TextField).last, 'Falta la piola');
    await tester.pump();
    await captureFrame('salida-reloj-control');
    // Con una sola cosa la ventana es chica: el botón va justo debajo.
    expect(tester.getSize(find.byType(TodayHandoffPage)).height, lessThan(320));
    await tester.tap(find.text('Pasar 1 a Beto'));
    await tester.pumpAndSettle();
    expect(handoffs.sent.single.fromId, 'p1');
    expect(handoffs.sent.single.source, TodayHandoffSource.clock);
    expect(handoffs.sent.single.items.single.note, 'Falta la piola');
    expect(find.text('1 a Beto'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('today-handoff-close')));
    await tester.pumpAndSettle();
    expect(find.text('Salida registrada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se puede salir sin pasar nada', (tester) async {
    service
      ..team = team()
      ..items = [
        {
          ...service.items.first,
          'thing': {'subject': 'job:job-1', 'work': 'lines', 'turn': true},
        },
      ];
    await leave(tester);
    await tester.tap(find.byKey(const ValueKey('today-check-out-leave')));
    await tester.pumpAndSettle();
    expect(find.text('Salida registrada'), findsNothing);
  });

  testWidgets('se sale apenas queda la hora, aunque la lista demore',
      (tester) async {
    service.team = team();
    staff.inside.add('p1');
    await today.refresh();
    await pump(tester);
    service.holdLoad = Completer<void>();
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir').last);
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Salida registrada'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('today-check-out-close')));
    service.holdLoad!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Salida registrada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin nadie a quien pasarle, sólo confirma la hora',
      (tester) async {
    service.team = team(next: false);
    await leave(tester);
    expect(find.textContaining('Pasar'), findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Salida registrada'), findsNothing);
  });

  testWidgets('si la entrada no se guardó, no se saluda y se reintenta',
      (tester) async {
    staff.error = Exception('sin conexión');
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entrar').last);
    await tester.pumpAndSettle();

    expect(find.text('No se registró la entrada'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    expect(toolbar.activeTool, isNull);
    expect(today.welcomeName, isNull);

    staff.error = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(staff.marks, ['entrada p1']);
    expect(find.text('Entrada registrada'), findsOneWidget);
  });

  testWidgets('la hora que se confirma es la de la base', (tester) async {
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entrar').last);
    await tester.pumpAndSettle();
    expect(find.text('10:43 - 16/12/2026'), findsOneWidget);
  });

  testWidgets('la salida de quien no estaba adentro no inventa una hora',
      (tester) async {
    staff
      ..inside.add('p1')
      ..missing = true;
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salir').last);
    await tester.pumpAndSettle();
    expect(find.text('Salida registrada'), findsNothing);
    expect(
      find.text('Camila Andrea no tenía la entrada marcada'),
      findsOneWidget,
    );
  });

  testWidgets('se entera cuando marcan en otro aparato, sin releer cada minuto',
      (tester) async {
    await pump(tester);
    expect(find.text('En el lugar'), findsNothing);
    await tester.pump(const Duration(minutes: 5));
    expect(staff.reads, 1);

    staff.inside.add('p1');
    staff.changes.add(null);
    await tester.pumpAndSettle();
    expect(find.text('En el lugar'), findsOneWidget);
    expect(find.text('Entró 16-12 10:30'), findsOneWidget,
        reason: 'una entrada de otro día dice cuál');
    expect(staff.reads, 2);
  });

  testWidgets('sin conexión lo dice y deja reintentar', (tester) async {
    staff.readError = Exception('sin conexión');
    await pump(tester);
    expect(find.text('Sin conexión'), findsOneWidget);
    staff.readError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Camila'), findsOneWidget);
  });

  testWidgets('en el teléfono de cada uno', (tester) async {
    tester.view.physicalSize = const Size(384, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<HRService>.value(value: staff),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<AgentTodayController>.value(value: today),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: const Scaffold(
            body: KioskModePage(embedded: true, compact: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await captureFrame('reloj-telefono');
    final tile = tester.getSize(find.byType(InkWell).first);
    expect(tile.height, greaterThanOrEqualTo(48));
    expect(find.text('Entrar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Staff extends HRService {
  _Staff()
      : super(
          TenantService.testing(
            currentUserId: () => 'cuenta',
            profileLookup: (_) async => const [
              {'tenant_id': 'taller'},
            ],
          ),
        );

  final marks = <String>[];
  final inside = <String>{};
  final changes = StreamController<void>.broadcast();
  Object? error;
  Object? readError;

  /// Una jornada de otro día sin salida.
  ForgottenExit? forgot;

  /// La base dice que no estaba adentro.
  bool missing = false;
  int reads = 0;

  @override
  void dispose() {
    unawaited(changes.close());
    super.dispose();
  }

  @override
  Stream<void> clockChanges() => changes.stream;

  @override
  Future<List<ClockPerson>> getClockPeople() async {
    reads++;
    if (readError case final error?) throw error;
    return [
      ClockPerson(
        employeeId: 'p1',
        firstName: 'Camila Andrea',
        name: 'Camila Andrea Rojas',
        jobTitle: 'Mecánica',
        since:
            inside.contains('p1') ? DateTime.utc(2026, 12, 16, 13, 30) : null,
        forgot: forgot,
      ),
    ];
  }

  @override
  Future<ClockMark> markClock(
    String employeeId, {
    required bool leaving,
    DateTime? leftAt,
  }) async {
    if (error case final error?) throw error;
    marks.add([
      '${leaving ? 'salida' : 'entrada'} $employeeId',
      if (leftAt != null) leftAt.toIso8601String(),
    ].join(' '));
    leaving ? inside.remove(employeeId) : inside.add(employeeId);
    final before = forgot;
    forgot = null;
    return ClockMark(
      employeeId: employeeId,
      leaving: leaving,
      attendanceId: missing ? null : 'turno-$employeeId',
      at: missing ? null : DateTime.utc(2026, 12, 16, leaving ? 17 : 13, 43),
      left: before == null ? null : (since: before.since, at: leftAt),
    );
  }
}
