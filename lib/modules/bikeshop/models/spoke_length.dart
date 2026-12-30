import 'dart:math' as math;

/// El largo de un rayo, en milímetros con un decimal.
///
/// Teorema del coseno entre el agujero de la maza y el de la llanta, menos la
/// mitad del agujero de la maza, donde el rayo se apoya. [crosses] 0 es radial.
/// Cada lado de la rueda lleva su cuenta: atrás el lado del piñón es más corto.
double spokeLength({
  required double erd,
  required double flange,
  required double centerToFlange,
  required int spokes,
  required int crosses,
  double spokeHole = 2.6,
}) {
  final rim = erd / 2;
  final hub = flange / 2;
  final angle = 2 * math.pi * crosses / (spokes / 2);
  final reach = math.sqrt(rim * rim +
      hub * hub +
      centerToFlange * centerToFlange -
      2 * rim * hub * math.cos(angle));
  return ((reach - spokeHole / 2) * 10).round() / 10;
}
