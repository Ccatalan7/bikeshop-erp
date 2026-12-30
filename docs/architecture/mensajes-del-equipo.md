# Mensajes del equipo

El dueño, 2026-12-29: «quiero hablarle directo al usuario de [un mecánico]… que le lleguen las
notificaciones directamente a él… necesito que esté atento». Migraciones `20261231043000` a
`20261231045000`.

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

## A quién le suena

`team_people_v1()` lo dice para todo el equipo: `rings` es `now`, `opening` (con `rings_at`) o `no`
(con `why`). Lo ven quien escribe y el que mira el chat; no dice a qué hora entró cada uno, que es
de quien lleva la asistencia.

| Cuándo | Le suena |
|---|---|
| Lleva la contabilidad | A toda hora |
| Taller abierto | Sí |
| Cerrado, pero marcó su entrada | Sí: está trabajando. Sólo los mensajes del equipo; los demás avisos esperan |
| Cerrado | Al abrir, o cuando marque su entrada si llega antes |
| Ningún teléfono con avisos | No, y se dice qué falta: el ícono, activarlos, o están bloqueados |

El dueño de «a quién le suena ahora» es `notice_devices_internal`. `notice_devices_v1` (los avisos de
siempre) y `team_message_devices_v1` (los mensajes del equipo) sólo le preguntan.

## El que no pudo sonar, espera

`team_message_notices` tiene una fila por mensaje y por quien lo recibe: cuándo se le avisó
(`rang_at`), cuándo lo vio (`seen_at`) y si espera (`waits`).

- La anota un disparador al guardar el mensaje. Si falla, el mensaje se guarda igual.
- El trabajador `team_messages` de la pasada de cada minuto lo manda una vez y junto con los demás de
  esa persona: al abrir, al marcar su entrada o al activar los avisos. Lo despiertan esas tres cosas.
- Lo que ya vio no suena. Lo de hace más de una semana, tampoco. Un intento que no llegó a ningún
  aparato se repite a los cinco minutos, tres veces en total.
- `seen_at` es la hora en que lo vio. `conversation_participants.last_read_at` no sirve para eso:
  guarda la hora del mensaje.
- 201 de Apple o de Google quiere decir «lo recibí», no «sonó». Por eso en la app se escribe «Aviso
  enviado», y la única prueba de que suena es que la persona toque uno (`web_push_devices.proved_at`).

## Una nota de voz se lee

El dueño dicta casi todo, y largo. Lo que dice una nota de voz queda escrito bajo la nota, en la lista
y en el aviso: la función espera la transcripción hasta quince segundos antes de avisar (suele demorar
cinco), y si no llega avisa igual, «🎤 Audio». Un mensaje escrito va al aviso casi entero (500 letras;
a los clientes, 120). La transcripción es la misma de los clientes (`message_transcripts`), con su
interruptor `audio_transcripts_mode`; en el chat de la página del cliente sigue sin mostrarse.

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

Un iPhone con iOS 18.4 o más muestra el aviso sin ayuda de la página (Declarative Web Push). El
mensaje va sin `mutable` a propósito: así no depende del service worker. La firma con que se presenta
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
| Los avisos del navegador | `WebNotices`, `WebNoticesPrompt`, `NoticesHerePage`, `web/notices-sw.js` |
| Mandarlos | `push-notification/team_message_push.ts`; lo que esperaba llega como `TEAM_MESSAGES` |

Pruebas: `supabase/tests/who_hears_a_message.sql`,
`supabase/tests/a_message_waits_until_it_can_ring.sql`,
`supabase/tests/a_team_voice_note_is_read.sql`, `test/unit/team_people_test.dart`,
`test/unit/web_notices_test.dart`, `test/widget/team_ring_line_test.dart`,
`test/widget/notices_here_page_test.dart` y `team_message_push_test.ts`.

## Orden al publicar

La base primero, después la función y al final la app. Con la base puesta y la función de antes, los
mensajes suenan como sonaban y los que esperan siguen esperando. Con la función nueva y sin la base,
la función pregunta donde siempre.
