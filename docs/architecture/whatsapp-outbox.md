# WhatsApp durable acceptance — 2026-09-03

`WhatsAppService` sends identified chat messages through
`enqueue_whatsapp_message_v1`. One transaction authorizes the active staff and
conversation, fixes the recipient/channel, reserves the message identity and
attaches any already-uploaded private media. Repeating the same client key and
body returns that row; changing the body under that key fails.

The first check means **received by Viñabike**, not accepted/delivered/read by
Meta. `queued` cannot outrank a failure, unknown outcome or provider receipt.
`MessageDeliveryIndicator` owns the wording in both inbox and timeline, on all
hosts. Template selection, reviewed preview and the 24-hour-window policy stay
with the existing service; the worker reuses the existing sender's template,
Direct Send, attachment and business-action validation. A window that closes
after acceptance produces a visible refusal, not a silent new template.

After commit, pg_net invokes `whatsapp-deliver` with a random 256-bit single-use
capability; only its hash is retained in the private outbox. The worker uses the
modern injected `SUPABASE_SECRET_KEYS` map, never a copied legacy JWT. It claims
the exact intent and fences the actual message POST. Closing the client does
not interrupt this path. Cron recovers missed dispatches every minute.

An expired pre-send lease is safe to retry (three attempts maximum). A definite
429 refusal also receives bounded backoff. A lost response or an expired
**sending** lease becomes `outcome_unknown` and is never automatically resent.
A late known provider identifier can reconcile the same row without another
POST. Webhook delivery/read evidence remains authoritative. Recovery is kept
off the fast acceptance path to avoid locking old conversation rows there.

A `template` request that names an `attachmentId` (the PDF of
`documento_adjunto_v1`) reserves and binds that private file exactly like a
document and is stored as a `file` row with the template text as its caption;
`whatsapp-send` then accepts only a PDF, uploads it to Meta and builds the
header itself from its catalog, discarding any header the caller sent
(`20260929230000_whatsapp_outbox_document_template.sql`, 2026-09-29).

A workshop notice with a PDF (`taller_presupuesto_pdf_v1`,
`taller_entregada_pdf_v1`, 20261107130000) carries no file: its request names
a one-time `templateDocumentToken`, and `whatsapp-send` redeems it at the
store server (`POST <store_url>/cuenta/aviso.pdf`), checks that the answer is
a PDF, uploads it to Meta and sends the header by id. Without the PDF nothing
reaches Meta.

The ERP keeps such a notice as the document the customer received
(2026-11-10): type `file`, with `filename`, `content_type` and the
`whatsapp_media_id` of the upload, and `whatsapp-media` fetches the PDF by
that id the first time someone opens it. Until that day it was stored as
`text`, so the bubble hid a PDF the customer did get (owner, about PG-00676:
«¿no debería ir adjunto el comprobante de entrega?»). A quote with buttons
stays an `action_request` card and does not show its PDF yet.

**`whatsapp-deliver` bundles its own copy of `whatsapp-send` (2026-11-07).**
The worker imports `handleWhatsAppSend` from `../whatsapp-send/index.ts`, so
the deploy packs that code and the shared catalog into the worker. Deploying
`whatsapp-send` alone changes only the synchronous endpoint: every message
that goes through the outbox, workshop notices included, keeps the old
sender until `whatsapp-deliver` is deployed too. On 2026-11-07 the PDF and
quick-reply sender was live in `whatsapp-send` v151 while the worker still
ran the code from before that day; both are deployed together since. To
check, download the live worker (`functions download whatsapp-deliver`) and
compare its `whatsapp-send/index.ts` with the repository.

**It happened again on 2026-11-19, and now the wrapper refuses it.** The
supplier greeting fix (`metadata.greeting_name_source`) was deployed in
`whatsapp-send` v155 only. The chat sends through the outbox, so the worker
v13 still ran the old normalizer: the preview said «Hola María José», the
supplier got «Hola María», and the stored copy said the same. The note above
was here and the deploy did not read it. `scripts/supabase_cli.sh` now
refuses `functions deploy` of a function that another function imports
(`from "../<name>/…"`) unless the importer goes in the same command
(`functions deploy whatsapp-send whatsapp-deliver --project-ref …`); its
test is `test/scripts/supabase_cli_safety_test.sh`. Since 2026-11-21
(20261121200000) every template the ERP and the base send carries the mark,
customers and workshop notices included: the greeting is resolved before it is
queued, and the stored copy says what arrived. On a fresh
`functions download` the old Docker unpacker panics («Is a directory»): add
`--use-api` and a scratch `--workdir`.

**The sender shortens the greeting, not the database (2026-11-07).** The
database puts the customer's whole name in `{{1}}` and keeps it as the
conversation's contact name; `whatsapp-send` swaps it for the given name when
it sends (`_shared/whatsapp_template_greeting.ts`: «Camila Torres Soto» →
«Camila», «María José Rojas Pérez» → «María José») for every
`template_purpose` in its list — the workshop notices (`workshop_<kind>`),
the review request (`google_review_request`), the attached document and the
supplier messages — and rewrites the leading «Hola …,» of the text the inbox
keeps. In production all 16 notices sent to customers with a surname greeted
by the given name. A new template with a greeting needs its
`template_purpose` in that list, not a second shortener in SQL: on 2026-11-07
one was nearly added to `workshop_notice_dispatch_whatsapp_internal`
(discarded before it was applied) because the rule was written only in a
test description.

The worker updates the accepted message rather than inserting another one.
Audio remains the database-supported `file` type with audio metadata; its
validated private bytes must pass the media upload before the message POST.
Reactions and unidentified legacy callers retain the synchronous endpoint.
Existing installed clients are not switched merely by deploying the worker;
the new acceptance route requires the updated Flutter client.

## Validation and operations

- `just db-test whatsapp_outbox_document_template`: the template with its PDF
  is a `file` row bound to its reservation; without a file it stays `text`; a
  PDF reserved for another chat is refused.
- `just db-test whatsapp_durable_outbox`: staff/tenant/recipient authority,
  idempotency, unforgeable receipts, single claim/send, stale leases and late
  provider reconciliation, with synthetic rollback-only fixtures.
- `whatsapp_outbox_delivery_test.ts`: real shared handler with fake DB/Meta;
  normal acceptance, rejection, ambiguity, stale worker and private audio.
- Dart receipt/state tests and `message_delivery_indicator_test.dart`: honest
  first check and accessible tooltip across light/dark and compact/desktop.
- Sequence-preservation guards cover the four direct client copies and the
  realtime existing-or-server fallback separately. Match complete expressions:
  a prefix-only count mistakes the additional safe fallback for a regression.
- Hosted rollout must use `deploy_migration.sh` with
  `verify_whatsapp_durable_outbox.sql`, then verify the active worker and cron.

No production customer message is sent for testing without an authorized
recipient and text. Production smoke may reject a bogus dispatch capability
and read catalog/queue state without generating an outbound message. Operational
pause is the service-only `whatsapp_outbox_runtime.enabled` switch: accepted
rows remain durable until dispatch is re-enabled; do not delete them to retry.

## Rollout evidence — 2026-09-03

Production migration `20260903220000` is APPLIED with all seven catalog/ACL/
runtime assertions passing; local receipt:
`.tmp/db/migration-receipts/20260903220000.receipt`. The new worker is deployed,
a bogus capability returns HTTP 403, and the scheduled recovery/dispatch job
has a `succeeded` run. No production outbound message was generated by smoke.
Focused checks: 31 pgTAP, 44 Dart unit/contract, 12 indicator widget and 10 Deno
tests passed. Full `dart analyze lib test` reported no errors (existing warnings
and infos remain). The canonical `payroll` debug session accepted hot reload.
This is not a macOS/Android binary publication or proof of a real recipient's
delivery; installed clients retain the previous behavior until updated.

## Revisión independiente — 2026-09-03 (Claude)

Leído completo y reproducido, no sólo leído: pgTAP 31/31 en local, Deno 8/8,
receipt/state/indicator/merge en Dart en verde, `deno check` de ambas
funciones, y los tres envíos reales del dueño desde la sesión de debug
(`outbox_accepted` a 619, 719 y 949 ms; antes, con `whatsapp-send` síncrono
en `sa-east-1`, el mismo check tardaba 1 768–1 832 ms). Meta aceptó los tres
en segundo plano 2,1–2,7 s después de encolar y el webhook los llevó a
`delivered` como siempre.

- **`import.meta.main` es `true` en el runtime de Edge Functions** (probado
  con una función descartable el 2026-09-03, ya borrada). El guard con el que
  `whatsapp-send` arranca su servidor sólo como entrypoint es correcto y la
  función se redesplegó desde esta fuente sin perder el camino síncrono.
- **Dónde está el tiempo ahora.** `enqueue_whatsapp_message_v1` cuesta
  327–585 ms dentro de la base (`pg_stat_statements`); de eso,
  `ensure_whatsapp_conversation_binding` promedia 209 ms (mín. 2,8 ms, máx.
  724 ms) y el insert en `messages` paga sus triggers. El viaje PostgREST desde
  Chile suma ~250 ms. Si se quiere bajar el primer check de ~0,7 s a ~0,4 s,
  la palanca es el binding y los triggers del insert, no la función Edge.
- **Audio.** `messages.type` no admite `audio`; el enqueue inserta `file` y
  `finish_whatsapp_outbox_v1` conserva ese tipo. El camino síncrono de
  `whatsapp-send` mapeaba `audio` a `audio` y habría violado el check; quedó en
  `file` (la burbuja de audio se decide por `content_type audio/*`).
- **Local.** La migración siembra el endpoint productivo del worker en
  `whatsapp_outbox_runtime`; un enqueue en la base local dispara un POST a
  producción con un token que allá no existe (responde 403, sin efecto).
  pgTAP lo desactiva dentro de su transacción.
- **Borrar una Edge Function** (`functions delete`) exige
  `VINABIKE_SUPABASE_DESTRUCTIVE_CONFIRM=<project ref>`; el guard del CLI la
  clasifica como cambio destructivo del plano de control.

### Segunda ronda — 2026-09-03, tarde (Claude)

- **La bandeja iba 1–2 s detrás de la burbuja.** El tile de la conversación
  se proyecta desde `_outgoingConversationPreviews`; `updateMessageById` y
  `updateMessageMetadataById` actualizaban la burbuja y no ese preview, así
  que el tile conservaba el reloj hasta el siguiente `loadConversations` o
  el coalescer de recibos. `_syncOutgoingPreviewWithMessage` proyecta el mismo
  recibo sobre el tile en la misma notificación (log `outgoingPreview:receipt`
  en el mismo ms que `cloud_ack_confirmed`). Un tile que ya pertenece a una
  fila más nueva no se toca.
- **La aceptación ya no paga el upkeep del binding.** Medido en producción
  dentro de una transacción revertida (`--write --file` con `begin … rollback`
  y `pg_stat_xact_user_functions`): el insert en `messages` cuesta 2 ms con
  sus triggers; `ensure_whatsapp_conversation_binding` costaba 150–350 ms
  porque re-hacía contacto, contexto de cliente y participantes, y sus
  triggers (`enforce_conversation_context_counterparty` →
  `messaging_context_customer_id` ×20 = 178 ms) miran el contexto fila por
  fila. Migración `20260903233000`: si ya existe un binding del tenant para
  esa conversación con ese canal y destinatario, es prueba de identidad y no
  se llama; sólo una conversación sin binding lo crea en este camino. El
  worker sigue haciendo el upkeep completo en segundo plano. `enqueue` pasó
  de 327–585 ms a ~80–190 ms en la base; en la app `outbox_accepted` de
  619–982 ms a 567 ms en la muestra tomada. pgTAP 32/32 (la aserción usa el
  nombre de contacto como sonda: `track_functions` es SUSET y el runner de
  pgTAP no puede activarlo).

### Tercera ronda — 2026-09-03, noche (Claude): el segundo check

Medido en los envíos de prueba del dueño (segundos desde tocar enviar):
primer check 0,57 → worker toma el trabajo 0,06–0,7 → Meta acepta 1,7–2,7 →
el teléfono recibe 2–4 (timestamp de Meta) → el webhook escribe `delivered`
3,5–5,8 → la app re-leía el recibo +1,0–1,25. Cuatro esperas distintas; dos
eran nuestras.

- **La app pinta el recibo desde la fila del realtime.** `_applyRealtimeReceipt`
  proyecta el `UPDATE` (bubble activa, caché y tile) en la misma notificación
  y la lectura coalescida queda como autoridad. **Trampa:** un hot reload no
  cambia el callback de la suscripción ya creada; hizo falta hot restart para
  ver `messageReceipts:realtime` en el log.
- **El tile nunca retrocede.** El dueño vio 1 → 2 → 1 → 2 checks: un
  `loadConversations` que había salido antes de `delivered` aterrizaba
  después y el preview saliente se re-aplicaba encima. Ahora
  `projectLatestMessageReceipt` conserva el recibo más fuerte del mismo
  mensaje (rango queued < accepted < sent < delivered < read; failed y
  outcome_unknown son terminales) e ignora un «último mensaje» más viejo, y
  `_keepFresherLocalLastMessage` hace lo mismo al fusionar una lista cargada.
  Log: `loadConversations:keptLocalReceipt`.
- **El worker solapa el upkeep del binding con la llamada a Meta.** En modo
  outbox la identidad ya la probó la aceptación y la vuelve a comprobar el
  fence; `resolveBinding()` se espera recién al persistir. Meta acepta ~0,3 s
  antes (1,56–1,66 s desde el envío).
- **El webhook trabaja junto a la base.** Meta llama al borde más cercano a
  sus servidores (`SB_REGION` = us-west-2 desde aquí; us-east-1 para Meta) y
  cada salto a São Paulo pagaba un viaje transcontinental. Tras verificar la
  firma sobre los bytes crudos, `forwardToDatabaseRegion` reenvía el POST con
  `x-region: sa-east-1` y un marcador anti-bucle; si el reenvío falla se
  procesa en el sitio. Verificado que `x-region` se honra y que `SB_REGION`
  existe con una función descartable (borrada). Se sella cada payload de
  estado con `vinabike_edge_region` y `vinabike_received_at` para leer la
  latencia desde la fila.
- **La bandeja recargaba en 6,4 s.** `conversation_unread_counts` promediaba
  4,5 s y la lectura de «último mensaje» 2,1 s porque cada fila de `messages`
  volvía a ejecutar las funciones de acceso de RLS (EXPLAIN: ~10 ms por fila).
  Migración `20260904000500`: `inbox_unread_counts_v1()` e
  `inbox_latest_messages_v1(uuid[])`, security definer, deciden el acceso una
  vez por conversación con los mismos predicados; la vista delega en la
  función y conserva `security_invoker = true` (lo afirma
  `messaging_access_hardening`, 114/114). Medido: vista 3 622 → 230 ms; último
  mensaje 2 086 → 189–370 ms; recarga por realtime ~2 s. pgTAP 278/278 en las
  cuatro suites de mensajería.
  **2026-12-04, del permiso por conversación al permiso por taller**
  (`20261204050000`): esas dos lecturas seguían siendo el 12 % del trabajo de
  la base, porque después de calcular una vez los talleres del personal
  volvían a preguntar el permiso de cada conversación (~0,5 ms cada una) y
  contaban los no leídos recorriendo mensajes de toda la tabla. Al personal
  ya no se le pregunta por conversación lo que se decidió por taller; a un
  cliente o a un chat interno, sí, con las mismas funciones. No leídos: de
  134 a 6 ms; últimos mensajes: de 70–111 a 6 ms; las 18 cuentas reciben lo
  mismo que antes. Cifras y método en
  `docs/development/AGENT_DATABASE_CONTRACT.md`, «La bandeja del chat».
- **Lo que queda.** Al abrir el módulo, `contextHints` tarda ~4 s
  (`conversation_contexts` + jobs + facturas, secuenciales por conversación) y
  la lectura base de `conversations` 1,3 s; ninguna corre en las recargas por
  realtime. Fuera de nuestro alcance: Meta acepta en ~1 s y su webhook llega
  0,7–3,8 s después de entregar.

### Cuarta ronda — 2026-09-03, noche (Claude): abrir la bandeja

Abrir el módulo pagaba 5,9 s: la lista base con sus embeds 1,3 s (RLS por
fila embebida: 735–900 ms de servidor) y las fichas de contexto ~4 s
(quince lecturas dependientes, un viaje cada una). Migración
`20260904003000`:

- `inbox_conversations_v1(p_type)` devuelve la lista en la misma forma que el
  embed de PostgREST (`conversation_participants`, `conversation_contexts`
  dentro de cada fila) decidiendo el acceso una vez por conversación (staff
  del tenant sin llamar la función por fila; si no, el predicado de acceso).
  73 ms en producción.
- `inbox_context_hint_rows_v1(...)` devuelve en una lectura **todas** las
  filas que las reglas de las fichas pueden necesitar: bindings, contactos,
  proveedores, clientes (por id, por creador y por los últimos ocho dígitos
  del teléfono), facturas, compras, pedidos, trabajos (explícitos, por
  factura y los últimos 100 por cliente), bicicletas. Es un **superconjunto**:
  la app conserva sus reglas exactas de selección (candidatos de teléfono,
  trabajo abierto más reciente, compra activa). Sólo staff del tenant; ~170 ms.
- Medido al abrir el módulo: `baseRows` 1 332 → 580 ms; `contextHints`
  5 916 → 1 819 ms acumulados; `loadConversations:applied` 5 925 → 1 823 ms,
  con las mismas 25 fichas resueltas. Una recarga por realtime queda en
  ~1,1 s. pgTAP `inbox_list_and_context_rows` 12/12.

## El cliente reintenta la aceptación hasta que la base contesta (2026-10-08)

Con mala señal el teléfono mostraba el reloj y, si la respuesta de
`enqueue_whatsapp_message_v1` no llegaba, marcaba el mensaje «resultado
incierto» y lo abandonaba: no se reintentaba y ningún otro dispositivo podía
saber que existía. El dueño: «¿cómo podría saber otro usuario que hay un
mensaje pendiente de envío?». La aceptación es idempotente por la llave del
cliente (misma llave y mismo cuerpo devuelven la misma fila), así que repetirla
es seguro. `WhatsAppService._enqueueDurably` guarda el cuerpo en
`WhatsAppPendingSendStore` (SharedPreferences, por usuario y taller, 12 h),
repite la petición con espera creciente hasta 30 s —cada intento con tope de
20 s— y sólo una respuesta de la base (aceptado o rechazado) lo termina. La
burbuja conserva el reloj mientras tanto. Si la app se cierra, `ChatProvider`
lo retoma al abrir la sesión y en cada vuelta de Realtime; un rechazo vuelve
al operador como mensaje preparado en su chat. Desde que la base lo acepta, el
mensaje (`queued`) aparece con su reloj en todos los dispositivos, a la derecha
y firmado «Viñabike · Nombre». Esto no toca la regla del worker: un POST a Meta
con resultado incierto sigue sin repetirse.


## Lo que Meta nos avisa siempre queda guardado (2026-12-03)

La entrada es el espejo de la salida. `whatsapp-webhook` le responde **500** a
Meta cuando un estado o un mensaje no se pudo guardar, para que lo reintente;
Meta reintenta, cada vez más espaciado, **hasta siete días**. Eso salva un
aviso que llegó con la base caída, y convierte cualquier error fijo de
`record_whatsapp_message_status` o de `ingest_whatsapp_inbound_message` en una
tormenta: el mismo aviso rebotando cada pocos segundos, sin que nadie lo vea.

El 2026-12-03 había dos, encontrados agrupando el registro de errores de
Postgres (`docs/development/AGENT_DATABASE_CONTRACT.md`, «Los errores que se
repiten»): 3.488 rebotes en el día y 876 por hora esa noche.

1. **El «leído» de una conversación ligada a un trabajo.** La función anotaba
   además un evento `whatsapp_read` en la historia del trabajo
   (`mechanic_job_timeline`), y ese tipo nunca estuvo entre los trece que la
   tabla acepta —los mismos que la app sabe mostrar—. El insert fallaba y se
   llevaba el estado entero: desde marzo, ningún «leído» de esas
   conversaciones llegó al chat. Pasó de 20 rebotes por hora a cientos cuando
   el presupuesto empezó a salir para todos por WhatsApp desde su trabajo.
2. **El mensaje entrante de un número que está en dos fichas de cliente.** La
   función buscaba al cliente por teléfono y tomaba la ficha editada más
   recién; si no era la del vínculo (`whatsapp_conversation_bindings`), la
   regla «WhatsApp customer binding is immutable» rechazaba el mensaje. Un
   contacto real, guardado dos veces con el apellido escrito distinto, llevaba
   así desde septiembre: el taller le escribía y sus respuestas no entraban.

Las reglas que quedan (`20261204013000`,
`supabase/tests/whatsapp_read_and_inbound_always_land.sql`):

- **Un aviso de Meta no puede fallar por una anotación secundaria.** El estado
  del mensaje es el dato. Lo que se derive de él (historia, alertas, cuentas)
  va después y por su cuenta, nunca dentro de la misma función que guarda el
  aviso.
- **Quién escribe lo dice el vínculo del contacto, no su teléfono.** El
  teléfono sólo se usa para un contacto que todavía no tiene cliente. El
  vínculo sigue sin dejar que un número pase de un cliente a otro: eso lo
  decide una persona, no un mensaje.
- **La historia del trabajo tiene trece tipos de evento** y la app instalada
  muestra como «Creado» cualquier otro. Un tipo nuevo se agrega a la tabla,
  al modelo de la app (`TimelineEventType`) y a su texto en español, en la
  misma tarea. La prueba falla si una función nueva escribe un tipo que la
  tabla no tiene.
- **Lo que rebotó hace menos de siete días entra solo** con los reintentos de
  Meta una vez arreglada la causa; lo anterior no se recupera. Por eso el
  registro de errores se mira seguido y no cuando alguien reclama.

**Código para borrar, no para arreglar.** `mark_whatsapp_job_quote_sent` y
`mark_whatsapp_conversation_quote_sent` escriben `whatsapp_quote_sent`, que
tampoco es un tipo de la tabla, así que nunca han terminado bien. La app dejó
de pedir `markQuoteSent` el 2026-07-19 y desde la 1.0.71 enviar el presupuesto
es el cambio de estado del trabajo: «arreglarlas» lo mandaría dos veces. Falta
quitar el parámetro de `whatsapp-send` y borrar las dos funciones; borrar
funciones necesita el sí del dueño.

**Un caso que sigue abierto.** Si el cliente del vínculo queda inactivo,
`ensure_whatsapp_conversation_binding` rechaza el mensaje («WhatsApp customer
does not belong to tenant»). El 2026-12-03 no había ningún vínculo así (5
clientes inactivos, ninguno con chat); antes de construir un «archivar
cliente» hay que resolverlo.
