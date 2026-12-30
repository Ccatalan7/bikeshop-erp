# Los trabajos del taller

Qué hace la pantalla de Trabajos, qué guarda cada tabla del trabajo, sus modos y su bandeja.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

## Visit Workspace Layer

### La guía de ingreso

«Guía de ingreso», al lado de «Nuevo trabajo» y al final de «Filtros» en el
teléfono, abre en el navegador «Del mesón al celular»: cómo se recibe una bici,
paso a paso y con las pantallas de verdad (dueño, 2026-12-23). El enlace vive en
`company_settings.guide_bike_intake`: sin él no hay botón. Quien cambie «Recibir»,
la cámara guiada o el Diagnóstico rápido actualiza la guía en la misma tarea
(`docs/guides/README.md`). Con «Del
presupuesto a la entrega» publicada, los dos lugares ofrecen las dos: en el computador
el botón pasa a decir «Guías» y las muestra al tocarlo; en el teléfono van una debajo
de la otra. Quien cambie «Pasos del trabajo», «Sigue», «Ajustar presupuesto», el cobro
o la entrega actualiza ésa. El manual en PDF que abría el «?» era de julio, contaba otra tabla y se
sacó (R-99).

### Responsive Jobs workspace (2026-07-26)

The canonical Jobs workspace now treats desktop and compact layouts as
different compositions of the same operational surface. At `>=900px` of the
unzoomed logical application viewport the dense table remains the
high-throughput owner. It keeps its deliberate horizontal scroll even when
desktop sidebar or zoom leaves less than `800px` of content; it never falls
back to a hybrid desktop shell with mobile cards. Below `900px`, each job card
keeps the same command boundaries reachable
through touch: State delegates to the existing status/proposal coordinator,
customer and bicycle open their canonical records, invoice totals come from the
linked invoice including paid and outstanding amounts. The collapsed projection
keeps identity, state, object, intake date, payable/proposal amount, and direct
actions dense enough to show at least three ordinary records at the `384x824`
canary after real application chrome. A labelled inline disclosure expands
customer request, canonical timing, deadline, and full total/paid/balance
without navigating or losing list scroll.
In compact Lista, `Trabajo`, `Ítems`, Factura, and proposal PDF replace the list
body inside one in-page workspace instead of pushing a second route. `Trabajo`
and `Ítems` embed the canonical `MechanicJobFormPage` at General or Products and
Services respectively; its minimal back action uses the embedded cancel
callback, and a successful save automatically refreshes and returns to the
list. The `Ítems` entry also prioritizes that requested workbench above customer
context on a narrow inline form, so it lands on the real editable line surface
instead of only changing the header subtitle. Factura embeds the canonical
compact `SalesInvoiceEditor` without its
full-screen expansion. It edits the existing linked invoice when present, or
uses the same job/customer context and guarded `createInvoiceFromJob` command
when the link does not exist; save and close both return through the host
callbacks rather than replacing `/taller/pegas`. Only a host that passes that
explicit close callback may close its surrounding workspace; compact calendar
embedding keeps its established local cancel/revert behavior.

An eligible confirmed invoice exposes the canonical `PaymentForm` as a
text-first `Registrar abono` action inside that compact editor. Payment is a
second in-page workspace state rather than a routed detour: visible or system
Back restores the same inline invoice, while successful registration closes
the workspace and refreshes Jobs exactly once. The payment form keeps one
scroll owner, reserves virtual-keyboard inset, and posts through the existing
atomic sales-payment command.

The compact bicycle row resolves all persisted `mechanic_job_bikes` in stable
order. A single bicycle opens directly; multiple bicycles use a labelled,
touch-safe bottom-sheet chooser, then embed the exact selected bicycle in the
canonical `BikeFormDialog`. Save still uses `saveBikeAggregate` and refreshes
Jobs once; its compact title keeps a labelled 48px return control reachable
from every section, so cancel returns to the immediate Jobs host instead of
letting browser Back escape the module. Phone and tablet use one full-width
composition through `899px`: phone selects its four sections on demand,
technical systems use a touch-safe sheet, and technical rules/map remain
labelled disclosures until requested. Desktop retains direct section tabs and
a persistent technical map only where the available workspace makes it useful.
Desktop
per-bike subrows likewise pass the clicked bicycle explicitly instead of
re-resolving the job primary. Inside `BikeFormDialog`, brand/model reference
loading retains the 56px field geometry instead of mounting a page-sized
branded loader, and desktop action groups plus bounded dropdown values reflow
at increased text scale.

On phone, the job form's bicycle context starts as one disclosure containing
identity, the first actionable technical exception, and any remaining
exception count. Full technical highlights and the existing profile commands
expand in place. Tablet and desktop retain the established expanded
presentation; no business snapshot or command is forked.

Proposal PDF uses the same `InvoicePdfGenerator`, but preparation now returns a
side-effect-free bytes/file-name artifact. The inline `PdfPreview` consumes that
artifact, and only the explicit share/save control invokes the platform export;
opening the preview never launches a file picker or share sheet by itself.
Loading, retry/error, and a minimal back action all stay inside the same content
area. The list owner retains its scope, view, search, advanced filters,
expanded-card keys, and mobile scroll controller while any inline surface is
open, so close or save returns to the prior operating context. A labelled sheet
continues to keep only secondary payment, proposal-conversion, classification,
contact, and archive/restore actions. If constraints cross a responsive
breakpoint while the inline child is open, the host keeps that child mounted
until save, cancel, or confirmed discard; resize must not silently dispose a
draft.

The compact application shell is now part of that same continuity contract.
Below `900px` it does not mount the desktop workspace tab strip or persistent
right rail. `MainLayout` exposes labelled `Navegación` and `Herramientas` modes;
each existing right-toolbar tool opens its canonical panel as a full workspace
with one minimal Back action. Compact uses an effective application scale of
`1.0`, while the stored `0.8` browser-style scale remains desktop-only. The
authenticated shell slot, zoom wrapper topology, and globally identified
workspace stack remain stable across `899/900`; route data, filters, disclosure
state, scroll, and dirty inline children therefore survive without a transient
empty reload.

This in-page composition is compact-only. The desktop dense table, optional
`PegaDetailView` split inspector, and routed `/taller/pegas/:id` remain
registered peer compositions and canonical deep-link/external-entry surfaces.
Their commands and persistence owners are shared, but their current visual
hierarchy is not protected precedent: redundant controls or broken contextual
navigation found during compact work should be repaired in the appropriate
shared or desktop host. Mobile does not detour through `PegaDetailView`.

Compact mode edits the same canonical scope, view, custom-status, priority,
overdue, and unpaid owners as desktop. Its workload disclosure preserves linked
bicycle/component/warranty/proposal counts, bicycle-state breakdown, and the
shared financial projection without turning the first screen into a KPI wall.
The grouped status filter uses the same plain-language operator in compact and
desktop compositions: after at least one status is selected it reveals
`Excluir los estados elegidos`, persists that canonical mode, and returns to
inclusive mode when the last selected status is removed.
Lista, Tablero, Calendario, Gantt, and Tareas remain reachable from one selector.
Within the tablet class, Lista uses its documented internal `720px` content
breakpoint: `600-719px` keeps one card column and `720-899px` pairs the same
cards in two columns, retaining one scroll owner and the same commands.
Calendar stacks month and day agenda below `900px`; Gantt stacks its navigation
and scale controls, gives compact bars a touchable height, and preserves
deliberate horizontal timeline panning; Tasks uses a compact
search/create/filter dock plus one grouped task-manager list and a stacked
narrow create form instead of its desktop table. Secondary task metadata and
commands expand inline instead of making every task a card. Board group,
Calendar month/focus, Gantt scale/pan, and Tasks search/filter/disclosure/scroll
live in parent-owned mode sessions, so a Lista → mode → Lista round trip
restores the exact mode context. `Tareas` continues to disclose that it owns
independent task filters instead of pretending the Jobs scope filtered its
dataset.

The visual contract is modern but restrained: a tonal command dock and softly
elevated record surfaces establish depth, one low-saturation status treatment
communicates state, and only the primary `Trabajo` action receives the main
accent. It must not regress either into rainbow icon/chip walls or into a flat
outlined wireframe where every row and field competes equally.

Below `600px`, the canonical Products and Services tab no longer exposes the
desktop minimum-800px table as its only editor. It composes the same line
models and callbacks as vertical editable cards: catalog/custom identity,
service configuration and location, quantity or hours, unit price, line total,
ordering and removal remain available. Desktop keeps the established dense
table.

This is a presentation/discoverability change only. It does not change schema,
job/invoice ownership, status commands, proposal conversion, payment, bike
profile truth, visit diagnosis, executed-work metadata, or derived bike memory.
Centralization is strengthened because phone actions reuse the existing
coordinators, routes, `BikeFormDialog`, invoice/payment surfaces and line-item
state instead of adding mobile writers. Remaining responsive gaps are explicit:
the native Galaxy S23 Ultra landscape canary remains to be proven; customer
selection/creation, add-bicycle, the service wizard, and some deep item rows
still retain legacy dialogs or layouts and need their own touch/keyboard audit.

### Jobs load ownership and surgical realtime (2026-08-04)

The Jobs workspace has one explicit owner for competing full loads. Initial
mount, resume, route return, pull-to-refresh and cache-empty fallback can overlap
legitimately; each `_loadData` now takes a monotonic ticket from
`WorkshopJobsLoadCoordinator`, and only the newest ticket may publish the table,
loading state or an error. A stale success/error is silent, disposal invalidates
every live ticket, and a current `AuthorityScopeChangedException` ends its
spinner without exposing the internal authority-cancellation text to the
operator. Genuine current errors retain the existing visible/rethrow contract.

This does **not** replace the realtime path. `BikeshopService` remains the owner
of tenant-scoped job/job-bike events and their cache projection;
`_onBikeshopServiceChanged` repaints through `_refreshFromCache`, while
`_surgicalUpdateJob` and `_surgicalRemoveJob` preserve row-level changes from
other clients without a full database reload. A full load remains only the
documented fallback when no usable projection exists. The correction therefore
strengthens read-model centralization without changing job/invoice authority,
status commands, accounting, stock or the bike-profile/diagnosis/memory
backbone.

Canonical implementation and regression:

- `lib/modules/bikeshop/services/workshop_jobs_load_coordinator.dart`
- `lib/modules/bikeshop/pages/pegas_table_page.dart`
- `test/unit/workshop_jobs_load_coordinator_test.dart`

Future optimization of other modules must not copy this Workshop-local class
blindly or reintroduce `_isLoading` polling. It follows
`docs/architecture/async-data-loading-contract.md`: inventory each read model's
triggers, authority/request key, cache and realtime deltas; migrate consumers
incrementally; extract a shared coordinator only after multiple proven users
show the same invariant. Minimum regression for Jobs remains out-of-order
success/error, authority cancellation, dispose, current real error and proof
that service notifications keep the cache-only surgical route.

#### Status-transition delta closure (2026-08-24)

The State chip no longer throws away the authoritative job snapshot returned
by `transition_mechanic_job_status` and then reloads the complete Jobs graph.
`BikeshopService.transitionJobStatus` publishes that one row only into the
still-owned tenant lease; `PegasTablePage` adopts the same row directly while
preserving filters, sort, selection and scroll, and the calendar uses the same
delta. The server remains the sole owner of `status`, `status_id`, lifecycle
timestamps, invoice serialization and the immutable receipt.

The cache merge may retain `subjectData`, service-warranty and lifecycle
projections only from the exact same job and tenant. The selected custom status
is display metadata and decorates the row only when its ID and tenant match the
acknowledged snapshot. Lifecycle metrics refresh asynchronously for that one
job with lease, status and `updated_at` guards; an older projection response
cannot overwrite a newer transition. Realtime row refreshes hydrate those same
three projections concurrently, and a cold full Jobs load now hydrates them in
one parallel round instead of three sequential rounds. Supply-attention chunks
are parallel too. A rejection or unresolved acknowledgement invalidates the
cache and retains the full-load fallback; success does not.

Canonical implementation and regression:

- `lib/modules/bikeshop/services/mechanic_job_cache_reconciler.dart`
- `lib/modules/bikeshop/services/bikeshop_service.dart`
- `lib/modules/bikeshop/pages/pegas_table_page.dart`
- `lib/modules/bikeshop/widgets/pegas_calendar_widget.dart`
- `test/unit/workshop_job_status_cache_reconciliation_test.dart`

The collection reconciler is also the cardinality boundary for realtime
changes. Since 2026-08-26 it copies any incoming full-load snapshot into a
growable projection before insert/update/delete. The preceding parallel
hydrator returned a fixed-length list: status replacement still worked, while
new jobs raised `Unsupported operation: Cannot add to a fixed-length list` and
were visible in the independent notification projection but not in Jobs until
a full refresh. The regression therefore starts with a fixed-length snapshot
and proves all three surgical operations; an existing-row status test alone is
not sufficient evidence for realtime freshness.

The routed/embedded existing-job editor follows the same ownership boundary at
the detail level. Its blocking load contains only the exact job, linked
invoice/payment state, exact customer and bicycles, persisted job-bike/item
rows, referenced catalog products and the service profiles needed by those
rows. It no longer waits for the complete customer catalog, a generic product
preview, all alternate statuses/subjects, an unfocused product autocomplete or
the collapsed chat. Those selector/read-model owners load on explicit
interaction (or reuse an already eligible cache), while service-profile
mapping, targets and questions are hydrated once per distinct profile batch
instead of once per line. This changes no workshop, invoice, diagnosis, bike
profile or memory truth; it removes unrelated read models from the editor's
critical path and keeps exact persistence dependencies fail-closed.

### Multi-bike invoice payment integrity (current rule)

- A job containing 2+ bicycles has one linked sales invoice and one shared payment balance. Payments are not allocated to an individual `mechanic_job_bikes` row.
- `job_bike_id` must survive job→invoice and invoice→job item synchronization so per-bike work and totals remain attributable even though payment is job-level. Invoice JSON does not own that physical attribution: when it omits the field, sends an empty value, or sends JSON `null`, invoice→job sync preserves the existing value for the same stable `mechanic_job_items.id`. A non-empty explicit value must resolve to `mechanic_job_bikes` inside that exact job and tenant or the transaction aborts.
- Routed and embedded invoice editors must preserve the stable line `id`,
  `service_configuration_data`, `system_key`, `component_slot_key`,
  `location_key`, `intervention_type`, and `creates_lifecycle` on every
  load/save round trip. Those fields may be hidden from the invoice form, but
  dropping them makes an unchanged linked job look stale at payment time.
- Partial payment keeps the invoice `confirmed` and `mechanic_jobs.is_paid = false`; exact full payment sets `paid` and `is_paid = true`; reducing/deleting the final payment returns both states atomically.
- Payment actions must never consume, restore, or reapply inventory. Their trace root must connect the payment snapshot, shared invoice before/after status, job paid flag, journal replacement/reversal, and a zero-stock-effect checkpoint.
- Production inspection on 2026-07-10 found 12 multi-bike jobs, all currently fully paid with matching job flags. Historical attribution remains incomplete: 25 of 67 linked invoice item rows lack `job_bike_id`.

### Cobrar con la factura confirmada (2026-12-30)

- **Abierta, la factura sigue al trabajo; confirmada, manda ella.** Guardar el
  trabajo ya no la cambia (`mechanic_job_invoice_lock_internal`), así que
  «guarda o recarga el trabajo» no arregla nada. Para cobrarla tiene que calzar
  **cuánto se cobra**, no cada línea. Medido ese día: de 629 trabajos con la
  factura pagada, 197 (noviembre de 2025 a julio de 2026) dicen el producto, el
  nombre o el lado de la bici de otra forma, y 195 cobran lo mismo peso a peso.
- **Si no suman lo mismo, se elige al cobrar.** `register_sales_payment_with_invoice_tax`
  se niega con `hint` `job_invoice_differs` y las dos cifras; `PaymentForm`
  ofrece cobrar lo de la factura o ponerla al día y cobrar lo del trabajo
  (`charge_job_invoice_v1`). Ponerla al día pide las mismas líneas (producto,
  cantidad y monto): cambia el total, no el stock. Con otras líneas, una nota de
  crédito o más pagado que ese total, se corrige en la factura.
- **Cobrar no vuelve a escribir la venta.** Sólo la toca si cambia su IVA o su
  estado. Si de la bodega no se movió nada, su asiento conserva el costo con que
  se anotó: con el de hoy, 535 de 1.188 ventas quedaban con otro costo en un mes
  ya pasado, y 14 separaban la cuenta 1105 de la bodega.
- **Las líneas del trabajo se quedan** si las de la factura no cambiaron
  (`app.invoice_lines_stay`); el total y el estado sí le llegan. Las antiguas
  dicen menos que el trabajo: reescribirlas le botaba el producto a 7.
- `company_settings.job_charge_exact` = `on` vuelve a pedir que calcen línea por
  línea, sin publicar. Prueba: `supabase/tests/an_old_job_is_charged_again.sql`
  y `test/widgets/job_invoice_total_test.dart`.

### `mechanic_jobs`

Purpose:

- overall visit container
- customer, status, timing, costing, invoice linkage, attachments

Registration authorship is part of that visit container's audit boundary:

- `mechanic_jobs.created_by` stores the server-enforced authenticated user who
  registered each new job; an ordinary client cannot supply another user's ID.
- `create_mechanic_job_erp_notification` resolves that actor through the
  tenant-bounded identity helper and freezes `recorded_by_name` into the
  notification's durable payload, so the Right Toolbar can show `REGISTRÓ`
  without a per-row identity query.
- rows created before 2026-08-14 remain nullable when no authoritative actor
  evidence survived. An exact authenticated API creation log may support a
  bounded, identity-bound repair; attendance, a later invoice, a later status
  actor, or whichever user is currently signed in may not.
- migration `20260814210000_mechanic_job_registration_actor.sql` was deployed
  and registered in production on 2026-08-14; it intentionally backfilled zero
  historical rows.
- migration
  `20260814213000_backfill_recent_mechanic_job_registration_actor.sql` was
  deployed and registered in production on 2026-08-14. It recovered exactly
  the eleven jobs in the fixed seven-day window PG-00499–PG-00509 from their
  unique successful authenticated `POST /rest/v1/mechanic_jobs` edge logs:
  PG-00499–PG-00508 belong to the owner and PG-00509 to the mechanic.
  The repair stores the opaque log identity/timestamp in notification evidence,
  preserves every job `updated_at`, and aborts on a partial or conflicting
  source graph; older jobs without equivalent evidence remain unknown.
- this audit projection changes no bicycle/profile truth, visit diagnosis,
  executed-work metadata, invoice ownership, or derived bike-memory state.
- the Right Toolbar notification is also a lifecycle projection of this same
  visit identity, not a second job record. An active row is
  `mechanic_job_created`; the audited `set_mechanic_job_archived` transition
  converts that exact notification in place to `mechanic_job_archived` / `Trabajo
  eliminado`, and restore converts it back without changing the original
  notification `id`, `created_at`, or `read_at`. The briefing's `Trabajos`
  counter therefore counts unique active job IDs only. Historical notification
  rows whose source job is archived or no longer exists are reconciled to the
  inactive type; no workshop, bicycle, invoice, stock, accounting, diagnosis,
  or bike-memory fact is rewritten by that repair.

### `mechanic_job_bikes`

Current schema anchor:

- `supabase/sql/core_schema.sql` line around `13165`

Purpose:

- the per-bike workspace inside a job
- allows one job to contain multiple bikes
- carries visit-specific narrative and structured diagnosis per bike

Key fields:

- `job_id`
- `bike_id`
- `diagnosis`
- `work_requested`
- `work_performed`
- `technician_notes`
- `diagnosis_sheet_key`
- `diagnosis_sheet_data`
- `diagnosis_sheet_updated_at`

Boundary rule:

- visit narrative belongs here
- AI-assisted or generated visit narrative must remain an editable projection of the structured diagnosis for that same visit; it must never become a second technical truth store beside `mechanic_job_bikes.diagnosis_sheet_data`
- generated narrative must omit undefined fields instead of verbalizing placeholders like "sin definir" or "desconocido"
- narrative-only saves must never clear `diagnosis_sheet_key`, `diagnosis_sheet_data`, or `diagnosis_sheet_updated_at`; if a partial update does not carry meaningful structured diagnosis data, it must omit those columns instead of sending an empty object
- full mechanic-job form saves that rebuild `mechanic_job_bikes` rows must hydrate existing rows first and preserve the persisted structured diagnosis when the current form tab only carries narrative/details data; explicit structured diagnosis clearing requires its own deliberate operation
- downstream customer documents such as the sales-invoice PDF appendix may render `mechanic_job_bikes.diagnosis`, but only as presentation text; they must not treat it as structured diagnosis input or a second workflow truth layer
- long-term cross-visit technical truth does not

Which bike a job belongs to (2026-10-02, bicycle directory and record redesign):

- `mechanic_job_bikes` is the link. A job belongs to every bike in its job-bike rows; the header `mechanic_jobs.bike_id` counts only for a job that has no job-bike rows (the legacy jobs, Dec 2025–May 2026). Production on 2026-10-02 had 15 bike jobs with a null header and 50 whose header named a bike outside their own job-bike rows, so a reader that trusts the header loses or misattributes visits.
- A line belongs to the bike of its `job_bike_id`. A null `job_bike_id` is «General» — a separate purchase, never any bike's history — except on a legacy job without job-bike rows, where every line is the header bike's.
- «In the workshop» is one rule, `isMechanicJobIntakeInWorkshop` in `mechanic_job_visibility_policy.dart`: live, bike intake, not a test fixture, not cancelled (enum or custom status `CANCELADO`), not delivered. The directory, the record and the quick finder share it (the finder through `isMechanicJobBikeInWorkshop`, which adds the bike match); the stage comes from the custom status phase, because the text status can disagree with it.
- «No job-bike rows» must be a successful read that came back empty. `getAllJobBikes` returns `{}` on failure for the list views, so these readers pass `rethrowErrors: true`: a swallowed failure would hand every job to its header bike with no error (Codex review, 2026-10-02).
- A bike's request is its own `work_requested`; the header `client_request` is the first bike's, so it counts only for a job without rows or with that bike's row alone.
- The four texts that live twice (`client_request`/`work_requested`, `diagnosis`, `work_performed`, `notes`/`technician_notes`) are kept equal by the database, not by each screen (2026-12-22, `20261223200000`). The first bike row takes what the job already says, and a later change on the job reaches it at commit; with one bike always, with several only while the first one is still a copy. The jobs table and «Recibir» write only the job, and the form shows the bike: 57 of 613 jobs opened with an old or empty request. A new writer of these texts needs nothing special, and none may write the bike's copy to «fix» it. Test: `supabase/tests/the_job_and_its_bike_say_the_same.sql`.
- These read models are `bike_directory_entries.dart` and `bike_visit_history.dart`; they read jobs, job bikes and lines with the tenant filter (the line read takes the authority lease and drops a response that arrives after an account change), exclude test jobs with the same bike and owner identity, and change nothing.

## Executed Work Layer: `mechanic_job_items`

Current schema anchor:

- `supabase/sql/core_schema.sql` line around `13247`

Purpose:

- persist the actual products/services/adhoc items executed during a visit
- link those actions to bike memory and diagnosis targets

Key fields:

- `job_id`
- `job_bike_id`
- `product_id`
- `service_product_id`
- `product_name`
- `item_type`
- `system_key`
- `component_slot_key`
- `location_key`
- `intervention_type`
- `creates_lifecycle`
- `service_configuration_data`

Important interpretation:

- this is where execution metadata lives
- row-level `location` is not diagnosis truth by itself
- it is target metadata that tells the system which part of the bike the executed work affected
- structured service-execution-only answers belong here as `service_configuration_data`; human-readable row notes remain an editable projection, not the sole storage layer for wizard answers

### Current direction for services

Recent implementation moved service targeting inline on the row:

- service product row is added directly
- row-level `Aplica a` chooses `Auto / Del. / Tras.`
- that row location is persisted as `location_key`
- structured service wizard answers now persist on the same executed row as `service_configuration_data`; any diagnosis-linked truths still project separately into `mechanic_job_bikes.diagnosis_sheet_data`

This is the correct direction because target metadata belongs to the executed service line, not hidden in a disconnected modal.

## Work Tray Layer: Taller ↔ `smart_tasks` (2026-08-27)

La bandeja de trabajo del ERP (`smart_tasks`) es un sistema DISTINTO del
checklist técnico del trabajo, y el vínculo entre ambos quedó normalizado en el
kernel `20260826220000_smart_task_work_tray_kernel`:

- **`smart_tasks`** es la bandeja canónica: quién debe hacer qué y cuándo.
  Tipo `task`/`note`, visibilidad `private`/`team`/`company`, ciclo de vida
  `pending → in_progress → blocked → completed/cancelled` con recepción
  separada (`acknowledged_at`), versión optimista y sellos de actor. Toda
  mutación va por comandos RPC idempotentes (`smart_task_create_v1`,
  `smart_task_command_v1`); la escritura directa legada sigue admitida en
  fase de compatibilidad, pero el guard de la base la limita por actor y los
  triggers la auditan (INSERT y UPDATE) en `smart_task_events` con
  `source='direct'`. La bandeja **cancela, no borra**: el DELETE de cliente
  está revocado y el ledger (`FK RESTRICT`) impide el borrado físico.
- **`mechanic_job_tasks`** sigue siendo el checklist técnico/facturable por
  línea del trabajo (sincroniza ítems/precios ad-hoc por triggers). Desde el
  2026-09-29 sólo lo escribe una persona: la descripción del catálogo es la
  instrucción de la línea, no tareas (2f, más abajo). No tiene asignado ni
  ciclo de vida y NO se fusiona con la bandeja. Desde este kernel sí está en la publicación Realtime (antes su
  suscripción era inerte).
- **Contexto principal opcional**: una tarea o nota nace neutral y puede quedar
  sin vínculo, o enlazar exactamente un trabajo del taller, cliente, proveedor,
  venta/factura o compra/documento. Los catálogos se consultan sólo después de
  elegir el módulo; el compositor no muestra controles del Taller por defecto.
  El guard `20260827220000_smart_task_primary_context_guard` impone máximo un
  contexto y valida que la entidad pertenezca al mismo tenant también para
  clientes antiguos y escrituras internas. El vínculo aporta navegación y
  evidencia; completar la tarea no cambia silenciosamente el estado comercial
  del registro vinculado. Las automatizaciones de negocio requieren una regla
  explícita y auditada, no se infieren del vínculo.
- **`smart_task_job_items`** es el puente: una tarea de la bandeja respalda
  uno o varios servicios REALES del trabajo (`mechanic_job_items` de tipo
  `service`/`adhoc`; nunca productos), con snapshot de contexto (nombre,
  instrucciones operativas de `mechanic_job_items.notes`, `job_number`,
  bicicleta) e identidad propia. El nombre identifica el servicio; las
  instrucciones describen qué debe realizarse y nunca se descartan ni se
  reemplazan por el título. Borrar o editar la línea en el taller NO borra el
  vínculo: lo marca (`invalidated_at` / `context_changed_at`) y la tarea sigue
  resoluble. Una edición de `notes` también marca cambio de contexto, pero no
  reescribe silenciosamente el snapshot que recibió el trabajador. El detalle
  de la tarea muestra el texto completo y conduce al trabajo para revisar la
  versión actual. Repartir un trabajo =
  varias tareas sobre líneas distintas; un solape con otra tarea activa exige
  decisión deliberada (`collaborate`/`transfer`) auditada.
  Sólo después de elegir `Trabajo del taller` en el contexto opcional, la
  relación se elige jerárquicamente: primero un trabajo del alcance canónico
  **Trabajos: Activos** y luego
  `Trabajo completo` (todas sus líneas reales) o `Por servicios` (una o más
  líneas explícitas, agrupadas por bicicleta). La solicitud del cliente puede
  ayudar a buscar el trabajo, pero no se dibuja como una opción hermana de sus
  servicios. El selector reutiliza la misma política operativa de la tabla:
  excluye archivados, pruebas, cancelados, cotizaciones cerradas, ventas ya
  pagadas y entregados que ya salieron del alcance activo; un trabajo
  finalizado aún no entregado o entregado pendiente de pago sigue activo.
- **Identidad**: `assigned_to`/`created_by` son usuarios auth. La cara de
  trabajador se resuelve por `get_smart_task_assignment_directory_v1`
  (principals ERP ∪ cuentas de portal activas ∪ empleados sin cuenta como
  `access='none'` para «Invitar»; un principal canónico por persona). El
  principal corporativo `erp_owner` representa al tenant y permanece sin
  vínculo a `employees`; su etiqueta es la identidad de cuenta/empresa. La
  ficha laboral y su autoservicio se vinculan bilateralmente al usuario ERP
  personal correspondiente, nunca a la cuenta genérica de la empresa. El
  portal del trabajador consume solo `get_my_worker_tasks_v1` (proyección sin
  precios, multi-bici real, nombre e instrucciones completas de cada servicio
  desde los vínculos) y `worker_task_command_v1` acotado a su ciclo.
- **Canales, hilos y notificaciones**: las tareas `team/company` comparten el
  canal interno tenant-wide `Tareas del equipo`; las tareas `private` comparten
  `Mis tareas` sólo con su dueño. `smart_task_thread_get_or_create_v1` crea una
  publicación raíz por tarea dentro del canal que corresponde a su audiencia,
  no una conversación paralela por tarea. `conversation_contexts` conserva la
  identidad tarea→raíz y `messages.thread_root_message_id` conserva cada
  respuesta, texto o adjunto. Mensajería intercala las raíces entre las demás
  publicaciones del canal; el contador abre el hilo exacto y en escritorio lo
  mantiene al costado del canal, mientras compacto entra al hilo y vuelve al
  mismo canal. El compositor del hilo dice `Agregar una respuesta…` y puede
  mostrar además esa respuesta en el canal sólo por decisión explícita. El
  enlace `Conversar` transporta conversación+raíz y abre directamente ese hilo.
  El canal compartido nunca proyecta una tarea como contexto escalar —ni desde
  un `context_hint` rezagado—: la tarea visible la determina exclusivamente la
  raíz seleccionada, para que otro hilo del mismo canal no invada su panel.
  Cambiar visibilidad reubica la misma raíz y todas sus respuestas sin perder
  identidad ni evidencia. La audiencia del canal de equipo sigue los perfiles
  ERP activos; un principal de portal no es principal de mensajería y no se le
  finge acceso. El contexto `task` sigue server-owned y no se cambia ni se
  desvincula desde Mensajería. Las notificaciones de tarea son dirigidas
  (`erp_notifications.recipient_user_id`, upsert por tipo+entidad).
- **`mechanic_jobs.assigned_to` NO se usa**: su FK apunta a `customers(id)`
  (defecto heredado, 0/467 filas). La asignación de trabajo vive en la
  bandeja; esa columna no debe reutilizarse mientras la FK esté rota.

Verdad de cada capa: el trabajo y su checklist responden «qué hay que hacerle a
la bici y qué se cobra»; la bandeja responde «quién lo hace, cuándo y en qué
estado va». La tarea PROYECTA el contexto del taller (snapshot + marcas),
nunca lo reescribe.

## Orthogonal job modes and intake ownership (2026-07-15)

Deployment state (2026-07-16): the additive base contract in
`20260716010000_redesign_mechanic_job_modes.sql` and the nested trace repair in
`20260716020000_repair_nested_invoice_trace_context.sql` are deployed and
verified in production. The stricter quotation contract
`20260716030000`, isolated one-row normalization `20260716035000`, manual
intake classification command `20260716040000`, exact online-payment
child-trace linkage `20260716050000`, and invoice-sync bicycle-attribution
guard `20260716060000` were also deployed, registered and read back on
2026-07-16. Release validation used a fresh read-only dump of the deployed
production schema, never staging or a `core_schema.sql` bootstrap. The one-row migration changed
only `PG-00468`; `PG-00455`, payments, stock movements and balanced journals
were unchanged. The matching UI remains release-candidate behavior until its
employee-path smoke and client publication finish; the database is already
backwards compatible with the currently deployed client.

The follow-up `20260716070000_harden_warranty_source_object_contract.sql` is a
deployed and verified no-backfill contract. It exposes the original job's canonical
`intake_kind`, review flag and component description in the warranty source
view, and makes registration replace the claim's physical anchor exactly:
bicycle intake inherits one bicycle, component intake inherits no received
bicycle and the exact component/description. The decision RPC uses the same
invoice lock order as payment integrity, blocks coverage with active payments
and also treats paid invoice status or positive `paid_amount` as financial
history. Entering or leaving `covered` is blocked once that evidence exists;
reconfirming an already-`not_covered` outcome preserves both commercial sides.
The shared job-to-invoice sync and existing-invoice retry use
the same invoice-to-job order, bounded to 750 ms. Once payment history exists,
the void sync RPC succeeds without rewriting either commercial projection; the
client prevents those edits before save so operational diagnosis can still be
updated without a late partial-save error. Payment registration itself rejects
a stale job/invoice commercial snapshot before settlement. It was applied first
to the production-derived disposable database, then in a live production
rollback probe, and finally deployed with an unchanged business fingerprint.

The companion `20260716080000_add_canonical_mechanic_job_status_transition.sql`
is also deployed and verified without backfill. `transition_mechanic_job_status`
serializes the linked invoice before the job, validates an active same-tenant
custom status, derives the legacy status mirror and lifecycle timestamps from
the database clock, and writes one immutable
`mechanic_job_status_transition_events` receipt per exact operation key. A
same-state request is a durable trigger-free no-op. Table, legacy list and
calendar delegate to the same coordinator; routed and embedded forms do not
offer a parallel status editor, and ordinary persisted job saves omit
status/lifecycle columns. Public-store
customer history remains read-only: a future customer approval feature needs a
separate ownership-validating command rather than a direct row update or a
weakened employee RPC.

The deployed `20260716090000_complete_non_warranty_nested_invoice_traces.sql` closes the
accounting evidence seam exposed by those status effects. A nested sales-
invoice update for an ordinary bicycle service or loose-component service now
completes its own `inventory_accounting_operations` root before the parent
trace frame is restored. A covered warranty is deliberately different: its
child root stays active until the explicit invoice-owned stock/cost writer
attaches and completes those effects. The migration replaces two existing
trigger functions: the covered-warranty lifecycle publishes and restores an
exact tenant/job/invoice transaction marker, and the trace-frame restorer
defers only a child root matching that marker. It performs no business-row
rewrite or historical backfill.

The ACL-only `20260716100000_restrict_expense_period_details_acl.sql` is also
deployed. Live read-back confirms `authenticated` retains `EXECUTE` while
PUBLIC, `anon`, and `service_role` do not. Across 070–100, 16 business-table
counts and digests stayed identical after every migration; the final production
health gate reports zero critical violations.

The familiar single-table workflow now exposes five creation choices, but they
do not overload one
database concept. `mechanic_jobs.workflow_kind` is the commercial/lifecycle
axis (`service`, `quotation`, `warranty`, `sale`) and `intake_kind` is the physical
receipt axis (`bike`, `component`, `none`, `unspecified`). Legacy `job_type` remains a
compatibility facade: `service` means service + bike, `item_service` means
service + component, while quotation and warranty keep their familiar values.
For rollback compatibility a `sale/none` row also persists `job_type=service`;
canonical consumers must use both axes.

The employee UI has one explicit ownership boundary for these axes. The job
form records reception truth: mode/document choice, customer and physical
object, priority and promised dates, customer request, diagnosis, commercial
lines, proposal validity, and warranty source. It does not expose parallel
editors for operational status, proposal decision, or warranty coverage; those
audited transitions belong to the existing `Estado` chip in the canonical
table, which must look interactive and open the combined action surface. The
legacy estimated-duration, work-summary, technician-note, approval, and
per-bike warranty flag columns remain readable/preservable for compatibility,
but are not rendered as duplicate intake controls. Requested work belongs to
Products and Services and technical findings belong to Diagnosis. This UI
boundary changes no invoice, inventory, tax, journal, or historical-data
ownership.

### Messaging boundary for workshop proposals

Messaging is a transport and presentation surface for a proposal decision; it
is never the owner of that decision. An employee may send a structured
approval request from any canonical chat host, and the message may carry the
workshop job ID, display labels and its stable message ID for correlation. When
the customer accepts or rejects, the authenticated client calls only the
tenant-scoped `respond_to_action_request` database command. That command locks
the action message; proves the exact customer, explicit participant,
conversation, workshop job and tenant graph; and invokes
`transition_mechanic_job_quotation` in the same transaction. The message UUID
is the canonical quotation operation key, so a lost acknowledgement replays
the same terminal receipt without rewriting its original response timestamp.
A pending card is actionable only while its conversation is open and the
linked quotation remains `pending` and unexpired; resolved/rejected threads,
superseded decisions and expired proposals fail closed. The narrow
transaction-local tenant capability used by this customer path is set only
after the full ownership graph is proven, is cleared on success and exception,
and is not executable or settable through any public RPC. The authoritative
job projection plus append-only `mechanic_job_mode_events` remains the decision
ledger.

WhatsApp uses the same ownership boundary. `apply_whatsapp_job_action` is a
service-role-only command that ignores caller-supplied payload as authority and
locks the durable inbound webhook evidence. It proves the exact Meta message,
active channel and conversation binding, tenant, customer, conversation/job
context and sender. Every actionable outbound card has a server nonce and
4-part token (`job:<job_id>:<action>:<revision_ms>`). An inbound reply must cite
that outbound Meta message in `message.context.id`, match its job/action/nonce,
and still be the newest pending card for the same action family. Legacy 3-part
tokens are retained as read-only evidence. Quote decisions additionally
require a current pending, unexpired quotation before invoking
`transition_mechanic_job_quotation`. A deterministic operation key derived
from `external_message_id`, plus an atomic receipt on the inbound message,
makes a webhook retry safe after a lost acknowledgement.

Delivery acknowledgement is a separate operational-status branch. Acceptance
is allowed only for completed work and invokes the canonical
`transition_mechanic_job_status` command, producing one append-only
`mechanic_job_status_transition_events` receipt. A decline records the customer
answer but does not move the job backwards. Neither branch writes
`mechanic_jobs.status` directly, and the legacy invoice-approval shortcut
remains unavailable.

The same database transaction marks chat response metadata accepted or
declined only after the canonical workshop command succeeds; any validation,
quotation-transition, trigger or ledger failure rolls back both. If the caller
loses the response, it retries the same message decision, and the operation
receipt reconciles the already committed result without duplicating the event.
The client must not call the quotation command separately before or after the
message command, because that would split one customer decision across two
acknowledgements.

No messaging surface may approve or reject a proposal by mutating
`sales_invoices.status`, creating a draft invoice, or treating an invoice as a
quotation. A bike-backed `Servicio · Presupuesto` and a standalone
`Cotización` belong to the workshop job until the separately authorized
conversion command creates their one linked billable invoice. Invoice context
in chat is limited to document, balance, payment and navigation information.
A historical action message that contains only an invoice ID is read-only and
must ask the employee to send a current job-backed request. Supplier chats are
also outside customer workshop-action capabilities: sharing the chat renderer
does not grant proposal, bicycle, customer-payment or service actions.

Conversation visibility, unread counts and WhatsApp delivery receipts are
operational communication evidence only. A visible host may mark its exact
conversation read locally/server-side, while remote blue checks require an
explicit provider `read` receipt. Neither a customer reply nor any chat receipt
changes proposal, job, invoice, inventory, tax, payment or journal state. This
boundary strengthens the existing workshop centralization, introduces no new
bicycle-profile or diagnosis truth, and closes the former risk of using an
invoice status as a shortcut for a proposal decision.

Read evidence is exact and monotonic. Every message receives a server-generated
`message_sequence`; participant and shared-support cursors store the sequence of
the exact visible message UUID acknowledged through
`mark_conversation_read(conversation_id, read_through_message_id)`. A timestamp,
widget mount, route restoration or the legacy one-argument RPC is never allowed
to advance the cursor. This keeps two messages with an identical `created_at`
distinct and prevents an offstage or background window from clearing unread
evidence. `ChatProvider` may acknowledge only while the application is in the
foreground and the conversation owns the frontmost visible host token; it waits
for the first resumed frame before becoming eligible again.

Conversation counterparty capability is also durable rather than inferred from
the latest participant. `counterparty_type` is fixed as `internal`, `customer`
or `supplier` when the aggregate is created and cannot be rewritten to reuse a
terminal thread for another capability. Customer identities and customer-only
contexts are forbidden in supplier conversations even if a historical row was
inserted incorrectly; internal conversations remain participant-only for reads,
including for same-tenant staff. A resolved customer or supplier interaction is
retained and later activity opens a fresh active conversation linked to that
history.

The aggregate commands `create_customer_support_request`,
`create_staff_support_conversation`,
`create_staff_internal_conversation`,
`open_whatsapp_support_conversation` and
`set_conversation_primary_context` own their complete graph changes in one
transaction. Their operation keys are scoped to actor and payload and retain a
durable receipt, so retry after a lost acknowledgement returns the committed
conversation instead of duplicating it. Direct staff chats serialize on the
canonical pair and reuse only an exact active two-person graph; groups persist
immutable `conversations.is_group`, including a group with one invitee. Staff
support fails closed unless a customer thread has an active same-tenant Auth
recipient; supplier support never receives a customer identity. Authenticated
clients cannot directly insert conversation or context rows. Context links are
append-only audit history with at most one primary row; selecting or clearing
the primary context updates the scalar conversation projection atomically and
never deletes an old link. Reopening an already accepted WhatsApp case
preserves the original `accepted_by` and matching `accepted_at` pair.

The primary context ledger is also the authority during legacy reconciliation.
If a retained primary row exists, it projects back to
`conversations.context_type/context_id`; only a conversation with no primary
may promote its exact complete scalar pair or append that pair with no invented
actor. Other non-primary rows remain uninterpreted history, and reconciliation
restores the conversation's original `updated_at` because a repair is not a
business event. If that scalar references an entity that no longer exists in
any tenant, the repair first copies its exact conversation, tenant, type, ID and
original timestamp into owner-written append-only
`messaging_context_projection_reconciliation_audit`, then clears the invalid
active projection without inventing a ledger row. Its UUIDs are durable
snapshots without cascading foreign keys, so that evidence survives later
tenant, conversation, or entity purges. The service role may inspect this
evidence but cannot insert, update or delete it. Cross-tenant references to an
entity that still exists abort, and a capability-invalid context type aborts
even when its target has disappeared; neither is classified as deleted history.
Deferred constraint triggers on both
representations then require null scalar plus no primary, or one exact
same-tenant primary match, at transaction commit. This permits the canonical
atomic context command while a partial or one-sided direct write fails closed.

Legacy supplier conversations are reconciled before the stricter recipient
projection becomes authoritative. A customer-only participant edge is first
copied into service-only append-only
`messaging_participant_reconciliation_audit`, including its original role,
join/read evidence, reason and migration version, and only then removed. The
conversation, messages, contexts, provider binding and remaining staff graph
are untouched; the migration aborts unless the read-back invariant is zero.
Admin account removal also preserves messaging authorship: if any global
conversation, participant, context, message, attachment, command receipt or
reconciliation audit references the Auth user, the requested tenant membership
is deactivated instead of nulling history or deleting Auth. Global Auth is
banned only when no other active staff, customer or worker membership remains.

Customer-account context is fail-closed at the read-model boundary. The public
chat currently advertises only customer-authorized job and invoice summaries;
an order or bicycle context is not rendered as a detail panel merely because a
conversation row carries that type. A future bicycle reader must consume the
canonical `bikes` plus `bike_profiles` projection and remain read-only. It may
not introduce a chat-local bicycle snapshot, technical profile, diagnosis or
workshop mutation path.

Shared-support unread projection includes authorized same-tenant staff even
when they are not stored as explicit participants; internal unread remains
participant-only. Message inserts canonicalize the tenant from the parent and
the API-private timestamp trigger updates only that exact parent, so a customer
or ordinary internal member can send without needing conversation-update
privileges. Participant label lookup is authenticated and limited to users who
share an already readable conversation graph; it is not an employee/customer
directory and never exposes an email-derived fallback name. The generic
`public.set_config` wrapper is unavailable to API roles, preventing callers
from minting messaging/workshop session capabilities.

That boundary is enforced against the complete effective function ACL, not
only the familiar `anon`, `authenticated` and `service_role` names: hosted
default-privilege grantees are removed dynamically as well. The legacy generic
session wrapper, product-import wrapper, ad-hoc task helper and invoice stock
consume/restore helpers remain installed only for owner-controlled SQL and
trigger compatibility. Employee product stock imports use only the
tenant-scoped, idempotent and auditable `apply_product_import_stock` command;
anonymous execution remains forbidden.

Expense accounting compatibility functions follow the same boundary. Their
original journal implementations and four untraced helpers remain owner-only
for triggers and recovery. The authenticated rebuild and total-recalculation
wrappers first resolve the expense tenant and reject a foreign UUID; the four
create/delete names are service/trigger-only. A mutable expense number never
identifies a journal without the same tenant, while UUID/source-document
cleanup remains available after the source row has disappeared. Product imports expose
only `ProductImportService` and `apply_product_import_stock`; the routed Smart
Import action and direct product writer were retired rather than relying on the
legacy generic session capability.

The production-only `codex_test_runner` identity is a sealed diagnostic reader,
not an application role: it is `NOLOGIN`, has no password, inheritable or
settable memberships, privileged role attributes, mutation grants, explicit
routine execution or future-function default grant. Existing table `SELECT`
evidence is preserved. Supabase PostgreSQL 17 may retain one platform-owned
administrative edge to `postgres`; it is accepted only with both `SET=false`
and `INHERIT=false`, so it cannot assume or inherit the diagnostic identity.
Where old routines still expose `EXECUTE` to PostgreSQL `PUBLIC`, that additive
privilege is documented as unreachable through this sealed identity and must be
retired only through a separate per-routine allowlist audit; it is not a reason
to broaden or guess API grants here.

Conversation cleanup is similarly non-destructive. `delete_conversation` is a
retired RPC with no client/API execution grant. Authorized same-tenant support
staff, or an admin participant in an internal thread, use the idempotent
`archive_conversation` command; it writes `status = resolved`, immutable
`resolved_at` / `resolved_by` evidence and one system resolution event while
retaining messages, participants, contexts, WhatsApp receipts and every linked
workshop/accounting record. Customers cannot archive a shared support trail,
and a resolved conversation cannot be silently reopened by a direct row write.
Archival also closes the write boundary: authenticated staff/customers cannot
append text or action cards, reserve a new attachment, or finalize a still
reserved upload in that conversation. A retry for an attachment that was
already atomically published may return its existing receipt, but creates no
new message.

A service webhook has one narrow terminal exception for evidence retention.
An authenticated Meta inbound message with an immutable external ID may be
appended to its already resolved WhatsApp conversation so the provider event
is not discarded; it does not change `status`, reopen actions, or permit an
outbound send. Inbound media continues through the private attachment registry
and attaches only to that provider message. Client-originated and service
outbound messages remain rejected, and a later customer interaction that needs
operational handling must begin a new active conversation rather than reviving
the archived record.

Messaging attachments use a separate private evidence boundary. A client may
only reserve a bounded MIME/extension/size tuple for an open conversation it
may write, upload the exact PII-free
`tenant/conversation/attachment.extension` object, and publish it through the
atomic attachment command after the stored size and MIME are verified. Message
rows and exports retain the immutable attachment ID/bucket/path, never a public
or signed URL. A five-minute signed URL is a runtime projection after the user
again proves message visibility; previews regenerate it when opened/retried and
must never copy it into `app_files.metadata`. WhatsApp outbound delivery returns
success only when both the local durable message ID and Meta external message
ID exist. Network or post-provider persistence ambiguity remains an explicit
non-retryable `outcome_unknown` bubble until realtime evidence reconciles it;
the UI cannot open a manual WhatsApp fallback or discard its private bytes.
WhatsApp inbound media is ingested first and
then hydrated into the same private registry; retries repair a committed
registry-to-message reference instead of creating a second attachment. Legacy
public `vinabike-assets/chat` and `whatsapp-media` paths are bounded one-shot
migration input. Referenced bytes receive a private attachment receipt;
unreferenced bytes receive a byte-identical hash-addressed private quarantine
copy and a no-PII durable receipt before any public deletion. Arbitrary external
URLs are never auto-fetched or auto-rendered. Failed and stale reservations are
marked, and their bytes are reclaimed through the Storage API without deleting
the retained audit row.

- `component` means the customer left only the loose component (for example a
  wheel to build or convert to tubular). It is not merely a label for a part being repaired
  on a bicycle, and component-intake rows must not inflate bicycle counts.
- billable bicycle service and billable component service have different
  intake invariants: the former requires an active bicycle owned by the same
  customer and tenant; the latter requires an active tenant component subject
  or an explicit manual description and must not create a fictitious
  `mechanic_job_bikes` row.
- a walk-in quotation may validly have `intake_kind = unspecified`: proposed
  products/services are planning rows only and create no invoice, stock
  movement, revenue, IVA, receivable, COGS, or payment entry.
- the quotation workflow has two explicit customer-facing projections. A row
  with `intake_kind = bike` is `Servicio · Presupuesto`: the bicycle, ficha,
  diagnosis and proposed lines stay on the same job, while invoice, tax, stock,
  receivable and accounting remain absent until approval/conversion. A row
  without bicycle custody is `Cotización`. The database retains the compatible
  `job_type = quotation` facade for both so older clients continue treating
  them as non-billable; canonical clients derive the label from both axes.
- a new `Servicio` form defaults to `Presupuestar primero`, while
  `Facturar ahora` explicitly preserves the existing immediate-invoice path.
  This default is never retroactively applied when loading an existing
  billable service. Converting a service budget reuses every persisted
  `mechanic_job_bikes` relationship, preserves every existing line attribution
  and leaves intentional `job_bike_id = NULL` General lines as job-wide work.
  It never asks the worker to replace the received bicycle; only standalone
  Cotización chooses its approved outcome and may assign previously unscoped
  lines to the bicycle selected during conversion.
  A product-only Cotización may become `sale/none` without inventing physical
  intake; otherwise it uses the bicycle/component intake picker. The approved
  `Presupuesto` or `Cotización` chip in the table's existing invoice column is
  split deliberately: its main label opens the canonical job form directly on
  Products and Services, while the minimal right chevron always exposes PDF
  download. An approved proposal adds `Facturar presupuesto` or the matching
  quotation conversion choice in that same secondary menu; the billing choice
  delegates to the idempotent conversion command, while an unapproved proposal
  cannot expose the billing shortcut. Approval is rejected atomically when
  the proposal has no product/service lines. Every newer proposal-status
  result replaces older transient feedback, so an earlier approval message
  cannot survive after the proposal has been reopened as pending, conversion
  begins, or the linked invoice route opens.
- billable conversion keeps one enforced invoice relationship:
  `mechanic_jobs.invoice_id -> sales_invoices.id`. Both directions navigate
  that same key (direct from job, reverse lookup from invoice); a duplicate
  writable inverse column is intentionally avoided because it would create a
  second source of truth and break legacy restore/delete clients.
- a linked workshop invoice cannot be deleted directly from Sales. The FK uses
  `ON DELETE RESTRICT` and the former invoice-to-job cascade is retired, so a
  draft invoice can never silently erase its authoritative workshop ficha.
- Removing a workshop job from daily operation is a reversible archive, never
  a physical delete. `set_mechanic_job_archived` requires an authenticated
  active worker, reason and idempotency key; locks the job and linked invoice;
  verifies that items, bicycle links, payments, stock movements and journals
  did not change; and records both `mechanic_job_archive_events` and the shared
  inventory/accounting operation checkpoints. The canonical table exposes
  these rows only through `Trabajos: Eliminados`, including their reason and
  the audited restore action. Invoice correction remains a separate workflow.
  Any eligible cleanup starts from the job and still passes the invoice's
  payment/accounting deletion guards.
- after a service-budget decision leaves `pending`, its
  `mechanic_job_bikes` aggregate (received bikes, ficha and diagnosis) is
  database-immutable until the audited proposal command reopens it. The
  conversion command validates and reuses that frozen graph without an upsert
  and without rewriting `mechanic_job_items.job_bike_id`. The 2026-08-15
  correction removed the former conversion-time NULL-line assignment because
  its cost-rollup trigger attempted to mutate the frozen bike graph and because
  NULL is a valid General scope, not missing data. **Confirmado por el dueño
  el 2026-10-01:** General vale también con una sola bici —lo que el cliente
  compra aparte, que no es de la bici—; ver «General y la factura».
- a `sale/none` row means a real product sale tracked operationally in the same
  workshop table without any bicycle or loose component received. It has no
  diagnosis or service-warranty window and never contributes to bicycle or
  component-intake counts. Its linked invoice remains the sole owner of stock,
  tax, revenue, receivable, partial payments, balance, and journals.
- `mechanic_job_mode_view` derives effective quotation expiry from
  `quotation_valid_until`; the clock does not mutate pending rows in the
  background. Status changes use the audited quotation command.
- quotation lines are customer-facing gross prices. Before conversion,
  `recalculate_mechanic_job_costs` always keeps the job as `no_tax`, stores
  `tax_amount = 0`, and subtracts only the explicit discount. Once an invoice
  exists, that function updates operational parts/labour rollups only: the
  invoice and payment terminal remain the exclusive owners of tax treatment,
  IVA and financial totals.
- approval captures `mechanic_job_quotation_content_snapshot`, including the
  exact line IDs and commercial fields, inside the append-only approval event
  with a reproducible hash. Approved quotation content and lines are immutable;
  a revision must first return to `pending` through the reasoned status RPC and
  then receive a new approval snapshot.
- an approved quotation converts the same familiar table row atomically to
  bicycle service, component service, or (only when every line is a catalog
  product) `sale/none`. The command validates the selected physical object or
  the absence of one, preserves the quotation snapshot in
  `mechanic_job_mode_events`, and creates exactly one linked draft invoice in
  the same transaction. The sale outcome never creates a bicycle, component,
  diagnosis capacity, stock movement, tax entry or journal outside that invoice.
- conversion keeps the original quote narrative on `mechanic_jobs`. When its
  new first physical `mechanic_job_bikes` row is still empty, the form hydrates
  those empty request/diagnosis/work/notes fields from the job-level narrative;
  any nonempty bicycle-specific value always wins. This keeps the approved
  diagnosis visible without inventing a second durable store.
- the same continuity applies before first save: changing an unsaved quotation
  or component draft to bicycle service copies each nonempty standalone
  request/diagnosis/work/notes value into the empty first bicycle tab, never
  overwriting text already entered for that bicycle.
- conversion re-verifies the current commercial snapshot against the latest
  approved event before it can commit. The resulting service remains normally
  editable for later diagnosis or authorized additions; the accepted proposal
  stays immutable as historical evidence instead of freezing day-to-day work.
- canonical clients never perform direct cross-workflow or quotation-status
  writes: the five-mode selector is creation-only on every shared form host,
  and table actions call the audited status/conversion commands. During the
  rollout of migration 030, a narrowly bounded compatibility bridge accepts an
  older client's status-only quotation update and its already-approved
  conversion only when every non-mode field is unchanged, the accepted
  commercial snapshot still matches and intake is resolved. Unsafe,
  unapproved, expired-without-reason or drifted writes fail at the row boundary,
  and every accepted legacy transition is appended to the same event ledger.
- migration 030 defines every replacement function before requesting the short
  DDL window. Only its final constraint/trigger swap uses
  `ACCESS EXCLUSIVE NOWAIT` with `lock_timeout = 750ms` and
  `statement_timeout = 20s`; any concurrent reader/writer makes the transaction
  abort instead of queueing and freezing the workshop. The data repair is not
  embedded in that window.
- `create_billable_invoice_from_mechanic_job` is the safe workshop invoice
  entrypoint. Quotations, unresolved service intake, and undecided warranties
  are rejected. The linked invoice remains the exclusive owner of stock,
  revenue, IVA, receivable, COGS and payment posting. The historical
  `create_invoice_from_mechanic_job` RPC delegates to that same guard; its
  private invoice builder is not executable by app roles.
- `mechanic_job_mode_events` is append-only and records classification,
  quotation decisions and conversion receipts. A lost client response is safe:
  same-key replay returns the receipt, and a fresh-key retry against an already
  converted target returns the committed invoice without duplicating it. A
  same-key request whose job, event type, or payload differs is rejected.
- retroactive classification is deliberately conservative. Existing graph
  links determine bicycle/component intake; a narrow wheel-only rule requires
  explicit evidence that the loose object was received, left, or will be
  collected. A mere wheel/tire repair description is not evidence. Everything else stays
  `mode_needs_review = true` rather than inventing a bicycle or component.
- release-candidate rows that remain `mode_needs_review = true` expose one
  compact `Revisar modo` action in the existing table/overflow surfaces. It
  calls the idempotent `classify_mechanic_job_intake` command, restricts bicycle
  choices to active bicycles owned by the job customer, accepts only an active
  same-tenant component subject or a manual component description, and records
  the actor, reason and immutable classification event. The command never
  creates or changes an invoice, payment, stock movement or journal entry.
- product-only historical ambiguity is not enough to infer a sale. The sibling
  `classify_mechanic_job_as_sale` command accepts only a reviewed service with
  no physical anchors and proven product lines, appends the same immutable mode
  receipt, and leaves invoice/payment/stock/journal evidence unchanged.
- the classification coordinator creates one operation key per semantic
  attempt and retains it across transport-error readback and the only safe RPC
  replay. If neither the receipt nor authoritative job readback proves the
  result, the UI retains an explicit outcome-unknown state and that same key;
  it never reports a false rollback or starts a fresh blind attempt.
- every historical mode-classification, review, and baseline event is bounded
  by the immutable `2026-07-16 05:15:00+00` cutoff exposed through the private
  `mechanic_job_mode_backfill_eligible` predicate. Reapplying the canonical
  schema must never advance that timestamp or sweep newer jobs into history.
- only quote-like legacy service rows with a draft invoice and exactly zero
  payments, invoice-owned stock movements, and invoice-owned journals may have
  that invoice detached. The invoice row is preserved as cancelled, the
  immutable event records the safety proof, and no stock/journal is produced;
  ambiguous or financially active rows are never repaired by inference.
- migration 035 is the only quotation normalization in this hardening slice.
  It acquires `SHARE ROW EXCLUSIVE NOWAIT` with a 12-second statement limit, so
  reads stay available and an active writer causes a clean abort. It accepts
  only the frozen `PG-00468` tenant/job/line fingerprint, updates one row,
  appends immutable evidence and runs a global quotation postflight. Zero
  candidates is replay-safe; any different candidate aborts. It never creates
  or replays invoice, payment, stock movement, or journal effects, and leaves
  `PG-00455` unchanged.
- migration 050 stops correlating manual online-payment children through
  wall-clock `created_at` ranges. It resolves the exact deterministic invoice
  and payment operation keys and aborts the complete parent transaction if a
  required child is absent or incomplete, so a backwards clock correction
  cannot leave a committed but disconnected trace graph.
- migration 060 replaces only `sync_invoice_items_to_job`. Missing/blank/null
  invoice `job_bike_id` preserves the same stable job item's physical
  attribution; an explicit ID must belong to the same job/tenant. The migration
  contains no backfill and does not rewrite historical invoice JSON or job
  items merely by being installed.
- migration 070 replaces the service-warranty source view, registration and
  decision RPCs, shared sync/billable commands, and adds payment/commercial
  row guards. It uses canonical `intake_kind` rather than `bike_id`/`subject_id`
  heuristics, rejects stale cross-source form objects and operation-key
  collisions, and contains no historical data update or install-time financial
  effect. An existing invoice is locked before its job, then the preflight
  tenant/invoice link is revalidated, matching payment posting and preventing
  the inverse-lock deadlock. Payment validates the shared commercial snapshot
  while holding invoice then job. A paid/part-paid invoice, both commercial
  mirrors, its payments, inventory and journals are exact sync no-ops; legacy
  technical metadata is never rewritten as an implicit backfill.
- migration 080 creates the append-only status-transition receipt ledger and
  the exact-key `transition_mechanic_job_status` command. The server owns
  `status`, `status_id`, `status_updated_at`, lifecycle timestamps and the
  invoice-before-job lock order. It contains no business backfill; a paid
  normal service may still advance operationally, while a covered warranty
  with payment evidence fails before any posting or reversal trigger runs.
- migration 090 completes ordinary service/component nested invoice trace roots
  inside the same transaction and restores the exact parent frame. Covered-
  warranty roots remain deferred to their explicit stock/cost finalizer. It
  changes trigger logic only: no business rows, stock, journals or historical
  traces are backfilled on installation.
- an expired quotation can be approved outside its validity window only with a
  recorded reason. Conversion remains coherent: it accepts a timely approval
  or the latest audited late-approval event with that explicit reason, never a
  bare status flip with no approval evidence.
- a standalone `Cotización` is also listed in Ventas › Cotizaciones
  (2026-11-02, `20261102100000`: the owner asked that every quote registered
  in the shop as a job land in the same list as the site's). The inbox only
  reads it: `customer_quote_inbox_v1` projects `workflow_kind = quotation`
  without bicycle intake (and a job whose `converted_to_billable` event came
  from such a quotation) onto the inbox states — pending without lines →
  por confirmar, pending with lines → oferta enviada, pending past
  `quotation_valid_until` or stored `expired` → vencida, approved or converted
  → aceptada, rejected → rechazada. Lines, PDF, approval and conversion stay
  this module's audited commands; the inbox opens the job through
  `/taller/pegas?job=<id>` (its detail pane) or `/taller/pegas/:id`. A
  bike-backed `Servicio · Presupuesto` is not listed: it is the repair approval
  of a received bicycle, the normal first step of almost every service, and it
  stays in Trabajos. Deleted and archived jobs are never listed.

## Buscar en los trabajos cargados (2026-12-19)

La tabla y la lista usan `JobRowSearch.matchesJob` sobre los campos disponibles
del cliente, la solicitud, las bicicletas vinculadas y las líneas. Cada palabra
debe aparecer en el mismo trabajo y puede estar en otro campo. El nombre del
cliente y la marca de una segunda bici sirven juntos. `RowSearch` comparte el
plegado de tildes y ñ con los directorios y admite teléfono o RUT compactos.
La búsqueda sigue respetando el estado y los demás filtros de la vista. Ningún
campo requiere otra lectura de la base. Esta regla de texto local tampoco
decide compatibilidad de repuestos.

## Productos y Servicios por página (2026-12-19)

`ProductListPage` envía los filtros y términos de `CatalogQuery` a
`inventory_catalog_page_v1(jsonb)`. La función usa la sesión y las políticas
de lectura del taller. En una misma lectura devuelve la página, sus piezas,
el total filtrado y los contadores. El orden se desempata por identificador.
Sólo «Marcar todo» pide todos los identificadores del filtro.

El stock de un juego se filtra y se ordena por juegos completos. Para costo
y alertas cada pieza física cuenta una vez en lugar de su juego. El contador
de servicios sin perfil abarca también los inactivos antes de filtrar.
La página escucha los avisos de productos, composición, categorías, marcas
del taller y asignaciones de perfiles. Una carga masiva agrupa los avisos
y la pestaña oculta espera a que se vuelva a abrir. La edición masiva pide
el catálogo al abrirse. Si falta la función, `CatalogQuery.filter` conserva la lectura local
con las cantidades de todas las piezas en una sola consulta adicional.

## Facturas de venta y Clientes por página (2026-12-19)

`sales_invoice_page_v1(jsonb)` entrega encabezados y cuatro cifras sobre
todo el filtro. Al abrir una factura se pide el documento con sus líneas.
Activas excluye anuladas. El filtro Vencidas usa el estado guardado. La
tarjeta «Vencidos hoy» acumula saldos vencidos antes del instante de la
consulta, incluso los de días anteriores. Los próximos 30 días abarcan
720 horas y excluyen ambos extremos.

`customer_directory_page_v1(jsonb)` devuelve la página del directorio, las
coincidencias en otras vistas y las cifras globales, incluida la deuda sin
cliente. Una prueba da actividad. Para visitas y trabajos abiertos rige
`mechanic_job_is_test_fixture_internal`. Ambas lecturas respetan la sesión,
el taller y RLS. El auxiliar con privilegios de propietario sólo clasifica
los textos que recibe. Clientes escucha cambios de fichas, bicicletas,
trabajos, sus bicicletas, estados y facturas. La migración 20261220030000
añade únicamente los avisos que faltaban en `bikes`.

## Borrar un cliente no se lleva sus bicis ni sus trabajos (2026-10-03)

`bikes.customer_id` y `mechanic_jobs.customer_id` borran en cascada: eliminar
el cliente borraba su historial del taller entero, y la lista de clientes
antigua ofrecía «Eliminar» en cada fila. Desde la migración `20261003220000`
la base lo impide con `trg_guard_customer_delete_activity` (BEFORE DELETE en
`customers`): si el cliente tiene una bici, un trabajo (también uno con
`deleted_at`), un vehículo, una factura o un pedido, el borrado falla con
`customer_has_activity` (23503). Revisar y borrar en dos consultas dejaba una
ventana en la que una bici recién agregada se iba en la cascada; el disparador
corre con la fila del cliente ya bloqueada y no la tiene. Borrar una empresa
sigue en cascada (`pg_trigger_depth() > 1`). En la app, «Eliminar cliente»
sólo aparece en la página de un cliente sin nada (`canonical-ui-surfaces.md`,
«Client page»). Contrato y prueba de la carrera:
`docs/development/AGENT_DATABASE_CONTRACT.md` («Borrar un cliente borra sus
bicis y sus trabajos»); pgTAP `supabase/tests/customer_delete_activity_guard.sql`.
