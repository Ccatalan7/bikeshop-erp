---
titulo: El editor del sitio
resumen: cómo funciona el editor de vinabike.cl dentro del ERP — sus dos planos de control, los espacios de administración, los bloques, el guardado y el teléfono
fuentes: [repositorio, referentes, editores-de-sitios, medidas-de-neumaticos]
archivos: [packages/vinabike_public_core/lib/modules/website/models/website_block_capabilities.dart, packages/vinabike_public_core/lib/modules/website/models/website_site_texts.dart, packages/vinabike_public_core/lib/modules/website/models/website_page_heading.dart, services/storefront_html/lib/src/page_heading.dart, services/storefront_html/lib/src/website_contact_view.dart, packages/vinabike_public_core/lib/modules/website/models/website_block_measure.dart, packages/vinabike_public_core/lib/modules/website/models/website_block_content_scale.dart, packages/vinabike_public_core/lib/modules/website/models/website_site_measures.dart, packages/vinabike_public_core/lib/modules/website/models/website_button_look.dart, packages/vinabike_public_core/lib/modules/website/models/website_section_anchor.dart, services/storefront_html/lib/src/editor_draft_patch.dart, services/storefront_html/lib/src/editor_preview_view.dart, lib/modules/website/widgets/website_editor_look.dart, lib/modules/website/widgets/website_link_picker.dart, lib/modules/website/widgets/website_product_picker.dart, lib/modules/website/services/website_editor_catalog.dart, packages/vinabike_public_core/lib/modules/website/models/website_text_style.dart, packages/vinabike_public_core/lib/modules/website/models/website_action.dart, services/storefront_html/lib/src/editor_draft_formatting.dart, lib/modules/website/widgets/text_formatting_toolbar.dart, services/storefront_html/tool/draft_harness/index.html, lib/modules/website/widgets/website_inline_field_binding.dart, lib/modules/website/widgets/website_html_draft_view.dart, services/storefront_html/lib/src/editor_draft_view.dart, lib/modules/website/services/website_html_draft_picks.dart, lib/modules/website/widgets/editor_panel/style_controls.dart, lib/shared/navigation/open_over_app_watch.dart, docs/architecture/website-editor-contract.md, packages/vinabike_public_core/lib/modules/website/models/website_schedule.dart, lib/modules/website/widgets/editor_panel/schedule_controls.dart, lib/modules/website/widgets/website_editor_dates_badge.dart, services/storefront_html/lib/src/page_copies.dart, packages/vinabike_public_core/lib/modules/website/models/website_collage.dart, services/storefront_html/lib/src/website_collage_view.dart, lib/modules/website/widgets/website_collage_block_content.dart, packages/vinabike_public_core/lib/modules/website/models/website_ribbon.dart, services/storefront_html/lib/src/website_ribbon_view.dart, lib/modules/website/widgets/website_ribbon_block_content.dart, scripts/website/campaigns/apply_inicio_instagram_cinta_2026_12.sh, lib/modules/website/widgets/editor_panel/gallery_controls.dart, scripts/website/campaigns/apply_inicio_instagram_2026_12.sh, lib/public_store/widgets/store_layout/site_settings_index.dart, lib/modules/website/widgets/editor_panel/backups_dialog.dart, supabase/migrations/20261006200000_website_versions_keep_last_30.sql, lib/modules/website/models/website_catalog_canvas.dart, lib/modules/website/widgets/website_editor_selectable_surface.dart, lib/modules/website/widgets/editor_panel/catalog_section_controls.dart, services/storefront_html/lib/src/website_blocks_view.dart, services/storefront_html/lib/src/website_section_blocks_view.dart, lib/modules/website/widgets/website_section_frame.dart, packages/vinabike_public_core/lib/modules/website/models/website_block_surface_spec.dart, lib/modules/website/providers/website_edit_mode_provider.dart, lib/modules/website/services/website_save_coordinator.dart, lib/modules/website/models/website_block_type.dart, lib/modules/website/services/website_editor_draft_controller.dart, lib/shared/routes/public_store_shell_page.dart, lib/modules/website/widgets/editor_panel/canvas_controls.dart, packages/vinabike_public_core/lib/modules/website/models/website_canvas_responsive_document.dart, packages/vinabike_public_core/lib/modules/website/models/website_route_content.dart, services/storefront_html/lib/src/website_route_view.dart, lib/modules/website/widgets/website_route_block_content.dart, services/storefront_html/lib/src/website_carousel_view.dart, services/storefront_html/lib/src/website_canvas_view.dart, lib/modules/website/widgets/editor_panel/carousel_controls.dart, lib/modules/website/widgets/editor_panel/header_footer_controls.dart, scripts/website/campaigns/inicio_carrusel_2026_11.md, packages/vinabike_public_core/lib/modules/website/models/website_catalog_price.dart, lib/modules/website/models/website_catalog_price_status.dart, scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh, scripts/website/campaigns/inicio_precios_catalogo_2026_11.md, services/storefront_html/lib/src/website_products_view.dart, scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh, services/storefront_html/lib/src/website_category_grid_view.dart, lib/modules/website/models/website_repeater_mutation.dart, packages/vinabike_public_core/lib/modules/website/models/website_block_base_definitions.dart, lib/modules/website/widgets/website_block_header_inset.dart, lib/modules/website/widgets/website_hero_block_content.dart, services/storefront_html/lib/src/website_page_css.dart, packages/vinabike_public_core/lib/modules/website/models/website_figure_content.dart, services/storefront_html/lib/src/website_figure_view.dart, lib/modules/website/widgets/website_figure_block_content.dart, packages/vinabike_public_core/lib/modules/website/models/website_table_content.dart, services/storefront_html/lib/src/website_table_view.dart, lib/modules/website/widgets/website_table_block_content.dart, packages/vinabike_public_core/lib/modules/website/models/website_tyre_sizes.dart, services/storefront_html/lib/src/website_sizes_view.dart, lib/modules/website/widgets/website_product_size_picker.dart, lib/modules/website/widgets/editor_panel/products_controls.dart, scripts/website/campaigns/guia_medidas_2026_12.md]
tablas: [website_pages, website_blocks, website_navigation, website_settings, featured_products, website_backups]
revisado: 2026-12-31
---

# El editor del sitio

## Lo esencial

El editor no es una maqueta encima de otro sitio: **es el CMS del sitio real**.
Se edita sobre la tienda misma (montada dentro del ERP), y lo guardado es lo que
se publica. Un resultado está terminado sólo si lo guardado explica el lienzo, la
vista previa y la tienda publicada `[Repo: website-editor-contract.md]`.

## Dos planos de control conectados

| Plano | Es dueño de |
|---|---|
| **Lienzo + inspector derecho** | bloques, diapositivas, capas Canvas, textos, imágenes, botones (CTA), orden, visibilidad y diseño por tamaño de pantalla |
| **Barra superior de administración** | páginas reales, destinos, publicación de productos y categorías, destacados, menús, tema global (encabezado y pie), integraciones y estado de publicación |

Una campaña puede necesitar los dos: el banner se arma en el lienzo, pero la
categoría a la que lleva se configura en `Catálogo web > Categorías`. Para un
botón a una categoría **no** se crea una página CMS duplicada; el destino se elige
con `WebsiteLinkValueEditor` y se audita en `Ajustes del sitio › Enlaces`
`[Repo]`.

## Espacios de administración (dueño de cada dato)

| Espacio | Dueño de |
|---|---|
| `Catálogo` (Productos, Servicios, Categorías, Destacados) | qué productos, servicios y categorías salen en la web, en tablas — cada fila que no sale dice por qué («Sin stock», «Sin foto», «Categoría oculta»…) —, y la colección destacada. **No** el diseño: la portada, filtros, dirección y Google de cada categoría, de `/productos` y de `/servicios` se editan sobre su página en el lienzo; «Su página» la abre desde la lista de categorías (2026-10-06, [catálogo](catalogo-y-fichas.md)) |
| `Ajustes del sitio › Páginas` | registros de `website_pages`; la plantilla «Guía» (el valor `blog`, que el diálogo ya guardaba como «Blog») hace de la página una guía en `/guias/<slug>`, con fecha y minutos de lectura (2026-10-09, [rutas](rutas-y-navegacion.md)) |
| `Ajustes del sitio › Menús` | `website_navigation` (encabezado y pie): cada entrada se arrastra a su lugar, también dentro de otra, y elige a dónde lleva en la misma ventana de «Enlace» de todo el editor |
| `Ajustes del sitio › Enlaces` | auditoría de a dónde lleva cada botón y menú: lo que está mal primero |
| `Tema` | tipografías, colores, fondo y botones globales |
| `Ajustes del sitio › Datos y contacto` | nombre, dirección web (`store_url`, origen HTTPS limpio, el canonical), contacto y redes |
| `Ajustes del sitio › Pagos` | cuenta de transferencia, correo de comprobantes y avisos de pedidos |
| `Ajustes del sitio › Dominio` | la dirección, desde cuándo está como está, y abrir o cerrar la tienda |
| `Ajustes del sitio › Buscadores` | cómo se lee el sitio y sus productos en Google, foto al compartir, GA y Meta Pixel |
| `Ajustes del sitio › Integraciones` | Google (ficha, reseñas, Merchant) y las visitas |
| `SEO y visibilidad` (sólo en el ERP, `/website/seo`) | **sólo lectura**: diagnostica y manda al dueño de cada dato; no guarda nada |

`[Repo: website-editor-contract.md «Management workspaces»]`

En el ERP, el panel `Sitio Web` (`/website`, `website_management_page.dart`)
abre las mismas páginas de administración con rutas propias:

| Ruta del ERP | Archivo |
|---|---|
| `/website` | `website_management_page.dart` |
| `/website/pages` | `page_management_page.dart` |
| `/website/navigation` | `navigation_management_page.dart` |
| `/website/destinations` (y `/website/content` redirige aquí) | `website_destination_management_page.dart` |
| `/website/product-visibility` (`?tab=` products, resolve, services, categories, featured; `/website/featured` redirige) | `lib/modules/website/catalog/website_catalog_workspace.dart`, el mismo del editor «Catálogo» (2026-10-10) |
| `/website/orders` | `online_orders_page.dart` |
| `/website/shipping` (2026-10-14: zonas de despacho por región, con sus tramos) | `shipping_zones_page.dart` |
| `/website/settings` | `website_settings_page.dart` |
| (sin ruta: `Ajustes del sitio › Dominio` del editor) | `website_domain_page.dart` |
| `/website/integrations` | `integrations_page.dart` |
| `/website/seo` | `seo_settings_page.dart` |
| `/website/reportes` (Sitio Web › Reportes, 2026-12-05; antes «Presencia en internet» en `/website/presence`, que ahora lleva ahí: Google, Analytics y Merchant día a día con la revisión cada dos días, sólo lectura; [medicion](medicion.md)) | `presence/website_presence_page.dart` (fuera de `pages/`: módulo propio con controlador y servicio) |

`[Repo: app_router.dart, 2026-10-03]`

## Correos de transferencia (2026-12-21)

En **Pagos**, «Completar textos vacíos con sugerencias» propone el texto del medio de pago
en el checkout y el asunto y mensaje de recepción, stock confirmado, falta de stock, pago y retiro. Respeta
lo escrito y permite editar o descartar antes de guardar. El número de pedido
se añade al asunto. La cuenta y el correo del comprobante van en la confirmación
de stock y en el recordatorio, que es opcional: vacío, no sale. El correo sugerido por contacto no sustituye una dirección
guardada; puede ser un alias que entrega en una casilla de Correo. Las indicaciones son opcionales y conviene revisarlas junto con la
cuenta bancaria, que también se actualiza desde la ficha de empresa. [Repo]

`WebsiteSettingsPage` guarda todo por `WebsiteService.saveSettings` en
`website_settings`, con las claves `payment_transfer_*`. Los textos de ejemplo
solo rellenan el formulario. El flujo de [pedidos](checkout-y-pedidos.md)
está encendido desde el 2026-12-23 y requiere los datos y los demás textos
completos: con uno vacío la base vuelve a sombra. La cola conserva lo que el editor decía al confirmar. [Repo]

## Páginas de catálogo en el lienzo (2026-10-06)

Primera etapa de la propuesta que el dueño aprobó el 2026-10-06 («dale,
construye la propuesta del editor»: un editor para todas las páginas, como
Shopify o Wix). `/servicios` ya no se edita en un formulario aparte: se abre en
el editor y **se edita encima** `[Repo]`.

- Cada sección (Portada, Planes, Todos los servicios, Cierre) se selecciona en
  la página o desde el panel. Los textos se escriben directo sobre la página;
  una etiqueta vacía se ofrece sólo con su sección seleccionada.
- Sin nada seleccionado, el panel muestra las secciones de la página y **lo que
  viene del catálogo** («del catálogo · 59»): precios, nombres y lo que incluye
  cada plan se cambian en el servicio, con un botón a Inventario.
- Con una sección seleccionada, el panel muestra sólo lo suyo en grupos que se
  abren: textos, botón, calificación de Google, foto, alineación; «Diseño y
  Google» cambia lista ↔ cuadrícula (avisa que la cuadrícula borra portada,
  planes y cierre al guardar) y lo que ve Google.
- Se guarda con el mismo «Guardar»: un borrador por página de catálogo que
  escribe sólo su entrada del registro, leído fresco. Probado en producción el
  2026-10-06 con una ida y vuelta: cambió un solo campo y las otras 11
  presentaciones quedaron iguales `[Prod 2026-10-06]`.
- En una ventana angosta, el dock nombra la sección y «Editar» abre la hoja.

**La barra de arriba (etapa 2a, 2026-10-06):** «Sitio web ▾» lleva a los tres
lugares — **Páginas** (este lienzo), **Catálogo** y los ajustes del sitio
(marca, menús, destinos, lista de páginas) —; «Página: Servicios ▾» queda
siempre a la vista; a la derecha, la vista, Deshacer y Rehacer, «Cambios sin
guardar», «Ver como cliente» y **«Guardar», siempre arriba**. El panel derecho
ya no tiene su propio Guardar: guarda «Versiones guardadas» y «Descartar». Lo
que no cabe a un ancho queda en «…» `[Repo]`.

**Las secciones a la izquierda (etapa 2b, 2026-10-06):** «Secciones» es una
sola lista de lo que tiene la página que está en pantalla, de arriba abajo,
entre el encabezado y el pie. Con el editor de 1584 px o más es una columna a
la izquierda del lienzo (264 px); más angosto, es lo que muestra el panel
derecho cuando no hay nada seleccionado. Cada fila dice el tipo y el título
propio del bloque («Banner · Sobre Viñabike»); se elige tocándola (y la página
baja hasta ella), se arrastra por su manija, se oculta con el ojo, y en «…» se
sube, baja, duplica o elimina (sin preguntar y con «Deshacer», 2026-12-10).
«Agregar sección» abre el mismo
catálogo de bloques que el «+» de la página. En una página de catálogo lista sus
propias secciones; en el carrito o una ficha de producto dice que la página no
tiene secciones propias. «Capas» ya no está en «Agregar» `[Repo]`.

**Las categorías en el lienzo (etapa 3a, 2026-10-06):** `/productos` y cada
categoría se editan sobre su página igual que Servicios — portada escrita en la
página, tarjetas, filtros y Google al costado; detalle en
[catálogo y fichas](catalogo-y-fichas.md) `[Repo]`.

**Lo que queda de la propuesta (etapa 3b, 2026-10-06):**

- **Catálogo en tablas:** Productos · Servicios · Categorías · Destacados; la
  fila que no sale dice por qué en su propia etiqueta; «Presentación» ya no
  existe: cada categoría publicada tiene «Su página», que la abre en el lienzo.
- **La página de una categoría tiene todo:** además de portada, tarjetas,
  filtros (ahora en orden, con «Subir») y Google, su sección de página trae
  «Dirección» (la dirección, las anteriores que siguen llevando ahí y un aviso
  si otra categoría ya la usa), «En el menú» (la foto del menú desplegable),
  «Imagen al compartir» y «Restablecer».
- **Ajustes del sitio en una página** con su índice al costado: Tienda (Datos y
  contacto, Pagos, Dominio), Estructura (Páginas, Menús, Enlaces), Google
  (Buscadores, Integraciones, Reportes), Ventas (Pedidos) y Diseño (Colores y
  letras, que vuelve al lienzo en «Tema», y Versiones guardadas). Rehecha el
  2026-12-10: una sola barra arriba («Volver a editar»), todas sus páginas con
  el mismo ancho y las mismas piezas (`WebsiteAdminShell(column:)`,
  `WebsiteAdminSection`, `WebsiteAdminField`, `WebsiteEditorRow`), sin cifras
  de relleno ni frases. `WebsiteSettingsPage` guarda **sólo lo que se cambió**
  y lo escrito sin guardar espera si se abre otra página de los ajustes.
- **Versiones guardadas automáticas:** cada «Guardar» deja una («Al guardar ·
  /servicios», con lo que cambió); quedan las últimas 30, las guardadas con
  nombre no se borran; «Volver a esta» guarda antes cómo estaba.
- **Copiar y pegar secciones entre páginas:** «Copiar para otra página» en el
  «…» de la sección o en la barra sobre el bloque; «Pegar «…»» bajo «Agregar
  sección» de la otra página (no en las que arma la tienda, como Contacto).
- **Palabras simples** en el inspector («capa oscura», «cuadrícula»,
  «encabezado», «pie de página», «franja superior») y la barra sobre el bloque
  lo nombra como la lista («Características», no «FEATURES») `[Repo]`.

**Una plantilla para las 11 categorías (etapa 3c, 2026-10-06):** en cualquier
categoría, el «Diseño» de la portada y las tarjetas y filtros cambian la
plantilla, que dibujan todas las que no tienen diseño propio; «Diseño propio
para X» la separa. Detalle en [catálogo y fichas](catalogo-y-fichas.md)
`[Repo]`.

**La ficha de producto en el lienzo (etapa 3d, 2026-10-06):** una plantilla
para todas las fichas, con «Foto y compra», «Ficha técnica» y «Relacionados»
como secciones, el aviso «Plantilla · cambia todas las fichas», los títulos
escritos en la página y los textos de despacho y retiro del sitio, que antes
no tenían control. Detalle en [catálogo y fichas](catalogo-y-fichas.md)
`[Repo]`. Con esto la propuesta aprobada quedó completa. Desde el 2026-12-15
«Foto y compra» suma «Guía de tallas»: mostrarla, su título y su nota, que
también se tocan en la página. Las medidas no son del sitio: se escriben en la
ficha del producto, y el panel dice dónde
([guía de tallas](catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15)).

## Bloques

27 tipos en `WebsiteBlockType` (`hero`, `carousel`, `canvas`, `text`, `products`,
`categoryGrid`, `brandLogos`, `googleReviews`, `faq`, `contact`, `route`,
`figure`, `table`…). En
producción se usan 11 tipos en 25 bloques: `hero` 5, `faq` 4, `about` 4,
`features` 3, `contact` 3 y uno de `videoBanner`, `products`, `googleReviews`,
`categoryGrid`, `brandLogos` y `carousel` `[Prod 2026-10-03]`. La altura de cada
tipo (exacta, mínima o intrínseca) la decide `WebsiteBlockCapabilityRegistry`, la
misma regla para el inspector, Edit y público `[Repo]`.

El sitio público lo dibuja el **servidor HTML**, que hoy cubre `hero`,
`contact`, `carousel`, `products`, `categoryGrid`, `brandLogos`,
`videoBanner`, `googleReviews`, `text`, `button`, `divider`, `faq`, `cta`,
`features`, `about` y, desde el 2026-10-07, `stats`, `services`, `pricing`,
`testimonials`, `gallery`, `team` y `partnersBanner`, desde el 2026-11-17
`route` y desde el 2026-12-31 `figure` y `table` (`pageCoveredBlockTypes`);
las páginas de información leen `about`, `faq` y `features` como secciones de
texto, como Flutter. También `canvas` (las campañas de capas libres), desde
el 2026-10-07, con su video de fondo y sus capas de producto; el
`footer` no es un bloque que se agregue (el pie es del sitio). Su panel
(«Pie de página») tiene desde el 2026-11-27 «Medios de pago › Mostrar los
medios de pago» (`footer_show_payment_methods` en `website_settings`,
encendido mientras nadie lo apague): apagado, el pie no nombra los medios
con que la tienda cobra; la ficha del producto y el pago no cambian. En
Viñabike quedó apagado ese día `[Dueño 2026-11-27]` `[Prod 2026-11-27]`. El fondo,
borde, sombra y relleno propios de un bloque (pestaña Estilo) los pinta el
HTML como Flutter desde el 2026-10-07 (`WebsiteBlockSurfaceSpec` en el
núcleo, `BlockSurface` en el servidor) `[Repo 2026-10-07]`. Una página con
otro tipo, o con una capa de un tipo que el HTML no conoce, la responde
Flutter entera: el visitante nunca pierde lo que el editor guardó. Las capas
de producto del lienzo leen el catálogo como la tienda (público y en stock,
`PublicInventoryService` en Flutter, `canvasDocumentPicks` en el servidor)
desde el 2026-10-07; antes el lienzo leía `products` directo.
El lienzo del editor sigue siendo Flutter; el plan para que sea el HTML real
está en la fase 5 de `storefront-html-migration-plan.md` `[Repo]`.

**Secciones del muestrario (desde el 2026-10-07).** Cifras, carta del
taller, planes, testimonios, galería, equipo, preguntas, franja de marcas y
llamado a la acción siguen el lienzo que el dueño aprobó («Muestrario de
bloques»), dibujadas igual por Flutter y por el HTML: van de borde a borde en
un fondo claro, gris u oscuro sacado de los colores de la marca («Fondo de la
sección»), con antetítulo, título, nota y la columna de 1136; teléfono,
tableta y escritorio se deciden por el ancho del bloque. Leen datos reales:
testimonios sin citas propias muestra la nota de Google y hasta tres reseñas
sincronizadas con palabras; la galería pone la dirección de la tienda en su
mosaico; preguntas invita a escribir por WhatsApp o correo; el llamado vacío
abre el WhatsApp de la tienda y su segundo botón el mapa; cifras muestra la
nota y las reseñas de Google que trae la sincronización («Cifra»), y una
cifra escrita la agrega el operador: ningún valor inicial afirma algo que la
tienda no dijo. Dos bandas seguidas se tocan, sin el espacio del tema entre
ellas. Ninguno de estos tipos estaba en uso salvo `faq` (las cuatro páginas
de información) `[Repo 2026-10-07]` `[Prod 2026-10-07]`.

**Ruta (2026-11-17).** Un recorrido sobre su mapa: a la izquierda el lector
elige desde dónde sale (botones de radio: sirve sin JavaScript) y lee la
salida, la distancia, la subida acumulada, el punto más alto y el camino; a la
derecha, el mapa de borde a borde con todas las salidas (la elegida en el
color de acento) y sus marcas; debajo, el perfil de altura con la subida
sombreada y los puntos del camino. Todo se escribe en el panel: cada salida
lleva su trazado (líneas «lat, lon»), su perfil (líneas «km, altura») y sus
puntos (líneas «km | título | nota», o un tramo «1,7 a 9,1»); el mapa es una
imagen de la biblioteca con los grados de sus cuatro bordes, su crédito y su
texto alternativo, más los nombres que se escriben encima. **Las cifras no se
escriben:** distancia, subida (con 5 m de histéresis, para que el ruido del
satélite no sume) y punto más alto salen del perfil en `WebsiteRouteContent`,
el mismo cálculo para Flutter y el HTML. El encuadre del mapa incluye cada
etiqueta y deja aire para el crédito; un nombre que taparía una marca no se
escribe. En el perfil cada etiqueta va sobre la línea en todo su ancho; si
taparía otra va bajo la línea, y si no cabe de ninguna forma queda sólo el
punto. Una ruta que abre una guía va pegada al encabezado. Primer uso: «En
bici a Lo Vásquez» (`/guias/en-bici-a-lo-vasquez`), **en vivo desde el
2026-11-18** con «publica la guía de lo vasquez luego de publicar los
servicios». La página es `blog` y tiene 10 bloques; su foto es la luz
delantera AE0151. El mapa base se subió como imagen WebP a
`vinabike-assets/website-images/lo-vasquez-mapa-base.webp`, porque el lienzo
de Flutter no dibuja SVG (`Image.network`). La portada no lleva la
diapositiva: esa era la otra frase `[Prod 2026-11-18]`.

**Imagen y Tabla (2026-12-31).** Dos bloques para explicar algo con una foto o
comparándolo. Nacieron con la guía de medidas y sirven en cualquier página
`[Repo 2026-12-31]`.

- **«Imagen»** (`figure`): una foto de borde a borde o en la columna, con
  rótulos que apuntan a sus partes y, debajo, qué es cada una. El lugar de un
  rótulo es un porcentaje de la foto, como se ve en un computador. En el
  teléfono una foto ancha se acerca al punto focal y se recorta a los lados, y
  cada rótulo sigue sobre su parte; dos que se taparían se parten en dos
  líneas, y el que no cabe queda sólo en la lista de abajo. Las cuentas están
  en `WebsiteFigureContent` y las usan la tienda y el lienzo.
- **«Tabla»** (`table`): se escribe una fila por línea y las celdas separadas
  con «|», como los puntos de una Ruta. Una columna puede llevar foto, para
  comparar dos cosas (las dos válvulas). Con «La primera columna: Nombra la
  fila», en el teléfono el nombre va sobre sus datos en vez de quitarles ancho.
- Una «Imagen» que abre una guía va pegada al título, sobre el mismo gris, y su
  foto se pide con prioridad; las demás esperan a que alguien se acerque.

**Productos en lista y por medida (2026-12-31).** El bloque «Productos» ganó
dos controles en «Diseño de productos» `[Repo 2026-12-31]`:

- **«Lista»**: una fila por producto (foto, nombre, precio y «+»), para pocos
  productos dentro de un texto. La tarjeta es la misma (`productCard`,
  `PremiumProductCard`) dibujada en fila.
- **«Elegir por medida»**, con «Abre en»: el visitante marca aro, ancho y
  válvula, y ve lo que le sirve de una categoría, con cuántos productos hay en
  stock. Sólo ofrece las medidas que algún producto de la lista cubre. Si no
  hay ninguno, ofrece preguntar por WhatsApp con la medida ya escrita. Sirve
  sin JavaScript para la medida con que abre, y con el teclado.
  - Qué le sirve a cada medida lo dice la ficha de cada producto: su aro y su
    rango de ancho, leídos con `get_public_product_size_fits_v1`. Un producto
    sin esa parte de la ficha no sale en ninguna medida.
  - Las medidas y la regla están en `website_tyre_sizes.dart`, comprobadas en
    [medidas de neumáticos](../fuentes/medidas-de-neumaticos.md).
  - Es para una categoría de cámaras o de neumáticos. Si la función falla o
    ninguna ficha trae medidas, el bloque muestra la lista de siempre.
  - El conteo dice «1 producto en stock»: «1 en stock» se leía como la última
    unidad.

**La tarjeta de producto nueva (2026-10-24).** `PremiumProductCard` /
`productCard` es una sola para todo el sitio (bloques, catálogo y relacionados
de la ficha): la foto sobre un fondo suave del color del sitio, donde la foto
blanca del proveedor se funde; la marca; el nombre como lo escribe el
catálogo; el precio; «En stock», que es un interruptor del bloque, y un «+»
que agrega uno al carrito sin salir de la página (no sale para servicios,
conjuntos ni productos sin stock). El bloque de productos pone el título como
se escribe con «Ver todos» a su derecha, y en el teléfono muestra dos por
fila `[Repo 2026-10-24]`.

**La vitrina: pestañas, movimiento y lo más visto (2026-11-30).** El dueño
pidió que «Productos Destacados» del inicio dejara de ser «súper estático»:
que se mueva, que cambie en cada visita y que muestre lo más visto y lo más
nuevo. La propuesta está en el lienzo «Vitrina del inicio»
(`GHfZV36KkiSijeGMBYX532`); lo que quedó en el panel del bloque de productos:

- **De dónde salen los productos** es una lista a la vista, no un menú:
  - **«Lo más visto»**, con categoría opcional que incluye sus hijas;
  - **«Recién llegados»**;
  - **«Destacados»**;
  - **«Categoría»**;
  - **«Manual»**.
- **«Varias listas en pestañas»** pone hasta cuatro listas en una sola fila
  con pestañas. Cada una lleva su nombre, su fuente y su categoría, y una
  pestaña sin productos no se muestra. Así no se gastan dos filas de alto,
  como el carril «Favoritos de los ciclistas» de Specialized
  ([referentes](../fuentes/referentes.md)).
- **«Mezclar en cada visita»:** la tienda lee el doble de lo que muestra y el
  navegador elige con peso (Efraimidis–Spirakis): lo más visto sale casi
  siempre y el resto rota. Nunca se aplica a «Recién llegados».
- **«Avanzar solo»** (sólo en carrusel) corre una tarjeta cada 4,5 s mientras
  el bloque se ve a la mitad o más. Se detiene:
  - con el mouse encima;
  - con el foco en el bloque;
  - durante 8 s después de un toque;
  - con la pestaña oculta;
  - si el visitante pidió menos movimiento.

  Tiene botón de pausa.
- **«De borde a borde (sin márgenes)»** (`fullBleed`, el mismo del lienzo
  libre) deja la fila llegar al borde de la ventana. Sin él, el margen de la
  página (`.blk`, `--w-cp` = 24 px) la corta antes, también en el teléfono.
- **La tarjeta:**
  - un recuadro de 12 px con un degradado suave;
  - «Nuevo» en lo que llegó hace menos de 30 días, con la tinta que el tema
    da a su acento (oscura sobre el naranjo: el blanco no da el contraste);
  - el «+» redondo aparece al pasar el mouse y siempre se ve en una pantalla
    táctil;
  - al pasar el mouse se ve la segunda foto;
  - el precio va en 19 px y en tinta.

Lo que se muestra lo decide la base: la vitrina
([medición](medicion.md), [catálogo](catalogo-y-fichas.md)). Construido el
2026-11-30, sin publicar: espera el «publica» del dueño, y el inicio lo deja
como en el lienzo `scripts/website/campaigns/apply_inicio_vitrina_2026_11.sh`
`[Repo 2026-11-30]`.

**La Galería como collage de Instagram (2026-12-01).** El dueño pidió, en lugar
del video del inicio, «una integración… un collage… conectado a Instagram», y
aprobó el lienzo «Portada con Instagram» con dos correcciones: sin espacios
entre las fotos y de borde a borde, sin márgenes. Es una capacidad de la
«Galería», no un bloque nuevo (una app vieja que no conoce un tipo nuevo lo
lee como portada y lo estropearía):

- **«Diseño» › «Collage»** (`layout: collage`): las fotos cubren el bloque
  entero, de distintas formas y algunas montadas, y el texto va encima como una
  pieza más. Hay tres composiciones en `website_collage.dart`, el mismo código
  para la tienda (`CollageSectionView`) y el lienzo Flutter
  (`WebsiteCollageBlockContent`):
  - **escritorio** (1.440 × 640, desde 1.200 px): la del lienzo aprobado;
  - **tableta** (768 × 900, de 600 a 1.199): hecha con las mismas piezas;
  - **teléfono** (390 × 680, bajo 600): rehecha el mismo día. La del lienzo
    (390 × 930) se vio en vivo en su teléfono «muy alto… alargado… no se ve
    simétrico»: pantalla y media, una franja de 90 px junto al texto y las dos
    historias de distinto tamaño, con bordes a 20 px uno del otro. Ahora es
    espejo y cabe en una pantalla: las dos primeras fotos enteras (9:16) a
    los lados, dos piezas al medio, el texto a lo ancho (el título en una
    línea) y dos mitades iguales abajo, sin piezas montadas. La prueba del
    núcleo exige espejo, sin montarse y alto menor a 1,8 veces el ancho.
  Cada composición se escala con el ancho del bloque (la letra también) entre
  sus límites, y pasado el límite sólo se ensancha. La primera foto toma el
  lugar alto, donde una historia se ve entera; los lugares siguen el mismo
  orden de formas en los tres anchos (dos altos, los anchos, el angosto), para
  que una foto caiga en el mismo tipo de lugar y su encuadre sirva en todos.
  Una historia en los lugares altos siempre dice su fecha («21 ago»): ahí se
  ve entera, con sus letras, y un «¡Hoy hasta las 18:30!» de agosto no puede
  leerse como el horario de hoy. Una publicación la dice sólo si es de esta
  semana, como en el resto del collage.
- **Primero lo real: las publicaciones `[Dueño 2026-12-01]`.** «dale
  prioridad a que se vean fotos reales… del taller… gente trabajando…
  bicicletas reales… esas historias… artificiales… está bien que salgan, pero
  no… en la primera capa… siempre darle prioridad a lo más real, a las
  publicaciones», y después, mirando su perfil: «Cant you use those images of
  the reels? Like that blue bicycle». El collage ordena primero las
  publicaciones del perfil (fotos y reels, con su portada), después las
  historias y al final las marcadas «Gráfica» (una promoción o un aviso
  hechos en un programa de diseño), cada grupo de la más nueva a la más
  antigua (`websiteCollageInstagramOrder`). Delante de todas van las marcadas
  «Destacada» (`featured`): la primera toma el lugar principal, el grande del
  centro en el escritorio y el alto de la izquierda en el teléfono («pon la de
  la bici azul al centro»). Con las 11 publicaciones reales de hoy, el
  teléfono y el escritorio muestran casi sólo reels; una historia o una
  gráfica aparece si sobra lugar.
  Las cuatro de hoy (Navidad y Lo Vásquez de noviembre, los avisos de la maza
  Novatec y de las potencias Wake) se marcaron con
  `apply_inicio_instagram_reales_2026_12.sh`. Una pieza que diseñamos para
  Instagram se marca «Gráfica» cuando entra al collage: el sistema no la
  distingue sola de una foto.
- **«Fotos» › «Lo último de Instagram»** (`source: instagram`): las
  historias y publicaciones que el barrido de Meta copia cada 15 minutos
  (`instagram_media_v1`, [mapa](mapa-del-sistema.md)). «Las de este bloque»
  usa las imágenes de la galería, cada una con su «Enlace».
- **Texto, botón y nota** (`subtitle`, `buttonText`, `buttonLink`, `note`):
  el botón vacío abre el Instagram de la tienda (`instagram` de la
  configuración). Encima va el logo de la tienda en un círculo con el acento
  del tema (no en el teléfono), y detrás, curvas de nivel suaves.
- **«De borde a borde (sin márgenes)»** (`fullBleed`) y **«Fotos de
  Instagram»** (`instagramItems`), en el panel de la galería con Collage
  (`gallery_controls.dart`): cada foto en el orden del collage, con su lugar
  («Lugar 1», «No cabe», «Oculta»), «Mostrar», «Destacada: va al lugar
  principal» (`featured`), «Es una gráfica: va después de las fotos reales»
  (`graphic`), «Encuadre» (el punto focal) y «Enlace». Una
  historia lleva al perfil y una publicación a sí misma, salvo que se le dé
  otro enlace.

El inicio lo tiene en el lugar del video (oculto, no borrado) por
`scripts/website/campaigns/apply_inicio_instagram_2026_12.sh` (con `rollback`),
con las 13 historias archivadas del lienzo subidas una vez (la API no entrega
las vencidas). Comprobado en la tienda nueva con los datos reales a 360, 390,
600, 768, 1.024, 1.199, 1.200, 1.440 y 1.920 px: todo cubierto y el texto
siempre dentro de su pieza `[Repo 2026-12-01]`.

**La Galería como cinta (2026-12-02).** El dueño eligió del lienzo la opción
1 en lugar del collage, con dos cambios: las fotos «cubran la altura completa
del bloque» y la fecha «dentro del mismo card».
- **«Diseño» › «Cinta»** (`layout: ribbon`): el texto a la izquierda y las
  fotos pasando lento a su lado, cada una del alto del bloque (9:16: 620 de
  alto en el escritorio, 520 en la tableta), con su fecha abajo a la izquierda
  y el punto del acento si es de esta semana. Las historias llevan además la
  barrita de historia arriba. Las medidas están en `website_ribbon.dart`,
  compartidas por la tienda (`RibbonSectionView`, `ribbonCss`) y el lienzo
  Flutter (`WebsiteRibbonBlockContent`). En una pantalla más ancha que
  1.440, el texto se alinea con el contenido centrado de 1.200.
- **En el teléfono es una sola línea**, el eyebrow en blanco y bold con dos
  botones redondos de ícono (seguir y pausar), y debajo la cinta hasta el
  borde del bloque (68 + 391 de alto). El dueño, con el título, el texto y el
  botón encima de las fotos: «compacta mucho más la parte azul… puedes poner
  simplemente instagram · vina.bike (y un botón tipo icono minimalista para
  seguirnos)». El título queda para los lectores de pantalla.
- **Se mueve con CSS** sobre dos copias de la lista. La copia está oculta al
  lector y al teclado, y la animación avanza exactamente una lista
  (`--rb-n` fotos por su ancho y su separación), así que la vuelta no salta.
  Se detiene al apuntarla, al entrar en ella con el teclado y con «Pausar»,
  que aparece sólo cuando su guion corre. Quien pide menos movimiento la ve
  quieta y la recorre con el dedo. Con menos de 6 fotos no se mueve.
- **Las fotos y su orden son los del collage** (`websiteCollagePhotos`), y
  también «Fotos de Instagram» en el panel (`websiteGalleryIsInstagramWall`).
- El lienzo del editor la dibuja quieta desde su primera foto, y se puede
  arrastrar. La que se mueve es la página del visitante.

**Cada bloque nombra sus estilos con un prefijo propio (2026-12-01).** La
portada carga juntas las hojas de estilo de todos sus bloques
(`homePageCss`). El collage nació con `.cl` y `.cl-btn`, los mismos nombres
de las capas del carrusel y del lienzo (`website_page_css.dart`): cada capa de
las siete diapositivas tomó su `position:relative` y quedó apilada bajo la
primera imagen. En vivo se veía sólo el fondo, de las 08:30 a las 14:44, hasta
que el dueño lo vio («they are missing a lot of shit»). Las pruebas pasaban:
miraban el HTML del collage, no la portada entera. Ahora el collage usa
`.clg-*`, y una prueba de la tienda («the collage styles only its own
classes») exige que ninguna clase suya la defina otro bloque de la portada. Un
bloque nuevo se nombra con un prefijo que no exista (`grep` en
`services/storefront_html/lib`) y suma su comprobación igual.

**Y aísla sus capas (2026-12-01, la tarde).** Las piezas del collage se apilan
con `z-index` de 1 a 21 y el encabezado fijo (`.top`) tiene 10. Sin un
contexto de apilamiento propio, al bajar por la portada en el computador la
bici azul, la fachada del local, la maza roja, el texto y el logo quedaban
encima del encabezado. El dueño lo vio con una captura: «whats fucking wrong
with this?». `container-type` no aísla en Chrome. Ahora `.clg` lleva
`isolation:isolate`, y la prueba «the collage keeps its layers under the sticky
header» lo exige. Venía desde la primera publicación (00138); las capturas
que tomé no lo mostraban porque nunca dejé el collage bajo el encabezado. Se
comprueba bajando hasta que el bloque pase por debajo del encabezado, con
`elementFromPoint` sobre el encabezado.

**Un guion de campaña limpia su carpeta: sin `exec` al final (2026-12-01).**
Los guiones de `scripts/website/campaigns/` leen producción en una carpeta de
`.tmp` que borra su `trap … EXIT`, y terminan validando de nuevo. Con
`exec "$0" validate` el proceso se reemplaza y el `trap` no corre: cada `apply`
dejaba su carpeta con el extracto de producción y el SQL. Había 11 el
2026-12-01, de seis guiones copiados del mismo molde. Ahora terminan con
`"$0" validate`. Un guion nuevo se copia de uno de esos, no del molde viejo.

**Un campo nuevo en una colección se anota en su matriz (2026-12-01).** `test/unit/website_collections_responsive_policies_test.dart` fija la lista exacta de campos de Galería, Testimonios, Google Reviews, Equipo y FAQ, con la política de cada uno y el consumidor que lo lee. Los seis campos del collage la rompieron. Las pruebas de `test/widgets/website_*` pasaban; se vio recién en la suite completa del clon de publicación, con el push ya hecho, y costó un commit más antes de la versión. Al tocar el schema de un bloque se corren también `test/unit/website_*`.

**Lo que se revirtió el mismo día `[Dueño 2026-10-24]`.** También se habían
publicado la portada «Partida», la franja de promesas, las categorías
redondeadas, las reseñas limpias, Servicios, el encabezado de categoría y la
ficha con la foto en un recuadro teñido. Además la portada guardada se cambió
de carrusel a portada partida. El dueño no había pedido cambios de aspecto
(«quedamos en cambios de SEO y otros estándares de UX»). La portada volvió con
`replace_page_blocks` desde la versión «Al guardar · /productos/categoria» de
las 02:06, guardada como «Portada: vuelve la de antes». El código se deshizo
en b9af0495, y en eaea9861 volvió sólo el grid de productos, que el dueño pidió
de vuelta. El carrito y el checkout nuevos siguen en vivo mientras el dueño
los revisa. Desde entonces, un cambio de aspecto que no se pidió se muestra
antes y se publica pieza por pieza `[Dueño]` `[Prod 2026-10-24]`; hoy lo dice
`CLAUDE.md`: lo visible se propone primero en un lienzo de Claude Design.

**Vista HTML (desde el 2026-10-07).** Es el lienzo con que abre el editor en
macOS y en el ERP web desde el 2026-10-07, y en Android desde el 2026-10-08
(medido con el dedo en el emulador); en Windows (su zoom no está medido)
sigue el lienzo Flutter. No hay app de iPhone publicada: en el iPhone el
editor es el ERP web en Safari, medido con el dedo en el simulador el
2026-10-08 `[Repo 2026-10-08]`. Cada equipo recuerda si el operador
la apaga (`WebsiteHtmlCanvasPreference`), y en el carrito, el pago, los pedidos
y la cuenta, que no tienen vista HTML, se ve el lienzo `[Repo 2026-10-07]`. El
botón `<>` de la barra (desde 1540 px;
siempre en «Más acciones › Vista») muestra la página que está en pantalla
—portada, páginas, información, catálogo, servicios, una categoría, una ficha
de producto— tal como la arma el servidor HTML **con lo que todavía no se
guarda** (bloques, tema, encabezado, pie, portadas y plantilla de categoría,
plantilla de ficha), y se redibuja ~350 ms después de cada cambio del panel o
de la página. Es el mismo servidor que atiende las visitas: lo que se ve ahí es
lo que verá el cliente. Un clic elige en el panel el bloque, el encabezado, el
pie o la sección del catálogo o de la ficha que está debajo; el puntero marca
con su nombre lo que va a elegir; un bloque elegido trae la misma barra que en
el lienzo (subir, bajar, ocultar, duplicar, copiar, eliminar) y «Agregar
aquí» en sus bordes de arriba y de abajo, que abre el catálogo de secciones,
y, si su alto se elige, «↕ alto» en la esquina para arrastrarlo (doble clic:
automático); el bloque se mueve arrastrando su nombre en la barra;
un bloque elegido en el panel o recién agregado baja hasta quedar a la vista;
los enlaces no navegan. Con el bloque elegido, otro clic en uno de sus títulos o textos lo
escribe ahí mismo, con una barra de negrita, cursiva, subrayado y tamaño
(⌘B/⌘I/⌘U): ⌘↵ o un clic afuera lo deja (un paso del historial, como en el
lienzo), Esc lo cancela; alineación y color siguen en el panel. Un clic en
uno de sus botones abre bajo él una tarjeta con su texto, destino y estilo,
los mismos campos y la misma escritura del lienzo (`WebsiteButtonFields`,
`WebsiteInlineFieldBinding.beginButton`) `[Repo 2026-10-07]`. En una
campaña de capas (la diapositiva de cámaras), un clic en una capa la elige
en el panel y la página la marca; arrastrándola se mueve y desde su esquina
cambia de tamaño, con la misma escritura del lienzo y el mismo imán: se
pega a los bordes y centros del canvas y de las otras capas con una línea
guía, o a la grilla; Mayús fija el eje o la proporción y Escape la devuelve;
se gira con su manilla (Mayús, de a 15°); las flechas la empujan, Suprimir
la borra y ⌘D la duplica, como en el lienzo `[Repo 2026-10-07]`. Un clic en una foto del bloque (sobre nosotros,
servicios, galería, equipo) abre el selector de imágenes del lienzo
`[Repo 2026-10-07]`. En el
borrador el carrusel no avanza solo, muestra la diapositiva elegida en el
panel y, si se gira con sus flechas, la elige en el panel
`[Repo 2026-10-07]` `[Prod 2026-10-07]`. Una sección que el
HTML aún no dibuja aparece señalada en su lugar. Carrito, pago, pedidos y
cuenta siguen en el lienzo. Sólo la ve quien puede guardar el sitio, y no
cuenta como visita en Analytics `[Repo 2026-10-07]` `[Prod 2026-10-07]`.

**El encabezado transparente tapa la parte de arriba del primer bloque (2026-10-08).** En la portada flota encima del carrusel (en el lienzo, en la vista HTML y en la tienda), y las capas de una campaña se ubican desde el borde del bloque: lo que se ponga en los primeros ~70 px de diseño (68 px de encabezado en teléfono, más en uno de 360 px, donde el diseño de 390 se reduce) queda debajo. Una capa de texto no se achica con el ancho: un diseño de escritorio (1200) reducido a tableta monta sus líneas. La diapositiva de cámaras tenía las dos cosas; se corrigió entera desde el editor el 2026-10-08 (ver abajo) `[Prod 2026-10-08]`.

**Cada dispositivo de una composición tiene su ancho de diseño (2026-10-08).** Las capas de un lienzo o de una diapositiva se ubican en un ancho de diseño y se achican en proporción cuando la pantalla es más angosta, **menos el texto**; en una más ancha se centran. Un documento actualizado («Actualizar configuración», que se puede restaurar) usa las bandas 600/900: Móvil bajo 600, Tablet de 600 a 899 y Escritorio desde 900; uno anterior pasa de teléfono a escritorio en 600, sin tableta. «Ancho de diseño», en «Reglas del lienzo», le da a cada dispositivo el suyo: en Escritorio es el común y en Tablet o Móvil, con el alcance de escritura en ese dispositivo, crea el propio (sin elegir el alcance, Tablet escribe el común). Antes no había control y la tableta heredaba los 1200 del escritorio `[Repo 2026-10-08]`.

Cómo se diseña una banda, aprendido con la diapositiva de cámaras: se mide en el ancho más angosto que la usa, porque ahí las posiciones están más juntas y el texto no cambió. Entre dos textos seguidos el diseño deja al menos (alto del texto + aire) ÷ escala; la primera línea queda bajo el encabezado sólo si su y de diseño × escala pasa los 68 px; y nada se cruza con las flechas del carrusel, que desde 600 px van a los costados (24–70 px del borde, 352–398 px de alto) y bajo 600 abajo, junto a los puntos. Cámaras quedó así `[Prod 2026-10-08]`:

| Banda | Ancho de diseño | Escala | Composición |
|---|---|---|---|
| Móvil (< 600) | 390 | ≤ 1 | apilada: texto desde y 84, productos abajo |
| Tablet (600–899) | 768 | 0,78–1 (centrada desde 768) | dos columnas: texto en x 104 desde y 150; productos en un círculo de 250 desde y 200; título 64 px y segunda línea 26 |
| Escritorio (≥ 900) | 1200 | 0,75–1 | dos columnas: texto en x 100 desde y 104; productos 40 a la izquierda de antes |

Antes, entre 900 y ~1046 px la primera línea quedaba bajo el encabezado, entre 900 y ~1000 las flechas tapaban el botón y el producto 10Ten, y entre 600 y 900 el título se montaba sobre la segunda línea. Comprobado en vivo a 390, 600, 640, 768, 834, 899, 900, 1024, 1200 y 1440 px: ningún texto bajo el encabezado, ningún texto cruzado y nada bajo las flechas.

**Una diapositiva por capas se achica entera, y el carrusel lleva contador (2026-11-27).** La regla de arriba («menos el texto») obligaba a diseñar cada banda por separado. Desde este día un lienzo o una diapositiva puede medir también su texto en unidades del diseño, y con eso bastan dos composiciones: una ancha para escritorio y una angosta que comparten el teléfono y la tableta, cada una con su ancho de diseño. Lo nuevo, cada cosa con su control `[Repo 2026-11-27]`:

- «Reglas del lienzo» › **«El texto acompaña al lienzo»** (`scaleText`, de toda la composición): el tamaño y el espaciado de la letra se achican con ella. Apagado, el texto conserva su tamaño, como antes.
- «Comportamiento del carrusel» › **«El alto acompaña al ancho»** (`scaleHeight`): el bloque mide su alto guardado × ancho de pantalla ÷ ancho de diseño, sin pasarlo. A 1.024 px una composición de 1.440 × 750 queda en 533 de alto, en vez de dejar una franja vacía debajo.
- «Comportamiento del carrusel» › **«Estilo de los indicadores: Contador y barras»** (`indicatorStyle: bars`): «4 / 7» y una barra por diapositiva en lugar de los puntos; con «Flechas» apagado no queda otro control. En una composición ancha va al pie del texto; en una angosta, centrado y con su fondo, a la «Altura del contador en teléfono» (`indicatorBottomCompact`, en unidades del diseño). Cada diapositiva elige en sus «Reglas del lienzo» la tinta del contador sobre ella, clara u oscura y por dispositivo (`navTone`), y si lleva fondo (`navPlate`).
- «Comportamiento del carrusel» › **«Título de la página»** (`accessibleTitle`): el `h1` de la página cuando la primera diapositiva es por capas. No se ve; lo leen Google y los lectores de pantalla. Los títulos de las diapositivas pasan a `h2`: en una de capas, la capa de texto marcada «Es el título de la diapositiva» (`heading`).
- Capa de texto: «Inclinación» (`skew`) y tamaño hasta 240. Capa de botón: «Ícono» (WhatsApp o flecha), «Subrayado» y, en los de aspecto propio, «Tamaño del texto» y «Peso».
- De cada diapositiva se descargan sólo las imágenes de la composición que se ve (antes, las de escritorio y las de teléfono juntas), y la primera imagen de la primera diapositiva va con prioridad.

**El título de una diapositiva es también su nombre en Analytics (2026-11-28).** La capa marcada «Es el título de la diapositiva» (o el campo «Título» de una diapositiva simple) nombra la promoción con que Google Analytics cuenta sus vistas y sus clics; cambiarlo la renombra desde ese día ([medición](medicion.md#las-diapositivas-como-promociones-2026-11-28)).

**Un texto o un botón puede leer su precio del catálogo (2026-11-29).** El dueño preguntó si los precios de la portada salían de la base («no creo que vaya a tener que cambiar eso manualmente»): los de los bloques de datos sí; los nueve de las diapositivas estaban escritos a mano en 18 capas. Desde este día una capa de texto o de botón de un lienzo o de una diapositiva lleva `{precio}` en sus palabras y, en «Contenido» › **«Precio del catálogo»**, los productos o servicios de los que se lee (`priceProductIds`). Con más de uno, «Con varios productos» decide: **«La suma de todos (un pack)»** o **«El más barato (un «desde»)»** (`priceMode`: `sum` o `lowest`). Cada producto elegido lleva su cantidad (− ×N +, `priceQuantities`): la regulación de frenos se cobra por freno, así que el precio por separado de una puesta a punto cuenta dos. Debajo, el panel dice lo que el sitio lee hoy («Hoy se lee $4.000.») o por qué no muestra el texto. Es de la capa, no de un dispositivo `[Repo 2026-11-29]`.

- **Qué precio:** el que paga hoy un visitante, el mismo de la ficha (precio para el sitio si lo tiene, si no el del catálogo), escrito como en los diseños aprobados: `$139.990`, sin espacio (una tarjeta de producto escribe `$ 139.990`).
- **De qué productos:** de lo que el carrito acepta hoy: con stock, un servicio, o agotado con despacho a pedido. Por eso se lee aparte de las tarjetas del bloque (`get_public_products` por id sin filtrar stock, más `get_public_sold_out_offers_v1`): las tarjetas siguen mostrando sólo lo que hay. Las bicicletas de niño y las horquillas RockShox se venden a pedido y con la lectura de las tarjetas su precio no salía; se vio probando con la portada real, no en las pruebas.
- **Cuando no se puede decir:** un pack al que le falta un producto, un «desde» sin ninguno a la venta, o `{precio}` sin producto elegido: **el sitio no muestra esa capa** (nunca imprime `{precio}` ni un precio que no se puede pagar). La vista HTML del editor deja su caja con «Sin precio: no se muestra» y el lienzo deja las palabras como se escribieron, para encontrarla y arreglarla.
- **En Analytics** el título de una diapositiva la nombra sin el precio: la promoción no cambia de nombre cuando cambia el precio.
- **Un producto sin foto no tiene precio en el sitio:** la regla de fotos del catálogo lo deja fuera de lo público, así que una suma que lo incluye esconde la capa entera. Pasó con la cámara más barata (23211, $3.800) en el «por separado» del pack 3 de Lo Vásquez; se sumó la más barata que el sitio sí vende `[Prod 2026-11-29]`.
- **Un botón de estilo texto toma el color de sus palabras de «Fondo» (`bgColor`)**; «Texto» (`fgColor`) sólo pinta uno relleno. Y centra sus palabras en su caja: una caja más ancha las corre a la derecha y una más angosta las corta. Se mide en las fuentes del sitio y se le da su ancho `[Repo 2026-11-29]`.
- **Un enlace a una página sin publicar no se dibuja** (`PublicPagePublication.allowsHref`): la página y los enlaces que llevan a ella se escriben en la misma transacción, y una vista previa de un enlace a una página que aún no existe no lo muestra `[Repo 2026-11-29]`.

**No está en vivo:** falta publicar (servidor de la tienda, web y app) y recién entonces pasar las 18 capas de la portada, en ese orden: con el servidor de hoy una capa con `{precio}` se leería tal cual. Comprobado sin escribir nada: la portada dibujada por el servidor nuevo con sus 18 precios leídos del catálogo sale **idéntica byte a byte** a la de hoy, así que los nueve precios escritos coinciden con el catálogo `[Prod 2026-11-29]`. El guion que hará el cambio y lo devuelve es `scripts/website/campaigns/apply_inicio_precios_catalogo_2026_11.sh` ([estado](estado-y-pendientes.md)).

La portada usa todo esto desde el 2026-11-27: siete diapositivas (Lo Vásquez, bicicletas de niño, Servicios, Maxxis, horquillas RockShox, cassette XS-1270 y accesorios) con 181 capas, en 1.440 × 750 y 390 × 750. Comprobado en vivo a 360, 390, 768, 1.024, 1.280, 1.440 y 1.920 px (alto 692, 750, 750, 533, 667, 750 y 750), tocando una barra y dejando que avance solo `[Prod 2026-11-27]`. El contenido revisado, sus 53 imágenes y el guion que lo aplica o lo devuelve están en `scripts/website/campaigns/inicio_carrusel_2026_11.md`; cómo pasa a capas un marco aprobado en Claude Design, en [marca-y-tema](marca-y-tema.md#del-lienzo-al-sitio-2026-11-27).

**El catálogo del lienzo es el del cliente (2026-10-07).** Editar cargaba su
propio catálogo —también lo no publicado y lo agotado— y lo filtraba y
paginaba en la app: `/productos` listaba 1.615 productos donde la tienda tenía
538 (`product_visibility_stock_policy = available_only`), y «Ver como cliente»
heredaba esa lista al entrar desde Editar. Ahora Editar, «Ver como cliente» y
la tienda piden lo mismo al servidor (`get_public_products`, que aplica la
regla); qué productos muestra el sitio se cambia en «Catálogo». Comprobado en
macOS contra producción: 537 en `/productos` y 425 en Componentes en Editar,
igual que vinabike.cl, y la página 2 también viene del servidor
`[Repo 2026-10-07]` `[Prod 2026-10-07]`.

**Cuándo se muestra: una diapositiva o un bloque con fechas (R-42,
2026-12-09).** «En bici a Lo Vásquez» abrió la portada hasta la mañana del 9,
después de la noche del 7 al 8: el editor no tenía dónde decir hasta cuándo,
y salió recién cuando alguien se acordó ([estado-y-pendientes](estado-y-pendientes.md#hecho)).
Desde este día cada diapositiva (Contenido › Slides, arriba de «Contenido del
slide») y cada bloque («Diseño», primero; el reloj junto al ojo del
encabezado lo abre) tienen **«Cuándo se muestra»**: «Siempre» o «Con fechas»,
con «Desde» y «Hasta», cada una opcional (sin «Desde» se ve desde ya; sin
«Hasta», no termina). Un día elegido sin tocar la hora empieza a las 00:00 o
termina a las 23:59; la hora se escribe al lado. Es la hora de Chile aunque el
equipo esté en otra zona: el Mac del dueño anda en hora del Pacífico. El
calendario se abre en su lugar, bajo su campo, sin ventanas encima. Lo que
está fuera de fecha **no se borra**: queda en el editor para usarlo otra vez
cambiando la fecha `[Repo 2026-12-09]`.

- **Qué guarda:** `schedule: {"from", "until"}` en el `block_data` de un
  bloque o en la diapositiva, instantes UTC (ISO 8601). Un texto sin zona
  escrito a mano («2026-12-24T23:59») se lee en hora de Chile. Sin fechas, la
  clave se va.
- **Qué hace el sitio:** no muestra lo que está fuera de fecha, ni en la
  página ni para Google ni en el sitemap (`WebsitePageComposition`, el mismo
  dueño de la visibilidad por tamaño). Un carrusel sin ninguna diapositiva
  en fecha no se dibuja.
- **Qué muestra el editor:** el bloque velado con «No se ve · terminó mar 8
  dic, 23:59» o «No se ve · desde lun 14 dic, 00:00», en la vista HTML y en el
  lienzo; la diapositiva con la misma marca y un reloj en su pestaña; el
  estado bajo el nombre del bloque («Hasta jue 24 dic, 23:59»); y la lista de
  secciones dice «terminó 8 dic», «desde 14 dic», «hasta 24 dic» o, de un
  carrusel, «1 terminó · 1 programada». «Ver como cliente» muestra lo que el
  sitio muestra ahora.
- **A esa hora, no media hora después:** el servidor de la tienda guarda las
  páginas armadas hasta 30 minutos mientras la base no cambie (`PageCopies`),
  y que pase una fecha no cambia nada en la base. Cada página le dice al
  servidor cuándo cambia por sus fechas (`x-storefront-valid-until`) y su
  copia vence en ese minuto. Ese encabezado nunca sale al visitante: diría la
  fecha de una campaña antes de que empiece `[Repo 2026-12-09]`.

Lo que arma un agente (campañas, banners, diapositivas, secciones) son
operaciones reales del editor: mismos valores por defecto, validaciones, esquema
y guardado que una persona, y el resultado se reabre y se edita en sus controles
sin agentes. Si falta un control, primero se agrega al editor. Es la regla 1 de
[principios](principios.md), con su prueba de ida y vuelta
`[Repo: website-builder-agent-handoff.md]`.

## Edición directa (2026-12-09): medida y propuesta

El dueño, sobre lo construido en octubre: «se mejoró mucho esa vez, pero está
lejísimo de otros editores, nisiquiera puedo cambiar la altura de los bloques
con funcion inline, eso es básico, todas las ediciones inline son básicas,
deberian estar super desarrolladas» `[Dueño 2026-12-09]`.

**Lo medido** en el ERP web publicado, con la sesión del dueño en Chrome y la
vista HTML que dibuja el servidor de vinabike.cl (`release.json`:
`ee8daee6`) `[Prod 2026-12-09]`:

| Dónde | Sobre la página | Sólo en el panel, o roto |
|---|---|---|
| Inicio · Carrusel (alto exacto) | elegir; barra (bajar, ocultar, duplicar, copiar, eliminar); «Agregar aquí» arriba y abajo; «↕ 623 px», una pastilla de 24 px abajo a la izquierda; las capas se eligen, mueven, estiran y giran | el texto de una capa no se escribe en la página: el doble clic no hace nada |
| Inicio · Productos destacados (alto mínimo) | elegir, barra, «↕ 636 px» | arrastrado a 490, la pastilla dice 490 y el bloque sigue en 636; el título no se escribe en la página |
| Inicio · Categorías (alto mínimo) | elegir, barra, «↕ 700 px» | títulos, fotos y orden de las tarjetas |
| Guía · Texto (alto del contenido) | escribir con negrita, cursiva, subrayado y tamaño, ⌘↵ o «Listo» | sin manija de alto; la barra tapa el párrafo de abajo; los dos «Agregar aquí» tapan casi todo el bloque (44 px); la página dice 48 y el panel 16 para el mismo tamaño; sin estilos, enlace, color, alineación ni listas |
| Guía · Indicadores (alto mínimo) | elegir, barra, alto | las cifras |
| Servicios · Portada y Productos · Todos los productos (secciones de catálogo) | elegir: marco y nombre | sin barra, sin alto, sin «Agregar aquí»; el título no se escribe aunque el panel de Servicios diga «También se escriben directo en la página: toca el texto» |

En el código `[Repo]`:
- la manija de alto sale en 21 de los 25 tipos: exacto en portada, carrusel,
  lienzo y video; mínimo en los otros 17. Texto, botón, separador y pie no la
  tienen (`WebsiteBlockCapabilityRegistry`);
- las secciones de catálogo (`catalog:<dueño>:<sección>`) y de la ficha
  (`product-page:<sección>`) no son bloques de la página: `_selectionInfo` no
  les da barra ni alto, y ninguna vista del catálogo marca sus textos
  (`data-edit-text` sólo está en los bloques);
- el relleno (`style.paddingTop`/`paddingBottom`, y
  `responsive.<tamaño>.surfacePadding…`), el espacio después del bloque
  (`spacingAfter`) y el alto (`blockHeight`) ya guardan un valor por tamaño,
  pero sólo el panel los cambia: la etapa 1 no cambia el esquema;
- un bloque de alto mínimo centra su contenido cuando el alto sobra (Marcas a
  1.440: 172 px arriba y 172 abajo del contenido);
- el teclado de la página sirve sólo para las capas del lienzo libre y para el
  formato del texto; no hay menú con clic derecho.

Medidas del inicio a 1.440 px, que usa la propuesta `[Prod 2026-12-09]`:
carrusel 750 y 36 de separación; Productos destacados 650 (relleno 48 y 48);
Categorías 700 (alto mínimo, relleno 48 y 48); Marcas 510 (alto mínimo); cinta
de Instagram 620 y 64 de separación; Reseñas 529 (relleno 64 y 64). En el
teléfono (390), Marcas también mide 510 por su alto mínimo común: 159 px vacíos
arriba y 185 abajo, cuando su contenido pide 262.

Tres defectos del ERP web, en el registro de raíz
(`docs/development/AGENT_ROOT_FIX_PLAN.md`): la letra del sitio no carga dentro
de la vista HTML (R-49), un diálogo del editor encima de la vista no recibe el
puntero ni el teclado (R-50) y cada redibujo vuelve la página arriba (R-51).
Aparte, en Productos el lienzo Flutter y su panel dicen 264 productos y la
vista HTML y vinabike.cl 389 (R-52, sin causa buscada).

**La propuesta** está en el lienzo «Bloques del sitio Viñabike»
(`Eg75Q9vj2oZYWKiyGFDCHU`), página «Edición directa: propuesta (9 dic)»,
sobre el inicio real a 1.440 y 390 px, con cada control al pasar el puntero,
elegido y arrastrando, y la comparación con Wix Studio, Squarespace, Framer,
Webflow, Elementor y Shopify ([fuente](../fuentes/editores-de-sitios.md)). La
página de octubre se llama ahora «Ya construido · editor de octubre». Orden:

1. **Alto y espaciado.** El borde de abajo de los 21 tipos con alto, con la
   cifra en vivo, imanes en el contenido, el diseño y la pantalla, y doble
   clic para el automático; bajo el contenido el borde se detiene y dice
   «Auto», nunca un alto que no se ve. Relleno de arriba y de abajo y
   separación entre bloques arrastrables, de 8 en 8 (⌥ los dos, Mayús de a
   1, doble clic el valor por defecto). Por tamaño según «Escribe en».
   Manijas de 48 con el dedo. Con R-49 a R-51.
2. **Texto, botón y elementos.** Estilos del tema (capacidad nueva del
   editor), enlace con buscador de páginas, categorías y productos, color del
   tema, alineación, listas y pegar sin formato; el botón escrito sobre sí
   mismo y su tarjeta al lado; ruta «Carrusel › Diapositiva 1 › Botón» y Esc
   para subir; los textos de Servicios y del catálogo sobre la página.
3. **Foto y fondo.** Reemplazar, soltar un archivo, encuadre arrastrable,
   zoom, texto alternativo y capa; «Fondo» y «Posición» en la barra del
   bloque (la posición vertical del contenido es un campo nuevo).
4. **Tarjetas, atajos y menú.** Agregar, duplicar, borrar y ordenar tarjetas
   en la página; Supr, ⌘D, ⌘C, ⌘V, ⌥↑/⌥↓, flechas, ↵, Esc, ⌘Z; menú con
   clic derecho.
5. **Ancho y columnas.** Ancho del contenido y división de columnas
   arrastrables: campos nuevos, con su control en el panel y los dos dibujos.

Cada control escribe el mismo campo que el panel: un paso de deshacer, las
versiones y «Ver como cliente» lo ven igual (regla 1 de
[principios](principios.md)). El dueño dio el sí para seguir sin esperarlo:
«tu toma las desiciones en pos de lo mejor para el negocio (viñabike) y
sigue, no esperes a mi aprobacion» `[Dueño 2026-12-10, por la sesión principal]`.

### Etapa 1 construida (2026-12-10): alto y espaciado sobre la página

En la rama `claude/modest-cori-ab3a1c`; llega a vinabike.cl con el despliegue
de la tienda y al editor con la app que lo incluya (1.0.94) `[Repo 2026-12-10]`.
Con un bloque elegido en la vista HTML:

- **Alto**, en su borde de abajo. En reposo dice cuánto mide: «Auto · 650»,
  «750 px», o «Auto · 700 · mínimo 590» cuando el contenido pasa un mínimo
  guardado (Categorías del inicio, hoy). Al arrastrar va de 10 en 10 y se
  pega a 8 px de sus imanes —Contenido, Pantalla (la ventana bajo el
  encabezado), Foto (la foto entera) y, en carrusel y lienzo, Diseño—; Mayús
  los suelta. Un bloque de alto mínimo dice «+N sobre el contenido» y bajo su
  contenido se detiene en «Auto» (si tenía un mínimo guardado, lo borra); uno
  exacto dice «exacto · era N». Esc lo deja como estaba y el doble clic lo
  vuelve automático.
- **Relleno de arriba y de abajo**, en franjas rayadas dentro del bloque: de
  8 en 8 (Mayús de a 1, ⌥ los dos lados juntos), de 0 a 240; el doble clic
  vuelve al de por defecto, o al común si se estaba escribiendo sólo para
  un tamaño. El panel subió su tope de 64 a 240 y, cuando los lados no son
  un mismo valor de la lista, dice «Arriba 96 · Abajo 48 px».
- **Separación** con el bloque de abajo (no en el último), en la franja bajo
  el borde: de 4 en 4, de 0 a 200; el doble clic vuelve a la del tema.
- «+» en cada costura en vez de «Agregar aquí».
- Una sola cifra a la vista: la del alto en reposo, la de una franja al pasar
  el puntero o mientras se toma; la barra del bloque se aparta mientras se
  arrastra. Con el dedo, objetivos de 48 px.
- Cada arrastre se escribe una vez, al soltar, por la misma transacción que
  el panel (`WebsiteInlineFieldBinding`): un paso de deshacer, en «Común» o
  en el tamaño que diga «Escribe en», que la cifra nombra («Sólo teléfono»).

**Lo que se ve al arrastrar es lo que queda** (dueño, 2026-12-10: «todo lo
que sea inline, los cambios igual deben verse inline en el momento, al igual
que wix o cualquier otro editor»). Se midió con una página de prueba de un
bloque por tipo (27) y el inicio real, a 1.440, 1.247 (el ancho del editor en
el Mac del dueño) y 390 px: cada arrastre en vivo contra el dibujo del
servidor con el valor escrito, elemento por elemento. Quedó igual en los 20
tipos con alto (también desde «Auto»), en los 22 con relleno y en la
separación de todos `[Repo 2026-12-10]`. Lo que lo impedía, y su arreglo:

- el carrusel que se achica bajo su ancho de diseño (`.car-fit`, el del
  inicio) se arrastraba en píxeles de pantalla y se guardaba ese número: a
  1.247 px, arrastrado a 736 quedaba en 637. Ahora va en los píxeles de su
  diseño (`--chh`), la cifra que dice el panel;
- un bloque que pasa de «Auto» a un alto cambia su forma en el servidor
  (`minh`; la portada y el carrusel pierden `auto`, el video y el llamado a
  la acción toman `fixed`): el borrador lo dice con `sizeHints` y la página lo
  aplica al instante;
- el doble clic muestra su resultado en el momento, sin esperar el redibujo;
- el alto mínimo tenía tope 800 (900 en productos), bajo el contenido de la
  grilla de productos, la galería o los testimonios: su borde no movía nada.
  Ahora 3.000 (1.600 portada, carrusel y lienzo);
- las secciones (servicios, testimonios, galería, preguntas, planes, equipo,
  cifras, socios) tomaban los cuatro lados apenas se definía uno, desde una
  tabla que decía 56–64 px donde el sitio dibuja 112, 88 o 64 según el ancho:
  tocar el relleno de arriba encogía el de abajo. Ahora cada lado definido va
  sobre el diseño, en el servidor y en el lienzo Flutter, y la tabla dice el
  diseño. Ningún bloque publicado tenía relleno: el sitio no cambia;
- la cinta de Instagram, el collage y la ruta no leen el relleno: ni la
  página ni el panel lo ofrecen ahí;
- en un bloque de 1 px (separador) las franjas se tapaban; van por fuera.

Y los tres arreglos del ERP web: la letra del sitio carga en la vista HTML
(R-49: con la tienda publicada, el título del carrusel se desarma en el
editor web), «Ir a página» y los demás diálogos reciben el puntero y el
teclado (R-50) y un redibujo deja la página donde estaba (R-51).

**Cómo se probó** `[Repo 2026-12-10]`: pruebas de la escritura en
`test/unit/website_html_draft_edit_test.dart`, del guion en
`services/storefront_html/test/storefront_handler_test.dart`, y la página real
del inicio dibujada por el servidor de la rama con lecturas públicas de
producción, dentro de un marco `data:` como el del ERP web y con un anfitrión
que hace de editor: arrastres de alto, imanes, «Auto», relleno, ⌥, separación,
Esc y doble clic, a 1.440 px y a 390 con el dedo. R-50 se probó en el ERP web
local. La ida y vuelta entera con el editor y datos reales espera la app de
prueba: la base local no tiene las funciones de la tienda.

### Etapa 2 construida (2026-12-10): texto, botón y elementos sobre la página

En la misma rama, sobre la etapa 1; llega a vinabike.cl con el despliegue de
la tienda y al editor con la app que la incluya `[Repo 2026-12-10]`. Con el
bloque elegido, un clic en uno de sus textos o botones lo escribe ahí:

- **La barra del texto**: Estilo, negrita, cursiva, subrayado, Enlace, Color,
  Alineación, «Listo» y ✕.
  - **Estilos del tema** (capacidad nueva, `formatting.textStyle`): Título 1,
    2 y 3, Antetítulo, Párrafo y Nota, cada uno con su cifra. Salen de los
    tamaños de títulos y de texto del tema —Título 1 es 4/3 del de títulos,
    Título 2 el de títulos, Título 3 3/4; Antetítulo 13/16 del de texto (12
    en el teléfono) y Nota 7/8—, con su línea, peso y mayúsculas, y bajan con
    la pantalla: ×0,875 en tableta y ×0,75 en teléfono (`--ts-*`). Elegir uno
    borra el tamaño, la línea, el espaciado, el peso y la letra propios del
    texto; «Del bloque» vuelve a lo que da el bloque.
  - **Color del tema** (capacidad nueva, `formatting.colorRole`): Texto,
    Marca, Acento, Suave y Blanco, que siguen al tema si cambia; borra el
    color propio, y «Otro color» queda en el panel. Va en una clave aparte
    porque las apps anteriores leen `textColor` como número.
  - **Enlace** dentro del texto, elegido en el buscador del editor (páginas,
    categorías, productos o una dirección). Su menú dice a dónde va con su
    nombre («Página: Servicios») y ofrece cambiarlo o quitarlo. Se guarda en
    `formatting.linkUrl`; la tienda lo dibuja con el aspecto del texto
    (`<a class="ft-a">`, subrayado al pasar el puntero) y sólo acepta `/`,
    `#`, `http(s)://`, `mailto:` y `tel:`.
  - **Alineación**: izquierda, centro y derecha.
  - El panel ofrece los mismos estilos y colores en su barra de formato.
- **El botón se escribe sobre sí mismo**, con una tarjeta al lado: Destino
  (el buscador del editor), Estilo (Relleno, Contorno o Texto: los que ese
  botón dibuja distintos) y **Tamaño S, M, L** (capacidad nueva:
  `actionSize`, `size` del bloque Botón, `secondarySize` del segundo botón
  del llamado a la acción y `actions[].size`). Sirve en portada,
  diapositivas, llamado a la acción (sus dos botones), Botón, video y «Ver
  todos» de Productos. Un paso de deshacer, por la transacción del panel.
- **La ruta** de lo que se escribe, arriba a la derecha: «Carrusel ›
  Diapositiva 1 › Botón», como la nombra el panel. Esc termina el texto o
  el botón y deja elegido el bloque.
- En Productos, el título y el subtítulo llevan formato y «Ver todos» se
  escribe sobre la página.
- **Pegar** entra como palabras, sin el formato de donde se copió, y en un
  botón en una sola línea.
- **En el teléfono**, la barra del texto y la del bloque van a lo largo del
  borde de abajo. La del texto se desliza de lado con «Listo» y ✕ siempre a
  la vista y abre sus menús hacia arriba; los objetivos miden 48 px con el
  dedo. Dentro del bloque, la barra del bloque tapaba entero un bloque bajo
  (un Texto de 36 px) y el dedo no alcanzaba sus palabras.

**Lo que se ve al escribir es lo que queda** `[Repo 2026-12-10]`. La página
aplica el formato con la regla del servidor (`vbFmt`: `textFormattingCss`
pasado a JavaScript, con sus tablas generadas de los mismos enums y una
prueba que compara los dos en node), y cada texto lleva en el borrador cómo
se dibuja (`data-vb-fmt`). Se midió en el inicio real, con un anfitrión que
hace de editor, a 1.440, 1.247 y 390 px: cinco textos (portada, preguntas,
texto, productos y carrusel) con estilo, color, alineación, negrita, cursiva
y subrayado, seis botones (portada, los dos del llamado a la acción, Botón,
«Ver todos» y diapositiva) con palabras, estilo y tamaño, y un enlace.
Tamaño, línea, peso, letra, espaciado, mayúsculas, color, fondo, borde,
radio, relleno, ancho y alto quedaron iguales en vivo y en el dibujo del
servidor con lo escrito. Lo que lo impedía:

- las mayúsculas de la portada, el carrusel, las marcas y las reseñas se
  hacían sobre el texto (en Dart): al escribir se veían minúsculas. Ahora son
  estilo (CSS);
- y por eso lo escrito se lee sin ellas (`wordsOf`): `innerText` aplica las
  mayúsculas del estilo, y un botón escrito «Reserva hoy» se habría guardado
  «RESERVA HOY» (lo mismo un título con formato nuevo). Se encontró en el
  anfitrión, antes de publicar.

**Con una app o una tienda anterior**: el editor dice qué sabe hacer
(`info.can = {styles, buttons}`). A un editor anterior la página le ofrece
sólo negrita, cursiva y subrayado, y para un botón la tarjeta de Flutter; se
publique primero la tienda o la app, ninguna edición se pierde `[Repo]`.

**Falta de la etapa 2** `[Repo 2026-12-10]`: las **listas** (en un texto de
una pieza la página no puede dibujar una viñeta por línea mientras se
escribe; necesita escribir cada línea como elemento, y lo que se ve al
escribir tiene que ser lo que queda) y **los textos de las secciones de
Servicios y del catálogo** sobre la página (no son bloques: su dueño es la
configuración del catálogo). Quedan para después de la etapa 5
(`estado-y-pendientes.md`).

### Etapa 3 construida (2026-12-10): la foto sobre la página

En la misma rama, sobre la etapa 2 `[Repo 2026-12-10]`. Todas las fotos que
un bloque guarda como suyas se trabajan donde se ven: Nosotros, Servicios,
galería, equipo y, desde esta etapa, **la portada, las diapositivas del
carrusel, el fondo del llamado a la acción, la banda de socios, la foto del
video y las tarjetas de Categorías hechas a mano**
(`WebsiteImageFields`; el logo de una marca y el mapa de la ruta no son una
foto guardada y quedan en el panel). Un clic en la foto del bloque elegido
—en un fondo, donde no hay texto, botón ni capa: sus palabras ganan el
clic— abre su barra:

- **Reemplazar**: el selector de fotos del editor.
- **Encuadre**: la foto se arrastra y sigue al puntero, con la cifra a la
  vista («Encuadre 50 · 60»); al soltar se escribe una vez, para el tamaño
  que se está editando (el mismo `focalPointX`/`focalPointY` del panel).
  Sólo en fotos con encuadre en su esquema; un retrato del equipo no lo
  ofrece.
- **Texto alt.**: una tarjeta con la descripción de la foto (Enter guarda,
  Esc deja como estaba).
- **Listo** cierra; Esc sale del encuadre y luego de la foto.
- **Soltar un archivo** de foto sobre una foto del bloque elegido la
  reemplaza: se ve al instante, el editor la sube y la prepara como su
  propio selector (`WebsiteMediaService.uploadImage`, hasta 15 MB) y, si no
  se pudo, vuelve la de antes con «Sin subir». En cualquier otro lugar la
  página no toma archivos.
- En el teléfono la barra va al borde de abajo y la ruta («Imagen de
  fondo») sobre ella, no sobre las palabras del bloque.

**Lo que se ve al encuadrar es lo que queda** `[Repo 2026-12-10]`: la
página mueve `object-position`, que es lo que el servidor escribe con el
encuadre guardado, al milésimo que guarda el editor. Medido en portada,
diapositiva y llamado a la acción a 1.440, 1.247 y 390 px contra el dibujo
del servidor con el valor escrito: igual. Reemplazar, describir y soltar un
archivo se probaron en el anfitrión.

Cada paso es uno del historial, por la transacción del panel
(`WebsiteInlineFieldBinding.photo`, `commitImageFocal`, `commitImageAlt`,
`beginImage`). Un editor anterior no dice `can.photos`: la página abre su
selector con el clic, como antes.

**Falta de la etapa 3** `[Repo 2026-12-10]`: **Capa** (la oscuridad sobre la
foto: cada familia la dibuja con su fórmula y en vivo hay que repetirla) y
**Zoom** (no hay campo; nace en el editor con su control en el panel y en
los dos dibujos). «Fondo» y «Posición» de la barra del bloque pasan a la
etapa 4, con los menús de esa barra.

### Etapa 4 (2026-12-10): teclas y clic derecho

En la misma rama, sobre la etapa 3 `[Repo 2026-12-10]`. El bloque elegido
responde a las teclas de un editor de escritorio, en la página (el ERP web)
y en el editor donde éste tiene el teclado (la app del Mac):

| Tecla | Qué hace |
|---|---|
| Supr / ⌫ | Eliminar (el editor pregunta primero) |
| ⌘D | Duplicar |
| ⌘C | Copiar para otra página (salvo que haya palabras elegidas: ésas las copia el navegador) |
| ⌘V | Pegar la sección copiada después del bloque |
| ⌥↑ / ⌥↓ | Subir / bajar |
| ↑ / ↓ | Elegir el de arriba / el de abajo |
| Esc | Soltar el bloque |
| ⌘Z / ⇧⌘Z | Deshacer / rehacer |

Ctrl y Alt fuera del Mac. Mientras se escribe un texto, un botón, una foto
o se arrastra algo, las teclas son de eso; con una capa del lienzo
elegida, Supr, ⌘D y las flechas siguen siendo de la capa.

**El clic derecho** sobre un bloque lo elige y abre sus acciones donde está
el puntero, cada una con su tecla: Subir, Bajar, Duplicar, Copiar para otra
página, Pegar la copiada, Ocultar o Mostrar, Agregar arriba, Agregar abajo
y Eliminar. El menú nombra su bloque: una fila apretada antes de que el
editor lo haya elegido no hace nada. Las acciones que no preguntan nada
están en `websiteHtmlDraftAct` (con su prueba); copiar, eliminar y agregar
siguen siendo las de la barra.

**Las tarjetas** `[Repo 2026-12-10]`: dentro del bloque elegido, cada
elemento de una lista —una pregunta, una característica, una cifra, un
servicio, un plan, un testimonio, una foto de la galería, una persona del
equipo, una tarjeta de categoría hecha a mano— muestra al pasar el puntero
(o al tocarla) su barra sobre el borde de arriba: su nombre, que se arrastra
para moverla, las flechas que la mueven un lugar (← → en una fila, ↑ ↓ en una
columna), Duplicar y Eliminar; y un «+» en el borde que agrega una nueva
justo después, con lo que la lista trae por defecto. Arrastrada, una copia
de la tarjeta sigue al puntero, su lugar queda atenuado, una línea dice
dónde cae y una etiqueta en qué lugar queda («Frenos → 5.º»); al soltar se
escribe una sola vez. Cada acción es un paso del historial con los mismos
comandos de la lista del panel (`commitRepeaterMutation`), con sus límites
(las salidas de una ruta van de 1 a 4) y su deshacer; lo que el editor
rechaza vuelve a su lugar con «Sin cambios».

La grilla de categorías dibuja primero las grandes y después las medianas,
sea cual sea su orden guardado, y en pantalla ancha muestra 2 y 4. Por eso
una tarjeta se mueve sólo entre las de su tamaño (`data-item-group`),
Duplicar se apaga cuando ese tamaño está lleno («En pantalla ancha caben
4»: la copia sólo se vería en el teléfono) y el «+» va sólo en las medianas,
porque una nueva nace mediana. El tamaño, guardado sin control que lo
editara, quedó en el panel («Tamaño»: Grande o Mediana). En el teléfono,
donde se ven todas, Duplicar y el «+» se ofrecen siempre.

**Fondo y Posición** `[Repo 2026-12-10]`: la barra del bloque elegido suma
dos menús de campos que el panel ya tiene, como en el lienzo aprobado.

- **Fondo.** En las secciones (preguntas, cifras, servicios, planes,
  testimonios, galería, equipo) ofrece sus tres tonos —Claro, Gris y
  Oscuro— pintados con el color que tienen en el tema del sitio (`tone`). En
  la portada, el carrusel (la diapositiva que se ve), el llamado a la acción
  y el video, «Foto» abre la foto de fondo como en la etapa 3, y «Capa»
  oscurece la foto mientras se arrastra, con la misma fórmula con que la
  dibuja el servidor (`data-vb-veil`). Se escribe una vez al soltar
  (`overlayOpacity` al paso de su control, y enciende `showOverlay`).
- **Posición.** En la portada, una grilla de 3×3 escribe en un paso
  `alignment` y el campo nuevo `verticalAlignment` (Arriba, Centro, Abajo;
  también en el panel). Arriba o abajo, las palabras guardan 64, 56 o 40 px
  (escritorio, tablet, teléfono) de la tabla de rellenos por defecto, bajo un
  relleno puesto. Arriba y bajo el encabezado que flota sobre el primer
  bloque del inicio, suman además su alto (`--top-h` en la tienda,
  `WebsiteBlockHeaderInset` en Flutter).

Falta del lienzo: los colores del tema como fondo de los bloques comunes
(texto, características, categorías…). Un fondo oscuro ahí pide que las
palabras cambien de tinta en los dos dibujos; hoy el panel les da su color
libre. También falta «Posición» en otros bloques con alto propio.

**Cómo se probó** `[Repo 2026-12-10]`: el borrador, el guion y lo que no ve
un visitante en `services/storefront_html/test/storefront_handler_test.dart`;
Dart contra JavaScript en `services/storefront_html/test/text_formatting_parity_test.dart`
(corre en el «ERP Integrity Gate», que instala Node antes de `dart test`; en
CI no se salta: sin Node falla);
la escritura en `test/unit/website_html_draft_edit_test.dart` y
`test/widgets/website_text_formatting_transaction_test.dart`; y el inicio
real, dibujado por el servidor de la rama, en el anfitrión de
`services/storefront_html/tool/draft_harness/`.

### Etapa 5 (2026-12-10): el ancho de un texto

En la misma rama, sobre la etapa 4 `[Repo 2026-12-10]`, como en el lienzo
«Etapa 5 · ancho del texto». El Texto elegido marca sus dos lados y lleva
una manija a media altura en cada uno. Se arrastran las dos a la vez y el
texto sigue centrado: es su «Ancho máximo», el mismo campo del panel
(`maxWidth`).

- De 10 en 10 entre 200 y 1.200, con imanes en 640, 800 (el de siempre) y
  1.000 a 12 px; Mayús los apaga.
- Esc lo deja como estaba. Doble clic vuelve a 800 o, con «Sólo tablet», a
  lo que tienen todos los tamaños.
- Mientras se arrastra, el texto se angosta con `min(Wpx,100%)`, lo mismo
  que dibuja el servidor. Los lados de antes quedan punteados con su valor
  («800 · por defecto») y la cifra dice «640 px · era 800 · Común».
- Más ancho que su columna, el texto se ve del ancho de la columna y la
  cifra lo dice («Ancho · 800 · se ve 720» en una tablet de 768).
- Bajo 600 px no hay manijas: el texto ya ocupa todo.
- Se escribe una vez al soltar, un paso del historial, por la transacción
  del panel (`WebsiteInlineFieldBinding.beginWidth`, `commitWidth`,
  `resetWidth`).

Con el mouse, una franja arriba a la derecha dice las teclas del arrastre;
sale también con el alto, los rellenos y la separación.

**Lo que se ve es lo que queda** `[Repo 2026-12-10]`: a 1.440 px, un
párrafo de la guía de la cadena arrastrado a 640 quedó en vivo entre 400 y
1.040 px, con 144 de alto. El servidor lo dibuja igual con `maxWidth` 640.

**Medido** `[Prod 2026-12-10]`: los 27 Textos del sitio guardan
`maxWidth` 800, como número, sin ancho propio por tamaño. Ninguno de los
cuatro «Sobre nosotros» tiene foto, y sin foto es una sola columna: sus
columnas no se construyeron. El ancho de las secciones (preguntas,
características…) lo fija su diseño. Los dos se agregan cuando un bloque lo
pida.

### La app de verdad (2026-12-10): lo que faltaba de las cinco etapas

El dueño probó las cinco etapas en su Mac esa tarde y las rechazó: «lo único
que hace esa weá de adaptar la altura es ponerle más franja», «porque mierda
hay tantas cosas fijas», «todos los cambios tienen como un delay y hacen
refresh y flickers» `[Dueño 2026-12-10]`. De ahí salió la regla 2 de
[principios](principios.md) y esta pasada, probada en la app contra la página
real. Publicada en la 1.0.95 (2026-12-11, [estado](estado-y-pendientes.md#hecho)).

**Estirar estira lo de adentro.** El alto de un bloque agranda sus palabras
con él (`WebsiteBlockContentScale`: carrusel, portada, galería…); el margen
es otra manija. Cada medida del diseño es un campo que se arrastra en la
página y se escribe en el panel: columnas, altos de foto, espacios entre
tarjetas (`WebsiteBlockMeasure`, con su tabla por tipo en
`website_block_measures.dart`) y, para todo el sitio, el encabezado y el pie
(`websiteSiteMeasures`). Un botón tiene su tamaño, su ancho y su redondez
(`website_button_look.dart`).

**Lo mismo se edita igual en todas partes.** Todo texto, botón, foto y forma
tiene el mismo recuadro, las mismas manijas y la misma barra, en cualquier
bloque. Un toque lo elige junto con su bloque, aunque el bloque no estuviera
elegido (R-61 del plan de raíz); la foto de fondo no, porque ésa es el bloque.
Un bloque de menos de 64 px lleva su barra por fuera.

**Nada se recarga.** Cada cambio pide el borrador y lo cambia sobre la página
abierta (`vbDraftPatch`, `editor_draft_patch.dart`): no hay cuadro blanco, ni
salto del scroll, ni carrusel que parta de nuevo.

**«Ver como cliente»** es la página sin nada del editor: ni marcas, ni lo
oculto, ni lo fuera de fecha (`editor_preview_view.dart`).

**«Agregar»** ordena los bloques por lo que hacen (Portadas, Contenido, Texto
y botones, Fotos y videos, Clientes y equipo, Contacto y venta, Todo el sitio)
y se arrastran a la página: la página dice dónde cae (`vbDraftDrop`) y dibuja
la línea de la costura, o el lugar dentro de la diapositiva si lo que se
arrastra es un texto, un botón o una foto. No en el ERP web.

**«Enlace»** es una sola ventana (`website_link_picker.dart`) con una lista
para cada cosa a la que puede llevar un enlace: página, producto, categoría,
búsqueda, sección de esta página y dirección (web, teléfono o correo). Se
toca y queda. Reemplaza tres desplegables seguidos («Tipo de enlace»,
«Destino», «Seleccionar destino») y tres ventanas con tres aspectos. Una
sección se enlaza por su nombre: cada bloque lleva su marca
(`WebsiteSectionAnchor`, `#s-` y el comienzo de su id) y la página baja hasta
ella sin saltar. Lo que el cliente todavía no puede ver (un borrador, una
categoría oculta) se avisa y se deja enlazar.

**Elegir productos** es una sola lista (`website_product_picker.dart`) que
busca en el servidor (`WebsiteEditorCatalog`), sin importar tildes; antes
cada control bajaba el catálogo entero (R-59 del plan de raíz).

**Lo que se mueve se ve en el momento.** Un deslizador o un color se escribe
mientras se mueve, cada 60 ms, y todo el arrastre es un solo «Deshacer»; con
Esc queda como estaba. La página muestra los números y las letras del bloque
elegido sin esperar el dibujo del servidor (`showNumbers` y `applyLive` de
`editor_draft_view.dart`), y los vuelve a poner sobre un dibujo que ya venía
con el valor anterior. Antes el panel escribía sólo al soltar y la página
tardaba lo que tardaba el servidor.

**La letra, también en el panel.** «Aa» junto a cada texto abre estilo,
negrita, cursiva, subrayado, alineación, tamaño, color y espacios
(`letters_controls.dart`). Cada número es el que la página dibuja
(`vbDraftLetters`): el control anterior decía «16» en un título de 36. Un color
del sitio queda enlazado al tema. Se ofrece sólo lo que se nota en ese texto
(`roomOf`): sin lugar para correrse no hay alineación, y la negrita de un
título que ya es negro lo aclara. Alinear no movía nada en los textos de
portada, carrusel, «Sobre nosotros», características, marcas, video, reseñas ni
en los encabezados de sección, porque su recuadro es tan angosto como sus
palabras: ahora toman el ancho de su columna al alinearlos, y la barra tiene
«Izquierda» `[Repo 2026-12-10]`.

**El fondo propio de cada bloque.** «Color de fondo» no movía nada en la
galería, el llamado a la acción, la cinta ni el collage, porque la familia
pintaba encima. Ahora el fondo que pone la persona manda
(`website_block_ground.dart`) y las letras toman la tinta que se lee sobre él;
donde una foto, un video o las diapositivas tapan todo, la opción no está.

**Las páginas que no son de bloques, también.** Servicios, las categorías y
la ficha de producto se editan tocándolas, como un bloque: sus textos con su
letra, sus altos, márgenes y columnas con manijas, y el botón de Servicios
(`website_part_editing.dart`). Hasta ese día la vista HTML no dejaba escribir
nada en ellas, aunque el panel decía que sí, y a una categoría o a una ficha
no se llegaba: «Ir a página» sólo listaba las páginas propias. La letra y las
medidas de una categoría son las de todas, salvo la que tiene diseño propio.
Son claves nuevas del registro de presentaciones: un ERP anterior las borra
al guardar cualquier página de catálogo, así que se usan con la versión ya
publicada en los dos Mac `[Repo 2026-12-10]`.

**Todo lo que se lee en la tienda se escribe tocándolo.** El mismo día se
encontró lo que seguía fijo: `/contacto`, las cinco páginas de información,
los títulos de página y los textos del encabezado y el pie `[Repo
2026-12-10]`.

- **`/contacto` es una página de bloques** con el bloque «Contacto», que
  además ganó el nombre de cada campo y de cada dato (vacío: no se dibuja),
  y el ancho del formulario, el espacio entre columnas y el ancho del
  contenido con manijas. Sin la página publicada responde 404, como antes. La
  migración `20261211073012_contact_page_as_blocks` pone el bloque en la
  página y va junto con la publicación.
- **Las cinco de información** se dibujan con la tabla de bloques de
  cualquier página: se acabó la versión de texto propia
  (`policy_page_view.dart`) que ignoraba su diseño.
- **El título de una página** (`website_page_heading.dart`,
  `PageHeadingView`): categorías, guías, contacto e información comparten una
  sola pieza, con sus textos, su letra y sus medidas. Se elige como un bloque
  y su panel es `page_heading_controls.dart`.
- **El encabezado y el pie** (`website_site_texts.dart`): la franja, cada
  entrada del menú, el botón de la cuenta, los títulos y enlaces del pie, el
  contacto y la última línea. Un texto se nombra `rol@menu#<id>` o
  `rol@site#<clave>`; la letra es de todos los de su rol (`header_letters`,
  `footer_letters`). El nombre de una entrada del menú queda en el borrador
  (`menu_labels`) y se guarda por su id, sin tocar a dónde lleva.

**Borrar no pregunta, y guardar no saca del editor.** Una sección se borra de
inmediato y un aviso ofrece «Deshacer»; «Guardar» deja seguir editando; salir
con cambios ofrece guardarlos ahí mismo. Se pregunta sólo lo que no tiene
vuelta (descartar todo, volver a una versión).

**El aspecto** tiene un dueño: `website_editor_look.dart` (letra, campos,
filas, opciones) y las piezas del panel en `shared_field_widgets.dart`. Los
temas del editor son siempre los del editor (`WebsiteEditorInspectorTheme`),
no los de la tienda ni los del ERP.

**Lo que no llega a todas partes** `[Repo 2026-12-10]`: en Windows y en el
iPhone el editor usa el lienzo Flutter, que no dibuja los tamaños del
encabezado y el pie ni agranda las palabras de la portada con su alto; y en
el ERP web no se arrastra desde «Agregar». Lo que se guarda es lo mismo.

## Guardar

- Un solo **«Guardar»** global (`WebsiteSaveCoordinator`) persiste todo; ningún
  panel tiene un segundo botón de guardar. Los bloques de una página se
  reemplazan de forma atómica (`replace_page_blocks`) `[Repo]`.
- Cada «Guardar» que escribió algo deja una **versión automática** en
  `website_backups` (bloques, ajustes, páginas y menús de todo el sitio); la
  base conserva las últimas 30 automáticas (migraciones `20261006200000` y
  `20261006210000`). Volver a una versión devuelve también los menús; una
  versión de antes del 2026-10-06 no los trae y los deja como están. Si la
  versión falla, el guardado igual quedó `[Repo, Prod 2026-10-06]`.
- Borrador local durable: `WebsiteEditorDraftController` y `WebsiteEditorDraftStore`
  recuperan lo no guardado si se cierra la pestaña.
- `Configuración` guarda con **una** llamada (`saveSettings`); un bucle de una
  escritura por campo deja el sitio a medias si falla al medio
  `[Repo: canonical-ui-surfaces.md]`.
- Guardar **no publica** el HTML que ve Google ([publicacion-y-despliegue](publicacion-y-despliegue.md)).

## En el teléfono

El lienzo sigue montado; el bloque elegido recibe un dock contextual medido y
los controles profundos abren una hoja (máximo 60 % del alto con teclado). Edit →
Vista previa → Edit conserva la selección y el scroll. Cualquier cambio de esa
geometría pasa la prueba real de iOS
`integration_test/website_phone_authoring_ios_smoke_test.dart` `[Repo]`.

La vista HTML responde al dedo desde el 2026-10-07 (eventos de puntero en el
guion del borrador): la capa elegida y las manillas toman el dedo, el resto
de la página se desplaza. Es la que abre el ERP en la web, también en el
navegador de un teléfono, y la app de Android desde el 2026-10-08: ahí se
escribe con «Listo» o ✕ en la barra del texto, el texto queda bajo el
encabezado al abrirse el teclado y un bloque oculto sigue a la vista con
«Oculto». En el iPhone el editor es el ERP web en Safari, con la misma vista
HTML `[Repo 2026-10-08]`.

## Guías del taller (2026-10-09)

Una guía es una página más del editor: se crea en `Estructura > Páginas` con
la plantilla «Guía» y se arma con los bloques de siempre (texto, cifras,
características, productos, preguntas, llamado). El servidor le pone encima la
ruta de migas, el título, la descripción de Google como bajada, la fecha
(«Publicada el…», o «Actualizada el…» si cambió otro día; sale de
`created_at`/`updated_at`, porque el editor no escribe `published_at`) y los
minutos de lectura (200 palabras por minuto, contadas en los bloques que se
ven), y debajo «Sigue leyendo» con otras tres: primero las que esta enlaza o
la enlazan, después las más nuevas (`websiteGuidesToReadNext`, 2026-12-31;
antes eran sólo las más nuevas, y en diciembre todas ofrecían la romería).
El índice `/guias` toma el
título y la descripción de la página `guias` y, después de la lista, sus
bloques. Las cinco primeras (mantención, frenos, cadena, pinchazos y ruedas)
se crearon el 2026-10-09 con las operaciones del editor (alta de la página,
`replace_page_blocks` con los bloques normalizados como al guardar, y una
versión guardada), con las cifras de los 472 trabajos entregados desde el
2025-10-27, cuando el taller empezó a registrarlos en el ERP
`[Prod 2026-10-09]`. Esas cifras se escribieron a mano en los bloques: si se
quieren al día, se vuelven a medir y se editan.

**Cómo dibuja una guía los bloques (2026-11-17, en vivo desde ese día).**
El dueño rechazó las guías publicadas por verse hechas por IA y pidió de borde
a borde, sin cajas flotando y con los recuadros alineados entre sí. La causa
medida: en la guía de mantención, a 1440 px, los bloques empezaban en **siete
bordes izquierdos** distintos (logo 24, título y texto 320, cifras y preguntas
152, tarjetas 170, precios y llamado 120, «Sigue leyendo» 160, pie 96), porque
cada familia de bloques trae su propio ancho máximo (800, 1100, 1136, 1200)
`[Repo 2026-11-17]`. La plantilla «Guía» pone ahora todo en una columna de 800,
la de los bloques de texto, y en el teléfono todo parte en 24:
- el índice y «Sigue leyendo» son filas con líneas de lado a lado, el título
  sobre la descripción; sin tarjeta destacada ni minutos repetidos en cada una,
  y sin la etiqueta sobre el título de la guía;
- una guía con **«Foto de la página»** la muestra en su fila: una celda gris que
  cierra la columna a la derecha y va de línea a línea (en el teléfono, en la
  esquina de la fila, hasta el borde de la pantalla), con la foto en
  `mix-blend-mode: multiply` para que el blanco de una foto de producto tome el
  gris. El dueño encontró la lista de puro texto «mucho más limpia» pero con
  «falta un poco de vida» (2026-11-17), y ninguna de las cinco guías tenía
  foto: ni imagen para compartir ni un bloque con imagen `[Prod 2026-11-17]`.
  La foto es `website_pages.og_image_url`, que el diálogo de la página no
  editaba (sólo la conservaba); desde ese día la edita con
  `WebsitePageImageField` y el selector de imágenes del sitio, donde la pestaña
  «Productos» ofrece la foto de cada producto. Las fotos propuestas son piezas
  reales del catálogo, porque las imágenes generadas de piezas mecánicas son
  las que se notaron de IA: lubricante Finish Line (mantención), caliper Bucklos
  (frenos), cadena KMC X9, cámara Maxxis 29 (pinchazos) y el centrador Super B
  con su rueda (rueda chueca), escritas con su «publica» el 2026-11-17 sin
  tocar `updated_at` (la guía no cambió de contenido) y vistas de vuelta en el
  diálogo `[Prod 2026-11-17]`;
- dentro de una guía (`.guide-body`, sólo en `guidePageCss`), el tono oscuro de
  una sección se dibuja gris, las cifras tienen el tamaño de un título, las
  tarjetas de Características son celdas pegadas con líneas, su lista pierde el
  círculo de color, la lista de precios va en una columna, el botón suelto se
  alinea a la izquierda, el llamado del final es una franja con línea y no un
  panel oscuro, y un título queda a 20 px de su texto;
- el relleno propio de un bloque (`--sp-*`) sigue ganando sobre esos valores, y
  la vista del editor usa el mismo documento, así que lo que se ve al editar
  es lo público.
Lo que esto **no** cambia: los bloques en el resto del sitio, ni el contenido de
las guías. Las etiquetas sobre los títulos («Preguntas frecuentes») y los
íconos de cada fila siguen siendo contenido del editor; si sobran, se quitan
editando la guía.

**Una guía que parte con un carrusel abre con él (2026-11-29).** El
dueño pidió que las imágenes hechas para Instagram de «En bici a Lo Vásquez»
(la ruta, qué llevar, frenos) fueran «un header carrusel por lo menos en
mobile», porque la guía se ve «tan pobre visualmente» `[Dueño 2026-11-29]`. La
primera versión lo dejó bajo el título, como primer bloque. Su respuesta al
verla: «lo primero que tiene que verse es el carrusel, es más, tendrá el
sticky header también, para que no tengas que poner Viñabike de forma manual,
sino que el header lo integre solito» `[Dueño 2026-11-29]`. Costó una vuelta
completa: «header carrusel» era literal, arriba de todo y con el encabezado
encima, como la portada.

La regla quedó en la tienda, para cualquier guía `[Repo 2026-11-29]`:

- Los carruseles con que parte una guía (`guideOpeningCount`) se dibujan
  **arriba del título**, en `.guide-open`, y el encabezado del sitio flota
  sobre ellos como sobre el primer bloque de la portada: transparente, con su
  velo y el logo en blanco mientras la página está arriba; pintado y fijo al
  bajar 50 px. Una guía que parte con otra cosa abre con su título, como
  siempre.
- Flota sólo en los anchos donde un visitante ve el carrusel
  (`guideOpeningBands`). Con un carrusel de sólo teléfono, el encabezado lleva
  `over-b` y sus reglas van dentro de la consulta de esa banda
  (`floatingHeaderCssAt`, las mismas de `over`); en tableta y escritorio la
  guía queda igual que antes. La primera imagen se pide por adelantado sólo
  en esos anchos (`preloadImageMedia`).
- En el editor no hay nada nuevo: es poner un bloque Carrusel primero en la
  guía y elegir en qué pantallas se ve. Una imagen pensada para ir ahí no
  lleva logo (lo pone el encabezado) y deja libres arriba los 68 px del
  encabezado del teléfono.
- De paso: la regla que pega la ruta al título contaba el primer bloque **del
  documento**, y un bloque que se dibuja sólo en algunos anchos
  (`data-bands`) sigue en el documento en los demás, oculto: la ruta bajaba
  48 px. Ahora cada ancho mira su primer bloque dibujado (`guideLeadCss`).

Comprobado en local con los bloques reales de la guía y después en vivo
`[Prod 2026-11-29]`: en 390 px el carrusel parte en 0 bajo el encabezado
transparente (`top over-b clear`, fijo) y el título queda en 551; al bajar,
el encabezado queda blanco y fijo. En 1440 px el encabezado es el pintado
(`sticky`), el título parte en 56 y la ruta en 369, como antes, y las
imágenes del carrusel no se piden.

- **El carrusel de la guía** está escrito como parche revisable
  (`scripts/website/campaigns/guia_lo_vasquez_carrusel_2026_11.md`, con su
  `apply`, `rollback` y `validate`): tres diapositivas de 390 × 551, la
  imagen arriba y una franja del color de sus cerros abajo para el contador;
  no avanza solo; se mueve con el dedo o las barras. Las imágenes son las
  piezas de Instagram vueltas a dibujar desde el tablero para la página
  (1080 × 1404): sin el logo, con 54 px más de cielo arriba (la pieza crece,
  y el cielo, el dibujo y el texto bajan lo mismo) y la última sin la línea
  «vinabike.cl/guias», porque ya se está en la guía. **Publicado el
  2026-11-29** con «Sí, publícalo» del dueño en el diálogo: Cloud Run
  `storefront-html-00135-6jm`, las tres imágenes en el bucket, el bloque
  aplicado con su guion (11 bloques, el carrusel en el orden 0) y el push
  `9b583546f..46205c8c4`. Escritorio queda por decidir.
- **Lo que salió mal al subirlo:** se empujó con `git push` directo, sin
  correr antes el detector de secretos, y el flujo «Secret Scan» quedó en
  rojo en `46205c8c4` por los tres nombres de campaña del archivo del bloque
  (no son credenciales). La excepción del 2026-11-28 sólo cubre archivos
  `.before.json`/`.after.json` con nombres de una palabra a cada lado de la
  fecha. El detalle y qué correr antes de un push directo están en
  `.github/copilot-instructions.md`, junto a las otras notas de Gitleaks.
- **Ida y vuelta, por los datos:** el bloque pasa por lo que el editor
  aplica al cargar y guardar (`normalizeWebsiteBlockRows`, que termina en
  `sanitizeWebsiteBlockDataForPersistence`) y sale idéntico, dos veces; se ve
  sólo en ancho de teléfono (`isWebsiteBlockVisibleAtLogicalWidth`) y cada
  diapositiva abre en el lienzo con su única capa de imagen. Falta mirarlo
  abierto en el editor: ese día la extensión de Chrome no respondía y el
  navegador integrado no tiene sesión del ERP.
- **Cómo se miró sin escribir en producción:** `EditorDraftReads` dibuja una
  página con los bloques que se le pasan, con el motor y los datos reales.
  Una herramienta suelta lo usa para escribir el HTML a un archivo
  (`tool/_vista_previa_guia.dart`, fuera de git como
  `_vista_previa_producto.dart`), y la captura lo sirve como si fuera la
  página del servidor local. Las imágenes del repo se piden en
  `/assets/assets/images/…`, no en `/assets/images/…`.
- Lo que costó tiempo: una búsqueda con expresiones regulares sobre el HTML de
  la página (500 KB en pocas líneas) se quedó pegada dos minutos. Sobre ese
  HTML se busca con texto fijo.

**La guía de medidas (2026-12-31).** «Medidas de neumáticos de bicicleta»
(`/guias/medidas-de-neumaticos-de-bicicleta`) es la segunda del lienzo «Guías
Viñabike» que se construye, después de la de Lo Vásquez. Siete bloques: el
costado de un neumático con sus cuatro números señalados, «Busca tu cámara»
(Productos por medida), la tabla de 14 medidas, las dos válvulas lado a lado,
tres bombines, los servicios del taller y cuatro preguntas. Ninguna cifra de
precio ni de stock está escrita en la página. Se llega desde la guía de
pinchazos (un botón) y desde las categorías Cámaras y Neumáticos. Qué escribe,
de dónde salen las medidas y en qué orden se publica está en
`scripts/website/campaigns/guia_medidas_2026_12.md` `[Repo 2026-12-31]`.

- El dibujo del neumático y los de las válvulas son vectores propios a escala,
  no fotos ni imágenes generadas: una foto real del costado no deja leer los
  números, que van en relieve del color de la goma, y las piezas generadas son
  las que se notaron hechas por IA. El guion que los dibuja está junto a la
  campaña.
- El orden importa: función de la base, tienda HTML, versión de la app y al
  final la página. Un servidor o una app de antes no conoce los dos bloques.

**El texto de Google de las guías (2026-10-23).** Dos semanas después de
publicadas estaban las seis indexadas y en la posición ~6, con 319 vistas y 2
clics (14 días; la de mantención, 168 vistas y 0 clics) `[GSC 2026-10-23]`: las
búsquedas que se veían eran de precio («cuánto cuesta una mantención de
bicicleta») y de medida («cámara bicicleta aro 26»), y los textos prometían
«precios del taller» sin decir ninguno. Se reescribieron título y descripción de
las seis con la pregunta de la búsqueda y el precio real de la lista de
servicios de cada guía (Básica $24.990, Semi $40.000, Full $70.000; regulación
$4.000 y purgado $18.000; cámara nueva puesta $4.990; centrado desde $4.000 y
enrayado $22.000), como el control «Google» de la página (versión «Al guardar ·
/guias», cambio «Google»), y se pidió el rastreo de las seis. Un precio escrito
en el texto de Google envejece cuando cambia el del servicio: el centro «SEO y
visibilidad» lo marca («Un precio del texto de Google ya no es el de la
página») comparándolo con los precios que muestran las listas de productos de
esa misma página `[Repo, Prod 2026-10-23]`.

Dos mejoras que nacieron con ellas y valen para cualquier página:
- un bloque **Productos** que muestra sólo servicios se dibuja como la lista
  de precios de `/servicios` (nombre y precio por fila), porque un servicio no
  tiene foto para una tarjeta (`productsBlockShowsServices` y
  `_ServicePriceRows`);
- el bloque **Botón** queda del ancho de su texto y centrado (antes cruzaba el
  bloque), y su texto sale en el color principal o en el que se lee sobre el
  acento: el naranjo de la tienda sobre blanco daba 2,9:1. Un título de
  **Texto** en el teléfono mide a lo más 30 px (`websiteTextHeadingPhoneMax`).

## Trampas

- **Una clase de la página del editor choca con una de la tienda
  (2026-12-10).** El banner de video usa `vb-img`, `vb-in`, `vb-media`,
  `vb-ov`, `vb-s` y `vb-t`, el mismo prefijo de la página. La cifra del
  ancho tomó `.vb-in` para ir adentro del texto, heredó
  `flex-direction:column` del banner y en tablet se partía en dos líneas.
  Antes de nombrar una clase: `grep -rhoE "\.vb-[a-z0-9-]+"
  services/storefront_html/lib`.
- **Un Texto sin `maxWidth` y el panel no dicen lo mismo (2026-12-10).** Los
  dos dibujos lo hacen del ancho de su columna; el panel muestra 800, el
  valor por defecto del esquema. Por eso el doble clic en sus lados escribe
  800, no borra el campo, y la cifra dice «sin máximo» cuando no lo hay.
- **Un fondo está debajo de su velo y de sus palabras (2026-12-10).** El
  clic en una portada cae en `.hero-in` o en el velo, nunca en la foto:
  la página busca la foto bajo el puntero (`elementsFromPoint`) cuando lo
  de arriba no es texto, botón, capa ni control. La franja del relleno de
  abajo (etapa 1) también está sobre el fondo y gana el clic: la foto se
  toca más arriba.
- **Un archivo arrastrado sobre la página la abre si nadie lo detiene.** En
  el marco del ERP web soltar una foto fuera de una foto navegaba al
  archivo: `dragover` y `drop` se detienen en toda la página, y sólo una
  foto del bloque elegido la toma. Mientras se arrastra, el navegador no
  dice el nombre del archivo (sólo al soltar): el aviso dice «Soltar para
  reemplazar», sin nombre.
- **`innerText` devuelve el texto con las mayúsculas del estilo
  (2026-12-10).** Desde que las mayúsculas de la portada y el carrusel son
  CSS, leer lo escrito con `innerText` daba «RESERVA HOY» por «Reserva hoy».
  La página lo lee con `wordsOf`, que apaga `text-transform` durante la
  lectura; la prueba de la tienda exige que sea la única lectura.
- **`all:unset` de los botones de la tarjeta gana a una clase sola
  (2026-12-10).** `.vb-card button` (una clase y una etiqueta) pisaba el
  ancho y el alto de `.vb-dest`, y «Destino» se veía como una pastilla: una
  regla de un botón de la tarjeta va con `.vb-card` delante.
- **En el teléfono, algo dentro del bloque elegido tapa sus palabras
  (2026-12-10).** La barra del bloque iba dentro de él y un Texto de 36 px
  quedaba entero debajo: el dedo no podía empezar a escribirlo. Bajo 600 px
  la barra va al borde de abajo (`vb-docked`), y la página deja ese alto al
  final para desplazarse (`html.vb-room`).
- **Una barra que termina su sesión se va con ella (2026-12-10).** La barra
  del texto quedaba en la marca, escondida por CSS, y reaparecía al escribir
  un botón (que también marca `vb-writing`): `done` la quita.
- **Una lista dibujada por grupos no sigue su orden guardado
  (2026-12-10).** La grilla de categorías pone las grandes primero: una
  tarjeta arrastrada entre todas prometía un lugar («→ 2.º») que el orden
  guardado no le da, y una copia o una nueva caía donde la pantalla ancha
  ya no la muestra. El servidor marca el grupo y su cupo (`editItem`:
  `group`, `room`, `adds`) y la página arrastra, cuenta y ofrece según eso.
  Se encontró leyendo la grilla real del inicio (2 grandes y 4 medianas).
- **La barra de una tarjeta va sobre su borde, no encima de ella
  (2026-12-10).** Dentro de la tarjeta tapaba el «×» de una pregunta; del
  todo arriba, el puntero cruzaba la tarjeta anterior al subir y la barra se
  iba a ésa. A medias sobre el borde no tapa nada y se alcanza sin salir.
- **Nada se ilumina bajo un arrastre (2026-12-10).** Al arrastrar una
  tarjeta, la foto bajo el puntero se marcaba con su «Foto»: `heat` no
  marca nada mientras `busyNow()`.
- **Una regla del guion pierde con otra de igual peso que viene después
  (2026-12-10).** La grilla 3×3 de «Posición» medía 0 px de alto: la regla
  general `.vb-menu button` la reseteaba. Las reglas de un menú de la barra
  van con `.vb-menu.vb-bmenu` delante.
- **Una capa que el servidor no dibuja no se arrastra a la vista
  (2026-12-10).** La portada sin capa (o en 0) no tenía el elemento: en el
  borrador se dibuja igual, invisible, con su fórmula.
- **Un tinte de negro no se ve en el modo oscuro del editor (2026-12-10).**
  Las casillas de «Posición» usaban negro al 6 %: toman el color de las
  palabras del editor (`color-mix` con `--vb-on`).
- **Las marcas de la vista HTML son de su guion, y sus reglas alcanzan a lo
  que se les agregue (2026-12-10).** `.vb-mark span` era el rótulo del
  bloque, pero también tomó las cifras nuevas de las manijas (también
  `span`): les quitaba el puntero y, con el bloque bajo el encabezado
  (`.vb-inside`), las pegaba a la izquierda, encima de la separación. Las
  reglas del rótulo van con `>`. Igual con las capas: una franja con
  `z-index` tapó los botones de la barra hasta que la barra subió a 4. Se
  encontraron en el anfitrión de prueba, antes de publicar.
- **Un tipo de bloque cuyo dibujo cambia con un alto o un relleno lo dice
  en el borrador (`BlockRenderContext.sizeHints`), o la vista en vivo
  miente (2026-12-10).** La página no sabe que la portada sin alto es
  `auto` (520 px) ni que el llamado a la acción con alto es `fixed`: aplica
  lo que el servidor declara (`data-vb-sized`, `data-vb-unsized`,
  `data-vb-sized-height`, `data-vb-padded`, `data-vb-fit`). Una familia
  nueva que cambie clases con el alto declara las suyas, y se comprueba
  arrastrando en el anfitrión de prueba contra el dibujo del servidor
  (`docs/development/WEB_PREVIEW.md`).
- **En macOS el editor tiene el teclado, no la página.** Una tecla que la
  página necesita durante un arrastre (Esc) la pasa el editor
  (`vbDraftKey`); en la web, la página se da el foco al empezar el arrastre.
- Una guía no cae a Flutter (Flutter no tiene `/guias`): un bloque que el HTML
  no dibuja —hoy sólo el pie como bloque o una capa desconocida de un
  lienzo— se omite en público. En el editor sale marcado («La vista HTML
  todavía no dibuja este bloque») y la respuesta pública lleva
  `x-storefront-uncovered`; se arregla dibujándolo, no escondiéndolo
  (revisión de Codex, 2026-10-09).
- El índice lee hasta 200 guías: con más, faltaría paginarlo.
- **Una página propia se edita dentro del shell del editor, o no se edita
  (2026-11-17).** En el ERP, la barra, las secciones, el panel y la vista
  HTML los monta `PersistentEditorShell`, que envuelve sólo las ramas del
  `StatefulShellRoute` de `/tienda`. `/tienda/pagina/:slug` (guías, su índice
  y toda página nueva) era una ruta suelta desde la primera tienda, así que
  «Ir a página» y «Páginas» la abrían sin controles y con el lienzo Flutter,
  que no tiene la lista de guías: el dueño vio sólo el llamado oscuro y
  «Agregar nuevo bloque» y lo leyó como el diseño nuevo roto. Ahora es una
  rama del shell (`app_router.dart`) con `initialLocation` en el índice de
  guías, porque go_router afirma al crear el router que una rama no parte en
  una ruta con parámetro: sin ese valor la app de prueba abrió en «Algo
  salió mal». Guardia: `test/unit/erp_store_shell_routes_contract_test.dart`
  `[Repo 2026-11-17]`. Lo que se cambia del sitio se mira también desde el
  editor, por donde lo mira el dueño, no sólo en la tienda local.
- La vista HTML del editor dibuja con el servidor que atiende vinabike.cl
  (`STOREFRONT_HTML_ORIGIN`, por omisión `https://vinabike.cl`): un cambio de
  la tienda que todavía no se despliega no se ve en el editor, y el editor
  muestra el diseño publicado hasta el despliegue `[Repo 2026-11-17]`.

- Un atajo de teclado `Espacio`/`Enter` (`FocusableActionDetector`) en una
  superficie que contiene un campo de texto **se come los espacios** que se
  escriben en el campo: el evento sube por la cadena de foco y el atajo lo
  consume antes que la entrada de texto. La superficie seleccionable sólo
  reacciona cuando el foco es suyo (`node.hasPrimaryFocus`) `[Repo 2026-10-06]`.
- Cambiar de página en el editor **apila** la ruta nueva: la anterior sigue
  montada debajo, con `TickerMode` apagado, y no se desecha. Lo que una página
  le cuenta al editor (la de servicios publica sus secciones) se publica sólo
  con `TickerMode.of(context)` encendido y se retira cuando se apaga; si no,
  Inicio mostraba el panel de «Servicios › Portada» `[Repo 2026-10-06]`.
- El documento abierto del editor **sobrevive a su página**: el carrito, una
  ficha de producto o el catálogo no abren documento, así que al ir de Inicio
  al carrito el editor sigue teniendo los bloques de Inicio. Una lista de «lo
  que tiene esta página» que lea sólo el documento muestra la página anterior.
  La página que está en pantalla y es dueña del documento se publica a sí misma
  (`publishBlockCanvas`, desde `WebsiteEditorDocumentBinding.bind`) y se retira
  fuera de pantalla y al desecharse; la lista lee eso `[Repo 2026-10-06]`.
- Recargar en caliente (`r`) no inicializa un campo nuevo en un objeto que ya
  existía: el contexto que la página de catálogo había publicado antes de la
  recarga traía `collection` en nulo y el panel mostró «type 'Null' is not a
  subtype of type 'bool'». No es un defecto: después de agregar un campo a un
  modelo vivo se reinicia (`R`) antes de juzgar la pantalla
  `[Repo 2026-10-06]`.
- El registro de presentaciones del catálogo es **una fila** con todas las
  categorías: leerlo y escribirlo entero deja que dos sesiones se pisen. Se
  escribe como «comparar y reemplazar» sobre su `updated_at`, releyendo ante un
  conflicto (`_updateCatalogPresentationRegistry`) `[Repo 2026-10-06]`.
- Un hermano condicional **sin llave** en un `Stack` corre de lugar a los que
  vienen después, y Flutter reconstruye el siguiente con estado. Así, abrir o
  cerrar la vista HTML reconstruía el anfitrión del respaldo local: al
  desecharse guardaba el borrador abierto y el nuevo lo ofrecía como «Hay un
  borrador local sin guardar». Cada lugar condicional del editor lleva llave
  `[Repo 2026-10-07]`.
- **Una diapositiva se lee por una proyección y se escribe cruda.** El
  inspector lee `carouselAuthoringDocument`, que inventaba `mobileDesignWidth`
  (390) para toda diapositiva y no traía el registro de la migración: una
  diapositiva actualizada, y también toda la que se compone en el editor,
  seguía diciendo «Configuración anterior» y nunca ofrecía restaurar. Desde el
  2026-10-08 el alias sólo se proyecta en una diapositiva anterior, el registro
  viaja, y la migración de una diapositiva que nunca guardó su ancho de
  teléfono lo deja explícito (390) antes de absorberlo
  (`carouselSlideBeforeMigration`) y lo registra como ausente
  (`carouselSlideAfterMigration`), así «Restaurar» devuelve la diapositiva tal
  como estaba guardada (hallazgo de Codex) `[Repo 2026-10-08]`.
- Material pinta un botón sin `onPressed` con su gris de deshabilitado, encima
  de los colores que le da el bloque: en Editar el botón blanco del banner se
  leía oscuro sobre oscuro. `WebsiteActionButton` conserva los colores del
  bloque cuando está inerte `[Repo 2026-10-07]`.
- Un control de «Formato» que guarda y nadie dibuja se ve como un editor roto.
  La prueba de contrato del servidor arma cada texto con «Formato» del esquema
  y exige que el HTML lo dibuje o deje el bloque a Flutter `[Repo 2026-10-07]`.

- Una página CMS duplicada para que un botón funcione (la categoría ya tiene su
  destino).
- Volver a crear publicadores redundantes de productos o categorías: los atajos
  abren el mismo dueño `[Repo]`.
- Valores por defecto que ganan sobre un valor guardado: el valor guardado
  siempre manda en los tres modos.
- El editor sigue llamando `ensure_default_footer_navigation`, que no existe en
  producción (migración `20260728223000` sin aplicar, 2026-09-29) — ver
  [estado-y-pendientes](estado-y-pendientes.md).
- **Las tres bandas de un bloque salen en una sola versión cuando sus datos
  coinciden (2026-11-27).** El servidor dibuja una versión del bloque por
  cada dispositivo sólo si difieren; si no, una sirve a todos. Lo que dependa
  del ancho de diseño «del dispositivo» no puede calcularse al dibujar: el
  alto del carrusel salía con el ancho de la primera banda (750 px fijos a
  1.024 y a 1.280). Cada banda lleva su ancho como variable y la regla CSS
  elige por ancho de pantalla (`car-fit`) `[Repo 2026-11-27]`.
- **Una imagen diferida dentro de un conjunto oculto no termina nunca de
  decodificarse (2026-11-27).** El carrusel esperaba las imágenes de la
  diapositiva siguiente antes de girar; con dos composiciones por diapositiva,
  las de la que no se ve (`display:none`, `loading=lazy`) dejaban esa espera
  colgada. El guion ahora sólo espera, y sólo pide, las del conjunto que se
  muestra, y vuelve a mirar si la ventana cambia de ancho
  `[Repo 2026-11-27]`.
- Un `<button>` no hereda el color del texto: las barras del contador salían
  oscuras sobre fondo oscuro hasta darles `color:inherit` `[Repo 2026-11-27]`.
- **Una app anterior borra el valor por dispositivo de una opción que no
  conoce (2026-11-27).** Al editar un lienzo, el modelo quita del contenedor
  `responsive` toda clave que no tenga declarada; lo común (fuera del
  contenedor) se conserva. Una app instalada antes de este día que edite una
  diapositiva nueva le quitaría la tinta del contador propia del teléfono
  (`navTone`); no se pierde nada más, y en el teléfono el contador lleva
  siempre su fondo, así que se sigue leyendo. Guardia del modelo:
  `test/unit/website_canvas_responsive_document_test.dart`, grupo G.
- Un campo de texto del panel que escribe una propiedad del bloque lleva su
  `asyncBinding` (`_rootAsyncBinding` en el carrusel): sin él cada tecla es
  un paso de deshacer aparte, y lo detiene
  `test/unit/website_async_field_binding_contract_test.dart`.

## En el código y la base

- «Cuándo se muestra» (R-42): el modelo y sus reglas en
  `packages/vinabike_public_core/lib/modules/website/models/website_schedule.dart`
  (`WebsiteSchedule`, `websiteBlockScheduleShows`, `websitePublicBlockData`,
  `websiteBlocksNextScheduleChange`), que usan la visibilidad pública
  (`website_block_public_visibility.dart`) y `WebsitePageComposition`; el
  control en `lib/modules/website/widgets/editor_panel/schedule_controls.dart`;
  la marca del lienzo en `website_editor_dates_badge.dart`; en el servidor,
  `composeBlocks` (`DraftHidden.dates`), `.car-when` del carrusel y
  `pageValidUntilHeader` de `page_copies.dart`.
- Proveedor de modo y documento: `WebsiteEditModeProvider`
  (`lib/modules/website/providers/website_edit_mode_provider.dart`); inspector:
  `PersistentEditorShell`, `WebsiteEditorPanel`; composición: `PageComposition`,
  `WebsitePageComposition`; render público: `WebsiteBlockRenderer`.
- Edición directa sobre la vista HTML: el guion de la página en
  `services/storefront_html/lib/src/editor_draft_view.dart` (marcas, barra,
  «+» de cada costura, manijas de alto, relleno y separación con sus imanes,
  escritura, capas, arrastre); el lado del editor en
  `lib/modules/website/widgets/website_html_draft_view.dart`
  (`_selectionInfo` decide qué recibe cada parte: `height`, `padding`, `gap`;
  `_drag` lleva el arriendo de cada arrastre) y
  `lib/modules/website/services/website_html_draft_picks.dart` (los
  mensajes: `vbDraftHeight`, `vbDraftPadding`, `vbDraftGap`,
  `vbDraftScroll`); la escritura en `website_inline_field_binding.dart`
  (`beginHeight`/`commitHeight`, `beginPadding`/`commitPadding`/
  `resetPadding`, `beginGap`/`commitGap`, `beginText`, `beginButton`,
  `beginImage`), que también usa el panel (`style_controls.dart`); el alto de
  cada tipo en `website_block_capabilities.dart`, el relleno en
  `website_block_surface_spec.dart` y `website_block_surface_style.dart`
  (tope 240), la familia que rellena su envoltorio en `BlockSurface.padsWrapper`
  (`data-pad="wrap"` en el borrador) y alto y separación en
  `WebsiteBlockMetaFields` (`website_block_definition.dart`) `[Repo]`.
- Texto y botón sobre la página (etapa 2): los estilos y colores del tema en
  `packages/vinabike_public_core/lib/modules/website/models/website_text_style.dart`
  (`WebsiteTextStyle`, `WebsiteTextColorRole`, `WebsiteTextFormattingKeys`);
  el tamaño del botón en `website_action.dart` (`WebsiteActionSize`,
  `WebsiteButtonFields.size`/`looks`); en el servidor, `formattedStyle`,
  `textFormattingCss` y `formatHint` de `website_blocks_view.dart`,
  `websiteTextStyleVars` y `.ft-a`/`.sz-*` de `website_page_css.dart`, y la
  misma regla en JavaScript en `editor_draft_formatting.dart` (`vbFmt`); la
  barra, sus menús, la tarjeta del botón, la ruta y `wordsOf` en
  `editor_draft_view.dart`; del lado del editor, `_textLink` y `_button` de
  `website_html_draft_view.dart`, `WebsiteInlineButtonWrite` de
  `website_inline_field_binding.dart` y la barra del panel en
  `text_formatting_toolbar.dart` `[Repo 2026-12-10]`.
- Lo que cambia con el alto o el relleno, en el borrador:
  `BlockRenderContext.sizeHints` (`website_blocks_view.dart`), usado por la
  portada, el carrusel (`website_carousel_view.dart`), el video
  (`website_video_banner_view.dart`) y el llamado a la acción
  (`website_section_blocks_view.dart`), y `data-vb-fit` del carrusel sin
  alto; los lados definidos sobre el diseño de una sección en Flutter:
  `WebsiteSectionBand.paddingOver` (`website_section_frame.dart`) desde
  `_authoredOver` de `website_block_renderer.dart`; la tabla de valores por
  defecto, `websiteBlockSurfaceDefaultPadding`
  (`website_block_surface_spec.dart`) `[Repo]`.
- Fondo y Posición sobre la página (etapa 4): `websiteHtmlDraftMenus` y
  `websiteHtmlDraftValue` (`website_html_draft_view.dart`) sobre
  `fieldState` y `commitFields` de `website_inline_field_binding.dart`, el
  mensaje `WebsiteHtmlDraftValue`; en el servidor `editVeil`
  (`website_blocks_view.dart`, sus capas en la portada, el carrusel, el
  llamado a la acción y el video) con `WebsiteRgba.cssWithAlpha`, y la
  posición de la portada en `_heroPositionCss` (`website_page_css.dart`) y
  en `website_hero_block_content.dart` con `WebsiteBlockHeaderInset`
  `[Repo 2026-12-10]`.
- Las tarjetas sobre la página (etapa 4): la marca `editItem` de
  `website_blocks_view.dart` (con `group`, `room` y `adds` en la grilla de
  `website_category_grid_view.dart`); la barra, el «+», el arrastre y
  `vbDraftListed` en `editor_draft_view.dart`; del lado del editor,
  `WebsiteHtmlDraftItem` (`website_html_draft_picks.dart`) y
  `websiteHtmlDraftItem` (`website_html_draft_view.dart`) sobre los comandos
  de `website_repeater_mutation.dart`, con `WebsiteRepeaterAddItem.after`
  para la nueva después de otra `[Repo 2026-12-10]`.
- El ancho del Texto sobre la página (etapa 5): la marca `editWidth`
  (`data-vb-width`) de `website_blocks_view.dart`; `widthState`,
  `beginWidth`, `commitWidth` y `resetWidth` de
  `website_inline_field_binding.dart`; el mensaje `vbDraftWidth`
  (`WebsiteHtmlDraftWidth`, `website_html_draft_picks.dart`); y en el guion
  de `editor_draft_view.dart`, `layoutWidth`, `widthMagnets` y la franja de
  teclas `showKeys` `[Repo 2026-12-10]`.
- Un diálogo de la app sobre la vista HTML web (R-50): `OpenOverAppWatch`
  (`lib/shared/navigation/open_over_app_watch.dart`), registrado en el
  `MaterialApp` de afuera (`lib/main.dart`); la letra en el marco (R-49): el
  permiso de origen de las fuentes en `firebase.json` y en `_localAsset` del
  servidor `[Repo]`.
- Vista HTML: `WebsiteHtmlDraftView`
  (`lib/modules/website/widgets/website_html_draft_view.dart`) y
  `WebsiteHtmlDraftClient`; en el servidor, `POST /_html/editor/borrador`
  (`services/storefront_html/lib/src/editor_draft_route.dart`) con
  `can_edit_tenant_settings`. En macOS la página y el editor se hablan por
  los handlers de la vista nativa; en el ERP web la página es un marco de
  otro origen y se hablan por mensajes firmados con la ficha de la vista
  (`lib/modules/website/services/website_html_draft_picks_web.dart`): esa
  ventana sólo se guarda y se le escribe, porque leerla (un `!` de Dart lo
  hace) lanza `SecurityError` (2026-10-07) `[Repo]`.
- En el ERP web el marco recibe el puntero aunque Flutter dibuje encima: el
  motor web deja todo platform view en `pointer-events: auto`. Con una hoja,
  un diálogo o un menú del editor abierto, el toque elegía un bloque de la
  página y la hoja no se podía usar ni cerrar (iPhone, 2026-10-08). La vista
  le quita el puntero a su marco (`websiteHtmlDraftFramePointer`) mientras
  su ruta, la del armazón de la tienda en el navegador raíz, no es la actual
  (`ModalRoute.isCurrentOf`), y se lo devuelve 400 ms después de cerrarse:
  antes, el `click` que el navegador agrega a un toque caía en la página y
  la ponía a escribir `[Repo 2026-10-08]`. Una capa de Flutter sobre la
  vista que no sea una ruta (un `MenuAnchor`, un `OverlayPortal`) tendría
  que hacer lo mismo; hoy ninguna cae sobre ella.
- Secciones del muestrario: los tonos y medidas en el núcleo
  (`website_section_palette.dart`, `website_section_content.dart`), el HTML
  en `services/storefront_html/lib/src/website_section_blocks_view.dart` y
  Flutter sobre `lib/modules/website/widgets/website_section_frame.dart`
  (`WebsiteSectionBand`, `WebsiteSectionHeader`, `WebsiteSectionButton`)
  `[Repo]`.
- Ruta: el modelo y sus cálculos en el núcleo
  (`website_route_content.dart`: `WebsiteRouteContent`, `WebsiteRouteChart`,
  `WebsiteRouteMapFrame`), el HTML en
  `services/storefront_html/lib/src/website_route_view.dart` (`RouteBlockView`,
  `routeBlockCss`, `routeScript`) y Flutter en
  `lib/modules/website/widgets/website_route_block_content.dart` `[Repo]`.
- Imagen y Tabla: el contenido y las cuentas en el núcleo
  (`website_figure_content.dart`: `WebsiteFigureContent.places`, `phoneWindow`;
  `website_table_content.dart`: `WebsiteTableContent`), el HTML en
  `website_figure_view.dart` y `website_table_view.dart`, y Flutter en
  `website_figure_block_content.dart` y `website_table_block_content.dart`
  `[Repo]`.
- Productos por medida: `WebsiteProductsBlockContract` (`bySize`, `sizeShown`,
  `choosesSize`) y `website_tyre_sizes.dart` (`WebsiteTyreSizes`,
  `WebsiteProductSizes`, `WebsiteSizeFinder`) en el núcleo; el HTML y su guion
  en `website_sizes_view.dart`; Flutter en `website_product_size_picker.dart`,
  con `PublicInventoryService.getProductSizesForTenant`; el panel en
  `editor_panel/products_controls.dart`; la base,
  `get_public_product_size_fits_v1` (`20261231640000`) `[Repo]`.
- Precio del catálogo en un texto o botón: la regla en el núcleo
  (`website_catalog_price.dart`: `WebsiteCatalogPrice`, con `priceOfRow`, que
  decide si el carrito lo acepta hoy); el servidor lee esos productos aparte
  de las tarjetas (`PagePicks.priceIds` en `block_product_picks.dart`,
  `_prices` en `public_reads.dart`, `BlockRenderContext.prices`) y los
  dibuja en `website_canvas_view.dart` (`_priced`, `_unpriced`); Flutter, en
  `canvas_block.dart` (`_pricedWords`) con
  `PublicInventoryService.getCatalogPricesForTenant`; el control, en
  `editor_panel/canvas_controls.dart` (`_buildCatalogPriceControls`), y lo
  que dice debajo, en `website_catalog_price_status.dart` `[Repo]`.
- La vitrina (2026-11-30):
  - **el contrato**, en el núcleo: `WebsiteProductsBlockContract` (`tabs`,
    `rotate`, `autoplay`, `shownLists`) y `WebsiteProductsTab`, en
    `website_block_base_definitions.dart`;
  - **el HTML**, en `website_products_view.dart` (`ProductsBlockView`,
    `productCard`, `productsCarouselScript`, `productsShuffleScript`) y
    `block_product_picks.dart` (`BlockProductList.ofTab`, `poolSize`,
    `shuffles`);
  - **Flutter**: `_ProductsTabsBar`, `_ProductsRail` y el temporizador en
    `website_block_renderer.dart`, más `PremiumProductCard`;
  - **el panel**, en `editor_panel/products_controls.dart`, con la lista
    `_EditorChoiceList` de `shared_field_widgets.dart`;
  - **la lectura**: `PublicInventoryService.getShowcaseProductsForTenant` y
    `get_public_showcase_products_v1` `[Repo]`.
- Tablas: `website_pages`, `website_blocks`, `website_navigation`,
  `website_settings`, `featured_products`.
- Ventana de una página, la misma al crearla y al cambiarla
  (`WebsitePageDialog`, desde `page_management_page.dart` y desde el editor):
  nombre, dirección (fija en las que la tienda misma enlaza, como
  `/contacto`), Página o Guía, textos de Google, si se ve y, desde el
  2026-11-17, su foto (`website_pages.og_image_url`) con
  `WebsitePageImageField`
  (`lib/modules/website/widgets/website_page_image_field.dart`) y
  `showWebsiteMediaPicker`. En la tienda HTML, `GuideCard.image` la lleva a las
  filas de `/guias` y de «Sigue leyendo» (`guide_page.dart`) `[Repo]`.
- Superficies registradas: filas «Website …» de
  `docs/architecture/canonical-ui-surfaces.md`.
- La tienda dentro del ERP es un `StatefulShellRoute` de `/tienda/*`
  (`lib/shared/routes/app_router.dart`) cuyo `Navigator` vive dentro del único
  scroll de `PublicStoreLayout`. Sus páginas las arma
  `buildPublicStoreShellPage` (`lib/shared/routes/public_store_shell_page.dart`):
  una página tapada por otra de la misma rama no se mantiene, porque ese
  `Overlay` no mide páginas tapadas y una que cambiaba dos veces colgaba el
  debug (2026-10-06, [estado](estado-y-pendientes.md)).
