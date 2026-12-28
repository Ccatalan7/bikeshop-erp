import 'package:flutter/services.dart';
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
    if (widget.visible && !oldWidget.visible) {
      PhoneBackButton._tell(tab: _canHandleBack);
    }
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          _canHandleBack = notification.canHandlePop;
          if (widget.visible) PhoneBackButton._tell(tab: _canHandleBack);
          return true;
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

/// Si la app se hace cargo del «atrás». Android lo pregunta antes de que se
/// apriete (siempre, desde la versión 16) y sin un sí lo atiende él: manda la
/// app al fondo.
///
/// Son dos respuestas y basta con una: la de la pestaña que se ve y la de lo
/// que está encima de todas, un diálogo o una herramienta. Flutter guarda sólo
/// la última que le llega: al cerrar un diálogo quedaba el no de arriba, y
/// «atrás» sacaba de la app con una ficha abierta.
abstract final class PhoneBackButton {
  static bool _tab = false;
  static bool _above = false;

  /// Para `MaterialApp.onNavigationNotification`: lo de encima de las pestañas.
  static bool onNavigationNotification(NavigationNotification notification) {
    _tell(above: notification.canHandlePop);
    return true;
  }

  static void _tell({bool? tab, bool? above}) {
    _tab = tab ?? _tab;
    _above = above ?? _above;
    switch (WidgetsBinding.instance.lifecycleState) {
      case null || AppLifecycleState.detached:
        return;
      case _:
        SystemNavigator.setFrameworkHandlesBack(_tab || _above);
    }
  }
}
