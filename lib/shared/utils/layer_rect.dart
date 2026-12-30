import 'package:flutter/rendering.dart';

/// Dónde está [box], en las medidas de [layer]: la capa donde se abre un menú,
/// una lista o una vista previa.
///
/// El ERP se ve al 80 % por omisión (`WindowZoomScope`). `localToGlobal` sin
/// `ancestor` da medidas de la ventana y `size` da las de adentro: juntas, lo
/// que se abre queda corrido hacia arriba y a la izquierda. El filtro «Estado»
/// de Trabajos se abría encima del menú lateral (2026-12-30).
Rect rectInLayer(RenderBox box, RenderBox layer) => Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: layer),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: layer),
    );
