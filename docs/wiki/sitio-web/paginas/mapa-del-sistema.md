---
titulo: Mapa del sistema
resumen: de punta a punta, quién es dueño de qué — editor, base, funciones, build, hosting, borde y navegador — con los nombres exactos de archivos, tablas y funciones
fuentes: [repositorio]
archivos: [lib/main_store.dart, supabase/functions/web-presence-collect/index.ts, lib/modules/website/presence/website_presence_page.dart, services/storefront_html/lib/src/storefront_handler.dart, packages/vinabike_public_core/pubspec.yaml, lib/public_store/routes/public_store_router.dart, lib/public_store/widgets/public_store_bootstrap.dart, lib/modules/website/services/website_service.dart, lib/modules/website/services/website_save_coordinator.dart, scripts/generate_product_seo_snapshots.dart, scripts/sync_seo_index.sh, scripts/check_storefront_bundle_budget.sh, scripts/write_storefront_release_evidence.sh, .github/workflows/firebase-hosting-store.yml, firebase.json, web/index.html]
tablas: [business_hours_places, business_hours_sync, online_transfer_settings, online_transfer_stock, online_transfer_receipts, website_settings, web_presence_instagram_daily, web_presence_instagram_media, meta_instagram_media_checks, online_order_payment_settlements, public_image_thumbnails, website_pages, website_blocks, website_navigation, website_content, website_banners, website_backups, featured_products, products, product_categories, online_orders, online_order_items, online_shipping_rate_tiers, web_presence_search_daily, web_presence_search_terms, web_presence_urls, web_presence_index_daily, web_presence_traffic_daily, web_presence_events_daily, web_presence_notes, web_presence_runs, web_presence_settings, web_presence_items_daily]
revisado: 2026-12-31
---

# Mapa del sistema

## La cadena completa

```text
ERP (editor del sitio, ficha de producto, catálogo web)
  │  guarda en Supabase (tablas website_*, products, product_categories…)
  ▼
Supabase (Postgres + RLS + funciones públicas + Edge Functions)
  │                                        │
  │ build de la tienda (GitHub Actions)     │ cada visita
  ▼                                        ▼
sitemap, redirecciones, fotos y            servidor HTML (Cloud Run `storefront-html`):
  `app.html` (la tienda Flutter)             arma la página y guarda las ya armadas
  ▼                                        ▲
Firebase Hosting, target `store` ──────────┘
  vinabike.cl y vinabike-store.web.app: sus archivos, y todo lo demás al servidor HTML
```

Medido en vivo el 2026-12-31: portada, productos, categorías, servicios,
contacto, guías, páginas, carrito, pago, cuenta y una dirección que no existe
salen del servidor HTML, sin cargar Flutter. La tienda Flutter queda de
reserva (`app.html`): el servidor la entrega a la vuelta de Google del editor
(`/cuenta/login?enlace=1`) y si una página tiene un bloque que no sabe dibujar.
En el ERP es la que se monta en `/tienda/*` `[Repo]` `[Prod 2026-12-31]`.

## Dos apps, dos destinos de hosting

| | ERP (incluye el editor del sitio) | Tienda pública |
|---|---|---|
| Entrada Dart | `lib/main.dart` | `lib/main_store.dart` |
| Build | `build/web_erp` | `build/web_store` |
| Target de Firebase | `erp` (`project-vinabike.web.app`) | `store` (`vinabike.cl`, `vinabike-store.web.app`), con 1.668 redirecciones y 44 reglas de cabeceras en `firebase.json` (2026-10-03) |
| Workflow | `firebase-hosting-merge.yml` | `firebase-hosting-store.yml` |

El ERP también monta la tienda dentro de sí en `/tienda/*` para editarla en vivo
([rutas-y-navegacion](rutas-y-navegacion.md)) `[Repo]`.

**Tercera pieza (nació en las fases 0 y 1, 2026-10-04→05):** el servidor HTML
`services/storefront_html/` (Dart con Jaspr y `shelf`) arma en cada visita la
ficha (`get_public_storefront_shell_v1` + `get_public_product_page_v1`) y, desde
la fase 1, `/productos`, la búsqueda y las categorías
(`get_public_products_faceted_v2`, `get_public_product_facets_v2`,
`get_public_spec_option_labels_v1` y los campos públicos de cada tarjeta), con
el mismo código Dart que la tienda Flutter: el paquete
`packages/vinabike_public_core` (proyección comercial, ficha técnica, texto SEO,
datos estructurados, facetas, qué categoría abre una URL, `noindex` y canónica,
nodo `BikeStore`, menús, tema, horario). Vive en Cloud Run (`storefront-html`,
`southamerica-east1`, `min-instances 0`) y desde el 2026-10-05 responde las
rutas públicas `/productos`, `/productos/**` y `/producto/**` (reescrituras del
target `store`), además de la copia `noindex` en `/_html/**`; el build deja de
escribir instantáneas bajo esas rutas. Las demás pasaron en las fases
siguientes, hasta que ninguna quedó en Flutter. Plan y fases en
`docs/architecture/storefront-html-migration-plan.md` `[Repo]`.

## Dueños de datos (Supabase, `public`)

| Tabla | Qué guarda | Quién la edita |
|---|---|---|
| `website_settings` | clave/valor por empresa: marca y tema (`theme_*`, `header_*`, logo), SEO del sitio (`seo_*`, `meta_*`, `store_url`), contacto y negocio, pagos (`payment_*`, `mercadopago_*`), integraciones Google y WhatsApp, política de catálogo (`product_visibility_*`); 231 claves (2026-10-03) | `Configuración`, `Tema`, `SEO`, `Integraciones` del editor; `website_setting_is_sensitive` decide qué no se publica |
| `website_pages` | páginas CMS: `inicio`, `productos`, `servicios`, `contacto`, `nosotros`, `terminos`, `privacidad`, `devoluciones`, `envios` (9, todas publicadas, 2026-10-03), y desde el 2026-10-09 la página `guias` (el índice) y cinco guías (`template = 'blog'`, servidas en `/guias/<slug>`: `public_guide.dart`, `guide_page.dart`, `guides_index_model.dart`) | `Estructura > Páginas` |
| `website_blocks` | bloques de cada página (carruseles, Canvas, grillas…), 36 filas aprox. | lienzo e inspector del editor; reemplazo atómico con `replace_page_blocks` |
| `website_navigation` | menús de encabezado y pie | `Ajustes del sitio › Menús`; se ordena con `move_website_navigation` (2026-12-10: mueve una o varias entradas a un lugar, en una sola transacción, y nunca dentro de sí mismas) |
| `website_content`, `website_banners` | contenido y banners heredados | editor (historia) |
| `featured_products` | colección destacada (la portada la lee con la fuente «Destacados») | `Catálogo › Destacados` (`catalog_replace_featured_v1`, 2026-10-10) |
| `website_backups` | respaldos del sitio | `WebsiteBackupService` |
| `products`, `product_categories` | catálogo; `show_on_website`, textos y SEO por producto, presentación de categoría; desde el 2026-12-11 `products.web_hidden_at` y `web_hidden_reason` (cuándo dejó de venderse en la web y por qué: `stock_wrong` o `not_for_web`) | ficha del producto en el ERP y `Catálogo web`; la fecha la escribe el disparador `zzz_products_web_hidden_track`, el motivo quien oculta |
| `product_models`, `product_model_members` | los modelos con tallas y colores (2026-11-20). Para qué estatura es cada talla vive en la ficha técnica de cada variante (`spec_facts`, 2026-12-15) | ficha del producto en el ERP › «Modelo y variantes» y su «Guía de tallas» (`product_model_save_v1`, `product_model_size_guide_save_v1`, [catálogo](catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15)) |
| `online_shipping_rate_tiers` | tramos de despacho por total del pedido (4 activos, $6.990 a $14.990, 3–12 días hábiles; 2026-10-04): lo que cobra `quote_online_shipping_internal` | sólo personal y sin control en el editor (pendiente); lectura pública con `get_public_online_shipping_tiers`, que todavía nadie usa (la usará `/envios`) |
| `public_image_thumbnails` | copias WebP (400 a 2.000 px) de cada foto pública, que la misma tarea deja abierta a Google (2026-12-28): las de los productos y las que el editor puso en el sitio (en `vinabike-assets/public/thumbs/<tenant>/`), con la firma de la foto para rehacerlas si cambia. Desde la 1.0.95 (2026-12-11); antes eran JPEG de 400 y 800 px y sólo de las tarjetas de producto | sólo `scripts/generate_public_image_thumbnails.dart` (job `card_thumbnails` del flujo de la tienda); el público la lee con `get_public_image_thumbnails_v1` |
| `online_transfer_settings`, `online_transfer_stock`, `online_transfer_receipts` | [Transferencia por pedido](checkout-y-pedidos.md#transferencias-con-stock-confirmado) encendida desde el 2026-12-23 | `confirm_online_order_stock_v1`, el reloj `web_transfers`, Hoy y Correo (`mail-sync`), editor de Pagos y cola transaccional. Mi cuenta lee `customer_transfer_notice` [Repo] |
| `online_orders`, `online_order_items` y `online_order_*` | pedidos web, pagos, reservas de stock, documentos, correcciones, tokens de acceso; `online_order_payment_settlements` (2026-12-01): cada revisión contra Mercado Pago de un pedido que nadie pagó, antes de que se cierre solo | checkout público + `Sitio Web > Pedidos online`; la revisión, sólo `mercadopago-expire-preferences` |
| `meta_instagram_media_checks` (2026-12-01) | cuándo se miró la cuenta de Instagram de un canal de Meta, cuántas fotos quedaron y con qué error; las fotos mismas van en la clave pública `instagram_media_v1` de `website_settings` (hasta 60, la más nueva primero, cada una copiada a `vinabike-assets/website/instagram/<tenant>/`) | sólo el barrido `meta-channel-sweep` (`syncInstagramCollageMedia`, cada 15 minutos) y `record_website_instagram_media_v1`; las lee el collage de la Galería ([editor-del-sitio](editor-del-sitio.md)) |
| `web_presence_instagram_daily`, `web_presence_instagram_media` (2026-12-16) | los seguidores de cada día y cada historia o publicación con sus me gusta y comentarios ([medición](medicion.md)) | sólo el barrido `meta-channel-sweep` (`record_web_presence_instagram_v1`); las lee `Sitio Web › Reportes` y «La semana pasada» de «Hoy» |
| `business_hours_*` (2026-12-25) | qué horario muestra cada lugar y si calza con el del ERP (`places`), la pasada y su interruptor (`sync`, `sync_runtime`) |
| `web_presence_*` (2026-10-14) | lo que Google dice de la tienda, día a día: `search_daily` (clics, vistas y posición del sitio), `search_terms` (consultas y páginas por día), `urls` (cada dirección del sitemap con la última inspección de Google), `index_daily` (foto de la indexación del sitemap), `traffic_daily` y `events_daily` (Analytics por canal y embudo, «sitio» y «chile»), `notes` (cambios del registro del wiki y análisis periódicos), `runs` (cada recolección), `settings` (propiedad de Analytics); `items_daily` (2026-11-30: vistas, clics en listas, agregados y compras de cada artículo por día, `sitio` y `chile`; la lee sólo la vitrina del inicio); desde el 2026-12-05 `funnel` (personas y veces de cada paso de la compra por período entero, «actual» y «anterior»), `landing_daily` (visitas por día, canal y página de entrada) y `readings` (lo que la revisión de cada dos días lee en Search Console y Merchant, por `web_presence_record_readings_v1`) | sólo `web-presence-collect`; la app los lee (RLS por empresa) en `Sitio Web › Presencia en internet` ([medicion](medicion.md)) |

## Lo que un visitante sin cuenta puede llamar

Funciones `SECURITY DEFINER` de lectura pública (todas filtran por empresa y
devuelven sólo lo publicable) `[Prod 2026-10-03]`:
`get_public_store_data` (configuración pública y bloques de la portada en un solo viaje; la lee la tienda Flutter),
`get_public_products`, `get_public_products_faceted_v2`,
`get_public_product_facets_v2`, `get_public_product_category_counts`,
`get_public_featured_products`, `get_public_showcase_products_v1` (2026-11-30: la vitrina del inicio, «Lo más visto» y «Recién llegados»), `get_public_product_size_fits_v1` (2026-12-31: el aro, el rango de ancho y la válvula de cada producto a la venta de unas categorías, para «Elegir por medida»), `get_public_product_technical_specs`,
`get_public_spec_option_labels_v1`, `get_public_product_tax_classifications`,
`search_public_products`, `get_public_search_facet_counts_v1` (2026-12-04: las categorías y las marcas de la caja del buscador, con nombre y logo), `get_public_search_correction_v1` (qué se buscó en vez de lo escrito), `resolve_public_product_url_alias`,
`get_public_checkout_capabilities`, `quote_public_online_shipping`,
`get_public_online_shipping_tiers` (2026-10-04),
`get_public_storefront_shell_v1` y `get_public_product_page_v1` (2026-10-04:
`SECURITY INVOKER`, componen las de arriba en una lectura por página para el
servidor HTML; desde el 2026-10-09 el shell trae la plantilla de cada página
publicada, `20261009010000`, para escribir el enlace de una guía; desde el 2026-10-05 la ficha la lee `get_public_product_page_v2`,
por SKU o por id, y v1 la llama),
`get_public_image_thumbnails_v1` (2026-10-05, `SECURITY DEFINER`: las copias de
400 y 800 px de las fotos de tarjeta pedidas, a lo más 200),
`get_public_retired_product_v1` (2026-12-11, `SECURITY DEFINER`: de un código
que la tienda no muestra, si se ocultó a propósito, la categoría más cercana
con algo a la venta y hasta 12 parecidos que se compran hoy; nada del
producto oculto),
`create_public_online_order_with_access`,
`get_public_online_order_by_access_token`,
`issue_public_online_order_return_access_v1` (2026-11-15, `SECURITY DEFINER`:
la vuelta de Mercado Pago a una pestaña sin el token cambia su
`preference_id` por un acceso de sólo lectura). Las versiones `_v1` de facetas y
productos siguen por compatibilidad. Detalle en [seguridad](seguridad.md).

## Edge Functions del sitio (`supabase/functions/`)

| Función | Para qué |
|---|---|
| `google-merchant-feed` | feed de productos para Merchant Center (misma proyección pública y regla de impuestos del checkout) |
| `google-product-diagnostics` | revisa cómo se ve una ficha pública desde fuera (con borde anti-SSRF) |
| `google-places-proxy` | autocompletado de direcciones del checkout para visitantes sin cuenta |
| `google-business-reviews` | proxy de la API de Google Business Profile (reseñas) |
| `business-hours-sync` (2026-12-25) | lee qué horario muestra cada lugar y escribe el del ERP donde se puede; conecta la cuenta de la ficha de Google ([horario](horario-de-atencion.md)) |
| `google-public-data-refresh` | anota de qué cliente es cada reseña (`google_reviews`, 2026-12-26) y refresca datos públicos de Google (reseñas, Places) que muestra el sitio (el horario no: lo manda el ERP), y desde el 2026-10-07 dónde está el local (`seo_geo_*`, `seo_address_country_code`) |
| `google-oauth-callback` | conexión Google del ERP (centro SEO, Merchant) |
| `dispatch-storefront-publication` | publicar la tienda desde el editor vía GitHub; **no activa**: falta la GitHub App; su registro (`storefront_publication_*`, 20260728230000) está aplicado desde el 2026-10-14 con el despacho apagado ([publicacion-y-despliegue](publicacion-y-despliegue.md)) |
| `mercadopago-create-preference`, `mercadopago-webhook`, `mercadopago-get-payment`, `mercadopago-refund-payment`, `mercadopago-expire-preferences` | pago con Mercado Pago de punta a punta ([checkout-y-pedidos](checkout-y-pedidos.md)); desde el 2026-12-01 `mercadopago-expire-preferences` también le pregunta a Mercado Pago por los pagos de cada pedido sin pagar cuyo plazo terminó y lo cierra si no hay ninguno (`mercadopago_order_settlement.ts`) |
| `send-transactional-order-email`, `resend-transactional-webhook` | correos del pedido (Resend) y sus eventos |
| `preview-transactional-order-email` | vista previa del correo «va en camino» antes de registrar el despacho: el mismo HTML que mandaría el worker, sin escribir nada (2026-10-13) |
| `website-optimize-image`, `website-remove-background` | imágenes del editor: versión web optimizada y quitar fondo |
| `product-photo-copy` | copia a `vinabike-assets` la foto de un producto guardada con la dirección de otro servidor, con su versión optimizada; la llama la base al guardar el producto, con un boleto de un solo uso (`20261205084500`, [catálogo](catalogo-y-fichas.md)) |
| `web-presence-collect` | lee Search Console (búsquedas, sitemap, inspección de URLs) y Analytics con la cuenta de servicio y guarda las cifras en `web_presence_*`; pg_cron la llama a diario a las 09:23 UTC (`collect`) y cada dos horas (`inspect`, ~80 direcciones) con su secreto desde Vault, y un editor con «Actualizar» (2026-10-14) |

## El build de la tienda (`firebase-hosting-store.yml`)

1. `scripts/sync_seo_index.sh` escribe en `web/index.html` los datos SEO del
   sitio (título, descripción, OG, GA) leídos de la base.
2. `flutter build web --release -t lib/main_store.dart -o build/web_store`.
3. `scripts/check_storefront_bundle_budget.sh` (techo: 6,9 MB crudos, 1,95 MB
   gzip, diferidos 3,5 MB) — falla el build si se pasa.
4. `sync_seo_index.sh --check`: si alguien guardó en el editor durante el build,
   se aborta en vez de publicar mezclado.
5. `scripts/generate_product_seo_snapshots.dart`: HTML por ficha, categoría y
   página, `sitemap.xml`, `sitemap-retirados.xml` (2026-12-11: las fichas
   ocultas que Google todavía muestra, de `get_retired_product_urls_v1` con la
   llave secreta), `robots.txt` y redirecciones de URL viejas
   ([seo-tecnico](seo-tecnico.md)); completa el nodo `BikeStore` (logo, horario,
   devoluciones) y declara la ficha técnica de cada producto ([datos-estructurados](datos-estructurados.md)).
6. Verifica los activos generados, sella la revisión, escribe `release.json`
   (`scripts/write_storefront_release_evidence.sh`), despliega el target `store`
   y comprueba la evidencia en los dos orígenes.

Disparadores: push a `main` que toque `lib/**`, `web/**`, el generador o
`firebase.json`; el cron diario `0 8 * * *` (hora pedida, llega tarde); y
`workflow_dispatch` `[Repo]`.

## En el navegador

Hoy llega el HTML del servidor y sus scripts chicos
([rendimiento](rendimiento.md)). Lo que sigue es la tienda Flutter de reserva:

1. `app.html` muestra el logo mientras `flutter_bootstrap.js` baja
   `main.dart.js` y CanvasKit. La **página instantánea** existe para las rutas
   que el servidor HTML no responde, y hoy responde todas.
2. `lib/main_store.dart` arranca, `WebsiteService` lee
   `get_public_store_data` de la base y `public_store_router.dart` resuelve la
   ruta. Hasta el 2026-12-31 pasaba antes por un caché de Cloudflare
   (`vinabike-edge-cache`), que nadie leía (R-199).
3. GA4 recibe `store_ready` ([medicion](medicion.md)).

## En el código y la base

- Tienda: `lib/public_store/` (páginas, servicios, rutas, tema). Editor:
  `lib/modules/website/` (páginas de administración, servicios, modelos de
  bloques). Las dos comparten `packages/vinabike_public_core/lib/shared/models/public_product_visibility_policy.dart`.
- Núcleo compartido (2026-10-04): `packages/vinabike_public_core/lib/`, Dart sin
  Flutter. Las rutas viejas en `lib/` son una línea que lo reexporta; el código
  nuevo importa el paquete. Servidor HTML: `services/storefront_html/`
  (`storefront_handler.dart` rutas, `catalog_page_*.dart` y
  `product_page_*.dart` páginas, `site_layout.dart` encabezado y pie,
  `storefront_script.dart` carrito y medición, `page_copies.dart` las páginas
  ya armadas que entrega de memoria mientras
  `get_public_storefront_change_stamp_v1` no se mueva
  ([rendimiento](rendimiento.md#borde-y-datos)), `tool/parity.py` comparación
  con Flutter).
- Guardado del editor: `WebsiteSaveCoordinator` (un solo «Guardar») →
  `WebsiteService`.
- Cada superficie tiene su fila en `docs/architecture/canonical-ui-surfaces.md`.
