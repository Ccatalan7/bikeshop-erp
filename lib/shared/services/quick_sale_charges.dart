import 'dart:async';

/// Los cobros de la venta rápida que van en camino: siguen aunque el panel se
/// cierre, y la cuenta del computador no cambia a la mitad de uno.
///
/// Van fuera del panel porque quien pregunta (el cambio de turno) está desde el
/// arranque, y el panel, en la web, se baja al abrirlo (`toolbar_panels.dart`).
abstract final class QuickSaleCharges {
  static final inFlight = <Completer<void>>{};

  static bool get any => inFlight.isNotEmpty;
}
