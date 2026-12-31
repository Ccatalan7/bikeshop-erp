# Llegó la caja

Cómo entra al ERP lo que manda un proveedor, desde el 2026-12-17. La base es
`20261218020000_the_box_arrives.sql` y `20261218021000` (buscar un producto y quién
esperaba); la pantalla está en `canonical-ui-surfaces.md` («Llegó la caja»).

## Por qué

El ERP ya sabía qué se pidió, a qué precio y cuándo se pagó
(`20261216104123`, `claude-en-la-operacion.md` §7). Pero «Ingresar» abría el
formulario de compra en blanco: proveedor, modelo de pago, fecha, cada producto, y
después guardar, confirmar, pagar y recibir. Por eso una caja pasaba **días** en el
taller antes de existir en el ERP, y alguna no entró nunca. Mientras tanto se
vendían cosas que quedaban bajo cero y el comprador volvía a pedir lo que ya
estaba.

## Revisarla

`supplier_order_box_v1(p_order_id)` la trae lista:

- **Cada línea con su producto**, por el código del proveedor. La que todavía no lo
  tiene trae hasta cuatro que se le parecen (`supplier_line_candidates_internal`:
  «cable» y «piola» son lo mismo). **Ninguno se pone solo**: el nombre no prueba
  que sea ése (`product-identity-matching-contract.md`). La excepción es una compra
  de AliExpress: con su foto y su variante, Claude pone lo que da por seguro y queda
  «Por confirmar» hasta que alguien marca la línea.
- **El pago que está en el banco** (`supplier_order_payment_internal`): un
  movimiento sin usar, entre dos días antes y sesenta después del pedido, por el
  monto justo y a nombre de ese proveedor. El nombre se aprende de los pagos que ya
  se conciliaron; si nunca se concilió ninguno basta el monto. El que paga justo
  otro pedido abierto es de ese otro.
- **Cualquier otro se busca** con `supplier_box_products_v1`: por palabras, sin
  tildes, en la ficha, la tienda y los códigos. La búsqueda general compara letra por
  letra y no mira el nombre de la tienda. Un número corto no se busca dentro de un
  código de barras: «26» es un aro.
- El número y la fecha de la factura, si llegó la electrónica; si no, el número que
  nombra el correo, cuando es uno solo.
- Lo que se pidió y no vino en la factura.
- Lo que ese proveedor debía de antes: una pieza que puede venir en esta caja, con su
  «Llegó», y la plata a favor que explica un pago más corto.
- Las otras cajas que esperan, y el chat del proveedor.

Un pedido que llegó sin su detalle (`ready = false`) no se puede revisar así: entra
por el formulario, con su proveedor puesto.

## En la pantalla

Se marca lo que sale de la caja. **Lo que falta se dice recién al tocar
«Ingresar», con su salida al lado**: lo que no se marcó vino o no vino, de un
toque; lo que no tiene producto se elige de corrido; sin número de factura, o con
un total muy lejos de lo que suman las líneas, pide un segundo toque. Nada queda
trabado: lo que no tiene ficha también entra, como insumo.

Si vinieron menos, hay que saber **si las cobraron**. Se propone que sí cuando el
total del papel es el del pedido entero, o cuando eso fue lo que se pagó y nadie
escribió otro total. Lo revisado queda en el equipo por persona y por pedido: una
caja se puede seguir al otro día.

## La factura electrónica del proveedor (2026-12-28)

TeknoBike y Comercial Ciclo mandan por correo el mismo archivo que recibe el SII, con
el folio, la fecha y cada producto con su código, cantidad y precio. El ERP lo lee y la
caja ya no se revisa contra lo pedido sino contra **lo facturado**: queda marcar lo que
viene y tocar «Ingresar» (`20261229000000`, `20261229010000`).

- **Cómo llega.** `mail-sync` baja el XML de los correos de proveedores después de cada
  sincronización (`claim_mail_tax_file_v1`, hasta cinco intentos) y lo guarda tal como
  vino en `mail_tax_files`. `tax_documents_read_internal` lo lee y queda en
  `received_tax_documents`. Se toma sólo lo que viene a nombre del taller: el RUT del
  receptor tiene que ser el nuestro. El proveedor sale del RUT de quien la emite; si la
  ficha todavía no lo tiene, de quien mandó el correo, siempre que el nombre se parezca, y
  ahí mismo se le completa.
- **De qué pedido es** (`supplier_order_bill_internal`, en la pasada de cada diez
  minutos), en este orden: el que ya nombra ese folio, el que nombra la factura, el del
  mismo total y el que tiene la mitad de sus productos. Un pedido lleva una factura; la
  segunda es otra compra, con su número y su caja.
- **El pedido pasa a ser lo facturado:** sus líneas, su neto, su IVA y su total. Lo que
  se pidió y no vino en ella queda en `supplier_orders.unbilled`, la caja lo muestra
  aparte («No facturado», sin casilla) y deja de contarse como en camino, así que «Lo que
  no puede faltar» lo vuelve a proponer. Si viene en otra factura, sale de ahí solo.
- **Sin pedido, la compra nace de la factura** («Factura N»), si a ese proveedor se le
  compran productos: la luz y el dominio también mandan factura. Una que ya está
  registrada no crea nada, y lo que ya entró no se reescribe.
- **El descuento global** va en el documento y no en cada línea: cada costo queda con su
  parte. Si las líneas no suman el neto que dice la factura, valen el folio y la fecha, y
  las líneas las pone una persona.
- **El papel ya viene lleno**: número y fecha. La compra vence el día que dice la factura.

Nada se registra ni se paga solo: lo que viene en la caja lo dice una persona. Se probó
con las seis facturas que habían llegado desde octubre; las seis suman su neto al peso.

## Una compra de AliExpress (2026-12-28)

Entra sola (`aliexpress-connection-contract.md`, «Lo comprado entra solo») y se revisa
aquí mismo, con lo que tiene de distinto (`20261228220000`, `20261228230000`):

- **No trae papel.** Su número y su fecha son los de la compra («La compra», «Compra») y
  ya está pagada: si el banco todavía no la muestra, el pago queda con tarjeta el día en
  que se pagó y la conciliación lo encuentra después.
- **La foto y la variante de lo comprado** van en cada línea: es lo que hay que buscar en
  la caja.
- **Se compra por paquete** («MS-01B · 6 paquetes de 4»). Tocando la foto se dice qué trae
  cada uno: otro producto, cuántas, o dos distintos con el precio por mitades
  (`supplier_order_pack_v1`). Se guarda de inmediato, sin perder lo marcado, y la próxima
  compra de esa variante ya lo trae.
- **Ya ingresada contando paquetes, se corrige entera** con
  `private.correct_purchase_pack_v1` (`20261231590000`; sin pantalla). La línea guarda de
  qué paquete salió y ese origen no se edita: por eso subirle la cantidad a mano se rechaza
  («drifted…»). La función deja una resolución nueva que reemplaza a la anterior, hace que
  la compra la siga, sube la línea por los mismos pesos y recibe lo que faltaba con la fecha
  de su caja. Lo ya vendido a costo de paquete lo devuelve a la bodega el cierre de la
  madrugada. Sólo hacia arriba: si traía menos, se anula la recepción.
- **Llega en uno o dos bultos.** La línea cuyo bulto viaja dice «Todavía en camino».
- Crear el producto parte con el nombre que le daría el taller, su costo y la foto de la
  publicación, que la base copia a lo nuestro.

## Ficha propuesta al recibir (2026-12-20)

En la caja y en el documento de compra se consulta `stock_cart_proposals_v1`
en grupo. Deben coincidir taller, proveedor, número del pedido pagado,
publicación y variante. Si la caja sólo tiene el código del artículo, se
exige que éste identifique una sola línea y una sola variante en ese pedido.
Una línea de un kit con varios destinos queda fuera. La ficha debe estar
vacía y la cita identifica su título, variante, propiedad o foto.

La revisión abre el editor de Inventario. Sólo puede ofrecer valores de la
plantilla activa, si coinciden unidades y opciones. Aceptar uno llena el
borrador. El guardado sigue en Inventario y la recepción puede seguir
aunque falle la lectura. Una entrega no completa especificaciones por sí sola.

## Ingresarla

`supplier_order_receive_v1(p_order_id, p_lines, p_document)` la ingresa **entera o
nada**, por los mismos caminos que una compra a mano:

- **La compra** con su asiento. El total del papel manda. Sin él vale el del pedido
  y, si cambió lo que cobraron, la misma proporción con que el proveedor descontó
  sus líneas: un descuento global va en la factura, no en el precio de cada línea, y
  de ahí sale el costo. Al proveedor que no cobra IVA aparte se le registra sin IVA
  (`supplier_no_tax_internal`, `20261228110000`), y la pantalla dice «Total»; si el
  pedido trae su IVA, manda el pedido.
- **El pago**, con la fecha del banco y por lo que de verdad salió. Si alguien ya anotó esa
  transferencia, la usa y no toma nada del banco ([hoy-cada-fila.md](hoy-cada-fila.md)). El movimiento queda
  conciliado (`supplier_order_bank_link_internal`, sobre
  `apply_bank_reconciliation_actions_v3`). Lo que se pagó de más queda a favor, y lo de
  menos se descuenta si calza con lo que ese proveedor debía
  ([lo-que-debe-un-proveedor.md](lo-que-debe-un-proveedor.md)). Quien no puede anotar
  pagos ingresa la caja igual, y la compra queda por pagar.
- **Lo pagado en línea se cobra justo** (`20261229060000`): un cargo parecido del mismo
  vendedor es de otra compra y no se usa. El pago es lo que sumaba al comprar
  (`supplier_orders.ordered_total`); si un vendedor anuló después lo suyo, la diferencia
  queda a favor hasta que la devuelva.
- **La recepción** (`create_purchase_goods_receipt`), que sube el stock. Lo que
  cobraron y no venía queda como faltante, con el mismo registro de siempre, y la
  pantalla deja escrito el reclamo en el chat del proveedor; lo manda una persona.
- **El producto que se eligió** queda en la línea: la próxima caja con ese código ya
  lo trae.

Una caja entra una vez. El segundo envío, o quien la ingresó por otro lado, recibe
la compra que ya existe (`supplier_order_purchase_internal`): la enlazada o, mientras
`supplier_orders_settle_all_v1` no la enlaza (corre cada diez minutos), la del mismo
proveedor por el mismo total.

**Quién esperaba.** Casi toda caja trae algo que un trabajo aprobado no podía seguir
sin eso, y sólo lo sabía quien lo había pedido. Al entrar, la pantalla muestra los
trabajos en curso que llevan algo que no había (`supplier_box_jobs_v1`): con el sí del
cliente y sin terminar.

**Deshacerla** es lo mismo que con cualquier compra: se anulan la recepción y la
compra. Las llaves del pago y de la recepción son de la compra y no del pedido, así que
después la caja se puede ingresar de nuevo con su mismo número.

## Por dónde se llega

- «Hoy»: «Ingresar» en la que llegó, y **«Llegó»** en la que viene en camino: no
  todo transporte avisa que entregó.
- Compras › Facturas de compra, arriba de la lista: «En el taller, sin ingresar» y «En
  camino», con el día en que se espera cada pedido. Lo que ya viene no se registra otra
  vez, y se puede abrir para dejar listos sus productos antes de que llegue.

## Trampas

- **El asiento de una compra se busca por su número** (`source_reference`), no por
  su id. Dos proveedores con el mismo folio dejarían a la segunda sin asiento
  (R-115). Aquí la segunda lleva las letras de su proveedor en el número interno
  (`56-REPU`) y el del papel queda en `supplier_invoice_number`; si aun así no queda
  el asiento, no entra nada.
- Un comando nunca responde `40001`: PostgREST lo toma por un choque de
  transacciones y lo repite sin fin. «El pedido cambió» es `55000`.
- El banco corta el nombre del proveedor y le agrega «Internet»: se compara con
  `bank_counterparty_internal`.
- La contabilidad y la bodega pueden diferir por lo que se vendió bajo cero a otro
  costo; lo cuadra `settle_inventory_cost_v1` de madrugada.
- **Un pedido leído sin su contenido no entra solo, aunque esté pagado y vendido.**
  Queda con `lines_state = 'none'`, su pago suelto en Conciliación y las piezas en
  −1. El detalle no hay que pedírselo a nadie: está en «Mis Compras» del proveedor,
  con la sesión que abre la bóveda. Se anota con `supplier_order_save_internal`
  (origen `portal`, mismo número) y entra con `supplier_order_receive_v1`, que lo
  cruza con el banco por sí mismo. Pasó con una compra a Andes del 29 de septiembre,
  casi tres meses sin compra (2026-12-23).
- **Que la compra diga más que la factura no es un error por sí solo.** En una de octubre
  el banco pagó justo lo que dice la compra: se había transferido algo más junto con la
  factura, al parecer el despacho, y quedó en su propia línea. Se mira el pago antes de
  corregir (2026-12-28).
- **El XML del SII trae el nombre de la norma en la raíz** (`xmlns`) y suele venir en
  ISO-8859-1. Sin quitar el primero, ninguna ruta encuentra nada; sin respetar lo segundo,
  las eñes llegan rotas. Uno que no es del SII queda anotado con su error y no se pide
  otra vez.

Pruebas: `supabase/tests/the_box_arrives.sql`,
`supabase/tests/the_electronic_invoice_is_read.sql`,
`supabase/tests/the_order_becomes_what_was_billed.sql`,
`supabase/functions/_shared/mail_tax_file_test.ts`, `test/unit/supplier_box_test.dart`,
`test/widget/supplier_box_page_test.dart`,
`test/widget/supplier_boxes_strip_test.dart`; las de AliExpress, en su contrato.
