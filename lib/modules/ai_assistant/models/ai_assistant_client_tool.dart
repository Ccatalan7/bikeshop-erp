import 'package:flutter/foundation.dart';

import 'ai_agent_gateway_contracts.dart';

/// Un pedido del servidor a la app, en medio de una respuesta (2026-12-13).
///
/// Hay cosas que sólo la app puede hacer: leer el portal de un proveedor en
/// el navegador del ERP, que tiene la sesión del taller y sale por su red. El
/// servidor lo pide por la respuesta que ya está abierta (evento
/// `client_tool`), la app lo corre y deja el resultado en la base con el [id]
/// del pedido. La app nunca le contesta al servidor por otro lado.
@immutable
class AIAssistantClientToolRequest {
  const AIAssistantClientToolRequest({
    required this.id,
    required this.tool,
    required this.input,
  });

  /// Con qué id recoge el servidor el resultado.
  final String id;

  /// Qué hacer. Sólo se corre lo que esta app declaró saber hacer.
  final String tool;

  final Map<String, Object?> input;

  /// Un pedido con otra forma no es un pedido: se ignora entero.
  static AIAssistantClientToolRequest? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final tool = raw['tool'];
    final input = raw['input'];
    if (id is! String ||
        !isAIAgentGatewayOpaqueId(id) ||
        tool is! String ||
        !RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(tool) ||
        input is! Map) {
      return null;
    }
    return AIAssistantClientToolRequest(
      id: id,
      tool: tool,
      input: input.map((key, value) => MapEntry(key.toString(), value)),
    );
  }
}

/// Lo que esta app sabe hacer por su cuenta cuando el servidor se lo pide.
abstract interface class AIAssistantClientToolRunner {
  /// Los nombres que se le declaran al servidor. Vacío: no se declara nada.
  Set<String> get tools;

  /// Corre el pedido y deja su resultado donde el servidor lo recoge. Nunca
  /// lanza: lo que no se pudo hacer también es un resultado.
  Future<void> run(AIAssistantClientToolRequest request);
}
