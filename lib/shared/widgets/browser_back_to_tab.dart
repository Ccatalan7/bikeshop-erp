import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// El «atrás» y el «adelante» del navegador en la versión web, y el gesto de
/// volver del iPhone.
///
/// El navegador avisa a qué dirección volvió y Flutter se la ofrece primero al
/// navegador de más afuera, que no conoce las pantallas del ERP: no pasaba
/// nada, y con la de inicio montaba la app otra vez encima. La recibe la
/// pestaña que está a la vista.
class BrowserBackToTab extends StatefulWidget {
  const BrowserBackToTab({
    super.key,
    required this.tab,
    required this.above,
    required this.child,
    this.enabled = kIsWeb,
  });

  final GoRouter? Function() tab;

  /// El de lo que se abre encima de las pestañas: un diálogo, una herramienta.
  final NavigatorState? Function() above;

  /// La app, con su navegador de más afuera adentro: así ésta se entera antes.
  final Widget child;
  final bool enabled;

  @override
  State<BrowserBackToTab> createState() => _BrowserBackToTabState();
}

class _BrowserBackToTabState extends State<BrowserBackToTab>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    if (widget.enabled) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation information) async {
    final router = widget.tab();
    if (router == null) return true;
    final here = router.routeInformationParser
        .restoreRouteInformation(router.routerDelegate.currentConfiguration);
    final closed = await _closeTop(widget.above()) ||
        await _closeTop(router.routerDelegate.navigatorKey.currentState);
    if (!closed) {
      return router.routeInformationProvider
          .didPushRouteInformation(information);
    }
    // El navegador ya retrocedió, pero la pantalla sigue siendo la misma.
    if (here != null) {
      SystemNavigator.routeInformationUpdated(uri: here.uri, state: here.state);
    }
    return true;
  }

  /// Cierra lo que está encima y no tiene dirección propia: un diálogo, una
  /// hoja, una herramienta, o la pregunta de una ficha sin guardar. Una ficha
  /// sí la tiene, y volver de ella es ir a la dirección anterior.
  static Future<bool> _closeTop(NavigatorState? navigator) async {
    if (navigator == null) return false;
    Route<Object?>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    final shown = top;
    if (shown == null) return false;
    final hasAddress = shown.isFirst || shown.settings is Page;
    if (hasAddress && shown.popDisposition != RoutePopDisposition.doNotPop) {
      return false;
    }
    return navigator.maybePop();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
