import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'workspace_manager.dart';

/// Le dice a una pestaña qué página muestra su navegador.
///
/// go_router no lo cuenta por sí solo: `RouteMatchList.uri` es la página de
/// abajo, y ni abrir otra encima con `push` ni cerrarla la cambian. La pestaña
/// miraba esa dirección, y al cerrar una ficha se quedaba con su nombre, su
/// enlace para compartir, su «atrás» y con lo que el asistente cree abierto
/// (2026-12-29).
class WorkspacePageTracker {
  WorkspacePageTracker({
    required this.manager,
    required this.workspaceId,
    required this.router,
  }) : _open = workspaceOpenPages(router) {
    router.routerDelegate.addListener(_changed);
  }

  final WorkspaceManager manager;
  final String workspaceId;
  final GoRouter router;
  List<String> _open;
  bool _disposed = false;

  /// La página que se ve; vacía mientras el navegador no abre la primera.
  String get shown => workspaceOpenPages(router).last;

  void _changed() {
    final before = _open;
    final now = workspaceOpenPages(router);
    if (_disposed || now.last.isEmpty || listEquals(before, now)) return;
    _open = now;

    final fallback = manager.handleWorkspacePagesChange(
      workspaceId,
      before: before,
      now: now,
    );
    if (fallback == null || fallback == now.last) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && shown != fallback) router.go(fallback);
    });
  }

  void dispose() {
    _disposed = true;
    router.routerDelegate.removeListener(_changed);
  }
}
