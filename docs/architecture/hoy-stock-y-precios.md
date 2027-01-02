# Hoy, stock y precios

La lista del día, el cierre, lo que no puede faltar, la bodega, la caja que llega y los precios de los servicios.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

Un «en sombra», «apagado» o «en el espejo» del texto es de la fecha de esa sección. Lo que
está encendido hoy se lee en la base (`app.*`, ajustes del taller), no aquí.

## «Hoy»: lo que toca hacer, en orden y con su botón (2026-12-16)

El dueño: «una sección activa, que no que se le tenga que estar preguntando…
que pueda ir al ritmo diario del día a día con lo que hay que hacer… con las
acciones listas para simplemente aprobarlas… gastando la menor cantidad de
tokens posible». Migración `20261216150000`; pgTAP
`supabase/tests/agent_today.sql`.

**La lista se calcula al leerla, con reglas.** `agent_today_v1()` no llama a
ningún modelo. Lo que aporta Claude es lo que ya leyó en los chats.

**Cuándo se lee (R-152, 2026-12-20; dos velocidades desde el 2026-12-29).** El
número y la lista comparten `AgentTodayController`. Las acciones locales de
taller, caja, bodega, manual y banco se agrupan durante 900 ms. Los avisos de
otros equipos van a dos velocidades (`AgentTodaySignal`):

- **`soon`, lo que saca o pone una fila** (`_soonTables`: un trabajo, un pago, una
  tarea, un repuesto, lo que Claude leyó, un mensaje nuevo o uno que no
  llegó): desfase de 0 a 2 s y cinco segundos entre lecturas con la lista a la
  vista, treinta con sólo el número. Más de veinte en cinco minutos es una carga
  masiva y se lee cada medio minuto.
- **`mark`, alguien abrió una fila o decidió algo de ella** (`agent_today_marks`): no
  se lee la lista. `agent_today_marks_v1` contesta en 4 ms quién tiene cada fila y si
  hubo una decisión desde la última lectura; sólo entonces se relee
  (`20261231010000`). La lista entera cuesta 0,7 s de la base, y la ficha que pasa de
  una cosa a la siguiente abre diez en dos minutos.
- **`regular`, lo demás** (catálogo, facturas, clientes): desfase de 0 a 10 s y un
  minuto entre lecturas con lista, cinco con sólo el número.

El primer aviso de cada clase fija su plazo y los siguientes no lo mueven. Que un
WhatsApp quede «enviado», «entregado» o «leído» no relee: eran la mitad de los
avisos del chat. Una tabla que cambia la lista y no avisa deja al otro equipo
mostrando lo que ya se hizo: ocho estaban así (`20261231004000`), y
`table_changes_broadcast_contract_test.dart` revisa que toda la que se escucha avise.
Cualquier lectura absorbe los avisos que ya llegaron. `nextAgentTodayRead` calcula el
próximo cambio conocido, incluida la medianoche de Chile. Los minutos en
pantalla se actualizan localmente. Para cambios sin aviso ni fecha visible
queda una lectura de respaldo cada 15 minutos de uso. Tras cinco minutos sin
actividad o en segundo plano se guarda el aviso para la vuelta.

- **Las fuentes van separadas** en `agent_today_list_internal`, entre ellas
  trabajos, bicicletas, pedidos, tareas, existencias y banco.
  Si una falla, las demás salen y la lista trae
  una fila `source_down` que la nombra; ese día nada suyo se da por hecho.
- **Un trabajo sale una sola vez**, con lo que le toca ahora. Su paso es el de
  `mechanic_job_next_steps_v1`: la misma regla de la tabla y del formulario. Si
  el chat va más adelante, la fila trae `said` (qué paso, quién lo dijo, cuándo y
  con qué palabras) y manda ese paso (`20261217040000`). Si el cliente escribió
  después de esa lectura, viene en `said.after` y la fila dice «Por confirmar»
  en vez de darlo por hecho (`20261231127000`).
- **Ningún trabajo con alguien que viene hoy queda afuera**, esté en la etapa que
  esté, y lo que Claude leyó aparte de su trabajo va en su propia fila. Hasta el
  2026-12-16 quien avisaba que no seguía y pasaba ese día no salía en ninguna
  parte.
- **Una visita que ya pasó deja de mandar** (`20261217080000`): una hora después de
  la que dijo, el trabajo vuelve a su lugar y la fila dice «quedó de venir». Si su
  trabajo se cerró después de que lo dijo, se da por cumplida, también cuando se
  llevó la bici sin arreglar. «Voy en camino» se lee «antes de las 19:00»: la hora
  en que lo escribió no la dijo la persona.
- **Una tarea de un trabajo va justo antes que él**, y la fila del trabajo la trae
  en `tasks`: son pasos de lo mismo. Nunca baja una que apura más: en su grupo, el
  que sube es el trabajo (`20261217170000`). Lo demás que Claude leyó de ese trabajo
  va igual, en `asks`; un reclamo no se esconde dentro de una fila de más abajo
  (`20261217060000`).
- **Un presupuesto que salió sin algo que pide el diagnóstico vuelve a la lista**
  (`job_quote` con `data.missing.sent`) por cuatro días, para completarlo. Un
  trabajo en curso o por enviar lo dice en su misma fila.
- **El presupuesto que le pareció caro a su dueño va con lo urgente**, antes que
  «Responder»: ajustarlo es contestarle. `ask.leaves` y `ask.total_after` dicen qué
  quedaría para después y en cuánto, y a esa fila no se le suma lo que pide el
  diagnóstico (`20261217200000`).
- **Cada lectura trae los mensajes que la sostienen** (`chat_review_evidence_internal`):
  el citado y los últimos, hasta tres, en orden, con quién los escribió y cuándo.
  La cita sola la escribe un modelo, y ese día otra herramienta le había puesto
  a un cliente palabras que no dijo.
- **En cuánto queda un trabajo** (`total_after`) sale sólo si su total es la suma
  de sus líneas; con un descuento o un precio a mano no se dice una cifra que
  después no calza.
- **«No corresponde» sobre algo leído en un chat** lo descarta también en «Claude
  en los chats»; «Deshacer» lo devuelve en las dos.
- **El orden de siempre** es por partes del día: `first` (no espera), `pickup` (retiros,
  por la hora en que dijeron que vienen), `workshop`, `calm` y `coming`, con un número
  fijo por tipo. Quien ya la ve por peso tiene el de «Qué pesa», más abajo.
  `agent_today_rhythm_internal` mide en 120 días hasta qué hora casi no llega
  nadie y a qué hora se retira más, separando el sábado.
- **Una pregunta sin respuesta** (`agent_today_chats_internal`) se mira en
  todos los canales. Un aviso automático no contesta; un «gracias» no es
  pregunta; lo que Claude contestó solo sí cuenta, salvo que le falte una parte
  para el equipo (`owes`, `20261223280000`) o que haya
  prometido que el equipo respondería. En el chat de «Mi cuenta» sólo el primer
  mensaje lleva escrito de quién es (la seguridad de la tabla no deja que quien
  escribe lo diga): se sabe por quién lo escribió, y el cliente es el dueño de la
  cuenta (`20261231006000`). Hasta el 2026-12-29 «Hoy» no lo hacía: una pregunta
  contestada a los seis minutos siguió dos días a la vista y la siguiente no salió.
- **«Transferir» exige prueba en el chat:** el proveedor pidió ese total exacto
  y después no salió ningún comprobante. La primera versión, que sólo miraba si
  el pedido figuraba sin pagar, habría pedido transferir uno ya pagado. Lo ve
  quien dice `company_settings.agent_today_owner`; sin elegir, todo el equipo.
- **El pedido se presenta solo cuando le toca a su proveedor** (`stock_buy`,
  `20261229170000`): una fila por proveedor, con el mismo total de su carro, y no una con
  los seis juntos. Las reglas están en «A quién le toca pedido», más abajo. Dice lo que se
  paga (`payable`): IVA sólo a quien lo cobra aparte. `net` queda para las versiones
  instaladas antes. Si deja de tocar sin que nadie lo pidiera, queda como `moved` y no como
  hecho (`stock_order_placed_internal`).
- **Los pagos** (`agent_today_bills_internal`, `20261218010000`) son para quien
  manda: lo que vence en cinco días y lo que venció sin que aparezca pagado. Una
  fila abierta no se da por hecha: sale cuando el pago aparece en el libro o
  alguien dice de dónde salió (`docs/architecture/cash-ahead-contract.md`).
- **Lo que la próxima cartola va a contestar no se pregunta** (`20261231020000`). El dueño,
  2026-12-29: «va acumulando muchas cosas que hay que saldarlas manualmente día a día, pero yo no
  tengo tiempo para hacer eso». Un sueldo, el IVA, el arriendo o lo anotado se paga por
  transferencia y el ERP recién lo ve cuando llega la cartola. `bill_statement_says_internal`
  decide:

  | Cuándo | Qué pasa |
  |---|---|
  | Hasta tres días después de vencer | Se recuerda, como siempre |
  | Después, si la última cartola no lo cubre | Espera: sale de `items` y del número, y va en `waiting` {`n`, `total`, `through`, `items`}. Se puede contestar a mano |
  | La cartola lo cubre y no está | Vuelve a «No espera» como `bill_due`, con `bill.missing` (hasta qué día se miró): ya no es una duda, falta pagarlo |
  | Más de 35 días sin cartola | Se pregunta todo igual: un correo que dejó de llegar no esconde un sueldo |

  Hasta dónde se mira sale de lo que pasó, no de una regla general. Un sueldo y lo mensual salen a
  lo más cinco días después de vencer: si no están, algo falló y se dice hasta que alguien
  conteste. El IVA y lo que alguien anotó se pagan juntos y más tarde: se miran doce días y se
  preguntan tres por cada cartola que llega. Una semana de sueldos que nadie guardó se sigue
  preguntando, porque la cartola no tiene con qué calzarla. Lo que se va a esperar queda como
  `moved`, no como hecho. «Disponible» resta esa misma plata mientras espera
  (`cash-ahead-contract.md`, «Lo que falta que aparezca»); los plazos son de las dos y están en
  `bill_statement_covers_internal`. Interruptor: `company_settings.agent_today_statement_mode`.
  Prueba: `supabase/tests/what_the_statement_will_answer_waits.sql`.
- **El mes que cerró** (`agent_today_month_internal`, `20261218013000`) también es
  para quien manda: cuánto quedó y cuánto el anterior, hasta veinte días. Abrirlo lo
  saca de la lista (`docs/architecture/month-review-contract.md`).

**Qué pesa (2026-12-29, `20261231000000` y `20261231002000`).** El dueño: «qué tan
gravitante es realmente todo lo que dice que hay por hacer. De qué forma prioriza o
pondera las cosas». El orden por tipo casi no le ganaba al azar.

- **Puntos por razón, sin modelo** (`agent_today_points_internal`). Primero, un compromiso
  que se queda sin tiempo: su hora menos lo que falta de trabajo. Después, quién espera y
  desde cuándo, si se le prometió, si ya pagó, si es un reclamo, cuántos trabajos detiene y
  si vence. La plata sólo desempata, hasta cuatro puntos (`20261231008000`): una cuenta
  grande que mañana cuesta lo mismo no va arriba, y con doce acertaba igual. Las razones
  (`weight.why`, hasta tres) salen de los mismos puntos; el número ordena y no se muestra.
  Se probó también ordenar por la plata que se arriesga al esperar un día (acertaba parecido
  y dejaba más abajo a quien esperaba respuesta) y reservarle un lugar a la pregunta que más
  espera (no subía ninguna que valiera la pena: eran vencidas o de cinco días).
- **Qué pide un mensaje** (`agent_today_asks_internal`): «impeque», «voy en camino» y el
  saludo automático del WhatsApp de una empresa no son una persona esperando, y desde
  `20261231006000` la misma regla decide si el mensaje sale en la lista. «Estará lista la
  bici», sin signo, pregunta. «Aprobado» no, pero hay que hacer algo: queda a la vista si
  Claude no lo alcanzó a leer. Donde Claude no lee el chat (la web, Instagram, Messenger),
  «nos vemos en un rato» tampoco queda esperando.
- **Qué preguntó y desde cuándo** (`agent_today_asked_internal`, `20261231012000`). De todo lo
  que escribió desde que le contestó una persona manda la pregunta más clara: una foto o un
  «voy» de después no la tapan, y volver a preguntar no hace que recién empiece a esperar. Una
  marca vale igual hasta el último mensaje. Con el último mandando, la fila de una de cada ocho
  preguntas mostraba otra cosa, y las de verdad estaban entre las cinco el 72 % del tiempo en
  vez del 81 %. Un examen anterior no lo vio porque leía el primer mensaje del tramo.
- **Que Claude lea el chat no le quita la espera** (`20261231024000`). Una fila con una lectura
  (`said`) pesaba 38 fijos: el 2026-12-29 una pregunta bajó del segundo lugar al sexto a los doce
  minutos, porque Claude leyó el chat y propuso otra cosa del mismo trabajo. Ahora pesa por lo
  que es, y la lectura vale sólo si pesa más. La fila que es la lectura misma («ya está lista» en
  el chat y falta en la tabla) sigue pesando por ella.
- **Y que lo lea no lo contesta** (`20261231460000`). Esa lectura busca acuerdos que falte anotar;
  si no propone nada, no dice que nadie espere. El 2026-12-30 un «hola, cuéntame» se fue de la lista
  como hecho a los 22 minutos y la persona esperó 87. Una pregunta sale sólo cuando alguien contesta,
  cierra el chat, la marca o entrega la bici, aunque después llegue una foto. Un «ok», un «voy para
  allá» o una foto suelta sí se cierran con la lectura. «Cuéntame» y «dime» cuentan como pregunta.
- **Un «ok dale» a un precio que escribió el taller** no sale hasta que Claude lo lee, unos trece
  minutos después. Pasó cuatro veces en 60 días y en tres el taller contestó al minuto: no se
  agregó otra regla (2026-12-29).
- **«¿Están abiertos hoy?» de ayer ya no sirve contestarla** (`agent_today_asks_past_internal`),
  y sólo ésa: vence con el día por el que pregunta («¿abren el sábado?», el domingo). Las
  palabras «hoy» y «a qué hora» solas no la vencen: así se hundía «¿a qué hora voy por la bici?».
- **La hora de quien viene.** «Paso mañana» se guarda con la jornada entera: sin hora dicha se le
  espera desde dos horas después de abrir, que es antes que todos los que lo han dicho. Un plazo
  por día se guarda a las 00:00 y vale hasta que cierra. `weight.why[].by` es hasta cuándo se
  puede empezar: la hora menos lo que demora un trabajo de ese precio (una, dos o tres horas; es
  una estimación con pocos trabajos hechos de una vez). `at` va sólo si dijo una hora.
- **Una cotización que entra sin bici** (`job.without_bike`) no tiene fecha de recepción: espera
  desde que se anotó. Sale pasada la primera hora y pesa como cualquiera que espera un precio. Hasta
  el 2026-12-29 no salía nunca.
- **Lo que nadie toca.** Del cuarto día a la vista en adelante casi nada se hace. Lo que
  nadie espera baja desde el tercero (`agent_today_shown_internal` cuenta días abiertos; lo
  que cada semana estrena llave se cuenta por tipo), y una consulta de paso, a los tres
  días. Lo que se le prometió a alguien, o preguntó quien tiene su bici aquí, no baja nunca.
  Tampoco una obligación: si puede estar hecha, lo pregunta (`doubt`): una bici pagada hace
  más de una hora que sigue en «Terminado», o un pago vencido hace días que nadie anotó.
- **Lo viejo no se hunde callado** (`doubt.what = 'stale'`, `20261231012000`). A veces envejece
  porque quien la ve no puede resolverla. Si hay alguien esperando o plata de por medio, al cuarto
  día se pregunta si sigue pendiente: de a una por día y por turno, la primera semana al taller y
  después a quien manda. Entra a las cinco sólo si no hay cinco cosas más urgentes. No le quita
  puntería a la lista (37 % contra 37 %). Tocarla parte la cuenta de nuevo.
- **La lista:** `first` lleva lo que pasa de treinta puntos, y las cinco primeras van con
  `top`. Los retiros son agenda, por hora. Dos cotizaciones de la misma persona, o dos
  semanas de sueldo, son una fila con las demás en `same`; dos bicis de la misma persona no
  se juntan. Lo que se acababa no sale: lo dice el pedido de su proveedor. Lo demás queda
  detrás de «Ver más».
- **Lo que nadie hace sale o descansa** (`agent_today_put_away_internal`, `20261231016000`;
  interruptor propio, `agent_today_quiet_mode = on`). Siete filas de «Con calma» salían todos los
  días y casi nunca se hicieron. Las tareas antiguas, el mes que cerró y lo que se acaba no salen:
  tienen su pantalla (Tareas, Resultado del mes, Compras). La caja sale al cerrar, y antes sólo si
  el último conteo dejó mil pesos o más sin explicar. Mirar el estante y aprobar precios salen tres
  días y descansan siete mientras nadie las toque; abrirlas o hacerlas parte la cuenta de nuevo. La
  semana sale el primer día que se abre: es la única de las siete que no está en otra pantalla, así
  que otro día el asistente la contesta aparte (`assistant_list_today_v1`). Lo que alguien le dejó a
  otra persona no se esconde. La fila existe igual: el cierre del día y el registro la usan.
- **A cada quien.** Casi siempre hay una sola persona en el taller, y entonces todo es
  suyo, sea cual sea su cargo. Con dos oficios marcados a la vez, primero lo del de cada
  una. Quien manda ve primero lo que sólo decide él; si nunca marca su entrada y otros sí,
  lo que se hace con las manos le pesa la mitad. Lo que alguien le dejó a otra persona le
  sube poco: dejársela no la hace urgente, y ya sale en «Para ti». Y mientras esa persona está
  en el local no ocupa las cinco de los demás; si se fue, vuelve a ser de todos.
- **Estar agotado no sube una compra** (dueño, 2026-12-29: «no necesariamente todo lo que se
  acabó es prioritario de comprar»). Qué comprar primero está en «A quién le toca pedido».
- **`doing`** (`20261231004000`): quién abrió la fila o usó su botón en los últimos quince
  minutos, sólo para los demás. No la reserva ni cambia su lugar. En la app se pregunta con
  `AgentTodayController.doingOf`, que sabe lo último sin releer la lista. El nombre es de quien
  está (`agent_today_person_internal`, que pregunta la regla de todo el ERP,
  `shop_person_at_internal`): el computador del taller queda con la cuenta de una persona
  aunque esté otra.
- **El interruptor** es `company_settings.agent_today_weight_mode`: `off`, `shadow` (sin
  ajuste; guarda y no cambia la lista), `owner` (la ve por peso sólo quien manda) u `on`.
  Con las dos últimas la respuesta trae `by_weight` y la app no le pone reglas encima. El
  asistente contesta en el mismo orden (`agent_today_arranged_internal`).
- **El examen.** Cada media hora queda, por persona, qué lugar tuvo cada cosa y cuál le daba
  su peso (`agent_today_photos`). `agent_today_exam_internal(taller, desde, hasta)` dice con
  cada orden cuántas de las cinco primeras se hicieron ese día y cuántas esperas de más de
  cuatro horas estaban arriba. Lo primero solo engaña: lo que sale arriba se hace más por
  estar arriba.

**Cuatro tablas**, sin acceso directo desde la app y fuera del respaldo:

| Tabla | Guarda |
|---|---|
| `customer_visits` | Cuándo dijo un cliente que viene, a qué (`pickup`, `dropoff`, `other`) y con qué palabras. Lo anota Claude en la misma lectura del chat (`visitas` en `_shared/chat_review.ts`, `save_chat_review_visits`); la lectura más nueva reemplaza a la anterior |
| `agent_today_items` | Lo que se mostró cada día y en qué terminó: `done`, `moved` (dejó de tocar sin que se hiciera) o `dismissed` |
| `agent_today_marks` | Lo que una persona hizo con cada cosa (`agent_today_mark_v1`): la abrió, usó su botón, la dejó para después, dijo que no corresponde o se arrepintió |
| `agent_today_photos` | El lugar de cada cosa con los dos órdenes, cada media hora y por persona. Se borran a los cuatro meses |

Nada de esto cambia un trabajo, una factura ni el stock: cada botón corre el
comando de siempre. Con lo mostrado y lo marcado se mide si la lista sirve: cuántas
propuestas se aceptan sin cambios, cuánto se demora cada cosa y cuánto cuesta.

**El asistente lee la misma lista** (`assistant_list_today_v2` conserva la agenda de v1,
`20261216220000`): `agent_today_rows_internal` es la lectura común y
`agent_today_line_internal` la escribe en renglones cortos —qué hacer, con quién
y lo que apura—, unas veinte líneas en vez de toda la pantalla. Cuándo viene un
cliente sale de la ventana que anotó la lectura del chat, no de sus palabras: un
«mañana» dicho ayer ya es hoy (`20261216230000`). Con lo mismo se contestan lo
que falta pedir (`assistant_list_stock_needs_v1`) y las ventas con sus puntos
para el gráfico (`assistant_analyze_sales_period_v3`). Reemplazaron a
`list_attention_items` y `find_inventory_risks`, que tenían regla propia.

**Pendientes del taller** (`20261219064000`). El resumen, los libros, «Hoy», la
búsqueda y el detalle de trabajos llevan aparte `workshopBoard`. Una lectura de
`workshop_board_v1()` por consulta agrupa los activos por primer paso y por cada
condición pendiente, con recuentos completos y folios acotados. Un mismo folio
puede necesitar diagnóstico y presupuesto. Se distinguen los presupuestos que
faltan por armar, enviar o reenviar de aquellos que esperan al cliente. Los filtros
de la página, el mes y la postergación de la agenda se aplican sólo a sus filas.

**Recepción en «Hoy»** (`20261219057000`). La tabla `workshop_board_v1()` y
`agent_today_work_internal` leen el primer paso de `mechanic_job_step_plans_internal`.
`workshop_step_label_internal` comparte el nombre del paso con la frase que
recibe el asistente. La tarjeta se elige por el paso, respetando las prioridades
del chat y las visitas. La llave de la fila se conserva para que siga vigente
una postergación. Un envío antiguo sólo indica falta de respuesta en recepción
si todavía se espera la aprobación. El recuento por condición se hace sobre la
tabla completa, incluidas las prioridades postergadas. Se prueba en
`supabase/tests/today_follows_the_workshop_board.sql`. En la app, `agentTodayLine` lee
`job.step` para la tarjeta y la fila. El primer paso prevalece sobre el estado.
La antigüedad de la recepción se muestra como llegada. Registrar una aprobación
vuelve a consultar el plan con `runJobStepByCode` y requiere elegir el canal.

**Sin nada por revisar, se presupuesta** (`20261223270000`). La única excepción a lo
anterior: si el paso es el diagnóstico, hay algo que cobrar y nada que mirar —el pedido no
dice «revisar» y al Diagnóstico rápido no le quedan preguntas—, «Hoy» pide el presupuesto
(`job_is_ready_to_quote_internal`), y a la hora de recibida lo sube a «Primero». La tabla y
su «Sigue» no cambian: ahí el diagnóstico sigue primero, y el plan ofrece además
`prepare_quote`, que es lo que deja abrir el botón de «Hoy». Un botón cuyo paso no está en
el plan contesta «ya cambió». La lista no se recarga con la app oculta (`_inBackground`):
después de un hot restart, el panel queda en el logo hasta que alguien la mira.

**Alcance de los saldos de venta** (2026-12-19). La vista sin filtros de Facturas
suma los saldos guardados positivos de ventas y enviadas sin confirmar. El asistente
lee ese total en `invoiceListBalance` y su parte enviada en `sentBalance` (058000).
`receivablesTotal` reconstruye el saldo de ventas asentadas con pagos, notas de
crédito y devoluciones. El resumen, gráfico y comparación de ventas del período
usan `sales_invoice_state_internal` (059000). Una enviada aún no es una venta.

`assistant_shop_clock_v1` le dice además qué día y hora es en el taller y cuándo
abre, con su calendario (`workshop_open_periods_internal`).

**La semana que terminó** (`20261217010000`, pgTAP
`supabase/tests/week_review.sql`): una fila por semana en `week_reviews` —lo
cobrado, los trabajos que entraron y se entregaron, la web y el Instagram— y,
el primer día que se abre cada semana, una en «Hoy» para quien manda.

- **Lo normal** es la semana del medio de las ocho anteriores, con cuatro como
  mínimo. Lo que depende de tener abierto se compara por hora abierta
  (`workshop_open_hours_internal`): si no, una semana con feriado parece peor
  de lo que fue.
- **Lo que no se medía va nulo, no cero.** La web cuenta desde que Analytics
  tiene datos, y Instagram desde la primera historia que anotó el barrido.
- Se recalculan diez semanas cada mañana (`vinabike_week_review`, 10:03 UTC,
  después de las cifras de Google): un pago anulado después cambia la suya. Los
  trabajos salen de `mechanic_job_milestones_internal_v1`, sin los de prueba.
- `week_reviews` trae plata: nadie la lee directo.

**Un equipo que se quedó atrás** (`20261217013000`, pgTAP
`supabase/tests/app_installations.sql`): cada Mac dice qué versión corre, cuál
tiene bajada y qué la detiene (`app_installation_checkin_v1` →
`app_installations`), y `app_versions_seen` guarda cuándo se vio cada una por
primera vez. Con cinco versiones en un día la última siempre es de hace un rato,
así que el atraso se cuenta desde la primera que no instaló. A quien manda le
aparece si esa persona la siguió usando un día entero después; un equipo apagado
no está atrasado. Los anteriores a la 1.0.120 no se anotan: su versión sale de
`workshop_command_attempts`. **Un celular cuenta aparte** desde la 1.24.0
(`20261230070000`): dice la suya y la que se le ofrece, se compara con las de
Android y tiene su propia fila; ahí nada se instala solo, así que «Pedírselo»
explica dónde tocar.

**La caja y los fletes** (`20261218008000`, pgTAP
`supabase/tests/the_cash_is_counted.sql`): `agent_today_cash_internal` trae una
fila para contar la caja, una vez por semana —desde 45 minutos antes de cerrar
(`20261230130000`), y antes sólo si quedó descuadrada (`20261231016000`)— y una por cada flete que el taller pagó
al recibir y nadie anotó. Las reglas están en
`docs/architecture/cash-count-contract.md`.

Las pantallas están en `docs/architecture/canonical-ui-surfaces.md` («Hoy»).

## El cierre del día (2026-12-19)

`20261220020000_day_close.sql` suma `day_close` al reloj de `run_due_work_v1`.
`company_settings.day_close_mode` vale `off` por omisión. `shadow` registra
en silencio. `on` habilita la franja de «Hoy» y el aviso al responsable de
`agent_today_owner_internal`. El rechazo de una respuesta importa en «Hoy»
también con el cierre apagado.

- Se usa el último turno del día local. Tras su fin se espera la última salida
  válida, como máximo una hora. Sin marcas se requiere un pago o una entrega.
  Una jornada cerrada por calendario queda fuera. Horario, calendario, marcas,
  ajustes, pagos y entregas despiertan el mismo reloj.
- Sólo quien inserta la fila única de `day_closes` por taller y fecha puede
  generar `day_closed`. El aviso conserva las cifras originales. El ajuste de una
  marca no lo repite. La vuelta atrás conserva el historial privado si lo hay.
- `day_close_v1(date)` usa la autorización de Caja y el taller de la sesión.
  Con fecha nula abre el último cierre. La página y el asistente vuelven a leer
  `sales_payments.date` y los hitos de la semana para incluir anotaciones
  tardías. Lo habitual es la mediana de las ocho jornadas abiertas anteriores
  del mismo día semanal, incluidos los días sin cobros.
- La foto conserva caja, respuestas pendientes o aplazadas y compromisos de
  la próxima apertura. Una pregunta corresponde a una conversación aunque
  incluya varias bicis. Se excluyen tareas privadas, cuerpos de mensajes y
  teléfonos. `closing` ordena las claves de «Hoy» en la última media hora y
  hasta el cierre. Las citas que salieron de la agenda y los plazos sin tarjeta
  se agregan sólo en ese bloque. Un mensaje nuevo deja sin efecto «Después».

## El manual del taller (2026-12-16, contestado con los registros el 2026-12-17)

Cómo se hace cada cosa aquí, con su porqué, de dónde salió y cuándo, para quien
atiende, para el Asistente IA y para quien recién llega. Migraciones
`20261216130000`, `20261217233000`, `20261217234000`, `20261217235000` y
`20261231600000`; pgTAP `supabase/tests/shop_manual.sql`,
`supabase/tests/the_manual_answers_from_the_records.sql` y
`supabase/tests/the_question_reaches_who_knows.sql`. Ninguna regla va en
este repositorio, que es público: viven en la base.

| Tabla | Guarda |
|---|---|
| `shop_manual_entries` | Una regla: tema, título, texto, porqué, palabras con que se pregunta y quién la dijo (`owner`, `team`, `records`, `research`). Corregir crea otra y retira la anterior (`supersedes`); nada se borra |
| `shop_manual_questions` | Lo que los registros no contestan. Con `title`, la respuesta entra al manual como se dijo y «Hoy» la nombra así. `moment` (`opening`, `closing`) es el rato en que se acaba de hacer |
| `spoken_texts` | Cada vez que alguien habló en vez de escribir: dónde, cuánto duró y cómo salió. Ni el audio ni el texto |

Hay tres clases de regla, y cada una se mantiene distinto:

- **Una cifra** (`fact_key`): cuánto demora un trabajo según su tamaño, qué sale
  en el día, en cuánto terminan, cuántas bicis hay a la vez, qué queda fuera
  cuando parece caro, qué se usa al mes, qué lleva un año parado, cuánto demora
  cada pedido. `shop_manual_facts_internal` la calcula y
  `refresh_shop_manual_facts_internal` la reemplaza cada lunes
  (`vinabike_shop_manual_facts`, 09:40 UTC). Los plazos cuentan **días con el
  taller abierto**, sin trabajos de prueba, y sólo se dice lo que tiene historia
  suficiente. No espera confirmación. Corregirla a mano la deja fija: lo que dijo
  una persona manda.
- **Lo que los registros sugieren** (`records`, `research`): llega escrita con su
  evidencia en `source_note` y vale desde que entra. En «Manual del taller» se
  confirma con «Así es» (`review_shop_manual_entry_v1`) o se corrige
  (`save_shop_manual_entry_v1`, con su `p_operation_key`). Hasta el 2026-12-29
  «Hoy» pedía además ese «Así es», de a una: nadie contestó ninguna en ocho días de
  taller, y tapaban las preguntas que faltaban de verdad (`20261230080000`).
- **Lo que dijo alguien** (`owner`, `team`): ya vale.

**Una a la vez** (`shop_manual_next_internal`): «Hoy» pregunta sólo lo que nadie ha
dicho, y pone delante la que más importa (`priority`), entera. Antes de dejar una
pregunta ahí se busca en los registros y en lo que ya se sabe: el 2026-12-29, de once
abiertas ocho se contestaban solas. Son tres decisiones por día **de cada persona**; lo
que cierran los registros o decide otra no gasta las suyas. «Otra»
(`skip_shop_manual_v1`) la deja detrás de las demás por una semana. No se sigue en
`agent_today_items`: que quien la tenía salga no es que alguien lo hizo.

**A quien trabaja en el local, a toda hora** (`company_settings.shop_manual_asks` =
`shop`, `shop_manual_teacher_in_internal`): cinco días marcados en los últimos noventa
con su cuenta (`shop_regular_internal`), tenga o no puesta la entrada. Quien parte entra
solo a su segunda semana. Antes se ofrecía con la entrada de «quien enseña» puesta, y
siempre a quien manda. En dos semanas no la contestó nadie: en el taller casi todas las
entradas se escriben más tarde, así que en 4 de 8 jornadas estuvo entre 0 y 9 minutos a
la vista, y quien manda no es quien sabe. **Lo que depende de una entrada puesta llega
tarde: aquí se marca al irse.** La de abrir va primero hasta dos horas después de abrir;
la de cerrar, desde 75 minutos antes (`moment`).

**Se contesta hablando** (`company_settings.spoken_text_mode` = `on`), en «Hoy» y en
«Manual del taller». La app graba, la función `spoken-text` lo escribe con el mismo
proveedor que los audios de los clientes, y el texto vuelve al campo, una frase por
línea, para revisarlo y guardarlo: no se guarda solo. Si no se pudo escribir, el audio
sigue en el equipo y «Reintentar» lo manda otra vez. Lo dicho vive fuera de la pantalla
(`SpokenDraft`): cambiar de panel o cerrar la ventana no lo bota, y la fila dice «Sin
guardar». Otra pantalla que quiera dictar usa `SpokenDraft` y `SpokenBar` con su propio
`place`.

**Una regla se guarda y se lee entera.** Caben 4.000 letras, lo mismo que en una
respuesta. El asistente recibe sus líneas repartidas en los ocho textos que acepta
(`shop_manual_body_parts_internal`): hasta el 2026-12-31 leía las ocho primeras, y a tres
reglas les faltaba el final.

**Una función nueva puede dejar vieja una regla.** El manual es lo que el asistente le
enseña a quien recién llega: cuando cambia cómo se hace algo en el ERP, la regla que
lo cuenta se corrige en la misma tarea. El 2026-12-29 doce contaban el camino
anterior (ingresar una caja, pedir en AliExpress, cambiar el horario).

`shop_manual_search_internal` busca por palabras sueltas, cada una según lo rara
que es en el manual. El Asistente lo lee con `assistant_search_shop_manual_v1`,
que dice quién lo dijo y si está confirmado.

## Lo que no puede faltar: stock por necesidad (2026-12-16)

El concepto es del dueño: «el concepto detrás es si tenemos ejes traseros o
delanteros perforados QR… más allá de la marca, más allá de qué proveedor se
compra»; «hay productos que simplemente se compran para clientes en un momento
dado… pero hay cosas que sí o sí no pueden faltar». Migraciones
`20261216190000`, `20261216193000` y `20261216201500`; pgTAP
`supabase/tests/stock_needs.sql`. Nada de esto llama a un modelo.

- **Qué sirve para lo mismo** lo decide `stock_need_internal(familia, nombre,
  ficha)`: la familia y las medidas de `spec_facts` que hacen que calce; el
  nombre sólo si la ficha no lo dice. Sin necesidad clara, el producto no entra.
  Una pastilla de disco se agrupa por su forma (`pad_shape_code`, K25), nunca por
  la marca del freno: «Avid y SRAM» juntaba tres formas que no se intercambian
  (`20261220090000`). Lo que va entre paréntesis en ese dato es explicación. Esa
  forma manda sobre el código del nombre: DUST y ZTTO numeran distinto y el «11» de
  una no es el de la otra (`20261220095000`). Sin ficha, el código vale sólo dentro
  de su marca.
- **Lo que no se reemplaza va aparte** (2026-12-29, `20261231200000`, pgTAP
  `each_part_by_what_it_fits.sql`). Una pieza tapaba la falta de la otra: con una maza
  sin disco en el estante, la lista decía «hay» y no pedía la de disco, que es la que más
  se vende. Con qué se separa cada familia está en el wiki de compatibilidad, «Con qué se
  agrupa lo que se repone» (`paginas/modelo-vinabike.md`). El corte se probó
  repitiendo las ventas reales con el stock y las compras de cada regla: con la misma plata
  atiende más ventas y pasa menos de la mitad de los días sin ninguna pieza que calce. Con la
  regla anterior, gastar más no atendía ninguna venta más.
  - **En dos gamas**, por precio, sólo lo que se vende de verdad en las dos: el neumático 26
    de cerro (decisión del dueño) y el disco de 160. En los papeles del cliente va qué pieza
    es, sin su gama.
  - **Se probó y quedó junto**: el cambio trasero de 6 y 7 v que sube hasta 28 dientes con el
    que llega a 34, y los pedales de aluminio por precio. Separarlos no atendía una venta más
    y dejaba más plata parada. Tampoco se modela que una pieza cubra a otra sólo en un sentido
    (la válvula de 60 mm sirve donde va la de 48): con lo que se vende hoy no cambia ningún
    pedido.
  - **«Para apernar»** en un cambio trasero es directo a la postiza. Se leía «con pata», y la
    lista pedía el que casi no se vende.
  - Un grupo sin venta, stock, compra ni línea en el carro no sale en la lista.
  - Un producto que cambia de grupo se lleva su línea del carro y lo que se pidió de él
    (`stock_lines_follow_product_internal`, al recalcular). Con la clave vieja la línea no se
    podía cambiar y lo pedido dejaba de contar.
- **Desde 2026-12-20** · `20261220120000`. El recálculo de cada taller
  guarda 56 semanas móviles de siete días hasta hoy, en su huso. Para el
  pronóstico cuentan las últimas 52, desde la primera venta del ERP y la
  primera ficha vigente de la necesidad. Las fichas unidas aportan sus ventas
  a la que quedó. Se conservan los ceros y un piso de ocho semanas en el divisor.
  Se excluyen las semanas tocadas por eventos y hasta la mitad de las demás por
  agotamiento. Esto último exige siete días sin venta y saldos de movimientos
  que acrediten que no quedaba ninguna alternativa. Antes del primer saldo se
  conserva la semana. La tasa mensual es la media semanal por 4,345.
- **Ritmo** · `always` si se usó en seis meses distintos o doce unidades en el
  año, `sometimes` si en tres meses. El resto se guarda `order` y, desde el
  2026-12-29, sale como `sometimes`: «a pedido» lo dice sólo una persona, y eso no
  se propone salvo para completar el mínimo que haya puesto. Un insumo que se mira
  se propone sólo si es `always`.
- **Cuánto pedir** · `stock_needs_now_internal` vuelve a descontar las reservas
  y las necesidades de trabajos. Suma lo libre en el estante, en cajas y en
  camino. Cubre el tiempo hasta la compra siguiente más la demora de ese
  proveedor: lo que decidió una persona («Plazos del proveedor») o, si nadie
  decidió, lo medido en sus compras (`stock_supplier_rhythm_internal`,
  `20261228120000`): la mitad de los últimos seis intervalos, entre 14 y 45
  días, y de las últimas recepciones, de 7 para arriba. Con menos de tres datos,
  30 y 7.
  La demanda de ese período usa la media y la varianza muestral semanales
  multiplicadas por el número de semanas. Poisson cuando la varianza no supera
  la media, binomial negativa en otro caso.
- **Sin temporada, y probado** (2026-12-29). Multiplicar la demanda por el mes, con
  Google Trends de 2022 a 2025 y mirando sólo hacia adelante, erraba entre 5 y 9 % más que
  no hacerlo, y repitiendo las compras del año dejaba más cosas sin stock y compraba más. Las
  bicis que llegan al taller sí siguen la temporada; los repuestos, casi nada. Darle más peso
  a lo reciente tampoco cambió el resultado. Se vuelve a probar con dos años de ventas
  propias. La temporada sí mueve cuánto entra, y por ahí el presupuesto del mes.
- **Cuáles y cuántas** lo decide la plata: «Primero lo que devuelve la plata», más
  abajo. El margen es precio / 1,19 menos costo, con piso cero. Sin precio o costo
  se usa la mediana de las necesidades de su familia, o uno si falta. Un mínimo
  descubierto o un evento que vence antes de la próxima compra se propone aunque no
  alcance, por el mayor de los objetivos, sin sumar dos veces.
- **A ojo** · Si todas las fichas tienen `track_stock = false`, se usa la
  misma revisión del estante que en insumos. Lo visto vale 30 días. Con poco
  o nada y sin reposición pendiente se sugieren tres meses para los habituales.
- **Eventos** · Se separa la semana completa del ritmo. Sólo se atribuye el
  pico de la ventana exacta con tres boletas distintas y al menos tres veces
  lo habitual. En la siguiente edición se suma el exceso de la última a lo
  normal para los días nuevos, menos lo que quedará al inicio. Fecha límite
  de compra siete días más la demora antes de empezar a vender. Si con esa demora
  ya no llega antes del día, el evento no suma al pedido. Una fila del
  mismo nombre y año reemplaza la anual, incluso si se descartó. Con cuatro
  boletas y probabilidad inferior a 1/100.000 frente a las demás semanas
  se muestra una pregunta. Hasta que el equipo la explique sigue en el ritmo.
- **Detalle técnico** · `stock_need_fit_internal` toma las fichas de la
  necesidad y cuenta un voto por campo y producto. Al menos la mitad tiene
  dato y tres cuartas partes de quienes lo tienen coinciden. Opciones y
  configuraciones se comparan completas. La plantilla marca lo decisivo, con
  la definición como respaldo. Las fichas sin información se distinguen de
  las discrepancias. Esto orienta la compra sin certificar el montaje.
  `differs` trae lo que decide y no coincide, con sus valores y cuántas fichas
  tiene cada uno: un grupo puede juntar cámaras de válvula de 48 y de 60 mm, o
  cassettes de 12 v con núcleos distintos, y quien compra elige (`20261220123000`).
- **Lo que lee el asistente** · `assistant_list_stock_needs_v1` escribe todo eso
  en `detail`: qué medida manda, en qué no coinciden, que la cantidad ya cuenta la
  compra siguiente y la demora del proveedor y, al buscar algo, las fichas del
  grupo con lo que queda de cada una. Con el nombre solo confundió la pastilla de
  un freno con la de otro y subió la cantidad por una demora que ya estaba contada.
  En un pedido parcial el servidor sólo dibuja las necesidades citadas y
  verificadas. El panel editable requiere una petición del conjunto.
  `read_fitment_guide` trae de uno a tres capítulos locales del wiki. No
  actualiza cantidades ni reemplaza la ficha del modelo y la revisión.
- **Retorno** · En `company_settings`, `stock_forecast_mode=off` recupera
  el mayor ritmo mensual entre año y trimestre y la compra a dos meses bajo
  1,25 meses. Al faltar la opción, o con `on`, rige el pronóstico desde el
  primer recálculo completo. El cron vuelve a calcular al cambiar el día local.
  `stock_need_groups=before` y un recálculo devuelven la agrupación anterior al
  2026-12-29 (`stock_need_before_internal`).
- **Qué pedir** es el producto que más se vendió entre los comprados en el
  último año y medio, a su último proveedor y a ese costo. Si ninguno se compró por el ERP,
  el que más se vendió, al proveedor de su ficha y al costo de su ficha (2026-12-29): sin eso
  la lista decía que faltaba y no había a quién pedírselo. En la misma prueba, eso solo bajó
  los días sin ninguna pieza que calce, con menos plata.
- **Pedido compartido (2026-12-20)** · `20261220142000` mantiene las cantidades
  elegidas, las exclusiones (cero), las variantes y las fichas agregadas junto
  al cálculo de `stock_needs_v1`. Una necesidad tiene una decisión aunque
  cambie de producto. Un repuesto se identifica por su `supply_need`, una
  adición por proveedor y producto y una publicación por proveedor, artículo y
  variante. La propuesta sigue viva. Una adición cuenta una vez a su favor
  si corresponde a la misma necesidad. En publicaciones exige calce y envase
  conocidos. Dos decisiones explícitas se muestran por separado.
  `stock_cart_save_v1` compara la revisión dentro del cerrojo del taller.
  La segunda pantalla ve el total y quién lo eligió antes de reemplazarlo.
  `stock_cart_remove_v1` y `stock_cart_ask_v1` aplican esta condición al
  grupo entero. Los cambios salen por el canal privado de tablas. La espera
  por un texto de pedido se acota a los chats con borrador.
- **Publicación y compra** · El lector de la pestaña pide a
  `stock_cart_identify_v1` dos datos independientes, el destino comprado
  y el grupo de la medida ofrecida. Se respeta primero el carro, la compra
  anterior y la búsqueda. Sin ellas, se pide una propuesta con cita antes
  de usar la clasificación de la variante o del título. La medida elegida
  manda sobre el surtido. `stock_cart_group_internal` usa `stock_need_internal`
  incluso si el taller carece de esa medida. Un aro o ancho contradictorio
  descarta el calce aunque coincida la válvula. Las alternativas de
  `differs` orientan la elección sin decidir el calce.
  La dirección conserva su número local. El carro y las compras traducen
  el alias estadounidense al identificador 1005… de 16 cifras sólo si la
  diferencia es 2^51. Entre claves de tipo distinto (`sku`, `props`) la
  compra anterior requiere la etiqueta completa y un destino inequívoco.
  Un juego delantero y trasero sigue como juego hasta resolver sus fichas.
  Sólo al importar las compras del día, `stock_cart_paid_v1` recibe números
  de pedidos con pago reconocido, fecha del taller, artículos, variantes y
  paquetes, antes de consolidarlos. Una lectura repetida no descuenta dos
  veces. Un pago parcial deja el resto del pedido abierto. Con envase
  desconocido o varias candidatas se espera revisión. La factura sigue
  siendo la que ingresa la compra y el inventario.
- **Lo que viene** tiene un solo dueño, `supplier_incoming_lines_internal`: los
  pedidos leídos del correo y del portal, y lo que se pidió desde esta lista
  (`stock_need_asks`). Lo pedido por chat cuenta cuando sale el mensaje con su
  texto, no con el saludo que WhatsApp manda primero; a los 21 días se olvida
  (60 si no se pidió por chat) y lo cierra la factura o un pedido leído después.
  Si por ese chat no salió después ninguna imagen ni archivo, no se pagó, y se
  olvida a los 7 (`20261229150000`).
- **El proveedor contesta y el pedido se ajusta** (`offered`). Si su cotización
  trae menos, viene eso y la diferencia vuelve a faltar, primero para el trabajo
  que espera. Lo que no aparece se sigue esperando, porque puede ser un descuido;
  un «no me queda» lo suelta y, por 21 días, se propone primero a otro. Las reglas
  están en `lo-que-debe-un-proveedor.md` («Lo que cotiza»).

### La calidad al lado del costo (2026-12-29)

El dueño, 2026-12-18: «no es simplemente comparar precios, también se debe comparar calidad o
ratings de marcas… un sistema de ratings por tipo de producto». Y el caso: «no me alcanza para
comprar Maxxis, pero sí me alcanza para comprar CST». «Sirven para lo mismo» mostraba sólo lo
que costó cada una: dos semanas antes se había comprado una cámara más cara que otras tres
mejores, y nada en la pantalla lo decía. Migración `20261230010000`, pgTAP
`supabase/tests/part_grades.sql`.

- **La nota** (`part_grades`) va de 1 a 5, de a media: 5 la mejor de su tipo, 3 cumple, 1 no
  conviene. Es **de una marca en un tipo de pieza** (lo que va antes de los dos puntos en la
  clave de la necesidad: `camara`, `cadena`…), porque la misma marca puede ser muy buena en
  cadenas y justa en pedales. Una ficha puede tener la suya, que manda sobre la de su marca:
  en [una prueba de desgaste de 13 cadenas](https://www.bike-magazin.de/en/components/chains-or-straps/endurance-test-13-bicycle-chains-in-the-wear-test/)
  dos de la misma marca sacaron 10 y 4 de 10.
- **Quién la pone.** Claude propone la primera, con su motivo; la del equipo manda y no borra
  la propuesta («Volver a 4»). El motivo es de quien puso la nota: al corregir la cifra, el de
  Claude no queda firmado como del equipo. Las notas de un taller son datos y **no van en el
  repositorio**, que es público: se cargan con `part_grade_propose_internal`.
- **Es criterio, no medición.** Se midió si el propio taller podía decir qué marca dura más:
  de las piezas puestas en un trabajo, casi ninguna vuelve antes de cuatro meses y ninguna
  marca se separa de otra. Con tan pocos casos, una nota calculada sería inventada. Por eso
  dice de quién es, y debajo va la cuenta cruda: «41 puestas aquí · 1 vuelta a cambiar antes de
  4 meses» (`part_grade_record_v1`, `20261230011000`), sin porcentaje. Sale de los trabajos
  entregados: nadie anota nada.
- **Igual o mejor por menos** (`stockSavings`, en la app): otra con la misma nota o más, que
  cueste al menos un 3 % y $50 menos por unidad, con un costo de este año y a la venta. En la
  fila cerrada sale bajo el nombre sólo si el pedido baja en $1.000 o la otra es mejor: por
  quinientos pesos no se cambia de proveedor. De un insumo no se compara, porque no se sabe
  cuánto trae cada caja. Entre dos de la misma marca, sólo si cada ficha tiene su nota: la
  cadena de $2.460 y la de $12.516 son de la misma, y no son lo mismo. **Nada se cambia solo**: «Pedir éste» lo hace la persona.
- **El asistente** la lee en «Fichas del grupo», con lo que hay y el último costo, primero lo
  que se puede comprar. La gama de `product_gama_bands_v1` es otra cosa: dice en qué rango de
  precio cae una marca, no qué tan buena es.

### Primero lo que devuelve la plata (2026-12-29)

El dueño: «no necesariamente todo lo que se acabó es prioritario de comprar… todo lo que le
dé mayor liquidez al negocio, mayor rotación, venta rápida, mayores márgenes y con historial
de ventas fuerte, hay que darle prioridad». Lo caro que se vende de vez en cuando, «un poco
menos de prioridad cuando las finanzas no estén tan bien. Pero si financieramente estamos
mejor, hay que volver a darle prioridad». La lista medía la probabilidad de vender cada unidad
por su margen, con una vara fija: no miraba cuánto demora en volver la plata ni si este mes
hay. Migración `20261231202000`; pgTAP `first_what_returns_the_money.sql`.

- **Cuánto vale una unidad** (`stock_need_pays_internal`): lo que devuelve al mes cada peso
  puesto en ella, por el tiempo que estaría parada. La primera devuelve su margen ÷ costo × lo
  que se vende al mes; cada una que se agrega, menos. De un paquete se mira entero.
- **Hasta dónde se pide** (`stock_need_bar_internal`): se ponen las unidades de todas las
  necesidades en ese orden y se corta donde se acaba la plata de una vuelta de proveedores, 45
  días: lo que queda del mes y la parte que toca del siguiente
  ([presupuesto](cash-ahead-contract.md)), por la proporción de las compras del año que se fue
  en estas cosas. Con poca plata sale entero lo que menos devuelve; con holgura vuelve. Nunca se
  pide lo que devuelve menos de 4 % al mes. Lo calcula la pasada de cada hora (`stock_need_runs`):
  así la lista no cambia mientras alguien la mira.
- **Lo que no alcanza espera, no se borra.** Queda en «Para después», con cuántas, y vuelve solo a
  «Falta» (`waits`, `topup`). La ficha dice por qué: caro y lento, se vende poco, todavía queda.
- **Lo que vende pocas veces al año entra.** Quedaba fuera lo vendido en menos de tres meses
  distintos: con una venta cada cuatro meses, casi la mitad de los años cae ahí por azar. Con stock
  esas cosas se venden como lo demás, y no eran encargos.
- **Lo callado** cuenta la mitad después de 30 semanas sin venderse habiendo con qué
  (`quiet_weeks`), y a las 52 sale solo. Antes de eso el silencio es azar.
- `worth` es lo que devuelve al mes la primera unidad y ordena la lista, «También lo vende» y al
  asistente. `loses` sigue siendo la ganancia que se arriesga en dos semanas más la demora: con
  eso se decide si un pedido espera su campaña.
- **Volver atrás:** `company_settings.stock_need_rule` = `reach`, sin publicar. Vuelve la vara fija
  (hasta 60 unidades con valor de 0,05 o más; la primera, 0,10) y el ritmo de tres meses.

**Cómo se probó.** Día por día, cada regla con su propio estante, sus compras y el presupuesto que
el ERP sabía ese día, con las ventas reales desde diez fechas y con sesenta futuros sorteados, a la
mitad de la plata, con la normal y con la mitad más. Gana en las tres en ventas atendidas y en
margen; que la plata vuelva antes sólo se nota cuando hay poca. También si la venta sube o baja un
cuarto, y si se mueren más cosas.

**Se probó y quedó fuera.** Los métodos para venta esporádica (Croston, SBA, TSB): no le ganan al
promedio del año, y el último castiga lo callado. Calcular la vara sólo con lo que queda del mes:
guarda plata para proveedores a los que todavía no les toca y pierde más ventas. La combinación
exacta en vez de ir de a una unidad: casi no cambia. Falta medir lo que cuesta de mano de obra
un trabajo sin repuesto.

**De dónde sale.** Leído entero o en la parte que se usa:
[Turken y otros, 2012](https://ceibs.edu/sites/portal.prod1.dpmgr.ceibs.edu/files/2012%20Book%20Chapter%20Multi-product%20Newsvendor.pdf)
(con un presupuesto, la última unidad de cada cosa rinde lo mismo por peso; viene de Hadley y
Whitin, 1963), [Sherbrooke, 1966](https://www.rand.org/pubs/research_memoranda/RM5078.html) (de a una
unidad, siempre a la que más rinde por peso) y
[Gaur, Fisher y Raman, 2005](https://questrompublish.bu.edu/ren/seminar/vishal%20gaur/retailit%2020040728.pdf)
(margen y rotación se miran juntos; el borrador), y
[Prestwich y otros, 2013](https://arxiv.org/pdf/1307.6102v1) para la venta esporádica. Sólo el resumen o la
primera página: [Federgruen y Groenevelt, 1986](https://business.columbia.edu/sites/default/files-efs/pubfiles/4071/federgruen_greedy_procedure.pdf),
[Fox, 1966](https://www.rand.org/pubs/papers/P3288-1.html) y
[Teunter, Syntetos y Babai, 2011](https://ideas.repec.org/a/eee/ejores/v214y2011i3p606-615.html).

### A quién le toca pedido (2026-12-29)

El dueño: «¿al final tú podrás generar los carros y presentárselos a Vicente o a mí para la
aprobación?». El carro ya se armaba solo; faltaba que alguien se acordara de abrirlo. «Hoy»
decía «Pedir 32 cosas · $552.156», que no es un paso que se pueda dar, y a AliExpress nadie
le había comprado en 46 días.

- `stock_orders_internal` suma cada pedido **como lo suma su carro**
  (`StockNeedsController.orders`): lo que decidió el equipo, las publicaciones elegidas y lo
  que espera un trabajo. Si cambia una regla en la app, cambia aquí: comparados el
  2026-12-29 con los seis proveedores, dieron lo mismo al peso.
- **El de AliExpress es una compra lista** (2027-01-01): cuenta sólo lo que hoy se puede comprar
  ahí, con el cupón que alcanza restado, y su botón abre la confirmación con todo adentro. Lo que
  no tiene dónde comprarse se nombra aparte (`apart`). «Comprar desde el ERP» en
  `aliexpress-connection-contract.md`.
- `stock_supplier_turns_internal` dice a quién le toca:
  - pasó lo que suele pasar entre una compra y la otra, y ya hay la mitad de lo que se le
    suele comprar (la mitad de sus últimas seis facturas);
  - o en dos semanas ya se juntó lo de siempre.
  Un pedido chico espera, porque el flete cuesta lo mismo. A quien no se le compra hace
  quince meses no le toca solo. Cuenta como última compra también lo pedido que todavía no
  trae factura.
- **AliExpress espera su campaña con cupones** (`20261229200000`; fechas y descuentos en
  `aliexpress-connection-contract.md` «Los cupones»). El costo que se muestra ya trae el
  cupón, así que presentarlo un día sin campaña era proponer pagar más de lo que decía.
  - Si ya le tocaba y la siguiente empieza antes de tres semanas, espera (`waits`), salvo que
    en esos días se pierda más de lo que baja el cupón. Si un trabajo espera algo de ahí,
    espera a lo más tres días.
  - Con la campaña abierta le toca también si iba a tocarle antes de la siguiente.
  - `sale` trae el nombre, las fechas, si está abierta y `saves`: cuánto más se pagaría sin
    el cupón. El asistente dice que conviene esperar, hasta cuándo y por qué.
- Primero va el que más pierde si se espera (`loses`): la ganancia que se arriesga en las
  dos semanas siguientes.
- **Suena una vez** en el teléfono de quien puede abrir las compras
  (`present_stock_orders_internal`, cada hora en `vinabike_stock_orders`): dos horas después
  de abrir, para que también esté despierto el dueño, que vive cinco horas más atrás; uno
  por día; en día de semana si hay que escribirle a alguien; y el mismo no vuelve antes de
  siete días. Tocarlo abre el carro. `company_settings.stock_order_notice_mode`: `on`,
  `shadow` (lo anota y no suena) o cualquier otro valor, apagado.
- `stock_order_presentations` guarda qué se presentó y por cuánto. Con eso se mide si lo
  propuesto es lo que después se compra. No mueve compras ni stock.

Pruebas en `supabase/tests/the_order_presents_itself.sql` y
`push-notification/stock_order_push_test.ts`.

### El pedido lleva lo que se acabó (2026-12-29)

Cada cosa que falta va en el pedido de su proveedor de siempre. Si a ése le toca en un mes y
hoy sale uno a otro que también la vende, nadie lo decía: el estante seguía vacío y el flete
se pagaba igual. Pedir aparte una cosa casi nunca conviene; sumarla al que ya sale, sí. El
pedido la ofrece en «También lo vende» y una persona la suma. `stock_order_offers_v1`
(`20261231201000`) dice cuáles, y no cambia ningún pedido.

- **Cuándo.** Falta (`suggest` mayor que cero), nadie la ha decidido y no es un insumo de los
  que se miran. Con este pedido llegaría al menos tres días antes: cuándo le toca al de
  siempre más lo que demora, contra hoy más lo que demora éste. En esos días se alcanzaría a
  vender alguna, con la misma curva de «cuánto pedir» y contando lo que ya viene.
- **Cuáles.** Las que se le han comprado en 400 días, o que su ficha dice que son de él. Si
  manda su archivo, sólo si hoy le queda; si contestó que no tenía, no en tres semanas. A
  AliExpress no se le suma: ahí se compra una publicación ya leída.
- **Cuántas.** Tan buena y no más cara: todas las que faltan. Más cara: las que pagan la
  diferencia con lo que se venden. De peor nota: sólo las que tienen al menos una posibilidad
  en cuatro de hacer falta en la espera, porque no están para reemplazar a la de siempre.
- **Cuáles no.** Lo que no cumple (nota bajo 3) cuando lo de siempre sí, y lo que es peor y
  además cuesta más mientras quede alguna.
- **A cuánto.** Al costo que muestra el carro («A cuánto sale hoy»). Si no se le conoce ningún
  precio es el de la ficha, que puede tener años: va con «≈» y «Por confirmar», y sigue así en
  el carro.
- **Dentro del mes.** Se ofrece sólo si cabe en lo que queda para comprar junto con el pedido
  (`StockOrder.offersWithin`). Quien no ve el presupuesto las ve todas.
- **Sumarla es moverla.** Sale del pedido del otro, y la pantalla lo avisa. Si se pide una
  parte, lo que sigue faltando vuelve solo al de siempre. Sacarla de ahí la suelta
  (`stock_cart_release_v1`): la necesidad queda como la proponía la lista. Guardar un cero
  sería decidir que no se pide, y la borraba de todos los pedidos por tres semanas.

El orden es el de la lista: primero lo que devuelve la plata antes. `stock_order_offers_mode` = `off`
lo apaga. Se probó simulando día por día los pedidos con las ventas reales, cada política con su
propio stock y desde diez fechas distintas: con casi la misma plata se pierden menos ventas, el
estante pasa menos días vacío y salen menos pedidos. Ofrecer sólo lo que está en cero ayuda
poco: cuando se acaba, el pedido ya salió.

Lo que viene cuenta como si llegara a tiempo hasta que se atrasa («A cuánto sale hoy»). Lo que
el de siempre hoy no tiene, o ya debe, no va en su pedido: ahí la espera se cuenta de un mes.

Pruebas en `supabase/tests/an_order_carries_what_ran_out.sql`,
`test/unit/stock_offers_test.dart` y `test/widget/stock_offers_test.dart`.

### A cuánto sale hoy (2026-12-30)

La lista, el carro y los pedidos decidían con la línea de la última compra o, si nunca se compró,
con el costo de la ficha. Un proveedor manda su archivo todos los días y nadie lo leía para
comprar, el que descuenta al pie de su factura salía siempre caro, y una ficha no dice de cuándo
es su costo. `20261231193000`; pgTAP `what_it_costs_today.sql`.

- **Un solo dueño del costo.** `stock_costs_internal`: lo que AliExpress cobra hoy; si no, el
  precio más nuevo entre su archivo, lo que mostró su tienda con la cuenta del taller, lo que
  cotizó en su chat y la última compra; si no se le conoce ninguno, la ficha, sin fecha. Lo leen
  la lista, el carro, los pedidos, lo que también vende otro, los repuestos de un trabajo, lo
  pedido que se descuenta del mes y el asistente. Lo que necesite un costo para comprar lo pide
  ahí; la verificación de la migración falla si otra función vuelve a poner el suyo.
- **Con el descuento de siempre.** A la última compra y a lo de su tienda se les resta lo que ese
  proveedor descuenta al pie: el del medio de sus últimas seis facturas. El de una sola vez no se
  repite, y un recargo no es el precio de la cosa. Sobre 29 compras repetidas, la lista decía
  2,9 % de más; así, 0,0 %.
- **Dónde queda.** `refresh_stock_prices_internal` lo busca en la pasada de cada hora, aunque en
  el taller no haya cambiado nada, y lo deja en `stock_need_products`: se lee muchas veces y
  cambia pocas. Con otro proveedor que el de siempre, al momento.
- **No le queda** (`gone`). Su archivo, de menos de tres días, dice cero. Se propone otra que
  sirva para lo mismo; si no hay, sigue en «Falta», dice quién no tiene y no va sola en su pedido.
- **Dejó de traer esa marca** (`gone_brand`, 2026-12-31, `20261231630000`). Quitarle una marca a un
  proveedor en su ficha la sacaba de ahí y del buscador, pero la lista seguía proponiendo pedírsela.
  Ahora cuenta como lo que no le queda y dice «ya no trae …»; tampoco se le ofrece lo que a otro le
  falta, ni se lee su tienda por eso. Un solo dueño, `supplier_left_brands_internal`: lo quitado, desde
  su fecha. Con `removed_at` por venir, hasta ese día se le puede seguir pidiendo, y reponer la marca lo
  deshace. No depende de `stock_cost_today`: no es un precio, lo decidió una persona. pgTAP
  `what_a_supplier_no_longer_carries.sql`.
- **Una caja atrasada no tapa lo que falta** (`late`). `stock_need_incoming_internal` es lo que
  viene, por necesidad. Lo que pasó en una semana el plazo más largo de ese proveedor deja de
  contar, y a quien lo debe no se le pide solo de nuevo. El plazo es el del pedido o, de lo que
  sólo se pidió, lo más que ha demorado. Con menos de tres pedidos suyos no se sabe: al menos diez
  días, y cuarenta y cinco lo que se pidió fuera del chat a quien nunca se le vio llegar nada. Lo
  que ya está en el local sin ingresar no está atrasado: está.
- **Pedirlo igual lo decide una persona.** Sacarlo después lo suelta; un cero guardado diría que
  no se pide, y no volvería cuando al proveedor le llegue. «No viene» cierra el pedido entero
  (`supplier_order_close_v1`) y se deshace; «Llegó» abre su caja.
- **Parte en sombra.** `company_settings.stock_cost_today` y `stock_late_boxes`: sin fila deciden
  lo de siempre, y una vez al día queda en `stock_fact_notes` qué cambiaría. `on` decide y `off`
  ni decide ni anota. En cualquier momento, `stock_facts_compared_internal` da los dos lados.

Un precio de hace más de un año, o de la ficha, va con «≈» en la lista y en el carro, esté la regla
como esté: hay que confirmarlo.

Pruebas también en `test/unit/stock_needs_test.dart` y `test/widget/stock_cost_today_test.dart`.

### Lo que falta se lee en su tienda (2026-12-30)

El precio de una tienda con la cuenta del taller se sabía sólo cuando alguien la buscaba. La mayor
parte de lo que la lista propone es de tiendas así, sin archivo propio, y ninguna de esas cosas se
había leído por su código. Ahora se leen una vez al día (`20261231236000`), apagado mientras
`company_settings.supplier_store_daily` no sea `on`.

- **La base decide; el computador obedece.** `supplier_store_next_read_v1` dice qué leer o cuánto
  esperar, y `supplier_store_read_done_v1` recibe lo leído. El ERP abierto en un computador
  (`SupplierStoreDailyReads`, que vive con el relevo de `supplier_store_read_relay.dart`) pregunta
  cuando nadie lo usa, lee en su navegador sin ventana y suelta la lectura entre una página y otra
  si alguien vuelve o pregunta por esa tienda. La app de prueba no lee: corre contra la misma base.
- **Qué.** Lo que la lista propone (`suggest` mayor que cero), por el código del proveedor, de
  tiendas donde el taller tiene cuenta. La que manda su archivo ya dijo su precio. AliExpress se lee
  por su vía oficial, cada madrugada: nunca por aquí.
- **Cuándo.** Con el taller cerrado, tras dos minutos sin uso; abierto, tras diez. De a una para todo
  el taller, con un minuto y medio a dos y medio entre una y otra, alternando tiendas, cada cosa una
  vez al día y hasta veinte por tienda (`supplier_store_daily_cap`).
- **Cuándo no.** No inicia una sesión: `readCode` no toca la clave, aunque la búsqueda del asistente
  sí la use. Si la tienda pide entrar, ese computador no le pregunta más ese día y otro puede tener
  la sesión. Con una verificación, un «prohibido» o un «son muchas» (403 y 429), no le pregunta
  ninguno: descansa un día, tres y después una semana. Una caída, hasta mañana. También dos páginas
  seguidas que no se entienden sin haber leído ninguna ese día, o cuatro; al otro día, lo que no se
  pudo leer va al final, para que las mismas no frenen siempre a la tienda.
- **Un precio sin la cuenta es el del público** y no se guarda como precio, tampoco donde la página no
  dice de quién es la sesión.
- **Qué deja.** Lo leído entra por `assistant_record_supplier_store_reading_v1`, la misma puerta que
  usa el asistente, con el código escrito como en la ficha: por él lo encuentra
  `stock_costs_internal`. Un tropiezo queda sólo en el registro, para no hacer descansar al asistente
  por algo que nadie preguntó.
- **Lo que una tienda dice que no le queda** cuenta como un archivo que dice cero (`gone`), por tres
  días. Que no muestre el código no es que no tenga: queda como `not_there` y no decide nada. Varias
  tiendas no dicen cuántas quedan; ahí se sabe sólo el precio.
- **El registro** es `supplier_store_daily_reads`: una fila por cosa y por intento, con el computador,
  cómo terminó, lo que mostraba la vez anterior y el costo antes y después. Qué cambió en un día:

  ```sql
  select supplier.name, product.name, read.outcome, read.price_before, read.price,
         read.cost_before, read.cost_on_before, read.cost_now, read.quantity
    from public.supplier_store_daily_reads read
    join public.suppliers supplier on supplier.id = read.supplier_id
    join public.products product on product.id = read.product_id
   where read.tenant_id = :tenant and read.day = :day
   order by supplier.name, read.started_at;
  ```

  Lo que falta leer hoy, y qué tienda espera y por qué: `supplier_store_daily_plan_internal`.

Trampa: el buscador por código de un portal contestó un día con un error de su base para códigos que
la semana anterior traía bien, y la revisión de entonces lo guardó como «no lo tiene». Sin filas y sin
su «no hay», la página no dijo nada: se pregunta una vez por el nombre de la ficha y, si tampoco, no
se sabe.

Pruebas en `supabase/tests/the_stores_are_read_once_a_day.sql`,
`test/unit/supplier_store_daily_reads_test.dart` y `supplier_store_browser_reader_test.dart` («la
lectura de cada día, por código»).

| Tabla | Guarda |
|---|---|
| `stock_needs`, `stock_need_products` | El cálculo: cada necesidad con su uso, qué productos la cubren y el precio más nuevo de cada uno con su proveedor. Se rehacen cada hora si algo cambió (`vinabike_stock_needs`); los precios, siempre |
| `supplier_store_daily_reads` | La lectura diaria en las tiendas de los proveedores: qué se leyó, desde qué computador, cómo terminó y qué cambió |
| `stock_fact_notes` | Una fila por día con lo que cambiaría en la lista y en cada pedido una regla que todavía está en sombra. Se borra a los noventa días |
| `stock_need_runs` | Cuándo se calculó, con cuánta plata y desde cuánto se pidió |
| `stock_need_choices` | Lo que una persona decidió: si se repone o va a pedido, y un mínimo. Manda sobre el cálculo |
| `stock_supplier_cycles` | Ciclo, demora, quién y cuándo por taller y proveedor |
| `stock_events` | Día, ventana de ventas, repetición anual, fuente, responsable y descarte. El equipo anota, corrige y descarta. El asistente sólo prepara una propuesta que se guarda con confirmación y relectura |
| `stock_need_checks` | Lo que alguien vio en el estante |
| `stock_need_asks` | Solicitudes, incluida una necesidad sin producto. Una compra pagada se sustituye por su pedido o su factura correspondiente |
| `stock_cart_lines` | Decisiones por taller con autor, momento, revisión y evidencia. Acceso sólo por las funciones del equipo. Restaurar el historial de taller deja intacto el pedido actual |

Ninguna mueve stock ni plata: contar es el ajuste de Inventario y comprar sigue
siendo la factura. `smart_purchase_list`, la lista que se llenaba por código con
cinco disparadores, se retiró en `20261216200000`: en cada venta de algo bajo su
mínimo recorría las compras y las ventas del mes enteras.

Las pantallas están en `docs/architecture/canonical-ui-surfaces.md` («Lo que no
puede faltar»).

## Contar la bodega (2026-12-17)

`20261218014700`; el porqué, el orden y las trampas, en
`docs/architecture/stock-count-contract.md`. Se cuenta de a un grupo: una necesidad
con todas sus marcas, o la categoría (`stock_count_items_internal`).

| Dueño | Qué hace |
|---|---|
| `stock_counts` | Cada conteo, también el que no cambió nada: cuánto decía la ficha, cuánto había, quién, cuándo y el ajuste que dejó. RLS de lectura; sólo la escribe el comando. Una vez por envío y producto (`stock_counts_once`) |
| `stock_count_v1(p_group)` | La hoja: el grupo pedido o el que toca, sus productos, lo agotado aparte y los grupos que siguen |
| `stock_count_save_v1(p_group, p_counts, p_operation_key)` | Corrige la ficha con `private.apply_inventory_stock_adjustment_v1` (motivo `count`, con su asiento). No guarda lo que se movió mientras contaban, y devuelve a la tienda lo que estaba y está listo para venderse |
| `stock_count_jobs_internal` | Las piezas de los trabajos abiertos: las que ya están puestas sin facturar (la ficha las cuenta) y las facturadas que siguen en el estante (ya las restó) |
| `agent_today_counts_internal` | Un grupo por día en «Hoy»; se apaga con `company_settings.stock_count_daily = off` |

Deshacer o borrar una factura de compra resta completo desde `20261218014500`
(`restore_purchase_invoice_inventory`, `handle_purchase_invoice_deletion`): toparlo
en cero revivía lo vendido al volver a ingresarla.

## Llegó la caja (2026-12-17)

`20261218020000` y `20261218021000`; el porqué, las reglas y las trampas, en
`docs/architecture/supplier-box-contract.md`. Un pedido a proveedor
(`supplier_orders`, `20261216104123`) se revisa contra lo que viene y entra de una vez.

| Dueño | Qué hace |
|---|---|
| `supplier_order_box_v1(p_order_id)` | La caja lista para revisar: cada línea con su producto o con los que se le parecen, el pago que está en el banco, el número que llegó por correo y las otras cajas que esperan |
| `supplier_order_receive_v1(p_order_id, p_lines, p_document)` | La ingresa entera o nada: compra con su asiento, pago con la fecha del banco, recepción (`create_purchase_goods_receipt`) y stock. Un pedido entra una vez: repetirlo devuelve la compra que ya existe |
| `supplier_box_products_v1(p_text)` | Busca un producto para una línea: por palabras, sin tildes, en la ficha, la tienda y los códigos |
| `supplier_box_jobs_v1(p_purchase_id)` | Los trabajos en curso, con el sí del cliente, que llevan algo que no había y llegó en esa compra |
| `supplier_order_payment_internal` | El movimiento del banco que pagó un pedido, por el monto y el nombre con que ese proveedor sale en los pagos ya conciliados |
| `supplier_order_purchase_internal` | En qué compra quedó, también la que alguien acaba de guardar a mano |
| `supplier_order_lines.product_id` | Lo que se eligió para un código queda para la próxima caja de ese proveedor |

## Precios de servicios (2026-12-16)

El dueño: «hace mucho no hacemos reestructuración de precios, muchos precios
deben estar obsoletos». Migraciones `20261216234000` a `20261216235500`; pgTAP
`supabase/tests/service_prices.sql`. Nada de esto llama a un modelo, y ningún
precio cambia solo.

- **Lo que se cobra** sale de las facturas de 183 días, sin borradores ni
  anuladas. Si la mayoría de las ventas va sobre la lista, la lista quedó atrás.
- **Lo que cobran otros** se anota con su fuente, su enlace y el día en que se
  leyó, uno por taller y servicio. Se compara lo mismo con lo mismo: si otro
  cobra los dos frenos juntos va la mitad, y `note` dice de dónde sale
  («$8.000 los dos frenos»). `market_price` es el del medio.
- **El precio propuesto** es un criterio y no una fórmula. Lo escribe quien hace
  el análisis, con su motivo; uno abierto por servicio.
- **Cuánto suma** cuenta contra lo mayor entre la lista y lo que ya se cobra:
  subir la lista hasta lo que ya se cobra no suma nada, y un descuento de
  costumbre no la infla. Supone que se hacen los mismos trabajos. La app hace la
  misma cuenta (`ServicePrice.gainAt`) para lo que se escribe en la pantalla.
- **Aprobar** (`service_prices_apply_v1`) cambia `products.price` de todos o de
  ninguno, sólo si la lista sigue como la persona la vio (`PT409` si no). La
  tienda web toma ese mismo precio. Las facturas y los presupuestos ya hechos no
  cambian: cada línea guarda el suyo.
- **Instalación de repuestos** (2026-12-22, `20261223160000`, `install_prices_v1`):
  lo que se suma al precio de un repuesto por ponerlo, uno por repuesto, en
  `company_settings` (`install_price:pads:brakes`). El taller nunca lo cobró en una
  línea aparte: en 183 días, un disco se cobró $5.000 sobre el catálogo; unas
  pastillas, un piñón, un volante o un cambio, $4.000; un neumático o una cámara,
  $2.000. Los montos partieron de ahí. Lo usan el Diagnóstico rápido y «El diagnóstico pide»; el
  mesón y la tienda venden al precio del catálogo. La cadena no aparece: su precio ya
  trae la puesta.
- **Quién decide** (`service_prices_decides_internal`): la persona de
  `company_settings.agent_today_owner`. Todas las cuentas del taller son de
  administrador, así que «puede editar la configuración» dejaba aprobar a
  cualquiera. A los demás `service_prices_v1` no les manda la propuesta ni lo
  que suma.

| Tabla | Guarda |
|---|---|
| `service_market_prices` | Lo que cobra otro taller por lo mismo |
| `service_price_proposals` | El precio propuesto, su motivo y cómo terminó: aprobado (y a cuánto), descartado |
| `product_price_changes` | Cada cambio de precio de cualquier producto, con su antes y quién lo hizo (`zzz_product_price_change_note`). Sin el antes no se puede saber si subirlo salió bien |

Las pantallas están en `docs/architecture/canonical-ui-surfaces.md` («Precios de
servicios»).

## Supply needs and pre-invoice commitments (2026-08-16)

A missing workshop part is now represented by `supply_needs`, not by a status
name, a `mechanic_job_items` placeholder or an unstructured expense note. A
need preserves its original description verbatim, optional confirmed catalog
product, quantity/unit, identity state, sourcing state, optimistic version and
exact `mechanic_job_id` / optional `mechanic_job_bikes.id` provenance. A null
`job_bike_id` remains intentional `General` scope; it is never filled from a
primary-bike guess.

`job_statuses_custom.prompts_supply_need_capture` is a semantic UI capability.
The audited `set_job_status_supply_need_capability_v1` command owns changes to
that flag, and `mechanic_job_supply_attention_v1` derives whether a job whose
current state requests parts still has no active need. Renaming or recoloring a
status cannot change this behavior. Selecting such a status first completes
the canonical job transition; only after success may its anchored surface
offer product-autocomplete or verbatim-description capture.

**Jobs traceability correction (2026-08-24).** The status is only an invitation
to capture demand; it is never the demand record. Jobs now reads the exact live
`mechanic_job_supply_attention_v1.requires_supply_definition` projection,
keeps the active-need count visible even after the job leaves the prompting
status, and exposes the complete job-origin history (including covered and
cancelled rows) with product/SKU or verbatim description, quantity, bicycle
scope, lifecycle state and timestamps. One linked bicycle is selected
automatically and shown as read-only context. Two or more linked bicycles have
no honest default: the operator must choose one exact
`mechanic_job_bikes.id` or intentional `General` scope before save. The same
status writer is used by the Jobs list, embedded calendar and per-bike status
host; a per-bike transition starts with that exact bike selected.

`20260824720000_workshop_supply_need_traceability.sql` adds
`update_workshop_supply_need_v1`. It is the only Jobs-origin editor for product
identity, original description, quantity/unit and job-bike attribution. The
command validates tenant, optimistic version, editable lifecycle, same-job
bicycle and active physical product, serializes its replay key, appends the
normal `supply_need_events` receipt, and creates an interpretation revision only
when interpretation actually changed. A bike-only correction therefore leaves
the product interpretation history honest. Jobs and Intelligent Purchasing
read the same `supply_needs` row; `/purchases/assistant?need=<id>&job=<id>` is
only a context-preserving handoff, not a copy. The legacy
`smart_purchase_list` was retired on 2026-12-16 (`20261216200000`; only its
table and history stay) and must not become a second owner of workshop demand. The migration was applied, read back and
registered in Viñabike production on 2026-08-24; the live function grants
execute only to `authenticated` and its definition contains the same-job bike,
optimistic-version, durable-receipt and replay-serialization guards.

**El ERP lleva la lista, no la persona (2026-12-18, `20261218030000`).** Corrige
las dos partes de arriba en lo que toca a Trabajos: `supply_needs` sigue siendo
el único registro, pero lo que le falta a un trabajo **lo anota la base** (con
`created_by` nulo), lo une al pedido que lo trae (`supply_need_links`), lo da
por recibido cuando entra al stock y por puesto cuando el trabajo termina. La
tabla lee `job_parts_v1` y ya no `mechanic_job_supply_attention_v1`; una persona
decide con `job_part_decide_v1` y la app no llama más a
`update_workshop_supply_need_v1`. Lo que falta y no es una línea del trabajo se
sigue anotando a mano con `create_supply_need_v1`. Reglas, plazos, reparto y
el interruptor que mueve el trabajo a REPUESTOS:
`docs/architecture/job-parts-contract.md`.

`workshop_inventory_commitments` is the pre-invoice physical promise for a
confirmed need. It is versioned by append-only
`workshop_inventory_commitment_events`, reduces common ATP, and never writes
`products.stock_quantity`, `stock_movements`, COGS, revenue or journals.
`active_inventory_commitments_v1` combines workshop commitments with active
online reservations, while `inventory_available_quantity_v1` and
`inventory_availability_v1` are the shared ATP authority. Product edits,
set-component edits and every physical consumer protect that combined reserved
floor.

**Purchase-priority provenance correction (2026-08-25).** A workshop entry in
`purchase_priority_feed_v1` is the existing `supply_needs` row, never a loose
product suggestion. Its `jobContext` carries the exact `mechanic_job_id`, job
number, intentional `whole_job` or exact-bike scope, `job_bike_id`, underlying
bike id and the bicycle identity fields read through the tenant-safe
`mechanic_job_bikes → bikes` graph. Purchasing renders that job/bicycle scope
as separate `Trabajo` and `Bicicleta` columns beside the product; `signalAt`
for this source is the need's immutable `created_at`, shown as `Ingresado`.
Taking one row rereads and opens the same need; it must not call the ad-hoc
create command, duplicate demand or sever the provenance that Jobs owns. A
NULL `job_bike_id` remains `Todo el trabajo` and is never replaced with the
job's primary bicycle.

`take_purchase_priority_batch_v1` is the 1..8-row handoff from that priority
table to the existing Purchasing basket. It accepts only opaque
`source + entityId` pairs and re-reads the authoritative feed in one
transaction. Workshop rows are returned unchanged; current stock signals use
the canonical ad-hoc need writer with manual/system provenance rather than an
AI batch. One immutable receipt makes a lost response replay-safe, and a
per-product transaction lock makes concurrent priority batches converge on one
open need. Checking rows performs no write; only `Buscar juntos` invokes this
command, then the normal basket coverage/scenario workflow continues.

`assign_supply_need_from_stock_v1` atomically proves capacity and creates the
commitment. `release_supply_need_stock_v1` releases it without a stock
movement. If assignable stock is deliberately unsuitable, the operator records
a reason through `reject_supply_need_internal_stock_v1` before external
alternatives become eligible. The reason is workflow evidence, not technical
truth about the bicycle or product.

**Family-lane resolution (Fase B1, 2026-08-17 — in the working tree, tested
locally, NOT deployed).** `reject_supply_need_internal_stock_v1` requires a
confirmed exact product, so a need resolved only to a category could never
record the rejection that opens external alternatives: it was stuck with
neither stock nor purchase.
`20260817160000_supply_need_family_resolution_b1.sql` closes that lane without
touching v1. `supply_need_resolution_context_internal_v1` is the single owner of
which interpretation revision governs — the highest `revision_no`, never the
latest clock time. `supply_need_eligible_products_internal_v1` resolves
technical eligibility over **active catalog products of the category and its
active descendants**, not over `purchase_candidate_metrics_v1`, which only knows
what the shop already bought; it evaluates every predicate through the shared
inventory evaluator **before any cut**, because cutting first would let a run of
contradictions hide the valid product behind them, and it answers
`needs_refinement` with counts and the template fields that can narrow the set
rather than truncating silently. Evidence aggregates strictest-wins: a
contradiction excludes the product entirely, ficha evidence is strong, a value
read from the name is weak, and an unanswerable criterion is `unverified` —
unknown, never compatible. `get_supply_need_stock_resolution_v1` is the
stock-first read: per-product ATP through `inventory_available_quantity_v1`,
coverage against the need's quantity, full counts beside a bounded page, and one
blocking rule — only a full candidate with usable evidence forces the operator
to look before comparing suppliers. `unverified` is shown but never blocks,
since charging the operator for a gap in the ERP would invent a decision. The
family ATP aggregate is informational and explicitly does not prove coverage:
combining two variants is a workshop decision, not a property of inventory.
`reject_supply_need_internal_stock_v2` keeps v1 semantics for the exact lane and
adds the family one, bound to both the need version and the governing revision.
`confirm_supply_need_family_choice_v1` converges an explicitly chosen
non-contradicting alternative — `unverified` included, because the choice is a
person's — revalidating tenant, category and eligibility under lock, and copying
`category_id`, `constraints` and `clarifications` into the new interpretation.
That copy is the point: `update_supply_need_v1` writes its manual revision with
empty constraints and no category, so converging through it would have erased
the Fase A provenance and left the next family calculation blind. The new
revision stores only stable match evidence, keeps an earlier family rejection
standing, adds a typed ledger action, and neither assigns stock nor creates a
plan. External scoring, typed commercial preference and the UI are not part of
this cut.

The linked `sales_invoices` document remains the only owner of physical
consumption and accounting. Its posting path transitions matching commitments
`active -> consuming -> consumed` around the exact invoice-owned stock
movements; reopening the invoice reactivates the commitment. A mismatch or
partial consumption aborts the transaction instead of leaving ATP and on-hand
truth divergent.

**Category provenance on the interpretation revision (Fase A, 2026-08-17 — in
the working tree, tested locally, NOT deployed).**
`supply_need_interpretation_revisions.category_id` existed from the kernel and
was never written: a category the assistant had already resolved from the
operator's phrase died at capture, so a need without an exact product carried no
family at all. `20260817150000_supply_request_category_provenance.sql` closes
that: `assistant_inspect_inventory_schema_v3` publishes the resolved category
identity, `assistant_prepare_supply_request_v2` accepts it as a turn-scoped
opaque reference, and `create_supply_need_batch_v2` persists it.

Authority is explicit and does not change the layers above. **An exact catalog
product owns its category**, derived server-side from the ficha; a category sent
alongside it that disagrees is an error, not a preference. Only a line without a
product may carry a model-resolved category, and **a technical predicate needs
complete grounding**: a resolved category, an active spec template for it, and
membership of every field in that template. With no active mapping or no
resolvable template the line is admitted only with empty predicates — the need
and its category survive, no unfounded criterion does. There is no fallback to a
global `is_filterable` rule: that let any filterable definition of the catalog
bound any category, so a tyre width could constrain a chain, and such a criterion
would later govern a ranking with nobody able to say where it came from.

Derived labels never reach durable storage. `technical_family` and the category
path come from `category_tech_mappings` and `product_categories` and move when
someone reorganizes the tree, so the command strips them before building any
snapshot: they are absent from the interpretation evidence, from the durable
event, and from `supply_need_batch_receipts.request_snapshot`. **The idempotency
snapshot rests on stable identities**, because a glossed one would break replay
the moment a category is renamed. They travel transiently inside the closed card
so a surface can label them, and the durable command sends only `category_id`.
Rewriting a line's description clears product, category, family and predicates
together, because all of them came from interpreting the previous phrase.

Nothing here reaches ranking: `rank_purchase_candidates_v1` and its `p_query`
lexical fallback are untouched, and the purchasing capture stage still advertises
only schema inspection, inventory search, capability gap and supply-request
preparation.

**Typed commercial target (Fase B2 cut, 2026-08-17 — in the working tree, tested
locally, NOT deployed).** A supply need's commercial preference used to be a
free-text `commercial_preference` entry inside `constraints` that nothing read
and nothing validated, and the ranking's `gama` argument was fed only by a UI
selector, never by the need. `supply_need_commercial_revisions` replaces that
with an append-only stream of typed preferences: band, preferred brand identity,
maximum landed unit cost and minimum gross margin ratio.

It is a **separate stream, not columns on the interpretation revision**, and the
reason is demonstrated in this schema: `update_supply_need_v1` writes its manual
revision with empty constraints and no category. A writer that drops fields
already exists, so nullable columns there would force every writer to copy them
forward and the first one that forgets erases the preference silently. One
stream, one writer, no such surface — proven by regressions that run the generic
update and the family confirmation and assert the target survives both.

The currency is **server-owned** from `tenants.currency` and is not
representable in the input: a payload carrying `currencyCode` is rejected rather
than ignored. It is also **denominated per revision, not per read**: a target
reads back in the currency it was set in, with today's shop currency reported
separately, so a shop that switches from CLP to USD cannot silently reinterpret
a stored ceiling. When the currency did change and a ceiling exists, an edit
that does not explicitly replace or clear that ceiling is refused, and
explicitly re-entering it **re-denominates even when the number is identical**,
because the explicit act is what changes what the number means. No number is
ever converted: there is no exchange rate to convert it with. There is no FX in this system, so a target only ever states the
shop's own currency, and comparing it against a candidate in another one is a
question the future evaluation answers `unknown` — never a conversion. A
preferred brand must be **active and visible** to the tenant, global or its own;
a foreign or retired brand is refused, because the operator believes they chose
something. No derived gloss is stored: brand names and category paths are
resolved at read time from their owners.

A payload is a patch: an absent key preserves, an explicit null clears that
field, and a null target clears everything and leaves a revision marked
`cleared`, which is not the same fact as never having had one. Setting serializes on its
operation key before reading its receipt, so two identical concurrent requests
end in a replay rather than a version conflict or a raw unique violation. It is
optimistic on both the need version and the commercial revision, an effective
change bumps the need version so in-flight reads are invalidated, and a no-op
writes no revision and moves no version but still **consumes its operation
key**, so replay and collision keep meaning. The read is self-contained: it
carries the need version and supply state the command demands, and a covered or
cancelled need takes no further commercial decisions. `create_supply_need_batch_v3` creates needs and their
first target atomically while delegating every existing rule to v2. Its internal delegation key is derived from a
seed generated inside the transaction after the external lock — never from the
public key, which a same-tenant actor could pre-seed to make v3 replay someone
else's batch and hang new targets on it — and that seed is the receipt identity,
so internal keys trace back without being guessable. It owns its
receipt in the shared batch namespace, keyed on the **normalized** request —
v2-normalized items without derived glosses, plus only actionable targets
indexed by the real line reference — so a cosmetic difference replays and a real
one collides, and its internal keys are fixed size so the public 160-byte
operation-key limit is untouched. a line with
no actionable target writes no empty revision and still reads back the
server-owned currency with revision zero. Targets are soft preferences: none of
them removes a candidate, which stays reserved for demonstrated technical
contradiction.

**External supply candidates (Fase B2 cut 5, 2026-08-17 — in the working tree,
tested locally, NOT deployed).** `get_supply_need_external_candidates_v1` is the
first server-owned read that carries one `SupplyNeed` from its governing
technical interpretation and ATP state into historical supplier alternatives.
It calls `supply_need_stock_bundle_internal_v1` exactly once. If a known internal
alternative covers the requested quantity and no operator has recorded why it
is unsuitable, the read raises `P0001 stock_first_required` before scoring; an
empty list must never let a UI describe that case as “no suppliers”. Closed,
unresolved, refinement, technical-conflict, no-eligible-product, no-history and
excessive-fanout states remain distinct because they require different next
actions. Historical purchase evidence never claims current supplier
availability.

**Need-scoped supplier portal search (2026-08-28).** Supplier history and a
live portal lookup remain different evidence. The historical supplier row may
search the open `supply_need` only through a provider-specific
`need_search_url_template`; it must never substitute the global low-stock
`supplier_availability_targets_v1` sweep. An exact catalog product keeps the
separate code/SKU probe. For an unresolved need, `category_id` resolves the
authoritative `SpecTemplate`; its `technical_family`, field definitions and the
already validated typed predicates become the request contract. The provider's
versioned `need_search_adapter` then supplies its search vocabulary, optional
native navigation, result columns, value aliases and observed composite
patterns. A provider-wide word search may be enabled only by the reviewed
`generic_family_search` capability. It requires the durable category and
technical family, derives the family head from the canonical taxonomy, tries
that head plus one compact typed identity predicate first, and falls back to
the head alone only when the narrower query yields no non-conflicting
candidate. Product names and SKUs never become need-search terms. The portal
returns catalog rows, and the shared identity extractor
plus deterministic predicate evaluator eliminate explicit contradictions
before ranking. `exact` requires every requested predicate to be visible in
the structured columns or supplier text; an omitted measurement remains
`possible`. The durable
`supplier_need_portal_searches` record is tenant-, supplier- and need-scoped,
so revisiting another need cannot inherit the answer. RBX exposes catalog
presence and price but not quantity, therefore this result never claims live
units or stock availability.

This capability is adapter-backed, not a universal promise about arbitrary
websites. The runner and matcher contain no supplier-hostname or product-family
branch: a new explicit route/provider-wide word-search is enabled by a reviewed
adapter row, while a missing or malformed capability fails closed and the
action is not offered. RBX's legacy empty-result JavaScript alert is
acknowledged only for its exact known phrase and origin and becomes
`no_matches`; all other JavaScript alerts remain visible. For
RBX the configured `bottom_bracket` family navigates the native `TRANSMISION Y
PARTES > MOTOR (MOVIMIENTO CENTRAL)` category and maps the catalog's composite
`ancho x largo` notation to its two registered spec keys. The legacy
catalog requires an authenticated customer session. Its logged-out state does
not redirect: `Sesion:` is empty and the price query fails near `=`. Both
signals are classified as `session_expired` before any result is interpreted.
The modern RBX login page ultimately submits to the supplier's HTTP legacy
endpoint, so the ERP may prefill but must not silently submit credentials over
that downgrade; the operator re-establishes the portal session explicitly and
then retries the need search.

Candidate identity remains product + supplier + currency. The orchestrator
resolves the complete historical candidate set for every non-conflicting
eligible product in one view read, then calls the shared scoring kernel once and
scores before reranking, splitting or pagination. A server-owned fanout ceiling
protects the analysis budget. Strong/weak/no-criteria candidates are actionable;
technically unverified ones remain visible in a separately counted and paged
lane. This preserves access to plausible alternatives without presenting an
unknown ficha result as compatibility.

Commercial targets only rerank. Preferred brand, landed-cost ceiling and gross
margin floor contribute only when their evidence is known; `gama` is already
owned by the kernel and is not counted twice. With no known signal, the legacy
score is returned exactly. With known signals, the blend is 75% kernel and 25%
their mean, ordered at full precision before the public number is rounded.
Currency mismatch has no FX fallback. Landed cost, projected profit and margin
are not considered comparable unless purchase cost and catalog price share a
currency and freight evidence is `complete` or `none`; incomplete freight makes
the economic signal unknown rather than optimistic. This cut changes neither
bike truth, ficha authority, visit diagnosis nor stock. Its focused database
regressions pass 110/110, and the seven-file supply suite passes 439/439; the
entire migration chain remains undeployed at this checkpoint.

**Client decision coherence (Fase B2 cut 6, 2026-08-17 — in the working tree,
tested locally, NOT deployed).** The purchasing workspace consumes the stock
resolution, commercial target and external-candidate envelopes as one decision,
but it does not pretend they were one database snapshot. It commits them to the
visible state only when need identity, need version, supply state, technical
revision and commercial revision agree. A mismatch is a recoverable concurrency
conflict; an initial conflict owns one reload notice, while an incremental
conflict preserves the last coherent decision. A generic initial read failure
owns one dedicated failure surface. Neither condition may fall through to an
empty-history conclusion or an identity-confirmation action, because no coherent
evidence was committed.

`stock_first_required` is accepted as a workflow state only when the stock
resolution already read by the client independently corroborates blocking
coverage and a closed external lane. Otherwise the two reads describe different
moments and the client reloads. Technical compatibility is always derived from
the server-authored `matchState`; purchase/freight evidence quality remains a
separate economic axis and can never promote an unverified technical match to
compatible. Stock, supplier and target commands are optimistic, and a failed
command preserves the last coherent read while exposing its own retry path.
The focused client suite passes 231/231 tests, but this does not constitute a
production smoke: migrations `20260817150000` through `20260817220000` remain
undeployed at this checkpoint.

This addition strengthens the existing backbone without moving facts between
its technical layers:

- `bike_catalog` and `bike_profiles.technical_profile.values` still own durable
  baseline technical truth;
- `mechanic_job_bikes.diagnosis_sheet_data` still owns visit findings;
- ficha fields in `product_spec_values` remain the authority used to interpret
  and filter a requested part;
- `mechanic_job_items` still represents billable/executed work, not unmet
  demand; and
- bike memory remains derived from confirmed profile, diagnosis and executed
  work, never from an unconfirmed supply description.

The purchasing workspace can use the need's workshop provenance as fitment
context, but it must keep request compliance distinct from compatibility. It
may ask a schema-derived clarification when one phrase or measurement admits
materially different technical meanings; it must not encode per-product
branches such as a dedicated spoke workflow.

The first purchasing-driven extension of the product ficha backbone is the
system `tire` template. It reuses canonical `wheel_size` and adds filterable
`tire_width_in`, `tire_width_mm`, `tire_etrto`, `tire_bead_type` and
`tire_tubeless_ready` facts. The exact active category
`Componentes / Ruedas / Neumáticos` maps to that template for every tenant that
owns it. Existing commercial names are deliberately not backfilled into
`product_spec_values`: until an operator or an authoritative import confirms a
fact, schema inspection must report zero coverage and the assistant must offer
a broader search instead of claiming that a range or fitment was proven.

The production AI runtime consumes this backbone through the governed
`inspect_inventory_schema`, `search_inventory`,
`rank_purchase_candidates` and `build_purchase_scenarios` tools. Schema and
catalog references exposed to the model remain opaque; the server resolves
them to tenant-scoped product IDs, ATP, ficha predicates and purchase evidence.
Every advertised purchasing tool must also exist in the durable receipt
contract. A ranked supplier candidate hash is evidence for one calculation,
not product identity; receipts and navigation use the exact canonical product
UUID. This keeps flexible model planning separate from authoritative identity,
fitment, economics and writes.

A local or emergency purchase opened from this workspace remains a canonical
purchase document. `purchase_invoices.source_document_kind` cites the
server-owned `purchase_source_document_kinds` vocabulary; a boleta, ticket,
no-tax document or other direct evidence skips the fictional supplier-send
step but does not bypass confirmation, receiving or payment ownership. The
seeded line carries the exact need through
`purchase_invoice_lines.source_need_id`, whose composite tenant FK and
immutable trigger guard preserve provenance after normalization. This link does
not transition `supply_needs`, receive stock, pay the supplier or post
accounting implicitly. Those remain separate explicit commands. An unresolved
description stays reviewable; a confirmed product remains a canonical product
link. Locality is also explicit supplier-relationship evidence through
`local_workshop` / `emergency_local`; no legacy supplier default or document
kind silently creates that assignment. Merchandise bought for resale or a
workshop job is therefore never hidden in a generic expense note.

## Invoice-linked inventory integrity (current rule)

- A posted sales invoice item edit must replace the previously posted inventory snapshot atomically; leaving an invoice confirmed/paid is not a reason to ignore product or quantity changes.
- Price, tax, cost, notes, and line-order-only edits must not create stock reversal/reapply noise.
- Automatic invoice restore/reapply functions must suppress the generic manual-adjustment trigger so invoice activity never appears as `Ajuste Manual`.
- The shared inventory/accounting trace kernel records one operation root per invoice action and connects its ordered checkpoints, persisted movement balances, actor, source document, and journal entries. This schema was deployed to production on 2026-07-10.
- Invoice/payment trace context is row-scoped, not merely transaction-scoped. `20260716020000_repair_nested_invoice_trace_context.sql` wraps every traced invoice/payment row in ordered push/capture/activate/restore frames because PostgreSQL queues multi-row `AFTER` triggers after all `BEFORE` rows. The alphabetical trigger names are a database contract: business effects must run only after the row context is activated, completion must target that row's exact operation identity, and restoration must return to the proven parent. A nested invoice that reuses its parent must never complete or clear that parent.
- The primary stock history is a continuous posting ledger ordered by `stock_movements.created_at, id`, anchored to current product stock. Every row must satisfy `Inicial + Cambio = Final`, and every older row's `Final` must equal the newer row's `Inicial` directly above it. Effective document dates and original source balances remain separate audit evidence.
- New movement details must resolve `operation_id` through `inventory_accounting_operation_trace_view` to show the exact document action, old/new status, actor, checkpoints, stock effects, and journals. Legacy movements with no operation ID must say that the historical trigger was not recorded; correlations must never be presented as proven actions.
- Posted sales and purchase invoices cannot be deleted. Drafts may be deleted. Any legacy invoice/payment journal replacement must first persist its full header and all journal lines in `journal_supersession_evidence` and connect that evidence to the source operation's `journal_reversed` checkpoint.

## Purchase custody, returns, and credit-note ownership (deployed inactive path)

- Supplier invoice/accounting state, payment settlement, physical receipt, supplier return, and credit note are separate documents. No status transition may silently stand in for another event.
- The disabled-by-default receipt kernel owns accepted physical quantity. It supports partial receipts, keeps damaged/rejected/short quantities out of available stock, and maps one purchased set line to each exact component movement without stocking the set header.
- A supplier return owns only quantity physically shipped back. Each return movement points to its original receipt movement; partial and cumulative quantities cannot exceed the accepted receipt quantity.
- Supplier returns do not alter the invoice, payment, AP, or tax balance. Those effects require a separately approved purchase credit note. The physical return reclassifies inventory value to a supplier claim; the linked credit note clears that claim without crediting inventory twice.
- Voids append linked reversal movements and preserve the original documents. A receipt with a posted downstream return cannot be voided until the return is voided.
- Customer returns are separate from sales credit notes. Inspected restock reverses COGS into available inventory; quarantine holds valued inventory outside available stock; release or scrap resolves it with a linked reclassification. The financial credit owns AR/revenue/tax and must not duplicate inventory/COGS.
- Sales and purchase credit notes enforce original-document and cumulative line limits, balanced journals, explicit reason, idempotency, and append-only void. They are internal accounting documents until an approved SII DTE integration issues the official tax document.
- These commands and tables were installed in production on 2026-07-11. The verified web client and Windows build 37 are published. Viñabike sales returns and both credit-note families are enforced; purchase receipt remains `shadow` so receipt-capable older clients are not blocked. Activation created zero business documents or ledger rows.
- Guided UI covers receipt, supplier return, customer return/disposition, quarantine resolution, and both credit-note families. Compatibility guards preserve old-client receiving while disabled and block that writer before stock effects once the tenant is explicitly enforced.
- Receipt `shadow` mode is now measurable: every legacy status-to-received transition appends actor/invoice/transaction evidence linked to the invoice trace operation without changing routing. A legacy event resets the enforcement observation window.
- POS and Quick Sale delegate stock ownership to the sales invoice and now use one atomic invoice-plus-split-payment command with a checkout idempotency key; Quick Sale retains `quick_sale` as its distinct trace channel.
- Online orders also delegate stock/accounting ownership exclusively to the sales invoice. Manual transfer confirmation locks order then invoice, requires a bank reference/effective date, posts one whole-CLP payment, and connects its parent operation to invoice/payment children; concurrent replay returns that same payment. Unpaid cancellation preserves the order-to-invoice link and records a parent operation connected to the invoice-owned reversal; it never records a cash refund. Paid orders must use Correcciones (return, credit note, and separately evidenced refund). Historical link gaps must not be auto-repaired.
- Professional ERP ownership rule: `mechanic_jobs` is the operational/reservation document; its linked `sales_invoices` row is the exclusive owner of on-hand stock, revenue, COGS, receivable, and payment posting. Job status changes must not independently post those ledgers.
- Live production inspection on 2026-07-10 found 398 jobs, 396 linked invoices, zero persisted `mechanic_job:<id>` stock movements, and zero `mechanic_jobs` revenue journals. The legacy job posting helpers remain dangerous because they are `SECURITY DEFINER`; direct client execution must be revoked and any future attempt observed/blocked by the ownership control.
- The existing job restore helper deletes original OUT movement rows. It is not an acceptable future posting path; corrections must use append-only linked reversals.
- Stock needed before invoicing belongs in a reservation/available-to-promise layer. Online checkout now implements that contract in `online_order_inventory_reservations`: tracked products and set components reduce online availability without reducing on-hand stock or posting COGS/revenue; services and non-tracked products never invent a physical reservation.
- Posting the linked sales invoice converts each online reservation through `active -> consuming -> consumed` in the same transaction as its exact negative stock movements. The consumed projection retains those movement UUIDs and an append-only event trail. A posted Mercado Pago invoice created inside a nested payment trigger may defer only the zero-movement insert phase; `process_online_order` then runs the same reconciliation kernel strictly after its internal stock write, so partial or missing consumption still aborts the transaction.
- Unpaid cancellation and expiry terminalize the commitment as `released` or `expired` without a stock movement. POS, manual adjustments, catalog availability, set-recipe edits, and later checkouts all respect the live reserved floor; failed or ambiguous payment acknowledgements replay durable order/reservation identities instead of reserving or consuming twice.
- The original 2026-07-10 reconciliation had 117 legacy linked-invoice product
  variances across 82 jobs. On 2026-07-15 the one fully proven FV-00809 pedal
  gap was repaired through a traced append-only movement. A refined audit of
  current paid invoice truth now has 114 review candidates across 68 jobs (90
  invoice-only, 23 movement-only, one quantity mismatch). The remainder stays
  `legacy_unresolved`; controls must never bulk-backfill it implicitly.
- The workshop ownership control was deployed in shadow mode on 2026-07-10. No enforcement setting was inserted, all 398 current jobs evaluated compliant, and the exact inventory/accounting baseline remained unchanged. Enforce mode requires a separate reviewed activation after observation.
