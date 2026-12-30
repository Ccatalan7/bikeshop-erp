import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Qué parte de la app le pregunta a Claude. Queda anotada junto al costo de cada
/// llamada, y así se sabe quién gasta (`just db-claude`). Los mismos códigos están en
/// `supabase/functions/gemini-proxy/usage_ledger.ts`.
enum AiTask {
  /// Una publicación de AliExpress abierta en el navegador del ERP.
  aliexpressListing('aliexpress_listing'),

  /// El asistente antiguo, sin el servidor de hoy.
  appAssistant('app_assistant'),

  /// Los movimientos de una cartola.
  bankStatement('bank_statement'),

  /// El relato del diagnóstico de un trabajo.
  jobText('job_text'),

  /// La respuesta que se propone a un correo.
  mailReply('mail_reply'),

  /// El comprobante de un despacho.
  orderShipment('order_shipment'),

  /// Si un producto ya está en el catálogo.
  productMatch('product_match'),

  /// El nombre de un producto, de su foto.
  productName('product_name'),

  /// Qué muestra la foto de un producto.
  productPhoto('product_photo'),

  /// La descripción de un producto para la tienda.
  productText('product_text'),

  /// Las especificaciones que trae el catálogo de un proveedor.
  supplierSpecs('supplier_specs');

  const AiTask(this.code);

  final String code;
}

class GeminiProxyFunctionCall {
  const GeminiProxyFunctionCall({
    required this.name,
    required this.args,
  });

  final String name;
  final Map<String, dynamic> args;

  factory GeminiProxyFunctionCall.fromJson(Map<String, dynamic> json) {
    final rawArgs = json['args'];
    return GeminiProxyFunctionCall(
      name: (json['name'] ?? '').toString(),
      args: rawArgs is Map
          ? Map<String, dynamic>.from(rawArgs)
          : const <String, dynamic>{},
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'args': args,
      };
}

class GeminiProxyGenerateResult {
  const GeminiProxyGenerateResult({
    required this.text,
    required this.functionCalls,
    this.finishReason,
  });

  final String text;
  final List<GeminiProxyFunctionCall> functionCalls;
  final String? finishReason;
}

class GeminiProxyException implements Exception {
  const GeminiProxyException({
    required this.message,
    this.statusCode,
    this.functionStatus,
    this.apiStatus,
    this.proxyCode,
    this.providerFieldPaths = const <String>[],
    this.details,
  });

  final String message;
  final int? statusCode;
  final int? functionStatus;
  final String? apiStatus;
  final String? proxyCode;
  final List<String> providerFieldPaths;
  final Object? details;

  bool get isAuthenticationError => functionStatus == 401 || statusCode == 401;

  bool get isConfigurationError =>
      statusCode == 500 && message.toLowerCase().contains('not configured');

  /// Claude se detuvo por plata y ningún reintento lo arregla: se acabó el
  /// crédito del mes ([isCreditExhausted]) o el ERP llegó a su tope de gasto
  /// del mes ([isSpendLimitReached]). `gemini-proxy` lo dice con su código
  /// desde el 2026-12-05.
  ///
  /// Hasta el 2026-12-04 esto era la cuenta de Gemini sin saldo (un 402 de
  /// Google en el cuerpo del proxy; 2026-11-06: ocho días con toda la IA del
  /// ERP detenida, y cada pantalla decía otra cosa). Gemini ya no existe en
  /// el ERP. Un 402 de la propia función sin código es la facturación de
  /// Supabase, y no entra aquí.
  bool get isOutOfCredit => isCreditExhausted || isSpendLimitReached;

  bool get isCreditExhausted => proxyCode == 'provider_credit_exhausted';

  bool get isSpendLimitReached => proxyCode == 'provider_spend_limit_reached';

  /// Lo que se dice cuando Claude se detuvo por plata.
  String get outOfCreditText =>
      isSpendLimitReached ? spendLimitMessage : outOfCreditMessage;

  /// Lo que lee el operador. Toda pantalla que muestre una falla de la IA usa
  /// estas palabras, para que la misma causa se lea igual en todas.
  String get userMessage {
    if (isOutOfCredit) return outOfCreditText;
    if (isAuthenticationError) {
      return 'Tu sesión venció. Vuelve a iniciar sesión e intenta de nuevo.';
    }
    if (isConfigurationError) {
      return 'La IA no está configurada en el servidor.';
    }
    if (statusCode == 429) {
      return 'La IA está al límite de consultas por minuto. Intenta de nuevo '
          'en un minuto.';
    }
    if (isTransient) {
      return 'La IA no respondió. Intenta de nuevo en unos segundos.';
    }
    return 'La IA no pudo responder.';
  }

  static const String outOfCreditMessage =
      'Se acabó el crédito de Claude de este mes. La IA del ERP vuelve cuando '
      'llega el crédito nuevo, o antes si quien administra el taller compra '
      'créditos en la Consola de Claude.';

  static const String spendLimitMessage =
      'El ERP llegó a su tope de gasto en Claude de este mes. La IA vuelve el '
      'día 1, o antes si quien administra el taller sube el tope en la '
      'Consola de Claude.';

  bool get isTransient {
    // Sin saldo no hay reintento que sirva: tres intentos sólo hacen esperar.
    if (isAuthenticationError || isConfigurationError || isOutOfCredit) {
      return false;
    }

    final status = statusCode;
    if (status != null &&
        const {408, 429, 500, 502, 503, 504}.contains(status)) {
      return true;
    }

    final lower = message.toLowerCase();
    return lower.contains('unavailable') ||
        lower.contains('high demand') ||
        lower.contains('overloaded') ||
        lower.contains('rate limit') ||
        lower.contains('quota');
  }

  @override
  String toString() {
    final status = statusCode != null ? 'statusCode: $statusCode, ' : '';
    final api = apiStatus != null ? 'apiStatus: $apiStatus, ' : '';
    final proxy = proxyCode != null ? 'proxyCode: $proxyCode, ' : '';
    return 'GeminiProxyException($status$api$proxy'
        'message: $message)';
  }
}

class GeminiProxyService {
  GeminiProxyService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  static const int _maxAttempts = 3;

  Future<GeminiProxyGenerateResult> generateContent({
    required AiTask task,
    required String model,
    required List<Map<String, dynamic>> contents,
    Map<String, dynamic>? systemInstruction,
    List<Map<String, dynamic>> tools = const [],
    Map<String, dynamic>? generationConfig,
  }) async {
    final data = await _invoke('generate-content', {
      'task': task.code,
      'model': model,
      'contents': contents,
      if (systemInstruction != null) 'systemInstruction': systemInstruction,
      if (tools.isNotEmpty) 'tools': tools,
      if (generationConfig != null) 'generationConfig': generationConfig,
    });

    final rawFunctionCalls = data['functionCalls'];
    final functionCalls = rawFunctionCalls is List
        ? rawFunctionCalls
            .whereType<Map>()
            .map((item) => GeminiProxyFunctionCall.fromJson(
                Map<String, dynamic>.from(item)))
            .toList(growable: false)
        : const <GeminiProxyFunctionCall>[];

    return GeminiProxyGenerateResult(
      text: (data['text'] ?? '').toString(),
      functionCalls: functionCalls,
      finishReason: data['finishReason']?.toString(),
    );
  }

  Future<String> generateText({
    required AiTask task,
    required String prompt,
    required String model,
  }) async {
    final result = await generateContent(
      task: task,
      model: model,
      contents: [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ],
    );

    final text = result.text.trim();
    if (text.isEmpty) {
      throw StateError('Empty AI response');
    }
    return text;
  }

  Future<Map<String, dynamic>> _invoke(
    String action,
    Map<String, dynamic> payload,
  ) async {
    GeminiProxyException? lastError;

    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      try {
        return await _invokeOnce(action, payload);
      } on GeminiProxyException catch (error) {
        lastError = error;
        final shouldRetry = error.isTransient && attempt < _maxAttempts - 1;
        if (!shouldRetry) {
          rethrow;
        }

        final delay = Duration(milliseconds: 700 * (1 << attempt));
        if (kDebugMode) {
          debugPrint(
            'Gemini proxy transient error; retrying after a safe backoff.',
          );
        }
        await Future.delayed(delay);
      }
    }

    throw lastError ??
        const GeminiProxyException(message: 'Unknown Gemini proxy error');
  }

  Future<Map<String, dynamic>> _invokeOnce(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        'gemini-proxy',
        body: {
          'action': action,
          ...payload,
        },
      );
    } on FunctionException catch (error) {
      throw _exceptionFromFunctionException(error);
    }

    final data = response.data;
    if (response.status < 200 || response.status >= 300) {
      throw _exceptionFromProxyPayload(response.status, data);
    }

    if (data is Map<String, dynamic>) {
      return data;
    }

    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }

    if (kDebugMode) {
      debugPrint('Gemini proxy returned an invalid response shape.');
    }
    throw const GeminiProxyException(
      message: 'Invalid response from Gemini proxy',
    );
  }

  GeminiProxyException _exceptionFromFunctionException(
    FunctionException error,
  ) {
    return _exceptionFromProxyPayload(
      error.status,
      error.details,
      fallbackReason: error.reasonPhrase,
    );
  }

  GeminiProxyException _exceptionFromProxyPayload(
    int functionStatus,
    Object? data, {
    String? fallbackReason,
  }) {
    final map = _asStringKeyMap(data);
    final rawMessage = map?['error']?.toString() ??
        data?.toString() ??
        fallbackReason ??
        'Unknown Gemini proxy error';
    final message = _cleanProxyErrorMessage(rawMessage);
    final upstreamStatus = _asInt(map?['upstreamStatus']) ??
        _asInt(map?['upstreamCode']) ??
        _parseStatusFromMessage(rawMessage);
    final apiStatus = map?['upstreamStatusText']?.toString() ??
        _parseApiStatusFromMessage(rawMessage);
    final providerFieldPaths = map?['providerFieldPaths'] is List
        ? (map!['providerFieldPaths'] as List)
            .whereType<String>()
            .where(
                (path) => RegExp(r'^[A-Za-z0-9_.\[\]-]{1,160}$').hasMatch(path))
            .take(10)
            .toList(growable: false)
        : const <String>[];

    return GeminiProxyException(
      message: message.isEmpty ? 'Unknown Gemini proxy error' : message,
      statusCode: upstreamStatus ?? functionStatus,
      functionStatus: functionStatus,
      apiStatus: apiStatus,
      proxyCode: map?['code']?.toString(),
      providerFieldPaths: providerFieldPaths,
      details: data,
    );
  }

  Map<String, dynamic>? _asStringKeyMap(Object? data) {
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return null;
  }

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  int? _parseStatusFromMessage(String message) {
    final patterns = [
      RegExp(r'Gemini API error:\s*(\d{3})'),
      RegExp(r'"code"\s*:\s*(\d{3})'),
      RegExp(r'\bcode\s*:\s*(\d{3})'),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(message);
      if (match != null) {
        return int.tryParse(match.group(1) ?? '');
      }
    }
    return null;
  }

  String? _parseApiStatusFromMessage(String message) {
    final jsonStyle = RegExp(r'"status"\s*:\s*"([^"]+)"').firstMatch(message);
    if (jsonStyle != null) {
      return jsonStyle.group(1);
    }

    final plainStyle = RegExp(r'\bstatus\s*:\s*([A-Z_]+)').firstMatch(message);
    return plainStyle?.group(1);
  }

  String _cleanProxyErrorMessage(String message) {
    final trimmed = message.trim();
    final jsonStart = trimmed.indexOf('{');
    if (jsonStart != -1) {
      try {
        final decoded = jsonDecode(trimmed.substring(jsonStart));
        if (decoded is Map) {
          final nestedMessage = decoded['message']?.toString().trim();
          if (nestedMessage != null && nestedMessage.isNotEmpty) {
            return nestedMessage;
          }
        }
      } catch (_) {
        // Fall through to the plain text cleanup below.
      }
    }

    return trimmed
        .replaceFirst(RegExp(r'^Gemini API error:\s*\d{3}\s*'), '')
        .trim();
  }
}
