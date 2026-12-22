import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_usage_repository.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_header_actions.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_panel.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_chat_review_service.dart';
import '../support/frame_capture.dart';

const _runId = '22222222-2222-4222-8222-222222222222';

/// Answers with a run id and knows which model each picker option uses, like
/// the gateway runtime.
class _GatewayLikeEngine extends AIAssistantService
    implements AIAssistantModelCatalog {
  final choices = <AIAssistantModelChoice>[];

  @override
  Future<List<AIAssistantModelOption>> modelOptions() async =>
      const <AIAssistantModelOption>[
        AIAssistantModelOption(
          choice: AIAssistantModelChoice.frontier,
          model: 'claude-fable-5-2',
          inputMicrousdPerMTok: 8000000,
          outputMicrousdPerMTok: 40000000,
        ),
        AIAssistantModelOption(
          choice: AIAssistantModelChoice.deep,
          model: 'claude-opus-5-5',
          inputMicrousdPerMTok: 4000000,
          outputMicrousdPerMTok: 20000000,
        ),
        AIAssistantModelOption(
          choice: AIAssistantModelChoice.fast,
          model: 'claude-sonnet-5-5',
          inputMicrousdPerMTok: 2000000,
          outputMicrousdPerMTok: 10000000,
        ),
        AIAssistantModelOption(
          choice: AIAssistantModelChoice.light,
          model: 'claude-haiku-5-5',
          inputMicrousdPerMTok: 100000,
          outputMicrousdPerMTok: 500000,
        ),
      ];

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
    choices.add(modelChoice);
    return const AIAssistantResponse(
      text: 'Ayer se vendieron \$17.000 en 2 ventas.',
      runId: _runId,
    );
  }

  @override
  void resetChat() {}
}

class _FakeUsage implements AIAssistantUsageRepository {
  _FakeUsage(this.status);

  ClaudeCreditStatus status;
  final saved = <AIAssistantModelChoice>[];
  final anchors = <double?>[];

  @override
  Future<AIAssistantModelChoice?> loadModelChoice() async => null;

  @override
  Future<void> storeModelChoice(AIAssistantModelChoice choice) async =>
      saved.add(choice);

  @override
  Future<ClaudeCreditStatus> creditStatus() async => status;

  @override
  Future<ClaudeCreditStatus> setCreditAnchor(double? balanceUsd) async {
    anchors.add(balanceUsd);
    return status = ClaudeCreditStatus(
      configured: true,
      basis: ClaudeCreditBasis.anchor,
      monthlyCreditMicrousd: 200000000,
      anchorBalanceMicrousd: 98600000,
      anchorAt: DateTime(2026, 12, 5, 0, 10),
      nextCreditAt: DateTime(2026, 12, 25),
      creditDay: 25,
      remainingMicrousd: 98600000,
    );
  }

  @override
  Future<ClaudeCreditStatus> setCreditPlan(
    double monthlyUsd,
    int creditDay,
  ) async =>
      status;

  List<ClaudeModelNotice> notices = const <ClaudeModelNotice>[];

  @override
  Future<List<ClaudeModelNotice>> modelNotices() async => notices;

  final List<double?> caps = <double?>[];

  @override
  Future<ClaudeCreditStatus> setWorkspaceCap(double? capUsd) async {
    caps.add(capUsd);
    return status;
  }

  @override
  Future<List<AIAssistantRunMeta>> runMeta(List<String> runIds) async =>
      <AIAssistantRunMeta>[
        for (final id in runIds)
          AIAssistantRunMeta(
            runId: id,
            model: 'claude-sonnet-5-5',
            costMicrousd: 21400,
          ),
      ];
}

final _monthly = ClaudeCreditStatus(
  configured: true,
  basis: ClaudeCreditBasis.monthly,
  cycleStart: DateTime(2026, 12, 25),
  nextCreditAt: DateTime(2027, 1, 25),
  creditDay: 25,
  countedSince: DateTime(2026, 12, 25),
  monthlyCreditMicrousd: 200000000,
  spentAssistantMicrousd: 30000000,
  spentChatsMicrousd: 15000000,
  spentErpTasksMicrousd: 5000000,
  spentTotalMicrousd: 50000000,
  remainingMicrousd: 150000000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  /// El encabezado de la barra en chico y el panel de verdad debajo.
  Future<void> pumpAround(
    WidgetTester tester,
    AIAssistantSessionService session, {
    Brightness brightness = Brightness.light,
    bool phone = false,
  }) async {
    final width = phone ? 384.0 : 420.0;
    tester.view.physicalSize = Size(phone ? width : 1000, phone ? 832 : 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AIAssistantSessionService>.value(
            value: session,
          ),
          ChangeNotifierProvider<AIAssistantContextService>(
            create: (_) => AIAssistantContextService(),
          ),
          ChangeNotifierProvider<WorkspaceManager>(
            create: (_) => WorkspaceManager(),
          ),
          ChangeNotifierProvider<RightToolbarService>(
            create: (_) => RightToolbarService(),
          ),
          ChangeNotifierProvider<AgentTodayController>(
            create: (_) =>
                AgentTodayController(service: FakeAgentTodayService()),
          ),
          ChangeNotifierProvider<ChatReviewController>(
            create: (_) =>
                ChatReviewController(service: FakeChatReviewService()),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: brightness,
          ),
          home: Scaffold(
            body: SizedBox(
              key: const ValueKey('panel'),
              width: width,
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: AIAssistantHeaderActions(room: width),
                  ),
                  const Expanded(
                    child: AIAssistantPanel(
                      conversation: AIChatPanel(jobs: []),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<AIAssistantSessionService> pumpPanel(
    WidgetTester tester, {
    required _FakeUsage usage,
    required _GatewayLikeEngine engine,
    String role = 'owner',
    Map<String, bool> permissions = const {'manage_users': true},
    Brightness brightness = Brightness.light,
    bool phone = false,
  }) async {
    final session = await boundAiSession(
      role: role,
      permissions: permissions,
      engineFactory: () => engine,
      usageRepositoryFactory: () => usage,
    );
    addTearDown(session.dispose);
    await pumpAround(tester, session, brightness: brightness, phone: phone);
    return session;
  }

  final chip = find.byKey(const ValueKey('ai-assistant-settings-chip'));
  Finder onChip(String text) => find.descendant(
        of: chip,
        matching: find.text(text, findRichText: true),
      );

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets(
        'the owner sees what is left and notes the console balance '
        '($brightness)', (tester) async {
      final usage = _FakeUsage(_monthly);
      await pumpPanel(
        tester,
        usage: usage,
        engine: _GatewayLikeEngine(),
        brightness: brightness,
      );

      expect(onChip(r'Opus 5.5 · US$150,00'), findsOneWidget);
      await openSettings(tester);
      expect(find.byKey(const ValueKey('ai-credit-meter')), findsOneWidget);
      expect(find.text(r'Quedan US$150,00'), findsOneWidget);
      expect(find.text(r'de US$200,00'), findsOneWidget);
      expect(find.text(r'US$200,00 más el 25 ene'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-credit-details')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('ai-credit-toggle')));
      await tester.pumpAndSettle();
      final details = find.byKey(const ValueKey('ai-credit-details'));
      for (final text in [
        'Asistente',
        'Claude en los chats',
        'Correos, documentos y fichas',
        r'US$50,00',
      ]) {
        expect(find.descendant(of: details, matching: find.text(text)),
            findsOneWidget,
            reason: text);
      }

      await tester.ensureVisible(
        find.byKey(const ValueKey('ai-credit-anchor-edit')),
      );
      await tester.tap(find.byKey(const ValueKey('ai-credit-anchor-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('ai-credit-anchor-input')),
        '98,60',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('ai-credit-anchor-save')),
      );
      await tester.tap(find.byKey(const ValueKey('ai-credit-anchor-save')));
      await tester.pumpAndSettle();
      expect(usage.anchors, [98.6]);
      expect(find.text(r'Quedan US$98,60'), findsOneWidget);
      expect(find.textContaining('Con el saldo del 5 dic'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-credit-anchor-input')), findsNothing,
          reason: 'guardado, se cierra');
    });
  }

  testWidgets(
      'a panel built before the session is ready still asks once it '
      'is', (tester) async {
    // The right toolbar builds the panel and its header early; asking only
    // when the widgets were created left the meter and the picker empty for
    // good (2026-12-05).
    final usage = _FakeUsage(_monthly);
    final engine = _GatewayLikeEngine();
    final session = AIAssistantSessionService(
      engineFactory: () => engine,
      usageRepositoryFactory: () => usage,
    );
    addTearDown(session.dispose);
    await pumpAround(tester, session);
    await tester.pumpAndSettle();
    expect(chip, findsNothing);

    await session.synchronize(
      authUserId: 'user-test',
      profile: aiTestProfile(),
      profileIsLoading: false,
      profileLoadIssue: null,
      cachedTenantId: 'tenant-test',
      resolveTenantId: () async => 'tenant-test',
    );
    await tester.pumpAndSettle();
    expect(onChip(r'Opus 5.5 · US$150,00'), findsOneWidget);
  });

  testWidgets('a mechanic never sees the credit', (tester) async {
    await pumpPanel(
      tester,
      usage: _FakeUsage(_monthly),
      engine: _GatewayLikeEngine(),
      role: 'mechanic',
      permissions: const {},
    );
    await tester.pumpAndSettle();
    expect(onChip('Opus 5.5'), findsOneWidget, reason: 'sólo el modelo');
    await openSettings(tester);
    expect(find.byKey(const ValueKey('ai-model-option-deep')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-credit-meter')), findsNothing);
    expect(find.textContaining('Crédito'), findsNothing);
  });

  testWidgets(
      'a meter started mid-cycle reports spend, never a guessed '
      'balance', (tester) async {
    await pumpPanel(
      tester,
      usage: _FakeUsage(ClaudeCreditStatus(
        configured: true,
        basis: ClaudeCreditBasis.unknown,
        countedSince: DateTime(2026, 12, 4, 23, 57),
        nextCreditAt: DateTime(2026, 12, 25),
        creditDay: 25,
        monthlyCreditMicrousd: 200000000,
        spentTotalMicrousd: 20000,
      )),
      engine: _GatewayLikeEngine(),
    );
    await tester.pumpAndSettle();
    expect(onChip('Opus 5.5'), findsOneWidget, reason: 'sin saldo, no inventa');
    await openSettings(tester);
    expect(find.text(r'US$0,02 gastados'), findsOneWidget);
    expect(find.textContaining('Quedan'), findsNothing);
    expect(
        find.text('Desde el 4 dic, 23:57 · saldo sin anotar'), findsOneWidget);
  });

  testWidgets(
      'with the credit unknown, the meter says what is left of the cap '
      'and the owner can write the cap', (tester) async {
    final status = ClaudeCreditStatus.fromJson(<String, Object?>{
      'configured': true,
      'basis': 'unknown',
      'countedSince': '2026-12-05T02:57:42Z',
      'nextCreditAt': '2026-12-25T03:00:00Z',
      'creditDay': 25,
      'monthlyCreditMicrousd': 200000000,
      'spentMicrousd': <String, Object?>{'total': 9800000},
      'workspaceCap': <String, Object?>{
        'capMicrousd': 60000000,
        'spentMicrousd': 15000000,
        'remainingMicrousd': 45000000,
        'monthStart': '2026-12-01T00:00:00Z',
        'resetsAt': '2027-01-01T00:00:00Z',
      },
    });
    final usage = _FakeUsage(status);
    await pumpPanel(tester, usage: usage, engine: _GatewayLikeEngine());
    await tester.pumpAndSettle();
    expect(onChip(r'Opus 5.5 · US$45,00'), findsOneWidget);
    await openSettings(tester);
    expect(find.text(r'Quedan US$45,00'), findsOneWidget);
    expect(find.text(r'de US$60,00 este mes'), findsOneWidget);
    expect(
      find.text('Se reinicia el '
          '${formatComeback(DateTime.utc(2027).toLocal())}'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('ai-credit-toggle')));
    await tester.pumpAndSettle();
    final cap = find.byKey(const ValueKey('ai-credit-cap'));
    await tester.ensureVisible(cap);
    await tester.pumpAndSettle();
    expect(find.descendant(of: cap, matching: find.text(r'US$60,00')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('ai-credit-anchor')),
            matching: find.text('Sin anotar')),
        findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('ai-credit-cap-edit')));
    await tester.tap(find.byKey(const ValueKey('ai-credit-cap-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('ai-credit-cap-input')), '100');
    await tester
        .ensureVisible(find.byKey(const ValueKey('ai-credit-cap-save')));
    await tester.tap(find.byKey(const ValueKey('ai-credit-cap-save')));
    await tester.pumpAndSettle();
    expect(usage.caps, <double?>[100]);
  });

  testWidgets('a reached cap reads as stopped, with when it comes back',
      (tester) async {
    final status = ClaudeCreditStatus.fromJson(<String, Object?>{
      'configured': true,
      'basis': 'monthly',
      'nextCreditAt': '2026-12-25T03:00:00Z',
      'monthlyCreditMicrousd': 200000000,
      'remainingMicrousd': 120000000,
      'spentMicrousd': <String, Object?>{'total': 80000000},
      'workspaceCap': <String, Object?>{
        'capMicrousd': 60000000,
        'spentMicrousd': 60400000,
        'remainingMicrousd': -400000,
        'monthStart': '2026-12-01T00:00:00Z',
        'resetsAt': '2027-01-01T00:00:00Z',
      },
    });
    await pumpPanel(tester,
        usage: _FakeUsage(status), engine: _GatewayLikeEngine());
    await tester.pumpAndSettle();
    expect(onChip('Opus 5.5 · Sin crédito'), findsOneWidget);
    await openSettings(tester);
    expect(find.text('Tope del mes alcanzado'), findsOneWidget);
    expect(
      find.text('Vuelve el ${formatComeback(DateTime.utc(2027).toLocal())}'),
      findsOneWidget,
    );
  });

  for (final (brightness, phone) in const <(Brightness, bool)>[
    (Brightness.light, false),
    (Brightness.dark, false),
    (Brightness.light, true),
    (Brightness.dark, true),
  ]) {
    final look = '${phone ? 'telefono' : 'computador'}-${brightness.name}';
    testWidgets(
        'a credit that will not last says until when, where the owner '
        'looks ($look)', (tester) async {
      final status = ClaudeCreditStatus.fromJson(<String, Object?>{
        'configured': true,
        'basis': 'anchor',
        'nextCreditAt': '2026-12-25T03:00:00Z',
        'monthlyCreditMicrousd': 200000000,
        'anchorBalanceMicrousd': 150000000,
        'remainingMicrousd': 150000000,
        // Lejos del 80 %: el aviso sale del ritmo, no de lo usado.
        'runsOutAt': '2026-12-27T15:00:00Z',
        'workspaceCap': <String, Object?>{
          'capMicrousd': 60000000,
          'spentMicrousd': 30000000,
          'remainingMicrousd': 30000000,
          'resetsAt': '2027-01-01T00:00:00Z',
        },
      });
      await pumpPanel(
        tester,
        usage: _FakeUsage(status),
        engine: _GatewayLikeEngine(),
        brightness: brightness,
        phone: phone,
      );
      await tester.pumpAndSettle();
      final warning = VinabikeThemeRoles.of(tester.element(chip)).warning;
      final words = tester.widget<Text>(
        find.descendant(of: chip, matching: find.byType(Text)),
      );
      expect(
        words.textSpan!.toPlainText(),
        phone ? r'US$30,00' : r'Opus 5.5 · US$30,00',
        reason: 'en el teléfono sólo cabe el crédito',
      );
      expect(
        ((words.textSpan! as TextSpan).children!.last as TextSpan).style?.color,
        warning.accent,
      );
      expect(
        find.bySemanticsLabel(RegExp('alcanza hasta el 27 dic')),
        findsOneWidget,
      );

      await openSettings(tester);
      expect(
        find.text('Alcanza hasta el 27 dic · se reinicia el '
            '${formatComeback(DateTime.utc(2027).toLocal())}'),
        findsOneWidget,
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.color, warning.accent);
      await captureFrame('credito-$look',
          of: find.byKey(const ValueKey('panel')));
    });
  }

  testWidgets('a new model says since when in its row, the rest goes below',
      (tester) async {
    final usage = _FakeUsage(_monthly)
      ..notices = <ClaudeModelNotice>[
        ClaudeModelNotice(
          kind: 'changed',
          model: 'claude-sonnet-5-5',
          text: 'Sonnet 5.5 desde el 22 dic',
          at: DateTime(2026, 12, 22, 5),
        ),
        ClaudeModelNotice(
          kind: 'kept',
          model: 'claude-opus-5-6',
          text: 'Opus 5.6 no pasó: cuesta más',
          at: DateTime(2026, 12, 22, 4),
        ),
      ];
    await pumpPanel(tester, usage: usage, engine: _GatewayLikeEngine());
    await tester.pumpAndSettle();
    await openSettings(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-model-option-fast')),
        matching: find.text('Sonnet 5.5  Rápido · desde el 22 dic',
            findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
        find.text('Opus 5.5  Recomendado', findRichText: true), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-model-notices')),
        matching: find.text('Opus 5.6 no pasó: cuesta más'),
      ),
      findsOneWidget,
    );
    expect(find.text('Sonnet 5.5 desde el 22 dic'), findsNothing,
        reason: 'ya lo dice su fila');
    await captureFrame('modelos', of: find.byKey(const ValueKey('panel')));
  });

  testWidgets(
      'the picker names the model, switches it and the answer says '
      'which one answered', (tester) async {
    final usage = _FakeUsage(_monthly);
    final engine = _GatewayLikeEngine();
    final session = await pumpPanel(tester, usage: usage, engine: engine);
    await tester.pumpAndSettle();

    await openSettings(tester);
    expect(
        find.text(r'US$2 entrada · US$10 salida por millón'), findsOneWidget);
    for (final choice in AIAssistantModelChoice.values) {
      expect(find.byKey(ValueKey('ai-model-option-${choice.name}')),
          findsOneWidget,
          reason: 'the server offers ${choice.name}');
    }
    expect(find.text('Fable 5.2  El más capaz', findRichText: true),
        findsOneWidget);
    expect(find.text('Haiku 5.5  El más barato', findRichText: true),
        findsOneWidget);
    expect(find.text(r'US$0,10 entrada · US$0,50 salida por millón'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-model-option-fast')));
    await tester.pumpAndSettle();
    expect(session.modelChoice, AIAssistantModelChoice.fast);
    expect(usage.saved, [AIAssistantModelChoice.fast]);
    final toolbar = tester
        .element(find.byType(AIAssistantPanel))
        .read<RightToolbarService>();
    expect(toolbar.closeAssistantPage(), isTrue);
    toolbar.selectAssistantTab(AssistantTab.conversation);
    await tester.pumpAndSettle();
    expect(onChip(r'Sonnet 5.5 · US$150,00'), findsOneWidget);

    unawaited(session.send(
      '¿Cuánto vendimos ayer?',
      services: const AIAssistantTurnServices(),
      visibleJobs: const [],
      hasVisibleJobsContext: false,
    ));
    await tester.pumpAndSettle();
    expect(engine.choices, [AIAssistantModelChoice.fast]);
    expect(find.text(r'Sonnet 5.5 · US$0,02'), findsOneWidget);
  });
}
