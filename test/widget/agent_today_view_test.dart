import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/bill_sheet_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_wages.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/hr/services/wages_sheet_service.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/spoken_draft.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_reply_service.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/agent_today_bar.dart' show RecordingChats;
import '../support/fake_agent_today_service.dart';
import '../support/fake_bill_sheet_service.dart';
import '../support/fake_change_history_service.dart';
import '../support/fake_chat_reply_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/fake_wages_sheet_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «Hoy»: «una sección activa… con las acciones listas para simplemente
/// aprobarlas» (dueño, 2026-12-16).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late AgentTodayController today;
  late RightToolbarService toolbar;
  late _Workspaces workspaces;
  late _Tasks tasks;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = FakeAgentTodayService();
    tasks = _Tasks();
    now = FakeAgentTodayService.now;
    // Una base sin la lectura del chat: la ficha muestra lo que la fila sabe.
    ChatReplyService.shared = FakeChatReplyService({});
  });
  tearDown(() => ChatReplyService.shared = ChatReplyService());

  Future<void> pump(
    WidgetTester tester, {
    double width = 1440,
    double panel = 380,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool peek = false,
    String answer = '',
    FakeShopManualService? manual,
  }) async {
    // Alta: la lista sólo arma lo que se ve.
    tester.view.physicalSize = Size(width, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    today = AgentTodayController(
      service: service,
      now: () => now,
      manual: manual ?? FakeShopManualService(),
    );
    toolbar = RightToolbarService();
    workspaces = _Workspaces();
    addTearDown(workspaces.dispose);
    addTearDown(toolbar.dispose);
    addTearDown(today.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: today),
          ChangeNotifierProvider.value(value: toolbar),
          ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
          ChangeNotifierProvider<TaskService>.value(value: tasks),
          ChangeNotifierProvider<ChatProvider>(create: (_) => RecordingChats()),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Scaffold(
              body: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: panel,
                  child: RepaintBoundary(
                    key: const ValueKey('today-test-panel'),
                    // Como en el panel: la ficha va encima de la lista.
                    child: Consumer<RightToolbarService>(
                      builder: (_, toolbar, __) {
                        final open = toolbar.assistantTab == AssistantTab.item;
                        return peek && !open
                            ? AgentTodayPeek(
                                onSeeAll: () {},
                                answer: answer,
                                clock: () => now)
                            : AgentTodayView(clock: () => now, open: open);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder run(String key) => find.byKey(ValueKey('agent-today-run-$key'));
  Finder row(String key) => find.byKey(ValueKey('agent-today-$key'));
  final past = find.byKey(const ValueKey('agent-today-past'));
  final more = find.byKey(const ValueKey('agent-today-sheet-more'));

  testWidgets(
      'pedidos por transferencia en tarjeta y fila abren la ficha exacta',
      (tester) async {
    service.transferActive = true;
    service.items = [
      for (final kind in ['web_stock', 'web_transfer', 'web_receipt'])
        {
          'kind': kind,
          'key': kind,
          'group': 'first',
          'customer': {'name': 'Sol Pérez'},
          'web': {
            'id': 'pedido-$kind',
            'number': 'WEB-26-00033',
            'total': 11900,
            'what': 'Cadena 9v + 2 × Cámara 29',
            'since': '2026-12-15T12:05:00Z',
          },
        },
    ];
    await pump(tester, width: 390, panel: 390, textScale: 1.3);
    expect(today.urgentCount, 3);
    expect(find.textContaining('Confirmar stock', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('Pedido web de Sol', findRichText: true),
        findsOneWidget);
    expect(find.text('Pedido web · transferencia sin llegar'), findsOneWidget);
    expect(find.text('Pedido web · revisar comprobante'), findsOneWidget);
    expect(find.textContaining('Cadena 9v + 2 × Cámara 29', findRichText: true),
        findsWidgets);
    expect(find.textContaining(r'$11.900', findRichText: true), findsWidgets);
    expect(find.textContaining('ayer 9:05', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
    // Sólo se mira: se toca la fila y no hay un botón que diga lo mismo.
    expect(run('web_transfer'), findsNothing);
    await tester.tap(find.text('Pedido web · transferencia sin llegar'));
    await tester.pump();
    final route = Uri.parse(workspaces.opened.single);
    expect(route.path, '/website/orders');
    expect(route.queryParameters['order'], 'pedido-web_transfer');
    expect(route.queryParameters['openRequest'], isNotEmpty);
    expect(today.urgentCount, 3);
  });

  Future<void> capture(WidgetTester tester, String name) async {
    const directory = String.fromEnvironment('CLOSING_CAPTURE_DIR');
    if (directory.isEmpty) return;
    final frame = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('today-test-panel')),
    );
    await tester.runAsync(() async {
      final image = await frame.toImage();
      try {
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        await File('$directory/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  void closing(int count, {bool others = false}) {
    now = DateTime.utc(2026, 12, 19, 18);
    service.scheduledDay = now;
    service.items = [
      for (var i = count; i >= 1; i--)
        {
          'key': 'reply-$i',
          'group': 'first',
          'kind': 'chat_reply',
          'conversation_id': 'chat-$i',
          'customer': {'name': 'Cliente-$i'},
          'chat': {
            'at': now
                .subtract(Duration(hours: 24 * (count - i) + 2))
                .toIso8601String(),
            'channel': i.isEven ? 'whatsapp' : 'instagram',
            'text': 'cámara aro 29',
            'from_customer': true,
          },
        },
      if (others) ...[
        {
          'key': 'promise',
          'group': 'first',
          'kind': 'ask',
          'conversation_id': 'chat-ask',
          'ask': {
            'id': 'a',
            'title': 'Enviar el diagnóstico',
            'due': '2026-12-18'
          }
        },
        {
          'key': 'cash',
          'group': 'first',
          'kind': 'cash_count',
          'cash': {'last_at': '2026-12-09T20:00:00Z', 'last': 42000}
        },
      ],
    ];
    service.closing = {
      'closes_at': '2026-12-19T18:30:00Z',
      'next_day': '2026-12-21',
      'next_opens_at': '2026-12-21T13:30:00Z',
      'waiting_keys': [for (var i = count; i >= 1; i--) 'reply-$i'],
      'other_keys': [
        if (others) ...['promise', 'pickup', 'cash']
      ],
      'extras': [
        if (others)
          {
            'key': 'pickup',
            'kind': 'visit',
            'group': 'pickup',
            'conversation_id': 'pickup-chat',
            'customer': {'name': 'Visita'},
            'job': {
              'id': 'bike',
              'number': 'PG-1',
              'balance': 12000,
              'stage': 'para_retirar'
            },
            'visit': {
              'purpose': 'pickup',
              'from': '2026-12-19T17:00:00Z',
              'to': '2026-12-19T17:00:00Z'
            },
          },
      ],
    };
  }

  for (final count in [1, 5, 8]) {
    testWidgets('antes de cerrar con $count clientes, el más antiguo primero',
        (tester) async {
      closing(count);
      await pump(tester, width: 360, panel: 360, textScale: 1.3);
      expect(
          find.text(count == 1
              ? '1 cliente espera respuesta'
              : '$count clientes esperan respuesta'),
          findsOneWidget);
      expect(find.text('30 min'), findsOneWidget);
      expect(find.text('También antes de irse'), findsNothing);
      expect(find.text('Lo primero'), findsNothing);
      expect(find.text('Cliente-1'), findsOneWidget);
      expect(find.text('Cliente-6'), findsNothing);
      expect(find.text('y 3 más'), count > 5 ? findsOneWidget : findsNothing);
      expect(find.text('Dejar para el lunes'), findsOneWidget);
      expect(
          tester
              .getSize(find.byKey(const ValueKey('agent-today-closing-reply')))
              .height,
          greaterThanOrEqualTo(48));
      toolbar.openAssistant(tab: AssistantTab.today);
      // Se contestan uno tras otro, sin volver a la lista.
      await tester.tap(find.text('Responder'));
      await tester.pumpAndSettle();
      expect(toolbar.assistantTab, AssistantTab.item);
      expect(today.sheet.item?.conversationId, 'chat-1');
      expect(today.sheet.neighbour(today.today, 1)?.conversationId,
          count > 1 ? 'chat-2' : isNull);
      expect(workspaces.opened, isEmpty);
      toolbar.closeAssistantPage();
      await tester.pumpAndSettle();
      if (count > 5) {
        await tester.tap(find.text('y 3 más'));
        await tester.pump();
        expect(run('reply-8'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dejar hasta la apertura y deshacer incluyen cada clave del chat',
      (tester) async {
    closing(2, others: true);
    service.items.add({...service.items.first, 'key': 'second-bike'});
    (service.closing!['waiting_keys'] as List).add('second-bike');
    await pump(tester);
    expect(find.text('2 clientes esperan respuesta'), findsOneWidget);
    await tester.tap(find.text('Dejar para el lunes'));
    await tester.pumpAndSettle();
    expect(service.untilByKey.keys,
        unorderedEquals(['reply-1', 'reply-2', 'second-bike']));
    expect(service.untilByKey.values,
        everyElement(DateTime.utc(2026, 12, 21, 13, 30)));
    expect(find.text('Responder'), findsNothing);
    expect(find.text('Contar la caja'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('2 clientes esperan respuesta'), findsOneWidget);
  });

  testWidgets(
      'sin chats ni caja y con la lista abierta entra y sale al actualizar',
      (tester) async {
    closing(0);
    now = now.subtract(const Duration(minutes: 1));
    await pump(tester);
    expect(find.text('Antes de cerrar'), findsNothing);
    expect(find.text('Nada pendiente'), findsOneWidget);
    closing(1);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.text('Antes de cerrar'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    expect(service.loads, 2);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('29 min'), findsOneWidget);
    expect(service.loads, 2);
    service.closing = null;
    today.refreshSoon();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Antes de cerrar'), findsNothing);
    expect(run('reply-1'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'el cierre en ${brightness.name} no repite las filas y conserva acciones',
        (tester) async {
      closing(4, others: true);
      await pump(tester, panel: 404, brightness: brightness);
      await tester.pumpAndSettle();
      await capture(tester, 'antes-${brightness.name}');
      expect(find.text('También antes de irse'), findsOneWidget);
      expect(find.text('Contar la caja'), findsOneWidget);
      expect(find.text('Visita no vino por su bici'), findsOneWidget);
      expect(find.text(r'Quedó a las 14:00 · $12.000', findRichText: true),
          findsOneWidget);
      expect(
          find.descendant(of: run('pickup'), matching: find.text('Escribirle')),
          findsOneWidget);
      expect(find.text('Lo primero'), findsNothing);
      await tester.tap(find.text('Visita no vino por su bici'));
      await tester.pump();
      expect(find.text(r'Cobrar $12.000'), findsOneWidget);
      expect(find.text('Escribirle'), findsOneWidget);
      toolbar.closeAssistantPage();
      await tester.pump();
      await tester.tap(run('cash'));
      await tester.pumpAndSettle();
      expect(workspaces.opened, ['/accounting/cash/count']);
    });
  }

  testWidgets('una visita sin chat ni trabajo lleva a la ficha del cliente',
      (tester) async {
    closing(0);
    service.closing!['other_keys'] = ['visit'];
    service.closing!['extras'] = [
      {
        'key': 'visit',
        'kind': 'visit',
        'group': 'pickup',
        'customer': {'name': 'Visita', 'id': 'c1'},
        'visit': {
          'purpose': 'other',
          'from': '2026-12-19T17:00:00Z',
          'to': '2026-12-19T17:00:00Z'
        }
      },
    ];
    await pump(tester);
    expect(find.text('Visita no vino'), findsOneWidget);
    expect(find.text('Ficha'), findsOneWidget);
    await tester.tap(run('visit'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/clientes/c1']);
  });

  testWidgets('a 1,3 caben las alertas, la acción conserva el chat del cliente',
      (tester) async {
    closing(1);
    service.items.add({
      'key': 'failure',
      'kind': 'not_delivered',
      'group': 'first',
      'customer': {'name': 'Luz'},
      'conversation_id': 'chat-1',
      'delivery': {
        'what': 'quote',
        'code': 131047,
        'at': '2026-12-17T12:00:00Z'
      },
    });
    service.closing!['other_keys'] = ['failure'];
    service.closing!['next_day'] = '2026-12-20';
    service.closing!['next_opens_at'] = '2026-12-20T13:30:00Z';
    await pump(tester,
        width: 360, panel: 360, textScale: 1.3, brightness: Brightness.dark);
    expect(find.text('A Luz no le llegó el presupuesto'), findsOneWidget);
    expect(find.text('1 cliente espera respuesta'), findsOneWidget);
    expect(find.text('Dejar para mañana'), findsOneWidget);
    expect(find.textContaining('falta una plantilla', findRichText: true),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final text in ['A Luz no le llegó', 'falta una plantilla']) {
      final rich = find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains(text));
      expect(tester.renderObject<RenderParagraph>(rich).didExceedMaxLines,
          isFalse);
    }
    expect(tester.getSize(run('failure')).height, greaterThanOrEqualTo(48));
    await capture(tester, 'antes-phone-1-3');
    await tester.tap(run('failure'));
    await tester.pump();
    expect(
        toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
        'chat-1');
  });

  for (final phone in [false, true]) {
    testWidgets(
        'aprobación pendiente en tarjeta y fila, ${phone ? 'teléfono' : 'escritorio'}',
        (tester) async {
      service.items = [
        for (final n in [1, 2])
          {
            'key': 'job-$n',
            'kind': 'job_workshop',
            'group': 'workshop',
            'job': {
              'id': 'j$n',
              'number': 'PG-$n',
              'stage': 'recepcion',
              'status': 'PENDIENTE',
              'step': 'approve',
              'total': 123,
            },
          },
      ];
      await pump(tester,
          width: phone ? 360 : 1440,
          panel: phone ? 360 : 380,
          brightness: phone ? Brightness.dark : Brightness.light,
          textScale: phone ? 1.3 : 1);
      expect(find.text('Recibida'), findsNothing);
      expect(find.text('Aprobó'), findsNothing);
      for (final (n, key) in [(1, 'lead-job-1'), (2, 'job-2')]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('agent-today-$key')),
            matching:
                find.textContaining('Aprobación pendiente', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(
            find.descendant(
                of: run('job-$n'), matching: find.text('Registrar')),
            findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // Lo que usa el taller hasta que el dueño dé el sí a la corta
  // (`NewScreens`, «hoy»). Se borra con ella.
  testWidgets('la de siempre: arriba lo que toca ahora y el día por partes',
      (tester) async {
    NewScreens.showsNew = false;
    addTearDown(() => NewScreens.showsNew = true);
    service.done = [
      {
        'key': 'job:job-9:job_pickup',
        'kind': 'job_pickup',
        'group': 'pickup',
        'title': 'Rosa · Marca Nueve',
        'at': '2026-12-16T13:31:00Z',
      },
    ];
    service.events = [
      {'what': 'notice', 'kind': 'ready', 'at': '2026-12-16T13:12:00Z'},
    ];
    service.reviews = [
      QuickReviewTask(
        jobId: 'job-7',
        jobBikeId: 'a',
        bikeName: 'Bici a',
        missing: 2,
        total: 6,
        arrivedAt: now,
        reviewerName: 'Alex',
      ),
    ];
    await pump(tester);
    expect(find.text('Buenos días'), findsOneWidget);
    expect(
        find.text('miércoles 16 de diciembre · cierra 19:00'), findsOneWidget);
    expect(find.text('1 de 6'), findsOneWidget,
        reason: 'lo con calma y lo que viene no cuentan');
    final lead = find.byKey(const ValueKey('agent-today-lead-ask:a1'));
    expect(find.descendant(of: lead, matching: find.text('Agregar caliper')),
        findsOneWidget);
    // Con qué se acordó, en sus palabras y en orden, y en cuánto queda.
    for (final text in [
      'Ana · ayer 18:56',
      'con el caliper queda en 30',
      'Camila · ayer 18:58',
      'dale',
      r'+$9.000',
    ]) {
      expect(
          find.descendant(of: lead, matching: find.text(text)), findsOneWidget,
          reason: text);
    }
    expect(
        find.descendant(
            of: lead,
            matching:
                find.text(r'Total $21.000 → $30.000', findRichText: true)),
        findsOneWidget);
    expect(find.text('Antes de las 11'), findsOneWidget);
    expect(find.text('Vienen hoy'), findsOneWidget);
    expect(find.text('En el taller, antes de las 18'), findsOneWidget);
    expect(find.text('Flete \$13.150'), findsOneWidget);
    expect(find.text('Elena · Marca Tres'), findsOneWidget);
    expect(find.text('Revisa Alex'), findsOneWidget);
    expect(find.text('1 bici'), findsOneWidget);
    expect(find.text('Hecho hoy'), findsOneWidget);
    expect(find.text('Automático'), findsOneWidget);
  });

  // «el tema de los botones está super desordenado» (dueño, 2026-12-16): cada
  // uno medía lo que decía y una flecha empujaba a algunos.
  testWidgets(
      'los botones de la lista miden lo mismo y van en una línea, y las '
      'flechas terminan con ellos', (tester) async {
    service.items = [
      for (final (index, (kind, group, extra)) in <(
        String,
        String,
        Map<String, Object?>,
      )>[
        ('job_reply', 'first', {'conversation_id': 'conv-2'}),
        (
          'order_enter',
          'first',
          {
            'order': {'id': 'o1', 'supplier': 'Distribuidora', 'lines': 4},
          },
        ),
        ('job_pickup', 'pickup', {}),
        ('job_workshop', 'workshop', {}),
        (
          'job_diagnose',
          'workshop',
          {
            'job': {
              'id': 'j-dx',
              'number': 'PG-00110',
              'step': 'prepare_quote',
            },
          },
        ),
        (
          'task',
          'calm',
          {
            'task': {'id': 't1', 'title': 'Llamar al banco', 'version': 1},
          },
        ),
        ('stock_count', 'calm', {'count': 6}),
        ('ask', 'calm', {'conversation_id': 'conv-3'}),
        ('price_review', 'calm', {'count': 10, 'gain': 81000}),
        ('stock_buy', 'calm', {'count': 3, 'net': 70000}),
      ].indexed)
        {
          'key': 'fila-$index',
          'kind': kind,
          'group': group,
          'customer': {'id': 'c$index', 'name': 'Persona Número$index'},
          'job': {
            'id': 'j$index',
            'number': 'PG-0012$index',
            'bike': 'Marca Con Un Modelo Bastante Largo',
            'balance': 52000,
            'total': 52000,
            'step': 'finish',
            'status': 'EN_CURSO',
          },
          ...extra,
        },
    ];
    for (final (width, panel, scale) in [
      (1440.0, 380.0, 1.0),
      (412.0, 412.0, 1.0),
      (360.0, 360.0, 1.3),
    ]) {
      await pump(tester, width: width, panel: panel, textScale: scale);
      final more = find.byKey(const ValueKey('agent-today-rest'));
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      final arrows = <double>{};
      final seen = <String, Rect>{};
      final buttons = find.byWidgetPredicate((widget) =>
          widget is AIRowButton &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>)
              .value
              .startsWith('agent-today-run-'));
      final list = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      while (true) {
        for (final element in buttons.evaluate()) {
          final finder = find.byElementPredicate((one) => one == element);
          final painted = find.descendant(
            of: finder,
            matching: find.byType(Material),
          );
          seen[(element.widget.key! as ValueKey<String>).value] =
              tester.getRect(painted.first);
        }
        for (final kind in ['price_review', 'stock_buy']) {
          final arrow = find.descendant(
            of: find.byKey(
                ValueKey('agent-today-fila-${kind == 'stock_buy' ? 9 : 8}')),
            matching: find.byIcon(Icons.chevron_right),
          );
          for (final element in arrow.evaluate()) {
            arrows.add(tester
                .getRect(find.byElementPredicate((one) => one == element))
                .right
                .roundToDouble());
          }
        }
        final position = list.position;
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo(
          (position.pixels + 300).clamp(0, position.maxScrollExtent),
        );
        await tester.pump();
      }
      expect(seen.length, greaterThanOrEqualTo(7), reason: '$panel');
      expect({for (final rect in seen.values) rect.width.round()}, hasLength(1),
          reason: 'el mismo ancho en $panel: $seen');
      expect({for (final rect in seen.values) rect.right.round()}, hasLength(1),
          reason: 'el mismo borde derecho en $panel: $seen');
      expect(arrows, {seen.values.first.right.roundToDouble()},
          reason: 'las flechas terminan donde los botones en $panel');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('quien dijo una hora pasa arriba cuando está por llegar',
      (tester) async {
    now = DateTime.utc(2026, 12, 16, 19, 40);
    await pump(tester);
    final lead =
        find.byKey(const ValueKey('agent-today-lead-job:job-3:job_pickup'));
    expect(
        find.descendant(
            of: lead,
            matching:
                find.textContaining('Viene a las 17:00', findRichText: true)),
        findsOneWidget);
    expect(
        find.descendant(
            of: lead, matching: find.text('Elena retira su Marca Tres')),
        findsOneWidget);
    expect(
        find.descendant(
            of: lead,
            matching: find.textContaining('\$52.000', findRichText: true)),
        findsOneWidget);
  });

  testWidgets('tocar una fila abre su ficha, y volver deja en la misma fila',
      (tester) async {
    await pump(tester);
    expect(find.text('¿Cómo va mi bici?'), findsNothing);
    await tester.tap(find.text('Responder a Pedro'));
    await tester.pump();
    expect(toolbar.assistantTab, AssistantTab.item);
    expect(find.text('¿Cómo va mi bici?'), findsOneWidget);
    expect(more, findsOneWidget);
    expect(find.text('No corresponde'), findsNothing,
        reason: 'lo que se hace a veces está en «⋯»');
    expect(find.text('Elena · Marca Tres'), findsNothing,
        reason: 'la ficha tapa la lista');
    expect(toolbar.closeAssistantPage(), isTrue);
    await tester.pump();
    expect(find.text('¿Cómo va mi bici?'), findsNothing);
    await tester.tap(find.text('Elena · Marca Tres'));
    await tester.pump();
    expect(find.text('paso como a las 5'), findsOneWidget);
  });

  testWidgets('las flechas miran las de al lado sin resolver ninguna',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('agent-today-ask:a1')));
    await tester.pump();
    final sheet = today.sheet;
    expect(sheet.item?.key, 'ask:a1', reason: 'la portada también se abre');
    final second = sheet.neighbour(today.today, 1);
    expect(sheet.neighbour(today.today, -1), isNull);
    sheet.go(second!);
    await tester.pump();
    expect(sheet.neighbour(today.today, -1)?.key, 'ask:a1');
    expect(service.marks, isEmpty);
  });

  testWidgets('«Después» pregunta para cuándo; «Deshacer» la devuelve',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Marta · Marca Cuatro'));
    await tester.pump();
    await tester.tap(more);
    await tester.pump();
    await tester.tap(find.text('Después'));
    await tester.pump();
    expect(find.text('En una semana'), findsOneWidget);
    await tester.tap(find.text('Próximo día'));
    await tester.pump();
    expect(find.text('Para el próximo día'), findsOneWidget);
    expect(find.textContaining('Siguiente: '), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(today.today!.later, 1);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Para el próximo día'), findsNothing);
    expect(more, findsOneWidget, reason: 'otra vez por hacer');
    toolbar.closeAssistantPage();
    await tester.pump();
    expect(find.text('Marta · Marca Cuatro'), findsOneWidget);
    expect(service.marks, [
      'later job:job-4:job_workshop',
      'back job:job-4:job_workshop',
    ]);
    expect(service.untilByKey['job:job-4:job_workshop'], isNull,
        reason: 'el próximo día lo sabe la base');
  });

  testWidgets('«No corresponde» pregunta por qué y lo deja escrito',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Elena · Marca Tres'));
    await tester.pump();
    await tester.tap(more);
    await tester.pump();
    await tester.tap(find.text('No corresponde'));
    await tester.pump();
    await tester.tap(find.text('Ya se la llevó'));
    await tester.pumpAndSettle();
    expect(find.text('Fuera de la lista'), findsOneWidget);
    expect(service.marks, ['dismissed job:job-3:job_pickup']);
    expect(service.notes, {'job:job-3:job_pickup': 'Ya se la llevó'});
    // La que sigue, sin volver a la lista.
    await tester.tap(find.byKey(const ValueKey('agent-today-sheet-next')));
    await tester.pump();
    expect(find.text('Fuera de la lista'), findsNothing);
    await tester.tap(more);
    await tester.pump();
    await tester.tap(find.text('No corresponde'));
    await tester.pump();
    await tester.tap(find.text('Otra cosa'));
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('agent-today-sheet-reason')), 'se repite');
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(service.notes.values, ['Ya se la llevó', 'se repite']);
  });

  testWidgets('si no se guardó, sigue por hacer y se dice', (tester) async {
    await pump(tester);
    service.markError = StateError('sin red');
    await tester.tap(find.byKey(const ValueKey('agent-today-ask:a1')));
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No corresponde'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se leyó mal'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(more, findsOneWidget);
    toolbar.closeAssistantPage();
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('agent-today-lead-ask:a1')), findsOneWidget);
  });

  testWidgets('lo que resolvió otro equipo mientras se miraba, se dice',
      (tester) async {
    await pump(tester);
    await tester.tap(find.text('Marta · Marca Cuatro'));
    await tester.pump();
    service.items = [
      for (final item in FakeAgentTodayService.defaultItems())
        if (item['key'] != 'job:job-4:job_workshop') item,
    ];
    await today.refresh();
    await tester.pump();
    expect(find.text('Ya no está pendiente'), findsOneWidget);
    expect(find.textContaining('Siguiente: '), findsOneWidget);
    expect(more, findsNothing);
  });

  testWidgets('«Responder» es aquí; su chat se abre en la barra y vuelve',
      (tester) async {
    await pump(tester);
    toolbar.openAssistant(tab: AssistantTab.today);
    await tester.tap(run('job:job-2:reply:0'));
    await tester.pumpAndSettle();
    expect(toolbar.assistantTab, AssistantTab.item);
    expect(service.marks, isEmpty, reason: 'abrirla no es haberla tomado');
    await tester.tap(more);
    await tester.pump();
    await tester.tap(find.text('Ver el chat'));
    await tester.pump();
    expect(toolbar.activeTool, ToolbarTool.messages);
    final opened = toolbar.takePendingConversation(ToolbarTool.messages);
    expect(opened?.conversationId, 'conv-2');
    expect(opened?.returnTo, ToolbarTool.aiAssistant);
    expect(service.marks, ['acted job:job-2:reply:0']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('«Contar» abre la caja y la fila espera el conteo',
      (tester) async {
    service.items = [
      {
        'key': 'cash:2026-12-16',
        'kind': 'cash_count',
        'group': 'first',
        'cash': {'last_at': '2026-12-15T22:05:00Z', 'last': 52000},
      },
    ];
    await pump(tester);
    expect(find.text('Contar la caja'), findsOneWidget);
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/accounting/cash/count']);
    expect(find.text('Contar la caja'), findsOneWidget,
        reason: 'abrirla no es haberla contado');
  });

  testWidgets(
      '«Contar» de la bodega abre ese grupo, y al guardar se lee de nuevo',
      (tester) async {
    service.items = [
      {
        'key': 'stock:count:2026-12-16',
        'kind': 'stock_count',
        'group': 'calm',
        'count': 7,
        'shelf': {'key': 'need:camara:26', 'label': 'Cámara 26'},
      },
    ];
    await pump(tester);
    expect(find.text('Contar cámara 26'), findsOneWidget);
    await tester.tap(find.text('Contar'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/inventory/count?group=need%3Acamara%3A26']);
    service.items = [];
    StockCountService.changes.value++;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Contar cámara 26'), findsNothing);
  });

  for (final (name, panel, brightness, textScale) in [
    ('claro', 380.0, Brightness.light, 1.0),
    ('oscuro', 380.0, Brightness.dark, 1.0),
    ('angosto', 360.0, Brightness.light, 1.3),
  ]) {
    testWidgets(
        '«Recibir» la bici sin trabajo abre uno con su cliente y ella ($name)',
        (tester) async {
      service.items = [
        ...FakeAgentTodayService.defaultItems(),
        {
          'key': 'bike:jb1:loose',
          'kind': 'ask',
          'group': 'first',
          'customer': {'id': 'c9', 'name': 'Camila Rojas'},
          'job': {'id': 'job-9', 'number': 'PG-00109', 'bike': 'Marca Dos'},
          'ask': {
            'id': 'jb1',
            'title': 'Marca Uno Montaña 29 sin trabajo',
            'detail': 'Salió de PG-00109 el 14-12',
          },
          'loose': {
            'bike_id': 'b9',
            'bike': 'Marca Uno Montaña 29',
            'left_at': '2026-12-14T15:00:00Z',
            'asks': ['Mantención de maza', 'Regulación de frenos'],
            'total': 15000,
            'conversation_id': 'conv-9',
          },
        },
      ];
      await pump(tester,
          panel: panel, brightness: brightness, textScale: textScale);
      expect(find.text('Camila · Marca Uno Montaña 29'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await capture(tester, 'suelta-$name');
      await tester.tap(run('bike:jb1:loose'));
      await tester.pumpAndSettle();
      expect(
          workspaces.opened, ['/taller/pegas/nueva?customer_id=c9&bike_id=b9']);
    });
  }

  QuickReviewTask review(String id,
          {String? reviewer, int missing = 2, int days = 2}) =>
      QuickReviewTask(
        jobId: 'job-7',
        jobBikeId: id,
        bikeName: 'Bici $id',
        missing: missing,
        total: 6,
        arrivedAt: now.subtract(Duration(days: days)),
        reviewerName: reviewer,
      );

  for (final (width, panel, brightness, scale) in [
    (1400.0, 410.0, Brightness.light, 1.0),
    (820.0, 720.0, Brightness.dark, 1.0),
    (360.0, 360.0, Brightness.dark, 1.3),
  ]) {
    testWidgets('por revisar, dos bicis del mismo trabajo en $panel px',
        (tester) async {
      service.items = [];
      service.reviews = [
        review('a', reviewer: 'Alex'),
        review('b', reviewer: 'Alex', missing: 1, days: width > 900 ? 0 : 1),
      ];
      await pump(tester,
          width: width, panel: panel, brightness: brightness, textScale: scale);
      expect(find.text('Nada pendiente'), findsNothing);
      expect(find.text('Bici a'), findsOneWidget);
      expect(find.text('Bici b'), findsOneWidget);
      expect(
          find.text('Diagnóstico rápido · faltan 2 de 6 · hace 2 días',
              findRichText: true),
          findsOneWidget);
      expect(
          find.text(
              'Diagnóstico rápido · falta 1 de 6 · '
              '${width > 900 ? 'llegó hoy' : 'llegó ayer'}',
              findRichText: true),
          findsOneWidget);
      final a = find.byKey(const ValueKey('agent-today-review-a'));
      final b = find.byKey(const ValueKey('agent-today-review-b'));
      expect(tester.getSize(a), tester.getSize(b));
      if (width < 900) {
        expect(tester.getSize(b).height, greaterThanOrEqualTo(48));
      }
      await tester.tap(b);
      await tester.pumpAndSettle();
      expect(workspaces.opened, ['/taller/pegas/revision/b']);
      expect(service.marks, isEmpty);
      service.reviews = [review('a')];
      QuickReviewService.changes.value++;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(a, findsOneWidget);
      expect(b, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('la bici por revisar no se repite si su trabajo está en la lista',
      (tester) async {
    service.items = [
      {
        'key': 'job:job-7:job_diagnose',
        'kind': 'job_diagnose',
        'group': 'workshop',
        'customer': {'id': 'c7', 'name': 'Rosa León'},
        'job': {'id': 'job-7', 'number': 'PG-00107', 'bike': 'Bici a'},
      },
    ];
    service.reviews = [review('a')];
    await pump(tester);
    expect(find.byKey(const ValueKey('agent-today-review-a')), findsNothing);
    // Está en su ficha.
    await tester
        .tap(find.byKey(const ValueKey('agent-today-job:job-7:job_diagnose')));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('agent-today-job-review-a'));
    expect(find.descendant(of: row, matching: find.text('faltan 2 de 6')),
        findsOneWidget);
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/taller/pegas/revision/a']);
  });

  testWidgets('la revisión saltada sigue en Hoy también dentro del chat',
      (tester) async {
    service.items = [];
    service.reviews = [review('pendiente')];
    await pump(tester, peek: true);
    expect(find.text('Por revisar'), findsOneWidget);
    expect(find.text('Nada pendiente'), findsNothing);
    await tester.tap(find.text('Revisar'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/taller/pegas/revision/pendiente']);
    expect(find.text('Revisar'), findsOneWidget);
  });

  List<Map<String, Object?>> sevenQuotes() => [
        for (var i = 1; i <= 7; i++)
          {
            'kind': 'job_quote',
            'key': 'job:$i:job_quote',
            'group': 'first',
            'customer': {'name': i == 2 ? 'Inés Soto' : 'Persona $i'},
            'job': {'id': '$i', 'number': 'PG-0090$i', 'bike': 'Bici $i'},
          },
      ];

  testWidgets('debajo de una respuesta van las que nombra, en su orden',
      (tester) async {
    service.items = sevenQuotes();
    // La sexta por su folio y la segunda por la persona; el otro folio no está
    // en la lista y «Personal» no es nadie.
    await pump(tester,
        peek: true,
        answer: 'Envía el presupuesto PG-00906 y contesta a Inés. Después '
            'PG-00999. Personal no hace falta.');
    expect(run('job:6:job_quote'), findsOneWidget);
    expect(run('job:2:job_quote'), findsOneWidget);
    expect(run('job:1:job_quote'), findsNothing);
    expect(tester.getTopLeft(run('job:6:job_quote')).dy,
        lessThan(tester.getTopLeft(run('job:2:job_quote')).dy));
    expect(find.text('Ver las 7 de hoy'), findsOneWidget);
  });

  testWidgets('si la respuesta no nombra ninguna, van las primeras del día',
      (tester) async {
    service.items = sevenQuotes();
    await pump(tester, peek: true, answer: 'Nada de eso, PG-00999.');
    expect(run('job:1:job_quote'), findsOneWidget);
    expect(run('job:5:job_quote'), findsOneWidget);
    expect(run('job:6:job_quote'), findsNothing);
  });

  testWidgets('si las revisiones fallan, Hoy sigue y se puede reintentar',
      (tester) async {
    service.items = [];
    service.reviews = [review('a')];
    service.reviewError = StateError('sin red');
    await pump(tester);
    expect(find.text('Revisiones sin actualizar'), findsOneWidget);
    expect(today.today, isNotNull);
    service.reviewError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar'), findsOneWidget);
    expect(service.loads, 1);
    service.reviews = [];
    await today.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Revisar'), findsNothing);
    expect(find.text('Nada pendiente'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('el pedido dice que hay cupón y abre su carro · $brightness',
        (tester) async {
      service.items = [
        {
          'key': 'stock:buy',
          'kind': 'stock_buy',
          'group': 'first',
          'count': 7,
          'net': 131000,
          'payable': 156100,
          'turn': {
            'supplier_id': 'ali',
            'supplier': 'AliExpress',
            'days': 50,
            'sale': {
              'name': 'Inventada',
              'starts_on': '2027-01-01',
              'ends_on': '2027-01-07',
              'off': 0.1,
            },
          },
        },
      ];
      await pump(tester, panel: 372, brightness: brightness);
      expect(find.text('Pedir a AliExpress'), findsOneWidget);
      expect(
          find.textContaining('con cupón hasta el 7 ene', findRichText: true),
          findsOneWidget);
      expect(
          find.textContaining('7 cosas · última compra hace 50 días',
              findRichText: true),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('hoy-cupon-${brightness.name}',
          of: find.byKey(const ValueKey('today-test-panel')));
      await tester.tap(find.text('Ver pedido'));
      await tester.pumpAndSettle();
      expect(toolbar.assistantTab, AssistantTab.item);
      expect(find.text('Con cupón hasta el 7 de enero'), findsOneWidget);
    });
  }

  testWidgets('un pago se anota en su ficha, sin salir de «Hoy»',
      (tester) async {
    BillSheetService.shared = FakeBillSheetService();
    addTearDown(() => BillSheetService.shared = BillSheetService());
    service.items = [
      {
        'key': 'bill:vat:2026-10',
        'kind': 'bill_unclear',
        'group': 'calm',
        'audience': 'owner',
        'bill': {
          'key': 'vat:2026-10',
          'kind': 'vat',
          'title': 'IVA de octubre',
          'amount': 20000,
          'on': '2026-11-20',
          'estimated': true,
        },
      },
    ];
    await pump(tester);
    expect(find.text('IVA de octubre'), findsOneWidget);
    await tester.tap(find.text('Ya se pagó'));
    await tester.pumpAndSettle();
    expect(toolbar.assistantTab, AssistantTab.item);
    expect(workspaces.opened, isEmpty);
    expect(service.marks, isEmpty, reason: 'abrirlo no es haberlo pagado');
  });

  testWidgets('los sueldos se anotan en su ficha, con la semana que es',
      (tester) async {
    WagesSheetService.shared = FakeWagesSheetService({});
    addTearDown(() => WagesSheetService.shared = WagesSheetService());
    service.items = [
      {
        'key': 'bill:wages:2026-12-14',
        'kind': 'bill_due',
        'group': 'first',
        'audience': 'owner',
        'bill': {
          'key': 'wages:2026-12-14',
          'kind': 'wages',
          'title': 'Sueldos de la semana',
          'amount': 200000,
          'on': '2026-12-07',
          'ref': 'v1',
        },
      },
    ];
    await pump(tester);
    expect(find.text('Sueldos del 14 al 20 dic'), findsOneWidget);
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(toolbar.assistantTab, AssistantTab.item);
    expect(find.byType(AgentTodayWages), findsOneWidget);
    expect(workspaces.opened, isEmpty);
  });

  testWidgets('tocar el mes que cerró lo abre y lo saca de la lista',
      (tester) async {
    service.items = [
      {
        'key': 'month:2026-11',
        'kind': 'month_review',
        'group': 'calm',
        'audience': 'owner',
        'month': {'month': '2026-11', 'result': 170000, 'before': 236000},
      },
    ];
    await pump(tester);
    await tester.tap(find.text('Noviembre cerró'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/accounting/months?month=2026-11']);
    expect(service.marks, ['done month:2026-11']);
    expect(find.text('Noviembre cerró'), findsNothing,
        reason: 'mirarlo es todo lo que pide');
  });

  testWidgets('lo hecho dice con qué dato, y se puede volver a abrir',
      (tester) async {
    service.done = [
      {
        'key': 'task:t1',
        'kind': 'task',
        'group': 'calm',
        'title': 'Corregir el modelo de una bicicleta',
        'at': '2026-12-16T13:30:00Z',
        'proof': 'La ficha dice Marca Uno',
        'proof_at': '2026-12-16T13:20:00Z',
        'reopen_id': 'v1',
      },
      {
        'key': 'job:job-9:job_pickup',
        'kind': 'job_pickup',
        'group': 'pickup',
        'title': 'Rosa · Marca Nueve',
        'at': '2026-12-16T13:31:00Z',
      },
    ];
    service.items = service.items.take(2).toList();
    await pump(tester);
    expect(find.text('2 hechas hoy', findRichText: true), findsOneWidget);
    await tester.tap(past);
    await tester.pump();
    expect(find.text('La ficha dice Marca Uno · hoy 10:20'), findsOneWidget);
    // Lo que hizo una persona no lleva enlace: se corrige donde se hizo.
    expect(find.text('Volver a abrir'), findsOneWidget);

    service.reopenError = StateError('sin red');
    await tester.tap(find.text('Volver a abrir'));
    await tester.pump();
    await tester.pump();
    expect(find.text('No se pudo abrir'), findsOneWidget);
    expect(find.text('Corregir el modelo de una bicicleta'), findsOneWidget);

    service.reopenError = null;
    await tester.tap(find.text('Volver a abrir'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(service.reopened, ['v1']);
    expect(find.text('Corregir el modelo de una bicicleta'), findsNothing);
    // La base guarda sólo de quién era; aquí dice qué se hizo.
    expect(find.text('Retiro de Rosa · Marca Nueve'), findsOneWidget);
  });

  testWidgets('lo hecho y lo automático, en una historia que dice quién',
      (tester) async {
    final history = FakeChangeHistoryService();
    FakeChangeHistoryService.use(history, addTearDown);
    service.items = service.items.take(1).toList();
    service.done = [
      {
        'key': 'job:job-9:job_pickup',
        'kind': 'job_pickup',
        'group': 'pickup',
        'title': 'Rosa · Marca Nueve',
        'job_id': 'job-9',
        'at': '2026-12-16T13:31:00Z',
        'actor': {
          'kind': 'person',
          'source': 'app',
          'name': 'Vera Ejemplo',
          'user_id': 'u1',
          'there': ['Beto'],
          'at': '2026-12-16T13:29:00Z',
        },
      },
      {
        'key': 'stock:buy:1',
        'kind': 'stock_buy',
        'group': 'calm',
        'title': 'Pedir cadenas',
        'at': '2026-12-16T12:10:00Z',
      },
    ];
    service.events = [
      {
        'what': 'chat',
        'kind': 'move',
        'type': 'approved',
        'at': '2026-12-16T13:12:00Z',
        'title': 'Ana · aprobó, a En curso',
        'job_id': 'job-4',
        'undo_id': 'status:1',
      },
      {
        'what': 'chat',
        'kind': 'deadline',
        'type': 'deadline',
        'at': '2026-12-16T12:44:00Z',
        'title': 'Pedro · plazo al viernes',
        'quote': '¿puede ser para el viernes?',
        'conversation_id': 'conv-7',
        'job_id': 'job-2',
        'undo_id': 'chat_action:1',
      },
    ];
    await pump(tester);
    expect(find.text('2 hechas hoy · 2 automáticas', findRichText: true),
        findsOneWidget);
    expect(find.text('Pedir cadenas'), findsNothing, reason: 'viene cerrada');
    await tester.tap(past);
    await tester.pump();
    // Lo último arriba, y la hora es la en que se hizo, no la en que salió de la
    // lista.
    final hours = ['10:29', '10:12', '9:44', '9:10'];
    final tops = [
      for (final hour in hours) tester.getTopLeft(find.text(hour)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.byIcon(Icons.desktop_windows_outlined), findsOneWidget);
    // Se toca la fila, no sólo el signo. Lo que no se sabe no se abre.
    await tester.tap(find.text('Pedir cadenas'));
    await tester.pumpAndSettle();
    expect(find.text('Sin firma'), findsNothing);
    await tester.tap(find.text('Retiro de Rosa · Marca Nueve'));
    await tester.pumpAndSettle();
    expect(find.text('Cuenta de Vera'), findsOneWidget);
    expect(find.text('En el taller estaba Beto'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // Lo que se movió solo lleva su rayo; lo que leyó Claude, «IA».
    expect(find.text('IA'), findsOneWidget);
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    await tester.tap(find.text('Ana · aprobó, a En curso'));
    await tester.pumpAndSettle();
    expect(find.text('Al aprobar el cliente'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pedro · plazo al viernes'));
    await tester.pumpAndSettle();
    expect(find.text('«¿puede ser para el viernes?»'), findsOneWidget);
    expect(find.text('Ver chat'), findsOneWidget);
    final loads = service.loads;
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(history.undone, ['chat_action:1']);
    expect(service.loads, greaterThan(loads), reason: 'la lista se relee');
  });

  testWidgets('el chat dice un paso y la tabla otro: cabe en el teléfono',
      (tester) async {
    service.items = [
      {
        'key': 'ask:a9',
        'kind': 'visit',
        'group': 'pickup',
        'customer': {'id': 'c9', 'name': 'Victoria Apellido Largo'},
        'conversation_id': 'conv-9',
        'job': {
          'id': 'job-9',
          'number': 'PG-00109',
          'bike': 'Marca Con Un Modelo Largo 100',
          'status': 'ESPERANDO_APROBACION',
          'status_name': 'Esperando Aprobación',
        },
        'visit': {
          'from': '2026-12-16T13:00:00Z',
          'to': '2026-12-16T22:00:00Z',
          'purpose': 'pickup',
        },
        'said': {
          'step': 'decline',
          'text': 'voy a seguir cotizando',
          'at': '2026-12-16T13:10:00Z',
          'from_customer': true,
        },
      },
    ];
    await pump(tester, width: 360, panel: 360, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Tabla: Esperando Aprobación'), findsOneWidget);
    final button = run('ask:a9');
    expect(find.descendant(of: button, matching: find.text('No aceptó')),
        findsOneWidget);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
  });

  // Arriba va con la cuenta completa; en la lista, en una frase. En los dos, el
  // mismo botón.
  testWidgets('le pareció caro: en cuánto queda, y cabe en el teléfono',
      (tester) async {
    Map<String, Object?> expensive(int n, {bool agreed = false}) => {
          'key': 'ask:e$n',
          'kind': 'job_reply',
          'group': 'first',
          'customer': {'id': 'c$n', 'name': 'Victoria Apellido Largo'},
          'conversation_id': 'conv-e$n',
          'job': {
            'id': 'job-e$n',
            'number': 'PG-0020$n',
            'bike': 'Marca Con Un Modelo Largo 100',
            'status': 'ESPERANDO_APROBACION',
            'total': 104000,
          },
          'said': {
            'step': 'adjust_quote',
            'text': 'creo que es muy caro',
            'at': '2026-12-16T13:10:00Z',
            'from_customer': true,
          },
          'ask': {
            'id': 'e$n',
            'type': 'ajustar',
            'title': 'Bajar el presupuesto de Victoria a lo necesario',
            'total_after': 73000,
            'leaves': [
              {'id': 'l1', 'name': 'Limpieza de transmisión', 'amount': 15000},
              {'id': 'l2', 'name': 'Cadena', 'amount': 16000},
            ],
            if (agreed) 'agreed': true,
          },
        };
    service.items = [expensive(1), expensive(2, agreed: true)];
    await pump(tester, width: 360, panel: 360, textScale: 1.3);
    expect(tester.takeException(), isNull);
    final lead = find.byKey(const ValueKey('agent-today-lead-ask:e1'));
    Finder inLead(Finder finder) => find.descendant(of: lead, matching: finder);
    // Qué se saca está en su ficha; aquí, cuánto baja y en cuánto queda.
    expect(inLead(find.textContaining('Le pareció caro', findRichText: true)),
        findsOneWidget);
    expect(
        inLead(find.textContaining(r'$104.000 → $73.000', findRichText: true)),
        findsOneWidget);
    expect(inLead(find.textContaining(r'$73.000', findRichText: true)),
        findsOneWidget);
    expect(inLead(find.text('Ajustar')), findsOneWidget);
    expect(inLead(find.text('Ver el chat')), findsNothing,
        reason: 'un solo botón; el chat está en su ficha');
    final second = run('ask:e2');
    expect(find.descendant(of: second, matching: find.text('Ajustar')),
        findsOneWidget);
    expect(tester.getSize(second).height, greaterThanOrEqualTo(48));
    expect(
      find.textContaining('aprobó lo demás', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('la primera lectura que falla se puede repetir', (tester) async {
    service.loadError = StateError('sin red');
    await pump(tester);
    expect(find.text('No cargó'), findsOneWidget);
    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Buenos días'), findsOneWidget);
  });

  testWidgets('saluda a quien marcó la entrada', (tester) async {
    await pump(tester);
    today.welcome('Elena Vidal');
    await tester.pump();
    await tester.pump();
    expect(find.text('Buenos días, Elena'), findsOneWidget);
  });

  // Una pregunta del manual no es algo por hacer. Entera y antes de los trabajos
  // los dejaba fuera de la pantalla (dueño, 2026-12-30: «es súper invasiva»):
  // va en una línea al final, cerrada, que dice cuántas faltan.
  group('el manual del taller', () {
    late FakeShopManualService manual;

    setUp(() {
      SpokenDraft.reset();
      manual = FakeShopManualService();
      service = FakeAgentTodayService(manual: manual);
    });
    tearDown(SpokenDraft.reset);

    Finder button(String name) =>
        find.byKey(ValueKey('agent-today-manual-$name'));
    final field = find.byKey(const ValueKey('agent-today-manual-text'));
    final line = find.byKey(const ValueKey('agent-today-manual'));
    Finder says(String text) => find.descendant(
        of: line, matching: find.textContaining(text, findRichText: true));

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester) async {
      await pump(tester, manual: manual);
      await tap(tester, line);
    }

    testWidgets('una línea cerrada después de todo, que se abre',
        (tester) async {
      await pump(tester, manual: manual);
      expect(says('Manual del taller'), findsOneWidget);
      expect(says('3 por contestar'), findsOneWidget);
      expect(find.text('Le pareció caro'), findsNothing);
      expect(button('confirm'), findsNothing);
      // Después de todo lo por hacer, y no cuenta como algo por hacer.
      expect(tester.getTopLeft(line).dy,
          greaterThan(tester.getBottomLeft(row('order:o1:coming')).dy));
      expect(find.byKey(const ValueKey('agent-today-rest')), findsNothing);
      await tap(tester, line);
      expect(find.text('Le pareció caro'), findsOneWidget);
      await tap(tester, line);
      expect(find.text('Le pareció caro'), findsNothing);
    });

    testWidgets('cerrarla mientras se escribe no bota lo escrito',
        (tester) async {
      manual
        ..entries = []
        ..questions = FakeShopManualService.defaultQuestions();
      await open(tester);
      await tester.enterText(field, 'Primero la reja.');
      await tester.pump();
      await tap(tester, line);
      expect(find.text('Primero la reja.'), findsNothing);
      expect(UnsavedWork.any, isTrue);
      await tap(tester, line);
      expect(find.text('Primero la reja.'), findsOneWidget);
    });

    testWidgets(
        'una regla entera, con lo que la respalda, y pasa a la que sigue',
        (tester) async {
      await open(tester);
      expect(find.text('Le pareció caro'), findsOneWidget);
      expect(
          find.text(
              'Se arma otro con lo indispensable.\nLo demás queda anotado.'),
          findsOneWidget);
      expect(find.text('12 cosas dejadas para después'), findsOneWidget);

      await tap(tester, button('confirm'));
      expect(manual.commands, ['confirm caro']);
      expect(find.text('Le pareció caro'), findsNothing);
      expect(find.text('Cadena gastada'), findsOneWidget);
      expect(says('2 por contestar'), findsOneWidget);
    });

    testWidgets('los dos botones miden lo mismo', (tester) async {
      await open(tester);
      expect(
          tester.getSize(button('confirm')), tester.getSize(button('correct')));
      expect(tester.getTopLeft(button('confirm')).dy,
          tester.getTopLeft(button('correct')).dy);
    });

    testWidgets('se corrige ahí mismo; si falla, lo escrito queda',
        (tester) async {
      await open(tester);
      await tap(tester, button('correct'));
      expect(tester.widget<TextField>(field).controller!.text,
          'Se arma otro con lo indispensable.\nLo demás queda anotado.');
      await tester.enterText(field, 'Primero se pregunta cuánto tiene.');
      await tester.pump();

      // La lista se pone al día mientras escribe: ésta no cambia por otra.
      manual.entries = [
        for (final entry in manual.entries)
          if (entry['id'] != 'caro') entry,
      ];
      await today.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Primero se pregunta cuánto tiene.'), findsOneWidget);
      expect(find.text('Le pareció caro'), findsOneWidget);
      manual.entries = FakeShopManualService.defaultEntries();

      manual.error = StateError('sin red');
      await tap(tester, button('save'));
      expect(find.text('No se guardó'), findsOneWidget);
      expect(find.text('Primero se pregunta cuánto tiene.'), findsOneWidget);
      manual.error = null;
      await tap(tester, button('save'));
      expect(manual.commands, ['save caro: Primero se pregunta cuánto tiene.']);
      expect(manual.keys, hasLength(2));
      expect(manual.keys.toSet(), hasLength(1),
          reason: 'el mismo texto va con la misma llave');
      expect(find.text('No se guardó'), findsNothing);
      expect(find.text('Cadena gastada'), findsOneWidget);
    });

    testWidgets('abrirla y dejarla igual es decir que así es', (tester) async {
      await open(tester);
      await tap(tester, button('correct'));
      await tap(tester, button('save'));
      expect(manual.commands, ['confirm caro']);
    });

    testWidgets('«Cancelar» vuelve al texto de antes', (tester) async {
      await open(tester);
      await tap(tester, button('correct'));
      await tester.enterText(field, 'otra cosa');
      await tap(tester, find.text('Cancelar'));
      expect(field, findsNothing);
      expect(
          find.text(
              'Se arma otro con lo indispensable.\nLo demás queda anotado.'),
          findsOneWidget);
      expect(manual.commands, isEmpty);
    });

    testWidgets('una pregunta se contesta, y «Otra» la deja para otro día',
        (tester) async {
      manual
        ..entries = []
        ..questions = [
          ...FakeShopManualService.defaultQuestions(),
          {
            'id': 'cerrar',
            'area': 'local',
            'question': '¿Y al cerrar?',
          },
        ];
      await open(tester);
      expect(find.text('¿Qué se hace al abrir?'), findsOneWidget);
      expect(find.text('Para quien abra solo la primera vez.'), findsOneWidget);
      expect(says('2 por contestar'), findsOneWidget);
      expect(tester.widget<FilledButton>(button('save')).onPressed, isNull,
          reason: 'sin respuesta no hay qué guardar');
      await tap(tester, find.text('Otra'));
      expect(manual.commands, ['skip abrir']);
      expect(find.text('¿Y al cerrar?'), findsOneWidget);
      expect(says('2 por contestar'), findsOneWidget,
          reason: 'no gasta el día');

      await tester.enterText(field, 'Se apaga el compresor.');
      await tap(tester, button('save'));
      expect(manual.commands.last, 'answer cerrar: Se apaga el compresor.');
      expect(find.text('¿Qué se hace al abrir?'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.text('Otra'), findsNothing, reason: 'es la única que queda');
    });

    testWidgets('con las tres del día se va hasta mañana', (tester) async {
      manual.done = 2;
      await open(tester);
      expect(says('1 por contestar'), findsOneWidget);
      await tap(tester, button('confirm'));
      expect(line, findsNothing);
      expect(row('order:o1:coming'), findsOneWidget);
    });

    testWidgets('decidida en otro equipo: pasa a la que sigue sin error',
        (tester) async {
      await open(tester);
      manual
        ..entries = [
          for (final entry in manual.entries)
            if (entry['id'] != 'caro') entry,
        ]
        ..error = const PostgrestException(
          message: 'shop_manual_entry_not_found',
          code: 'P0002',
        );
      await tap(tester, button('confirm'));
      expect(find.text('No se guardó'), findsNothing);
      expect(find.text('Cadena gastada'), findsOneWidget);
    });

    testWidgets('corregida en otro equipo mientras se escribía: no se pierde',
        (tester) async {
      await open(tester);
      await tap(tester, button('correct'));
      expect(UnsavedWork.any, isTrue,
          reason: 'la app no se actualiza sola encima de lo escrito');
      await tester.enterText(field, 'Primero se pregunta cuánto tiene.');
      manual.error = const PostgrestException(
        message: 'shop_manual_entry_not_found',
        code: 'P0002',
      );
      await tap(tester, button('save'));
      expect(find.text('Cambió recién en otro equipo'), findsOneWidget);
      expect(find.text('Primero se pregunta cuánto tiene.'), findsOneWidget);
      await tap(tester, find.text('Cancelar'));
      expect(UnsavedWork.any, isFalse);
    });

    testWidgets('en el teléfono, con letra grande, nada se corta',
        (tester) async {
      await pump(tester,
          manual: manual, width: 360, panel: 360, textScale: 1.3);
      expect(tester.getSize(line).height, greaterThanOrEqualTo(48));
      await tap(tester, line);
      await tester.ensureVisible(button('confirm'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
          tester.getSize(button('confirm')).height, greaterThanOrEqualTo(48));
      await tap(tester, button('correct'));
      expect(tester.takeException(), isNull);
    });
  });

  group('lo que no puede faltar', () {
    const shelf = {
      'key': 'stock:check:2026-W51',
      'kind': 'stock_check',
      'group': 'calm',
      'count': 2,
      'needs': [
        {'key': 'piola:freno', 'label': 'Piola de freno'},
        {'key': 'parche', 'label': 'Parche'},
      ],
    };
    const short = {
      'key': 'stock:short:2026-W51',
      'kind': 'stock_short',
      'group': 'calm',
      'count': 2,
      'needs': [
        {
          'key': 'camara:27.5:auto',
          'label': 'Cámara 27.5, válvula auto',
          'state': 'none',
          'have': 0,
          'coming': 8,
        },
        {
          'key': 'camara:29:francesa',
          'label': 'Cámara 29, válvula francesa',
          'state': 'low',
          'have': 2,
        },
      ],
    };

    testWidgets('un insumo se marca en la fila, y si falla se dice',
        (tester) async {
      service = FakeAgentTodayService(items: [shelf]);
      await pump(tester);
      await tester.tap(row('stock:check:2026-W51'));
      await tester.pumpAndSettle();
      service.shelfError = StateError('sin red');
      await tester.tap(find.bySemanticsLabel('Poco: Piola de freno'));
      await tester.pumpAndSettle();
      expect(find.text('No se guardó'), findsOneWidget);
      expect(service.shelf, isEmpty);
      service.shelfError = null;
      await tester.tap(find.bySemanticsLabel('Poco: Piola de freno'));
      await tester.pumpAndSettle();
      expect(find.text('No se guardó'), findsNothing);
      expect(service.shelf.keys, ['piola:freno']);

      // Lo marcado sigue en su lugar aunque la lista se vuelva a leer: la de
      // abajo no sube bajo el dedo.
      final parche = tester.getTopLeft(find.text('Parche'));
      service.items = [
        {
          ...shelf,
          'count': 1,
          'needs': [(shelf['needs']! as List).last],
        },
      ];
      await today.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Piola de freno'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Parche')), parche);
    });

    testWidgets('lo que se acaba se lee con lo que viene', (tester) async {
      service = FakeAgentTodayService(items: [short]);
      await pump(tester);
      final summary =
          find.textContaining('No queda: cámara 27.5', findRichText: true);
      expect(summary, findsOneWidget);
      await tester.tap(row('stock:short:2026-W51'));
      await tester.pumpAndSettle();
      // La ficha ya lo dice entero.
      expect(summary, findsNothing);
      expect(
          find.text('No queda · vienen 8', findRichText: true), findsOneWidget);
      expect(find.text('Quedan 2', findRichText: true), findsOneWidget);
    });

    testWidgets('en el teléfono tampoco se corta', (tester) async {
      service = FakeAgentTodayService(items: [shelf, short]);
      await pump(tester, width: 360, panel: 360, textScale: 1.3);
      for (final key in ['stock:check:2026-W51', 'stock:short:2026-W51']) {
        await tester.ensureVisible(row(key));
        await tester.tap(row(key));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        toolbar.closeAssistantPage();
        await tester.pumpAndSettle();
      }
    });
  });

  // La mayoría de las bicicletas no vuelve pronto: lo que quedó sin hacer se
  // cuenta cuando la retiran (2026-12-17).
  group('lo que quedó sin hacer, al retirar', () {
    Map<String, Object?> pickup(int lines, {bool told = true}) => {
          ...FakeAgentTodayService.defaultItems()
              .firstWhere((item) => item['kind'] == 'job_pickup'),
          'pending': {
            'count': lines,
            'lines': [
              for (var i = 1; i <= lines; i++)
                {
                  'name': i == 1 ? 'Cadena' : 'Cosa número $i',
                  'quantity': i == 2 ? 2 : 1,
                  'total': 1000 * i,
                  'told': told,
                  if (i == 1) 'reason': 'Gastada',
                },
            ],
          },
        };
    final box = find.byKey(const ValueKey('agent-today-pending'));
    Finder inBox(Finder finder) => find.descendant(of: box, matching: finder);

    testWidgets('en su ficha: qué, por qué y cuánto', (tester) async {
      service.items = [
        ...FakeAgentTodayService.defaultItems()
            .where((item) => item['kind'] != 'job_pickup'),
        pickup(3),
      ];
      await pump(tester);
      expect(box, findsNothing);
      expect(
        find.textContaining('sin hacer: cadena y 2 más', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('Elena · Marca Tres'));
      await tester.pump();
      expect(
        find.textContaining('sin hacer: cadena y 2 más', findRichText: true),
        findsNothing,
        reason: 'la lista de adentro ya lo dice entero',
      );
      expect(inBox(find.text('Quedó sin hacer')), findsOneWidget);
      expect(inBox(find.text(r'$6.000')), findsOneWidget);
      expect(
        inBox(find.text('Cadena · gastada', findRichText: true)),
        findsOneWidget,
      );
      expect(
        inBox(find.text('2 × Cosa número 2', findRichText: true)),
        findsOneWidget,
      );
      // Los montos, uno debajo del otro.
      expect({
        for (final amount in [r'$6.000', r'$1.000', r'$2.000', r'$3.000'])
          tester.getRect(inBox(find.text(amount))).right,
      }, hasLength(1));
      await tester.tap(find.byKey(const ValueKey('agent-today-add-pending')));
      await tester.pump();
      expect(workspaces.opened, ['/taller/pegas/job-3?tab=pending']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('son muchas: la ficha las muestra todas', (tester) async {
      service.items = [
        ...FakeAgentTodayService.defaultItems()
            .where((item) => item['kind'] != 'job_pickup'),
        pickup(7),
      ];
      await pump(tester);
      await tester.tap(find.text('Elena · Marca Tres'));
      await tester.pump();
      expect(inBox(find.textContaining('Cosa número', findRichText: true)),
          findsNWidgets(6));
      expect(inBox(find.textContaining('más')), findsNothing);
    });

    testWidgets('en la tarjeta de arriba va a la vista', (tester) async {
      now = DateTime.utc(2026, 12, 16, 19, 40);
      service.items = [pickup(7, told: false)];
      await pump(tester);
      final lead =
          find.byKey(const ValueKey('agent-today-lead-job:job-3:job_pickup'));
      expect(find.descendant(of: lead, matching: box), findsOneWidget);
      expect(
        inBox(find.text('Quedó sin hacer y no se le ofreció')),
        findsOneWidget,
      );
      expect(inBox(find.text('y 3 más')), findsOneWidget);
      expect(
        find.descendant(of: lead, matching: find.text('Cobrar')),
        findsOneWidget,
      );
    });

    testWidgets('lo que pide el diagnóstico no inventa un precio',
        (tester) async {
      now = DateTime.utc(2026, 12, 16, 19, 40);
      service.items = [
        {
          ...FakeAgentTodayService.defaultItems()
              .firstWhere((item) => item['kind'] == 'job_pickup'),
          'kind': 'job_quote',
          'group': 'first',
          'missing': {
            'sent': '2026-12-15T20:41:00Z',
            'asks': [
              {
                'name': 'Patines de freno',
                'detail': 'Adelante y atrás',
                'reason': 'Gastados',
                'quantity': 2,
              },
            ],
          },
        },
      ];
      await pump(tester);
      expect(
          inBox(find.text('El diagnóstico pide, y no está')), findsOneWidget);
      expect(
        inBox(find.text('Patines de freno · gastados adelante y atrás',
            findRichText: true)),
        findsOneWidget,
      );
      expect(inBox(find.textContaining(r'$')), findsNothing);
      expect(find.textContaining('Salió incompleto', findRichText: true),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('agent-today-add-pending')), findsNothing,
          reason: '«Completar» ya lleva al mismo lugar');
      await tester.tap(find.text('Completar'));
      await tester.pump();
      expect(workspaces.opened, ['/taller/pegas/job-3?tab=pending']);
      await tester.pump(const Duration(seconds: 1));
    });

    for (final brightness in Brightness.values) {
      testWidgets('cabe en un teléfono con letra grande (${brightness.name})',
          (tester) async {
        now = DateTime.utc(2026, 12, 16, 19, 40);
        service.items = [pickup(7)];
        await pump(
          tester,
          width: 360,
          panel: 360,
          brightness: brightness,
          textScale: 1.6,
        );
        expect(tester.takeException(), isNull);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('agent-today-add-pending')))
              .height,
          greaterThanOrEqualTo(48),
        );
      });
    }
  });

  testWidgets('en el teléfono los botones son de dedo y nada se corta',
      (tester) async {
    for (final brightness in Brightness.values) {
      await pump(
        tester,
        width: 360,
        panel: 360,
        brightness: brightness,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(run('ask:a1')).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(run('job:job-2:reply:0')).height,
          greaterThanOrEqualTo(48));
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final (name, width, panel, brightness, scale) in [
    ('escritorio', 1440.0, 520.0, Brightness.light, 1.0),
    ('teléfono, oscuro y letra grande', 390.0, 390.0, Brightness.dark, 1.3),
  ]) {
    testWidgets('la semana se abre en su ficha y se marca lista: $name',
        (tester) async {
      service
        ..isOwner = true
        ..items = [
          {
            'key': 'week:2026-12-07',
            'kind': 'week_review',
            'group': 'calm',
            'audience': 'owner',
            'week': {
              'from': '2026-12-07',
              'to': '2026-12-13',
              'holidays': 1,
              'lines': [
                {
                  'key': 'collected',
                  'now': 300000,
                  'usual': 400000,
                  'weeks': [400000, 380000, 420000, 300000],
                },
                {
                  'key': 'instagram_published',
                  'now': 0,
                  'weeks': [0, 0, 0, 0],
                },
                {
                  'key': 'instagram_followers',
                  'now': 1208,
                  'change': 4,
                  'weeks': [null, null, 1204, 1208],
                },
              ],
            },
          },
        ];
      await pump(tester,
          width: width, panel: panel, brightness: brightness, textScale: scale);
      expect(find.text('Cobrado'), findsNothing);
      await tester.tap(row('week:2026-12-07'));
      await tester.pumpAndSettle();
      expect(find.text('7 al 13 de diciembre · un feriado'), findsOneWidget);
      expect(find.text('normal \$400.000'), findsOneWidget);
      expect(find.text('+4 en la semana'), findsOneWidget);
      expect(tester.getSemantics(find.text('Cobrado')),
          matchesSemantics(label: 'Cobrado, \$300.000, normal \$400.000'));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(service.marks.last, 'done week:2026-12-07');
    });
  }

  testWidgets('un equipo atrasado se le pide a quien lo usa', (tester) async {
    service
      ..isOwner = true
      ..items = [
        {
          'key': 'app:u2:9.0.1',
          'kind': 'app_behind',
          'group': 'calm',
          'audience': 'owner',
          'app': {
            'user_id': 'u2',
            'person': 'Bruno',
            'version': '9.0.1',
            'latest': '9.0.3',
            'since': '2026-12-14T15:00:00Z',
            'waiting': 'unsaved',
          },
        },
      ];
    await pump(tester, panel: 520);
    expect(find.text('El programa de Bruno sigue en la 9.0.1'), findsOneWidget);
    expect(
      find.textContaining(
          'Atrasado hace 2 días · ya está la 9.0.3 · algo sin guardar'),
      findsOneWidget,
    );

    await tester.tap(run('app:u2:9.0.1'));
    await tester.pumpAndSettle();
    expect(tasks.created, [('Actualizar el programa', 'u2')]);
    expect(service.marks.last, 'done app:u2:9.0.1');

    // Se arrepintió: la tarea se anula y la fila vuelve.
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(tasks.canceled, ['t1']);
    expect(service.marks.last, 'back app:u2:9.0.1');
  });

  // Un celular pasó cinco días con una versión vieja y no se sabía (R-207).
  testWidgets('un celular atrasado se dice como celular', (tester) async {
    service
      ..isOwner = true
      ..items = [
        {
          'key': 'app:u2:android:9.0.1',
          'kind': 'app_behind',
          'group': 'calm',
          'audience': 'owner',
          'app': {
            'user_id': 'u2',
            'person': 'Bruno',
            'device': 'phone',
            'version': '9.0.1',
            'latest': '9.0.2',
            'since': '2026-12-14T15:00:00Z',
            'waiting': 'tap',
          },
        },
      ];
    await pump(tester, panel: 520);
    expect(find.text('El celular de Bruno sigue en la 9.0.1'), findsOneWidget);
    expect(find.textContaining('ya está la 9.0.2 · se instala a mano'),
        findsOneWidget);
    await tester.tap(run('app:u2:android:9.0.1'));
    await tester.pumpAndSettle();
    expect(tasks.created, [('Actualizar el celular', 'u2')]);
  });
}

/// Anota qué página se pidió abrir.
class _Workspaces extends WorkspaceManager {
  _Workspaces() : super(sessionIdentity: 'hoy-test');

  final List<String> opened = [];

  @override
  Future<T?> pushActiveWorkspace<T>(String route) async {
    opened.add(route);
    return null;
  }
}

class _Tasks extends ChangeNotifier implements TaskService {
  final List<(String, String?)> created = [];
  final List<String> canceled = [];

  TaskModel _task(String title) =>
      TaskModel(id: 't1', tenantId: 'x', title: title, createdBy: 'u1');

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
    created.add((title, assignedTo));
    return _task(title);
  }

  @override
  Future<TaskModel> cancelTask(String taskId, {int? expectedVersion}) async {
    canceled.add(taskId);
    return _task('Actualizar el programa');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
