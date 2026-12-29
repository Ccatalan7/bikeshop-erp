# Disponible: cuánto hay, qué viene y cuánto queda para comprar

Desde el 2026-12-17. La base es `20261218010000_what_is_left_to_buy.sql`; la
página, Contabilidad › «Disponible» (`/accounting/available`). Las pantallas
están en `canonical-ui-surfaces.md`. Las cifras del negocio no van aquí.

## Qué resuelve

Se compraba mirando el saldo del banco de ese día. El IVA que vence el 20, el
arriendo de mitad de mes y los sueldos del lunes no estaban a la vista en
ninguna parte, y un impuesto sin pagar sólo se notaba cuando faltaba.

La página contesta tres cosas: cuánto hay, qué pagos vienen y cuánto se puede
gastar en mercadería cada semana. «Una compra de $…» dice si alcanza.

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

## Qué viene (`bills_ahead_internal`)

| Llave | De dónde sale |
|---|---|
| `vat:AAAA-MM` | El IVA de cada mes (`vat_months_internal`) |
| `monthly:…:AAAA-MM` | Lo que se le paga al mismo, una vez al mes y casi por lo mismo: cuatro de los últimos seis meses, con hasta 15 % de diferencia. Se aprende de los gastos y deja de estar cuando se deja de pagar (`learned_monthly_bills_internal`) |
| `planned:…:fecha` | Lo que alguien agregó, una vez o cada ciertos meses (`planned_bills`) |
| `wages:lunes` | La semana se paga el lunes siguiente (`wages_owed_internal`, 2026-12-19). Con la nómina guardada, lo que falta pagar de ella; la que terminó sin guardarse, las horas marcadas por su valor; las que vienen, el promedio de seis planillas |
| `purchase:…`, `order:…` | Una compra recibida con saldo y un pedido que el proveedor espera que se transfiera |

**Lo vencido hace más de tres días que no aparece pagado se pregunta y no se
descuenta.** Puede haberlo pagado otra persona, y restar dos veces un pago hecho
deja al taller sin comprar por algo que no debe.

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

## Cuánto queda para comprar (`cash_ahead_internal`)

Se proyectan seis semanas. Al saldo se le suma lo que entra y se le restan los
demás gastos y lo que viene; la compra no se resta, porque es lo que se busca.

1. **Lo que entra** es el promedio por hora abierta de ocho semanas completas:
   una semana con feriado no baja la cifra. La tarjeta, menos su comisión.
2. **La temporada** compara cada mes que viene con los meses de esas ocho semanas,
   un año antes. Entre 0,6 y 1,15: un solo año de datos no da para creerle un
   cambio enorme. Sin un año de datos, o con un mes a medio registrar (ventas en
   menos del 70 % de los días abiertos), todos valen lo mismo.
3. **Los demás gastos** son los de trece semanas, sin sueldos ni lo que ya está en
   lo que viene.
4. **Lo que queda para comprar por semana** es, entre todas las semanas, el menor
   de `(saldo de esa semana − una semana de sueldos) × 7 / días que faltan`. Manda
   la semana más justa, y se redondea hacia abajo a mil.
5. `short` dice cuánto falta cuando ni sin comprar se llega.
6. **Una compra se resta de esta semana.** Si cabe en lo que le toca hasta el domingo,
   dice cuánto queda («quedan $274.000 esta semana») y las que vienen no bajan; si se
   lleva más, dice cuánto hay por semana desde el lunes. Hasta el 2026-12-28 repetía la
   cifra semanal en los dos casos y parecía que la compra no se hubiera restado.

Es una semana de sueldos y no más a propósito: es lo único que no puede esperar.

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

Se calculó para 24 semanas pasadas con lo que se sabía ese día y se comparó con lo
que pasó (2026-12-17). El error no crece entre la primera y la cuarta semana, y
siguiendo la regla la cuenta nunca habría quedado en rojo, comprando algo menos.
**Se vuelve a correr antes de cambiar la regla.**
La primera versión falló por dos cosas que sólo se vieron ahí: `greatest` ignora
los nulos, y sin un año de datos la temporada quedaba en el mínimo; y un mes a
medio registrar parecía una temporada baja.

Proyectar hasta el invierno con esto exagera, porque los sueldos y las compras
también bajan: no va en la página.

## «Ya se pagó» (`settle_bill_v1`)

Deja el registro contable, no sólo una marca. Cambia según de dónde salió:

| De dónde salió | Qué queda |
|---|---|
| Del banco | Nada más que la marca: el movimiento lo trae la cartola |
| De la caja | El gasto, y el conteo que lo tenía como faltante queda explicado. El IVA, un asiento |
| De lo que esperaba ir al banco | Un asiento contra 1102 |
| Lo pagó otra persona | Un asiento contra los aportes de los dueños |
| No se debía | La marca |

Un asiento revertido o un gasto borrado devuelve la cuenta a lo que viene. «Deshacer»
borra el gasto por el camino de siempre y revierte el asiento
(`undo_bill_settlement_v1`).

## Dónde más aparece

- «Hoy», a quien manda: lo que vence en cinco días (arriba cuando es hoy o mañana)
  y lo que venció sin que aparezca pagado. Abre la página con ese pago listo
  (`?bill=<llave>`). Los sueldos van desde que la semana está guardada y abren
  Nóminas en esa semana; si nadie la guardó, desde el lunes.
- Compras › «Lo que no puede faltar»: «Para comprar a la semana», lo que suma el
  pedido con IVA y si alcanza (`PurchaseBudget`). Quien compra sin llevar la
  contabilidad ve esa cifra y nada más; a quien no compra no le aparece. Un error
  nunca detiene un pedido.
- El asistente, con `check_available_funds` (`assistant_available_funds_v1`): «¿puedo
  comprar esto?», «¿qué hay que pagar?». Debajo de la respuesta, la misma cuenta leída
  en vivo (`AIAssistantFundsPiece`).

**Si alcanza se decide en dos partes con la misma regla**: la base para el asistente
(`cash_ahead_spend_internal`) y la app mientras se escribe el monto
(`CashAhead.spendOutcome`). Las dos se prueban con los mismos casos
(`supabase/tests/assistant_available_funds.sql`, `test/unit/cash_ahead_test.dart`) y se
cambian juntas. Se decide con la cifra exacta; lo que va a quedar se dice en miles,
porque es una proyección y al peso cambia con cada minuto.

## Permisos

Sólo quien puede llevar la contabilidad (`can_manage_tenant_accounting`). Las dos
tablas se leen con RLS y se escriben sólo por sus comandos.

Quien tiene «Compras y gastos» recibe por `purchase_budget_v1` una sola cosa: cuánto
se puede comprar esta semana (`20261230110000`). El saldo no viaja, tampoco para
decidir si un pedido más grande alcanza: con los saldos semana a semana, la primera
versión dejaba sacar por resta cuánta plata hay. Va un tope, lo más grande que se
puede pedir de una vez, que nunca pasa de tres semanas de compra.
