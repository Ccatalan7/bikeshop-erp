import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_agent_gateway_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_session_state.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_turn_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_agent_gateway_client.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_usage_repository.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/gateway_ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_credit_meter.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/ai_assistant_session_harness.dart';

const _threadId = '11111111-1111-4111-8111-111111111111';
const _runId = '22222222-2222-4222-8222-222222222222';

class _RecordingTransport implements AIAgentGatewayTransport {
  final bodies = <Map<String, Object?>>[];
  Object? Function(Map<String, Object?> body) reply = (_) => null;

  @override
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  }) async {
    bodies.add(body);
    return reply(body);
  }
}

Map<String, Object?> _answer() => <String, Object?>{
      'version': 1,
      'threadId': _threadId,
      'runId': _runId,
      'text': 'Respuesta',
      'cards': <Object?>[],
      'status': 'completed',
    };

Map<String, Object?> _models() => <String, Object?>{
      'version': 2,
      'models': <Object?>[
        <String, Object?>{
          'role': 'frontier',
          'model': 'claude-fable-5-2',
          'inputMicrousdPerMTok': 8000000,
          'outputMicrousdPerMTok': 40000000,
        },
        <String, Object?>{
          'role': 'deep',
          'model': 'claude-opus-5-5',
          'inputMicrousdPerMTok': 4000000,
          'outputMicrousdPerMTok': 20000000,
        },
        <String, Object?>{
          'role': 'fast',
          'model': 'claude-sonnet-5-5',
          'inputMicrousdPerMTok': 2000000,
          'outputMicrousdPerMTok': 10000000,
        },
        <String, Object?>{
          'role': 'light',
          'model': 'claude-haiku-5-5',
          'inputMicrousdPerMTok': 100000,
          'outputMicrousdPerMTok': 500000,
        },
      ],
    };

class _FakeUsage implements AIAssistantUsageRepository {
  AIAssistantModelChoice? stored;
  final saved = <AIAssistantModelChoice>[];
  ClaudeCreditStatus status = ClaudeCreditStatus.notConfigured;
  Object? creditError;
  final metaRequests = <List<String>>[];
  final anchors = <double?>[];

  @override
  Future<AIAssistantModelChoice?> loadModelChoice() async => stored;

  @override
  Future<void> storeModelChoice(AIAssistantModelChoice choice) async =>
      saved.add(choice);

  @override
  Future<ClaudeCreditStatus> creditStatus() async {
    final error = creditError;
    if (error != null) throw error;
    return status;
  }

  @override
  Future<ClaudeCreditStatus> setCreditAnchor(double? balanceUsd) async {
    anchors.add(balanceUsd);
    return status;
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

  List<ClaudeModelNotice> notices = const <ClaudeModelNotice>[];
  Object? noticesError;

  @override
  Future<List<ClaudeModelNotice>> modelNotices() async {
    final error = noticesError;
    if (error != null) throw error;
    return notices;
  }

  @override
  Future<List<AIAssistantRunMeta>> runMeta(List<String> runIds) async {
    metaRequests.add(runIds);
    return <AIAssistantRunMeta>[
      for (final id in runIds)
        AIAssistantRunMeta(
          runId: id,
          model: 'claude-sonnet-5-5',
          costMicrousd: 21400,
        ),
    ];
  }
}

class _SlowChoiceUsage extends _FakeUsage {
  _SlowChoiceUsage(this._choice);

  final Future<AIAssistantModelChoice?> _choice;

  @override
  Future<AIAssistantModelChoice?> loadModelChoice() => _choice;
}

const _authority = AIAssistantTurnAuthority(
  ErpAuthorityScopeKey(userId: 'user-test', tenantId: 'tenant-test'),
  role: 'owner',
);

void main() {
  group('names and amounts', () {
    test('a Claude model id reads as its family and version', () {
      expect(claudeModelLabel('claude-opus-5-5'), 'Opus 5.5');
      expect(claudeModelLabel('claude-sonnet-5'), 'Sonnet 5');
      expect(claudeModelLabel('claude-haiku-5-5-20261101'), 'Haiku 5.5');
      expect(claudeModelLabel('claude-fable-5-2'), 'Fable 5.2');
      expect(claudeModelLabel('gpt-5.6-sol'), 'gpt-5.6-sol');
    });

    test('dollars carry a decimal comma, thousands dots and two decimals', () {
      expect(formatUsd(98600000), r'US$98,60');
      expect(formatUsd(1234560000), r'US$1.234,56');
      expect(formatUsd(5000), r'US$0,01');
      expect(formatUsd(0), r'US$0,00');
      expect(formatUsd(-2500000), r'-US$2,50');
      expect(formatAnswerCost(4999), r'menos de US$0,01');
      expect(formatAnswerCost(50000), r'US$0,05');
      expect(formatPricePerMTok(4000000), r'US$4');
      expect(formatPricePerMTok(100000), r'US$0,10');
    });

    test('a typed balance is read the way a person writes it', () {
      expect(parseUsdInput('98,60'), 98.6);
      expect(parseUsdInput('98.60'), 98.6);
      expect(parseUsdInput(r'US$ 1.234,56'), 1234.56);
      expect(parseUsdInput('1,234'), 1234);
      expect(parseUsdInput('200'), 200);
      expect(parseUsdInput('abc'), isNull);
      expect(parseUsdInput('-5'), isNull);
      expect(parseUsdInput('100001'), isNull);
    });

    test('an answer shows its model, and its cost only when it is visible', () {
      expect(
        const AIAssistantRunMeta(
          runId: _runId,
          model: 'claude-opus-5-5',
          costMicrousd: 51000,
        ).byline,
        r'Opus 5.5 · US$0,05',
      );
      expect(
        const AIAssistantRunMeta(
          runId: _runId,
          model: 'claude-sonnet-5-5',
          costMicrousd: null,
        ).byline,
        'Sonnet 5.5',
      );
      expect(
        const AIAssistantRunMeta(runId: _runId, model: null, costMicrousd: 1)
            .byline,
        isNull,
      );
    });

    test('the workspace cap is read whole, or not at all', () {
      final status = ClaudeCreditStatus.fromJson(<String, Object?>{
        'configured': true,
        'basis': 'unknown',
        'workspaceCap': <String, Object?>{
          'capMicrousd': 60000000,
          'spentMicrousd': 15000000,
          'remainingMicrousd': 45000000,
          'monthStart': '2026-12-01T00:00:00Z',
          'resetsAt': '2027-01-01T00:00:00Z',
        },
      });
      final cap = status.workspaceCap!;
      expect(cap.usedFraction, 0.25);
      expect(cap.reached, isFalse);
      expect(cap.resetsAt, DateTime.utc(2027).toLocal());
      expect(status.capBinds, isTrue,
          reason: 'with the credit balance unknown, the cap is what is known');
      expect(
        ClaudeCreditStatus.fromJson(<String, Object?>{
          'configured': true,
          'basis': 'monthly',
          'remainingMicrousd': 150000000,
          'workspaceCap': <String, Object?>{'capMicrousd': 60000000},
        }).workspaceCap,
        isNull,
      );
      expect(
        ClaudeCreditStatus.fromJson(<String, Object?>{
          'configured': true,
          'basis': 'monthly',
          'remainingMicrousd': 10000000,
          'workspaceCap': <String, Object?>{
            'capMicrousd': 60000000,
            'spentMicrousd': 15000000,
            'remainingMicrousd': 45000000,
          },
        }).capBinds,
        isFalse,
        reason: 'the credit runs out first',
      );
      expect(formatComeback(DateTime(2026, 12, 31, 21)), '31 dic a las 21:00');
      expect(formatComeback(DateTime(2026, 12, 25)), '25 dic');
      expect(nextConsoleMonthStart(DateTime.utc(2026, 12, 20, 15)),
          DateTime.utc(2027).toLocal());
    });

    test('the credit status reads each source and what is left', () {
      final status = ClaudeCreditStatus.fromJson(const <String, Object?>{
        'configured': true,
        'basis': 'monthly',
        'countedSince': '2026-12-25T03:00:00+00:00',
        'cycleStart': '2026-12-25T03:00:00+00:00',
        'nextCreditAt': '2027-01-25T03:00:00+00:00',
        'creditDay': 25,
        'monthlyCreditMicrousd': 200000000,
        'anchorBalanceMicrousd': null,
        'anchorAt': null,
        'meterSince': '2026-12-05T02:57:42+00:00',
        'spentMicrousd': {
          'assistant': 1100000,
          'chats': 2470000,
          'erpTasks': 30000,
          'total': 3600000,
        },
        'remainingMicrousd': 196400000,
      });
      expect(status.basis, ClaudeCreditBasis.monthly);
      expect(status.creditDay, 25);
      expect(status.spentChatsMicrousd, 2470000);
      expect(status.referenceMicrousd, 200000000);
      expect(status.usedFraction, closeTo(0.018, 0.0001));
      expect(status.exhausted, isFalse);
      expect(
        ClaudeCreditStatus.fromJson(
            const <String, Object?>{'configured': false}).configured,
        isFalse,
      );
      final unknown = ClaudeCreditStatus.fromJson(const <String, Object?>{
        'configured': true,
        'basis': 'unknown',
        'remainingMicrousd': null,
      });
      expect(unknown.usedFraction, isNull);
      expect(unknown.exhausted, isFalse);
    });
  });

  test('a credit that ends before it renews says so, unless it already did',
      () {
    Map<String, Object?> json({int remaining = 10660000}) => <String, Object?>{
          'configured': true,
          'basis': 'anchor',
          'remainingMicrousd': 150000000,
          'anchorBalanceMicrousd': 150000000,
          'runsOutAt': '2026-12-27T15:00:00Z',
          'workspaceCap': <String, Object?>{
            'capMicrousd': 60000000,
            'spentMicrousd': 60000000 - remaining,
            'remainingMicrousd': remaining,
            'resetsAt': '2027-01-01T00:00:00Z',
          },
        };
    final short = ClaudeCreditStatus.fromJson(json());
    expect(short.fallsShort, isTrue);
    expect(short.runsOutAt, DateTime.utc(2026, 12, 27, 15).toLocal());
    final stopped = ClaudeCreditStatus.fromJson(json(remaining: 0));
    expect(stopped.fallsShort, isFalse,
        reason: 'ya se detuvo: eso es lo que se dice');
    final enough = ClaudeCreditStatus.fromJson(json()..remove('runsOutAt'));
    expect(enough.fallsShort, isFalse);
  });

  test('a model notice is read whole, or not at all', () {
    final notice = ClaudeModelNotice.tryParse(<String, Object?>{
      'kind': 'changed',
      'model': 'claude-sonnet-5-6',
      'text': 'Sonnet 5.6 desde el 22 dic',
      'at': '2026-12-22T05:00:00Z',
    });
    expect(notice?.isChange, isTrue);
    expect(notice?.text, 'Sonnet 5.6 desde el 22 dic');
    expect(
      ClaudeModelNotice.tryParse(<String, Object?>{
        'kind': 'changed',
        'model': 'claude-sonnet-5-6',
        'text': 'Sonnet 5.6 desde el 22 dic',
      }),
      isNull,
      reason: 'sin fecha no se sabe desde cuándo',
    );
    expect(ClaudeModelNotice.tryParse('Sonnet 5.6'), isNull);
  });

  group('the gateway contract', () {
    test('a question carries the chosen role and nothing chooses the model',
        () {
      AIAgentGatewayRequest request(AIAssistantModelChoice? choice) =>
          choice == null
              ? AIAgentGatewayRequest(
                  clientRequestId: _runId,
                  threadId: null,
                  message: 'Hola',
                  viewContext: AIAgentGatewayViewContext.none(),
                )
              : AIAgentGatewayRequest(
                  clientRequestId: _runId,
                  threadId: null,
                  message: 'Hola',
                  viewContext: AIAgentGatewayViewContext.none(),
                  modelChoice: choice,
                );
      expect(request(null).toJson()['modelRole'], 'deep');
      expect(
          request(AIAssistantModelChoice.fast).toJson()['modelRole'], 'fast');
      expect(request(AIAssistantModelChoice.fast).toJson().keys,
          isNot(contains('model')));
    });

    test('the picker list is closed like the rest of the contract', () {
      final options = decodeAIAgentGatewayModels(_models());
      expect(options.map((option) => option.label),
          ['Fable 5.2', 'Opus 5.5', 'Sonnet 5.5', 'Haiku 5.5']);
      expect(options.last.choice, AIAssistantModelChoice.light);
      expect(options.first.outputMicrousdPerMTok, 40000000);

      Map<String, Object?> withOption(Map<String, Object?> option) =>
          <String, Object?>{
            'version': 2,
            'models': <Object?>[option],
          };
      final good = (_models()['models']! as List).first as Map<String, Object?>;
      for (final bad in <Object?>[
        <String, Object?>{..._models(), 'tenantId': 'x'},
        withOption(<String, Object?>{...good, 'role': 'vision'}),
        withOption(<String, Object?>{...good, 'extra': true}),
        withOption(<String, Object?>{...good, 'model': 'a b'}),
        withOption(<String, Object?>{...good, 'inputMicrousdPerMTok': -1}),
        <String, Object?>{
          'version': 2,
          'models': <Object?>[good, good],
        },
        <String, Object?>{'version': 2, 'models': <Object?>[]},
        // La lista v1 (sólo Opus y Sonnet) es de la app 1.0.74.
        <String, Object?>{..._models(), 'version': 1},
      ]) {
        expect(
          () => decodeAIAgentGatewayModels(bad),
          throwsA(isA<AIAgentGatewayContractException>()),
          reason: '$bad',
        );
      }
    });

    test('the engine sends the chosen role and asks for the models apart',
        () async {
      final transport = _RecordingTransport()
        ..reply =
            (body) => body['operation'] == 'models' ? _models() : _answer();
      final ids = <String>[
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      ];
      var next = 0;
      final engine = GatewayAIAssistantTurnEngine(
        client: AIAgentGatewayClient(transport: transport),
        idFactory: () => ids[next++],
      );

      final response = await engine.sendMessage(
        '¿Cuánto vendimos ayer?',
        authority: _authority,
        modelChoice: AIAssistantModelChoice.fast,
      );
      expect(response.runId, _runId);
      expect(transport.bodies.single['modelRole'], 'fast');

      final options = await engine.modelOptions();
      expect(transport.bodies.last, <String, Object?>{
        'version': 2,
        'operation': 'models',
      });
      expect(options, hasLength(4));
    });

    test('retrying with another model is another question, not a replay',
        () async {
      final transport = _RecordingTransport();
      final ids = <String>[
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      ];
      var next = 0;
      final engine = GatewayAIAssistantTurnEngine(
        client: AIAgentGatewayClient(transport: transport),
        idFactory: () => ids[next++],
      );
      transport.reply = (_) => throw const AIAgentGatewayException(
            code: 'request_timeout',
            outcomeUnknown: true,
          );
      await expectLater(
        engine.sendMessage('Hola', authority: _authority),
        throwsA(isA<AIAgentGatewayException>()),
      );
      transport.reply = (_) => _answer();
      await engine.sendMessage(
        'Hola',
        authority: _authority,
        modelChoice: AIAssistantModelChoice.fast,
      );
      expect(
        transport.bodies.map((body) => body['clientRequestId']).toList(),
        ids,
        reason: 'the uncertain deep question must not be replayed as fast',
      );
    });
  });

  group('the session', () {
    test(
        'sends the chosen model, keeps it for the person and reads each answer',
        () async {
      final usage = _FakeUsage()..stored = AIAssistantModelChoice.fast;
      final transport = _RecordingTransport()..reply = (_) => _answer();
      final session = await boundAiSession(
        usageRepositoryFactory: () => usage,
      );
      addTearDown(session.dispose);
      await pumpEventQueue();
      expect(session.modelChoice, AIAssistantModelChoice.fast,
          reason: 'the choice comes back for the person');

      // The harness engine is the legacy one; the gateway engine is swapped in
      // through the real runtime selector to observe the wire.
      final gatewaySession = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => usage,
      );
      addTearDown(gatewaySession.dispose);
      await gatewaySession.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await gatewaySession.setModelChoice(AIAssistantModelChoice.deep);
      expect(usage.saved, [AIAssistantModelChoice.deep]);

      await gatewaySession.send(
        'Hola',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      expect(transport.bodies.single['modelRole'], 'deep');
      await pumpEventQueue();
      final answer = gatewaySession.transcript.last;
      expect(answer.runId, _runId);
      expect(usage.metaRequests, [
        [_runId],
      ]);
      expect(gatewaySession.runMetaFor(answer.runId)?.byline,
          r'Sonnet 5.5 · US$0,02');
    });

    test('a fresh choice wins over a stored one that arrives late', () async {
      final transport = _RecordingTransport()..reply = (_) => _answer();
      final late = Completer<AIAssistantModelChoice?>();
      final other = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => _SlowChoiceUsage(late.future),
      );
      addTearDown(other.dispose);
      await other.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await other.setModelChoice(AIAssistantModelChoice.fast);
      late.complete(AIAssistantModelChoice.deep);
      await pumpEventQueue();
      expect(other.modelChoice, AIAssistantModelChoice.fast);
    });

    test('an exhausted credit is said plainly, with the day it comes back',
        () async {
      final usage = _FakeUsage()
        ..status = ClaudeCreditStatus(
          configured: true,
          basis: ClaudeCreditBasis.monthly,
          nextCreditAt: DateTime(2026, 12, 25),
          monthlyCreditMicrousd: 200000000,
          remainingMicrousd: 0,
        );
      final transport = _RecordingTransport()
        ..reply = (_) => throw const AIAgentGatewayException(
              code: 'provider_credit_exhausted',
              statusCode: 402,
            );
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => usage,
      );
      addTearDown(session.dispose);
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await session.refreshCredit();
      await session.send(
        'Hola',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      expect(
        session.transcript.last.text,
        'Se acabó el crédito de Claude de este mes, así que no puedo '
        'contestar. Vuelvo el 25 dic, cuando llega el crédito nuevo, o antes '
        'si quien administra el taller compra créditos en la Consola de '
        'Claude.',
      );
      expect(session.canSend, isTrue, reason: 'the composer stays usable');
    });

    test('a reached monthly cap is said plainly, with when it resets',
        () async {
      // El tope se reinicia el 1 a las 00:00 UTC: en Chile, el 31 a las 21:00.
      final resets = DateTime.utc(2027);
      final usage = _FakeUsage()
        ..status = ClaudeCreditStatus.fromJson(<String, Object?>{
          'configured': true,
          'basis': 'unknown',
          'spentMicrousd': <String, Object?>{'total': 60000000},
          'workspaceCap': <String, Object?>{
            'capMicrousd': 60000000,
            'spentMicrousd': 60000000,
            'remainingMicrousd': 0,
            'monthStart': '2026-12-01T00:00:00Z',
            'resetsAt': '2027-01-01T00:00:00Z',
          },
        });
      final transport = _RecordingTransport()
        ..reply = (_) => throw const AIAgentGatewayException(
              code: 'provider_spend_limit_reached',
              statusCode: 402,
            );
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => usage,
      );
      addTearDown(session.dispose);
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await session.refreshCredit();
      await session.send(
        'Hola',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      expect(
        session.transcript.last.text,
        'El ERP llegó a su tope de gasto en Claude de este mes, así que no '
        'puedo contestar. Vuelvo el ${formatComeback(resets.toLocal())}, '
        'cuando se reinicia el tope, o antes si quien administra el taller lo '
        'sube en la Consola de Claude.',
      );
    });

    test('a choice the server stopped offering is never sent', () async {
      final transport = _RecordingTransport()
        ..reply = (body) => body['operation'] == 'models'
            ? <String, Object?>{
                'version': 2,
                'models': <Object?>[
                  (_models()['models']! as List)[1],
                  (_models()['models']! as List)[2],
                ],
              }
            : _answer();
      final usage = _FakeUsage()..stored = AIAssistantModelChoice.light;
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => usage,
      );
      addTearDown(session.dispose);
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await pumpEventQueue();
      await session.loadModelOptions();
      expect(session.modelChoice, AIAssistantModelChoice.deep,
          reason: 'Haiku is no longer offered: Opus answers');
      await session.send(
        'Hola',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      expect(transport.bodies.last['modelRole'], 'deep');
    });

    test('an app left open for days names the model the server moved to',
        () async {
      // El servidor cambia de modelo solo; la lista se pedía una vez por
      // sesión y el chip seguía con el anterior hasta reiniciar la app.
      var fast = 'claude-sonnet-5-5';
      var asked = 0;
      final transport = _RecordingTransport()
        ..reply = (body) {
          asked += 1;
          return <String, Object?>{
            'version': 2,
            'models': <Object?>[
              (_models()['models']! as List)[1],
              <String, Object?>{
                ...(_models()['models']! as List)[2] as Map<String, Object?>,
                'model': fast,
              },
            ],
          };
        };
      var now = DateTime(2026, 12, 22, 9);
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: _FakeUsage.new,
        now: () => now,
      );
      addTearDown(session.dispose);
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      String label() => session.modelOptions.last.label;

      session.ensureModelOptions();
      await pumpEventQueue();
      expect(label(), 'Sonnet 5.5');

      fast = 'claude-sonnet-5-6';
      now = now.add(const Duration(minutes: 10));
      session.ensureModelOptions();
      await pumpEventQueue();
      expect(asked, 1, reason: 'recién leída, no se vuelve a pedir');

      now = now.add(const Duration(minutes: 10));
      session
        ..ensureModelOptions()
        ..ensureModelOptions();
      await pumpEventQueue();
      expect(label(), 'Sonnet 5.6');
      expect(asked, 2, reason: 'una sola petición aunque se dibuje dos veces');
    });

    test('the list is read again as soon as the server moved to another model',
        () async {
      // Con la lista recién leída, el chip decía Sonnet 5.5 y la respuesta de
      // abajo «Sonnet 5.6» (visto en la app el 2026-12-22).
      var fast = 'claude-sonnet-5-5';
      var asked = 0;
      final transport = _RecordingTransport()
        ..reply = (body) {
          if (body['operation'] != 'models') return _answer();
          asked += 1;
          return <String, Object?>{
            'version': 2,
            'models': <Object?>[
              (_models()['models']! as List)[1],
              <String, Object?>{
                ...(_models()['models']! as List)[2] as Map<String, Object?>,
                'model': fast,
              },
            ],
          };
        };
      var now = DateTime(2026, 12, 22, 0, 1);
      final usage = _FakeUsage()
        ..status = const ClaudeCreditStatus(configured: true)
        ..notices = <ClaudeModelNotice>[
          // El cambio de Opus es anterior a la lista: no pide nada.
          ClaudeModelNotice(
            kind: 'changed',
            model: 'claude-opus-5-6',
            text: 'Opus 5.6 desde el 21 dic',
            at: DateTime(2026, 12, 21, 23, 57),
          ),
        ];
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => usage,
        now: () => now,
      );
      addTearDown(session.dispose);
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      Future<void> draw() async {
        session.ensureModelOptions();
        await pumpEventQueue();
      }

      await draw();
      await session.refreshCredit();
      await draw();
      expect(asked, 1);

      now = DateTime(2026, 12, 22, 0, 3);
      fast = 'claude-sonnet-5-6';
      usage.notices = <ClaudeModelNotice>[
        ClaudeModelNotice(
          kind: 'changed',
          model: 'claude-sonnet-5-6',
          text: 'Sonnet 5.6 desde el 22 dic',
          at: DateTime(2026, 12, 22, 0, 2),
        ),
        ...usage.notices,
      ];
      await session.refreshCredit();
      await draw();
      expect(asked, 2);
      expect(session.modelOptions.last.label, 'Sonnet 5.6');
      await session.refreshCredit();
      await draw();
      expect(asked, 2, reason: 'el mismo aviso no la vuelve a pedir');

      // Sin avisos (quien no administra), lo dice la respuesta: la contestó un
      // modelo que la lista no trae.
      fast = 'claude-sonnet-5-5';
      await session.send(
        'Hola',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      await pumpEventQueue();
      await draw();
      expect(asked, 3);
      expect(session.modelOptions.last.label, 'Sonnet 5.5');
    });

    test('model news come with the credit, and never take it down', () async {
      final usage = _FakeUsage()
        ..status = const ClaudeCreditStatus(
          configured: true,
          basis: ClaudeCreditBasis.monthly,
          monthlyCreditMicrousd: 200000000,
          remainingMicrousd: 150000000,
        )
        ..notices = <ClaudeModelNotice>[
          ClaudeModelNotice(
            kind: 'changed',
            model: 'claude-sonnet-5-6',
            text: 'Sonnet 5.6 desde el 22 dic',
            at: DateTime(2026, 12, 22),
          ),
        ];
      final owner = await boundAiSession(usageRepositoryFactory: () => usage);
      addTearDown(owner.dispose);
      await owner.refreshCredit();
      await pumpEventQueue();
      expect(owner.modelNotices.single.text, 'Sonnet 5.6 desde el 22 dic');

      usage.noticesError = StateError('sin red');
      await owner.refreshCredit();
      await pumpEventQueue();
      expect(owner.creditStatus?.remainingMicrousd, 150000000);
      expect(owner.modelNotices, hasLength(1), reason: 'queda lo de antes');

      final mechanic = await boundAiSession(
        role: 'mechanic',
        permissions: const {},
        usageRepositoryFactory: () => usage,
      );
      addTearDown(mechanic.dispose);
      await mechanic.refreshCredit();
      expect(mechanic.modelNotices, isEmpty);
    });

    test(
        'the credit is read only for whoever runs the shop, and hides on a '
        'database no', () async {
      final usage = _FakeUsage()
        ..status = const ClaudeCreditStatus(
          configured: true,
          basis: ClaudeCreditBasis.monthly,
          monthlyCreditMicrousd: 200000000,
          remainingMicrousd: 150000000,
        );
      final owner = await boundAiSession(usageRepositoryFactory: () => usage);
      addTearDown(owner.dispose);
      expect(owner.canSeeCredit, isTrue);
      await owner.refreshCredit();
      expect(owner.creditStatus?.remainingMicrousd, 150000000);
      expect(await owner.setCreditAnchor(98.6), isNull);
      expect(usage.anchors, [98.6]);

      final mechanic = await boundAiSession(
        role: 'mechanic',
        permissions: const {},
        usageRepositoryFactory: () => usage,
      );
      addTearDown(mechanic.dispose);
      expect(mechanic.canSeeCredit, isFalse);
      await mechanic.refreshCredit();
      expect(mechanic.creditStatus, isNull);

      usage.creditError = const AIAssistantUsageDenied();
      final revoked = await boundAiSession(usageRepositoryFactory: () => usage);
      addTearDown(revoked.dispose);
      await revoked.refreshCredit();
      expect(revoked.canSeeCredit, isFalse,
          reason: 'the database decides; the meter follows');
    });
  });

  test('a meter started mid-cycle never shows a balance it cannot know', () {
    const status = ClaudeCreditStatus(
      configured: true,
      basis: ClaudeCreditBasis.unknown,
      spentTotalMicrousd: 20000,
    );
    expect(status.referenceMicrousd, isNull);
    expect(status.remainingMicrousd, isNull);
  });

  test('transcript entries keep the run that produced them', () {
    const entry = AIAssistantTranscriptEntry(
      role: AIAssistantTranscriptRole.assistant,
      text: 'Hola',
      runId: _runId,
    );
    expect(entry.runId, _runId);
    expect(const AIAssistantTranscriptEntry.notice('x').runId, isNull);
  });
}
