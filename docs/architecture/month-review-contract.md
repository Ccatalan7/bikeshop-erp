# Resultado del mes: cuánto quedó, por qué y qué falta para creerle

Desde el 2026-12-17. La base es `20261218013000_the_month_closed_and_explained.sql`
y `20261218014000_the_month_names_what_it_keeps_apart.sql`; la página, Contabilidad ›
«Resultado del mes» (`/accounting/months?month=AAAA-MM`). Las pantallas están en
`canonical-ui-surfaces.md`. Las cifras del negocio no van aquí.

## Qué resuelve

El resultado existía en un informe por cuentas y en el asistente: había que saber
pedirlo. Nadie decía por qué un mes quedó distinto del anterior, ni qué le faltaba para
creerle, ni que una cifra ya revisada había cambiado después.

## Lo que quedó (`business_result_internal`)

Lo vendido sin IVA, menos la mercadería, los sueldos, el arriendo y los demás gastos. Es
la misma cuenta del asistente y de sus gráficos. Cuatro reglas:

- **Lo vendido va sin el IVA de las tarjetas.** Lo cobrado con tarjeta lo informa el
  banco al SII aunque la venta no tenga factura: ese IVA se paga, y el libro lo tenía
  como vendido. Viaja aparte (`cardVat`) y dentro de lo vendido tiene su línea.
- **La bodega no es del mes.** Conteos, stock que pasa a consumible, correcciones de
  apertura y de costo (`product_conversion`, `inventory_regularization`,
  `inventory_cost_settlement`, cuentas 4203 y 6198) van aparte, en «Ajustes de bodega»,
  que se abre y dice de qué es cada uno.
- **El arriendo y los sueldos que nadie anotó se estiman y se dice**: con el último
  arriendo y con las horas marcadas, cada una a la tarifa de la nómina de su semana y, sin
  nómina guardada, a la de la ficha (`worked_hour_rate_internal`, 2026-12-25). El mes que va corriendo lleva el arriendo de sus
  días y no se compara con uno entero.
- **Lo de adentro suma lo de afuera** (`month_details_internal`). Lo que está en el libro
  y no en una venta es «Ventas sin registrar»; una venta que nunca llegó al libro,
  «Sin contabilizar», con su signo. Juntas se tapaban una a la otra.

Contra el mes anterior se muestra su propia cifra («En marzo faltaron…»): entre dos meses
en que faltó, «$200.000 más» se lee al revés. En cada parte va cuánto cambió y la línea
que sola explica la mitad del cambio, si la hay.

### El examen

Antes de mostrarse, el resultado del año se cuadró contra la plata: lo que se movió en
caja y banco, menos los aportes de los dueños, tiene que ser el resultado menos lo que se
compró de más en mercadería, lo que falta cobrar y el IVA que se debe. **Se vuelve a hacer
antes de cambiar la cuenta.** La primera vez no cuadró, y de ahí salieron los dos errores
que corrige `20261218013000`.

## Lo que falta para creerle (`month_checks_internal`)

| Llave | Qué es | Dónde se arregla |
|---|---|---|
| `statement` | La cartola no cubre el mes | Conciliación |
| `bank` | Movimientos del banco que nadie explicó, con cuáles son. Lo apartado para después también es algo sin explicar. Dos cartolas que repiten días traen la misma fila: basta con que una esté resuelta | Conciliación |
| `cash` | Lo que faltó o sobró al contar la caja | Caja |
| `wages`, `rent` | Sin anotar | Sueldos, Gastos |
| `bill` | El IVA de ese mes y los pagos que vencían en él y no aparecen pagados | «Disponible», con ese pago listo |
| `owed` | Lo que se vendió ese mes y deben, con cada venta | La factura |

`look` hay que mirarlo; `wait` llega solo o todavía no vence, y va al final. **Comparar el
saldo del libro con el de la cartola a fin de mes no sirve como control**: un depósito o
un cheque caen días después y da diferencia en un mes que está bien.

## El cierre (`close_months_internal`, `month_closings`)

El mes se cierra solo cuando la cartola lo cubre y están sus sueldos y su arriendo, o a
los diez días con lo que haya. Corre cada mañana (`vinabike_close_months`).

**Cerrar no bloquea nada**: guarda las cifras de ese día. Lo que se anote después en ese
mes se ve en «Cambió después de cerrar», con qué fue y cuánto le hizo a lo que quedó.
«Dejar así» (`accept_month_v1`) las acepta y guarda quién.

## Dónde más aparece

- «Hoy», a quien manda: «Noviembre cerró», con lo que quedó y lo del anterior, hasta
  veinte días. «Ver» abre el mes y lo saca de la lista: mirarlo es todo lo que pide.
- El asistente usa la misma cuenta (`analyze_business_result`, `cut_business` con la
  medida `result`).

## Permisos

Sólo quien puede llevar la contabilidad (`can_manage_tenant_accounting`). `month_closings`
se lee con RLS y se escribe sólo por sus comandos.
