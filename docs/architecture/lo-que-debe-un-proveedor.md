# Lo que debe un proveedor

El dueño, 2026-12-28: «en el caso de que correspondan, se podrían generar las notas de
crédito automáticamente, sacado de contexto de las conversaciones que se tienen con los
proveedores». Migraciones `20261229020000` a `20261229070000`.

## Por qué

Un vendedor escribía «tienes $X a favor» o «te mandamos la otra pieza», y ahí quedaba. La
compra siguiente se pagaba entera. Medido ese día: de nueve proveedores con chat, uno debía
plata desde octubre y una pieza desde noviembre, y la nota de crédito que alguien había hecho
a mano estaba corta en su IVA.

## Qué es una deuda

Una fila de `supplier_dues`: plata (`money`) o una pieza por mandar (`goods`), con su compra,
desde cuándo y con qué palabras lo dijo. Nace de tres partes:

| De dónde (`source`) | Cuándo |
|---|---|
| `chat` | El proveedor lo dijo, o se le reclamó y todavía no contesta (`claimed`) |
| `books` | Se pagó más que la factura, o faltó algo al recibir una caja |
| `person` | La anotó alguien |

Sólo lo que el proveedor confirmó, o lo que está en los libros, es una deuda (`open`). Un
reclamo sin respuesta se muestra como «Reclamado» y no mueve nada.

## Leer el chat

`chat-review` lee el chat de un proveedor cuando se calla (`_shared/supplier_chat_read.ts`,
ruta `supplier_chat_read` de `claude_model_routes`). **El modelo lee y la base juzga**
(`finish_supplier_chat_read`): la frase citada tiene que estar en un mensaje, el monto tiene
que estar dicho o salir de una línea de esa compra, y «no lo facturaron» o «se pagó de más»
se comprueban contra el banco y la factura. Lo que no pasa se descarta.

- El interruptor es `company_settings.supplier_chat_reader`: `on`, o `shadow` para leer sin
  escribir nada.
- La primera lectura de los nueve chats costó unos US$0,40, y cada una siguiente US$0,035.
- «Te queda como saldo» no siempre es una deuda: en un caso se había pagado justo lo
  facturado, y no había nada a favor.

## Lo que cotiza

Un pedido por chat se contesta con una captura del sistema del proveedor: su cotización o nota
de venta. La misma lectura del chat la mira (`20261229150000`, `20261229160000`) y queda en
`supplier_quotes`, comparada con lo que se le pidió.

- **Cotizar no es comprar.** No crea un pedido ni cierra nada: el pedido nace con el correo, el
  portal o la factura. La primera versión lo creaba, y daba por comprado algo sólo cotizado.
- **Vale si se comprueba**: es una imagen o un archivo que mandó él, sus líneas suman y el total es
  el neto más el IVA. Si no, se descarta. Una lista de precios no es una cotización.
- **El código manda.** Si el del proveedor ya dice qué producto es, no importa con cuál lo
  emparejó el modelo por el nombre.
- **Menos unidades**: viene eso y el resto vuelve a faltar. **No aparece**: se muestra y se sigue
  esperando. **«No me queda»**, con sus palabras: se suelta y se propone primero a otro proveedor
  por 21 días.
- **La última manda**: una corregida reemplaza a la anterior, y «No corresponde» la saca y deja lo
  pedido como estaba (`supplier_quote_drop_v1`, con «Deshacer»).
- **Quien paga lo ve en «Hoy»**: «Transferir a …», con el monto que pidieron. Si sólo dijo el total,
  se compara con lo que sumaba el pedido del portal o del correo.
- **Una imagen que sale después no la da por pagada** (`20261231042000`): puede ser la foto de un
  repuesto. «Hoy» pregunta si es el comprobante, y sólo anotarla la deja «pagada»
  ([hoy-cada-fila.md](hoy-cada-fila.md)).
- Se ve arriba del chat hasta que llega la factura, o siete días si nadie la pagó.

Medido el 2026-12-28 con diez conversaciones reales y sin escribir nada: las seis cotizaciones,
leídas al peso; las otras siete imágenes, descartadas. Cada lectura cuesta entre US$0,04 y 0,08.

## La nota de crédito

Hay dos, y no son lo mismo:

- **La del ERP** (`purchase_credit_notes`) la hace el sistema con su asiento, y baja la compra a
  lo que corresponde. Si ya había una a mano y quedó corta, completa la diferencia.
- **La formal** es el documento electrónico tipo 61, y la emite sólo el vendedor
  ([SII](https://www.sii.cl/preguntas_frecuentes/factura_electronica/001_003_7335.htm)).
  Cuando llega por correo reemplaza a la interna (`supplier_credit_document_internal`).

**Baja lo que costó lo comprado** (`20261229230000`). La nota rebaja la cuenta Inventarios, y el
costo promedio la sigue: un precio mal cobrado baja lo que costó cada unidad; si acredita unidades
que nunca llegaron, las que quedan cuestan lo mismo. Lo que ya se había vendido lo lleva al costo
de ventas el cierre de la madrugada. Lo devuelto a mano (`supplier_return`) sale de la bodega con
su propio movimiento y no cuenta aquí.

**El IVA no baja sin un documento.** Con la nota interna espera en la cuenta 2125, «IVA de
notas por recibir». Hay una excepción: si la factura electrónica del proveedor ya venía por
menos que la compra anotada, el documento es ése, y no hay que pedirle nada. Cuál de los dos
casos es lo dicen `lacks_document` y `formal_note` en `supplier_dues_v1`.

Se puede reclamar una factura ante el SII sólo dentro de los ocho días de recibida
([guía](https://www.sii.cl/servicios_online/uso_registro_aceptacion_reclamo_dte.pdf)), y una
factura reclamada no da crédito. Sirve para algo grande; una pieza que faltó se arregla con el
vendedor.

## Descontarla

La pasada (`supplier_dues_settle_internal`) corre cada diez minutos con
`supplier_orders_settle_all_v1`, y al ingresar una caja:

- La compra que se pagó por menos **justo** en lo que debían (± $1) queda pagada con ese saldo
  (`supplier_credit_applications`). Lo que no calza no se toca: sigue por pagar.
- «Se descontó» antes de ingresar la compra siguiente espera a esa compra
  (`discounted_at`). Si se descontó al anotar una transferencia, espera a la compra de esa
  transferencia y no a otra ([hoy-cada-fila.md](hoy-cada-fila.md)).
- «No corresponde» anula la nota que hizo el sistema, nunca una hecha a mano. «Deshacer» la hace
  de nuevo.
- Una pieza que faltó en una caja, al marcarla «Llegó», entra al stock; eso se deshace desde la
  recepción y no por aquí.
- Si una compra que usó un saldo se anula, el saldo vuelve a deberse.

La plata la cierra quien lleva la contabilidad (`can_manage_tenant_accounting`); una pieza, quien
recibe la caja. Con «Compras y gastos» y sin contabilidad se devuelve mercadería y se anula una
recepción; la nota de crédito, dar algo por perdido y el reembolso de un proveedor siguen siendo de
la contabilidad (`20261230110000`).

## Dónde se ve

- **Arriba del chat del proveedor**: su cotización, con «Preguntar» por lo que no viene, y «Nos
  debe», con «Recordárselo». Los dos dejan escrito el mensaje y no lo envían. Si cobró algo que no llegó, el mensaje pide también su nota de crédito.
- **En el pedido** a ese proveedor, y en el mensaje con que se le pide: es cuando se puede
  descontar.
- **Al ingresar su caja**: «Pendiente de antes» y el pago.
- **En la compra**: cuánto se pagó con saldo a favor. El saldo es el que lleva la base
  (`PurchaseInvoice.owed`); varias pantallas restaban total menos pagado, y una compra saldada con
  lo que debían se habría visto por pagar.
- **El asistente** la contesta con `supplier_dues_v1`.

## Trampas

- `clp_round(null)` es 0: un monto que nadie dijo se guardaba como «$0 a favor».
- Una línea pedida se reconoce en el chat por «8 × …». Lo que se debe y lo que se pregunta se
  escriben sin «×».
- Una función pública nueva nace con permiso para cualquiera: se le quita antes de darlo.
