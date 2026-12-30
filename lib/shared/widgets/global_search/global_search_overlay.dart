import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../toolbar_panels.dart';

/// Buscador global del ERP.
///
/// **Qué resuelve.** Llegar a cualquier cosa —una pantalla, un cliente, una
/// pega, una factura, un producto— escribiendo, sin recordar en qué módulo
/// vive. Es una sola caja: no hay que elegir antes qué se está buscando.
///
/// **Por qué es una superficie centrada y con velo, y no un popover anclado.**
/// La guía reserva el popover para «una elección breve que pertenece a un
/// disparador visible» y prohíbe el modal centrado *para ese caso*. Éste no
/// tiene disparador: se abre con `⌘K` desde cualquier pantalla y su tarea es
/// pedir atención exclusiva por dos segundos. Ahí el velo es correcto — es,
/// dice la guía, «la firma del modal centrado» — y anclar no significaría nada.
///
/// **Valores.** Todos leídos: la superficie es la anatomía `O-02`
/// (`radius.panel 10`, borde `divider`, relleno `surface`) con el escalón
/// `overlay` de la escalera de profundidad `F-05`
/// (`0 12px 40px rgba(12,37,55,.22)`, teñida con el navy del shell, nunca con
/// negro). El movimiento es el único del ERP: `cubic-bezier(.22,1,.36,1)`,
/// `base 200` al entrar, `fast 120` al salir y en los cambios de estado, y con
/// `reduce-motion` sólo opacidad. Alto de campo y de fila, 48, es el objetivo
/// táctil que publica `F-06`; el radio de fila, 6, es el de la opción de
/// `S-05`.
///
/// Ningún hex entra a este archivo: cada valor va atado al rol que lo resuelve.
class GlobalSearchOverlay {
  const GlobalSearchOverlay._();

  static bool _isOpen = false;

  /// Abre el buscador. Si ya está abierto no apila un segundo: `⌘K` con el
  /// buscador arriba es «cerrar», no «abrir otro».
  ///
  /// [sharedText] es el buffer de quien lo abrió —`GlobalSearchShortcut`, que
  /// está montado siempre—. Una tecla escrita durante los 200 ms de la
  /// transición cae ahí aunque el campo todavía no exista, y el panel la copia
  /// a su propio texto mientras el campo no tenga el foco. Sin el buffer,
  /// escribir «felipe» de corrido llegaba como «feli» (medido en la app,
  /// 2026-09-17). El campo **nunca** usa el buffer como su controlador: ver
  /// `GlobalSearchPanel`.
  static Future<void> open(
    BuildContext context, {
    TextEditingController? sharedText,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (_isOpen) {
      navigator.maybePop();
      return;
    }
    _isOpen = true;
    try {
      await navigator.push(
        _GlobalSearchRoute(sharedText: sharedText, host: context),
      );
    } finally {
      _isOpen = false;
      sharedText?.clear();
    }
  }

  static bool get isOpen => _isOpen;
}

class _GlobalSearchRoute extends PopupRoute<void> {
  _GlobalSearchRoute({required this.sharedText, required this.host});

  final TextEditingController? sharedText;
  final BuildContext host;

  @override
  Color? get barrierColor =>
      VinabikeThemeRoles.maybeOf(host)?.scrim ??
      Theme.of(host).colorScheme.scrim.withValues(alpha: 0.45);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => 'Cerrar el buscador';

  /// `F-05` · `base 200` al entrar.
  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  /// `F-05` · `fast 120` al salir.
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return globalSearchPanel(sharedText: sharedText);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      // `F-05`: la única curva del ERP.
      curve: const Cubic(0.22, 1, 0.36, 1),
      reverseCurve: Curves.easeOutCubic,
    );
    // `F-05`: con `reduce-motion` nada se traslada.
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: curved, child: child);
    }
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
