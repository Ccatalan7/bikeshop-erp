# Supplier relationship domain

Status: canonical architecture and migration contract.

This module owns the relationship with an external counterparty. It is not a
purchase-invoice list with extra contact fields, and it is not an accounting
subledger. It must represent a bicycle-parts vendor, carrier, digital service,
utility, landlord, public authority, professional, or portal-only resource
without forcing them through one form or one commercial type.

## 1. Ownership

The dependency direction is:

1. `external_parties` owns durable identity.
2. `suppliers` owns the tenant's relationship with that party.
3. roles, capabilities, and tags describe the relationship without being
   mutually exclusive.
4. `supplier_engagements` owns a concrete contract, service account,
   subscription, lease, utility account, tax obligation, or portal; its
   versions own terms that change over time.
5. accounting policies and rules own suggestions for a particular effective
   context. They never own a posted journal.
6. source documents and their normalized lines own the transaction facts.
7. accounting/tax read models publish posted results back to the supplier
   workspace.

The supplier UI may launch a canonical purchase, expense, payment, contract,
or accounting workflow. It must not calculate a competing balance, mutate a
posted journal, or rewrite historical classifications when a relationship is
edited.

Every supplier mutation has one command owner. The profile command creates or
updates durable identity and relationship fields with an operation ID and
optimistic version. Quick-create surfaces in a purchase invoice or expense are
adapters to that same command: they create an unclassified `other` party with
neutral `no_tax` posture and never infer IVA, role, or accounting behavior from
the screen that launched them. A lost acknowledgement retains the exact
operation ID until the matching command succeeds. OCR-template maintenance is
a separate narrow command that updates only `ocr_template`, also with retained
operation ID and expected `updated_at`; it never resubmits a partial legacy
supplier row or clears classifications. Hard delete is not a general client
operation; ordinary retirement changes relationship status through the profile
command.

## 2. Classification is multidimensional internally, guided operationally

A single `SupplierType` cannot describe geography, commercial position, and
business nature at once. The canonical classification has separate axes:

- identity kind: organization, person, public authority, or other;
- relationship roles: seller of goods, service provider, carrier, landlord,
  public authority, creditor, digital resource, and future tenant-defined
  roles;
- capabilities: inventory supply, workshop consumption, recurring billing,
  portal access, tax documents, logistics, and other observable abilities;
- operational tags: bicycle, workshop, logistics, digital, facilities,
  taxes, marketing, and tenant vocabulary;
- engagement kind: the concrete contract or account through which the
  relationship operates;
- operational nature: the typed purpose suggested for a particular
  transaction or line;
- accounting treatment: effective accounts, tax posture, and other defaults
  proposed by a versioned policy.

Roles, capabilities, tags, engagements, and policies are all many-valued
storage and audit facts. A supplier may sell parts and charge freight, or host
several utilities at different sites. That normalization is not the operator's
form model: the editor starts from one explained operational relationship and
maps it explicitly to compatible internal facts. The mapping is visible and
validated; it is never an unlabelled inference from a supplier name, invoice or
legacy type.

The editor must not expose roles, capabilities and tags as three peer
checklists. Their system vocabularies overlap by design history (for example,
digital, transport, utilities, government and facilities), so independent
selection creates combinations that have no business meaning. The
operator-facing purposes are goods, services, digital services, logistics,
utilities, leasing, public obligations and resource/portal access. A mixed
supplier adds another complete purpose. Each purpose owns only its compatible
subtypes, and a subtype is offered only when its value can be persisted and
read back without changing meaning. System capabilities are derived by the
adapter and system tags that duplicate the purpose are not authored in this
workflow. Tenant-created tags remain optional organizational metadata and
cannot enable behavior.

An `observed` assignment is evidence awaiting review, not a current
classification. It remains visible only in the audit/candidate workflow and
can become `manual` only through the explicit candidate-review command. Saving
identity or already confirmed classifications must neither promote nor close
observed evidence.

The database owns the tenant business date used for every effective role,
capability, tag, engagement, policy, and credential binding. It derives that
civil date from `tenants.timezone` and publishes it with the supplier profile;
clients never substitute the device, browser, or PostgreSQL session date.
Read surfaces resolve the version effective on that business date. An append
writer instead starts from the latest authored version, including a future
one, and requires an explicit later civil `effective_from`; otherwise a second
edit on the same day can collide with or conceal already scheduled history.

The legacy `suppliers.type` remains readable only during migration. It is not
the owner of new behavior.

### 2.1 The brands a supplier carries (2026-11-03)

Which manufacturers a supplier brings is hard data, not a tag or a note.
`supplier_brands(tenant_id, supplier_id, brand_id)` (20261103090000) relates
the relationship to the catalog brand (`product_brands`) that products, the
store and quotes already use. Shimano is therefore one brand carried by several
suppliers (Andes Industrial as its official representative until 2026-12-31,
Comercial Ciclo, MKR), and functions can join on it.

- `official` marks the brand's official representative. `source` says where
  the assignment came from: `catalog` (the supplier's site or brand list, with
  `evidence.catalog = {url, checked_on, claim}`), `records` (our received or
  paid invoices, or products whose main supplier it is, with
  `evidence.records = {purchase_lines, products, last_purchase}`) or `manual`.
- The guard trigger accepts only brands that are visible to the tenant, active
  and not placeholders (`product_brand_is_placeholder_internal`: genérico, sin
  marca, china, taiwán, aliexpress).
- Commands: `save_supplier_brand_v1` adds a brand, puts a removed one back and
  sets or clears `official`; `remove_supplier_brand_v1` removes softly
  (`removed_at`, `removed_by`). Putting a brand back keeps its original source,
  evidence and `added_at` (20261103100000). Clients have no insert or update
  grant on the table.
- Removing a brand also decides what is bought (20261231630000): the shopping
  list, the offers and the parts a job waits for stop proposing that supplier
  for it, and say why. `supplier_left_brands_internal` is the only owner of
  that question. A distributor that announces an end date is stored with
  `removed_at` in the future: purchases wait for the date, while the reads
  below, which filter `removed_at is null`, drop the brand at once.
- Reads: `supplier_brands_v1` returns a supplier's brands with `purchases`
  (purchase documents, not lines; 20261103110000), `purchase_lines`,
  `last_purchase`, `products` and `logo_url`. `brand_suppliers_v1` returns who
  carries a brand, and `supplier_brand_index_v1` returns every supplier's brand
  names for the directory search. All of them require active tenant membership.
- The nightly rule `refresh_supplier_brands_from_records_all_internal` (cron
  `vinabike_supplier_brands_from_records`, 07:17 UTC) adds missing pairs from
  the records. It never re-adds a removed one: a person's removal wins over the
  evidence.
- The profile shows the `Marcas` tab for a goods vendor (`goods_vendor` that is
  not `observed`) and for any supplier that already has brands.

Guards: `supabase/tests/supplier_brands.sql`,
`test/widgets/supplier_detail_page_test.dart` and
`test/widgets/supplier_list_page_test.dart`.

## 3. Accounting policy is a suggestion, not history

An accounting policy is eligible only when all of the following are true:

- it is active and effective for the transaction date;
- the supplier and, when present, engagement match exactly;
- every required rule has positive evidence;
- one highest-priority policy remains after evaluation; and
- any automatic field fill was explicitly enabled for that policy.

Even then, automatic classification is not automatic posting. The operator
reviews the source facts and the canonical posting command remains the only
writer of journal evidence. Ambiguous, missing, conflicting, or unreadable
evidence stays explicit and blocks an automatic choice.

Every suggestion, acceptance, override, rejection, or exact auto-fill writes
application evidence with snapshots of what was proposed. Later policy edits
never rewrite that evidence or a posted transaction.

Supplier-wide defaults are a last resort. A more specific engagement,
document, or line policy wins because the same counterparty may produce
inventory, freight, services, taxes, or non-expense settlements.

Creating a policy therefore requires an explicit scope: one concrete
engagement, or a consciously confirmed supplier-wide fallback. A version with
no rules is also an explicit decision, never the silent result of an editor
that forgot to carry the previous rule set. Appending a version preserves the
current rules unless the operator changes or removes them deliberately. The
database validates the closed kind/operator/operand shape for every rule; the
client may expose a smaller, friendlier subset but is never the integrity
owner.

This foundation release owns policy configuration, version history, readback,
and decision evidence; it does not yet replace the canonical expense or
purchase posting commands with a policy evaluator. Until a later transaction
slice evaluates one unambiguous policy and records acceptance or override with
the saved document atomically, these criteria are configuration only: no UI
may claim that they classified, auto-filled, or posted an expense or invoice.
Legacy expense templates remain a migration consumer, not proof that the new
policy engine is active.

## 4. Source-document truth

`received_tax_documents` owns issuer, document type, and normalized folio. The
same issuer, type, and folio may be captured only once per tenant. OCR, import,
integration, and manual entry are acquisition methods, not alternate document
owners.

`purchase_invoice_lines` is the normalized line owner. Product identity is
optional: a rent, utility, freight, tax, or service line must remain valid
without inventing a catalog product. Its typed line nature and monetary
snapshots preserve the source even when the supplier profile changes.

Every posted journal entry names its source document, and every relevant
journal line may name the external party plus a typed counterparty context.
The supplier economic projection reads this provenance; it does not recover
ownership by matching labels or amounts.

Taxes paid to a public authority may settle a liability rather than create an
expense or purchase invoice. The supplier workspace must not force that role
through the purchase workflow.

## 5. Credentials are a separate security boundary

Public portal metadata such as the supplier name and navigation URL may support
the corporate browser catalog. Credential metadata — including usernames,
credential keys, exact origins, and engagement bindings — is visible only to
the dedicated credential authority. Neither credential metadata nor secret
material belongs in a general supplier row, cache, read model, log, URL,
suggestion model, or tenant-wide backup projection.

Server-side Vault stores secret bytes. `supplier_credentials` stores only
tenant/supplier metadata and a Vault reference. Client access is available
only through narrow security-definer commands guarded by the explicit supplier
credential permission. Each successful create, rotation, reveal, and delete
writes an append-only access event containing actor and scope but no username
or secret. General supplier reads are secret-free.

A secret is released only for the exact registered HTTPS origin, including its
scheme, host, and effective port. An HTTP page never receives or fills it; a
warning after DOM injection is already too late. Domain suggestions and portal
navigation need metadata only and therefore never trigger a secret read.

The purchasing assistant is another consumer of that same boundary, not a
second credential system. A proven authenticated supplier response may keep
its existing browser session alive with a low-frequency GET scoped to the
current ERP user. If the cookie has already expired, the provider probe may
declare one HTTPS login URL; the headless runner inspects its live form before
requesting any bytes and retries the original catalog question at most once.
An origin mismatch, HTTP form action, CAPTCHA, OTP, extra required field,
authority transition, ambiguous credential binding, or stale live URL fails
closed. Login pages, credentials, cookies, and authenticated body text never
become purchasing evidence.

The assistant's supplier-stock reader (§11.1 and §11.2, 2026-12-13) is a
third consumer and adds no path of its own. It signs in only through
`recoverSupplierPortalSession`, on a login page of the very origin it is
reading: the one the probe declares, else the site's own login link, else the
platform's known path. That function still decides: exact registered HTTPS
origin, an ordinary form, no CAPTCHA or code. The reader navigates only to
registered origins — the website on the supplier's sheet or, for whoever may
manage credentials, the origin of the portal credential (read as metadata
through `get_supplier_credential_status`, never the secret) — and never to
one that arrives in the request. The server learns one fact about the
account, that it exists (`hasAccount`), plus when its key last changed, used
only to decide whether a failed sign-in may be tried again. The headless page
shares the cookie store of the visible ERP browser, so a session a person
opened there is the one it reads with.

**The declared legacy transport (§5.1) also serves this reader (2026-12-13).**
Until that day the exception stayed with the visible browser, on the rule
«nothing unattended posts a secret over HTTP». The result was that the
assistant could never sign in by itself to the portal the workshop buys from
most, which was the very thing the owner had asked for («reusing the
credentials stored in the ERP»), and he said so after hours of work that still
answered «inicia sesión y vuelve a preguntar». The owner had already accepted
that transport for that portal when he declared it; what the reader adds is
only *who presses submit*. So `recoverSupplierPortalSession` takes an optional
`declaredLegacyTransport`: when the login page's only defect is an insecure
form action, the page is one of the declared exact pages and the declaration
resolves to the same registered HTTPS origin, the fill script runs with that
exact destination and those exact pages, and re-checks both against the DOM
before writing. Nothing else is unlocked: a CAPTCHA, a code field, an
undeclared page or a different destination still end in
`interactionRequired`. The August need-search runner does not pass it and
keeps its behaviour. Guards:
`test/unit/supplier_portal_session_recovery_test.dart` (group «un portal con
transporte legacy declarado») and
`test/unit/supplier_store_browser_reader_test.dart` («con la sesión caída
entra por el transporte declarado y lee», «sin esa declaración, el mismo
portal sigue necesitando a una persona»).

The cutover is deliberately staged and may not be collapsed into one migration:

1. release a transition client in which every supplier read and mutation uses
   an explicit secret-free projection, every credential consumer uses the
   narrow service, and browser matching uses an exact registered HTTPS origin;
2. copy every legacy secret to Vault and verify counts without deleting the
   source;
3. enforce the minimum transition-client version and verify automatic login,
   reveal, copy, rotation, and deletion with authorized and unauthorized
   profiles;
4. apply a separate ACL cutover that revokes the legacy username/password
   columns and obsolete commands only after its client/Vault preflight passes;
5. redact new and historical tenant backups and verify that raw backup access
   cannot bypass the credential permission; then
6. drop the plaintext column once live read-back proves the bridge is unused.

All six are done. The last one ran on 2026-12-24 (`20261224130000`): the
migration compares every password with its Vault copy before it touches
anything, then drops `suppliers.portal_password`, the trigger that kept the two
equal and the functions that made the copy. Emptying the column by hand would
have deleted the Vault secret through that trigger. `portal_username` stays,
because three reads use it to know which supplier has a portal; writing it no
longer changes a credential.

### 5.1 Legacy login transport: the destination is what is legacy, not the page

A portal whose login form posts over HTTP can still initiate its own session,
but only through an explicit declaration in
`supplier_portal_probes.session_login_legacy`. That declaration is
**`page_urls` (a closed set of exact source URLs) plus one exact `action_url`**,
and `supplier_credentials` keeps holding only identity and secret under its
HTTPS `origin_url`.

**Measured on the real portal, 2026-08-30.** `portal.rburgos.cl` links its
login from the home page in *both* schemes — `http://portal.rburgos.cl/login/`
and `https://portal.rburgos.cl/login/`. Both answer 200, neither redirects to
the other, and **both serve the same form**, whose action is always
`http://www.rburgos.cl/sitio/aplicaciones/valida_ingreso.asp`. An earlier
declaration named only the HTTP page, so the exception was unreachable on the
normal path: entering through the HTTPS link produced a page that was not the
declared one, and the client failed closed — correctly. The declaration
described the portal wrongly.

Three rules follow, and each one closed a hole found in review:

- **The page is matched by full URL, never by origin or host.** If the origin
  were enough, any other page of the same portal could have posted the
  credential to the legacy destination.
- **With a declaration, the declared destination is the only acceptable one** —
  a different `https://` action on the declared page is refused too. Choosing
  the rule from the *page* scheme (`securePage ? secureAction : declaredAction`)
  is what left the real case out.
- **Each variant that is actually used is declared literally.** Deriving the
  second one by rewriting the first one's scheme is describing the portal by
  hearsay.

Guards: `test/unit/supplier_legacy_login_policy_test.dart`,
`test/unit/browser_credential_autofill_test.dart`, and the read-back
`supabase/manual_checks/verify_legacy_login_pages_are_exact.sql`, which executes
`supplier_legacy_login_declaration_ok` itself rather than a hand-written copy.

## 6. UI contract

The collection is a classification-and-relationship workspace, not an
alphabetical wall. Its frozen entry contract is `Explorar` plus `Directorio`:
six image-led operational category blocks provide the first entry, while the
complete directory owns search, status, confirmed-category scope, selection,
and deterministic ranking. A supplier may appear in several categories. The
surface has no KPI grid, chip-cloud navigation, or client-inferred attention;
categories require a currently effective non-observed assignment and attention
copy comes from the server projection.

The profile is read-only by default. Its frozen section contract is `Resumen`,
`Identidad`, `Para qué lo usamos`, `Relaciones`, `Criterios contables`, optional
`Accesos`, and optional `Movimientos`. Desktop uses one section index; compact
hosts use the canonical short select and bottom sheet. There is one `Editar`
action owned by the record header, never a duplicate module action. A profile
without server-recognized economic activity does not show an empty Movimientos
section; a free resource instead states its operational value and current
billing cycle. The profile publishes:

- identity and relationship status;
- roles, capabilities, and operational tags;
- engagements and their current terms;
- accounting suggestions with their effective context and confidence limits;
- purchase, expense, payment, and document history from canonical read models;
- links and contacts; and
- credential availability without exposing the secret to the general read.

Editing is an explicit adaptive workflow. Its first business question is
`¿Qué relación tenemos con este proveedor?`, answered through the canonical
compact selector with explanations, not through a wall of checkboxes or chips.
Adding another relationship is explicit. Sections appear because that selected
relationship or one of its engagements needs them; identity remains available
to every profile, while commercial, logistics, recurrence, accounting, site,
and portal sections are conditional. The surface states the real consequence:
the relationship controls directory placement and which details may be
configured; it does not classify, post or automate a transaction by itself. A
portal-only free service is valid without RUT, invoice, bank or payment fields
and may later gain additional roles or engagements without changing identity
or losing history.

Identity kind is legal metadata, not supplier classification. The editor calls
it `Tipo de entidad`, keeps it under optional legal details, and represents an
unknown historical value as `Sin especificar`; it never presents `other` as a
meaningful commercial choice or changes the value silently from a selected
relationship.

`free` is a billing cycle on an effective engagement version. It is never a
supplier role, capability, tag, or accounting shortcut. Changing from free to
paid appends a version and closes the prior validity range; it does not
reclassify the supplier or rewrite historical transactions.

Routed editors open with `push` and close through `ReturnNavigation.close`.
Desktop, tablet, and phone compose the same commands and validation owners;
compact UI is not a reduced writer.

## 7. Migration boundary

This is an architectural replacement with compatibility bridges, not a second
supplier system:

- existing `suppliers.id` values and foreign keys remain stable;
- each existing supplier receives one `external_parties` identity and a
  tenant-scoped `party_id`;
- current JSON purchase items are backfilled once into normalized lines while
  the source JSON remains available for audit and old-client compatibility;
- existing expense-template defaults may seed draft policy candidates, but
  are never promoted automatically to active policy;
- legacy expense categories may be referenced only by an explicitly named
  compatibility field; new policy behavior uses the canonical operational
  nature and account/tax owners;
- inferred roles, capabilities, or policies are proposed for human review and
  never accepted from a supplier name alone; and
- destructive column/table retirement happens only after every registered
  consumer has moved and production read-back proves the bridge is unused.

Backup, restore, and tenant reset are registered consumers of the foundation.
They must either round-trip the complete dependency graph in a documented,
transactional order or fail before deleting anything with an explicit
unsupported-version error. Swallowing a foreign-key/RLS failure and reporting
success is never an acceptable compatibility mode.

Restore serializes its durable-identity comparison and mutation with ordinary
supplier and purchase-invoice writes for that tenant. Comparing ID sets and
then restoring under `READ COMMITTED` without a shared/exclusive transaction
lock is not a same-identity guarantee: a concurrent insert or delete can change
the set after preflight while the restore still reports success.

## 8. Minimum regression and read-back

The foundation is not complete without tests that prove:

- one party can carry several simultaneous roles, tags, engagements, and
  policy versions;
- the same UTC instant resolves one tenant business date at a timezone
  boundary, and every supplier projection consumes that date;
- saving a profile preserves observed evidence without exposing or promoting
  it as a confirmed classification;
- a free portal engagement can become paid through a new effective version;
- a mixed supplier classifies different lines differently;
- ambiguous policy matches never auto-fill or post;
- policy edits do not rewrite prior evidence or journals;
- normalized line backfill preserves all source rows and totals without
  inventing products or inventory treatment;
- received-document uniqueness is tenant, issuer, type, and folio scoped;
- tenant isolation covers every new table, view, and command;
- unauthorized users cannot read, reveal, mutate, or delete a credential;
- browser lookup failure or ambiguity cannot copy a managed secret into the
  local vault, and a confirmed managed binding removes any local duplicate;
- quick-create and OCR retries reuse their operation ID after a lost
  acknowledgement, while a changed intent receives a new ID;
- general supplier reads contain no secret; and
- supplier history totals equal their authoritative purchase, expense, and
  payment sources for the same tenant.

Production rollout follows the database contract: idempotent migration,
bootstrap mirror, focused pgTAP, complete local gate, immutable
production-derived validation, guarded forward apply, and exact live read-back.

## 9. Feed de catálogo de un proveedor (2026-11-19)

Hasta el 2026-11-17 la única forma de saber qué tenía un proveedor era su
portal, de a un producto y con el stock cortado en «50+». Ese día MKR Imports
entregó un endpoint para las 17 marcas que el dueño pidió: un CSV con cada
producto, su stock exacto, precios netos, descripción y fotos, que MKR renueva
cada 30 minutos. Vender a pedido con margen de seguridad (dueño, 2026-11-14:
«publicar solamente los productos que tengan más 3 o más 5 de stock») necesita
esa lectura fresca y con historia en la base, antes de publicar nada.

`20261119183500_supplier_catalog_feed` sólo guarda la lectura. No publica
productos, no cambia precios y no se ve en la tienda. Desde el 2026-12-14
(`20261214100000`) sí deja el **costo** de hoy en lo que se vende a pedido; el
precio de venta lo sigue decidiendo una persona o la inspección nocturna, que
mira el mercado.

**Estado al 2026-11-19: en producción.** Migración aplicada y sellada,
función `supplier-feed-sync` desplegada, el token de MKR guardado como
credencial (`api_token` / `catalog_feed`, por `upsert_supplier_credential_v2`
como la cuenta del taller y leído del correo dentro del mismo SQL, sin
imprimirlo) y la primera lectura completa a las 16:08: 10.851 productos en 19
segundos. El dueño lo autorizó con la frase «sí, despliega el lector del
endpoint de MKR»; sin ella el clasificador de la app había frenado el
`deploy_migration.sh`.

Piezas:

- `supplier_catalog_feeds`: dónde vive el feed de un proveedor (`format`,
  `endpoint_template` con `{token}`), el descuento de la cuenta que no viene
  en el archivo (`account_discount_percent`, 5 % en MKR) y cómo va su última
  lectura (`last_ok_at`, `last_status`, `consecutive_failures`). **El token no
  es una columna:** es una credencial del proveedor (`supplier_credentials`,
  `api_token`, llave `catalog_feed`) en Vault, como dice la sección 5.
- `supplier_catalog_feed_items`: lo que el proveedor lista, por su código.
  `price_net` es el mayorista del archivo, sin IVA y antes del descuento de la
  cuenta. `price_offer_net` es oferta real sólo si es mayor que cero y menor
  que `price_before_net`: el archivo marca `EsOferta` en casi todas las filas
  (9.698 de 10.851 el 2026-11-19; ofertas reales, 4.875). Lo que falta en una
  lectura completa queda con `is_listed = false`, no se borra.
- `supplier_catalog_feed_stock_events`: cada cambio de stock entre dos
  lecturas. Es lo que dice cuánto vende el proveedor de cada producto, y con
  eso se calibra el margen de seguridad. Se guarda 180 días.
- `supplier_catalog_feed_runs`: cada lectura, con cuentas y códigos; nunca la
  dirección ni el token. Se guarda 60 días.

Cómo ocurre una lectura, igual que el barrido de Meta (`20261110080000`):

1. `pg_cron` llama `dispatch_supplier_catalog_feed_syncs()` a los 19 y 49 de
   cada hora. Por cada feed activo con token y sin lectura en curso crea un
   ticket de un solo uso, guarda sólo su huella y lo envía a la función
   `supplier-feed-sync`.
2. La función canjea el ticket con el rol de servicio
   (`redeem_supplier_catalog_feed_sync`) y recibe formato, dirección y token.
   Sólo lee el host propio del formato (`mkr_csv_v1` → `mkr.cl`).
3. Manda stock y precios de todas las filas
   (`apply_supplier_catalog_feed_rows_v1`). La base contesta qué códigos
   necesitan su contenido, y sólo ésos mandan descripción y fotos
   (`apply_supplier_catalog_feed_content_v1`).
4. `finish_supplier_catalog_feed_run_v1` cierra la lectura: deslista lo que
   el archivo ya no trae y recién ahí mueve `last_ok_at`.
5. En el mismo cierre, `private.on_order_cost_follows_feed_v1` deja en
   `products.cost` lo que el proveedor cobra hoy por cada producto a pedido que
   nunca ha entrado a la bodega. Uno con tarjeta de costo
   (`product_cost_ledger`) o con stock no se toca: su promedio lo escribe la
   tarjeta. Con el costo al día, la regla de la tienda que no vende bajo el
   costo (`below_cost`) y el borrador de pedido al proveedor usan el número de
   hoy. Si este paso falla, la lectura queda cerrada igual.

Reglas que no se ven leyendo el esquema:

- **La base decide qué cambió y no reescribe lo que sigue igual.** 48 lecturas
  al día de 10.851 productos reescribirían medio millón de filas diarias en
  una instancia Micro. El pgTAP lo prueba con el `xmin` de una fila que no
  cambió.
- **Un archivo con menos de la mitad de lo listado es una respuesta rota, no
  el catálogo achicándose.** La lectura se cierra como `suspect`, no deslista
  nada y `last_ok_at` no se mueve.
- **`last_ok_at` es la frescura de todo lo que se ofrezca desde el feed.** La
  regla «sin lectura fresca no se vende a pedido» se lee de ahí; una lectura
  que falla o queda a medias no la mueve.
- **Nadie más que el horario inicia una lectura.** La función está abierta a
  internet (`verify_jwt = false`); sin el ticket se niega antes de tocar al
  proveedor. La respuesta y el log llevan cuentas y códigos, nunca la
  dirección, el token ni un producto.
- Las tablas no tienen ningún privilegio para `anon` ni `authenticated`: la
  superficie del ERP que las muestre llega con sus propias lecturas.
- **MKR no deja bajar el archivo dos veces seguidas.** Una segunda lectura
  pedida a mano un minuto después de la primera recibió 429. Nunca se
  despacha a mano «para probar»: es la cuenta del dueño con su proveedor, y
  la prueba de que una lectura sin cambios no reescribe nada es la siguiente
  del horario. Cuando el proveedor rechaza, la lectura queda `failed` con
  `http_429` y, si la respuesta trae `Retry-After`, con los segundos que pide
  (`http_429_retry_<segundos>`). El límite dura menos de diez minutos: la
  lectura del horario de las 16:19, diez minutos después del rechazo, pasó, y
  las cinco siguientes cada 30 minutos también.

Las primeras cinco lecturas del horario (2026-11-19, 16:19 a 18:19)
confirmaron las dos cosas que no se podían probar a mano. Sin cambios, una
lectura no reescribe nada: la de las 16:19 dejó `n_tup_upd` igual. Y con
cambios escribe sólo esos: 25 filas reescritas en cinco lecturas de 10.851
productos, con 5 movimientos de stock reales (tres tricotas SRAM, el U-Lock
OnGuard NS de 625 a 615, la llanta Weinmann DP3000 de 200 a 198) y 19 cambios
de precio, casi todos de productos Leatt nuevos que MKR estaba cargando. Cada
lectura tarda 18 a 19 segundos.

Medido con la primera lectura (2026-11-19, 18 MB, 10.851 productos, 17
marcas): 2.141 con stock, 1.039 con 6 o más; 267 con precio 0; `Grupo` y
`Sub Grupo` vacíos (no trae categorías); 10.515 con foto y 10.102 con
descripción. La tabla de productos pesa 20 MB. De nuestros productos activos,
101 cruzan con el feed por código de proveedor o código de barras; 80 de esos
están agotados en el local, y 19 de los 80 tienen 6 o más en MKR.

Para cruzar un producto nuestro con el feed: `supplier_sku` contra
`products.supplier_code`, `supplier_reference` o `sku`, o `barcode` contra
`products.barcode`, `gtin` o `sku` (varios productos antiguos llevan el código
de barras como SKU). El costo nuestro es el menor entre `price_net` menos el
descuento de la cuenta y la oferta real; con IVA, por 1,19. Un cruce no
prueba que el precio nuestro esté bien: la conexión KMC CL573R (2 unidades)
cruza por código de barras y hoy cuesta $4.474 con IVA en MKR contra $3.300 en
el local. Antes de ofrecer algo a pedido se compara su precio con ese costo.

Lo que falta, en orden: marcar «a pedido» lo nuestro que está agotado y MKR
tiene de sobra; y la publicación de la selección («Selección MKR a pedido»)
con sus reglas de margen, tope por compra y precio. Nada de eso se publica sin
que el dueño lo diga.

### 9.1 El segundo feed: un archivo con variantes (2026-12-14)

El segundo proveedor que entregó su catálogo mandó la dirección de un archivo
CSV sin listar: una fila por variante (talla, hoyos, núcleo), con mayorista con
y sin IVA, precio sugerido, peso, plazo, fotos y descripción. Es el formato
`variants_csv_v1` del mismo lector; la tabla, el horario, el cruce y el costo
son los de siempre (`20261214220000_supplier_feed_tells_its_age`).

Lo que no calzaba con el primero:

- **La dirección es la credencial.** Cualquiera que la tenga ve los precios
  mayoristas, y su ruta nombra al proveedor. `endpoint_template` guarda sólo el
  host (`https://gist.githubusercontent.com/{token}`) y la ruta va en Vault como
  los demás tokens (`api_token` / `catalog_feed`). Cada formato declara si su
  token es un valor o una ruta (`FORMATS` en `supplier_catalog_feed.ts`); una
  ruta no acepta segmentos que empiecen con punto. Este repositorio es público:
  ni el nombre del proveedor ni la dirección van en la migración, las pruebas ni
  el commit.
- **La lectura nuestra no dice la edad del stock.** La dirección contesta 200
  igual con un archivo viejo. El proveedor prometió uno nuevo cada 3 horas; en
  las 37 versiones de 19 días la mediana fue de 11 horas y la más larga, 26.
  El archivo trae `actualizado` en cada fila: la más vieja es la hora del
  archivo, se guarda en `source_written_at` (en la hora del taller; una hora del
  futuro se corta en la de la lectura) y el feed dice cuánto se le aguanta
  (`max_source_age_hours`, 30). Pasado eso no se vende a pedido, aunque la
  lectura tenga un minuto. Un archivo sin esa hora no se lee
  (`no_written_time`).
- **El stock viene cortado en un tope:** 10 por código y 5 en lo que se arma por
  encargo. Con la regla de dejarle 5 al proveedor, una rueda armada no se
  vendería nunca. `reserve_units` es la reserva propia de un feed (aquí 2: se
  vende con 3 o más); vacío, rige la de siempre por precio. Se eligió midiendo:
  entre versiones seguidas ningún código con 2 o más unidades cayó a 0, y con 1
  cayó el 3,6 %.
- **El plazo que se promete sale de `lead_time`, no de un colchón**
  (2026-12-15). «Inmediato» es 3 a 5 días hábiles, como el primero, y «48
  horas hábiles (armado en taller)», la rueda armada, 4 a 6. Las primeras
  fichas salieron con 4 a 7 y 6 a 10 sin respaldo en el archivo, y el dueño
  lo rechazó: «De 6 a 10 días? Nadie va a comprar esa mierda». El mismo
  producto se compra en la tienda del proveedor con envío gratis desde
  Santiago, así que un plazo largo regala la venta. Se ponen en «Se vende a
  pedido» (`set_product_on_order_terms_v1`) al publicar.
- **Un código que desaparece está agotado**, como en el primero: se deslista.
- **Lo que no tiene columna queda en `attributes`:** `model` (lo que comparten
  las variantes), `title`, `kind`, `options`, `lead_time`, `weight_kg` y
  `parts`. Con `model` y `options` se arma un modelo con sus variantes al
  publicar, sin leer el nombre.
- **El asistente dice de cuándo es el stock, no cuándo lo leímos**
  (`20261214223000`): `readAt` es la hora del archivo cuando el archivo la dice.

**Estado al 2026-12-14: en producción.** Primera lectura del horario a las
19:49: 229 filas (82 con stock) en 2 segundos, con el archivo escrito a las
16:41, y en el mismo minuto las 10.856 del primero, sin cambios. Lo que se vende
a pedido quedó idéntico antes y después (146 productos, 620 unidades, la misma
huella). Esa noche salieron a la tienda las primeras cinco publicaciones (17
fichas), elegidas por el dueño como prueba: sin hora de envío en el proveedor
(`order_send_time` vacío), el pedido queda en borrador ligado a la venta y lo
manda una persona.

Antes de publicar algo de un archivo así se miran dos cosas. El sugerido es el
precio al público de la propia tienda del proveedor, que además despacha gratis
sobre cierto monto: al mismo precio y con el despacho aparte, al cliente de otra
ciudad le conviene comprarle a él. Y un sugerido puede bajar por una oferta sin
que baje el mayorista: esa línea deja casi nada.

## 10. Cómo se saluda a un contacto (2026-11-19)

Cada persona de `supplier_contacts` guarda cómo la saludan los mensajes:
`greeting_style` (`first_name` por defecto, `two_names` o `custom`) y
`greeting_custom_name` (sólo con `custom`, una línea de hasta 60 letras), con
tres reglas en la tabla (20261119200000). El texto lo arma una sola función,
`contactGreetingName` (`lib/shared/utils/contact_greeting.dart`): la primera
palabra; los dos primeros nombres con los «de», «del», «la», «las» o «los»
de entremedio («María de los Ángeles»); o el texto propio. La usan el diálogo
del contacto mientras se elige, la hoja «Mensajes WhatsApp» y el PDF de un
chat de proveedor, el botón «Escribir a …» y el pedido de Compras.

**Por qué es un dato y no una regla.** El dueño: «nunca la achunta… a los que
hay que decirles 2 les dice 1». Había tres adivinanzas encadenadas y ninguna
podía acertar: el chat del proveedor cortaba a la primera palabra del
contacto *principal* aunque el chat fuera con otra persona; el pedido usaba
la regla de nombres compuestos, que con «María José» a secas (dos palabras)
cree que la segunda es apellido; y `normalizeWhatsAppTemplateGreeting` en
`whatsapp-send` volvía a aplicar esa regla a lo que llegaba. **Esa regla no
es idempotente:** aplicada a su propio resultado, «José Luis» (dos palabras)
vuelve como «José». Por eso un saludo elegido viaja con
`metadata.greeting_name_source = 'contact_preference'` y el servidor no lo
toca; sin la marca (una app sin esta versión, los avisos automáticos) sigue
normalizando como antes.

**De quién es el saludo de un chat.** Cada número es una persona desde
20261013190000: el saludo sale de `whatsapp_conversation_bindings.
supplier_contact_id`; si el chat no tiene una con nombre, de la principal
activa; si tampoco, de la primera palabra de `sales_rep_name` o
`contact_person`. «Contacto de WhatsApp» (el nombre provisorio de quien nadie
nombró) nunca es un saludo, salvo que le escriban uno propio.

**Sin cambiar al guardar sin saludo.** `save_supplier_contact` sólo cambia el
saludo cuando el pedido trae `greeting_style` o `greeting_custom_name`; sin
esas claves conserva el guardado. Así «Marcar como principal» y las apps
instaladas sin esta versión no lo devuelven al primer nombre, y la huella de
un pedido sin saludo es la misma de antes: un reintento viejo reconoce su
recibo. Prueba: `supabase/tests/supplier_contact_greeting.sql` (20 pruebas en
la forma de producción).

**Los clientes, igual (2026-11-21, 20261121200000).** El dueño: «Sí,
clientes y publica», y que el cliente lo elija en su cuenta: «así yo no voy a
tener que yo manualmente estar uno por uno definiendo cómo se le va a llamar a
cada uno». `customers` guarda `greeting_style` (además `second_name` y
`full_name`) y `greeting_custom_name`; lo elige el taller en la hoja «Datos»
del cliente y el cliente en «Mi cuenta › Perfil» de vinabike.cl
(`set_my_customer_greeting_v1`, sólo su ficha). La regla se mudó al núcleo
(`packages/vinabike_public_core/lib/public_store/models/contact_greeting.dart`,
que `lib/shared/utils/contact_greeting.dart` reexporta) y vive también en la
base como `contact_greeting_name_internal`, con los mismos casos en
`test/unit/contact_greeting_test.dart` y `supabase/tests/customer_greeting.sql`.
Las palabras se escriben como en un saludo: «JUAN» y «juan» son «Juan».

Ahora **todo** envío de plantilla de la app va con la marca y el saludo ya
resuelto (el elegido o el primer nombre, `WhatsAppService.templateGreeting`),
y la base arma con él los avisos del taller, el pedido de reseña, el QR, las
respuestas a los botones y los correos (avisos, cotizaciones, pedidos). La
regla de nombres compuestos de `whatsapp-send` sólo queda para un pedido sin
marca (una app instalada antes de esto).

**El punto de partida de un cliente.** Sin elegir, el primer nombre, que era
lo que pidió el dueño para los contactos. Pero «María José» con «María» es
justo su reclamo: los nombres compuestos de la lista de `whatsapp-send` parten
con dos nombres, en los clientes que ya estaban (40 el 2026-11-21) y en uno
nuevo (`trg_customers_greeting_default`, sólo al crearlo). Un nombre de cuatro
palabras ya no se lee como dos nombres de pila («Pedro Andrés Soto Pérez» es
«Pedro»): ése era el otro lado del reclamo. El control compartido es
`ContactGreetingPicker` (`lib/shared/widgets/contact_greeting_picker.dart`):
las opciones se ven por el nombre que dan, cada nombre una vez; un contacto de
proveedor ofrece tres (`supplierContactGreetingStyles`).

## 11. El stock del proveedor, para el asistente (2026-12-13)

El dueño le escribió al asistente «dime dónde lo puedo comprar más barato, y
revisa si tiene stock». El asistente sabía a quién se le había comprado
(`rank_purchase_suppliers`) y contestaba el stock de hoy como «no verificado»:
el lector de portales de agosto (`readSupplierPortal`, patrones sobre el texto
de la pantalla; R-81 del plan de raíz) no estaba conectado al chat y fallaba
una de cada cinco veces. Desde ese día el asistente tiene
`check_supplier_stock`, que lee lo que el proveedor mismo publica, de lo más
confiable a lo menos:

1. **El archivo del proveedor** (§9, hoy dos): stock y precios netos,
   leídos de la base. Viaja con cuántos minutos tiene la lectura y con el
   descuento de la cuenta aparte.
2. **La conexión pública de su tienda**, leída por el servidor: WooCommerce
   (`/wp-json/wc/store/v1/products`), Shopify (`/search/suggest.json`), VTEX
   (`/api/catalog_system/pub/products/search`) y PrestaShop
   (`/index.php?controller=search&s=…&ajax=1`). Cuál contesta se detecta sola
   y se recuerda.
3. **El navegador del ERP**, para un portal con clave, una tienda protegida
   (Cloudflare) o una que el servidor no alcanza: lo lee la app de quien
   pregunta, sin ventana y con la sesión del Navegador del ERP, dentro de la
   misma respuesta (§11.1).

Piezas (`20261213030000` a `20261213060000`):

- `supplier_store_sources`: una fila por proveedor con cómo se lee
  (`method`), desde cuándo se sabe (`detected_at`), la última falla y cuántas
  van seguidas. Es la salud del proveedor.
- `supplier_store_readings`: cada lectura con su búsqueda, estado y hasta 10
  ofertas. La misma búsqueda se reutiliza 15 minutos si la tienda contestó y
  2 si falló.
- `assistant_supplier_stock_v1`: busca en los archivos (todas las palabras de
  la búsqueda en nombre, marca o código; lo que tiene stock primero) y dice
  qué tiendas leer: las nombradas; o, sin nombres, todos los proveedores
  donde el taller tiene cuenta y que nos han vendido productos, las cuatro a
  las que más se les compra eso y las que ya tienen conexión pública
  (`20261213190000`).
- `assistant_record_supplier_store_reading_v1`: anota la lectura y actualiza
  la fila del proveedor.
- `supabase/functions/_shared/supplier_catalog/store_reader.ts`: el lector.
  Sólo `https` a un nombre de dominio público, sin seguir redirecciones fuera
  del sitio, con plazo y tope de tamaño.
- `executeSupplierStock` en `_shared/ai_agent/tool_executor.ts`: lee las
  tiendas en paralelo y arma lo que ve el modelo, sin la identidad interna
  del proveedor.

Reglas que salieron de datos reales:

- **La identidad manda sobre el stock.** Una oferta cuyo nombre no calza en
  medida o estándar (68 contra 73 mm, 118 contra 122,5) no es el producto
  aunque tenga stock; la herramienta se lo dice al modelo.
- **Lo detectado descansa una semana; lo que sólo falló, no.** Un portal que
  pide clave, está protegido o no tiene conexión pública no se vuelve a
  golpear en cada pregunta: una semana, y cada confirmación la renueva. Una
  tienda que no contestó se vuelve a intentar, y con tres fallas seguidas
  descansa 6 horas. El primer día, una tienda en mantención quedó una semana
  como «no publica catálogo» porque la fila que deja una falla se leía como
  una detección.
- **«No contestó» no es «no tiene».** Los estados que no son `ok` ni
  `no_matches` no dicen nada del stock, y el asistente lo dice así.
- **Hasta 10 respuestas por llamada**, el tope del recibo de la herramienta
  en la base (`assistant_tool_receipt_contract_internal_v1`): hasta 5
  archivos, y las tiendas usan lo que dejan. Hasta el 2026-12-13 eran 5
  tiendas fijas.
- **El archivo no es todo el catálogo (2026-12-13, `20261213200000`).** El
  de MKR trae 10.856 productos y ninguna cámara de rueda; su tienda, con la
  cuenta del taller, tiene cámaras 29 Vuelta y Veloce. «El archivo manda»
  vale cuando el archivo trae lo buscado: si no, la tienda del mismo
  proveedor entra con las demás. Y en el archivo un número calza sólo como
  número (`supplier_stock_token_in_internal_v1`): el código SRM00290 de un
  pistón RockShox calzaba con «cámara 29» y el asistente contestó que MKR
  sólo tenía cámaras de amortiguador. Medido: la búsqueda sobre los 10.856
  productos tarda 52 ms en caliente.
- **La app lee de a cinco tiendas por pedido (2026-12-13).** Descarta
  entero, sin anotar nada, un pedido con más
  (`SupplierStoreBrowserRequest.maxStores`, igual en la 1.0.104). El
  gateway manda varios pedidos a la vez cuando hay más tiendas
  (`SUPPLIER_BROWSER_MAX_STORES_PER_REQUEST`), y
  `supplier_browser_request_limit_test.dart` compara los dos topes.
- **«Todas las opciones» son todos los proveedores con cuenta (2026-12-13).**
  El dueño pidió «una tabla comparativa de todas las opciones que tenemos
  para comprar cámaras 29» y el asistente revisó tres: los que la
  conversación ya había nombrado, porque nombrar restringe la revisión, y sin
  nombres tampoco habrían entrado RBX ni Comercial Ciclo, que no están entre
  los cuatro que más cámaras nos venden. Ahora, sin nombres, entra todo
  proveedor con cuenta guardada que nos haya vendido productos; una cuenta
  sin compras de productos (la luz, el agua, el SII, el dominio) no. La
  herramienta le dice al modelo que nombre proveedores sólo cuando la
  pregunta de ese mensaje los nombra. Con la misma pregunta, el asistente
  trajo cámaras 29 de Derman, Droppbike, Andes y RBX con la cuenta del
  taller, intentó Comercial Ciclo y explicó TeknoBike y MKR, en 66 s.

Pruebas: `supabase/tests/supplier_stock_for_the_assistant.sql`,
`_shared/supplier_catalog/store_reader_test.ts` y
`_shared/ai_agent/supplier_stock_test.ts`. Read-back en producción del
2026-12-13: MKR E215, 1.226 unidades, lista $7.549 y oferta $5.285 netos,
igual que `supplier_catalog_feed_items`.

### 11.1 El camino por el navegador del ERP (2026-12-13)

Medido la noche anterior con los tres proveedores a los que se les compran
motores: RBX pide clave, la tienda de Derman contestaba 503 y la de Comercial
Ciclo no le contestó a un servidor fuera de Chile. Ninguno es del servidor.
La app de quien pregunta sí llega: está en el taller, tiene la sesión del
portal y es un navegador de verdad.

**El puente es genérico** (`_shared/ai_agent/client_tools.ts`,
`lib/modules/ai_assistant/models/ai_assistant_client_tool.dart`): cualquier
trabajo que sólo la app puede hacer viaja igual.

1. La app declara lo que sabe hacer en el encabezado
   `x-vinabike-ai-client-tools` (hoy `supplier_store_browser`; nunca en la
   web del ERP), y sólo con la respuesta transmitida.
2. El gateway le pide el trabajo por la respuesta que ya está abierta: un
   evento `client_tool` con `{id, tool, input}`.
3. La app lo corre y **deja el resultado en la base** con ese `id`
   (`supplier_store_readings.request_id`). No hay otro viaje de vuelta al
   servidor, y la clave del portal no sale de la app.
4. El gateway lo recoge con `assistant_supplier_browser_readings_v1`, que
   sólo entrega lo del mismo taller y la misma persona.

**A quién le toca cada tienda** (`planStoreRead` en `tool_executor.ts`):

| Lo que se sabe de la tienda | Quién la lee |
|---|---|
| Se leyó hace poco (15 min si contestó, 2 si falló) | Nadie: se reutiliza |
| El navegador la leyó o la detectó en la última semana | El navegador |
| Al servidor nunca le contestó (`method none`, una falla o más) | El navegador, sin esperar otra vez el corte del servidor |
| Tiene conexión pública, o no se sabe nada | El servidor; lo que no pudo leer pasa al navegador en una segunda vuelta de la misma respuesta |
| El navegador falló tres veces seguidas (ilegible, sin respuesta o protegida) | Descansa 6 horas y se dice lo de la última vez; «pide iniciar sesión» no descansa nunca |

**El tiempo es de la respuesta.** El gateway le pasa su plazo (90 s) a la
herramienta. La espera del navegador es lo que quede menos 30 s para
contestar, con tope de 40 s; con menos de 8 s no se pide
(`browser: "no_time_left"`). La app recibe ese presupuesto menos 2,5 s. Una
lectura que no alcanzó a llegar viaja como `status: "reading"`, y una app sin
la capacidad como `browser: "not_on_this_device"`; ninguna de las dos es «sin
stock».

**Cómo lee la app** (`lib/shared/services/supplier_store_browser_reader.dart`
y `assets/browser/supplier_store_reader.js`), en una página sin ventana que
comparte las cookies del Navegador del ERP, de lo más confiable a lo menos:

1. **La tabla del portal configurado**, por los encabezados de sus columnas
   (`supplier_portal_probes.need_search_adapter`). Es RBX. Cómo se le busca
   depende de lo que su sonda declare de su buscador (§11.3); sin esa
   declaración se prueban hasta tres términos (`supplierPortalSearchTerms`).
   El precio viaja con su base (`result_schema.price_basis`: RBX muestra
   neto).
2. **La conexión de la tienda pedida desde adentro de la página**, que pasa
   donde el servidor no: WooCommerce, Shopify, VTEX y PrestaShop.
3. **La página de resultados de su buscador**: los datos `schema.org` que
   publica para Google, una tabla reconocida por sus encabezados, o las
   tarjetas de producto.

Lo que sale de la página (3) no lo filtró la tienda, así que pasa por la
identidad (`rankSupplierStoreOffers`, las mismas palabras que
`supplier_stock_query_tokens_internal_v1`): una oferta se queda si trae todas
las palabras de la búsqueda; con todas las medidas y la mitad de las palabras
se queda marcada `partial`; el resto se bota. Dos reglas desde el 2026-12-14:

- **Un número se compara entero.** «29» no está en el código «25329» ni en
  «M3629HL»; «27» no es «27.5»; «29 x 2,10» y «29X2.1» son la misma medida; la
  rueda «700c» se escribe «700x25c»; y «5/6/7 Velocidades» sirve para 6v.
- **Nombrar la pieza no es serla.** «LIMPIADOR DE CADENA», «CUBRE CÁMARA» y un
  grupo completo («PIÑÓN/CAMBIO/CADENA») quedan `partial`, detrás de las
  cadenas y las cámaras. Viajan ocho ofertas: en una lista de «cadena», tres de
  las primeras siete eran para limpiarla.

**La clave sigue en su frontera (§5).** El lector no tiene un camino propio
al secreto: recupera la sesión con `recoverSupplierPortalSession`, que sólo
entrega la clave al origen HTTPS registrado y a un formulario corriente. El
formulario de RBX envía por HTTP: ahí el lector entra con el transporte que
el dueño declaró para ese portal (§5.1, §5), por sus páginas exactas y hacia
su destino exacto, y sin esa declaración la lectura vuelve `login_required`.
Además la app sólo navega al origen que la ficha del proveedor tiene
guardado, no al que venga en el pedido.

**La salud del navegador se cuenta aparte.** `supplier_store_sources` lleva
`browser_method`, `browser_last_ok_at`, `browser_last_failure_at`,
`browser_last_failure_status` y `browser_consecutive_failures`; cada lectura
dice quién la hizo (`supplier_store_readings.read_by`) y cómo
(`browser_method`: `portal_table`, `woocommerce_store_api`,
`shopify_storefront`, `vtex_catalog`, `prestashop_search`, `page_data`,
`page_table`, `page_cards`). Una lectura buena del navegador deja
`method = 'erp_browser'` y renueva la detección.

**El navegador descansa sólo por silencio (2026-12-13,
`20261213080000`).** Tres lecturas seguidas sin respuesta (`unreachable`,
`unreadable`, `blocked`) lo dejan seis horas sin abrir ese proveedor. La
cuenta sumaba cualquier lectura que no fuera buena, también `login_required`,
y el descanso miraba sólo el último estado: RBX pidió la sesión cuatro veces
—contestó las cuatro—, a la quinta la app ya entró sola pero no supo leer la
tabla, y esa única lectura ilegible lo dejó descansando con la cuenta en 5.
El asistente dijo «no se hizo una lectura nueva» justo cuando había algo
nuevo que leer. Ahora una lectura buena o un `login_required` vuelven la
cuenta a cero, y la guardada se rehízo desde el historial.

Reglas que salieron de tiendas reales:

- **Un 403 no es «pide clave».** Una tienda contesta 403 a la ruta de una
  plataforma que no usa. Sólo un formulario con campo de clave es ingreso.
- **Una página de protección se reconoce porque casi no trae texto**, además
  de su marca: las tiendas normales también cargan el script de Cloudflare.
- **El precio se busca por elemento, no por texto.** «$» y «53.910» llegan en
  nodos distintos; se sube hasta el elemento más chico cuyo texto es un
  precio. Y una tarjeta puede ser el enlace mismo.
- **PrestaShop deja `add_to_cart_url` vacío en productos con stock.** No es
  «agotado».
- **«0 resultados» pide el cero suelto.** Una tienda con filtro de precio
  escribe «$ 285.630,00 Resultados de búsqueda» sobre 16 productos, y eso se
  leía como «sin resultados». La frase verdadera de esa tienda, «No hay
  resultados», no estaba en la lista: su página vacía se reconocía por el
  mismo accidente.
- **En una tienda Odoo se busca en `/shop?search=`**, no en el buscador de la
  portada (`/website/search`), que busca en todo el sitio: para «camara 29x»
  devolvió una página de contenido y ningún producto, y la lectura quedó
  `unreadable` cuando era `no_matches`.
- **La página sin ventana no pasa el desafío de Cloudflare** (Belda:
  `blocked`). Queda dicho así; no se intenta saltarlo.
- **Una tienda puede dejar de contestar en medio de una prueba.** El
  2026-12-13, hacia las 04:00 de Chile, esa tienda empezó a rechazar las
  conexiones minutos después de una docena de cargas de prueba, desde este
  equipo y desde otra red. No se supo si fue por las consultas o por una
  mantención de la noche. Por si acaso, quien prueba consulta de a una; el
  asistente ya reutiliza lo leído hace poco.

Pruebas: las tres de arriba más `_shared/ai_agent/client_tools_test.ts`,
`ai-agent-gateway/index_test.ts`,
`test/unit/supplier_store_browser_reading_test.dart`,
`test/unit/supplier_store_browser_reader_test.dart`,
`test/unit/ai_supplier_store_browser_tool_test.dart` y
`test/unit/ai_agent_gateway_streaming_test.dart`; read-back
`supabase/manual_checks/verify_supplier_stock_through_the_erp_browser.sql`.
El archivo que se inyecta tiene dos guardias propias, porque el lector nunca
lanza y un archivo roto dejaría todas las tiendas en `unreadable` sin ruido:
`test/unit/supplier_store_reader_asset_test.dart` (viaja en la app, compila,
es ASCII puro y expone lo que la app llama) y
`test/scripts/supplier_store_reader_rules_test.mjs` (precio, stock, «sin
resultados», el buscador de Odoo y las conexiones, en Node). Lo que sí mira
la página tiene dos: `test/scripts/supplier_store_reader_page_test.mjs`
(tarjetas y páginas siguientes, en un Chrome sin ventana y con la forma de
páginas reales; sin Chrome se salta) y, contra una tienda de verdad,
`scripts/dev/try_supplier_store_reader.mjs`. **Antes de publicar un cambio del
lector se prueba contra todos los proveedores con cuenta** con
`scripts/dev/try_supplier_reader_live.mjs`: usa la sesión del taller desde la
app de prueba abierta y el lector de este checkout, sin reiniciarla, sin
anotar nada y sin gastar modelo. El 2026-12-14 los cinco que se alcanzan desde
el Mac del dueño salieron en unos dos minutos.

Probado en la app contra producción el 2026-12-13, con cinco preguntas reales:
Outside Sports devolvió 8 llantas con precio por las tarjetas de su página
(`page_cards`), 7 s después de que el servidor no pudiera leerla; Belda,
`blocked`; RBX, `login_required` sin usar la clave, y el asistente dijo el
camino para entrar («abre la ficha de RBX, el menú de los tres puntos,
«Abrir sitio web»»); Derman (503) y Comercial Ciclo, `unreachable` desde un
equipo fuera de Chile. Los tres últimos fueron derecho al navegador, sin
golpear antes desde el servidor. Para «cámara aro 29», Outside Sports
devolvió ocho llantas por parecido y la identidad las botó todas:
`no_matches`, que es la respuesta correcta. Con el buscador de la tienda
(`/shop?search=`), «llantas 29» trajo 16 tarjetas y la respuesta nombró las
siete que son 29" con su precio, en 20 s. El ingreso automático se probó
después, el mismo día: el de RBX con la lectura de su tabla (§11.3) y el de
un formulario HTTPS corriente en Droppbike (§11.2). **Sin probar en vivo:**
ese ingreso en las otras tiendas con cuenta (Andes, Derman al por mayor).

Falta: el repaso de la mañana; leer la página entera con un modelo como
último recurso (la salud por proveedor dice dónde sale `unreadable`); saber
si pasar el desafío de Cloudflare una vez en el Navegador del ERP le abre la
puerta a la página sin ventana; y retirar los patrones de
`readSupplierPortal`, que la revisión por código exacto todavía usa.

### 11.2 El precio dice de quién es (2026-12-13)

El mismo día, con la 1.0.102 recién publicada, el dueño leyó una respuesta
con siete llantas y sus precios y escribió: «esas respuestas de Outside
Sports no son los precios mayoristas porque no se pudo logear… al agente
debió haberme advertido eso». Tenía razón, y la lectura no tenía ninguna
falla: la tienda se leyó bien. Lo que faltaba era saber **de quién era ese
precio**. El taller tiene cuenta con ese proveedor, la página se leyó sin la
sesión, y nada en el camino lo sabía. La prueba en vivo de §11.1 comprobó que
el lector traía precios, no que fueran los precios a los que el taller
compra.

Medido ese día en `supplier_credentials`: el taller tiene cuenta
(`portal_password`) con siete proveedores de productos, y en uno el portal
de la cuenta es otro sitio que el de la ficha (Derman: la ficha tiene la
tienda al público y la cuenta es de su sitio mayorista). En todos, lo que el
servidor lee es el precio público.

Reglas (`20261213070000`):

- **Cada lectura de un proveedor con cuenta dice con qué sesión se hizo**
  (`supplier_store_readings.account_session`): `signed_in`, `signed_out` o
  `sign_in_failed`. Al modelo le llega como `account`, más `unknown` cuando
  leyó una app que no lo dice. Sin cuenta, el campo no viaja.
- **El servidor nunca tiene la sesión**: lo que lee es `signed_out`, siempre.
- **Con cualquier cosa que no sea `signed_in`, la respuesta empieza por la
  advertencia**, antes de un precio, y dice qué hacer. Está en la
  descripción de la herramienta, porque el modelo es quien arma la frase.
- **La app entra antes de leer.** Con cuenta y sin sesión, busca el ingreso
  del mismo sitio (el que declara la sonda, el enlace de la página o la
  dirección conocida de la plataforma), entra con la clave guardada por
  `recoverSupplierPortalSession` y vuelve a la portada: sólo la página,
  cargada de nuevo, dice si la sesión quedó. Un ingreso enviado que deja la
  página sin sesión es `sign_in_failed`; si ninguna página lo dice, no se
  inventa.
- **Un ingreso que falló no se repite en cada pregunta**: probar la misma
  clave una y otra vez puede bloquear la cuenta. Se reintenta a las 6 horas
  o cuando la clave de la ficha cambió (`account_sign_in_failed_at` contra
  `supplier_credentials.updated_at`), y mientras tanto la advertencia sigue.
- **Con cuenta, lee la app aunque la tienda tenga conexión pública**: el
  servidor sólo ve el precio público. Vale para las apps que lo declaran
  (`supplier_account_session` en `x-vinabike-ai-client-tools`); las demás
  leen como antes y la respuesta dice `unknown` o `signed_out`.
- **Se lee el portal de la cuenta, no la tienda al público**, cuando son
  sitios distintos. El origen sale de la credencial y sólo lo ve quien puede
  administrarla (§5).
- **Lo leído sin la sesión dura 2 minutos, no 15**: quien inicia sesión y
  vuelve a preguntar quiere los precios de su cuenta.
- **De la cuenta, a la base del asistente le llega un hecho**: que existe.
  Ni el usuario, ni el origen, ni el secreto.

Cómo reconoce la sesión el lector (`sessionChoice` en
`assets/browser/supplier_store_reader.js`): lo que la plataforma dice manda
sobre los enlaces. Odoo escribe `data-logged` en la página, WordPress pone
la clase `logged-in`, PrestaShop y Shopify lo dejan en sus objetos; sin
plataforma conocida, un enlace para salir es sesión iniciada y uno para
entrar, que no. Un enlace «Mi cuenta» está en los dos casos y no dice nada.

Pruebas: las de §11.1, con sus casos nuevos, y
`supabase/manual_checks/verify_supplier_account_prices_say_so.sql`.

Probado contra producción el 2026-12-13: con la base y el gateway nuevos y
la app anterior, la misma pregunta del dueño contesta primero «no se sabe
con qué cuenta se leyó la tienda… estos son precios públicos y no los de la
cuenta del taller», y después los precios. El lector reconoce `signed_out`
y el ingreso de dos tiendas reales sin entrar a ninguna (una Odoo y una
WooCommerce). El ingreso con la clave guardada se probó contra un portal
real el mismo día, con RBX (§11.3) y con Droppbike.

**El envío del ingreso lleva el botón del formulario.** La primera prueba
real en Droppbike (WooCommerce) terminó con el asistente diciendo «la clave
no entró: revisa el acceso con el proveedor», con una clave buena. El script
que rellena enviaba con `form.requestSubmit()` sin botón; así el formulario
viaja sin el nombre del botón, y WooCommerce sólo procesa un ingreso que trae
`login`: recarga la página sin entrar y sin ningún error. Medido sin enviar
nada: con ese formulario, `requestSubmit()` no lleva `login` y
`requestSubmit(botón)` sí. Estaba así desde agosto, también para el ingreso
automático del navegador visible. Con el botón, desde una sesión borrada: la
portada pasa de `signed_out` a `signed_in` y la lectura queda
`woocommerce_store_api`, `ok`, `signed_in`. Los precios de esa tienda
resultaron iguales con la cuenta y sin ella. Guardia:
`test/unit/browser_credential_autofill_test.dart` («el envío automático
lleva el botón del formulario»).

Lo que se le pide a la conexión de la tienda no sale de la caché del
navegador (`cache: 'no-store'` en el lector inyectado): «revisa ahora» no
contesta con una respuesta guardada, y la misma dirección contesta otro
precio según la sesión.

### 11.3 Un portal que sólo encuentra el comienzo del nombre (2026-12-13)

La primera vez que la app entró sola a RBX con la clave guardada, el
asistente contestó «la página no se pudo leer». La sesión estaba bien. Lo
que falló fue buscarle como a una tienda, y la causa de que eso llegara a
publicarse casi así fue haber dado por probado un camino que sólo había
corrido con una página simulada. Entrando de verdad apareció en diez
minutos.

**Lo medido dentro de la sesión del taller**, palabra por palabra:

- «camara», «cadena», «eje», «pastilla freno» y «camara 29» traen filas.
  «shimano» y «sellado», que sólo aparecen en medio del nombre, no: el
  buscador calza sólo los nombres que **empiezan** con lo escrito.
- Cuando nada empieza así no muestra su «No hay ningún producto» de agosto,
  sino «No se puede mostrar la página. Error interno en el servidor.». Una
  palabra inventada trae esa misma página.
- «pastillas» no trae nada y «pastilla» sí: ni plural.
- La página es Windows-1252 y espera lo buscado en esa codificación:
  «pi%F1on 8» trae los «PIÑON 8 VEL.» y la misma eñe en UTF-8 trae la página
  de error. Los nombres no llevan tildes («c%E1mara» no trae nada) pero sí
  eñes, y el mismo catálogo tiene «PIÑON 8 VEL.» y «PINON 6 VEL.».
- Las páginas son de 10 filas fijas (`tamanopagina` no se respeta) y
  `paginaabsoluta` las recorre. Cada una carga en cerca de un segundo, con
  sus siete marcos ya completos al terminar la carga.
- La dirección acepta frases mucho más largas que las 15 letras de la
  casilla (probado con 48).
- Sin sesión el portal no manda al ingreso: deja el rótulo `Sesion:` vacío y
  muestra la misma página de error. Por eso la sesión se mira antes que el
  «no hay».

**Eso es un dato del portal y vive en su sonda**
(`need_search_adapter.word_search`, migraciones `20261213084300` y
`20261213091100`), donde el lector lo ejecuta sin preguntar de qué proveedor
es: `match: prefix`, `empty_phrases`, `page_parameter`, `page_size`,
`max_term_length`, `control_term` y `term_encoding`. Va en una llave aparte y
no en `result_schema.no_result_phrases` porque esa lista también la lee la
enumeración del catálogo, y ahí una página de error no es el fin de un nodo.

Con esa declaración el lector (`_readPortalTable`) busca así:

1. **Como el portal nombra el objeto**, si la pregunta trae un nombre que una
   familia configurada conoce (`supplierPortalConfiguredNames`): un «motor»
   o «movimiento central» es «eje sellado» en RBX. Lo que vuelve se compara
   con la pregunta dicha con el nombre del portal, así una fila «EJE SELLADO
   68mm … 118mm» es lo pedido y no «lo más cercano». Si trae otra cosa, no
   se ofrece.
2. **El comienzo de la frase, del más largo al más corto**
   (`supplierPortalPrefixTerms`): en singular primero, sin tildes ni
   artículos, con la eñe primero y después sin ella; al final otras palabras
   como comienzo, por si la frase partía con la marca.
3. **Recorre las páginas** de la primera búsqueda que trae filas: cinco si ya
   encontró lo pedido, y mientras sólo haya parecidos o nada, hasta agotar
   las doce cargas de la lectura. Una página siguiente que no se pudo leer
   deja la búsqueda a medias.
4. **Una palabra que siempre trae filas** (`control_term`) separa «nada
   empieza así» de «el portal está fallando», que se ven igual. Sólo se
   carga cuando ninguna búsqueda trajo filas.

Lo que sale de ahí:

- todas las palabras y medidas → oferta;
- un comienzo específico (dos palabras o más) leído entero sin lo pedido →
  lo que el portal tiene con ese nombre, marcado `partial` («cámara 29
  presta» trae las seis «CAMARA 29 …», que el portal llama «V/FRANCESA»);
- un catálogo a medio leer sin nada que calce → `unreadable`, nunca
  `no_matches`: «rayo 262» lee 110 rayos de más de 140 y no puede decir que
  no hay;
- nada empieza así y la palabra de control sí contesta → `no_matches`.

Las velocidades se comparan como las escriba el catálogo (`_hasMeasure`):
«11v» es «11 VEL», «11S» y «11 speed», y no es un 111 ni el 11 de «11/128».
Antes «cadena 11v» leía las 33 cadenas y contestaba «no tiene».

La espera fija de 2,2 s por página se cambió por mirar apenas carga y
volver a mirar sólo si todavía no hay filas, aviso ni muro de ingreso
(`_portalAnswer`); un «no hay» o un muro se creen a la segunda mirada igual,
porque un marco a medio cargar puede parecer cualquiera de los dos.

**Probado en la app contra producción el 2026-12-13**, con la sesión del
portal borrada antes: el asistente recibió «a cuánto tiene RBX el piñón 8v y
las pastillas de freno shimano», la app vio el rótulo de sesión vacío, entró
con la clave guardada por el transporte declarado y contestó en 39 s con
tres piñones de 8 velocidades y cuatro pastillas, «los precios de tu
cuenta». Las dos lecturas quedaron `portal_table`, `ok`, `signed_in`. Leído
directo, sin el modelo: «motor sellado 118» trae cuatro ejes sellados de
118 mm en 3,4 s; «cámara 29», seis en 1,4 s; «neumático 29 x 2.25», tres en
4 s; «cadena 11v», tres en 6 s; una palabra inventada, `no_matches` en 5 s
con la palabra de control; «rayo 262», `unreadable` en 14 s.

Falta: leer las páginas siguientes pidiendo sólo el marco de resultados
desde adentro de la página (una carga trae siete marcos para usar uno), que
es lo que dejaría leer un catálogo ancho entero; y decirle al asistente que
ese `unreadable` fue por ancho, para que pregunte con más palabras del
nombre.

### 11.4 Cada proveedor, medido (2026-12-13)

El dueño pidió que queden con la verificación automática todos los
proveedores importantes para comprar repuestos y accesorios, y todos a los
que alguna vez se les compró y tienen portal, «con énfasis en los proveedores
con repuestos y marcas importantes». Se probó cada uno desde la app de
prueba contra producción, con la clave guardada donde hay cuenta, y después
con el asistente de verdad. Lo que no se puede leer solo tiene que decirse
con su causa real, nunca «no contestó».

| Proveedor (compras) | Cómo lo lee el asistente | Precio | Medido |
|---|---|---|---|
| MKR Imports (6) | su archivo, cada 30 minutos (§9) | neto de lista | exacto, con stock |
| RBX (9) | su portal, con la cuenta; entra solo por el transporte declarado (§5.1, §11.3) | neto | piñones, pastillas, ejes, cadenas |
| Andes Industrial (7) | su página, con la cuenta: buscador por ruta, sesión en el almacenamiento local; resultados de a 12, en páginas que no cambian la dirección | neto, comprobado contra lo pagado | «cadena shimano» 6 en 7 s; «cámara 29» 9 en 5 s; «cadena 9v», que su buscador no encuentra, sale de sus 43 «cadena» en 16 s (2026-12-14) |
| Derman (6) | su sitio mayorista, con la cuenta, por WooCommerce | neto, comprobado contra lo pagado | «camara 29» 8 cámaras aro 29 en 14 s |
| Droppbike (2) | WooCommerce, con la cuenta | «+ IVA», lo dice la página | 3 cámaras 29 con cantidades en 16 s |
| TeknoBike (9) | nota `quote_only`: no vende en línea | se cotiza | su tienda Wix tiene doce productos de muestra |
| RaceLub (2) | nota `quote_only` | se cotiza | es una página para cotizar, sólo para negocios y talleres |
| AliExpress (27) | nota `marketplace` | de cada vendedor | mercado de miles de vendedores |
| Belda Cycles (1) | `blocked`: una protección de Cloudflare que no se rodea | — | pedirles un archivo como el de MKR es del dueño |
| Comercial Ciclo (14) | su página, con la cuenta; desde fuera de Chile lo lee el ERP del taller (§11.5) | «+ IVA», lo dice la página | filtra por país: abre desde 9 de 10 equipos en Chile y desde ninguno de 5 en Argentina, Brasil, EE. UU. y España. Desde el taller, el 2026-12-14: toma el pedido en 1 s, la sesión queda iniciada y la página llega en 11 a 20 s; «29x» trae sus cámaras aro 29 con precio, sin stock |
| Outside Sports | su página, sin sesión: la cuenta se perdió | público, con la advertencia | el dueño lo ve con ellos |
| Vittal | `no_website`: su ficha no tiene sitio y no tiene tienda en línea | se cotiza | — |

**Las tiendas registradas como proveedor sin compras**, una lectura cada
una («camara 29», «casco» o «lubricante cadena»): AndesLife (PrestaShop),
Chaskicleta, Oxford, Padro Bikes, Trip y Motorex (Shopify) y Liqui Moly
(VTEX) se leen con precio; Atletis e Imperio Bikers contestan «no hay».
Betta Bikes no publica productos ni precios (su búsqueda sólo trae la página
del taller y sus páginas de repuestos y accesorios no tienen precios): quedó
con `quote_only` ese mismo día. Bike Point Store (Jumpseller) no muestra
precios en su lista de resultados, así que `unreadable` es la verdad. En
Defensor Forever (Jumpseller, cascos de moto) el lector no encuentra el
buscador. AndesLife contestó a «camara 29» con protectores de llanta y
sellante: lo que trae la búsqueda de una plataforma no se filtra en el
lector (puede traer sinónimos o nombres en inglés, como los lubricantes de
Liqui Moly), y la identidad la juzga el asistente.

**Lo que era un dato del proveedor y no código** quedó en la base
(`20261213104700`):

- `supplier_portal_probes.store_reading`: el sitio donde se midió (`site`),
  cómo dice ese sitio que hay sesión (`session.local_storage_key`, sólo si la
  llave existe; su valor nunca sale de la página) y cómo viene el precio con
  la cuenta (`account_price_basis`: `net` o `gross`). El lector pone esa base
  en las ofertas que no la dicen, sólo con la sesión iniciada y sólo en ese
  sitio; lo que la página dice manda.
- `supplier_store_sources.catalog_note` (`quote_only`, `marketplace`) con su
  fecha. Al día (30 días) el sitio no se abre y la respuesta es la nota.
  Pasado el mes se vuelve a leer: sólo una lectura con precios publicados
  borra «se cotiza», un mercado sigue siéndolo aunque se deje leer, y
  cualquier otra lectura confirma la nota y la renueva. La respuesta lleva
  la nota también cuando el sitio contestó «no hay»: de un proveedor que
  cotiza, eso no quiere decir que no lo tenga.

**Un proveedor puede tener dos sitios.** Derman vende al detalle en
derman.cl, el sitio de su ficha, y al taller en dermanalmayor.cl, donde está
la cuenta. La app ya lee el sitio de la cuenta sola (`_withAccountPortal` en
`ai_supplier_store_browser_tool.dart`, con el origen de la credencial
guardada), y rechaza un pedido del gateway cuyo sitio no es el de la ficha:
así el gateway no puede mandarla a cualquier parte. Por eso el gateway pide
siempre el sitio de la ficha y el origen de la cuenta no sale de su frontera.
El 2026-12-13 hice que el gateway pidiera el sitio de la cuenta y con la app
publicada Derman quedó ilegible quince minutos, sin preguntas en ese rato; se
volvió atrás y el dato se sacó de la base (`20261213112000`). Lo medido con
la cuenta de Derman vive en su sonda con `site: https://dermanalmayor.cl`.

**Cómo busca cada tienda también se midió:**

- WooCommerce no encuentra «camara 29» y sí «camara aro 29», como escriben
  los catálogos chilenos. Si la frase no trae nada, el lector prueba esa
  forma y después sin las palabras con números
  (`supplierStoreQueryVariants`), y lo que vuelve se filtra contra la frase
  pedida: antes «camara» sola entregaba las primeras veinte cámaras de
  cualquier aro como respuesta.
- El buscador de Andes no entiende tildes: «cámara 29» trae una página
  vacía y «camara 29» las cámaras, aunque sus nombres digan «CÁMARA». Una
  búsqueda de página con tildes que no dice nada (ni ofertas, ni «no hay»,
  ni ingreso) se repite una vez sin tildes ni eñes
  (`supplierStorePlainQuery`). La prueba con el asistente lo mostró: el
  modelo escribe con tildes y mi prueba directa no.
- Un sitio Wix nunca termina de cargar en el navegador sin ventana: la
  carga se da por buena a los 10 s si el documento ya está listo y es del
  mismo sitio, en vez de esperar el corte y decir «no contestó».

**Probado con el asistente el 2026-12-13**, en la app de prueba contra
producción. «¿Quién tiene cámara 29 y a cuánto? Revisa Derman, Droppbike,
Andes Industrial, TeknoBike y RaceLub»: Derman con siete cámaras netas y
Droppbike con tres más IVA y cantidades, las dos con la sesión del taller;
TeknoBike y RaceLub, «no venden en línea ni publican precios, hay que
cotizarles»; Andes salió ilegible por las tildes, y con el arreglo, en la
pregunta siguiente, trajo siete cámaras 29 netas, la más barata a $1.790.
De Vittal dijo que su ficha no tiene sitio y que se le cotiza. Cada
respuesta costó US$0,16.

Andes también vende repuestos de moto: «pastilla de freno» traía la de una
Yamaha R15 entre las de bicicleta. Desde el 2026-12-14 quedan al final, como
parecido, salvo que se pregunte por una moto.

### 11.5 El sitio que no abre desde aquí lo lee otro equipo (2026-12-14)

Comercial Ciclo, a quien más cámaras le compra el taller, sólo contesta desde
Chile. El dueño pregunta desde fuera, y ante una VPN dijo «no voy a pagar
nada». No hacía falta: el ERP del taller está abierto allá día y noche (renovó
su sesión las 24 horas del domingo 13). Ahora ese equipo lee por él
(`20261214070000`):

1. La app de quien pregunta prueba primero si el sitio abre, con una conexión
   de 4 segundos como máximo (`supplierSiteOpensFromHere`). Si no, anota
   `unreachable` sin abrir el navegador; antes eran 25 s de espera.
2. El gateway, con lo que queda del plazo, deja un pedido en
   `supplier_store_read_requests` (`assistant_request_supplier_read_v1`): el
   proveedor y la búsqueda, nunca una dirección.
3. Las apps de la tienda abiertas en un computador lo oyen por el tema de
   cambios que ya escuchan (`table-changes:<tenant_id>`, sólo el id). Cada una
   comprueba si el sitio abre desde su red y, si abre, lo toma
   (`assistant_supplier_read_request_v1` con `p_claim`): sólo una lo consigue,
   y la que tampoco lo alcanza no se lo queda. No hay que decirle al sistema
   dónde está cada equipo.
4. Lee como siempre (`SupplierStoreReadRelay` usa la misma herramienta: sitio
   de la ficha, portal de la cuenta, clave guardada) y la lectura vuelve a
   quien preguntó por `assistant_supplier_browser_readings_v1`, que en un
   pedido a otro equipo entrega sólo la del que lo tomó.

Ese mismo equipo lee además, sin que nadie pregunte, lo que falta comprar: una
vez al día, por el código del proveedor y sin usar la clave guardada
(`hoy-stock-y-precios.md`, «Lo que falta se lee en su tienda», 2026-12-30).

El asistente recibe `readFrom: other_device`; o `unreachable` con
`otherDevice: none` si en 9 s nadie lo tomó, y entonces dice que no había otro
computador abierto que pudiera. Un teléfono no lee para otros: no gasta datos
del trabajador. Hasta 40 pedidos cada diez minutos por tienda.

**Un sitio que no abría pasaba por leído.** El navegador sin ventana dice la
dirección que está pidiendo aunque no haya contestado, y con la página en
blanco de antes el lector decía «no se pudo leer» en vez de «no contesta».
Ahora se le pregunta al documento (`supplierStoreDocumentIsReady`).

**Lo medido de su portal, desde Chile y sin sesión:** la portada es el ingreso
(correo y contraseña, sin CAPTCHA) y no enlaza ninguno; su búsqueda sin sesión
salta a «Usuario no está autenticado, favor re-ingresar». El lector ya entiende
las dos cosas (`loginUrlChoice` y `asksToSignIn`).

**Lo medido con la sesión, leído por el taller el 2026-12-14:**

- Su buscador encuentra sólo la **frase tal cual** dentro del nombre, y también
  el código. «camara 29», «camara aro 29» y «cadena 11» no traen nada; «camara»
  trae 88 productos, «neumatico» 94 y «cadena» 59, todos en una página.
- Escribe los precios **sin signo** («2.250+ IVA»), trae la misma lista dos
  veces (en grilla y escondida en lista, esa sí con «$») y cada tarjeta enlaza
  además a los favoritos. Por eso el lector no veía ninguna tarjeta.
- La lista no dice el stock.

**Lo que no está con la frase se busca con la palabra sola.** Si una página no
trae nada, el lector pide la palabra que nombra la pieza («camara»), recorre
hasta cinco páginas de esa lista y la filtra con la frase pedida
(`supplierStorePageVariants`). Sólo si la lista es más larga prueba frases más
angostas, y si no hay ninguna, otra palabra de la frase. **«No tiene» pide una
prueba:** la lista completa de la palabra sola, leída y sin lo pedido, o que la
tienda lo diga con palabras. Una página callada o una lista a medias es
`unreadable`. Probado en vivo el mismo día en Andes, cuyo buscador calla:
«cámara 700c», «piñón 8v» y «cadena 9v» pasaron de ilegibles a lo que hay.

**Un «no tiene» vale según qué lector lo dijo** (`20261214170000`). Esa misma
tarde, preguntado por «las cámaras 29 en todos los proveedores», el asistente
contestó que este «no tiene»: la lectura la hizo el computador del taller, que
todavía corría la versión anterior del ERP, con un lector que pregunta sólo la
frase tal cual. En una tienda siempre va a haber computadores con versiones
distintas, así que cada lectura dice con cuál se hizo (`reader_version`, la de
`supplier_store_reader.js`). Sin ella, o con una anterior a la que comprueba
(`SUPPLIER_READER_THAT_CHECKS` en `tool_executor.ts`), el modelo recibe
`not_confirmed` y no `no_matches`: dice que falta comprobarlo y que el ERP de
ese computador se tiene que actualizar, y esa lectura no se reutiliza. Quien
cambie cómo comprueba el lector sube su versión; y si lo que decía la anterior
deja de valer, sube también ese mínimo.

**Caído no es lo mismo que «no abre desde aquí».** En la misma pregunta otra
tienda estaba caída (503 a todos, entre 1 y 24 s por respuesta) y salió como
«todavía se estaba revisando»: no le contestó a quien preguntaba, se le pidió a
otro equipo y el plazo venció antes de que a ese le fallara también. Ahora
`site_down` es lo que contestó el sitio mismo (un error suyo, una mantención, o
una portada que dice «prohibido» sin ingreso, buscador ni tienda) y no se le
pide a nadie más: se sabe en 2 segundos, antes eran 50. Y si el plazo vence con
otro equipo leyendo, la respuesta lleva las dos cosas: `unreachable` desde aquí
y `otherDevice: reading`.

**Un sitio caído no descansa** (`20261214173000`). Tres lecturas seguidas que el
navegador no pudo hacer descansan seis horas, y la cuenta sumaba los «no
contestó»: una caída de mediodía dejaba al proveedor sin lectura hasta la noche
aunque su sitio volviera al rato. Cuenta sólo lo que no cambia solo: una página
que no se entiende o una protección.

**La página que no se entiende deja una muestra.** Un portal con clave que
sólo abre desde el taller no se puede mirar desde otra parte, así que una
lectura `unreadable` guarda el armazón de esa página en
`supplier_store_sources.unreadable_page` (ruta, título, etiquetas y textos
cortados; sin guiones, correos ni lo escrito en un campo). Con eso se arregla
el lector. Desde el 2026-12-14 dice además qué campos pide la página y si se
ven, y también la deja un portal que pide la sesión sin mostrar dónde.

**La portada puede ser el ingreso y no verse (2026-12-14).** El computador del
taller leía ese portal con la cuenta y, después de reiniciar el ERP, quedó en
«hay que iniciar sesión» con la clave guardada y sin usarla. Dos causas, las dos
del lector:

- El tema del sitio esconde la página **entera** (`visibility: hidden`) hasta
  que termina de cargar, y el lector sólo contaba un formulario a la vista. Lo
  veía o no según cuánto tardara. Ahora una página que su tema todavía esconde
  se vuelve a mirar, y mientras dure lo escondido no se toma por ausente
  (`stillHidden` en el lector). Lo mismo valía para el paginador: una lista
  escondida parecía completa, y lo de la página 2 «no estaba».
- Ese portal muestra el ingreso en su portada **con sesión y sin ella**, y el
  lector entraba de nuevo en cada lectura (18 ingresos en cinco minutos, medido
  en `supplier_credential_access_events`). Un formulario sin otra evidencia no
  prueba que falte la sesión (`sessionIsGuess`): primero se lee con la que haya,
  y si el buscador pide ingresar, o los resultados no muestran la cuenta, se
  entra una vez. El formulario se busca donde el portal lo pide, donde lo delata
  la portada y en la portada misma (`_signIn`).

**Cómo mirar lo que ve un equipo que no está a mano.** Sin publicar nada: los
datos de la sonda del proveedor se leen en cada lectura, así que por un minuto
se cambia `supplier_portal_probes.search_url_template` a la página que interesa,
se le pide la lectura a ese equipo, queda la muestra en `unreadable_page` y se
devuelve el valor (con `where` sobre el valor anterior, y la vuelta puesta antes
de partir). Así se vio la portada, y con `session_login_url` ese equipo volvió a
entrar solo, con la versión del ERP que ya tenía. `supplier_credential_access_events`
dice si llegó a pedir la clave, y `scripts/db/hosted_logs.sh` qué le pidió al
servidor y en qué orden.

**Con la clave adentro, lo que tenía:** ocho cámaras aro 29 entre $2.200 y
$4.990 + IVA, sin stock en la lista. El equipo del taller las va a contestar
solo cuando tenga el lector que pregunta por la palabra sola.

### 11.6 A cada proveedor se le pregunta con sus palabras (2026-12-14)

Probados los cinco proveedores con cuenta con diez repuestos comunes, el
asistente decía «no tiene» a lo que sí tenían: «cassette 11v» y «rotor 160» en
los que escriben «PIÑON CASSETTE 11 VEL.» y «DISCO 160mm», «cable freno» en el
que dice «PIOLA FRENO», «líquido frenos mineral» en el que vende «ACEITE
MINERAL». La tienda ya sabía esos nombres (`catalog_search_terms`, medidos en
los pedidos del taller); la lectura de proveedores no los miraba.

- **Un solo dueño de los nombres:** `private.supplier_query_other_names_v1`
  (`20261214200000`) devuelve la misma pregunta con los otros nombres de la
  pieza, hasta dos, los que de verdad se usan en el catálogo del taller. Los usan
  el archivo del proveedor, la conexión pública de su tienda y el lector de la
  app, también cuando lee para otro equipo.
- **Se preguntan sólo si con el suyo no está**, en la misma lectura y con 20
  segundos de plazo. Si no se alcanzó a preguntar por el otro nombre, no es «no
  tiene»: es `unreadable`.
- El asistente recibe con qué nombre lo encontró (`searchedAs`) o con cuáles se
  preguntó (`alsoSearchedAs`), y lo dice.
- **La medida se compara como rango.** «700x25» calza con «700x18/25C», y
  «29x2.25» no calza con «29x1.75/2.125» (`_tubeFits`). La válvula escrita «V/A»,
  «A/V» o «AMERICANA» es la misma.
