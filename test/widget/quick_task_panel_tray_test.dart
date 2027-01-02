import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/tasks/models/smart_task_event.dart';
import 'package:vinabike_erp/modules/tasks/models/smart_task_job_item.dart';
import 'package:vinabike_erp/modules/tasks/models/smart_task_service_note.dart';
import 'package:vinabike_erp/modules/tasks/models/task_assignment_principal.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'package:vinabike_erp/shared/widgets/quick_task_panel.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';

const _me = '11111111-1111-4111-8111-111111111111';

class _FakeTaskService extends ChangeNotifier implements TaskService {
  _FakeTaskService(
    this._tasks, {
    List<TaskAssignmentPrincipal> directory = const [],
    List<TaskLinkableJob> linkableJobs = const [],
    Map<String, List<TaskJobWorkItem>> jobItemsByJob = const {},
    Map<String, List<SmartTaskJobItem>> jobLinksByTask = const {},
    Map<TaskContextKind, List<TaskContextTarget>> contextTargetsByKind =
        const {},
  })  : _directory = directory,
        _linkableJobs = linkableJobs,
        _jobItemsByJob = jobItemsByJob,
        _jobLinksByTask = jobLinksByTask,
        _contextTargetsByKind = contextTargetsByKind;

  final List<TaskModel> _tasks;
  final List<TaskAssignmentPrincipal> _directory;
  final List<TaskLinkableJob> _linkableJobs;
  final Map<String, List<TaskJobWorkItem>> _jobItemsByJob;
  final Map<String, List<SmartTaskJobItem>> _jobLinksByTask;
  final Map<TaskContextKind, List<TaskContextTarget>> _contextTargetsByKind;

  String? createdLinkedJobId;
  List<String>? createdJobItemIds;
  String? createdLinkedCustomerId;
  String? createdLinkedSupplierId;
  String? createdLinkedPurchaseInvoiceId;
  String? createdLinkedSalesInvoiceId;
  int fetchLinkableJobsCalls = 0;
  final List<(String, bool)> markedServices = [];
  final List<String?> handoffNotes = [];
  final Map<String, Map<String, ServiceNote>> serviceNotesByTask = {};
  final List<(String, String)> addedServiceNotes = [];
  final List<(String, String)> editedServiceNotes = [];
  final List<String> withdrawnServiceNotes = [];
  List<ServiceTimelineEntry> timeline = const [];
  final List<String> timelineRequests = [];

  @override
  List<TaskModel> get tasks => _tasks;

  @override
  String? get currentUserId => _me;

  @override
  ErpAuthorityScopeKey? get authorityScope => null;

  @override
  List<SmartTaskJobItem> jobItemsOf(String taskId) =>
      _jobLinksByTask[taskId] ?? const [];

  @override
  TaskLinkableJob? jobHeaderOf(TaskModel task) => task.linkedJobId == null
      ? null
      : TaskLinkableJob(
          id: task.linkedJobId!,
          jobNumber: 'PG-000777',
          status: 'PENDIENTE',
          customerName: 'Cliente Bandeja',
          clientRequest: 'Ajuste general',
        );

  @override
  Map<String, dynamic>? userStateOf(String taskId) => null;

  @override
  Future<List<TaskAssignmentPrincipal>> fetchAssignmentDirectory() async =>
      _directory;

  @override
  Future<List<TaskLinkableJob>> fetchLinkableJobs({int limit = 120}) async {
    fetchLinkableJobsCalls++;
    return _linkableJobs;
  }

  @override
  Future<List<TaskContextTarget>> fetchLinkTargets(TaskContextKind kind,
          {String query = '', String? selectedId}) async =>
      query == 'orbita'
          ? const [
              TaskContextTarget(
                  kind: TaskContextKind.customer,
                  id: 'remote',
                  label: 'Órbita de prueba',
                  route: '/clientes/remote'),
            ]
          : _contextTargetsByKind[kind] ?? const [];

  @override
  Future<List<TaskJobWorkItem>> fetchJobWorkItems(String jobId) async =>
      _jobItemsByJob[jobId] ?? const [];

  @override
  Future<TaskModel> createTrayTask({
    required String title,
    String? description,
    TaskKind kind = TaskKind.task,
    TaskVisibility visibility = TaskVisibility.team,
    TaskPriority priority = TaskPriority.normal,
    DateTime? dueDate,
    String? assignedTo,
    String? assignedEmployeeId,
    String? linkedJobId,
    List<String>? jobItemIds,
    Map<String, String>? jobItemNotes,
    String? overlapDecision,
    String? linkedCustomerId,
    String? linkedSupplierId,
    String? linkedPurchaseInvoiceId,
    String? linkedSalesInvoiceId,
    String? idempotencyKey,
  }) async {
    createdLinkedJobId = linkedJobId;
    createdJobItemIds = jobItemIds == null ? null : [...jobItemIds];
    createdLinkedCustomerId = linkedCustomerId;
    createdLinkedSupplierId = linkedSupplierId;
    createdLinkedPurchaseInvoiceId = linkedPurchaseInvoiceId;
    createdLinkedSalesInvoiceId = linkedSalesInvoiceId;
    return TaskModel(
      id: '99999999-9999-4999-8999-999999999999',
      tenantId: 't',
      title: title,
      createdBy: _me,
      assignedTo: assignedTo,
      assignedEmployeeId: assignedEmployeeId,
      kind: kind,
      visibility: visibility,
      priority: priority,
      dueDate: dueDate,
      linkedJobId: linkedJobId,
      linkedCustomerId: linkedCustomerId,
      linkedSupplierId: linkedSupplierId,
      linkedPurchaseInvoiceId: linkedPurchaseInvoiceId,
      linkedSalesInvoiceId: linkedSalesInvoiceId,
    );
  }

  @override
  Future<List<SmartTaskEvent>> fetchEvents(String taskId,
          {int limit = 50}) async =>
      const [];

  @override
  Future<void> markSeen(TaskModel task) async {}

  @override
  Future<TaskModel> blockTask(String taskId, String reason,
      {int? expectedVersion}) async {
    final index = _tasks.indexWhere((task) => task.id == taskId);
    final updated = _tasks[index].copyWith(
      status: TaskStatus.blocked,
      blockedAt: DateTime.now(),
      blockedReason: reason,
      version: _tasks[index].version + 1,
    );
    _tasks[index] = updated;
    notifyListeners();
    return updated;
  }

  @override
  Future<TaskModel> setJobItemDone(TaskModel task, String jobItemId,
      {required bool done}) async {
    markedServices.add((jobItemId, done));
    final links = _jobLinksByTask[task.id!] ?? const [];
    _jobLinksByTask[task.id!] = [
      for (final link in links)
        link.jobItemId == jobItemId
            ? SmartTaskJobItem(
                id: link.id,
                taskId: link.taskId,
                jobItemId: link.jobItemId,
                jobId: link.jobId,
                jobBikeId: link.jobBikeId,
                itemName: link.itemName,
                itemType: link.itemType,
                jobNumber: link.jobNumber,
                bikeLabel: link.bikeLabel,
                linkedAt: link.linkedAt,
                invalidatedAt: link.invalidatedAt,
                contextChangedAt: link.contextChangedAt,
                doneAt: done ? DateTime(2026, 9, 26, 15, 10) : null,
                doneBy: done ? _me : null,
              )
            : link,
    ];
    final updated = task.copyWith(version: task.version + 1);
    _tasks[_tasks.indexWhere((t) => t.id == task.id)] = updated;
    notifyListeners();
    return updated;
  }

  TaskModel _bump(TaskModel task) {
    final updated = task.copyWith(version: task.version + 1);
    _tasks[_tasks.indexWhere((t) => t.id == task.id)] = updated;
    notifyListeners();
    return updated;
  }

  @override
  Future<Map<String, ServiceNote>> fetchServiceNotes(String taskId) async =>
      Map.of(serviceNotesByTask[taskId] ?? const {});

  @override
  Future<List<ServiceTimelineEntry>> fetchServiceTimeline(
      String taskId, String jobItemId) async {
    timelineRequests.add(jobItemId);
    return timeline;
  }

  @override
  Future<TaskModel> addJobItemNote(
      TaskModel task, String jobItemId, String note) async {
    addedServiceNotes.add((jobItemId, note));
    final notes = serviceNotesByTask.putIfAbsent(task.id!, () => {});
    final previous = notes[jobItemId];
    notes[jobItemId] = ServiceNote(
      jobItemId: jobItemId,
      noteId: 'note-${addedServiceNotes.length}',
      body: note,
      createdAt: DateTime(2026, 9, 27, 10, 5),
      authorName: 'Sergio Valdés',
      editedAt: null,
      count: (previous?.count ?? 0) + 1,
      mine: true,
    );
    return _bump(task);
  }

  @override
  Future<TaskModel> editJobItemNote(
      TaskModel task, String noteId, String note) async {
    editedServiceNotes.add((noteId, note));
    final notes = serviceNotesByTask[task.id!]!;
    final entry = notes.entries.firstWhere((e) => e.value.noteId == noteId);
    notes[entry.key] = ServiceNote(
      jobItemId: entry.key,
      noteId: noteId,
      body: note,
      createdAt: entry.value.createdAt,
      authorName: entry.value.authorName,
      editedAt: DateTime(2026, 9, 27, 10, 9),
      count: entry.value.count,
      mine: true,
    );
    return _bump(task);
  }

  @override
  Future<TaskModel> withdrawJobItemNote(TaskModel task, String noteId) async {
    withdrawnServiceNotes.add(noteId);
    serviceNotesByTask[task.id!]!
        .removeWhere((_, value) => value.noteId == noteId);
    return _bump(task);
  }

  @override
  Future<TaskModel> setHandoffNote(TaskModel task, String? note) async {
    handoffNotes.add(note);
    final updated = task.copyWith(
      version: task.version + 1,
      handoffNote: note,
      handoffNoteAt: DateTime(2026, 9, 26, 18, 40),
      handoffNoteBy: _me,
    );
    _tasks[_tasks.indexWhere((t) => t.id == task.id)] = updated;
    notifyListeners();
    return updated;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TaskModel _task(int index,
    {DateTime? due,
    DateTime? acknowledged,
    TaskKind kind = TaskKind.task,
    String? linkedJobId,
    String? linkedCustomerId,
    String? linkedCustomerName}) {
  final now = DateTime.now();
  final isNote = kind == TaskKind.note;
  return TaskModel(
    id: '00000000-0000-4000-8000-0000000000$index$index',
    tenantId: 't',
    title: isNote ? 'N$index' : 'T$index',
    createdBy: _me,
    assignedTo: isNote ? null : _me,
    kind: kind,
    linkedJobId: linkedJobId,
    linkedCustomerId: linkedCustomerId,
    linkedCustomerName: linkedCustomerName,
    dueDate: due ?? DateTime(now.year, now.month, now.day, 12),
    acknowledgedAt: acknowledged,
  );
}

Widget _host(TaskService tasks, RightToolbarService toolbar,
    {Widget child = const QuickTaskPanel(), AgentTodayController? today}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
      ChangeNotifierProvider<TaskService>.value(value: tasks),
      if (today != null) ChangeNotifierProvider.value(value: today),
    ],
    child: MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.light,
      ),
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _chooseComposerContext(
  WidgetTester tester,
  String label,
) async {
  await tester.ensureVisible(find.text('Sin vínculo'));
  await tester.tap(find.text('Sin vínculo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  testWidgets(
      'contrato de cola compacta: al menos 8 filas ordinarias visibles en 384x824',
      (tester) async {
    tester.view.physicalSize = const Size(384, 824);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final acknowledged = DateTime.now();
    final tasks = _FakeTaskService([
      for (var i = 1; i <= 9; i++) _task(i, acknowledged: acknowledged),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    var visible = 0;
    for (var i = 1; i <= 9; i++) {
      final row = find
          .byKey(ValueKey('task-row-00000000-0000-4000-8000-0000000000$i$i'));
      if (row.evaluate().isEmpty) continue;
      final rect = tester.getRect(row);
      if (rect.bottom <= 824 && rect.top >= 0) visible++;
    }
    expect(visible, greaterThanOrEqualTo(8),
        reason: 'la cola compacta debe mostrar >= 8 filas ordinarias');
  });

  group('lo repartido en «Hoy» se ve en Tareas (2026-12-29)', () {
    const beto = '22222222-2222-4222-8222-222222222222';
    const mine = 'aaaaaaaa-0000-4000-8000-000000000001';
    const his = 'aaaaaaaa-0000-4000-8000-000000000002';
    const free = 'aaaaaaaa-0000-4000-8000-000000000003';

    // El día del taller, no el de quien corre la prueba.
    String shopDay([int days = 0]) {
      final now = shopTime(DateTime.now().toUtc());
      return DateTime.utc(now.year, now.month, now.day + days)
          .toIso8601String()
          .substring(0, 10);
    }

    TaskModel task(String id, String title, {String? to, DateTime? accepted}) =>
        TaskModel(
          id: id,
          tenantId: 't',
          title: title,
          createdBy: 'otra-persona',
          assignedTo: to,
          acknowledgedAt: accepted,
        );

    Map<String, Object?> held(String id, String to, String by,
            {String? note, String? day}) =>
        {
          'key': 'task:$id',
          'kind': 'task',
          'group': 'calm',
          'task': {'id': id, 'title': 'x', 'version': 1},
          'thing': {'subject': 'task:$id', 'work': 'task'},
          'assignee': {
            'id': 'h-$id',
            'employee_id': 'e-$to',
            'user_id': to == 'yo' ? _me : beto,
            'name': to == 'yo' ? 'Ana' : 'Beto',
            'by_name': by,
            'for_day': day ?? shopDay(),
            'work': 'task',
            if (note != null) 'note': note,
          },
        };

    Future<_FakeTaskService> pump(
        WidgetTester tester, List<Map<String, Object?>> items) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final tasks = _FakeTaskService([
        task(mine, 'Ordenar el estante',
            to: _me, accepted: DateTime(2026, 12, 1)),
        task(his, 'Barrer la entrada',
            to: beto, accepted: DateTime(2026, 12, 1)),
        task(free, 'Botar los cartones'),
      ], directory: [
        TaskAssignmentPrincipal(
          userId: beto,
          employeeId: 'e-beto',
          tenantId: 't',
          displayName: 'Beto Inventado',
          role: 'mechanic',
          photoUrl: null,
          access: TaskPrincipalAccess.erp,
        ),
      ]);
      final today = AgentTodayController(
        service: FakeAgentTodayService(items: items)
          ..team = {
            'day': shopDay(),
            'people': [
              {
                'employee_id': 'e-yo',
                'user_id': _me,
                'name': 'Ana',
                'me': true,
                'here': true,
              },
              {
                'employee_id': 'e-beto',
                'user_id': beto,
                'name': 'Beto',
                'here': true,
              },
            ],
          },
        manual: FakeShopManualService(),
      );
      addTearDown(today.dispose);
      await today.refresh();
      await tester
          .pumpWidget(_host(tasks, RightToolbarService(), today: today));
      await tester.pump(const Duration(milliseconds: 100));
      return tasks;
    }

    testWidgets('la que me dejaron está en mi bandeja, en «Hoy»',
        (tester) async {
      await pump(tester, [
        held(his, 'yo', 'Beto', note: 'La escoba está en la bodega'),
        held(mine, 'beto', 'Ana'),
      ]);
      expect(find.text('Barrer la entrada'), findsOneWidget);
      expect(find.text('de Beto'), findsOneWidget);
      expect(find.text('HOY'), findsOneWidget);
      // La mía que tiene otro sigue siendo mía, y dice quién la tiene.
      expect(find.text('Ordenar el estante'), findsOneWidget);
      expect(find.text('la tiene Beto'), findsOneWidget);
      expect(find.text('Botar los cartones'), findsNothing);

      // Y la trabajo como su responsable, sin aceptarla por él.
      await tester.tap(find.text('Barrer la entrada'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Este turno: Ana, de Beto'), findsOneWidget);
      expect(find.text('La escoba está en la bodega'), findsOneWidget);
      expect(find.text('Completar'), findsOneWidget);
      expect(find.text('Iniciar'), findsOneWidget);
      expect(find.text('Aceptar'), findsNothing);
    });

    testWidgets('en «Equipo» va con quien la tiene', (tester) async {
      await pump(tester, [held(free, 'beto', 'Ana', day: shopDay(1))]);
      await tester.tap(find.text('Equipo'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('SIN ASIGNAR'), findsNothing);
      // Con las suyas, en una sola parte.
      expect(find.text('BETO INVENTADO'), findsOneWidget);
      expect(find.text('de Ana mañana'), findsOneWidget);
    });

    testWidgets('sin repartir, la que no es de nadie la termina cualquiera',
        (tester) async {
      await pump(tester, const []);
      await tester.tap(find.text('Equipo'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('SIN ASIGNAR'), findsOneWidget);
      await tester.tap(find.text('Botar los cartones'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Completar'), findsOneWidget);
      // La de Beto, no.
      await tester.tap(find.byTooltip('Volver'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Barrer la entrada'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Completar'), findsNothing);
    });
  });

  testWidgets('«Cerradas» trae lo último que se cerró, y dice si se canceló',
      (tester) async {
    TaskModel closed(int index, {required DateTime at, DateTime? due}) =>
        TaskModel(
          id: 'cerrada-$index',
          tenantId: 't',
          title: 'Cerrada $index',
          createdBy: _me,
          status: TaskStatus.completed,
          dueDate: due,
          completedAt: at,
          updatedAt: at,
        );
    final tasks = _FakeTaskService([
      // Veinte de hace meses, con plazo: antes ocupaban todo el lugar.
      for (var i = 0; i < 20; i++)
        closed(i, at: DateTime(2026, 3, 1 + i), due: DateTime(2026, 3, 1 + i)),
      closed(20, at: DateTime(2026, 12, 20)),
      TaskModel(
        id: 'cancelada',
        tenantId: 't',
        title: 'Ya no va',
        createdBy: _me,
        status: TaskStatus.cancelled,
        cancelledAt: DateTime(2026, 12, 21),
      ),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Equipo'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('CERRADAS'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Ya no va'), findsOneWidget);
    expect(find.text('Cancelada'), findsOneWidget);
    expect(find.text('Cerrada 20'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Ya no va')).dy,
      lessThan(tester.getTopLeft(find.text('Cerrada 20')).dy),
    );
    expect(find.text('Cerrada 0'), findsNothing);
  });

  testWidgets('mi bandeja separa Por aceptar de Hoy', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(1), // sin acuse -> Por aceptar
      _task(2, acknowledged: DateTime.now()), // Hoy
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('POR ACEPTAR'), findsOneWidget);
    expect(find.text('HOY'), findsOneWidget);
  });

  testWidgets('el selector explica el acceso sin filtrar roles internos',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService(
      [_task(1, acknowledged: DateTime.now())],
      directory: const [
        TaskAssignmentPrincipal(
          tenantId: 't',
          userId: 'owner',
          employeeId: null,
          displayName: 'Viñabike',
          role: 'admin',
          photoUrl: null,
          access: TaskPrincipalAccess.erp,
        ),
        TaskAssignmentPrincipal(
          tenantId: 't',
          userId: 'portal',
          employeeId: 'employee',
          displayName: 'Rafael José Mena Carrasco',
          role: 'worker',
          photoUrl: null,
          access: TaskPrincipalAccess.portal,
        ),
      ],
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();
    final assigneeField = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == 'Trabajador responsable',
    );
    expect(assigneeField, findsOneWidget);
    await tester.tap(assigneeField);
    await tester.pumpAndSettle();

    expect(find.text('Administración'), findsOneWidget);
    expect(find.text('Recibe tareas en su portal'), findsOneWidget);
    expect(find.textContaining('Portal ·'), findsNothing);
    expect(find.text('worker'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'el compositor nace neutral y ofrece contextos sin mostrar sus controles',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(1, acknowledged: DateTime.now()),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();

    expect(find.text('Vincular a (opcional)'), findsOneWidget);
    expect(find.text('Sin vínculo'), findsOneWidget);
    expect(find.text('1 · Trabajo'), findsNothing);
    expect(find.text('2 · Alcance de la tarea'), findsNothing);

    await tester.tap(find.text('Sin vínculo'));
    await tester.pumpAndSettle();
    expect(find.text('Trabajo del taller'), findsOneWidget);
    expect(find.text('Cliente'), findsOneWidget);
    expect(find.text('Proveedor'), findsOneWidget);
    expect(find.text('Venta / factura'), findsOneWidget);
    expect(find.text('Compra / documento'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'el compositor elige primero un trabajo y después su alcance de servicios',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService(
      [_task(1, acknowledged: DateTime.now())],
      linkableJobs: const [
        TaskLinkableJob(
          id: 'job-528',
          jobNumber: 'PG-00528',
          status: 'EN_PROCESO',
          customerName: 'Tomas Bustos',
          clientRequest: 'Cambio de cadena, regulación de cambios y frenos.',
        ),
        TaskLinkableJob(
          id: 'job-527',
          jobNumber: 'PG-00527',
          status: 'EN_PROCESO',
          customerName: 'Leandro Quiroz',
          clientRequest: 'Revisión de cambio trasero',
        ),
      ],
      jobItemsByJob: const {
        'job-528': [
          TaskJobWorkItem(
            id: 'service-chain',
            name: 'Cambio de cadena',
            itemType: 'service',
            jobBikeId: 'bike-1',
            bikeLabel: 'Trek Marlin 7',
            instructions: 'CAMBIAR CADENA Y AJUSTAR TENSIÓN.',
          ),
          TaskJobWorkItem(
            id: 'service-gears',
            name: 'Regulación de cambios y frenos',
            itemType: 'service',
            jobBikeId: 'bike-1',
            bikeLabel: 'Trek Marlin 7',
          ),
        ],
      },
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Título de la tarea…'),
      'Realizar trabajo de Tomas',
    );
    await _chooseComposerContext(tester, 'Trabajo del taller');

    final jobField = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == '1 · Trabajo',
    );
    expect(jobField, findsOneWidget);
    await tester.tap(jobField);
    await tester.pumpAndSettle();

    // El primer nivel contiene sólo trabajos. La solicitud sigue indexada para
    // buscar, pero no se imprime como si fuera otra opción de servicio.
    expect(find.text('#PG-00528 · Tomas Bustos'), findsOneWidget);
    expect(find.text('#PG-00527 · Leandro Quiroz'), findsOneWidget);
    expect(find.text('Sin trabajo seleccionado'), findsWidgets);
    expect(find.text('Sin especificar'), findsNothing);
    expect(
      find.text('Cambio de cadena, regulación de cambios y frenos.'),
      findsNothing,
    );
    expect(find.text('Revisión de cambio trasero'), findsNothing);

    await tester.tap(find.text('#PG-00528 · Tomas Bustos'));
    await tester.pumpAndSettle();

    expect(find.text('2 · Alcance de la tarea'), findsOneWidget);
    expect(find.text('Trabajo completo'), findsOneWidget);
    expect(find.text('Por servicios'), findsOneWidget);
    expect(find.text('Se incluirán los 2 servicios de este trabajo.'),
        findsOneWidget);
    expect(find.text('Cambio de cadena'), findsNothing);

    await tester.tap(find.text('Por servicios'));
    await tester.pump();

    expect(find.text('Cambio de cadena'), findsOneWidget);
    expect(find.text('CAMBIAR CADENA Y AJUSTAR TENSIÓN.'), findsOneWidget);
    expect(find.text('Regulación de cambios y frenos'), findsOneWidget);
    expect(find.text('Selecciona al menos un servicio.'), findsOneWidget);
    expect(
      tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .every((checkbox) => checkbox.value == false),
      isTrue,
    );

    await tester.tap(find.text('Cambio de cadena'));
    await tester.pump();
    expect(find.text('Selecciona al menos un servicio.'), findsNothing);

    await tester.ensureVisible(find.text('Crear tarea'));
    await tester.tap(find.text('Crear tarea'));
    await tester.pumpAndSettle();

    expect(tasks.createdLinkedJobId, 'job-528');
    expect(tasks.createdJobItemIds, ['service-chain']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trabajo completo envía todos sus servicios reales',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService(
      [_task(1, acknowledged: DateTime.now())],
      linkableJobs: const [
        TaskLinkableJob(
          id: 'job-1',
          jobNumber: 'PG-00001',
          status: 'EN_PROCESO',
          customerName: 'Cliente Uno',
          clientRequest: 'Solicitud',
        ),
      ],
      jobItemsByJob: const {
        'job-1': [
          TaskJobWorkItem(
            id: 'service-a',
            name: 'Servicio A',
            itemType: 'service',
            jobBikeId: null,
            bikeLabel: null,
          ),
          TaskJobWorkItem(
            id: 'service-b',
            name: 'Servicio B',
            itemType: 'adhoc',
            jobBikeId: null,
            bikeLabel: null,
          ),
        ],
      },
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Título de la tarea…'),
      'Resolver trabajo completo',
    );
    await _chooseComposerContext(tester, 'Trabajo del taller');
    await tester.tap(find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == '1 · Trabajo',
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#PG-00001 · Cliente Uno'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Crear tarea'));
    await tester.tap(find.text('Crear tarea'));
    await tester.pumpAndSettle();

    expect(tasks.createdLinkedJobId, 'job-1');
    expect(
        tasks.createdJobItemIds, unorderedEquals(['service-a', 'service-b']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('un vínculo a cliente se carga bajo demanda y viaja solo',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService(
      [_task(1, acknowledged: DateTime.now())],
      contextTargetsByKind: const {
        TaskContextKind.customer: [
          TaskContextTarget(
            kind: TaskContextKind.customer,
            id: 'customer-1',
            label: 'María González',
            context: '+56 9 1234 5678',
            route: '/clientes/customer-1',
          ),
        ],
      },
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Título de la tarea…'),
      'Llamar por retiro',
    );
    await _chooseComposerContext(tester, 'Cliente');

    final customerField = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Cliente',
    );
    expect(customerField, findsOneWidget);
    await tester.tap(customerField);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'orbita');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Órbita de prueba'));
    await tester.pumpAndSettle();
    expect(find.text('Órbita de prueba'), findsOneWidget);
    await tester.tap(customerField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('María González'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Crear tarea'));
    await tester.pumpAndSettle();

    expect(tasks.createdLinkedCustomerId, 'customer-1');
    expect(tasks.createdLinkedJobId, isNull);
    expect(tasks.createdLinkedSupplierId, isNull);
    expect(tasks.createdLinkedPurchaseInvoiceId, isNull);
    expect(tasks.createdLinkedSalesInvoiceId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'la sesión del panel preserva alcance y borrador al cerrar y reabrir',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final toolbar = RightToolbarService();
    final tasks = _FakeTaskService(
      [_task(1, acknowledged: DateTime.now())],
      linkableJobs: const [
        TaskLinkableJob(
          id: 'job-active',
          jobNumber: 'PG-00042',
          status: 'EN_CURSO',
          customerName: 'Cliente Activo',
          clientRequest: 'Ajuste general',
        ),
      ],
    );

    await tester.pumpWidget(_host(tasks, toolbar));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Equipo'));
    await tester.pump();
    // El compositor abre en su host canónico (O-05 en este ancho compacto).
    await tester.tap(find.text('Nueva tarea'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(
        find.widgetWithText(TextField, 'Título de la tarea…'),
        'Ajuste de cambios Trek');
    await tester.pump();
    await _chooseComposerContext(tester, 'Trabajo del taller');
    expect(tasks.fetchLinkableJobsCalls, 1);

    // Cerrar la superficie (tap en la barrera) NO bota el borrador…
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // …y cerrar el panel desmonta el widget (comportamiento real del rail).
    await tester
        .pumpWidget(_host(tasks, toolbar, child: const SizedBox.shrink()));
    await tester.pump(const Duration(milliseconds: 100));

    // Reabrir: alcance restaurado y el borrador esperando en el compositor.
    await tester.pumpWidget(_host(tasks, toolbar));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Nueva tarea'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Ajuste de cambios Trek'), findsOneWidget);
    expect(find.text('Crear tarea'), findsOneWidget);
    expect(tasks.fetchLinkableJobsCalls, 2);
    expect(find.text('No hay trabajos activos disponibles para vincular.'),
        findsNothing);
  });

  testWidgets(
      'una Nota neutral oculta responsable y conserva contextos opcionales',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([_task(1, acknowledged: DateTime.now())]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Nueva tarea'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Como Tarea: responsable visible.
    expect(find.text('Trabajador responsable'), findsOneWidget);

    await tester.ensureVisible(find.text('Nota'));
    await tester.pump();
    await tester.tap(find.text('Nota'));
    await tester.pump(const Duration(milliseconds: 200));

    // Como Nota: sin responsable ni flujo del Taller impuesto de antemano.
    expect(find.text('Trabajador responsable'), findsNothing);
    expect(find.text('Vincular a (opcional)'), findsOneWidget);
    expect(find.text('Sin vínculo'), findsOneWidget);
    expect(find.text('1 · Trabajo'), findsNothing);
    expect(find.text('Guardar nota'), findsOneWidget);
    expect(find.text('Título de la nota…'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('Abrir trabajo usa push y conserva el retorno', (tester) async {
    final router = GoRouter(
      initialLocation: '/origen',
      routes: [
        GoRoute(
          path: '/origen',
          builder: (context, state) => Scaffold(
            body: Builder(
              builder: (buttonContext) => TextButton(
                onPressed: () =>
                    openWorkshopJobFromTray(buttonContext, 'job con espacios'),
                child: const Text('Abrir trabajo'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/taller/pegas/:id',
          builder: (context, state) =>
              Scaffold(body: Text('Detalle ${state.pathParameters['id']}')),
        ),
      ],
    );
    final workspaces = WorkspaceManager(sessionIdentity: 'task-tray-test');
    workspaces.updateWorkspaceRouteById(
      workspaces.activeWorkspace!.id,
      '/origen',
    );
    workspaces.activeWorkspace!.router = router;
    await tester.pumpWidget(
      ChangeNotifierProvider<WorkspaceManager>.value(
        value: workspaces,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Abrir trabajo'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Detalle'), findsOneWidget);
    expect(workspaces.activeWorkspace!.currentRoute,
        '/taller/pegas/job%20con%20espacios');
    // push: el origen sigue en la pila y el retorno existe.
    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Abrir trabajo'), findsOneWidget);
    expect(workspaces.activeWorkspace!.currentRoute, '/origen');
    expect(workspaces.activeWorkspace!.canGoForward, isTrue);
  });

  testWidgets(
      'una nota del equipo vive en su sección y solo ofrece Archivar nota',
      (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(1, acknowledged: DateTime.now()),
      _task(2, kind: TaskKind.note),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Equipo'));
    await tester.pump();
    expect(find.text('NOTAS'), findsOneWidget);

    await tester.tap(find.text('N2'));
    await tester.pump(const Duration(milliseconds: 200));

    // Detalle en modo Nota: identidad y acciones propias, nada del ciclo.
    expect(find.text('Nota'), findsWidgets);
    expect(find.text('Archivar nota'), findsOneWidget);
    expect(find.text('Completar'), findsNothing);
    expect(find.text('Bloquear'), findsNothing);
    expect(find.text('Asignar'), findsNothing);
    expect(find.text('Cancelar tarea'), findsNothing);
    expect(find.byTooltip('Conversar'), findsNothing);
  });

  testWidgets('un trabajo vinculado sin servicios es visible en fila y detalle',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(3, kind: TaskKind.note, linkedJobId: 'job-777'),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Equipo'));
    await tester.pump();

    // La fila muestra la identidad del trabajo aunque no haya servicios.
    expect(find.textContaining('#PG-000777'), findsOneWidget);

    await tester.tap(find.text('N3'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('TRABAJO #PG-000777'), findsOneWidget);
    expect(find.text('Abrir trabajo'), findsOneWidget);
    expect(find.textContaining('Trabajo completo'), findsOneWidget);
  });

  testWidgets(
      'el detalle conserva el nombre y las instrucciones completas del servicio',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const taskId = '00000000-0000-4000-8000-000000000066';
    final tasks = _FakeTaskService(
      [_task(6, acknowledged: DateTime.now(), linkedJobId: 'job-527')],
      jobLinksByTask: {
        taskId: [
          SmartTaskJobItem(
            id: 'link-1',
            taskId: taskId,
            jobItemId: 'service-1',
            jobId: 'job-527',
            jobBikeId: 'bike-1',
            itemName: 'Mecánica Media',
            itemType: 'service',
            jobNumber: 'PG-00527',
            bikeLabel: 'Totem 4423',
            itemInstructions:
                'REVISIÓN DE HORQUILLA/DIRECCIÓN + MANTENCIÓN SI ES NECESARIO AL REINSTALAR',
            linkedAt: DateTime(2026, 8, 27),
            invalidatedAt: null,
            contextChangedAt: null,
          ),
        ],
      },
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Equipo'));
    await tester.pump();
    await tester.tap(find.text('T6'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('TRABAJO #PG-00527'), findsOneWidget);
    expect(find.textContaining('Mecánica Media'), findsOneWidget);
    expect(
      find.text(
          'REVISIÓN DE HORQUILLA/DIRECCIÓN + MANTENCIÓN SI ES NECESARIO AL REINSTALAR'),
      findsOneWidget,
    );
    expect(find.text('Abrir trabajo'), findsOneWidget);
  });

  testWidgets(
      'el responsable marca cada servicio, ve el avance y deja la nota del turno',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const taskId = '00000000-0000-4000-8000-000000000066';
    SmartTaskJobItem link(String id, String name, {DateTime? doneAt}) =>
        SmartTaskJobItem(
          id: 'link-$id',
          taskId: taskId,
          jobItemId: id,
          jobId: 'job-527',
          jobBikeId: 'bike-1',
          itemName: name,
          itemType: 'service',
          jobNumber: 'PG-00527',
          bikeLabel: 'Totem 4423',
          linkedAt: DateTime(2026, 8, 27),
          invalidatedAt: null,
          contextChangedAt: null,
          doneAt: doneAt,
          doneBy: doneAt == null ? null : _me,
        );
    final tasks = _FakeTaskService(
      [_task(6, acknowledged: DateTime.now(), linkedJobId: 'job-527')],
      jobLinksByTask: {
        taskId: [
          link('service-cadena', 'Cambio de cadena',
              doneAt: DateTime(2026, 9, 26, 12)),
          link('service-frenos', 'Purga de frenos'),
        ],
      },
    );
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('T6'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('1 de 2 servicios hechos'), findsOneWidget);
    expect(find.textContaining('Hecho · 26/09'), findsOneWidget);
    expect(find.text('Todos los servicios están hechos'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('task-service-service-frenos')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tasks.markedServices, [('service-frenos', true)]);
    expect(find.text('Todos los servicios hechos'), findsOneWidget);
    expect(find.text('Todos los servicios están hechos'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-detail-complete-all-done')),
        findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const ValueKey('task-detail-handoff-add')));
    await tester.tap(find.byKey(const ValueKey('task-detail-handoff-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).last, 'Falta probarla en ruta');
    await tester.pump();
    await tester.tap(find.text('Guardar nota'));
    await tester.pumpAndSettle();

    expect(tasks.handoffNotes, ['Falta probarla en ruta']);
    expect(find.text('NOTA PARA EL SIGUIENTE TURNO'), findsOneWidget);
    expect(find.text('Falta probarla en ruta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'cada servicio tiene su nota: se continúa, se corrige la propia y se ve '
      'su historial', (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const taskId = '00000000-0000-4000-8000-000000000066';
    SmartTaskJobItem link(String id, String name) => SmartTaskJobItem(
          id: 'link-$id',
          taskId: taskId,
          jobItemId: id,
          jobId: 'job-527',
          jobBikeId: 'bike-1',
          itemName: name,
          itemType: 'service',
          jobNumber: 'PG-00527',
          bikeLabel: 'Totem 4423',
          linkedAt: DateTime(2026, 8, 27),
          invalidatedAt: null,
          contextChangedAt: null,
        );
    final tasks = _FakeTaskService(
      [_task(6, acknowledged: DateTime.now(), linkedJobId: 'job-527')],
      jobLinksByTask: {
        taskId: [
          link('service-cadena', 'Cambio de cadena'),
          link('service-frenos', 'Purga de frenos'),
        ],
      },
    );
    // La nota del encargo la escribió otra persona: se continúa, no se
    // corrige.
    tasks.serviceNotesByTask[taskId] = {
      'service-cadena': ServiceNote(
        jobItemId: 'service-cadena',
        noteId: 'note-origin',
        body: 'La cadena ya viene cambiada',
        createdAt: DateTime(2026, 9, 27, 9, 30),
        authorName: 'Lahsen Stowe',
        editedAt: null,
        count: 1,
        mine: false,
      ),
    };
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('T6'));
    await tester.pumpAndSettle();

    expect(find.text('La cadena ya viene cambiada'), findsOneWidget);
    expect(find.text('Lahsen Stowe · 27/09 09:30'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-service-note-edit-service-cadena')),
        findsNothing);
    expect(find.byKey(const ValueKey('task-service-note-add-service-frenos')),
        findsOneWidget);

    // Continuar: la nueva pasa a ser la vigente y el hilo cuenta dos.
    await tester.ensureVisible(find
        .byKey(const ValueKey('task-service-note-continue-service-cadena')));
    await tester.tap(find
        .byKey(const ValueKey('task-service-note-continue-service-cadena')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).last, 'Ojo: el cassette está gastado');
    await tester.pump();
    await tester.tap(find.text('Continuar nota'));
    await tester.pumpAndSettle();

    expect(tasks.addedServiceNotes,
        [('service-cadena', 'Ojo: el cassette está gastado')]);
    expect(find.text('Ojo: el cassette está gastado'), findsOneWidget);
    expect(find.text('La cadena ya viene cambiada'), findsNothing);
    expect(find.text('Sergio Valdés · 27/09 10:05 · 2 notas'), findsOneWidget);

    // Corregir la propia: parte de lo que decía.
    await tester.ensureVisible(
        find.byKey(const ValueKey('task-service-note-edit-service-cadena')));
    await tester.tap(
        find.byKey(const ValueKey('task-service-note-edit-service-cadena')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.controller!.text, 'Ojo: el cassette está gastado');
    await tester.enterText(find.byType(TextField).last,
        'Ojo: el cassette y los platos están gastados');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(tasks.editedServiceNotes,
        [('note-1', 'Ojo: el cassette y los platos están gastados')]);
    expect(find.text('Sergio Valdés · 27/09 10:05 · corregida · 2 notas'),
        findsOneWidget);

    // El historial: quién, cuándo, desde dónde y lo que decía.
    tasks.timeline = [
      ServiceTimelineEntry(
        occurredAt: DateTime(2026, 9, 27, 10, 9),
        kind: ServiceTimelineKind.noteEdited,
        actorName: 'Sergio Valdés',
        fromPortal: false,
        note: 'Ojo: el cassette y los platos están gastados',
        previousNote: 'Ojo: el cassette está gastado',
        isCurrent: true,
      ),
      ServiceTimelineEntry(
        occurredAt: DateTime(2026, 9, 27, 9, 50),
        kind: ServiceTimelineKind.done,
        actorName: 'Hernan Ibáñez',
        fromPortal: true,
      ),
      ServiceTimelineEntry(
        occurredAt: DateTime(2026, 9, 27, 9, 30),
        kind: ServiceTimelineKind.noteWritten,
        actorName: 'Lahsen Stowe',
        fromPortal: false,
        note: 'La cadena ya viene cambiada',
        atCreate: true,
      ),
    ];
    await tester.ensureVisible(
        find.byKey(const ValueKey('task-service-note-history-service-cadena')));
    await tester.tap(
        find.byKey(const ValueKey('task-service-note-history-service-cadena')));
    await tester.pumpAndSettle();

    expect(tasks.timelineRequests, ['service-cadena']);
    expect(find.text('Historial de «Cambio de cadena»'), findsOneWidget);
    expect(find.text('Sergio Valdés corrigió su nota'), findsOneWidget);
    expect(find.text('Vigente'), findsOneWidget);
    expect(find.text('Decía: Ojo: el cassette está gastado'), findsOneWidget);
    expect(find.text('27/09/2026 09:50 · desde su portal'), findsOneWidget);
    expect(find.text('Lahsen Stowe escribió una nota'), findsOneWidget);
    expect(find.text('27/09/2026 09:30 · con el encargo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un cliente vinculado queda visible en fila y detalle',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(
        5,
        acknowledged: DateTime.now(),
        linkedCustomerId: 'customer-5',
        linkedCustomerName: 'María González',
      ),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Cliente · María González'), findsOneWidget);
    await tester.tap(find.text('T5'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('CLIENTE'), findsOneWidget);
    expect(find.text('María González'), findsOneWidget);
    expect(find.text('Abrir'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'bloquear desde el popover espera su cierre antes de reconstruir el detalle',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tasks = _FakeTaskService([
      _task(4, acknowledged: DateTime.now()),
    ]);
    await tester.pumpWidget(_host(tasks, RightToolbarService()));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('T4'));
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Bloquear'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Falta repuesto');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Bloquear'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Bloqueada'), findsOneWidget);
    expect(find.text('Motivo: Falta repuesto'), findsOneWidget);
  });
}
