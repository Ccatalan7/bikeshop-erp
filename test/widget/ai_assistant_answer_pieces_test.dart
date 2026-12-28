import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/cash_count_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_destination.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_action_cards.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_answer_body.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_answer_pieces.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/assistant_drawing_plot.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/purchases/services/stock_needs_controller.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_cash_ahead_service.dart';
import '../support/fake_stock_needs_service.dart';
import '../support/real_fonts.dart';

/// Lo que el asistente pone dentro de una respuesta: «incluso en el reactivo…
/// te debería responder con CTAs también… puede presentar gráficos
/// interactivos» (dueño, 2026-12-16). Todo nombre y cifra es inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  late RightToolbarService toolbar;
  late _Chats chats;

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 430,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final phone = width < 420;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(phone ? width : 1440, 1400);
    addTearDown(tester.view.reset);
    final rail = toolbar = RightToolbarService();
    chats = _Chats();
    final workspaces = WorkspaceManager(sessionIdentity: 'piezas');
    final today = AgentTodayController(
      service: FakeAgentTodayService(
        // Seis del día y una con calma: más de las que caben.
        items: [
          ...FakeAgentTodayService.defaultItems(),
          for (final name in ['Rita Prueba', 'Saúl Prueba'])
            {
              ...FakeAgentTodayService.defaultItems()[1],
              'key': 'job:$name:reply:0',
              'customer': {'id': name, 'name': name},
            },
        ],
      ),
    );
    addTearDown(() {
      workspaces.dispose();
      today.dispose();
      rail.dispose();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
          ChangeNotifierProvider<AgentTodayController>.value(value: today),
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
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Lo que se lee al montarse y la entrada del gráfico.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  // El de las respuestas anteriores a la 1.0.123, que siguen guardadas.
  Widget chart(Map<String, Object?> body) =>
      AIAssistantAnswerBody(text: '```grafico\n${jsonEncode(body)}\n```');

  final days = chart({
    'titulo': 'Vendido por día',
    'tipo': 'barras',
    'por': 'día',
    'unidad': r'$',
    'etiquetas': ['1 dic', '2 dic', '3 dic', '4 dic'],
    'series': [
      {
        'nombre': '1 dic a 4 dic',
        'valores': [105000, 229000, 0, 94000],
      },
    ],
  });
  final months = chart({
    'titulo': 'Vendido acumulado por día',
    'tipo': 'lineas',
    'por': 'día',
    'unidad': r'$',
    'etiquetas': ['1', '2', '3', '4'],
    'series': [
      {
        'nombre': '1 dic a 2 dic',
        'valores': [10000, 30000, null, null],
      },
      {
        'nombre': '1 nov a 4 nov',
        'valores': [5000, 12000, 18000, 40000],
      },
    ],
  });

  group('el gráfico', () {
    testWidgets('parte en la barra más alta y se recorre', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, days);

      expect(find.text(r'$229.000'), findsOneWidget);
      expect(find.text('2 dic'), findsOneWidget);

      // Con el dedo o el mouse, la barra que está debajo.
      final plot = find.descendant(
        of: find.byType(AssistantPlotView),
        matching: find.byType(GestureDetector),
      );
      await tester.tapAt(tester.getTopLeft(plot) + const Offset(12, 80));
      await tester.pump();
      expect(find.text(r'$105.000'), findsOneWidget);

      // Con las flechas, la del lado; un día sin ventas se lee igual.
      final focus = Focus.of(tester.element(plot));
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.text(r'$0'), findsOneWidget);
      expect(find.text('3 dic'), findsOneWidget);

      // Y en voz alta.
      final node =
          tester.getSemantics(find.bySemanticsLabel('Vendido por día').last);
      expect(node.value, r'3 dic: $0');
      expect(node.increasedValue, r'4 dic: $94.000');
      semantics.dispose();
    });

    testWidgets('dos períodos parten donde los dos tienen dato',
        (tester) async {
      await pump(tester, months);
      expect(find.text('Día 2'), findsOneWidget);
      expect(find.text(r'$30.000'), findsOneWidget);
      expect(find.text(r'$12.000'), findsOneWidget);
      // Los nombres dicen cuál es cuál: no depende del color.
      expect(find.text('1 dic a 2 dic'), findsOneWidget);
      expect(find.text('1 nov a 4 nov'), findsOneWidget);
    });

    testWidgets('en el teléfono, con letra grande y en oscuro no se corta',
        (tester) async {
      await pump(
        tester,
        Column(
          children: [days, months],
        ),
        width: 340,
        brightness: Brightness.dark,
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('el mensaje queda escrito en su chat y no se envía',
      (tester) async {
    await pump(
      tester,
      const AIAssistantAnswerBody(
        text: 'Listo.\n\n```mensaje\n{"para":"Ana Prueba",'
            '"conversacion":"conv-1","texto":"Buenas tardes, Ana."}\n```',
      ),
    );
    expect(find.text('Para Ana Prueba'), findsOneWidget);
    expect(find.text('Borrador'), findsOneWidget);
    expect(find.text('Buenas tardes, Ana.'), findsOneWidget);

    await tester.tap(find.text('Revisar y enviar'));
    await tester.pump();
    final draft = chats.getConversationDraft('conv-1')!;
    expect((draft.body, draft.title),
        ('Buenas tardes, Ana.', 'Mensaje para Ana Prueba'));
    expect(
      toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
      'conv-1',
    );
    expect(chats.sent, isEmpty);
  });

  testWidgets('el pedido se ajusta y se marca sin salir del chat',
      (tester) async {
    final service = FakeStockNeedsService();
    final controller = StockNeedsController(service: service);
    addTearDown(controller.dispose);
    await pump(tester, AIAssistantOrderPiece(controller: controller));

    expect(find.text('Falta pedir'), findsOneWidget);
    expect(find.text('Distribuidora Norte'), findsOneWidget);
    final north = find.byKey(const ValueKey('ai-stock-order-norte'));
    await tester.tap(
      find.descendant(of: north, matching: find.byIcon(Icons.add)).first,
    );
    await tester.pump();
    expect(
        find.descendant(of: north, matching: find.text('9')), findsOneWidget);

    await tester.tap(
      find.descendant(of: north, matching: find.text('Ya lo pedí')),
    );
    await tester.pump();
    expect(service.commands.single, startsWith('ask norte'));
    expect(service.commands.single, contains('×9'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('si alcanza, con las barras de Disponible', (tester) async {
    final service = FakeCashAheadService();
    final piece = AIAssistantFundsPiece(amount: 50000, service: service);
    await pump(tester, piece);
    await tester.pumpAndSettle();

    expect(find.text('Para comprar a la semana'), findsOneWidget);
    expect(find.text(r'$41.000'), findsOneWidget);
    expect(find.text('Una compra de'), findsOneWidget);
    expect(find.text(r'$50.000'), findsOneWidget);
    expect(find.textContaining(r'$32.000 a la semana desde el lunes'),
        findsOneWidget);
    expect(find.text(r'Con la compra de $50.000 y $32.000 por semana'),
        findsOneWidget);

    // Una barra dice de qué sale, y se cierra al tocarla de nuevo.
    final week = find.byKey(const ValueKey('ahead-week-20 dic'));
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(find.text('Al empezar'), findsOneWidget);
    expect(find.text('Compras'), findsOneWidget);
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(find.text('Al empezar'), findsNothing);
    expect(find.text('Ver todo en Disponible'), findsOneWidget);

    // Lo que se anota en otra parte se ve aquí.
    service.raw = cashAheadRaw()..['budget'] = 38000;
    CashCountService.changes.value++;
    await tester.pumpAndSettle();
    expect(find.text(r'$38.000'), findsOneWidget);
  });

  testWidgets('sin una compra dice cuánto queda, y si no carga se reintenta',
      (tester) async {
    final service = FakeCashAheadService()..loadFailure = Exception('sin red');
    await pump(tester, AIAssistantFundsPiece(service: service));
    await tester.pumpAndSettle();
    expect(find.text('Disponible no cargó'), findsOneWidget);

    service.loadFailure = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Para comprar a la semana'), findsOneWidget);
    expect(find.text('Una compra de'), findsNothing);
    expect(find.text(r'Comprando $41.000 por semana'), findsOneWidget);

    service.raw = cashAheadRaw()
      ..['budget'] = 0
      ..['short'] = 60000;
    CashCountService.changes.value++;
    await tester.pumpAndSettle();
    expect(find.text('Falta, sin comprar nada'), findsOneWidget);
    expect(find.text(r'$60.000'), findsOneWidget);
  });

  testWidgets('lo disponible cabe en el teléfono, con letra grande y en oscuro',
      (tester) async {
    for (final (width, scale) in [(360.0, 1.0), (360.0, 1.6), (430.0, 1.0)]) {
      await pump(
        tester,
        AIAssistantFundsPiece(
          key: ValueKey('$width-$scale'),
          amount: 300000,
          service: FakeCashAheadService(),
        ),
        width: width,
        textScale: scale,
        brightness: Brightness.dark,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width × $scale');
      expect(find.textContaining('No alcanza'), findsOneWidget);
    }
  });

  testWidgets('bajo una respuesta anterior, lo vivo queda en un renglón',
      (tester) async {
    await pump(
      tester,
      const AIAssistantAnswerBody(text: 'Primero esto.\n\n```hoy\n```'),
    );
    expect(find.text('Hoy'), findsNothing);
    expect(find.textContaining('Agregar'), findsWidgets);

    await pump(
      tester,
      const AIAssistantAnswerBody(
        text: 'Primero esto.\n\n```hoy\n```',
        latest: false,
      ),
    );
    expect(find.textContaining('Agregar'), findsNothing);
    await tester.tap(find.text('Hoy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Agregar'), findsWidgets);

    // Lo que no cabe está en su pestaña.
    final all = find.text('Ver las 6 de hoy');
    await tester.ensureVisible(all);
    await tester.tap(all);
    await tester.pump();
    expect(toolbar.assistantTab, AssistantTab.today);
  });

  testWidgets('un trabajo lleva el botón de su paso; uno cerrado, la flecha',
      (tester) async {
    const open = '11111111-1111-4111-8111-111111111111';
    const closed = '11111111-1111-4111-8111-111111111112';
    JobNextStepService.shared.debugApply(
      JobNextStepsRead.fromMap({
        'mode': 'on',
        'jobs': [
          {
            'job_id': open,
            'steps': [
              {'code': 'send_quote'},
            ],
          },
        ],
      })!,
    );
    AIAssistantActionCard job(String number, String id) =>
        AIAssistantActionCard(
          kind: 'job',
          title: number,
          destination: AIAssistantDestination.workshopJobs,
          entityRef: AIAssistantEntityRef.verified(
            kind: AIAssistantEntityKind.workshopJob,
            id: id,
          ),
        );
    final tapped = <String>[];
    Widget cards({required bool latest}) => AIAssistantActionCards(
          cards: [job('PG-00901', open), job('PG-00902', closed)],
          latest: latest,
          onCard: (card) => tapped.add(card.title),
          canResolveApproval: (_) => false,
          approvalInFlightId: null,
          approvalDecisionInFlight: null,
          approvalErrorFor: (_) => null,
          onApproval: (_, __) async {},
          onOption: (_, __) {},
          onOptionPreview: (_, __) async => null,
        );
    await pump(tester, cards(latest: true));
    expect(
      find.bySemanticsLabel('Enviar presupuesto: PG-00901'),
      findsOneWidget,
    );
    // El botón cabe en la columna de «Hoy»; de qué es, lo dice la fila.
    expect(find.text('Enviar'), findsOneWidget);
    expect(find.text('presupuesto por enviar'), findsOneWidget);
    expect(tester.getSize(find.byType(AIRowButton)).width,
        AIRowButton.columnWidth);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await tester.tap(find.text('PG-00902'));
    expect(tapped, ['PG-00902']);

    // Un paso de hace tres preguntas ya no es el que sigue.
    await pump(tester, cards(latest: false));
    expect(find.text('Enviar'), findsNothing);
    expect(find.text('presupuesto por enviar'), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
  });

  testWidgets('lo que espera un sí va antes que los registros', (tester) async {
    await pump(
      tester,
      AIAssistantActionCards(
        cards: [
          const AIAssistantActionCard(
            kind: 'customer',
            title: 'Ana Prueba',
            destination: AIAssistantDestination.customers,
          ),
          AIAssistantActionCard(
            kind: 'task_preview',
            title: 'Revisar los frenos',
            destination: AIAssistantDestination.tasks,
            approvalRef: AIAssistantApprovalRef(
              id: 'a-1',
              action: AIAssistantApprovalAction.createTask,
              state: AIAssistantApprovalState.pending,
              expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
            ),
          ),
        ],
        latest: true,
        onCard: (_) {},
        canResolveApproval: (_) => true,
        approvalInFlightId: null,
        approvalDecisionInFlight: null,
        approvalErrorFor: (_) => null,
        onApproval: (_, __) async {},
        onOption: (_, __) {},
        onOptionPreview: (_, __) async => null,
      ),
    );
    expect(
      tester.getTopLeft(find.text('Crear tarea')).dy,
      lessThan(tester.getTopLeft(find.text('Ana Prueba')).dy),
    );
  });

  testWidgets('las plantillas se eligen sólo bajo la última respuesta',
      (tester) async {
    final sent = <String>[];
    Widget contact({required bool latest}) => AIAssistantActionCards(
          cards: [
            AIAssistantActionCard(
              kind: 'customer_contact',
              title: 'Ana Prueba',
              subtitle: 'Sólo con plantilla',
              destination: AIAssistantDestination.conversations,
              optionKind: 'whatsapp_template',
              options: const [
                AIAssistantCardOption(id: 'lista', label: 'Lista para retiro'),
              ],
              entityRef: AIAssistantEntityRef.verified(
                kind: AIAssistantEntityKind.customer,
                id: '22222222-2222-4222-8222-222222222222',
              ),
            ),
          ],
          latest: latest,
          onCard: (_) {},
          canResolveApproval: (_) => false,
          approvalInFlightId: null,
          approvalDecisionInFlight: null,
          approvalErrorFor: (_) => null,
          onApproval: (_, __) async {},
          onOption: (_, option) => sent.add(option.id),
          onOptionPreview: (_, __) async => 'Ana, su bicicleta está lista.',
        );
    await pump(tester, contact(latest: true));
    // Elegirla no la envía: la muestra como le va a llegar.
    await tester.tap(find.text('Lista para retiro'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ana, su bicicleta está lista.'), findsWidgets);
    expect(sent, isEmpty);
    await tester.tap(find.text('Enviar'));
    await tester.pumpAndSettle();
    expect(sent, ['lista']);

    await pump(tester, contact(latest: false));
    expect(find.text('Lista para retiro'), findsNothing);
    expect(
      find.bySemanticsLabel('Abrir el chat: Ana Prueba'),
      findsOneWidget,
    );
  });

  test('la tarjeta de contacto abre el chat del cliente', () {
    AIAssistantActionCard card(AIAssistantEntityKind kind) =>
        AIAssistantActionCard(
          kind: 'customer_contact',
          title: 'Ana Prueba',
          destination: AIAssistantDestination.conversations,
          entityRef: AIAssistantEntityRef.verified(
            kind: kind,
            id: '22222222-2222-4222-8222-222222222222',
          ),
        );
    final contact = card(AIAssistantEntityKind.customer);
    expect(
        (contact.opensCustomerChat, contact.ctaLabel), (true, 'Abrir el chat'));
    expect(card(AIAssistantEntityKind.conversation).opensCustomerChat, isFalse);
  });

  group('la conversación', () {
    late _Engine engine;
    late AIAssistantSessionService session;

    Future<void> mount(WidgetTester tester) async {
      await tester.pumpWidget(
        MultiProvider(
          key: UniqueKey(),
          providers: [
            ChangeNotifierProvider<AIAssistantSessionService>.value(
                value: session),
            ChangeNotifierProvider<AIAssistantContextService>(
                create: (_) => AIAssistantContextService()),
            ChangeNotifierProvider<WorkspaceManager>(
                create: (_) => WorkspaceManager(sessionIdentity: 'hilo')),
            ChangeNotifierProvider<RightToolbarService>(
                create: (_) => RightToolbarService()),
          ],
          child: MaterialApp(
            theme: AppTheme.resolve(
              preset: AppearancePresets.vinabike,
              brightness: Brightness.light,
            ),
            home: const Scaffold(
              body: SizedBox(
                width: 430,
                child: AIChatPanel(
                  jobs: [],
                  turnServicesOverride: AIAssistantTurnServices(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> open(
      WidgetTester tester,
      List<String> answers, {
      String role = 'owner',
      double height = 900,
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(1440, height);
      addTearDown(tester.view.reset);
      engine = _Engine(answers);
      session = await boundAiSession(
        engineFactory: () => engine,
        role: role,
        permissions: const {},
      );
      addTearDown(session.dispose);
      await mount(tester);
    }

    Future<void> ask(WidgetTester tester, String question) async {
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-assistant-message-input')),
        question,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('ai-assistant-send-message')),
      );
      await tester.pumpAndSettle();
    }

    Finder option(String label) =>
        find.byKey(ValueKey<String>('ai-answer-option-$label'));

    testWidgets('parte con lo que se puede tocar, según lo que cada uno ve',
        (tester) async {
      await open(tester, const ['Primero, responderle a Ana.']);
      expect(option('Cómo va el mes'), findsOneWidget);
      await tester.tap(option('Qué hago hoy'));
      await tester.pumpAndSettle();
      expect(engine.asked, ['Qué hago hoy']);
      expect(option('Cómo va el mes'), findsNothing);

      // Quien repara no ve las ventas: no se le ofrecen.
      await open(tester, const [], role: 'mechanic');
      expect(option('Cómo va el mes'), findsNothing);
      expect(option('Qué sigue en el taller'), findsOneWidget);
    });

    testWidgets('lo que se toca en un dibujo queda empezado, sin enviarse',
        (tester) async {
      String whatIf(String id, String name) => '```simulador\n${jsonEncode({
                'titulo': name,
                'controles': [
                  {
                    'id': id,
                    'nombre': name,
                    'valor': 10,
                    'min': 0,
                    'max': 30,
                    'paso': 1,
                    'unidad': 'percent',
                  },
                ],
                'resultados': [
                  {
                    'nombre': 'Quedaría',
                    'formula': '1000*$id',
                    'unidad': 'clp',
                  },
                ],
              })}\n```';
      await open(
        tester,
        ['${whatIf('alza', 'Alza')}\n\nO bien:\n\n${whatIf('baja', 'Baja')}'],
      );
      await ask(tester, '¿y si subo los precios?');
      TextEditingController input() => tester
          .widget<TextField>(find.descendant(
            of: find.byKey(const ValueKey('ai-assistant-message-input')),
            matching: find.byType(TextField),
            matchRoot: true,
          ))
          .controller!;
      final about = find.text('Preguntar por esto');
      await tester.ensureVisible(about.first);
      await tester.tap(about.first);
      await tester.pump();
      expect(input().text, r'Alza 10 % ($10.000): ');
      expect(engine.asked, hasLength(1));

      // Lo ya escrito se queda; otro dibujo cambia el tema, no lo suma.
      input().text = '${input().text}¿aguanta?';
      await tester.ensureVisible(about.last);
      await tester.tap(about.last);
      await tester.pump();
      expect(input().text, r'Baja 10 % ($10.000): ¿aguanta?');
      expect(input().selection.baseOffset, input().text.length);
    });

    testWidgets('una opción se manda como pregunta y sólo vale bajo la última',
        (tester) async {
      await open(tester, const [
        'Van a la par.\n\n```opciones\nPor cliente\nCuánto se cobró\n```',
        'Ana Prueba compró más.',
      ]);
      await ask(tester, '¿cómo vamos?');

      expect(find.textContaining('```'), findsNothing);
      await tester.ensureVisible(option('Por cliente'));
      await tester.tap(option('Por cliente'));
      await tester.pumpAndSettle();

      expect(engine.asked, ['¿cómo vamos?', 'Por cliente']);
      expect(find.textContaining('Ana Prueba compró más.'), findsOneWidget);
      expect(option('Por cliente'), findsNothing);
      expect(option('Cuánto se cobró'), findsNothing);
    });

    // A más de un alto: con 852 la búsqueda de la pregunta y el acomodo de la
    // lista se deshacían entre sí y no quedaba a la vista (2026-12-22).
    for (final height in <double>[640, 852, 900, 948]) {
      testWidgets('una respuesta larga se lee desde la pregunta (alto $height)',
          (tester) async {
        final long =
            [for (var at = 1; at <= 60; at += 1) '- Línea $at'].join('\n');
        await open(tester, ['Corta.', long, long], height: height);
        double gap(int turn) =>
            tester
                .getTopLeft(find.byKey(ValueKey('ai-chat-user-turn-$turn')))
                .dy -
            tester.getTopLeft(find.byType(ListView)).dy;

        // Cabe entera: no se mueve.
        await ask(tester, 'una corta');
        expect(gap(1), greaterThan(5));

        await ask(tester, 'una larga');
        expect(gap(3), closeTo(0, 1));
        expect(find.text('Línea 1'), findsOneWidget);

        // Quien baja a leer se queda donde estaba, y la siguiente pregunta
        // vuelve a quedar arriba.
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ai-chat-user-turn-3')).hitTestable(),
          findsNothing,
        );
        await ask(tester, 'otra larga');
        expect(gap(5), closeTo(0, 1));

        // Y al volver a abrir el panel sigue ahí, no en el comienzo del hilo.
        await mount(tester);
        await tester.pumpAndSettle();
        expect(gap(5), closeTo(0, 1));
      });
    }
  });
}

class _Chats extends ChatProvider {
  final sent = <String>[];

  @override
  Future<void> sendMessage(
    String content, {
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? conversationId,
    String? threadRootMessageId,
  }) async =>
      sent.add(content);
}

/// Contesta lo que la prueba le da, en orden, y anota lo que se le preguntó.
class _Engine extends AIAssistantService {
  _Engine(this.answers);

  final List<String> answers;
  final asked = <String>[];

  @override
  Future<AIAssistantResponse> sendMessage(
    String message, {
    List<MechanicJob>? jobs,
    CustomerService? customerService,
    InventoryService? inventoryService,
    BikeshopService? bikeshopService,
    bool jobsAreCurrentView = false,
    String? jobSummaryScopeLabel,
    PurchaseService? purchaseService,
    SalesService? salesService,
    bool allowJobCacheFallback = true,
    bool visibleJobsSourceUnavailable = false,
    TaskService? taskService,
    required AIAssistantTurnAuthority authority,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async {
    asked.add(message);
    return AIAssistantResponse(text: answers[asked.length - 1]);
  }
}
