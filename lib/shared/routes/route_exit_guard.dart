import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// La pregunta de una página con algo sin guardar antes de que una navegación
/// la saque de su ruta.
///
/// go_router llama el `onExit` de una ruta con cualquier navegación que la
/// saca, no sólo al volver atrás: la barra lateral, un aviso, un enlace, un
/// `context.go`. El `PopScope` de una página sólo ve el «atrás». La ruta le
/// pasa a su página una llave (`(alcance, state.pageKey)`), la página registra
/// aquí su pregunta con esa llave y el `onExit` de la ruta la consulta.
///
/// **Por qué (2026-11-30).** La pega nueva no tenía esta pregunta: el cliente y
/// la bici se guardan apenas se crean dentro de ella, con su aviso verde, pero
/// la pega recién con «Guardar». Salir por la barra lateral la botaba sin
/// decir nada, y al abrirla otra vez el borrador sólo devolvía el texto. Así se
/// perdieron las pegas de tres clientes el 27 y el 28 de noviembre.
///
/// Si la pregunta falla, no se sale: perder lo escrito por un error de la
/// pregunta es peor que quedarse en la página.
///
/// **Cambiar de ancho no es salir (2026-12-17).** Al achicar la ventana o girar
/// una tableta, el Router se monta en otra parte del árbol y go_router relee la
/// misma ruta mientras se arma el cuadro. Para él, una página abierta con `push`
/// sale y vuelve a entrar: abría la pregunta sin que nadie se fuera. Nadie navega
/// a mitad de un cuadro, así que ahí no se pregunta y la página se queda.
class RouteExitGuard {
  RouteExitGuard._();

  static final Map<Object, _RouteExitRegistration> _handlers =
      <Object, _RouteExitRegistration>{};

  /// [owner] se compara por identidad: una página que reemplaza a otra con la
  /// misma llave queda registrada, y el `dispose` de la anterior no la borra.
  static void register(
    Object scope,
    Object owner,
    Future<bool> Function() handler,
  ) {
    _handlers[scope] = _RouteExitRegistration(owner: owner, handler: handler);
  }

  static void unregister(Object scope, Object owner) {
    final registration = _handlers[scope];
    if (registration == null || !identical(registration.owner, owner)) return;
    _handlers.remove(scope);
  }

  /// `true` si se puede salir: nadie registró pregunta para [scope] o la
  /// página dijo que sí.
  static Future<bool> canExit(Object scope) async {
    final handler = _handlers[scope]?.handler;
    if (handler == null) return true;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return false;
    }
    try {
      return await handler();
    } catch (error, stackTrace) {
      debugPrint('Route exit guard failed closed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  @visibleForTesting
  static bool isRegistered(Object scope) => _handlers.containsKey(scope);
}

class _RouteExitRegistration {
  const _RouteExitRegistration({required this.owner, required this.handler});

  final Object owner;
  final Future<bool> Function() handler;
}
