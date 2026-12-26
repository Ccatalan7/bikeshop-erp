---
titulo: Google Merchant Center y perfil de Google
resumen: por qué la cuenta de Merchant está suspendida, qué mira Google para levantarla, cómo se arma el feed y el papel de la ficha de Google y las reseñas
fuentes: [merchant-center, consolas-google, repositorio]
archivos: [supabase/functions/google-merchant-feed/index.ts, supabase/functions/_shared/google_merchant_feed.ts, supabase/functions/google-business-reviews/index.ts, supabase/functions/google-public-data-refresh/index.ts, supabase/functions/_shared/google_reviews.ts, lib/modules/website/services/google_business_service.dart]
tablas: [products, website_settings, google_reviews]
revisado: 2026-12-26
---

# Google Merchant Center y perfil de Google

## Lo esencial

Merchant Center pone los productos en Google Shopping y en las fichas de compra
de la búsqueda. La cuenta de Viñabike (5635601285) está **suspendida por
«Información engañosa»**: la apelación del 27-dic-2025 se rechazó y la consola
está en período de bloqueo, sin fecha para pedir otra revisión (2026-09-23)
`[Consola]`. El **2026-10-09 se pidió la nueva revisión por el formulario de
soporte**, con el saneamiento punto por punto `[Dueño]`.

**Cerrado para siempre (leído el 2026-10-29).** Google contestó el mismo
2026-10-09 a las 3:14, en una hora, al correo de la cuenta
(vinabikechile@gmail.com, caso de soporte en el asunto): mantiene «Información
engañosa», dice que se alcanzó el **número máximo de apelaciones** y que la
cuenta «no puede solicitar más revisiones». La consola dice lo mismo. El dueño
cuenta que cada apelación recibió esa misma respuesta automática `[Correo
2026-10-09]` `[Consola 2026-10-29]` `[Dueño 2026-10-29]`. Nadie leyó ese
correo durante tres semanas porque esta página decía que Google sólo escribe
si necesita datos. **Para ver un caso de soporte, se busca su número en
Gmail.** No se abre otra cuenta de Merchant para esquivar la suspensión:
Google lo trata como elusión y puede castigar las cuentas vinculadas, entre
ellas la ficha de Google. Shopping queda fuera. Lo que trae visitas es la
búsqueda normal y la ficha de Google.

## Qué mira Google en esa política

Que el sitio muestre quién es el negocio (identidad, dirección, contacto), el
**costo total** (envío, impuestos), las **condiciones de devolución**, y que lo
ofrecido se pueda cumplir (precio y stock reales). Se corrige arreglando el sitio,
sacando del feed lo que incumple y pidiendo revisión (típicamente ~7 días
hábiles) o apelando; los casos graves se suspenden sin aviso y casi no vuelven
`[MC]`. La reputación (ficha de Google, reseñas) también cuenta `[MC]`.

## Lo que ya está saneado (2026-09-23)

- Información de empresa en Merchant igual a la web: Viñabike, Álvarez 32 Local
  17, contacto@vinabike.cl, +56998357797; sitio verificado y reclamado; sin
  verificación de identidad pendiente `[Consola]`.
- Feed «PRODUCTS SOURCE 2»: 66 de 66 productos con precio y stock iguales a
  `get_public_products` `[Consola]`.
- Textos del sitio sin «Compra/Venta de bicicletas», páginas de envío,
  devoluciones, términos y privacidad publicadas, checkout funcionando
  ([checkout-y-pedidos](checkout-y-pedidos.md)).

## Lo que falta para pedir la revisión

1. ~~**Llegar a soporte**~~ — hecho el 2026-10-09. El formulario exige un ID
   de Google Ads de 10 dígitos; el dueño creó la cuenta de Ads ese día (Chile,
   pesos, a nombre de la razón social, **sin campañas ni gasto**) y se mandó
   el pedido con la opción «corregí la infracción, pero la cuenta está en
   período de bloqueo». El mensaje recorre identidad, costo total, políticas,
   feed y reputación. Google contestó en una hora con el rechazo
   definitivo; lo de «sólo escribe si necesita datos» era falso (ver arriba)
   `[Consola 2026-10-09]`.
2. ~~**Declarar envío y devoluciones** en los datos estructurados~~ — las
   devoluciones se declaran desde el 2026-10-04 (link a la página publicada). El
   envío **no**, a propósito: Google no puede acotar «Chile continental» y
   declarar todo Chile sería justamente información engañosa; en Merchant
   Center se configura en su propia consola ([datos-estructurados](datos-estructurados.md)).
3. **Ficha de Google y reseñas** al día (fotos, horario).
4. Fotos de 16 productos antiguos (pendiente del dueño, 2026-09-24).

## El feed

`google-merchant-feed` (Edge Function) arma el feed con la **misma proyección
pública** que la ficha y la misma regla de IVA del checkout: un producto sin
clasificación tributaria no entra. Campos propios de Merchant por producto:
`website_merchant_title`, `…_description`, `…_brand`, `…_gtin`, `…_mpn`,
`website_google_product_category`. Desde el 20-jul-2026 se usa la Merchant API
`[Repo: ONLINE_ORDER_OPERATIONS.md]`. La columna `gtin` casi no se usa (5 de
1.635, 2026-10-02), pero el código de barras real está guardado como SKU en 178
productos (dígito verificador correcto, sin el prefijo interno 2) `[Prod
2026-10-09]`: copiarlo a GTIN mejora el feed sin pedirle nada a nadie
([catalogo](catalogo-y-fichas.md)).

- **Las tallas y colores de un modelo van agrupadas** (2026-11-20). Las
  variantes de un modelo que van en el feed llevan el mismo `item_group_id`
  (el id del modelo), con su `g:color` y su `g:size`; un modelo con una sola
  variante en el feed no es grupo (`merchantVariantsOf`, lectura
  `get_merchant_product_models_v1`) `[Repo 2026-11-20]`. La guía de tallas
  (2026-12-15) no cambió el feed: Merchant no tiene un campo para la estatura,
  y los cuadros que la llevan se venden a pedido y no van en él
  ([catálogo](catalogo-y-fichas.md#la-guía-de-tallas-2026-12-15))
  `[Prod 2026-12-15]`.
- **Sin código de barras no es motivo para quedar fuera** (2026-10-08). Google
  marca la falta de GTIN o MPN como «rendimiento limitado», no como rechazo
  `[MC]`; el feed omite el identificador (nunca usa el SKU de la tienda ni
  declara `identifier_exists=false`) y el diagnóstico de la ficha lo muestra
  como aviso. La regla escrita el 24-jul-2026 lo excluía, pero nunca se había
  desplegado: la función seguía en la versión del 21-jul. Al desplegarla el
  2026-10-08 el feed cayó de 65 productos a 1 y se corrigió en el acto
  (`isAdvisoryMerchantIssue`) `[Prod 2026-10-08]`.
- **Quién entra lo decide el interruptor `is_google_merchant`** de cada
  producto, no la regla: 65 marcados y 359 listos (en stock, foto, precio, IVA
  y marca real) el 2026-10-08 `[Prod]`. Marcar los demás vale la pena recién
  cuando se levante la suspensión.
- **La marca es la del fabricante.** El 2026-10-08 se asignó la marca escrita
  en el nombre a 139 productos que tenían el proveedor, el origen o nada
  (Shimano, KMC, Kenda, Mavic, Continental, Rockbros…; 39 marcas nuevas del
  tenant). No se asignó cuando la marca del nombre es compatibilidad («para
  Shimano», postizas «para Trek»), distribuidor (Bettabikes, Garozzo) o dudosa
  (Vision, Avid de AliExpress, Camelbak que el nombre web ya no dice) `[Prod]`.

## Ficha de Google (Business Profile) y reseñas

- `google-business-reviews` es el proxy de la API de Business Profile; las
  reseñas se guardan en `website_settings` (`google_reviews_*`) y las refresca
  `google-public-data-refresh` (pg_cron `google-public-data-refresh-daily`, que
  mira cada hora si toca: una vez al día, y apenas llega el correo de Google que
  avisa de una nueva); el bloque `googleReviews` de la portada las muestra
  `[Repo]` `[Prod 2026-12-26]`.
- **De qué cliente es cada una (2026-12-26).** `google_reviews` guarda cada
  reseña con su cliente, y a quien ya la dejó no se le vuelve a pedir. De las 51,
  29 tienen cliente reconocido. Desde el 5-nov, que es cuando se empezaron a
  pedir, llegaron 12, y 8 eran de personas a las que se les pidió: 8 de 93
  pedidos (9 %). Las reglas están en `docs/architecture/avisos-del-taller.md`,
  «De qué cliente es cada reseña». Google deja guardar el texto hasta 30 días
  sin volver a leerlo: el de todas aparece recién con la cuenta conectada
  (Configuración › Horario de atención) `[Prod 2026-12-26]`.
- Desde el 2026-10-07 ese mismo refresco (y la sincronización del editor con
  la ficha) guarda dónde está el local: `seo_geo_latitude`,
  `seo_geo_longitude` y `seo_address_country_code`, campos básicos de Places
  sin costo extra. El nodo `BikeStore` los publica como `geo` y
  `addressCountry: CL` ([datos-estructurados](datos-estructurados.md)).
- Places (`google_maps_place_id`) también alimenta el autocompletado del checkout
  vía `google-places-proxy`.
- **Dónde estamos frente a la zona (2026-10-08)** `[Consola]`: buscando «taller
  de bicicletas viña del mar», Viñabike sale 5.º con 4,4★ y 36 reseñas; Betta
  Bikes lidera con 4,9★ y 110, Oxford Store tiene 174. Las fichas de la zona
  son pobres (Betta: una línea de descripción; Oxford: marcas; Adrenalina
  Sport: productos con precios mal cargados como «CLP 0»); la de Viñabike era
  la más vacía (sin descripción, redes, novedades ni productos). Las guías de
  ranking local de 2025–2026 coinciden en que pesan la ficha completa, la
  categoría precisa y el **ritmo** de reseñas nuevas, no sólo el total.
- **Cambios del 2026-10-08** `[Consola]`: descripción de 709 caracteres
  (servicios del taller, marcas, retiro y despacho) y categoría adicional
  «Tienda de bicicletas» sobre la principal «Bicicletería» (taller); ambas
  quedaron «pendientes» de la revisión de Google. «Alquiler de bicicletas» se
  descartó: el servicio existe en la lista de precios pero no tiene ninguna
  venta. El sitio en `https://vinabike.cl/`, Instagram `vina.bike`, cinco
  feriados cerrados (12 y 31-oct, 8 y 25-dic, 1-ene; en los siete feriados
  del último año hubo 0 ventas y 0 entregas) y nueve servicios con el precio
  de `/servicios` (Mantención Básica, Semi y Full, purgado, centrado,
  enrayado, fundas y piolas, tubeless y cámara) los guardó Codex el mismo día
  por encargo del dueño; los servicios quedaron «pendientes» hasta un día
  `[Consola 2026-10-08]`.
  **El 31-oct no estuvo cerrado (2026-12-09):** ese sábado el taller trabajó
  (5 cambios de estado, 2 ventas y 3 pagos), igual que el 4-abr y el 15-ago,
  y Maps lo mostró cerrado. Desde R-48 el calendario del taller está en la base
  (`workshop_calendar_days`: un sábado feriado abre salvo los irrenunciables);
  la ficha sólo lo tendrá cuando «Publicar» de Horario de atención mande
  también los días cerrados (`specialHours`) `[Prod 2026-12-09]`.
- **Fotos de la ficha (2026-10-09)** `[Consola]`: la empresa sólo ha subido
  el logo y la foto del frente del local (33,1 mil vistas) y **no tiene foto
  de portada**. Buscando «taller de bicicletas viña del mar», la miniatura del
  paquete local mostró otra foto (una bici en la costa con una palmera) que no
  está entre las de la empresa: es de un cliente. Google elige la miniatura
  según la búsqueda; buscando «Viñabike» sí sale el frente. Lo que le da
  opciones es una portada y más fotos del exterior; las de clientes no se
  pueden borrar, sólo reportar si no corresponden. El diálogo de portada del
  panel del buscador vive en un marco: su archivo no se alcanza ahí, pero sí
  abriendo directo `https://www.google.com/local/business/u/2/<id de la
  ficha>/promote/photos/cover`. El dueño subió esa misma foto como portada
  el 2026-10-09; quedó «pendiente» de revisión de Google. El 2026-10-23 el
  panel de fotos ya la muestra como portada sin «pendiente», pero la
  miniatura del paquete local para «taller de bicicletas viña del mar» sigue
  siendo la foto del cliente: la portada sola no cambió la elección de
  Google; lo que queda es sumar fotos del frente con el letrero visible
  `[Consola 2026-10-23]`.
- **Pedido automático de reseña** (2026-10-08): tres horas después de cada
  entrega, el cliente recibe por WhatsApp el enlace de reseña del lugar
  (`https://search.google.com/local/writereview?placeid=…`), una vez al año
  por cliente. Lo arma `process_whatsapp_review_requests_v1` con la plantilla
  `resena_google_v1`; se enciende en Configuración › WhatsApp cuando Meta
  aprueba la plantilla. ~38 entregas al mes llevan celular chileno. El texto
  pregunta cómo le fue a todos por igual: pedir reseñas sólo a los
  conformes («review gating») va contra las reglas de Google. **Encendido
  el 2026-11-05 a las 15:27 de Chile**, con la plantilla aprobada: la primera
  pasada tomó las entregas de los tres días anteriores, mandó 11 (las 11
  `delivered` por Meta) y omitió una sin celular `[Prod 2026-11-05]`.
  **Con botón desde el 2026-11-07** (20261107120000): `resena_google_v2` saca
  el link del texto. Lleva el pie del taller y el botón «Dejar una reseña» con
  el lugar como sufijo de la misma dirección. Creada en Meta ese día; sale
  apenas la aprueba y mientras tanto sigue la `_v1` `[Prod 2026-11-07]`.
  **Resultado al 2026-11-11:** 21 pedidos enviados y 42 reseñas con 4,5 (36 y
  4,4 el 8-oct). Tres reseñas de 5 estrellas llegaron en las 24 horas
  siguientes al primer envío (5-nov 18:01 y 18:24, 6-nov 13:29), según las
  fechas de las más nuevas que guarda `google_reviews_data` `[Prod 2026-11-11]`.
- **El mapa se lleva los clics del taller (2026-11-11).** Del 14-oct al 10-nov,
  «taller de bicicletas viña del mar» dio 116 apariciones a vinabike.cl en el
  puesto 3 y sólo 3 clics, y «taller de bicicletas», 71 apariciones en el
  puesto 8,4 y ninguno. En esas búsquedas Google pone arriba el paquete local
  (mapa con tres negocios), y quien llama o pide cómo llegar desde la ficha no
  aparece como clic en Search Console. Para el taller, la ficha y sus reseñas
  pesan más que la página `[GSC 2026-11-11]`.

- **Lo que trae la ficha, mes a mes (2026-12-25).** Interacciones de julio a
  diciembre de 2026: 84, 81, 133, 98, 142 y 159. Cómo llegar: 48, 39, 71, 33,
  82 y 98; llamadas: 15, 20, 24, 25, 12 y 28; WhatsApp: 7, 7, 12, 10, 14 y 14;
  sitio web: 14, 15, 26, 30, 34 y 19. La vieron 5.583 personas en seis meses.
  Desde el centro de Viña y sin sesión, el mapa la pone 3.ª en «taller de
  bicicletas viña del mar», 2.ª en «arreglo de bicicletas», 1.ª en
  «bicicletería» y 7.ª en «repuestos de bicicletas»; con la sesión del dueño
  el orden cambia. Tiene 51 reseñas (4,6); los talleres vecinos, de 55 a 285.
  Las diez últimas estaban sin responder `[Consola 2026-12-25]`.

## Trampas

- Editar la ficha desde el panel «Tu negocio en Google» del buscador: el
  editor vive en un marco, se maneja por coordenadas y cada «Guardar» queda
  «pendiente» unos 10 minutos. El clasificador de Claude Code puede bloquear
  ese «Guardar» como «commit en una app conectada» aunque el dueño lo haya
  pedido; no se insiste ni se rodea: se reporta lo que quedó sin guardar.
  El 2026-10-08 el dueño lo resolvió pidiendo que lo hiciera Codex
  (`codex exec -m gpt-6-astra -c model_reasoning_effort="ultra" -s
  danger-full-access`, que maneja su Chrome con computer use): guardó todo
  en ~25 min. Crear cuentas (Google Ads) no se delega: es una regla dura.
  El 2026-10-09 el mismo clasificador bloqueó **subir** la foto de portada
  (el archivo al campo del diálogo), no sólo los «Guardar».
- Guardar el horario especial puede **borrar una excepción antigua que el
  editor no muestra** (una del 21-jul apareció recién en el aviso de
  guardado); Codex la conservó. Leer el aviso antes de confirmar.

- El formulario de soporte (`gethelp`) pide, en este orden: la política,
  correo como contacto, la cuenta Merchant, si Ads está suspendida para
  Shopping, la empresa, si eres administrador, si das a Google acceso
  temporal para cambiar la cuenta (se contestó que no: sólo avisa que la
  ayuda puede tardar más), la infracción, la URL, el nombre del feed, el país
  de los anuncios, la opción del caso y el resumen. El clasificador de Claude
  Code bloqueó **elegir el país** como «transacción real» aunque el dueño
  había pedido mandarlo (2026-10-09): el agente llena hasta ahí y deja el
  mensaje listo para pegar; país, resumen y «Enviar» los hace el dueño.
- Abrir una cuenta de Merchant nueva para escapar de la suspensión: va contra la
  política.
- Un precio o stock distinto entre el feed, el JSON-LD y la página: es justo lo
  que dispara la sanción. Por eso lo que el proveedor trae (se compra con su
  plazo desde el 2026-11-20) va al feed como `backorder` con
  `availability_date` (el plazo máximo en días hábiles desde hoy,
  `merchantBackorderDate`) y el JSON-LD dice `BackOrder`: decirle a Google «en
  stock» para venderlo más sería la disponibilidad falsa que castiga, aunque la
  página sólo diga «Despacho en 3 a 5 días hábiles» `[Repo]`.
- Creer que el feed y la tienda leen reglas distintas: es la misma proyección.

## En el código y la base

- Funciones: `google-merchant-feed` (`_shared/google_merchant_feed.ts`),
  `google-product-diagnostics`, `google-business-reviews`,
  `google-public-data-refresh`, `google-places-proxy`.
- ERP: `Integraciones` del editor; `google_business_service.dart`.
- Datos: campos `website_merchant_*` de `products`; `google_*` de `website_settings`.
