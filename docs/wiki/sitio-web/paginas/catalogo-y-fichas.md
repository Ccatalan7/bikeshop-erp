---
titulo: Catálogo, categorías y fichas de producto
resumen: qué producto sale en la tienda y por qué, cómo se arman categorías, facetas, búsqueda y la ficha pública, y qué pasa con los agotados
fuentes: [repositorio, google-search-central]
archivos: [packages/vinabike_public_core/lib/public_store/models/public_size_guide.dart, lib/modules/inventory/models/product_size_guide.dart, lib/modules/website/catalog/website_catalog_workspace.dart, lib/modules/website/catalog/catalog_web_models.dart, packages/vinabike_public_core/lib/shared/models/public_product_visibility_policy.dart, packages/vinabike_public_core/lib/public_store/models/public_category_route.dart, packages/vinabike_public_core/lib/public_store/models/public_catalog_facets.dart, services/storefront_html/lib/src/catalog_page_model.dart, packages/vinabike_public_core/lib/public_store/seo/public_catalog_seo.dart, packages/vinabike_public_core/lib/public_store/models/public_commerce_product_projection.dart, packages/vinabike_public_core/lib/public_store/models/public_product_seo_copy.dart, lib/public_store/pages/product_catalog_page.dart, lib/public_store/pages/product_detail_page.dart, packages/vinabike_public_core/lib/public_store/utils/public_spec_display.dart, packages/vinabike_public_core/lib/modules/website/models/website_catalog_price_list.dart, services/storefront_html/lib/src/catalog_price_list_view.dart, lib/public_store/widgets/catalog_price_list_view.dart, packages/vinabike_public_core/lib/modules/website/models/website_catalog_guide.dart, lib/public_store/widgets/catalog_collection_guide.dart, packages/vinabike_public_core/lib/public_store/seo/storefront_seo_route.dart, services/storefront_html/lib/src/product_question_view.dart, packages/vinabike_public_core/lib/public_store/models/public_product_question.dart, packages/vinabike_public_core/lib/public_store/models/public_product_model.dart, services/storefront_html/lib/src/product_page_view.dart, services/storefront_html/lib/src/storefront_script.dart, lib/modules/inventory/widgets/product_model_section.dart, lib/modules/inventory/models/product_model_draft.dart, services/storefront_html/lib/src/retired_product_view.dart]
tablas: [products, spec_facts, product_categories, product_url_aliases, website_settings, featured_products, catalog_issue_dismissals, catalog_search_terms, catalog_search_misses, catalog_search_documents, catalog_search_words, product_models, product_model_members]
revisado: 2026-12-31
---

# Catálogo, categorías y fichas de producto

## Lo esencial

La tienda muestra el inventario del ERP: no hay un catálogo aparte. Un producto
sale en la web si **el producto lo permite** y **la política del sitio lo deja
pasar**, y todo consumidor (tienda, snapshots, sitemap, feed de Merchant,
checkout) lo decide con la misma proyección pública `[Repo]`.

## Cuándo sale un producto

**Desde el 2026-10-10 lo decide una sola regla en la base**,
`catalog_product_web_block_v1(producto, política)` (migraciones `20261010010000`
y `20261010020000`). La aplican todas las lecturas públicas
(`get_public_products` y lo que la envuelve: catálogo con filtros, búsqueda,
destacados, feed de Merchant; además el alias de URL y la clasificación de IVA
pública) **y el checkout**, que rechaza un id que la regla no deja vender
aunque llegue directo `[Repo]` `[Prod 2026-10-10]`. El ERP no la vuelve a
calcular: lee su resultado con `catalog_web_items_v1` y muestra el primer
escalón que falla como motivo, en palabras.

**Cómo está armada la lectura desde el 2026-12-04** (`20261204060000`) `[Repo]`
`[Prod 2026-12-04]`. Cada cosa tiene una dueña y las demás la llaman:

| Qué | Dueña |
|---|---|
| Qué se puede mostrar (la regla de arriba más los filtros del pedido: categorías, ids, SKU, tipo) | `catalog_public_eligible_products_internal_v1` |
| Cómo se ve cada producto: nombre, precio y fotos del sitio cuando los tiene, costo en cero | `catalog_public_product_rows_internal_v1` |
| Qué productos calzan con unas palabras y con qué puntaje | `catalog_public_search_hits_internal_v1` |
| El listado: decide si hay búsqueda, ordena y pagina. Sin palabras no llama al buscador | `get_public_products_without_inventory_reservations` |
| La lectura pública: el listado con su disponibilidad (reservas, packs) y la regla de stock del sitio | `get_public_products` |

Las dos primeras son funciones SQL sin `SECURITY DEFINER`, `SET` ni `STRICT` a
propósito: Postgres las integra en la consulta que las llama, como una vista
con parámetros, y lee un producto por su llave o por el índice de su SKU
(`idx_products_tenant_lower_sku`). Ponerles cualquiera de las tres cosas las
vuelve una función que recorre la tabla en cada llamada. Una lectura nueva del
catálogo las llama; no copia sus condiciones.

La escalera, de arriba abajo; el primero que calza es el motivo:

| Paso | Código | Para quién |
|---|---|---|
| Consumible del taller | `workshop_consumable` | nunca sale; un disparador (`zz_guard_consumable_off_web`) rechaza encenderle la web y apaga web, Merchant y WhatsApp |
| Inactivo | `inactive` | todos |
| «Vender en la web» apagado | `web_off` | todos (un solo interruptor: `is_published` y `show_on_website` juntos) |
| Sin IVA clasificado | `missing_tax` | productos (0, 19 o el 0,19 histórico); un servicio no pasa por el carrito |
| Sin precio | `missing_price` | todos, salvo un servicio «A cotizar» |
| Bajo el costo con IVA | `below_cost` | productos con costo, salvo liquidación vigente (`web_clearance_until`) |
| Falta foto / nombre web / descripción / marca | `missing_image`, `missing_web_name`, `missing_description`, `missing_brand` | según los ajustes; foto, nombre y marca sólo productos (foto desde `20261010040000`: `/servicios` es una lista sin fotos) |
| Categoría que no se muestra | `category_hidden` | sólo si el ajuste lo pide |

**Quién decide el estado (2026-12-26, `20261226060000`).**
`catalog_web_states_internal_v1` junta la regla de arriba, lo que hay para vender
y lo que se vende con el plazo del proveedor
(`product_on_order_offer_internal_v1`). La lista del Catálogo y los selectores y
enlaces del editor (`catalog_web_states_v1`, hasta 200 productos) le preguntan a
ella. Antes el Catálogo miraba sólo el stock y el editor sólo el interruptor: 153
productos a la venta salían «Agotado» y 215 que la tienda no muestra se elegían
sin aviso. Ese día la tienda listaba 408 productos y el Catálogo, los mismos
`[Prod 2026-12-26]`. Un producto a la venta sin stock dice «A pedido».

**La foto que falta la saca quien está en el local (2026-12-31,
`20261231610000`).** «Inventario › Fotos para la tienda» trae de a tres lo que la
escalera para en `missing_image` y tiene stock, y «Hoy» lo recuerda con
`store_photos_daily` puesto. Con una hoja blanca debajo, el fondo blanco lo hace la
app; no recorta la pieza ni genera una imagen. La foto entra al momento y sólo si
el producto no tenía. En la misma página, quien manda sube las del local a los
medios del sitio ([contrato](../../../architecture/fotos-de-la-tienda.md)) `[Repo]`.

Estados en el ERP: **En venta**, **Agotado** (se vende, sin stock: la ficha
queda con «Agotado»), **Falta algo**, **Oculto** (apagado o inactivo) y
**Taller** (consumibles). La política del sitio (`website_settings`) quedó así
el 2026-10-10 `[Prod]`:

| Clave | Valor | Efecto |
|---|---|---|
| `product_visibility_stock_policy` | `available_only` | los listados muestran sólo lo que tiene stock; la ficha del agotado sigue |
| `product_visibility_search_out_of_stock` | sin fijar (`offer`) | una búsqueda ofrece «Incluir agotados» (2026-10-24); `hide` la cierra |
| `product_visibility_require_image` | `true` | un producto sin foto no sale |
| `product_visibility_include_uncategorized` | `false` | |
| `product_visibility_require_visible_category` | `false` | la categoría del menú no decide qué se vende |
| `product_visibility_require_web_name` | sin fijar (no) | se dejó apagado: el único a la venta sin nombre web se lee bien con el del ERP |

Cifras del 2026-10-10, después de lo aplicado abajo `[Prod]`: 428 productos en
venta (y 3 kits), 755 agotados, 225 «falta algo», 50 ocultos, 157 del taller;
54 servicios publicados. El listado público sigue en ~70 ms.

**Cerrado 2026-10-10 — los consumibles del taller se vendían.** La excepción
del stock (`track_stock = false` pasa siempre) servía a los servicios, pero un
consumible tiene `track_stock` forzado a `false` y salía listado con carrito
(100 el 2026-10-09). Ahora la regla los para antes de mirar el stock, el
disparador impide volver a marcarlos y el checkout los rechaza. La excepción
sigue existiendo para productos sin control de stock que no son consumibles.

### Lo aplicado con el catálogo nuevo (2026-10-10)

Todo desde la pantalla, como lo haría una persona `[Prod 2026-10-10]`:

- **Servicios duplicados fuera de la web:** Sangrado (queda Purgado),
  Instalación de cámara (queda Cambio de cámara $1.990), Servicio de mazas
  (queda Mantención de maza), Inflado de rueda $0 (queda Presión), Tubeless
  Bettabikes y Mecánica básica/media/mayor. **Publicada** la Mantención Full
  hidráulicos $90.000. **«Desde $1.000»** en Instalación de piezas o partes.
  Arriendo de bicicleta quedó como estaba.
- **Corrección 2026-11-22: Viñabike no arrienda bicicletas.** «Arriendo de
  bicicleta» (NNV11, $5.000) venía del catálogo antiguo (creado el
  2023-12-12) y salió a la web el 2026-10-06 con los 62 servicios de la lista
  de precios. El 2026-10-10 quedó «como estaba», anotado como decisión
  pendiente en una tabla del wiki que el dueño nunca leyó. Google la indexó y
  la mostró en el puesto 7 para «arriendo de bicicletas viña del mar»: 39
  apariciones y 4 clics del 14 al 20 de noviembre, y en el mapa de Google
  Viñabike salía con «Su sitio web menciona arriendo de bicicleta». Los
  clientes escribieron por WhatsApp para arrendar. El dueño: «esa weá nada
  que ver… si esa weá no la hacemos nosotros». El equipo la sacó de la web
  el 21-nov; el 22-nov quedó inactiva, y su categoría pasó a llamarse
  «Armado», y se pidió a Google que la quite (Search Console › Eliminaciones) `[Prod 2026-11-22]`. **La regla:** un servicio que la tienda
  quizá no da no se publica a la espera de una decisión; se deja fuera de la
  web y se le pregunta al dueño en la conversación, no en una tabla.
- **IVA 19 %** a los 19 productos marcados sin clasificar (repuestos comunes).
- **GTIN:** 175 SKU que son códigos de barras reales copiados al GTIN (se
  pueden deshacer); 2 descartados por ser el código de muestra «6901234…».
- **Archivadas** 7 fichas que no eran productos (nombres de proveedor y
  gastos), sin uso en compras, ventas ni taller.
- **Destacados por ventas**, uno por categoría antes de repetir (16 elegidos),
  y el bloque «Productos Destacados» de la portada pasó de «Manual» (4, dos
  agotados) a la fuente «Destacados»: muestra los 6 primeros a la venta y, si
  uno se agota, entra el siguiente solo.
- **Un destacado nuevo pasa por la regla** (`20261010060000`, revisión de
  Codex): si dejó de venderse entre abrir la pantalla y tocar «Agregar», la
  base no guarda nada y dice cuál y por qué. Los que ya estaban se conservan
  aunque hoy no pasen (la portada los salta y vuelven solos); un consumible
  sale siempre. Los 16 de producción estaban a la venta ese día `[Prod
  2026-10-10]`.
- **La marca está en el nombre** (2026-10-11, `20261011010000`–`030000`):
  aviso nuevo de «Por resolver» con un toque y deshacer. Salta cuando un
  producto a la venta no tiene una marca real enlazada y el nombre que ve el
  cliente nombra exactamente una (palabra entera, no después de «para»,
  «compatible con», «tipo» o «réplica», y sin las marcas que son palabras
  comunes del catálogo: «Doble», «PRO», «Velo»); no pisa una marca escrita
  que diga otra. Aplicado con la pantalla: las 2 llantas Vision que tenían de
  marca a su distribuidor (Google las marcó sin
  identificador) y 39 productos con la marca escrita a mano pero sin enlazar
  (Shimano, ZTTO, Maxxis, Bucklos, SunRace…), que el filtro de marcas de la
  tienda no encontraba. «A la venta sin marca» bajó de 111 a 73 `[Prod
  2026-10-11]`. Una cámara («…(NO ES EXACTAMENTE LA MISMA: 1.50X2.2
  ORNATE)» en su nombre del ERP) mostró por qué la regla lee sólo el nombre
  que se ve: una nota de inventario no es la marca de la ficha. Después de la
  revisión de Codex (`20261011040000`, sin P0): deshacer sólo vuelve a una
  marca global o del tenant y si nadie cambió ni el enlace ni el texto; el
  comando pide lo mismo que la lista (un producto que hoy se vende); el «para
  …» se mira sobre el texto sin puntuación («compatible con: Shimano»); el
  texto pierde los acentos («Ohlins» = «Öhlins»), y sólo se sugiere una marca
  que algún producto de la tienda ya usa, para que una marca que es una
  palabra («One», «Race») no salte sola. Destacados toma los productos
  pedidos (`FOR SHARE`, antes que su candado: `20261011050000`) mientras
  comprueba y guarda. Aceptado en la segunda pasada, con su motivo: deshacer
  recibe el recibo de la pantalla, pero no permite nada que la ficha del
  producto no permita ya; la primera ficha de una marca nueva se enlaza a
  mano (después la regla la sugiere); una marca en uso que también es palabra
  puede sugerirse, y cada fila muestra «X → Y» antes del toque; si la política
  o la categoría cambian justo al guardar un destacado, la portada lo salta al
  leer.
- **El cliente nunca ve a quién le compramos** (2026-12-04,
  `20261205030000`). El coworker vio en la vitrina del inicio una luz con su
  proveedor como marca, y el dueño: «el cliente no puede saber» de qué tienda
  o importadora viene un producto. Medido ese día: 123 productos con un
  proveedor de marca (114 por la fila de marca, casi todas globales), 65 con
  él en el nombre (34 a la venta) y 7 en el nombre web `[Prod 2026-12-04]`.
  **Cómo se filtró:** la regla era una lista fija de cinco palabras en el
  código de cada pantalla (`isPublicProductBrand`), y la vitrina
  (`website_products_view.dart`), hecha después, dibujaba la marca tal como
  estaba escrita; los proveedores locales no estaban en ninguna lista. **Ahora
  vive en la base**, para todos los caminos (tienda, búsqueda, Merchant,
  catálogo de WhatsApp, presupuestos): `trg_products_keep_suppliers_private`
  quita al guardar un producto, de todo texto que lee un cliente (nombre,
  nombre web, descripciones, SEO, Merchant, WhatsApp, modelo, términos de
  búsqueda, etiquetas), el nombre y los «otros nombres» de cada proveedor que
  le ha vendido productos a la tienda (con y sin espacios, con o sin tildes) y
  las tiendas en línea conocidas; marca, fabricante, marca de Merchant y
  enlace a `product_brands` que son sólo un proveedor quedan vacíos. Las
  palabras salen de la tabla `suppliers` (`private.supplier_words_v1`), así
  que **ningún nombre de proveedor se escribe en el repositorio**, que es
  público. Del nombre se deduce también la palabra propia cuando lo demás es
  de tienda («X Bikes», «Bicicletas X», «X Imports»), salvo que esa palabra
  sea una marca del catálogo; «X Chile» no se acorta nunca, porque así se
  llaman los representantes de una marca y acortarlo borraría la marca de
  todo el catálogo. Los proveedores de servicios (luz, banco, correo) no
  cuentan: sus nombres son palabras comunes. **Excepción:** un proveedor cuyo
  nombre es también la marca de lo que vende se marca en su ficha del ERP,
  «Su nombre es también una marca» (`suppliers.is_also_brand`); ese día se
  marcaron cuatro, y un distribuidor de repuestos genéricos que aparecía de
  marca en productos sin proveedor quedó oculto. Cambiar el nombre, los
  otros nombres o ese interruptor limpia al tiro lo que ya lo nombraba
  (`private.clean_supplier_words_v1`); un guardado que no cambia texto no
  calcula nada, y uno que sí, ~3 ms `[Prod 2026-12-04]`. Un nombre que es
  sólo un proveedor no se puede escribir («escribe qué es»); los tres que ya
  existían quedan, fuera de la web, hasta que alguien los nombre. Lo que
  decían los 229 productos que la regla podía tocar quedó en
  `private.products_supplier_text_archive_20261205`; la limpieza cambió 183
  y después la búsqueda de cada proveedor devolvió cero productos `[Prod
  2026-12-04]`. La dirección `/productos/<slug>/<sku>` se arma del nombre en
  cada visita y la vieja redirige, así que el enlace tampoco lo nombra.
- **Las fotos de producto viven en nuestro almacenamiento** (2026-12-05,
  `20261205084500`). Quedaban 25 productos (11 a la venta) con la foto en el
  servidor de AliExpress: quien la abría veía de dónde se compró, cargaba en
  220 px y se iba a perder el día que ese servidor la borrara. Se creaban así
  al leer una factura: el ERP guardaba la foto de la factura con su
  dirección. **Ahora la base revisa cada foto de producto al guardarse**,
  en las siete columnas de foto y la escriba quien la escriba. Si es de otro
  servidor, anota una copia (`private.product_photo_copies`) y llama a la
  función `product-photo-copy` con un boleto de un solo uso. La función baja
  la original: quita el sufijo de tamaño del CDN y pide JPEG sin comodín,
  porque con `*/*` ese servidor entrega un WebP recomprimido. La sube con su
  versión optimizada (JPEG, 1200 px, calidad 80, como las fotos que sube el
  ERP) a `vinabike-assets/inventory/products/{main,optimized}/<taller>/`,
  nombrada por su contenido, y pone la copia donde estaba la dirección
  ajena. La dirección original queda en `products.image_source_url`, que ningún
  cliente lee: el buscador de duplicados del ERP la usa para reconocer el
  producto en la próxima factura. Las 25 quedaron copiadas en 2 s (23 JPEG
  originales, 2 que en origen eran WebP) y la portada ya no carga nada de
  AliExpress `[Prod 2026-12-05]`. **Desde el 2026-12-14 hacen fila**
  (`20261214234000`): salen de a dos, la principal primero; la misma foto en
  varias tallas se baja una sola vez; la que se cortó la recoge la pasada de
  cada minuto (trabajador `product_photos`) y la que falló porque el otro
  servidor no respondió se reintenta a los 5 minutos, 30, 2 horas y 12. La
  copia de la foto principal llena también `image_url_optimized`: sin ella, la
  tarjeta baja la original (3,5 MB) hasta que exista su copia chica. Antes de
  eso, 48 de 61 fotos de una publicación quedaron a medias (R-92). Sus copias
  de 400 y 800 px (`public_image_thumbnails`) se rehacen en la próxima
  pasada del flujo de la tienda, que ve la firma nueva.

## Agotados

Desde el 2026-09-23 una ficha agotada **sigue existiendo**: la página abre con
«Agotado», su JSON-LD dice `OutOfStock` y sigue en el sitemap; sólo los listados
la esconden (migración `20260923210000`; recuperó la ficha de 756 de 901
agotados) `[Repo]`. Antes, un producto que se agotaba desaparecía del build y su
URL moría; para Google eso es perder la página, no «sin stock». Google prefiere
la misma URL con la disponibilidad correcta `[GSC]`.

**Agotado pero lo trae el proveedor: se compra con su plazo** (desde el
2026-11-20, `20261120210000`). El dueño, al ver la tienda con «A pedido» en
cada tarjeta: «habíamos quedado en que lo de a pedido iba a ser súper sutil…
simplemente ponerlo bajo otros plazos de entrega nomás. No decir directamente
que es a pedido, eso ahuyenta mucho a los clientes» y «sí, vende lo a pedido
con plazo y compra directa, y publícalo» `[Dueño]`. Hasta ese día (desde el
2026-11-03) la ficha decía «● A pedido» y «Lo pedimos para ti: llega en …», la
tarjeta y el buscador la marcaban «A pedido» y sólo se cotizaba, con cuenta.
Ahora:

- **Una regla dice qué se vende así y cuánto**
  (`product_on_order_offer_internal_v1`): «Se vende a pedido» activo con
  proveedor y plazo y, si el proveedor tiene lector de catálogo (MKR), su
  lectura de menos de 3 horas. Se vende lo que el proveedor tiene menos lo que
  se le deja, menos lo vendido que no ha llegado (mientras su pedido al
  proveedor no sale y 2 días después de enviado, `20261122010000`). Al
  proveedor se le dejan 5 en lo de hasta $200.000, así que tiene que tener 6 o
  más. En lo que pasa de $200.000 se le deja 1 (`20261124230000`), así que
  basta con 2. El tope por compra es de 5 hasta $50.000, 3 hasta $200.000 y 2
  sobre eso. Sin lector, sólo el tope. Lo que el
  proveedor ya no tiene sale de los listados y pasa a cotizarse (salvo que su
  ficha diga que no se ofrece). Medido al desplegar: de los 131 a pedido, 4
  tenían menos de 6 en MKR `[Prod 2026-11-20]`.
- **Por qué se resta lo vendido y hasta cuándo:** el archivo de MKR es sólo
  lectura. Una compra en la tienda no le reserva nada a MKR, y su stock baja
  recién cuando se le hace el pedido: «Enviar al proveedor» desde Pedidos web,
  con el PDF por WhatsApp a su vendedor y el clic del equipo. Mientras tanto la
  tienda resta lo que ya vendió, sin plazo, y 2 días más después de enviado,
  que es lo que MKR tarda en descontarlo de su archivo. Hasta el 2026-11-21
  eran 2 días contados desde la venta: un pedido que no salía en ese tiempo
  volvía a ofrecer esas unidades contra una lectura que no las descontó, y
  sólo protegía el colchón de 5.
  Medido el 2026-11-21:
  - la rodillera 3DF S/M tiene 46 en MKR y se vende hasta 3 por compra;
  - la última lectura tenía 16 minutos;
  - no había entrado ningún pedido web desde el 11-nov.

  `[Prod 2026-11-21]`
- **Horquillas RockShox (2026-11-24).** El dueño: «la idea es publicar las que
  tenemos acceso por api, las rockshox» `[Dueño]`. Se publicaron a pedido (MKR,
  3 a 5 días) las 23 horquillas completas que MKR tenía con stock, de la Judy
  Silver a la BoXXer. Precio: el sugerido de MKR terminado en 990. La excepción
  son las dos Lyrik Ultimate que Rideshop vende con la oferta de MKR traspasada:
  ahí van $5.000 bajo Rideshop. Rideshop compra a MKR y usa sus códigos (la
  Lyrik de $594.990 es `SR06441`), así que se compara por código de barras
  leyendo `/products/<handle>.js` de su tienda. Ninguna otra tienda chilena
  vendía Judy, Recon ni Reba completas (Better Bike, Tienda Ride, Oxford,
  Falabella, Sodimac). Una BoXXer Ultimate se agotó en MKR entre la selección y
  la escritura: se relee el archivo justo antes de escribir.
  - **Con la regla de 6 se vendían 2 de 23** (las Reba Gold Remote de 110 y
    120 mm), porque MKR tiene de 1 a 8 unidades de cada horquilla. El dueño
    aprobó dejarle 1 al proveedor en lo caro («sí, vende las horquillas con
    2», `20261124230000`). Ese mismo día quedaron 17 a la venta y en la
    categoría, de a 1 o 2 por compra. Las 6 que MKR tiene de a una (Judy, Domain
    RC, las dos SID SL Select sin remoto, ZEB y BoXXer Ultimate) tienen página
    con precio y se cotizan (`OutOfStock`), pero no salen en la categoría.
  - **Ficha técnica.** «Horquillas» no tiene plantilla por categoría
    (`category_tech_mappings`): una horquilla nueva no recibe sola la ficha
    `fork`. Se le asigna con `assign_product_spec_template_v1` y después se
    llena. Para estas fueron 300 datos con
    `scripts/inventory/fill_expert_values.py`, tanda
    `rockshox-mkr-2026-11-24`. Salen del nombre de pieza SRAM y de la
    descripción de MKR, y lo dudoso quedó vacío: barras de la Reba y largo
    eje-corona salvo la Lyrik de 37. La tanda se deshace con
    `discard_product_spec_expert_batch_v1`.

  `[Prod 2026-11-24]`
- **Cassette SRAM XS-1270 (2026-11-27).** El dueño, al ver su diapositiva
  sin destino: «dejalo como producto por endpoint… como lo hicimos con muchos
  productos de MKR» `[Dueño]`. Se publicó a pedido (MKR `SRM00315`, 3 a 5
  días) el Eagle Transmission XS-1270 de 12 velocidades, 10-52T, el que monta
  en núcleo HG. Precio $223.990: $5.000 bajo Rideshop, que lo vende a
  $228.990 con el mismo código de barras, y 21 % de margen sobre la oferta
  del día de MKR con IVA. «Cassette» sí tiene plantilla por categoría, así
  que la ficha llegó sola y se llenó con nueve datos (tanda
  `sram-xs1270-mkr-2026-11-27`): núcleo HG, 12 coronas de 10 a 52, cambio
  T-Type y anillo de cierre incluido `[Prod 2026-11-27]`.
- **Mazas SRAM y e*thirteen (2026-12-14).** El dueño, para potenciar las mazas:
  «revisen las masas que son las SRAM y las E13… quiero que las publiques en la
  página» `[Dueño]`. De todas las que trae el archivo del proveedor, tres
  tenían stock: la delantera SRAM 716 Boost 15×110 (`SR01637`, 10), la trasera SRAM 746
  Boost 12×148 XD (`SR01639`, 8) y la trasera e*thirteen Race 12×157 XD
  (`ETH00002`, 1). Precios $82.990, $144.990 y $227.990: de $3.000 a $5.000
  bajo Rideshop, que vende las tres con el mismo código de barras, y 20 a 21 %
  sobre el costo del día. Las SRAM se compran con su plazo, hasta 3; la
  e*thirteen sólo se cotiza, porque la regla le deja 1 al proveedor. Van en
  «Mazas», que sí tiene plantilla por categoría (`hub`); 50 datos, tanda
  `mazas-sram-e13-2026-12-14`, con las medidas de la hoja de armado de SRAM y
  las que la e*thirteen trae impresas `[Prod 2026-12-14]`.
  - **Las fotos del archivo pueden ser muy chicas** (300 px las dos SRAM). Se
    buscó la misma foto de estudio en grande y se comprobó que era la misma por
    la posición de las pestañas.
  - **La descripción del proveedor puede ser de otra versión:** decía 329 g para
    la e*thirteen de 157, que es el peso de la de 148; el fabricante da 377 g.
    Un dato de la descripción se cruza con la página del fabricante.
- **El costo de lo que se vende a pedido es el de la última lectura**
  (`20261214100000`, 2026-12-14). Antes quedaba en el del día en que se
  publicó, y la regla que no vende bajo el costo comparaba con ese número
  viejo: dos productos se vendían bajo el costo desde que al proveedor se le
  acabó la oferta. Ahora, si el costo de hoy pasa al precio, el producto sale de
  la venta solo (`below_cost`) hasta que alguien le ponga precio. Eso lo hace
  la inspección nocturna (`docs/development/INSPECCION_DEL_ERP.md`, «Todas las
  noches») `[Prod 2026-12-14]`.
- **En la tienda se ve como lo que hay:** la tarjeta y el buscador sin
  etiqueta; la ficha con «● Despacho en 3 a 5 días hábiles» (en verde, como
  «En stock»), cantidad, «Agregar al carrito» y «Comprar ahora» hasta el tope;
  el carrito y el checkout con «Despacho en …» en cada línea, la entrega
  estimada con ese plazo sumado y un recuadro «Plazo de entrega» antes de
  pagar (el plazo en días hábiles y que si no se cumple se devuelve el 100 %).
  La palabra «a pedido» no aparece en ninguna página, correo ni PDF del
  cliente; en el ERP sigue, porque es la del equipo `[Repo]`.
- **Google** sigue leyendo la verdad: el JSON-LD dice `BackOrder` y el feed de
  Merchant lo manda como `backorder` con `availability_date` (el plazo máximo
  en días hábiles). Sólo entra al feed lo marcado «Google Merchant» en su
  ficha: 2 de los 131 al desplegar `[Prod 2026-11-20]`.
- El pedido, el pago, el aviso al equipo, el borrador al proveedor y la venta
  al llegar están en [checkout y pedidos](checkout-y-pedidos.md#compra-directa-con-plazo).

**Qué agotado se cotiza** (`20261103070000` y `080000`, en vivo desde la
1.0.46 del 2026-11-03: Cloud Run `storefront-html-00106`,
`core-676f292a7913.server-fd21b414fa18`; ese día el cambio Shimano Altus
agotado ofrecía «Cotízalo a pedido» y el neumático Arisun agotado no
`[Prod 2026-11-03]`): no todos. El dueño, 2026-11-03: «hay productos que están agotados
en nuestra base, y que es muy probable que nunca más los vayamos a encargar…
que todos… estén disponibles para agregarse a cotización, es muy probable que
los rechacemos todos» `[Dueño]`. Decide primero la ficha del producto
(«Cuando no hay stock»: se cotiza, a pedido o no se ofrece) y, si no decide,
su marca: se cotiza si está en «Marcas que se cotizan sin stock» de Ventas ›
Cotizaciones › Ajustes (`customer_quote_sold_out_brands`). Lo que no se ofrece
dice «Agotado», «NO DISPONIBLE» y sólo recibe preguntas. El servidor HTML lo
lee con `get_public_sold_out_offers_v1` (una lectura por página o listado, para
todos los bienes, en stock también, porque la cotización la usa más allá del
stock; nunca dice el proveedor) y lo deja en la fila como `sold_out_offer`
(`on_order` o `quote`) y, a pedido, `on_order` con el plazo; si la lectura
falla, ningún agotado se ofrece `[Repo]`. La selección inicial del dueño son
marcas reconocidas que varios distribuidores traen (Shimano, SRAM, KMC,
SunRace, Suntour, Maxxis, KENDA, CST, Continental, Hutchinson, Vittoria, WTB,
Mavic, Novatec, Alexrims, Weinmann, Tektro, Formula, FOX, RaceFace, PRO,
Topeak, Pedros, Weldtite, Finish Line, Squirt, Liqui Moly, Unior, IceToolz,
Merida, Giant). Medido el 2026-11-03: de los 766 agotados publicados la lista
ofrece 163; de los 603 que quedan fuera, 551 vendieron una unidad o ninguna en
12 meses, y los 29 que vendieron tres o más son consumibles baratos (cámaras,
parches, pastillas, lubricante) que se reponen como stock, no se cotizan
`[Prod 2026-11-03]`. **Desde el 2026-11-20 lo a pedido entra a los
listados** (`20261120140000`): la categoría, sus filtros y los conteos de la
búsqueda lo suman después de lo que hay en stock (orden: en stock, a pedido y,
en una búsqueda ampliada, agotado); «Disponibles» del visitante sigue
mostrando sólo lo que hay. `get_public_products` (carrito, destacados, ficha,
Merchant) no cambió. Los primeros fueron 25 productos de MKR y dos del local
(eje VP 68/118, llanta U32 27.5), a 3–5 días; en vivo, «Protectores» lista
las rodilleras Leatt a pedido al final `[Prod 2026-11-20]`. **Desde el
2026-12-14 una categoría muestra primero lo suyo** (`20261214110000`): lo que
hay, después lo que llega con plazo, y recién después lo de sus subcategorías
en ese mismo orden. Antes iba todo por nombre y «Mazas» abría con 11 ejes
(«Eje» va antes que «Maza»), con las mazas SRAM en la segunda página. Una
subcategoría que el menú no muestra («Mazas / Maza») cuenta como la categoría
misma. Sólo en el orden de siempre: una búsqueda va por relevancia, y por
precio o recientes manda lo que el cliente eligió. Ese día eran 9 categorías
con productos propios y de abajo `[Prod 2026-12-14]`. La misma migración
sacó de la lista de compras lo a pedido que nunca se compró para tener
`[Prod 2026-11-20]`; esa lista se retiró el 2026-12-16 y «Lo que no puede
faltar» no propone nada por estar en cero.

**La vitrina del inicio vende lo mismo que el carrito (2026-11-30).** Dos
tropiezos salieron al dibujarla con los datos reales, y los dos se arreglaron
antes de publicar.

- **Lo que muestra la vitrina.** `get_public_showcase_products_v1` muestra
  sólo lo que el carrito vende hoy:
  - lo que tiene stock;
  - lo que no lleva control de stock;
  - lo que se vende a pedido según la regla de arriba (`20261130240000`).

  Un «Se vende a pedido» que el proveedor hoy no tiene sólo se cotiza, y la
  vitrina no lo muestra. Ese día eran 17 de 165: una Freestyle 7 amarilla,
  horquillas RockShox, cadenas SRAM y guantes Leatt `[Prod 2026-11-30]`.
- **«Sólo disponibles» en las páginas de bloques.** En el inicio y las
  páginas del editor, esa regla (`available_only`) sacaba también lo que se
  vende a pedido. Lo hacía aunque el catálogo lo listara y el carrito lo
  vendiera. La pestaña «Bicicletas» quedaba vacía, porque todas las Royal
  Baby se venden así. Ahora `PublicProductVisibilityPolicy.allowsProduct`
  recibe `soldOnOrder`, que es verdadero cuando la fila trae su `on_order`
  comprable (`pageRowSoldOnOrder` en `home_page_model.dart`), y lo deja pasar
  `[Repo 2026-11-30]`.

### Ocultos a propósito: 410, parecidos y su mapa (2026-12-11)

Un agotado se queda en Google con «Agotado». Uno **oculto a propósito**
(inactivo, o «Vender en la web» apagado) es otra cosa: el taller decidió que
no se vende en la web. Hasta el 2026-12-11 su ficha respondía 404 con
`noindex` y salía del sitemap, pero Google sólo se enteraba al volver a
pasar. El 2026-12-11 había 150 productos con stock ocultos (332 unidades,
$5,3 millones a precio de venta), escondidos por los coworkers en tres tandas
en horario de taller (63 el 21-nov, 27 el 26-nov y 38 el 5-dic); el dueño
cree que por stock mal contado. 28 de las 35 fichas en 404 que Google mostró
en 28 días eran de esos productos, y la horquilla XCT30 (H616), oculta el
21-nov, seguía en Google el 11-dic `[Prod 2026-12-11]` `[Dueño 2026-12-11]`.

Lo que se hizo, con el «perfecto, hazlo» del dueño `[Repo]` `[Prod 2026-12-11]`:

- **Cuándo y por qué** (`20261211201500`). `products.web_hidden_at` lo
  escribe el disparador `zzz_products_web_hidden_track` cuando el producto
  deja de estar activo, publicado y en la web; `web_hidden_reason`
  (`stock_wrong` o `not_for_web`) lo pone quien oculta en la misma escritura.
  Al volver a mostrarse se borran los dos. El disparador va último por nombre
  para ver la fila después de `zz_guard_consumable_off_web`, que apaga la web
  de lo que pasa a consumible. Los ya ocultos no se reescribieron: tocar sus
  filas despierta la sincronización de WhatsApp, la publicación de la tienda y
  los avisos del ERP; para ellos la fecha es su último cambio.
- **La ficha responde 410** («Este producto ya no está a la venta en la
  web», `retired_product_view.dart`): «ya no existe» saca la dirección en
  días, donde un 404 se reintenta por semanas. Debajo van hasta 8 parecidos
  que se compran hoy, las mismas tarjetas de «Relacionados», y un botón a la
  categoría. Si el producto existe pero falla otro escalón de la regla (foto,
  precio, IVA), responde 404 con los parecidos, porque puede volver; un código
  que no existe sigue con el 404 de siempre. La lectura es
  `get_public_retired_product_v1`, que no devuelve nada del producto oculto:
  ni nombre, ni precio, ni stock.
- **Parecidos: primero con stock, después a pedido** (`20261211214500`). La
  primera versión ofrecía sólo lo con stock, y dejaba vacía justo la ficha
  de H616: de las 31 horquillas a la venta en la web **ninguna** tenía stock,
  todas se compran a pedido con su plazo, y el listado de Horquillas mostraba
  13 `[Prod 2026-12-11]`. Ahora se toman los de `get_public_related_v2` sin
  «complementos», que es lo mismo que ofrece «Relacionados» de una ficha
  visible: primero los con stock y después los que el carrito vende con plazo
  (`purchasable`). Uno agotado que sólo se cotiza no va. H616 ($89.990)
  ofrece 6 horquillas RockShox de $436.990 a $685.990. El orden ya castiga
  el precio: un parecido a más de 4 veces resta puntos. Pero las 8
  horquillas web bajo $200.000, entre ellas las Suntour XCT DS 27.5
  ($99.990) y XCM 29 ($110.000–$120.000), que serían su reemplazo, están
  agotadas y sin plazo: sólo se cotizan `[Prod 2026-12-11]`. Con plazo o
  con stock aparecen solas. En una muestra de 60 fichas retiradas, 28 no tienen
  ningún parecido comprable: un cassette de 12v no reemplaza a uno de 9v, y
  Caramayolas o Reflectantes no tienen nada a la venta. Ahí queda el botón.
- **El botón no lleva a una categoría vacía** (`20261211223000`). La lectura
  sube desde la categoría del producto hasta la primera publicada cuyo
  listado muestra algo hoy, con lo que se vende a pedido (la misma
  `get_public_products_faceted_v2` de `/productos/categoria/<slug>`). Sin
  ninguna, lleva a `/productos`. La botella AE0305 (Caramayolas, vacía)
  lleva a Accesorios `[Prod 2026-12-11]`.
- **Un mapa aparte para que Google pase pronto**: `sitemap-retirados.xml`
  ([SEO técnico](seo-tecnico.md#sitemap)), 111 fichas el 2026-12-11.
- **En el ERP, ocultar con stock pregunta por qué** (`20261211233000`,
  `20261211234500`; lienzo «Ocultar de la web sin perder Google», aprobado
  por el dueño el 2026-12-11). Los 150 se ocultaron de a uno, segundos o
  minutos aparte (62 el 21-nov entre 11:46 y 15:08, 38 el 5-dic en 20
  minutos): el compañero buscaba cada uno en el local y, al no encontrarlo,
  lo ocultaba `[Prod 2026-12-11]`. Ahora, al apagar «Vender en la web» con
  stock, la misma fila se abre con el motivo:
  - «Stock mal contado» (el de partida) trae el conteo: «Corregir stock» es
    el ajuste por conteo de Inventario, con su asiento, y el producto sigue
    a la venta (agotado, a pedido o con su stock real) y en Google. Un
    conteo se aplica sólo si el stock sigue siendo el que la persona vio:
    el mismo envío dos veces no cuenta dos veces. Al quedar en 0, sale en
    «Lo que no puede faltar» si es algo que el taller usa siempre.
  - «Ocultar igual» y «No se vende en la web» lo ocultan con su motivo
    (`products.web_hidden_reason`): ficha 410 y fuera de Google. La segunda
    muestra los parecidos que verá el cliente.
  - En lote, cada producto con stock trae su conteo, que parte en 0
    (decisión del dueño). La pestaña «Ocultos» del catálogo es «Ocultos con
    stock»: filtra por tanda y motivo, y muestra Google de 21 días y la
    última venta, con el conteo en la misma fila («Corregir y mostrar»). La
    ficha del producto pregunta lo mismo en «Publicado en la tienda online».

## Categorías

- 137 categorías activas, **30 visibles en la tienda** desde el 2026-10-08 (11
  hasta ese día) `[Prod]`. En el ERP la categoría agrupa las líneas del taller;
  en la tienda sólo navega. No publica productos.
- **Cada categoría es una página que Google puede mostrar** para lo que la
  gente busca («neumáticos para bicicleta», «luces para bicicleta»). El
  2026-10-08 se publicaron 19 con al menos 7 productos en stock y búsqueda
  propia: Neumáticos, Llantas, Mazas, Rayos, Tubeless, Pastillas, V-Brake,
  Desviadores, Shifters, Postiza, Motores, Piñones, Tee, Fundas y piolas,
  Luces, Asientos, Pedales, Mantenimiento y Lubricantes. Quedaron fuera
  «Frenos Hidráulicos» (son olivas y mangueras: el título engañaría),
  «Herramientas» (dos categorías con ese nombre: el slug es ambiguo) y las de
  menos de 7 en stock. Publicar no agrega nada al menú (lo arma
  `website_navigation`); suma la página, el sitemap y las subcategorías de su
  madre `[Prod]`.
- **El texto que presenta la categoría** es `product_categories.description`
  («Descripción» de la categoría en el ERP), salvo que el editor ponga uno en su
  portada: se ve bajo el título y es la meta descripción. Las 30 publicadas lo
  tienen desde el 2026-10-08 (antes ninguna; Google leía «157 productos
  publicados en Ruedas de Viñabike.»). Se escribió con lo que hay en stock
  (marcas y medidas reales) y con los servicios del taller que existen.
- **El título por defecto** es «{Categoría} para bicicleta | {tienda}
  {ciudad}» («… de bicicleta» en una categoría de servicios; sin agregado si
  el nombre ya dice bici), desde el 2026-10-08; antes «Ruedas | Viñabike».
  El título SEO de su portada en el editor manda sobre la fórmula
  (`public_catalog_seo.dart`).
- **Qué categorías se publican** (2026-10-25, corrige el criterio del
  2026-10-08 «≥7 en stock y búsqueda propia»): toda categoría del menú del
  encabezado con algo a la venta, también por sus subcategorías. Publicar
  decide el menú, no sólo Google ([rutas](rutas-y-navegacion.md)); con 1 o 2 a
  la venta la página se ve y dice `noindex,follow`, apunta a la categoría
  publicada de arriba y no entra al sitemap. La nota de `Catálogo web ›
  Categorías` nombra las del menú sin publicar y las publica todas con un
  botón; 85 de 147 publicadas ese día `[Prod 2026-10-25]`.
- **Una hija con el nombre de su madre se junta con ella** (2026-11-16, el
  dueño: «sí, arregla las palabras»). Maza (bajo Mazas), Motor (bajo
  Motores) y Herraduras (bajo V-Brake) eran páginas con una parte de lo que
  lista su madre, y competían con ella en Google: /maza 11 apariciones y
  /mazas 19; /herraduras y /v-brake listaban los mismos 6. Se ocultaron (una
  hija oculta sigue sumando sus productos a la publicada de arriba), la madre
  guardó la dirección de la hija como anterior (301) y la hija salió del
  menú. **Sacarla del menú es parte de juntarla:** la nota de `Catálogo web ›
  Categorías` cuenta todo enlace de categoría del encabezado, también los
  ocultos (`loadHeaderMenuCategoryIds` no mira `is_visible`), y su botón
  «publicar todas» la volvería a publicar `[Prod 2026-11-16]`.
- **Parches y Tapabarros se ven desde el 2026-11-16.** Estaban escondidas y
  sus direcciones daban 404 (25 y 23 apariciones en Google hasta julio).
  Tapabarros dice `noindex` con 1 a la venta. Cascos sigue escondida: 13
  productos, ninguno con stock. **Guantes fuera de Google no es una falla:**
  lista 2 a la venta (31 de 34 agotados) y la regla pide 3 `[Prod 2026-11-16]`.
- **Las categorías con la palabra de Google** (2026-11-16): «Botella de Agua»
  se llama **Caramayolas** (la RAE la registra como chilena; «caramayolas» 15
  apariciones), con 301 desde `/botella-de-agua`; Componentes titula
  **Repuestos** (su título de Google ya lo decía; el h1 decía «Componentes»,
  y «repuestos de bicicletas» suma ≈100 apariciones en los puestos 30–48), y
  Lubricantes **Aceites y lubricantes**, con «aceite» en su título de Google
  («aceite bicicleta», puestos 50–73) `[Prod 2026-11-16]`.
- `Catálogo > Categorías > En el sitio` decide si se ve. Cómo se ve —el slug
  público estable, la portada heredada o propia, migas, subcategorías,
  facetas, densidad de la grilla, la foto del menú y la imagen al compartir—
  se edita **sobre su página** («Su página» la abre en el lienzo; desde el
  2026-10-06 ya no hay `Presentación`). «Restablecer» vuelve al diseño
  compartido; nunca despublica `[Repo: website-editor-contract.md]`.
- Facetas: marca y, desde el 2026-09-16, filtros técnicos (válvula, aro,
  velocidades…) cuando la especificación describe al menos el 30 % de la
  colección (`get_public_product_facets_v2`) `[Repo]`. Desde el 2026-10-05 esa
  regla (`offeredPublicSpecFacets`) y la lectura de las filas
  (`PublicCatalogFacetSnapshot.fromRows`) viven en el núcleo y las usan Flutter
  y la tienda HTML. Desde el 2026-10-07, en la tienda HTML, una marca o un
  valor técnico activo que la lectura ya no trae (los otros filtros lo dejan
  sin productos) se dibuja marcado y con 0, para que se vea por qué no hay
  resultados y se pueda quitar; si la lectura de filtros falla, la página
  lista sus productos sin conteos ni filtros y conserva los activos
  `[Repo 2026-10-07]`.
- **Qué categoría abre una URL** (`resolvePublishedCategoryRouteValue`, núcleo,
  2026-10-05): un UUID sólo si está publicada; un slug o alias guardado en
  «Catálogo web» sólo su categoría (si no está publicada o lo reclaman dos, nada
  abre); si no, el nombre o la ruta completa entre las **publicadas**, y dos
  iguales no abren ninguna. Importa porque hay nombres repetidos: «Cambios»
  existe dos veces y «Frenos», «Dirección», «Ruedas» y «Transmisión» también
  como subcategorías de «Servicio» (2026-10-06; «Frenos» son tres) — una
  publicada y las demás no `[Prod 2026-10-06]`. Desde el 2026-10-06 el
  **guardia de enlaces** (`PublicCategoryPublication.allowsHref`, usado por el
  editor al navegar y por las tarjetas de categorías del HTML) aplica esta
  misma regla; antes miraba todas las categorías y rechazaba
  `/productos/categoria/frenos` aunque la página abría `[Repo]`.
- Los conteos de la lista de categorías y «Todas» salen de la misma lectura de
  facetas (filas `category` y `summary`), no de
  `get_public_product_category_counts`: respetan los demás filtros y la regla de
  stock del sitio; «Todas» cuenta también lo que no tiene categoría publicada
  (539 contra 533 sumando categorías, 2026-10-05) `[Repo]` `[Prod]`.
- Un filtro técnico en la URL (`spec.valve_standard=…`, o `s.`) es estado del
  visitante como una marca: `noindex,follow` con la canónica limpia. Hasta el
  2026-10-05 faltaba en la lista y una categoría filtrada así decía
  `index,follow` (`storefront_seo_route.dart`) `[Repo]`.

## Las categorías y `/productos` en el editor

En el editor (2026-12-19), los filtros de Catálogo, medios, bloques, destinos,
pedidos y SEO usan `RowSearch` sobre los datos cargados. Se puede repartir la
consulta entre campos y omitir tildes. La búsqueda pública conserva su propio
motor y sus reglas de publicación. [Repo]

Desde el 2026-10-06 (etapa 3a del rediseño) `/productos` y cada categoría
publicada (30 desde el 2026-10-08; 11 antes) se
editan **sobre su página**, como Servicios `[Repo]` `[Prod 2026-10-06]`:

- La lista «Secciones» muestra la **Portada** (sólo en una categoría), **Todos
  los productos** («del catálogo · N») y **En Google**.
- En la portada se escribe sobre la página. Sin título propio, la página
  muestra el **nombre de la categoría** tal como lo ve el cliente; escribir
  encima le da uno propio y vaciarlo vuelve al nombre. El panel cambia la
  etiqueta, el texto, la foto y su oscurecimiento, el alto, la alineación y si
  se ven las subcategorías.
- En los productos se eligen las tarjetas (editorial, equilibrada, compacta),
  los filtros y la ruta de categorías.
- El nombre, la descripción, la foto de la categoría y sus productos se
  cambian en Inventario («Abrir categorías en Inventario»). Desde la etapa 3b
  la sección de página trae también la **dirección** (slug, las anteriores que
  siguen llevando ahí, aviso si otra categoría ya la usa), **En el menú** (la
  foto del menú desplegable; desde el 2026-10-25 sólo la foto: el riel nuevo
  la muestra tal cual, y oscurecerla, su ancho y dónde va el texto quedaron
  guardados sin control ni lector), **Imagen al compartir** y **Restablecer**; los
  filtros se ordenan con «Subir».
- Lo que no se guardó se ve en la página, pero los enlaces y la dirección
  leen lo guardado.

Las 11 presentaciones de categoría seguían en los valores por defecto el
2026-10-06 (sin título propio ni foto, cuadrícula equilibrada)
`[Prod 2026-10-06]`.

**Una plantilla para todas las categorías (etapa 3c, 2026-10-06)** `[Repo]`:
el aspecto de una página de categoría —alto, alineación y capa oscura de la
portada, tamaño de las tarjetas, los filtros y su orden, la ruta y las
subcategorías— es el de la **plantilla de categorías**, una entrada más del
mismo registro (`@catalog/categories`) que no tiene dirección ni es una
categoría. En el editor, en cualquier categoría, esos controles dicen arriba
«Plantilla · cambia las 11 categorías» y lo que se cambia ahí cambia en todas.
«Diseño propio para Frenos» deja a esa categoría con su aspecto (parte del de
la plantilla, nada salta) y apagarlo la devuelve a la plantilla. Los textos, la
foto, la dirección, el menú y Google siguen siendo de cada categoría. La misma
regla (`withCategoryTemplate`) la aplican la tienda en Flutter, el editor y el
servidor HTML (`drawnCategory`). Una categoría guardada antes conserva su
aspecto sólo si no era el de por defecto: las 11 de producción lo eran, así que
todas siguen la plantilla `[Prod 2026-10-06]`.

## Guía, páginas por medida y cifras al día (2026-10-23)

El dueño pidió que las categorías usen lo que usan las tiendas grandes, no
sólo el marcado («nosotros debemos estar a la altura de grandes empresas»)
`[Dueño 2026-10-23]`. Lo técnico ya estaba (HTML completo, canonical,
`CollectionPage`, `ItemList`, migas); faltaba contenido y estructura, y eso
llevaba pendiente desde el 2026-10-04 (brechas 4 y 6 de
[referentes](seo-de-referentes.md)). Desde este día una categoría tiene, en su
página del editor:

- **Guía y preguntas** (sección propia): título, texto (párrafos separados
  por una línea en blanco), preguntas con su respuesta y un enlace «Para leer
  más» (la guía del taller, un servicio, una página por medida). Se dibuja bajo
  los productos, con las preguntas que se abren de a una y su `FAQPage`
  (Google reserva sus resultados de preguntas para salud y gobierno; Bing y
  los asistentes las leen) `[Repo]` `[GSC]`. Una pregunta sin respuesta o un
  enlace sin texto o destino quedan en el borrador y no se muestran.
- **Páginas por medida o marca**: una página propia para lo que se busca
  («cámaras aro 26», «neumáticos Kenda»), con los productos de la categoría y
  un filtro fijo, en `/productos/categoria/<categoría>/<página>`. Tiene su
  nombre en el enlace, dirección, título, texto, título y descripción en
  Google, «Que Google la muestre» y su propia guía. La categoría las enlaza
  bajo su portada («Por aro: Aro 26 · Aro 29 / 700c»), o a continuación de sus
  subcategorías cuando las tiene, para no sumar otra franja sobre la lista
  (2026-12-28, con 715IND en Componentes); en una de ellas, «Ver
  todo» vuelve a la categoría y el filtro fijo no se ofrece otra vez. Se
  agregan desde los valores reales de la lista (con cuántos productos tiene
  cada uno). **No se generan combinaciones**: cada página es una decisión del
  editor y el resto de las direcciones filtradas sigue `noindex` con la
  categoría como canonical. Con menos de 3 productos la página se ve pero dice
  `noindex` y apunta a su categoría, y no entra al sitemap; la categoría
  filtrada justo por el valor de una página va por 301 a ella, y una página
  borrada o renombrada va por 301 a su categoría `[Repo]`.
- **Cifras al día en los textos de Google**: `{cantidad}`, `{desde}`,
  `{hasta}` y `{marcas}` se llenan con la lista de la propia página cada vez
  que se dibuja, así un precio en el título nunca queda viejo (la lección de
  las guías, donde «Desde $24.990» se cotejó a mano). Si falta una cifra (las
  cuentas no respondieron), la página usa su fórmula en vez de una frase con
  un hueco. El editor muestra qué dice hoy y el centro SEO lee lo mismo
  `[Repo]`.
- **Paginación**: la página 2 en adelante de un catálogo, sin nada más en la
  dirección, es su propia página canónica (`?page=2`) e indexable, como pide
  la guía de paginación de Google; hasta este día decía `noindex` y apuntaba a
  la página 1, así que lo listado sólo ahí llegaba a Google únicamente por el
  sitemap `[GSC]` `[Repo]`.

**Cuidado con el 29 y el 700c.** Son el mismo aro (622 mm): una página «aro
29» lista también los 700c. El nombre la dice («Aro 29 / 700c») y su texto
explica el ancho, que es lo que los separa ([ruedas y
neumáticos](../../compatibilidad/paginas/ruedas-y-neumaticos.md)).

**En vivo desde el 2026-10-23** `[Prod 2026-10-23]`: guía con tres preguntas
en cámaras, neumáticos, llantas, pastillas y rayos, y 12 páginas: cámaras y
llantas aro 29 / 700c, 26 y 27.5; neumáticos aro 29 / 700c, 26, 27.5 y Kenda;
pastillas para freno de disco y zapatas para freno de llanta. Diez son
indexables; cámaras y neumáticos aro 27.5 tienen 2 productos y quedan
`noindex` hasta tener 3. Se escribió como un guardado del editor (registro
entero por `updated_at`, versión «Al guardar · /productos/categoria»), recién
con la 1.0.38 publicada en macOS, Android y web.

**21 categorías más desde el 2026-10-29** `[Prod 2026-10-29]`: guía con tres
preguntas y textos de Google propios en Componentes (lo que se busca como
«repuestos»), Ruedas, Mazas, Frenos, Cálipers, Transmisión, Cadenas, Piñones,
Motores, Volantes, Cambios, Dirección, Manubrios, Horquillas, Accesorios,
Luces, Bombines, Pedales, Asientos, Mantenimiento y Lubricantes. `/productos`
pasó a titularse «Repuestos y accesorios para bicicleta en Viña del Mar».
Se eligieron por las búsquedas que Google ya les mostraba y por tener al menos
3 productos a la venta. Los datos técnicos salen del [wiki de
compatibilidad](../../compatibilidad/index.md) y las palabras, del [taller
chileno](../../compatibilidad/paginas/palabras-del-taller.md). Se escribió con
el mismo modelo del editor (`prepareForSave`, `put`, `encode`, ida y vuelta
idéntica y las 10 entradas no tocadas byte a byte iguales), con compare-and-set
por `updated_at` y dos versiones «Al guardar · /productos/categoria». La razón
para seguir por ahí: las páginas por medida del 23-oct salieron mejor que su
categoría en su primera semana (neumáticos aro 26 en posición 20, llantas aro 26
en 14) contra 27–38 de las categorías generales `[GSC 2026-10-28]`.

**`{desde}` sólo en una categoría de una sola pieza.** Toma el producto más
barato de la lista. En Frenos era una pieza de $300 y el título decía «Frenos de
bicicleta… desde $ 300», y Mantenimiento decía «desde $ 200». En una categoría
que mezcla piezas (las madres, y las que tienen ejes, espaciadores o coronas
dentro) el título va sin precio. Con precio quedan las de un solo tipo:
cadenas, luces, bombines, pedales, cálipers, manubrios, horquillas y
lubricantes. `{marcas}` tampoco sirve cuando casi todo es sin marca: Luces
decía «8 luces… de Giyo» con una sola Giyo `[Prod 2026-10-29]`.

## Servicios: la lista de precios

Desde el 2026-10-06 `/servicios` es una **lista de precios**, no la grilla de
tarjetas con el logo repetido `[Repo]` `[Prod 2026-10-06]`. Lo decide el editor
(`layout: price_list` en `catalog_category_presentations_v1`; los productos
siempre son grilla). **Se edita sobre la página**, como Inicio: en el editor se
elige «Servicios», se toca una sección (Portada, Planes, Todos los servicios,
Cierre) o un texto y se escribe ahí; el panel derecho muestra sólo esa
sección, y «Diseño y Google» guarda la lista o la cuadrícula y lo que ve
Google. Se guarda con el mismo «Guardar» de todo el sitio (ver
`editor-del-sitio.md`) `[Repo]`. Muestra todo en una página:

- **Portada:** título, texto, imagen opcional (sin ella, el color principal
  oscurecido), un botón del editor y la calificación de Google sincronizada.
  - **Una franja baja (2026-11-18):** las migas, el título y el texto a la
    izquierda; la calificación en una línea («4,6 ★★★★★ 43 reseñas en Google»)
    y el botón a la derecha desde 900 px, debajo en tableta y teléfono. El
    dueño, al ver la portada en vivo: «I don't know why the fuck that header is
    so big… make it way more compact» `[Dueño 2026-11-18]`. Medido con la
    misma página: la portada bajó de 398 a 176 px a 1000×608, de 413 a 162 px
    a 1280×720 y de 528 a 259 px en un teléfono de 390 px. A 1000×608 la tabla
    de planes empieza en 331 px en vez de 622, así que los botones de los
    planes se ven sin bajar en 1000×608, 1280×720 y 1440×900. Antes la tabla ni
    asomaba en las dos primeras. Bajaron también los títulos de sección (de 44 a 34 px) y el aire
    sobre ellos (de 80 a 40 px) `[Repo 2026-11-18]`. Las demás portadas ya eran
    bajas: categorías 180 px, contacto 174 y guías 275, a 1280 px
    `[Prod 2026-11-18]`. Es diseño del componente (`catalogPriceListCss` y
    `_hero` de `CatalogPriceListView`), no contenido: no hay control nuevo en
    el editor. Publicada el 2026-11-19 (Cloud Run `storefront-html-00115-lwk`,
    push `077b4b96..12e1c624`) y medida en vivo con los mismos números
    `[Prod 2026-11-19]`.
  - **En el lienzo (2026-11-19):** la página entera de /servicios está en el
    tablero «Servicios: página completa» del lienzo de Claude Design
    «Vinabike.cl con vida». Tiene el encabezado y el pie del sitio, la franja
    baja, los planes, los 51 servicios con su buscador y el cierre, y su CSS es
    el de la página real. Ahí mira el dueño los cambios en vivo antes de que
    se construyan en la tienda: «te dije que hicieras todos los cambios ahí en
    Canvas para que yo los pueda ir viendo en vivo» `[Dueño 2026-11-19]`. El
    lienzo es un dibujo aparte: lo que cambia ahí no está en vinabike.cl hasta
    que se construye y se publica. El tablero se dibujó sin
    estilos el día que se armó: su CSS era un recorte de la hoja del sitio que
    partía cada lista de selectores por sus comas, también las de adentro de
    `:is(…)`, y el navegador botó todo lo que venía después del paréntesis que
    quedó abierto. Se publicó sin mirarlo dibujado y lo encontró el dueño
    `[Dueño 2026-11-19]`. Desde la versión 36 del lienzo lleva la hoja real
    completa de la página (las mismas 890 reglas que lee el navegador en el
    sitio) y se revisa dibujándolo con el motor del lienzo y comparándolo con
    la página en vivo antes de avisar ([estado](estado-y-pendientes.md)).
- **Planes:** los servicios de la categoría elegida (`plans_category_id`, hoy
  «Servicio / Mantenciones»). Lo que incluye cada uno sale de su
  **descripción numerada** (`1) …`, `2) …`; las líneas debajo de un número son
  su detalle). Se marca «La más completa» el que incluye más; no es un
  reclamo, es un hecho del catálogo.
  - **Lado a lado, como los planes de TradingView (2026-11-18):** cada plan
    es una columna (`CatalogPlanTable`). La cabeza, el precio y el botón de
    los cuatro van en las mismas líneas, con un `subgrid` de CSS en el HTML y
    filas de `IntrinsicHeight` en Flutter. Antes eran tarjetas con el botón
    al final de listas de largo distinto: los cuatro «Agendar por WhatsApp»
    quedaban a distinta altura, y el dueño lo encontró «muy feo».
  - **La cabeza:** la palabra con que empiezan todos los nombres va arriba,
    chica («MANTENCIÓN»). El resto es el nombre («Full») y el paréntesis va
    abajo («Bici rígida, frenos hidráulicos»). La marca «La más completa» va
    al lado de esa palabra y no del nombre, así que un nombre largo ya no la
    corta en el borde.
  - **Las filas para comparar** (`plan_rows` de la presentación) se arman en
    el editor, en Planes › «Filas para comparar». Cada fila tiene un nombre
    y, por plan, las líneas de su descripción que van en ella. El texto de
    cada celda es el del servicio; la fila sólo dice dónde va. Un plan sin
    nada en una fila muestra una ✕ con el nombre de la fila (en el teléfono,
    donde cada plan es una franja de borde a borde, esas no salen). Lo que no
    está en ninguna fila va al final de su columna, así que un plan nunca
    esconde una línea. Una fila que ningún plan responde, porque se cambió el
    texto del servicio, no se dibuja.

  Se construyó en la tienda el 2026-11-18: hasta ese día la tabla existió
  sólo en el lienzo de la portada ([marca-y-tema](marca-y-tema.md)). **En vivo
  desde el 2026-11-18** con «publica solo los servicios por ahora»: Cloud Run
  `storefront-html-00114-krt` (`core-aec7a1edd176.server-afa393353dc9`, commits
  `dafac7cd` y `1c2f1d3a`). Las siete filas del lienzo («Regulación de frenos
  y cambios», «Cables nuevos», «Mantención de transmisión», «Limpieza de la
  bicicleta», «Desarme completo», «Los 4 ejes», «Centrado de ruedas») se
  guardaron con el modelo del editor y su guardado con `updated_at`, y ninguna
  línea quedó fuera de una fila `[Prod 2026-11-18]`. La app del ERP de Mac y
  Android que salió antes (1.0.58) no conoce `plan_rows`: si guarda cualquier
  página del catálogo, el registro se vuelve a escribir sin las filas. La web
  del ERP las conserva desde el push del mismo día.
  - **Más pestañas de planes (2026-11-30):** los tres packs de Lo Vásquez se
    crearon como copias de «Mantención Básica» (M001) **con su categoría**, y
    toda la categoría de los planes se dibuja como plan: quedaron mezclados
    con las cuatro mantenciones. El dueño: «porque mierda pusiste todos los
    planes juntos? si lo de lo vasquez va a ser un rato nomás. pon los de lo
    vasquez en un segundo tab» `[Dueño 2026-11-30]`. Se movieron a su
    categoría «Servicio / Packs Lo Vásquez» (`cdbf163c`, orden 0, con la
    frase de la fecha como descripción;
    `scripts/website/campaigns/packs_lo_vasquez_2026_11.category.sql` y su
    reverso). La presentación guarda `plan_tabs`: cada pestaña es una
    categoría, con su nombre o uno propio. Se edita en Planes › «Más
    pestañas de planes» (agregar, elegir categoría, nombre, «Quitar esta
    pestaña»). Sus servicios van en columnas como los planes, sin filas para
    comparar, y salen de la lista de abajo. Con dos pestañas o más, el
    título de la sección pasa a ser las pestañas (`role="tablist"`, flechas,
    Inicio y Fin; el `h2` «Planes» queda para lectores de pantalla) y la
    descripción de la categoría cambia con la pestaña. Sin script se ve la
    primera. Una pestaña sin nada publicado no se dibuja: cuando los packs
    se despublican, la pestaña se va sola. «La más completa» se calcula por
    pestaña; los packs dicen lo suyo en una línea cada uno, así que gana el
    más caro del empate, Completo, que de verdad trae los otros dos. La
    cabeza comparte **todas** las palabras con que empiezan los nombres, sin
    los dos puntos del final («PACK LO VÁSQUEZ» arriba, «Completo» como
    nombre); cada nombre se queda con al menos una palabra, y las
    mantenciones siguen compartiendo sólo «Mantención» `[Repo 2026-11-30]`.
    **En vivo desde el 2026-11-30** con «dale nomás, publícalos»: Cloud Run
    `storefront-html-00137-fjr` (`core-fffd2e7d70cc.server-49634252fc98`),
    push `320445978..9d08ba5c9` y la pestaña escrita como el editor con
    `apply_servicios_pestana_packs_2026_11.sh` (comparación por md5 del
    registro leído; volver a codificarlo en Python da el mismo texto byte a
    byte). Comprobado en vivo a 1.440 y 390 px y con un clic en la pestaña
    `[Prod 2026-11-30]`. Mac y Android en la 1.0.67 no conocen `plan_tabs` y
    el registro se codifica entero: si guardan **cualquier** página del
    catálogo antes de recibir la versión nueva, la pestaña se pierde y los
    packs vuelven a ser un grupo de la lista (ya no un plan, porque tienen
    su categoría). Se vuelve a poner con el guion o el control.
  - **Al copiar un servicio, mirar su categoría:** en /servicios la
    categoría decide si algo es plan, pestaña o línea de la lista. Un
    servicio nuevo hecho como copia de una mantención nace plan del taller.
- **La lista:** el resto, agrupado por **su propia categoría** en el orden del
  catálogo y del más barato al más caro. El precio dice lo que el ERP marcó en
  el servicio (`products.website_price_mode`, 2026-10-10): exacto, **«Desde
  $X»** (precio de partida) o **«A cotizar»** (sin precio; el checkout igual
  rechaza $0). La ficha del servicio dice lo mismo, y su JSON-LD ofrece
  `AggregateOffer` con `lowPrice` para «Desde» y ninguna oferta para «A
  cotizar». Anónimo lee la columna con la identidad web
  (`publicProductIdentityColumns`, `20261010030000`). Se
  filtra al escribir (sin acentos) y, sin script, con `?q=`.
- **Cierre:** título, texto y botón, opcional.

Las categorías de servicios agrupan igual las líneas del taller (G1): las 10
subcategorías de «Servicio» (Mantenciones, Frenos, Transmisión, Cables y fundas,
Ruedas, Dirección, Suspensión, Limpieza, Revisión general y Armado, que se
llamó «Armado y arriendo» hasta el 2026-11-22)
se crearon el 2026-10-06 con 66 servicios; 62 públicos. Ninguna se publica en
la navegación: la lista las usa como grupos, no como páginas `[Prod 2026-10-06]`.

La lectura pública corta en 100 filas: el servidor lee de a 100 hasta tener
todo (`_wholeListing`); la primera página va junto con la del menú para no
sumar una espera. Desde el 2026-10-10 un servicio no necesita foto para
salir (la lista no las muestra); los que tienen, la llevan en su ficha.

## La ficha pública

- **Aspecto (dueño, 2026-10-24: «toma como referencia a Canyon y
  Specialized»).** La foto principal y las miniaturas van sobre un gris claro
  plano (el texto de la ficha al 6 % sobre blanco, ≈ `#F2F2F3`: `--stage` en HTML, `commerceStage` en Flutter), con esquinas rectas. La foto blanca del proveedor se
  multiplica en ese gris, y en el teléfono la foto va de borde a borde. El
  nombre se escribe como en el catálogo, sin mayúsculas forzadas. Así lo
  miden las dos marcas ([referentes](../fuentes/referentes.md)), en
  `storefront_css.dart` (`.stage`) y en `_buildProductImageStage` de Flutter
  `[Repo 2026-10-24]`.
  Desde tableta, el gris llega al borde de la ventana (62 % del ancho; 56 %
  bajo 1100 px). Una línea cierra la sección arriba y abajo, y otra la separa
  de la columna de compra. Las migas van en una fila propia sobre la foto:
  una línea, alineada con el logo, con chevrones y el producto al final (en
  el teléfono sin el producto, que es el título de abajo). El dueño no quiso
  las migas sobre el título: «el breadcrumb aún puede ir de forma elegante en
  una fila independiente arriba de la foto» `[Dueño 2026-10-24]`.
  Los datos clave son una tabla de líneas, no una caja. Mientras se recorre
  la columna de compra la foto sigue a la vista (`position: sticky`, bajo
  `--top-h`, la altura del encabezado que mide el script). El dueño lo pidió
  al ver la foto dentro del margen: «ours looks cheap not being edge to edge
  of the gray part on desktop». La ficha de Flutter (lienzo del editor) dibuja
  lo mismo, salvo que la foto no queda fija `[Repo 2026-10-24]`.
- Una sola proyección (`PublicCommerceProductProjection`) alimenta la ficha
  Flutter, la página instantánea, el snapshot HTML y el feed de Merchant.
- **La descripción respeta sus líneas (2026-11-20).** El dueño quiere la
  descripción del proveedor arriba y debajo un dato por línea («Peso: 570 g»).
  `storefrontDisplayText` aplana todo espacio (bien para títulos y Merchant) y
  dejaba esas líneas pegadas en un solo párrafo. La proyección guarda además
  `descriptionText` (`storefrontDisplayMultilineText`: ordena cada línea y
  junta líneas en blanco seguidas) y la ficha HTML la dibuja con un párrafo por
  línea en blanco y `<br>` dentro del párrafo; la ficha Flutter la muestra tal
  cual. Merchant, JSON-LD y la meta siguen con la de una línea `[Repo 2026-11-20]`.
  En vivo desde Cloud Run `storefront-html-00116-rbj`
  (`core-96600af8a988.server-26d3bcd1c76d`): la ficha del casco Xcool Youth
  XC muestra su texto y debajo «Talla», «Certificación», «Ventilación» y
  «Color», una por línea `[Prod 2026-11-20]`.
- Campos web propios del producto: `website_name`, `website_description`,
  `website_price`, `website_image_url(s)` y la versión optimizada, y los de
  Merchant (`website_merchant_title`, `…_description`, `…_brand`, `…_gtin`,
  `…_mpn`, `website_google_product_category`) `[Repo]`.
- **Nombre y descripción para el cliente (llenado del 2026-10-08)** `[Prod 2026-10-08]`:
  las 1.295 fichas visibles y 59 de los 62 servicios tienen `website_description`
  propia, y ~1.200 un `website_name` limpio (antes: 52 descripciones, 429
  nombres en MAYÚSCULAS con códigos de proveedor como «AE», «C/U»,
  «COMPATIBLE / GENERICO ALTERNATIVO 2022 ECONOM.»). Se editan en el ERP
  («Nombre web» y «Descripción web» del producto). Las reglas con que se
  escribieron, para el producto que entre después:
  - nombre: tipo de pieza en palabras de taller chileno («Cámara»,
    «Caramagiola», «Desviador delantero», «Tubo de asiento»), marca, modelo
    que la gente busca (RD-M310, CS-HG31), la medida clave con punto
    («29 x 2.25», «31.8 mm») y la variante; sin «Genérico», sin códigos de
    proveedor, y sin una marca de lujo en un producto de AliExpress que la
    copia (ODI, FOX), que es una imitación;
  - descripción: qué es, para qué bici o uso, la compatibilidad que dan sus
    datos y qué medir antes de comprar; sólo hechos de su nombre, su ficha o
    el modelo conocido; nunca el stock (cambia);
  - un servicio dice qué incluye y cuándo hace falta. Los tres planes de
    mantención («Mantención Básica», «Semi», «Full») **no** llevan
    `website_description`: sus tarjetas en `/servicios` leen la lista numerada
    de `description` (`catalogPlanIncludes`) y un texto web la reemplazaría.
- Cambiar el nombre web cambia la URL; la anterior queda en
  `product_url_aliases` y responde 301 por el SKU `[Prod 2026-10-08]`.
- **La ficha de un servicio** (`product_type = 'service'`) se agenda, no se
  compra `[Repo 2026-10-08]`: miga Inicio › Servicios › su grupo, el botón de
  la portada de `/servicios` (su texto) con un WhatsApp que nombra el servicio
  y su precio, «Se hace en el taller» con la dirección de retiro, «Detalles del
  servicio» y «Otros servicios del taller»; sin stock, SKU, carrito ni
  despacho. Antes decía «En stock», «Agregar al carrito» y «Despacho a
  domicilio desde $6.990». Las fichas de servicio entran al sitemap.
- Título y descripción SEO: un solo resolvedor (`public_product_seo_copy.dart`)
  para la app, la vista previa del ERP y los snapshots. La primera frase de
  búsqueda puede enriquecer el texto generado; nunca pisa uno escrito a mano ni
  se vuelve una lista de palabras clave oculta `[Repo]`.
- Ficha técnica pública: `public_spec_display.dart` y
  `get_public_product_technical_specs`, con las etiquetas para cliente que define
  el contrato de fichas (ver el [wiki de compatibilidad](../../compatibilidad/index.md)).
- URL canónica: `/productos/<slug>/<sku>`; el slug sale de `product_url_slug` y un
  cambio deja alias en `product_url_aliases` ([rutas](rutas-y-navegacion.md)).
- **Una plantilla para todas las fichas (etapa 3d, 2026-10-06)** `[Repo]`: el
  ajuste `product_page_template_v1` (`WebsiteProductPageTemplate`, en el núcleo)
  decide lo que rodea a los datos del producto: de qué lado van las fotos en
  escritorio, la nota bajo el precio (vacía no sale), los datos clave junto al
  precio, la guía de tallas (si sale, su título y su nota; 2026-12-15), el
  texto del botón de agregar, si sale «Comprar ahora» y con qué texto, si
  salen despacho y retiro, el título de la ficha técnica (vacío:
  «Ficha técnica» o «Detalles del producto» según el producto), la nota de
  origen, la tarjeta de ayuda (si sale, su pregunta y su texto) y los
  relacionados (si salen y su título). La leen la ficha Flutter y el servidor
  HTML; sin plantilla guardada todo queda como antes (así estaba en producción
  el 2026-10-06 `[Prod 2026-10-06]`). Se edita en el editor, sobre la ficha:
  «Foto y compra», «Ficha técnica» y «Relacionados» en «Secciones»; los títulos
  y la nota se escriben en la página, y el carrito, «Comprar ahora», WhatsApp y
  los relacionados no responden mientras se edita.
- **Despacho y retiro:** sus textos son del sitio (`shipping_promise_title`,
  `shipping_promise_detail`, `pickup_promise_detail`) y desde la etapa 3d se
  editan en «Foto y compra»; antes no tenían control y en producción no hay
  ninguno `[Prod 2026-10-06]`. Sin ellos, el despacho dice las zonas del
  checkout (`get_public_online_shipping_tiers`, por `PublicShippingPromise` del
  núcleo): «Región de Valparaíso desde $ 6.490, 1 a 3 días hábiles. Resto de
  Chile continental desde $ 7.490, hasta 10 días», y el pago, «Chile
  continental, 1 a 10 días hábiles según tu región». Hasta el 2026-10-23 la
  ficha decía el plazo de la zona más cercana como si fuera el de todo Chile y
  el checkout tenía escrito a mano «3 a 12 días», un plazo que ninguna zona
  tiene `[Prod 2026-10-23]`.
- **Relacionados por lo que es y lo que se vende junto** (2026-11-21,
  `get_public_related_v2`, migraciones `20261121020000` y `20261121030000`).
  El dueño vio la rodillera Leatt 3DF con dos fundas de mochila y un juego
  infantil debajo: «rediseñes completamente el algoritmo… tiene que estar muy
  bien hecha… ¿qué tiene que ver esa weá?» `[Dueño 2026-11-21]`. Se tomaban
  48 con stock de la misma categoría (abajo, «Relacionados que calzan»): la
  rodillera se vende a pedido como las otras Leatt, y en «Protectores», que
  mezcla rodilleras, fundas de mochila, autoadhesivos y protectores de
  neumático, lo único con stock eran las fundas. Ahora, como las tiendas
  grandes:
  - **Primero lo que lo reemplaza:** la misma pieza (el tipo que el buscador
    lee del nombre, `own_parts`), hasta cinco, por parecido del nombre, valores
    de ficha en común, precio parecido (cuatro veces más barato o más caro es
    otra clase de producto) y lo que más se vende.
  - **Después lo que va con él:** las piezas que el local vende junto
    (`catalog_part_affinity`), dos de cada una, la misma marca primero. Salen
    de las boletas pagadas de 24 meses y cuentan si el par se repite ocho
    veces, en 8 de cada 100 boletas y tres veces más que el azar. Una
    mantención junta puños con cadena, y eso no es motivo para sugerirlos.
    Donde las ventas no alcanzan van pares de taller (rodillera con casco y
    guantes, cámara con parche y desmontador, cadena con lubricante; la lista
    está en `catalog_related_signals_refresh_v1`).
  - **Queda fuera lo que no calza o no es para ese cliente:**
    - otro aro, válvula, velocidades, freno, montaje o rosca: los valores
      «críticos» de la ficha técnica, más las medidas del buscador;
    - 29 contra 700 (comparten el 622, pero el nombre los separa);
    - una cadena de 1/8 con una de 3/32 (la de 1/8 es de una velocidad);
    - lo de niño para un adulto, o al revés;
    - una cámara o un neumático que no dice su medida, bajo uno que sí.

    «Genérico», «Aliexpress» y «Taiwan» no cuentan como marca. Una tarjeta por
    modelo, sólo lo que se publica y se puede comprar hoy (en stock o a
    pedido). Mejor menos tarjetas que una que no tiene que ver: una funda de
    mochila muestra sólo la otra funda.
  - **Ensayado sobre 26 fichas reales antes de aplicar** (el cuerpo de la
    función como consulta de sólo lectura, con las tablas nuevas calculadas en
    línea): rodillera → AirFlex, guantes GripR, cascos Smith; neumático 29 →
    otro 29, cámaras 29, bombines; cassette de 8 → cassettes de 8, cadenas de
    8, volante, lubricante; botella → botellas y portacaramayolas; cadena de
    una velocidad → piñones fijo y libre `[Prod 2026-11-21]`.
  - **Límites conocidos:** el vocabulario junta cambio delantero y trasero en
    «cambio», y manilla de freno y de cambio en «manilla». Por eso un cambio
    trasero muestra cambiadores delanteros, y un shifter unas manetas de freno.
  - **Tiempo:** 100 ms la función y 261 ms la ficha entera en la base. Lee
    sólo lo que puede mostrar: leer todos los nombres le costaba 165 ms.
- **Relacionados que calzan** (2026-10-23, reemplazado el 2026-11-21): hasta
  48 de la categoría en stock, ordenados por cuántos valores filtrables de la
  ficha técnica comparten con el producto (`get_public_related_fit_v1`,
  migración `20261024010000`); si alguno comparte, los que no comparten nada
  no salen. Bajo el neumático de ruta Freedom Comet 700 x 23C salían
  neumáticos de 20″, 24″ y 26″. La ficha Flutter, que vinabike.cl ya no sirve
  (`/productos/**` va al servidor HTML), todavía ordena así con
  `rankRelatedByFit` del núcleo.
- **Lo que va con esto** (2026-10-23): en la ficha de un neumático, las
  cámaras en stock cuyo rango (`tube_fit_rows`: aro, ancho mínimo y máximo)
  incluye su aro y su ancho (`bead_seat_diameter_mm`, `tire_width_mm`); en la
  de una cámara, los neumáticos que calza. Del más barato al más caro, cada
  una con «Agregar» al carrito sin salir de la ficha
  (`get_public_product_fits_v1`, migración `20261024020000`). La válvula no se
  decide: depende del agujero de la llanta y la sección lo dice. Se muestra u
  oculta y se titula en el editor («Lo que va con esto», plantilla de ficha);
  qué calza lo decide la ficha técnica. Bajo el Freedom Comet 700 x 23C: las
  dos RBX 700 x 18-25C en stock; bajo un 29 x 2.10, cuatro cámaras aro 29
  `[Prod 2026-10-23]`.
- **Barra de compra en el teléfono** (2026-10-24): bajo 768 px, el nombre, el
  precio y «Agregar al carrito» quedan fijos abajo mientras el botón de la
  ficha no está a la vista (al abrir la ficha en un teléfono ese botón queda
  bajo el primer pantallazo, y al bajar por la ficha técnica se perdía). Su
  botón aprieta el de la ficha (misma cantidad, mismo `add_to_cart`) y dice
  «Agregado»; el chat sube sobre ella. Nunca para un producto agotado, sin
  precio o un servicio. Se apaga en «Botones» de la plantilla («Barra de
  compra fija en el teléfono», `show_sticky_buy_bar`, activa por defecto).
  HTML: `.buybar` (`product_page_view.dart`, `storefront_css.dart`,
  `storefront_script.dart`); Flutter: `_buildBuyBar` en un `OverlayPortal`,
  nunca bajo Editar ni Vista previa, y `CustomerChatWidget.bottomInset` sube
  el chat `[Repo]`. Desde el 2026-11-21, si el producto tiene tallas o
  colores, el botón de la barra abre una capa para elegir (ver «Cambiar de
  talla o color», más abajo).
- **Pregunta por este producto** (2026-10-24, dueño: «hay clientes que nos
  han hablado preguntando por productos, pero tienen que describirlos»): bajo
  la compra, una caja «¿Tienes dudas con este producto?» (agotado: «¿Lo
  necesitas?», con más color) con WhatsApp y Chat. Cualquiera de los dos abre
  una hoja con el producto (foto, precio, SKU, stock), preguntas para tocar
  según el producto (`PublicProductQuestion.suggestions` del núcleo: en
  stock, «¿Lo tienen para retiro hoy?»; agotado, «¿Cuándo les llega?» y
  «¿Tienen algo parecido?»; con ficha técnica, «¿Le sirve a mi bicicleta?» y,
  en stock, «¿Me lo instalan en el taller?») y el texto del cliente. El
  mensaje lo arma un solo dueño (`PublicProductQuestion.message`): el nombre,
  SKU, precio y enlace del producto, y después la pregunta. «Enviar por
  WhatsApp» abre `wa.me` con eso; «Enviar por el chat» crea la consulta del
  portal como cliente (`/cuenta/accion`, `chat-new` con `product`, que llega a
  `create_customer_support_request` con el contexto `product`: en Mensajería
  la conversación dice «Producto» y «Abrir producto»). Sin sesión, la pregunta
  queda en la pestaña (`sessionStorage` `vb-question`, 30 min), el login
  vuelve a la ficha (`vb-after-login`, sólo una ruta de la tienda) y se envía
  sola una vez; si al volver no hay cliente, la hoja lo dice en vez de salir
  otra vez. La tarjeta de ayuda bajo la ficha técnica abre la misma hoja con
  «¿Le sirve a mi bicicleta?» marcada. Sin JavaScript, los enlaces de la caja
  van a WhatsApp con el producto y a `/cuenta/chats`. En el teléfono la hoja
  sube desde abajo y el campo no toma el foco (el teclado tapaba las
  preguntas). Se muestra u oculta y se titula en «Preguntas» de la plantilla
  (`show_ask`, `ask_title`; el título también se escribe sobre la ficha en el
  editor); los servicios siguen con su «Agendar por WhatsApp». HTML:
  `product_question_view.dart` (caja, hoja, CSS y script); Flutter:
  `_buildQuestionBox` en `product_detail_page.dart` (lleva directo a cada
  canal, sin hoja) `[Repo]`.

### Lo que le falta a la ficha (2026-11-12)

El dueño: las fichas «son bonitas y ordenadas», pero «nos falta mucha data
precisa». Medido sobre los 1.479 productos publicados `[Prod 2026-11-12]`:
ninguno tiene más de una foto (`image_urls` llega a 1 como máximo), 31 tienen
una descripción web de 200 caracteres o más, 226 no tienen descripción, 132 no
tienen ningún dato de ficha técnica y 762 tienen cinco o más. La comparación es
[Tienda Ride](../fuentes/referentes.md). Antes de cargar galerías hay que
comprobar que la ficha pública las dibuja: ningún producto la usa todavía.

## Modelos con tallas y colores (2026-11-20)

El dueño, al ver las cuatro tallas de una rodillera Leatt publicadas como
cuatro productos: «¿no deberíamos generar variantes en una sola
publicación?»; con la ficha del lienzo aprobada, «sí, constrúyela en el ERP y
la tienda» `[Dueño 2026-11-20]`.

- **Qué es.** Un modelo junta productos que son tallas o colores de lo mismo.
  Cada variante sigue siendo su producto, con su stock, SKU, precio, plazo y
  página propia. El modelo dice qué cambia (ejes: «Color», «Talla»,
  «Medida»…, con sus valores en orden) y cada variante cuál es (opciones)
  `[Repo]` (`product_models`, `product_model_members`, migración
  `20261120230000`).
- **Dónde se arma.** En el ERP, ficha del producto › «Modelo y variantes».
  Al agrupar, los nombres proponen el modelo, el color y la talla
  (`ProductModelDraft.suggest`, probado con los nombres reales de MKR). Se
  guarda con `product_model_save_v1`, que valida lo mismo que la app: un
  producto de la tienda que no es servicio, en un modelo a lo más, un valor
  de cada eje y ninguna combinación repetida `[Repo]`.
- **La ficha.** Un selector bajo el precio: los colores como fotos y las
  tallas como botones, cada uno un enlace a la página de esa variante. Una
  talla que no viene en ese color va tachada y no es enlace; una que viene y
  no se puede comprar ahora va tachada y sí lleva a su página (donde se
  cotiza o se pregunta). El color lleva a la variante de ese color que
  conserva la talla elegida, o a la que exista. El título es el nombre del
  modelo, sin la marca que nombra la línea de arriba. Las variantes llegan
  con la forma de un producto de la tienda y la misma regla las juzga
  (`get_public_sold_out_offers_v1` incluido): stock, plazo y precio son los
  de cada una `[Repo]`.
- **En una lista corta, una tarjeta por color** (2026-12-28). Una categoría o la
  página de una marca con cuatro modelos o menos (`publicShortListCards`)
  muestra cada color con su foto, su precio y sus tallas («Negro · 3 tallas»), y
  el total cuenta lo que se ve. Hoy lo usan Cuadros (de 1 a 3), Protectores (de
  2 a 3), Manubrios y Válvula Tubeless (de 4 a 5) y la página de 715IND (de 4 a
  7). Con un filtro del visitante, o en una página por medida, vuelve a una
  tarjeta por modelo: otro color puede no tener esa medida. Los números de los
  filtros siguen contando modelos. El mapa del sitio cuenta igual
  (`publicListCardCount`), y por eso Cuadros llega a los tres que pide para
  indexarse `[Repo]`.
- **Cambiar de talla o color** (2026-11-21, dueño: «es como lento… hace un
  refresh medio raro… bastante lento con respecto a la competencia»). Cada
  elección recargaba la página entera: 1,2 a 1,4 s hasta el primer byte, sin
  caché, y la página volvía arriba; además cada talla del mismo color trae la
  misma foto con otro archivo, que se volvía a bajar `[Prod 2026-11-21]`.
  Ahora los enlaces siguen siendo enlaces (Google y una página sin JavaScript
  los siguen), pero el script de la página pide por detrás, al cargar, la
  parte del producto de cada otra variante (`x-vinabike-part: product`: la
  misma lectura y los mismos componentes, sin encabezado, pie, estilos ni
  scripts; 7,8 KB contra 73 KB comprimidos) y al tocar la cambia en su sitio:
  la elección se marca al instante, el selector queda donde estaba el dedo,
  la dirección pasa a la de la variante (`history.replaceState`, así «atrás»
  vuelve al listado) y `view_item` se manda como cuando era una visita. Con
  el mismo color las fotos se quedan (`data-look` de la galería); con otro,
  su primera foto ya está bajada porque la muestra su cuadro de color. Sin la
  respuesta, el enlace navega como siempre `[Repo]`. En vivo, Firebase Hosting
  deja pasar el encabezado hasta Cloud Run: por vinabike.cl la parte llega en
  7,8 KB con `noindex`, y la página entera, en 73 KB `[Prod 2026-11-21]`.
- **Sin parpadeo de las fotos al elegir** (2026-11-22, dueño: «ya no se
  demora… pero hace como un flicker medio raro… los thumbnails o las
  imágenes chicas»). La parte nueva traía sus propios `<img>`, y un elemento
  nuevo parte vacío aunque su foto ya esté en la página: los chicos son
  `loading="lazy"` (esperan a que el navegador mire si se ven) y cada uno se
  decodifica de nuevo. Medido en la rodillera Leatt 3DF, de Blanco/Negro a
  Negra: las 8 imágenes que entraban a la ficha llegaban vacías, también los
  dos cuadros de color que ya estaban en pantalla `[Prod 2026-11-22]`. Ahora
  (`storefront_script.dart`): una foto que la página ya dibujó conserva su
  elemento (`keepImages`, por `src`+`srcset`+`sizes`), y las nuevas que se
  ven primero (la foto principal, los cuadros de color y, si están a la
  vista, las miniaturas) se decodifican antes del cambio (`ready`, con
  `img.decode()`, a lo más 1,5 s; mientras, la elección ya se ve marcada).
  Un dedo o el puntero sobre una elección pide por detrás, además de su
  parte, su foto principal (`warm`). La capa de la barra fija reusa sus
  cuadros al llenarse de nuevo y copia los de la página sin `lazy`. Con eso,
  las 8 entran ya dibujadas, en escritorio y teléfono, al cambiar de color y
  de talla (en local, contra producción); lo que entra sin cargar está fuera
  de la vista (las fotos 2 y 3 del carrusel, los relacionados de más abajo)
  `[Repo]`.
  **Y el azul (mismo día, video del dueño en su Android):** cuadro a cuadro, el
  cuadro de color tocado se cubría de celeste entre 0,1 y 0,35 s. No era la
  foto: era el resaltado de Chrome sobre un enlace tocado
  (`-webkit-tap-highlight-color`). Los cuadros de color y las tallas lo traen
  apagado; la elección se marca sola con el borde, y el teclado sigue con su
  anillo de foco `[Repo]`.
- **La capa de la barra fija** (2026-11-21, dueño: «cuando uno aprieta
  agregar al carro… agrega lo que está seleccionado… te abre una nueva capa
  y te elige»). Con tallas o colores, el botón de la barra abre una capa
  (abajo en el teléfono, al centro en pantallas anchas) con la foto, el
  nombre, el precio, «Elige color y talla» con lo elegido marcado, la línea
  de stock o plazo y su propio «Agregar al carrito»; elegir ahí cambia la
  ficha igual que arriba. La llena el script con lo que la página muestra,
  así que nunca dice otra cosa; si esa combinación no se puede comprar, el
  botón dice «No disponible en esta combinación» `[Repo]`.
- **Trampa: la prueba del carrito corre el script en Node con un DOM
  mínimo.** `test/unit/storefront_html_cart_contract_test.dart` sólo responde
  `document.querySelector('[data-product-id]')`, `form.cart input[name=cantidad]`
  y `querySelectorAll('form.cart')` con un `addEventListener('submit')`. Por
  eso el producto se sigue buscando por `[data-product-id]` (la sección va
  antes que las tarjetas y la hoja de preguntas) y el formulario se enlaza
  donde está, también el nuevo tras cambiar de variante, en vez de escuchar
  `submit` en el documento `[Repo]`.
- **El listado y la búsqueda.** Una tarjeta por modelo, con «2 colores · 3
  tallas» bajo el nombre y «Desde $X» si los precios difieren. La representa
  la variante que mejor se vende en esa búsqueda (lo que hay antes que lo que
  llega). Los filtros, el total, las cifras por categoría y las sugerencias
  del buscador cuentan modelos. En «Relacionados» no salen las otras tallas
  de la ficha, y de cada otro modelo sale uno solo `[Repo]`.
- **Google.** Cada variante declara el modelo como `ProductGroup`, con todas
  sus variantes en `hasVariant` (URL, precio, disponibilidad, color y talla)
  y `variesBy`; Merchant recibe el mismo `item_group_id` para las variantes
  que van en el feed, con `g:color` y `g:size` (un modelo con una sola
  variante en el feed no es grupo) `[Repo]`.
- **Sin cambiar la tienda publicada.** Las cuatro lecturas de la tienda
  (`get_public_products_faceted_v2`, `get_public_product_facets_v2`,
  `get_public_search_category_counts_v1`, `get_public_product_page_v2`)
  tomaron `p_group_models` (por defecto `false`): sin él responden igual que
  antes, así que la base pudo desplegarse antes que la tienda nueva. Al
  agregar el parámetro se borró la firma vieja y se recreó con los mismos
  permisos, para no dejar dos versiones `[Repo]`.
- **Trampa.** `get_public_products` con una lista **vacía** de ids no filtra:
  devuelve el catálogo entero (491 productos el 2026-11-20). Toda lectura
  nueva que le pase ids vuelve antes si la lista está vacía `[Prod 2026-11-20]`.
- **Trampa: la fila de la ficha no trae sus opciones.** `get_public_product_page_v2`
  devuelve el producto sin `options`; la talla y el color de la ficha se leen
  de su propia variante dentro de `model.variants`. La prueba de la tienda le
  pasaba la variante entera como fila y pasó verde, mientras la tienda local
  contra producción mostraba «Color:» y «Talla:» vacíos y las tres tallas
  tachadas. Lo encontró la captura, no la prueba; la prueba ahora le quita las
  opciones a la fila, como la base `[Prod 2026-11-20]`.
- **En producción.** 13 modelos con 33 variantes, todas en la tienda: la
  rodillera 3DF (armada desde la ficha del ERP), la AirFlex, los guantes
  GripR, dos cascos Smith, el casco Marathon, el candado OnGuard, dos asientos
  Radical Mountain, la abrazadera, el manubrio, las válvulas y la luz Topeak.
  Dos tienen precios distintos entre variantes y la tienda los muestra
  «Desde»: los guantes GripR ($29.990 a $31.990) y el asiento Prost ($7.990 a
  $8.490) `[Prod 2026-11-20]`.
- **En vivo desde el 2026-11-20**, con el «publica» del dueño: el servidor
  HTML (`storefront-html-00119-g8s`, fuente `core-03a8c2b177b4.server-98c4c74f0bd4`) pide `p_group_models` y la función
  `google-merchant-feed` manda `item_group_id`. En vinabike.cl, «leatt 3df
  5.0» trae una sola tarjeta con «2 colores · 3 tallas», y la ficha de la
  Blanco/Negro L/XL marca su color y su talla, enlaza las otras tres
  variantes y declara las cuatro en su `ProductGroup` `[Prod 2026-11-20]`.

### La guía de tallas (2026-12-15)

Los cuadros a pedido se venden por talla, y para qué estatura es cada una sólo
se decía en un párrafo de la descripción. El dueño vio el lienzo de la ficha
con guía, en computador y teléfono: «si dale contruyelo, me gustó»
`[Dueño 2026-12-15]`.

- **Qué se ve.** La estatura de la talla elegida junto a su nombre («Talla:
  S2 · 1,65 a 1,85 m») y bajo cada botón la suya; después, una tabla corta con
  talla, estatura y reach, con la talla elegida marcada, y una línea para
  quien queda entre dos: «Entre 1,80 y 1,85 m calzan dos tallas: S2 es más
  corta y ágil; S3, más larga y estable». Al elegir otra talla, la estatura y
  la fila de la tabla cambian al instante, antes de que llegue su página
  `[Repo]`.
- **Para qué modelos.** Para cualquiera con un eje de talla
  (`isPublicSizeAxis`: «Talla», «Tamaño», «Size»), no sólo para cuadros. Hacen
  falta estaturas en dos tallas o más; sin ellas no hay guía, ni vacía ni
  inventada. El reach es columna sólo si todas las tallas lo tienen, y dos
  tallas que se tocan en el mismo número (165) no son «entre dos» `[Repo]`.
- **Dónde se escribe.** En el ERP, ficha del producto › «Modelo y variantes» ›
  «Guía de tallas»: una fila por talla, con estatura desde, estatura hasta y
  reach. Se escribe una vez y queda en la ficha de todos los colores de esa
  talla. Acepta «1,65» y «165». Una talla sin estatura se avisa ahí mismo
  («Sin estatura: S3») y no sale en la tienda `[Repo]`.
- **Dónde vive.** En la ficha técnica de cada variante (`spec_facts`), con
  definiciones que ya existían y nadie usaba: `rider_height_min_cm`,
  `rider_height_max_cm` y la fila «Alcance (reach)» de
  `frame_geometry_measurements`. No hay una tabla de guías ni un texto por
  producto. `frame_size_label` queda vacía a propósito: la talla ya es la
  opción de la variante, y con dos dueños un día dirían cosas distintas
  `[Repo]`.
- **Cómo llega.** `product_model_size_guide_save_v1` guarda las tallas que
  cambiaron de una vez, o ninguna. `get_public_product_model_v1` entrega el
  `fit` de cada variante en la misma lectura de la ficha, sin otro viaje, y
  `PublicSizeGuide` (núcleo) arma la guía para la página y para Google
  (`20261215201743`) `[Repo]`.
- **Sus palabras se editan en el sitio.** Editor › ficha de producto › «Foto y
  compra» › «Guía de tallas»: mostrarla o no, su título y la nota junto a los
  botones («Medidas del fabricante»; vacía, no sale) `[Repo]`.
- **Los botones dicen la talla que se compra**, también en un modelo con
  tallas sin estatura (un casco): «Agregar al carrito · Talla S2», o «Agregar
  · Talla S2» donde la columna es angosta. En el teléfono, la barra fija
  cambia el nombre y el precio por la cantidad y «Agregar · Talla S2»; el
  resto está en la capa que abre. La cantidad elegida se conserva al cambiar
  de talla, hasta el tope de la otra `[Repo]`.
- **Lo que no se llevó del lienzo, y por qué.**
  - Los puntos de color: siguen las fotos de cada color, aprobadas el
    2026-11-20. Muestran el cuadro de verdad, y ningún dato dice qué tono es
    cada color.
  - «IVA incluido» corto en el teléfono: la nota bajo el precio es un solo
    texto del editor, y otro sólo para el teléfono sería uno más que mantener.
  - «Caja pedalera»: la línea del reach dice «caja de motor», como la ficha
    técnica de la misma página y el resto del catálogo.
- **Qué tiene datos.** De los 6 modelos con talla, uno: «Cuadro 715IND Enduro
  HT 29 UDH», con sus 8 variantes (S1 1,60 a 1,65 m y 440 mm; S2 1,65 a 1,85 m
  y 470 mm; S3 1,80 a 1,90 m y 490 mm), cargadas con el mismo comando que usa
  el ERP. Los otros cinco son cascos, guantes y rodilleras: su talla sale de
  la cabeza, la mano o la pierna, no de la estatura, así que no llevan esta
  guía `[Prod 2026-12-15]`.
- **En vivo desde el 2026-12-15** (servidor HTML, fuente
  `core-cbb99a13f684.server-06d0a49c2bbe`): las 8 fichas muestran la tabla con
  su talla marcada, y sus 8 variantes declaran estatura y reach. Recién con eso
  salieron de la descripción de esos cuadros las líneas «Estatura sugerida» y
  «Alcance (reach)», que habrían quedado dichas dos veces; antes eran el único
  lugar donde el cliente las leía. Se guardó con el mismo comando que usa la
  ficha del ERP (`save_product_with_specs_v2`) y cambió sólo la descripción
  `[Prod 2026-12-15]`. La edición en el ERP sale con su próxima versión.

### La columna de compra desde el 2026-11-20

Con la ficha de tallas cambió para todos los productos, como en el lienzo
aprobado (Pw8w5mWFtp3wLbgJzR3KKa › Ficha con tallas, versión 42). El dueño:
«muchísimo mejor… casi no se nota que es IA» `[Dueño 2026-11-20]`. Arriba va
la marca en una línea chica y después el nombre, una frase que vende (la
primera de la descripción) y el precio con su nota de IVA al lado. Siguen el
selector y un recuadro con tres líneas con ícono: el stock o el plazo, el
despacho y el retiro. Antes eran una fila de stock, la línea «Precio y
disponibilidad actualizados» y dos promesas sueltas. Después van la cantidad
con «Agregar al carrito» y «Comprar ahora», una línea chica con el SKU y el
tope por compra, y dos enlaces: la pregunta, que abre la misma hoja de
antes, y la cotización. Al final, una fila de confianza armada con los
ajustes de la tienda: los medios de pago del checkout, la página
`/devoluciones` si está publicada y la dirección de la tienda. Sin compra
posible, la caja de la pregunta sigue siendo la acción principal. La
descripción y la ficha técnica van plegadas, con la descripción abierta
(`details`, que se lee sin JavaScript y queda en la página para Google)
`[Repo]`.

- **Las fotos se deslizan (2026-11-20).** El dueño, mirando la ficha en su
  teléfono: «on mobile, give the ability to swipe to the side to move across
  the images of the product» `[Dueño 2026-11-20]`. Todas las fotos van en
  una fila (`.slides`, con `scroll-snap`): el dedo o el trackpad pasan una
  foto a la vez y un deslizar vertical sigue bajando la página. En el
  teléfono, bajo la foto van puntos en vez de miniaturas, como en el lienzo
  aprobado (Ficha con tallas, versión 42): el de la foto que se ve se alarga.
  En escritorio siguen las miniaturas, y una desliza la fila hasta su foto.
  Del lienzo queda fuera, a propósito, su galería de escritorio (foto con
  esquinas redondeadas, miniaturas en columna y el contador «1 / 3»): la
  ficha va de borde a borde desde que el dueño dijo «ours looks cheap not
  being edge to edge» (arriba, en «La ficha pública»). El primer despliegue del
  deslizar salió sin los puntos y el dueño los echó de menos: «no le pusiste
  ningún hint visual… te había quedado re bueno en el Canvas»
  `[Dueño 2026-11-20]`.
  La primera foto llega con la página y las demás se
  piden al terminar de cargar, para que un deslizar nunca caiga en un cuadro
  vacío. Probado con un dedo simulado de Chrome sobre la rodillera 3DF
  `[Repo 2026-11-20]`.
- **«Tienda y taller» dice la dirección (2026-11-20).** Antes decía «Tienda
  física» con sólo la última parte de `contact_address`, que es el país:
  «En Chile». El dueño: «eso sí suena súper robótico… por la dirección de
  verdad» `[Dueño 2026-11-20]`. Ahora se llama «Tienda y taller», con la
  llave, como en el lienzo aprobado, y dice «Alvarez 32, Local 17, Viña del
  Mar», sin el país que todo cliente ya sabe; abre el lugar en Google Maps.
  «Retiro en tienda» la dice igual, salvo que el editor tenga su propio texto
  de retiro. El pie conserva la dirección completa. El enlace del mapa es uno
  solo para la ficha y Contacto (`StorefrontShell.mapsUrl`) `[Repo]`.

## Búsqueda

`search_public_products` (texto) y el catálogo con facetas
(`get_public_products_faceted_v2`). La búsqueda semántica (`search_products`,
`match_products_semantic`) no está abierta a visitantes desde el 2026-09-23 `[Repo]`.

**Entiende el taller desde el 2026-10-24** (`20261024030000`, en producción
`[Prod 2026-10-24]`). La búsqueda que comparten el catálogo, sus facetas, el
buscador del encabezado y la lista de Flutter
(`catalog_public_search_hits_internal_v1` desde `20261204060000`; antes vivía
dentro de `get_public_products_without_inventory_reservations`, que ahora sólo
decide si hay búsqueda, ordena y pagina) dejó de exigir que cada palabra esté
escrita en el producto. El dueño, probando el buscador: «the
search should be WAY SMARTER in terms of tech specs intuition»; «camara fv» no
encontraba nada y «29x2.25» tampoco.

- **Vocabulario como datos** (`catalog_search_terms`, 94 conceptos): las
  palabras chilenas primero, medidas en los pedidos del taller
  ([palabras del taller](../../compatibilidad/paginas/palabras-del-taller.md)),
  y después las de otros países y del inglés. Un producto cuyo nombre,
  categoría o ficha dice una palabra de un concepto responde a todas. Una
  **parte** sólo la dicen el nombre y la categoría; un **atributo** (válvula,
  tubeless, uso, recargable) también la ficha técnica
  (`spec_public_facet_values_compute_internal_v1`, la misma de los filtros).
  Una frase («pata de cambio», que desde el 2026-12-18 es el cambio trasero y
  no la postiza: `20261218191000`) trae el concepto y sus palabras, salvo la que
  nombra otra parte por sí sola o une: «sin cámara» hace tubeless una llanta,
  no la vuelve cámara (`20261024040000`; el dueño vio una llanta tubeless y un
  obús entre las cámaras de «camara fv»).
- **Lo que es primero**: el concepto con que empieza el nombre («Motor
  sellado») pesa más que el de su categoría, y éste más que una mención; una
  búsqueda que es exactamente el nombre de lo que el producto es («pata de
  cambio», «motor») lo pone arriba.
- **Lo que se escribe** (`catalog_search_normalize_v1`): «29x2.25» es «29
  2.25», «11 velocidades», «11s» y «1x11» son «11v» (un «1/2x11/128» de cadena
  no), «29er» es 29, «700c» es 700, «27.5» es también «650b».
- «de», «para» y parecidas no se exigen; «bicicleta», «aro», «rin» cuentan si
  están pero no se exigen. Una o dos letras empiezan una palabra («av» ya no
  se encuentra dentro de «llave»).
- Medido en producción: «camara fv» 4 → 48, «balatas» 0 → 43, «caramayola»
  0 → 15, «masa trasera» 0 → 33, «piñon 7v» 2 → 39, «pedalier» pone los
  motores antes que la llave; 0,47–0,54 s por búsqueda contra 0,36–0,86 s
  antes (todos los productos, sin el filtro de stock).
- **Trampa que costó una vuelta**: la primera versión calculaba el vocabulario
  por producto y por concepto en subconsultas; Postgres las repetía en cada
  referencia y tardó 9,4 s. El read-back del despliegue lo cortó a los 30 s, se
  restauró la función anterior en ~2 min y se rehízo como un join de palabras
  (`product_words` × `vocabulary_terms`, todo `materialized`). Antes de
  desplegar una búsqueda, medir su cuerpo con `explain analyze` contra los
  datos reales.

**Una medida decide y una pieza es esa pieza** (2026-10-25,
`20261025010000`, en producción `[Prod 2026-10-25]`). El dueño, con «cassette
7v» en la caja: «dude, the search engine it's still garbage». Salían cassettes
de 8 y 9 y espaciadores. Una batería de 45 búsquedas del taller mostró que no
era un caso: «cassette 11v» traía 8 y 9, «camara 20» cámaras de 26 y un kit de
parches, «manubrio 31.8» tees, «rayos 26» llantas, «pastillas shimano» manillas
de cambio, «cadena 12v» el cortacadena y un cambio, y «desviador shimano 8v»
ponía primero un Sensah. Las causas y lo que quedó:

- **La medida decide** ([contrato de identidad](../../../architecture/product-identity-matching-contract.md),
  «Medida excluyente»): velocidades, aro (como asiento ISO), hoyos de maza,
  abrazadera y disco se leen de la ficha (`sprocket_count`,
  `drivetrain_speeds`, `chain_speeds`, `bead_seat_diameter_mm`,
  `spoke_hole_count`, `rotor_diameter_mm_value`, las de abrazadera) y del
  nombre («7/8/9 velocidades», «3x7», «aro 26», «29 x 2.25», «36 rayos»). Lo
  que dice otro valor sale; lo que no dice la medida no se juzga por ella.
  Una velocidad nunca sale de texto libre de la ficha o la descripción.
  Si la búsqueda pide aro, lo que no es la pieza pedida tiene que confirmarlo.
  El ancho de neumático junto al aro («27.5 2.1») ordena, no excluye.
- **Los decimales son una palabra** (`catalog_search_text_v2`,
  `catalog_search_query_v2`): «1.50-2.20» ya no es «1 50 2 20» (era el «20» de
  «camara 20») y «180mm» es «180 mm». `catalog_search_normalize_v1` no cambió:
  las palabras del vocabulario y la llave de las búsquedas sin resultados
  siguen igual (las palabras no aceptan punto).
- **La pieza pedida**: la primera parte que nombra la búsqueda manda. Otra
  pieza sale, salvo que pertenezca a ella (pastillas para «freno», el eslabón
  para «cadena») o sea herramienta, consumible o pieza menor *para* ella
  («Llave para motor», «Espaciador de cassette»). Una maza «para piñón» o una
  horquilla «para disco» siguen siendo maza y horquilla.
- **Una maza dice qué recibe** (`hub_drive_receiver_kind`): «maza cassette» no
  lista las de piñón con rosca, y «maza rosca» al revés.
- **La marca escrita va primero**; un mando o cambio delantero va después de
  los traseros si no se pide «delantero».
- Vocabulario: «disco» nombra el rotor; «cortacadena» y «extractor» son
  grupos propios con «herramienta» de palabra amplia.
- Medido en todo el catálogo (con y sin stock): «cassette 7v» 16 productos,
  todos de 7; «camara 20» 11 cámaras aro 20; «manubrio 31.8» 5 manubrios.
  0,57 s contra 0,50 s antes.
- **Trampa de datos**: la etiqueta de una opción es su identidad y puede
  traer códigos de investigación («Shimano HG spline M (… ROAD 11v y 7v sólo
  según filas C-731 …)»); lo que ve el cliente es `display_label`
  (`20261002100000`). Toda lectura pública de la ficha debe leer
  `display_label`; la búsqueda leía la etiqueta y por eso un cassette de 8
  «decía» 7v.
- **Cómo se probó sin escribir en producción**: una lectura de producción es
  `BEGIN READ ONLY` y no deja crear funciones. Se tomó el cuerpo de la función
  de la migración, se reemplazaron sus ayudantes por su expresión y sus
  parámetros por valores, y se corrió como `select` por cada búsqueda
  (`explain analyze` igual). Así se midieron 54 búsquedas reales antes de
  desplegar.

**«Incluir agotados»** (2026-10-24, `20261024050000` y `060000` en
producción `[Prod 2026-10-24]`). El dueño, al ver que «camara fv» daba 3 de las
41 cámaras francesas publicadas (38 en cero): «put an option on the search to
show the agotados as well». La regla de stock (`available_only`) saca lo agotado
de todo listado y un visitante sólo podía angostarla. Ahora una búsqueda la
puede ampliar si la tienda lo ofrece: «Reglas de la tienda» del ERP dice «En el
buscador, los agotados aparecen si el cliente marca «Incluir agotados»» (o «no
aparecen»), clave `product_visibility_search_out_of_stock`; sin fila vale
`offer`. `get_public_products` deja pasar lo agotado sólo con término de
búsqueda, `p_only_in_stock = false` y la tienda ofreciéndolo; las lecturas
`get_public_products_faceted_v2` y `get_public_product_facets_v2` llevan
`p_include_out_of_stock` (último, `false` por omisión: Flutter y quien no lo
mande leen igual). Con la opción, lo que se puede comprar va primero y lo
agotado después, cada uno por relevancia. La URL es `stock=all` con `q`: la caja
la manda al marcar el interruptor (este navegador lo recuerda) y «Ver los N
productos» la conserva; el catálogo muestra la casilla «Incluir agotados» arriba
de los filtros mientras haya búsqueda. Medido: «camara fv» 3 → 40.

El buscador del encabezado (2026-10-24, sin publicar en el servidor HTML aún)
lee `/buscar?q=` (`search_suggestions.dart`): seis productos y tres servicios
de esa misma búsqueda, las categorías donde están (la que su nombre dice
primero) y el total para «Ver los N productos». La caja es
`search_overlay_view.dart`: se abre con la lupa, «/» o Ctrl/⌘ K, desenfoca la
página, sugiere mientras se escribe, muestra las búsquedas recientes de ese
navegador y las categorías del menú, y sin resultados ofrece preguntar por
WhatsApp con la búsqueda escrita en el mensaje. Sin JavaScript la lupa sigue
siendo el enlace a `/productos#buscar`.

**Rápido mientras se escribe** (2026-10-25). Dueño: «it's really slow man,
that's really important to capture a client, it has to be fast». Cada
sugerencia tardaba 1,3–2,0 s `[Prod 2026-10-25]`. Tres arreglos:

- **Documentos de búsqueda** (`20261025040000` y `050000`, en producción):
  `catalog_search_documents` guarda por producto lo que la búsqueda compara
  (textos normalizados, la ficha como texto, lo que es según el vocabulario y
  sus medidas), armado por `catalog_search_documents_compute_internal_v1`
  con las mismas CTE que la búsqueda corría en línea. La búsqueda usa el
  documento sólo si su huella (`catalog_search_source_md5_v1`, los campos del
  producto que lee) y su versión coinciden; si no, lo calcula ahí, como antes:
  un documento viejo es más lento, nunca distinto. Un cambio en la ficha de un
  producto borra su documento; uno en lo que todos leen (definiciones,
  opciones, plantillas, `category_tech_mappings`, el vocabulario) los borra
  todos. Desde `20261204080000` la escritura que deja viejo un documento lo
  anota en `catalog_search_documents_pending` (el producto, cuando cambia su
  huella o entra a la tienda; el documento, cuando se borra) y
  `catalog_search_documents_refresh_v1` rehace dentro del minuto sólo lo
  anotado (antes comparaba los 1.530 productos en cada pasada). Desde
  `20261204100000` no tiene tarea propia: cada anotación despierta a la
  pasada única (`run_due_work_v1`), que la llama; sin anotaciones nadie la
  llama. `catalog_search_documents_reconcile_v1` compara todo una vez
  cada noche y rehace lo listado: es la defensa para lo que nadie anotó. Un
  cambio en cómo se arma un documento sube la versión en las dos funciones, o
  borra las filas en su migración (quedan anotadas solas). «cadena» en la base: 585 →
  ~130 ms; 1.469 documentos.
- **La caja le pregunta directo a Cloud Run** (`data-api`, de
  `STOREFRONT_SEARCH_ORIGIN`, que `deploy_cloud_run.sh` lee del servicio):
  se salta el relevo de Hosting (~200 ms). `/buscar` responde
  `access-control-allow-origin` sólo a la tienda y a su `www`
  (`StorefrontConfig.allowsSearchFrom`). Al abrir la caja (o al pasar sobre la
  lupa) abre la conexión (`preconnect`). Sin el relevo tampoco hay caché
  compartida. Desde el 2026-10-29 el servidor guarda cada respuesta 5 min
  (`_keptSearchAnswer`), salvo las incompletas o fallidas.
- **La caja no espera** (`search_overlay_view.dart`): 90 ms tras la última
  tecla; mientras llega la respuesta muestra la del prefijo más largo ya
  respondido, sin la animación de entrada (`.srch.calm`); una pregunta a la
  vez y siempre por lo que está escrito ahora. El servidor reusa el «shell»
  de las sugerencias 30 s (`_searchShell`).
- **La caja avisa** (2026-10-29). Sin nada que mostrar, dice «Buscando «…»».
  Una respuesta fallida, como un 503 con la base ocupada, se pide otra vez a
  los 0,7 s. Si vuelve a fallar, la caja muestra «No pudimos buscar» con
  «Reintentar». Antes quedaba «Explora la tienda» y se leía como «no hay».

Medido en vivo tras los documentos y antes de publicar lo demás: 0,67–1,0 s
por tecla. Publicado en la 1.0.41 y con la huella incrustada
(`20261025060000`): el servidor responde en 140–240 ms y, desde el Mac del
dueño en Seattle, 0,35–0,49 s por tecla `[Prod 2026-10-25]`. Lo que queda: tres
lecturas en paralelo (listado ~105 ms, filtros ~119 ms —sólo para contar
categorías—, servicios ~26 ms) y después los completados (nombres, marcas,
miniaturas) en un segundo viaje.

**Como escribe el cliente** (2026-10-28). Dueño, probando en el teléfono:
«si busco neumático 27, no me aparece nada», y después «tenéis que probarla
tú directamente… como que tú fueras un cliente». Una batería de ~220
búsquedas de cliente contra vinabike.cl (palabras de taller, tipeo, plurales,
medidas a medio escribir, marcas, servicios) encontró, y se arregló en la base
(`20261028010000`–`040000`, en producción) `[Prod 2026-10-28]`:

- **La última palabra es un comienzo** (como el `prefixLast` de los
  buscadores instantáneos): «27» encuentra 27.5, «2.2» 2.25, «11-3» 11-34;
  el borde izquierdo se mantiene («20» nunca dentro de «2.20»). «27» solo
  pide aro 584 o 630 (no se vende ningún 630) y todo 27.5 dice «27» entre sus
  nombres; un número seguido de «mm» no es aro; «27 5» es 27.5.
- **Lo mal escrito se corrige antes de buscar** contra las palabras de la
  tienda (`catalog_search_words`, rehecha con los documentos): primero lo que
  suena igual en Chile (ll/y, k/c, v/b, z/s, ce/ci, h muda, n/m ante b o p,
  letras dobles: `catalog_search_phonetic_v1`), si no a una letra (dos desde
  ocho), la más listada; sólo hacia palabras de cuatro letras o más (`cono`
  se volvía `con`). Nunca un número ni una palabra de servicio.
  `get_public_search_correction_v1` le dice a la tienda qué buscó. Se quitó
  el respaldo por trigramas, que traía roldanas para «lentes».
- **Un plural encuentra su singular y un adjetivo su otro género**
  (`catalog_search_alt_v1`: «guantes largos» → «Guante … Largo», «eje
  cuadrado» → «punta cuadrada», «pedales» → «Pedal»). Desde `20261220122000` no corta
  «es» tras c, p ni t («postes» ya no busca «post») y acorta «ejes» a «eje». La usan
  también el asistente y las búsquedas del chat, por `search_word_pattern_internal`.
- **El lado es del producto, no del grupo**: todo cambio decía «delantero»
  por las frases de su grupo y «cambio delantero» listaba traseros.
- **Una búsqueda de servicio** no lista productos que sólo la nombran en la
  descripción, todo servicio dice «taller», «servicio», «arreglo» y
  «reparacion», y «sangrado» es «purgado».
- Vocabulario nuevo con evidencia chilena: «porta celular», «dedo largo» /
  «dedo completo» / «medio dedo», «valvula fina» (frase de presta).
- La regla de velocidades no convierte un modelo («B01S») en «b01v».

En la caja (`search_overlay_view.dart`, sin publicar al 2026-10-28): «Resultados
para «casco»» cuando corrigió; con «Incluir agotados» apagado y menos de seis
con stock, el servidor cuenta los agotados (`agotados` en `/buscar`; sólo el
total: hasta el 2026-10-29 también pedía los filtros de categoría) y la caja
ofrece «Ver también N agotados» o, si no hay nada con stock, «No hay «casco» con
stock hoy · Ver los 11 agotados» en vez de «No encontramos»; una respuesta sólo
de servicios lleva a `/servicios`; un decimal se marca entero y la coma es su
punto. Antes y después de tocar la búsqueda se corre
`services/storefront_html/tool/customer_search_battery.py --compare` y se lee
cada diferencia: más resultados no es mejor si son ruido. **Tras desplegar un
cambio de la base, la comparación espera cinco minutos**: el servidor guarda
cada respuesta de la caja cinco minutos por instancia (`_searchAnswerAge`) y
la línea base recién corrida la deja guardada. El 2026-11-01 la comparación
inmediata salió sin ninguna diferencia, como si el despliegue no hubiera
pasado, con la base ya respondiendo lo nuevo.

**Las categorías de la caja (2026-11-01, `_categories` de
`search_suggestions.dart`).** Un producto guardado en una categoría que no
está en el menú cuenta en la categoría publicada más cercana, la que lo lista.
Hasta ese día no contaba en ninguna: «sillin» ofrecía «Asientos 2» con nueve en
la lista (siete en Asiento y Collerín, sin publicar, bajo Asientos), y «tija»,
«parches» o «kit de parches» no ofrecían categoría `[Prod 2026-11-01]`. Una
categoría cuyo nombre no es lo buscado sigue contando sólo lo que no está en
una más específica publicada debajo: contar su rama entera, probado ese día,
ponía «Componentes 58» sobre «Shifters 14» en «shimano» y «Componentes 82» en
«cambio». Con nombre que contiene todas las palabras cuenta su rama, como
antes («frenos» → Frenos). En empate gana la que los tiene directo. Contra la
batería de 161 búsquedas en vivo cambiaron 13, sólo en las categorías.

**Una palabra entera; una pieza pedida es esa pieza (2026-11-01,
`20261101010000` en producción `[Prod 2026-11-01]`).** Con sólo lo que hay en
stock, como abre la caja, «grasa» mostraba un cepillo de platos (su categoría
es «Grasa/Aceites/Solución» y el vocabulario no conocía «cepillo»), «rueda»
una roldana, un protector de plato, agujas, un gancho y un sellante, y «cono»
un collerín y unas cubetas. Tres causas, tres reglas:

- **Una palabra se busca como palabra** (`catalog_search_has_word_v1`): al
  empezar una palabra o, desde cuatro letras, al terminarla, sola o en plural.
  «cono» ya no calza en «ECONOM.» (el nombre de proveedor del collerín) ni
  «grasa» en «desengrasante»; «pinchazo» sigue en «antipinchazo» y «cadena» en
  «cubrecadenas». Los códigos (SKU, barras, GTIN, código del fabricante) siguen
  calzando dentro de un código.
- **Lo que sólo dice la descripción no basta cuando se pide una pieza**,
  salvo que el producto sea esa pieza o sea para ella: las agujas, el gancho
  y el sellante entraban a «rueda» por su descripción.
- **El vocabulario conoce las piezas que faltaban.** 133 productos publicados
  (66 con stock; servicios aparte) no tenían pieza: ni su primera palabra ni
  su categoría la nombraban, y por eso pasaban el filtro de cualquier pieza.
  Los más: perno 16, aguja 11, collerín 8, cubeta 7, roldana 7, oliva 6,
  válvula 6, protector 4, tapa 3, araña 3, fitting 2. Quedan 47 (10 con
  stock): grupos completos, cafés, sueltos como un gancho, una tarjeta de
  memoria o un tope de funda, y nombres que empiezan por la marca («Wistio -
  O'ring…»). La cabecera de la migración dice «70», que no es lo medido.
  Se agregaron como piezas (collerín como abrazadera), más «cepillo» y «pata
  de apoyo». Perno, tapa, cepillo, cubeta, oliva y araña cuentan como «para»
  la pieza que su nombre dice («Perno de biela», «Tapa de válvula»).
- **Un cubre o protector es para la pieza con que empieza su nombre**
  («Cubre cámara», «Cubre sillín», «Protector de cuadro»), sólo al comienzo,
  que es el nombre de la tienda: el título de proveedor «Protector de anillo
  de rueda de cadena» hacía al protector de plato «para» la rueda, y una
  palabra al medio («Cubre cámara de goma») lo hacía para el neumático.

Medido en la copia local de producción con 180 búsquedas: cambiaron 70, y sus
listas completas bajaron de 2.624 a 2.233 resultados. Lo que entró es lo que
se pedía (pernos, cubres, cepillos, roldanas). Lo que salió era ruido: grupos
completos en «cadena 11v» o «cambio trasero», discos «con 6 pernos» en
«perno», cámaras y bombines en «válvula», collerines y cubetas en «cuadro».
Lo que se perdió a sabiendas: pernos de biela en «biela» y agujas en «maza»
(se encuentran con «perno biela» y «aguja»). Velocidad: 47,1 → 48,0 ms por
búsqueda. Prueba: `supabase/tests/catalog_search_whole_words.sql`. En vivo,
con la batería de 161 búsquedas de a una: cambiaron 47, sin errores, todas
como en la copia; con stock, «rueda» pasó de 6 a 1 (el centrador), «cono» de
3 a 0 y «grasa» de 1 (el cepillo) a ofrecer sus 2 agotados `[Prod 2026-11-01]`.

**Una frase manda sobre sus palabras; las velocidades de la bici son las del
piñón (2026-11-16, `20261116234500`).** El dueño pidió más casos como
«forro» («ese es el tipo de cosas que nos están afectando mucho las
búsquedas») y dijo «sí, arregla las palabras». Medido ese día en producción,
con agotados: «v brake», «v-brake» y «frenos vbrake» (15 apariciones en
Google desde agosto de 2025) traían tres servicios y ningún freno; «gomas de
freno», «extractor de cadena», «neumatico sin camara», «cadena 21
velocidades» (4 en Google) y «centrar rueda» no traían nada, y «forro» traía
fundas `[Prod 2026-11-16]`. Las reglas:

- **Una palabra dentro de la frase de otro concepto es de la frase.** La frase
  ya elegía la pieza, pero después se le pedía al producto cada palabra suelta,
  y un patín no dice «gomas». Ahora «gomas de freno» pide patines,
  «extractor de cadena» el cortacadena y «sin cámara» lo tubeless. Si la frase
  es un tipo de la pieza (un atributo cuyo `broader` la nombra), la pieza
  sigue pedida: «v brake» es un freno, «eje pasante» un eje.
- **El producto que dice la frase responde por sus palabras**: es la pieza de
  la frase y su propio texto dice una palabra de ella además del nombre de la
  pieza (un patín dice «freno»; una manilla de cambio es «manilla» pero no
  dice «freno»; una funda de asiento no dice «cambio»), o lleva el atributo de
  la frase. Nunca un lado: «cambio trasero» sigue pidiendo «trasero».
- **Las velocidades de la bici piden las del piñón:** 21 y 14 → 7, 24 y 16 →
  8, 27 → 9, 18 → 6 o 9, 20 y 30 → 10, 22 y 33 → 11.
- **Una o dos letras no se buscan en la descripción**: toda descripción tiene
  una palabra con «v», y «v brake» traía cálipers de disco.
- **Vocabulario:** «forro» es neumático y «forro de cambio» (o de freno, de
  cable) funda; «vbrake» pasa de pieza a atributo de freno; «extractor de
  cadena» es el cortacadena; los verbos de los servicios (centrar, enrayar,
  lavar, ajustar o regular, instalar) los encuentran.

Ensayado antes de desplegar como consulta de sólo lectura sobre el catálogo
real (el cuerpo viejo y el nuevo, 43 búsquedas): cambiaron sólo las de arriba,
y «manilla de freno», «bolsa de hidratación», «forro de cambio», «camara fv»,
«cambio trasero» y «disco de freno» respondieron igual. Prueba:
`supabase/tests/catalog_search_phrases.sql`, con vocabulario propio (17 de 17
con la migración en la forma de producción; de las 186 comprobaciones de las
8 pruebas del buscador ninguna empeora y mejoran 8). En vivo desde el
2026-11-16, verificado y sellado: «v brake» trae primero los 12 V-brake,
después sus 3 patines y al final los cálipers mecánicos de disco cuya ficha
dice «tiro largo, V-brake», que se usan con manillas de V-brake; «gomas de
freno» 12 patines, «extractor de cadena» los 4 cortacadenas y «centrar
rueda», «regular cambios» y «lavar bicicleta» sus servicios en la lupa
`[Prod 2026-11-16]`. La lista de la tienda (`/productos?q=`) no muestra
servicios ni, por defecto, agotados: ahí «neumatico sin camara» dice «No
encontramos» y ofrece buscar en los agotados, porque los Maxxis tubeless lo
están.

**Lo que se busca y no se encuentra** (2026-10-24, `20261024070000` y
`080000` en producción `[Prod 2026-10-24]`; el envío desde la tienda, sin
publicar). Dueño: «has la 2 nomás». Una búsqueda que no muestra nada (la caja
del encabezado tras 1,5 s sin escribir, al cerrarla o al preguntar por
WhatsApp; `/productos?q=` vacío sin filtros) manda `POST /buscar/sin-resultados`
una vez por visita (`sessionStorage` `vb-search-misses`); el servidor la pasa a
`catalog_search_miss_record_v1`, que **busca de nuevo** y la guarda sólo si la
tienda entera no lista nada: una por forma de decirla
(`catalog_search_normalize_v1`), con las veces, cuándo y cuántos agotados
encuentra (0: no la entiende o no se vende; más: lo que falta es stock). No
guarda nada que parezca dato de alguien (correo, enlace, siete dígitos o más,
más de ocho palabras), ni más de 300 nuevas al día por tienda, ni más de 180
días. No es medición: no espera el consentimiento porque no lleva identidad.
Por lo mismo, la marca `vb_sin_medir` no la detiene: una búsqueda de prueba
nuestra también queda anotada. Un script que pruebe la caja bloquea
`/buscar/sin-resultados`; el 2026-11-12 no se bloqueó y «gx eagle» quedó con
una búsqueda que no es de un cliente `[Prod 2026-11-12]`.
En el ERP, **«Búsquedas»** del catálogo de la tienda (`?tab=searches`):
«Sin resultados» (Por revisar / Resueltas / Ignoradas) con «Es una palabra
de…» (elige el grupo, o uno nuevo, y dice cuántos productos encuentra ahora) e
«Ignorar» con deshacer; «Palabras del buscador» muestra los 94 grupos con su
nombre con tildes (`label`, `080000`), sus palabras compartidas y las propias
de la tienda, que son las únicas que se quitan. Hasta el 2026-12-04 la caja no
anotaba una búsqueda que la corrección cambió y que igual no encontró nada:
comparaba la palabra corregida con lo escrito en la caja, que nunca eran
iguales (abajo). Funciones:
`catalog_search_misses_v1`, `catalog_search_vocabulary_v1`,
`catalog_search_add_words_v1` (un grupo se encuentra por su clave exacta,
`cinta_llanta`, antes de leer el texto como un grupo nuevo),
`catalog_search_remove_word_v1`, `catalog_search_miss_close_v1`, con las
guardias del catálogo. El vocabulario ya no se edita sólo con migraciones. Al
abrirlo el 2026-10-24 la lista estaba vacía: se llena cuando se publique el
servidor HTML. Una búsqueda vacía del catálogo ahora dice «No encontramos
«…»», ofrece «Buscar en los agotados» si la tienda lo permite y «Preguntar por
WhatsApp» con «Hola, busqué «…» en la tienda y no lo encontré. ¿Lo tienen?».

**Lo que la búsqueda encuentra no se corrige (2026-12-04, `20261204233000` en
producción `[Prod 2026-12-04]`).** El dueño escribió «rock shox» en la caja y
recibió «No encontramos «lock shoe»» («broder, que mierda es esto??????»); lo
mismo «rock-shox» y «rock shox lyrik». La tienda escribe la marca junta
(RockShox), así que «rock» y «shox» solas no son palabras de la tienda
(`catalog_search_words`), y la corrección (`catalog_search_correct_v1`) las
cambió por la más listada a una letra: «lock» y «shoe». La búsqueda misma sí
las encontraba: una palabra calza donde una palabra del producto empieza con
ella o, desde cuatro letras, termina con ella (`catalog_search_has_word_v1`),
y «rockshox» empieza con «rock» y termina con «shox». **La causa:** la
corrección juzgaba una palabra con una regla más estricta que la que usa la
búsqueda para encontrarla (igual a una palabra de la tienda o, sólo la
última, su comienzo). Ahora:

- **Es error de tipeo sólo lo que la búsqueda no encontraría:** ninguna
  palabra de la tienda empieza con ella, ninguna termina con ella (sola o con
  «s» o «es») y ninguna empieza con su singular (`catalog_search_alt_v1`).
  «weinman» encuentra Weinmann.
- **Dos palabras de la tienda escritas juntas se separan:** la primera parte
  es una palabra de la tienda y la segunda empieza una, de tres letras o más
  cada una; gana el par más listado. «royalbaby» es «royal baby»,
  «radicalmountain» «radical mountain», «frenodisco» «freno disco».
- Lo demás, como antes («kasco» → casco, «pastiyas» → pastillas, «maxis» →
  maxxis).

Ensayado sólo-lectura contra las 1.898 palabras de producción con 74
búsquedas, y la corrección vieja contra la nueva en las 161 de la batería de
cliente: ninguna de la batería cambió. En vivo: «rock shox» 0 → 17
productos, «rock-shox» 0 → 17, «rock shox lyrik» 0 → 2; «royalbaby» da los 5
Royal Baby `[Prod 2026-12-04]`. Prueba: `supabase/tests/catalog_search_typing.sql`
(49 de 49 en la forma de producción). **La caja dice lo escrito cuando no
encuentra nada** (`search_overlay_view.dart`, en vivo desde Cloud Run
`storefront-html-00145-llx` `[Prod 2026-12-04]`): una
corrección que tampoco encuentra nada («fox float» → «fox flat») mostraba
«No encontramos «fox flat»», preguntaba por WhatsApp por la palabra
corregida y no anotaba la búsqueda en «Búsquedas»; ahora dice «No
encontramos «fox float»», pregunta por eso y lo anota.

**Las marcas de lo encontrado (2026-12-04, `20261204234000` en producción
`[Prod 2026-12-04]`; la caja, en Cloud Run `storefront-html-00145-llx`).** El
dueño, con «weinmann» en
la caja: «al lado sale categoría de llantas… eso está bien, pero quiero que
también… encuentre la marca en sí… que uno pueda seleccionar la marca y te
lleve a todos los productos de esa marca». Bosquejado primero en el lienzo
«Buscador de la tienda: Marcas» (WSuDi2yiwQAyZb74iz8hiU: escritorio «rock
shox» y «horquilla», teléfono «weinmann»). Lo que quedó:

- **Una sola lectura cuenta categorías y marcas:**
  `get_public_search_facet_counts_v1(tienda, término, agotados, modelos)`
  devuelve, para lo mismo que lista la búsqueda (con stock o con «Incluir
  agotados», más lo que se vende a pedido), cuántos hay por categoría activa
  y por marca activa de la tienda o global, con el nombre y el logo de
  «Inventario › Marcas». `get_public_search_category_counts_v1` queda como
  una vista de ella para el servidor que aún la pide. Medido sólo-lectura:
  8 búsquedas en 3,1 s juntas.
- **Bajo «Categorías», «Marcas»** (`_brands` de `search_suggestions.dart`):
  la marca que nombran las palabras va sola y lleva a su página,
  `/productos?brand=<id>` («Productos / RockShox», la misma del menú
  «Marcas»): «weinmann» → Weinmann 9, «rock shox» → RockShox 17 (las palabras
  juntas empiezan su nombre junto). Nombrada entre otras («llanta weinmann»)
  lleva a esa marca dentro de la búsqueda. Si no nombran ninguna, las cuatro
  con más productos encontrados, cada una dentro de la búsqueda («horquilla»
  → RockShox 16; «casco» → Radical Mountain 5, Xcool 3, Smith 2). Una palabra
  que sólo une («con») no nombra marcas, y lo que no es marca para un
  cliente (`isPublicProductBrand`: «Genérico», el país, el distribuidor) no
  sale. Al tocar RockShox se abren sus 17, el número que decía la caja.
- **El logo como en el menú:** insignia con el logo sobre su propio fondo
  (`--logo`, el pixel de arriba a la izquierda, como `menuBrandBadge`), de
  48 × 32 en la columna del escritorio y en píldora de 38 × 28 en el
  teléfono; sin logo, las iniciales; un logo que no carga deja las iniciales.
- **Con «Incluir agotados» los enlaces conservan la búsqueda y `stock=all`:**
  cada categoría y marca cuenta los agotados, y hasta el 2026-12-04 «Llantas
  18» de «weinmann» abría las 9 con stock.

## Trampas

- **Un concepto del buscador necesita al menos una palabra suelta**
  (`catalog_search_terms_terms_present`, 2026-11-21). «Guía de cadena» se
  escribió sólo con frases y la migración se cayó en el primer intento; lleva
  `chainguide` como palabra. Una palabra que ya dice otra pieza (como
  «guía» sola) no se pone: cambia lo que el buscador encuentra con esa
  palabra.
- **La cifra de una afirmación se saca de la misma consulta que usa la
  migración** (2026-11-21). La exploración contó 100 boletas con cadena y
  cassette sumando los trabajos del taller; la función cuenta sólo boletas
  pagadas, que son 43. El read-back exigía 50, falló después de aplicar y
  costó otra vuelta de `deploy_migration.sh`.

- **Una categoría con el nombre de otra no publicada no se podía guardar en el
  editor** (hasta el 2026-10-29, en el código; sale con la próxima
  publicación). Al guardar, el editor agregaba a la validación la dirección
  por defecto de *todas* las categorías activas, y «Frenos», «Ruedas»,
  «Dirección», «Transmisión» y «Cambios» existen también dentro de «Servicio»
  sin publicar. Las de Componentes, publicadas, chocaban con esas: «La ruta
  “frenos” ya pertenece a otra categoría». Una categoría sin publicar no abre
  ninguna dirección, así que ahora sólo cuentan las publicadas
  (`withPublishedFallbacks`) `[Repo 2026-10-29]`.
- Preguntar «¿qué lista la tienda para esta búsqueda?» con
  `get_public_products(p_only_in_stock := false)`. Desde `20261024050000` ese
  `false` con un término de búsqueda **amplía** a lo agotado cuando la tienda
  ofrece «Incluir agotados»; lo que el visitante ve por omisión es
  `p_only_in_stock := true` (lee la regla de stock de la tienda). Así se
  escribió primero `catalog_search_miss_record_v1` y el pgTAP lo pilló: una
  búsqueda que sólo encontraba agotados no quedaba (2026-10-24).
- Contar disponibilidad con `stock_quantity` crudo (los sets mienten).
- Creer que publicar la categoría publica sus productos, o al revés.
- Un producto nuevo sin foto no aparece en la tienda aunque esté marcado para
  la web: el catálogo del ERP lo pone en «Falta algo › Falta foto» y en «Por
  resolver». Sin categoría cae además en «General» en el taller.
- «Sin control de stock» no significa servicio. Un consumible del taller tampoco
  lleva stock, y toda regla que trate `track_stock = false` como «siempre
  disponible» lo publica (pasó hasta el 2026-10-09, arriba). La pregunta es el
  tipo de ítem (`product_type`, `purchase_treatment`), no el stock.
- El código de barras suele estar guardado como SKU: 178 SKU numéricos de 8, 12,
  13 o 14 dígitos con dígito verificador correcto, sin GTIN, y que no empiezan
  con 2 (los que empiezan con 2 son códigos internos) `[Prod 2026-10-09]`. Un
  dígito verificador correcto no prueba que el código sea real: «6901234…» es
  el número de muestra que traen productos genéricos chinos. Antes de copiar
  en bloque, mirar los prefijos (2026-10-10: 175 copiados, 2 descartados).
  **Corrige** «5 de 1.635 con EAN» (2026-10-02), que sólo miraba la columna
  `gtin`. Merchant: 79 de los 82 marcados van sin GTIN
  ([datos-estructurados](datos-estructurados.md)).
- Un precio cargado igual al costo: 35 de los 59 productos marcados que quedan
  bajo el costo con IVA tienen `price = cost` exacto `[Prod 2026-10-09]`.
- El distribuidor como marca: 41 productos tenían «Andes Industrial» de marca
  (y 32 «Taiwan», 43 «Aliexpress»), cargados a mano entre 2022 y marzo de
  2026; ningún camino actual copia el proveedor a la marca `[Prod 2026-10-11]`.
  La tienda no los publica como marca (`isPublicProductBrand`); la base usa la
  misma lista (`catalog_is_public_brand_v1`, comparada por
  `catalog_brand_in_name_contract_test.dart`).
- Una regla que arma una expresión regular por marca y por producto es lenta:
  con 186 marcas y ~230 candidatos sumó 1,6 s a `catalog_web_items_v1`, porque
  Postgres guarda pocas expresiones compiladas y recompilaba todas. Buscar la
  marca como palabra con `position` en el texto normalizado, normalizando las
  marcas una vez por lista, dejó la lista en ~2 s (`20261011020000`).
- La misma regla seguía costando 2,1 ms por producto (2026-12-09, R-39).
  Postgres desplegaba el nombre normalizado dentro de la búsqueda y lo
  normalizaba otra vez para cada una de las 178 marcas, y la lista copiaba
  la sugerencia en cuatro lugares: 754 llamadas para 205 productos. Con los
  dos CTE `materialized` es una llamada por producto de 0,14 ms, y la lista
  bajó de 1,8–2,8 s a 0,16 s con la misma respuesta (`20261209214300`)
  `[Prod 2026-12-09]`.

## En el código y la base

- Política: `packages/vinabike_public_core/lib/shared/models/public_product_visibility_policy.dart`
  (compartida por tienda y editor) y las claves `product_visibility_*`.
- Ocultos a propósito (2026-12-11): `products.web_hidden_at` y
  `web_hidden_reason`, el disparador `zzz_products_web_hidden_track`
  (`private.product_web_hidden_track`), la lectura pública
  `get_public_retired_product_v1` y la del build
  `get_retired_product_urls_v1` (`20261211201500`, `20261211214500`,
  `20261211223000`; pgTAP `supabase/tests/hidden_products_leave_google.sql`);
  la página, `services/storefront_html/lib/src/retired_product_view.dart`.
  En el ERP: `catalog_set_web_sale_v2` (ocultar con motivo),
  `catalog_correct_stock_v1` (el conteo, origen `catalog_web`),
  `catalog_hidden_details_v1` («Ocultos con stock») y
  `catalog_note_hidden_reason_v1` (el motivo de la ficha del producto);
  `lib/modules/website/catalog/catalog_hide_band.dart`,
  `catalog_hide_batch.dart` y `catalog_hidden_view.dart`.
- Funciones: `get_public_products` (y sus dueñas internas, en «Cuándo sale un
  producto»), `get_public_products_faceted_v2`,
  `get_public_product_facets_v2`, `get_public_product_category_counts`,
  `search_public_products`, `get_public_featured_products`, y
  `get_public_search_facet_counts_v1` (`20261204234000`): las categorías y
  las marcas de la caja del buscador, con el mismo universo que el filtro de
  categoría (`get_public_search_category_counts_v1`, `20261029230000`, lee
  de ella). La corrección de palabras: `catalog_search_correct_v1`
  (`20261204233000`), que la tienda ve con `get_public_search_correction_v1`.
  Los valores
  técnicos de los filtros salen de
  `spec_public_facet_values_compute_internal_v1(tienda, productos)` (interna;
  `20261007020000`), que los filtros piden sólo para los productos de las
  categorías elegidas. Desde `20261209203700` (R-46) se guardan con el
  documento del buscador (`catalog_search_documents.facet_values`). Las pasadas
  del buscador, la de cada minuto y la de cada noche, los guardan al armar
  cada documento (`catalog_public_facets_store_internal_v1`). Los filtros, los
  relacionados y «calza con» leen lo guardado
  (`spec_public_facet_values_stored_internal_v1`). Lo que la tienda no
  muestra, un documento borrado o uno anotado como viejo se calcula como
  antes. La regla de cómo se calcula una faceta sigue siendo una:
  `compute_internal_v1`.
- Relacionados (2026-11-21): `get_public_related_v2(tienda, producto, límite)`
  con las tablas `catalog_part_affinity` (pares de piezas que se venden
  juntas, con `workshop` para los pares de taller) y
  `catalog_product_popularity` (boletas de 12 meses por producto), que rehace
  `catalog_related_signals_refresh_v1` (pg_cron
  `vinabike_catalog_related_signals`, 07:41 UTC). La ficha
  (`get_public_product_page_v2`) arma `related` con ella. Desde
  `20261218230000` y `20261218231000` (R-132), la talla, el ancho de cadena y si
  es de niños, que los relacionados leían del nombre de cada producto en cada
  visita, se guardan con su documento del buscador (`related_size_label`,
  `related_chain_width`, `related_is_kids`) y se leen con el criterio de las
  facetas guardadas. Ensayado con los 503 productos ofrecidos: las listas no
  cambian y cada llamada baja de 23,4 a 22,1 ms `[Prod 2026-12-18]`.
- Guía de tallas (2026-12-15): los datos, en `spec_facts` de cada variante; el
  comando, `product_model_size_guide_save_v1`, con `product_size_fits_internal_v1`
  para leerlos (`20261215201743`; pgTAP `supabase/tests/product_model_size_guide.sql`);
  la guía pública, `public_size_guide.dart` del núcleo. En el ERP:
  `lib/modules/inventory/models/product_size_guide.dart` (lo que se escribe y
  sus validaciones) y `widgets/product_size_guide_block.dart`. En la tienda:
  `_SizeGuide` y `_BuyBar` de `product_page_view.dart`.
- Páginas: `product_catalog_page.dart`, `product_detail_page.dart`.
- Guía, páginas por medida y textos de Google de cada categoría: el registro
  `catalog_category_presentations_v1` de `website_settings`
  (`website_catalog_presentation.dart` y `website_catalog_guide.dart` del
  núcleo). El editor lo guarda con `saveCatalogPresentationForTenant`
  (`website_service.dart`), que valida contra
  `WebsiteCatalogPresentationRegistry.withPublishedFallbacks` y deja la
  versión con `record_website_version`.
- Catálogo del ERP (editor «Catálogo» y ruta `/website/product-visibility?tab=`,
  2026-10-10): `lib/modules/website/catalog/` — `website_catalog_workspace.dart`
  (pestañas Productos, Por resolver, Servicios, Categorías, Destacados,
  Búsquedas —`catalog_search_view.dart`, `catalog_search_controller.dart`,
  2026-10-24— y Reglas), `catalog_web_controller.dart` (una proyección para todas las
  pestañas), `catalog_web_service.dart` (sólo comandos `catalog_*`) y cada
  vista con su vista previa de la página real. Base: `catalog_web_items_v1`
  (la lista con el estado web de cada producto),
  `catalog_web_items_with_counts_v1` (2026-12-09, R-39: la lista y
  «Categorías» de una sola pasada, contadas por
  `catalog_category_counts_internal_v1`, interna),
  `catalog_set_web_sale_v1`, `catalog_copy_sku_to_gtin_v1` (y deshacer),
  `catalog_set_clearance_v1`, `catalog_set_price_mode_v1`,
  `catalog_classify_tax_v1`, `catalog_convert_item_v1`,
  `catalog_dismiss_issue_v1` (tabla `catalog_issue_dismissals`),
  `catalog_archive_empty_records_v1`, `catalog_category_counts_v1` (las
  categorías por separado, para la app publicada hasta la 1.0.93, que pide
  las dos lecturas; la app que pide la pasada única espera publicarse),
  `catalog_featured_suggestions_v1`, `catalog_replace_featured_v1`,
  `catalog_apply_brand_from_name_v1` y `catalog_restore_brands_v1` (con
  `catalog_brand_words_v1`, `catalog_brand_from_words_v1`,
  `catalog_brand_from_name_v1`, `catalog_brand_agrees_v1` y
  `catalog_is_public_brand_v1`). Las páginas
  viejas (`product_website_visibility_page.dart`, `featured_products_page.dart`)
  se retiraron; `/website/featured` redirige a la pestaña Destacados.
- Lista de precios: reglas en el núcleo (`website_catalog_price_list.dart`:
  grupos, planes, «qué incluye», el plan marcado, la calificación); la dibujan
  `catalog_price_list_view.dart` del servidor HTML y el widget Flutter
  `CatalogPriceListView` (tienda del ERP, Editar/Vista previa y la vista previa
  del espacio «Catálogo web»).
- Tienda HTML (fase 1, ruta oculta): `services/storefront_html/lib/src/`
  `catalog_page_model.dart` y `catalog_page_view.dart` (catálogo, categoría,
  búsqueda), `product_page_model.dart` y `product_page_view.dart` (ficha),
  `product_question_view.dart` («Pregunta por este producto»; sus palabras y
  el mensaje en `public_product_question.dart` del núcleo). Los
  filtros son formularios GET: el servidor junta los valores repetidos de una
  casilla (`brand=a&brand=b`) y descarta los campos vacíos antes de
  `WebsiteCatalogQuery.tryParse`.
- Guía y páginas por medida o marca (2026-10-23): el modelo es
  `website_catalog_guide.dart` del núcleo (`WebsiteCatalogGuide`,
  `WebsiteCatalogLanding`, `websiteCatalogLandingMinimumItems`), guardado en
  `guide` y `landings` de la presentación de la categoría
  (`catalog_category_presentations_v1`); la ruta es
  `['productos', 'categoria', slug, landing]` de `storefront_handler.dart`
  (301 desde la categoría filtrada y desde una página que ya no existe); el
  pedido de la lista suma el filtro fijo en `catalogRequestFor(landing:)`; la
  vista dibuja `_LandingLinks` y `_Guide` (`catalog_page_view.dart`) y Flutter
  `CatalogLandingLinks` y `CatalogCollectionGuideView`
  (`lib/public_store/widgets/catalog_collection_guide.dart`). En el editor,
  `_guide` y `_landings` de `editor_panel/catalog_section_controls.dart`, con
  los valores que publica la página en `WebsiteCatalogCanvasContext.filters`.
  El sitemap suma las páginas con al menos 3 productos
  (`_fetchListedCategoryLandings` de `scripts/generate_product_seo_snapshots.dart`,
  con la misma lectura que la tienda **y su misma llave pública**:
  `get_public_products_faceted_v2` no se le concede a `service_role`, y con
  esa llave la primera compilación con páginas escritas murió en 403 el
  2026-10-23; el camino no había corrido porque el registro aún no tenía
  páginas). Las cifras al día son
  `resolvePublicCatalogText` / `publicCatalogEditorText` de
  `public_catalog_seo.dart`; la paginación, `storefrontCatalogListedPage` de
  `storefront_seo_route.dart`.
- Plantillas: la de categorías es el dueño `@catalog/categories` de
  `website_catalog_presentation.dart` (`withCategoryTemplate`,
  `drawnCategory`); la de fichas, `website_product_page_template.dart`
  (ajuste `product_page_template_v1`), ambas en el núcleo. En el editor:
  `editor_panel/catalog_section_controls.dart` (`_CategoryLookScope`) y
  `editor_panel/product_page_controls.dart`, con las secciones de la ficha en
  `website_product_canvas.dart`.
