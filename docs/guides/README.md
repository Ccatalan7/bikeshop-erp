# Las guías del ERP

Una guía explica cómo se hace algo con las pantallas de verdad, y se abre desde el
lugar donde se hace (dueño, 2026-12-23: «que cualquier cambio en los sistemas y
procesos sean actualizados en esos helpers, para que la ayuda quede al día»).

| Dónde | Qué |
|---|---|
| `lib/shared/guides/app_guide.dart` | El botón (`AppGuideButton`; `AppGuidesButton` si en ese lugar hay varias, o `AppGuideTile` en una hoja del teléfono) y la lista, `AppGuide` |
| `company_settings`, `guide_<código>` | El enlace. Sin él no hay botón: se cambia o se esconde sin publicar la app |
| `docs/guides/<carpeta>/fuente/` | Lo que dice. El texto está en `historia.js`: cada paso, su pantalla y qué parte se marca |
| `docs/guides/<carpeta>/pantallas/` | Lo que dice cada pantalla que la guía muestra. Lo escribe la prueba |
| `test/guides/<carpeta>/` | Arma esas pantallas con la app real, una persona inventada y lo que contesta la base (`respuestas/`) |
| `docs/guides/<carpeta>/asistente.json` | Lo mismo en ocho renglones, para el asistente del ERP: contesta con esto a quien le pregunta cómo se hace |
| `guia.json` | El enlace, dónde están las imágenes y las fotos, qué versión está publicada y cuál sabe el asistente |

Las imágenes y las fotos no van aquí: el repositorio es público. `guia.json` dice
dónde están en el Mac del dueño.

## Cuando cambia una pantalla

La prueba de `test/guides/` falla y nombra los pasos donde esa pantalla sale. En la
misma tarea:

1. `node scripts/guides/guide.mjs screens <carpeta>` rehace las imágenes y lo que
   dice cada una. Se miran.
2. Se corrige `fuente/historia.js`: lo que el paso explica y, si algo se movió, `hs`
   (la parte que se marca, en % de la imagen: izquierda, arriba, ancho y alto).
3. `node scripts/guides/guide.mjs build <carpeta>` y se recorre:
   `node scripts/guides/walk.mjs <carpeta>` deja una hoja con todos los pasos en el ancho
   de un computador y en el de un teléfono, en claro y en oscuro, y nombra los que quedan
   cortados. Se miran las cuatro. Antes de armarla, `build` dibuja todas las escenas: una
   que pide un dibujo que no existe dejaba su paso en blanco y sólo se notaba al llegar a
   él (2026-12-30).
4. Se publica **en el mismo enlace** (`publish_files` con su `slug`, `index.html` y
   las imágenes que cambiaron) y se anota:
   `node scripts/guides/guide.mjs published <carpeta> <versión>`.
   `guides_stay_current_test.dart` falla mientras lo escrito no sea lo publicado.
5. Se revisa `asistente.json` y se le cuenta al asistente, que lo guarda como ficha
   del manual del taller:
   `VINABIKE_DB_WRITE_CONFIRM=production node scripts/guides/guide.mjs assistant <carpeta>`.
   La misma prueba falla mientras el asistente sepa otra versión. Se comprueba
   preguntándole en la app con las palabras de alguien del taller.

**Cuando cambia el proceso y no la pantalla** (qué pasa solo, qué se puede saltar,
quién lo hace) no hay prueba que lo note: quien lo cambia busca en `historia.js` y lo
corrige igual.

## Una guía nueva

Una línea en `AppGuide`, su carpeta con las mismas partes (se copia la de otra), su
prueba y sus ocho renglones para el asistente. El ejemplo es una historia corta con una persona inventada, y la bici se ve
con su foto, no con una silueta. Se escribe para quien trabaja en el mesón: un paso
por pantalla, qué se aprieta, qué pasa solo y qué hacer si algo no sale.

Dos cosas que cuestan una vuelta (2026-12-30):

- **Una pantalla de más de 1.000 px de ancho no se lee dentro de la guía**, y en el
  teléfono menos. Si esa pantalla existe en el celular, se muestra ahí
  (`phone: true`) y se dice que en el computador es la misma.
- `screens` corre todo lo que hay en `test/guides/<carpeta>/` y se lleva cada captura
  que encuentra. La prueba del botón va en `test/widget/`, no en esa carpeta.

Mientras no se publica, `publicada` y `asistente` van en `null`: no hay enlace, no hay
botón, y sus dos comprobaciones de publicación salen como «por publicar». Todo lo
demás se le exige igual. Para publicarla la primera vez:

1. `publish_files` con `index.html` y sus imágenes, y ese enlace en `guia.json`.
2. El mismo enlace en `company_settings`, `guide_<código>`: ahí aparece el botón.
3. `guide.mjs published <carpeta> <versión>` y `guide.mjs assistant <carpeta>`.

Las que hay:

| Guía | Dónde está su botón | Qué enseña |
|---|---|---|
| `del-meson-al-celular` | Trabajos | Recibir una bici |
| `del-presupuesto-a-la-entrega` | Trabajos | Mandar el presupuesto, anotar el sí, ajustarlo, reparar, cobrar y entregar |
| `el-meson` | Venta Rápida | Vender algo sin bici, corregir el stock, anotar lo que sale de la caja y contarla |
| `contestar-un-chat` | Mensajería, en la barra derecha y en el teléfono | Quién espera, un precio, qué bici es, una foto o un PDF, si está lista, la transferencia, pasadas 24 horas y lo que deja escrito Claude |
| `comprar-y-recibir` | Compras: la lista de facturas, «Lo que no puede faltar» (también en la barra derecha) y la caja que se ingresa | A quién pedirle, si cabe en el mes, el pedido por su chat, lo que cotizó, qué viene, contar la caja y marcarla, y lo que cobraron y no venía |
