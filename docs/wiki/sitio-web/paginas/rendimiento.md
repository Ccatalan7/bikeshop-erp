---
titulo: Rendimiento y carga
resumen: cuánto pesa y tarda la tienda, la página instantánea que muestra contenido antes de Flutter, el borde, las imágenes y cómo se mide contra las Core Web Vitals
fuentes: [web-dev, flutter-web, repositorio, consolas-google]
archivos: [services/storefront_html/lib/src/shared_files.dart, services/storefront_html/lib/src/photo_sources.dart, services/storefront_html/lib/src/photos_script.dart, services/storefront_html/lib/src/phone_menu_view.dart, services/storefront_html/lib/src/machine_turns.dart, services/storefront_html/lib/src/database_gate.dart, services/storefront_html/lib/src/page_copies.dart, supabase/manual_checks/verify_public_storefront_change_stamp.sql, supabase/manual_checks/verify_public_storefront_shell_write_stamp.sql, services/storefront_html/lib/src/public_reads.dart, services/storefront_html/lib/src/search_overlay_view.dart, services/storefront_html/deploy_cloud_run.sh, scripts/fonts/subset_storefront_fonts.sh, services/storefront_html/lib/src/storefront_fonts.dart, scripts/generate_public_image_thumbnails.dart, docs/architecture/storefront-instant-page.md, docs/architecture/storefront-html-migration-plan.md, services/storefront_html/tool/measure.mjs, scripts/storefront_instant_page/instant_page.js, scripts/storefront_instant_page/instant_page.css, web/index.html, scripts/check_storefront_bundle_budget.sh, supabase/functions/website-optimize-image/index.ts]
tablas: [website_settings, website_blocks, public_image_thumbnails, catalog_search_documents]
revisado: 2026-12-31
---

# Rendimiento y carga

## Lo esencial

La tienda Flutter baja ~1,3 MB de `main.dart.js` y ~1,6 MB de CanvasKit antes de
dibujar. En un móvil lento (1,6 Mbps, 150 ms, CPU ×4) eso es **~20 s hasta
«tienda lista»** (2026-09-24) `[Repo: storefront-instant-page.md]`. Sin más, el
visitante vería sólo el logo todo ese tiempo y Google mediría el logo como LCP.

## La vara (Core Web Vitals)

| Métrica | Bueno | Malo |
|---|---|---|
| LCP (carga) | ≤ 2,5 s | > 4 s |
| INP (respuesta) | ≤ 200 ms | > 500 ms |
| CLS (estabilidad) | ≤ 0,1 | > 0,25 |

Se juzga el percentil 75 de usuarios reales, móvil y escritorio por separado; el
laboratorio (Lighthouse) es una simulación y no mide INP `[WD]`.

## Página instantánea (2026-09-24)

El HTML que el build ya escribe para cada ruta se pinta **antes** de Flutter, con
los colores y la fuente del tema; Flutter lo retira cuando dibujó su versión. Es
un consumidor de los mismos dueños, nunca otro CMS `[Repo]`.

- Rutas: fichas `/productos/<slug>/<sku>`, categorías y la portada (cuando su
  primer bloque es un carrusel que dibuja igual). El catálogo raíz y el resto
  siguen sólo con Flutter.
- Medición local, móvil lento, mediana de 3 cargas: el primer contenido pasa de
  0,4 s (logo) a **0,27 s** (ficha) / 0,26 s (categoría) / 0,29 s (portada); la
  tienda queda lista igual (~20–22 s) `[Repo]`.
- El logo del encabezado pasó de un PNG de 104 KB a un WebP de 15 KB.

## Lo que se midió en vivo

- PageSpeed móvil de la portada: 26 (LCP 16,8 s) antes de todo; 62 con la
  instantánea de fichas; **38** con la portada instantánea, porque Lighthouse contó
  como previo al LCP lo que terminó de bajar antes (LCP simulado 18,2 s con la
  foto pintada a 1,3 s en la traza) `[Consola 2026-09-24]`.
- Ajuste (`data-ip-lcp`, sin precarga de `main.dart.js`, Flutter espera la foto
  hasta 3 s): foto 3,0 → 1,9 s; tienda lista 20,0 → 20,8 s. Clicable a 4,3 s en
  wifi y 7,8 s en 4G normal `[Prod 2026-09-24]`.
- PageSpeed final sin medir (la API respondió 429).

**Decisión del dueño (2026-09-24):** no rehacer las páginas como HTML todavía
`[Dueño]`. La tarea programada `vinabike-store-ready-review` (8-oct, 10:00 local)
lee `store_ready` en GA4 por tramo de carga y recomienda.

**Ficha en HTML (2026-10-04):** la misma ficha (`H911`) servida como HTML desde
un servidor Dart de prueba (retirado; hoy `services/storefront_html/`), medida con el
mismo método: usable a los **2,6 s** contra 23,9 s, **342 KB** contra 4.384 KB,
389 palabras y 67 enlaces sin JavaScript. Pierde en primer byte (0,78 s contra
0,12 s) porque corre en un Mac en Chile y lee la base en São Paulo en cada
visita, sin CDN. Plan y fases en `docs/architecture/storefront-html-migration-plan.md`
`[Repo 2026-10-04]`.

**Fase 0 (2026-10-04):** el servidor `services/storefront_html/` reemplaza a la
prueba y mide lo mismo en local (usable a los 2,6 s, 362 KB). Por dentro, en
producción y como `anon`: `get_public_product_page_v1` tarda **281 ms**, y
**~275 ms** de eso es `get_public_product_technical_specs`, que valida la ficha
técnica en cada lectura (`spec_validate_draft_internal_v1`); la tienda Flutter
paga lo mismo hoy en una llamada aparte. `get_public_storefront_shell_v1` tarda
5 ms (86 KB). Armar la página con Jaspr compilado (AOT) tarda 5–7 ms. La ficha
técnica precalculada es requisito de la fase 1 `[Prod 2026-10-04]`.

**En vivo por `vinabike.cl/_html/` (2026-10-04, Cloud Run en São Paulo):**
usable a los 2,6 s contra 24,1 s de la ficha Flutter, 338 KB contra 4.384 KB,
foto principal 2,64 s contra 1,58 s y primer byte 0,90 s contra 0,14 s. El
primer byte lo fija la lectura (~300 ms, la ficha técnica), no la distancia
`[Prod 2026-10-04]`.

**Despertar el servidor** (2026-10-05, `min-instances 0`, tras 20 min sin
visitas): la primera visita queda usable a los 3,0 s contra 2,5 s con el
servidor despierto (primer byte 1,29 s contra 0,83 s, celular lento). El
binario nativo arranca en ~0,15 s; el resto es la primera lectura
`[Prod 2026-10-05]`.

**Fase 1, catálogo y categorías en HTML** (2026-10-05, por `/_html/`, celular
lento, mediana de 3): ficha LCP **1,13 s** (primer byte 0,76 s; la lectura de la
ficha bajó a 108–145 ms con la ficha técnica en una pasada); categoría
`camaras` LCP **1,6–1,9 s**; `/productos` LCP **4,4 s** y `componentes` **4,2 s**,
contra la categoría Flutter usable a los **22,2 s** con 4.012 KB. Lo que frena
el catálogo son las fotos de tarjeta de 1.200 px (75–120 KB cada una, ~690 KB
por página): el teléfono baja ~16 a la vez porque Chrome carga lo `lazy` hasta
2.500 px por debajo con una conexión lenta `[Prod 2026-10-05]`. **Con las
copias de 400/800 px** (ver «Imágenes»), ya en las rutas públicas: `/productos`
LCP **2,0 s** (409 KB), `componentes` **2,1 s**, `camaras` **1,6 s**, `frenos`
**2,0 s** y una ficha **2,2 s**, todas bajo 2,5 s `[Prod 2026-10-05]`. Detalle en
`docs/architecture/storefront-html-migration-plan.md` («Miniaturas de
tarjeta»).

**Todo lo público en HTML, en vivo** (2026-10-06, `66865dc3`, celular lento:
CPU ×4, 1,6 Mbps, 150 ms, sin caché; «se lee» = el mayor pintado): portada
**2,8 s** (474 KB), `/productos` **2,1 s** (366 KB), una ficha **2,4 s**
(395 KB), `componentes` **2,0 s**, `/carrito` **0,8 s** (125 KB), `/contacto`
**1,0 s**. `/cuenta/login`, que era lo último en Flutter, quedaba usable a los
**20,5 s** con 3.649 KB `[Prod 2026-10-06]`; en HTML (fase 4c) se lee a los
**0,8–0,9 s** con 215 KB `[Prod 2026-10-06, 32336525]`.

**El portal en HTML** (fase 4a, 2026-10-06, `3e4ae449`, el mismo celular lento):
el marco de `/cuenta` con su puerta se lee a los **1,6 s** en vivo, contra
**18,4 s** de Flutter; con sesión, la cuenta completa (resumen, pedidos, taller y
bicis, leídos como el cliente por `POST /cuenta/vista`) a los **1,8 s** en local
con datos reales anonimizados `[Prod 2026-10-06]` `[Repo 2026-10-06]`.

- La página HTML viajaba sin comprimir (64 KB): ni Cloud Run ni Firebase
  Hosting comprimen una respuesta reenviada. El servidor la manda en gzip
  (15 KB) `[Prod 2026-10-05]`.
- Las fuentes sí pesaban (corrige lo que decía esta línea): Hosting manda
  los TTF en brotli (Barlow 104 → 43 KB), pero la portada pide seis antes de
  su foto principal y comparten el ancho de banda con ella. Un WOFF2 con el
  rango latino pesa 21 KB (Oswald 28 contra 91): la foto principal de la
  portada HTML bajó de 4,8 a 3,7 s en el teléfono lento, con el mismo texto
  al píxel `[Repo 2026-10-05]`. El TTF completo queda detrás para cualquier
  otro carácter, y como segunda fuente si falta el WOFF2.
- El catálogo leía ~450–700 ms: `get_public_product_facets_v2` ~410 ms en la
  base, de eso ~270 ms en `spec_public_facet_values_internal_v1` (valores
  técnicos de todo el catálogo, en cada visita) y ~190 ms en el universo de
  `get_public_products` `[Prod 2026-10-05]`. Desde `20261007020000` los
  filtros calculan los valores técnicos sólo de las categorías pedidas y el
  listado no normaliza texto sin búsqueda. Medido en la base, sin cambiar
  ninguna respuesta (13 listados y 7 filtros comparados fila a fila con la
  versión anterior): filtros de `/productos` 391 → ~120 ms, de una categoría
  399 → ~65 ms, listado de una página ~130 → ~20–50 ms; una página de
  categoría completa son ~100–150 ms de base `[Prod 2026-10-07]`.
- **La ficha de producto calculaba las facetas en cada visita**
  (2026-12-09, R-46). La ficha era el 17,5 % del tiempo de la base: unas
  3.500 fichas distintas al día, a ~94 ms y ~10.800 bloques cada una.
  - La mitad de sus relacionados eran las facetas de sus 61 candidatos,
    recalculadas cada vez.
  - Desde `20261209203700` se guardan con el documento del buscador. La
    ficha de la luz trasera bajó de 124 ms y 17.365 bloques a 80 ms y
    11.120. Sus relacionados, de 78 a 39 ms. Los filtros de una categoría,
    de 62–67 a 52 ms. `[Prod 2026-12-09]`
  - Las copias de páginas no lo arreglaban: el sello de la tienda estuvo diez
    minutos sin cambiar, pero casi todas esas fichas son páginas distintas.
    Lo que baja la carga es el costo de cada una.
- **«Catálogo de la tienda» calculaba la lista dos veces al abrir**
  (2026-12-09, R-39). Es una pantalla del ERP, no de la tienda: la lista
  (`catalog_web_items_v1`) y el conteo por categoría
  (`catalog_category_counts_v1`) tardaban 2,16 s cada una, el 3,6 % del
  tiempo de la base. El conteo volvía a calcular la lista entera.
  - Lo caro no era el estado web (70 ms), sino la marca sugerida desde el
    nombre: 1,59 s de 1,80 s, corrida 754 veces para 205 productos y
    normalizando el nombre otra vez para cada una de las 178 marcas.
  - Desde `20261209214300`, la lista tarda 0,16 s (antes 2,77 s, con un
    cuarto de los bloques) y la pasada única
    (`catalog_web_items_with_counts_v1`) da la lista y las categorías en
    0,18 s, con las mismas respuestas. `[Prod 2026-12-09]`
- **Muchas visitas a la vez** (2026-10-07): doce páginas de categoría
  simultáneas daban 503 en 8 de 12 (antes de `20261007020000`) y todavía en 5
  de 12 en una de tres ráfagas después: el servidor mandaba unas ochenta
  consultas juntas a la base, cada una tardaba ~10 veces más y las que
  pasaban los 3 s de `anon` se cortaban. El servidor ahora deja pasar cuatro
  a la vez por instancia (`DatabaseGate`) y las demás esperan su turno en el
  servidor `[Prod 2026-10-07]`.

**El buscador (2026-10-25):** una sugerencia tardaba 1,3–2,0 s. En la base,
«cadena» costaba 585 ms contra 78 ms sin término: el 90 % era rehacer en cada
tecla lo mismo para los 1.183 productos (normalizar textos 200 ms, la ficha
como texto 130 ms, partirlo en palabras contra el vocabulario 150 ms). Con los
documentos de búsqueda, ~130 ms; en vivo 0,67–1,0 s por tecla. Con la 1.0.41
(caja directa a Cloud Run) y la huella incrustada (`20261025060000`): el
servidor tarda 140–240 ms por sugerencia (2 ms sin base), la lista de
productos 101–107 ms y los filtros 119 ms en la base; desde el Mac del dueño
(Seattle) 0,35–0,49 s por tecla, de los que ~200 ms son el viaje
`[Prod 2026-10-25]`. Detalle en [catálogo](catalogo-y-fichas.md).

**El buscador con la base ocupada (2026-10-29).** El dueño: «la búsqueda a
veces sigue bastante bumpy». En vivo:
- una búsqueda de cada seis respondía 503, y el 10 % más lento pasaba de 15 s;
- buscando de a una, 40 búsquedas tomaron 230 s, 5,7 s cada una;
- de esas 40, 4 fallaron y 6 llegaron sin categorías o sin el conteo de
  agotados. «casco» decía «No encontramos» en vez de ofrecer los 11 agotados.

Cada consulta sola tarda ~100 ms en la base. Pero la base es Micro (1 GB, CPU
compartida, 60 conexiones), y con poca carga junta se satura: una persona
escribiendo, unos robots, el ERP y Realtime. Las consultas de `anon` pasan los
3 s y se cortan: 88 cortes entre las 21:16 y las 22:33 UTC. pg_cron ni siquiera
arranca sus tareas: 15 «job startup timeout» en el día.

Tres cosas del buscador lo empeoraban:
1. Desde la 1.0.41 la caja pregunta directo a Cloud Run, así que nada
   guardaba las respuestas entre visitas, aunque la respuesta lo permite
   (`s-maxage=300`). Cada tecla de cada visita leía la base 4 o 5 veces.
2. El conteo de agotados volvía a pedir los filtros de categoría, la lectura
   más pesada, sin usarlos.
3. Una respuesta fallida dejaba la caja como estaba, sin reintentar ni avisar.

El arreglo va en el registro `website-search-understands-customers` (1.0.42):
- el servidor guarda cada respuesta 5 min (`_keptSearchAnswer`); una
  incompleta o fallida no se guarda;
- el conteo de agotados no pide filtros;
- la caja dice «Buscando «…»», reintenta una vez a los 0,7 s y, si no puede,
  muestra «No pudimos buscar» con «Reintentar».

Contra la misma base, las mismas 40 búsquedas dieron 1 error y 0 incompletas,
con los mismos productos y totales. Una búsqueda repetida responde en 1–3 ms
`[Prod 2026-10-29]`. Lo de fondo sigue pendiente: el tamaño de la base
([pendientes](estado-y-pendientes.md)).

**Lo que pedía cada letra (2026-10-29, segundo paso).** Ya publicado lo
anterior, en vivo «camara» seguía tardando 5–8 s, y 5 búsquedas seguidas
dieron 503. Cada letra hacía 9–14 llamadas a la base:
- el listado, más 3 para completarlo (identidad, marcas, fotos);
- los filtros completos del catálogo, sólo para contar categorías: ~14.400
  bloques para «camara». Es la consulta registrada que más se desborda a
  disco: ~10 GB de archivos temporales desde el 30 de agosto en
  `pg_stat_statements`;
- los servicios, la corrección y el conteo de agotados, que también
  completaba su única fila con 3 llamadas.

Ahora las categorías salen de `get_public_search_category_counts_v1`
(~5.600 bloques, el mismo universo que el filtro: 96 filas iguales en 8
búsquedas), y el conteo de agotados no completa filas
(`CatalogRequest.complete`). Las mismas 40 búsquedas dan respuestas idénticas
línea por línea `[Prod 2026-10-29]`.

**El buscador tres días después (2026-11-01, revisión `storefront-html-00103`).**
Escribiendo letra por letra 15 búsquedas de cliente (135 preguntas, una a la
vez, conexión abierta como el navegador), ninguna falló. El servidor tardó
p50 196 ms, p90 314 ms y máximo 399 ms (registros de Cloud Run). Desde el Mac
del dueño, en Seattle, fueron p50 454 ms porque el viaje suma ~250 ms; desde
Chile suma ~40 ms. En 48 h, `/buscar` no dio ningún 5xx. Los 9 503 de la
tienda fueron fichas de producto, todos el 30-oct entre las 15 y las 23 UTC.
Uso real: entre 9 y 22 preguntas al día de visitantes, unas 2 o 3 personas,
porque cada letra es una pregunta. Para la base es casi nada: 430 llamadas a
`get_public_search_category_counts_v1` desde el 29-oct, a ~125 ms. Lo pesado de
la tienda son los filtros de las páginas de categoría
(`get_public_product_facets_v2`: 211 ms y ~23 mil bloques por llamada, 10 GB a
disco desde agosto) y las fichas (`get_public_product_page_v2`, ~100 ms)
`[Prod 2026-11-01]`.

**«El sitio está lento» (2026-11-28).** El dueño, a las 04:40 de Chile: «se
demora en abrir home page y luego al navegar a cualquier página se demora
igual», y mostró padrobikes.cl. Medido desde su Mac (Seattle), una carga por
página en un Chrome real:
- la espera era el documento: el HTML llegaba a los **1,1–1,5 s** (2,6 s la
  peor) y todo lo demás era rápido (fuentes del CDN 40–60 ms, miniaturas
  170–260 ms). padrobikes, que es Shopify, entrega el suyo en **0,12 s**;
- de esa espera, ~0,45 s era el servidor (`data` 350–520 ms; la portada
  0,73 s desde el carrusel nuevo, con `render` 190 ms) y el resto el viaje:
  un pedido que no lee la base tarda 0,25–0,46 s por el relevo de Hosting y
  0,17 s directo a Cloud Run;
- no era una caída: `cron.job_run_details` sin fallas desde las 00 UTC y las
  mismas 43 conexiones. Era el costo fijo de armar cada página en cada
  visita.

La mediana del servidor por día (04–08 UTC, respuestas 200 de los registros
de Cloud Run): 0,26 s el 8-nov, 0,30 el 15 y el 20, 0,46 el 26, 0,30 el 27 y
0,44 el 28. No sigue al código (el 26 y el 27 corrió la misma revisión) sino
al tráfico: con un rastreador pidiendo seguido las conexiones a Supabase
quedan abiertas y el armazón y los pagos se preguntan una vez cada tanto; con
una visita cada 20–30 s, cada página abre conexiones nuevas y vuelve a
preguntar todo. **La tienda era más lenta justo cuando hay poca gente**, que
es cuando el dueño la mira `[Prod 2026-11-28]`.

**Páginas guardadas y página siguiente adelantada (2026-11-28, revisión
`storefront-html-00132`).** El servidor guarda cada página pública ya armada
y la entrega de memoria mientras la base no diga que algo cambió
([Borde y datos](#borde-y-datos)), y Chrome empieza a leer la página
siguiente con el puntero sobre el enlace:
- el servidor responde una página guardada en **0–35 ms**
  (`server-timing: kept`) contra 300–730 ms armándola;
- desde el Mac del dueño, en un Chrome sin nada guardado: la portada trae su
  HTML a los 0,95 s (antes 1,49) y su foto principal a los 1,53 s (antes
  2,09); una categoría, a los 0,90 s (antes 0,97–1,24);
- con el puntero 0,6 s sobre un enlace, el clic abre la página a los 0,35 s
  (`deliveryType: "navigational-prefetch"`); con 1,5 s, en la prueba contra
  el servidor local, a los 31 ms;
- lo que queda es el relevo. La misma página guardada llega en 0,22–0,26 s
  directo a Cloud Run, y el navegador la va leyendo mientras baja; por
  vinabike.cl llega en 0,68–0,90 s, porque Hosting espera el cuerpo entero
  (~70 KB: tres idas y vueltas a São Paulo, a ~180 ms cada una desde
  Seattle) antes de mandar el primer byte. Para un cliente en Chile cada ida
  y vuelta son ~50 ms `[Prod 2026-11-28]`.

**Cada página trae sólo lo suyo (2026-12-04, publicado ese día: Cloud Run
`storefront-html-00146-htj`, push `74de055af`).** El dueño, pasando por el menú ancho de «Cadenas» a
«Volantes»: «¿por qué se demora tanto en cambiar de uno a otro?». Medido ese
día desde su Mac por vinabike.cl: una respuesta mínima del mismo servidor
llega en 0,35–0,43 s y la categoría, guardada (0–38 ms en el servidor), en
0,70–0,86 s; Fastly espera a Hosting 250–300 ms por la mínima y 560–640 ms por
la página. La diferencia es el cuerpo que Hosting espera entero. De sus
391 KB (74,8 KB comprimidos), 200 KB (49 KB comprimidos) eran las mismas
reglas y scripts en cada página: 99,7 KB de estilos (78 de la tienda, 9 del
menú, 12 del buscador) y 104 KB de scripts (70 de la tienda, 24 del buscador,
10 del menú) `[Prod 2026-12-04]`. Desde ese día van como archivos con nombre
por contenido ([Borde y datos](#borde-y-datos)): el navegador los guarda un
año y el CDN de Hosting los entrega cerca; en la página quedan los valores
del tema y lo propio de la página. Contra el servidor local con los datos de
producción, la categoría pasa de 74,8 a 27,6 KB comprimidos (−63 %) y la
portada de 109 a 63 KB; los estilos calculados de 29 a 37 grupos de elementos
por página (encabezado, menú y su panel, filtros, tarjetas, ficha, pie, menú
del teléfono) dan idénticos a producción, en escritorio y en teléfono `[Repo
2026-12-04]`. En vivo, desde el mismo Mac y con 12 muestras intercaladas, una
categoría guardada llega en una mediana de 0,54–0,56 s (antes ~0,78) y la
respuesta mínima en 0,39 s: lo que el peso agregaba bajó de ~0,4 s a ~0,17.
La portada, en 0,60 s. Un clic en «Volantes» desde el menú de «Cadenas»
dejó la página nueva lista a los 0,64 s, con los cuatro archivos sacados de
la memoria del navegador; y desde la segunda visita en cada borde, Fastly
entrega cada archivo en ~0,08 s (`x-cache: HIT`) `[Prod 2026-12-04]`.

## Borde y datos

- **Las páginas se guardan armadas (2026-11-28).** `PageCopies` guarda la
  respuesta de cada página que se lee igual para todos (portada, catálogo y
  categorías con sus filtros, fichas, políticas, contacto, páginas del
  editor y guías) y la entrega de memoria. Lo que decide si sigue valiendo es
  la base: `get_public_storefront_change_stamp_v1` responde en ~1 ms un md5
  que se mueve cuando cambia algo que una página muestra:
  - lo que escribe el editor (bloques, páginas, ajustes, menús), fila por
    fila y versión por versión: un cambio del editor se ve a la siguiente
    pregunta;
  - los contadores de escritura de las 42 tablas que leen las páginas
    (precio, stock, fichas, marcas, despacho, a pedido…): se mueven después
    de confirmarse la escritura, al tiro o hasta ~10 s después.

  El servidor pregunta como mucho una vez por segundo. Carro, checkout,
  cotización, pedido, cuenta, el buscador y un catálogo con término se arman
  siempre; también la copia oculta `/_html` y el borrador del editor. Un
  enlace de anuncio (`fbclid`, `gclid`, `srsltid`, `utm_*`) recibe la página
  guardada, pero la armada para él no se guarda, porque sus enlaces repiten
  la dirección con que se pidió. Si la base no contesta en 1,5 s, una página
  confirmada hace menos de 5 minutos sale igual, en vez de «intenta de
  nuevo»; a los 30 minutos toda página se arma otra vez aunque la huella no
  se haya movido. Hasta 40 MB, y sale primero la menos pedida.
- **Un programa espera su turno, y con la base atrasada se le pide volver
  (2026-12-03).** El servidor distingue a una persona de un programa por el
  nombre con que se presenta (`isMachineAgent`: sin nombre, un nombre que no
  es de navegador, uno que apunta a su propia página o dice `compatible;`, o
  una palabra de rastreador) y arma las páginas de los programas **de a
  una**, dejando a la base tranquila después de cada una tanto como tardó
  (`MachineTurns`). El que no alcanza turno en 3 s recibe 429 con
  `retry-after: 10`. Una página que el servidor ya guarda se le entrega a
  cualquiera sin turno. Además el servidor escucha a la base
  (`DatabaseStrain`): tres lecturas que no contestó en 20 s —una sentencia
  cortada a su límite (`57014`), el pool sin conexiones (`PGRST003`), un 502,
  503 o 504, un tiempo agotado, o sin turno en la `DatabaseGate`— y la da por
  atrasada. Mientras descansa (30 s desde la última falla; el doble cada vez
  que recae, hasta 5 min) los programas reciben 503 con `retry-after` **sin
  leer nada**, y las lecturas de las personas pasan de a dos en vez de a
  cuatro. Una persona nunca espera en el turno de los programas, tampoco
  cuando pide la misma página que uno de ellos tiene en cola. Cloud Run corre
  dos instancias como mucho: cada una manda sus propias lecturas `[Repo]`.
- **Lo que se repite viaja una vez (2026-12-04).** `shared_files.dart` sirve
  en `/_a/<nombre>.<16 cifras del SHA-256>.css|js`, comprimido de antemano y
  con `public, max-age=31536000, immutable`, la hoja de la tienda (cuatro
  variantes: con o sin menú ancho, y con palabras blancas o no sobre el menú
  abierto) y tres scripts: tienda, buscador y menú, tres archivos como eran
  tres elementos, así uno que falla no detiene a los otros. Van donde iban y
  en el mismo orden, así los scripts propios de la página encuentran lo que
  preparan. Los colores y fuentes del tema van en la página como variables
  (`storefrontThemeCss`, `headerMenuThemeCss`): por eso un mismo archivo
  sirve a cualquier sitio. Una versión que el servidor ya no tiene (una
  página armada antes del último despliegue) recibe la de hoy con `no-store`,
  nunca una página sin estilos; un nombre desconocido, 404. El borrador del
  editor los lleva en línea: el lienzo lo dibuja lejos de la tienda `[Repo]`.
- **Lo propio que tampoco cambia, también (2026-12-05).** La portada, las
  páginas del editor y las guías traían en línea las reglas de sus bloques
  (`homePageCss`, 95 KB, 18 KB comprimidos), el carro las suyas y su script, y
  el pago sus reglas y tres scripts (70 KB, 18 KB comprimidos). Los scripts
  son iguales en todos los sitios y se sumaron a los archivos de siempre
  (`sharedPageScript`; el buscador de direcciones lo usa también la cuenta).
  Las reglas dependen del tema, así que son **una hoja por sitio**
  (`siteStylesheet`: `blocks`, `cart`, `checkout`), nombrada por su
  contenido: un tema nuevo es un nombre nuevo. Pasarlas a variables, como el
  menú, no servía: varias de sus consultas `@container` salen del tema, y una
  variable no puede ir en la condición. Cada servidor recuerda las últimas 24
  que dibujó. Si le piden una que no dibujó (la página la armó la otra
  instancia), lee los ajustes del sitio, la dibuja y la entrega:
  inmutable si coincide, y si el tema cambió entre medio, la de hoy con
  `no-store`. La hoja va después de los valores del tema y antes del resto
  de las reglas propias, el mismo orden de cuando estaba todo en línea.
  Medido el 2026-12-05 con el servidor nuevo corriendo en el Mac contra los
  datos reales, en KB comprimidos: portada 63,2 → 44,2, guías 43,0 → 24,9,
  pago 51,8 → 29,6, carro 27,3 → 21,7; `/productos` igual. En las cinco
  páginas, el CSS y el JS que lee el navegador, en orden, es idéntico al de
  la tienda en vivo; el carro y el pago se probaron con un producto
  `[Repo]`. En vivo desde esa noche (Cloud Run `storefront-html-00148-5d8`):
  la portada llega en 44,1 KB comprimidos y las guías en 24,9 `[Prod 2026-12-05]`.
- **El menú, una vez por página (2026-12-06).** Cada página traía el menú
  dos veces con los mismos enlaces: el ancho (47 KB, 5,3 KB comprimidos en
  vinabike.cl) y, más abajo, la hoja del teléfono con sus 21 niveles (56 KB,
  6,0 KB comprimidos). El deflate no los junta: la segunda copia queda más
  lejos que su ventana de 32 KB, así que se pagaba entera `[Prod 2026-12-06]`.
  Los niveles son iguales en todas las páginas del sitio: `PhoneMenu`
  (`phone_menu_view.dart`) los escribe en un archivo del sitio
  (`menu-levels`, HTML, nombrado por su contenido como las hojas del
  2026-12-05, con `noindex`), y la página guarda sólo el primer panel, con la
  fila de la página marcada. El script de la tienda pide el archivo cuando la
  página termina de cargar donde la hoja se puede abrir (se ve su botón) o al
  abrirla, lo pone después del primer panel y marca la fila de la página
  dentro de su nivel. Una fila tocada antes de que llegue abre su nivel
  cuando llega; si no llega, lleva a su página. En pantalla ancha no se pide
  nunca. El menú ancho se queda en la página porque es el que el rastreador
  lee sin scripts. Sin JavaScript una fila con hijas lleva a su página, y un
  grupo sin página propia («Marcas») no abre: antes abría su nivel con
  `:target`. Si le piden un archivo que no dibujó, el servidor lo dibuja del
  menú del sitio, igual que una hoja. Firebase Hosting lo deja pasar tal cual
  porque el sitio de la tienda no usa `cleanUrls`: con esa opción un
  `/_a/….html` se redirigiría sin la extensión y daría 404. El borrador del editor lleva los
  niveles en la página. Medido el 2026-12-06 con el servidor nuevo en el Mac
  contra los datos reales, en KB comprimidos: portada 42,9 → 37,6,
  `/productos` 26,2 → 21,0, guías 24,1 → 18,6, pago 28,8 → 23,1, carro
  21,1 → 15,5; el archivo pesa 4,7 y se baja una vez. Sus 21 niveles son los
  de la tienda en vivo, idénticos salvo la marca de la página `[Repo 2026-12-06]`.
  Publicado el 2026-12-06 a las 06:46 de Chile con «Sí, publica» (Cloud Run
  `storefront-html-00149-qfl`) `[Prod 2026-12-06]`.
- **La página siguiente se adelanta (2026-11-28).** Cada página lleva un
  bloque `speculationrules` (`prefetch`, `moderate`): Chrome, Edge y los
  navegadores de Android hechos sobre ellos piden la página de un enlace
  cuando el puntero lleva 200 ms encima o, en el teléfono, cuando se deja de
  deslizar cerca de él; los demás lo ignoran. Sólo se lee, no se dibuja
  (`prerender` correría los scripts de medición antes de la visita). Quedan
  fuera carro, checkout, cotización, pedido y cuenta. La respuesta se usa
  aunque la página diga `private, no-cache`. En los registros de Cloud Run un
  adelanto se ve igual que una visita: desde ese día los pedidos por página
  cuentan de más, y las visitas se leen en GA4
  ([medición](medicion.md#trampas)).
- **La ficha se lee en un viaje (2026-12-19).** El servidor leía la ficha y
  volvía a la base por las ofertas de lo agotado y las copias de sus fotos:
  de 153 ms de lecturas por ficha (mediana de 39), sólo ~45 eran de la base.
  Ahora `get_public_product_page_v2` trae las dos (`sold_out_offers` y
  `photo_copies`, `20261219043000`) y el servidor sólo pide aparte lo que no
  venga. Los listados y la ficha retirada siguen en dos viajes `[Repo]`.
  En vivo, las mismas 45 fichas antes y después: de 153 a 100 ms de espera a
  la base (mediana) y de 570 a 166 en la décima parte más lenta. El primer
  byte desde Estados Unidos no cambió (776 y 800 ms): desde ahí manda el
  viaje `[Prod 2026-12-19]`.
- **Quién pide las fichas (11 al 18 de diciembre, registros de Cloud Run).**
  27.906 en siete días; 93 % programas. `meta-externalagent` hace el 74 %:
  relee cada ficha unas 9 veces por semana, y el 28 % de lo suyo son productos
  retirados. Las páginas guardadas no les sirven: sólo 444 de 18.113 fichas
  a programas salieron de una copia, porque cualquier venta las vence
  `[Prod 2026-12-18]`.
- **Las conexiones a Supabase duran 30 s (2026-11-28).** Una pregunta por una
  conexión nueva tardó 348 ms y por una abierta ~30 ms. A 10 s, la tienda
  con poca gente pagaba la conexión en cada visita; el borde de Supabase las
  corta a los ~40 s.
- **El armazón viaja sólo cuando cambió (2026-10-31).** Cada página leía el
  armazón entero (`get_public_storefront_shell_v1`: menús, categorías, ajustes
  públicos, tramos de despacho; ~200 kB, ~37 kB comprimido) y los rastreadores
  piden ~4.400 páginas al día: ~0,16 GB diarios, la mayor parte del tráfico de
  Supabase de la tienda `[Prod 2026-10-31]`. Ahora el servidor guarda el último
  armazón con su huella (md5) y, como mucho cada 15 s, pregunta a
  `get_public_storefront_shell_if_changed_v1(p_tenant_id, p_known_stamp)`:
  con la huella vigente la respuesta es sólo `{stamp}` (unas decenas de bytes).
  Un cambio en el editor llega a las páginas en ≤ 15 s. Los medios de pago del
  pie (`get_public_checkout_capabilities`) quedan un minuto. Cada página
  decodifica su propia copia del texto: ninguna comparte filas con otra
  `[Repo 2026-10-31]`.
- **La pregunta ya no arma el armazón (2026-12-10, R-40).** Para responder
  «no cambió», la función armaba el armazón entero y le sacaba su md5:
  ~2.090 preguntas al día a 42,5 ms y ~1.440 bloques cada una, el 4,7 % del
  tiempo de la base. Ahorraba el tráfico, no el trabajo.
  - Desde `20261209235117` (aplicada el 10-dic a las 03:27), la huella sale
    de las escrituras de sus fuentes
    (`get_public_storefront_shell_stamp_v1`): la versión (`xmin` y `ctid`) de
    cada fila que leen sus funciones, más el código y las políticas que las
    leen. Las fuentes: el taller, y del taller sus ajustes, bloques, menús,
    páginas, categorías, zonas, tramos y categorías de bicicleta del
    despacho, más las marcas que nombran sus menús. Ninguna cambia con el
    stock; desde el 04-12 sólo se escribieron con la sincronización diaria de
    reseñas y una página.
  - El armazón se arma sólo cuando la huella cambió. Con la huella vigente,
    como la llave pública: de 31 ms y ~1.190 bloques a 1,6–1,9 ms y 375,
    medido con `explain` en producción; cuando sí cambió, armarlo cuesta
    15–18 ms `[Prod 2026-12-10]`.
  - En el tráfico real, en los registros del borde (`edge_logs`): la mediana
    de cada pregunta bajó de 42–50 ms a 15–24 ms, viaje hasta la base
    incluido, y en la primera hora hubo una sola respuesta con el armazón.
    La primera llamada de cada conexión de la API compila la función y arma
    su plan (~10 ms); desde la segunda, ~1,7 ms `[Prod 2026-12-10]`.
  - La huella se lee en la misma foto (snapshot) que arma el armazón: nunca es
    más nueva que el armazón que acompaña. Por eso no usa los contadores de
    `pg_stat` de la huella de las páginas, que se leen fuera de la foto.
  - No baja de 1 ms: para ser exacta mira ~700 filas. Las variantes que
    bajaban a ~1,1 ms dejaban fuentes afuera o cambiaban exactitud por un hash
    de 64 bits; el ahorro sería ~1 s de base al día.
  - Un servidor que guardaba la huella de antes recibe el armazón una vez:
    la estampa es texto opaco para él.
- **Sin caché de Cloudflare (2026-12-31, R-199).** El Worker
  `vinabike-edge-cache` se hizo en diciembre de 2025 para la portada en
  Flutter. Cuando todas las páginas pasaron al servidor HTML dejó de leerlo
  alguien, y su reloj siguió preguntándole a la base 360 veces al día. Se
  sacaron el Worker, la precarga de `web/index.html` y la segunda lectura que la
  tienda Flutter hacía a los 250 ms sólo para corregir lo que traía el caché:
  ahora lee la base una vez `[Repo 2026-12-31]`.

## Imágenes

- **Todas las fotos en su tamaño (2026-12-10).** El dueño pidió «optimizar
  qué tan rápido y fluido aparecen las imágenes». Cada foto de producto y cada
  foto que el editor puso en el sitio tiene copias WebP de 400, 600, 800,
  1.200, 1.600 y 2.000 px, hasta su propio ancho (`public_image_thumbnails`;
  las hace `scripts/generate_public_image_thumbnails.dart` con `cwebp` en
  cada publicación de la tienda), y cada lugar dice de qué ancho la dibuja
  (`photo_sources.dart`: `PhotoPlace`), así que el navegador baja la justa.
  Una copia que pesa más del 85 % de la foto no se guarda. Antes eran JPEG de
  400 y 800, sólo para las tarjetas de producto; el JPEG además aplastaba la
  transparencia.
- **Una copia se compara con su foto antes de publicarse (2026-12-14).** Del 11
  al 14 de diciembre la portada mostró la bicicleta de Navidad rota, en el
  computador y en el teléfono: la foto estaba sana y la copia no, porque el
  paquete `image` lee mal la transparencia de algunos WebP sin avisar. Ahora un
  WebP lo lee `dwebp`, y las dos se miran a 32 × 32 sobre un fondo claro y uno
  oscuro; si no se parecen, la copia no se guarda y la página usa la foto. Medido
  en 1.920 copias: las sanas difieren hasta 3,1 y las seis rotas, 27 a 30; el
  corte es 10 `[Prod 2026-12-14]`.
- **Para ver qué copia usa una ventana** se lee `currentSrc` en esa ventana: el
  `srcset` cambia de archivo con el ancho, y en otra puede verse bien. La tienda
  guarda la lista de copias diez minutos, y la página ya dibujada se rehace con el
  próximo cambio de la base: sacar una copia se nota con dos cambios `[Repo]`.
- **Aparecen antes de llegar a ellas.** Con la página ya cargada y quieta, el
  navegador trae de a cuatro las más cercanas a lo que se ve
  (`photos_script.dart`); una que llega tarde entra con un fundido, no de
  golpe. No lo hace con ahorro de datos ni en 2G/3G.
- **Medido el 2026-12-10**, la tienda publicada contra la del repo `[Repo]`:

  | | Pesaba | Pesa | Fotos listas antes de bajar |
  |---|---|---|---|
  | Portada, computador | 2,27 MB | 1,56 MB | 16 de 28 → 30 de 30 |
  | Portada, teléfono | 2,06 MB | 1,24 MB | 10 de 18 → 19 de 19 |
  | Una ficha de producto | 0,65 MB | 0,22 MB | 2 de 11 (teléfono) → 11 de 11 |

  **En vivo desde la 1.0.95** `[Prod 2026-12-11]`: la portada en el teléfono
  pasó de 2,33 a 1,24 MB y en el computador de 2,50 a 1,61; una ficha pesa
  0,21 MB; y todas las fotos de la ventana están listas antes de bajar (19 de
  19, 29 de 29, 11 de 11). La primera pasada hizo 1.614 fotos en 18 minutos,
  ninguna fallida; al primer intento cayó por un permiso (R-71). Las copias
  JPEG de antes quedan sueltas en el almacenamiento (~130 MB).
- **El `src` es la foto original (2026-12-28).** Antes las tarjetas ponían ahí la
  copia de 400 px, y Google la tomaba por otra foto. Con `srcset` de anchos el
  navegador nunca pide el `src`: baja las mismas copias que antes, comprobado en
  vivo contra local `[Repo]`.
- **Las fotos y los logos de los menús esperan sin dirección** (`menuPhoto`,
  `data-src`) hasta que el puntero o el foco llegan al encabezado, o se abre un
  nivel en el teléfono. Los 20 logos de «Marcas» tardan lo mismo en verse
  (296–314 ms contra 277–326) `[Repo 2026-12-28]`.
- **Toda foto pública sale abierta a Google (2026-12-28).** Supabase Storage
  entrega con `x-robots-tag: none` lo que se guardó sin esa cabecera, y sólo la
  acepta al guardar. La misma tarea de las copias guarda de nuevo, byte por byte
  y con el mismo nombre, cada foto que la tienda muestra y que siga cerrada
  (`PhotoStorage.showInGoogle`), y las copias nacen abiertas. Costo cero. Con
  los mismos bytes, la red de entrega cree que es la foto que ya tiene y repite
  la respuesta vieja: por eso después de guardar se le pide que la suelte
  (`DELETE /storage/v1/cdn/<balde>/<ruta>`), y en segundos sale abierta. A una
  con espacios en el nombre contesta «listo» y no la suelta: sale abierta cuando
  vence esa copia. El 2026-12-28 se abrieron las 1.651 que había, sin otro
  cambio en el almacén, y quedaron 12 así `[Prod 2026-12-28]`. Una
  foto subida hoy queda abierta en la publicación siguiente. Para comprobarlo se
  pide con `GET` y `Range: bytes=0-0`: a un `HEAD` el almacén le contesta `none`
  aunque esté abierta `[Prod 2026-12-28]`.
- **De dónde venía: fotos de tarjeta (2026-10-05).** Las copias de 400 y
  800 px nacieron para las tarjetas: en 40 fotos al azar, 120 KB la original,
  19,6 KB la de 400 px, 64 KB la de 800 px `[Prod 2026-10-05]`.
- **«Productos destacados» mostraba la foto original** (`product.imageUrl`),
  no la optimizada de la que salen las copias: en la portada, una captura de
  pantalla en PNG de 267 KB compitiendo con la foto principal en el teléfono
  lento. Desde el 2026-10-05 el bloque usa `publicProductPrimaryImageUrl`
  (la misma primera foto que el catálogo) en el servidor y en el editor: las
  dos primeras tarjetas bajaron de 308 a 47 KB en un teléfono `[Prod 2026-10-05]`.
- **Medido en vivo tras publicar las dos cosas** (teléfono lento: CPU ×4,
  1,6 Mbps, 150 ms; caché fría; 2026-10-05, release `8399d0fd`): portada
  texto 0,9 s, foto principal 2,7 s (antes 4,0), carga completa 2,8 s (antes
  5,2); `/contacto` 0,7 s; `/servicios` 1,4 s `[Prod 2026-10-05]`. La portada
  Flutter tardaba ~20 s en su primer cuadro.
- El editor guarda una versión web optimizada (`website-optimize-image`) y, al
  elegir una imagen vieja de la biblioteca, la optimiza (`<nombre>-src<hash>-<uuid>-web.webp`,
  reutilizada si ya existe; WebP > 300 KB también) `[Repo]`.
- Carrusel: la diapositiva 1 pasó de PNG 1 MB a WebP 59 KB; la foto de la portada
  de JPEG 168 KB a WebP 82 KB. La campaña de cámaras (diapositiva 3) pasó de
  PNG 2.085 KB a WebP 118 KB, elegida otra vez en la biblioteca del editor,
  que la optimiza al usarla (2026-10-06). Ninguna imagen que baja la portada
  pasa de ~120 KB `[Prod 2026-10-06]`.
- **El carrusel de la portada desde el 2026-11-27:** 53 imágenes WebP,
  2,9 MB entre todas, y cada pantalla baja sólo las de su composición. Al
  cargar, un teléfono baja la primera diapositiva y deja lista la segunda:
  unos 215 KB (la principal, 54 KB). Un escritorio, unos 630 KB (la
  principal, 142 KB; lo demás es la bicicleta recortada, 392 KB). Si el
  visitante mira las siete, 0,96 MB en teléfono y 2,1 MB en escritorio, una
  sola vez: van con caché de un año. Los fondos pesan poco porque no llevan
  texto ni producto (13 a 155 KB) y sus sangrías, 1 a 9 KB. Lo pesado son
  los recortes con transparencia: cassette 463 KB, bicicleta 392 KB y
  neumático 315 KB en escritorio, así que «ninguna imagen de la portada pasa
  de ~120 KB» ya no vale para ellos `[Prod 2026-11-27]`.
- La biblioteca no lista `.avif` (`listAssets`).

## Presupuesto del bundle

El build falla si `main.dart.js` pasa 6,9 MB crudos o 1,95 MB gzip
(`check_storefront_bundle_budget.sh`). Es el freno para que el peso no crezca
sin que nadie lo decida.

También limita lo que se carga aparte (los fragmentos `deferred`: 3,5 MB en
total, 1,6 MB el más grande). Cuenta sólo los que el programa usa: en el Mac,
Flutter copia además los de compilaciones anteriores, y el 2026-12-15 eso
mostró 59 fragmentos donde había 32.

**Las páginas del ERP que abre el editor piden el marco con `ErpFrame`
(2026-12-15).** `main.dart` instala ahí `MainLayout`; la tienda no instala
nada, y el compilador deja afuera el menú, las bandejas y el chat.
`test/unit/storefront_without_erp_frame_test.dart` recorre lo que la tienda
importa y falla si reaparece cualquiera de los dos. Era la tercera vez que un
cambio del ERP dejaba a la tienda sin publicar por lo mismo, y la regla escrita
de más abajo no lo había evitado: la 1.0.114 rehízo la tabla de trabajos, sus
pasos venían colgando del chat, y un fragmento llegó a 1,63 MB. Con el marco y
el chat afuera, lo diferido bajó de 4,02 a 2,98 MB y el principal de 1.850 a
1.786 KB gzip `[Repo, medido en el Mac]`. El botón «WhatsApp» de un pedido se
ofrece sólo en el ERP: la tienda no tiene barra donde abrir el chat, y ahí el
toque no hacía nada.

**El 2026-10-10 la tienda dejó de publicarse**
con la 1.0.20: el fragmento del ERP que el editor carga pasó de 1,41 a 2,09 MB
porque el catálogo nuevo envolvía su página en `WebsiteAdminShell`, y ese
marco trae el `MainLayout` del ERP entero (mensajería, avisos, correo), aunque
el editor sólo usaba la versión sin marco. Se separó: el editor usa
`WebsiteCatalogWorkspace` y sólo la ruta del ERP usa `WebsiteCatalogPage` con
el marco; quedó en 1,43 MB y el principal bajó 200 KB. Lo que el editor de la
tienda importa no puede tocar `main_layout.dart`; se mide con
`flutter build web --release -t lib/main_store.dart` y el script, igual que CI,
antes de subir.

## Trampas

- **jaspr sangra cada línea de un `RawText` (2026-12-04).** El script de la
  tienda pesaba 70 KB en la página contra 62 KB en el código: 8 KB de
  espacios en cada visita. Un archivo de `/_a/` va tal cual `[Repo]`.
- **Un valor del tema no entra a un archivo compartido.** El archivo es el
  mismo para todos los sitios: un color o una fuente del editor va como
  variable en la página y la regla lo lee con `var()`. `headerMenuRulesCss`
  es `const`, así Dart no deja meterle uno; las reglas de la tienda reciben
  sólo `lightMenuSurface`, que es una de sus variantes `[Repo]`.
- **Lo que todavía pesa en cada página (2026-12-04).** Los estilos de los
  bloques de la portada y de las páginas del editor (`homePageCss(theme)` y
  sus partes: 95 KB, 19 KB comprimidos, con el tema metido en cada regla),
  los propios del carro y del pago (23 KB) y el menú escrito dos veces,
  ancho y teléfono (~6 KB comprimidos) `[Repo 2026-12-04]`. Los bloques, el
  carro y el pago salieron de la página el 2026-12-05 y el menú del teléfono
  el 2026-12-06 (arriba; plan de raíz, R-13).
- **Una lectura que la base corta le cuesta más que una que contesta
  (2026-12-03).** Una ficha son ~200 ms de base; cortada a los 3 s de `anon`
  son 3 s, quince veces más, y encima el rastreador la pide de nuevo. Un
  servidor que sigue mandando lecturas a una base atrasada la mantiene
  atrasada: ese día un rastreador (`crwl/0.1`, dos fichas por segundo, de
  17:57 a 19:33) pidió 4.133 veces las 1.391 fichas, 3.202 de las 4.608
  respuestas de la tienda fueron 503 —2.925 al propio rastreador, 208 de 377
  a otros programas (Google, Meta, Bing) y 69 de 97 a personas— y el taller
  quedó esperando detrás. El mismo recorrido el 27 de noviembre a las
  04:26 tomó doce minutos, con 0,3 s por ficha y tres errores: la `DatabaseGate`
  de cuatro lecturas alcanza de noche y no encima del día del taller. Lo que
  faltaba no era un límite más bajo sino **soltar cuando la base dice que no
  puede** `[Prod 2026-12-03]`.
- **Quién es el visitante no está en el registro de Cloud Run
  (2026-12-03).** Hosting reenvía a Cloud Run, y `httpRequest.remoteIp` es
  el proxy de Google: Googlebot, Meta, Bing y el rastreador de ese día salían
  todos de las mismas redes. Por agente (`httpRequest.userAgent`) sí se
  distingue. Un escáner que se presenta como Chrome de Android (1.007
  pedidos en 3 minutos a las 16:15, probando `/.env` y `/.aws`) pasa por
  persona: lo frena la base atrasada (lecturas de a dos), no su nombre. Un
  límite por visitante necesita su dirección, y no se sabe todavía en qué
  encabezado llega `[Prod 2026-12-03]`.
- **Un 429 no lo reintenta la comprobación de la publicación.**
  `check_storefront_html_routes.mjs` sólo reintenta desde 500, así que su
  agente (`vinabike-publication-check`) cuenta como propio y no entra al
  turno de los programas. Un guion nuevo que recorra la tienda se presenta
  con ese nombre o reintenta el 429 respetando `retry-after`.
- **Leer un producto pasaba por el buscador (arreglado el 2026-12-04).** La
  ficha le costaba a la base 220 ms y 19.000 bloques por visita: la lectura
  del catálogo (`get_public_products_without_inventory_reservations`) era una
  sola sentencia de 37 kB que también buscaba, Postgres 17 la planificaba en
  cada llamada (25 ms para traer un producto que se lee en menos de 1) y la
  ficha la llama nueve veces; «relacionados» calculaba la medida de los 563
  productos ofrecidos antes de saber cuáles eran candidatos, y «va con»
  armaba todos los neumáticos y cámaras aunque la ficha fuera de una cadena.
  Desde `20261204060000` y `20261204070000` el catálogo, el buscador,
  «relacionados» y «va con» leen lo que necesitan: **62–105 ms por ficha**
  (185 ms la primera de una conexión nueva), con las mismas respuestas
  —comparadas fila por fila con el catálogo real antes y después— `[Prod
  2026-12-04]`. Quedaban ~40 ms de «relacionados» y 11–25 ms de validar la
  ficha técnica en cada visita: ver la trampa siguiente. Dos cosas del camino: marcar `materialized`
  las CTE no cambia nada (`explain` reparte el tiempo de una CTE entre quienes
  la leen), y **quitar** el guardado (`not materialized`) sí, cuando la CTE
  calcula para todas las filas algo que usan pocas. Causas, método y trampas
  en `AGENT_DATABASE_CONTRACT.md`, «La ficha de la tienda».
- **La ficha rehacía sus planes en cada visita (arreglado el 2026-12-19).**
  De 35,1 a 13,6 ms por ficha, medido en producción con las mismas respuestas
  para los 1.889 productos. Leer un producto costaba 4 ms fijos, fuera uno o
  61, y se hacía 3 veces por ficha (hasta 11 en neumáticos y cámaras); los
  «relacionados» puntuaban 501 productos para quedarse con 18; y la ficha, su
  ficha técnica y las ofertas de lo agotado estaban escritas como funciones
  SQL, que PostgreSQL 17 planifica en cada llamada (`20261219040000` a
  `20261219042000`). `supabase/tests/public_reads_keep_their_plans.sql`
  nombra las que la tienda pide en cada visita: una lectura nueva se agrega
  ahí `[Prod 2026-12-19]`.
- **Los listados y los filtros leían el catálogo entero (arreglado el
  2026-12-19).** El listado de una categoría bajó de 18,2 a 8,7 ms en la
  base y sus filtros de 42,0 a 20,6, con las mismas respuestas en 4.922
  pedidos. Para mostrar los ~320 con stock se leían ~1.270 fichas con su
  descripción y sus fotos (`20261219046000`), y lo que va a pedido se armaba
  dos veces (`20261219045000`). Una búsqueda sigue en ~200 ms: puntúa el
  catálogo completo `[Prod 2026-12-19]`.
- **La huella se lee antes de armar la página, nunca después (2026-11-28).**
  La copia se guarda con la huella que la base tenía antes de sus lecturas:
  un cambio que cae a mitad la encuentra vieja y la rehace. Al revés
  (armar, después leer la huella) una página con datos viejos quedaría
  guardada bajo la huella nueva hasta el próximo cambio. Por lo mismo, cuando
  la huella se mueve el servidor vuelve a pedir lo que guarda por su cuenta
  (el armazón, 15 s; los medios de pago, 1 min): armada con el armazón de
  antes, la página quedaría guardada con el menú viejo.
- **Una lectura nueva de una página pública trae su tabla a la huella.** La
  lista es `private.public_storefront_watched_tables_v1()`. La comprobación
  `supabase/manual_checks/verify_public_storefront_change_stamp.sql` recorre
  los cuerpos de las funciones desde las que llama el servidor (76 funciones,
  42 tablas el 2026-11-28) y falla nombrando la tabla que falta: se corre
  contra producción después de agregar una lectura. Una tabla sin vigilar no
  queda vieja para siempre, sólo hasta 30 minutos.
- **Una regla que mira la hora no mueve la huella.** «A pedido» exige que el
  archivo del proveedor tenga menos de 3 horas: cuando vence, ninguna tabla
  se escribe y la página guardada sigue ofreciendo el producto. Por eso una
  página dura 30 minutos como mucho, y no horas.
- **Los contadores de escritura no se ven dentro de la transacción.** Se
  suman al confirmarse, así que un pgTAP (una sola transacción con
  `rollback`) no puede probarlos: se probaron con sesiones separadas en la
  base local. Lo que sí cambia dentro de la transacción es la versión de la
  fila, y ahí la primera versión de la huella falló su prueba: usaba sólo
  `xmin`, que es igual para una fila insertada y editada por la misma
  transacción; lleva también `ctid`.
- **El relevo de Hosting espera la página entera.** Firebase Hosting no manda
  el primer byte hasta tener todo el cuerpo de Cloud Run, y cada ~30 KB más
  son otra ida y vuelta al servidor. De los ~70 KB comprimidos de una página,
  20 son CSS y 26 JavaScript que viajan repetidos en cada visita (la portada:
  34 y 28 de 91). Sacarlos a archivos con caché ahorra una ida y vuelta por
  página a quien está lejos, y a cambio la primera visita pide dos archivos
  más: no se hizo; está en [pendientes](estado-y-pendientes.md#lo-puede-hacer-un-agente).
- **La tienda era más lenta con poca gente, y la mediana del día lo
  escondía.** Mirar una sola hora con un rastreador encima (0,30 s) habría
  dicho que no pasaba nada. Se compara el mismo tramo horario de varios
  días, por tipo de página, con los registros de Cloud Run.
- **Revisar el sitio en vivo también es carga (2026-11-27).** Tras publicar
  la portada revisé de más: capturas en siete anchos y, por un filtro mal
  puesto, los ~150 enlaces de la página en vez de los 13 del carrusel, uno
  tras otro, sobre un servidor recién desplegado y sin nada en memoria. La
  base se quedó sin responder tres veces por 20–30 s y la tienda contestó 42
  veces 503 en doce minutos, 26 de ellas a rastreadores y visitas. No fue el
  carrusel: con el mismo contenido, minutos después, la portada leía sus
  datos en 0,4–0,6 s, y el 26-nov había pasado igual sin él. La cabecera
  `server-timing` del servidor separa lectura (`data`) de dibujo (`render`),
  y `cron.job_run_details` con «job startup timeout» delata la pausa de la
  base. Una revisión en vivo pide pocas páginas, sólo lo que cambió, y
  espaciadas; el tamaño de la base sigue por decidir
  ([pendientes](estado-y-pendientes.md#depende-del-dueño)) `[Prod 2026-11-27]`.
- Saltarse el relevo de Hosting para ganar el viaje también se salta su caché
  compartida. Desde el 2026-10-25 nada guardaba las sugerencias entre visitas,
  aunque decían `s-maxage=300`, y cada tecla de cada visita fue a la base.
  Se vio el 2026-10-29, con una búsqueda de cada seis en 503. Lo que guardaba
  el borde, ahora lo guarda el servidor.
- En la consola del navegador, un 503 del buscador aparecía como error de
  CORS («No 'Access-Control-Allow-Origin' header»). La caja lee `/buscar`
  desde otro origen, y la respuesta de error salía sin el permiso, así que el
  navegador escondía el código. Desde el 2026-10-29 el 503 de `/buscar` lleva
  el permiso. Ante un error de CORS en la caja, se buscan los 503 en los
  registros de Cloud Run antes de revisar la configuración del permiso.
- Medir una consulta sola no dice cómo se porta en la tienda. En la base Micro
  una búsqueda tarda ~100 ms a solas y pasa de 3 s con poca carga junta. Se
  mide con la batería de cliente (`customer_search_battery.py --workers 1`) y
  se leen los `postgres_logs` («canceling statement due to statement timeout»).
- Juzgar con un solo número de PageSpeed: varía entre corridas y es laboratorio.
- `pagespeed.web.dev` no termina en una pestaña de fondo ni en el navegador
  integrado con el panel oculto.
- Un `<canvas>` no cuenta como LCP: el LCP de una página Flutter pura es el logo
  o la imagen HTML que haya.
- Precargar `main.dart.js` compite con la foto del LCP.
- Creer que `fetchpriority="low"` en las fotos de abajo deja pasar a la del LCP:
  con fotos de 100 KB igual se reparten el ancho de banda (medido 2026-10-05,
  sin cambio apreciable). El arreglo es el tamaño, no la prioridad.
- Una regla SQL que se aplica a cada fila tiene que poder **incrustarse**: una
  función `language sql` sin `security definer`, sin `set` y **sin
  subconsultas** (`exists`, `in (select …)`) el planificador la pega dentro de
  la consulta; con una sola subconsulta se llama fila por fila. La regla de
  venta (2026-10-10) llevaba un `exists` para la categoría y **duplicó el
  listado público** (~50 → ~110 ms). Se movió esa pregunta a su propia
  función y volvió a ~51 ms (`20261010020000`). Medir con `EXPLAIN (ANALYZE)`
  antes y después de tocar una función que usan las lecturas públicas.
  **Tampoco se incrusta** una función `immutable` cuyo cuerpo llama algo
  `stable` (`concat_ws` lo es): la huella de los documentos de búsqueda
  (`catalog_search_source_md5_v1`, `20261025040000`) era `immutable` y con
  `set search_path`, y costaba 44 ms por lectura contra 6,7 ms escrita en
  línea, en **toda** lectura del catálogo, con término o sin él: el catálogo
  sin término subió de ~78 a ~110 ms ese mismo día y nadie lo midió hasta
  la tarde. `20261025060000` la deja `stable` y sin `set` (60–78 ms). Se
  comprueba en `pg_proc` (`provolatile = 's'`, `proconfig is null`) y con la
  prueba pgTAP del dueño de la función `[Prod 2026-10-25]`.
- Declarar el TTF completo para «todo lo que no es latino»: el navegador lo
  baja para cualquier carácter de ese rango aunque el archivo no lo tenga. Un
  emoji en una reseña de Google (👌, ✨) hacía bajar `Barlow-Regular.ttf`
  (102 KB) en cada portada para nada; desde el 2026-10-24 cada familia
  declara sólo lo que su `cmap` trae (`storefrontFullFontRanges`) y
  `storefront_fonts_test.dart` lee los TTF y falla si algo queda fuera.
  Se encuentra listando los caracteres visibles fuera del rango latino de la
  página (`TreeWalker` sobre el texto) `[Prod 2026-10-24]`.
- Llamar una función SQL grande «por si acaso»: Postgres la **planifica en
  cada llamada**, aunque reciba un arreglo vacío. La que arma los documentos
  (~300 líneas) costaba ~150 ms sin hacer nada; se llama con
  `cross join lateral … where cardinality(ids) > 0` y no corre si no hay qué
  armar (`20261025050000`) `[Prod 2026-10-25]`.
- Un `not exists` entre dos CTE materializadas no tiene índice: se corre como
  bucle anidado (1.183 × 600 ≈ 700.000 comparaciones, 148 ms). Un `left join`
  a la tabla por su llave y `where … is null` lo resuelve con el índice
  `[Prod 2026-10-25]`.
- Medir desde el Mac del dueño: **sale a internet por Seattle** (el CDN
  responde desde `cache-bfi`, GA4 lo ubica ahí). Cada viaje a Cloud Run en
  São Paulo cuesta ~200 ms ida y vuelta desde ahí, en cualquier región
  (gcping: São Paulo, Santiago y us-east1 dan 160–270 ms), contra ~22 ms de un
  archivo del CDN. Lo que el dueño ve en la caja no es lo que ve un cliente en
  Chile; el tiempo del servidor está en los registros de Cloud Run
  (`httpRequest.latency`) `[Prod 2026-10-25]`.
- Medir la velocidad de una búsqueda desde el servidor local: lee la base en
  São Paulo desde Chile, así que el tiempo no dice nada; sólo sirve para ver
  que la caja pinta y que el CORS responde. Se mide en producción con
  `explain (analyze, timing off, summary on)` por llamada y en vivo con
  `curl -w` contra los dos orígenes.

## En el código y la base

- Instantánea: `scripts/storefront_instant_page/` (la inyecta el generador),
  contrato en `docs/architecture/storefront-instant-page.md`.
- Medición en el sitio: evento GA4 `store_ready` con `load_ms` y `load_bucket`
  ([medicion](medicion.md)).
- Presupuesto: `scripts/check_storefront_bundle_budget.sh`.
- Archivos compartidos: `SharedFile`, `sharedStylesheet`, `sharedScripts` y
  `sharedFileResponse` en `services/storefront_html/lib/src/shared_files.dart`;
  los valores del tema en `storefrontThemeCss` (`storefront_css.dart`) y
  `headerMenuThemeCss` (`mega_menu_view.dart`); una página leída como la arma
  el navegador, `_withSharedFiles` en `test/storefront_handler_test.dart`.
- Páginas guardadas: `PageCopies` y `pageCopyKey` en
  `services/storefront_html/lib/src/page_copies.dart`; `_keptPage` en
  `storefront_handler.dart` dice qué rutas se guardan y
  `SupabasePublicReads.changeStamp` pregunta la huella, fuera de la
  `DatabaseGate`. En la base, `get_public_storefront_change_stamp_v1` y
  `private.public_storefront_watched_tables_v1` (`20261128083000`; vigila
  `catalog_search_documents_pending` desde `20261209235343`), con su
  pgTAP `supabase/tests/public_storefront_change_stamp.sql` y su comprobación
  `supabase/manual_checks/verify_public_storefront_change_stamp.sql`.
- Turno de los programas y base atrasada: `isMachineAgent`, `DatabaseStrain`
  y `MachineTurns` en `services/storefront_html/lib/src/machine_turns.dart`;
  `SupabasePublicReads` avisa cada lectura sin respuesta (`_saysNoRoom`),
  `DatabaseGate` baja a dos con la base atrasada, `PageCopies.answer` no
  comparte la página de un programa (`shared`) y `storefrontHandler` responde
  el 429 o el 503 (`_slowDown`). Las instancias, en `deploy_cloud_run.sh`.
  Cómo se diagnostica la máquina de la base: `just db-machine` y
  `just db-logs` (`docs/development/AGENT_DATABASE_CONTRACT.md`).
- Página siguiente: `nextPageSpeculationRules` en
  `services/storefront_html/lib/src/site_layout.dart`.
- Armazón con huella: `SupabasePublicReads._shell` en
  `services/storefront_html/lib/src/public_reads.dart` y la función
  `get_public_storefront_shell_if_changed_v1` (`20261031010000`); su huella,
  `get_public_storefront_shell_stamp_v1` (`20261209235117`, R-40), con su
  pgTAP `supabase/tests/public_storefront_shell_write_stamp.sql` y su
  comprobación `supabase/manual_checks/verify_public_storefront_shell_write_stamp.sql`,
  que falla si el armazón lee una tabla o llama una función que la huella no
  nombra.
- Buscador: `catalog_search_documents`, las anotaciones
  `catalog_search_documents_pending`, `catalog_search_documents_refresh_v1`
  (la llama la pasada única `vinabike_due_work` cuando hay anotaciones) y
  `catalog_search_documents_reconcile_v1` (cron
  `catalog_search_documents_reconcile`, cada noche, todo); la caja
  `services/storefront_html/lib/src/search_overlay_view.dart` pregunta a
  `STOREFRONT_SEARCH_ORIGIN` (lo pone `services/storefront_html/deploy_cloud_run.sh`).
- Fuentes de la tienda HTML: `scripts/fonts/subset_storefront_fonts.sh` corta
  `web/fonts/*.latin.woff2` (Hosting los sirve en `/fonts/`);
  `services/storefront_html/lib/src/storefront_fonts.dart` los declara con el
  mismo rango y precarga la del título.
