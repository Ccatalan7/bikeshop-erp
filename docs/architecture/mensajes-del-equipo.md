# Mensajes del equipo

El dueño, 2026-12-29: «quiero hablarle directo al usuario de [un mecánico]… que le lleguen las
notificaciones directamente a él… necesito que esté atento». A quién le suena:
`20261231043000` a `20261231045000`, encendido. La bandeja del equipo, lo que espera respuesta y
«Por pedir»: `20261231046000` a `20261231048000` y `20261231214000`, con el interruptor
`company_settings.team_chat_mode` (`on`; sin fila, apagado).

## Qué pasaba

Los chats internos existían y casi nadie los usaba: seis mensajes en meses. Medido ese día:

- A un mecánico con iPhone no le sonaba nada. Entraba al ERP por Safari, y un iPhone sólo deja
  avisar a la página agregada a la pantalla de inicio y abierta desde su ícono. En una pestaña de
  Safari `Notification` ni siquiera existe, así que la app no le ofrecía nada, y a quien le
  escribía tampoco se le decía.
- Un mensaje escrito con el taller cerrado se quedaba mudo para siempre. A quien no lleva la
  contabilidad los avisos le suenan sólo con el taller abierto (dueño, 2026-12-26): la función
  buscaba un aparato que pudiera sonar a esa hora, no había, y ahí terminaba. El dueño escribe con
  cinco horas de diferencia.

## Cómo sale un mensaje, y qué se lee

**Sale una vez y en orden** (`MessageOutbox`, 2026-12-31). Queda guardado en el teléfono antes de salir y
se manda de a uno por chat, con la misma llave (`client_message_id`) hasta que el servidor contesta. La
base tiene un índice único por esa llave, así que repetirlo no lo duplica. Antes la app dejaba de insistir
a los segundos y lo escrito volvía a la caja aunque hubiera llegado: tocar «enviar» otra vez lo repetía.

- La caja queda libre al tocar «enviar». Si pasa un segundo sin respuesta sale un reloj, «Enviando».
- Con la app cerrada a medio camino, sale al volver a abrirla. Lo de hace más de un día no sale solo:
  vuelve como «Quedó sin enviar».
- Si el servidor lo rechaza, vuelve a la caja, o a una franja con el motivo si ya se escribía otra cosa.

**Cada señal lee sólo lo que cambió** (`MessagingService.readMessagingSignal`, también en los chats con
clientes y proveedores):

| La base avisa | Se lee |
|---|---|
| Llegó o salió un mensaje | Su fila en la lista, en una pregunta (`inbox_changes_v1`). El mensaje, si ese chat está abierto o si este computador puede avisarlo; el que sale del taller y el del chat a la vista no se avisan |
| Avanzó un visto | Nada: la señal trae el estado. Se lee si falló, porque ahí viene el motivo, y al aceptarlo WhatsApp, que trae su número |
| Alguien leyó el chat | Con un cliente, nada: la señal trae hasta qué mensaje (`read_through`). Del equipo, los vistos |
| Cambió un trabajo o una factura | La franja del trabajo, si es de ese chat |
| Sólo se movió la hora del chat | No avisa: ya avisó el mensaje |

Un aviso se puede perder. Al volver la conexión se lee la lista y los últimos 40 del chat abierto, y al abrir
un chat, lo último entero. Con la conexión viva, el número del mensaje delata al que falta: si un visto o una
lectura habla de uno más nuevo que el último de la lista, se pregunta. La segunda vez que se corta en cinco
minutos, la lista espera hasta 90 segundos; el chat abierto, no.

Lecturas de un WhatsApp en un aparato con el ERP abierto (`one_whatsapp_reads_test.dart` las cuenta con las
señales de la base; «antes» es la mediana medida el 2026-12-31):

| | Antes | Ahora |
|---|---|---|
| Entra, con ese chat abierto | 17 | 3 |
| Sale, con ese chat abierto | 21 | 4, con el envío |
| Entra, en los demás | 7 | 2 |
| Sale, en los demás | 11 | 1 |

Si el mensaje trae algo del trabajo (un aviso, una tarjeta, un botón), dos más por la franja: 161 de 654 en
dos semanas.

Medido el 2026-12-31 con mensajes reales: 0,1 s en guardarse desde Chile (0,2 a 0,4 desde fuera, que es
distancia), medio segundo en verse en la otra pantalla, 0,7 a 1 s en salir el aviso (1,8 con la función
recién despierta) y 1,1 s en quedar visto con el chat abierto.

## A quién le suena

`team_people_v1()` lo dice para todo el equipo: `rings` es `now`, `opening` (con `rings_at`) o `no`
(con `why`). Lo ven quien escribe y el que mira el chat; no dice a qué hora entró cada uno, que es
de quien lleva la asistencia.

| Cuándo | Le suena |
|---|---|
| Lleva la contabilidad | A toda hora |
| Taller abierto | Sí |
| Cerrado, pero marcó su entrada | Sí: está trabajando. Sólo los mensajes del equipo; los demás avisos esperan |
| Cerrado, pero escribió en un chat del equipo hace menos de una hora | Sí, igual: está ahí esperando la respuesta (`team_person_talking_internal`, `20261231860000`) |
| Cerrado | Al abrir, o cuando marque su entrada si llega antes. Antes de eso no le llega nada, ni sin sonido |
| Cerrado, y quien escribe toca «Avisar ahora» | Al tiro, y lo que se le escriba en los diez minutos que siguen (`team_ring_now_v1`, `20261231870000`). Lo ve quien lleva la contabilidad |
| Ningún teléfono con avisos | No, y se dice qué falta: el ícono, activarlos, o están bloqueados |
| Los apagó en la Configuración de su teléfono | No, y se dice en cuál. Los demás avisos le llegan si apagó sólo los mensajes |

El dueño de «a quién le suena ahora» es `notice_devices_internal`. `notice_devices_v1` (los avisos de
siempre) y `team_message_devices_v1` (los mensajes del equipo) sólo le preguntan.

El 31 de diciembre de 2026 un mecánico contestó desde su casa once minutos después de cerrar, y la
respuesta del dueño iba a llegarle dos días después. Bajo el mensaje decía «Le suena el sábado a las
10:30», y el dueño entendió que el aviso llegaba igual, sin sonido. Por eso ahora dice «Aviso el sábado
a las 10:30» y tiene al lado «Avisar ahora».

Lo que él entendió —que llegue al tiro sin sonido y suene al abrir— sería mejor de partida y falta
probarlo (R-394): una página puede pedir `silent` desde Safari 16.6 según
[MDN](https://developer.mozilla.org/docs/Web/API/Notification/silent), pero nadie lo ha visto en un iPhone
con el ERP en la pantalla de inicio. Si el teléfono no lo respeta, un mensaje escrito de noche despierta a
la persona.

## El que no pudo sonar, espera

`team_message_notices` tiene una fila por mensaje y por quien lo recibe: cuándo se le avisó
(`rang_at`), cuándo lo vio (`seen_at`) y si espera (`waits`).

- La anota un disparador al guardar el mensaje. Si falla, el mensaje se guarda igual.
- El trabajador `team_messages` de la pasada de cada minuto lo manda una vez y junto con los demás de
  esa persona: al abrir, al marcar su entrada o al activar los avisos, también si los había apagado
  en su teléfono (`user_fcm_tokens.turned_off`). Lo despiertan esas tres cosas.
- Lo que ya vio no suena. Lo de hace más de una semana, tampoco. Un intento que no llegó a ningún
  aparato se repite a los cinco minutos, tres veces en total.
- El que salió al escribirlo tiene dos minutos para contestar que sonó (`20261231840000`). Si no contesta,
  se pide como los que esperan: la llamada de la base a la función no se repite sola, y si se perdía el
  mensaje quedaba mudo sin que nadie lo supiera.
- `seen_at` es la hora en que lo vio. `conversation_participants.last_read_at` no sirve para eso:
  guarda la hora del mensaje.
- 201 de Apple o de Google quiere decir «lo recibí», no «sonó». Por eso en la app se escribe «Aviso
  enviado», y la única prueba de que suena es que la persona toque uno. `web_push_devices.proved_at` guarda
  la última vez que tocó cualquiera: la dirección que abre un aviso lleva `aviso=1` y la página se la saca
  al partir (`takeNoticeMark`). Hasta el 2026-12-31 lo anotaba sólo el aviso de prueba.

## El aviso trae todo lo que falta por leer

Uno por conversación: cerrado muestra el último mensaje y, al abrirlo, los nuevos hacia atrás. En
Android lo dibuja el teléfono; en un navegador va en palabras. Lo que la persona lee en el computador
sale también de su teléfono. Ahí mismo se contesta y se marca leído; contestar una pregunta desde el
aviso la contesta igual que en el chat. Cómo funciona: `docs/NOTIFICATION_IMPLEMENTATION.md` §1.10 y §1.11.

## Una nota de voz se lee

El dueño dicta casi todo, y largo. Lo que dice una nota de voz queda escrito bajo la nota, en la lista
y en el aviso: la función espera la transcripción hasta quince segundos antes de avisar (suele demorar
cinco), y si no llega avisa igual, «🎤 Audio». Un mensaje escrito va al aviso casi entero (500 letras;
a los clientes, 120). La transcripción es la misma de los clientes (`message_transcripts`), con su
interruptor `audio_transcripts_mode`; en el chat de la página del cliente sigue sin mostrarse.

La función contesta al tiro y sigue por detrás. La base corta a los cinco segundos y manda los avisos por
tandas: mientras una nota esperaba su texto, no salía ningún otro. Si la persona la leyó en ese rato no le
suena, y si detrás se escribió algo, el aviso muestra lo último.

## Lo que espera respuesta

En el chat del taller dos personas contestaban con la misma cara: una pregunta quedó sin respuesta
porque quien la hizo se fue, otro siguió la conversación y el visto lo marcaba el computador. En un
chat directo:

- **Una pregunta espera hasta que esa persona la contesta** (`team_questions`). «Espera respuesta»
  viene puesto si lo escrito pregunta, se ve antes de enviar y se saca con un toque. Quien escribe
  manda (`metadata.awaits_reply`); si no lo dijo —una nota de voz, una foto, una versión anterior— lo
  dicen sus palabras. El patrón es uno solo, en `team_asks.dart` y en `team_asks_internal`;
  `test/unit/team_asks_test.dart` revisa que sigan iguales.
- **La caja de quien debe contestar parte citando la más antigua**, y lo que escriba la contesta. Se
  suelta con la ✕. «Lo reviso», «Estoy atendiendo» y preguntar de vuelta («¿cuál?») no la contestan.
  Quien preguntó puede decir «Ya no espera respuesta» o «Falta».
- **Lo que se escribe desde una versión anterior** no cita: contesta la más antigua que le espera a esa
  persona. Sin eso quedaba «sin contestar» para siempre.
- **Vuelve a sonar una vez**, a los diez minutos, si no dijo que viene.
- **«Aviso enviado» y «Visto»** van bajo el último que vio y bajo el último: en cada uno sería repetir.
- **En «Hoy»**, una fila por compañero: «[nombre] · 2 por contestar», con lo que lleva más tiempo
  esperando y «Contestar» (`TodayAsksMe`).

## De cuál bici se habla

Con «#», o desde «Agregar al mensaje», se cita un trabajo, una bici, un producto o un cliente: la misma
búsqueda del asistente (`assistant_reference_search_v1`), con los trabajos primero y cada uno con su foto.
Va en `metadata.about` (`kind`, `id`, `label`). El mensaje, la lista, la pregunta y el aviso parten por su
nombre: «Crown verde · ¿Quedó lista?».

La tarjeta la arma la base con los permisos de quien mira (`team_cards_v1`): un trabajo se llama por su
bici, no por su número. A una foto o una nota de voz se le pone apenas sale (`team_about_v1`).

## «Hay que pedir…» queda por pedir

Un mensaje que dice «hay que pedirle dos cámaras» ofrece anotarlo, y en el menú de cualquier mensaje está
«Anotar por pedir». Parte buscando en el catálogo lo que dijo el mensaje, con su cantidad, en el trabajo
que cita; si no cita ninguno, se elige.

Queda en los repuestos de ese trabajo (`supply_needs`, `job-parts-contract.md`), como cualquiera: se une a
su pedido, avanza y se corrige ahí. `team_message_needs` guarda de qué mensaje salió y quién lo anotó, y el
mensaje muestra después en qué va. Tocar dos veces, o que lo anoten los dos, no lo pide dos veces.

## Preguntar desde una fila de «Hoy»

A quien tiene la cosa se le pregunta desde su cara en la lista o al final de su ficha; si no la tiene
nadie, a quien está. Es un mensaje del chat de los dos, con esa cosa citada, y siempre espera respuesta.
La respuesta queda en la fila:

- **A quien preguntó** la fila le sube a la vista aunque la tenga otro, con lo que le contestaron, hasta
  que toca «Entendido». En la de un trabajo, «Avisarle al cliente» deja el mensaje escrito en su chat, sin
  enviar.
- **A los demás** les sale al abrir la fila: qué se preguntó, quién y qué dijo. La ve quien ve esa fila.
- **Quien debe contestar** lo hace ahí mismo, o en el chat: es la misma pregunta.

`today_asks` guarda de cuál cosa salió. Se reconoce por lo que es (`thing.subject`), no por su llave: la
misma bici pasa por varias en un día. El título y quién la ve los pone la base desde lo que «Hoy» mostró
(`agent_today_items`), no la app.

## «Desde las 14:10»

Arriba de «Hoy», una línea con lo que pasó desde la última vez que esa persona la miró: lo que entró (sólo
a quien lleva la contabilidad), las bicis terminadas, las cajas ingresadas y si vinieron completas, los
chats que contestó Claude y lo que quedó de hacerse y no salió. Se abre; si no pasó nada, no está, y a los
45 minutos de haber vuelto ya no se repite (`today_since_v1`).

- **Mirar es usar la pantalla.** El computador del taller tiene «Hoy» abierto todo el día: cuenta sólo
  mientras alguien mueve el mouse o toca, y quince minutos sin eso es haber dejado de mirar. Si se abre
  solo, de noche, tampoco cuenta.
- **Quién terminó una bici** se dice sólo si se sabe: quien la tenía asignada, o quien la movió desde su
  celular. Movida en el computador con más gente adentro va sin nombre, porque la cuenta es de uno y el
  computador es de todos. Al 29 de diciembre de 2026 todas las de los últimos diez días van sin nombre.
- **Un pago de otro día anotado hoy** no es plata que entró.

## En el computador del taller

Lo que le escriben a alguien está en su celular. Si la cuenta abierta es de alguien que ya marcó su
salida y hay otra persona en el taller (`shop_person_here_v1`, `TeamDesk`), sus chats del equipo se
tapan, no cuentan como vistos, no salen en «Hoy» y sus mensajes no suenan ni se muestran en ese
computador. A los chats de clientes no les pasa nada.

## Probarlo sin encenderlo

La app de prueba, con una cuenta que administra el taller, lo ve con los datos de verdad
(`trying_new_things_internal`, `docs/development/AGENT_VISUAL_WORKFLOW.md`). Lo que se pregunta desde ahí
queda anotado aunque el otro lo tenga apagado, y su respuesta lo contesta. No vuelve a sonar: ese reloj
no tiene encabezados.

**Al encenderlo** (`team_chat_mode = on`): sacar `isBeingTried` de «Equipo» en
`toolbar_tool_presentation.dart`, rehacer el mapa del asistente (`erp_screens_for_the_assistant_test`) y
poner en la guía de uso lo que cambia. Mientras esté apagado, el asistente no nombra una herramienta que
nadie ve.

## Los avisos en un iPhone, paso a paso

`/settings/avisos` (`NoticesHerePage`) muestra lo que falta en ese teléfono, con los dibujos de iOS:
agregar la página a Inicio, activar los avisos y tocar el de prueba. Se abre sola la primera vez que
alguien entra desde el ícono, desde la píldora «Este iPhone no suena» y desde Configuración ›
Notificaciones. Quien escribe tiene el enlace en el chat («Copiar enlace»). «Ahora no» dura ese día, o
hasta que un compañero le escriba.

Dónde está «Compartir» depende de la versión de Safari, que se lee de `Version/`: desde Safari 26 el
«iPhone OS» del agente quedó congelado en 18.

| Safari | «Compartir» | Al agregar |
|---|---|---|
| Hasta 18 | Abajo, al centro | — |
| 26 | En los tres puntos, abajo a la derecha | «Abrir como app web», prendido |
| 27 | En el menú, a la izquierda de la dirección | «Abrir como app web», prendido |

Con «Abrir como app web» apagado queda un enlace que abre Safari: el ícono está, y los avisos no
llegan. El ícono guarda su sesión aparte de la de Safari: hay que entrar de nuevo, y por eso los campos
de la entrada le dicen al teléfono qué son (`AutofillHints`).

Un iPhone con iOS 18.4 o más muestra el aviso sin ayuda de la página (Declarative Web Push). Va con
`mutable` para que `notices-sw.js` saque antes el anterior de ese chat, que un iPhone no reemplaza por su
etiqueta (WebKit 258922); si la página no contesta, el iPhone lo muestra igual. La firma con que se presenta
el servidor se usa una hora, porque Apple pide no renovarla más seguido.

Fuentes: Apple, [agregar un sitio como app](https://support.apple.com/es-lamr/guide/iphone/iphea86e5236/ios)
(las versiones 26 y 27 tienen pasos distintos) y
[avisos web](https://developer.apple.com/documentation/usernotifications/sending-web-push-notifications-in-web-apps-and-browsers);
WebKit, [avisos en la pantalla de inicio](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/),
[Declarative Web Push](https://webkit.org/blog/16535/meet-declarative-web-push/) y
[Safari 26](https://webkit.org/blog/17333/webkit-features-in-safari-26-0/).

## Las piezas

| Qué | Dónde |
|---|---|
| Quién está y a quién le suena | `TeamPeople` (`lib/modules/messaging/services/team_people.dart`) |
| La línea bajo el nombre y la franja «no recibe avisos» | `TeamRingLine` y `TeamSilentStrip` en `ChatWindow`, sólo en un chat directo del equipo |
| La cara | `TeamFace`: su foto o su inicial; el punto dice que está en el taller |
| Que salga una vez, en orden, y al volver la conexión | `MessageOutbox` (`message_outbox.dart`); lo usa `MessagingService.sendMessage` y lo retoma `ChatProvider` al entrar |
| Leer sólo lo que cambió | `MessagingService.openChatStream`, `TeamChats.changed` |
| Los avisos del navegador | `WebNotices`, `WebNoticesPrompt`, `NoticesHerePage`, `web/notices-sw.js` |
| Mandarlos | `push-notification/team_message_push.ts`, a quienes dice `message_audience.ts`; lo que esperaba llega como `TEAM_MESSAGES`. Lo que falta por leer lo pone `chat_message_push.ts` con `chat_notice_v1` |
| Las preguntas, los vistos y la bandeja | `TeamChats` (`team_chat_v1`, `team_inbox_v1`, `team_question_v1`); se leen de nuevo con la señal en vivo de los chats |
| La bandeja «Equipo» | `TeamInboxList` y `QuickTeamMessagesPanel` en la barra derecha; en el teléfono, la primera pestaña de Mensajes. Los chats del equipo salen de Mensajería |
| Lo que va en el chat | `ChatWindow` con `_teamChat`: `TeamMessageFoot`, `TeamWaitsSwitch`, `TeamQuickReplies`, `TeamCover` |
| Citar | `cited_records.dart` (el mismo del asistente), `TeamCards`, `TeamAboutCard`, `TeamAboutList` |
| Por pedir | `team_wants.dart`, `TeamNeedRow`, `TeamNeedOffer`, `TeamNeedSheet` sobre `JobPartsNote` |
| Preguntar desde una fila | `TodayAsks` (`today_asks_v1`, `today_ask_v1`, `today_ask_read_v1`), `TodayAskInList` y `TodayAskBox` |
| Lo que pasó mientras no miraba | `TodayLooks` y `TodaySinceBlock` |
| Si quien tiene la sesión ya salió | `TeamDesk`, y `NotificationService.teamMessagesAreElsewhere` para lo que suena |

Pruebas: `supabase/tests/who_hears_a_message.sql`,
`supabase/tests/a_message_waits_until_it_can_ring.sql`,
`supabase/tests/a_team_voice_note_is_read.sql`,
`supabase/tests/a_question_to_a_teammate_waits_for_its_answer.sql`,
`supabase/tests/a_question_said_aloud_waits_too.sql`,
`supabase/tests/what_a_message_says_to_order.sql`,
`supabase/tests/the_test_app_tries_the_team_chat.sql`, `supabase/tests/a_row_asks_who_has_it.sql`,
`supabase/tests/what_happened_since_you_looked.sql`, `test/unit/team_people_test.dart`,
`test/unit/team_asks_test.dart`, `test/unit/team_wants_test.dart`, `test/widget/team_chat_test.dart`,
`test/widget/team_inbox_test.dart`, `test/widget/team_about_test.dart`,
`test/widget/today_asks_me_test.dart`, `test/widget/today_ask_test.dart`,
`test/widget/today_since_test.dart`,
`test/unit/message_outbox_test.dart`, `test/unit/open_chat_stream_test.dart`,
`test/unit/team_message_send_test.dart`,
`test/unit/web_notices_test.dart`, `test/widget/team_ring_line_test.dart`,
`test/widget/notices_here_page_test.dart`, `team_message_push_test.ts`, `message_audience_test.ts`,
`kept_test.ts` y, para lo que falta por leer,
`supabase/tests/a_chat_notice_says_what_is_unread.sql`, `supabase/tests/a_chat_is_answered_from_its_notice.sql`,
`chat_message_push_test.ts` y `chat_notice_answer_test.ts`.

## Orden al publicar

La base primero, después la función y al final la app. Con la base puesta y la función de antes, los
mensajes suenan como sonaban y los que esperan siguen esperando. Con la función nueva y sin la base,
la función pregunta donde siempre.
