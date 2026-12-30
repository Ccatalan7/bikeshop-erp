# Disponible: cuánto queda para comprar, cuánto hay y qué viene

Desde el 2026-12-17. La base es `20261218010000_what_is_left_to_buy.sql`; la
página, Contabilidad › «Disponible» (`/accounting/available`). Las pantallas
están en `canonical-ui-surfaces.md`. Las cifras del negocio no van aquí.

## Qué resuelve

Se compraba mirando el saldo del banco de ese día. El IVA que vence el 20, el
arriendo de mitad de mes y los sueldos del lunes no estaban a la vista en
ninguna parte, y un impuesto sin pagar sólo se notaba cuando faltaba.

La página contesta tres cosas: cuánto se puede comprar este mes, cuánto hay y qué pagos
vienen. «Una compra de $…» dice si cabe. Son dos cuentas aparte: cuánto comprar sale del
registro de compras; cuánta plata hay, de la caja, la cartola y las tarjetas.

## Cuánto hay (`funds_now_internal`)

- **Caja**: el libro, con la fecha del último conteo (`cash-count-contract.md`).
- **Banco**: el saldo de la última cartola más lo que el libro movió después. No
  es el saldo del libro: una compra pagada que todavía no tiene factura ya salió
  del banco aunque el libro no lo sepa.
- **Tarjetas por abonar**: lo vendido con tarjeta menos lo abonado, desde el punto
  más bajo de los últimos ocho días. Una venta más vieja que no llegó no va a
  llegar, así que no se cuenta. El banco abona primero lo más viejo: lo que falta
  es de los últimos días.
- **Por depositar** (1102) se muestra y no se suma: salió de la caja y la cartola
  no lo muestra.
- **Lo que falta que aparezca** se resta (abajo). El «Total» de la página es lo que queda.

### Lo que falta que aparezca en el banco (`20261231022000`, 2026-12-29)

El saldo del banco llega hasta el último día de la cartola. Lo que venció después y nadie anotó
no está en él: o ya salió, o se debe. Se mostraba aparte, como pregunta, y el total quedaba alto
con esa plata; una semana de sueldos sin pagar, además, desaparecía al lunes siguiente.

| Un pago vencido hace más de tres días | Dónde va |
|---|---|
| La cartola todavía no puede traerlo | Se resta: `waiting` {`total`, `through`, `items`}. En pantalla, «Falta que aparezcan 3 pagos», que se abre con cada uno |
| Alguien dijo que salió del banco, después del último día de la cartola | Se resta igual, con `paid`: contestar no devuelve la plata. Sale cuando la cartola llega a ese día |
| Lo mismo, pero con el día en que vencía, y la cartola llega hasta ahí sin traerlo | Se resta hasta la próxima cartola. Ese día es el que viene puesto en el formulario: no prueba que esté en ese saldo. El de ahora propone el primero que la cartola no cubre |
| La cartola ya lo cubre y no lo trae | Se debe: está en lo que viene, con `missing`, hasta qué día se miró |
| No hay ninguna cartola | Se pregunta y no se resta: no hay con qué saber |

- `total` sigue siendo la suma de la caja, el banco y las tarjetas; `available`, lo que queda.
  La proyección de las semanas parte de `available`.
- Cuándo una cartola ya cubre un pago lo dice `bill_statement_covers_internal`, la misma para
  «Hoy»: cinco días después de vencer, y doce para el IVA y lo que alguien anotó.
- **La plata no cambia de lado sin un hecho nuevo.** «Hoy» deja de preguntar por el IVA a los tres
  días de cada cartola, y con más de 35 días sin cartola vuelve a preguntar todo. Aquí ninguna de
  las dos cosas mueve la cifra: sería plata que aparece o se va porque pasó un día.
- Las versiones instaladas antes leen `bills` y muestran una sola semana de sueldos. Por eso lo que
  espera sigue ahí con `waits`, y una semana más vieja que espera va sólo en `waiting`.
- Interruptor: el de la regla, `company_settings.agent_today_statement_mode`. Prueba:
  `supabase/tests/available_subtracts_what_has_not_shown.sql`.

## Qué viene (`bills_ahead_internal`)

| Llave | De dónde sale |
|---|---|
| `vat:AAAA-MM` | El IVA de cada mes (`vat_months_internal`) |
| `monthly:…:AAAA-MM` | Lo que se le paga al mismo, una vez al mes y casi por lo mismo: cuatro de los últimos seis meses, con hasta 15 % de diferencia. Se aprende de los gastos y deja de estar cuando se deja de pagar (`learned_monthly_bills_internal`). El del mes pasado que no aparece sigue preguntándose al cambiar de mes (con `agent_today_statement_mode`, `20261231020000`) |
| `planned:…:fecha` | Lo que alguien agregó, una vez o cada ciertos meses (`planned_bills`) |
| `wages:lunes` | La semana se paga el lunes siguiente (`wages_owed_internal`, 2026-12-19). Con la nómina guardada, lo que falta pagar de ella; la que terminó sin guardarse, las horas marcadas por su valor; las que vienen, el promedio de seis planillas. Una que se debe sigue ahí aunque pase otro lunes: guardada, siempre; sin guardar, ocho semanas |
| `purchase:…`, `order:…` | Una compra recibida con saldo y un pedido que el proveedor espera que se transfiera |

**Lo vencido hace más de tres días que no aparece pagado** se resta mientras la cartola no lo
pueda traer, y se debe cuando ya lo cubre («Lo que falta que aparezca», arriba). Corrige la regla
del 2026-12-17, que lo preguntaba sin descontarlo por si lo había pagado otra persona: ese caso se
contesta en un toque, y mientras tanto el total mostraba plata que no estaba. Sólo sin cartolas
se sigue preguntando sin restar.

`bills_ahead_internal` da lo que falta pagar. `bills_ahead_all_internal` es la misma cuenta con lo
ya contestado: de dónde se dijo que salió, qué día y cuánto.

### El IVA

Un solo cálculo para esta página, «Hoy» y el F29 (`vat_months_internal`):

- El débito es lo que dice el libro o, si es más, el IVA de lo cobrado con
  tarjeta: eso lo informa el banco al SII aunque la venta no tenga su factura.
- El crédito que sobra un mes se descuenta del siguiente.
- Vence el 20 o, si cae sábado, domingo o feriado, el primer día hábil que sigue
  (Código Tributario, art. 36; `20261219080000`). El de noviembre de 2026 vencía
  el lunes 21 y la página decía domingo 20. Antes la del F29 decía el 12 y
  restaba del débito del mes lo que se había pagado a Tesorería.
- Comprobado con la cifra real de noviembre de 2026: 1,5 % de diferencia. En los
  meses con ventas o compras sin registrar queda corto, y más lejos.
- **Un pago dice cuánto y cuándo, no de qué mes.** Es del mes que vencía esos
  días; si no calza, del que más se parece; y de todos los que se debían sólo
  cuando el monto se parece más al total que a uno solo.

## Cuánto queda para comprar (`purchase_month_internal`, 2026-12-29)

El dueño: «para hacer los presupuestos tienes que basarte en… el registro histórico de
compras y qué porcentaje representan estas del ingreso total mes a mes. Si ingresan 3
millones puede ser que se compre 1; si el ingreso es la mitad, se compra la mitad… Hay que
ir viendo mes a mes con el movimiento de ese mismo mes». `20261230160000`.

Hasta ese día salía del saldo: lo más que se podía gastar por semana sin quedar bajo una
semana de sueldos. Contestaba cuánta plata hay, no cuánto conviene comprar, y daba más del
doble de lo que el taller compra. Además depende de una caja contada y una cartola al día.

1. **La parte** (`share`) es compras entre cobros, sumados, de los meses cerrados y completos
   de los últimos doce. Un mes con ventas en menos del 70 % de sus días abiertos no cuenta.
   Con compras en menos de tres meses no hay presupuesto y no se inventa uno.
   `company_settings.purchase_share` la fija a mano, en porcentaje.
2. **El presupuesto del mes** es esa parte de lo que entra ese mes: lo que ya entró más lo que
   falta, con el ritmo por hora abierta de ocho semanas y la temporada (abajo). El primer día
   del mes la proyección erra cerca de 20 %; al octavo, 11 %; al 22, 8 %.
3. **Lo que queda** resta lo comprado —facturas de compra confirmadas, por su fecha, menos
   notas de crédito— y lo pedido sin factura (`purchases_on_order_internal`): pedidos leídos
   del correo o del portal, lo que cotizó un proveedor por el chat a lo que se le pidió y lo
   pedido sin respuesta, a lo que costó la última vez. Un pedido cuenta una vez, hasta que se
   ingresa su factura o alguien lo cierra. Lo transferido a un proveedor que todavía no tiene
   su compra también cuenta como gastado ([hoy-cada-fila.md](hoy-cada-fila.md)).
4. **Pasarse avisa y no impide pedir.** «Se pasa», no «No alcanza»: no dice si hay plata.
5. **Sin arrastre de un mes al otro.** Lo que se propone pedir ya descuenta el stock que hay:
   comprar de más en noviembre ya baja lo de diciembre. Probado con las 61 compras de 2026,
   el mes solo habría avisado en 9; arrastrando los dos meses anteriores, en 23.

**La relación es pareja por trimestre, no por mes.** Los pedidos son grandes y a cada
proveedor se le compra cada 40 días, así que un mes suelto salta; por trimestre se mueve
poco. Tiene sentido: la parte que se compra es casi la misma que cuesta lo que se vende, o
sea, se repone. Es la idea del
[open-to-buy](https://www.shopify.com/blog/open-to-buy-plans) de las tiendas, con el stock
final igual al inicial.

A quien compra sin llevar la contabilidad le llega lo que queda y lo comprado, no la parte ni
el presupuesto: con ellos se saca cuánto entra.

### La plata, semana a semana (`cash_ahead_internal`)

Se proyectan seis semanas para saber si lo que queda (`available`) y lo que entra cubre lo que
viene. No decide una compra. La app muestra sólo si falta (`short`).

1. **Lo que entra** es el promedio por hora abierta de ocho semanas completas:
   una semana con feriado no baja la cifra. La tarjeta, menos su comisión.
2. **La temporada** compara cada mes que viene con los meses de esas ocho semanas,
   un año antes. Entre 0,6 y 1,15: un solo año de datos no da para creerle un
   cambio enorme. Sin un año de datos, o con un mes a medio registrar (ventas en
   menos del 70 % de los días abiertos), todos valen lo mismo.
3. **Los demás gastos** son los de trece semanas, sin sueldos ni lo que ya está en
   lo que viene.
4. `short` dice cuánto falta, en la semana más justa (`tight`), para pagar lo que viene y
   guardar una semana de sueldos sin comprar nada. Es una semana y no más a propósito: es lo
   único que no puede esperar.

### Los sueldos (2026-12-19)

Se restaba el promedio aunque la semana ya estuviera guardada con su monto, y el
total aunque el sábado se hubiera pagado a una parte en efectivo: esa plata ya había
salido de la caja y se contaba dos veces hasta el lunes. «Hoy» no nombraba los
sueldos: mostraba al contador y no la semana. Lo vio el dueño al preguntar si el
asistente sabía de las nóminas; el chat contestaba bien y la lista no las traía.

- Lo que falta de cada persona es la misma cuenta de Nóminas: su línea menos pagos,
  anticipos y conceptos incluidos. La prueba compara las dos.
- El anticipo vigente también se descuenta (`20261225060000`, 2026-12-25): del primer
  sueldo impago que cierra ese día o después, y lo que sobra pasa a la semana siguiente.
  Es el reparto de `PayrollAdvanceProjection`, el de «A pagar» en Nóminas. Hasta ese día
  «Disponible» y «Hoy» pedían la semana completa con el anticipo ya entregado.
- Una pagada vuelve en cero, no ausente: ausente caería en el promedio.
- Nóminas deja pagar desde el último día de la semana: «Hoy» dice «Ver» antes y
  «Pagar» desde ahí.
- Comparado en 24 lunes y 23 sábados: lo que queda para comprar cambia poco, casi
  siempre hacia arriba, y en ninguno aparece una falta que antes no estuviera.

### El examen

La proyección semanal se calculó para 24 semanas pasadas con lo que se sabía ese día y se
comparó con lo que pasó (2026-12-17). El error no crece entre la primera y la cuarta semana.
**Se vuelve a correr antes de cambiar la regla.** La primera versión falló por dos cosas que
sólo se vieron ahí: `greatest` ignora los nulos, y sin un año de datos la temporada quedaba
en el mínimo; y un mes a medio registrar parecía una temporada baja.

## «Ya se pagó» (`settle_bill_v1`)

Deja el registro contable, no sólo una marca. Cambia según de dónde salió:

| De dónde salió | Qué queda |
|---|---|
| Del banco | Nada más que la marca: el movimiento lo trae la cartola. Sigue restado hasta que llegue a ese día |
| De la caja | El gasto, y el conteo que lo tenía como faltante queda explicado. El IVA, un asiento |
| De lo que esperaba ir al banco | Un asiento contra 1102 |
| Lo pagó otra persona | Un asiento contra los aportes de los dueños |
| No se debía | La marca |

Un asiento revertido o un gasto borrado devuelve la cuenta a lo que viene. «Deshacer»
borra el gasto por el camino de siempre y revierte el asiento
(`undo_bill_settlement_v1`).

## Dónde más aparece

- «Hoy», a quien manda: lo que vence en cinco días (arriba cuando es hoy o mañana)
  y lo que venció sin que aparezca pagado, salvo lo que va a contestar la próxima cartola
  (`hoy-stock-y-precios.md`, «Lo que la próxima cartola…»). Abre la página con ese pago listo
  (`?bill=<llave>`). Los sueldos van desde que la semana está guardada y abren
  Nóminas en esa semana; si nadie la guardó, desde el lunes.
- Compras › «Lo que no puede faltar» y cada carro: «Para comprar en diciembre», lo que suma
  el pedido con IVA y si cabe (`PurchaseBudget`). En la lista, «Hasta aquí cabe en diciembre»
  va antes de la primera cosa que se pasa, con lo que más conviene arriba: es lo que queda
  fuera si no cabe todo. A quien no compra no le aparece. Un error nunca detiene un pedido.
- El asistente, con `check_available_funds` (`assistant_available_funds_v3`): «¿puedo
  comprar esto?», «¿cuánto se compra al mes?», «¿qué hay que pagar?». Trae el presupuesto del
  mes, mes a mes lo que entró y lo que se compró y, aparte, cuánto queda, qué falta que aparezca
  en el banco y hasta qué día es cierto. La v2 tiene las claves de antes, y se retira cuando la
  puerta de Claude use la v3. Debajo de la respuesta, la misma cuenta leída en vivo (`AIAssistantFundsPiece`).

**Si cabe se decide con una sola resta**, lo que queda menos la compra: en la base para el
asistente y en `PurchaseMonth.fits` mientras se escribe el monto. En pantalla va en miles,
porque es una proyección y al peso cambia con cada venta.

## Permisos

Sólo quien puede llevar la contabilidad (`can_manage_tenant_accounting`). Las dos
tablas se leen con RLS y se escriben sólo por sus comandos.

Quien tiene «Compras y gastos» recibe por `purchase_budget_v1` lo que queda para comprar
este mes, lo comprado y lo pedido (`20261230110000`, `20261230160000`). No recibe la parte ni
el presupuesto, porque con los dos se saca cuánto entra, ni nada de banco, caja o sueldos.
