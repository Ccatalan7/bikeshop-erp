# La entrega y la garantía

El registro de entrega, el comprobante y la garantía de un servicio.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

## Delivery and service-warranty ledger (2026-07-15)

- `mechanic_jobs.delivered_at` remains a current-state compatibility mirror for
  Activos/Entregados filtering. Historical delivery truth now lives in
  append-only `mechanic_job_delivery_events`, written from the database clock
  with the authenticated actor.
- the first delivery freezes the service-warranty window of the shop's policy
  (45 days for the work and 6 months for new parts since 2026-12-23,
  20261224020000; it was 14 days and 2 months). It is set in Taller › Avisos y
  garantía and a delivery keeps the one it was given. Moving away from
  Entregado does not delete it, and a later delivery appends a re-delivery event
  without resetting the window. Explicit extensions append a reasoned event.
- historical delivery transitions are backfilled from
  `mechanic_job_timeline`; currently delivered jobs with missing timeline data
  receive a conservative current-snapshot event. Multiple legacy deliveries
  are marked ambiguous and never auto-reset the warranty.
- a warranty job is linked to its original work by append-only
  `mechanic_job_warranty_claim_events`. Eligibility is snapshotted at claim
  registration; accepting an expired/unknown claim and every rejection require
  a reason. `warranty_outcome` remains a guarded compatibility mirror.
- `mechanic_job_service_warranty_view` and
  `mechanic_job_warranty_claims_view` are the only UI read models for warranty
  state. The table and calendar show that state inside the existing status
  surface, and the form uses the same source/eligibility contract in routed and
  embedded hosts.
- **The part keeps its own, longer term (2027-01-01, 20270101030517).** The view also gives
  `parts_warranty_open_until`: until when the shop answers for the parts it installed, from the
  delivery document, null when it installed none or the term is over. The table, the calendar,
  the claim form and the job card Claude reads say it once the work's term is over. Until then
  65 deliveries read «Venció» while the customer's paper still covered the part. Eligibility
  (`within_window`) still looks only at the work: the base cannot know what failed.
- the jobs list reads only the state columns of the warranty view (state,
  start, expiry, days left) for its jobs, by tenant and in pages of 100 ids.
  One `in.(…)` with every job (~560 ids, a 26 kB URL) was refused with 400
  and the list showed no warranty at all until 2026-10-31. A claim reads its
  full source by id.
- customer-owned form state is isolated: changing the customer on an unsaved
  job clears the previously selected bike, component, original warranty job,
  decision and reason before loading the new customer's eligible sources.
- changing the original source on an unsaved warranty with source-scoped
  diagnosis, ficha edits or lines requires explicit confirmation. Commercial
  lines move to General before the old physical tab is removed; diagnosis is
  intentionally discarded because it belongs to the replaced bicycle/object.
- invoice ownership does not change. A covered claim uses its linked
  zero-customer-value invoice as the only inventory/accounting document. On
  completion it consumes products and posts debit `5115 Garantías de Servicio
  Técnico` / credit `1105 Inventarios` at catalog cost, with no revenue, IVA,
  receivable, or payment. Reopening or changing coverage reverses through the
  same invoice-owned path before any billable draft is rebuilt.
- a warranty decision locks the linked invoice before checking financial
  history. Paid status, positive `paid_amount`, or any active payment rejects
  entering or leaving `covered`; an already-`not_covered` paid row may append
  the same operational classification without rewriting the exact invoice,
  payments, stock movements or journals. Financial reversal/refund remains an
  invoice-panel action.
- the job form verifies active `sales_payments` directly instead of trusting
  only invoice mirrors, both when loading and immediately before a save. Every
  persisted job with a paid/part-paid linked invoice, or whose linked payment
  state cannot be read reliably, keeps diagnosis, bicycle ficha and
  non-lifecycle operational fields editable but freezes the physical object,
  products/services, prices, discount, totals, line deletion and generic
  mutable job-to-invoice projection. The protected save still invokes the
  migration-070 branch, which is an exact commercial no-op after financial
  history so it cannot silently backfill legacy workshop metadata. Its narrow header
  update omits `status`,
  `status_id`, `diagnostic_sent_at`, `started_at`, `completed_at` and
  `delivered_at` instead of resending equal values, because PostgreSQL
  `UPDATE OF` lifecycle triggers fire whenever those columns are present and
  can post or reverse invoice, stock and journal effects. Bicycle memory is
  reconciled only after the authoritative warranty/invoice phase. This generic
  fail-closed client guard complements the database-owned warranty decision
  contract, whose `covered` action retains its additional payment rejection.
- the legacy warranty backfill preserves known outcomes but does not guess the
  original job or replay historical inventory/accounting when evidence is
  incomplete.

## Comprobante de entrega y garantía, y la cuenta del cliente (2026-11-04)

- **La política es de la tienda y se congela en la entrega.**
  `workshop_warranty_policy_v1(tenant)` lee `workshop_service_warranty_days`
  y `workshop_parts_warranty_months` de `company_settings` (45 días y 6 meses
  desde el 2026-12-23, 20261224020000; antes 14 y 2); la
  primera entrega guarda los dos en su evento
  (`parts_warranty_months_snapshot`, `parts_warranty_expires_at`). Cambiar la
  política no toca lo ya entregado. Se cambia en Taller › Avisos y garantía
  (`update_workshop_customer_notice_settings_v1`, 20261105130000: servicio de
  0 a 365 días, repuestos de 0 a 24 meses, sólo quien edita la configuración
  de la tienda); las excepciones por trabajo siguen siendo `warranty_extended`.
- **El comprobante es una foto, no una vista.** La primera entrega crea una
  fila en `mechanic_job_delivery_documents` (una por trabajo, ligada al
  evento) con `snapshot`: cliente, bicis, lo pedido, el diagnóstico, lo hecho,
  cada línea sin precio (`service`, `part`, `other`) y lo que quedó para más
  adelante. Lo que sale al cliente es su proyección, sin las notas («Los
  papeles que recibe el cliente»). Nadie la escribe a mano:
  la crea el disparador de la entrega, o `ensure_job_delivery_document_v1` si
  la entrega es anterior o el disparador falló. Una venta (`workflow_kind =
  sale`) no abre garantía de taller ni comprobante; cualquier otro modo sí,
  también `quotation`. El ERP ofrece el botón con la misma regla
  (`DeliveryDocumentPolicy.offersDeliveryDocument`, ficha y menú de la tabla).
  **Corrección del 2026-11-06:** hasta la 1.0.48 ese botón también excluía
  `quotation` y escondía el comprobante de todo trabajo entregado que seguía
  en «Presupuestar primero», sin facturar (31 de 108 entregas de los 60 días
  anteriores ocurrieron así); la base sí lo armaba. La garantía del servicio
  que se muestra es la vigente (una extensión la cambia); la de repuestos, la
  del comprobante, y sólo cuando el trabajo instaló repuestos.
- **Una entrega deshecha no es la primera (20261222080000, 2026-12-21).**
  `mechanic_job_standing_deliveries` son las entregas cuyo movimiento sigue en
  pie (`mechanic_job_standing_moves`). De ahí leen la garantía
  (`mechanic_job_service_warranty_view`), los avisos, la reseña, el plan de
  Sigue, las tareas y los reclamos de garantía. Mientras el trabajo no se
  entregue de nuevo no hay comprobante, ni en el taller ni en la cuenta del
  cliente. La entrega de verdad es `delivered`, abre la garantía y rehace esa
  misma fila de `mechanic_job_delivery_documents`; un comprobante en pie no se
  toca. «Lista para retirar» omitida como `already_delivered` se rearma si el
  trabajo vuelve a estar listo. Deshacer puede rearmar un aviso que calló,
  nunca crear uno. `mechanic_job_delivery_events` sigue siendo append-only.
- **La cuenta del cliente queda con su ficha del taller** por un único paso,
  `link_portal_account_to_customer_internal` (20261105010000): archiva la ficha
  vacía que el portal le dejó a la cuenta (nunca una con historial: trabajos,
  facturas, pedidos, bicis, cotizaciones y otras 8 tablas), copia sus
  direcciones, y la ficha del taller toma la cuenta y el correo (el anterior va
  a las notas). La guardia `guard_customer_identity_update` sólo lo deja pasar
  con la marca de transacción `vinabike.portal_claim_relink` que pone ese paso.
  Lo llaman el QR (`claim_customer_portal_code_v1`: código del comprobante o
  de la recepción y teléfono que calce con la ficha), el teléfono confirmado
  por WhatsApp (`confirm_customer_phone_verification_v1`, cuando una sola
  ficha sin cuenta tiene ese número) y, al revés, la entrada al portal
  (`customer_portal_phone_state_v1`) cuando el taller creó la ficha después de
  que la cuenta confirmó su teléfono. El correo confirmado liga en
  `provision_current_public_store_customer` (único por tienda).
- **Lo que el cliente ve en su cuenta** sale de
  `list_my_workshop_jobs_v1`, `list_my_bikes_v1` (20261217230000),
  `list_my_job_delivery_documents_v1` y `list_my_sales_invoices_v1`: sólo lo
  suyo, sin precios internos ni notas. Del trabajo, su estado, sus fechas, el
  total y qué se le hace (`work`), esto último recién cuando ya se le dijo. La
  fila de un trabajo o de una bicicleta la lee sólo quien trabaja en la tienda
  (20261217231000): algo nuevo que mostrarle al cliente entra en su función.

### Los papeles que recibe el cliente (2026-12-17, 20261217230000)

El diseño de los tres papeles, la recepción con sus condiciones y cómo se acepta están
en [`documentos-para-el-cliente.md`](documentos-para-el-cliente.md) (2026-12-23). Aquí
queda qué dato de cada trabajo entra en ellos.

El PDF del presupuesto, el comprobante de entrega, los correos y «Mi cuenta»
imprimían lo que el taller escribió para sí mismo: el texto de la ficha del
repuesto, como viene en la caja, y las notas de «Lo que pidió», «Diagnóstico» y
«Trabajo realizado», que a veces son un recado entre mecánicos. Tres de cada
cuatro comprobantes llevaban alguna.

- **Un solo nombre para cada cosa** (`job_line_paper_name_internal`). Un repuesto
  se llama como su necesidad de compra (`stock_needs.label`: «Cámara 29, válvula
  auto»), sin abreviar, y su marca va aparte, si es una marca («Genérico» no lo
  es). Una ficha unida a otra se llama como la que quedó. Sin necesidad se lee el
  texto, sólo si los dos parten por la misma palabra: un adaptador de disco no es
  un disco. Lo escrito a mano no se adivina.
- **Las líneas son las del mensaje** (`job_paper_lines_internal` sobre
  `job_quote_lines_internal`): mismo lado («Adelante y atrás»), mismo motivo
  del diagnóstico («Frena poco»), lo de seguridad primero. Dos frenos son uno
  adelante y otro atrás, no «× 2»; el precio de cada uno sólo cuando son varios
  iguales (`5 × $500`).
- **Lo que quedó para más adelante** (`job_paper_later_internal`), en los dos
  papeles: sólo lo que el cliente ya sabía, porque iba en un presupuesto enviado,
  lo había aprobado o dijo que no. Lo que nadie le ofreció se lo dice una persona
  al retirar («Hoy»). En el presupuesto lleva su precio y nunca suma al total.
  Desde el 2026-12-22 trae además lo que el taller dejó para después al elegir el
  esencial o el recomendado (`quote_waiting_paper_internal`, `20261223100000`): en el
  presupuesto siempre, porque ahí es donde se le ofrece, y en el comprobante sólo si iba
  en uno enviado. Un repuesto sin elegir va sin precio, y el piñón que se cambia si salta
  con la cadena nueva lo dice.
- **Ninguna nota sale**, tampoco en los comprobantes ya entregados: el registro
  guarda todo y la proyección quita `client_request`, `diagnosis`,
  `work_performed`, `work_requested` y el texto de la ficha (`catalog_name`). Los
  ya entregados cuyo trabajo sigue con las mismas líneas toman el nombre nuevo, y
  cada una guarda cómo decía (`before`).
- **El nombre del papel no es la identidad de la línea.** Si un presupuesto
  cambió desde que se envió (`mechanic_job_quote_content_hash_internal`,
  `mechanic_job_quote_diff_internal`) se decide por `catalog_name` y `position`,
  el texto de la ficha y el orden en que se anotó. Comparando por el nombre que
  ve el cliente, cambiar una palabra del papel haría ver como cambiados todos los
  presupuestos ya enviados. Esas dos claves no salen del taller
  (`workshop_notice_document_v1` las quita).
- **Saber si cambió es una lectura liviana** (`job_quote_compare_internal`: las
  líneas, el descuento y el total). La tabla de trabajos lo pregunta por todos a
  la vez; el papel entero se arma sólo para decir qué cambió.
- Prueba: `supabase/tests/papers_say_it_plainly.sql`. Vuelta atrás:
  `rollback_20261217230000_papers_say_it_plainly.sql`, después de volver a la
  tienda anterior.
