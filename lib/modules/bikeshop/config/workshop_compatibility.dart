/// La compatibilidad del taller está apagada (dueño, 2026-11-30): «no más
/// chequeo de compatibilidad por ahora», después de que un trabajo no se pudo
/// cerrar por ella y el buscador escondía repuestos que el motor juzgaba
/// incompatibles.
///
/// Mientras sea `false`, el buscador de repuestos y servicios de un trabajo no
/// esconde ni ordena por compatibilidad, y la línea no dice si la pieza calza
/// (sí sigue diciendo qué cambia en la ficha de la bici y en qué rueda). El
/// motor (`BikeProductCompatibilityService`) queda en el código para
/// rehacerlo. El servidor tiene su propio interruptor,
/// `workshop_compatibility_checks_enabled()` (20261130210000): con él apagado
/// el cierre, las líneas de un trabajo terminado y «Configurar» no se detienen
/// por la ficha.
const bool kWorkshopCompatibilityChecks = false;
