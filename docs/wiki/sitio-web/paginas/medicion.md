---
titulo: Medición (GA4, píxel de Meta y consolas)
resumen: qué eventos manda la tienda a Google Analytics, con qué datos, qué falta del embudo recomendado, cómo leer las consolas y el seguimiento diario de la presencia en Google dentro del ERP
fuentes: [ga4, consolas-google, repositorio, web-dev]
archivos: [supabase/functions/web-presence-collect/index.ts, supabase/functions/_shared/web_presence.ts, lib/modules/website/presence/presence_controller.dart, lib/modules/website/presence/reports_sections.dart, supabase/migrations/20261205143700_web_presence_reports.sql, supabase/migrations/20261217003000_instagram_day_by_day.sql, supabase/functions/_shared/meta_instagram_media.ts, lib/modules/website/presence/instagram_block.dart, scripts/sync_seo_index.sh, services/storefront_html/tool/measure.mjs, services/storefront_html/lib/src/storefront_script.dart, services/storefront_html/lib/src/website_carousel_view.dart, services/storefront_html/lib/src/cart_page_view.dart, services/storefront_html/lib/src/checkout_page_script.dart, services/storefront_html/lib/src/product_card.dart, lib/public_store/services/ga4_commerce_events.dart, lib/public_store/services/ga4_bridge_web.dart, lib/public_store/services/meta_pixel_service.dart, lib/public_store/widgets/public_store_bootstrap.dart, services/storefront_html/lib/src/order_page_script.dart, scripts/knowledge/informe_google.sql]
tablas: [website_settings, web_presence_search_daily, web_presence_search_terms, web_presence_urls, web_presence_index_daily, web_presence_traffic_daily, web_presence_events_daily, web_presence_notes, web_presence_runs, web_presence_items_daily, web_presence_instagram_daily, web_presence_instagram_media]
revisado: 2026-11-30
---

# Medición (GA4, píxel de Meta y consolas)

## Lo esencial

La tienda manda eventos a GA4 (flujo web `G-FR5Q37BW43`, el ID se guarda en
`seo_ga_id`) a través de `gtag`, desde un solo dueño:
`lib/public_store/services/ga4_commerce_events.dart` `[Repo]`.

## Quién cuenta como visita (2026-10-04)

Sólo el dominio de la tienda. Hasta el 2026-10-04 el ERP web
(`project-vinabike.web.app`), los dominios por defecto de Firebase, las vistas
previas y `localhost` cargaban la misma etiqueta (`G-FR5Q37BW43`), porque se
construyen desde la misma página (`web/index.html`, generada por
`scripts/sync_seo_index.sh`). Cada vez que alguien abría el ERP en el
navegador, o un agente probaba la tienda en local, GA4 lo contaba como un
usuario de vinabike.cl. El dueño lo notó en el pico de fines de septiembre
`[Dueño 2026-10-04]`. Desde entonces el fragmento de GA4 se activa sólo si el
host, sin `www.`, es el de `store_url`; en otro host `gtag()` existe igual y los
eventos de la app se encolan sin enviarse. Los filtros de GA4 no son
retroactivos: para ver lo anterior sin ese ruido, se filtra por la dimensión
«Nombre de host» = `vinabike.cl`.

**«Seattle, Estados Unidos» somos nosotros.** GA4 ubica en Seattle la conexión
del Mac del dueño, y con ella todo lo que corre ahí: su Chrome, Claude in
Chrome, el navegador integrado y los Playwright de los agentes. Prueba: todas
las vistas en `localhost` y `127.0.0.1` (sólo pueden salir de ese Mac; ningún
flujo de CI abre el sitio en un navegador) están en Seattle. Del 6-sep al 3-oct
`[Consola 2026-10-04]`:

| Origen | Vistas | Parte |
|---|---|---|
| Total | 1.185 | 100 % |
| Fuera de vinabike.cl (`localhost` 128, `127.0.0.1` 85, ERP web 63, otros 3) | 279 | 24 % |
| vinabike.cl desde Estados Unidos (casi todo Seattle) | 515 | 43 % |
| vinabike.cl desde Chile y otros países | 391 | 33 % |

El «pico» del 24-sep, y el aviso de GA4 «United States traffic surge» (de 4 a 86
vistas en una semana), fue nuestro: ese día se publicó el portal por etapas y la
portada instantánea, y casi todas las vistas de `/cuenta/*` son de Seattle. El
arreglo de dominio de arriba no quita esas visitas, porque son del dominio real.
Para leer clientes, comparar con País = Chile o excluir la ciudad Seattle.

**Marca por navegador (2026-10-05).** Para que esas visitas dejen de contarse,
cada navegador propio se marca una vez abriendo cualquier dirección de la
tienda con `?sin_medir` (por ejemplo `https://vinabike.cl/?sin_medir`); la
página confirma con un aviso abajo y quita el parámetro de la dirección.
`?medir` saca la marca. Desde ahí ese navegador no carga Google Analytics ni
el píxel de Meta, en ninguna página. La marca es la cookie `vb_sin_medir` del
dominio (cubre `www.`; 400 días, el máximo de Chrome) más una copia en
`localStorage`, y cada visita la renueva. Safari borra en 7 días lo que
escribe un script si el sitio no se visita: en un iPhone que pasó una semana
sin abrir la tienda, se vuelve a abrir el enlace. Cada navegador y cada teléfono es aparte; los Playwright de
los agentes abren perfiles nuevos y por eso bloquean la analítica en el
script (abajo). Lo anterior a la marca no se corrige: GA4 no es retroactivo
`[Repo]` `[Dueño 2026-10-05]`.

**La marca la lee el navegador, nunca el servidor** (2026-10-05). Firebase
Hosting borra toda cookie salvo `__session` antes de reenviar una petición a
Cloud Run, así que la tienda HTML no ve `vb_sin_medir`: escribe la etiqueta y
su script (el mismo de `index.html`) revisa la marca antes de cargar nada. La
fase 0 la leía también en el servidor; ese camino nunca funcionaba detrás de
Hosting y se quitó `[Repo]` `[firebase.google.com/docs/hosting/manage-cache]`.
La tienda HTML manda los mismos eventos que Flutter (`view_item`,
`add_to_cart`, `contact`, `store_ready`), y desde el 2026-10-07 también el
resto del embudo recomendado (abajo); nunca mide en la ruta oculta `/_html`
ni en la vista HTML del editor.

Las herramientas que abren el sitio real con un navegador bloquean Google
Analytics y el píxel de Meta (`services/storefront_html/tool/measure.mjs`): cada
carga abre un perfil nuevo y contaría como un usuario más. Un script nuevo de
un agente que abra vinabike.cl hace lo mismo con
`context.route(/(google-analytics\.com|googletagmanager\.com|analytics\.google\.com|connect\.facebook\.net|facebook\.com\/tr)/, (r) => r.abort())`.
El navegador integrado de la app de Claude, en cambio, guarda su perfil: quedó
marcado con `?sin_medir` el 2026-10-29, antes de recorrer el carro y el pago
para los pantallazos de «Lo que te toca». Antes de recorrerlos otra vez, se
confirma en la consola que `window.vinabikeMeasurementAllowed` es `false`; el
carro que se arma para mirar se borra después de su `localStorage`. En
`localhost` la tienda nunca mide (sólo mide en el dominio de la tienda)
`[Repo]` `[Prod 2026-10-29]`.

## Eventos que se mandan

| Evento | Cuándo | Parámetros |
|---|---|---|
| `view_item` | se abre una ficha | `currency` CLP, `value`, `items` |
| `add_to_cart` | se agrega al carrito | `currency`, `value` (precio × cantidad), `items` |
| `view_item_list` | se muestra una lista de tarjetas: el catálogo y sus categorías (`productos`, `servicios` o el id de la categoría), un bloque de productos (`bloque-<id>`), los relacionados (`relacionados`), una capa de producto del lienzo (`lienzo-<id>`); una copia que una banda esconde no cuenta | `item_list_id`, `item_list_name` (el título que ve el cliente), `items` con su `index` |
| `select_item` | se abre una tarjeta de esas listas; en el buscador del encabezado, un producto o servicio sugerido (`item_list_id` `buscador`) | lo mismo, con la tarjeta abierta |
| `view_promotion` | una diapositiva de un carrusel está puesta mientras al menos la mitad del carrusel se ve y la pestaña es la que se mira; cada diapositiva cuenta una vez por página (HTML, 2026-11-28) | `promotion_id` (el título de la diapositiva escrito como dirección: `en-bici-a-lo-vasquez`), `promotion_name` (el título), `creative_slot` (`carrusel_1` para la primera) y un `items` con lo mismo |
| `select_promotion` | se abre un enlace de una diapositiva (HTML, 2026-11-28) | lo mismo, más `creative_name`: el texto del enlace («Ver la ruta y qué llevar») |
| `search` | el buscador del encabezado se envía o se pide «Ver los N productos» (HTML, 2026-10-24) | `search_term` |
| `view_cart` | `/carrito` muestra sus líneas (una vez por visita) | `currency`, `value`, `items` |
| `add_to_cart` / `remove_from_cart` | en `/carrito`, una unidad más o menos, una línea eliminada, o «Agregar» en «Te puede faltar» (2026-10-24) | `currency`, `value`, `items` con la cantidad que cambió |
| `begin_checkout` | se entra al checkout | `currency`, `value`, `items` |
| `add_shipping_info` | el cliente dice dónde se entrega: elige retiro o una dirección (sugerida o guardada), o al confirmar si la dejó como venía | `shipping_tier` `despacho` o `retiro`, `currency`, `value`, `items` |
| `add_payment_info` | el cliente elige cómo pagar, o al confirmar si dejó el medio que venía marcado | `payment_type` `mercadopago` o `transfer`, `currency`, `value`, `items` |
| `purchase` | se confirma un pedido | `transaction_id` (id del pedido: GA4 descarta una segunda compra con el mismo id), `currency`, `value`, `items` |
| `contact` | clic que saca al cliente para hablar con el local; desde el 2026-10-24 también una pregunta de la ficha enviada por el chat del portal | `method`: `whatsapp`, `phone`, `email`, `directions` (mapa) o `chat`; desde una ficha («Pregunta por este producto»), `item_id` (SKU) e `item_name` |
| `store_ready` | la tienda Flutter dibujó su primer cuadro armada | `value` (segundos), `load_ms`, `load_bucket`: `bueno_hasta_2_5s`, `mejorable_hasta_4s`, `lento_hasta_8s`, `muy_lento_mas_de_8s` (umbrales de LCP) |

`[Repo]` `[WD]`

`store_ready` existe porque el LCP del navegador no sirve en Flutter: el lienzo no
es candidato y el LCP que reporta es el logo ([rendimiento](rendimiento.md)).
`load_bucket` está registrado como dimensión personalizada «Tramo de carga» (24-sep)
`[Consola]`.

## El embudo recomendado, completo (2026-10-07)

GA4 recomienda `view_item_list`, `select_item`, `remove_from_cart`, `view_cart`,
`add_shipping_info` y `add_payment_info` además de los que ya mandábamos `[GA]`.
Faltaban, y sin ellos no se veía qué listado vende ni dónde se abandona el
checkout (envío o pago). Desde el 2026-10-07 los manda la tienda HTML, que es
donde están hoy el catálogo, el carrito y el checkout: el script de la tienda
(`storefront_script.dart`, las listas por `data-list-id` y las tarjetas por
`data-item-id`), el del carrito (`cart_page_view.dart`) y el del checkout
(`checkout_page_script.dart`). El `item_id` es el SKU (el id sin SKU), igual
que `view_item`, para que GA4 junte el producto de punta a punta. Probado en
la tienda local de prueba con un `gtag` falso: el recorrido completo, de la
lista al medio de pago. `ga4_commerce_events.dart` (Flutter) no los manda: la
app ya no dibuja esas páginas a un cliente `[Repo]`. Al ver los informes, un
evento nuevo tarda ~24 h en aparecer.

**El embudo del ERP sumaba veces, no personas (2026-11-11; arreglado el
2026-12-05, ver «Reportes» abajo).** La recolección guardaba seis eventos
(`view_item_list`, `view_item`, `add_to_cart`, `begin_checkout`, `purchase`,
`contact`) y Presencia en internet sumaba sus veces. Del 14-oct al 10-nov, «agregaron al carro» sumó 13 veces de 6 personas,
y sólo 2 abrieron el carro (`view_cart`, que no se recolecta): el paso del
carro al pago no se ve en el ERP. Las personas por evento salen de la columna
«Usuarios totales» del informe Eventos de GA4 `[Consola 2026-11-11]`
([pendientes](estado-y-pendientes.md)).

**Asistentes de IA (2026-11-11).** El canal «AI Assistant» de GA4 es casi todo
ChatGPT: del 14-oct al 10-nov, 52 sesiones de `chatgpt.com` y 5 de
`gemini.google.com`, contra 210 de Google. Llegan a 31 páginas distintas, casi
todas fichas y categorías de repuestos, y desde Chile pasaron de 0 a 16–18 por
semana desde fines de octubre. No se bloqueó a los rastreadores de IA cuando
subieron el costo de Hosting ([publicación](publicacion-y-despliegue.md#costo-de-hosting-2026-10-06)),
y es lo que permite que ChatGPT recomiende fichas. El pedido web real del
11-nov (WEB-26-00022, corona Deckas 38T) es de una ficha con 3 visitas desde
ChatGPT y 0 clics desde Google `[Consola 2026-11-11]` `[Prod 2026-11-11]`.

## Las diapositivas como promociones (2026-11-28)

Corrige «la portada no se mide» (2026-11-01). Hasta ese día ni las
diapositivas del carrusel ni los bloques mandaban `view_promotion` o
`select_promotion`, los eventos que GA4 recomienda para promociones internas
`[GA]`: en 30 días hubo 290 visitas desde Chile, 14 contactos y 1 compra web
`[Prod 2026-11-01]`, y no se sabía si alguien tocaba la portada. Cuando el
dueño preguntó si los siete banners nuevos «ya tienen visitas»
`[Dueño 2026-11-28]`, la respuesta salió por descarte y costó media hora:
vistas de cada destino por ciudad en GA4, registros de Cloud Run, Search
Console y los textos de WhatsApp de cada botón. Desde entonces cada
diapositiva es una promoción `[Repo]`:

- **La nombra su título, el que se edita en el editor.** En una diapositiva
  por capas es el texto de la capa marcada «Es el título de la diapositiva»
  (la misma marca que la vuelve `h2` para Google); en una simple, su campo
  «Título». `carouselSlideTitle` y `carouselSlidePromotion`
  (`website_carousel_view.dart`) lo escriben en la diapositiva como
  `data-promo-id` (el título como dirección), `data-promo-name` y
  `data-promo-slot` (su lugar: `carrusel_1`). Una diapositiva por capas
  guarda además el `title` que tenía antes de las capas, y ningún control lo
  muestra: no se lee, ni tampoco el `campaignKey` que dejan los guiones de
  campaña. Sin capa de título se llama «Diapositiva N», por su lugar. En vivo
  las siete tienen su marca: «En bici a Lo Vásquez», «Bicicletas para niños»,
  «Servicios», «Neumáticos Maxxis», «Horquillas», «XS-1270» y «Luces,
  candados y bombines» `[Prod 2026-11-28]`.
- **Una vista** es la diapositiva puesta mientras al menos la mitad del
  carrusel está a la vista y la pestaña es la que se mira, una vez por página.
  Un carrusel que gira solo suma una vista por cada diapositiva que alcanzó a
  mostrarse; la que pasó con el cliente más abajo en la página, o con la
  pestaña atrás, no cuenta. Al volver, cuenta la que esté puesta.
- **Un clic** es cualquier enlace de la diapositiva; `creative_name` dice
  cuál, porque una diapositiva puede llevar dos botones. Si el enlace saca a
  WhatsApp, sale además el `contact` de siempre.
- **Lleva `items`.** GA4 exige `items` en `view_promotion`, y sin él el
  informe de promociones no cuenta el evento; cada ítem necesita `item_id` o
  `item_name` `[GA]`. Una diapositiva no siempre vende un producto, así que
  el ítem es la promoción misma (id y nombre de la promoción). El texto del
  enlace baja del evento al ítem, que es como GA4 lo hereda.
- **Dónde se lee:** GA4 › Informes › Monetización › Promociones, por nombre
  de promoción: vistas, clics y su porcentaje. Un evento nuevo tarda ~24 h en
  aparecer.
- **En vivo desde el 2026-11-28 a las ~21:40** (Cloud Run
  `storefront-html-00134-r4g`, fuente `core-bd840ef617e2.server-28748b383f59`).
  Comprobado en vinabike.cl con Chrome real, pantalla de teléfono y Analytics
  bloqueado para no contar la visita: al cargar sale la vista de «En bici a
  Lo Vásquez» (`carrusel_1`), al girar a la tercera la de «Servicios», y al
  tocar su botón el clic con «Agenda por WhatsApp» `[Prod 2026-11-28]`. Lo
  anterior a esa hora no existe en GA4: no es retroactivo.
- **Sigue sin medirse** un bloque de la portada que no es carrusel ni lista
  de productos (categorías, marcas, una imagen con enlace). Las listas de
  productos ya mandan `view_item_list` y `select_item`.

**El primer día de las siete diapositivas, por descarte (2026-11-28).** En
vivo desde el 27-nov a las 20:36. GA4 del 27 y 28: 126 vistas de 43 usuarios
en todo el sitio; la portada 48, de ellas 31 de Seattle (nosotros), 5 de
Santiago (3 personas) y 4 de Viña del Mar (3 personas); la guía de Lo Vásquez
5, todas de Seattle. Desde que la guía existe (18-nov): 6 vistas de Seattle y
2 de clientes (Santiago, 2 min 26 s; Viña del Mar, 55 s) `[Consola 2026-11-28]`.
Search Console no tenía datos de la guía en los 28 días al 26-nov y mostró 8
apariciones en las últimas 24 horas, lugar medio 7,6 y 0 clics
`[Consola 2026-11-28]`. En Cloud Run, 78 pedidos a los destinos de las
diapositivas: 53 de robots y, de los 25 de navegador, uno solo que no es
nuestro ni un adelanto de Chrome: una entrada a la guía desde Google, de un
teléfono, el 28 a las 18:42. Ninguno de los 59 mensajes de WhatsApp recibidos
trae el texto de un botón `[Prod 2026-11-28]`. Con unas 6 personas de Chile
en la portada en dos días, cero clics no dice nada de las diapositivas:
faltan visitas a la portada, no medición.

## Eventos clave

`purchase` y, desde el 31 de diciembre de 2026, `contact` son eventos clave en GA4
`[Consola 2026-12-31]`. Los dos se marcan con la estrella en Administrar › Eventos; un
evento nuevo tarda ~24 h en aparecer ahí `[GA]`. Un informe que compare eventos clave de
diciembre con los de enero mezcla dos cuentas distintas: antes sólo contaba la compra.

Ese día quedaron fuera de las referencias `accounts.google.com` (volver de «Continuar con
Google») y `mercadopago` (volver de pagar): sin eso, quien llegó por una búsqueda y entró o
pagó aparecía como llegado desde ahí. Vive en Flujo de datos › Configurar etiqueta ›
Configuración › «Enumerar referencias no deseadas». La etiqueta es ahora un contenedor de Tag
Manager: guardar no basta, el cambio sale recién con «Enviar» y «Publicar» (versión 3)
`[Consola 2026-12-31]`.

## Píxel de Meta

El código existe (`meta_pixel_service.dart`: `ViewContent`, `AddToCart`,
`InitiateCheckout`, `Purchase`) pero **está apagado**: `seo_fb_pixel_id` está vacío
(2026-10-03) `[Prod]`. Si se activa, no duplicar eventos ni mandar datos
personales.

## Reportes: las cifras de Google en el ERP (2026-10-14; «Reportes» desde el 2026-12-05)

El dueño pidió seguir «todas esas métricas» dentro del ERP y analizarlas cada
cierto tiempo contra lo que vamos cambiando `[Dueño 2026-10-14]`. Desde ese día
no hay que entrar a las consolas para saber cómo vamos:

- **Quién trae las cifras:** la función `web-presence-collect` lee Search
  Console y Analytics con la cuenta de servicio de Viñabike (la misma de
  Merchant, ya con acceso total a Search Console) y guarda en las tablas
  `web_presence_*` ([mapa](mapa-del-sistema.md)). pg_cron la llama todos los
  días a las 09:23 UTC (`collect`: búsquedas por día, consultas y páginas por
  día, el sitemap, Analytics y el registro de este wiki) y cada dos horas a los
  41 (`inspect`: ~80 direcciones del sitemap por la inspección de URLs). El
  secreto del job vive en Vault (`web_presence_collect_secret`) y en la
  función (`WEB_PRESENCE_COLLECT_SECRET`), nunca en el texto del job. Todo es
  gratis: las dos APIs de Google no cobran y la función corre en el plan.
- **Instagram, desde el 2026-12-16** (`20261217003000`): el barrido
  `meta-channel-sweep`, que ya leía la cuenta cada quince minutos para el
  collage, anota también cada historia y publicación con sus me gusta y
  comentarios (`web_presence_instagram_media`) y, cada tres horas, los
  seguidores (`web_presence_instagram_daily`, una fila por día del taller).
  Instagram no entrega los seguidores de una fecha pasada: no hay nada antes de
  ese día `[Prod 2026-12-16]`. Una historia que vence no es borrada;
  `removed_at` es lo que se borró de verdad. El alcance y los toques al enlace
  piden otro permiso ([Instagram y Meta](../fuentes/instagram-y-meta.md)).
- **Dónde se ve:** `Sitio Web › Reportes` (`/website/reportes`; hasta el
  2026-12-05 «Presencia en internet» en `/website/presence`, que ahora lleva
  ahí y que sólo se abría desde el Dashboard del sitio). El dueño, ese día:
  «Podemos crear un nuevo submódulo ahí en el módulo de sitio web, que sea de
  reportes? Y que esté toda la estadística de analytics, console y merchant?
  Así no tengo que estar pidiéndotela a cada rato». De arriba abajo:
  - el período a la vista (7 y 28 días, 3, 6 y 12 meses) con la línea de
    cuándo es cada cifra;
  - «Lo que vi»: la última nota `analisis` de la revisión cada dos días
    (`source` `analisis-google`, o `analisis-semanal` antes), con lo que vio
    (líneas que empiezan con «•») y lo que haría (líneas con «→»); muestra
    cuatro líneas, dos en el teléfono, y el resto se abre en su lugar;
  - una franja de cinco cifras: clics y apariciones en Google, visitas,
    personas que llegaron a pagar y compras pagadas en la web (éstas salen de
    `online_orders`, no de Analytics);
  - Google: el gráfico día a día con los cambios marcados, búsquedas y páginas
    con los lugares ganados, la indexación del sitemap por estado y «Lo que
    dice la consola»;
  - Visitas (sólo Chile o todo el sitio): de dónde llegan, por canal en
    palabras del taller, y cada canal abre en su lugar sus páginas de entrada;
    y el camino hasta la compra en personas, con el paso donde se van casi
    todos en ámbar y una línea cuando la base tiene compras pagadas que
    Analytics no contó;
  - Merchant: el estado de la cuenta y sus cifras, como se leyeron;
  - la bitácora. «Actualizar» pide una recolección en el momento.
- **Lo que se recolecta:** Search Console guarda 16 meses; la primera carga
  trajo desde el 2025-07-23 (448 días, 5.521 filas de consultas y 10.463 de
  páginas, en 57 s). Cada día se vuelven a pedir los últimos 4 días porque
  Google los corrige.
- **El análisis periódico:** la tarea `vinabike-presencia-semanal` corre cada
  dos días desde el 2026-12-05 (antes, los lunes; el nombre quedó). Lee las
  consolas que no tienen API, guarda esas lecturas en la base
  (`web_presence_record_readings_v1`), deja su nota `analisis` («Lo que vi» de
  Reportes) y le avisa al teléfono al dueño. Procedimiento:
  [consolas](../fuentes/consolas-google.md#el-informe-cada-dos-días). El
  informe aparte «Viñabike en Google» (un artifact) dejó de actualizarse ese
  mismo día: todo lo suyo quedó en Reportes.
- **El camino hasta la compra en personas (2026-12-05).** `collect` pide a
  Analytics, para cada período de la pantalla y el anterior del mismo largo
  (terminando ayer, el último día entero), las personas y las veces de
  `session_start`, `view_item_list`, `view_item`, `add_to_cart`, `view_cart`,
  `begin_checkout`, `add_shipping_info`, `add_payment_info`, `purchase` y
  `contact`, y las guarda en `web_presence_funnel`; un paso sin nadie se guarda
  en 0 para no dejar la cifra anterior. Las personas no se suman día a día:
  por eso se pide el período entero. La primera recolección dio para el sitio,
  del 7-nov al 4-dic, 490 → 399 → 246 → 14 → 7 → 4 → 3 → 0, idéntico a lo que
  se leyó a mano en GA4 esa mañana `[Prod 2026-12-05]`. `view_cart` se guarda
  pero no es paso: el pago se abre desde el carro lateral sin él, y en Chile
  contó 5 personas contra 6 del paso siguiente.
- **Las páginas de entrada por canal (2026-12-05):** `collect` guarda en
  `web_presence_landing_daily` las visitas por día, canal y página de entrada
  (`landingPage`), en los dos alcances; la primera carga trajo 3.524 filas
  desde el 1-nov-2025. Con eso «ChatGPT y otras IA» dice a qué páginas llega
  su gente sin abrir GA4. Analytics ya agrupa ChatGPT como canal propio
  («AI Assistant»).
- **Lo que sólo se lee en las consolas (2026-12-05):** velocidad en celular,
  datos de producto, enlaces, sanciones, funciones de IA y todo Merchant no
  tienen API (o la de Merchant no da los clics orgánicos): la revisión de cada
  dos días los lee y los guarda con
  `web_presence_record_readings_v1(subdominio, día, lecturas)`, que reemplaza
  las del mismo día y fuente. La página muestra la última lectura de cada
  consola con su fecha.
- **Analytics conectado el 2026-10-23:** el dueño agregó la cuenta de
  servicio como Lector (Viewer) de la propiedad 498064152, sin aviso por
  correo: una cuenta de servicio no tiene buzón. Lector basta para leer
  informes; si algún día el ERP tiene que crear un evento clave o una
  dimensión, se sube a Editor. La primera lectura trajo desde el 19-sep-2025
  (1.539 filas: 629 de Chile y 910 del sitio) `[Prod 2026-10-23]`.
- **Las vistas por producto, desde el 2026-11-30.** `collect` también pide a
  Analytics el informe de artículos y lo guarda en `web_presence_items_daily`:
  - por día y por artículo, las vistas, los clics desde una lista, los
    agregados al carrito y las compras;
  - el artículo es el SKU, o el id del producto cuando no tiene SKU, igual
    que en `view_item`;
  - en dos alcances: `sitio` y `chile`;
  - cada día vuelve a pedir los últimos 4 días.

  La primera lectura trajo desde el 26-oct-2025: 453 filas de Chile y 577 del
  sitio `[Prod 2026-11-30]`.
  - **Quién la lee:** sólo `get_public_showcase_products_v1`, la vitrina del
    inicio ([editor](editor-del-sitio.md)). La clave pública no lee la tabla
    (RLS y sin `select` para `anon`).
  - **«Lo más visto» cuenta sólo Chile.** En el sitio completo la rodillera
    Leatt sumaba 162 vistas, casi todas de revisores de enlaces de Meta y de
    las visitas del dueño desde fuera de Chile; en Chile, la primera era la
    cámara Maxxis 29, con 174 `[Prod 2026-11-30]`.
- **La tarea semanal no corrió nunca** (0 ejecuciones al 2026-10-23, tampoco
  la medición única de las guías del 16-oct): las tareas programadas del Mac
  esperan un permiso la primera vez. Hay que abrirla en la app de Claude
  (Programadas) y darle «Run now» una vez `[Consola 2026-10-23]`.

Trampas que costaron una vuelta al armarlo:

- El período termina en el **último día que Search Console tiene** (2–3 días
  de atraso), no hoy; si no, la mitad reciente sale vacía y todo «baja».
- `supabase-dart` ordena **descendente** si no se le dice
  `ascending: true`: la primera versión mostró julio de 2025 como «los
  últimos 28 días». El controlador además ordena lo que recibe.
- Una inspección de URL tarda ~7 s; con 6 a la vez entran ~80 por llamada y
  ~1.000 al día, bajo el tope de 2.000 por propiedad. La foto de indexación se
  guarda al final de cada llamada aunque quede poco tiempo.
- El total «enviado» del sitemap que da Search Console suma también las
  **imágenes**: se cuentan sólo las entradas `web` (2.467 → 1.283).
- Analytics se filtra por `hostName` (con y sin `www.`) y, en «Sólo Chile»,
  por país: sin eso cuentan las visitas del propio Mac (Seattle).
- En la app de debug, una lectura a veces no responde o vuelve 400 «Project
  not specified» del portal de Supabase; cada lectura del portal tiene límite
  de 15 s y un reintento, y cada bloque carga por su cuenta.

## Consolas

Search Console, GA4 y Merchant se leen en el Chrome del dueño con la cuenta de
Viñabike (`/u/2`); trampas y mediciones archivadas en la
[ficha de consolas](../fuentes/consolas-google.md).

## Tareas programadas

- `vinabike-presencia-semanal` (cada dos días a las 03:30 hora del Mac, 08:30
  de Chile en verano, desde el 2026-12-05; antes, lunes 05:30 desde el
  2026-10-19): Search Console, Analytics y Merchant, el informe «Viñabike en
  Google» y el aviso al dueño (arriba).
- `vinabike-store-ready-review` (8-oct-2026, 10:00 local, ya corrió) leyó
  `store_ready` por tramo y recomendó la tienda HTML ([rendimiento](rendimiento.md)).

## Trampas

- Mandar `purchase` sin `transaction_id` o dos veces con ids distintos para el
  mismo pedido (infla ventas).
- Creer que GA4 cuenta todas las compras: `purchase` sale de la página del
  pedido sólo cuando esa pestaña puede abrirlo. Hasta el 2026-11-15, quien
  volvía de Mercado Pago en otra pestaña, otro navegador o desde la app veía
  «Esta sesión no tiene acceso a ese pedido» y la compra no se medía (pasó con
  WEB-26-00022 el 2026-11-11). Desde entonces esa vuelta trae su propio acceso
  ([checkout](checkout-y-pedidos.md), paso 5), pero una compra cuyo comprador
  no vuelve al sitio sigue sin medirse: contrastar con los pedidos de la base
  `[GA4 2026-11-15]` `[Repo]`. Desde el 2026-12-05 Sitio Web › Reportes lo
  hace solo: «Compras en la web» cuenta los pedidos pagados de la base y, bajo
  el embudo, una línea dice cuántos tiene la web y cuántos contó Analytics en
  las mismas fechas (del 7-nov al 4-dic: 1 y 0) `[Prod 2026-12-05]`.
- **La portada mandaba `view_item` de un producto que nadie abrió (cerrado el
  2026-11-24).** `viewProduct()` de `storefront_script.dart` corre en toda
  página y medía el primer `[data-product-id]` que encontraba. En una ficha es
  la sección del producto, pero en la portada era el botón «agregar» de la
  primera tarjeta del bloque de productos (`website_products_view.dart`), la
  cámara Maxxis aro 29 válvula auto. Cada visita a la portada contaba entonces
  como que alguien abrió esa cámara, en GA4 y como `ViewContent` en el píxel de
  Meta. Del 27-oct al 23-nov fueron 281 de los 764 `view_item` (37 %), con 0 al
  carro; del 17 al 23-nov, 119 contra 118 vistas de la portada `[GA4 2026-11-24]`.
  Desde `32d37ef6` `productEl()` busca `[data-product-id]:not([data-quick-add])`:
  el botón de una tarjeta (bloque de productos o «Lo que va con esto») nunca es
  el producto de la página. `storefront_html_view_item_contract_test.dart` carga
  el script en Node y falla con el selector anterior. En vivo desde el
  2026-11-24 (Cloud Run `storefront-html-00129-br6`, fuente `core-d8dbb8163714.server-5e9f5a3aa15d`; en vivo la portada tiene 6 botones de tarjeta y ningún producto propio, y la ficha sigue midiendo su sección) `[Repo]`. Lo contado antes no se corrige: para
  comparar con fechas anteriores, descontar esa cámara.
- **Contar visitas con los registros del servidor (desde el 2026-11-28).**
  Chrome pide la página de un enlace antes del clic (`speculationrules`,
  [rendimiento](rendimiento.md)): en los registros de Cloud Run un pedido que
  viene del propio sitio ya no es una visita, y el destino de la primera
  diapositiva aparece pedido por teléfonos que nunca lo abrieron. Un adelanto
  no corre la medición, así que las visitas se leen en GA4 y los clics de una
  diapositiva en `select_promotion`.
- **Una promoción se llama como el título de su diapositiva.** Cambiar el
  título en el editor parte el informe en dos promociones: para un período
  que cruza el cambio se suman las dos o se mira por `creative_slot` (el
  lugar en el carrusel). Y una diapositiva por capas sin capa de título se
  llama por su lugar: al reordenar, «Diapositiva 3» pasa a ser otra. Se
  arregla marcando su título en el editor, no en el código.
- **Nombrar la promoción con un dato que el editor no muestra.** La primera
  versión leía `title` de cada diapositiva; en una por capas ese campo queda
  escondido (el panel muestra las capas), así que el dueño no habría podido
  renombrarla, y dos diapositivas nuevas habrían salido las dos como «Nuevo
  Slide» y contado como una. Se vio antes de publicar, al buscar el control
  que edita el nombre. Las vistas se cuentan por lugar, no por nombre.
- Un evento con nombre propio no entra a los informes de comercio de GA4.
- Medir rendimiento con el LCP del navegador en una página Flutter.
- Leer en el servidor una cookie que puso la página: detrás de Firebase Hosting
  sólo llega `__session`.

## En el código y la base

- Presencia: `supabase/functions/web-presence-collect/index.ts` (recolector),
  `supabase/functions/_shared/web_presence.ts` (sitemap, registro del wiki,
  ventanas de días, resumen de indexación; pruebas Deno al lado),
  `supabase/functions/_shared/google_service_account.ts` (token de la cuenta
  de servicio), `supabase/migrations/20261014150000_web_presence.sql` (tablas,
  `web_presence_terms_v1`, `web_presence_save_settings_v1`,
  `invoke_web_presence_collect` y los dos jobs),
  `supabase/migrations/20261205143700_web_presence_reports.sql` (el camino a la
  compra, las páginas de entrada, las lecturas de consola y
  `web_presence_record_readings_v1`, con su prueba
  `supabase/tests/web_presence_reports.sql`), `lib/modules/website/presence/`
  (Reportes: `website_presence_page.dart` y los bloques nuevos en
  `reports_sections.dart`) y `test/widgets/website_presence_page_test.dart`.

- Eventos: `ga4_commerce_events.dart` (y `ga4_bridge_web.dart` que llama a `gtag`).
- Promociones: `carouselSlidePromotion` de `website_carousel_view.dart` (los
  atributos de cada diapositiva) y el tramo de `storefront_script.dart` que
  manda `view_promotion` y `select_promotion`.
  `test/unit/storefront_html_promotion_contract_test.dart` carga el script en
  Node y recorre una visita: a la vista, gira, pestaña atrás, enlace abierto.
- `test/unit/site_wiki_contract_test.dart` lee también los eventos que mandan
  los scripts de la tienda HTML (`track('…')` y `measure('…')`) y falla si
  uno no está en la tabla de arriba (2026-11-28; antes sólo leía los de
  Flutter, que ya no dibuja esas páginas a un cliente).
- Compra en la tienda HTML: `measurePurchase` de `order_page_script.dart`, que
  sólo corre si la pestaña tiene el acceso al pedido (Trampas).
- Informe «Viñabike en Google»: `scripts/knowledge/informe_google.sql` arma las
  partes de la base; las consolas se leen a mano
  ([consolas](../fuentes/consolas-google.md)).
- Píxel: `meta_pixel_service.dart`, ID en `seo_fb_pixel_id`; GA en `seo_ga_id`
  (lo carga `public_store_bootstrap.dart`).
