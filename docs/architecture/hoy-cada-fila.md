# «Hoy»: cada fila se resuelve ahí mismo

El dueño, 2026-12-29: «¿qué es lo que ejecutaría el botón de *ya transferí*? Las navegaciones
que esos botones producirían, los paneles a los cuales navegaría ahí mismo in-block… las opciones
que da, porque en este momento están muy vagas… la forma para seguir el flujo de forma limpia».

Qué sale en la lista, en qué orden y para quién es de la base
([hoy-stock-y-precios.md](hoy-stock-y-precios.md) «Hoy»). Este documento dice qué queda a la vista y
qué pasa al tocar una fila: su ficha, cómo se sigue a la próxima y qué deja hecho cada botón.

## Qué queda a la vista

`AgentTodayPlan` (`agent_today_plan.dart`) y `_shortList` (`agent_today_view.dart`). Lo usa quien
tenga «hoy» en `company_settings.new_screens` (`NewScreens`), y la app de prueba siempre; con el
interruptor apagado sigue la lista por partes (`_list`). Cuando ésta se quede, se borran la otra y su
prueba («la de siempre: …»).

Medido del 16 al 28 de diciembre de 2026: la lista traía unas veinte filas, en cuatro partes con su
cuenta, y de 237 cosas hechas 5 pasaron por uno de sus botones. Se leía y casi no se tocaba.

| Parte | Regla |
|---|---|
| Cinco | Las que la base marca (`top`); si son menos, las que siguen por lo que pesan. La primera en la tarjeta oscura, con un solo botón. Lo de antes de cerrar y lo que alguien le dejó a quien mira ocupan su lugar entre las cinco |
| «13 más · 1 viene hoy · 5 en el taller» | Todo lo demás en una línea que se abre ahí mismo, en un solo orden y sin partes con su cuenta. Dice cuántas y de qué: primero la gente (quien espera respuesta, quien viene hoy), después de lo que más hay. Nombra lo que cabe y no corta nada. Con una o dos de más no hay línea: se ven |
| El banco | Si ya hay cinco, va en la línea; si quedó lugar, a la vista. Se contesta en su propia parte |
| «10 hechas hoy · 8 automáticas» | Una línea al final. Abierta es una sola historia, lo último arriba, con la hora a la derecha y la seña de quién o qué lo hizo. Dice qué se hizo («Retiro de …», `agentTodayDoneText`): la base guarda sólo de quién era |

- **Lo que va a contestar la cartola va en su línea, también en la lista de siempre.** «3 esperan la
  cartola · $391.300», cerrada, debajo de lo hecho (`AgentToday.statement`; la regla está en
  [hoy-stock-y-precios.md](hoy-stock-y-precios.md), «Lo que la próxima cartola va a contestar»).
  Abierta trae cada pago con su monto, cuándo vencía y hasta qué día llega la última cartola, sin
  botones: tocar uno lleva a anotarlo a mano, como siempre. En su ficha no hay «Después» ni «Pasar a
  alguien»: ya espera. El que la cartola cubre y no trae vuelve arriba y dice «no está en la cartola
  al 13 ene», con «Ya se pagó» o, si es un sueldo, «Pagar».
- **Un botón sólo donde hay algo que hacer.** Lo que se mira (precios por aprobar, insumos, un pedido
  web) lleva una flecha en la misma línea: tocar la fila hace lo mismo (`AgentTodayButton.looks`).
- **Una parte que no se pudo leer va siempre a la vista**, aparte de las cinco: la lista está
  incompleta.
- **Una bici por revisar no sale dos veces.** Si su trabajo está en la lista, el diagnóstico rápido es
  un renglón de su ficha.
- **Un dato que no cabe se va entero** (`AgentTodayWhole`): un «lista d…» no dice nada, y en la ficha
  están todos. Con letra grande o con la barra al mínimo (320) el botón baja, en su misma columna,
  antes de que el texto quede de a una palabra por renglón.
- Al recorrer con «Siguiente», después de las cinco vienen las demás en el mismo orden.

### Lo recién resuelto se queda en su lugar

La fila se iba de golpe y «Deshacer» salía al pie de la pantalla, lejos de ella. Ahora queda donde
estaba, en verde, con en qué quedó y «Deshacer» donde estaba su botón (`AgentTodayReceipt`,
`_ReceiptRow`). Sirve igual para lo que se hizo en la lista, en su ficha o con «Dejar» al cerrar.

- Es una sola, la última: se va al resolver otra, al abrir una ficha o al minuto.
- **Mientras está, la fila del mismo trabajo no se dibuja.** Después de «Empezar», la base devuelve el
  mismo trabajo con «Terminar»: aparecía bajo el dedo, justo donde se acababa de tocar.
- Si no se pudo deshacer, lo dice ahí mismo y el botón sigue. Lo que no se pudo guardar no se da por
  hecho en ninguna de las dos partes (`AgentTodaySheet.takeBack`).

## La ficha

Tocar una fila, o la tarjeta de arriba, abre su ficha **dentro del mismo panel**. En el teléfono
ocupa la pantalla y «atrás» vuelve a la misma fila.

| Parte | Qué lleva |
|---|---|
| Encabezado | Volver, el nombre entero (hasta dos renglones) y las flechas para mirar las de al lado |
| Al medio | Lo que hay que saber para decidir, en tarjetas: plata, mensajes, lo que falta, por qué va ahí |
| Abajo, siempre a mano | **Un** botón grande, con su plata si la tiene («Cobrar $X»), y «⋯» con lo que se hace a veces |
| Resuelta | En qué quedó, con «Deshacer», qué falta y «Siguiente: …» |

### Un solo botón a la vista

El dueño, 2026-12-29: «potenciar el UI… no significa vomitar una infinidad de botones y capas y
bloques y chips… que esté a la vista lo que precisamente tiene que estar a la vista… pero que se
entienda dónde están las cosas». La primera ficha de transferir tenía siete cosas para apretar con
casi el mismo peso.

- Con relleno va **uno**: el que resuelve la fila. Lo demás son renglones, y la marca del final dice
  qué hacen (`AgentTodaySheetMark`): se abre ahí mismo, lleva a otra parte o se marca.
- Lo que casi siempre es igual viene puesto y se cambia tocándolo (`AgentTodaySheetFold`): «Salió ·
  Del banco», «Fecha · Hoy».
- Lo que se hace a veces va en «⋯», y se abre en el mismo pie. Medido ese día: de 41 toques en «Hoy»
  en dos semanas, 38 fueron para hacer algo, 2 «No corresponde» y 1 «Después».
- Lo que detiene la decisión no se guarda en un renglón cerrado: «No alcanza en el banco», «Su cuenta
  cambió».
- Lo que no se pudo hacer se dice sobre el botón que lo reintenta (`AgentTodaySheet.showProblem`). Un
  aviso al pie de la pantalla lo tapaba.

### Cómo se recorre

- **Una sola instancia para toda la app** (`AgentTodayController.sheet`, `AgentTodaySheet`). Abrir un
  chat o una página desmonta el panel; al volver se está en la misma ficha, con lo que se había
  elegido o escrito.
- **El recorrido se fija al abrir**, en el orden en que se veía la lista. La lista se relee sola y lo
  resuelto sale de ella: si el recorrido la siguiera, la de al lado cambiaría bajo el dedo. Lo que
  otra persona resolvió se salta.
- **«Volver» sale primero del paso y después de la ficha** (`AgentTodaySheet.back`, desde
  `RightToolbar._closePage` y el «atrás» del teléfono).
- **La lista queda montada debajo**: al volver está en el mismo lugar, con la fila marcada.
- **Con tres segundos a la vista**, los demás ven quién la tiene (`AgentTodayController.opened`).
  Pasarla de largo con las flechas no la toma. En la fila y arriba de la ficha dice «Ana la abrió hace
  2 min»: al transferir, es lo que evita que dos personas paguen lo mismo.
- **Por qué va ahí** se dice con palabras («detiene 2 trabajos», «ya pagó»,
  `agentTodayReasons`) y sólo si la fila no lo decía. El puntaje no se muestra.
- **Lo que nadie toca hace días dice cuántos lleva** («5 días sin movimiento», `doubt.what =
  'stale'`), en la fila y arriba de su ficha, con «No corresponde» ahí mismo. Abrirla ya cuenta como
  tocarla y la base deja de decirlo; la ficha lo mantiene mientras se mira. Hasta el 2026-12-30 lo
  preguntaba («¿Sigue pendiente?»): la pantalla dice estados, no le pregunta a la persona.
- Un trabajo sin empezar dice **hasta qué hora** se puede y llegar a tiempo («empezar antes de las
  15:30», `why[].by`), mientras todavía alcance.
- Sin contador «2 de 6»: con el avance del día y el número de lo urgente eran tres cuentas
  distintas en la misma pantalla.

### «Después», «Pasar a alguien» y «No corresponde»

Están en «⋯» y preguntan ahí mismo, con pocas opciones. «Volver» sale de la pregunta a «⋯» y de ahí a
la ficha:

- **«Después» dice para cuándo**: en 2 horas (si el taller no cierra antes), el próximo día o en una
  semana. Se lleva todo lo de ese trabajo.
- **«No corresponde» dice por qué**, con las razones de ese tipo de fila (`agentTodayDismissReasons`)
  u otra escrita. Queda en `agent_today_marks.note`: con eso la lista aprende qué no traer. Saca sólo
  esa cosa.
- **«Pasar a alguien»** va entre las dos, con repartir encendido (`today_handoff_mode`) y sólo en lo
  que se reparte: a quién, una nota y «Dejar a …» (`TodayHandoffOne`). Al volver, la ficha dice de
  quién es y con qué nota.

### Lo que vuelve solo (`20261231211000`, apagado con `today_return_mode`)

«Después» sabía sólo de fechas, y casi nada de lo que se deja espera una fecha: espera que alguien
conteste, que llegue la pieza, que aparezca en el banco. Con esto prendido, «Después» ofrece en la
ficha lo que esa fila puede esperar, lo más probable primero (`agent_today_ways_internal`), y al
final «Otro día». Bajo la fila no va: al tocar el círculo se elige a quién, y nada más.

| Qué espera | En qué filas | Cuándo vuelve | Tope |
|---|---|---|---|
| Cuando llegue la pieza | Un trabajo con un repuesto pedido o en camino | Llegó la caja, aunque falte ingresarla, o el repuesto ya está aquí o puesto | El día abierto después del último en que puede llegar; sin fecha, una semana |
| El sábado, si no ha venido | Retiros, bicis sin retirar y quien quedó de venir | Es un día: si vino, la fila ya no está | Ese día. Un viernes, el sábado es mañana: se le da hasta el próximo día abierto |
| Cuando conteste | El cliente, si el último mensaje es del taller; el proveedor de esa fila; y hasta dos proveedores con algo sin contestar hace menos de tres días | Escribió después de dejarla | Cliente: dos días. Proveedor: el próximo día abierto |
| Cuando aparezca en el banco | Una cuenta y lo que se le paga a un proveedor o por un flete | La cartola llegó a tres días después de dejarla y la fila sigue: no estaba | Unas tres semanas |
| Mañana, u otro día | Todas | Ese día | — |

- **Siempre hay un tope.** Pasado ese día vuelve igual y dice «todavía no contesta», «todavía no
  llega la cadena». Nada se pierde.
- **Se mira al leer la lista** (`agent_today_wait_over_internal`): no hay reloj nuevo ni se escribe
  nada cuando se cumple. La marca es la de siempre (`agent_today_marks`, `later`), con qué espera en
  `waits_for`. Una versión instalada la lee como un «después» hasta el tope.
- **Al volver dice qué pasó** («Contestó hace 5 min», «Llegó la cadena», «No ha venido») antes que sus
  otros datos, en la fila y en su ficha (`agentTodayReturnedText`).
- **Las que esperan van en una línea**, «Vuelven solas · 3», donde antes decía «3 para el próximo
  día». Abierta dice qué espera cada una y trae «Traer». Lo que se dejó con una versión anterior
  también está ahí, con su día.
- Los topes son lo medido en 90 días: tras el último mensaje del taller, 75 % de los clientes que
  contestan lo hacen en un día y 78 % en dos; los proveedores, 90 % en una hora.
- Dos piezas de un mismo trabajo se esperan juntas: vuelve con la última.
- Lo que falla al calcular qué puede esperar una fila no toca la lista: sale igual, sin opciones.

Código: `agent_today_return.dart` en `models/` (qué espera y con qué palabras) y en `widgets/`. En la
lista, la tarjeta y la ficha va sólo la línea que lo llama.

### Cuándo no se abre una ficha

Una ficha se abre sólo si muestra algo que ayuda a decidir y que la fila no dice. Si no lo hay, tocar
la fila hace lo de su botón: «Contar la caja» lleva a contarla (`agentTodayTapOpensSheet`).

- Vale sólo para un botón que **abre** algo (`AgentTodayAction.onlyOpens`). Lo que anota, manda o
  mueve se mira antes, aunque la ficha diga poco: tocar un flete no lo deja en gastos.
- **Al revés, «Enviar» en la lista abre la ficha** y no manda nada: un presupuesto que salió no
  vuelve, y antes de mandarlo se ve qué lleva.
- «Después», «Pasar a alguien» y «No corresponde» siguen a mano en cualquier fila: apretándola largo
  o con el botón derecho del mouse, y con «⋯» en la tarjeta de arriba.
- Con «Siguiente» sí se pasa por su ficha: ahí la fila ya no está a la vista, y la ficha la dice.

### En qué quedó un paso del trabajo

Correr un paso desde la ficha lo cuenta ella misma, con su «Deshacer» y «Siguiente: …»
(`JobStepTell` en `job_next_step_runner.dart`). El aviso al pie de la pantalla, el de la tabla, tapaba
justo ese botón. Lo que no se pudo queda dicho sobre el botón que lo reintenta.

### Darle su ficha a un tipo de fila

Sin una propia, un tipo muestra lo que la lista ya sabía de él (`_PlainSheet`): motivo, plata,
mensajes, lo que falta y la otra acción. Para darle la suya: un widget sobre `AgentTodaySheetFrame`,
con las piezas de `agent_today_sheet_parts.dart`, y su línea en `AgentTodaySheetView`. Lo que se va
llenando va en `sheet.keepDraft`, no en la pantalla. Se prueba en la barra real con
`test/support/agent_today_bar.dart`.

## Transferir a un proveedor

Casi todos se pagan antes de que exista su factura. Hasta el 2026-12-29 «Ya transferí» sólo escondía
la fila: no quedaba el pago, ni de qué cuenta salió, ni su comprobante, y mientras no se ingresaba la
caja el ERP contaba con una plata que ya se había ido. **La plata la mueve una persona en su banco**;
el ERP la anota.

1. **El monto**, con «Copiar» al lado en puras cifras, como lo recibe el banco, y con qué nombre está
   ahí (sale de las transferencias ya conciliadas). «Descontar $X a favor» va pegado a él: es lo único
   que lo cambia. No viene marcado: pagar menos de lo que pidió lo decide una persona. Si se descuenta
   después de copiar, dice «Copiaste $X».
2. **Lo que no calza**, en una línea que se abre: qué no viene y cuánto falta de cada cosa, qué subió y
   qué quedó debiendo de antes. Adentro, «Preguntar por lo que falta» deja escrito en su chat **un**
   mensaje con todo, sin mandarlo; lo que la persona ya tenía escrito ahí se conserva.
3. **Lo demás**, un renglón cada cosa: qué trae, el último pago, cuánto hay en el banco, los datos de
   su cuenta y su chat. A quien nunca se le ha transferido, su cuenta va arriba y abierta.
4. **«Ya transferí»** pide lo que falta, ya puesto en lo de siempre: del banco, hoy, por ese monto.
   «Anotar $X» lo deja hecho: «Pago anotado». No dice «transferido»: el ERP no movió nada.
5. **Queda** el comprobante por agregar (y ponerlo en su chat, sin enviar; si se descontó algo, el
   mensaje lo dice), la compra por ingresar y la cartola por llegar.

### El comprobante que ya salió por su chat (`20261231042000`)

En dos de cada tres pagos a proveedores con chat, el comprobante sale por WhatsApp ese día o el
siguiente. Hasta el 2026-12-29 **cualquier** imagen que saliera después de la cotización la daba por
pagada: la fila se iba y la transferencia quedaba sin anotar. Y menos de la mitad de lo que sale son
comprobantes; el resto son fotos de un repuesto y nuestras órdenes de compra.

- Ahora la imagen **se pregunta**: la fila pasa de «Transferir a …» a «Anotar transferencia a …»
  (`order_note`), y su ficha parte por la imagen. Tocarla la abre entera.
- «Anotar $X» la deja con el día en que salió la imagen y con ella como comprobante
  (`supplier_advances.proof_message_id`). El monto es lo que pidió: la imagen no se lee, se compara
  mirándola.
- **«No es el comprobante»** vuelve a «Transferir a …», que queda como la siguiente. Vale para las
  imágenes que ya habían salido: si sale otra, se pregunta de nuevo.
- Una sola regla dice cuál podría ser (`supplier_proof_internal`): la última que salió después de que
  pidió la plata, sin nuestra orden de compra ni una foto con una pregunta.
- «Pagada», arriba de su chat, sale sólo si quedó anotada. En «Disponible» no se cuenta por salir.

### Qué queda en la base (`20261231040000`)

Un anticipo (`supplier_advances`), como los de un trabajador: su asiento es Anticipos a Proveedores
contra el banco, la caja o el aporte del dueño, y sale **una vez**.

- **La compra lo usa sola** si es la de ese pedido, o la única del mismo proveedor que debe justo eso:
  un pago con el medio «Transferido antes» (Cuentas por Pagar contra Anticipos), que no vuelve a mover
  el banco. Con cualquier duda no elige: se ofrece «Usar» al pagar la compra. De donde alguien lo
  soltó no vuelve solo.
- **La cartola calza sola**: el asiento lleva el nombre y los apodos del proveedor
  (`bank_reconciliation_candidate_identity`).
- **«Llegó la caja»** mira primero lo anotado y no toma del banco la línea que es de un anticipo.
- **Lo descontado espera a esa compra** (`supplier_due_reserved_internal`): otra compra del mismo
  proveedor no se lo lleva. Si la factura ya venía con el descuento, vuelve a deberse.
- **«Disponible» y el presupuesto de compra** la restan el día en que salió. Los informes en efectivo
  también (`supplier_money_out`), y no otra vez al ingresar la compra.
- **Anotarla dos veces da la misma**: por el mismo toque, por otra persona o por el pedido en vez de la
  cotización. Si esa plata ya está como pago de una compra, se dice en cuál y no se anota; «Es otra
  transferencia» la anota igual.
- **«Deshacer»** es el reverso del asiento. No se puede si la cartola ya la mostró (existió) ni si una
  compra la usa: antes se suelta de la compra.

El interruptor es `company_settings.supplier_transfers_mode`. Apagado, o si el detalle no carga, «Ya
transferí» hace lo de antes: saca la fila, con «Deshacer». Sólo la anota quien lleva la contabilidad.

**Dónde más se ve:** arriba del chat del proveedor, «Transferido · falta la compra», con «Deshacer»;
en el formulario de pago de una compra, «Transferencias sin compra», con «Usar»; en el diario,
«Anticipo a proveedor»; en el detalle de gastos, el día en que salió.

### Trampas

- El total del pedido, lo pagado y lo que se descontó son tres números. La compra queda pagada con el
  pago **más** el saldo a favor: compararlos de a dos deja $1 colgando.
- Deshacer y conciliar a la vez dejaba un movimiento calzado con un asiento anulado: las dos cosas
  toman el mismo candado (`bank_lock_internal`).
- La fecha con que la compra usa el anticipo es la mayor entre la transferencia y la compra. Con la de
  la transferencia, la compra aparecía pagada antes de existir.
- «No es el comprobante» son las mismas palabras en la app (`agentTodayNotProof`) y en la base: por
  ellas se descarta la imagen. Sacar la fila por otra razón no dice que falte transferir.

## Un trabajo

Hasta el 2026-12-29 mostraba el monto en grande y nada más. Antes de «Enviar» no se veía qué se
mandaba, y quien repara tenía que abrir el trabajo para saber qué le tocaba.

Lo que va primero depende de a qué se viene (`AgentTodayJobView`):

| Se viene a | Filas | Qué se lee, en orden |
|---|---|---|
| Repararla | Por diagnosticar, por comenzar, por terminar, en pausa | Qué hacer y los repuestos; lo que pidió al dejarla. La plata, en una línea al final |
| Que diga que sí | Presupuesto por enviar, sin respuesta, cotización abierta | Qué lleva, con sus precios y su total; lo que pide el diagnóstico y no está; lo que pidió; lo último que escribió |
| Entregarla | Retira su bici, sin retirar | Qué se le hizo, con sus precios; lo que quedó sin hacer |

Arriba de todas, la bici con su foto (se toca y se ve grande), cuándo hay que tenerla y desde cuándo
está. Una sola vez: «llegó ayer · su bici está aquí desde ayer» era lo mismo dos veces.

- **Una línea dice dónde va y la indicación que alguien le escribió** («Ambos frenos», «+ Instalación
  de corona»). Es la instrucción para quien repara, y sólo se veía en el formulario. Lo que se contestó
  al configurar el servicio va en el mismo campo, antes de la indicación (`jobLineNote`): se abre
  tocando la línea.
- **Sin una sola línea, el encargo es el trabajo**: va en grande, y no se repite como «el diagnóstico
  pide».
- **Lo escrito en mayúsculas se baja** (`jobPlainText`): cuatro de cada diez encargos vienen así.
- **«Sin stock»** es la regla del formulario (`jobLineStockLabel`); lo que sí hay no se dice.
- El último mensaje sale si es de esta visita (hasta tres días antes de que llegara la bici).
- **Se lee al abrirla, no con la lista** (`JobGlanceService`): las mismas tablas del formulario, sin
  nada nuevo en la base. La primera trae también las demás del recorrido en la misma consulta, así que
  pasar a la siguiente no espera. Medido ese día: 3 ms en la base por diez trabajos.

## Pedir a un proveedor

La fila decía «Ver pedido» y llevaba a su carro en «Compras». Ahora se decide en la ficha, con el mismo
carro (`StockNeedsController`): lo que se cambia ahí queda cambiado allá y para el resto del equipo.

1. **Cuánto es y si cabe** en lo que queda del mes para comprar (`PurchaseBudget`). Si no cabe, dice
   por cuánto se pasa.
2. **Cada cosa**, con la cantidad que conviene ya puesta y por qué va («No queda · salen 9 al mes»):
   primero lo que espera un trabajo, después lo agotado. Se toca para cambiar la cantidad o sacarla.
3. **«Para sumar»**, cerrado y con su cuenta: lo que todavía alcanza y lo agotado que ese proveedor
   también vende. El flete se paga igual.
4. **Lo que nos debe** va escrito en el pedido, no hay que acordarse.
5. **«Escribirle el pedido»** lo deja en su chat, sin mandarlo. Si ya había otra cosa escrita ahí, no la
   pisa. Al salir el mensaje, la ficha queda en «Pedido a …». Sin chat, el botón abre su carro.
6. «Ya lo pedí», en «⋯», es para lo que se pidió por otro lado; con «Deshacer».

## Cada tipo de fila

Qué hacía el botón, qué faltaba para decidir y cómo queda. De lo pendiente, por uso y por plata va
primero responder un chat, los sueldos y las cuentas por pagar.

| Fila | El botón antes | Qué faltaba | Cómo queda | Estado |
|---|---|---|---|---|
| Transferir a un proveedor | «Ya transferí» la escondía | Qué nos debe, qué trae, a nombre de quién | La ficha de arriba | hecho |
| Comprobante mandado por el chat, sin anotar | No había fila: se daba por pagada | Si de verdad era el comprobante | La imagen, y «Anotar» o «No es el comprobante» | hecho |
| Sueldos de la semana | «Pagar» abre Nóminas | Cuánto a cada uno y sus adelantos | Cada monto para copiar y «Ya pagué» | hecho |
| IVA, contador, arriendo | «Ver» abre Disponible | De dónde sale la cifra | Cuánto, cuándo y «Ya se pagó» | hecho |
| Venció y no aparece pagado | «Ya se pagó» abre Disponible | Quién lo pagó | De dónde salió y cuándo | hecho |
| Preguntas del banco | Se contestan en su tarjeta | — | Igual, y siguen con «Siguiente» | pendiente |
| Transferencia de un cliente por confirmar (2026-12-30) | No había fila: se veía sólo en Correo | De qué venta es | Quién, cuánto y con qué venta calza; tocarla abre su página, donde se confirma o se elige otra | hecho |
| Pedir a un proveedor | «Ver pedido» abre su carro | Cuánto queda para comprar | Cantidades, lo que queda del mes y el pedido escrito | hecho |
| Responder un chat | «Responder» abre el chat | Qué preguntó y qué hay de eso | Los mensajes, el stock y una respuesta que se cambia y se manda | hecho |
| Presupuesto por enviar | «Enviar» lo mandaba al tiro | Qué lleva | Las líneas con su precio, lo que pidió y lo último que escribió | hecho |
| Contar la caja, contar la bodega | «Contar» abre su página | — | Tocar la fila lleva a contar | hecho |
| La semana y el mes que cerró | Una se abría ahí; el otro, su página | — | Las dos se leen en la ficha | pendiente |
| Presupuesto por armar o completar | Abre el trabajo | Qué pide el diagnóstico | Lo arma Claude si se le pasa ([repartir-y-traspaso.md](repartir-y-traspaso.md), «Claude, uno más») y se aprueba ahí; completarlo a mano, en el trabajo | en parte |
| Acordado en el chat | Abre el trabajo | — | Las líneas se agregan ahí, con en cuánto queda | pendiente |
| Retira su bici | «Cobrar» o «Entregar» | Qué se le hizo | Lo hecho, cuánto debe, y cobrar o entregar | hecho |
| Pagó y no está entregada | — | Si se la llevó | «Se la llevó», o «Sigue aquí» | hecho |
| Sin retirar, sin respuesta, cotización abierta | «Escribirle» abre el chat | Cuándo se le escribió | Un mensaje listo para cada caso | pendiente |
| Transferencia web, pedido web, precio pedido | Abren su página | Si la plata llegó, dónde está, cuánto cuesta | «Llegó», «Listo para retirar», «Confirmar», ahí mismo | pendiente |
| Repuesto por pedir o sin anotar | Abre una ventana | A quién y a cuánto | El repuesto, el proveedor y «Pedirlo» | pendiente |
| Repuesto que el taller dijo que ya pidió | Se veía como por pedir | Qué se le dijo al cliente | El mensaje en la misma fila, y «Ya se pidió» o «Todavía no se pide» | hecho, apagado |
| Tarea, tareas antiguas | «Listo»; la otra abre Tareas | El detalle | El detalle, «Listo» o pasarla | pendiente |
| Flete sin anotar | «Anotar» lo deja en gastos | La factura | La factura a la vista | pendiente |
| Caja en el local, en camino | Abren «Llegó la caja» | Quién espera algo de ahí | Lo pedido contra lo que viene | pendiente |
| Se acaban, mirar insumos | Se miran o se marcan | Qué viene | Cada una se suma a su carro | pendiente |
| Precios por aprobar | Abre la página | Por qué ese precio | Uno por uno, con «Aprobar» | pendiente |
| En el taller, por diagnosticar, en pausa | Corre el paso | Qué hay que hacer | Lo pedido, los repuestos y el paso | hecho |
| El mensaje no llegó | «Llamar» o «Escribirle» | Por qué | El motivo y el otro camino | pendiente |
| Viene alguien, programa atrasado | Se resuelven ahí | — | Igual | — |
| Falta en el manual (2026-12-31) | «Manual del taller · 3 por contestar» | Cuál es, y a quién preguntarle | «El manual», abajo | hecho |

## El manual

Lo que sólo sabe una persona, de a una y hasta tres al día por persona. Es la última línea, cerrada: el
nombre corto de lo que falta y, debajo, «Falta en el manual». Abierta tiene un botón principal, siempre
en el mismo lugar: «Hablar» con el campo vacío, «Listo» mientras se graba, «Reintentar» si no se pudo
escribir y «Guardar» con algo escrito. «Otra» la deja para otro día. A medias dice «Sin guardar», y es la
que se muestra aunque ya toque otra. Le sale a quien trabaja en el local, con o sin la entrada puesta. El
contrato está en [hoy-stock-y-precios.md](hoy-stock-y-precios.md), «El manual del taller».

## Las fotos para la tienda

Encima del manual, otra línea que no es una fila: «Sacar 3 fotos para la tienda» y, debajo, cuántos
productos con stock no tienen. No se abre ahí: lleva a `/inventory/photos`, porque hace falta la cámara. No
pesa, no se reparte ni queda en «Hecho hoy». Baja sola a medida que se sacan, y con las del día hechas se
va. Apagada sin `store_photos_daily`. El contrato está en
[fotos-de-la-tienda.md](fotos-de-la-tienda.md).

## Pruebas

`supabase/tests/a_transfer_is_noted_when_it_is_made.sql`, `a_photo_is_not_a_payment.sql`,
`a_payment_is_noted_from_today.sql`, `a_chat_is_answered_from_today.sql` y `what_the_bank_has_left.sql`;
`test/widget/agent_today_short_list_test.dart` (qué queda a la vista y lo recién resuelto),
`agent_today_statement_list_test.dart` (lo que espera la cartola), `agent_today_sheet_test.dart`,
`agent_today_job_test.dart`, `agent_today_buy_test.dart`, `agent_today_transfer_test.dart`,
`agent_today_transfer_proof_test.dart` y `supplier_advances_test.dart`;
`test/unit/agent_today_plan_test.dart`, `agent_today_copy_test.dart`, `agent_today_statement_test.dart`,
`job_glance_test.dart` y `supplier_transfer_copy_test.dart`; las líneas del final,
`test/widget/today_asks_for_store_photos_test.dart`.
