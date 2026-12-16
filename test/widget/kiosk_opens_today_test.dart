import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/hr/models/hr_models.dart';
import 'package:vinabike_erp/modules/hr/pages/kiosk_mode_page.dart';
import 'package:vinabike_erp/modules/hr/services/hr_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/fake_agent_today_service.dart';

/// «en la mañana en la apertura… registra la entrada un coworker, que se
/// active el sidebar, que le dé un saludo, que le presente las tareas»
/// (dueño, 2026-12-16).
void main() {
  late _Staff staff;
  late RightToolbarService toolbar;
  late AgentTodayController today;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
    );
  });

  setUp(() {
    staff = _Staff();
    toolbar = RightToolbarService();
    today = AgentTodayController(service: FakeAgentTodayService());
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
        child: const MaterialApp(
          home: Scaffold(body: KioskModePage(embedded: true)),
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

    expect(staff.marks, ['salida turno-p1']);
    expect(toolbar.activeTool, isNull);
    expect(today.welcomeName, isNull);
  });

  testWidgets('si la entrada no se guardó, no se saluda', (tester) async {
    staff.error = Exception('sin conexión');
    await pump(tester);
    await tester.tap(find.textContaining('Camila').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entrar').last);
    await tester.pumpAndSettle();

    expect(toolbar.activeTool, isNull);
    expect(today.welcomeName, isNull);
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
  Object? error;

  @override
  Future<List<Employee>> getEmployees({
    EmployeeStatus? status,
    String? departmentId,
    String? searchQuery,
    bool forceRefresh = false,
  }) async =>
      [
        Employee(
          id: 'p1',
          tenantId: 'taller',
          employeeNumber: '1',
          firstName: 'Camila Andrea',
          lastName: 'Rojas',
          jobTitle: 'Mecánica',
        ),
      ];

  @override
  Future<List<Map<String, dynamic>>> getCheckedInEmployees() async => [
        for (final id in inside)
          {'employee_id': id, 'attendance_id': 'turno-$id'},
      ];

  Attendance _shift(String id) => Attendance(
        tenantId: 'taller',
        employeeId: id,
        checkIn: DateTime.utc(2026, 12, 16, 13, 30),
      );

  @override
  Future<Attendance> checkIn(
    String employeeId, {
    String? location,
    String? notes,
  }) async {
    if (error case final error?) throw error;
    marks.add('entrada $employeeId');
    inside.add(employeeId);
    return _shift(employeeId);
  }

  @override
  Future<Attendance> checkOut(
    String attendanceId, {
    String? location,
    int breakMinutes = 0,
    String? notes,
  }) async {
    marks.add('salida $attendanceId');
    inside.clear();
    return _shift('p1');
  }
}
