import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// El navegador de pantallas de una pestaña del ERP.
///
/// Todas las pestañas siguen vivas aunque no se vean, y todas oían el botón
/// atrás del teléfono: contestaba la primera que se abrió. Con un enlace
/// abierto en otra pestaña, «atrás» cerraba la ficha que había quedado
/// escondida, en la que se veía no pasaba nada y al final se cerraba la app.
/// Contesta sólo la que está a la vista.
class WorkspaceRouterHost extends StatefulWidget {
  const WorkspaceRouterHost({
    super.key,
    required this.router,
    required this.visible,
  });

  final GoRouter router;
  final bool visible;

  @override
  State<WorkspaceRouterHost> createState() => _WorkspaceRouterHostState();
}

class _WorkspaceRouterHostState extends State<WorkspaceRouterHost> {
  final _backButton = _VisibleTabBackButton();
  bool _canHandleBack = false;

  @override
  void initState() {
    super.initState();
    _backButton.visible = widget.visible;
  }

  @override
  void didUpdateWidget(WorkspaceRouterHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _backButton.visible = widget.visible;
    if (!widget.visible || oldWidget.visible) return;
    // Android pregunta antes de avisar si la app se hace cargo del «atrás», y
    // lo último que supo era de la otra pestaña.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.visible) return;
      NavigationNotification(canHandlePop: _canHandleBack).dispatch(context);
    });
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          _canHandleBack = notification.canHandlePop;
          return !widget.visible;
        },
        child: Router<Object?>(
          routerDelegate: widget.router.routerDelegate,
          routeInformationParser: widget.router.routeInformationParser,
          routeInformationProvider: widget.router.routeInformationProvider,
          backButtonDispatcher: _backButton,
        ),
      );
}

class _VisibleTabBackButton extends RootBackButtonDispatcher {
  bool visible = false;

  @override
  Future<bool> didPopRoute() async => visible && await super.didPopRoute();
}
