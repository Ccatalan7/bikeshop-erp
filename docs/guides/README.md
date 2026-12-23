# Las guías del ERP

Una guía explica cómo se hace algo con las pantallas de verdad, y se abre desde el
lugar donde se hace (dueño, 2026-12-23: «que cualquier cambio en los sistemas y
procesos sean actualizados en esos helpers, para que la ayuda quede al día»).

| Dónde | Qué |
|---|---|
| `lib/shared/guides/app_guide.dart` | El botón (`AppGuideButton`, o `AppGuideTile` en una hoja del teléfono) y la lista, `AppGuide` |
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
3. `node scripts/guides/guide.mjs build <carpeta>` y se recorre en el navegador, en
   el ancho de un computador y en el de un teléfono.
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
