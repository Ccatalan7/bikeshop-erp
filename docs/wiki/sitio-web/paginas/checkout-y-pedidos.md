---
titulo: Carrito, checkout y pedidos online
resumen: cómo compra un cliente en vinabike.cl, qué pagos acepta, qué pasa con el stock, la venta y los correos, y dónde opera el pedido el equipo
fuentes: [repositorio, editores-de-sitios, ingreso-con-google]
archivos: [supabase/migrations/20261222020000_online_transfer_stock.sql, supabase/migrations/20261222021000_online_transfer_receipts.sql, supabase/migrations/20261222022000_customer_transfer_notice.sql, supabase/functions/mail-sync/transfer_receipt.ts, lib/modules/website/widgets/online_order_transfer_flow.dart, supabase/migrations/20261231321000_a_transfer_that_did_not_arrive.sql, lib/modules/website/widgets/transfer_not_arrived_dialog.dart, docs/runbooks/ONLINE_ORDER_OPERATIONS.md, supabase/migrations/20261201120000_mercadopago_unpaid_orders_close.sql, supabase/functions/_shared/mercadopago_order_settlement.ts, supabase/functions/_shared/mercadopago_payment_application.ts, supabase/functions/_shared/mercadopago_paid_amount.ts, supabase/functions/_shared/transactional_email/templates.ts, supabase/migrations/20261013120000_mercadopago_paid_amount_includes_shipping.sql, supabase/migrations/20261013150000_online_order_test_flag.sql, services/storefront_html/lib/src/checkout_page_view.dart, services/storefront_html/lib/src/checkout_page_script.dart, services/storefront_html/lib/src/checkout_records_script.dart, services/storefront_html/test/google_at_checkout_test.dart, services/storefront_html/tool/local_checkout_seed.sql, supabase/migrations/20261006090000_public_checkout_processes_signed_in_transfer.sql, docs/user-guides/WEBSITE_ONLINE_SALES_USER_GUIDE.md, lib/public_store/pages/checkout_page.dart, lib/public_store/pages/order_confirmation_page.dart, lib/public_store/providers/cart_provider.dart, lib/public_store/services/public_checkout_capability_service.dart, lib/modules/website/pages/online_orders_page.dart, lib/modules/website/widgets/online_order_sheet.dart, lib/modules/website/services/online_order_shipping_label_pdf.dart, lib/modules/website/widgets/online_order_shipping_label_dialog.dart, lib/modules/website/widgets/shipment_receipt_dialog.dart, lib/modules/website/services/online_order_shipment_service.dart, lib/modules/website/models/online_order_shipment.dart, lib/modules/website/widgets/online_order_shipment_section.dart, supabase/migrations/20261013210000_online_order_shipment_receipt.sql, supabase/migrations/20261013220000_transactional_email_brand_from_site_theme.sql, supabase/migrations/20261013230000_online_order_shipment_email_preview.sql, supabase/migrations/20261014010000_online_order_shipment_expense.sql, supabase/migrations/20261014020000_online_order_shipment_expense_skips_tests.sql, supabase/migrations/20261014030000_online_shipping_zones.sql, supabase/migrations/20261121120000_bike_shipping.sql, supabase/tests/online_shipping_bikes.sql, lib/modules/website/pages/shipping_zones_page.dart, lib/modules/website/models/shipping_zone.dart, lib/modules/website/widgets/shipment_expense_fields.dart, supabase/functions/preview-transactional-order-email/index.ts, lib/shared/widgets/email_html_view.dart, lib/modules/website/services/mercadopago_service.dart, supabase/migrations/20261009020000_online_order_push_alert.sql, supabase/functions/push-notification/online_order_push.ts]
tablas: [online_transfer_settings, online_transfer_stock, online_transfer_receipts, online_orders, online_order_payment_settlements, online_order_items, online_order_inventory_reservations, online_order_access_tokens, online_order_payment_preferences, online_order_events, online_order_official_documents, online_order_corrections, online_order_shipments, online_shipping_zones, online_shipping_rate_tiers, online_shipping_bike_categories, expenses, expense_attachments, website_settings]
revisado: 2026-12-30
---

# Carrito, checkout y pedidos online

## Lo esencial

El cliente arma el carrito, elige retiro o envío, paga con **Mercado Pago** o
**transferencia**, y el pedido aparece en el ERP (`Sitio Web > Pedidos online`,
`/website/orders`) con una alerta. El runbook que manda es
`docs/runbooks/ONLINE_ORDER_OPERATIONS.md`; esta página resume `[Repo]`.

## Cinco cosas que no se confunden

Pedido (lo que pidió), pago (la evidencia del banco o Mercado Pago), venta ERP
(dueña del stock y los asientos), comprobante del operador de pago (no
tributario) y boleta electrónica (DTE del SII). Hasta que exista una integración
DTE verificable, los PDF dicen «Comprobante de pedido — no constituye documento
tributario» `[Repo]`.

## El recorrido del cliente

1. **Carrito** (`/carrito`): desde el 2026-10-06 lo dibuja el servidor HTML.
   Lo que el visitante eligió vive en su navegador (el mismo documento que
   lee `CartProvider`, con su candado entre pestañas); la página pide
   `/carrito/lineas` y el servidor vuelve a leer precio, stock y tasa de IVA
   de cada producto, ajusta al stock y dibuja líneas y resumen con la misma
   regla de IVA que el checkout (`StorefrontTaxSummary`, en el núcleo). Un
   producto sin tasa bloquea «Proceder al pago» `[Repo]`. Desde el
   2026-10-24, bajo las líneas, **«Te puede faltar»**: lo que
   `get_public_product_fits_v1` dice que calza con las tres primeras líneas
   (cámaras para un neumático, neumáticos para una cámara), en stock, que no
   esté ya en el carrito, hasta cuatro y de un solo tipo bajo un solo título
   (manda la primera línea que tiene). Viene en `more` de `/carrito/lineas`
   —`/checkout/lineas` nunca lo lee y si la lectura falla el carrito sale sin
   él— y su «Agregar» escribe por el mismo dueño del carrito
   (`window.vinabikeCart.add`; en Flutter `CartProvider.addProduct`) con su
   `add_to_cart`. Las palabras viven en `CartSuggestionsCopy` (núcleo). Con
   el neumático CST 26 x 2.10 ofrece cuatro cámaras aro 26 y, al agregar una,
   entra la siguiente `[Prod 2026-10-24]`.
   Carrito y checkout tienen desde ese día el aspecto de la tienda nueva
   (títulos y botones como se escriben, cada sección y el resumen en su
   tarjeta, las fotos en el tile); en el checkout fue sólo CSS y palabras, su
   lógica no cambió. El checkout Flutter ya no se ve en la tienda (sale a
   `/checkout` con carga completa) y sólo recibió las mismas palabras `[Repo]`.
2. **Checkout** (`/checkout`): `get_public_checkout_capabilities` dice qué
   métodos y entregas están activos; `quote_public_online_shipping` cotiza el
   envío **con la región de la dirección** (ver «Despacho por zona»);
   `google-places-proxy` autocompleta la dirección. Un producto sin tasa
   de IVA explícita bloquea el checkout `[Repo]`. Desde el 2026-10-06 lo
   dibuja el servidor HTML (d487113c): manda el formulario y los medios de
   pago; el navegador pide `/checkout/lineas`, cotiza y crea el pedido con
   **las mismas llamadas** que Flutter, y guarda el mismo registro de
   recuperación (`CheckoutSessionStore`: intento, recibo, acceso al pedido,
   resultado del carrito), que también lee la app. Con la sesión del cliente
   (`sb-<ref>-auth-token` de Flutter, renovada si venció) liga el pedido a su
   cuenta y guarda la dirección `[Repo]`.
3. **Crear el pedido:** `create_public_online_order_with_access` congela precio,
   costo e IVA por línea, **reserva** las unidades (disponible = físico − reservas
   activas, para que dos clientes no compren la última) y devuelve un token de
   acceso `[Repo]`.
4. **Pago:**
   - Mercado Pago: `mercadopago-create-preference` → pago en Mercado Pago →
     `mercadopago-webhook` (firma HMAC validada antes de nada, se vuelve a
     consultar el pago por API) → el pago se confirma en una transacción
     propia antes de crear la venta ERP. Las preferencias vencen
     (`mercadopago-expire-preferences`). El despacho va en la preferencia
     como `shipments.cost` y **Mercado Pago sí lo cobra**, pero lo informa
     aparte: el pago trae `transaction_amount` (productos) y
     `shipping_amount` (despacho); lo que vale para el pedido es la suma
     (`mercadoPagoOrderPaidAmount`). Los intereses de cuotas que paga el
     comprador quedan en `total_paid_amount` y no son del pedido `[Repo]`
     `[Prod 2026-10-13]`.
   - Transferencia: el pedido queda pendiente con las instrucciones; se
     confirma con **Confirmar transferencia** (cartola, monto exacto, fecha,
     referencia), nunca editando el estado a mano. Confirmar un pago, revisarlo
     o devolverlo es de quien lleva la contabilidad
     (`confirm_online_order_payment` la pide); ver los pedidos, contar, confirmar
     el stock, prepararlos y entregarlos, de cualquiera del equipo. A quien no
     la lleva, la ficha le dice «Pago por confirmar» `[Repo 2026-12-29]`.
5. **Confirmación** (`/pedido/:id`): se abre con el token
   (`get_public_online_order_by_access_token`); `noindex`. Correo transaccional
   por `send-transactional-order-email` (Resend). Desde el 2026-10-06 (fase 3c)
   la dibuja el servidor HTML: el marco es el mismo para todos (con los datos
   de transferencia del editor) y el navegador toma el token de la pestaña,
   cierra el carrito una vez, **verifica** el regreso de Mercado Pago con
   `mercadopago-get-payment` antes de creerle a `?status=` y lee el pedido. El
   PDF del resumen lo arma el servidor (`POST /pedido/resumen.pdf`, token en el
   cuerpo) con el mismo código que la app (`buildOrderSummaryPdf`, núcleo)
   `[Repo]`. Hasta el 2026-11-03 esa ruta respondía «Pedido no encontrado» a
   todo pedido real: la lectura del servidor (`publicOrder`) le pasaba el texto
   de la respuesta sin decodificar, y las pruebas usaban un doble que devolvía
   el mapa ya armado. Ahora decodifica, y `public_reads_test.dart` lo prueba
   contra un servidor local `[Repo]`. **Una pestaña sin el token** que llega
   desde Mercado Pago (otra pestaña, otro navegador o la app de Mercado Pago)
   cambia el `preference_id` que Mercado Pago agrega a la vuelta por un acceso
   nuevo de sólo lectura (`issue_public_online_order_return_access_v1`,
   `20261116001300`): la preferencia tiene que ser la que el servidor creó para
   ese pedido, del mismo tenant y de los últimos 30 días, y un pedido recibe a
   lo más 20 accesos por hora. Con él sigue el camino de siempre: verifica el
   pago, cierra el carrito y mide `purchase`. Sin eso, la página dice que se
   abre en la pestaña del pedido o que se revise el correo `[Repo]`
   `[Prod 2026-11-15]`.

## Transferencias con stock confirmado

**Encendida desde el 2026-12-23.** [Shopify y WooCommerce](../fuentes/editores-de-sitios.md#transferencia-bancaria-2026-12-21)
dan las instrucciones al terminar la compra. El taller quiere autorizar la
transferencia después de revisar existencias. Los pasos 4 y 5 y la tabla de
correos de más abajo describen lo que rige si se apaga. [Ed] [Dueño]

- `confirmed` en el pedido significa que el checkout lo procesó. La venta
  `sent` aún no movió stock. La decisión del taller tiene su propia hora en
  `online_transfer_stock.confirmed_at`. Se suman las líneas y componentes de
  sets, se restan los compromisos del taller y de otros pedidos, y se respeta
  lo reservado para este mismo pedido. El clic vuelve a comprobar y renueva
  la reserva con el plazo configurado. [Repo]
- En vivo, **Confirmar stock** aparece en Hoy desde la creación, incluso para
  pendientes anteriores. **Confirmar pedido** en la ficha pone en cola el
  aviso con la cuenta y la casilla del [editor](editor-del-sitio.md).
  Cada producto dice lo que el ERP cree tener y **Contar** lo corrige con lo
  que hay en el estante (`count_online_order_shelf_v1`, 2026-12-23), también ya
  confirmado (`20261223380000`): si no alcanza, deja de estar confirmado, vuelve
  a Hoy y ofrece **Avisar al cliente**, y el correo con la cuenta que no haya
  salido ya no sale. Marcar «está» sin corregir la ficha no sirve: el pago
  descuenta la venta y se frena por falta de stock. Antes de la autorización el
  recibo y Mi cuenta piden esperar. La página del pedido con token usa la
  misma cuenta que quedó en el correo. Las 24 horas hasta **Transferencia sin
  llegar** se cuentan desde la autorización, aparte del plazo de reserva. [Repo]
- **En qué va, dicho igual en todas partes** (`20261224070000`). WEB-26-00027 pasó
  más de un día por confirmar: «Hoy» lo sabía, la lista decía «Esperando
  transferencia» con «Por atender» en cero y el asistente, «Confirmado».
  `online_transfer_waits_internal` es la única regla y la preguntan Hoy, la lista
  (`online_orders_waiting_v1`), el panel del chat y el pedido citado. Contar y
  confirmar eran dos pasos y el segundo quedó sin hacer: con un solo producto,
  **Guardar y confirmar** hace los dos. `[Prod 2026-12-24]`
- **No depende de un clic** (`20261223330000`). Tras una hora con el taller
  abierto, el reloj `web_transfers` confirma solo si sobra al menos una unidad
  de cada producto, se contó, llegó o se vendió en los últimos 90 días
  (`stock_seen_lately_internal`, `20261223400000`: 73 de los 218 de la web con dos
  o más), llevan control de stock, no hay un comprobante esperando y
  el celular no es de relleno. Lo demás queda para una persona, con el aviso
  «Pedido web sin confirmar». Lo confirmado por el reloj no pasa solo a listo
  para retirar al pagarse: nadie ha visto el producto. `[Prod 2026-12-23]`
- **Se le recuerda una vez** (`20261223390000`): unas cuatro horas antes de que
  venza lo apartado, a las nueve si eso es de madrugada, o la tarde anterior. Los
  dos correos con la cuenta y la página del pedido dicen «Apartado hasta»
  (`PublicTransferNotice` y `order_page_script.dart`). Lo manda el mismo reloj
  (`online_transfer_stock.remind_at`) y su texto es el único opcional del
  [editor](editor-del-sitio.md): vacío, no sale. `[Repo]`
- **La plata llegó y la unidad no está** (`20261223410000`): el pago manual ya no
  se rechaza. `online_transfer_wait_for_stock_internal` suelta lo apartado, anula
  la venta que no había movido nada y deja la línea como `on_order` sin
  proveedor; desde ahí corre el circuito de [lo que viene a pedido](#cotizaciones-stock-y-a-pedido):
  la venta nace al llegar o se devuelve la plata. El pago que trae comprobante y
  cartola sigue exigiendo el stock. `[Prod 2026-12-23]`
- **Se confirmó y no llegó** (`20261231321000`, 2026-12-30): «La transferencia no
  llegó», en el menú del pedido, deshace la confirmación sin devolución. El pedido
  vuelve a esperar, el pago queda anulado con su nombre, el producto regresa y se
  aparta un día, y el correo que no salió no sale. Ya despachado o entregado, la
  venta queda por cobrar y el pedido lo dice («Entregado, sin pagar»). Se puede
  confirmar otra vez: la llave del pago era fija por pedido y la segunda chocaba,
  y lo que la venta tiene afuera se contaba sin restar lo que volvió. Pasos en el
  [manual](../../../runbooks/ONLINE_ORDER_OPERATIONS.md#se-confirmó-y-la-plata-no-llegó).
  En la base desde ese día; el botón sale con la versión 1.28.0. `[Prod 2026-12-30]`
- Quien compró antes del encendido ya tenía la cuenta: su página no cambia, el
  reloj no lo toca y una persona lo puede confirmar. `[Prod 2026-12-23]`
- La ficha dice si el número es de relleno («Celular por confirmar») y si la
  cartola trae el abono. Ninguna de las dos frena. `[Prod 2026-12-23]`
- El comprobante es opcional. Lo que más llega es el **aviso del banco de quien
  transfiere**, a los minutos: el cliente pone nuestro correo al transferir. No
  trae el número WEB; se une al único pedido pendiente con el mismo total y el
  mismo nombre, y «Hoy» lo muestra al tiro. Por eso el correo de stock confirmado invita a
  poner esa dirección. `[Prod 2026-12-21]`
- [Correo y banco](../../../architecture/bank-reconciliation-contract.md)
  requieren un pedido inequívoco y un abono libre que lo identifique por el
  nombre o el código. La cartola llega dos o tres veces al mes, así que cerrar
  solo es la red, no la vía rápida. Claude
  transcribe y la base decide. La duda queda en Correo y, si se conoce el
  pedido pendiente, en su ficha y en Hoy. El pago manual conserva fecha y
  referencia. Ambos caminos usan la misma venta, pago y cola. El retiro
  pagado y saldado pasa a listo en el mismo momento y manda un solo correo, el de
  «Retiro», que dice que el pago llegó y que puede venir. «Pago confirmado» queda
  para despacho (`20261222023000`). Las cotizaciones y los productos que se
  compran a pedido mantienen sus circuitos de abajo. [Repo]

## Cotizaciones (stock y a pedido)

Desde el 2026-11-02 un cliente puede cotizar en vez de comprar: lo que está en
stock y lo agotado, juntos. Pedido del dueño: «todos los productos agotados
deberían estar disponibles como agregar a una cotización… el cliente arma una
cotización, nos llega a nosotros, confirmamos disponibilidad rápidamente con
nuestros proveedores, y le enviamos una respuesta… él la puede aceptar,
modificar o rechazar». Plan: [Cotizaciones y pedidos a pedido](https://claude.ai/artifact/DNSj2Me7W9wxewsrt8V8sR) `[Dueño]`.

1. **Ficha**: un producto agotado con precio que el taller cotiza sin stock
   (su ficha o su marca, ver [catálogo](catalogo-y-fichas.md#agotados))
   muestra la caja de cotizar («Te lo conseguimos» desde el 2026-11-20; antes
   «Cotízalo a pedido») con cantidad y «Agregar a la cotización»; uno
   que no, «NO DISPONIBLE» y la pregunta; uno en stock, el enlace «Agregar a
   una cotización» bajo el carrito. Se guarda en este navegador
   (`vinabike.quote.lines`, como el carrito) `[Repo]`. Lo que el proveedor
   trae ya no se cotiza: desde el 2026-11-20 se compra directo con su plazo
   (ver [compra directa con plazo](#compra-directa-con-plazo)); la caja de
   cotizar dice «Te lo conseguimos» `[Repo]`.
2. **`/cotizacion`**: el servidor HTML dibuja el marco y el script arma la lista
   con `/cotizacion/lineas`, que trae por línea cómo se ofrece más allá del
   stock (`offer`: `on_order` con su plazo, `quote` o `none`). Lo que se
   cotiza no se recorta al stock; lo que no, se pide hasta su stock («Es lo
   que hay: no lo traemos a pedido») y, agotado, queda marcado «Agotado · ya
   no lo cotizamos» y no se envía. La base lo hace cumplir igual: la solicitud
   rechaza más allá del stock lo que no se ofrece (`quote_product_not_available`
   con `hint = not_offered_sold_out`), y el equipo en el ERP cotiza lo que
   quiera `[Repo]`.
   **Enviarla pide la cuenta** (dueño, 2026-11-02: «si es necesario que tenga
   cuenta, no queremos estafadores mandando mierda»): sin sesión la caja dice
   «Entrar o crear cuenta» y vuelve a `/cotizacion` con la lista guardada
   (`vb-after-login`). Con sesión muestra el nombre, el correo y el teléfono de
   la cuenta («Editar mis datos» lleva a `/cuenta/perfil`) y una sola pregunta,
   «¿Por dónde te avisamos?»: **Correo, WhatsApp o los dos** («que el cliente
   pueda elegir, si quiero uno u otro o los dos»), WhatsApp sólo si la cuenta
   tiene teléfono; la primera vez marca Correo y después recuerda lo elegido
   (`vinabike.quote.notify`). Llama `request_public_customer_quote_v1` con la
   sesión y una llave por envío; el pedido ya no trae datos de contacto
   `[Repo]`. La base niega sin cuenta (`quote_account_required`, también a una
   cuenta inactiva) y toma el contacto de la ficha del cliente
   (`20261102175500`) `[Prod 2026-11-02]`.
3. **La base arma el borrador sola**: confirma lo que está en stock (menos lo
   apartado para pedidos web) al precio publicado y lo que una revisión
   «available» del portal del proveedor de menos de 48 h respalda; lo demás va
   a una tarea por proveedor con el mensaje para su vendedor, y avisa al ERP
   (`customer_quote_requested`) `[Prod 2026-11-02]`. El plazo que propone es lo
   que ese proveedor ha demorado, y lo que viene de AliExpress se busca solo en
   vez de abrir una tarea
   ([contrato](../../../architecture/aliexpress-connection-contract.md#lo-que-un-cliente-pide-cotizar-en-la-web))
   `[Prod 2026-12-29]`.
4. **El enlace del cliente** va en el fragmento (`/cotizacion#t=…`): nunca llega
   al servidor ni a un `Referer`, y el script lo saca de la barra apenas lo lee.
   La base guarda sólo su SHA-256. Abrir el enlace sólo lee; aceptar, pedir
   cambios o rechazar es siempre un clic en la página, así un escáner de correo
   que sigue el enlace no responde nada `[Repo]`.
5. **Respuestas**: `respond_public_customer_quote_v1` con llave de operación.
   Pedir cambios reemplaza la oferta y arma un borrador nuevo que conserva lo ya
   confirmado y fresco que no sube; rechazar cierra la oferta. Aceptar ya no va
   por aquí (`quote_accept_requires_checkout`): es el checkout de la oferta, el
   punto 9 `[Prod 2026-11-02]`. Una
   oferta vence a las 72 h (`vinabike_expire_customer_quote_offers`, cada 15
   minutos) `[Prod 2026-11-02]`. Después de pedir cambios, la página muestra la
   oferta anterior atenuada con el aviso de que viene una nueva `[Repo]`.
6. **Mensajes al cliente**: cada hito (recibida, oferta, recordatorio 24 h antes
   de vencer, aceptada) deja una fila en `customer_quote_messages`, **sólo por
   lo que eligió el cliente** (`notify_email`, `notify_whatsapp`; desde
   `20261102175500` no hay correo de respaldo para quien eligió WhatsApp;
   «recibida» y «aceptada» existen sólo por correo). Los datos de contacto
   siguen a la cuenta: si el cliente cambia su nombre o su teléfono en «Mi
   cuenta», o el equipo corrige su ficha, sus cotizaciones (no rechazadas ni
   anuladas) y lo que falta enviar toman el dato nuevo, con su evento
   `contact_updated`; si la cuenta queda sin teléfono, la cotización deja
   WhatsApp y avisa por correo. Con su enlace, el cliente cambia sus avisos
   («Avisos por correo · Cambiar», `update_public_customer_quote_notify_v1`)
   mientras la cotización está por confirmar, con oferta o aceptada: lo omitido
   por un cambio vuelve y la oferta vigente sale por el canal nuevo
   `[Prod 2026-11-02]`. El correo lo
   manda `send-transactional-order-email`, con el mismo remitente y un enlace
   nuevo cada vez; el WhatsApp queda «Por enviar» para el equipo, que lo manda
   con «Abrir WhatsApp» y lo marca, porque no hay plantilla aprobada con enlace.
   Una oferta que deja de valer (aceptada, rechazada, con cambios, vencida o
   anulada) ya no se manda: su mensaje queda omitido y el aviso al equipo se
   apaga `[Prod 2026-11-02]`.
   **Que no hay también se contesta** (`20261230050000`): con todas las líneas en
   «No hay», **Avisar que no hay** manda el mensaje `unavailable` por donde
   eligió el cliente, con la nota de cada producto y una general, y cierra la
   cotización. En la base queda `cancelled` con `answer = none`, para que la lean
   las versiones anteriores de la app; la página y Mi cuenta reciben
   `closedAs = unavailable` y dicen «Por ahora no lo tenemos», sin montos. Hasta
   ese día una oferta sin productos no se podía mandar y «Anular» no le avisa a
   nadie: con 240 agotados que se pueden cotizar, el cliente podía quedarse
   esperando para siempre. Se vio con la primera cotización de un cliente
   `[Prod 2026-12-29]`; la página y el botón salen en la próxima versión.
   **Pedir lo mismo otra vez es la misma cotización** (`20261230120000`). Ese
   mismo cliente la mandó de nuevo a los 92 segundos para agregar un comentario
   más largo, y quedaron dos que contestar. Mientras nadie le ha respondido (sin
   oferta mandada, de los últimos siete días), los mismos productos en las mismas
   cantidades agregan el comentario a la que ya está, sin repetir el correo de
   recibida, y el equipo recibe «Cotización: agregó un comentario». Con otra
   cantidad u otro producto es otra, y también si el comentario ya no cabe
   `[Prod 2026-12-29]`. La página lo dice al enviar: «Agregamos tu comentario a tu
   cotización …», desde la próxima versión.
7. **En el ERP**, Ventas › Cotizaciones junta las del sitio y las del taller:
   una «Cotización» de Trabajos sin bicicleta recibida se lista con su estado y
   se abre en Trabajos, su dueño; «Nueva cotización» crea una ahí
   (`20261102100000`) `[Prod 2026-11-02]`, y desde el 2026-11-03 también
   «Crear cotización» en un chat de cliente (Mensajería › Gestión), con el
   cliente que escribe ya elegido `[Repo]`. La fila y la cotización dicen los
   avisos elegidos («Avisos por correo y WhatsApp») y que los datos son los de
   su cuenta `[Repo]`. Una cotización nueva del sitio o un pedido de cambios
   suena en el teléfono del equipo (`trg_customer_quote_events_push_alert`,
   `20261103020000`); la función `push-notification` que arma el aviso espera
   el «publica» `[Prod 2026-11-02]`.
8. **En «Mi cuenta»**, `/cuenta/cotizaciones` lista las del cliente
   (`list_my_customer_quotes_v1`: número, estado, fecha, vigencia y total, sin
   datos de contacto ni enlaces); cada fila abre `/cotizacion#q=<id>`, donde la
   página pide con la sesión un enlace nuevo (`open_my_customer_quote_v1`) y la
   lee como la del correo `[Repo]`.
9. **Aceptar es pagar** (`20261103010000`, etapa 5 del plan): «Aceptar oferta»
   abre en la misma página dos preguntas, **¿Cómo lo recibes?** (retiro sin
   costo o despacho, con dirección, comuna y región; el despacho se cotiza con
   `quote_public_online_shipping`, como en el checkout) y **¿Cómo pagas?**
   (sólo los medios que `get_public_checkout_capabilities` da por activos), y
   un botón con el total, «Aceptar y pagar · $…». `accept_public_customer_quote_v1`
   crea **en una sola operación** el pedido web al precio congelado de la
   oferta (`checkout_idempotency_key = customer-quote:<oferta>`, una llave por
   intento), aparta lo que está en stock con las reservas de siempre y marca lo
   demás `fulfillment = 'on_order'` con su proveedor y plazo; si algo «en stock»
   se agotó entretanto, niega (`quote_stock_changed`) y la oferta sigue abierta.
   La página guarda el acceso del pedido como el checkout
   (`checkout_records_script`) y va a Mercado Pago o a `/pedido/` con los datos
   de la transferencia `[Prod 2026-11-02]`.
   **La venta espera a lo que viene a pedido** (vender al pagar dejaría stock
   negativo o la guarda de reservas tumbaría el pago): con el pago, las reservas
   se sostienen 90 días, el pedido queda `confirmed` sin venta y lo que falta
   se suma al **pedido abierto de cada proveedor** (un borrador `PED-…` en
   `purchase_invoices`, ligado en `customer_quote_purchase_orders`, que junta
   las ventas pagadas hasta que se le envía: una línea por producto, la nota
   nombra los pedidos; `20261122010000`) con aviso al ERP «Pagado: pedir lo que
   viene a pedido». Mercado Pago queda en `action_required` con
   `awaiting_on_order_stock`, que el ERP lee como espera, no como incidente; la
   transferencia confirmada guarda `paid_at` y la referencia sin venta. **Llegar
   es tener stock libre**, entre por la recepción que sea: cada 10 minutos
   (`vinabike_customer_quote_order_arrivals`) o con «Revisar si llegó» la base
   aparta cada línea que ya tiene stock y, con todo apartado, emite la venta
   (Mercado Pago repite su observación; la transferencia, `process_online_order`)
   con fecha de hoy y el pago con su fecha `[Prod 2026-11-02]`.
   **Avisos**: los correos del pedido siguen lo elegido en la cotización (menos
   anulación y reembolso, que salen siempre); con WhatsApp quedan «Por enviar»
   el pago, el listo para retiro y el despacho. La página de la cotización
   muestra el pedido, línea por línea («Apartado para ti», «A pedido · llega en
   …», «Llegó»), y `/pedido/` dice «Cotización COT-…» y lo que espera
   `[Repo]`.
   **En el ERP**, la cotización aceptada muestra su pedido y sus pedidos a
   proveedores: «Enviar al proveedor» abre el pedido en el asistente de
   compras, que manda el PDF al chat del proveedor (dentro de las 24 h con el
   mensaje antes; fuera, con la plantilla `documento_adjunto_v1`) y la base lo
   marca enviado sólo si lo que salió es lo que dice el pedido
   (`purchase_order_mark_sent_v1`, `20261122010000`); «Revisar si llegó» no
   espera los 10 minutos. **El pedido abierto sale solo en la mañana**
   (`20261122030000`; dueño, 2026-11-21: «Conviene seguir acumulando hasta la
   mañana siguiente y ahí enviarlo en la mañana»): el primer día hábil (lunes a
   viernes sin feriados nacionales, `chile_public_holidays`) a la hora del
   proveedor (`suppliers.order_send_time`, 09:30 si nadie la cambia; se cambia
   en su ficha, «Pedido de lo vendido a pedido»), la base lo manda con
   `documento_adjunto_v1` y su PDF, que dibuja la tienda con un código de un
   solo uso (`POST /cuenta/aviso.pdf`, kind `supplier_order`), y lo deja
   «Enviado»; lo que se paga después abre el del día hábil siguiente. Si
   WhatsApp no lo entrega vuelve a borrador; cada envío deja su fila
   (`supplier_order_dispatches`), un aviso en el ERP y suena en el teléfono de
   quien compra. Se enciende por tienda con
   `company_settings.supplier_order_auto_send_enabled` `[Repo]`. Pedidos web nombra
   la cotización y ofrece «Ver la cotización» en vez de «Crear venta ERP»
   mientras espera `[Repo]`.
   **Si el proveedor no lo tiene**: «Anular y devolver» en la cotización
   (`customer_quote_order_cancel_v1`, `20261103030000`). El equipo devuelve la
   plata (Mercado Pago o transferencia) y anota la referencia; la base anula
   el pedido, libera lo apartado, saca sus productos del pedido al proveedor
   que nadie mandó (si era la única venta, lo anula; `20261122010000`),
   cierra la observación de Mercado Pago que esperaba y registra el reembolso
   (`payment_status = 'refunded'`), y el cliente recibe los correos de pedido
   cancelado y de reembolso. No hay asiento que revertir: el pago nunca fue
   venta. Sólo lo corre quien puede devolver en Correcciones; con venta, la
   devolución sigue siendo de Correcciones. La historia de la cotización le
   dice al cliente «Te devolvimos el pago» (`20261103040000`)
   `[Prod 2026-11-02]`.
   **Sin camino todavía**: un abono menor al 100 % (la base lo niega,
   `quote_deposit_unsupported`).
10. **La oferta en PDF** (`20261103050000`): un solo documento,
   `buildQuoteOfferPdf` en el núcleo, con el membrete de la tienda (nombre,
   lema, razón social, correo y teléfono que ya publica), para quien, estado,
   enviada y vigencia con hora, cada línea con su disponibilidad en las
   palabras de la página («A pedido · 2 de 3 · llega en 3 a 5 días hábiles»),
   neto, IVA y total, la nota de la tienda y qué sigue («Cómo aceptarla» o lo
   que pasó con la oferta). Sale de lo mismo que ve el cliente
   (`customer_quote_public_projection_internal`, que ahora trae `storefront`):
   la página lo pide con «Descargar PDF» (`POST /cotizacion/oferta.pdf`, el
   enlace en el cuerpo) y el ERP con «PDF de la oferta» en la cabecera
   (`customer_quote_offer_document_v1`, sólo el equipo del taller), para
   mandarlo por WhatsApp. Sólo existe para una oferta vigente, aceptada o
   vencida; nunca para un borrador ni para la que se está reemplazando. El
   membrete es la misma regla con que el pedido congela su identidad
   (`storefront_identity_internal`, extraída de
   `capture_online_order_storefront_snapshot`) `[Prod 2026-11-03]`. El correo
   lleva el enlace, no el PDF adjunto `[Repo]`.

Valores que el dueño puede cambiar (`customer_quote_settings`): vigencia 72 h,
recordatorio 24 h antes, pago adelantado de lo a pedido 100 %, tarea de
proveedor 24 h, revisión de portal fresca 48 h `[Prod 2026-11-02]`. Desde el
2026-11-03 se cambian en Ventas › Cotizaciones › Ajustes (el botón de ajustes
junto a «Actualizar»), cada valor con lo que significa en días; los cambia
administración o quien tiene el permiso de cambiar los ajustes del taller
(`can_edit_tenant_settings`), los demás los ven. Hasta ese día el comando
(`update_customer_quote_settings_v1`) lo corría cualquiera del equipo y
aceptaba un abono menor al 100 %, con el que ninguna oferta con algo a pedido
se podía aceptar; ahora el pago adelantado queda en 100 % y el recordatorio
tiene que caer antes de que la oferta venza (`20261103060000`). Un cambio vale
para la próxima oferta que se envía `[Prod 2026-11-03]`.

### Compra directa con plazo

Desde el 2026-11-20 (`20261120210000`, «sí, vende lo a pedido con plazo y
compra directa, y publícalo») lo que el proveedor trae se compra con el
carrito, sin cuenta ni cotización, y el cliente sólo ve el plazo de despacho
`[Dueño]`. La regla de qué se vende así está en
[catálogo](catalogo-y-fichas.md#agotados).

1. **Carrito y checkout** (`/carrito/lineas`, `/checkout/lineas`): una línea
   cuya cantidad no alcanza con lo libre en la repisa llega entera del
   proveedor, hasta lo que deja la regla (`maxQuantity` de
   `get_public_sold_out_offers_v1`); dice «Despacho en 3 a 5 días hábiles». El
   checkout suma el plazo más largo a la entrega estimada del despacho («entre
   5 y 9 días hábiles») o dice «Listo para retirar en 3 a 5 días hábiles», y
   antes de pagar muestra «Plazo de entrega» con el plazo y la devolución del
   100 % si no se cumple (lo que pide el Reglamento de Comercio Electrónico:
   informar antes de comprar el plazo en días hábiles) `[Repo]`.
2. **Crear el pedido:** `create_public_online_order_unkeyed` decide igual: si
   lo libre (físico menos lo apartado) no alcanza y la regla lo deja, la línea
   nace `fulfillment = 'on_order'` con su proveedor y plazo; si no, «Insufficient
   stock» como siempre. Lo que está en la repisa se aparta como siempre `[Repo]`.
3. **Pagar** sigue el camino de la etapa 5 de cotizaciones, que dejó de exigir
   una cotización: Mercado Pago queda en `awaiting_on_order_stock`, la
   transferencia confirmada queda en el pedido; lo apartado espera 90 días; lo
   que falta se suma al pedido abierto del proveedor («Para los pedidos WEB-… y
   WEB-…», `20261122010000`) y sale el aviso «Pagado: pedir lo que viene a
   pedido», que abre el pedido web (`online_order_on_order_notify_internal`)
   `[Prod 2026-11-21]`. Dos pagos al mismo tiempo no abren dos pedidos (un
   candado por proveedor); lo pagado después de enviarlo abre el siguiente. La
   base no deja sacarle a un pedido abierto lo que pagó un cliente (un guardado
   desde el asistente abierto antes de la última venta lo borraría) ni pasarlo a
   «Enviado» sin `purchase_order_mark_sent_v1`; una app anterior a la 1.0.64
   que lo intenta recibe «Actualiza el ERP…».
4. **En Pedidos web** la ficha del pedido muestra los pedidos a proveedores con
   «Enviar al proveedor», «Revisar si llegó» y «Anular y devolver»
   (`OnlineOrderSupplierPanel`), las mismas piezas de la cotización `[Repo]`.
5. **Llegar** es tener stock libre, como en la cotización: el barrido de cada
   10 minutos (`customer_quote_orders_check_arrivals_v1`, ahora también para
   compras directas) aparta y emite la venta con el pago en su fecha `[Repo]`.
6. **Correos:** cada línea que el proveedor todavía trae dice «Despacho en …»
   bajo su cantidad (`transactional_email_render_payload` manda
   `leadDaysMin/Max`; la plantilla lo escribe) `[Repo]`. La página del pedido
   dice «Plazo: Te avisamos cuando esté listo» y el despacho de cada línea.
7. **Si el proveedor no lo tiene:** «Anular y devolver» en Pedidos web
   (`online_order_on_order_cancel_v1`): el equipo devuelve la plata y anota la
   referencia; la base anula, libera, saca la venta del pedido al proveedor
   que no se envió (si era la única, lo anula), cierra la
   espera de Mercado Pago y manda los correos de anulación y reembolso `[Repo]`.

Probado contra la forma de producción (`supabase/tests/online_order_on_order_direct.sql`
y `supabase/tests/supplier_open_order.sql`).

### Vender con fecha de llegada: lo que hay que saber (2026-11-12)

El dueño quiere vender lo que tiene el proveedor mostrando una fecha de llegada,
sin las palabras «preventa» ni «a pedido». Tres cosas que condicionan el diseño:

- **El stock que vale es el mayorista.** La tienda al público de un proveedor no
  dice lo que le vende a Viñabike. Sirve su portal de distribuidor, su lista o su
  confirmación.
- **El Reglamento de Comercio Electrónico** (Decreto 6 de 2021, vigente desde
  marzo de 2022) pide informar antes de la compra si no hay stock, la fecha de
  retiro o el rango de despacho diciendo si son días hábiles o corridos, el
  costo total con el despacho aparte y el retracto; aceptada la compra, se
  cumple. Leído en un resumen de un estudio jurídico, no en el decreto: se
  confirma antes de escribir la página de reglas.
- **Mercado Pago** deja devolver un pago, entero o en parte, hasta 180 días
  después de aprobado, y en Chile permite reservar el cobro de una tarjeta de
  crédito y capturarlo después, con otro tipo de integración (dato de su
  documentación visto en el buscador; la página no abrió). Sin respuesta oficial:
  si devuelve su comisión al reembolsar.

«Anular y devolver» ya cubre el caso de un proveedor sin stock, con la
devolución del pago hecha a mano.

## Correos al cliente

Cada cambio del pedido escribe un evento (`online_order_events`); un disparador
(`enqueue_transactional_email_from_order_event`) lo convierte en un correo en
`transactional_email_outbox`, y el worker `send-transactional-order-email` lo
envía por Resend desde **Ventas Viñabike <ventas@vinabike.cl>**; los eventos de
entrega vuelven por `resend-transactional-webhook` `[Repo]` `[Prod 2026-10-04]`.

| Evento del pedido | Correo | Asunto |
|---|---|---|
| pedido creado (transferencia, contra entrega o cotización; **no** Mercado Pago) | `order_received` | «Recibimos tu pedido …» |
| pago a `paid` | `payment_confirmed` | «Confirmamos tu compra …»: «Gracias por tu compra», productos, entrega y total pagado |
| `processing` | `processing` | «Estamos preparando tu pedido …» |
| `ready_for_pickup` | `ready_for_pickup` | «Tu pedido … está listo para retiro» |
| `shipped` | `shipped` | «Tu pedido … ya fue enviado»: transportista, servicio, el código en grande, botón a la página de seguimiento, admisión, dirección de entrega y total pagado |
| `delivered` | `delivered` | «Tu pedido … fue entregado» |
| `cancelled` (no un pedido de Mercado Pago que nunca se pagó) | `cancelled` | «Actualización de tu pedido …» |
| reembolso | `refund_completed` | «Reembolso completado · …» |

**Un pago de Mercado Pago habla una vez, cuando está aprobado (2026-12-01).**
WEB-26-00023 recibió «Recibimos tu pedido» a las 14:20, mientras el cliente
todavía estaba en Mercado Pago; nunca pagó, el enlace venció a las 14:49 y el
pedido siguió días en «Pago pendiente · Esperando que el cliente pague». El
dueño pidió hacerlo «como lo hacen todas las empresas», sin pasos inventados
(nada de un correo «te falta pagar» con un botón): así funcionan Shopify y
WooCommerce con un pago en línea. Desde `20261201120000` un pedido de Mercado
Pago no manda nada al crearse; su primer correo es «Confirmamos tu compra»
(`payment_confirmed`: «Gracias por tu compra», los productos, la entrega y el
total pagado) y, si nunca se paga, tampoco recibe la anulación. La
transferencia y el pedido de una cotización siguen con «Recibimos tu pedido»
(ahí el pedido existe antes del pago; en la cotización es el aviso de que se
aceptó). En el ERP, el aviso «Nueva venta online» tampoco nace para un pedido
de Mercado Pago sin pagar: el pago trae «Venta online pagada» `[Repo]`.

Los dos correos con montos (`order_received`, `payment_confirmed`) muestran
**Productos**, **Despacho a domicilio** (o «Retiro en tienda · Sin costo») y
el total como «Total a pagar» o «Total pagado»; el de pedido recibido dice
además «Pago: Pendiente de confirmación» mientras no esté pagado. Hasta el
2026-10-13 mostraban los productos y un «Total» sin la línea de despacho, y
el cliente de WEB-26-00021 vio $11.000 y «Total $17.990» sin explicación
`[Repo]`.

Estado real (2026-10-04) `[Prod]`: el worker está activo en `send`, corre cada
minuto y no tiene errores. En producción sólo se han enviado `order_received` (3
entregados, 1 fallido el 19-jul) y `cancelled` (5 entregados): **ningún pedido real
llegó a pagarse desde que existe este sistema**, así que los correos de pago,
preparación, retiro, envío y entrega no se han visto en vivo. El taller no recibe
correo de un pedido nuevo: tiene el aviso dentro del ERP (`Sitio Web`, badge y
notificaciones) y, desde el 2026-10-09, **el teléfono de cada persona del
equipo suena aunque la app esté cerrada**. Un pedido por transferencia (o
contra entrega) avisa apenas se crea, para revisar la cartola; uno de Mercado
Pago avisa cuando queda pagado, para prepararlo. No avisa por un carrito de
Mercado Pago sin pagar: 41 de 63 nunca se pagaron. Con el ERP abierto, el
pago deja además el aviso «Venta online pagada» dentro del ERP. Tocar el
aviso abre el pedido (`trg_online_orders_push_alert` → `push-notification`, detalle en
`docs/NOTIFICATION_IMPLEMENTATION.md` §1.6) `[Repo]`.

## Cuentas de cliente

- Se crean con correo (con confirmación: `mailer_autoconfirm` falso) o con Google;
  el checkout ofrece crear la cuenta al comprar (casilla) y liga el pedido al
  cliente si hay sesión `[Repo: checkout_page.dart]`.
- Los 13 correos de cuenta (confirmación, recuperación, enlace de acceso,
  invitación…) son plantillas propias del repo (`supabase/templates/`) y en
  producción coinciden exactamente (`scripts/auth/sync_supabase_auth_email_templates.mjs`,
  modo de sólo lectura, sin diferencias). Límite: 30 correos por hora, que
  Supabase sólo permite con servidor de correo propio `[Prod 2026-10-04]`.

### Entrar con Google al pagar (2026-12-30)

En la sección 1 de `/checkout`, sobre los campos: «Continuar con Google» y «o
completa tus datos». Lo ve quien no tiene sesión, y al volver la cuenta pone el
nombre, el correo, el teléfono y la dirección. Quien paga como invitado hace lo
mismo que antes `[Repo]`.

- **El viaje.** Lo escrito espera en la pestaña (`vb-checkout-draft`, nunca la
  contraseña) y el carro no se toca. `vinabikeSession.google` sale a Google,
  `/auth/callback` canjea la vuelta y regresa a `/checkout`, haya entrado o no:
  cancelar vuelve en silencio y una falla vuelve con `?google=no` y su aviso.
  Con el carro vacío se ve sólo «No hay productos para finalizar».
- **Lo elegido antes de entrar se queda:** el retiro, el medio de pago y una
  dirección escrita, que no se cambia por la guardada. `begin_checkout` no se
  mide otra vez: es la misma visita.
- **Dentro de otra app no sale.** Google rechaza el ingreso en el navegador de
  Instagram, Facebook, TikTok o WhatsApp
  ([ingreso con Google](../fuentes/ingreso-con-google.md)). Lo decide
  `vinabikeSession.offersGoogle`, igual para el login, que ahí dice que se abra
  en Safari o Chrome, y para la página del QR, que deja sólo el correo.
- **Cuánto se usa** se cuenta en la base: pedidos con `customer_id` cuya cuenta
  tiene identidad de Google. No lleva un evento propio en GA4.

## Estados del pedido

Pendiente → Confirmado → En preparación → Listo para retiro / Despachado →
Entregado; o Cancelado (sólo impago, con motivo).

**Un pedido de Mercado Pago que nadie pagó se cierra solo (2026-12-01).** El
trabajador `mercadopago-expire-preferences` (cada minuto) toma los pedidos de
Mercado Pago sin pagar con más de 40 minutos, sin enlace vivo (ninguno en
creación ni que haya vencido hace menos de 10 minutos), sin reserva activa y
sin cotización (`claim_mercadopago_order_settlements_v1`). Antes de cerrar le
pregunta a Mercado Pago por los pagos de cada referencia de sus enlaces y del
propio pedido (`/v1/payments/search`), relee cada pago por su id y lo pasa por
el camino del webhook (`applyMercadoPagoPayment`): aprobado → queda pagado
aunque el aviso se haya perdido; en revisión → vuelve a mirar en 30 minutos;
ninguno o sólo rechazados → se anula con el motivo «Sin pago: …», sin
`cancelled_by` y con el evento `mercadopago_unpaid_close:<pedido>`
(`complete_mercadopago_order_settlement_v1` →
`private.close_unpaid_mercadopago_order_v1`, que vuelve a revisar todo bajo el
bloqueo del pedido: un pago aprobado ya observado gana). Si Mercado Pago no
responde no se cierra nada y se reintenta (5, 10, 20… minutos, hasta 6 horas).
Lo que dijo Mercado Pago queda en `online_order_payment_settlements` `[Repo]`. Sin retrocesos silenciosos: una
excepción es una operación aparte con motivo, actor y hora. Un pedido pagado no
se cancela: va por devolución, corrección o nota de crédito y reembolso
(`mercadopago-refund-payment`) `[Repo]`.

## Pedidos de prueba

Al 2026-10-13 había 78 pedidos y sólo WEB-26-00021 era una venta (el dueño:
«nuestra primera venta oficial»). Los 77 anteriores eran pruebas del propio
taller y quedaron marcados con `online_orders.is_test` (migración
`20261013150000`, 77 filas) `[Prod 2026-10-13]`. La lista del ERP los oculta de
sus listas y conteos; se ven con «Pruebas» y se marcan o desmarcan uno a uno con
`set_online_order_test_flag` (comando auditado como `test_flag_changed`). La
marca no toca ventas, stock ni contabilidad. 19 pruebas tenían venta ERP; 4 ya
estaban anuladas y las otras 15 se anularon el mismo día por orden del dueño
`[Prod 2026-10-13]`: las 7 sin pago con «Descartar factura», las 8 pagadas con
nota de crédito completa (NCV-00001 a 00008). Mercado Pago confirmó por API
que 7 de esos 8 cobros fueron dinero real (en vivo, acreditados, sin devolver,
~$400); el octavo (WEB-25-00052) no existe en esta cuenta. Ese dinero quedó
como saldo a favor de los clientes de prueba, no borrado. Un pedido de prueba
nuevo se marca desde su menú «⋯»; si alcanzó a crear venta, la venta se anula
aparte, desde Ventas. El Dashboard del sitio cuenta igual que la lista: «Pedidos por
atender» y «Pedidos históricos» sin pruebas `[Repo]`; antes decía 41 «por
revisar» con un solo pedido real esperando, porque contaba `status = 'pending'`
con las pruebas dentro. La lista abre en **«Activos»** —todo lo que no está
entregado, cancelado ni devuelto— y le sigue «Por atender» (dueño,
2026-10-13: «la principal debería ser de las órdenes activas»; antes abría en
«Por atender» y un pedido despachado desaparecía de la vista inicial).

## Despacho por zona

Desde el 2026-10-14 el despacho se cobra **según la región de destino**
`[Dueño 2026-10-14]`: «revisa cómo lo hacen todos nuestros competidores más
importantes y haz lo mismo». Lo que hacen `[Ref 2026-10-14]`: Oxford, Cycling
Store y, en Viña, Tienda Ride y Padrobikes cobran el despacho en el checkout,
calculado por destino y tamaño (peso o volumen); Oxford lo regala sobre
$29.990 en comunas de Santiago durante promociones. «Por pagar» (el cliente
paga al recibir) sólo lo hacen Bikeventura (Quilpué, Starken) y Ruka como
opción. Todos tienen retiro en tienda sin costo.

El catálogo no tiene pesos ni medidas (0 de 1.463 productos web,
`[Prod 2026-10-14]`), así que el tamaño sigue siendo el **tramo de subtotal** y
se agrega el destino: `online_shipping_zones` agrupa regiones (código ISO
3166-2:CL) y cada zona tiene sus tramos en `online_shipping_rate_tiers`
(`20261014030000`). El checkout manda la región que trae la dirección (Google,
dirección guardada o escrita) y `online_shipping_region_code` la reconoce
(«Región de Valparaíso», «V Región», «RM»…). Una región fuera de toda zona
dice «Por ahora no despachamos a la región de …» antes de pagar; sin región
todavía, el resumen dice «Según tu región». El pedido vuelve a cotizar con su
`shipping_state` y debe calzar con lo que vio el cliente.

Ese «Según tu región» es una respuesta **400** de la base («Indica la región de
despacho…», cuando hay más de una zona activa): el pago cotiza apenas abre,
sin región, porque con una sola zona la cotización sale igual. La consola del
navegador la muestra en rojo («Failed to load resource… 400») al abrir el pago
de una visita sin dirección guardada; es lo esperado, no una falla
`[Prod 2026-12-05]`.

Se edita en **Sitio Web › Envíos** (`/website/shipping`,
`shipping_zones_page.dart`): zonas con su nombre, sus regiones (una región en
una sola zona) y sus tramos «desde / hasta / despacho / días»; guarda todo junto
con `save_online_shipping_zones`. «Calcular tarifas» propone seis zonas y
cuatro tramos a partir de lo que cobra el transportista por un paquete chico a
Santiago: las proporciones entre regiones y tamaños son las de las tarifas
públicas de Blue Express leídas ese día (misma región 3.650, Santiago 4.500,
sur hasta 6.100, norte hasta 8.300, austral 9.500; tamaños 1 : 1,29 : 1,56 :
2,08) `[Ref 2026-10-14]`, cada zona cubre su región más cara y, con boleta, la
tarifa deja el costo entero después del IVA de la venta (×1,19). Con los
$6.240 de Correos a Macul, Santiago parte en $7.490. Lo anterior queda inactivo, no se borra: cada
pedido guarda el tramo con que se cobró. Los tramos que había quedaron en la
zona «Todo Chile» (las 16 regiones): nada cambió de precio hasta configurar
zonas.

En vivo desde el 2026-10-14, configurado con «Calcular tarifas» ($6.240,
boleta) y leído de vuelta con `quote_public_online_shipping` `[Prod 2026-10-14]`:

| Zona | Regiones | Hasta $29.999 | $30.000–79.999 | $80.000–149.999 | Desde $150.000 | Días hábiles |
|---|---|---|---|---|---|---|
| Región de Valparaíso | Valparaíso | 6.490 | 7.990 | 9.490 | 12.990 | 1–3 |
| Santiago | Metropolitana | 7.490 | 9.990 | 11.990 | 15.490 | 2–4 |
| Centro | Coquimbo, O'Higgins, Maule | 8.990 | 11.490 | 13.990 | 18.490 | 2–5 |
| Sur | Ñuble, Biobío, La Araucanía, Los Ríos, Los Lagos | 10.490 | 13.490 | 15.990 | 21.490 | 3–6 |
| Norte | Arica y Parinacota, Tarapacá, Antofagasta, Atacama | 13.990 | 17.990 | 21.490 | 28.490 | 3–7 |
| Zona austral | Aysén, Magallanes | 15.990 | 20.490 | 24.490 | 32.990 | 5–10 |

La página `/envios` ya no lista montos: dice que el checkout calcula costo y
plazo con la región y el monto de la compra, y que nada se cobra al recibir. Se
guardó con el mismo comando del editor (`replace_page_blocks` y la versión
automática «Al guardar · /envios») como la cuenta del taller; los montos en el
texto de una página quedan viejos apenas alguien cambia una tarifa en «Envíos»
`[Prod 2026-10-14]`.

**La ficha dice lo que paga una unidad de ese producto** (2026-12-14,
`PublicShippingPromise.buyBoxDetailFor`): «Región de Valparaíso $ 12.990, 1 a 3
días hábiles. Resto de Chile continental desde $ 15.490, hasta 10 días.» Lo saca
del mismo tramo que cobra el checkout (desde / hasta, sin incluir el tope).
Antes toda ficha decía el tramo más barato («desde $ 6.490»), y un cuadro de
$249.990 pagaba $12.990 en el pago. Sin precio, o sin un tramo para ese monto,
vuelve al «desde».

### Despacho de bicicletas (2026-11-21)

Una bicicleta va en una caja de un metro o más y no cabe en el tramo por
monto: una bici de $250.000 a Antofagasta pagaba $28.490, el tramo más alto
`[Prod 2026-11-21]`. Desde `20261121120000`:

- **Cada zona tiene su precio por bicicleta** (`online_shipping_zones.bike_shipping_gross`,
  IVA incluido). Sin precio, esa zona no recibe bicicletas por despacho y el
  checkout dice «Por ahora no despachamos bicicletas a la región de … Puedes
  retirarla en la tienda.» antes de pagar.
- **Qué es bicicleta lo dice su categoría**, con todo lo que cuelga de ella
  (`online_shipping_bike_categories`, recorrida con
  `online_shipping_bike_category_ids_internal`).
- **La cotización recibe las líneas** (`quote_public_online_shipping(…, p_lines)`,
  `{product_id, quantity, gross}`): cada bicicleta paga el precio de su zona
  por unidad, y lo demás paga el tramo de su propio monto. Sin líneas, la
  cotización es la de antes. El checkout manda las líneas del carrito, la
  cotización de la cuenta las de la oferta (que ahora traen `productId`), y
  el pedido y la cotización aceptada cotizan con sus filas
  (`online_order_shipping_lines_internal`): cobran lo que vio el cliente.
- **La ficha de una bicicleta** dice «Despacho de la bicicleta a Región de
  Valparaíso $ …, resto de Chile desde $ …» en vez de la promesa de paquete
  (`PublicShippingPromise.bikeBuyBoxDetail`). Lo lee de la misma fila de
  tramos de cada página: `get_public_online_shipping_tiers` suma
  `bike_shipping_gross` y `bike_category_ids`.
- **Se edita en Sitio Web › Envíos:** el campo «Despacho por bicicleta» de
  cada zona y «Se despachan como bicicleta» con las categorías principales
  (`save_online_shipping_bike_categories_v1`). Una versión anterior de la app,
  que no manda el precio, conserva el de la zona del mismo nombre.

**Cómo lo cobran otras tiendas, medido el 2026-11-21** con el «calcular envío»
de su carrito (`/cart/shipping_rates.json`, una bici de niño y sin checkout)
`[Ref 2026-11-21]`:

| Tienda | Valparaíso | Santiago | Concepción | Antofagasta | Punta Arenas | Cómo |
|---|---|---|---|---|---|---|
| Padrobikes (Viña) | 18.882 | 18.882 | 24.696 | 60.593 | 60.593 | tabla por peso (21 kg) |
| Tienda Ride (Viña) | 35.990 | 35.990 | 59.990 | 59.990 | 145.000 | tabla fija «Starken (Bicicleta…)» |
| Rideshop (Santiago) | 29.990 | 0 | 29.990 | 59.990 | 59.990 | tabla «Envío de Bicicletas a Región» |
| Better Bike | 4.990 | 4.990 | 4.990 | por pagar | por pagar | tarifa plana y «por pagar» |

Bikeventura manda todo «por pagar» por Starken. Ninguna de las que se leyeron
cotiza en vivo con la API del courier: son tablas de Shopify por zona (por peso
en Padrobikes), y el nombre «Starken» es la etiqueta de la tabla. Belda no
tiene tienda en línea.

Precios puestos ese día, alineados con Padrobikes (sale de Viña, como la
tienda) y Rideshop: Valparaíso y Santiago $18.990, Centro $24.990, Sur
$29.990, Norte y Zona austral $59.990 `[Prod 2026-11-21]`. Puerto Montt le
cuesta $60.593 a Padrobikes y la zona Sur la cobra a $29.990: si un despacho
a Los Lagos sale caro, se mueve esa región a otra zona o se sube el precio en
«Envíos».

## Etiqueta de despacho

Desde el 2026-10-13 la ficha del pedido imprime la etiqueta de la caja
(«Etiqueta de despacho», al final de «Entregar a» o en el menú «⋯») `[Repo]`.
Antes se escribía a mano. Formato: 10 × 15 cm, el de bulto que reciben
Chilexpress, Starken, Pullman Cargo y Correos de Chile y que imprime una
térmica; o carta con dos por hoja para recortar. Lleva lo que pide el mesón:
destinatario (nombre, dirección, comuna en grande, región, código postal,
teléfono y RUT), indicaciones del cliente, remitente con RUT de la empresa,
pedido, fecha de envío, valor declarado (los productos, no el despacho),
contenido y código de barras del pedido. **Peso y medidas no existen en la base
y el RUT del cliente casi nunca**: quedan como líneas para llenar a mano al
pesar la caja. El courier pega además su propia etiqueta con su número de
envío; la nuestra no la reemplaza `[Dueño 2026-10-13]`.

## Despacho con la boleta

Desde el 2026-10-13 el despacho se registra con la **foto de la boleta del
transportista** (la que el compañero manda desde el mesón) `[Dueño 2026-10-13]`
`[Repo]`. «Registrar despacho» —el siguiente paso de un pedido con despacho
pagado, confirmado o en preparación— abre un diálogo que:

1. Recibe la foto (cámara en el teléfono; archivo, arrastrar o PDF en el
   escritorio) o, sin boleta, los datos a mano.
2. La lee con IA (`gemini-3.6-flash` por `gemini-proxy`): transportista,
   servicio, código, fecha y sucursal de admisión, valor pagado,
   destinatario y si es boleta o factura con su folio. **Nunca el
   remitente**: la boleta trae el nombre y RUT de quien la llevó al mesón y
   no se guardan. **La fecha se coteja con el pedido**: una boleta del
   13-10-2026 se leyó «13/10/2020» `[Dueño 2026-10-13]`; una admisión
   anterior al pedido o futura pasa al año que calza (y lo dice bajo la
   fecha) o se descarta, y la base la rechaza en el registro y en la vista
   previa (`20261014010000`), porque el correo la muestra.
3. **Relee el código de seguimiento de cerca**: recorta la zona del código,
   la amplía y la lee tres veces (dos modelos). Gana la mayoría y queda
   «Confirmado de cerca» sólo si coinciden; si no, ofrece cada lectura para
   elegir y pide «Revisé…». Por qué: leyendo la foto entera, el modelo dio
   «77000000099» para un «770000000099» impreso en la mayoría de los
   intentos (los dos modelos, incluso deletreándolo); de cerca lo leyó bien
   en 9 de 9 `[Repo 2026-10-13]`. Un código mal leído llega al cliente.
4. Compara la boleta con el pedido (destinatario, RUT, comuna, calle y
   número, y el número de pedido si lo trae): una diferencia pide
   «Revisé la boleta y es de este pedido» antes de seguir.
5. **«Ver el correo antes de enviar»** (dueño, 2026-10-13: como la plantilla
   de WhatsApp antes de mandarla): «Así le llegará» muestra para quién, de
   quién, el asunto y **el correo mismo**, no una copia: la función
   `preview-transactional-order-email` lo dibuja con la plantilla del worker
   a partir de `preview_online_order_shipment_email`, que arma el contenido
   con el mismo `transactional_email_render_payload` que usa la cola y no
   escribe nada (`20261013230000`). Si el correo no saldría (sin dirección,
   bloqueado o en modo de prueba) lo dice antes.
6. **«Registrar el gasto del envío»**, encendido cuando hay valor pagado
   (dueño, 2026-10-13: «para no tener que agregarlo de nuevo en los gastos
   rápidos»): dice dónde cae (proveedor · línea), «Pagado con», «Boleta |
   Factura» y el folio. La base decide proveedor, cuenta y categoría
   (`online_order_shipment_expense_plan`: la plantilla de gasto del
   proveedor; si no, «Gastos por Transporte», como el gasto rápido) y el
   medio y documento por defecto (plantilla o último gasto de ese
   proveedor; si no, efectivo y boleta; lo leído en la boleta manda). Un
   **pedido de prueba no registra gasto** (`20261014020000`): WEB-26-00012 se
   despachó con una boleta inventada.
7. «Registrar despacho y enviar correo» sube la foto a
   `vinabike-files/<tenant>/evidence/online_order_shipment/<pedido>/` y llama
   `record_online_order_shipment`: guarda la boleta en
   `online_order_shipments`, registra el gasto (contabilizado y pagado como
   un gasto rápido: un asiento contra la cuenta del medio de pago, IVA
   crédito sólo con factura, la foto adjunta y el número del pedido como
   referencia), pasa el pedido a `shipped` y encola el correo «va en
   camino», todo en una transacción e idempotente: si el gasto no se puede
   registrar, no se registra nada. Lo que se registra es lo que se vio: la
   prueba de la base compara el correo encolado con la vista previa, igual
   byte a byte.

Un pedido **confirmado puede pasar directo a «Despachado»** con su boleta: la
boleta prueba que se preparó, y pasar antes por «En preparación» le mandaba al
cliente dos correos seguidos. La ficha muestra luego la sección **ENVÍO**:
transportista, servicio, el código con «Copiar», «Seguir envío», la admisión,
**pagado al transportista contra cobrado al cliente** (WEB-26-00021: $6.240
contra $6.990), el gasto («Gasto GTO-…» abre el gasto) y la miniatura de la
boleta. Un despacho registrado sin gasto (antes de 1.0.32, o con el
interruptor apagado) muestra «Registrar gasto»:
`record_online_order_shipment_expense`, una sola vez por despacho.

**El despacho cobrado es parte de la venta** `[Prod 2026-10-14]`: va como la
línea «Despacho a domicilio» (`line_kind: shipping`) de la venta ERP, con IVA,
y su neto entra a Ingresos Operacionales con el producto (WEB-26-00021:
$6.990 = $5.874 + IVA $1.116). Lo pagado al transportista es un gasto aparte.
Con **boleta** de Correos ese envío dejó −$366 (neto cobrado $5.874 contra
$6.240 sin crédito); con **factura** a nombre del taller el IVA ($996) es
crédito y deja +$630: conviene pedir factura en el mesón.

Las páginas de seguimiento (Correos de Chile `seguimiento-en-linea`,
Chilexpress, Starken, Blue Express) **no reciben el código en el enlace**
(revisado el 2026-10-13), así que el correo da el código en grande y dice
«cópialo y pégalo en la página de seguimiento de …» `[Repo]`. El largo del
código no se valida: la boleta de Correos del dueño traía 12 dígitos y los
envíos con formato postal internacional llevan 13 caracteres («AB123456789CL»);
no hay un formato único publicado `[Dueño 2026-10-13]`.

### El correo y la marca

Desde el 2026-10-13 todos los correos al cliente comparten un diseño nuevo
(`templates.ts`): logo y número de pedido arriba, una franja del color de la
marca con la etiqueta del estado, el título y el saludo, **los cinco pasos del
pedido** (Recibido · Pagado · Preparado · En camino | Listo para retiro ·
Entregado | Retirado), las tarjetas del caso (en «enviado»: envío con el
código y la dirección), la compra con su total y una franja de ayuda. El color
y las fuentes **salen del tema del editor del sitio** (`theme_primary_color`
—la app lo guarda como ARGB, p. ej. `4279385960` = `#123F68`—,
`theme_heading_font`, `theme_body_font`), que la cola copia al correo como
`store.brandColor`, `headingFont` y `bodyFont` (`20261013220000`); un nombre de
fuente que no es un nombre simple se descarta, y con un color claro el texto
de la franja pasa a oscuro. El logo cae a `company_logo_url` si el taller no
tiene uno propio. Gmail no carga las fuentes web: se ve en Arial/Helvetica.
**La foto de la boleta no se adjunta**: trae los datos del empleado y el valor
pagado `[Repo]`.

## Estado real

- **Primer correo «va en camino» entregado: 2026-10-13**, una prueba del
  dueño sobre su pedido de prueba WEB-26-00012 (boleta de prueba leída por la
  IA, vista previa, despacho y correo `delivered` en Resend) `[Prod 2026-10-13]`.
- El checkout estuvo **caído desde julio** (último pedido web: 19-jul) porque
  Mercado Pago y transferencia no se ofrecían; se reparó el 2026-09-23
  (`20260923200000`) y se probó con un pedido real de $800 que luego se anuló
  `[Repo]`.
- 72 pedidos y 75 líneas en total (aprox., 2026-10-03) `[Prod]`.
- **Última venta web pagada: WEB-26-00015, el 2026-05-03.** Después sólo hay
  pedidos de prueba, todos anulados (2026-10-04) `[Prod]`.
- **Primera venta web oficial: WEB-26-00021, el 2026-10-12**, con despacho.
  El cliente pagó completo ($11.000 + $6.990 = $17.990; a la tienda le
  llegaron $17.306 después de la comisión de $684), pero el webhook anotó
  sólo `transaction_amount` ($11.000) y lo rechazó por monto: sin venta ERP y
  marcado para revisar un reembolso que no correspondía. Ningún pago con
  despacho se había aprobado antes. Arreglado el 2026-10-13: las funciones
  suman `shipping_amount` y `20261013120000` reparó esa única observación.
  El dueño confirmó el adaptador en el local y se procesó el mismo día:
  venta INV-26-00019 pagada por $17.990 con su línea de despacho, stock a 0,
  asientos cuadrados y correo «Pago confirmado» al cliente `[Prod 2026-10-13]`.
- **Un cliente con sesión no podía pagar por transferencia (11-jul → 6-oct).**
  El checkout procesa al tiro cada pedido que no es de Mercado Pago con
  `process_online_order`, y desde `20260711123000` esa función rechaza a todo
  usuario autenticado que no sea personal de la tienda: el pedido se deshacía
  entero y el cliente veía «No pudimos confirmar el resultado». Un invitado
  pasaba. No hay ningún pedido así en esas fechas (sí de personal y de
  invitados) `[Prod 2026-10-06]`. Arreglo `20261006090000`: el checkout procesa
  su propio pedido con `process_public_checkout_order`, interna; se encontró
  probando el checkout HTML con la tienda de prueba local `[Repo]`.

## Trampas

- **Safari se salta, al volver atrás, la página de la que un guion salió
  después del toque.** La llave PKCE se calculaba al tocar el botón y
  `crypto.subtle` contesta cuando el toque ya terminó: «atrás» desde Google
  llevaba a la página anterior al pago (en el login pasaba igual). Ahora la
  llave se prepara al mostrar el botón y la salida va dentro del toque
  `[Repo 2026-12-30]`.
- **Safari no pintaba el punto de la opción marcada al volver al pago desde
  otro sitio** (Google, Mercado Pago): el cliente no veía elegida ni la entrega
  ni el medio de pago. Era un `radial-gradient`; ahora es un disco con su aro.
  Visto en vinabike.cl con el motor de Safari 27 `[Prod 2026-12-30]`.
- **Un aviso del pago en el teléfono tenía media pantalla:** con `left:50%` y
  sin ancho propio, un `position:fixed` se encoge a lo que queda a su derecha.
  Lleva `width:max-content` y va sobre el botón del chat `[Repo 2026-12-30]`.
- **Probar en el motor de Safari sin un iPhone:** un `WKWebView` en un programa
  Swift, con `customUserAgent` de iPhone y toques con `NSEvent` (un `click()` de
  guion no cuenta como gesto). Va con `windowOcclusionDetectionEnabled` en
  falso: escondida, la vista congela las transiciones y la foto muestra las
  etiquetas encima de lo escrito, una falla que no existe `[Repo 2026-12-30]`.
- **`transaction_amount` no es lo que pagó el cliente** cuando hay despacho:
  Mercado Pago deja `shipments.cost` fuera y lo informa en `shipping_amount`.
  Comparar sólo `transaction_amount` con el total rechaza todo pago con
  despacho (2026-10-13). Leer los montos de un pago real por la API (sin
  imprimir la llave) antes de suponer qué cobró.
- **La vuelta de Mercado Pago no siempre llega a la pestaña del pago.** El
  acceso al pedido vive en `sessionStorage` de la pestaña donde se pagó; si el
  cliente vuelve en otra pestaña, otro navegador o desde la app de Mercado
  Pago, `/pedido/:id` decía «Esta sesión no tiene acceso a ese pedido» aunque el
  pago estuviera hecho, y no medía `purchase`. Le pasó a WEB-26-00022
  (2026-11-11). Desde el 2026-11-15 esa pestaña cambia el `preference_id` de la
  vuelta por un acceso propio (paso 5). Un token en la dirección de vuelta no
  es la salida: GA4 y el historial guardan la dirección completa `[GA4 2026-11-15]`
  `[Repo]`.

- Marcar un pago de Mercado Pago a mano: se espera el evento verificado.
- Descontar stock desde el pedido: sólo la venta ERP mueve stock y asientos.
- Cambiar el costo actual de un producto no reescribe el costo del pedido.
- Un pedido de prueba nace `confirmed` con su venta `sent` sin asientos ni stock;
  se anula con `transition_online_order_status`, no borrando filas.
- **Una prueba del núcleo de pedidos en la base local no prueba producción**
  (2026-11-02: a la local le faltaban 530 funciones y 863 columnas, y la
  migración de aceptar ni aplicaba). `scripts/db/test_production_shape.sh`
  restaura la estructura de producción, sin filas, en una base desechable,
  aplica la migración y corre las pruebas; ver
  `docs/development/AGENT_DATABASE_CONTRACT.md`.
- **Probar pedidos nunca en producción:** `services/storefront_html/tool/run_local_checkout.sh`
  siembra una tienda de prueba en la base local (`local_checkout_seed.sql`:
  productos con stock e IVA, las cuatro tarifas, los dos medios de pago con
  datos falsos y un cliente con contraseña de prueba) y sirve el HTML contra
  ella. Las funciones Edge no corren en local: la prueba del navegador las
  responde (Mercado Pago, Places).
- Un pedido por transferencia nace `confirmed` y crea su venta en la misma
  llamada; con sesión, esa llamada corre con el JWT del cliente, así que
  cualquier guarda de «personal de la tienda» en ese camino tumba el pedido.
- Para mirar la página del pedido sin crear uno: la prueba del navegador deja
  el acceso en `sessionStorage` y responde ella misma
  `get_public_online_order_by_access_token` (y `mercadopago-get-payment`); así
  se comparan Flutter en producción y el HTML con el mismo pedido inventado,
  sin que nada llegue a la base. Hay que cortar GA4 y Meta: la página mide
  `purchase` en cada carga.
- La puerta de Supabase acepta la clave publicable nueva (`sb_publishable_…`)
  como `Authorization` en las funciones con `verify_jwt` (la app usa la clave
  `anon` antigua): una llamada vacía a `mercadopago-get-payment` y
  `mercadopago-create-preference` llega a la función (400/403 de su código, no
  «Invalid JWT») `[Prod 2026-10-06]`.

## En el código y la base

- Google al pagar: `storefront_script.dart` (`vinabikeSession`: `offersGoogle`,
  `google` y `pkce`, los mismos del login y del QR), `checkout_page_script.dart`
  (`goGoogle`, `takeDraft`), `login_page_script.dart` (`entering`,
  `notEntered`) y `services/storefront_html/test/google_at_checkout_test.dart`,
  que recorre el HTML real en Node con `test/support/page_in_node.js`. Ese
  navegador mínimo sirve para probar lo que decide cualquier otra página.
- `20261222020000` aporta `online_transfer_settings.mode` por tienda. Sin fila
  o sin textos completos se observa en `shadow`. En `off` no se observa.
  `live` necesita el texto para elegir transferencia, los cinco asuntos y
  cuerpos de Pagos, los datos bancarios y la casilla. El checkout HTML y el de
  Flutter reciben sólo ese primer texto con `get_public_checkout_capabilities`. `OnlineOrderTransferFlow` llama a `get_online_order_transfer_v1`
  y `confirm_online_order_stock_v1`. `agent_today_transfers_internal` alimenta
  Hoy. La cola conserva los eventos `transfer_stock_confirmed` y
  `transfer_stock_missing` y descarta los avisos superados antes de tomarlos.
  `20261222021000` enlaza `mail-sync`, `online_transfer_receipts` y la cartola.
  En sombra observa texto sin enviar adjuntos al modelo. En vivo exige también
  el banco automático encendido. `20261222022000` proyecta el aviso del dueño
  del pedido en Mi cuenta con `customer_transfer_notice`. [Repo]
- Una transferencia que no llegó: `online_transfer_not_arrived_v1`
  (`20261231321000`, prueba `supabase/tests/a_transfer_that_did_not_arrive.sql`),
  `WebsiteService.markTransferNotArrived` y `transfer_not_arrived_dialog.dart`;
  cuándo se ofrece, `OnlineOrderWorkflowPolicy.canMarkTransferNotArrived`. [Repo]

- Cotizaciones: `quote_page_view.dart`, `quote_page_css.dart`,
  `quote_page_script.dart` y `quote_page_model.dart` (`/cotizacion`,
  `/cotizacion/lineas`, y el botón de la ficha); la base en
  `supabase/migrations/20261102041700_customer_quotes_foundation.sql`
  (`customer_quotes` y sus líneas, ofertas, tareas, eventos y enlaces) y su
  prueba `supabase/tests/customer_quotes_foundation.sql`; la cuenta, los avisos
  elegidos, el contacto que sigue a la cuenta y «Mi cuenta» en
  `20261102175500_customer_quote_account_and_notify_choice.sql` (prueba
  `customer_quote_account_notify.sql`) y `portal_quotes_view.dart`; aceptar,
  el pedido que espera, los borradores de compra y la llegada en
  `20261103010000_customer_quote_order.sql` (prueba `customer_quote_order.sql`,
  62 pasos en la forma de producción); el aviso al teléfono en
  `20261103020000_customer_quote_push_alert.sql` y
  `supabase/functions/push-notification/customer_quote_push.ts`; anular y
  devolver en `20261103030000_customer_quote_order_cancel_refund.sql` (prueba
  `customer_quote_order_cancel.sql`); la oferta en PDF en
  `20261103050000_customer_quote_offer_document.sql` (prueba
  `customer_quote_offer_document.sql`),
  `packages/vinabike_public_core/lib/public_store/documents/quote_offer_pdf.dart`
  (con `store_document_style.dart`, lo que comparte con el resumen del pedido),
  `services/storefront_html/lib/src/quote_offer_pdf_route.dart` y
  `lib/modules/sales/services/customer_quote_offer_pdf.dart`, con
  `test/unit/quote_offer_pdf_test.dart`; «Se vende a pedido» en la ficha del
  producto del ERP (Inventario) con
  `lib/modules/inventory/widgets/product_on_order_terms_editor.dart` y
  `product_on_order_terms_service.dart` (`product_on_order_terms`,
  `set_product_on_order_terms_v1`); «A pedido» en la tienda con
  `packages/vinabike_public_core/lib/public_store/models/public_on_order_lead.dart`
  (`PublicCommerceProductProjection.onOrder`, `schemaAvailability`), la lectura
  en `public_reads.dart` (`_onOrderLeads`) y `product_card.dart`,
  `product_page_view.dart` y `search_suggestions.dart`; el ERP en `lib/modules/sales`
  (`/sales/quotes`, el pedido en `customer_quote_detail_view.dart`) y en
  Pedidos web (`OnlineOrder.isWaitingOnOrder`, `_OnOrderNote`). El pedido
  abierto por proveedor en
  `supabase/migrations/20261122010000_supplier_open_order.sql` (prueba
  `supabase/tests/supplier_open_order.sql`, read-back
  `supabase/manual_checks/verify_supplier_open_order.sql`): suma al pagar,
  saca al anular (`trg_release_supplier_open_order_on_order_cancel`), la guarda
  `trg_supplier_open_order_guard`, `purchase_order_mark_sent_v1` y
  `purchase_order_supplier_chat_v1`. El envío de la mañana en
  `supabase/migrations/20261122030000_supplier_order_morning_send.sql` y
  `20261122040000_supplier_order_send_time_commands.sql` (prueba
  `supabase/tests/supplier_order_morning_send.sql`; read-backs
  `supabase/manual_checks/verify_supplier_order_morning_send.sql` y
  `verify_supplier_order_send_time_commands.sql`): la pasada
  `process_supplier_order_dispatches_v1` (desde `20261204100000` la llama la
  pasada única `run_due_work_v1` a la hora de envío de cada pedido abierto y
  cuando WhatsApp responde por uno enviado; antes, una tarea propia cada
  minuto), los feriados (`chile_public_holidays_refresh_internal`,
  `vinabike_chile_public_holidays`), `supplier_order_dispatches`,
  `supplier_order_document_tokens`, `purchase_order_document_projection_internal`
  y `supplier_open_order_schedule_v1`; el PDF en el núcleo
  (`packages/vinabike_public_core/lib/public_store/documents/purchase_order_pdf.dart`,
  el mismo que adjunta el asistente) y en la tienda
  (`workshop_notice_document_route.dart`); whatsapp-send acepta el código en la
  plantilla de documento sólo desde la cola; el teléfono en
  `supabase/functions/push-notification/supplier_order_push.ts`; en la app,
  `lib/modules/purchases/pages/intelligent_purchasing_workspace_page.dart`
  (`_sendOrderToSupplier`), `lib/modules/purchases/services/purchase_service.dart`
  (`markOrderSent`, `supplierOrderChat`) y
  `lib/modules/sales/widgets/on_order_fulfillment.dart`.

- Tienda HTML: `services/storefront_html/lib/src/cart_page_model.dart`,
  `cart_page_view.dart`, `cart_page_css.dart` (carrito, `/carrito/lineas` y
  «Te puede faltar», que lee `cartFits` de `public_reads.dart`); Flutter:
  `lib/public_store/pages/cart_page.dart` y `widgets/cart_suggestions.dart`; `checkout_page_view.dart`,
  `checkout_page_css.dart`, `checkout_page_script.dart` (formulario, cotización,
  pedido, Mercado Pago) y `checkout_records_script.dart` (los registros de
  `CheckoutSessionStore`, probados contra Flutter en
  `test/unit/storefront_html_checkout_contract_test.dart`); `order_page_view.dart`,
  `order_page_css.dart`, `order_page_script.dart` (página del pedido) y
  `order_summary_pdf_route.dart` (`POST /pedido/resumen.pdf`).
- Núcleo: `public_store/documents/order_summary_pdf.dart` (el resumen en PDF de
  las dos tiendas) y `public_store/models/online_order_labels.dart` (palabras de
  los estados), con `test/unit/order_summary_pdf_contract_test.dart`.
- Tienda Flutter: `cart_page.dart` (en el editor y en `/tienda`), `checkout_page.dart`,
  `order_confirmation_page.dart`, `cart_provider.dart`,
  `public_checkout_capability_service.dart`, `checkout_session_store.dart`,
  `checkout_exit_guard.dart`.
- ERP: `online_orders_page.dart` (lista y tabla), `online_order_sheet.dart` (la
  ficha del pedido: franja con total, pago, entrega y avance; hoja con productos,
  cliente, pago y evidencia; barra con WhatsApp, llamar y el siguiente paso, desde
  el 2026-10-13), `mercadopago_service.dart`, `order_communication_service.dart`,
  `online_order_official_document_service.dart`, política (transiciones y avance
  de cuatro pasos) en `online_order_workflow_policy.dart`; la etiqueta de
  despacho en `online_order_shipping_label_pdf.dart` (el PDF) y
  `online_order_shipping_label_dialog.dart` (vista previa, papel, bultos,
  descargar e imprimir); el despacho con boleta en `shipment_receipt_dialog.dart`
  (diálogo), `online_order_shipment_service.dart` (lectura con IA, recorte del
  código, subida y comando), `online_order_shipment.dart` (transportistas,
  lectura, cotejo con el pedido y `plausibleAdmission`),
  `online_order_shipment_section.dart` (sección ENVÍO de la ficha) y
  `shipment_expense_fields.dart` (el gasto del envío en el diálogo y en
  «Registrar gasto»).
- Boleta del envío: tabla `online_order_shipments` y comando
  `record_online_order_shipment` (`20261013210000`); la marca del correo desde
  el tema en `20261013220000`.
- Vista previa del correo: `preview_online_order_shipment_email`, el
  constructor compartido `transactional_email_render_payload`, el asunto
  `transactional_email_subject` y la lectura de la boleta
  `online_order_shipment_from_input` (`20261013230000`); la función
  `preview-transactional-order-email`; en la app `email_html_view.dart`.
- Gasto del envío y fecha de admisión: `online_order_shipments.expense_id`,
  `online_order_shipment_expense_plan`, `online_order_shipment_create_expense`,
  `online_order_shipment_expense_options`, `record_online_order_shipment`
  con `p_expense`, `record_online_order_shipment_expense` y
  `online_order_shipment_check_admission` (`20261014010000`); el pedido de
  prueba sin gasto en `20261014020000`.
- Pedido de prueba: columna `online_orders.is_test` y comando
  `set_online_order_test_flag` (`20261013150000`).
- Tablas: `online_orders`, `online_order_items` y las `online_order_*` de
  reservas, tokens, preferencias, eventos, documentos y correcciones.
- Base: `create_public_online_order_with_access` → `create_public_online_order_unkeyed`
  → `process_public_checkout_order` (transferencia) `[Repo]`. Un pedido de
  cotización nace en `accept_public_customer_quote_v1`, y mientras
  `customer_quote_order_waiting_internal` diga que espera, `process_online_order_internal`
  no crea la venta `[Prod 2026-11-02]`.
- Funciones: `mercadopago-*`, `send-transactional-order-email`,
  `preview-transactional-order-email`,
  `resend-transactional-webhook`, `google-places-proxy`.
