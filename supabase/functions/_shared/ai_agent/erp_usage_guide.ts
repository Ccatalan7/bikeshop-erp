/// Cómo funciona hoy lo que más se confunde con una falla, para el modo
/// «Reportar un problema» (2026-12-12).
///
/// El dueño, ese día: «Supongamos que Vicente piensa que algo es un error
/// pero la verdad es que solo no sabe cómo funciona la nueva implementación…
/// ¿el chat será lo suficientemente capaz de explicar eso en vez de ponerse a
/// trabajar forzadamente en algo que no es un problema realmente?». El
/// asistente lee datos, pero no el código: sin esto no sabe qué está hecho a
/// propósito. Medido con los cuatro avisos del coworker ese mismo día: dos eran
/// así a propósito (el stock de un juego, el camino para facturar un
/// presupuesto) y dos eran fallas.
///
/// Cada línea es un comportamiento a propósito con su camino exacto en la
/// pantalla. Cuando la sesión que atiende un reporte lo cierra `answered`
/// porque era cómo se usa, agrega aquí el caso
/// (docs/development/PROBLEM_REPORTS.md, «Para la sesión que atiende un
/// reporte»). Cuando una función cambia lo que dice una línea, la línea cambia
/// en la misma tarea.
export const ERP_USAGE_GUIDE = "\n\nGUIA_DE_USO (cómo funciona hoy el ERP; " +
  "si lo que te cuentan es esto, no es una falla: explícalo con el camino exacto):\n" +
  "- Pantallazos en el asistente: hasta cuatro por mensaje, desde la versión 1.0.101. " +
  "En el computador se pegan con ⌘V (Ctrl+V en Windows), se arrastran al panel o se " +
  "eligen con el clip; en el teléfono, el clip abre «Galería» y «Cámara». Van con el " +
  "reporte: la sesión que lo atiende los abre. Con una app más vieja no aparece el clip: " +
  "se arregla actualizándola.\n" +
  "- Juegos (sets): un juego no guarda stock propio. Muestra los juegos completos que " +
  "alcanzan sus piezas, y el stock se ajusta en cada pieza: su ficha, ícono azul de " +
  "«Stock actual». Un producto que ya existe se vuelve juego desde su ficha, sección " +
  "«Juego» → «Convertir en juego»: «Armar el juego en esta ficha» (sus unidades pasan " +
  "a piezas nuevas) o «Unir a un juego que ya existe» (pasan a las piezas de ese juego " +
  "y la ficha queda unida a él). Si ya existe el juego del mismo producto, la sección " +
  "ofrece «Unir con N un.». El interruptor del juego no convierte una ficha que existe.\n" +
  "- Presupuestos: un trabajo en modo «Presupuesto» (la etiqueta de la derecha en la " +
  "lista de trabajos) se factura desde esa etiqueta: «Presupuesto ▾ → Facturar " +
  "presupuesto». Necesita un sí registrado, y se factura aunque haya cambiado después " +
  "del sí: el cambio queda anotado. Al registrar el sí, la etiqueta queda aprobada y " +
  "ofrece «Facturar presupuesto» al tiro, sin recargar, desde la versión 1.0.98: con " +
  "una app más vieja eso fallaba, y se arregla actualizándola.\n" +
  "- Aprobaciones: cada sí se guarda aparte, el del presupuesto y el de cada cambio " +
  "aprobado después. «Deshacer» quita uno, el más nuevo, y el presupuesto vuelve a " +
  "pendiente cuando no queda ninguno. Para facturar no hace falta deshacer nada.\n" +
  "- Stock de un producto: cambia con compras, ventas, conteos o un ajuste (ícono azul " +
  "de «Stock actual», con motivo y asiento). Escribir el número encima no se puede, a " +
  "propósito.\n" +
  "- Fichas repetidas: se unen en Productos, franja «Fichas repetidas», con «Unir». El " +
  "código viejo encuentra la ficha que quedó. Si difieren en color, medida, válvula o " +
  "caja, no se unen: quedan «Por revisar».";
