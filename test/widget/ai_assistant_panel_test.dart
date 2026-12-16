import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_model_picker.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_review_view.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/utils/conversation_activity.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/desktop_update_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/return_navigation.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/compact_messages_host.dart';
import 'package:vinabike_erp/shared/widgets/right_toolbar.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_chat_review_service.dart';
import '../support/real_fonts.dart';

/// «claude en los chats debería estar disponible como un tab del asistente de
/// IA de right toolbar» (dueño, 2026-12-10). Se prueba con la barra derecha
/// real, en el escritorio y en el teléfono.
class _Chats extends ChatProvider {
  static Conversation _chat(String number) => Conversation(
        id: 'conv-$number',
        type: 'support',
        channel: 'whatsapp',
        counterpartyType: 'customer',
        title: 'Camila Rojas',
        status: 'active',
        updatedAt: DateTime(2026, 12, 2, 16, 16),
        participantIds: const [],
      );

  final _list = [for (final number in _numbers) _chat(number)];
  static const _numbers = ['TR-0101', 'TR-0102', 'TR-0099', 'TR-0098'];

  @override
  List<Conversation> get conversations => List.unmodifiable(_list);

  @override
  String getChatTitle(Conversation conversation) => conversation.title ?? '';

  @override
  List<Message> messagesForConversation(String id) => [
        Message(
          id: 'm-1',
          conversationId: id,
          content: 'dale, hágale nomás',
          type: 'text',
          metadata: const {'message_direction': 'inbound'},
          createdAt: DateTime(2026, 12, 2, 16, 16),
        ),
      ];

  @override
  Future<bool> ensureConversationListed(String conversationId) async =>
      _list.any((chat) => chat.id == conversationId);

  // Sin servidor: abrir o soltar un hilo no se suscribe a nada.
  @override
  void setActiveConversation(String conversationId) {}

  @override
  void clearActiveConversation({
    String? conversationId,
    bool notify = true,
  }) {}

  @override
  void updateConversationView({
    required Object owner,
    required String conversationId,
    required bool visible,
  }) {}
}

class _Customers extends CustomerService {
  _Customers() : super(DatabaseService(), TenantService());

  @override
  Future<List<Customer>> getCustomersForList({
    bool forceRefresh = false,
  }) async =>
      [];
}

void main() {
  setUpAll(() async {
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(url: 'http://127.0.0.1:54321', anonKey: 'k');
  });

  late FakeChatReviewService service;
  late ChatReviewController reviews;
  late RightToolbarService toolbar;
  late WorkspaceManager workspaces;
  late GoRouter router;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'right_toolbar_blur_enabled': false,
      ConversationActivity.activeOnlyPreferenceKey: false,
    });
    ConversationActivity.showOnlyActiveChats.value = false;
    CompactMessagesHost.resetForTest();
    service = FakeChatReviewService();
  });

  String location() => router.routerDelegate.currentConfiguration.uri.path;

  /// El armazón de la app en chico: los espacios de trabajo con su navegador
  /// propio y la barra derecha por fuera.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = await boundAiSession();
    final appearance = AppearanceService();
    toolbar = RightToolbarService();
    workspaces = WorkspaceManager(sessionIdentity: 'panel-test');
    reviews = ChatReviewController(service: service);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('inicio')),
        ),
        GoRoute(
          path: '/chat',
          builder: (_, __) => const Scaffold(body: Text('módulo de chats')),
        ),
        GoRoute(
          path: '/taller/claude',
          builder: (_, __) => const Scaffold(body: ChatReviewView()),
        ),
        GoRoute(
          path: '/taller/pegas/:id',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  ReturnNavigation.close(context, fallbackRoute: '/'),
              child: Text('cerrar ${state.pathParameters['id']}'),
            ),
          ),
        ),
      ],
    );
    workspaces.activeWorkspace!.router = router;
    workspaces
      ..openOutsideWorkspace = toolbar.openChatLink
      ..uncoverWorkspace = () => RightToolbar.uncoverWorkspace(
            tester.element(find.byType(RightToolbar, skipOffstage: false)),
          );
    for (final dispose in [
      router.dispose,
      reviews.dispose,
      workspaces.dispose,
      toolbar.dispose,
      appearance.dispose,
      session.dispose,
    ]) {
      addTearDown(dispose);
    }

    final workspace = Router<Object>.withConfig(config: router);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
          ChangeNotifierProvider<ChatReviewController>.value(value: reviews),
          ChangeNotifierProvider(
            create: (_) =>
                AgentTodayController(service: FakeAgentTodayService()),
          ),
          ChangeNotifierProvider<AIAssistantSessionService>.value(
            value: session,
          ),
          ChangeNotifierProvider<AppearanceService>.value(value: appearance),
          ChangeNotifierProvider(create: (_) => AIAssistantContextService()),
          ChangeNotifierProvider(create: (_) => NavigationService()),
          ChangeNotifierProvider(create: (_) => DesktopUpdateService()),
          ChangeNotifierProvider<ChatProvider>(create: (_) => _Chats()),
          ChangeNotifierProvider<CustomerService>(create: (_) => _Customers()),
          Provider<Workspace>.value(value: workspaces.activeWorkspace!),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: Scaffold(
            body: size.width >= 900
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: workspace),
                      const RightToolbar(),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      workspace,
                      const RightToolbar.compactWorkspace(),
                    ],
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tab(AssistantTab value) => find.byKey(Key('vb-view-tab-$value'));
  Finder filter(ChatReviewFilter value) =>
      find.byKey(Key('vb-view-tab-$value'));
  Finder row(String id) => find.byKey(ValueKey('chat-review-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  final message = find.byKey(const ValueKey('ai-assistant-message-input'));

  /// La barra se abre de una vez: a media animación el encabezado de
  /// cualquier herramienta no cabe en su ancho.
  Future<void> unfold(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  Future<void> openAssistant(WidgetTester tester) async {
    toolbar.openTool(ToolbarTool.aiAssistant);
    await unfold(tester);
  }

  Future<void> openConversation(WidgetTester tester) async {
    await openAssistant(tester);
    await tester.tap(tab(AssistantTab.conversation));
    await tester.pumpAndSettle();
  }

  Future<void> openChats(WidgetTester tester) async {
    await openAssistant(tester);
    await tester.tap(tab(AssistantTab.chats));
    await tester.pumpAndSettle();
  }

  /// Deja [target] a la vista dentro de la lista del panel.
  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      120,
      scrollable: find
          .descendant(
            of: find.byType(ChatReviewView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('es una pestaña del Asistente IA, con lo que falta por revisar',
      (tester) async {
    await pump(tester);
    expect(service.loads, 0, reason: 'con la barra cerrada no se lee nada');

    // Abre en lo que hay que hacer hoy; la conversación queda al lado.
    await openAssistant(tester);
    expect(find.byType(AgentTodayView), findsOneWidget);
    expect(find.byType(AIChatPanel), findsNothing);
    expect(find.byType(AIAssistantModelPicker), findsNothing);
    expect(
      find.descendant(of: tab(AssistantTab.today), matching: find.text('Hoy')),
      findsOneWidget,
    );

    await tester.tap(tab(AssistantTab.conversation));
    await tester.pumpAndSettle();
    expect(find.byType(AgentTodayView), findsNothing);
    expect(find.byType(AIChatPanel), findsOneWidget);
    expect(find.byType(AIAssistantModelPicker), findsOneWidget);
    expect(find.byType(ChatReviewView), findsNothing);
    expect(
      find.descendant(
          of: tab(AssistantTab.conversation), matching: find.text('Asistente')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: tab(AssistantTab.chats),
          matching: find.text('Claude en los chats')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tab(AssistantTab.chats), matching: find.text('1')),
      findsOneWidget,
      reason: 'una acción por revisar',
    );

    await tester.tap(tab(AssistantTab.chats));
    await tester.pumpAndSettle();
    expect(find.byType(ChatReviewView), findsOneWidget);
    expect(find.byType(AIChatPanel), findsNothing);
    expect(find.byType(AIAssistantModelPicker), findsNothing,
        reason: 'el modelo del asistente no cambia nada aquí');
    for (final label in ['Actúa solo', 'Sólo propone', 'Apagado']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Revisando'), findsOneWidget);
    for (final value in ChatReviewFilter.values) {
      expect(filter(value), findsOneWidget, reason: value.label);
    }
    expect(inRow('yes', 'Ver en el chat'), findsOneWidget);
    expect(inRow('yes', 'Deshacer'), findsOneWidget);
    expect(location(), '/', reason: 'nada se mueve detrás');
    expect(tester.takeException(), isNull);

    // La barra se cierra y se abre: sigue en la pestaña.
    toolbar.close();
    await tester.pumpAndSettle();
    toolbar.toggleTool(ToolbarTool.aiAssistant);
    await unfold(tester);
    expect(find.byType(ChatReviewView), findsOneWidget);
  });

  testWidgets('cambiar de pestaña no borra lo que se estaba escribiendo',
      (tester) async {
    await pump(tester);
    await openConversation(tester);
    await tester.enterText(message, 'cuánto vendimos');

    await tester.tap(tab(AssistantTab.chats));
    await tester.pumpAndSettle();
    await tester.tap(tab(AssistantTab.conversation));
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(message).controller!.text, 'cuánto vendimos');
  });

  testWidgets('preguntarle algo al asistente abre la conversación',
      (tester) async {
    await pump(tester);
    await openChats(tester);
    toolbar.close();
    await tester.pumpAndSettle();

    toolbar.openAssistant();
    await unfold(tester);
    expect(find.byType(AIChatPanel), findsOneWidget);
    expect(find.byType(ChatReviewView), findsNothing);
  });

  testWidgets('aplicar, descartar y deshacer van por su servicio de siempre',
      (tester) async {
    await pump(tester);
    await openChats(tester);

    await reveal(tester, inRow('doubt', 'Aplicar'));
    await tester.tap(inRow('doubt', 'Aplicar'));
    await tester.pumpAndSettle();
    expect(service.commands, ['apply:doubt']);
    expect(inRow('doubt', 'Registrada'), findsOneWidget);
    expect(
      find.descendant(of: tab(AssistantTab.chats), matching: find.text('1')),
      findsNothing,
      reason: 'ya no queda nada por revisar',
    );

    await tester.tap(inRow('doubt', 'Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands, ['apply:doubt', 'undo:doubt']);
    expect(row('doubt'), findsNothing);
  });

  testWidgets('la pestaña y la página son la misma lista', (tester) async {
    await pump(tester);
    router.push('/taller/claude');
    await tester.pumpAndSettle();
    await openChats(tester);
    expect(find.byType(ChatReviewView), findsNWidgets(2));
    expect(service.loads, 1, reason: 'una sola lectura para las dos');

    await tester.tap(filter(ChatReviewFilter.review).last);
    await tester.pumpAndSettle();
    expect(row('doubt'), findsNWidgets(2));
    await tester.tap(inRow('doubt', 'Aplicar').last);
    await tester.pumpAndSettle();
    expect(service.commands, ['apply:doubt']);
    expect(row('doubt'), findsOneWidget,
        reason: 'salió de «Por revisar» en la barra');
    expect(inRow('doubt', 'Registrada'), findsOneWidget,
        reason: 'y la página ya la muestra registrada');
  });

  testWidgets(
      '«Ver en el chat» abre el chat en la barra y la flecha vuelve a la fila',
      (tester) async {
    await pump(tester, size: const Size(1440, 520));
    await openChats(tester);
    await reveal(tester, inRow('doubt', 'Aplicar'));
    final list = find
        .descendant(
          of: find.byType(ChatReviewView),
          matching: find.byType(Scrollable),
        )
        .first;
    final place = tester.state<ScrollableState>(list).position.pixels;
    expect(place, greaterThan(0));

    await tester.tap(inRow('doubt', 'Ver en el chat'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(find.byType(ChatWindow), findsOneWidget);
    expect(find.text('módulo de chats'), findsNothing);
    expect(find.text('inicio'), findsOneWidget,
        reason: 'la página no se mueve');

    await tester.tap(find.byTooltip('Volver a Asistente IA'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.aiAssistant);
    expect(inRow('doubt', 'Aplicar'), findsOneWidget);
    expect(
      tester.state<ScrollableState>(list).position.pixels,
      closeTo(place, 1),
      reason: 'a la misma altura',
    );

    // Y con el filtro que estaba puesto.
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(filter(ChatReviewFilter.tasks));
    await tester.pumpAndSettle();
    await tester.tap(inRow('extra', 'Ver en el chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Volver a Asistente IA'));
    await tester.pumpAndSettle();
    expect(row('extra'), findsOneWidget);
    expect(row('yes'), findsNothing, reason: 'sigue en «Tareas»');
  });

  testWidgets('desde la barra, un trabajo se abre al lado', (tester) async {
    await pump(tester);
    await openChats(tester);
    // En escritorio la barra no tapa la página: sigue abierta.
    await tester.tap(inRow('extra', 'Agregar al trabajo'));
    await tester.pumpAndSettle();
    expect(find.text('cerrar job-TR-0102'), findsOneWidget);
    expect(find.byType(ChatReviewView), findsOneWidget);

    final before = service.loads;
    await tester.tap(find.text('cerrar job-TR-0102'));
    await tester.pumpAndSettle();
    expect(location(), '/');
    expect(service.loads, before + 1,
        reason: 'al volver se lee lo que cambió en el trabajo');
  });

  group('en el teléfono', () {
    const phone = Size(390, 844);

    testWidgets('el chat se abre y «atrás» vuelve a la pestaña',
        (tester) async {
      await pump(tester, size: phone);
      await openChats(tester);
      await tester.tap(inRow('yes', 'Ver en el chat'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatWindow), findsOneWidget);
      expect(find.byType(CompactMessagesSurface), findsOneWidget);
      expect(location(), '/');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CompactMessagesSurface), findsNothing,
          reason: 'no queda la bandeja encima');
      expect(toolbar.activeTool, ToolbarTool.aiAssistant);
      expect(row('yes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el trabajo se ve entero y al cerrarlo vuelve la pestaña',
        (tester) async {
      await pump(tester, size: phone);
      await openChats(tester);
      await reveal(tester, inRow('extra', 'Agregar al trabajo'));
      await tester.tap(inRow('extra', 'Agregar al trabajo'));
      await tester.pumpAndSettle();
      expect(toolbar.activeTool, isNull, reason: 'la barra tapaba el trabajo');
      expect(find.text('cerrar job-TR-0102'), findsOneWidget);

      await tester.tap(find.text('cerrar job-TR-0102'));
      await tester.pumpAndSettle();
      expect(location(), '/');
      expect(toolbar.activeTool, ToolbarTool.aiAssistant);
      expect(row('extra'), findsOneWidget);
    });

    testWidgets('lo que se abre desde un chat se ve, y al cerrarlo vuelve',
        (tester) async {
      await pump(tester, size: phone);
      await openChats(tester);
      await tester.tap(inRow('yes', 'Ver en el chat'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatWindow), findsOneWidget);

      unawaited(workspaces.pushActiveWorkspace<void>('/taller/pegas/x'));
      await tester.pumpAndSettle();
      expect(find.byType(CompactMessagesSurface), findsNothing,
          reason: 'la pantalla de mensajes tapaba el trabajo');
      expect(find.text('cerrar x'), findsOneWidget);

      await tester.tap(find.text('cerrar x'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatWindow), findsOneWidget, reason: 'el mismo chat');
      expect(tester.takeException(), isNull);
    });

    testWidgets('un aviso se ve aunque haya una herramienta abierta',
        (tester) async {
      await pump(tester, size: phone);
      for (final open in <VoidCallback>[
        () => toolbar.openTool(ToolbarTool.calculator),
        () => toolbar.openChat('conv-TR-0101'),
      ]) {
        open();
        await tester.pumpAndSettle();
        workspaces.navigateActiveWorkspace('/taller/pegas/aviso');
        await tester.pumpAndSettle();
        expect(toolbar.activeTool, isNull);
        expect(find.byType(CompactMessagesSurface), findsNothing);
        expect(find.text('cerrar aviso'), findsOneWidget);
        router.go('/');
        await tester.pumpAndSettle();
      }
    });

    testWidgets('si en el trabajo abrieron otra cosa, no se la tapa',
        (tester) async {
      await pump(tester, size: phone);
      await openChats(tester);
      await reveal(tester, inRow('extra', 'Agregar al trabajo'));
      await tester.tap(inRow('extra', 'Agregar al trabajo'));
      await tester.pumpAndSettle();
      toolbar.openTool(ToolbarTool.calculator);
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(toolbar.activeTool, ToolbarTool.calculator);
    });

    testWidgets('se toca con el dedo', (tester) async {
      await pump(tester, size: phone);
      await openChats(tester);
      for (final target in [
        tab(AssistantTab.conversation),
        tab(AssistantTab.chats),
        for (final value in ChatReviewFilter.values) filter(value),
      ]) {
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
      final quote = find.ancestor(
        of: inRow('yes', 'Ver en el chat'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(quote.first).height, greaterThanOrEqualTo(48));
      final title = find.ancestor(
        of: inRow('yes', r'Aprobación del presupuesto · $140.000'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(title.first).height, greaterThanOrEqualTo(44));
    });
  });

  testWidgets('cerrada la barra, deja de leer', (tester) async {
    await pump(tester);
    await openChats(tester);
    final open = service.loads;
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    await tester.pumpAndSettle();
    expect(service.loads, open + 1, reason: 'abierta se pone al día sola');

    toolbar.close();
    await tester.pumpAndSettle();
    final closed = service.loads;
    await tester.pump(const Duration(minutes: 10));
    expect(service.loads, closed);
  });

  testWidgets('cabe en la barra más angosta, en claro y en oscuro',
      (tester) async {
    for (final width in const [320.0, 380.0, 900.0]) {
      for (final brightness in Brightness.values) {
        SharedPreferences.setMockInitialValues({
          'right_toolbar_blur_enabled': false,
          'right_toolbar_width': width,
        });
        service = FakeChatReviewService(chatsCostUsd: 3.53);
        await pump(tester, brightness: brightness);
        await openChats(tester);
        expect(tester.takeException(), isNull, reason: '$width $brightness');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }
  });
}
