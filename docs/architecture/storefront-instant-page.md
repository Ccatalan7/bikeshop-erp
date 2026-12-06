# Página instantánea de la tienda

**Estado:** construida y medida en local el 2026-09-24; publicación autorizada
por el dueño con la trazabilidad visual pendiente (ver «Trazabilidad visual»).
Cubre fichas, categorías y la portada (cuando su primer bloque es un carrusel
que dibuja igual, ver «Portada»); catálogo raíz y resto de las rutas siguen
sólo con Flutter.

## Por qué existe

En un móvil lento (1,6 Mbps, 150 ms, CPU ×4) la tienda Flutter aparece a los
~20 s: antes baja ~1,3 MB de `main.dart.js` y ~1,6 MB de CanvasKit. Hasta
entonces el visitante veía sólo el logo, y el LCP que medía Google era ese logo
(PageSpeed móvil de la portada: 26, LCP 16,8 s, 2026-09-24). La página
instantánea muestra la ficha o la categoría con el primer paint, desde el HTML
que el generador de snapshots ya escribe para cada ruta, y Flutter la retira
cuando dibujó la suya.

Es la evolución HTML-first que permite `.github/copilot-instructions.md`
(«HTML-first storefront evolution is allowed»): un **consumidor**, nunca un
segundo dueño de contenido.

## Medición (2026-09-24)

Mismo build local, Chrome headless con red de 1,6 Mbps / 150 ms, CPU ×4 y
412×823, perfil nuevo por carga, cabeceras de caché iguales a `firebase.json`,
mediana de 3 cargas; «sin» es la misma página sin la plantilla:

| | Primer contenido | LCP | Tienda lista (`store_ready`) | Traspaso |
|---|---|---|---|---|
| Ficha, sin | 0,4 s (logo) | 0,5 s (logo) | 21,0 s | — |
| Ficha, con | 0,27 s | 2,6 s (foto) | 20,9 s | 22,3 s |
| Categoría, sin | 0,4 s (logo) | 0,5 s (logo) | 20,3 s | — |
| Categoría, con | 0,26 s | 0,26 s (título) | 20,3 s | 22,0 s |
| Categoría, con, escritorio 1366×900 | 0,36 s | 0,36 s (título) | 21,1 s | 23,1 s |
| Portada, sin | 0,4 s (logo) | 0,5 s (logo) | 20,6 s | — |
| Portada, con | 0,29 s | 4,1 s (foto) | 21,8 s | 22,4 s |
| Portada, con, escritorio 1366×900 (1 carga) | 0,28 s | 4,3 s (foto) | 21,7 s | 22,5 s |

La tienda no llega más tarde. Lo que costaba ~1 s era el logo del
encabezado (PNG de 3300×887, 104 KB), que la instantánea bajaba en los
primeros segundos: se reemplazó por un WebP sin pérdida de 1000 px (15 KB),
que usa también la tienda.

## Dueño → control → operación → consumidores

| Dato | Dueño | Control | Consumidor instantáneo |
|---|---|---|---|
| Nombre, fotos, precio, SKU | `products` | Ficha del producto en el ERP | `buildSeoInstantProductTemplate`, vía `PublicCommerceProductProjection` (la misma proyección que la ficha Flutter) |
| Portada de la categoría (título, descripción, imagen, altura, velo, alineación) | `product_categories` + `WebsiteCatalogPresentation` | Catálogo web › Categorías › Presentación | `buildSeoInstantCategoryTemplate` |
| Colores y fuente de títulos | `website_settings` `theme_*` | Editor web › Tema | `SeoInstantPageTheme` (mismo lector de color que `WebsiteResolvedTheme`: `parseWebsiteThemeColorValue`) |
| Logo | `website_settings` `logo_url` → `tenants.logo_url` → empaquetado (sólo tienda canónica) | Editor web › Encabezado | `storefrontFirstLogoSource`, el mismo orden que `StorefrontLogoResolution` |

Nada de esto se edita en la instantánea ni tiene copia propia: se regenera en
cada build de la tienda.

## Rutas

- **Con instantánea:** `/productos/<slug>/<sku>`,
  `/productos/categoria/<slug>` y `/` (portada, con condiciones).
- **Sin ella (Flutter solo, splash con logo):** `/productos`, `/servicios`,
  páginas del CMS, carrito, checkout, cuenta y todo lo demás.
- La categoría muestra la portada real y, bajo 700 px, una **grilla
  reservada**, no productos: qué productos van primero lo decide la consulta
  de la tienda (orden, política de stock, tamaño de página según el ancho),
  que la instantánea no replica. Replicarla daría un reordenamiento visible al
  traspaso.
- Desde 700 px `ProductCatalogPage` pone los filtros en una columna lateral
  de 236 px y la grilla a su derecha. Una grilla a todo el ancho saltaría al
  traspaso (medido a 1366×900: empezaba ~90 px más abajo y 300 px más a la
  izquierda), así que bajo la portada queda el fondo y Flutter llena ese
  espacio vacío sin mover nada de lo que ya estaba.

## Portada

La portada es el `index.html` de la raíz, y Firebase sirve ese mismo archivo
en toda ruta sin snapshot propio (carrito, checkout, cuenta…). Por eso:

- La plantilla lleva `data-ip-path="/"` y el script sólo la monta en `/`
  (o `/index.html`). En el carrito no se monta y el splash queda como antes.
- La foto no se precarga en `<head>`: la baja el `<img>` de la instantánea al
  montarse (prioridad alta), así ninguna otra ruta la descarga.
- El generador la inyecta en el `index.html` que escribe en la raíz, no en
  `baseHtml`, que es la base de los demás snapshots.

Dibuja lo que `PublicHomePage` muestra en la primera pantalla cuando el primer
bloque visible es un carrusel: el encabezado flotante (velo automático de
`PublicStoreLayout`, negro 52 % → 24 %, logo en blanco), la primera
diapositiva (`WebsiteCarouselBlockContent._buildSlide`: foto «cover» sobre
`#1a1a1a` con su punto focal, título en la fuente de títulos a 900 con 3 px de
espaciado y alto 1,12 de `displayLarge` M3, subtítulo en la de cuerpo a 600,
blanco al 70 %, alto 1,33 de `headlineSmall`, botón «outline» de
`WebsiteThemeBuilder` con la densidad (-1, -1) y `shrinkWrap` de
`PublicStoreTheme`) y los puntos. Las flechas llegan con la tienda: sólo se
agregan, no mueven nada.

Medido contra la portada real a 412 px: título en tres líneas a 40 px, subtítulo
en dos a 32 px y botón de 145 × 40 px con 20 px a los lados, la columna
centrada en los 750 px de la diapositiva.

Sin instantánea (queda el splash) si el primer bloque no es un carrusel, si la
diapositiva tiene video, composición o una clave que la instantánea no conoce,
si el formato del texto hace algo más que tamaño y centrado, si el botón no es
«outline» o apunta a una ruta no publicada, o si el encabezado no es el
flotante automático. `buildSeoInstantHomeTemplate` devuelve `null` y el
generador lo informa.

La portada avisa desde `PublicHomePage` al tener la composición pública, con
la foto de la primera diapositiva decodificada.

En la portada la tienda queda lista ~1,2 s más tarde (tabla de «Medición»):
la foto de la diapositiva (165 KB) y las fuentes bajan mientras carga Flutter,
cuando antes la foto se pedía recién al arrancar la tienda. La portada
completa aparece a la misma hora que antes; lo que cambia es que desde 0,3 s
se ve la portada en vez del logo. Achicar esa foto es lo que acerca su LCP a
los 2,6 s de la ficha.

## Traspaso

1. El generador inserta en cada snapshot, en `<head>`, la hoja
   (`<style id="instant-page-style">`, de
   `scripts/storefront_instant_page/instant_page.css`), el tema
   (`<style id="instant-page-theme">`) y un `preload` de la foto principal con
   prioridad alta; y antes de `#app-shell`, `<template id="instant-page-template">`
   seguido del script (`<script id="instant-page-script">`, de
   `instant_page.js`). Quita el `preload` del logo del splash y lo vuelve
   `lazy`: la instantánea lo tapa, y no debe competir con la foto.
2. El script clona la plantilla en `#instant-page` (capa fija encima del
   splash), marca `<html class="ip-covered">` para ocultar el logo (el splash
   todavía no existe cuando corre) y expone `window.vinabikeInstantPage`
   (`release`, `arm`). En una página sin script, la tienda recibe `undefined`
   y no hace nada.

**Por qué la hoja y el script no viven en `web/index.html`:** CI no publica
ese archivo. Antes de cada build, `scripts/sync_seo_index.sh` lo reescribe
entero desde la plantilla que lleva adentro. La primera publicación (PR #50,
2026-09-24) tenía la hoja y el script en `web/index.html`: funcionó en local y
en las pruebas, y en vivo la plantilla llegaba sin nada que la montara (logo a
los 0,8 s, tienda a los 20,6 s, igual que antes). Ahora el generador es su
único dueño y aborta si `web/index.html` vuelve a traer el script.
3. `PublicStoreBootstrap` oculta el splash como siempre; `hideHtmlLoadingScreen`
   además llama `arm()`, que retira la instantánea a los 8 s si la ruta nunca
   avisa. Un error de arranque la retira de inmediato.
4. La ruta avisa con `releaseInstantPageWhenReady`: la ficha cuando tiene el
   producto (o sabe que no existe) **y** su foto principal está decodificada
   (máx. 1,5 s); el catálogo cuando dejó de cargar; la portada cuando tiene su
   composición y la foto de la primera diapositiva. La retirada ocurre después
   de ese frame, con un fundido de 200 ms, y el nodo se elimina del DOM (no
   queda un duplicado oculto para lectores de pantalla ni para el render de
   Google).

La instantánea no tiene botones de compra, carrito ni búsqueda: nada
interactivo que no funcione hasta que Flutter tome el control. Sus enlaces
(logo) son navegaciones reales.

## Primero la foto

**Causa (2026-09-24, PR #52):** con la portada instantánea, PageSpeed móvil de
la portada bajó de 62 a 38 y su LCP de 0,9 s a 18,2 s, aunque en la traza el
LCP observado era la foto a ~1,3 s (desglose: 340 ms de espera, 620 ms de
descarga, 360 ms de render). Lighthouse no usa ese tiempo: simula la carga en
«Slow 4G» y cuenta como previo al LCP todo pedido que **terminó** antes que él
en la traza sin limitar. `main.dart.js` (1,4 MB, con `preload` en `<head>`) y
`canvaskit.wasm` (1,6 MB) terminaban antes de pintarse la foto, así que la
simulación la ponía detrás de 3 MB. Antes, el LCP era el logo del splash, que se
pintaba antes de que terminaran; por eso daba 0,9 s sin mostrar nada útil.

**Qué hace:**

- La foto principal de cada plantilla lleva `data-ip-lcp`
  (`seoInstantLcpAttribute`): la de la ficha, la de la portada de categoría si
  tiene imagen y la de la primera diapositiva. Una categoría sin imagen no
  espera nada: su LCP es el título.
- Con esa marca, `injectSeoInstantPage` cambia el `preload` de `main.dart.js`
  por un comentario; `stripSeoInstantPage` lo devuelve, así la base de los
  demás snapshots lo conserva.
- `instant_page.js` recibe `window._flutter.loader` en la asignación que hace
  `flutter.js` y su `load()` espera a que la foto esté decodificada y pintada
  (dos cuadros), a que falle, o 3 s. Una prueba lee `flutter.js` del SDK
  (`FLUTTER_ROOT`) y falla si deja de crear el cargador así: sin esa forma, la
  espera no retiene nada y vuelve el LCP de 18 s.

**Costo, medido** (mismo build local, 412×823, red de 1,6 Mbps / 150 ms,
CPU ×4, mediana de 3): la foto pasa de 2,9 s a 1,9 s y la tienda queda lista
de 21,5 s a 22,8 s. Mientras la foto baja, Flutter todavía no pide nada; con
una red común la foto tarda décimas y el costo es ése.

## Frescura

El snapshot se genera en cada build: un push a `main` o la corrida diaria,
pedida para las 08:00 UTC. GitHub la dispara con atraso cuando tiene carga y
puede saltarse un día (la primera, el 24-sep, partió a las 13:10 UTC), así
que su antigüedad no tiene tope garantizado.

- **Precio:** nace neutro (`data-ip-state="pending"`, un espacio del alto de
  precio + nota). El script relee por la API pública los campos que lo
  deciden (`seoInstantFreshnessFields`: `website_price`, `price`) y sólo lo
  muestra si su firma coincide con la del build. Sin respuesta, con error o
  distinto, queda neutro hasta que Flutter dibuja el vigente. Verificado en el
  navegador con la API real (se muestra), una conexión que nunca responde, una
  rechazada y un 401 (neutro en los tres).
- **Stock:** no se muestra. `get_public_products` descuenta las reservas
  vigentes de pedidos web (`online_order_inventory_reservations`), y una
  reserva puede agotar un producto sin cambiar ningún campo de la fila.
- **Ficha retirada:** la lectura anónima de `products` sólo ve fichas
  activas, publicadas y en la web (política `public_products_select`). Una
  respuesta vacía es una ficha retirada después del build: la instantánea se
  retira y vuelve el splash.
- **Portada:** su firma (`seoInstantHomeFreshnessPaths`: tipo, claves, alto,
  puntos y lo que dibuja la primera diapositiva) se compara con el primer
  bloque de la precarga pública que la página ya pidió
  (`window.flutter_injected_preloaded_data`, `get_public_store_data` por el
  worker del borde). Si el carrusel cambió desde el build, se retira
  (`stale`) y vuelve el splash. Sin precarga (otro dominio, error) no se
  verifica. Dart y el script normalizan igual; comprobado con la portada real
  el 2026-09-24.
- **Lo que no se revalida:** el nombre y la foto de una ficha que sigue
  publicada (la antigüedad del último build, igual que el `<noscript>`), la
  portada de una categoría despublicada o renombrada después del build, y el
  precio de una ficha sin SKU (`/productos/<id>`), que queda neutro (0
  fichas publicadas sin SKU en Viñabike el 2026-09-24: caso residual).

La normalización de la firma está dos veces —`seoInstantFreshnessSignature`
en Dart y `norm` en `instant_page.js`— y la prueba
`storefront_instant_page_test` exige que lean los mismos campos.

## SEO y medición

- Las fuentes se resuelven con `WebsiteFontRegistry`, como la tienda: sólo
  Oswald y Barlow; cualquier otro valor de `theme_heading_font` o
  `theme_body_font` cae en la de omisión. `instant_page.css` declara ambas con
  los mismos archivos que `pubspec.yaml`.
- Oswald va sólo en peso 400: `pubspec.yaml` registra `Oswald-wght.ttf` para
  400–700 sin variar el eje, así que la tienda dibuja la instancia 400 y
  engruesa las negritas. Con el rango 200–700 el navegador usaba la negrita
  real, ~10 % más ancha, y el título cortaba en otra línea que la ficha.
- Un texto sin familia propia en la tienda hereda la de cuerpo (Barlow). El
  título de la portada de categoría pide 900; sin archivo 900, Flutter y el
  navegador usan el ExtraBold. Con la fuente del sistema, «CADENAS» medía
  otro ancho y saltaba al traspaso.
- La plantilla es inerte para quien no ejecuta JavaScript; el `<noscript>`
  sigue siendo el contenido para rastreadores sin JS. Usa `role="heading"` y
  `role="main"`, así cada snapshot mantiene un solo `<h1>` y un solo `<main>`
  (lo valida el generador).
- Con JavaScript, el LCP pasa a ser la foto o el título de la instantánea;
  con foto, Flutter espera a que se pinte (ver «Primero la foto»).
  `store_ready` sigue midiendo cuándo Flutter está listo.
- `window.vinabikeInstantPageReleased` guarda el motivo y el instante de la
  retirada, para medir el traspaso en el navegador.

## Trazabilidad visual

`AGENTS.md` exige que todo valor visual nuevo venga de un archivo de Design
leído con `DesignSync`. El 2026-09-24 eso no fue posible: en la sesión no
interactiva `DesignSync get_project` sobre `a0fa3196-…` respondió «needs
design-system authorization, and /design-login cannot run in this
non-interactive session», y no queda copia local de la guía
(el contrato de traspaso de Design, retirado el 2026-12-06). Ningún valor de la instantánea está
acreditado en Design:

- **Espejo de la tienda** (copiados del código Flutter, que tampoco acredita
  la fuente): alto y paddings del encabezado y tamaño del logo
  (`PublicStoreHeaderGeometry`), escenario de la foto
  (`_productImageStageHeight`), tipografía y tamaños de título y precio de la
  ficha, portada de la categoría (`CatalogCollectionPresentationHeader`), y
  los colores `theme_*` del tema publicado.
- **Propios de la instantánea**: la barra de progreso bajo el encabezado, los
  esqueletos (radio 6 px, tono `--ip-soft` al 7 % del texto, pulso de 1,4 s,
  proporciones de las líneas) y el tono secundario `--ip-secondary`.

**Superado el mismo día:** el dueño sacó el sitio público de esa regla
(«the designs on the website can be open to the agent criteria»), y el
2026-12-06 sacó todas las reglas de aspecto (`CLAUDE.md`). Los valores de la instantánea quedan como
decisión del agente; lo que sigue es el registro de por qué son éstos.

**Decisión del dueño, 2026-09-24:** publicar con estos valores sin esperar
`/design-login` ni la comparación con `GUÍA GENERAL Viñabike - Componentes`.
La inspección visual local del traspaso de ficha y categoría y las pruebas
focalizadas pasaron; los valores siguen sin acreditarse en Design. Una revisión
posterior de Design puede proponer cambios a los esqueletos y la barra.

### Carrusel en teléfono: las flechas tapan el texto y no se ocultan

En un teléfono las flechas del carrusel (46×46 px, centradas en el alto)
tapan el texto del slide. Moverlas exige medidas nuevas, así que quedaron en
su lugar hasta Design. Se evaluó (2026-09-24) ocultarlas sólo en
`WebsiteViewport.mobile` cuando hay puntos (`showIndicators`, el caso del
único carrusel público de hoy), dejando deslizar y puntos, sin ninguna medida
nueva. **Se descartó por accesibilidad**, medido con una prueba de widget a
375 px:

- Cada punto mide 22×22 con paso de 22 px, pero sólo toma el toque el
  círculo de 12 px (el `GestureDetector` delega la prueba de toque en el
  hijo): un toque a 5 px del centro cambia el slide; a 7 px, no.
- WCAG 2.2, 2.5.8 (AA) pide 24×24 px o que círculos de 24 px centrados en
  cada objetivo no se toquen; con 12 px a 22 px de paso se tocan. Hoy se
  cumple por la excepción de **control equivalente**: las flechas de 46 px
  hacen lo mismo. Sin flechas, el único control de un toque serían los
  puntos (deslizar no cuenta: 2.5.1 pide una alternativa de un solo puntero).
- Agrandar el toque de los puntos a su caja (`HitTestBehavior.opaque`) no
  alcanza: 22 px con paso de 22 siguen fallando; llegar a 24 es una medida
  nueva.
- Ni puntos ni flechas tienen etiqueta ni rol de botón para un lector de
  pantalla (defecto previo, aparte de éste).

El arreglo necesita valores de Design: el tamaño de toque de los puntos o la
posición de las flechas en teléfono.

**Resuelto el 2026-09-25** (el sitio público ya no espera a Design): en
`WebsiteViewport.mobile` las flechas bajan a la fila de los puntos, a 16 px del
borde, con 38 px (glifo de 24) en vez de 46; siguen siendo el control de un
toque equivalente a deslizar. Los puntos toman el toque en toda su caja de
28 px (`HitTestBehavior.opaque`), y puntos y flechas tienen etiqueta y rol de
botón. En escritorio las flechas siguen a los costados. La instantánea mueve
sus puntos igual (`.ip-dots-with-arrows`, 21 px en teléfono) para que no
salten al montar Flutter. Pruebas: `website_carousel_block_content_contract_test.dart`
(«en teléfono las flechas van abajo…»).

## Revisión independiente (Codex, 2026-09-24)

| Hallazgo | Resolución |
|---|---|
| Precio y stock visibles sin verificar | Precio neutro hasta verificar; stock fuera |
| Ficha retirada sigue a la vista | Se retira con una lectura vacía |
| Logo roto si falla `logo_url` | Se oculta; el encabezado Flutter prueba los siguientes |
| `aria-busy` nunca vuelve a `false` | Quitado: la región no es una actualización en curso |
| Fuente no declarada (Barlow) o no admitida | Registro de la tienda + `@font-face` de Barlow |
| Arrastre lento no cambia el slide; en el editor sí | Cuarto del ancho o `kMinFlingVelocity`; sin gesto con `editBinding` |
| `arm()` sólo lo llama Flutter: si no arranca, queda encima | Sin cambio: antes quedaba el splash igual de indefinido |
| El validador cuenta el `<h1>`/`<main>` del `<noscript>` | Sin cambio: valida el snapshot sin JS, como antes de este cambio |
| Categoría y nombre/foto sin revalidar | Documentado en «Frescura» |

## Rollback

Quitar la llamada a `injectSeoInstantPage` en el generador y publicar: sin
plantilla, el script no hace nada y la tienda vuelve al splash. No hay datos ni
migraciones involucrados.

## Verificación

- Local: `test/unit/storefront_instant_page_test.dart` (incluye la inyección
  sobre la plantilla de `sync_seo_index.sh`, que es la que publica CI), el
  validador del generador y un build **en el orden de CI** —
  `sync_seo_index.sh`, `flutter build web`, generador; después se restaura
  `web/index.html`— medido con Chrome headless limitado (1,6 Mbps / 150 ms /
  CPU ×4) contra el mismo build sin plantilla. Un build sin el paso de sync
  mide algo que no se publica.
- Para probar un cambio sin recompilar no basta copiar `web/index.html` a
  `build/web_store/index.html`: el build reemplaza `$FLUTTER_BASE_HREF` y
  **pega `flutter_bootstrap.js` en `{{flutter_bootstrap_js}}`**. Con el
  marcador sin reemplazar Flutter nunca arranca y la instantánea se queda
  encima sin error visible (costó una medición de 90 s).
- Producción: PageSpeed móvil de una ficha y una categoría, el traspaso visto
  en un teléfono (sin cuadro en blanco ni salto de contenido) y el evento
  `store_ready` sin cambios de tendencia.
