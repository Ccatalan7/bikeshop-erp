# Pasar pendientes y dejar el turno

El dueño, 2026-12-29: «si él espera terminar su turno a cierta hora, podría 10-15 minutos antes…
revisarlo y tener la opción de ir asignando de la lista las tareas para el próximo turno… que le
lleguen de esa misma forma y que el usuario siguiente pueda ver en un panel con un UI elegante como el
que ya tiene el hoy… y la pueda revisar de la misma forma, con el mismo poder».

Qué sale en «Hoy» y en qué orden: [hoy-stock-y-precios.md](hoy-stock-y-precios.md). Qué pasa al tocar
una fila: [hoy-cada-fila.md](hoy-cada-fila.md). Este documento dice de quién es cada cosa, cuánto dura
y cómo se le avisa a quien recibe.

**Por qué.** En 60 días hubo 71 salidas y en 65 había quien siguiera. Quedaban de 6 a 12 cosas de ese
día y el que seguía hacía una de cada tres, sin que nadie le dijera nada. Lo que faltaba no era la
lista, que ya la veía: era lo que sabe quien se va.

## El modelo

1. **Se reparte la fila viva, no una copia.** El título, la plata y el botón salen siempre de la fila de
   ese momento. Nada queda viejo.
2. **La unidad es la cosa y lo que hay que hacerle** (`thing`: esa bici + arreglar, ese chat +
   contestar), no la llave de la fila, que cambia varias veces al día. La misma bici puede tener dos:
   uno la arregla y otro contesta.
3. **Dura un turno.** Lo que no alcanzó vuelve a la lista de todos, dice «quedó de ayer» y conserva su
   nota. Nada se queda pegado a alguien.
4. **Se cierra sola** cuando eso avanza, lo haga quien lo haga.
5. **Nunca bloquea y nunca esconde lo de quien no está.** Sólo se pliega lo de un compañero que está en
   el taller ahora. Y aun así se ve si pide otra cosa que la que le dejaron (escribió el cliente), o si
   tiene hora y ya toca: el reloj control dice que marcó, no que alguien esté mirando
   (`TodayTurn.isDue`, 45 minutos antes).
6. **Una sola verdad para todo**, también para las tareas. El responsable de siempre de una tarea
   (`smart_tasks.assigned_employee_id`) no cambia: el traspaso va encima y al terminar vuelve a él.
7. **La persona no es la cuenta.** En el computador del taller queda abierta la sesión de alguien aunque
   esté otro; manda quien está (`shop_person_at_internal`). En un teléfono, su cuenta. Los permisos son
   siempre los de la cuenta.

No hay informe de «hizo 4 de 6»: nadie sabe quién fue de verdad, y no es para eso.

## La base

| Pieza | Qué es |
|---|---|
| `agent_today_handoffs` | Un traspaso: a quién, para qué día, quién y desde dónde lo dejó, cuándo abrió la hoja y cuándo se avisó. La app pone su `id`: mandarlo dos veces no reparte dos veces |
| `agent_today_assignments` | Una cosa de ese traspaso, con su nota y en qué terminó (`outcome`). Una abierta por cosa y trabajo |
| `agent_today_thing_internal` | Qué cosa es una fila. `turn`: le toca a este turno. `started`: está a medias. `base`: lo que pedía igual debajo de lo que pide ahora |
| `agent_today_held_internal` | Pone en cada fila `assignee` (quién la tiene) o `left` (de quién quedó) |
| `agent_today_settle_held_internal` | Cierra lo que avanzó o cuyo turno terminó, al leer la lista |
| `agent_today_team_internal` | `team`: quién está, a qué hora suele irse (`leaves`), qué días vuelve y a quién le toca lo que deje (`next`) |
| `agent_today_assign_v1`, `agent_today_unassign_v1` | Repartir, y arrepentirse o devolver a todos |
| `today_handoff` en `work_run_internal` | El aviso, en la pasada única de cada minuto |

- **Quién sigue sale de las marcas del reloj control**, no del turno anotado, que nadie mantiene: los
  últimos seis días iguales dicen si viene, a qué hora llega y a qué hora se va. Quien entró hace poco
  cuenta desde su primera marca, y antes de ella se le espera cuando abre. Quien nunca marca recibe «a
  distancia» y no se propone solo. Vacaciones y licencias se respetan.
- **Cada cosa se revisa al dejarla.** Lo que ya se hizo (`gone`), lo que otro tomó mientras tanto
  (`taken`), lo que esa persona no puede abrir (`no_access`) o lo personal (`private`) queda donde
  estaba y se dice. Nunca se pisa en silencio: para pasar algo que ya tiene otro hay que mandar de quién
  se sabía que era (`was`).
- **Si algo de esto falla, «Hoy» sale igual**, sin decir de quién es.

### Quién puede trabajar una tarea (`20261231083000`)

Su responsable, quien la tiene en este turno y, si no es de nadie, cualquiera del equipo
(`smart_task_reach_internal`). La reabre también quien la terminó. Aceptarla o devolverla es sólo de su
responsable. Desde el portal del trabajador, sólo las suyas.

### El aviso (`20261231082000`)

Uno por traspaso, no por cosa. A quien está, dos minutos después de lo último que le dejaron: varias
pasadas de a una llegan juntas, y nunca espera más de diez. A quien viene después, al marcar su entrada
ese día. A quien nunca marca, al tiro, o cuando abre el taller si es para otro día. Lo que se deshizo, lo
que ya se hizo y lo que uno toma para sí no avisa. Va a la campana y al teléfono
(`today_handoff_push.ts`), y abre «Hoy» en la barra derecha (`todayRoute`,
`RightToolbarService.openLink`).

## La app

Todo vive en `lib/modules/tasks/`; en «Hoy» hay sólo los enganches.

| Dónde | Qué se ve |
|---|---|
| «Hoy», desde 20 minutos antes de su hora | Una línea: «Turno hasta 14:00 · Quedan 7 · sigue …» y «Pasar» (`TodayHandoffStrip`) |
| Al lado del equipo, a cualquier hora | El ícono «Pasar pendientes», sólo si hay a quién: otra persona en el taller, o quien manda a distancia. Nunca junto con la línea |
| La hoja (`TodayHandoffPage`) | Lo que está a medias primero, con la nota abierta; lo de hoy ya marcado; a quién y para qué día, en una línea que se abre; **un** botón: «Pasar 7 a …» |
| Reloj control, al marcar la salida (`TodayCheckOutDialog`) | Primero queda registrada la salida; en la misma ventana, la hoja. Si no hay a quién o ya no queda nada, sólo confirma |
| La ficha de una fila, «⋯» › «Pasar a alguien» (`TodayHandoffOne`) | A quién, su nota y el botón |
| Quien recibe (`TodayMine`) | «Para ti» antes que todo, con quién la dejó y la nota, y los botones de siempre |
| Quien las pasó (`TodayOthers`) | «Las tiene otro», una línea por compañero que está |
| Tareas (`QuickTaskPanel`) | Una seña chica en la línea gris: «de …» o «la tiene …». En «Mi bandeja» entran las que le dejaron; en «Equipo», con quien la tiene |

- **Un solo verbo.** Se *pasa* a una persona. «Dejar» en «Hoy» es para otro día («Dejar para mañana»), y
  «repartir» suena a despacho.
- **Cada fila dice qué hay que hacerle**, con lo mismo que después verá quien la recibe («Falta
  enviarlo»), y nombra lo que va con ella («+ Buscar la llave»). La plata sale sólo donde de eso se trata.
- **A la vista, sólo lo que se usa** (dueño, 2026-12-29). La casilla marca y desmarca. Tocar el texto de
  una marcada abre su nota; en el computador un lápiz lo dice bajo el mouse, y un lector de pantalla
  tiene la acción siempre. Los demás y los otros días salen al tocar a quién. Lo que tiene otro y lo de
  con calma van plegados.
- **El orden de la hoja no cambia mientras se elige**, aunque la lista se lea de nuevo. Lo que llega
  nuevo aparece sin marcar.
- **Lo que uno no puede abrir no se le ofrece**: la línea cuenta sólo lo que quien sigue sí puede. Es la
  misma regla con que la lista le muestra cosas (`agent_today_kind_reaches_internal`; una prueba compara
  las dos, rol por rol).

## A la vista en «Hoy»

El dueño, 2026-12-29, sobre la lista ordenada en grupos: «lo único que hiciste fue categorizarla… ¿qué
pasó con poder asignarlos como tareas a otros usuarios…? lo dejaron todo igual». Pasar algo existía, en
«⋯», y por eso para él no existía.

- **La lista manda** (dueño, 2026-12-29: «esos blocks gigantes de cada usuario… se pueden tirar toda la
  info lateralmente. ¿Y por qué están como 5 veces?… la lista queda la chucha para abajo mostrando apenas
  3 opciones»). Se ven de cinco a ocho filas según el alto (`AgentTodayPlan.fitting`); la primera, sobre el
  color de la barra, es una fila más y no una tarjeta grande.
- **El equipo va arriba, en una línea** (`TodayTeamStrip`): cara, nombre, cuántas tiene y, al lado, a qué
  hora llega o hasta cuándo está. Si no cabe pierde detalle antes que otra línea (`TodayPersonChip.widthOf`),
  y después corre hacia el lado; con el mouse, que no corre, pasa a otra línea: el último es quien mira.
  Tocar a alguien deja sólo lo suyo. **Quien manda a distancia no sale**, ni ahí ni al pasar algo
  (`TodayTeam.crew`; dueño: «sácame a mí de la lista»): mira y reparte.
- **Cada fila lleva a la izquierda a quien la tiene** (`TodayHolderButton`); si no es de nadie, su ícono
  en un círculo a rayas. Tocarlo cambia **esa misma fila** por «Asignar a» y las personas
  (`TodayAssignPanel`); no se abre otro bloque. Tocar a una persona ya se la deja, con «Deshacer». La nota
  es un ícono a la derecha del título: entre los nombres se caía sola a otra línea en el teléfono.
- **Apretar largo elige varias**; la barra que las pasa juntas ocupa el lugar de la caja de abajo, y dice
  «puede 1 de 2» si su cuenta no abre alguna.
  Por eso el panel de la cara trae «⋯» al lado de la nota, que abre la ficha en «Más opciones»: en una fila
  que se abre directo («Ingresar», «Contar») mantenerla apretada era lo único que llevaba a «Después» y «No
  corresponde».
- La cara de una persona es una sola en todo el ERP (`lib/shared/widgets/person_face.dart`). Con caras, los
  íconos y el texto de toda la lista parten en su columna (`agentTodayIndentOf`).

### Decirlo

`TodaySayBox`, fija abajo; lo leído se abre encima de ella: una frase escrita o dictada («que Beto llame mañana a Ana por la Trek y que
alguien pida la cadena») se lee como cosas con persona, día, hora y nota. **Antes de guardar se ve cómo
quedaría cada una**, y ahí se cambia o se saca. La lee `today-say` (Claude Haiku, ruta `today_say`), que no
guarda nada.

- Lo que ya está en la lista se reconoce por su llave y se pasa (`agent_today_assign_v1`, origen
  `assistant`); lo demás es una tarea nueva (`smart_task_create_v1`), con la ficha que se nombró.
- La ficha se enlaza sólo si se nombró con dos palabras o un folio, si el buscador trae una sola y si no la
  encontró corrigiendo una letra: «las cámaras donde Rodrigo» enlazaba el trabajo de un cliente que se
  llama igual.
- Sin día dicho, el próximo en que viene esa persona. Un día en que no viene se avisa y se puede guardar.
- Una pregunta no deja nada en la lista: sigue en el asistente, escrita y sin mandar.
- «Deshacer» devuelve lo pasado y cancela las tareas creadas.

### Claude, uno más (`20261231218000`)

En `TodayAssignPanel` va entre las personas, con su estrella y no con una cara (`TodayClaudeChoice`,
`ClaudeFace`): se sabe de una mirada qué hizo él. Aparece sólo en lo que puede armar, un presupuesto sin
líneas o la respuesta a un cliente (`todayClaudeAsk`), y lee la misma nota que leería una persona.

- La fila queda en su lugar: «Claude · armándolo», con su botón ocupado para que nadie lo haga dos veces.
  Lista, dice «Listo para aprobar», en cuánto quedó y cuántas cosas lleva, con «Revisar». Si no pudo vuelve
  como estaba y dice por qué en tres palabras («falta revisarla»). En la franja del equipo: «Claude · 3 / 2
  por aprobar».
- **Nada sale ni queda en el trabajo sin que una persona lo apruebe.** El presupuesto se aprueba en su
  ficha (`AgentTodayClaudeQuote`): se saca lo que no va, y «Enviar por WhatsApp» deja las líneas en el
  trabajo y lo manda por el camino de siempre (`send_job_quote_v1`). En «⋯», dejarlo en el trabajo sin
  enviar, que se deshace mientras nadie lo toque, y «Pedirle un cambio»: se escribe qué cambia y lo arma de
  nuevo con esa nota. La respuesta se aprueba donde se contesta el chat.
- **El precio lo pone la base.** `today-prepare` (Claude Opus, ruta `today_prepare`) elige entre los
  servicios del taller y los repuestos que calzan con esa bici, mirando cómo se cobraron trabajos
  parecidos; un id que no se le ofreció se bota.
- Lo que le faltó saber va en la ficha. Si lo sabe el cliente, «Preguntarle» deja la pregunta escrita en su
  chat, sin mandarla.
- Lo que necesita mirar la bici no lo toma: un «diagnóstico completo» se rechaza, salvo que la nota diga
  qué hacer.
- `today_claude_take_v1` contesta con **todo** lo que Claude tiene, no sólo con lo recién pasado: la app se
  queda con lo suyo (`TodayClaudeTaken.fromMap`), o «Deshacer» le quitaría lo que ya estaba armando.
- `company_settings.today_claude_mode` = `on`; sin fila, apagado. Encendido, también propone las respuestas
  de los chats en sus fichas. Cuesta unos US$ 0,04 cada presupuesto y tarda de 4 a 7 segundos.

Medido antes de encender, con 56 pedidos claros de 75 días contra lo que se cobró: 31 iguales, 20 con un
cambio chico, 4 malos y uno que no pudo. Lo que más cambia es quién pone el repuesto cuando el cliente
escribe «instalación de…»: por eso ahora lo pregunta.

Los recordatorios de retiro no se mandan desde aquí: ya salen solos a los 3, 10 y 30 días de «lista»
(`pickup_reminder`), y se saltan si el cliente está conversando.

## Encender, apagar y medir

`company_settings.today_handoff_mode`: `on`; cualquier otra cosa, apagado. Apagado, cada fila lleva sólo
su `thing` y nadie ve nada. Las versiones instaladas de antes siguen igual en los dos casos.

A las dos semanas de encenderlo:

- salidas con relevo en que se usó: meta, 70 %; con menos de la mitad, se apaga y se rehace;
- pasadas en menos de dos minutos (`opened_at` contra `created_at`): meta, 80 %;
- de **todo** lo que quedaba, cuánto se hizo en el turno siguiente, contra una de cada tres;
- cosas urgentes que esperaron más por estar en la parte de alguien, o trabajo perdido por esto: cero. Con
  un caso confirmado, se apaga.

Y el primer día de alguien nuevo: dos minutos para pasar una sola bici con su nota, sin explicarle nada.
Donde se detenga, ahí está lo que hay que arreglar.

## Trampas

- `tenant_business_date` falla sin nadie conectado, y el cierre del día lee estas filas desde el reloj.
  Aquí la fecha es `(p_now at time zone workshop_time_zone_internal(taller))::date`, y va en el cuerpo:
  lo que se calcula en el `declare` queda fuera del `exception`.
- Que una fila desaparezca no prueba que se hizo. Si una fuente falló (`source_down`), nada se cierra.
- Una tarea depende de quién mira: para cerrarla manda su estado, no si esa persona la ve.
- Una persona nueva sin marcas se proponía antes que una conocida que llega el mismo día: entre dos del
  mismo día, primero la que ya marcó alguna vez.
- `until` salta al cierre apenas alguien se queda de más; la línea del fin de turno mira también
  `leaves`, o desaparecía justo cuando se iba.

Pruebas: `supabase/tests/who_has_each_thing_in_today.sql`, `one_notice_per_handoff.sql`,
`whoever_has_the_task_can_finish_it.sql`, `claude_takes_a_thing.sql`; `test/widget/today_handoff_test.dart`,
`today_claude_test.dart`, `today_faces_test.dart`,
`kiosk_opens_today_test.dart`, `quick_task_panel_tray_test.dart`; `today_handoff_push_test.ts`.
