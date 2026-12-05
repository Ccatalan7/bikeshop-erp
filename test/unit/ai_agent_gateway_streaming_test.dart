import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_turn_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_agent_gateway_client.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/gateway_ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/ai_assistant_session_harness.dart';

/// La respuesta por partes (2026-12-05): la app ve qué hace el asistente y
/// el texto mientras se escribe; la respuesta final es la misma de siempre.

const _thread = '11111111-1111-4111-8111-111111111111';
const _run = '22222222-2222-4222-8222-222222222222';

Map<String, Object?> _response({String text = 'Respuesta verificada'}) =>
    <String, Object?>{
      'version': 1,
      'threadId': _thread,
      'runId': _run,
      'text': text,
      'cards': const <Object?>[],
      'status': 'completed',
    };

String _event(String name, Object? data) =>
    'event: $name\ndata: ${jsonEncode(data)}\n\n';

/// El cuerpo partido en trozos chicos: un evento —o una letra con tilde—
/// puede quedar cortado entre dos lecturas.
http.StreamedResponse _streamed(
  String body, {
  int status = 200,
  String contentType = 'text/event-stream; charset=utf-8',
  int chunk = 7,
}) {
  final bytes = utf8.encode(body);
  final chunks = <List<int>>[
    for (var i = 0; i < bytes.length; i += chunk)
      bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk),
  ];
  return http.StreamedResponse(
    Stream<List<int>>.fromIterable(chunks),
    status,
    headers: <String, String>{'content-type': contentType},
  );
}

SupabaseAIAgentGatewayTransport _transport(
  Future<http.StreamedResponse> Function(http.BaseRequest request) handler,
) {
  return SupabaseAIAgentGatewayTransport(
    supabaseUrl: 'https://project.supabase.co',
    publishableKey: 'public-project-key',
    accessTokenProvider: () async => 'caller-jwt',
    httpClientFactory: () => MockClient.streaming(
      (request, _) => handler(request),
    ),
  );
}

String _describe(AIAssistantTurnProgress progress) => switch (progress) {
      AIAssistantTurnStatus(:final label) => 'status:$label',
      AIAssistantTurnTextDelta(:final delta) => 'text:$delta',
      AIAssistantTurnTextReset() => 'reset',
    };

class _StreamingTransport implements AIAgentGatewayStreamingTransport {
  _StreamingTransport(this.script);

  /// Lo que «manda el servidor» antes de la respuesta.
  final List<AIAssistantTurnProgress> script;
  int streamed = 0;
  int whole = 0;
  Completer<void>? hold;

  @override
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  }) async {
    whole++;
    return _response();
  }

  @override
  Future<Object?> sendStreaming(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
  }) async {
    streamed++;
    script.forEach(onProgress);
    await hold?.future;
    return _response(text: 'Hay 2 cadenas disponibles.');
  }
}

void main() {
  test('el transporte lee los avisos y devuelve la misma respuesta', () async {
    late http.BaseRequest captured;
    final transport = _transport((request) async {
      captured = request;
      return _streamed(
        ': sigue\n\n'
        '${_event('status', {'label': 'Pensando…'})}'
        '${_event('reset', <String, Object?>{})}'
        '${_event('text', {'delta': 'Vendimos '})}'
        '${_event('future_event', {'anything': true})}'
        '${_event('text', {'delta': r'$450.000 ñandú.'})}'
        '${_event('result', _response())}',
      );
    });
    final seen = <String>[];

    final result = await transport.sendStreaming(
      <String, Object?>{'version': 1},
      abortTrigger: Completer<void>().future,
      onProgress: (progress) => seen.add(_describe(progress)),
    );

    expect(result, _response());
    expect(seen, <String>[
      'status:Pensando…',
      'reset',
      'text:Vendimos ',
      r'text:$450.000 ñandú.',
    ]);
    expect(captured.headers['x-vinabike-ai-stream'], '1');
    expect(captured.headers['accept'], contains('text/event-stream'));
  });

  test('sin pedirla, el transporte no pide la respuesta por partes', () async {
    late http.BaseRequest captured;
    final transport = _transport((request) async {
      captured = request;
      return _streamed(jsonEncode(_response()),
          contentType: 'application/json');
    });

    await transport.send(
      <String, Object?>{'version': 1},
      abortTrigger: Completer<void>().future,
    );

    expect(captured.headers, isNot(contains('x-vinabike-ai-stream')));
    expect(captured.headers['accept'], 'application/json');
  });

  test('un servidor que contesta entero sigue sirviendo', () async {
    final transport = _transport(
      (_) async => _streamed(
        jsonEncode(_response()),
        contentType: 'application/json',
      ),
    );
    final seen = <AIAssistantTurnProgress>[];

    final result = await transport.sendStreaming(
      <String, Object?>{'version': 1},
      abortTrigger: Completer<void>().future,
      onProgress: seen.add,
    );

    expect(result, _response());
    expect(seen, isEmpty);
  });

  test('un rechazo antes de empezar llega con su estado, como siempre',
      () async {
    final transport = _transport(
      (_) async => _streamed(
        jsonEncode(<String, Object?>{
          'error': 'Authentication required',
          'code': 'invalid_session',
        }),
        status: 401,
        contentType: 'application/json',
      ),
    );

    await expectLater(
      transport.sendStreaming(
        <String, Object?>{'version': 1},
        abortTrigger: Completer<void>().future,
        onProgress: (_) {},
      ),
      throwsA(
        isA<AIAgentGatewayException>()
            .having((error) => error.code, 'code', 'invalid_session')
            .having((error) => error.statusCode, 'status', 401),
      ),
    );
  });

  test('un error por partes es el mismo error de la respuesta entera',
      () async {
    Future<void> expectError(
      Map<String, Object?> data,
      Matcher matcher,
    ) async {
      final transport = _transport(
        (_) async => _streamed(
          '${_event('status', {'label': 'Pensando…'})}'
          '${_event('error', data)}',
        ),
      );
      await expectLater(
        transport.sendStreaming(
          <String, Object?>{'version': 1},
          abortTrigger: Completer<void>().future,
          onProgress: (_) {},
        ),
        throwsA(matcher),
      );
    }

    await expectError(
      <String, Object?>{
        'error': 'Assistant request is already running',
        'code': 'run_in_progress',
        'status': 409,
      },
      isA<AIAgentGatewayException>()
          .having((error) => error.code, 'code', 'run_in_progress')
          .having((error) => error.statusCode, 'status', 409)
          .having((error) => error.outcomeUnknown, 'ambiguous', isFalse),
    );
    await expectError(
      <String, Object?>{
        'error': 'Assistant request outcome is pending',
        'code': 'run_finalization_pending',
        'status': 503,
      },
      isA<AIAgentGatewayException>()
          .having((error) => error.code, 'code', 'run_finalization_pending')
          .having((error) => error.outcomeUnknown, 'ambiguous', isTrue),
    );
    await expectError(
      <String, Object?>{
        'error': 'private detail',
        'code': 'not a code',
        'status': 502,
      },
      isA<AIAgentGatewayException>()
          .having((error) => error.code, 'code', 'gateway_unavailable')
          .having(
            (error) => error.toString(),
            'safe text',
            isNot(contains('private detail')),
          ),
    );
  });

  test('una respuesta cortada no se sabe si terminó', () async {
    final transport = _transport(
      (_) async => _streamed(
        '${_event('status', {'label': 'Pensando…'})}'
        '${_event('text', {'delta': 'Hola'})}',
      ),
    );

    await expectLater(
      transport.sendStreaming(
        <String, Object?>{'version': 1},
        abortTrigger: Completer<void>().future,
        onProgress: (_) {},
      ),
      throwsA(
        isA<AIAgentGatewayException>()
            .having((error) => error.code, 'code', 'gateway_unavailable')
            .having((error) => error.outcomeUnknown, 'ambiguous', isTrue),
      ),
    );
  });

  test('si quien mira falla, la respuesta llega igual', () async {
    final transport = _transport(
      (_) async => _streamed(
        '${_event('text', {'delta': 'Hola'})}'
        '${_event('result', _response())}',
      ),
    );

    final result = await transport.sendStreaming(
      <String, Object?>{'version': 1},
      abortTrigger: Completer<void>().future,
      onProgress: (_) => throw StateError('panel closed'),
    );

    expect(result, _response());
  });

  test('el motor pide por partes sólo si alguien escucha', () async {
    const authority = AIAssistantTurnAuthority(
      ErpAuthorityScopeKey(userId: 'user-a', tenantId: 'tenant-a'),
      role: 'owner',
      permissions: <String>{'ai.read.operational'},
    );
    final transport = _StreamingTransport(const <AIAssistantTurnProgress>[
      AIAssistantTurnStatus('Revisando el inventario…'),
      AIAssistantTurnTextDelta('Hay 2'),
    ]);
    final engine = GatewayAIAssistantTurnEngine(
      client: AIAgentGatewayClient(transport: transport),
    );

    await engine.sendMessage('sin panel', authority: authority);
    expect(transport.whole, 1);
    expect(transport.streamed, 0);

    final seen = <String>[];
    final subscription =
        engine.turnProgress.listen((progress) => seen.add(_describe(progress)));
    final response =
        await engine.sendMessage('con panel', authority: authority);
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();

    expect(transport.streamed, 1);
    expect(seen, <String>['status:Revisando el inventario…', 'text:Hay 2']);
    expect(response.text, 'Hay 2 cadenas disponibles.');
  });

  test('la sesión muestra qué hace y el borrador, y los borra al final',
      () async {
    final transport = _StreamingTransport(const <AIAssistantTurnProgress>[
      AIAssistantTurnStatus('Revisando el inventario…'),
      AIAssistantTurnTextReset(),
      AIAssistantTurnTextDelta('Hay 2 '),
      AIAssistantTurnTextDelta('cadenas'),
    ])
      ..hold = Completer<void>();
    final session = AIAssistantSessionService(
      engineFactory: () => GatewayAIAssistantTurnEngine(
        client: AIAgentGatewayClient(transport: transport),
      ),
      usageRepositoryFactory: () => const SilentAIAssistantUsageRepository(),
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

    final sending = session.send(
      '¿tenemos cadenas?',
      services: const AIAssistantTurnServices(),
      visibleJobs: const [],
      hasVisibleJobsContext: false,
    );
    expect(session.turnStatus, 'Pensando…');
    expect(session.turnDraft, isEmpty);

    // Los avisos se dibujan juntos, a lo más cada 40 ms.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(session.turnStatus, 'Revisando el inventario…');
    expect(session.turnDraft, 'Hay 2 cadenas');
    expect(session.isSending, isTrue);

    transport.hold!.complete();
    await sending;

    expect(session.isSending, isFalse);
    expect(session.turnStatus, isNull);
    expect(session.turnDraft, isEmpty);
    expect(session.transcript.last.text, 'Hay 2 cadenas disponibles.');
  });
}
