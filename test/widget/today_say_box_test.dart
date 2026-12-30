import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/modules/tasks/services/today_say_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_say_box.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/voice_dictation.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Decir en una frase qué hay que hacer y quién (dueño, 2026-12-29). Todo
/// inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeTodayHandoffService handoffs;
  late _Reader reader;
  late _Tasks tasks;
  late RightToolbarService toolbar;
  final now = DateTime.utc(2026, 12, 16, 16, 45);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NewScreens.showsNew = true;
    service = FakeAgentTodayService(items: _items())..team = _team();
    handoffs = FakeTodayHandoffService();
    TodayHandoffService.shared = handoffs;
    reader = _Reader();
    TodaySayService.shared = reader;
    tasks = _Tasks();
  });

  Future<void> pump(
    WidgetTester tester, {
    double width = 412,
    double height = 1500,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = AgentTodayController(
        service: service, now: () => now, manual: FakeShopManualService());
    toolbar = RightToolbarService();
    addTearDown(toolbar.dispose);
    addTearDown(today.dispose);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: today),
        ChangeNotifierProvider.value(value: toolbar),
        ChangeNotifierProvider<TaskService>.value(value: tasks),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: width < 900 ? width : 400,
                child: AgentTodayView(clock: () => now),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  Finder at(String key) => find.byKey(ValueKey('today-say-$key'));
  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(at('text'), text);
    await tester.pump();
    await tester.tap(at('send'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('apagado no hay caja', (tester) async {
    service.team = null;
    await pump(tester);
    expect(find.byType(TodaySayBox), findsNothing);
  });

  testWidgets('en el navegador de un iPhone, «Dictar» abre el teclado',
      (tester) async {
    VoiceDictation.debugByKeyboard = true;
    addTearDown(() => VoiceDictation.debugByKeyboard = null);
    await pump(tester, width: 390, height: 844, textScale: 1.2);
    expect(find.text('Agrega o asigna algo'), findsOneWidget);
    await tester.tap(at('voice'));
    await tester.pump();
    final field = tester.widget<TextField>(at('text'));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(find.text(VoiceDictation.keyboardHint), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureFrame('hoy-dictar-iphone');

    // Lo dictado llega como texto escrito, y se lee igual.
    await tester.enterText(at('text'), 'que beto vea la de elena');
    await tester.pump();
    expect(at('send'), findsOneWidget);

    field.focusNode!.unfocus();
    await tester.enterText(at('text'), '');
    field.focusNode!.unfocus();
    await tester.pump();
    expect(find.text('Agrega o asigna algo'), findsOneWidget);
  });

  testWidgets('una frase muestra cómo quedaría y recién ahí se guarda',
      (tester) async {
    reader.items = const [
      TodaySaid(
          title: 'Elena Vidal', key: 'job:j3:job_diagnose', personId: 'beto'),
      TodaySaid(
        title: 'Llamar a Diego por la Marca Dos',
        personId: 'ana',
        minutes: 15 * 60,
        note: 'preguntarle por el disco',
        link: TodaySaidLink(isJob: true, id: 'j9', label: 'PG-9 · Marca Dos'),
      ),
    ];
    await pump(tester);
    await captureFrame('hoy-decir-vacia');
    await say(tester, 'que beto vea la de elena y yo llamo a diego a las 3');
    expect(reader.asked.single, contains('elena'));
    expect(find.text('Quedaría así'), findsOneWidget);
    expect(find.textContaining('PG-9 · Marca Dos'), findsOneWidget);
    expect(handoffs.sent, isEmpty);
    expect(tasks.created, isEmpty);
    await captureFrame('hoy-decir-quedaria');

    await tester.tap(at('save'));
    await tester.pumpAndSettle();
    expect(handoffs.sent.single.employeeId, 'beto');
    expect(handoffs.sent.single.source, TodayHandoffSource.said);
    final task = tasks.created.single;
    expect(task.title, 'Llamar a Diego por la Marca Dos');
    expect(task.employeeId, 'ana');
    expect(task.jobId, 'j9');
    // Las 15:00 del taller, en verano.
    expect(task.due, DateTime.utc(2026, 12, 16, 18));
    expect(find.text('Quedaría así'), findsNothing);
    expect(find.text('Quedaron 2 cosas'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(handoffs.undone, [handoffs.sent.single.handoffId]);
    expect(tasks.cancelled, ['t-1']);
  });

  testWidgets('lo que no se pudo deshacer se dice', (tester) async {
    reader.items = const [
      TodaySaid(
          title: 'Elena Vidal', key: 'job:j3:job_diagnose', personId: 'beto'),
      TodaySaid(title: 'Llamar a Diego', personId: 'ana'),
    ];
    await pump(tester);
    await say(tester, 'que beto vea la de elena y yo llamo a diego');
    await tester.tap(at('save'));
    await tester.pumpAndSettle();
    handoffs.error = StateError('sin red');
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(tasks.cancelled, ['t-1']);
    expect(find.text('1 sin deshacer'), findsOneWidget);
  });

  testWidgets('lo que ya está en la lista pide a quién antes de guardar',
      (tester) async {
    reader.items = const [
      TodaySaid(title: 'Elena Vidal', key: 'job:j3:job_diagnose'),
    ];
    await pump(tester);
    await say(tester, 'lo de elena para mañana');
    expect(find.textContaining('Falta a quién'), findsOneWidget);
    // Se abre sola en las personas.
    expect(at('person-beto'), findsOneWidget);
    await tester.tap(at('save'));
    await tester.pump();
    expect(handoffs.sent, isEmpty);
    await tester.tap(at('person-beto'));
    await tester.pump();
    await captureFrame('hoy-decir-a-quien');
    await tester.tap(at('save'));
    await tester.pumpAndSettle();
    expect(handoffs.sent.single.employeeId, 'beto');
  });

  testWidgets('una pregunta sigue en el asistente, sin mandarla',
      (tester) async {
    reader.isQuestion = true;
    await pump(tester);
    await say(tester, 'cuánto vendimos ayer');
    expect(toolbar.assistantDraft.value, 'cuánto vendimos ayer');
    expect(toolbar.assistantTab, AssistantTab.conversation);
    await tester.pumpAndSettle();
  });

  testWidgets('si no se pudo leer, la frase no se pierde', (tester) async {
    reader.error = StateError('caído');
    await pump(tester);
    await say(tester, 'que beto llame a elena');
    expect(find.text('que beto llame a elena'), findsOneWidget);
    expect(find.textContaining('No se pudo leer'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('sacar la última deja la frase para volver a decirla',
      (tester) async {
    reader.items = const [TodaySaid(title: 'Barrer la vereda')];
    await pump(tester);
    await say(tester, 'barrer la vereda');
    expect(find.textContaining('Para todos'), findsOneWidget);
    await tester.tap(at('remove-0'));
    await tester.pump();
    expect(find.text('Quedaría así'), findsNothing);
    expect(at('send'), findsOneWidget);
  });

  testWidgets('se escribe abajo: bajar por la lista no lo mueve ni lo borra',
      (tester) async {
    service.items = [
      ..._items(),
      for (var n = 0; n < 40; n++)
        {
          'key': 'task:larga$n',
          'kind': 'task',
          'group': 'calm',
          'task': {'id': 'larga$n', 'title': 'Tarea $n', 'version': 1},
          'thing': {'subject': 'task:larga$n', 'work': 'task'},
        },
    ];
    reader.items = const [TodaySaid(title: 'Barrer la vereda')];
    await pump(tester, height: 640);
    await say(tester, 'barrer la vereda');
    expect(find.text('Quedaría así'), findsOneWidget);
    // Las demás van detrás de su línea: abiertas, la lista es larga.
    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    for (final line in find.textContaining(' más').evaluate().toList()) {
      await tester.tap(find.byWidget(line.widget), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    for (var turn = 0; turn < 6; turn++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
    }
    expect(find.text('barrer la vereda').hitTestable(), findsOneWidget);
    expect(find.text('Quedaría así').hitTestable(), findsOneWidget);
  });

  testWidgets('si no se entendió nada, no ofrece guardar cero cosas',
      (tester) async {
    await pump(tester);
    await say(tester, 'mmm eso');
    expect(find.text('No se entendió qué hacer'), findsOneWidget);
    expect(find.text('Quedaría así'), findsNothing);
    expect(at('save'), findsNothing);
    // La frase sigue ahí para decirla de otra forma.
    expect(at('send'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('reintentar es la misma tarea y el mismo traspaso',
      (tester) async {
    reader.items = const [
      TodaySaid(
          title: 'Elena Vidal', key: 'job:j3:job_diagnose', personId: 'beto'),
      TodaySaid(title: 'Barrer la vereda', personId: 'ana'),
    ];
    // Llegaron, y la respuesta se perdió en el camino.
    handoffs.lost = TimeoutException('sin respuesta');
    tasks.lost = TimeoutException('sin respuesta');
    await pump(tester);
    await say(tester, 'que beto vea la de elena y yo barro');
    await tester.tap(at('save'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(find.text('Quedaría así'), findsOneWidget);

    handoffs.lost = null;
    tasks.lost = null;
    await tester.tap(at('save'));
    await tester.pumpAndSettle();
    expect(handoffs.sent, hasLength(2));
    expect(handoffs.sent[1].handoffId, handoffs.sent[0].handoffId);
    expect(tasks.keys, hasLength(2));
    expect(tasks.keys.first, isNotNull);
    expect(tasks.keys[1], tasks.keys[0]);
    // La persona va sola: su cuenta la pone la base.
    expect(tasks.accounts, everyElement(isNull));
  });

  testWidgets('corregir la frase con el teclado abierto: cabe todo',
      (tester) async {
    reader.items = [
      for (var n = 1; n <= 6; n++) TodaySaid(title: 'Cosa inventada número $n'),
    ];
    // Lo que deja un teléfono de 360 × 760 bajo su encabezado.
    const height = 760.0 - 136, keyboard = 300.0;
    await pump(tester, width: 360, height: height, textScale: 1.3);
    await say(tester, 'seis cosas');
    expect(find.text('Quedaría así'), findsOneWidget);
    await tester.tap(at('text'));
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(at('text')).bottom,
        lessThanOrEqualTo(height - keyboard));
    // Lo que entendió se sigue leyendo, corriéndolo.
    expect(at('save'), findsOneWidget);
    await captureFrame('hoy-decir-teclado');
  });

  testWidgets('cabe con letra grande y en oscuro', (tester) async {
    reader.items = const [
      TodaySaid(
          title: 'Elena Vidal', key: 'job:j3:job_diagnose', personId: 'beto'),
      TodaySaid(title: 'Pedir la cadena de 9 de la Marca Uno', note: 'KMC'),
    ];
    await pump(tester,
        width: 384, brightness: Brightness.dark, textScale: 1.3, height: 2000);
    await say(tester, 'que beto vea la de elena y pedir la cadena');
    await tester.tap(at('row-1'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await captureFrame('hoy-decir-oscuro');
  });
}

class _Reader implements TodaySayService {
  final asked = <String>[];
  List<TodaySaid> items = const [];
  bool isQuestion = false;
  Object? error;

  @override
  Future<TodaySayReading> read(
    String text, {
    required AgentToday today,
    required TodayTeam team,
    required DateTime now,
    String? meId,
  }) async {
    asked.add(text);
    if (error case final error?) throw error;
    return TodaySayReading(items: items, isQuestion: isQuestion);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tasks extends ChangeNotifier implements TaskService {
  final created =
      <({String title, String? employeeId, String? jobId, DateTime? due})>[];
  final cancelled = <String>[];
  final keys = <String?>[];
  final accounts = <String?>[];

  /// Quedó guardada y no se supo.
  Object? lost;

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
    keys.add(idempotencyKey);
    accounts.add(assignedTo);
    if (lost case final lost?) throw lost;
    created.add((
      title: title,
      employeeId: assignedEmployeeId,
      jobId: linkedJobId,
      due: dueDate,
    ));
    return _task('t-${created.length}', title);
  }

  @override
  Future<TaskModel> cancelTask(String taskId, {int? expectedVersion}) async {
    cancelled.add(taskId);
    return _task(taskId, '');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TaskModel _task(String id, String title) =>
    TaskModel(id: id, title: title, tenantId: 't', createdBy: 'u-ana');

List<Map<String, Object?>> _items() => [
      {
        'key': 'job:j3:job_diagnose',
        'kind': 'job_diagnose',
        'group': 'workshop',
        'customer': {'id': 'c3', 'name': 'Elena Vidal'},
        'job': {
          'id': 'j3',
          'number': 'PG-3',
          'bike': 'Marca Tres',
          'stage': 'recepcion',
          'step': 'diagnose',
          'since': '2026-12-15T15:00:00Z',
        },
        'thing': {'subject': 'job:j3', 'work': 'diagnose', 'turn': true},
      },
      {
        'key': 'task:t3',
        'kind': 'task',
        'group': 'calm',
        'task': {'id': 't3', 'title': 'Buscar la llave', 'version': 1},
        'thing': {'subject': 'task:t3', 'work': 'task'},
      },
    ];

Map<String, Object?> _team() => {
      'day': '2026-12-16',
      'people': [
        {
          'employee_id': 'ana',
          'user_id': 'u-ana',
          'name': 'Ana',
          'me': true,
          'here': true,
          'until': '2026-12-16T22:00:00Z',
          'day': '2026-12-16',
          'days': [
            {'day': '2026-12-16', 'from': '2026-12-16T13:45:00Z'},
          ],
        },
        {
          'employee_id': 'beto',
          'user_id': 'u-beto',
          'name': 'Beto',
          'day': '2026-12-17',
          'days': [
            {'day': '2026-12-17', 'from': '2026-12-17T13:45:00Z'},
          ],
        },
      ],
    };
