import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/config/supabase_config.dart';
import '../../../shared/services/supabase_functions_region.dart';
import '../models/ai_agent_gateway_contracts.dart';
import '../models/ai_assistant_answer_blocks.dart';
import '../models/ai_assistant_client_tool.dart';
import '../models/ai_assistant_turn_contracts.dart';
import '../models/ai_assistant_usage.dart';

const int _maxGatewayResponseBytes = 128 * 1024;

/// La respuesta por partes repite el texto en trozos con su marco antes de
/// la respuesta final, que sigue acotada por [_maxGatewayResponseBytes].
const int _maxGatewayStreamBytes = 1024 * 1024;

/// Un aviso de estado es una frase corta escrita por el servidor.
const int _maxStatusLabelLength = 80;

class AIAgentGatewayException implements Exception {
  const AIAgentGatewayException({
    required this.code,
    this.statusCode,
    this.outcomeUnknown = false,
    this.quota,
  });

  final String code;
  final int? statusCode;
  final AIAssistantQuota? quota;

  /// La conversación y Compras reciben el mismo rechazo, incluso cuando el
  /// servidor anterior sólo informa el código.
  String? get quotaNotice => code == 'assistant_quota_exceeded'
      ? quota?.notice ??
          'Se alcanzó el límite de preguntas. Vuelve a intentar en unos minutos.'
      : null;

  /// True only when the transport cannot prove whether the server admitted or
  /// completed the request. A retry must reuse the same clientRequestId.
  final bool outcomeUnknown;

  @override
  String toString() => 'AI agent gateway request failed ($code)';
}

class AIAssistantQuota {
  const AIAssistantQuota._(this.shop, this.concurrent, this.retryAt);

  final bool shop;
  final bool concurrent;
  final DateTime? retryAt;

  static AIAssistantQuota? _read(Object? value) {
    if (value is! Map) return null;
    final scope = value['scope'];
    final kind = value['kind'];
    if (scope != 'user' && scope != 'tenant') return null;
    if (kind != 'requests' && kind != 'concurrency') return null;
    final raw = value['retryAt'];
    final time = kind == 'requests' && raw is String && raw.endsWith('Z')
        ? DateTime.tryParse(raw)?.toLocal()
        : null;
    return AIAssistantQuota._(scope == 'tenant', kind == 'concurrency', time);
  }

  String get notice {
    if (concurrent) {
      final who = shop ? 'El taller tiene' : 'Tienes';
      return '$who el máximo de preguntas en curso. Vuelve a preguntar cuando termine una.';
    }
    final who = shop ? 'El taller alcanzó' : 'Alcanzaste';
    final time = retryAt;
    final when =
        time == null ? 'en cinco minutos' : 'a las ${formatClock(time)}';
    return '$who el límite de preguntas de estos cinco minutos. Vuelve a preguntar $when.';
  }
}

AIAgentGatewayException _gatewayFailure(Object? decoded, int status) {
  final code = _safeErrorCode(decoded) ?? _codeForStatus(status);
  return AIAgentGatewayException(
    code: code,
    statusCode: status,
    quota: status == 429 && code == 'assistant_quota_exceeded' && decoded is Map
        ? AIAssistantQuota._read(decoded['quota'])
        : null,
    // An admitted but unconfirmed run must reuse its clientRequestId.
    // Approval actions have their own stable clientActionId.
    outcomeUnknown:
        code == 'run_finalization_pending' || code == 'approval_unavailable',
  );
}

abstract interface class AIAgentGatewayTransport {
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  });
}

/// A transport that can also ask for the streamed answer (2026-12-05): the
/// server tells what it is doing and sends the text while it is written, and
/// then the same final body [AIAgentGatewayTransport.send] would return.
abstract interface class AIAgentGatewayStreamingTransport
    implements AIAgentGatewayTransport {
  Future<Object?> sendStreaming(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
  });
}

/// A streaming transport that can also carry the server's requests to the app
/// (2026-12-13): it declares what the app can do on its own and hands over
/// each `client_tool` event while the answer is still being written.
abstract interface class AIAgentGatewayClientToolTransport
    implements AIAgentGatewayStreamingTransport {
  Future<Object?> sendStreamingWithClientTools(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
    required Set<String> clientTools,
    required void Function(AIAssistantClientToolRequest request) onClientTool,
  });
}

class SupabaseAIAgentGatewayTransport
    implements AIAgentGatewayClientToolTransport {
  SupabaseAIAgentGatewayTransport({
    String supabaseUrl = SupabaseConfig.url,
    String publishableKey = SupabaseConfig.publishableKey,
    Future<String?> Function()? accessTokenProvider,
    http.Client Function()? httpClientFactory,
    Duration timeout = const Duration(seconds: 95),
  })  : _endpoint = _gatewayEndpoint(supabaseUrl),
        _publishableKey = _requiredSecret(publishableKey),
        _accessTokenProvider = accessTokenProvider ?? _currentAccessToken,
        _httpClientFactory = httpClientFactory ?? http.Client.new,
        _timeout = timeout;

  final Uri _endpoint;
  final String _publishableKey;
  final Future<String?> Function() _accessTokenProvider;
  final http.Client Function() _httpClientFactory;
  final Duration _timeout;

  @override
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  }) =>
      _post(body, abortTrigger: abortTrigger);

  @override
  Future<Object?> sendStreaming(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
  }) =>
      _post(body, abortTrigger: abortTrigger, onProgress: onProgress);

  @override
  Future<Object?> sendStreamingWithClientTools(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
    required Set<String> clientTools,
    required void Function(AIAssistantClientToolRequest request) onClientTool,
  }) =>
      _post(
        body,
        abortTrigger: abortTrigger,
        onProgress: onProgress,
        clientTools: clientTools,
        onClientTool: onClientTool,
      );

  Future<Object?> _post(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    void Function(AIAssistantTurnProgress progress)? onProgress,
    Set<String> clientTools = const <String>{},
    void Function(AIAssistantClientToolRequest request)? onClientTool,
  }) async {
    final token = (await _accessTokenProvider())?.trim();
    if (token == null || token.isEmpty) {
      throw const AIAgentGatewayException(
        code: 'invalid_session',
        statusCode: 401,
      );
    }

    final timeoutCompleter = Completer<void>();
    final timeoutTimer = Timer(_timeout, timeoutCompleter.complete);
    final request = http.AbortableRequest(
      'POST',
      _endpoint,
      abortTrigger: Future.any<void>(<Future<void>>[
        abortTrigger,
        timeoutCompleter.future,
      ]),
    )
      ..headers.addAll(<String, String>{
        'Authorization': 'Bearer $token',
        'apikey': _publishableKey,
        'Content-Type': 'application/json',
        'Accept': onProgress == null
            ? 'application/json'
            : 'text/event-stream, application/json',
        // Capability negotiation keeps older strict card decoders compatible
        // while desktop, mobile and web clients roll forward independently.
        'x-vinabike-ai-result-lists': '1',
        'x-vinabike-ai-structured-clarifications': '1',
        // Adjunta pantallazos y dibuja el bloque «Revisado»
        // (20261213010000): el servidor sube el tope del cuerpo y le pide
        // al modelo ese cierre.
        'x-vinabike-ai-screenshots': '1',
        // Dibuja una tabla Markdown en el chat (2026-12-14): el servidor le
        // permite al modelo comparar en una.
        'x-vinabike-ai-tables': '1',
        // Y las piezas que sabe poner dentro de la respuesta: opciones para
        // tocar, un gráfico, un mensaje listo, el pedido y «Hoy» (2026-12-16).
        // La tarjeta para confirmar un evento sólo se envía si la app
        // reconoce también su destino en Compras.
        'x-vinabike-ai-pieces':
            [...aiAssistantAnswerPieces, 'stock_event'].join(','),
        if (onProgress != null) 'x-vinabike-ai-stream': '1',
        // Lo que esta app sabe hacer por su cuenta (leer el portal de un
        // proveedor en el navegador del ERP). Sólo vale con la respuesta por
        // partes: por ahí llega el pedido.
        if (onProgress != null &&
            onClientTool != null &&
            clientTools.isNotEmpty)
          'x-vinabike-ai-client-tools':
              (clientTools.toList()..sort()).join(','),
      })
      ..body = jsonEncode(body);

    final client = _httpClientFactory();
    try {
      final response = await client.send(request);
      // Un servidor que no conoce la forma por partes, o un rechazo antes de
      // empezar (sesión, permisos, cuerpo), contesta el JSON de siempre.
      if (onProgress != null &&
          response.statusCode == 200 &&
          _isEventStream(response)) {
        return await _readEventStream(response, onProgress, onClientTool);
      }
      final bytes = await _readBoundedResponse(response);
      final decoded = _decodeJson(bytes);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _gatewayFailure(decoded, response.statusCode);
      }
      return decoded;
    } on http.RequestAbortedException {
      if (timeoutCompleter.isCompleted) {
        throw const AIAgentGatewayException(
          code: 'request_timeout',
          statusCode: 504,
          outcomeUnknown: true,
        );
      }
      throw const AIAgentGatewayException(
        code: 'request_aborted',
        outcomeUnknown: true,
      );
    } on AIAgentGatewayException {
      rethrow;
    } catch (_) {
      throw const AIAgentGatewayException(
        code: 'gateway_unavailable',
        outcomeUnknown: true,
      );
    } finally {
      timeoutTimer.cancel();
      client.close();
    }
  }

  static Future<String?> _currentAccessToken() async =>
      Supabase.instance.client.auth.currentSession?.accessToken;
}

class AIAgentGatewayClient {
  AIAgentGatewayClient({AIAgentGatewayTransport? transport})
      : _transport = transport ?? SupabaseAIAgentGatewayTransport();

  final AIAgentGatewayTransport _transport;

  Future<AIAgentGatewayResponse> complete(
    AIAgentGatewayRequest request, {
    required Future<void> abortTrigger,
    void Function(AIAssistantTurnProgress progress)? onProgress,
    AIAssistantClientToolRunner? clientToolRunner,
  }) async {
    final transport = _transport;
    final tools = clientToolRunner?.tools ?? const <String>{};
    final Object? raw;
    if (clientToolRunner != null &&
        tools.isNotEmpty &&
        transport is AIAgentGatewayClientToolTransport) {
      // Con algo que la app sabe hacer, la respuesta va siempre por partes:
      // por ahí llega el pedido, haya o no un panel mirando.
      raw = await transport.sendStreamingWithClientTools(
        request.toJson(),
        abortTrigger: abortTrigger,
        onProgress: onProgress ?? (_) {},
        clientTools: tools,
        onClientTool: (clientRequest) {
          if (!tools.contains(clientRequest.tool)) return;
          // No se espera: la respuesta sigue escribiéndose mientras la app
          // trabaja, y el servidor recoge el resultado de la base.
          unawaited(
            clientToolRunner.run(clientRequest).catchError((Object _) {}),
          );
        },
      );
    } else if (onProgress != null &&
        transport is AIAgentGatewayStreamingTransport) {
      raw = await transport.sendStreaming(
        request.toJson(),
        abortTrigger: abortTrigger,
        onProgress: onProgress,
      );
    } else {
      raw = await transport.send(request.toJson(), abortTrigger: abortTrigger);
    }
    if (raw is! Map) throw const AIAgentGatewayContractException();
    return AIAgentGatewayResponse.fromJson(
      raw.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  Future<List<AIAssistantModelOption>> fetchModels({
    required Future<void> abortTrigger,
  }) async {
    final raw = await _transport.send(
      const AIAgentGatewayModelsRequest().toJson(),
      abortTrigger: abortTrigger,
    );
    return decodeAIAgentGatewayModels(raw);
  }

  Future<AIAgentGatewayApprovalResponse> resolveApproval(
    AIAgentGatewayApprovalRequest request, {
    required Future<void> abortTrigger,
  }) async {
    final raw = await _transport.send(
      request.toJson(),
      abortTrigger: abortTrigger,
    );
    if (raw is! Map) throw const AIAgentGatewayContractException();
    return AIAgentGatewayApprovalResponse.fromJson(
      raw.map((key, value) => MapEntry(key.toString(), value)),
    );
  }
}

bool _isEventStream(http.StreamedResponse response) =>
    (response.headers['content-type'] ?? '').toLowerCase().startsWith(
          'text/event-stream',
        );

/// Lee la respuesta por partes: avisa cada `status`, `text` y `reset`, y
/// devuelve el cuerpo de `result`, el mismo de la forma entera. Un `error`
/// es el mismo error que la forma entera habría devuelto con ese estado.
Future<Object?> _readEventStream(
  http.StreamedResponse response,
  void Function(AIAssistantTurnProgress progress) onProgress,
  void Function(AIAssistantClientToolRequest request)? onClientTool,
) async {
  var total = 0;
  String? event;
  final data = StringBuffer();
  var hasData = false;
  final lines = response.stream
      .map((chunk) {
        total += chunk.length;
        if (total > _maxGatewayStreamBytes) {
          throw const AIAgentGatewayException(
            code: 'response_too_large',
            outcomeUnknown: true,
          );
        }
        return chunk;
      })
      .transform(const Utf8Decoder())
      .transform(const LineSplitter());
  await for (final line in lines) {
    if (line.isEmpty) {
      final name = event;
      final payload = data.toString();
      event = null;
      data.clear();
      final complete = hasData;
      hasData = false;
      if (name == null || !complete) continue;
      final result = _dispatchStreamEvent(
        name,
        payload,
        onProgress,
        onClientTool,
      );
      if (result != null) return result;
      continue;
    }
    if (line.startsWith(':')) continue;
    if (line.startsWith('event:')) {
      event = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      if (hasData) data.write('\n');
      data.write(line.substring(5).replaceFirst(RegExp(r'^ '), ''));
      hasData = true;
      if (data.length > _maxGatewayResponseBytes) {
        throw const AIAgentGatewayException(
          code: 'response_too_large',
          outcomeUnknown: true,
        );
      }
    }
  }
  // Se cortó sin respuesta ni error: no se sabe si el servidor terminó.
  throw const AIAgentGatewayException(
    code: 'gateway_unavailable',
    outcomeUnknown: true,
  );
}

/// Devuelve el cuerpo final cuando el evento es `result`; null en los demás.
Object? _dispatchStreamEvent(
  String name,
  String payload,
  void Function(AIAssistantTurnProgress progress) onProgress,
  void Function(AIAssistantClientToolRequest request)? onClientTool,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(payload);
  } catch (_) {
    throw const AIAgentGatewayException(
      code: 'invalid_response',
      outcomeUnknown: true,
    );
  }
  switch (name) {
    case 'result':
      return decoded;
    case 'error':
      final status = decoded is Map ? decoded['status'] : null;
      final statusCode =
          status is int && status >= 400 && status < 600 ? status : 502;
      throw _gatewayFailure(decoded, statusCode);
    case 'status':
      final label = decoded is Map ? decoded['label'] : null;
      if (label is String &&
          label.trim().isNotEmpty &&
          label.length <= _maxStatusLabelLength) {
        _notify(onProgress, AIAssistantTurnStatus(label.trim()));
      }
      return null;
    case 'text':
      final delta = decoded is Map ? decoded['delta'] : null;
      if (delta is String && delta.isNotEmpty) {
        _notify(onProgress, AIAssistantTurnTextDelta(delta));
      }
      return null;
    case 'reset':
      _notify(onProgress, const AIAssistantTurnTextReset());
      return null;
    case 'client_tool':
      // Un pedido a la app. Correrlo nunca puede romper la respuesta: lo
      // lanza quien escucha y aquí sólo se entrega.
      final request = AIAssistantClientToolRequest.fromJson(decoded);
      if (request != null && onClientTool != null) {
        try {
          onClientTool(request);
        } catch (_) {
          // La respuesta sigue; el servidor dirá que esa lectura no llegó.
        }
      }
      return null;
    default:
      // Un evento nuevo del servidor no rompe a una app que no lo conoce.
      return null;
  }
}

/// Mostrar el avance nunca puede romper la respuesta.
void _notify(
  void Function(AIAssistantTurnProgress progress) onProgress,
  AIAssistantTurnProgress progress,
) {
  try {
    onProgress(progress);
  } catch (_) {
    // El panel se cerró o falló al dibujar: la respuesta sigue igual.
  }
}

Future<Uint8List> _readBoundedResponse(http.StreamedResponse response) async {
  final builder = BytesBuilder(copy: false);
  var count = 0;
  await for (final chunk in response.stream) {
    count += chunk.length;
    if (count > _maxGatewayResponseBytes) {
      throw const AIAgentGatewayException(
        code: 'response_too_large',
        outcomeUnknown: true,
      );
    }
    builder.add(chunk);
  }
  return builder.takeBytes();
}

Object? _decodeJson(Uint8List bytes) {
  try {
    return jsonDecode(utf8.decode(bytes, allowMalformed: false));
  } catch (_) {
    throw const AIAgentGatewayException(
      code: 'invalid_response',
      outcomeUnknown: true,
    );
  }
}

String? _safeErrorCode(Object? value) {
  if (value is! Map) return null;
  final code = value['code'];
  if (code is! String || !RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(code)) {
    return null;
  }
  return code;
}

String _codeForStatus(int status) => switch (status) {
      401 => 'invalid_session',
      403 => 'forbidden',
      408 || 504 => 'request_timeout',
      429 => 'rate_limited',
      _ => 'gateway_unavailable',
    };

Uri _gatewayEndpoint(String rawBaseUrl) {
  final base = Uri.tryParse(rawBaseUrl.trim());
  if (base == null || !base.hasAuthority) {
    throw ArgumentError('A valid Supabase URL is required.');
  }
  final local = const <String>{
    'localhost',
    '127.0.0.1',
    '::1',
  }.contains(base.host.toLowerCase());
  if (base.scheme != 'https' && !(local && base.scheme == 'http')) {
    throw ArgumentError('Supabase URL must use HTTPS.');
  }
  // Al lado de la base: el asistente lee de ella en cada herramienta, y este
  // cliente no pasa por el del ERP, que lo pide para las demás funciones.
  return base.replace(
    path:
        '${base.path.replaceFirst(RegExp(r'/$'), '')}/functions/v1/ai-agent-gateway',
    queryParameters: const {
      kSupabaseFunctionsRegionParameter: kSupabaseFunctionsRegion,
    },
    fragment: null,
  );
}

String _requiredSecret(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw ArgumentError('Supabase publishable key is required.');
  }
  return normalized;
}
