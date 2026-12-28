import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../services/return_navigation.dart';
import '../services/workspace_manager.dart';
import '../utils/responsive_viewport.dart';

/// Cómo se sale de una página web en el teléfono, donde no hay barra de
/// pestañas: se cierra y deja como estaba la pantalla desde la que se abrió,
/// esté debajo de ella o en otra pestaña. Nulo si no hay a dónde volver, y
/// siempre en escritorio, que tiene sus pestañas a la vista.
VoidCallback? webPageLeave(BuildContext context) {
  if (!ResponsiveViewport.usesCompactShell(context)) return null;
  if (ReturnNavigation.canReturn(context)) {
    return () => ReturnNavigation.close(context, fallbackRoute: '/dashboard');
  }
  final tab = context.read<Workspace?>();
  if (tab == null ||
      !context.select<WorkspaceManager, bool>(
          (tabs) => tabs.canReturnToOpener(tab))) {
    return null;
  }
  return () => unawaited(context.read<WorkspaceManager>().returnToOpener(tab));
}

/// El «atrás» del teléfono en una página web: retrocede dentro del sitio y,
/// cuando ya no queda a dónde, vuelve a la pantalla desde la que se abrió.
class WebPageBack extends StatelessWidget {
  const WebPageBack({
    super.key,
    required this.canGoBack,
    required this.goBack,
    required this.onLeave,
    required this.child,
  });

  /// Lo último que se supo del sitio; [goBack] lo comprueba al apretar.
  final bool canGoBack;

  /// Retrocede en el sitio. Contesta falso si ya estaba en su primera página.
  final Future<bool> Function() goBack;
  final VoidCallback? onLeave;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: onLeave == null &&
            !(canGoBack && ResponsiveViewport.usesCompactShell(context)),
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (!await goBack() && context.mounted) onLeave?.call();
        },
        child: child,
      );
}
