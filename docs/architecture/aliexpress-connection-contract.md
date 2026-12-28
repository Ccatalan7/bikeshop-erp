# AliExpress por la vía oficial

La cuenta con que el taller compra en AliExpress, autorizada para que el ERP lea
precios, stock, envío y pedidos sin abrir páginas. Desde el 2026-12-28
(`20261228070000` a `20261228100000`, `20261228140000` y `20261228150000`).

## Lo que no se mueve

- **La contraseña no pasa por el ERP.** Se escribe en AliExpress, que devuelve dos
  llaves. Viven en Vault y sólo las lee el servidor; ninguna pantalla, registro ni
  mensaje las muestra.
- **Pagar es de una persona.** Nada llama a los métodos de pago. Crear un pedido sin
  pagar existe en la vía oficial y todavía no se usa: primero se compara, con dos
  carros del mismo día, si sale igual que comprando en la página con sus ofertas.
- **Un número que no se entiende queda sin respuesta, nunca en cero.** Un envío que
  no se pudo leer no es envío gratis.
- Lo leído son precios de otro: la compra contable, la recepción y el stock siguen
  en su lugar de siempre.

## La cuenta

- La aplicación es de tipo *Drop Shipping* en `openservice.aliexpress.com`, en línea
  desde el 2026-12-28, con vuelta a `…/functions/v1/aliexpress-oauth`. Su clave y su
  secreto son `ALIEXPRESS_APP_KEY` y `ALIEXPRESS_APP_SECRET` en las funciones; el
  secreto lo carga el dueño.
- Se conecta en el carro de AliExpress, franja «Cuenta de AliExpress sin conectar» →
  «Conectar» (`AliAccountStrip`). La ve quien edita ajustes, y sólo cuando hay algo que
  hacer. Abre la página donde AliExpress pregunta por «Vinabike ERP»: tiene un solo
  botón, «Buyer login», y se entra con la cuenta **compradora**. La consola
  (`openservice.aliexpress.com`) es otra cosa: su botón rojo «Quick access with
  AliExpress» lleva a la entrada de vendedores, que es otra cuenta.
- Antes de abrir esa página se prueba la clave de la aplicación con un código inventado
  (`aliExpressKeyWorks`): AliExpress revisa primero la firma, y a una clave mala contesta
  `IncompleteSignature`. Así nadie entra a su cuenta en vano. La clave se lee sin los
  espacios que se cuelan al pegarla.
- La llave de uso dura 30 días y la de renovar, 60. **Renovar no alarga la de 60**: cada
  dos meses una persona autoriza otra vez. La base renueva sola a mitad de plazo
  (`renew_aliexpress_connections`, cada hora) y diez días antes avisa en la campana, con
  el carro como destino.
- El permiso de ida y vuelta sirve una vez y dura quince minutos; el código con que
  AliExpress vuelve, treinta.

## Lo que se lee

- `aliexpress_variants_internal` dice qué variante exacta se compró para cada necesidad
  y **cuántas unidades trae el paquete**: lo que dice la publicación («4 pares») manda
  sobre lo que entró la vez anterior, y la diferencia queda como `pack_in_doubt`. Un
  juego delantero y trasero reparte su precio con `share`.
- `aliexpress_reading_list_internal`: hasta tres variantes por necesidad que falta, con
  los paquetes que la cubren, y los pedidos cuyo número conoce el ERP. La vía oficial
  **no lista pedidos**: hay que saber el número. Sirve también para uno hecho a mano.
- La lectura corre al autorizar, cada madrugada y al pedirla
  (`refresh_aliexpress_prices_v1`; dos personas a la vez esperan la misma). Si una
  variante falla, conserva la anterior con su fecha y dice por qué.
- `aliexpress_prices_v1` entrega el costo puesto acá por unidad del taller: paquetes,
  envío e IVA si la vía oficial dice que falta. Si no lo dice, `tax` queda sin respuesta.

## El precio de hoy es el costo

Apagado hasta comparar las primeras lecturas con lo que cobra la página.
`company_settings.aliexpress_prices_mode` = `on` lo enciende para ese taller y
cualquier otro valor lo apaga, sin publicar la app.

- **Una sola función elige** (`aliexpress_offers_internal`): por necesidad y ficha, de
  las variantes que ya se compraron, la que hoy sale más barata puesta acá. Todo lo
  demás la hereda en `buy.ali`: qué conviene pedir primero, la lista, el carro, «Hoy»
  y el asistente. Vale una lectura de hasta siete días y en pesos.
- **Se paga el paquete entero.** `stock_need_order_cost_internal` cobra paquetes
  completos más su envío. Un paquete se propone si, en promedio, sus unidades pagan
  (`20261228150000`): once, de a cuatro, son doce; de a diez, son diez. Si algo hace
  falta va al menos uno. En el carro se suma y se resta de a un paquete.
- **Un juego se compra una vez** (`20261228140000`). El freno hidráulico y el caliper
  vienen en una sola opción con los dos lados (`share` 0,5): lo pide el lado al que más
  le falta, por el precio entero, y el otro no se propone aparte porque viene adentro.
- **El precio por unidad depende de cuántas se lleven**, porque el envío se reparte. La
  pantalla compara contra la última compra con la cantidad del carro
  (`AliOffer.changeFor`), y calla si se movió menos de 3 %.
- **Lo que no se puede volver a comprar no desaparece.** El renglón dice por qué (sin
  stock, ya no está esa opción, ya no se vende, no llega a Chile, sin precio de hoy) y
  conserva en gris lo que costó la última vez.
- `aliexpress_connection_v1` dice si rigen, cuándo se leyeron y si se están leyendo:
  «Precios de AliExpress · hoy 07:50», con su botón para leerlos otra vez. La pantalla
  sigue la lectura hasta tres minutos y trae la lista de nuevo al terminar.

## Cómo responde AliExpress

- Dos puertas: las llamadas del sistema (llaves) van a `/rest` y firman también la ruta;
  las del negocio van a `/sync` con `method`. La firma es HMAC-SHA256 de los parámetros
  ordenados; las pruebas la repiten con los dos ejemplos de su documentación.
- El error puede venir con código 200 y dentro de `error_response`; `605` es que la
  publicación ya no está y `602`, que no la venden a Chile.
- `shipping_fee_cent` viene en la moneda y no en centavos. El peso chileno no tiene
  decimales: ahí todo punto o coma es de miles.
- Los descuentos y combos de la página no aparecen en el precio oficial.
- La forma de cada primera respuesta queda en el registro de `aliexpress-catalog`
  («shape»): claves, tipos y cifras cortas, sin lo que dice la publicación ni el pedido.

## El costo y el IVA

Las compras de AliExpress se registran sin IVA aparte: el costo guardado es todo lo que
se pagó. Cómo cobra un proveedor lo dice su última compra recibida, y lo responde una
sola función (`supplier_no_tax_internal`, `20261228110000`):

- el carro, el panel y el presupuesto suman 19 % sólo al que lo cobra aparte, y el
  asistente lo dice en el renglón;
- «Llegó la caja» ingresa la compra sin IVA, por todo lo que se pagó, y reparte el envío
  en el costo de cada unidad.

## Pruebas

`supabase/tests/the_aliexpress_connection.sql`, `what_aliexpress_costs_today.sql`,
`todays_price_is_the_cost.sql`, `stock_cart.sql`; `_shared/aliexpress_connection_test.ts`,
`aliexpress_catalog_test.ts`; `test/widget/ali_account_strip_test.dart`,
`stock_cart_page_test.dart`, `test/unit/ali_offer_test.dart`, `stock_cart_test.dart`.
