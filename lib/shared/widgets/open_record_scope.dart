import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../services/workspace_manager.dart';

/// Dice qué registro se ve dentro de otra página: la factura al lado de su
/// lista, el trabajo en el panel de la tabla. La ruta de la pestaña no lo
/// nombra, y quien pregunta qué hay abierto (la lista para citar en el
/// asistente) lo lee en [Workspace.shownRoutes].
///
/// Envuelve la ficha, no la página: aparece y se va con ella.
class OpenRecordScope extends StatefulWidget {
  const OpenRecordScope({super.key, required this.route, required this.child});

  /// La ruta de su ficha completa; null si todavía no hay un registro.
  final String? route;
  final Widget child;

  @override
  State<OpenRecordScope> createState() => _OpenRecordScopeState();
}

class _OpenRecordScopeState extends State<OpenRecordScope> {
  Workspace? _workspace;
  ModalRoute<Object?>? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = ModalRoute.of(context);
    // Fuera de una pestaña (una prueba, una ventana suelta) no hay a quién
    // decirle.
    final workspace = context.read<Workspace?>();
    if (identical(workspace, _workspace)) return;
    _workspace?.hideRecord(this);
    _workspace = workspace;
    _publish();
  }

  @override
  void didUpdateWidget(OpenRecordScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) _publish();
  }

  void _publish() => _workspace?.showRecord(
        this,
        widget.route,
        isOnTop: () => _page?.isCurrent ?? true,
      );

  @override
  void dispose() {
    _workspace?.hideRecord(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
