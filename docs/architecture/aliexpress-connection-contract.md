# AliExpress por la vía oficial

La cuenta con que el taller compra en AliExpress, autorizada para que el ERP lea
precios, stock, envío y pedidos sin abrir páginas. Desde el 2026-12-28
(`20261228070000`, `20261228080000`, `20261228090000`).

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
  hacer. Se entra con la cuenta **compradora**: el botón rojo «Quick access with
  AliExpress» de su página lleva a la entrada de vendedores, que es otra cuenta.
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
se pagó. El carro, el panel y el presupuesto suman 19 % sólo a los proveedores cuya
última compra recibida lo cobró aparte (`no_tax` en `stock_cart_suppliers_internal`); el
asistente lo dice en el renglón. Antes de recibir una caja de AliExpress por «Llegó la
caja» hay que enseñárselo también: `supplier_order_receive_v1` supone que el total trae
IVA (R-213).

## Pruebas

`supabase/tests/the_aliexpress_connection.sql`, `what_aliexpress_costs_today.sql`,
`stock_cart.sql`; `_shared/aliexpress_connection_test.ts`, `aliexpress_catalog_test.ts`;
`test/widget/ali_account_strip_test.dart`, `test/unit/stock_cart_test.dart`.
