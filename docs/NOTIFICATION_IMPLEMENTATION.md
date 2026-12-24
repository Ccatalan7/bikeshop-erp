# Push Notification System - Implementation Guide

> **Purpose**: Comprehensive documentation for AI agents and developers to understand, maintain, and extend the push notification system.
> 
> **Last Updated**: 2026-07-19
> **Repository**: `/Users/Claudio/Dev/bikeshop-erp`

---

## Table of Contents

1. [Architecture Overview](#architecture-overview)
2. [Completed Implementation](#completed-implementation)
3. [Problems Encountered & Solutions](#problems-encountered--solutions)
4. [Remaining Work](#remaining-work)
5. [Key Files Reference](#key-files-reference)
6. [Troubleshooting Guide](#troubleshooting-guide)

---

## Architecture Overview

### Stable owner and identity scope (current contract)

`_WorkspaceDeepLinkBridge` in `lib/main.dart` is the only foreground owner for
chat, mail and `erp_notifications` presentation. A routed `MainLayout` is only
a visual consumer of the shared counters/feed; it must not create Realtime
channels, polling timers or top-alert overlays. This matters because GoRouter
and the workspace `IndexedStack` legitimately retain several routed layouts.

The stable owner performs this sequence on every authenticated session:

1. resolve the exact Supabase user and tenant;
2. activate `ChatNotificationGate`, `MailNotificationGate` and
   `ErpNotificationGate` with that `user + tenant` scope;
3. clear the previous `NotificationService` projection before loading data;
4. load existing rows as a baseline without presenting them;
5. start exactly one tenant-filtered Realtime channel and one bounded polling
   fallback;
6. discard every late async result whose lifecycle epoch or scope no longer
   matches.

On logout, user switch or disposal of the authenticated shell, the epoch is
invalidated before asynchronous teardown. Timers and channels are cancelled,
all gates fail closed, shared badges/feed are cleared, and
`MailAccountManager` resets its user-scoped providers/cache without closing
its process-wide `newEmailStream`. A new shell can therefore subscribe to the
same singleton without inheriting a zombie listener or a previous user's mail.
During a user transition the manager first publishes a closed, unready scope;
the next user is committed only after best-effort channel teardown and
mandatory cache initialization/invalidation succeed. A cache failure therefore
cannot expose or relabel the previous user's stored inbox.

Un aviso de prueba no se guarda en `erp_notifications` (2026-12-24): el
disparador `trg_erp_notifications_skip_tests` pregunta a
`erp_notice_is_test_internal` y descarta la fila antes de insertarla, así que
no hay campana, ni Broadcast, ni push. Quien escriba un aviso con `returning
id` tiene que aceptar un id nulo. Un tipo de aviso nuevo queda cubierto si su
`data` dice de qué habla: `job_id`, `invoice_id`, `quote_id`, `task_id`,
`conversation_id` o `customer_name`. Si la regla falla, el aviso llega igual.

```mermaid
flowchart LR
    A["Supabase auth user"] --> B["Resolve tenant"]
    B --> C["Activate user + tenant scope"]
    C --> D["Seed existing rows as baseline"]
    D --> E["One Realtime channel"]
    D --> F["One polling fallback"]
    E --> G["Stable shell alert"]
    F --> G
    G --> H["Shared feed and badges"]
    I["Logout / user switch / shell dispose"] --> J["Increment epoch and cancel"]
    J --> C
```

### Idempotency rules

- FCM history notifications for mail are wake-up signals only. The provider
  message ID discovered by `MailAccountManager` is the evidence for a new-mail
  alert.
- Chat presentation uses the immutable message ID. Opening a module or
  rebuilding a route never resets that memory.
- On Android/iOS, a background message has exactly one presentation owner: the
  native FCM/APNs alert included by `push-notification`. The Dart background
  isolate never creates a second local notification; foreground presentation
  continues through the stable workspace owner and its scoped gate.
- ERP rows use their immutable `erp_notifications.id`. Rows present at initial
  load remain visible but are never re-announced; only a first discovery in the
  active identity scope is eligible.
- All three gates reject claims before a valid scope is active.
- `NotificationService.loadNotifications` and
  `loadOnlineOrderAlerts` read back their generation after I/O before changing
  a notifier, preventing a late response from the previous tenant from
  replacing the current feed.

### Technology Stack

| Component | Technology | Purpose |
|-----------|------------|---------|
| Backend Trigger | Supabase Database Triggers | Detects new messages |
| Push Delivery | Supabase Edge Function → Firebase Cloud Messaging | Sends push to devices |
| Mobile Handling | Flutter `firebase_messaging` + `flutter_local_notifications` | Receives and displays on Android/iOS |
| Web Handling | Firebase Messaging Service Worker | Background push on Chrome |
| Token Storage | Supabase `user_fcm_tokens` table | Stores FCM tokens per user |

### Message Flow

```mermaid
sequenceDiagram
    participant User as Sender
    participant DB as Supabase DB
    participant EF as Edge Function
    participant FCM as Firebase Cloud Messaging
    participant Device as Recipient Device

    User->>DB: INSERT message
    DB->>EF: Trigger: push-notification
    EF->>DB: Fetch recipient FCM tokens
    EF->>FCM: Send to each token
    FCM->>Device: Push notification
    Device->>Device: Display notification
    Note over Device: Tap → Deep link to /chat?conversation=ID
```

> **Corrección 2026-12-10:** la ruta del aviso sigue siendo
> `/chat?conversation=ID`, pero ya no abre el módulo `/chat`: todo enlace a un
> chat abre los chats de la barra derecha (en el teléfono, su pantalla de
> Mensajes) por `RightToolbarService.openChatLink`. Lo que este documento dice
> más abajo de navegar a `/chat` o de `EmployeeChatPage` es historia.

---

## Completed Implementation

### Phase 1: Mobile Push Notifications ✅

#### 1.1 Deep Linking (Tap Notification → Specific Chat)

**Files Modified:**
- [`lib/shared/services/notification_service.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/shared/services/notification_service.dart)
- [`lib/main.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/main.dart)
- [`lib/shared/routes/app_router.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/shared/routes/app_router.dart)
- [`lib/modules/messaging/pages/employee_chat_page.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/modules/messaging/pages/employee_chat_page.dart)

**Implementation Details:**

1. **NotificationService** emits navigation routes via `onNotificationTap` stream:
   ```dart
   final _navigationStreamController = StreamController<String>.broadcast();
   Stream<String> get onNotificationTap => _navigationStreamController.stream;
   ```

2. **Handlers for different app states:**
   - `FirebaseMessaging.onMessageOpenedApp` - App in background
   - `FirebaseMessaging.instance.getInitialMessage()` - App terminated (cold start)

3. **Route handling** in `_handleNotificationTap()`:
   ```dart
   void _handleNotificationTap(RemoteMessage message) {
     final conversationId = message.data['conversation_id'];
     if (conversationId != null) {
       _navigationStreamController.add('/chat?conversation=$conversationId');
     }
   }
   ```

4. **WorkspaceRouterView** listens and navigates:
   ```dart
   NotificationService().onNotificationTap.listen((route) {
     if (workspaceManager.activeIndex == _workspaceIndex) {
       _router.go(route);
     }
   });
   ```

5. **EmployeeChatPage** handles the `initialConversationId`:
   - Switches to correct tab (Clientes/Internos) based on conversation type
   - On mobile, navigates directly to ChatWindow
   - Uses time-based deduplication (2 seconds) to prevent repeated navigation

#### 1.2 Notification Grouping (WhatsApp-style)

**Edge Function** [`supabase/functions/push-notification/index.ts`](file:///Users/Claudio/Dev/bikeshop-erp/supabase/functions/push-notification/index.ts):

The database conversation is the authoritative tenant boundary for every
message push. Recipient selection follows one shared contract:

- inbound support/WhatsApp messages notify every active `user_profiles` staff
  member in that conversation's tenant, even when the worker was not added as
  an individual conversation participant;
- internal chat messages notify only active staff who are explicit participants
  of that same-tenant conversation;
- staff replies in support conversations remain participant-only so customer
  devices can receive their reply without broadcasting it to unrelated users;
- the sender, foreign-tenant memberships, inactive users, system messages and
  unsupported WhatsApp companion rows are always excluded;
- FCM `id` and `message_id` both carry the immutable database message UUID and
  `conversation_id` carries the canonical thread UUID for client deduplication
  and deep linking.

```typescript
android: {
  priority: 'high',
  notification: {
    title: senderName,
    body: messageBody,
    channel_id: 'chat_messages',
    tag: record.conversation_id,  // Groups by conversation
  },
},
```

**NotificationService** creates Android channel:
```dart
const chatChannel = AndroidNotificationChannel(
  'chat_messages',
  'Chat Messages',
  importance: Importance.high,
);
```

#### 1.3 FCM Token Registration with Auth

**Problem**: Token registration failed if called before user login.

**Solution**: Auth state listener in `NotificationService.init()`:
```dart
_supabase.auth.onAuthStateChange.listen((data) {
  if (data.event == AuthChangeEvent.signedIn && _fcmToken != null) {
    _saveTokenToDatabase(_fcmToken!);
  }
});
```

#### 1.4 Non-Blocking Initialization

**Problem**: `await NotificationService().init()` caused infinite loading on first launch.

**Solution**: Call without await in `main.dart`:
```dart
NotificationService().init();  // No await - runs in background
```

#### 1.5 Leído en uno, leído en todos (2026-10-08)

Con clientes y proveedores el leído es del equipo
(`conversations.staff_last_read_message_sequence`). Cuando ese cursor avanza,
`trg_conversations_read_signal` (migración `20261008160000`) llama a
`push-notification` con `{type: 'READ', table: 'conversations'}` y la función
manda a los dispositivos del equipo un aviso sólo de datos
(`kind: conversation_read`, `read_conversation_id`, `read_through_sequence`)
con prioridad **normal**: un aviso de prioridad alta que no muestra nada hace
que FCM baje la prioridad de la app, y eso retrasaría los avisos de mensajes
reales.

**Un aviso nuevo lo recibe primero la app vieja.** La función se despliega
antes que la app, así que cada forma nueva de aviso llega a teléfonos con la
versión publicada. La primera versión de la señal llevaba `conversation_id`, y
la app publicada trata todo aviso de datos con esa llave como mensaje: entre
las 16:05 y las 16:28 del 2026-10-08 (Chile) cada lectura pudo mostrar
«Nuevo mensaje recibido» en un teléfono con la app abierta (4 señales salieron
así). Ahora la señal no lleva `conversation_id` (con eso la app publicada sólo
relee su bandeja) y además sólo va a tokens con `device_type` `android` o
`ios`, que únicamente guarda la app nueva al registrar su token: ni una app
vieja ni un navegador —que debe mostrar algo por cada aviso push, o Chrome
pone «Este sitio se actualizó en segundo plano»— la reciben. Antes de
desplegar una forma nueva de aviso se lee qué hace con ella el `onMessage`, el
`_handleChatPush` del shell y `applyIncomingNotification` de la versión
publicada (`git show <commit publicado>:…`).

**La carrera que hay que respetar.** La señal puede llegar después del aviso
de un mensaje que entró tras esa lectura. Dos defensas, y las dos hacen falta:

- La función usa el cursor que vio el disparador (no el actual) y no manda nada
  si después de él hay un mensaje del lado del cliente o proveedor.
- Cada aviso de mensaje lleva `message_sequence`; la app guarda el mayor que
  avisó por chat (`rememberAlertedMessageSequence`) y la señal sólo borra si
  lo alcanza (`readSignalCoversAlerts`). La secuencia es global, del mismo
  espacio que el cursor.

FCM no reintenta esa señal; por eso la bandeja, al abrir la app y al volver al
frente, quita los avisos de los chats que el equipo ya leyó con la misma
comparación (`dropAlertsForReadConversations`). El escritorio no registra FCM:
sus avisos son locales (id = hash de la conversación) y también guardan su
secuencia antes de mostrarse.

**Tokens muertos.** El 2026-10-08 `user_fcm_tokens` tenía 68 tokens de 3
personas y cada aviso llegaba a 4: el resto eran instalaciones viejas que FCM
contesta con 404 `UNREGISTERED`. Desde la v152 la función borra el token
cuando FCM da ese código exacto, y sólo entonces.

#### 1.6 Un pedido web suena en el teléfono (2026-10-09)

Antes un pedido web dejaba sólo el aviso dentro del ERP (`erp_notifications`
tipo `online_order_created`): lo veía quien tuviera la app abierta.
`trg_online_orders_push_alert` (migración `20261009020000`) llama ahora a
`push-notification` con `{type: 'ONLINE_ORDER', table: 'online_orders',
event}` y la función manda un aviso visible a todos los dispositivos del
equipo. Avisa cuando hay algo que hacer, no por cada carrito:

- un pedido que no es de Mercado Pago (transferencia, contra entrega) avisa al
  crearse: hay que revisar la cartola y confirmarlo;
- uno de Mercado Pago avisa cuando el pago queda `paid`: hay que prepararlo.
  Al crearse no avisa, porque 41 de 63 nunca se pagaron (2026-10-09);
- confirmar una transferencia lo hace el equipo mismo, así que no avisa.

La función vuelve a leer el pedido y decide con la fila
(`onlineOrderPushEvent`, `online_order_push.ts`): un pedido cancelado o ya
confirmado cuando llega el pedido de aviso no suena. El aviso no lleva
`conversation_id`. Con la app abierta, el `_handleChatPush` del shell lo
ignora y la bandeja sólo se relee: lo que se ve es el aviso durable del ERP,
que llega por Realtime. Ese aviso nacía sólo al crear el pedido
(`online_order_created`), así que el pago de Mercado Pago pasaba sin aviso
para quien estaba usando el ERP (lo encontró la revisión de Codex antes de
publicar). Por eso el pago deja su propio aviso durable, `online_order_paid`
(«Venta online pagada», uno por pedido, `trg_online_order_paid_erp_notification`),
que la app publicada ya muestra como cualquier otro aviso del ERP y que abre
el pedido por `entity_type = online_order`. Si el pago llega con el pedido ya
cancelado (Mercado Pago escribe `paid` y después lo clasifica como
`approved_payment_for_cancelled_order`), no es una venta: el aviso es
`online_order_paid_after_cancellation`, «Pago de un pedido cancelado:
devolverlo», severidad `warning`, y el teléfono no suena. Un fallo al
registrar el aviso nunca deshace el pago (`supabase/tests/online_order_paid_alert.sql`). Con la app cerrada lo muestra el sistema en el canal
`chat_messages`, y al tocarlo se abre `/website/orders?order=<id>` (`route`).
En el navegador, el service worker abre el `route` del aviso; antes abría
siempre Mensajes.

Se revisó contra la app publicada el 2026-10-06 (`6225e668`): el mismo
`_handleChatPush` y el mismo `applyIncomingNotification` lo tratan igual.
Riesgos aceptados: con la app viva en segundo plano en un teléfono, un
pedido puede mostrar dos avisos, el local del ERP y el push. Y la función no
lleva registro de entrega: si el mismo pedido de aviso llegara dos veces, se
enviaría dos veces. Como cada pedido tiene un solo aviso, el repetido
reemplaza al que se ve: mismo `tag` y `collapse_key` en Android, `tag` sin
`renotify` en web y el mismo `apns-collapse-id` en iOS. pg_net no reintenta,
igual que con los mensajes; un registro de entrega por `(pedido, evento)`
queda como deuda si algún día hace falta garantizarlo.

Tocar una notificación en el teléfono abre la **única** pantalla de Mensajes
(`CompactMessagesHost`) con ese chat encima; si la app arrancó en frío, el
toque se guarda hasta que hay quien lo atienda (`takePendingNotificationTap`) y
la bandeja espera el hilo («Abriendo el chat…») en vez de soltarlo.

#### 1.7 Una nómina guardada suena en el teléfono de quien la paga (2026-11-21)

El dueño: «Vicente es el que hace las nóminas … cuando él la complete y la
mande y quede el borrador, que me llegue una notificación … así yo puedo
transferirles en ese momento». Vicente arma la semana y aprieta «Guardar
borrador» una sola vez: en las nueve semanas guardadas desde septiembre,
`created_at` = `updated_at`. Por eso suena el **insert** de
`payroll_vouchers` en `draft` (`trg_payroll_vouchers_push_alert`, migración
`20261121150000`), venga de `save_payroll_voucher_draft` o de
`prepare_payroll_voucher_draft_v2`. Editar el borrador no vuelve a sonar.
`pg_net` despacha después del commit, así que la función ya ve las líneas
que la misma transacción insertó después de la cabecera.

`push-notification` (`{type: 'PAYROLL_VOUCHER'}`, reglas en
`payroll_voucher_push.ts`) vuelve a leer la nómina y decide con la fila:

- **A quién:** a quien la base deja pagar una nómina
  (`can_manage_tenant_payroll`: perfil activo `admin`, `manager` o
  `accountant`, o `access_accounting`), **menos a quien la guardó**. En
  Viñabike son tres cuentas admin: la del dueño con su Android, la de
  Vicente y la del correo dueño del tenant (`tenants.owner_email`, que pagó
  las 37 nóminas pagadas pero sólo tiene un token viejo). `owner_email` no
  sirve de destinatario: no es la cuenta del teléfono.
- **Qué dice:** «Nómina lista para pagar», la semana y la gente por nombre,
  con «(efectivo)» para quien no se transfiere, y quién la hizo. **Nunca un
  monto:** `total_amount` no descuenta los anticipos y el dueño paga desde
  el banco mirando «A pagar», que sí (`PayrollAdvanceProjection`,
  2026-11-08). Una cifra bruta en el teléfono invita a pagar dos veces.
- **Qué abre:** `/hr/payroll?voucher=<id>`, la semana misma.
- **Cuándo no suena:** si ya no está en borrador cuando llega el pedido, si
  no tiene a nadie a quien pagar, o si se guardó hace más de una hora. Esto
  último lo repiten el disparador y la función: restaurar un respaldo
  reinserta las filas con los disparadores vivos, y sus borradores traen la
  fecha de su día.

No hay aviso durable en `erp_notifications`. Su índice único `(tenant_id,
type, entity_type, entity_id)` admite una sola fila por nómina, y una fila
para todo el tenant se la mostraría también a quien la guardó y, en otro
taller, a mecánicos sin acceso a Nóminas. Con la app en segundo plano o la
pantalla bloqueada, el push lo muestra el sistema en el canal
`chat_messages`. Con la app **en primer plano**, Android lo entrega a
`onMessage` y no lo muestra. Hasta la versión siguiente a la 1.0.61, el
`_handleChatPush` del shell lo ignoraba por no traer `conversation_id`, y el
aviso no se veía. Desde el 2026-11-21, `StaffAlertPush`
(`lib/shared/utils/staff_alert_push.dart`) reconoce los `kind` que sólo
existen como push y el shell los presenta como un mensaje de chat: arriba,
con sonido, y en el teléfono también en las notificaciones del sistema. Por
ahora sólo `payroll_voucher`, que abre únicamente `/hr/payroll`. Pedidos y
cotizaciones quedan fuera: su aviso durable ya se ve, y listarlos los
anunciaría dos veces. La notificación local que deja `_showWorkspaceAlert`
lleva desde ese día su ruta como `payload`, así que tocarla abre lo mismo que
el banner. Antes sólo abría la app, también en los chats. Pruebas:
`payroll_voucher_push_test.ts`, `supabase/tests/payroll_voucher_push_alert.sql`
y `test/unit/staff_alert_push_test.dart`.

**Cómo se probó con la app abierta.** El Mac no recibe FCM. La app de
depuración trae `ext.vinabike.push.simulate` (`scripts/dev/app_control.sh
push kind=… route=… title=… body=… voucher_id=…`), que mete el push por el
mismo stream que `onMessage`. El 2026-11-21, con la NOM-00048:

- la píldora salió arriba en escritorio y en ancho de teléfono;
- la misma nómina no se anunció dos veces;
- tocarla abrió la Semana 46, donde «A pagar» era $229.710 contra los $259.710
  brutos, por el anticipo de Braulio.

La notificación del sistema no se pudo ver: la app de depuración
(`com.vinabike.vinabikeErp.debug`) no está entre las apps registradas en las
notificaciones de macOS. Su toque queda probado sólo por el código, que es el
mismo `_deliverNotificationTap` de los toques de FCM.

**Probarlo en producción sin una nómina falsa.** El cuerpo acepta
`dry_run: true`. Con eso, la función arma el aviso de cualquier borrador,
también uno viejo, y responde con el texto y la cantidad de destinatarios sin
enviar nada. El disparador nunca lo manda. Se encola con `net.http_post` y el
secreto de Vault en un `--write`, y la respuesta se lee en
`net._http_response`. El 2026-11-21, con la NOM-00048 real, respondió «Semana
46 · 09 – 15 nov · Braulio, Rodrigo (efectivo) y Vicente. La hizo Vicente.»
con 2 destinatarios. La misma llamada sin `dry_run` se ignoró por vieja.

#### 1.8 La base avisa cuando se está ahogando (2026-12-03)

El dueño, después de que un rastreador ahogó la base 96 minutos y él se
enteró por el correo de Supabase a la hora y media: «no podemos seguir con
este tipo de problemas».

**La señal** son las propias tareas programadas de la base. En un día normal,
de las ~84 corridas de cada diez minutos ninguna parte más de 3 segundos
después de su minuto y ninguna falla; esa tarde fueron 76 de 84 («job startup
timeout» o tarde). `database_strain_watch_v1` corre cada cinco minutos
(`vinabike_database_strain_watch`, minutos 2, 7, 12…) y lee
`cron.job_run_details`: la base está ahogada cuando en los últimos diez
minutos al menos el 30 % de las corridas partió tarde o no partió, y en los
últimos cinco sigue siendo al menos el 25 %
(`database_strain_verdict_internal`). Las tareas de «cada N segundos» no
cuentan: parten a cualquier segundo.

**Qué hace.** Deja un aviso del ERP (`erp_notifications`, tipo
`database_strain`, `warning`, sin ruta) para **cada administrador activo** de
cada taller —con `recipient_user_id`, así no lo ve todo el taller— y pide el
push: `push-notification` con `{type: 'DATABASE_STRAIN', table:
'erp_notifications', record: {id, tenant_id}}`. La función relee el aviso
(reglas en `database_strain_push.ts`), exige que sea de ese tipo y de hace
menos de 30 minutos, y lo manda con sus mismas palabras al destinatario. Todos
los avisos comparten la etiqueta `database-strain`: uno posterior reemplaza al
anterior en el teléfono. A lo más un aviso por hora por persona, medido con
`occurred_at`.

- Con la app abierta, el push se ignora (su `kind` no está en
  `StaffAlertPush.pushOnlyKindRoutes`) y se ve el aviso durable, que cualquier
  versión instalada muestra con la campana genérica y abre el inicio.
- Corre dentro de la base que vigila, a propósito: aquella tarde las tareas
  partían tarde pero cuatro de cada cinco partían. No cubre una base caída del
  todo.
- No lleva texto de qué hacer: quien puede hacer algo es quien mantiene el
  sistema, y el procedimiento está en
  `docs/development/AGENT_DATABASE_CONTRACT.md`, «El aviso «Disk IO Budget»».

**Cuándo habría sonado**, preguntándole a la regla que corre en producción
(`select public.database_strain_reading_internal('<hora>')`; para una hora de
hace más de 30 minutos recorre el historial entero, que guarda una semana): el
2026-12-03 a las **18:02**, cinco minutos después de que empezó, y otra vez a
las 19:02; el 2026-11-26 a las 15:37. Los tropiezos del 27 y del 30 de
noviembre (19 y 17 corridas de 81) no llegan al umbral. Después de cada atasco
se le pregunta lo mismo antes de tocar los números.

Pruebas: `database_strain_push_test.ts` y
`supabase/tests/database_strain_alert.sql` (el veredicto con los casos
medidos, la lectura sobre corridas inventadas, y quién recibe el aviso y cada
cuánto). El envío real al teléfono no se ensayó ese día —habría sido una
falsa alarma a las 23:00—; `dry_run: true` arma el aviso de uno existente sin
enviarlo, igual que en 1.7. Desplegado: `push-notification` v164 y las
migraciones `20261204020000`, `20261204021000` y `20261204030000`.

**El que vigila no puede gastar lo que vigila (2026-12-04).** La versión
`20261204021000` eligió entre «las últimas corridas» y «el historial entero»
con un `or` dentro de la consulta, y eso no puede usar la llave de la tabla:
cada pasada recorría `cron.job_run_details` completa (94.000 filas, 22 MB).
En las 31 pasadas siguientes promedió 423 ms, con picos de 2 s cuando esos
22 MB estaban en swap. `20261204030000` elige el camino antes de leer: en
vivo, las últimas 2.000 corridas por su número (797 bloques, 2 ms); para una
hora pasada, el historial entero. Su verificación mide lo que lee
(`pg_stat_xact_all_tables` en la misma sentencia), no sólo cómo está escrita.

---

## Problems Encountered & Solutions

### Problem 1: Duplicate Navigation on Notification Tap

**Symptom**: App navigated to chat twice or re-navigated when user went back.

**Root Causes**:
1. Multiple `WorkspaceRouterView` instances (from `IndexedStack`) all listened to notification stream
2. `initialConversationId` persisted in URL query parameter

**Solutions**:
1. Only navigate if current workspace is active:
   ```dart
   if (workspaceManager.activeIndex == _workspaceIndex) {
     _router.go(route);
   }
   ```
2. Time-based deduplication in EmployeeChatPage:
   ```dart
   final isDuplicate = widget.initialConversationId == _lastHandledConversationId &&
       _lastHandledTime != null &&
       now.difference(_lastHandledTime!).inSeconds < 2;
   ```
3. Strip query param after handling: `context.go('/chat');`

---

### Problem 2: Web Push Caused 4-Second Timeout

**Symptom**: `prepareServiceWorker took more than 4000ms` error on web.

**Root Cause**: FCM service worker (`firebase-messaging-sw.js`) conflicted with Flutter's service worker.

**Solution**: Removed explicit FCM service worker registration from `index.html`. The `firebase_messaging` package handles it internally:
```html
<!-- NOTE: FCM Service Worker registration DISABLED for now -->
<script src="flutter_bootstrap.js" async></script>
```

---

### Problem 3: Chrome Policy Violation on Permission Request

**Symptom**: `[Violation] Only request notification permission in response to a user gesture`

**Root Cause**: `firebase_messaging` package auto-requests permission during initialization, violating Chrome's requirement for user gesture.

**Current Status**: ⚠️ **Not fully resolved**. The violation is a warning, not a blocking error. App continues to work.

**Future Fix Options**:
1. Use conditional imports to exclude `firebase_messaging` from web build
2. Implement user-initiated permission request via settings button
3. Wait for `firebase_messaging` package update with proper web handling

---

### Problem 4: Duplicate Notifications on Web

**Symptom**: Two notifications appeared for each message.

**Root Cause**: Both:
1. FCM's `webpush.notification` config displayed notification
2. Service worker's `onBackgroundMessage` also displayed

**Solution Applied**:
1. Removed `showNotification()` from service worker's `onBackgroundMessage`
2. Keep `webpush.notification` config in Edge Function for FCM to handle display

**Service Worker** [`web/firebase-messaging-sw.js`](file:///Users/Claudio/Dev/bikeshop-erp/web/firebase-messaging-sw.js):
```javascript
messaging.onBackgroundMessage((payload) => {
  console.log('[FCM SW] Background message received:', payload);
  // FCM handles display via webpush.notification config
  // Do NOT call showNotification here
});
```

---

### Problem 4b: Duplicate Notifications on Mobile Background

**Symptom**: Android/iOS could show the provider alert and a second local alert
for the same message.

**Root Cause**: The Edge payload already includes an Android/APNs notification,
while the Dart background handler passed the same event to the local
notification presenter.

**Solution Applied**: Native FCM/APNs owns background presentation. The Dart
handler initializes Firebase but does not call `handleIncomingMessage`; the
authoritative conversation is refreshed when the app resumes. Foreground
messages still use the single scoped in-app owner.

---

### Problem 5: iPad/Safari Not Loading

**Symptom**: App hangs on iPad Safari.

**Root Cause**: Safari doesn't fully support Web Push API. `firebase_messaging` package may hang during initialization.

**Current Mitigation**: Safari/iOS detection in `index.html`:
```javascript
var isSafari = /^((?!chrome|android).)*safari/i.test(navigator.userAgent);
var isIOS = /iPad|iPhone|iPod/.test(navigator.userAgent);
window.skipFCM = isSafari || isIOS;
```

**Status**: ⚠️ **Partial fix**. The detection flag is set but `firebase_messaging` package still auto-initializes.

**Future Fix Options**:
1. **Option A**: Skip `Firebase.initializeApp()` on Safari entirely
2. **Option B**: Conditional imports to exclude `firebase_messaging` from web
3. **Option C**: Check `window.skipFCM` in Dart via `dart:js` before FCM operations

---

## Remaining Work

### High Priority

#### 1. Fix Safari/iOS Web Support
**Goal**: App loads properly on iPad Safari.

**Recommended Approach**:
```dart
// In main.dart, before Firebase.initializeApp()
import 'dart:js' as js;

bool get shouldSkipFCM => kIsWeb && (js.context['skipFCM'] == true);

if (!shouldSkipFCM) {
  await Firebase.initializeApp(...);
}
```

**Alternative**: Conditional package imports:
```yaml
# pubspec.yaml - use firebase_messaging only on mobile
dependencies:
  firebase_messaging:
    platforms:
      android:
      ios:
```

---

#### 2. User-Initiated Web Permission Request
**Goal**: Comply with Chrome's permission policy.

**Implementation**:
1. Add "Enable Notifications" button in Settings page
2. Button calls `NotificationService().requestWebNotificationPermission()`
3. This method already exists but is unused

**UI Location**: Settings → Notifications → "Enable Web Push" toggle

---

#### 3. Clean Up Unused Code
- Remove unused `_initWeb()` method in NotificationService (currently has lint warning)
- Remove `firebase-messaging-sw.js` if not using web push

---

### Low Priority

#### 4. Customer PWA Notifications (Phase 3)
**Goal**: Push notifications for customers on public store PWA.

**Required Work**:
- Create separate `StoreNotificationService`
- Different FCM token storage (by customer, not employee)
- Store-specific notification preferences

---

## Key Files Reference

| File | Purpose |
|------|---------|
| [`lib/shared/services/notification_service.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/shared/services/notification_service.dart) | Main notification logic - FCM init, token management, message handling |
| [`supabase/functions/push-notification/index.ts`](file:///Users/Claudio/Dev/bikeshop-erp/supabase/functions/push-notification/index.ts) | Edge Function that sends FCM messages |
| [`lib/modules/messaging/pages/employee_chat_page.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/modules/messaging/pages/employee_chat_page.dart) | Handles deep link navigation to specific chat |
| [`lib/main.dart`](file:///Users/Claudio/Dev/bikeshop-erp/lib/main.dart) | WorkspaceRouterView listens for notification taps |
| [`web/index.html`](file:///Users/Claudio/Dev/bikeshop-erp/web/index.html) | Safari/iOS detection, service worker comments |
| [`web/firebase-messaging-sw.js`](file:///Users/Claudio/Dev/bikeshop-erp/web/firebase-messaging-sw.js) | FCM service worker for web background push |

---

## Troubleshooting Guide

### Notification Not Received (Mobile)

1. **Check FCM Token**:
   ```bash
   bash scripts/db/query.sh production \
     --sql "select user_id, platform, updated_at from user_fcm_tokens where user_id = 'UUID'" \
     --format table
   ```

2. **Check Edge Function Deployment**:
   ```bash
   scripts/supabase_cli.sh functions list \
     --project-ref xzdvtzdqjeyqxnkqprtf
   ```

   Then invoke the affected notification path and verify the durable database
   outcome. The current CLI has no `functions logs` command; use the provider
   Logs Explorer only when runtime-log evidence is required.

3. **Check Android Channel**: Ensure `chat_messages` channel exists in device settings.

### Deep Link Not Working

1. **Check URL Query Parameter**: Should be `/chat?conversation=UUID` (it opens the thread in the right toolbar, not the module; 2026-12-10)
2. **Check Console Logs**: Look for `🔔 Deep link: selecting conversation`
3. **Check Time Deduplication**: Same conversation within 2 seconds is ignored

### Web Notifications Not Showing

1. **Check Browser Permission**: Click tune icon next to URL → Reset permissions
2. **Check Console**: Look for `[FCM] Service Worker registered`
3. **Safari**: Web Push is not supported on Safari/iOS

### App Hangs on Load

1. **Check for Service Worker Timeout**: Look for `prepareServiceWorker took more than 4000ms`
2. **Check for Permission Violation**: Look for `Only request notification permission`
3. **Try Incognito Mode**: Clears cached service workers

---

## Environment Variables

| Variable | Location | Purpose |
|----------|----------|---------|
| `VAPID_KEY` | NotificationService | Web push authentication |
| `FIREBASE_PROJECT_ID` | Edge Function secrets | FCM API endpoint |
| `FIREBASE_SERVICE_ACCOUNT` | Edge Function secrets | FCM authentication |
| Supabase `xzdvtzdqjeyqxnkqprtf` | Edge Function | Project reference |

---

## Testing Checklist

- [ ] Android: Send message → notification appears grouped by conversation
- [ ] Android: Tap notification → opens specific chat (not dashboard)
- [ ] iOS: Same as Android tests
- [ ] Web (Chrome): Permission prompt on user action works
- [ ] Web (Chrome): Background notification appears
- [ ] Web (Safari): App loads without hanging
- [ ] Cold start: Notification deep link works after app kill

---

*Document prepared for AI agent handoff. All file paths are absolute for easy reference.*
