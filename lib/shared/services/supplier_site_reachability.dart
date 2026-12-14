/// Si el sitio de un proveedor abre desde este equipo (R-81, 2026-12-14).
///
/// Algunos proveedores sólo contestan desde Chile: desde fuera la conexión ni
/// siquiera se abre, y el navegador sin ventana tardaba 25 segundos en darse
/// por vencido. Aquí se abre y se cierra una conexión, sin pedir nada. Con la
/// respuesta en la mano, el servidor alcanza a pedirle esa lectura a otro
/// equipo de la tienda.
library;

export 'supplier_site_reachability_stub.dart'
    if (dart.library.io) 'supplier_site_reachability_io.dart';
