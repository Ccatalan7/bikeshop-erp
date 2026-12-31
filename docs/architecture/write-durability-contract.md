# Que nada se pierda al guardar

**Desde el 2026-11-04.** Lo que alguien guarda en el ERP llega al servidor, o
queda a la vista que no llegó. Nunca un «guardado» que no existe.

## Por qué existe

El 2026-11-04 el compañero que atiende el taller lo dijo así: «cosas que yo sé
que registré no quedan registradas… ese es como el mayor problema que hemos
tenido», y pidió «trabajar local primero y luego sincronizar» y «alguna especie
de salvado automático». El dueño: «aplica lo que hacen las empresas de software
de ERP profesionales».

La causa, medida ese día:

- El taller usa la app de macOS con internet VTR que se corta por minutos en
  horario de atención. Los registros del servidor muestran **cero errores**: lo
  que falla nunca llega, así que el servidor no puede verlo. Los huecos de
  `rpc/get_checked_in_employees` (una vez por minuto) son la señal de los
  cortes.
- Fuera de la bandeja del taller (`WorkshopCommandOutbox`), cada guardado salía
  **una sola vez, sin tiempo límite**. Un corte dejaba el botón girando o
  fallaba con un aviso de 4 segundos («Error guardando cliente: ClientException…
  uri=…») que se iba antes de que la persona lo leyera. Si había salido de la
  pantalla, lo escrito se perdía sin rastro.
- Lo escrito antes de «Guardar» vivía sólo en la memoria del formulario: un
  cierre, un «atrás» o un corte de luz lo borraba.

## Lo que garantiza

1. **Reintento solo, sin duplicar.** Cada envío tiene tiempo límite y se
   reintenta cuando repetirlo no puede dejar nada dos veces.
2. **Estado honesto, a la vista.** Un aviso abajo dice «Sin conexión ·
   Reintentando», «Guardando… · La conexión está lenta» o «Conexión
   recuperada». Nunca dice «guardado» si no llegó.
3. **Lo que no llegó queda en el equipo.** Cada guardado se anota en el equipo
   antes de salir; si no alcanza a llegar (o la app se cierra mientras dice
   «Guardando…») queda en la bandeja «Cambios sin guardar», sobrevive a cerrar
   la app, se reenvía solo si ni siquiera una repetición de la persona puede
   dejarlo dos veces, y si no espera su decisión.
4. **Lo escrito se guarda mientras se escribe.** Los formularios conectados
   guardan en el equipo lo que la persona teclea, y lo recuperan solos al
   volver a abrirlos, con «Deshacer».

## Las piezas y su dueño

| Pieza | Archivo | Qué hace |
|---|---|---|
| Transporte | `lib/shared/services/network/resilient_http_client.dart` | El `http.Client` de Supabase (`main.dart` → `createErpHttpClient`): tiempos, reintentos, bandeja |
| Qué es repetible | `lib/shared/services/network/request_safety.dart` | Clasifica cada petición: lectura, comando con llave, cambio repetible, alta, sesión, función |
| Etapa del fallo | `stage_aware_sender_io.dart` / `_stub.dart` | En escritorio y teléfono distingue «no salió» de «se cortó»; el navegador no puede |
| Estado de conexión | `lib/shared/services/network/connection_status.dart` | En línea / lenta / sin conexión, con sonda a `/auth/v1/health` |
| Bandeja | `lib/shared/services/network/unsaved_changes_journal.dart` | Lo que no llegó, en el equipo y por persona; la nota previa de cada guardado |
| Llaves sostenidas e identidades | `lib/shared/services/network/operation_identity.dart` | `StableOperationKeys` (qué se reenvía solo), `RecordIdentities` (la identidad de un registro nuevo con borrador), `HeldRecordIdentity` (la de un formulario sin borrador) |
| Altas con identidad | `lib/shared/services/database_service.dart` | `insert`/`insertIdentified`: el `id` desde el equipo en `clientIdentityTables` y el 409 de su propia fila |
| Aviso y bandeja en pantalla | `lib/shared/widgets/connection_status_prompt.dart` | El aviso abajo al centro y el panel «Cambios sin guardar» |
| Píldora | `lib/shared/widgets/vb_status_pill.dart` | El control compartido de los dos avisos |
| Borradores | `lib/shared/widgets/form_draft_scope.dart`, `lib/shared/services/form_drafts/form_draft_store.dart` | El salvado automático de un formulario |
| Borrador de un documento | `lib/shared/services/form_drafts/document_draft_store.dart` | `DocumentDraftKeeper` (la venta manual entera, con sus líneas; la venta rápida) y `DocumentDrafts.claim` (un lugar por documento abierto) |
| Aviso de recuperado | `lib/shared/widgets/draft_restored_pill.dart` | «Cambios recuperados · hace 2 min · Deshacer», igual en los dos borradores |
| Pregunta al salir | `lib/shared/routes/route_exit_guard.dart` | `RouteExitGuard`: la página con algo sin guardar responde antes de que una navegación saque su ruta (`onExit`); ver «Salir con algo sin guardar» |

Los mensajes del equipo tienen la suya desde el 2026-12-31 (`MessageOutbox`,
`_durableElsewhereTables`): salen solos y en orden, así que uno que no llegó
no aparece en «Cambios sin guardar» sino en su chat, con un reloj
(`mensajes-del-equipo.md`).

La bandeja del taller (`WorkshopCommandOutbox`) y la de WhatsApp siguen siendo
dueñas de lo suyo: sus comandos (`save_bike_aggregate`,
`save_mechanic_job_lines_v1`, `transition_mechanic_job_status`,
`create_mechanic_job_v1`, `record_workshop_command_attempts_v1`,
`enqueue_whatsapp_message_v1`) no entran a la bandeja general
(`_durableElsewhereRpcs`), para no tener dos dueños del mismo reenvío.

Tampoco entran las funciones que escriben sin ser un cambio de la persona
(`_notChangeRpcs`, `RequestSafety.notAChange`): reservar el folio de un
documento (`get_next_document_number`), el registro de acceso al leer una
clave (`get_supplier_credential_v2`), y abrir el comprobante de entrega
(`ensure_job_delivery_document_v1`, que lo arma si falta) o sacar el código
del QR de la cuenta (`issue_customer_portal_claim_code_v1`), 2026-11-04. Si no
llegan no hay nada que reenviar: el documento pide su folio otra vez al
guardarse, y el comprobante y el QR se piden al abrir el diálogo. Visto en la app el 2026-11-04:
una venta guardada sin conexión dejaba en «Sin guardar» un «Cambio» que nadie
sabía qué era, y reenviarlo sólo gastaba un folio.

## El transporte

- **Tiempos:** 45 s para que llegue la respuesta de una lectura, 60 s de un
  cambio, 180 s de una función (las de IA cortan a 150 s); 60 s de silencio
  máximo mientras llega un cuerpo. Hasta 6 intentos en 40 s, con espera de 0,5 →
  8 s y ±20 %.
- **Lo que no salió se reintenta siempre:** si la conexión nunca se abrió (sin
  red, sin nombre, conexión rechazada, TLS sin terminar) el servidor no recibió
  nada.
- **Lo que se cortó después de salir sólo se reintenta si es repetible:**
  lecturas; comandos con llave de operación (`p_operation_key`,
  `p_idempotency_key`, `p_operation_id`, `p_checkout_key`); `PATCH`, `PUT` y
  `DELETE`; altas con `Prefer: resolution=merge-duplicates|ignore-duplicates`;
  y **altas con identidad**: un `POST` cuyas filas traen `idempotency_key` o un
  `id` con forma de uuid (ver abajo). Un alta simple (`POST` sin identidad) que
  se cortó **no** se repite: podría quedar dos veces.
- **503 y 429** (el servidor no lo procesó) se reintentan siempre; **502, 504 y
  520–524** sólo si es repetible.
- Una función con nombre de lectura que consume algo (`get_next_document_number`,
  `get_supplier_credential_v2`, `calculate_payroll`) **no** es lectura.
  `p_key` es el nombre de un ajuste, no una llave.
- Lo que la persona ve si al final falla es una frase, no una traza
  (`ErpConnectionException`, que sigue siendo un `ClientException` para quien
  lo atrapa por tipo): «Sin conexión: no se guardó. Quedó en este equipo;
  revísalo en el aviso de abajo.»

## La bandeja «Cambios sin guardar»

- **Qué entra:** todo cambio (no lectura, no sesión, no función) que agotó sus
  intentos sin respuesta, con su cuerpo (hasta 256 KB; una foto no), su
  etiqueta en palabras («Cliente · Dora Pérez») y si salió o no.
- **Qué nunca entra:** la sesión ni la llave pública. Al reenviar se ponen
  frescas.
- **Por persona:** se guarda con el usuario del token; otra cuenta en el mismo
  equipo no la ve.
- **Se anota antes de salir** (`beginWrite`), como el diario de una base de
  datos. La nota no se ve mientras espera; se borra con la respuesta (cualquier
  respuesta: un rechazo lo ve la persona en su pantalla) y pasa a la bandeja si
  el transporte se rinde. Una nota que aparece al abrir la app es un guardado
  que quedó a medio camino al cerrarse: «La app se cerró antes de saber si
  llegó».
- **Se reenvía sola** al volver la conexión, al volver la app al frente y al
  renovarse la sesión, sólo lo que no puede quedar dos veces **aunque la
  persona lo haya repetido**: un comando o un alta cuya llave **sostiene su
  dueño** (`StableOperationKeys`, hasta 24 h) y un cambio repetible que no
  salió (hasta 10 min); 4 veces como máximo.
- **Por qué la llave tiene que estar sostenida (2026-11-04, antes de
  publicar).** La primera versión reenviaba sola todo comando con llave. Una
  llave evita el doble sólo si el segundo intento lleva la misma, y un comando
  cuya llave nace en cada llamada (`'p_operation_key': const Uuid().v4()`)
  más la repetición a mano de la persona quedarían dos veces.
  **Corrección del mismo día, medida en el código:** de los 20 lugares que
  sacan la llave por llamada, ninguno podía duplicar. Los 16 de compras (lista
  y plan) y la edición del gasto mandan la versión que esperan; las tareas del
  portal de trabajadores y los ajustes fijan un estado; Nóminas saca la llave
  al abrir su diálogo, no al confirmar. El cambio de estado de un trabajo
  nunca pasó por esta bandeja: es de la del taller. Los ejemplos del primer
  texto («la lista de compras», «el estado de un trabajo») estaban mal. La
  regla queda igual, para lo que se agregue.
- **Se reenvía solo, entonces:** lo que su dueño sostiene (la caja, con una
  llave por carro hasta confirmar la venta; el cobro rápido, el formulario de
  pago y el de proveedor mientras están abiertos; los registros nuevos con
  identidad, abajo) y todo comando con llave que **dice qué versión espera**
  (`p_expected_version`, `p_expected_plan_version`, `p_expected_updated_at`…
  con valor, `RequestSafety.versionGuarded`): si ya se aplicó, la versión
  cambió y el servidor rechaza el segundo, así que no puede quedar dos veces
  aunque la persona lo haya repetido con otra llave. Si el reenvío llega tarde
  y ya no calza, queda en «Revisar» con el motivo del servidor.
- **Espera a la persona** todo lo demás. El panel dice «Puede que haya
  llegado» y avisa antes de «Reenviar» que quedaría dos veces: si ya está
  guardado, en un alta simple, o si ya se hizo de nuevo, cuando reenviarlo no
  duplica lo suyo pero sí una repetición. «Descartar» pide confirmación.
- **Lo que sólo lee no queda.** Si una versión anterior tomó una lectura por un
  guardado y falló, la nota sale sola al abrir la app: se vuelve a mirar con lo
  que se sabe ahora (`_onlyReads`, 2026-12-28).
- **Se resuelve sola** si después llega un guardado igual (misma llave, mismo
  registro, o el mismo contenido sin `created_at`/`updated_at`/
  `p_client_sent_at` y, en un alta con identidad, sin el `id`): la persona lo
  volvió a guardar desde su pantalla.
- **Lo más nuevo manda, campo por campo.** Un `PATCH` posterior que llega al
  mismo registro le quita al pendiente sólo los campos que él también fijó: si
  el pendiente cambiaba el teléfono y el nuevo el correo, el teléfono sigue
  esperando. Un guardado con la misma llave que un pendiente lo reemplaza: es
  la misma operación con lo último que la persona dejó.
- **Rechazos:** si el servidor dice que no (4xx), queda con su motivo y ya no
  se reenvía solo. Si una edición vuelve sin filas (`[]`: el filtro de
  `updated_at` ya no calza), **no** se da por guardada: «No se aplicó: el
  registro cambió o ya no existe». Un 5xx al reenviar no corta el reenvío de
  los demás.

## Los borradores (salvado automático)

`FormDraftScope` envuelve el formulario sin tocar sus campos. Reglas, para que
recuperar nunca deje algo donde no va:

- Sólo campos con **etiqueta propia y única** (`labelText`). Dos «Precio» —las
  líneas de un documento— no se distinguen con seguridad y no se guardan; un
  buscador (sólo pista) tampoco.
- Sólo lo que la persona **tecleó** (el campo tuvo el foco). Lo que el
  formulario llena solo no es suyo.
- Un selector sí se guarda sin haber tenido el foco. Si el formulario los llena
  solo (la foto de la bici), avisa antes con `beforeFilling()`: el aro de una bici
  fotografiada y nunca guardada aparecía escrito en la siguiente (2026-12-22).
- Un control propio, que no es texto ni selector de Material, se envuelve en
  `FormDraftValue` (la paleta de color).
- Nunca una contraseña (`obscureText`), un campo de sólo lectura ni lo que está
  dentro de un `FormDraftSkip`. Las claves de portal de proveedores se escriben
  en su propio diálogo, fuera del borrador.
- Se guarda el valor de antes y el de después. Al recuperar, un campo que otra
  persona cambió entretanto **no se pisa**: se deja y el aviso lo dice («no
  tocamos Teléfono: cambió mientras tanto»). Por eso sirve también al editar.
- Lo de una pestaña cerrada se pone cuando la pestaña se abre, con la misma
  regla.
- Se guarda cada segundo, al cambiar de campo, al irse la app al fondo y al
  salir del formulario; 14 días como máximo; por persona.
- Al abrir, se recupera solo y el aviso «Cambios recuperados»
  ofrece «Deshacer» hasta que la persona sigue escribiendo o lo cierra.

**Conectar un formulario** son tres cosas, y una cuarta si el registro nuevo
lleva identidad:

1. Envolverlo: `FormDraftScope(key: _draft, draftKey: 'cliente:${id ?? 'nuevo'}',
   ready: !_isLoading, child: …)`. La llave nombra el registro; un formulario
   nuevo que viene con datos de otro lado los lleva en la llave
   (`producto:nuevo:<código>`), para no ofrecer el borrador de uno en otro.
2. Al guardar bien, **antes** de salir: `_draft.currentState?.markSaved()` y
   `unawaited(FormDraftScope.forget(llave))` (por si la persona salió mientras
   se guardaba). Sin esto, un formulario **nuevo** ofrecería otra vez lo ya
   guardado.
3. «Cancelar»/«Descartar» explícitos: `_draft.currentState?.discard()`. La
   flecha de volver sólo sale: lo escrito espera.
4. Si el registro nuevo sostiene su identidad con el borrador
   (`RecordIdentities`), la llave del nuevo no es fija: sale de
   `FormDrafts.claimNew('cliente:nuevo')` en `initState` (`cliente:nuevo#<uuid>`)
   y `ready` espera ese lugar. Con una llave fija, dos pestañas con el mismo
   formulario nuevo compartían borrador e identidad: si el «Guardar» de la
   primera llegó sin respuesta, el de la segunda la actualizaba con otro
   registro. El lugar se suelta en `dispose` (`DraftSlots.release`) y el de
   una pestaña que se cerró sin guardar lo toma la siguiente que abre.

Conectados el 2026-11-04: cliente (`customer_form_page.dart`), trabajo del
taller (`mechanic_job_form_page.dart`; la pestaña Productos y Servicios va en
`FormDraftSkip`), producto, proveedor, gasto y la ficha de la bici
(`bike_form_dialog.dart`, con `bannerAtBottom`: en el diálogo el aviso va sobre
sus botones y no tapa el título del paso; su «Cancelar» sólo cierra, así que lo
escrito vuelve con «Deshacer»). El aviso «Cambios recuperados» dura
como máximo un minuto.

**La venta manual guarda la venta entera** (`DocumentDraftKeeper`,
2026-11-04). Lo que se escribe a mano ahí son las líneas, y un borrador por
etiquetas no las distingue (dos «Precio»). El formulario de venta nueva guarda
en el equipo el documento completo cada 2 s y cuando la app se va al fondo,
como su propio `Invoice.toFirestoreMap()`, y lo devuelve por `Invoice.fromJson`,
el mismo camino con que abre una venta guardada. Las ventas que nacen de un
trabajo no lo usan: las arma el trabajo.

- **Un lugar por venta abierta.** El ERP abre varias pestañas: con un solo
  borrador por tipo, dos ventas nuevas a la vez se pisaban el borrador y
  compartían identidad, y el «Guardar» de una podía actualizar la otra.
  `DocumentDrafts.claim('venta:nueva')` le da a cada formulario el borrador más
  reciente que ninguna pestaña tiene abierto (quedó de una que se cerró sin
  guardar) o uno nuevo, `venta:nueva#<uuid>`; se suelta al cerrar. Con un
  cliente elegido de antemano, `venta:nueva:cliente:<id>`.
- **Se pone antes de mostrar el formulario**, con «Venta recuperada ·
  hace N min · Deshacer». Si no, lo que la persona alcanza a
  escribir queda debajo de lo recuperado. La fecha vuelve a la hora local
  (`toLocal()`): el borrador la guarda como instante (UTC) y una venta armada
  de noche volvía con la fecha de mañana. Si se guardó otro día, va la de hoy.
- **La identidad y el folio viven con el borrador.**
  `RecordIdentities.of(<lugar>)` es la identidad de la venta en cada intento;
  el borrador anota con cuál se intentó (`_record_id`) y, si el contador le
  asignó folio, cuál (`_taken_number`). Un reintento de la misma venta usa el
  folio que ya tiene: pedir otro gastaba un número y le cambiaba el folio a la
  que sí llegó. El folio de respaldo (el contador no respondió) no se reserva,
  y uno que el servidor rechazó tampoco.
- **Si el intento anterior llegó, no se presenta como venta nueva.** Al
  recuperarla, si su identidad ya está en el servidor (la bandeja la envió sola
  después del corte): «La venta FV-… ya quedó guardada ·
  Abrir». Transformarla en otra pisaría la guardada. Sin conexión no se espera
  más de 3 s; el próximo «Guardar» igual la reconoce por su identidad.
- Se suelta con la venta guardada, con «Deshacer», si ya había llegado y al
  cerrar el formulario vacío.

**La venta rápida y el carro del punto de venta** (2026-12-30) usan el mismo
borrador, uno por persona, porque hay un solo panel y un solo carro. Antes la
venta rápida se perdía al cambiar de herramienta, y el carro seguía ahí para la
persona que entrara después. Vuelven sin aviso, hasta 12 horas, con la misma llave
de cobro: si el cobro anterior sí llegó, repetirlo devuelve esa misma venta. Se
sueltan al cobrar. Quién ve qué al cambiar de cuenta está en
[quien-usa-el-computador.md](quien-usa-el-computador.md).

## Salir con algo sin guardar

**Desde el 2026-11-30.** Ninguna navegación saca un trabajo del taller con algo
sin guardar sin preguntar. La pregunta la hace la ruta (`RouteExitGuard`,
`lib/shared/routes/route_exit_guard.dart`), no el `PopScope` de la página:
go_router llama el `onExit` de la ruta con **cualquier** navegación que la saca
(la barra lateral, un aviso, un enlace, `context.go`), y `PopScope` sólo ve el
«atrás». Cerrar la pestaña pregunta lo mismo
(`WorkspaceManager.registerWorkspaceCloseGuard`).

**Por qué.** Un mecánico avisó que creó una pega y nunca apareció en la
tabla. En el servidor no faltaba nada: las 17 pegas que llegaron entre el 26 y
el 30 de noviembre existían, con números seguidos, y ningún intento de alta
había fallado (`workshop_command_attempts`). Lo que faltaba nunca salió del
Mac. Dentro de una pega nueva el cliente y la bici se guardan apenas se crean,
con su aviso verde, pero la pega recién con «Guardar». Salir por la barra
lateral la botaba sin decir nada, y al abrir «Nuevo trabajo» otra vez el
borrador devolvía sólo el texto, no el cliente, la bici ni las líneas. Así se
reprodujo en la app el 2026-11-30. En la base quedan clientes y bicis creados
sin un alta detrás, pero desde el servidor no se distingue cuál fue esto y
cuál un trabajo que nunca se iba a crear: una pega que no salió del equipo no
deja rastro.

- **Qué pregunta:** «Seguir editando», «Salir sin guardar» (descarta también el
  borrador) o «Guardar» (se queda y guarda por el camino de siempre; al guardar
  bien sale sola). En un trabajo nuevo dice que todavía no existe: «se crea al
  apretar Guardar; si sales ahora, no queda en la tabla».
- **Qué cuenta como «sin guardar»:** la huella del formulario
  (`_buildInlineDraftFingerprint`: cliente, bicis, tipo, líneas, textos,
  adjuntos) distinta de la que dejó la carga o el último guardado.
- **Mientras guarda** no se sale: el resultado se vería en una página que ya no
  está.
- **Lo que ya va en camino no se pregunta.** Si «Guardar» quedó sin respuesta y
  nada cambió después, todo está en la bandeja del taller, que lo manda sola:
  sale sin preguntar, con el aviso de que se envía solo, y suelta el borrador
  para que al abrir otra pega nueva no vuelva lo que ya va en camino.
- **Las salidas propias no preguntan.** Después de guardar, de descartar o para
  abrir lo creado, el formulario marca `_leavingDeliberately` antes de navegar.
- **Si la pregunta falla, no se sale** (`RouteExitGuard.canExit` responde
  `false`): perder lo escrito por un error de la pregunta es peor.
- **Para conectar otra página:** la ruta lleva `onExit` y le pasa a su página
  `exitGuardScope: (alcance, state.pageKey)`; la página registra su pregunta
  en `initState` y la suelta en `dispose`. La factura de compra usa el mismo
  registro (`PurchaseInvoiceExitGuard` lo delega).
- **Al crear una bici dentro de un trabajo nuevo**, el aviso verde dice «El
  trabajo se crea al apretar Guardar». Antes decía sólo «creada y agregada»,
  y eso se leía como si la pega ya estuviera.

## La app se instala sola, y no bota nada

**Desde el 2026-12-16 (macOS).** Una versión bajada se instala sola cuando nadie
está usando la app (`lib/shared/services/desktop_auto_update.dart`): recién
abierta y sin tocar, tras 45 minutos quieta, o con el primer toque después de
tres horas. Como mucho una vez cada 12 horas.

**Por qué.** Se bajaba sola en un minuto y esperaba a que alguien apretara
«Reiniciar» en un aviso que se cierra con una X. Medido ese día: un Mac llevaba
12 versiones de atraso y otro 24. Reiniciar toma de 9 a 14 segundos, pero
costaba las pestañas abiertas.

- **Cada editor dice si tiene algo sin guardar** (`UnsavedWork`,
  `lib/shared/services/unsaved_work.dart`): con `HoldsUnsavedWork` en su `State`,
  o `watch`/`release` si vive en un servicio (la caja, el editor del sitio).
  Es una pregunta silenciosa; la de `RouteExitGuard` abre un diálogo. Un editor
  nuevo que lleva su propia cuenta y no la dice hace fallar
  `test/unit/unsaved_work_contract_test.dart`.
- **Lo que no lleva cuenta también frena:** un campo de formulario que alguien
  cambió (`hasTouchedForm`), un diálogo o un menú abierto, algo escrito en la
  barra derecha y un guardado en camino. Si la pregunta falla, se espera.
- **Vuelven las mismas pestañas** (`WorkspaceManager.rememberForUpdate`), con la
  que se miraba al frente y las demás sin cargar hasta abrirlas. La nota se borra
  antes de usarla: si una página no abre, la próxima vez la app parte limpia.
- **Sin internet no se cierra:** el interruptor se lee recién al decidir, y sin
  respuesta tampoco podría el instalador comprobar la versión.
- **El interruptor** es `company_settings.desktop_auto_update = 'off'`.
- Windows sigue con el botón: falta probarlo en un computador de verdad.

Lo que detiene a una versión lista (`in_use`, `unsaved`, `failed`…) lo dice cada
equipo en `app_installations` (`20261217013000`); si alguien sigue un día entero
en una anterior, a quien manda le aparece en «Hoy».

## Altas con identidad

Un alta lleva su `id` desde el equipo: si el primer envío llegó y la respuesta
se perdió, el segundo choca con su propia llave primaria (409, código 23505) y
no crea otra fila. Medido en producción el 2026-11-04: toda tabla con columna
`id` la tiene como llave primaria, ningún disparador reasigna `NEW.id`, toda
columna `idempotency_key` tiene índice único, y el rol `authenticated` puede
escribir `id` en las 34 tablas de `clientIdentityTables` sin que ninguna
política de alta lo mire.

**El choque no dice con qué fila.** Con RLS, Postgres no pone los valores de la
llave en el detalle del 23505 (ensayo que se deshace, como `authenticated`, el
mismo día: el detalle llegó vacío), y el choque puede ser con otra llave única
(el RUT). Por eso la fila propia se reconoce **leyéndola por su identidad**
con la misma sesión, nunca buscando el `id` en el texto del error. La primera
versión lo buscaba en el texto y habría tratado como rechazo cada reintento
que sí había llegado.

- **Por llamada.** `DatabaseService.insert` le pone un `id` a toda alta de
  `clientIdentityTables` (34 tablas `uuid` con valor por defecto) que no trae
  el suyo. Basta para los reintentos del transporte: el mismo envío, repetido.
  Si choca (23505) y la fila con ese `id` existe, `insertIdentified` la
  devuelve con `alreadySaved`; si no existe, el choque era con otra llave y el
  error sigue su camino. La bandeja hace lo mismo al reenviar: un 409 se da por
  guardado sólo si la lectura por su identidad trae la fila.
- **Sostenida entre intentos.** Para que un segundo «Guardar», el reenvío de la
  bandeja y el de después de cerrar la app lleven **el mismo** `id`, el dueño
  lo sostiene:
  - con borrador, `RecordIdentities.of(llaveDelBorrador)`: vive en el equipo
    con el borrador y se suelta con él (`markSaved`, `discard`, «Deshacer»,
    `FormDraftScope.forget`), en el lugar de su borrador por pestaña
    (`DraftSlots`): cliente nuevo (`cliente:nuevo#<uuid>`), gasto nuevo
    (`gasto:nuevo#<uuid>`) y la venta manual (`venta:nueva#<uuid>`, arriba).
  - sin borrador, `HeldRecordIdentity` en el `State`: vive mientras el
    formulario está abierto. Sin borrador, un formulario nuevo vacío es otra
    intención: si la identidad le sobreviviera, un intento viejo que sí llegó
    quedaría pisado por la venta siguiente. La venta que nace de un trabajo
    (`invoice_form_page.dart` con `preselectedJobId`) y el editor de venta
    (`sales_invoice_editor.dart`).
  - sin borrador ni formulario propio, por lo que se escribió: las altas de
    cliente que llegan a `CustomerService.createCustomer` sin `recordId` (el
    diálogo de cliente del trabajo, el alta rápida por nombre de la venta)
    sostienen un `id` por taller, nombre sin mayúsculas ni espacios de más y
    los últimos nueve dígitos del teléfono, durante 10 minutos desde el último
    intento; dos toques que se cruzan esperan el mismo guardado. El mismo
    nombre y teléfono es la misma persona; dos personas que comparten teléfono
    tienen nombres distintos.
- **La base rechaza el mismo cliente creado otra vez en minutos**
  (`guard_customer_recent_duplicate`, 2026-11-25): mismo taller, nombre y
  teléfono que otro cliente creado hace menos de 10 minutos, con otra
  identidad, es 23505 con `customer_recent_duplicate` en el detalle y el `id`
  existente en la pista; `createCustomer` devuelve ese cliente. Protege
  también a las versiones instaladas que todavía mandan un `id` por toque.
  No juzga cuentas del portal (`auth_user_id`) ni lo de hace más de 10
  minutos (una restauración reinserta filas viejas).
- **El dueño reconoce su intento anterior.** La identidad sola no basta si el
  servicio revisa antes de insertar: «Ya existe un cliente con este RUT» y «Ya
  existe una factura con el número…» no cuentan la fila con el propio `id`.
  Cuando `alreadySaved` llega en `true`, queda lo último que la persona dejó
  (se actualiza por el camino normal de edición) y no se repite lo que vino
  después del alta (la ficha de puntos del cliente se crea sólo si falta).
- Gasto nuevo: identidad del borrador (`gasto:nuevo`); si el intento anterior
  llegó, el encabezado queda con lo último y las líneas se reemplazan (no se
  suman). Gasto rápido del riel: `HeldRecordIdentity`.
- **El error de conexión pasa tal cual.** Un servicio que envuelve todo error
  en `Exception('No se pudo guardar…: $e')` le quita a la pantalla la forma de
  saber que quedó a salvo: `ErpConnectionException` se relanza sin envolver
  (gasto y venta lo hacían; corregido el 2026-11-04).
- **No** con `Prefer: resolution=ignore-duplicates`: con `ON CONFLICT DO
  NOTHING` los disparadores `BEFORE INSERT` corren y sus efectos quedan aunque
  la fila choque (un folio, un movimiento). Con el alta simple el 409 deshace
  la sentencia entera.

## El aviso de un guardado que no terminó

`showSaveFailure(context, error, failed: 'Error guardando cliente')`
(`lib/shared/widgets/save_failure_feedback.dart`) es el aviso de todos los
formularios. Si el cambio quedó en el equipo (`ErpConnectionException.kept`)
muestra el mensaje del transporte tal cual, en el tono de atención y 8 s: dice
dónde quedó y si se envía solo. Si falló de verdad, `«$failed: $error»` en el
tono de peligro. Antes cada formulario anteponía su «Error guardando…» en rojo
a un mensaje que decía que estaba a salvo, y eso invita a repetirlo o a darlo
por perdido. Lo usan cliente, gasto, gasto rápido, venta (página y editor),
pago y cobro rápido.

## Cómo hacer que un guardado nuevo se reenvíe solo

1. Lleva una llave (`p_operation_key` respetada por la función) o una
   identidad de fila (arriba). Con eso el transporte lo reintenta sin riesgo.
2. La llave nace **una vez por intención** de la persona (un carro, un
   formulario abierto, un borrador), no en cada llamada, y su dueño la
   sostiene: `StableOperationKeys.hold(llave)` antes de mandarla y
   `release(llave)` cuando la intención termina (se confirmó, se vació, se
   cerró). Sólo entonces la bandeja la reenvía sola.
3. Una llave por llamada (`const Uuid().v4()` en el cuerpo) queda protegida
   contra sus propios reintentos; si falla, se reenvía sola sólo si el comando
   manda la versión que espera. Si no, espera a la persona.

## Límites conocidos

- Un alta sin identidad sostenida que falló espera a la persona. Cliente nuevo,
  gasto, venta manual, caja, cobro rápido y pagos ya la sostienen, y el
  proveedor sostiene su llave mientras su contenido no cambia; los comandos con
  llave por llamada que no mandan su versión esperan.
- **Corrección 2026-11-25:** «cliente nuevo ya la sostiene» era cierto sólo
  para la ficha de cliente. El diálogo de cliente del trabajo y el alta rápida
  de la venta sacaban un `id` por toque, y con la conexión cortada cada toque
  quedó como otro cliente: 15 fichas sobrantes en 9 grupos (una clienta seis
  veces en 25 s). Ahora los cubre la identidad por contenido y la guardia de la
  base. Antes de afirmar que un registro «ya la sostiene», buscar todos los
  que llaman a su alta (`grep -rn "createCustomer("`), no sólo el formulario
  principal.
- La pregunta al salir cubre el trabajo del taller rutado y la factura de
  compra. El trabajo embebido en la tabla del teléfono pregunta sólo con su
  «Cancelar», y cerrar la app (Cmd+Q o la ventana) no pregunta: lo escrito
  vuelve con el borrador, que en un trabajo recupera los textos, no el
  cliente, las bicis ni las líneas.
- Producto, proveedor y trabajo nuevos no llevan identidad y su borrador sigue
  siendo uno por tipo: abiertos en dos pestañas, el segundo continúa lo que se
  escribió en el primero (en el servidor no se pisa nada).
- La nota previa se borra apenas llega la respuesta; si la app se cae justo en
  ese instante, al abrirla aparece algo que sí llegó («Puede que haya
  llegado»).
- Una edición con `updated_at` que llegó la primera vez y se reintentó vuelve
  sin filas: la pantalla dice que otro la cambió, aunque fue el propio primer
  intento. No se pierde nada (lo guardado está); al recargar se ve.
- En la web el navegador no dice si la petición salió: un corte se trata como
  «puede que haya llegado».
- Fuera de la venta manual, las líneas de los documentos no van al borrador
  (compra, cotización, la pestaña de productos del trabajo).
- El lugar de cada registro nuevo se reparte dentro de una ventana de la app.
  En la web, dos pestañas del navegador que abren el mismo formulario nuevo a
  la vez pueden recuperar el mismo borrador sin guardar: se ve el mismo en las
  dos.
- Una venta guardada y reabierta muestra la fecha del instante en UTC
  (`sales_invoices.date` es `timestamptz` y el formulario no la pasa a hora
  local): una hecha de noche (desde las 21:00 en horario de verano, las 20:00
  en invierno) aparece con la fecha del día siguiente. Medido el 2026-11-04:
  16 de 1.056 ventas tienen el día UTC distinto del de Chile. Sólo se ve así;
  al guardarla de nuevo conserva el mismo instante.

## Cómo se prueba

- `test/unit/resilient_http_client_test.dart` (clasificación, transporte,
  bandeja), `test/unit/stage_aware_sender_io_test.dart` (contra un servidor
  real), `test/widget/connection_status_prompt_test.dart` y
  `test/widget/form_draft_scope_test.dart`.
- En la app de depuración: `scripts/dev/app_control.sh offline on` simula el
  corte **sin que nada salga del equipo** (se puede guardar sin escribir en
  producción; lo que quede en la bandeja se descarta antes de `offline off`).
  `offline off` vuelve y debe mostrar «Conexión recuperada».
