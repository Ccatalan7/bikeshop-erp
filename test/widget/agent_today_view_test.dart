import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/inventory/services/stock_count_service.dart';
import 'package:vinabike_erp/modules/tasks/models/task_model.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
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
  });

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
                    child: peek
                        ? AgentTodayPeek(
                            onSeeAll: () {}, answer: answer, clock: () => now)
                        : AgentTodayView(clock: () => now),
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
    expect(find.text('Confirmar stock'), findsOneWidget);
    expect(find.text('Pedido web de Sol'), findsOneWidget);
    expect(find.text('Pedido web · transferencia sin llegar'), findsOneWidget);
    expect(find.text('Pedido web · revisar comprobante'), findsOneWidget);
    expect(find.textContaining('Cadena 9v + 2 × Cámara 29', findRichText: true),
        findsWidgets);
    expect(find.textContaining(r'$11.900', findRichText: true), findsWidgets);
    expect(find.textContaining('ayer 9:05', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(run('web_transfer'));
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
      await tester.tap(find.text('Responder'));
      await tester.pump();
      final opened = toolbar.takePendingConversation(ToolbarTool.messages);
      expect(opened?.conversationId, 'chat-1');
      expect(opened?.returnTo, ToolbarTool.aiAssistant);
      expect(workspaces.opened, isEmpty);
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
      expect(find.text('Cobrar'), findsOneWidget);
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

  testWidgets('arriba lo que toca ahora; debajo, el día por partes',
      (tester) async {
    await pump(tester);
    expect(find.text('Buenos días'), findsOneWidget);
    expect(
        find.text('miércoles 16 de diciembre · cierra 19:00'), findsOneWidget);
    expect(find.text('0 de 4'), findsOneWidget,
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
  });

  // «el tema de los botones está super desordenado» (dueño, 2026-12-16): cada
  // uno medía lo que decía y una flecha empujaba a algunos.
  testWidgets('los botones de la lista miden lo mismo y van en una línea',
      (tester) async {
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
        ('price_review', 'calm', {'count': 10, 'gain': 81000}),
        ('stock_buy', 'calm', {'count': 3, 'net': 70000}),
        ('tasks_old', 'calm', {'count': 2}),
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
      expect(find.byIcon(Icons.chevron_right), findsNothing);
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
    expect(find.descendant(of: lead, matching: find.text('Viene a las 17:00')),
        findsOneWidget);
    expect(
        find.descendant(
            of: lead, matching: find.text('Elena retira su Marca Tres')),
        findsOneWidget);
    expect(find.descendant(of: lead, matching: find.text('\$52.000')),
        findsOneWidget);
  });

  testWidgets('tocar una fila la abre con lo que dijo el cliente',
      (tester) async {
    await pump(tester);
    expect(find.text('¿Cómo va mi bici?'), findsNothing);
    await tester.tap(find.text('Responder a Pedro'));
    await tester.pump();
    expect(find.text('¿Cómo va mi bici?'), findsOneWidget);
    expect(find.text('No corresponde'), findsOneWidget);
    await tester.tap(find.text('Elena · Marca Tres'));
    await tester.pump();
    expect(find.text('¿Cómo va mi bici?'), findsNothing,
        reason: 'una a la vez');
    expect(find.text('paso como a las 5'), findsOneWidget);
  });

  testWidgets('«Después» la saca y «Deshacer» la devuelve', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Marta · Marca Cuatro'));
    await tester.pump();
    await tester.tap(find.text('Después'));
    await tester.pump();
    expect(find.text('Marta · Marca Cuatro'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1 para el próximo día'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Marta · Marca Cuatro'), findsOneWidget);
    expect(service.marks, [
      'later job:job-4:job_workshop',
      'back job:job-4:job_workshop',
    ]);
  });

  testWidgets('si no se guardó, la fila vuelve y se dice', (tester) async {
    await pump(tester);
    service.markError = StateError('sin red');
    await tester.tap(find.byKey(const ValueKey('agent-today-menu-ask:a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No corresponde'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('agent-today-lead-ask:a1')), findsOneWidget);
  });

  testWidgets('«Responder» abre el chat en la barra y vuelve a la lista',
      (tester) async {
    await pump(tester);
    toolbar.openAssistant(tab: AssistantTab.today);
    await tester.tap(run('job:job-2:reply:0'));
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
    testWidgets('Revisa, dos bicis del mismo trabajo en $panel px',
        (tester) async {
      service.items = [];
      service.reviews = [
        review('a', reviewer: 'Alex'),
        review('b', reviewer: 'Alex', missing: 1, days: width > 900 ? 0 : 1),
      ];
      await pump(tester,
          width: width, panel: panel, brightness: brightness, textScale: scale);
      expect(find.text('Nada pendiente'), findsNothing);
      expect(find.text('Revisa Alex'), findsOneWidget);
      expect(find.text('2 bicis'), findsOneWidget);
      expect(find.text('Bici a'), findsOneWidget);
      expect(find.text('Bici b'), findsOneWidget);
      expect(find.text('Faltan 2 de 6 · Hace 2 días', findRichText: true),
          findsOneWidget);
      expect(
          find.text(
              'Falta 1 de 6 · ${width > 900 ? 'Llegó hoy' : 'Llegó ayer'}',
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
      expect(find.text('2 bicis'), findsOneWidget);
      service.reviews = [review('a')];
      QuickReviewService.changes.value++;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Por revisar'), findsOneWidget);
      expect(find.text('1 bici'), findsOneWidget);
      expect(a, findsOneWidget);
      expect(b, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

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
    expect(find.text('Por revisar'), findsNothing);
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
      expect(find.text('Con cupón hasta el 7 ene'), findsOneWidget);
      expect(find.text('7 cosas · última compra hace 50 días'), findsOneWidget,
          reason: 'El cupón va aparte, no en el renglón gris');
      expect(tester.takeException(), isNull);
      await captureFrame('hoy-cupon-${brightness.name}',
          of: find.byKey(const ValueKey('today-test-panel')));
      await tester.tap(find.text('Ver pedido'));
      await tester.pumpAndSettle();
      expect(workspaces.opened, ['/purchases/cart/ali']);
    });
  }

  testWidgets('un pago abre la cuenta con ese pago listo', (tester) async {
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
    expect(workspaces.opened, ['/accounting/available?bill=vat%3A2026-10']);
    expect(find.text('IVA de octubre'), findsOneWidget,
        reason: 'abrirlo no es haberlo pagado');
  });

  testWidgets('los sueldos se pagan en la nómina de esa semana',
      (tester) async {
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
    expect(find.text('Sueldos de la semana'), findsOneWidget);
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(workspaces.opened, ['/hr/payroll?voucher=v1']);
  });

  testWidgets('«Ver» abre el mes que cerró y lo saca de la lista',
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
    expect(find.text('Noviembre cerró'), findsOneWidget);
    await tester.tap(find.text('Ver'));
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
    await tester.tap(find.byKey(const ValueKey('agent-today-done')));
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
    expect(find.text('Rosa · Marca Nueve'), findsOneWidget);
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
    expect(inLead(find.text('Le pareció caro')), findsOneWidget);
    expect(inLead(find.text('Sin limpieza de transmisión y cadena')),
        findsOneWidget);
    expect(inLead(find.textContaining('31.000')), findsOneWidget);
    expect(inLead(find.textContaining(r'$73.000', findRichText: true)),
        findsOneWidget);
    expect(inLead(find.text('Ajustar')), findsOneWidget);
    expect(inLead(find.text('Ver el chat')), findsOneWidget);
    final row = run('ask:e2');
    expect(find.descendant(of: row, matching: find.text('Ajustar')),
        findsOneWidget);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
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

  // Las preguntas del manual iban en una fila al final de «Con calma» y nadie
  // las vio: ninguna llegó a mostrarse (2026-12-17). Ahora va una sola, con su
  // texto entero, antes de lo que no apura.
  group('así se hace aquí', () {
    late FakeShopManualService manual;

    setUp(() {
      manual = FakeShopManualService();
      service = FakeAgentTodayService(manual: manual);
    });

    Finder button(String name) =>
        find.byKey(ValueKey('agent-today-manual-$name'));
    final field = find.byKey(const ValueKey('agent-today-manual-text'));

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets(
        'una regla entera, con lo que la respalda, y pasa a la que sigue',
        (tester) async {
      await pump(tester, manual: manual);
      final title = find.text('Así se hace aquí');
      expect(title, findsOneWidget);
      expect(find.text('1 de 3'), findsOneWidget);
      expect(find.text('Le pareció caro'), findsOneWidget);
      expect(
          find.text(
              'Se arma otro con lo indispensable.\nLo demás queda anotado.'),
          findsOneWidget);
      expect(find.text('12 cosas dejadas para después'), findsOneWidget);
      // Después de lo del día y antes de lo sin apuro.
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      expect(top(title),
          greaterThan(top(find.text('En el taller, antes de las 18'))));
      expect(top(title), lessThan(top(find.text('Con calma'))));
      // No cuenta como algo por hacer.
      expect(find.text('0 de 4'), findsOneWidget);

      await tap(tester, button('confirm'));
      expect(manual.commands, ['confirm caro']);
      expect(find.text('Le pareció caro'), findsNothing);
      expect(find.text('Cadena gastada'), findsOneWidget);
      expect(find.text('2 de 3'), findsOneWidget);
    });

    testWidgets('los dos botones miden lo mismo', (tester) async {
      await pump(tester, manual: manual);
      expect(
          tester.getSize(button('confirm')), tester.getSize(button('correct')));
      expect(tester.getTopLeft(button('confirm')).dy,
          tester.getTopLeft(button('correct')).dy);
    });

    testWidgets('se corrige ahí mismo; si falla, lo escrito queda',
        (tester) async {
      await pump(tester, manual: manual);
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
      await pump(tester, manual: manual);
      await tap(tester, button('correct'));
      await tap(tester, button('save'));
      expect(manual.commands, ['confirm caro']);
    });

    testWidgets('«Cancelar» vuelve al texto de antes', (tester) async {
      await pump(tester, manual: manual);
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
      await pump(tester, manual: manual);
      expect(find.text('¿Qué se hace al abrir?'), findsOneWidget);
      expect(find.text('Para quien abra solo la primera vez.'), findsOneWidget);
      expect(find.text('1 de 2'), findsOneWidget);
      expect(tester.widget<FilledButton>(button('save')).onPressed, isNull,
          reason: 'sin respuesta no hay qué guardar');
      await tap(tester, find.text('Otra'));
      expect(manual.commands, ['skip abrir']);
      expect(find.text('¿Y al cerrar?'), findsOneWidget);
      expect(find.text('1 de 2'), findsOneWidget, reason: 'no gasta el día');

      await tester.enterText(field, 'Se apaga el compresor.');
      await tap(tester, button('save'));
      expect(manual.commands.last, 'answer cerrar: Se apaga el compresor.');
      expect(find.text('¿Qué se hace al abrir?'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(find.text('Otra'), findsNothing, reason: 'es la única que queda');
    });

    testWidgets('con las tres del día se va hasta mañana', (tester) async {
      manual.done = 2;
      await pump(tester, manual: manual);
      expect(find.text('3 de 3'), findsOneWidget);
      await tap(tester, button('confirm'));
      expect(find.text('Así se hace aquí'), findsNothing);
      expect(find.text('Con calma'), findsOneWidget);
    });

    testWidgets('decidida en otro equipo: pasa a la que sigue sin error',
        (tester) async {
      await pump(tester, manual: manual);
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
      await pump(tester, manual: manual);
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
      await tester.tap(run('stock:check:2026-W51'));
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
      expect(find.text('Mirar 1 insumo'), findsOneWidget);
      expect(find.text('Piola de freno'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Parche')), parche);
    });

    testWidgets('lo que se acaba se lee con lo que viene', (tester) async {
      service = FakeAgentTodayService(items: [short]);
      await pump(tester);
      final summary =
          find.textContaining('No queda: cámara 27.5', findRichText: true);
      expect(summary, findsOneWidget);
      await tester.tap(run('stock:short:2026-W51'));
      await tester.pumpAndSettle();
      // Abierta no lo dice dos veces.
      expect(summary, findsNothing);
      expect(
          find.text('No queda · vienen 8', findRichText: true), findsOneWidget);
      expect(find.text('Quedan 2', findRichText: true), findsOneWidget);
    });

    testWidgets('en el teléfono tampoco se corta', (tester) async {
      service = FakeAgentTodayService(items: [shelf, short]);
      await pump(tester, width: 360, panel: 360, textScale: 1.3);
      for (final key in ['stock:check:2026-W51', 'stock:short:2026-W51']) {
        await tester.ensureVisible(run(key));
        await tester.tap(run(key));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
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

    testWidgets('en su fila, al abrirla: qué, por qué y cuánto',
        (tester) async {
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
        reason: 'abierta, la lista ya lo dice entero',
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

    testWidgets('son muchas: abierta, la fila las muestra todas',
        (tester) async {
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
      expect(find.text('Salió incompleto'), findsOneWidget);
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
    testWidgets('la semana se abre ahí mismo y se marca lista: $name',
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
      await tester.tap(run('week:2026-12-07'));
      await tester.pumpAndSettle();
      expect(find.text('7 al 13 de diciembre · un feriado'), findsOneWidget);
      expect(find.text('normal \$400.000'), findsOneWidget);
      expect(find.text('+4 en la semana'), findsOneWidget);
      expect(tester.getSemantics(find.text('Cobrado')),
          matchesSemantics(label: 'Cobrado, \$300.000, normal \$400.000'));
      // Se mira y ya: nada que dejar para después.
      expect(find.text('Después'), findsNothing);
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
