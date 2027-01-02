import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/shop_manual_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/desktop_update_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/right_toolbar.dart';

import 'ai_assistant_session_harness.dart';
import 'fake_agent_today_service.dart';
import 'fake_chat_review_service.dart';

/// «Hoy» en la barra derecha real, en el computador y en el teléfono, con su
/// encabezado y su «atrás». Abrir un chat o una página se anota y no se monta.
class AgentTodayBar {
  AgentTodayBar(this.service, {this.providers = const [], this.manual});

  final FakeAgentTodayService service;

  /// Lo que además necesita la ficha que se prueba.
  final List<InheritedProvider<Object?>> providers;

  /// Donde queda lo que se contesta del manual.
  final ShopManualService? manual;

  late AgentTodayController today;
  late RecordingToolbar toolbar;
  late RecordingChats chats;
  late RecordingWorkspaces workspaces;

  /// Lo que se copió al portapapeles.
  final List<String> copied = [];

  static const desktop = Size(1280, 940);
  static const phone = Size(412, 892);

  Future<void> pump(
    WidgetTester tester, {
    Size size = desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    final session = await boundAiSession();
    final appearance = AppearanceService();
    final reviews = ChatReviewController(service: FakeChatReviewService());
    workspaces = RecordingWorkspaces();
    toolbar = RecordingToolbar();
    chats = RecordingChats();
    // «Hoy» despierta al cambiar el minuto, y en una prueba el reloj real no
    // avanza con ella: una que partía en el segundo 57 redibujaba cada tres
    // segundos y nunca se quedaba quieta (2027-01-01, botó la 1.35.0). Se
    // parte en el minuto siguiente; un reloj propio no sirve, porque la lista
    // mide con el real cuánto lleva a la vista lo recién resuelto.
    final second = DateTime.now().second;
    if (second >= 50) {
      await tester
          .runAsync(() => Future<void>.delayed(Duration(seconds: 61 - second)));
    }
    today = AgentTodayController(service: service, manual: manual);
    for (final dispose in [
      today.dispose,
      chats.dispose,
      toolbar.dispose,
      workspaces.dispose,
      reviews.dispose,
      appearance.dispose,
      session.dispose,
    ]) {
      addTearDown(dispose);
    }
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
          ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
          ChangeNotifierProvider<ChatReviewController>.value(value: reviews),
          ChangeNotifierProvider<AgentTodayController>.value(value: today),
          ChangeNotifierProvider<AIAssistantSessionService>.value(
              value: session),
          ChangeNotifierProvider<AppearanceService>.value(value: appearance),
          ChangeNotifierProvider(create: (_) => AIAssistantContextService()),
          ChangeNotifierProvider(create: (_) => NavigationService()),
          ChangeNotifierProvider(create: (_) => DesktopUpdateService()),
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          Provider<MessagingService>(create: (_) => _Messaging()),
          ChangeNotifierProvider<DatabaseService>(
              create: (_) => DatabaseService()),
          ...providers,
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Scaffold(
              body: size.width < 900
                  ? const Stack(
                      fit: StackFit.expand,
                      children: [RightToolbar.compactWorkspace()],
                    )
                  : const Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [Expanded(child: SizedBox()), RightToolbar()],
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    toolbar.openAssistant(tab: AssistantTab.today);
    await unfold(tester);
  }

  /// La barra se abre de una vez: a media animación el encabezado de cualquier
  /// herramienta no cabe en su ancho.
  Future<void> unfold(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// El botón de una fila.
  static Finder run(String key) => find.byKey(ValueKey('agent-today-run-$key'));

  /// El botón grande de la ficha abierta, y el que sigue cuando ya está hecha.
  static final action = find.byKey(const ValueKey('agent-today-sheet-action'));
  static final next = find.byKey(const ValueKey('agent-today-sheet-next'));

  /// «⋯», donde está lo que se hace a veces.
  static final more = find.byKey(const ValueKey('agent-today-sheet-more'));
}

/// Anota qué chat se abre, sin montarlo.
class RecordingToolbar extends RightToolbarService {
  final List<String> chats = [];

  @override
  void openChat(
    String conversationId, {
    bool? supplier,
    bool team = false,
    String? threadRootMessageId,
  }) =>
      chats
          .add(supplier == true ? '$conversationId proveedor' : conversationId);
}

/// Anota qué página se abre.
class RecordingWorkspaces extends WorkspaceManager {
  RecordingWorkspaces() : super(sessionIdentity: 'agent-today-bar');

  final List<String> opened = [];

  @override
  Future<T?> pushActiveWorkspace<T>(String route) async {
    opened.add(route);
    return null;
  }
}

class RecordingChats extends ChatProvider {
  @override
  List<Conversation> get conversations => const [];

  @override
  Future<bool> ensureConversationListed(String conversationId) async => true;
}

class _Messaging extends MessagingService {
  @override
  Future<String?> getSupplierPrimaryContactGreeting(String supplierId) async =>
      'Alex';
}
