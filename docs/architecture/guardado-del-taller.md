# El guardado del taller

Cómo se guardan la bici, su ficha, las líneas y la memoria: un comando, con llave, versión y respaldo en el equipo.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

**Donde el texto diga «local, sin desplegar», ya está en uso:** la base desde el 2026-09-29 y
la app desde el 2026-10-01. Y donde diga que una incompatibilidad rechaza el cierre o la línea,
está apagado desde el 2026-11-30 (Master Schema §6.1).

## Atomic bicycle aggregate persistence boundary

Implementation status (2026-07-16): implemented, verified and deployed in
production through
`20260714120000_add_atomic_bike_aggregate_save.sql`. Production readback and a
browser canary confirmed the RPC/ACL/RLS contract, one atomic bike + profile
commit, its two audit events and its durable replay receipt. Any future client
change that depends on this command must still preserve the schema-first
release order; the database dependency is already active.

`bikes` and `bike_profiles` remain normalized sources of truth, but the full
bicycle form must persist them as one logical aggregate command.

Canonical command/read contract:

- `public.get_bike_aggregate(bike_id)` returns the tenant-owned `bikes` row and
  its optional `bike_profiles` row in one authenticated read.
- `public.save_bike_aggregate(...)` creates or updates the bike, optionally
  creates/updates its profile, appends the corresponding bike events, and
  stores the command receipt inside one PostgreSQL transaction.
- the client supplies a stable bike UUID and operation key before the request;
  an uncertain response must reuse that key so committed work is replayed
  instead of duplicated.
- the command compares the loaded `updated_at` values before replacing either
  row. A stale editor must reload rather than overwrite newer profile truth.
- a null profile payload means "preserve the current profile," not "replace it
  with empty JSON."
- full-profile editors must preserve technical/intake keys they do not render.
  Narrow downstream promotion without an authoritative profile id must merge
  into current truth instead of replacing the whole ficha.
- **Second editor of the same ficha (2026-10-02).** «Editar ficha» in the
  bike record (`BikeRecordPanel`) edits the technical sheet in place instead
  of opening the bike form (owner: the floating new-bike form was the wrong
  surface for completing a sheet). It writes through the same
  `save_bike_aggregate` command with a stable operation key and the read
  `updated_at`s, and its model, `lib/modules/bikeshop/services/bike_spec_draft.dart`,
  applies the form's rules: one option catalog for both
  (`config/bike_sheet_options.dart`), suspension limited by bike type (a BMX
  rule-set `rigid` is saved as `bike_type`, unconfirmed), brake- and
  bottom-bracket-dependent facts hidden and dropped with their origin,
  `unknown`/registry-unknown reviewed but never confirmed, platos × piñones
  saved together as `drivetrainConfig` + `drivetrainSpeeds`, an unreadable
  legacy drivetrain kept until replaced. **It writes only what changed**
  (Codex review, 2026-10-02): an untouched fact keeps its stored value,
  origin and confirmation —no rounding (`41.96` stays), not dropped because
  today's visibility rule hides it—, and so do the `bikes` columns (a `29''`
  nobody touched stays `29''`), intake, catalog link and unknown technical
  keys. Confirming an unconfirmed fact without changing it («Confirmar», or
  picking the same value) marks it `mechanic`/confirmed; if the sheet showed
  it from a legacy pedalier key (`bb_shell_width_mm`…) or from the bike's
  `spoke_count`, the confirmed value is written under its own key, because
  confirming affirms that value. Marks of a value still stored under a legacy
  key are kept, and measures are shown whole (`41.9614`, not rounded) so a
  confirmation affirms the stored number. Touching one wheel's
  spokes writes both wheels, because a wheel without its own count reads the
  bike's `spoke_count`, which moves with it. The bike form still rebuilds its
  managed keys (it drops hidden ones and rounds to one decimal); production
  had 0 of 196 profiles exposed to that on 2026-10-02. Before editing it resumes the bike's
  outbox and refuses to edit over a save still pending on that device; a
  stale rejection re-reads the aggregate and re-applies the mechanic's
  changes for review. Section 6, «Dirección y cockpit», has its seven keys
  since 20261002170000 (see «Cambios de partes — dirección y cockpit»).
- **Foto de la bici recibida, 2026-12-21.** Con una foto se llenan los datos de
  la bici, en `BikeFormDialog` y en el editor de identidad de `BikeRecordPanel`.
  El contrato completo, del teléfono al servidor, es
  `docs/architecture/bike-photo-intake-contract.md`. Lo que toca a la ficha:
  - La foto llena sólo lo vacío, o corrige lo que ella misma puso. Lo que
    escribió o borró una persona no se toca.
  - Marca, modelo, año, color, aro, tipo, frenos y transmisión van a su campo,
    con fuente técnica `photo` y sin confirmar.
  - Lo que no tiene campo propio (horquilla, cambio, bielas, piñón, neumáticos,
    motor, tija, material, grupo y un rango de años) queda en
    `technical_profile.photoObservations`, con las claves del servidor, y sirve
    para buscar la bici.
  - Las marcas y los modelos sin coincidencia exacta quedan como texto en la
    bici. La lectura no crea productos ni modelos de catálogo.
  - La foto cruda no es la imagen de la bici: es privada. La que alguien agrega a
    mano en «Notas y fotos» sí, y sigue por la bandeja existente en
    `bike-images/<tenant>/<bike_id>/`.
  El tipo de una bici nueva parte sin definir. `mountain` lleva doble
  suspensión y `mountain_hardtail` carece de amortiguador trasero.
  `folding`, `fixie` y `child` tienen códigos y siluetas propias.
  Una medida por sí sola nunca asigna el tipo en el ingreso.
- **Model image, 2026-12-21.** Marcas y modelos owns the image for a
  catalog model and a specific paint variant. In the public `bike-images`
  bucket only catalog pictures belong under
  `<tenant>/models/<model_id>/<color_key>/<version>.webp` (or JPG/PNG).
  A new version supersedes earlier objects without deleting them. Migration
  `20261221225531` exposes the latest object per variant through the
  read-only, security-invoker view `bike_model_reference_images` using
  the caller's access to the catalog and Storage. No bicycle row changes.
  `BikeModelImages` uses the tenant and model ID, or an exact, unambiguous
  brand and model for legacy rows without an ID. Color keys preserve order
  and finish, and ignore how the colors are joined: «Rojo/negro» and «Rojo y
  negro» are the same variant. Missing color uses `sin-color` only. The directory and record
  share `BikePortrait` and prefer the bike's own photo. A model image carries
  «Imagen referencial». Unknown variants use a local profile by family.
  Neither source supplies components, measurements or confirmation.
- **El color de la bici se elige, 2026-12-22.** `bikes.color` sigue siendo texto, y
  desde ese día lo escribe una sola paleta de 28 colores (`config/bike_colors.dart`):
  uno a cuatro, el principal primero, como «Rojo y negro». Había 466 bicis con el color
  escrito de 109 formas, y en ese campo también «27.5» y «EXPERT». `BikeColorField` es
  el único control (formulario, ficha de la bici e imágenes de un modelo), `BikeColorLabel`
  lo muestra con sus círculos y `bikeColorLabel` lo dice con los nombres de la paleta en
  las listas. Un texto de antes que dice algo más («Negro con letras verdes») se muestra
  entero hasta que alguien elija otro. Quien lee la foto sólo puede anotar esos nombres
  (`_shared/bike_colors.ts`; `test/unit/bike_colors_test.dart` compara las dos listas).
- **Third editor: the bike itself, in place (2026-10-02).** «Editar» on the
  bike page no longer opens the floating bike form: brand, model, year,
  colour, serial and photos are edited in the identity column (the header on
  narrower widths), and notes, purchase date, purchase price and warranty in
  the Notas tab, with one save bar for both. The model is
  `lib/modules/bikeshop/services/bike_identity_draft.dart`: it writes only the
  fields that changed through `save_bike_aggregate` with a stable operation
  key. Identity-only saves keep `profile: null`. A photo with technical
  observations includes the merged profile and its expected version. Brand and
  model come from the catalog (`bike_brands`, `bike_models`); typing one that
  is not there adds it, as the form did. Another brand drops the model,
  because the server rejects a catalog model of another brand, and since
  `Bike.toJson` omits a null `model_id` (the server would keep the old one)
  the save names the links it clears (`clearCatalogLinks`). New photos are
  uploaded at save time through the same outbox image intents as the form,
  and released if the edit is left unsaved. «Archivar bici» sets
  `is_active = false` with nothing else in the same save; an archived bike
  shows «Archivada» and «Reactivar» instead of «Nuevo trabajo» (the
  directory and the job forms already left archived bikes out). The floating
  form also edits a selected bike in workshop intake.
- **Corrección 2026-09-27.** La promoción desde un servicio ya no pasa por el
  cliente. Antes llamaba a `BikeshopService.upsertBikeProfile`, que reescribía
  la fila completa sin comparar versiones cuando traía id. Ahora la escribe
  `patch_bike_technical_facts_v1`, dato por dato. Cada dato lleva el valor que
  la app vio al cargar la ficha, y si la ficha ya no dice eso se rechaza todo.
  `upsertBikeProfile` fue eliminado y
  `bike_aggregate_persistence_architecture_test.dart` impide que vuelva.

Load-state contract for every existing-bike editor:

- distinguish `loading`, `loaded with profile`, `loaded without profile`, and
  `failed`;
- `loaded without profile` is the only state that may be presented as no ficha;
- `failed` must show retry and block editing/saving, because network failure is
  not evidence that the profile is empty;
- optional catalog enrichment runs after persisted profile hydration and may
  not suppress already-loaded technical truth.
- an uncertain transport outcome enters a blocking `outcome unknown` state;
  the same bike id, payload, expected versions, and operation key must be
  retried before fields, delete or save are enabled. **Desde el ítem 3
  (2026-09-28) cerrar sí se puede:** el comando quedó respaldado en la bandeja
  del equipo antes de enviarse y se reintenta solo. Si la bici se vuelve a
  abrir con un guardado suyo todavía pendiente, el formulario lo reenvía antes
  de leer la ficha y, si sigue sin respuesta, bloquea la edición con «Un
  guardado anterior de esta bicicleta quedó pendiente…»; «Confirmar guardado»
  reenvía lo respaldado, no los campos.

`bike_aggregate_save_operations` is durable idempotency/forensic evidence. It
is not a parallel bike truth store and must never be read as the current ficha;
current identity stays in `bikes` and current upstream technical truth stays in
`bike_profiles`.

Known boundary limitations before wider rollout (revisado con el ítem 3,
2026-09-28; abajo, «La bandeja de comandos del taller»):

- ~~the pending client command is retained only while `BikeFormDialog`
  remains alive~~ — el guardado de la bici pasa por `WorkshopCommandOutbox`:
  se respalda en el equipo antes de enviarse y la próxima sesión lo reenvía
  con su llave. Lo que «Configurar» promueve a la ficha viaja con las líneas
  del trabajo en `save_mechanic_job_lines_v1` (ítem 4) y lo que instala un
  trabajo terminado lo escribe el servidor.
- ~~abandoning the form before a database commit can leave an orphaned
  Storage object~~ — cada foto se anota antes de subirse y se borra cuando
  nadie puede reclamarla (formulario cerrado sin guardar, comando rechazado al
  reanudar, barrido al abrir la sesión), nunca si alguna bici la muestra.
  Quedan huérfanas las de un equipo que no vuelve a abrir la app.
- ~~support-grade failure diagnosis still needs structured client
  attempt/outcome telemetry~~ — cada intento se anota con su resultado
  (`committed`, `reconciled`, `rejected`, `stale`, `offline`, `discarded`),
  también sin red, y se entrega a `workshop_command_attempts`.
- the aggregate boundary covers bicycle identity + ficha. It does not make the
  surrounding mechanic job, job photos, or pending service-wizard promotions
  one transaction (ítem 4, abierto en eso; lo instalado por un trabajo
  terminado ya se escribe en la transición que lo termina: `cambios-de-partes.md`).

Quick save still follows the existing intake policy: it may create the bike
from the minimum identity set before the technical kernel is reviewed. If the
mechanic has entered intake/technical values, those values are part of the same
atomic command; quick save is never an identity-only excuse to discard them.

## La bandeja de comandos del taller (2026-09-28)

`lib/modules/bikeshop/services/workshop_command_outbox.dart`. El guardado de
la bici (`save_bike_aggregate`) se **respalda en el equipo antes de
enviarse**, con sus parámetros exactos y su llave, y sale de la bandeja sólo
con una respuesta definitiva. Una llave nunca cambia de contenido. Sin
respaldo no se envía (falla cerrada, como `MessagingCommandIdempotencyStore`).

Corrección del 2026-09-28: la bandeja llevaba también lo que «Configurar»
promueve a la ficha (`patch_bike_technical_facts_v1`, después de guardar las
líneas) y, por un rato, una versión «retenida» de eso que se respaldaba antes
de las líneas y se resolvía con las líneas guardadas en el servidor. Las dos
salieron cuando las líneas y la ficha pasaron a guardarse en un solo comando
con recibo (`save_mechanic_job_lines_v1`, ítem 4): una promoción ya no puede
quedar a medias entre las dos escrituras, porque son una. Lo que instala un
trabajo terminado lo escribe el servidor desde el ítem 4.

Segunda corrección, el mismo día (revisión del diff final): al sacar la
promoción de la bandeja, el comando nuevo quedó enviándose directo, con la
llave sólo en el estado del formulario. Sin red o con la app cerrada antes de
la respuesta, al reabrir no quedaba ni el comando ni la llave: se perdían las
líneas editadas y lo confirmado en «Configurar», y el recibo del servidor no
servía porque nadie tenía la llave para preguntar. Desde entonces el comando de
líneas y ficha (`job_line_save`) pasa por la bandeja igual que el guardado de
la bici: se respalda completo, con su llave, por taller y cuenta, antes de
enviarse, y una respuesta perdida se resuelve con
`get_mechanic_job_line_save_v1` (ítem 4, «Durabilidad»).

- **Resultados.** `committed` (el servidor respondió), `reconciled` (la
  respuesta se perdió y el recibo prueba que se escribió: consulta del recibo
  tras el error, o reenvío con `replayed = true`), `rejected` (el servidor no
  aplicó nada), `stale` (la bici o la ficha cambió; `PT409`), `offline` (sin
  respuesta: sigue pendiente) y `discarded`. Un 5xx, una sesión vencida o un
  error de conexión de PostgREST cuentan como `offline`, porque no dicen si se
  escribió.
- **Quién reenvía.** Al abrir la sesión (todo, y barre fotos), al volver la
  app al frente y cada 5 minutos (con espera creciente por comando: 1, 2, 4…
  hasta 60 minutos), al abrir la bici y al abrir el trabajo. Avisa lo
  definitivo: «Test MTB…: se guardó el cambio que había quedado pendiente»,
  «…ya estaba guardado; quedó confirmado», «…no se guardó porque la bici cambió
  mientras tanto», «…el servidor rechazó el cambio pendiente».
- **Fotos.** `bike-images/<taller>/<bici>/<uuid>.<ext>`, anotada en la bandeja
  antes de subirse con su dueño: la sesión de la app y el formulario. Un
  formulario que se cierra sin guardar libera sólo las suyas; el barrido al
  abrir la sesión, sólo las de sesiones que ya no existen; un comando de otra
  sesión que termina sin escribir borra las suyas. Nunca una que alguna bici
  muestra (se consulta antes de borrar). Con el formulario abierto, un rechazo
  no la borra: el formulario la vuelve a enviar tras recargar.
- **Guardado y pestañas.** Una entrada por comando, foto e intento
  (`workshop-command-outbox-v2:<taller>:<persona>:c:|i:|a:`), escrita sólo si
  cambió: dos pestañas que respaldan a la vez no se borran lo de la otra. Nada
  se envía ni se entrega con otra cuenta en la sesión: lo pendiente espera a
  su dueño. Una bici o un trabajo es una cola: si un comando sigue sin
  respuesta, los siguientes que escriben lo mismo esperan
  (`PendingWorkshopCommand.queueKeys`: la bici que guarda, el trabajo cuyas
  líneas guarda y las bicis cuya ficha toca). Un envío que la app no alcanzó a terminar se
  anota como `interrupted` al reabrir. En la web, cada pestaña late en la
  bandeja (`h:<sesión>`, al reanudar, al anotar una foto y al enviar): una
  pestaña con latido de menos de 30 minutos está viva, sus fotos no se barren
  y lo que está enviando (hace menos de 2 minutos) no se reenvía ni se da por
  interrumpido. En el Mac, el teléfono y la tableta corre un solo proceso, así
  que otra sesión es siempre una que terminó. Justo antes de borrar una foto
  se vuelve a mirar la bandeja: si un comando la tomó o su pestaña volvió a
  latir mientras se consultaban las bicis, no se borra ni se toca.
- **Una bici o un trabajo es una cola, también al guardar.** Un guardado
  nuevo envía antes lo pendiente que escribe lo mismo, en el orden en que se
  hizo; si eso sigue sin respuesta, el nuevo queda en la bandeja sin enviarse
  («detrás de uno anterior») en vez de adelantarse y terminar `stale`. Al
  reanudar lo de una bici o un trabajo, también va antes lo anterior de otra
  bici o trabajo que escribe lo mismo (el guardado de una bici antes de las
  líneas que tocan su ficha).
- **Lo ilegible no se borra.** Una entrada que esta versión no sabe leer (la
  dejó otra versión de la app) se conserva al guardar lo demás, y si se lee su
  bici, el formulario de esa bici queda bloqueado con el motivo. Si no se
  puede leer ni reanudar lo pendiente de una bici, el formulario tampoco deja
  editar: guardar encima de un cambio sin confirmar es lo que la bandeja
  evita. «Confirmar guardado» que falla en el equipo conserva la llave.
- **Sólo un recibo completo retira un comando.** Una respuesta sin
  `operation_id` o sin `replayed` queda como resultado incierto, con su llave,
  y la consulta del recibo decide. Un rechazo que llega con otra cuenta ya
  adentro tampoco lo retira: queda pendiente para su dueño.
- **Un alta no se duplica.** Un alta de bici con resultado incierto no se
  cierra (otra alta crearía otra bici con otro id). Si en el equipo quedó
  pendiente una bici nueva de ese cliente, el alta lo avisa con «Reintentar»,
  y guardar otra pide decidir: «¿Es otra bicicleta?» → «Es la misma» (no se
  crea; la pendiente se guarda sola) o «Es otra, crearla». La bandeja se lee
  al guardar, no al abrir: otra pestaña pudo dejar un alta después, o esa
  lectura falló o no terminó. Si no se puede leer, o guarda un comando de ese
  cliente que esta versión no sabe leer, no se crea (revisión del dueño,
  2026-09-28: la primera versión decidía con la lista leída al abrir y dejaba
  crear si esa lectura había fallado). Y la bandeja lo vuelve a comprobar al
  respaldar el alta, con la misma lectura con que la escribe, contra las
  altas que el mecánico vio al decidir: otra pestaña pudo dejar una mientras
  subían las fotos (revisión de Codex). Esa lectura y esa escritura van de
  a una también entre pestañas: la bandeja toma el mismo coordinador que el
  carrito de la tienda (`CartLockCoordinator`), que en la web es un Web Lock
  del origen (`workshop-command-outbox`, se suelta solo si la pestaña muere)
  y en el Mac, el teléfono y las pruebas una cola del proceso. Antes era una
  cola por instancia, y cada pestaña es otra instancia sobre el mismo
  almacenamiento, sin escritura condicional: dos altas podían leer la bandeja
  vacía y respaldarse las dos (revisión del dueño, 2026-09-28; lo había
  dejado como borde y no lo era). Un navegador sin Web Locks (Safari antes de
  15.4) usa la cola de su pestaña. Queda un borde que no es de la bandeja: un
  alta pendiente que se guardó mientras tanto ya es una bici del cliente, y
  eso es detección de duplicados. Una entrada que no es ni
  JSON no frena ningún alta: bloquear toda alta del equipo sin salida es peor
  que ese caso, que la escritura por entrada completa no produce (Codex
  propuso bloquear; se mantuvo, con esta razón).
- **Intentos.** Cada intento (llave, número, disparador, resultado, código y
  mensaje, duración, plataforma, versión) queda en la bandeja aunque no haya
  red —hasta 300, contando los que se descartan— y se entrega a
  `record_workshop_command_attempts_v1` → `workshop_command_attempts`
  (`20260928051000`), por taller, sin duplicar un reenvío.
- **Hallazgos al probar con datos reales.** El bucket `bike-images` nunca
  existió en producción: guardar una bici con foto nueva falla desde octubre de
  2025 (`20260928050000` lo crea con carpeta por taller). Y un conflicto con
  `40001` no llega al cliente: PostgREST 14 lo reintenta sin fin
  (`docs/development/SUPABASE_WORKFLOW.md`, «Corrección 2026-09-28»);
  `20260928052000` pasa los cinco conflictos de la ficha a `PT409`. Sin esa
  migración la bandeja reenviaría un conflicto como si fuera falta de red, y
  cada reenvío abriría otro bucle en el servidor: se despliega antes que el
  cliente.
- **Revisión de Codex (dos pasadas, 2026-09-28).** Confirmados y corregidos:
  dos pestañas se borraban lo pendiente (una sola clave), un cambio de cuenta
  a mitad podía enviar lo de A con la sesión de B y borrarlo tras un 42501,
  cerrar un formulario liberaba las fotos de otro abierto de la misma bici,
  un alta incierta que se cerraba podía duplicar la bici (lo abrió este mismo
  ítem al permitir cerrar), un rechazo del parche se anunciaba como
  «se reintenta» y la migración `20260928052000` no se podía reaplicar.
  Segunda pasada, también corregidos: la pestaña viva (latido), la foto
  reclamada entre la consulta y el borrado, el rechazo con otra cuenta
  adentro, el guardado que se adelantaba a la cola de su bici y la
  interrupción falsa de un envío de otra pestaña. Y de la revisión del dueño:
  lo ilegible se borraba al guardar otra cosa, el formulario seguía a edición
  tras un error de lectura, un `Map` sin recibo retiraba el comando y un alta
  nueva no exigía decidir. Documentado sin cambiar: los clientes ya
  publicados leen `PT409` como rechazo genérico (no como conflicto), y crear
  el bucket no arregla sus fotos, que suben a `<cliente>/<archivo>`; sin
  ninguno de los dos hay bucle ni escritura de más. Descartado: que
  `20260928052000` quede a medias por función (corre en una transacción y
  cada función acepta sólo «todo viejo» o «todo nuevo»).
- **Evidencia.** `test/unit/workshop_command_outbox_test.dart` (39, abajo) y
  `test/unit/workshop_outbox_web_lock_test.dart` en Chrome (2: la bandeja
  espera el Web Lock que tiene otra pestaña —forzada a la cola del proceso,
  falla— y dos bandejas del mismo origen respaldan una sola alta). En la VM,
  dos instancias con un lock cada una respaldan las dos altas y con el lock
  compartido sólo una. Los 35 de antes: sin red y
  reinicio → escrito una vez; escrito sin respuesta y reinicio →
  reconciliado; rechazo; stale; 504 y sesión vencida como pendientes; espera
  creciente; descartado en vuelo no revive; dos pestañas; otra cuenta; cola
  por bici; intento interrumpido; fotos por dueño; respaldo real en
  SharedPreferences; ilegible conservado; recibo incompleto; rechazo con otra
  cuenta; guardado en cola; pestaña viva; envío de otra pestaña; foto
  reclamada a mitad del borrado. Las cuatro últimas correcciones se probaron
  quitándolas: cada una hace fallar su caso) y `supabase/tests/workshop_command_outbox.sql` (20, más
  `atomic_bike_aggregate_save` 56 y `bike_technical_fact_patch` 61 con
  `PT409`). En la app de debug contra producción, sólo con la bici fixture de
  «Test Taller» y la bandeja sembrada con el estado que deja un guardado sin
  red: reinicio → escrito (1 recibo); misma llave → reconciliado (sin
  reescribir la bici); cliente inexistente → rechazado (42501); bici abierta
  sin red (`ext.vinabike.outbox.armFault`) → aviso de guardado pendiente →
  «Confirmar guardado» → escrito; con el guardado por entrada, otra vez
  pendiente → reinicio → escrito; alta pendiente sembrada para «Test Taller»
  (con un campo que el servidor rechaza antes de escribir, por si se
  enviaba) → «Nueva bicicleta» muestra el aviso con «Reintentar» → sigue sin
  respuesta → Trek Marlin 5 del catálogo + «Guardar rápido» → «¿Es otra
  bicicleta?» → «Es la misma» → nada nuevo en la bandeja ni en producción.
  Y la carrera: formulario abierto sin nada pendiente, alta sembrada después
  (como otra pestaña) → «Guardar rápido» → el diálogo aparece igual.
  `stale` no se probó contra producción: es el
  caso que abre el bucle hasta desplegar `20260928052000`. Después de
  desplegarla: un canario por REST que reciba 409 sin reintentos, y revisar
  que no quede ninguna conexión atrapada de antes (cambiar la función no
  suelta un bucle ya abierto).

## Líneas y ficha en un solo comando (2026-09-28)

`supabase/migrations/20260928080000_save_mechanic_job_lines.sql`. Hasta aquí
`_saveJob` escribía cada línea con su propio `insert`/`update`/`delete` y,
después del estado, mandaba a la ficha lo que confirmó «Configurar». Un corte
a mitad dejaba la mitad de las líneas, o las líneas sin su ficha; nada decía si
otra persona había cambiado las líneas mientras el formulario estaba abierto
(se reescribía la fila completa y se borraban las que el formulario no
conocía, también las recién agregadas por otro); y un reintento tras una
respuesta perdida volvía a insertar las líneas nuevas.

`save_mechanic_job_lines_v1(p_operation_key, p_job_id, p_seen_lines, p_lines,
p_bike_facts, p_header, p_job_bikes)` recibe el juego completo de líneas del
trabajo (y, desde las revisiones del mismo día, la cabecera cambiada y las
bicis del trabajo, abajo) y, en una transacción:

1. **Versión.** Compara lo que el formulario vio (`p_seen_lines`: id y
   `updated_at` de cada línea que cargó o recibió del último guardado) con lo
   que hay, con las líneas tomadas. Una línea agregada, cambiada o borrada por
   otro rechaza todo con `PT409` (`hint = job_lines_changed`, `detail` con
   cada línea y `added`/`changed`/`removed`). `updated_at` es `now()`, la
   hora de la transacción: cada guardado ajeno la cambia. La app la guarda y
   la devuelve **en texto**, tal como llegó: un `DateTime` de Dart en web
   pierde los microsegundos y todo guardado habría chocado consigo mismo.
2. **Líneas.** Actualiza sólo las que cambiaron, inserta las nuevas y borra
   las que el formulario quitó, en ese orden (el del cliente: una línea que
   reemplaza a otra instala antes de que la otra se vaya). El total lo calcula
   la base; el taller, el trabajo y las fechas los pone ella. Una línea que el
   formulario no cargó no se reescribe por id, ni se cuelga de la bici de otro
   trabajo. Los disparadores corren igual, incluido el de lo instalado
   (`20260928070000`).
3. **Ficha.** Lo que confirmó «Configurar», bici por bici, con
   `patch_bike_technical_facts_v1` y la llave `<llave>:ficha:<bici>`. Si la
   ficha cambió (`PT409`) o rechaza el dato (clases 22, 23, 42, P0), las
   líneas tampoco quedan, y el error lleva `hint = bike_facts:<bici>`. Un
   error pasajero dentro del parche (un lock, un deadlock) sale sin esa
   pista: no es un rechazo de la ficha.
4. **Recibo** (`mechanic_job_line_saves`, por taller y llave). La misma llave
   con el mismo contenido devuelve el recibo (`replayed = true`) sin escribir;
   con otro contenido, `23000`. El recibo trae el id de cada línea nueva por su
   `client_key` y la versión de todas.

Con `p_lines = null` (trabajo con pago, líneas protegidas) sólo lleva la
ficha. Locks: factura → líneas por id → trabajo `for update` → bici → ficha →
llave, y con el trabajo tomado revisa si apareció una línea nueva. Las líneas
van antes que el trabajo porque así las toma cualquier escritura de una
línea (el borrado desde la tabla de trabajos, la pestaña de tareas): su
disparador de costos actualiza el trabajo después. La primera versión tomaba
el trabajo primero y, con dos sesiones en la base local (una con la línea
tomada que pide el trabajo, otra guardando), Postgres cortó una con
`deadlock detected`; con el orden nuevo la segunda espera y termina (revisión
de Codex, 2026-09-28). El vínculo con la factura se revalida con el trabajo
tomado (`PT409`, `hint = retry`). Y `patch_bike_technical_facts_v1` toma
ahora el trabajo antes que la bici con cualquier fuente (antes sólo con
`job_completion`): este comando lo llama con el trabajo tomado, y una llamada
suelta con `service_wizard` que tomara la bici primero cerraba otro ciclo.

**En la app.** `_saveJob` junta las líneas de cada pestaña, las de General,
las sueltas y las de mano de obra (`stagePartItem`, `labor-<n>`) y las manda
una vez, con la cabecera cambiada y las bicis del trabajo, antes de la
factura y el estado (`_saveLinesWithBikeFacts` →
`BikeshopService.saveJobLines`). La versión de
cada línea sale de la carga (`_seenLineVersions`) y vuelve con el recibo, que
además da el id de cada línea nueva (`_adoptPersistedLineId`, también para las
sueltas). Cada guardado lleva su llave; el reintento del mismo lo hace la
bandeja con el comando respaldado (abajo, «Durabilidad»). Si la ficha de una bici no toma el dato, esa promoción sale del
formulario, la ficha se vuelve a leer y **el trabajo no se guarda** hasta que
el mecánico vuelva a «Configurar» el servicio de esa bici sobre la ficha
vigente (o quite sus servicios configurados): guardar las líneas sin el dato
dejaba la línea configurada y la ficha diciendo otra cosa (revisión de Codex,
2026-09-28). Aplicar «Configurar» con la ficha cargada libera la espera
aunque no cambie nada: otro pudo haber confirmado ya lo mismo, y entonces no
hay promoción. La excepción es una clave que el comando no acepta
(`bikeTechnicalFactsDiff` lanza): es un desfase entre la app y el servidor,
reconfigurar daría lo mismo y bloquear dejaría el trabajo sin poder
guardarse, así que se avisa y el guardado sigue (Codex pidió bloquear
también ahí; queda así a propósito). Si otro cambió las líneas, pide recargar
(`JobLinesChangedException`). La mano de obra ya guardada en esta sesión del
formulario se actualiza por su id; antes se borraba y se creaba de nuevo en
cada guardado, y con ella sus tareas.

Salieron el parche suelto después del guardado (`patchBikeTechnicalFacts`,
`writePendingBikeFactPromotions`), la reanudación de promociones al abrir el
trabajo y la retención en la bandeja.

**Durabilidad (corrección del 2026-09-28, revisión del diff final).** La
primera versión enviaba el comando directo y guardaba la llave y la huella del
contenido sólo en el estado del formulario: sin red, o con la app cerrada antes
de la respuesta, al reabrir no quedaba el comando ni la llave, se perdían las
líneas editadas y lo de «Configurar», y el recibo del servidor sólo servía
mientras el formulario siguiera abierto. Ahora:

- `BikeshopService.saveJobLines` pasa por `WorkshopCommandOutbox.submit` con
  el tipo `job_line_save`: el comando completo (lo que vio, las líneas, lo de
  «Configurar») y su llave quedan en el equipo, por taller y cuenta, **antes**
  de enviarse; sin respaldo no se envía. La consulta del recibo sin escribir es
  `get_mechanic_job_line_save_v1(p_operation_key)` (en `20260928080000`): sólo
  ve los recibos del taller de quien pregunta.
- **Respuesta perdida.** La bandeja pregunta por la llave: si el servidor
  escribió, el resultado es `reconciled` con el mismo recibo, sin escribir otra
  vez; si no, sigue pendiente con su llave.
- **Sin respuesta** (`JobLineSavePendingException`): el formulario se detiene
  ahí (el estado no se aplica; la factura va en el comando) y recuerda la
  llave con lo que necesita para adoptar el recibo (`_PendingLineSave`: lo de
  «Configurar» enviado). El
  guardado siguiente lo resuelve **antes de escribir nada**
  (`_settlePendingLineSave` → `settleJobLineSave`): lo reenvía tal como se
  respaldó, o, si la reanudación ya lo resolvió, lee su recibo. Si llegó,
  adopta ids y versiones y sigue; si sigue sin respuesta, no escribe encima.
  Esto cierra también el caso «respuesta perdida y después un cambio»: la
  llave anterior se resuelve antes de mandar la nueva.
- **La app se cerró.** La reanudación (al abrir sesión, al volver al frente,
  cada 5 minutos) lo envía y avisa «Trabajo PG-…: se guardaron las líneas que
  habían quedado pendientes» (o que no se guardaron porque el trabajo o la
  ficha cambió). Abrir el trabajo lo reenvía **antes de leer las líneas**
  (`_resumePendingLineSaves`): si llega, lo cargado ya lo tiene. Si sigue sin
  respuesta, el formulario lo dice y queda como pendiente de un formulario
  anterior: el próximo guardado lo resuelve primero y, si llegó, recarga el
  trabajo y pide revisar, porque las líneas a la vista no lo tenían.
- **Tareas de las líneas nuevas (dos correcciones del 2026-09-28).** El
  formulario las creaba después de la respuesta
  (`generateAutoTasksFromDescription`, un renglón por tarea, con su viñeta),
  y un comando confirmado por la reanudación o por la consulta del recibo
  quedaba sin ellas. La primera corrección las pasó al comando
  (`auto_task_description`), pero ya existía un dueño que nadie había
  mirado: el disparador `trg_auto_parse_item_description` (AFTER INSERT en
  `mechanic_job_items`, activo en producción) crea las tareas de toda línea
  con producto o servicio del catálogo, desde su descripción, en la misma
  transacción que la línea. La app y el disparador las creaban **dos
  veces** («- Cadena» junto a «Cadena»): en producción, 32 nombres repetidos
  en 8 líneas, con la misma hora (revisión de Codex). Ahora el disparador es
  el único dueño: el comando no inserta tareas ni acepta la descripción, y
  salieron la copia del formulario, la de la pestaña Tareas y
  `generateAutoTasksFromDescription`. Como nacen con la línea, un corte no
  deja ninguna y el reintento, la respuesta perdida, la reanudación tras un
  reinicio y la consulta del recibo no las repiten; el recibo cuenta las
  que nacieron (`tasks_created`). La regla es la del disparador: sólo los
  renglones con viñeta (`- • * → ✓ ☐ ☑`) o numerados `1.`, sin la marca; un
  renglón sin marca, o numerado `1)`, no es tarea. ~~Qué renglón es tarea es
  una decisión de producto abierta~~ — decidida el 2026-09-29 (2f): ningún
  renglón; la descripción es instrucción y el disparador salió.
- **La cabecera en el mismo comando (2026-09-28).** El formulario
  reescribía la fila completa de `mechanic_jobs` con lo que había cargado
  (`updateJob`), antes de las líneas y en una escritura aparte: pisaba lo que
  otra persona hubiera cambiado entretanto (la prioridad desde la tabla, el
  técnico asignado) y un corte dejaba la cabecera sin sus líneas. Ahora
  `p_header` lleva sólo los campos que cambió, cada uno con el valor que vio
  tal como lo mandó el servidor (`MechanicJob.persistedHeader`, de la misma
  lectura que llena el formulario, o la cabecera del último recibo), y el
  comando los escribe en su transacción, antes de las líneas; el descuento,
  al final, con el subtotal ya nuevo (antes era otra escritura,
  `updateJobDiscount`). Si otro cambió el mismo campo, nada se guarda
  (`PT409`, `job_header_changed`, «Otra persona cambió el diagnóstico…»);
  si cambió otro campo, queda lo suyo. Los campos son los que edita el
  formulario (`mechanicJobFormHeaderColumns`): costos, factura, estado y
  tiempos del ciclo tienen su propio dueño y el comando los rechaza. Con
  pago, el parche se arma sólo con lo no comercial
  (`mechanicJobPaymentProtectedUpdatePayload`). Una excepción: una garantía
  ya guardada que todavía se registra valida contra la cabecera guardada
  (cliente, bici, componente), así que lo que cambió de ella va antes, en su
  propio comando con recibo. Sin la cabecera vista completa, el guardado se
  detiene: un campo sin valor visto se perdería en silencio.
  Correcciones de la revisión de Codex del mismo día: **(a)** con la factura
  pagada, el comando rechaza (`55000`) los campos que el formulario deja
  fuera en ese caso (cliente, modalidad, garantía, aprobación, cotización,
  descuento), con el mismo predicado de pago que la guardia de
  `mechanic_jobs`; esa guardia cubre cliente, modalidad y descuento pero no
  la garantía ni la aprobación, así que el comando las habría aceptado.
  **(b)** Tras el descuento corre `recalculate_mechanic_job_costs`: el
  recálculo sólo corre cuando cambia una línea, y con el descuento al final
  el total quedaba el de antes (antes el descuento viajaba en la fila
  completa, antes de las líneas). **(c)** En un trabajo con bicis, el relato
  y las marcas de la cabecera repiten los de la primera bici; el formulario
  muestra los de la bici. Un campo cuenta como editado si difiere de lo que
  se **mostró** (`jobHeaderPatch(shown:)`, `_headerMirror` al cargar y tras
  cada recibo), no de la cabecera, y el valor esperado sigue siendo el del
  servidor. Con la bici vacía y la cabecera escrita (20 trabajos así en
  producción), un guardado sin tocar el diagnóstico lo borraba; con otro que
  lo cambiara, chocaba en falso.
- **Las bicis del trabajo en el mismo comando (revisión de Codex del
  2026-09-28).** El formulario escribía cada `mechanic_job_bikes`
  (diagnóstico, lo pedido, notas, hoja de diagnóstico, marcas) antes del
  comando, y quitaba las que salían después: un guardado rechazado (líneas
  o cabecera cambiadas por otro) dejaba escrito el diagnóstico de la bici
  sin lo demás. Ahora van en `p_job_bikes`, sólo las que cambian: la nueva
  con lo suyo; de la que estaba, cada campo cambiado con lo que se vio al
  cargar (`expected`, de `MechanicJobBike.persisted` o de la fila que trae
  el recibo), y si otro lo cambió, `PT409 job_bikes_changed` con la bici y
  el campo, como la cabecera; y la que el formulario mostraba y se quitó,
  con `remove` y lo que se vio de ella (si otro la cambió, no se borra),
  que sale al final con sus líneas en cascada. Una bici que no viene no se
  toca, y una que otra persona agregó mientras tanto no se escribe con la
  fila releída al guardar: si el formulario agrega esa misma bici, el
  guardado se detiene y pide recargar (salvo la que acaba de crear el
  registro de la garantía del mismo guardado). La primera versión mandaba «todas las que quedan» y
  borraba las que faltaban: una bici que otra persona agregó mientras el
  formulario estaba abierto se borraba, y lo distinto que mandaba el
  formulario pisaba el diagnóstico que otro había escrito (segunda revisión
  de Codex). No sirve `updated_at` como versión de la bici: el disparador
  de costos lo cambia con cada línea. Con la factura pagada no se agregan
  ni quitan bicis, y su orden y sus marcas (garantía, aprobación) no
  cambian (`55000`): la guardia de pago de la bici compara el ancla y los
  costos, no esas marcas. La línea de una bici nueva la nombra por su llave
  (`job_bike_key`, la bici: está una vez por trabajo) y el recibo dice qué
  id tomó cada una y lo que quedó. Una bici enviada por id que otro quitó,
  o una nueva que otro agregó entretanto, es `PT409`; una línea que nombra
  una bici que sale se rechaza (la cascada la borraría). Locks: factura →
  líneas → trabajo → bicis del trabajo: una línea escrita por su cuenta
  toma el trabajo en su guardia de pago y su bici después, en el disparador
  de costos (línea → trabajo → bici); las dos primeras versiones tomaban la
  bici antes que el trabajo y podían cruzarse con eso (razonado por Codex
  desde el orden de los disparadores, no reproducido con dos sesiones). El
  mismo disparador (`recalculate_job_bike_costs`) sólo recalculaba la bici
  nueva de una línea que cambia de bici; ahora también la anterior.
- **Cantidades y mano de obra (revisión de Codex).** Vaciar el campo de
  cantidad ya no guarda 1: el texto queda como borrador
  (`JobPartItem.quantityDraft`) y el guardado se detiene antes de escribir
  («Escribe la cantidad de …»). La mano de obra se guarda siempre como
  `service`: `adhoc` era repuesto para los costos del trabajo (sólo
  `service` es mano de obra) y mano de obra para la factura (sólo `product`
  es repuesto).
- **La factura en el mismo comando (2026-09-28).** El botón Guardar la
  creaba o sincronizaba después, con llamadas aparte que no estaban en la
  bandeja: un comando confirmado tras cerrar la app o perder la respuesta
  dejaba el trabajo nuevo sin factura, o la existente con las líneas y el
  descuento de antes. No había otro mecanismo: el disparador que la
  sincronizaba con las líneas (`sync_job_items_to_invoice_statement`) está
  apagado desde marzo, también en producción. Ahora el comando la deja al
  día (`p_invoice`), al final y en la misma transacción que el recibo, con
  la decisión que tenía el formulario: con factura vinculada (no
  cotización), `sync_job_to_invoice` (con pagos es un no-op: no toca la
  factura ni el trabajo); sin factura, una venta o un servicio facturable
  (`service`/`item_service`) la crea con
  `create_billable_invoice_from_mechanic_job` (con una ya vinculada devuelve
  ésa, así que no hay dos). Un corte antes del recibo no deja ni factura ni
  líneas; el reenvío tras un reinicio y la consulta del recibo traen la
  misma factura; la repetición no crea otra. La decisión vive en
  `mechanic_job_invoice_step_internal`, la misma para el comando, su
  repetición y la continuación (abajo). El formulario no la pide cuando una
  decisión de garantía del mismo guardado es la dueña de su documento, y la
  llama por su cuenta sólo si no hubo comando (nada que guardar).
- **Si la factura falla (segunda revisión del 2026-09-28).** Antes el
  guardado quedaba con `invoice.action = failed`, la repetición de la llave
  devolvía ese mismo fallo y, sin otro Guardar, un reinicio dejaba la
  factura pendiente para siempre. Ahora:
  - un error pasajero (lock, deadlock, serialización, conexión, recursos)
    deshace el guardado entero y sale como `55P03` (`hint = invoice_retry`):
    la bandeja lo reenvía completo, líneas y factura juntas. Nunca como
    `40001`;
  - un error del dato o de una regla (el ingreso sin clasificar) deja el
    guardado y el recibo en `failed`, y la bandeja, en la misma escritura
    que retira el guardado, deja su continuación (`job_invoice_continuation`
    → `continue_mechanic_job_invoice_v1`, con la llave del guardado). Se
    reintenta al abrir la sesión, al volver al frente, cada tanto con espera
    creciente (hasta una hora) y al abrir el trabajo, sin otro Guardar y
    también después de cerrar la app. Una por trabajo; no traba la cola del
    trabajo, y un guardado con la factura resuelta la retira. Mientras sigue
    en `failed`, sólo quien abre el trabajo lo ve («su factura sigue
    pendiente (motivo)»); cuando se hace, se avisa «quedó al día»;
  - la repetición de la llave también la reintenta, y las dos anotan el
    resultado en el recibo: la consulta del recibo dice la factura hecha.
    Repetirlas no hace otra (crear devuelve la vinculada).
- **Una factura confirmada no se cambia desde el trabajo (revisiones del
  2026-09-28).** `sync_job_to_invoice` marca `app.syncing_job_to_invoice`, y
  con esa marca `handle_sales_invoice_change` sale antes de recalcular
  inventario y asiento: en una factura ya confirmada y sin pagos cambiaba el
  total y dejaba el asiento con el anterior. La primera corrección dejaba la
  factura como estaba (`posted`) pero ya había escrito las líneas: trabajo y
  factura quedaban distintos. Ahora el comando rechaza **antes de escribir**
  (`55000`, `hint = invoice_posted`, `detail` con lo que cambiaría) las
  líneas nuevas, cambiadas o quitadas, el descuento y lo protegido de la
  cabecera y de cada bici, con la misma comparación que la escritura; el
  diagnóstico sigue (`posted`, la factura intacta). Lo mismo con una nota de
  crédito contabilizada, cuya guardia no deja cambiar las líneas de la
  factura (puede existir sobre una emitida, que el inventario aún no trata
  como confirmada). El formulario bloquea lo comercial igual que con pagos
  («Factura FV-… confirmada»: se corrige desde la factura) y lo relee justo
  antes de guardar. Lo que cambia lo que se cobra va por la factura: su
  edición rehace stock y asiento y lo proyecta al trabajo
  (`sync_invoice_items_to_job`), que sigue cobrando lo mismo que ella
  (probado). No bloquea el trabajo normal: la factura de un trabajo nace en
  borrador y se confirma al final (120 días de producción: 2 trabajos
  terminados con factura confirmada sin pago, 136 pagadas). El desfase que
  dejó el camino anterior (el formulario la sincronizaba igual) no se
  midió.
- **Una sola regla, también fuera del comando (quinta revisión de Codex,
  2026-09-28).** La guardia de la factura confirmada vivía sólo en el
  comando: la pestaña Tareas inserta líneas por su cuenta (`createJobItem`) y
  un Guardar sin cambios llama a `sync_job_to_invoice`, que reescribía la
  factura confirmada con la marca que salta stock y asiento.
  `mechanic_job_invoice_lock_internal` dice ahora, en un solo lugar, qué
  protege la factura de un trabajo (`paid`, `posted` por confirmada o con
  nota de crédito, o nada), y la usan el comando, su factura, las dos
  guardias de escritura directa (`guard_paid_workshop_child_mutation`,
  `guard_paid_workshop_job_commercial_update`, `55000` con
  `hint = invoice_posted`) y `sync_job_to_invoice`, que con factura
  confirmada es un no-op como con pagos. La proyección desde la factura
  (`app.syncing_invoice_to_job`) sigue pasando. Dos pruebas de
  `mechanic_job_service_warranty_ledger` sembraban una desalineación con una
  escritura directa sobre la factura confirmada; ahora la siembran como
  dato heredado (con la marca) para seguir probando la red del pago. Esa
  suite queda con sus 3 fallas previas (114–116, iguales con las funciones
  anteriores).
- **La bandeja mira la cuenta y el taller (quinta revisión).** Con la misma
  cuenta en otro taller, lo pendiente del primero ni se envía ni se da por
  rechazado (el servidor lo buscaría en el otro taller y diría que no
  existe): `isCurrent` compara también `TenantService().currentTenantId`.
- **Una factura que falla por el dato no se reintenta cada hora sin fin
  (quinta revisión).** Tras 3 intentos con `invoice_failed:<código>`, la
  reanudación periódica y la vuelta al frente la dejan quieta; sigue en la
  bandeja y se reintenta al abrir el trabajo o al iniciar sesión.
- **Un recibo que pidió factura y no la trae no sale de la bandeja.** La
  bandeja exige `invoice.action` válido (`created`, `synced`, `protected`,
  `posted`, `none`, `failed`) en la respuesta de un guardado con
  `p_invoice` y de una continuación; una versión del servidor que no la
  devuelve deja el comando pendiente en vez de darlo por hecho.
- **Qué no entra en esa transacción.** Las fotos se suben antes (el
  almacenamiento no es transaccional; sus URL sí van en la cabecera); la
  decisión de garantía y el estado van después, como comandos propios; si
  el guardado decide la garantía, los dos se respaldan con él (punto 2b). Un
  trabajo nuevo se crea antes (`createJob`), y su cabecera vista es la fila
  que devolvió el alta.
- **La bandeja y lo ilegible.** Un comando que esta versión no sabe leer
  (otra versión de la app) deja anotadas sus colas (`bike:`, `job:`) y lo
  que comparte cola con él espera: antes sólo el formulario de la bici lo
  miraba, y el trabajo podía mandar otro guardado con el anterior sin
  resolver. La cola (lo ilegible y lo anterior de la misma bici o trabajo)
  se exige en la puerta común de envío (`_runOnce`), no sólo en `submit` y
  `resume`: resolver un pendiente por su llave al guardar otra vez la
  saltaba (segunda revisión de Codex). Su orden es la hora en que se
  respaldó y, a igual hora, la llave, el mismo en cada puerta: con sólo la
  hora, dos comandos del mismo milisegundo no esperaban uno al otro
  (tercera revisión).

- **Evidencia.** `supabase/tests/save_mechanic_job_lines.sql` (55): un corte
  forzado al insertar el recibo —su mensaje muestra la línea ya hidráulica,
  la nueva insertada, la quitada borrada y la ficha escrita— no deja nada, ni
  recibo de la ficha; el reintento con la misma llave escribe una vez
  (1 nueva, 1 cambiada, 1 borrada; la igual conserva su versión); el
  siguiente devuelve el mismo recibo sin duplicar; la llave con otro
  contenido se rechaza; un conflicto de la ficha deja las líneas como
  estaban; nombra la línea cambiada y la agregada por otro, y la borrada, sin
  pisar ni borrar lo ajeno; un error pasajero sin la pista de la ficha y un
  dato inválido con ella; sólo ficha; otro taller; forma del pedido. Dos
  sesiones reales en la base local para el orden de locks (arriba).
  Contrato con el cliente: el pedido que arma `jobLineSaveParams` pasado por
  la función local (cantidades `1.0`, nulos): la línea igual no se reescribe,
  la nueva vuelve con su llave y el reintento devuelve lo mismo.
  `test/unit/job_line_save_test.dart` y las guardias de
  `bike_aggregate_persistence_architecture_test.dart` (el comando sale sólo
  por la bandeja; la resolución del pendiente va antes de subir fotos, de la
  cabecera y del alta; al abrir, la reanudación va antes de leer las líneas).
  Tareas y horas: el mismo pgTAP —una línea del catálogo cuya descripción
  trae una frase y dos pasos con viñeta: el corte muestra las dos tareas ya
  escritas y no deja ninguna; el guardado las deja una vez, sin la viñeta
  (con la copia de la app eran cuatro); el reintento y la consulta del
  recibo no las repiten; la descripción no llega del formulario; guardar,
  reabrir y guardar 1,5 h no reescribe nada y cuenta como mano de obra
  (repuestos 21 000, mano de obra 45 000)— y
  `test/unit/job_form_lines_test.dart` (5), que recorre el
  mismo código que el formulario (`jobLineFromLabor` → fila guardada →
  `JobPartItem.fromPersisted` → `jobLineFromPart` →
  `buildJobLineSaveParams`): mismas horas, id, total y columnas; falla si la
  carga vuelve a truncar (probado reintroduciendo el `toInt()`).
  Cabecera: el mismo pgTAP (66) —cambia en la misma transacción que las
  líneas; una fecha vista escrita de otra forma no choca; el recibo trae la
  cabecera que quedó y nada más; un cambio ajeno en otro campo no choca ni
  se pisa; el mismo campo cambiado por otro rechaza todo y dice cuál, sin la
  línea nueva; el descuento se aplica al final; la factura no se toca desde
  aquí— y `job_line_save_test.dart` (lo que sólo cambia de forma no viaja,
  lo que cambió viaja con el valor que mandó el servidor, un campo no leído
  no se toca, el error dice el campo en palabras del taller).
  Tercera revisión de Codex: el pgTAP llega a 96 —quitar una bici que otro
  cambió es conflicto y la deja; una bici no sale sin lo que se vio—, con
  su mutante; la bandeja: dos guardados del mismo milisegundo hacen cola en
  todas las puertas (falla sin el desempate). Dart en el barrido: 464.
  Segunda revisión de Codex: el pgTAP llegó a 93 —una bici que otro agregó
  sin líneas queda; el diagnóstico que otro escribió rechaza el guardado y
  queda; de una bici que estaba nada cambia sin lo visto; con la factura
  pagada la aprobación de la bici no cambia y su diagnóstico sí; mover la
  cámara de una bici a otra deja los costos de las dos—, y cada caso falló
  con su defecto reintroducido (borrado implícito, sin lo visto, sin la
  protección de pago, el disparador viejo). La bandeja: resolver por llave
  un guardado que espera detrás de otro, o de uno ilegible, no lo envía
  (falla sin la puerta). Dart en el barrido del taller: 463.
  Primera revisión de Codex: el pgTAP llegó a 83 —con la factura pagada la garantía
  no cambia y el diagnóstico sí; el total descuenta el descuento; un
  conflicto de cabecera no deja el diagnóstico de la bici; bici nueva con
  su línea por la llave, su id en el recibo y en la consulta; quitar una
  bici con su línea todavía en ella se rechaza, y sin ella la borra con la
  línea; una bici que otro quitó es conflicto; sin líneas no se agregan
  bicis—. Los casos de pago, recálculo y mano de obra se comprobaron
  fallando con el defecto reintroducido (5 fallas). Dart: el parche mide
  contra lo mostrado, la cantidad vacía queda como borrador, las bicis
  viajan con sus columnas, la línea de una bici nueva va por llave, el
  recibo trae las bicis, `job_bikes_changed`, y una entrada ilegible de un
  trabajo detiene el siguiente (104 en total con las guardias).
  Durabilidad: el mismo pgTAP con la consulta del recibo —tras el corte
  no hay recibo y toca reenviar; tras escribir devuelve el mismo recibo que el
  reintento, sin escribir; otro taller con la misma llave no ve nada— y
  `test/unit/workshop_command_outbox_test.dart`, grupo «líneas del trabajo y
  ficha (ítem 4)» (8): el comando completo y su llave están en el disco antes
  de salir; sin red y otra sesión de la app los guarda una vez; respuesta
  perdida y otra sesión lo reconcilia sin reescribir; otra cuenta u otro
  taller en el mismo equipo no lo ven ni lo envían; un trabajo es una cola;
  lo de «Configurar» espera al guardado sin respuesta de su bici; `55P03` no
  es un rechazo. `supabase/tests/workshop_command_outbox.sql` (21) anota un
  intento `job_line_save`.
- **Orden de despliegue.** Después de `20260928070000` y **antes que el
  cliente**: la app nueva guarda las líneas de todo trabajo por este comando;
  sin él, ningún trabajo se guarda. Por lo mismo no se probó el guardado en la
  app de debug, que corre contra producción; sí que abrir un trabajo, con la
  reanudación antes de leer, carga igual. `20260928051000` también va antes
  que el cliente: su `check` acepta `job_line_save` en los intentos.

**Lo que sigue abierto de esto.**

- El resto del guardado sigue siendo escrituras sueltas: la decisión de
  garantía y el estado después. Un corte después del comando deja cabecera,
  bicis, líneas, ficha y factura sin el estado nuevo. ~~La cabecera antes
  del comando~~, ~~el descuento después~~, ~~las bicis del trabajo antes y
  quitarlas después~~ y ~~la factura después~~ — dentro del comando desde
  el 2026-09-28.
- ~~Las bicis del trabajo se escriben sin versión~~ — desde la segunda
  revisión, cada campo con lo que se vio, como la cabecera.
- ~~La factura después de un reinicio~~ — dentro del comando desde el
  2026-09-28 (arriba). ~~Una factura que falló espera al guardado
  siguiente~~, ~~la factura confirmada queda distinta del trabajo~~ y ~~la
  nota de crédito no cuenta~~ — cerrados el mismo día (arriba). Queda:
  - la continuación vive en la bandeja del equipo que guardó. Otro equipo
    no la ve: su recibo sigue en `failed` en el servidor y la factura se
    hace con el guardado siguiente de ese trabajo desde cualquier equipo.
    Un error permanente se reintenta cada hora mientras dure (cada intento
    queda en `workshop_command_attempts`), hasta que alguien resuelve la
    causa;
  - ~~una garantía cuya decisión se toma en el mismo guardado sigue con su
    documento fuera del comando~~ — desde el 2026-09-29 la decisión se
    respalda con el guardado, detrás de él y con su dependencia (punto 2b);
  - ~~un trabajo nuevo se crea antes del comando: un cierre entre el alta y
    el respaldo deja el trabajo sin líneas ni factura~~ — desde el
    2026-09-29 el alta es un comando de la bandeja, respaldado con sus
    líneas antes del primer envío (punto 2c);
  - una factura anulada (`cancelled`, `anulada`) se sigue sincronizando
    desde el trabajo, como antes; no se revisó qué debe pasar con ella.
  Evidencia: `save_mechanic_job_lines.sql` 145 —corte forzado al insertar
  el recibo, sin factura ni líneas; reenvío tras el reinicio y consulta del
  recibo con la misma factura; repetición sin otra; edición con descuento
  sincronizada; pagada sin cambio; confirmada: línea nueva, precio, línea
  quitada y descuento rechazados sin escribir nada (ni recibo), diagnóstico
  sí con la factura intacta, trabajo y factura cobran lo mismo, y la
  corrección desde la factura llega al trabajo; con nota de crédito, igual;
  sin clasificar: `failed`, la repetición y la continuación siguen en
  `failed` sin repetir la línea; clasificado el ingreso, una factura tomada
  sale `55P03` y el recibo sigue esperando; después, sin otro Guardar, la
  continuación la crea y el recibo la nombra; repetirla o repetir el
  guardado devuelve la misma y no hace otra; otro taller no la continúa; la
  repetición del guardado también la crea; un `55P03` de la factura deshace
  el guardado entero y el reenvío deja línea y factura una vez—. Siete
  mutantes (sin la guardia de confirmada, sin líneas quitadas, la repetición
  que no reintenta, lo pasajero como fallo, la continuación sin recibo, sin
  la nota en el comando y en la factura), cada uno falla en su caso.
  `workshop_command_outbox_test.dart` 55 (la continuación queda en el disco
  en la misma escritura; tras un reinicio sigue pendiente sin reenviar las
  líneas y después se hace; no traba la cola; un recibo sin factura no la
  retira; sin `_continueInvoice` fallan 3), la política del formulario, las
  guardias de arquitectura; barrido Dart del taller 528; read-back 9
  (`080000`) y 4 (`051000`); `workshop_command_outbox.sql` 22.
- ~~Qué renglón de una descripción es tarea~~ — decidido el 2026-09-29 por
  Codex y Claude con la delegación del dueño (2f): ninguno. Las repetidas de
  producción (34 grupos al 2026-09-29) quedan como heredadas: la app ya no
  las muestra ni las cuenta.
- La cabecera de 22 trabajos con bici dice otro diagnóstico que su primera
  bici (20 con la bici vacía). Ya no se borra al guardar, y queda así hasta
  que alguien edite ese campo en el formulario.
- La guardia de pago de `mechanic_jobs` no cubre la garantía, la aprobación
  ni la cotización: el comando las protege, pero una escritura directa por
  PostgREST de un miembro del taller todavía puede cambiarlas en un trabajo
  pagado. Anterior a este bloque.
- ~~El alta de un trabajo (`createJob`) no tiene llave: una respuesta
  perdida seguida de «Guardar» puede crear otro.~~ Corregido el 2026-09-28:
  el formulario elige el id del trabajo nuevo una vez (`_newJobId`) y el
  alta lo manda; si ese id ya existe en el taller (`23505` de la llave
  primaria), el alta anterior llegó y se devuelve ese trabajo
  (`createJobOnce`, `_alreadyCreatedJob`, por id y taller). Si lo que pide
  la cabecera cambió desde el primer intento, el trabajo que existe no lo
  tiene: el guardado se detiene y abre el trabajo creado para rehacer el
  cambio (tercera revisión de Codex). Probado en la base local como
  empleado autenticado: el reintento da `23505` y queda un trabajo.
  ~~Sigue abierto: con la app cerrada entre el alta y su respuesta, el
  trabajo queda creado sin líneas, y la recuperación por `23505` anota otra
  vez «Trabajo creado»~~ — cerrado el 2026-09-29: `createJobOnce` y
  `_alreadyCreatedJob` ya no existen; el alta es `create_mechanic_job_v1`
  por la bandeja, con recibo, y «Trabajo creado» lo anota el servidor en la
  misma transacción (punto 2c).
- ~~Respuesta perdida y después un cambio antes de reintentar~~ — desde la
  durabilidad, el guardado siguiente resuelve la llave anterior antes de
  mandar la nueva.
- Un pendiente de un formulario anterior que llega mientras el trabajo está
  abierto: el próximo guardado recarga el trabajo, y lo que se cambió después
  de abrirlo hay que volver a hacerlo (el formulario lo avisa al abrir).
- Las conversiones de cotización y la clasificación del ingreso toman el
  trabajo antes que las líneas: si coinciden con un guardado del formulario
  del mismo trabajo, Postgres corta una de las dos, que vuelve con error (no
  se pierde en silencio). Serializarlas con este comando pide tocar esas
  funciones.
- ~~Una cantidad con decimales se trunca al recargar~~ — corregido el
  2026-09-28: la línea editable vive en `job_form_lines.dart`
  (`JobPartItem`, cantidad `double`), carga sin `toInt()` y el campo acepta
  coma o punto con dos decimales (lo que guarda `numeric(10,2)`). En
  producción había una línea así (PG-00074, 0,5 de un juego de herraduras;
  el formulario la mostraba como 0); ahora carga «0,5» con sus $10.000. La
  mano de obra se guarda como `service`, con o sin producto de servicio
  (arriba); antes quedaba como `product` y el guardado siguiente la pasaba a
  servicio. Las guardadas antes como `product` se corrigen al guardarlas de
  nuevo (hoy no hay ninguna en producción).
- El orden de las líneas no se guarda (tampoco antes). La mano de obra de un
  trabajo ya guardado se carga como línea de General, como antes.

## La memoria de la bici no se guarda (2026-12-22)

Qué tiene puesto una bici y qué quedó sin resolver lo contesta `bike_memory_v1` al abrirla, con las
hojas y las líneas de sus trabajos. Guardar, borrar o restaurar un trabajo no escribe nada de eso.
La regla completa está en `BIKE_WORKSHOP_MASTER_SCHEMA.md` §9.

Hasta ese día la app armaba un plan al guardar (`planBikeMemoryForJob`) y `apply_job_bike_memory_v1`
lo aplicaba en cuatro tablas. Dependía de por dónde se guardara y en qué orden: un trabajo corregido
tarde sacaba una pieza instalada después, y restaurar uno no la rearmaba.

Lo que sigue guardándose al terminar un trabajo es la **ficha técnica**
(`sync_job_installed_bike_facts_v1`), y `BikeshopService.syncInstalledBikeFacts` lo pide sólo para un
trabajo FINALIZADO o ENTREGADO.

**Para versiones anteriores a la 1.4.0** siguen en pie `apply_job_bike_memory_v1`, sus cuatro tablas,
el disparador `zz_mechanic_job_declined_items_bike_memory` y la limpieza que hace
`set_mechanic_job_archived_internal` al borrar un trabajo. Se retiran juntos (R-173).

**Las bicis del trabajo, sin fila.** Una bici puede estar sólo en `mechanic_jobs.bike_id` (53
trabajos, casi todos anteriores a mayo de 2026). La memoria y las visitas los cuentan igual: filas
de `mechanic_job_bikes` o, sin filas, la cabecera (`bikeIdsOfJob`). R-44 de
`docs/development/AGENT_ROOT_FIX_PLAN.md`.
