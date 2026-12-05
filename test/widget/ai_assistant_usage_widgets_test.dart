import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_usage_repository.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_model_picker.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';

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
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-anon-key',
    );
  });

  Future<AIAssistantSessionService> pumpPanel(
    WidgetTester tester, {
    required _FakeUsage usage,
    required _GatewayLikeEngine engine,
    String role = 'owner',
    Map<String, bool> permissions = const {'manage_users': true},
    Brightness brightness = Brightness.light,
  }) async {
    final session = await boundAiSession(
      role: role,
      permissions: permissions,
      engineFactory: () => engine,
      usageRepositoryFactory: () => usage,
    );
    addTearDown(session.dispose);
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
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: brightness,
          ),
          home: const Scaffold(
            appBar: _PickerBar(),
            body: SizedBox(
              width: 420,
              height: 820,
              child: AIChatPanel(jobs: [], embedded: true),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return session;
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

      expect(find.byKey(const ValueKey('ai-credit-meter')), findsOneWidget);
      expect(find.text(r'quedan US$150,00'), findsOneWidget);
      expect(find.text(r'de US$200,00'), findsOneWidget);
      expect(
        find.text(
            r'Ciclo 25 dic – 24 ene · nuevo crédito de US$200,00 el 25 ene'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ai-credit-details')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('ai-credit-meter')));
      await tester.pumpAndSettle();
      expect(find.text('Claude en los chats'), findsOneWidget);
      expect(find.text('Correos, documentos y fichas'), findsOneWidget);
      expect(find.text(r'US$50,00'), findsOneWidget, reason: 'the total');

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
      expect(find.text(r'quedan US$98,60'), findsOneWidget);
      expect(find.textContaining('Desde el saldo de la Consola del 5 dic'),
          findsOneWidget);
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
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.all.first,
            brightness: Brightness.light,
          ),
          home: const Scaffold(
            appBar: _PickerBar(),
            body: SizedBox(
              width: 420,
              height: 820,
              child: AIChatPanel(jobs: [], embedded: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-credit-meter')), findsNothing);

    await session.synchronize(
      authUserId: 'user-test',
      profile: aiTestProfile(),
      profileIsLoading: false,
      profileLoadIssue: null,
      cachedTenantId: 'tenant-test',
      resolveTenantId: () async => 'tenant-test',
    );
    await tester.pumpAndSettle();
    expect(find.text(r'quedan US$150,00'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-model-picker')),
        matching: find.text('Opus 5.5'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a mechanic never sees the credit', (tester) async {
    await pumpPanel(
      tester,
      usage: _FakeUsage(_monthly),
      engine: _GatewayLikeEngine(),
      role: 'mechanic',
      permissions: const {},
    );
    expect(find.byKey(const ValueKey('ai-credit-meter')), findsNothing);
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
    expect(find.text(r'US$0,02 gastados'), findsOneWidget);
    expect(find.textContaining('quedan'), findsNothing);
    expect(
      find.text('Desde el 4 dic, 23:57 · el saldo exacto desde el 25 dic o al '
          'anotar el de la Consola'),
      findsOneWidget,
    );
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
    expect(find.text(r'quedan US$45,00'), findsOneWidget);
    expect(find.text(r'de US$60,00 este mes'), findsOneWidget);
    expect(
      find.textContaining('Tope del espacio, se reinicia el '
          '${formatComeback(DateTime.utc(2027).toLocal())}'),
      findsOneWidget,
    );
    expect(
        find.textContaining('el crédito del plan, exacto desde el '
            '${formatShortDate(DateTime.parse('2026-12-25T03:00:00Z').toLocal())}'),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-credit-meter')));
    await tester.pumpAndSettle();
    final cap = find.byKey(const ValueKey('ai-credit-cap'));
    await tester.ensureVisible(cap);
    expect(
        find.descendant(
            of: cap,
            matching: find.textContaining(r'Diciembre: US$15,00 de US$60,00')),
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
    expect(find.text('tope del mes alcanzado'), findsOneWidget);
    expect(
      find.textContaining('Claude no contesta hasta el '
          '${formatComeback(DateTime.utc(2027).toLocal())}'),
      findsOneWidget,
    );
  });

  testWidgets(
      'the picker names the model, switches it and the answer says '
      'which one answered', (tester) async {
    final usage = _FakeUsage(_monthly);
    final engine = _GatewayLikeEngine();
    final session = await pumpPanel(tester, usage: usage, engine: engine);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-model-picker')),
        matching: find.text('Opus 5.5'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ai-model-picker')));
    await tester.pumpAndSettle();
    expect(
        find.text(r'US$2 entrada · US$10 salida por millón'), findsOneWidget);
    for (final choice in AIAssistantModelChoice.values) {
      expect(find.byKey(ValueKey('ai-model-option-${choice.name}')),
          findsOneWidget,
          reason: 'the server offers ${choice.name}');
    }
    expect(find.text('Fable 5.2'), findsOneWidget);
    expect(find.text('Haiku 5.5'), findsOneWidget);
    expect(find.text(r'US$0,10 entrada · US$0,50 salida por millón'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-model-option-fast')));
    await tester.pumpAndSettle();
    expect(session.modelChoice, AIAssistantModelChoice.fast);
    expect(usage.saved, [AIAssistantModelChoice.fast]);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-model-picker')),
        matching: find.text('Sonnet 5.5'),
      ),
      findsOneWidget,
    );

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

/// The toolbar header in miniature: the picker lives in the panel's header.
class _PickerBar extends StatelessWidget implements PreferredSizeWidget {
  const _PickerBar();

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Asistente IA'),
      actions: const <Widget>[AIAssistantModelPicker(), SizedBox(width: 8)],
    );
  }
}
