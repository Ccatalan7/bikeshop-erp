import 'package:flutter/widgets.dart';

/// El marco del ERP alrededor de una página: menú, barra derecha y mensajes.
///
/// Lo piden por aquí las páginas que también se abren dentro del editor del
/// sitio. El marco de verdad es `MainLayout`, y lo instala `main.dart` al
/// partir. La tienda compila el editor pero no instala ninguno: la página sale
/// sola y el compilador deja afuera el menú, las bandejas y el chat entero.
///
/// Importar `main_layout.dart` desde una de esas páginas los mete en la tienda
/// aunque no se vean nunca. Por eso el 2026-12-15 la tienda pasó su tope de
/// peso con un cambio en la tabla de trabajos, y no se publicó
/// (`scripts/check_storefront_bundle_budget.sh`).
class ErpFrame extends StatelessWidget {
  const ErpFrame({super.key, this.title, required this.child});

  final String? title;
  final Widget child;

  static Widget Function(Widget child, String? title)? _frame;

  /// Una vez, al partir el ERP.
  static void install(Widget Function(Widget child, String? title) frame) {
    _frame = frame;
  }

  @override
  Widget build(BuildContext context) => _frame?.call(child, title) ?? child;
}
