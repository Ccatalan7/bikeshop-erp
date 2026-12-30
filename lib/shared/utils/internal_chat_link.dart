import 'package:flutter/foundation.dart';

/// Un enlace a los chats internos escrito como ruta: «Ver en el chat», un
/// aviso, un resultado del buscador, una tarjeta del asistente, un enlace
/// pegado en un mensaje, el toque de una notificación.
///
/// **La regla (dueño, 2026-12-10):** «cualquier link a chat interno, tiene
/// que ser abierto en los chats de right toolbar (no el módulo general de chat
/// que prácticamente no lo usamos)». La cumple un solo dueño,
/// `RightToolbarService`: `openChat` para quien tiene el hilo en la mano y
/// `openChatLink` para quien sólo tiene una ruta. Lo que navega por
/// `WorkspaceManager` pasa solo por ahí.
///
/// El módulo de Mensajería (`/chat`) queda para quien lo abre a propósito: el
/// menú, y «Abrir mensajería completa» o el buscador, que lo dicen en la ruta
/// ([fullPage]). Guardia: `test/unit/internal_chat_link_contract_test.dart`.
@immutable
class InternalChatLink {
  const InternalChatLink({
    this.conversationId,
    this.supplier,
    this.team = false,
    this.threadRootMessageId,
  });

  /// El hilo. Nulo si el enlace sólo pide los chats («Mensajes pendientes»).
  final String? conversationId;

  /// Si el enlace dice de qué bandeja es el hilo: `true` de proveedores. Nulo
  /// cuando no lo dice: lo decide la lista de chats.
  final bool? supplier;

  /// El enlace dice que es un chat del equipo (el aviso de un mensaje interno).
  final bool team;

  /// El mensaje raíz del hilo de respuestas que hay que abrir.
  final String? threadRootMessageId;

  static const String _path = '/chat';
  static const String _viewKey = 'view';
  static const String _fullView = 'full';

  /// Los chats a los que apunta [route], o nulo si no es un enlace a ellos:
  /// otra ruta, o el módulo abierto a propósito ([fullPage]).
  static InternalChatLink? tryParse(String? route) {
    final uri = route == null ? null : Uri.tryParse(route.trim());
    if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
    final query = uri.queryParameters;

    final String? thread;
    if (uri.path == _path) {
      if (query[_viewKey] == _fullView) return null;
      thread = _text(query['conversation']);
    } else {
      // Los archivos guardados desde un chat anotaron así su origen hasta el
      // 2026-12-10, en una ruta que el ERP nunca tuvo: «Abrir origen» caía en
      // una página de error.
      final segments = uri.pathSegments;
      if (segments.length != 3 ||
          segments[0] != 'messaging' ||
          segments[1] != 'conversations') {
        return null;
      }
      thread = _text(segments[2]);
      if (thread == null) return null;
    }

    final counterparty = _text(query['counterparty']);
    return InternalChatLink(
      conversationId: thread,
      supplier: counterparty == null ? null : counterparty == 'supplier',
      team: counterparty == 'internal',
      threadRootMessageId: _text(query['thread_root']),
    );
  }

  /// La ruta de un enlace a [conversationId].
  static String routeFor(String conversationId) =>
      Uri(path: _path, queryParameters: {'conversation': conversationId})
          .toString();

  /// [route] como módulo a página completa. Otra ruta vuelve igual.
  static String fullPage(String route) {
    final uri = Uri.tryParse(route);
    if (uri == null || uri.path != _path) return route;
    return Uri(
      path: _path,
      queryParameters: {...uri.queryParameters, _viewKey: _fullView},
    ).toString();
  }

  /// [route] como enlace para compartir: sin la marca de página completa, que
  /// es de quien la abrió. Otra ruta vuelve igual.
  static String shareable(String route) {
    final uri = Uri.tryParse(route);
    if (uri == null ||
        uri.path != _path ||
        uri.queryParameters[_viewKey] != _fullView) {
      return route;
    }
    final query = {...uri.queryParameters}..remove(_viewKey);
    return Uri(path: _path, queryParameters: query.isEmpty ? null : query)
        .toString();
  }

  static String? _text(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
