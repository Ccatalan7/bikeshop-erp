---
titulo: SEO técnico
resumen: cómo lee Google una tienda hecha en Flutter, qué hace Viñabike para que la entienda (snapshots, semántica, canonical, sitemap, robots) y cómo se mide sin engañarse
fuentes: [google-search-central, flutter-web, repositorio, consolas-google]
archivos: [services/storefront_html/lib/src/site_layout.dart, services/storefront_html/lib/src/catalog_page_model.dart, scripts/generate_product_seo_snapshots.dart, scripts/sync_seo_index.sh, lib/public_store/services/crawler_semantics.dart, lib/public_store/widgets/public_link_semantics.dart, lib/modules/website/services/website_seo_center_service.dart, lib/modules/website/pages/seo_settings_page.dart, packages/vinabike_public_core/lib/public_store/models/public_product_seo_copy.dart]
tablas: [website_settings, website_pages, products, product_categories]
revisado: 2026-12-28
---

# SEO técnico

## Lo esencial

Google procesa un sitio en tres fases: **rastrea** el HTML (sólo sigue `<a
href>`), lo pone en una **cola de render** con un Chromium sin pantalla, y
**indexa** lo renderizado `[GSC]`. Flutter web pinta en un `<canvas>` y su propia
documentación dice que no sirve para contenido crítico de SEO `[FL]`. Por eso
Viñabike le da a Google tres cosas que no dependen de Flutter `[Repo]`:

1. **Un snapshot HTML por ruta indexable** (ficha, categoría, páginas, portada),
   escrito en el build por `generate_product_seo_snapshots.dart`, con título,
   descripción, canonical, Open Graph, JSON-LD, un `h1`, un `main` y enlaces
   reales.
2. **Semántica para rastreadores:** cuando la tienda detecta un rastreador,
   activa el árbol de accesibilidad y cada destino marcado con
   `PublicLinkSemantics` sale como `<a href>` real. El contenido es el mismo que
   ve un cliente. Tras activarla (2026-09-24), el render de Google de una ficha
   pasó de 0 a 11 enlaces fuera de `noscript` `[Consola]`.
3. **Cabeceras** `X-Robots-Tag` en lo que no se indexa ([rutas](rutas-y-navegacion.md)).

## Canonical

- Cada página declara su URL absoluta propia como canonical; las URL viejas
  redirigen con 301 (la señal más fuerte) y el sitemap sólo lista canónicas
  (señal débil, pero coherente) `[GSC]`.
- El origen canónico es `store_url` (`https://vinabike.cl`), un origen HTTPS
  limpio validado por `WebsiteSeoSettingsAliases.normalizeHttpsOrigin`;
  `seo_canonical_url` es sólo un espejo de compatibilidad `[Repo]`.
- Un canonical inyectado por JavaScript tiene que coincidir con el del HTML; nunca
  dos distintos `[GSC]`.
- Una guía declara `/guias/<slug>` y sale en el sitemap con prioridad 0,6; el
  índice `/guias` entra al sitemap (semanal, 0,6) cuando hay al menos una
  guía publicada, y sin guías responde `noindex,follow` (2026-10-09,
  `_routeForWebsitePage` del generador) `[Repo]`.
- Las 613 «páginas alternativas con canonical» de Search Console (2026-09-23; 606
  bajo `/productos/`) eran URL viejas apuntando bien a la nueva: no es error `[GSC]` `[Consola]`.

## Sitemap

1.395 URL el 2026-11-29, con 58 categorías y 8 páginas por medida; Search
Console lo leyó ese día `[Prod 2026-11-29]` `[Consola 2026-11-29]`. Antes,
1.323 URL el 2026-10-29 (1.238 fichas, 70 categorías, 6 guías, 8 páginas y la
portada; Google lo leyó el 28-oct) `[Prod 2026-10-29]`. Antes, 1.315 URL el 2026-10-03, todas con `lastmod`: la portada, 8 páginas (`/productos`,
`/servicios` y las seis fijas: contacto, nosotros, términos, privacidad,
devoluciones, envíos) y 1.306 bajo `/productos/`
(fichas, incluidos agotados, y 11 categorías) `[Prod]`. Lejos
del límite de 50.000 por archivo. Google ignora `priority` y `changefreq` y sólo
usa `lastmod` si es exacto: tiene que cambiar sólo cuando cambia el contenido
`[GSC]`. Se envía en Search Console y se declara en `robots.txt`.

**Qué categorías lleva (2026-11-28).** Las que la tienda deja indexar: una
categoría publicada cuyo listado muestra **tres tarjetas o más**. El listado
de la tienda es lo que hay en stock más lo que se vende a pedido
(`get_public_products_faceted_v2`), con una tarjeta por modelo (las tallas y
colores de un modelo son una sola). El generador pregunta las dos cosas a las
lecturas públicas de la tienda, de a 200 productos: qué se vende hoy con plazo
(`get_public_sold_out_offers_v1`, `mode: on_order`) y de qué modelo es cada
variante (`get_public_product_models_v1`). Las dos entran a la huella del
build como el stock, no a la de lo que escribió el dueño. Las páginas por
medida o marca se cuentan con la misma lectura del listado, también por
modelo `[Repo 2026-11-28]`.

**Un segundo mapa para lo que se retiró (2026-12-11).** `robots.txt` declara
también `sitemap-retirados.xml`: las fichas de productos ocultos a propósito
que Google mostró en los últimos 21 días (Search Console, por
`web_presence_search_terms`), con la dirección tal como Google la tiene (slug
viejo incluido) y como `lastmod` el día en que se ocultó
(`products.web_hidden_at`; para lo ocultado antes de esa fecha, su último
cambio). Esas fichas responden 410 ([catálogo](catalogo-y-fichas.md#ocultos-a-propósito-410-parecidos-y-su-mapa-2026-12-11)),
pero Google sólo se entera cuando vuelve: la horquilla XCT30 (H616) se leyó el
9-nov, se ocultó el 21-nov y el 11-dic seguía en Google, con tres visitas que
cayeron en «Producto no encontrado» `[Prod 2026-12-11]`. Con el mapa vuelve
pronto, y cada ficha sale sola de la lista cuando Google deja de mostrarla. El
build lo lee con la llave secreta (`get_retired_product_urls_v1`, sólo
`service_role`), lo escribe siempre (vacío si la lectura falla, sin frenar la
publicación) y lo valida: sólo fichas `/productos/<slug>/<sku>` del mismo
dominio, ninguna que esté en `sitemap.xml`, y `robots.txt` lo nombra
exactamente cuando el archivo existe `[Repo]`. El 2026-12-11 tenía 111
direcciones, ocultas entre el 10-oct y el 5-dic `[Prod 2026-12-11]`.

## Títulos y descripciones

- Sitio: `seo_*` y `meta_*` en `website_settings`, escritos en `index.html` por
  `sync_seo_index.sh`; desde el 2026-09-23 sin «Compra/Venta de bicicletas» y
  con una descripción real de la tienda. La portada tiene cinco fuentes de
  título que se igualaron ese día (página `inicio`, `seo_meta_*`, `meta_*`
  heredadas, `web/index.html`) `[Repo]`.
- Producto: un solo resolvedor para app, vista previa y snapshot
  ([catalogo-y-fichas](catalogo-y-fichas.md)).

## El centro SEO del ERP (`/website/seo`)

Sólo lectura: lista el sitio, las páginas, **todos** los productos internos y
**todas** las categorías activas (publicadas o no) y manda a cada dueño. Separa
tres planos que no se mezclan `[Repo: website-editor-contract.md]`:

1. **Lo que la app permite hoy** (derivado de los dueños).
2. **Lo que el build desplegado tiene** (`release.json`, `sitemap.xml`,
   `robots.txt`, con fecha).
3. **Lo que Google dice** (Search Console, con fecha). Un sitemap enviado no
   prueba que una URL esté rastreada ni indexada.

No ve Search Console hasta reconectar la cuenta Google con el permiso
`webmasters` ([fuente](../fuentes/consolas-google.md)).

## Cómo leer Search Console

- Indexación: filtrar **al sitemap enviado** y anotar la fecha del informe y la
  del build. «Rastreada: sin indexar» y «Descubierta: sin indexar» no son
  errores; «Página alternativa con canonical» funciona como debe; «Soft 404» y
  «Excluida por noindex» sí se revisan si no eran a propósito `[GSC]`.
- Los informes de fichas de comercio muestran muestras, no un censo.
- Línea base del 2026-09-23: 524 de 549 URL del sitemap indexadas; `/productos/`
  175 clics en 3 meses, ~7 mil impresiones, en baja `[Consola]`. Se compara
  contra esto, con fecha.

## Oportunidades (2026-10-03)

- ~~Quitar de `robots.txt` el bloqueo de `/cuenta/` y `/pedido/`~~ — descartado
  el 2026-10-04: `/pedido/<id>` lleva el token del pedido y el bloqueo evita que
  el rastreador lo abra ([rutas](rutas-y-navegacion.md)).
- Enlaces externos: 0 en Search Console (2026-09-23). Fuera del código: ficha de
  Google, marcas, proveedores y comunidades que enlacen a fichas y categorías.
- `/servicios` estaba «Rastreada: sin indexar» (último rastreo 7-may) al pedir su
  indexación el 2026-09-23: volver a mirarlo.

## Cómo aparece la tienda en un resultado (2026-10-08)

- **Vínculos a sitio** (la lista de páginas bajo el primer resultado, «Resultado
  web con vínculos a sitio»). Los elige Google solo: no hay marcado ni consola
  que los fije o los quite `[GSC]`. Pesa que las páginas importantes estén
  enlazadas desde la portada con texto corto, que sus títulos no se repitan y
  que Google ya las haya leído. «viñabike viña del mar» mostraba cinco: Sobre
  Nosotros, Productos, Servicios, Información de Envíos y una ficha vieja
  (`/productos/<uuid>`, que ya responde 301 a su slug) con el título de la
  portada; restos de la tienda en Flutter `[Consola 2026-10-08]`. Padrobikes
  muestra «Productos · 1171 productos» y «Ofertas»; Belda, «Ofertas» y
  categorías. Las categorías de Viñabike tienen página HTML y están en el menú
  de la portada desde ese día: son las candidatas a reemplazar a las de hoy.
- **La rama bajo el resultado** (`beldacycles.cl › … › Ruedas › Neumáticos`)
  sale del `BreadcrumbList`. La categoría declaraba sólo Inicio › Productos ›
  categoría aunque mostraba la rama entera; desde el 2026-10-08 declara la
  misma que se ve ([datos estructurados](datos-estructurados.md)).
- **La grilla de productos con foto, precio, estrellas y «En tiendas, Viña del
  Mar»** es Shopping (fichas gratis e inventario local) y sale **sólo** de
  Merchant Center. En «neumáticos bicicleta viña del mar» la llenan Oxford
  Store, Tienda Ride y Decathlon. Con la cuenta suspendida, ningún marcado mete
  a Viñabike ahí ([Merchant](merchant-y-perfil-de-google.md)).
- **Foto en el resultado**: toda página indexable lleva `robots`
  `max-image-preview:large` desde el 2026-10-08 (sin esa regla el tamaño de la
  vista previa lo decide Google) y la categoría sin foto propia usa la de su
  primer producto como `og:image`, que también es la vista previa del enlace
  en WhatsApp. Por qué casi no salían y qué cambió: [la foto al lado del
  resultado](#la-foto-al-lado-del-resultado-2026-12-28).
- El fragmento de una categoría lo arma Google con lo visible: el de Belda son
  nombres y precios de sus productos.
- **Fichas de comercio por marcado** (informe «Merchant listings»): la otra
  puerta a la grilla de productos, desde el JSON-LD de la ficha y sin Merchant
  Center. Cayó de ~87 válidas el 9-jul a 3–6 desde agosto (última
  actualización del informe: 6-oct), y fragmentos de producto y migas igual
  (6 y 5). Las fichas son HTML con `Product` desde la migración y 1.295
  cambiaron de URL el 8-oct (301): hay que esperar que Google las vuelva a
  leer. Avisos no críticos: `hasMerchantReturnPolicy` y `shippingDetails` en
  la oferta y `description` (3, ya resuelto). La devolución ya se declara a
  nivel de tienda con `merchantReturnLink`, la «opción B» que Google acepta;
  el envío se omite a propósito ([datos estructurados](datos-estructurados.md))
  `[GSC 2026-10-08]`. Después subió a ~115 válidas hacia el 22-oct y bajó a
  31 el 13-nov, siempre sin errores: el informe es una muestra, y la
  inspección de una ficha rastreada el 14-nov trae fragmento de producto y
  ficha de comercio válidos `[GSC 2026-11-15]`.
- **Pedidos a Google el 2026-10-08:** indexar neumáticos, pastillas, llantas,
  pedales, luces y rayos (Google las tenía como `noindex` o «alternativa con
  canonical», de cuando estaban ocultas; última lectura de neumáticos: 28-jul)
  y volver a leer portada, frenos y cámaras; el sitemap se reenvió (lo había
  leído el 7-oct con 1.315 URL; hoy tiene ~1.397). Cadenas, cassette y ruedas
  ya estaban indexadas. La cuota es de unas 10 por día `[Consola 2026-10-08]`.

### La foto al lado del resultado (2026-12-28)

El dueño vio en Google a otra tienda con tres fotos y su rango de precios donde
la ficha nuestra salía sólo con texto: «se ve mucho mejor y más profesional»
`[Dueño 2026-12-28]`.

**Cómo estábamos** `[Consola 2026-12-28]`, con las mismas seis búsquedas
(`site:` y «cuadro enduro 715», «horquilla», «casco», «neumatico 29», «cadena
kmc», o sólo el dominio): 18 de nuestros 45 resultados con foto (40 %) y ninguna
tira de varias; la otra tienda, 34 de 45 (76 %) y cuatro tiras. En Google
Imágenes, 34 fotos de 31 categorías. Search Console, tipo «Imagen»: 20 clics y
4.110 apariciones en 16 meses, posición 31; en 3 meses, 15 y 3.150.

**Qué lo impedía:**

1. En los listados la foto no decía qué era ni cuál era: `alt` vacío y la
   dirección de la copia de 400 px, después de 23 imágenes del menú y de los
   logos. Google pide **una sola dirección por foto en todo el sitio**, dice que
   el `alt` es lo que más pesa para entenderla y lee el `src`, no el `srcset`
   `[GSC]`.
2. En las fichas, que Google no las había vuelto a leer: de las leídas antes del
   2-dic, 0 de 17 con foto; de las leídas después, 23 de 37 `[Consola 2026-12-28]`.
   Que dos tallas compartan la foto no lo impide.
3. Ninguna página decía cuál era la suya, y portada, contacto, guías y servicios
   se representaban con el logo, que Google descarta para esto `[GSC]`.
4. Cuadros decía `noindex` (un solo modelo) y la marca 715IND no tenía página.

**Lo que no era.** Supabase Storage entrega cada archivo con `x-robots-tag:
none`, y ésa fue la primera explicación. Las 15 fotos nuestras que ya salían en
Google traían la misma cabecera. Igual se quitó, porque contradice lo que Google
documenta y no cuesta nada ([rendimiento](rendimiento.md#imágenes)); por sí sola
no explica nada.

**Lo que quedó** `[Prod 2026-12-28]`, leído en vivo como Googlebot; ese día se
le pidieron a Google diez páginas ([cuáles](../fuentes/consolas-google.md)):

- **Una foto por página, dicha una vez** (`PageMeta.imageUrl`): sale en
  `og:image`, en `twitter:image` y como `primaryImageOfPage` del nodo de la
  página ([datos estructurados](datos-estructurados.md)). La de una ficha es la
  suya; la de una categoría o una marca, la primera de su lista con 600 px o más
  por lado, que no sea un logo ni una franja. Contacto, Nosotros, `/servicios` y
  los servicios que sólo tienen el logo usan **la foto del negocio**: Ajustes
  del sitio › Buscadores › «Foto al compartir» (`seo_og_image`), que desde ese
  día es el frente del local. `/productos` y las guías sin foto no eligen: al
  compartirlas va la del negocio, y Google escoge entre las suyas.
- **En los listados**, `src` es la foto original y `alt` su nombre; el `srcset`
  sigue bajando la copia justa, así que no pesa más.
- **Las fotos del menú no tienen dirección** hasta que alguien llega al
  encabezado: antes del contenido queda una imagen, el logo.
- **Una lista corta muestra cada color** de sus modelos, y así Cuadros pasa de 1
  tarjeta a 3 y se indexa ([catálogo](catalogo-y-fichas.md#modelos-con-tallas-y-colores-2026-11-20)).

**Cómo se vuelve a medir:** las mismas búsquedas, sin sesión de resultados
personalizados, contando los resultados con una imagen de 60 px o más. Google
decide cuándo mostrarlas y cuáles; demora días o semanas desde que vuelve a leer
cada página.

## Qué se busca de verdad (Search Console, 3 meses al 2026-10-06)

- 8,79 mil impresiones, 287 clics, posición media 13 `[GSC 2026-10-08]`.
- **El taller manda:** las búsquedas con «taller» suman 719 impresiones
  (posición 16,5, CTR 1,8 %): «taller de bicicletas viña del mar» 219 (4,6),
  «taller de bicicletas» 148 (23), «taller bicicletas» 78 (14),
  «taller bicicletas viña del mar» 57 (3,4, **0 clics**: es el cuadro del
  mapa). «mantención bicicleta» y parecidas, ~30 en posición ~45; «arreglo de
  bicicletas» 49 (15). Le siguen «tienda/bicicletas viña del mar» (70–94).
- **Todas caen en la portada** (645 impresiones, posición 18) y en
  `http://vinabike.cl/` (139, posición 2,7: el enlace de la ficha de Google,
  todavía en `http`). `/servicios`, la página con los 59 precios, no aparece:
  Google la leyó por última vez el 23-sep, cuando era Flutter. Se pidió
  volver a leerla el 2026-10-08.
- Repuestos casi no: todo lo que dice «neum» suma 51 impresiones en posición
  ~57 ([referentes](seo-de-referentes.md), brecha 6).

## Cómo va (2026-10-29, contra septiembre)

Medido en `web_presence_*`; el detalle está en la [ficha de consolas](../fuentes/consolas-google.md) `[GSC 2026-10-29]`.

- **Octubre es el mejor mes en 16:** 165 vistas y 5 clics al día, contra 79 y
  2,6 en septiembre. La semana del 26-oct va en 236 vistas al día.
- **Lo que trae clics** es la portada (101 de 139 en octubre, posición 6,4),
  porque Google manda ahí casi todas las búsquedas de taller y de tienda en
  Viña. `/servicios` ya está indexada (rastreo del 22-oct) y sale en posición
  6, pero con 0 clics.
- **La brecha es la posición de las categorías:** 412 vistas en posición 35
  (página 4 de resultados), contra 6–12 de la portada, las guías y las fichas.
  Las búsquedas de repuestos crecieron 3–5 veces desde la tienda HTML, pero
  siguen en posición ~40 y casi sin clics.
- **Las guías** se ven en posición 5–6 y casi no reciben clics: 2 en
  octubre. Google leyó sus textos nuevos el 24-oct; la medición es el
  2026-11-06 ([pendientes](estado-y-pendientes.md)).
- **Indexación del sitemap** por inspección: del 47 % (14-oct) al 61 %
  (29-oct). Lo que falta son fichas que Google todavía no rastrea.
- Unas 30 direcciones viejas `/productos/<uuid>` siguen saliendo (780 vistas
  en octubre, posición 26). Responden 301 a la nueva; Google las cambia a su
  ritmo, y no hay nada que arreglar en la tienda.

## Trampas

- Medir con la vista por defecto (todas las URL conocidas, 2.425 no indexadas el
  23-sep) en vez de la del sitemap.
- Concluir lo que ve Google con Chrome y user agent de Googlebot: usar la Prueba
  de resultados enriquecidos o la inspección de URL.
- Un contenido o enlace que sólo existe dentro de Flutter (sin snapshot ni
  semántica) no existe para Google.
- El contador de `noindex` del sitemap no mide nada sobre agotados: los agotados
  no estaban en el sitemap antes del arreglo.
- **El `h1` de la portada lo pone el carrusel.** Con una primera diapositiva
  simple es su título; con una de capas (`useComposition`) es el «Título de
  la página» del carrusel (`accessibleTitle`), que no se ve, y los títulos de
  las diapositivas quedan como `h2` (`website_carousel_view.dart`). Hasta el
  2026-11-27 una de capas no escribía ningún `h1`, y por eso una campaña iba
  segunda o después `[Repo 2026-11-17]`. Desde ese día la primera es «En
  bici a Lo Vásquez» y el `h1` dice «Tienda y taller de bicicletas en Viña
  del Mar»; antes era el título visible «TALLER DE BICICLETAS EN VIÑA DEL
  MAR», la búsqueda que trae el grueso de los clics. El `<title>` no cambió.
  Queda por mirar en Search Console, a las dos y a las cuatro semanas, que
  esa búsqueda no baje ([pendientes](estado-y-pendientes.md#lo-puede-hacer-un-agente))
  `[Repo 2026-11-27]` `[Prod 2026-11-27]`.

- **El generador repite la regla del listado y se queda atrás cuando la
  tienda la cambia (2026-11-28).** Juzgaba qué categorías tienen algo que
  listar sólo por stock. El 2026-11-20 la tienda empezó a listar lo que se
  vende a pedido y a juntar las variantes de un modelo en una tarjeta, y el
  generador no se enteró: «Bicicletas», «Bicicletas para niños»,
  «Horquillas», «Cascos», «Bombines», «Cassette», «Parches» y «Soporte
  celular» respondían `index,follow` en la tienda y no estaban en el sitemap
  (50 categorías en vez de 58). Costo: a una semana de publicar las bicis de
  niño para Navidad, Google no sabía que «Bicicletas para niños» existía
  («URL is unknown to Google») y sólo había leído 5 de las 11 fichas
  `[Consola 2026-11-28]`. Al cambiar qué lista la tienda (stock, a pedido,
  modelos, mínimo de tarjetas), se cambia en la misma tarea
  `isSeoListingStockEligible` y `buildCanonicalCategorySeoProjections`, y se
  compara la lista de categorías del sitemap con el `robots` de la tienda.
  Publicado el 2026-11-29 (`9b583546f`): 58 categorías en vivo.
  Contar productos en vez de tarjetas habría metido a «Protectores» (seis
  rodilleras, dos modelos, `noindex` en la tienda) `[Prod 2026-11-28]`.
- **Una tabla sin permisos no se lee por REST ni con la clave de servicio.**
  `product_model_members` y `product_models` están revocadas para todos
  (20261120230000): la primera versión del arreglo las leía por REST y el
  build de la tienda habría fallado con 403. Antes de leer una tabla desde un
  script, `has_table_privilege('service_role', …)`; lo que la tienda muestra
  se pide por su lectura pública `[Prod 2026-11-28]`.
- **Qué se vende a pedido cambia solo, cada media hora.** Depende de la
  lectura del proveedor (`vinabike_supplier_catalog_feeds`, a los 19 y 49 de
  cada hora: menos de 3 h y 6 o más unidades). Como el stock, ese conjunto
  está en la huella del build: si cambia mientras el generador corre, el
  build aborta con «Una fuente del sitio cambió…» y basta correrlo de nuevo.
  Si empieza a pasar seguido, la causa es esta y no una edición del dueño.
  Las dos lecturas nuevas son 14 llamadas por foto y 56 por build (unos 7 s
  cada foto) y reintentan un 5xx como los GET `[Repo 2026-11-28]`.

## En el código y la base

- Generador: `scripts/generate_product_seo_snapshots.dart`; índice:
  `scripts/sync_seo_index.sh`; semántica: `crawler_semantics*.dart`,
  `public_link_semantics.dart`; centro SEO: `website_seo_center_service.dart`,
  `seo_settings_page.dart`.
- Claves: `store_url`, `seo_*`, `meta_*` en `website_settings`.
