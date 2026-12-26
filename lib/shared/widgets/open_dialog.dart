import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/workspace_manager.dart';

/// Un diálogo, una hoja o un menú abierto, en la app o en cualquiera de sus
/// pestañas: alguien dejó una pregunta a medio contestar, y reiniciar o
/// recargar la botaría.
bool hasDialogOpen(BuildContext context) {
  bool onTop(NavigatorState? navigator) {
    Route<dynamic>? top;
    // Se detiene en la primera: mira la de encima sin cerrar ninguna.
    navigator?.popUntil((route) {
      top = route;
      return true;
    });
    return top is PopupRoute;
  }

  if (onTop(Navigator.maybeOf(context, rootNavigator: true))) return true;
  final workspaces =
      context.read<WorkspaceManager?>()?.workspaces ?? const <Workspace>[];
  return workspaces.any(
    (workspace) => onTop(
      workspace.router?.routerDelegate.navigatorKey.currentState,
    ),
  );
}
