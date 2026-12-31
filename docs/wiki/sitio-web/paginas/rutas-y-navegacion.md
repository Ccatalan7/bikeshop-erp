---
titulo: Rutas, redirecciones y navegación
resumen: cada URL pública de vinabike.cl, cuáles indexa Google, las redirecciones de URL viejas, el 404 y los menús
fuentes: [repositorio, google-search-central]
archivos: [services/storefront_html/lib/src/storefront_script.dart, services/storefront_html/lib/src/phone_menu_view.dart, lib/public_store/routes/public_store_router.dart, firebase.json, web/robots.txt, packages/vinabike_public_core/lib/public_store/utils/product_url.dart, services/storefront_html/lib/src/storefront_handler.dart, packages/vinabike_public_core/lib/public_store/seo/public_guide.dart, packages/vinabike_public_core/lib/public_store/services/public_page_publication.dart, services/storefront_html/lib/src/mega_menu_view.dart, services/storefront_html/lib/src/site_layout.dart, lib/public_store/widgets/mega_menu.dart, lib/public_store/widgets/store_layout/mobile_menu_drawer.dart, lib/modules/website/pages/navigation_management_page.dart, packages/vinabike_public_core/lib/modules/website/models/website_menu_icons.dart, packages/vinabike_public_core/lib/public_store/theme/header_menu_palette.dart, packages/vinabike_public_core/lib/public_store/models/header_menu_help.dart, lib/modules/inventory/utils/product_store_page.dart, packages/vinabike_public_core/lib/modules/website/models/website_menu_brands.dart, lib/modules/website/widgets/navigation_brand_picker.dart, lib/public_store/widgets/store_layout/header_geometry.dart, services/storefront_html/lib/src/storefront_css.dart, services/storefront_html/lib/src/retired_product_view.dart]
tablas: [website_navigation, website_pages, product_categories, product_url_aliases, product_brands]
revisado: 2026-12-30
---

# Rutas, redirecciones y navegación

## Lo esencial

La tienda usa rutas limpias con la History API (sin `#`), que es lo que Google
sabe seguir `[GSC]`. Desde el 2026-10-05, la portada `/`, `/productos`, sus
categorías, las fichas, `/producto/<uuid>`, `/servicios` (y sus categorías),
`/contacto`, las páginas de información
(`/nosotros`, `/envios`, `/devoluciones`, `/terminos`, `/privacidad`) y las
que crea el editor (`/pagina/<slug>`, 2026-10-06) las
responde el **servidor HTML** (Cloud Run
`storefront-html`, reescrituras del target `store` en `firebase.json`): su 404 y
sus 301 son respuestas reales del servidor `[Repo]`. Desde el 2026-10-08 la
última reescritura (`**`) también va al servidor: una ruta que no existe
responde su «No encontramos esta página» con **404** y `noindex`, y las
direcciones viejas (`/tienda/...`, `/cuenta/mensajes`) un **301** real. Hasta
ese día `**` cargaba Flutter, que respondía **200** a todo (un soft 404) y
redirigía sólo en el navegador `[Prod 2026-10-07]`. Desde el 2026-10-08
(fase 4h) **ninguna** reescritura de la tienda va a `app.html` (la página de
Flutter; no se llama `index.html` para que `/` sea del servidor): los chats y
la descarga de Android del equipo también son del servidor `[Repo]`. Flutter
sólo arranca para la vuelta de Google del editor (`/cuenta/login?enlace=1`,
que el servidor responde con `app.html` adaptada); el carrito, el checkout,
el pedido, todo el portal y el login son del servidor. Desde el Flutter del
ERP, un clic hacia una ruta del servidor hace una carga completa
(`storefrontHtmlServes` en el núcleo, comparada con `firebase.json` por una
prueba), salvo en el editor, su vista previa y `/tienda` `[Repo]`.

Desde el 2026-10-09 las **guías del taller** (páginas del editor con la
plantilla «Guía», `website_pages.template = 'blog'`) viven en `/guias/<slug>`
y su índice en `/guias`, también del servidor; una guía pedida en
`/pagina/<slug>` va por 301 a su ruta, y una página que no es guía pedida en
`/guias/` vuelve a `/pagina/` (los 301 se guardan 5 minutos, así que cambiar la
plantilla no deja a nadie en un bucle) `[Repo]`.

## Rutas públicas (tienda)

| Ruta | Qué es | ¿Indexable? |
|---|---|---|
| `/` | portada (página CMS `inicio`); la dibuja el servidor HTML y, si tiene un bloque que el HTML aún no dibuja, responde la página de Flutter con la cabeza de la portada | sí |
| `/productos` | catálogo raíz | sí |
| `/productos/categoria/:category` | categoría de productos (slug limpio); su página 2 en adelante (`?page=N` sola) es su propia canonical desde el 2026-10-23 | sí, si está publicada y tiene productos elegibles |
| `/productos/categoria/:category/:landing` | página de la categoría para una medida o marca («Cámaras aro 26», 2026-10-23), del servidor HTML; la categoría filtrada justo por su valor va por 301 a ella y una que ya no existe, por 301 a su categoría ([catálogo](catalogo-y-fichas.md)) | sí, con al menos 3 productos; con menos, `noindex` y canonical a la categoría |
| `/productos/:slug/:sku` | **ficha canónica** de un producto. Uno oculto a propósito responde **410** «Este producto ya no está a la venta en la web», con hasta 8 parecidos que se compran hoy y el enlace a la categoría más cercana con algo a la venta; uno que existe pero falla otro escalón de la regla (foto, precio), 404 con los parecidos; un código que no existe, el 404 de siempre (2026-12-11, [catálogo](catalogo-y-fichas.md#ocultos-a-propósito-410-parecidos-y-su-mapa-2026-12-11)) | sí; la retirada, no (410 y `noindex`) |
| `/sitemap-retirados.xml` | archivo estático del build, declarado en `robots.txt` junto a `sitemap.xml`: las fichas ocultas a propósito que Google mostró en 21 días, para que vuelva pronto y las saque (2026-12-11, [SEO técnico](seo-tecnico.md#sitemap)) | no es una página |
| `/productos/:id`, `/producto/:id` | ficha por UUID (histórica): 301 a la ficha canónica (Hosting o el servidor HTML) | no |
| `/servicios` | servicios del taller (59 publicados, 2026-10-05): el mismo catálogo que `/productos` con `p_product_type = service`, dibujado por el servidor HTML; cada servicio en el JSON-LD con su precio | sí |
| `/servicios/categoria/:category` | categoría de servicios (servidor HTML) | sí, con las mismas reglas |
| `/pagina/:slug` | página que crea el editor (`DynamicWebsitePage`); la dibuja el servidor HTML desde el 2026-10-06 (texto, botón, separador y los bloques de la portada) y, si tiene un bloque que el HTML aún no dibuja o uno con fondo, borde o relleno propio, responde la página de Flutter con su cabeza; una que no existe es un 404 del servidor y una dirección con mayúsculas va por 301 a la de minúsculas (Flutter lee el slug en minúsculas); una guía pedida aquí va por 301 a `/guias/<slug>`. Hoy (2026-10-09) sólo están publicadas las guías y la página `guias` del índice | sí, con algo que leer; si no, `noindex,follow` |
| `/guias` | índice de las guías del taller (2026-10-09): el título y la descripción de la página del editor `guias`, las guías publicadas de la más nueva a la más vieja y, después de la lista, los bloques de esa página; sin la página, se titula «Guías». Flutter no tiene esta ruta | sí, si hay al menos una guía; si no, `noindex,follow` |
| `/guias/:slug` | una guía: página del editor con la plantilla «Guía», con su ruta de migas, fecha, minutos de lectura y «Sigue leyendo»; nunca cae a Flutter (un bloque que el HTML no dibuja se omite) | sí, con algo que leer |
| `/contacto`, `/nosotros`, `/terminos`, `/privacidad`, `/devoluciones`, `/envios` | páginas fijas con su página CMS, todas dibujadas por el servidor HTML; las cinco de información sin nada que leer y `/contacto` sin publicar responden 404 con `noindex`. todas son páginas de bloques del editor desde el 2026-12-10 ([editor](editor-del-sitio.md)); la de contacto lleva el bloque «Contacto», con los datos de Configuración (correo, teléfono, dirección, WhatsApp, redes, horario, Maps) y un formulario que abre un correo a la tienda | sí, si su página está publicada (y, las de información, tienen algo que leer); si no, `noindex,follow` |
| `/buscar/sin-resultados` | `POST q=`: una búsqueda que la página no encontró, para «Búsquedas» del ERP (`catalog_search_miss_record_v1`, 2026-10-24); responde 204 siempre, `no-store` | no (`X-Robots-Tag`) |
| `/buscar?q=` | lo que sugiere el buscador del encabezado mientras se escribe (JSON del servidor HTML, 2026-10-24): productos, servicios, categorías y total; con `stock=all`, también lo agotado si la tienda lo ofrece; `public, max-age=60` | no (`X-Robots-Tag`) |
| `/carrito` | carrito; lo dibuja el servidor HTML y sus líneas llegan de `/carrito/lineas` (JSON, `no-store`) | no (`X-Robots-Tag` y meta) |
| `/checkout` | compra, servidor HTML desde el 2026-10-06; sus líneas en `/checkout/lineas` (JSON, `no-store`) | no (`X-Robots-Tag` y meta) |
| `/cotizacion` | cotizar lo que está en stock y lo agotado (servidor HTML, 2026-11-02); sus líneas en `/cotizacion/lineas` (JSON, `no-store`); una cotización enviada se abre con su enlace en el fragmento (`#t=`) y su oferta en PDF es `POST /cotizacion/oferta.pdf` (el enlace en el cuerpo, 2026-11-03) | no (meta) |
| `/pedido/:id` | confirmación de un pedido (con token de acceso), servidor HTML desde el 2026-10-06; su resumen en PDF es `POST /pedido/resumen.pdf` (token en el cuerpo) | no |
| `/cuenta`, `/cuenta/login`, `/cuenta/perfil`, `/cuenta/direcciones`, `/cuenta/pedidos`, `/cuenta/cotizaciones`, `/cuenta/bicicletas`, `/cuenta/servicios`, `/cuenta/chats`, `/cuenta/chats/:id`, `/cuenta/mensajes`, `/cuenta/mensajes/:id`, `/cuenta/descargas/android`, `/cuenta/vincular`, `/cuenta/firmar` | portal de clientes ([portal-de-clientes](portal-de-clientes.md)); `/cuenta`, `/cuenta/pedidos`, `/cuenta/cotizaciones` (sólo HTML, 2026-11-02), `/cuenta/servicios`, `/cuenta/bicicletas`, `/cuenta/perfil`, `/cuenta/direcciones`, `/cuenta/chats`, `/cuenta/chats/:id`, `/cuenta/login` y `/cuenta/descargas/android` las dibuja el servidor HTML (con `POST /cuenta/vista`, `/cuenta/archivo`, `/cuenta/accion`, `/cuenta/comprobante.pdf` y `/cuenta/descargas/android/version`; `POST /cuenta/aviso.pdf` (2026-11-07) no es de un navegador: lo pide whatsapp-send con el código de un solo uso de un aviso); `/cuenta/vincular` (2026-11-04, sólo HTML) es la página del QR de la cuenta, con el código en el fragmento `#c=`; `/cuenta/firmar` (2026-12-24, sólo HTML) es donde el cliente firma la recepción de su bici desde el mensaje de WhatsApp, también con el código en `#c=`, y contesta a `POST /cuenta/firmar` y `POST /cuenta/firmar.pdf`; el login canjea él mismo los enlaces de Auth y sólo `?enlace=1` (la vuelta de Google del editor) lo responde Flutter | no |
| `/auth/callback` | vuelta del inicio de sesión con Google; el login HTML canjea el código con el verificador PKCE que dejó el botón y sigue a la página que mandó al visitante (`vb-after-login`) o a «Mi cuenta»; si no entró, vuelve a la que ofreció el botón (`vb-google-from`: `/checkout` o `/cuenta/vincular`, con `?google=no` si falló). La del editor, que deja su intención en el navegador, la canjea Flutter | no |
| `/shop/:slug` | URL de la tienda vieja | redirige 301 |
| (cualquier otra) | «No encontramos esta página», del servidor HTML | no (404) |

`[Repo: public_store_router.dart, firebase.json, 2026-10-08]`

**`/tienda/*`** repite todas las rutas para la tienda montada **dentro del ERP**
(el editor la usa para editar en vivo). En el target público es del servidor
HTML desde el 2026-10-08: `/tienda` y `/tienda/<ruta>` van por 301 a la misma
ruta sin el prefijo, con su consulta, y `/tienda/producto/<uuid>` directo a la
ficha; antes era una copia estática de la página de Flutter que redirigía en
el navegador `[Repo]`.

## Redirecciones (`firebase.json`, target `store`)

1.668 reglas, todas 301 salvo una (2026-10-03) `[Prod]`:
- 1.542 de URL de producto viejas o alias a la ficha canónica; las genera el
  build (`scripts/generated_product_redirects.json`) a partir de
  `product_url_aliases`; en vivo, `resolve_public_product_url_alias` sólo
  resuelve un alias de un producto activo, publicado, visible en la web y de
  tipo `product`;
- 125 de `/shop/*` (la tienda anterior);
- `/app/open` se reescribe a `web/app-open.html`, la página puente del enlace
  compartido a la app. Un iPhone o un iPad, que entra al ERP por la página, va
  directo a ella: ahí `vinabike://` es un error (2026-12-29).

Una redirección 301 es la señal de canonical más fuerte que existe `[GSC]`;
cambiar un slug sin alias rompe ese hilo.

## Lo que Google no debe indexar

`X-Robots-Tag: noindex, nofollow, noarchive` a nivel de respuesta en `/carrito`,
`/checkout`, `/pedido`, `/pedido/**`, `/cuenta`, `/cuenta/**`, `/auth/**`,
`/tienda`, `/tienda/**` `[Prod]`. Va en la cabecera porque el `noindex` dentro de
la app llega tarde: Google puede no renderizar una página cuyo HTML original ya
dice otra cosa `[GSC]`.

`robots.txt` además bloquea `/cuenta/` y `/pedido/`, **y se queda así**
(decidido 2026-10-04, corrige la propuesta del 2026-10-03 de quitarlo). Es cierto
que Google no lee el `noindex` de una URL bloqueada y que una URL bloqueada y
enlazada puede salir como resultado sin contenido `[GSC]`. Pero `/pedido/<id>`
nombra un pedido: con el bloqueo, el rastreador nunca abre ni renderiza esa
página aunque alguien filtre el enlace, y la cabecera sigue cubriendo a quien
llegue sin pasar por robots.txt. El token de acceso nunca va en la dirección:
vive en la pestaña que hizo el pedido, y desde el 2026-10-06 el servidor sólo
manda el marco de la página, sin datos del pedido (corrige «lleva el token»). Ninguna de esas URL
está enlazada desde páginas públicas. El test
`google_merchant_identity_contract_test.dart` exige las dos líneas.

## Tienda en HTML (fase 1)

El servidor HTML (`services/storefront_html`) responde `/productos`,
`/productos/categoria/<slug>`, `/productos/<slug>/<sku>`, `/productos/<uuid>` y
`/producto/<uuid>`: primero bajo `/_html/...` con `noindex` (2026-10-05), y
desde ese mismo día en las rutas públicas, con el sí del dueño al costo
([rendimiento](rendimiento.md)) `[Repo]` `[Dueño 2026-10-05]`. Firebase
Hosting resuelve primero sus 301 exactos (`redirects`, los genera el build),
después un archivo estático y recién después la reescritura: por eso el
generador ya no escribe instantáneas bajo esas rutas y el build falla si queda
un archivo ahí (`SeoServerRenderedRoutes` en
`scripts/generate_product_seo_snapshots.dart`, que lee las reescrituras de
`firebase.json`; quitar una reescritura devuelve las instantáneas en el build
siguiente). Lo que decide cada ruta es el mismo código que usa Flutter
(`packages/vinabike_public_core`), con estas respuestas de servidor que
Flutter sólo podía imitar en el navegador:

- **301** a la ficha canónica cuando el nombre en la ruta no es el del producto
  (manda el SKU), desde `/productos/<uuid>`, `/producto/<uuid>` y desde una ruta
  vieja de `product_url_aliases`; la consulta se conserva. Un slug viejo de
  categoría (alias de «Catálogo web») y el viejo `/productos?category=<id>`
  también redirigen a la ruta limpia. Los enlaces de menús y bloques
  guardados así ya salen escritos con la ruta limpia
  (`StorefrontShell.categoryHref`), sin pasar por el 301.
- **404** con la página de la tienda para una categoría desconocida o no
  publicada («Esta colección no está disponible») y para un producto que no se
  ve (borrador, sin foto con la regla «exigir foto»). Flutter respondía 200 con
  `noindex`.
- `noindex,follow` (meta y `X-Robots-Tag`) para búsqueda, orden, página y
  filtros, incluidos los técnicos (`spec.<clave>`), con la canónica limpia.
- `noindex,follow` también para una categoría con menos de 3 productos a la
  venta (`websiteCatalogLandingMinimumItems`, la misma vara de las páginas por
  medida), con la canónica en la categoría publicada más cercana hacia arriba
  (o `/productos`), y fuera del sitemap (desde el 2026-10-25). Sale en el menú
  igual: el menú es para el cliente, la vara es para Google `[Repo]`.
- Las fichas cuyo SKU tiene un espacio (5 el 2026-10-05, p. ej. `RDM41 LD`)
  recibían de Firebase la portada con su título, porque la instantánea del
  build no calzaba con la ruta codificada; el servidor HTML las sirve bien
  `[Prod 2026-10-05]`.

## Menús y destinos

- Encabezado y pie salen de `website_navigation` (`Estructura > Navegación y
  menús`); un botón de campaña no es un ítem de menú.
- `Estructura > Destinos y enlaces` audita a dónde lleva cada botón y menú.
- Las categorías del menú se muestran según la publicación real de la
  categoría (`Catálogo web > Categorías`). En las dos tiendas manda la misma
  regla del núcleo, `PublicCategoryNavigationProjection` (desde el
  2026-10-06 también en el menú del teléfono HTML): una categoría publicada
  queda; una sin publicar de los dos primeros niveles queda como grupo sin
  enlace si tiene hijas públicas; una más profunda cede su lugar a sus hijas
  públicas `[Repo]`.
- Con la sesión del cliente iniciada, el encabezado muestra su cuenta (la
  inicial, el nombre y el menú del portal) en Flutter y, desde el 2026-10-06,
  en las páginas HTML `[Repo]`.
- En escritorio, un ítem con hijas y `megamenu` en su «Clase CSS» abre el
  menú ancho; sin esa clase, una lista compacta. **Desde el 2026-10-25 el menú
  ancho es un riel** (la propuesta B que eligió el dueño, «1. B, me equivoqué»):
  a la izquierda las secciones con su icono, una debajo de otra, y «Ver todo
  …»; al centro la sección activa con sus subcategorías agrupadas (hasta 8 por
  grupo, después «Ver N más»); a la derecha la foto de la sección
  (`megaMenuPresentationOf`, la foto de «En el menú» de su categoría) y la
  tarjeta de ayuda. Pasar el mouse cambia de sección, con 160 ms de espera
  cuando el puntero va en diagonal hacia el contenido; con teclado, flechas,
  Inicio y Fin. Todas las secciones ocupan la misma celda, así el panel no
  salta de alto. Tienda HTML (`mega_menu_view.dart`) y lienzo Flutter
  (`mega_menu.dart`) dibujan lo mismo `[Repo]`.
- **Un clic que lleva a otra página se nota al tiro (2026-12-04).** El menú
  ancho se cerraba con el clic y dejaba a la vista la página que se dejaba,
  hasta un segundo y medio, como si el clic no hubiera pasado (dueño: «ese
  tipo de navegación está súper rara»). Ahora el panel queda abierto con el
  enlace subrayado y, desde los 120 ms, una barra del color de acento corre
  por el borde de arriba de la ventana hasta que llega la página
  (`html.leaving` y `data-going`, en el script de la tienda; la decide el
  último que escucha el clic, así uno que lo detiene no marca nada). En el
  teléfono la fila tocada queda sombreada y la barra pasa sobre el menú. Vale
  para cualquier enlace del sitio, también las tarjetas. No cuenta una
  pestaña nueva (⌘, Ctrl, Mayús o la rueda), una descarga, otro sitio ni un
  ancla de la misma página; volviendo con «atrás» la página queda como antes
  del clic, y si en 8 s no llegó otra, se suelta. Con «reducir movimiento»
  la barra no corre: aparece quieta `[Repo]`.
- **Colores del panel**: una sola regla en el núcleo, `HeaderMenuPalette`
  (`header_menu_surface_color`, `header_menu_rail_color`): vacío o
  transparente es el fondo del tema, el riel es ese fondo con 2,5 % del texto, y
  el acento es la tinta de la marca si contrasta 4,5:1. En el editor, «Usar el
  del tema» deja el color vacío `[Repo]`.
- **Iconos**: cada ítem del menú puede llevar uno de 17 iconos de dibujo
  (`WebsiteMenuIcons`, columna `website_navigation.icon`, leída por
  `get_public_storefront_shell_v1` desde la migración `20261025020000`). Se
  eligen en el diálogo del ítem en «Navegación» `[Repo]`.
- **«Sólo agrupa, sin página propia»**: un ítem de tipo página sin página
  (`link_value` vacío) es un grupo: no enlaza y no tiene «Ver todo»
  (`WebsiteNavigation.href` devuelve null). Antes del 2026-10-25 un enlace de
  página vacío llevaba a la portada. Así se arman grupos que no son categorías,
  como «Para ti» o «Para la bici» en Accesorios `[Repo]`.
- **Tarjeta de ayuda** bajo la foto (y al final del menú del teléfono):
  «¿No sabes cuál calza?», con sus textos en el editor del encabezado
  (`header_menu_help_*`, `HeaderMenuHelp`); responde por WhatsApp si la tienda
  tiene número, si no por el chat de la cuenta (`/cuenta/chats`) `[Repo]`.
- **Teléfono**: un panel desde la derecha con el buscador arriba y el menú;
  un ítem con hijas abre su nivel encima, con «‹ atrás», «Ver todo …» y sus
  filas con icono. En HTML son paneles hermanos (`#pm-root`, `.pm-level`,
  `PhoneMenu`); desde el 2026-12-06 la página trae sólo el primero y los
  niveles llegan en un archivo del sitio que el teléfono guarda
  ([rendimiento](rendimiento.md)). Sin JavaScript una fila con hijas lleva a
  su página, y un grupo sin página propia no abre; en Flutter,
  `_MobileMenuDrawer` `[Repo]`.
- **En «Navegación»** (editor): casillas para elegir varios ítems y «Mover a…»
  con buscador (hasta el tercer nivel), «Subir/Bajar», y el ojo dice «Ocultar
  X»/«Mostrar X». Editar un enlace de categoría ya no vuelve a marcar sus
  subcategorías (guardarlo duplicaba las hijas) `[Repo]`.
- **Crear un enlace de categoría con hijas** marca sola sus subcategorías
  («Incluir Subcategorías», al fondo del diálogo, fuera de la vista). Hasta el
  2026-11-01 eso borraba el enlace pedido: «Herramientas» en «Inflado y más»
  se guardó como «Corta Cadena» y «Botellas aplicadoras» sueltas. Desde ese
  día el enlace con nombre siempre se crea y las marcadas van debajo de él;
  sólo sin nombre se agregan las marcadas solas, una al lado de otra, y el
  diálogo dice cuál de las dos pasará `[Repo]`.
  Hasta el 2026-12-30 las subcategorías entraban de la Z a la A y así quedaban
  guardadas; desde ese arreglo entran por su orden y después de la A a la Z
  `[Repo]`. Los siete menús del encabezado que habían quedado así desde febrero
  (Frenos, Cambios, Dirección, Volantes, Piñones, Tubeless y Motores), más
  «Desviadores», van desde el 2026-12-30 por lo que más se vende en doce meses
  y no por abecedario: «Pastillas» antes que «V-Brake», «Desviadores» antes que
  «Shifters». Se ordenaron en `Menús`: «Seleccionar varios» en el orden que se
  quiere y «Mover a…» el mismo menú. Se ve en la tienda al tiro, sin publicar
  `[Prod 2026-12-30]`.
- **Ítems de marca y menú de marcas (2026-11-21)** `[Repo]`: un ítem de
  «Navegación» puede ser de tipo **Marca** (`link_type = 'brand'`,
  `link_value` = el id de `product_brands`) y lleva a
  `/productos?brand=<id>`, el mismo filtro que la faceta «Marca». En el
  diálogo se elige en una lista con logo, buscador y cuántos productos tiene
  cada marca en la tienda; al crear se pueden marcar varias y queda un ítem
  por marca, con su nombre, en el orden en que se marcaron
  (`NavigationBrandPicker`). Un menú ancho cuyos ítems son todos marcas
  (`websiteMenuShowsBrands`) no tiene riel: muestra cada marca como tarjeta
  con su logo en una insignia de un solo tamaño y el nombre al lado
  (cuatro columnas, tres bajo 1280 px), y abajo «¿Buscas otra marca?
  Búscala» abre el buscador; en el teléfono, dos por fila. El logo es el de
  «Inventario › Marcas»; sin logo, la insignia muestra las iniciales
  (`websiteMenuBrandInitials`). La tienda lee nombre y logo con el menú:
  `get_public_storefront_shell_v1` suma `brands` (migración
  `20261121230000`), sólo de marcas activas que nombra un ítem visible.
  La página a la que lleva dice de qué marca es: con una sola marca y sin
  categoría, `/productos` se titula «Productos / Shimano», con «Productos»
  como vuelta a todo (`brandTitle` en HTML, `_singleBrandTitle` en Flutter);
  sigue `noindex,follow` como cualquier filtro. En vivo desde el 2026-11-21:
  «Bicicletas» primero y «Marcas» entre Accesorios y Productos, con Shimano,
  SRAM, Maxxis, Leatt, Topeak, Suntour, KMC, Kenda, Royal Baby, CST,
  Chaoyang, Novatec, Vuelta USA, SunRace, Weinmann, VP, ZTTO, Radical
  Mountain, RaceLub y RBX `[Prod 2026-11-21]`.
- **El encabezado de escritorio muestra el menú entero o se compacta
  (2026-11-21)** `[Repo]`: desde 1080 px se ve el menú completo sólo si
  cabe, con 24 px de aire antes de la lupa; si no, el encabezado pasa al
  modo del teléfono (botón de menú y su panel) en vez de montar el menú sobre
  la lupa, el carro e «Iniciar sesión». En HTML lo mide un script dentro del
  encabezado mientras se arma la página, otra vez al llegar las fuentes y al
  cambiar el ancho (`_menuFitScript`, clase `menu-compact`, que aplica las
  mismas reglas que `@media (max-width:1079px)`); en Flutter lo mide
  `_HeaderMenuProbe` con el ancho que la fila del menú ocupa de verdad
  (`PublicStoreHeaderGeometry.resolve(menuFits:)`). Con ocho entradas
  (Bicicletas … Contacto) el menú necesita ~1310 px: 1366 lo muestra, 1280 se
  compacta `[Repo]`.
- «Guías» va en el encabezado entre «Servicios» y «Contacto» desde el
  2026-10-09: un ítem de tipo página que apunta a la página `guias`, cuya ruta
  es `/guias`. El enlace a una guía se escribe `/guias/<slug>`
  (`WebsiteDestination.routeForPage` con la plantilla) y, como el de cualquier
  página, sólo se muestra si la guía está publicada
  (`PublicPagePublication`, que desde ese día recibe la plantilla de cada
  página en `get_public_storefront_shell_v1`) `[Repo]`.
- Pendiente del dueño: la tarjeta «MOUNTAIN BIKE» de la portada enlaza a Cadenas
  (2026-09-24).
- **El menú escondía la mitad del catálogo (medido 2026-10-24, resuelto el
  2026-10-25)** `[Prod 2026-10-24]`:
  de los 106 ítems de categoría del encabezado, 78 apuntan a categorías sin
  publicar. Tienen 631 productos marcados para la web (235 con stock) contra
  611 (199 con stock) de las 28 publicadas, y no se ven: «Accesorios» muestra
  sólo Pedales, Luces y Asientos (faltan Candados 35, Guantes 34, Puños 27…), y
  en «Componentes» faltan Rotores, Manillas, Calipers, Manubrios, Horquillas,
  Juego de dirección y las hojas de Mazas y Desviadores. La publicación de
  2026-10-08 se eligió para Google (≥7 en stock y búsqueda propia) creyendo
  que «publicar no toca el menú»; en realidad decide el menú y la página de la
  categoría. Propuesta de rediseño del menú (columnas o riel, sin fotos por
  categoría): lienzo https://claude.ai/artifact/VAFrAs7sVudY6iUJpyaFgX.
  **Arreglo, 2026-10-25, en vivo desde la 1.0.40 (`be5a9b6e`)** `[Prod 2026-10-25]`: el menú se reordenó desde
  «Navegación» (Componentes en 8 secciones con icono; Accesorios en cuatro
  grupos: Para ti, Para la bici, Pedales/puños/asientos, Inflado y más) y
  `Catálogo web › Categorías` publicó cada categoría del menú con algo a la
  venta: 85 de 147 publicadas. Una con 1 o 2 a la venta se ve en el menú y no
  se ofrece a Google (arriba). Cascos queda fuera mientras no haya ninguno a
  la venta. El 2026-11-01 se juntó Herramientas (las 21 de «Viñabike ›
  Herramientas» pasaron a la raíz por Edición masiva), se publicó (86 de 147)
  y quedó en «Accesorios › Inflado y más», entre Bombines y Souvenirs
  `[Prod 2026-11-01]`.

## Trampas

- **Lo que pasa entre el clic y la página nueva no sale en la captura
  (2026-12-04).** La captura del navegador de Claude espera a que la página
  nueva cargue, y su «atrás» vuelve a pedir la página en vez de sacarla de
  memoria. Lo intermedio se lee en la misma ejecución del clic
  (`dispatchEvent` y las clases enseguida) o se dibuja poniendo las clases a
  mano (`html.leaving`, `data-going`) para capturarlo; la vuelta desde
  memoria se prueba con `dispatchEvent(new PageTransitionEvent('pageshow',
  {persisted: true}))` `[Repo]`.
- Rutas con `#`: Google no las resuelve `[GSC]`.
- Cambiar el slug de un producto o categoría sin alias: se pierde la URL que
  Google tenía.
- **Cambiar el nombre web de un producto le cambia la dirección** (el slug sale
  del nombre). La vieja redirige sola con 301 y Google la vuelve a tomar: de las
  14 fichas renombradas entre el 16 y el 30 de noviembre, 13 ya están indexadas
  con la nueva. Mientras tanto bajan las páginas indexadas: 27 nombres
  cambiados el 23-dic («sillín» a «asiento» y otros) llevaron de 1.277 a 1.248
  de un día para otro, sin perder clics, porque ninguna ficha pasa de uno por
  semana `[Prod 2026-12-25]`. Por eso no se fija el slug; los cambios de
  nombre van juntos en una tanda, y `renombres` de
  `scripts/knowledge/informe_google.sql` dice cuántos van y cuántos ya tomó
  Google.
- Un `/tienda/...` en un enlace público: es la ruta del ERP, no la de la tienda.
- Armar el enlace de una ficha con el nombre comercial: llega igual, por un 301
  (manda el SKU), pero no es la dirección canónica. El slug sale del nombre web
  cuando lo hay (`Product.fromJson` del catálogo público). La lista de
  productos del ERP lo armaba así hasta el 2026-11-02 (cadena KMC HV408, SKU
  4715575883212: 301 con el nombre comercial, 200 con el web) `[Prod 2026-11-02]`.
- «Publicada» en `Catálogo web › Categorías` (`product_categories.show_on_website`)
  no es sólo Google: decide si la categoría sale en el menú
  (`PublicCategoryNavigationProjection`) y si su enlace filtra. El enlace
  `/productos?category=<id>` de una categoría sin publicar abre «Productos»
  genérico con `noindex` y sin filtrar (probado con Candados el 2026-10-24).
  Para saber qué muestra el menú, leer el HTML servido, no `website_navigation`.
- **Los logos de marca son cuadrados de 256 px**: la mayoría de
  `product_brands.logo_url` son avatares con fondo de color (los que el dueño
  pidió para el directorio del ERP, donde se ven a 34 px), no logotipos
  anchos; de los 20 del menú, 10 son recuadros de color de borde a borde
  (Shimano, SRAM, Maxxis, Leatt, Suntour, Kenda, CST, Weinmann, RaceLub, RBX)
  y 10 logos sobre blanco `[Prod 2026-11-22]`. Por eso el menú los pone en
  una insignia de tamaño fijo con el nombre al lado, y no a lo ancho de la
  tarjeta. El de On Guard es la foto de un candado, no un logo
  `[Prod 2026-11-21]`.
- **La insignia toma el fondo del logo (2026-11-22, dueño: «las marcas que
  vengan como en un cuadrado… haz que ocupen el cuadrado completo»).** En una
  insignia blanca con margen, el recuadro de color quedaba flotando con
  franjas blancas. Ahora el fondo de la insignia es el mismo logo ampliado
  25.600 %, de modo que sólo se ve su pixel de arriba a la izquierda: el
  recuadro de color llena la insignia entera y un logo sobre blanco o
  transparente queda sobre blanco. No se mide ni se guarda nada: un logo
  nuevo en «Inventario › Marcas» trae su fondo (`menuBrandBadge` en
  `mega_menu_view.dart`, `--logo` en el atributo `style`, `cssImageUrl`; en
  Flutter, `MenuBrandBadge` lee ese pixel con `menuLogoGround`). El logo se
  dibuja al 125 % del alto de la insignia sin pasar su ancho (55 px en la de
  58×44 del teléfono, 75 px en la de 92×60): el margen del cuadrado (16 % de
  aire por convención) queda 10 % bajo el borde de arriba y de abajo, y un
  logo de palabra se lee un cuarto más grande. El anillo de la insignia va en
  `::after` (en Flutter, `foregroundDecoration`): debajo del logo, que llega
  al borde, se cortaba `[Repo]`.
- Un `img` con `max-height:100%` dentro de una celda de `display:grid` con
  alto fijo no se achica (el porcentaje no se resuelve contra la fila): los
  logos se salían de su tarjeta. Con la insignia en `display:flex` sí; desde
  el 2026-11-22 el `img` lleva tamaño fijo y `flex:none`, centrado, y la
  insignia corta lo que sobra (`overflow:hidden`).
- **El logo de SunRace era su foto de perfil de Facebook, un círculo rojo
  con «SR»** (el primer lugar donde busca el procedimiento de logos). El
  dueño: «¿de dónde sacaste ese logo de mierda de SunRace? El que es de
  verdad es mucho mejor». Desde el 2026-11-22 es la palabra roja «SunRace»
  del SVG de su sitio (`sunrace.com/wp-content/uploads/2022/03/logo.svg`), en
  el cuadrado blanco de 256 px al 88 % del ancho, en
  `brands/<id>-20261122.png` `[Prod 2026-11-22]`.
- Paneles apilados del menú del teléfono: Chrome pinta el scroll del panel de
  abajo encima de un panel fijo posterior aunque sean hermanos, y el nivel
  abierto se ve «debajo» de la lista. Se arregla con `visibility:hidden` en el
  panel tapado (`.pm-pane:has(~ .pm-level:is(.on,:target))`), no con
  `z-index` (2026-10-25).

## En el código y la base

- Router: `lib/public_store/routes/public_store_router.dart` (y
  `deferred_commerce_routes.dart`, `deferred_customer_routes.dart` para lo que se
  carga diferido); URL de producto: `packages/vinabike_public_core/lib/public_store/utils/product_url.dart` y
  la función `product_public_url_path`.
- Enlace a la ficha desde el ERP: `productStorePageUri`
  (`lib/modules/inventory/utils/product_store_page.dart`), con el origen de
  `store_url`. Lo usan la ficha del producto (`Tienda Online` › General,
  «Página en la tienda»; SEO y WhatsApp) y «Abrir en la tienda» de la lista.
  Los dos lo ofrecen sólo si la tienda muestra el producto, que lo decide la base
  (`catalog_web_states_v1`) y no el interruptor «Publicado»: con uno sin foto o
  bajo el costo la tienda contesta 404, y apagado, 410 `[Prod 2026-12-28]`. La
  ficha carga la configuración del sitio ella misma: el ERP no la carga hasta
  abrir su módulo (2026-11-02).
- Cabeceras y redirecciones: `firebase.json` (target `store`); robots:
  `web/robots.txt` (el build lo reescribe y le agrega
  `sitemap-retirados.xml`, que sólo existe en el build).
- Ficha retirada (2026-12-11): `retired_product_view.dart`, que
  `storefront_handler.dart` dibuja cuando la ficha no se lee, no hay alias y
  `get_public_retired_product_v1` reconoce el código (`retiredProduct` de
  `public_reads.dart`).
- Menús: `website_navigation`; páginas: `website_pages`; categorías:
  `product_categories`. Un ítem de marca apunta a `product_brands` y su logo
  llega en `brands` de la lectura común de la tienda
  (`WebsiteMenuBrand`, `website_menu_brands.dart`); el lienzo Flutter lo lee
  con el menú (`WebsiteService.menuBrands`).
