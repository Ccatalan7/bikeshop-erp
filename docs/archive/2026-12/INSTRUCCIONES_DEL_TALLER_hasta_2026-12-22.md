> **Historia, no instrucciones.** La sección del taller que estuvo en
> `.github/copilot-instructions.md` hasta el 2026-12-22. Repetía, con otras palabras, las reglas
> del Master Schema anterior y una foto del código de abril. Lo vigente es
> [`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../../BIKE_WORKSHOP_MASTER_SCHEMA.md).

# 🚴 CRITICAL: BIKE WORKSHOP MASTER SCHEMA (ALWAYS UPDATE)

**Canonical living document:** `BIKE_WORKSHOP_MASTER_SCHEMA.md`

**Compatibility concepts companion:** `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md`

For ANY substantive work on the bike workshop architecture, agents MUST read `BIKE_WORKSHOP_MASTER_SCHEMA.md` first.

For ANY substantive work on compatibility semantics, product ficha meaning, canonical compatibility vocabularies, or the compatibility engine, agents MUST read `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md` immediately after the master schema and update it in the same task when the technical doctrine changes.

This includes changes to:
- bike encyclopedia / `bike_catalog`
- bike form dialog / bike creation flow
- bike creation wizard / intake wizard as the upstream data-entry layer
- `bike_profiles`
- `mechanic_job_bikes`
- diagnosis sheet templates or fields
- `mechanic_job_items` target metadata
- service wizard profiles/questions/mappings
- bike memory sync or derived kernel tables
- bike record / technical history UI

**Contrato de «Configurar» (2026-09-27).** Cada pregunta de servicio tiene un
solo destino en `lib/modules/bikeshop/config/service_question_contract.dart`:
la rueda de la línea, la ficha, el diagnóstico o la propia ejecución del
servicio. El test `service_question_contract_test.dart` falla ante una pregunta
viva sin destino. Si un perfil nuevo o cambiado aparece en producción, se
relee el fixture y se clasifica antes de tocar el wizard. El dueño adelantó
este contrato a todo el resto de la cola: el rediseño de las filas del trabajo
espera a que se cierre.

## The Backbone Starts Upstream

The bike workshop architecture does **NOT** start at diagnosis or service wizard questions.

The bike creation/edit wizard is part of the backbone.

It is the upstream intake layer that writes the first canonical bike and bike-profile truth, not a disconnected convenience UI.

It starts here:

1. `bikes.id` = durable tenant bike identity
2. bike creation/edit wizard = upstream intake UI that must populate canonical bike truth
3. `bike_profiles.catalog_bike_id` = link from that real bike to the shared encyclopedia model in `bike_catalog`
4. `bike_profiles.technical_profile.values` = confirmed technical truth for that bike
5. `mechanic_job_bikes.diagnosis_sheet_data` = visit-specific structured findings
6. `mechanic_job_items` = executed actions and target metadata
7. bike memory kernel tables = cross-visit derived outputs

**This is the non-negotiable rule:** downstream diagnosis and service UI must consume upstream bike profile truth instead of repeatedly asking for the same technical facts.

Examples:
- If bike profile already knows brake type, wizard should not ask brake type again unless explicitly confirming/correcting it.
- If the service row already knows Del./Tras., the wizard should not ask wheel/position again, and if the bike profile already resolves rotor size or rim-brake status for that target, the wizard should consume that upstream truth instead of re-asking it.
- If the bike is rim-brake, rotor thickness fields should not appear in diagnosis.
- If the bike is a known model like `Marlin 5 2025`, centralized profile data should irrigate downstream diagnosis and service flows.

This rule is universal across workshop systems, not a brake-only exception.

If a durable technical spec becomes important for products, services, diagnosis gating, or compatibility, that spec must grow through the same upstream backbone:

- shared suggestion truth in `bike_catalog` when known globally
- confirmed tenant-bike truth in `bike_profiles.technical_profile.values`
- future component-backed truth may be mixed-source: some installed parts may map to sellable `products`, while others may be OEM/reference components that are not inventory sale rows
- the same canonical compatibility key reused by products and services when matching depends on it
- downstream diagnosis and service wizard behavior that consumes that truth instead of becoming the first place where it is stored

Do not trap new durable specs in wizard-answer JSON, service-row notes, or diagnosis-only hacks.

Do not force every installed bike component into inventory just to make the bike technically representable. During the transition toward richer component-backed bikes, the current bike/profile kernel remains the active upstream bridge, and future component identity must stay open to both inventory products and non-sellable reference/OEM parts.

This applies to all systems: brakes, drivetrain, wheels, hubs, suspension, steering, tires, frame interfaces, e-bike systems, and future component families.

The v1 kernel may stay intentionally small, but when richer detail is added later, bike profile truth, product compatibility, and service taxonomy must grow together through the same backbone.

Diagnosis and service customization must follow the same backbone:
- diagnosis is the shared visit-truth layer for component state
- visit narrative may be AI-assisted, but only as an editable human-readable projection of the already-defined structured diagnosis for that visit; it must not become a parallel diagnosis truth store and it must omit undefined fields instead of narrating placeholders
- narrative-only writes may update `mechanic_job_bikes.diagnosis`, but they must not send empty `diagnosis_sheet_*` fields; partial updates without meaningful structured diagnosis data must omit `diagnosis_sheet_key`, `diagnosis_sheet_data`, and `diagnosis_sheet_updated_at`, and full job-form saves must preserve the persisted structured sheet when the current tab only carries narrative/details state
- service wizards should be service-aware views over that same diagnosis target, plus a narrow set of service-execution-only fields
- service-execution-only structured answers must persist on `mechanic_job_items.service_configuration_data`; do not strand them only in row notes or transient UI state
- user-customized fields may propagate across wizards, product suggestions, bike profile promotion, or bike timeline automation only when mapped to a known semantic role from a controlled catalog
- arbitrary local custom fields must remain diagnosis-only and must not silently affect the rest of the workflow
- diagnosis-linked fields are not allowed to use vague, action-oriented, or history-oriented answer values as technical truth; answer options must describe present component state, a measured condition, or a directly observed symptom
- labels or values such as `ok`, `correcto`, `normal`, `replace`, `ya_reemplazados`, `ajustado`, or `lubricado` are not valid diagnosis truth by themselves unless a shared canonical field definition explicitly anchors their semantics
- diagnosis-linked wizard questions must reuse one centralized field-definition layer for canonical key, labels, allowed values, render type, and diagnosis-mapping policy; if a live profile only has weak or execution/history-oriented options, keep that question execution-only until the profile is normalized
- coarse wizard buckets must not silently degrade a more precise structured measurement when round-tripping between wizard answers and diagnosis truth

Service taxonomy must follow the same backbone too:
- structured services should not be modeled only as flat billable product names
- use a small top-level system taxonomy first, then component slot, then service profile / operation
- reuse the same canonical targeting vocabulary across services, diagnosis, products, and bike memory instead of inventing a second category model
- treat weak product display categories like `category_name` as presentation/catalog metadata, not as the technical source of truth for workshop workflow
- the service creation/edit form must treat `service_product_profile_mappings` as the primary workshop linkage for service rows; regular product categories may remain optional display metadata, but they must not be the main control that decides service semantics
- when a service is linked to a `service_profile`, the form should expose that backbone explicitly at creation time: profile, target family / position mode, and concise client-facing summary guidance should be visible instead of staying hidden behind opaque mappings

## Mandatory Base Kernel First

Bike workshop compatibility must be implemented in two layers:

1. a **small mandatory base kernel** that unlocks common workshop decisions immediately
2. a **larger extended detail layer** that can grow progressively over time

Do **not** try to model the full component universe in the first pass.

Do **not** create a second "simple" compatibility system beside the backbone.

The mandatory base kernel is the set of upstream facts that bike creation/edit flow should actively fill, confirm, or explicitly leave unknown:

- `bikes.bike_type`
- `bikes.wheel_size`
- `bikes.front_hub_spacing_mm`
- `bikes.rear_hub_spacing_mm`
- `bike_profiles.technical_profile.values.brakeType`
- `bike_profiles.technical_profile.values.suspensionLayout`
- `bike_profiles.technical_profile.values.drivetrainSpeeds`
- `bike_profiles.technical_profile.values.drivetrainConfig`
- `bike_profiles.technical_profile.values.freehubType`
- `bike_profiles.technical_profile.values.frontSpokeHoles`
- `bike_profiles.technical_profile.values.rearSpokeHoles`
- `bike_profiles.technical_profile.values.valveType`
- `bike_profiles.technical_profile.values.bottomBracketFamily`

At the intake/UI layer, the bike form should actively capture these profile-side keys instead of leaving them implicit in freeform notes. If only a legacy single `spokeCount` is available, treat it as a fallback compatibility hint rather than the final front/rear spoke-hole model.

At the intake/UI layer, canonical compatibility values should also be captured through the right control shape:
- rotor diameters should come from standardized values, not arbitrary text
- rotor inputs should remain hidden until `brakeType` is explicitly confirmed as a disc system
- when `brakeType = rim`, the intake should capture a standardized `rimBrakeFamily` value instead of collapsing V-Brake, Cantilever, and road caliper systems into one generic label
- special brake platforms like `roller_brake`, `drum_brake`, `coaster_brake`, and `band_brake` should stay explicit at the top brake-platform layer instead of being forced into fake rim/disc categories
- default brake service profiles and seeded `service_profile_questions` must expose compatible vocabulary for those same brake platforms and rim subtypes; otherwise the wizard becomes a lossy downstream layer even when upstream bike profile truth is correct
- diagnosis-linked wizard fields must reuse the same canonical vocabulary and labels as `mechanic_job_bikes.diagnosis_sheet_data`; brake symptom wording must not fork into a second synonym set just because a legacy service profile still exists
- when the upstream bike profile already confirms the top-level brake platform, the wizard UI should lock that platform visually and ask only for the unresolved refinement that is still missing; a legacy rim bike may still need `rimBrakeFamily`, but the mechanic should not see the entire mixed brake-platform list vomited back into the flow
- if the wizard resolves that missing `rimBrakeFamily` refinement for a bike already confirmed as `brakeType = rim`, saving the job must promote that confirmation back into `bike_profiles.technical_profile.values` so the same bike does not keep getting asked again on later brake services
- diagnosis-linked brake fields must be driven from one shared field-definition layer in code, including option labels and render style, so the bike intake, diagnosis sheet, and guided service wizard do not fork into separate local widget logic for the same centralized truth
- any bike-system map/controller used in diagnosis, bike record/history, bike profile, or future workshop UI must come from one shared code-side widget + registry; do not keep separate local pin/spec lists or duplicated bike-map implementations per screen
- the shared `BikeSystemController` now owns exploded-detail gating and hover preview state internally; parent widgets must treat `selectedSystemKey` as highlight-only, treat `onClearSelection` as notification-only, and must not lift hover/detail state out of the controller or reintroduce parent-driven `MouseRegion` rebuild loops
- if the current diagnosis template models fewer systems than the shared controller can display, keep one shared controller anyway and show explicit unavailable/placeholder inspector states for unmodeled systems instead of forking a reduced second controller
- the bike creation/edit wizard technical step should reuse that same shared controller as its upstream system navigator; unresolved systems like `cockpit` should stay explicit placeholder states there too instead of spawning a second local bike-map implementation
- when global brake service profiles drift back to legacy keys or wording, the schema seed and migration path must clean obsolete alias keys such as `position`, `includes_cable_housing`, `rotor_diameter`, `num_pistons`, or `deviation_severity` when the canonical meanings are already `which_wheel`, `rotor_size`, `piston_count`, and `damage_level`; keep real canonical brake fields like `pad_contaminated` instead of replacing them with local one-off synonyms
- `include_housing` remains a legitimate execution-only field for cable-replacement flows; do not sweep it out together with the obsolete alias `includes_cable_housing`, but do force those profiles to use the same canonical `which_wheel` targeting key as the rest of the brake family
- `drivetrainConfig` and `drivetrainSpeeds` should be derived from front-chainring count x rear-cog count when the mechanic is confirming drivetrain layout, not typed manually as free text
- `freehubType` should be treated as the rear-driver family field, not as a cassette-only label, so singlespeed/BMX/fixed cases are not forced into the wrong vocabulary
- `freehubType` must support an explicit `unknown` state in the intake UI instead of staying blank, because drivetrain compatibility and wizard routing need to distinguish “not yet confirmed” from “never reviewed”
- the bike form quick-save path may create the bicycle from the minimum identity set before drivetrain review, matching `BIKE_WORKSHOP_MASTER_SCHEMA.md`; any intake/technical values already entered must still be included in the same save and must never be discarded as an identity-only shortcut
- wheel size, hub spacing, and spoke-hole counts should use standardized selectors where possible instead of open numeric/text entry by default

Bike identity/profile persistence is one aggregate command even though truth
remains normalized across `bikes` and `bike_profiles`:

- full bicycle editors must load through `get_bike_aggregate` and save through
  `save_bike_aggregate`; never restore the old client-side `bikes` request
  followed by a separate `bike_profiles` request
- reuse the same client operation key after an uncertain network outcome so the
  server can replay the committed aggregate instead of creating a duplicate
- while that outcome is unresolved, block edits and destructive/dismissal
  actions so the only in-memory command key cannot be replaced or discarded;
  do not claim crash-safe recovery until the pending command is stored in a
  durable local outbox
- pass the loaded bike/profile `updated_at` values and reject stale replacement
  rather than overwriting newer upstream truth
- distinguish profile `not found` from profile `load failed`; failed reads must
  expose retry and block edits/save, never render editable defaults as if the
  ficha were empty
- `bike_aggregate_save_operations` is idempotency/audit evidence only, not a
  parallel source of bike or technical truth
- the aggregate RPC migration must be deployed before the RPC-dependent client;
  never ship the client half first
- profile-only promotion from a caller that lacks an authoritative profile id
  must merge its narrow confirmed keys into current truth instead of replacing
  the complete JSON maps

Extended detail is allowed later, but it must enrich the same backbone instead of replacing or bypassing it.

## Bike Type Must Gate Specs

`bike_type` must drive more than the illustration.

It must drive:

- which technical fields are visible
- which fields are hidden because they are impossible or irrelevant
- which defaults are prefilled
- which combinations require explicit confirmation

Examples:

- `mountain_hardtail` should suppress rear-shock-specific fields
- BMX and fixie-like bikes should default to rigid / singlespeed-style expectations and suppress front-derailleur-specific fields
- rim-brake bikes should suppress rotor-specific diagnosis fields

At minimum, the intake form should apply bike-type defaults for `suspensionLayout`, BMX-style drivetrain bias, derive `drivetrainConfig` / `drivetrainSpeeds` from front x rear drivetrain counts, and hide rotor-size inputs when `brakeType = rim`.

Do not leave bike creation as a single static technical block if the selected bike type already narrows the real compatibility space.

## Product Compatibility Must Reuse Bike Keys

**Semantic correction, 2026-09-05:** read
`docs/architecture/product-technical-specifications-contract.md`, its family
matrix and its Sheldon Brown/Park Tool knowledge references before changing
product ficha semantics. The target and delivered coverage are distinguished in
`docs/development/product-specs-research-2026-09-05/implementation-result.md`.
The April ecosystem-first model below is not a universal mechanical hierarchy:
KMC can declare compatibility across brands, and widths/speed counts cannot
certify a drivetrain by themselves. Scope relationships to model, system,
generation and mounting conditions; preserve unknowns and manual conflicts.
Use one versioned evaluator at the server boundary and in all consumers.
The live audit confirms `spec_facts` and normalized value links as the fact
backbone; references below to `product_spec_values` describe its legacy mirror,
not permission to introduce another independent source of technical truth.

**Implemented baseline, 2026-09-06:** `spec_templates.form_contract` and
`constraint_rules` govern the shared editor and server validator. Historical
`option_rules` are advisory until independently reviewed. Missing prerequisites
are incomplete knowledge, not a retroactive contradiction: they gate new input
and produce nonblocking issues without hiding an existing published ficha.
Explicit type/vocabulary/reference conflicts block. Product identity and facts
save atomically through `save_product_with_specs_v1`; unchanged observations
retain their source/readings. Workshop contexts consume normalized facts and
scoped reference claims. `unmapped` is not a false incompatibility badge; matching
chain speed counts alone cannot certify a complete installation. Exact reference
coverage starts with three KMC editions, not every model in the 36 families.

The product spec engine must reuse the same canonical compatibility vocabulary as the bike profile.

Do **not** create one set of compatibility keys for bikes and a different set for products.

The coarse product-side technical-family bridge already exists and should be reused deliberately:

- `category_tech_mappings.technical_family` is the controlled coarse fallback between business categories and workshop compatibility meaning
- `spec_templates.technical_family` is the ficha-template side of that same vocabulary
- raw `products.category_name` remains weak display metadata and must not be promoted into the compatibility engine directly

Phase-one matching should focus on high-leverage workshop categories such as:

- rims
- hubs
- cassettes / freewheels
- chains
- bottom brackets
- brake pads
- rotors
- complete brake sets

Phase-one behavior should:

- hard-block only obvious base incompatibilities
- soft-warn when compatibility data is incomplete
- prefer ranked suggestions over heavy validation when the dataset is still immature
- when detailed product specs are missing, the compatibility layer may still use `category_tech_mappings.technical_family` for obvious family-level mismatches such as `rotor` on a rim-brake bike
- after that coarse gate, detailed `product_spec_values` should remain the stronger source for within-family refinement such as rotor size, thickness, material, or floating status
- AI inventory discovery must consume the same structured product backbone. Category, identity text and technical facts are separate planner inputs: PostgreSQL resolves the category through active `product_categories` plus `category_tech_mappings`, and enforces explicit measurements/standards as bounded `spec_definitions.key` filters together with availability. A matching populated `product_spec_values` row is authoritative; a populated conflict rejects the product. Only an unpopulated field may use an explicit value in the product's curated identity fields as a labelled sparse-catalog fallback; it must never be presented as a filled ficha. Barcode/SKU substrings, description text and compatibility prose are never technical proof.
- ficha controls for finite workshop vocabularies must use standardized selectors or bounded numeric ranges, not arbitrary free text when the bike world already uses known counts, diameters, widths, tooth ranges, and driver families
- when a product-spec field depends on confirmed intrinsic facts or a documented interface/model relationship, the ficha UI must constrain it with the rule's reason. Width bands, commercial brand and unscoped ecosystem labels are not sufficient premises. A changed prerequisite preserves manual values as visible draft conflicts instead of silently deleting them.
- `products.brand` is commercial brand data, not technical compatibility truth by itself; if ecosystem-family matching matters, the ficha must expose a first-class visible compatibility-family field instead of hiding that logic in helper text or generic brand inference
- for drivetrain products, separate mode, exact platform/profile/control interfaces and scoped compatibility relationships. Do not require a singular primary ecosystem for every derailleur product: third-party products can support several systems. Broad ecosystem fields are legacy summaries to migrate; they must not generate the Cartesian product of speeds, systems and profiles. Follow the 2026-09-05 target contract.
- commercial metadata is not allowed to drive runtime ficha truth: `products.brand`, `products.category_name`, product name, and description text must not autofill, hint, or silently constrain drivetrain tech-spec answers during normal product editing
- compatibility scoring is not allowed to auto-expand those broad ecosystem fields into exact HG+/Linkglide/Eagle/T-Type platform truth. Broad ecosystem claims may gate obvious mismatch or keep the result in caution territory, but exact platform matching must still come from `drivetrain_platform`, `chain_profile_family`, or other true downstream structured fields
- the same guard applies to dirty legacy values stored in the wrong field: if `drivetrain_platform` contains only a broad brand/ecosystem claim such as `Shimano`, `SRAM`, `Ecosistema Shimano`, or `Compatible SRAM`, the app must refuse to reinterpret that as exact HG/SIS, Eagle, or other downstream platform truth at runtime
- the same guard applies to `shift_actuation_family`: this field is a refinement-level indexing / cable-pull signal, not the primary ecosystem anchor. Broad values such as `Shimano` or `SRAM` stranded there must not be promoted into ecosystem truth unless the value actually carries actuation semantics like SIS, Dynasys, Linkglide/CUES, Exact Actuation, X-Actuation, AXS, or equivalent real refinement detail
- drivetrain compatibility scoring must also stay conservative for derailleurs, shifters, and drivetrain kits after a nominal match. Rear derailleurs are not fully compatible from speed alone; actuation family, max-cog support, cage / total-capacity expectations, and mounting still matter. Front derailleurs are not fully compatible from `2x` / `3x` count alone; mount style, pull direction, big-ring size/cage curvature, and road-vs-MTB front indexing still matter. Shifters should only move to full-compatible when the relevant side and exact indexing/actuation seam are actually resolved in structured data. **2026-09-14:** drivetrain kits must not dispatch through crankset matching or assume front/rear contents. Only the actual member profiles and their assembly relationships may supply fitment premises; until that evaluation exists, use kit-specific caution without inherited crank dimensions or configuration claims.
- cassette / freewheel scoring must also stay conservative after a nominal speed and freehub match. Threaded freewheel vs cassette body remains a hard split, but even when speed and driver family line up the scorer should usually remain in caution territory until the structured range/body-generation/spacer seam is actually resolved, because real hub-body exceptions still exist.
- cassette / freewheel ficha UI must follow the same rule upstream: `freehub_type` cannot remain implicit, freewheel templates must keep that field as an explicit ficha confirmation instead of auto-deriving it from category/template semantics, and rear-cog templates should expose range fields like `largest_cog_teeth` so the app does not keep speaking as if speed were the only meaningful seam.
- rear-cog templates (`cassette`, `freewheel`, `fixed_cog`) must not surface `drivetrain_primary_ecosystem`, `drivetrain_declared_compatible_ecosystems`, or `drivetrain_platform` in the runtime ficha flow; those broad semantics are not the real rear-cog seams compared with mount/body family, speeds, and range
- `chainring` and `crankset` templates must not surface broad ecosystem-anchor fields in the runtime ficha flow; use teeth, mount, chainline, bottom-bracket interface, and exact downstream profile/platform truth instead of a coarse Shimano/SRAM-style anchor.
- `chain_guide` templates must not surface broad ecosystem-anchor fields or `drivetrain_platform` in the runtime ficha flow; their real seams are mount standard, supported chainring teeth, and chainline.
- `shifter` runtime ficha flow must gate front-vs-rear semantics by `shifter_position`: left/front shifters suppress rear-side seams such as `drivetrain_speeds`, `rear_cog_count`, `shift_actuation_family`, and `drivetrain_platform`, while right/rear shifters suppress front-chainring-count fields; only pair/universal cases may keep both sides visible.
- shifter scoring must treat `universal` the same as `pair`: keep both structured sides visible when present, but leave pair/universal in `caution` until the front pull/indexing seam is modeled explicitly. Only exact right/rear matches may reach `compatible`.
- `front_derailleur` runtime ficha flow must constrain `front_chainring_count` to real multi-ring systems only; `1x` is not a valid front-derailleur ficha state and must not remain available as if a front derailleur applied there.
- `front_derailleur` runtime ficha flow must also suppress 1x-only ecosystem/platform claims such as `Single speed / BMX`, `SRAM Eagle`, or `SRAM T-Type Transmission`; those claims do not belong on a multi-ring front-derailleur ficha.
- `front_derailleur` runtime ficha flow must gate clamp diameter by mount style: `front_derailleur_clamp_mm` is only valid for clamp-mount units and must stay hidden for `braze-on`, `direct mount`, or `E-type` entries.
- cassette-spacer ficha UI must follow the same rear-body rule: keep `freehub_type` explicit, restrict it to cassette-body families instead of freewheel/fixed mounts, and keep `spacer_thickness_mm` as explicit measured data because these parts solve body-length/generation exceptions, not a vague universal compatibility claim.
- rear-hub and rear-cog vocabulary must also preserve the finer cassette-body families when they matter: `Shimano HG`, `Shimano HG Road 11`, `Micro Spline`, `SRAM XD`, `SRAM XDR`, `Campagnolo`, and `Campagnolo N3W` are not interchangeable labels and must not collapse back into one coarse freehub bucket in ficha UI, helper text, or scorer wording.
- generic hub ficha UI must also gate by wheel position upstream: front hubs should suppress rear-only `freehub_type`, and `hub_spacing_mm` should use standardized front/rear OLD choices instead of one mixed field that silently blends front and rear spacing vocabularies.
- width-family (`chain_width_family`) is a coarse physical constraint and remains top-level only for true single-speed / BMX / derailerless chains; it must not stay above speed and platform truth for modern derailleur chains
- for chain products specifically, `chain_outer_width_mm` is the bounded numeric refinement below `chain_width_family`; do not keep auto-speaking as if `11/128` by itself means universal `9-11v`, and do not leave this as free text because real narrow-chain compatibility depends on the actual external body width
- for chain-family ficha UI, `drivetrain_mode` remains part of the semantic model but should stay implicit when stronger chain signals already prove the branch; do not re-show it as a locked pseudo-manual field when width, speeds, platform, or anchored profile already fix `single_speed_bmx_igh` vs `derailleur`
- helper text is not allowed to speak as if a compatibility-family answer already exists when the ficha cannot actually display, edit, and persist that answer as a first-class field
- if the UI can show a suggestion such as "desde marca" or "familia detectada", that same concept must already be representable as a persisted first-class field somewhere in the backbone; otherwise the helper is outrunning the schema and the implementation is drifting

## Maintenance Protocol

Whenever bike workshop implementation changes in a way that affects architecture, data flow, schema, UI gating, or sync behavior:

1. Update `BIKE_WORKSHOP_MASTER_SCHEMA.md` in the same task.
2. Update `BIKE_WORKSHOP_COMPATIBILITY_CONCEPTS.md` in the same task when the change affects compatibility semantics, ficha meaning, or scorer doctrine.
3. Update this section in `copilot-instructions.md` if the architectural rules or priorities changed.
4. Document whether the change strengthens or weakens centralization around bike profile truth.

## Master Schema Order Is Mandatory

`BIKE_WORKSHOP_MASTER_SCHEMA.md` is not just a reference doc.

It is the primary ordered ledger for bike workshop work: what already landed, what is still open, what is intentionally deferred, and what the next queue is.

For any substantive bike workshop continuation:

1. Read `BIKE_WORKSHOP_MASTER_SCHEMA.md` first and treat its queue as the default ordered worklist.
   Desde el 2026-09-29 manda «Cola operativa vigente» al comienzo; la cola
   A–G de agosto se conserva como historia y no ordena trabajo nuevo.
2. Reconcile the current task against that queue before proposing or continuing a next step.
3. Update the master schema in the same task so it records the new current reality and the reordered next queue.
4. If this file's continuity snapshot or immediate queue drifts from the master schema, the master schema wins and this file must be updated in the same task.

Do not continue from memory alone, and do not jump to a new compatibility-population step just because one local slice improved if the master schema still shows unresolved upstream/scoring seams.

## Whole-Backbone Inspection Rule

Any substantive change to one bike-workshop layer must trigger an inspection of the rest of the backbone in the same task.

Do not patch diagnosis, profile, wizard, catalog, item targeting, or bike-memory sync in isolation and then discover later that the other layers cannot represent the same concept.

For any changed concept, inspect at minimum:

1. `bike_catalog` / encyclopedia support for the concept.
2. `bike_profiles.technical_profile.values` as durable upstream bike truth.
3. `mechanic_job_bikes.diagnosis_sheet_data` as visit-specific structured truth.
4. `service_profiles`, `service_profile_questions`, and wizard mappings for matching question/answer vocabulary.
5. `service_product_profile_mappings` / `mechanic_job_items` so executed work targets the same system/component semantics.
6. bike-memory sync + read models if the concept should survive across visits.

If a diagnosis/service/profile/catalog change is made without checking the rest of that chain, the task is incomplete.

Concrete example:
- if hydraulic-brake purge semantics are added to diagnosis, inspect whether catalog truth, bike profile truth, wizard questions/options, service mappings/items, and bike-memory projection are all wired to the same centralized hydraulic-brake semantics.

If code changes in this area are shipped without updating the master schema and these instructions, the task is incomplete.

## Mandatory Verification Before Changes

Before editing bike workshop architecture, agents must verify the current real
system state through the guarded read-only production path in
`docs/development/SUPABASE_WORKFLOW.md`. Use a synthetic authenticated client
when the behavior being verified is RLS/user-context specific.

When the task touches bike technical data modeling, workshop compatibility semantics, ficha value vocabularies, or the compatibility engine, agents must also do external technical research before implementing:

- inspect the relevant Sheldon Brown pages
- inspect the relevant Park Tool pages
- use browser tools to study the real page context, diagrams, tables, and edge-case wording instead of relying on memory or guessed bike-tech assumptions

This external research step is mandatory for changes such as:

- new or changed bike technical fields
- new compatibility keys or option vocabularies
- drivetrain / brake / wheel / hub / bottom-bracket compatibility logic
- ficha dropdown/range decisions where workshop standards matter

This does not replace live production inspection. The rule is: inspect live data first and inspect trusted external workshop references too, then reconcile both before deciding the implementation.

At minimum, inspect the live shape of the relevant records for the target tenant before making architecture decisions, especially:

- `bike_profiles`
- `mechanic_job_bikes`
- `mechanic_job_items`
- `service_profiles`
- `service_product_profile_mappings`
- `service_profile_questions`

This rule exists because live production mappings have already differed from assumptions in code.

## Anti-Redundancy Rule

Agents must not create redundant bike workshop structures without first proving the current layers are insufficient.

This is a safeguard against drift, not a ban on progressive improvement.

If an improvement really requires extending or evolving the current architecture, the agent should do it explicitly and update both `BIKE_WORKSHOP_MASTER_SCHEMA.md` and this section in the same task.

Specifically, do NOT create:

- a parallel bike truth store outside `bike_profiles`
- a parallel diagnosis store outside `mechanic_job_bikes.diagnosis_sheet_data`
- new targeting fields when `system_key`, `component_slot_key`, and `location_key` already cover the case
- new cross-visit summary/history tables when the bike memory kernel already models the problem
- wizard-based technical truth that bypasses upstream bike profile truth

Search first in the schema and existing workshop files before adding anything new.

Preferred rule: improve the backbone deliberately, do not build a second backbone beside it.

## Fresh-Agent Continuity Snapshot (2026-04-28)

For a fresh chat, the current code-side state is:

- that same bike intake dialog now also owns the richer pedalier kernel upstream: `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, and `spindleInterface` are captured through one shared canonical helper in `lib/modules/bikeshop/config/bottom_bracket_canonical_data.dart`, and the dialog only exposes shell-diameter input for the families that actually use bore diameter.
- `lib/modules/bikeshop/models/bikeshop_models.dart` and `lib/modules/bikeshop/widgets/bike_record_panel.dart` now surface that richer bottom-bracket truth back out through the bike profile summary and the technical record panel instead of collapsing pedalier visibility back to family-only copy.
- `lib/modules/bikeshop/widgets/bike_system_controller.dart` is now a backbone widget, not a local screen helper. It is the shared bike-system controller for mechanic-job diagnosis, bike record/history, and the bike record technical read model.
- the current shared controller registry is `cockpit`, `suspension`, `front_brake`, `front_wheel`, `drivetrain`, `bottom_bracket`, `rear_wheel`, and `rear_brake`.
- `front_wheel` and `rear_wheel` are now the primary interactive wheel units; legacy aggregate `wheels` survives only as a family/history compatibility alias and should not keep driving new UI or targeting decisions.
- `bottom_bracket` is now a dedicated shared-controller system so pedalier bearings are not buried inside drivetrain copy.
- `cockpit` now explicitly covers steering/headset semantics even though that system still lacks a dedicated structured editor.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now exposes structured editable diagnosis inspectors for every shared-controller system except the legacy aggregate alias `wheels`: `drivetrain`, `front_brake`, `rear_brake`, `front_wheel`, `rear_wheel`, `bottom_bracket`, `cockpit`, and `suspension` all round-trip through `MechanicJobDiagnosisSheet`, the diagnosis summary/narrative layer now consumes those same structured sheets instead of dropping them back to placeholder cards, and save/edit flows now normalize each system's `overallStatus` from the structured component fields so restored editors do not persist as `unknown` by default after real findings are entered.
- `lib/modules/bikeshop/widgets/bike_record_panel.dart` now uses a bike-first split shell like the intake wizard: keep the bike persistently visible in the left preview pane, and do not regress to the old top-cover / tabs-below shell.
- `lib/modules/bikeshop/widgets/bike_record_panel.dart` now uses the same shared controller both in the history workbench and in the technical specs tab's upstream kernel read model, with those maps anchored in the left preview pane; do not fork a second bike map for record visibility.
- `lib/modules/bikeshop/pages/bike_form_dialog.dart` now uses the same shared controller as the upstream technical-step navigator, with system-by-system profile panels and explicit placeholder handling for unmodeled intake systems such as `cockpit`.
- brake canonical alias normalization now lives in `lib/modules/bikeshop/config/brake_canonical_data.dart` and `lib/modules/bikeshop/services/service_wizard_service.dart`, not in ad hoc page-local branches.
- live brake validation on 2026-04-27 against production `service_profiles`, `service_profile_questions`, `service_product_profile_mappings`, and recent `mechanic_job_bikes.diagnosis_sheet_data` confirmed that the brake prototype is directionally correct but that some live wizard rows still emit legacy brake-type value spellings such as `disco_mec` and `v-brake`.
- the shared brake canonical layer now normalizes those legacy live spellings back into the backbone brake vocabulary before wizard rendering, answer persistence, and summary/diagnosis mapping, so the app layer no longer depends on the database rows already being clean.
- `supabase/sql/core_schema.sql` now also seeds canonical `brake_type_mech` values for `brake_cable_replace_adjust`, and `supabase/migrations/20260427235900_normalize_brake_type_mech_options.sql` has already been applied to production so the live row no longer emits `disco_mec` / `v-brake`.
- global drivetrain service profiles `chain_lube` and `derailleur_adjustment` now have explicit `service_profile_targets` rows with `target_family = drivetrain` and `target_position_mode = none`; do not reintroduce fake front/rear targeting for drivetrain-level services.
- `lib/modules/bikeshop/services/service_wizard_service.dart` now loads `service_profile_targets` with a tenant-specific-or-global fallback, because live workshop profiles such as drivetrain, wheels, cockpit, and bottom-bracket currently store those target rows globally (`tenant_id = null`) in production.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now consumes that target metadata when hydrating service rows so `target_position_mode = none` workflows like drivetrain, headset/cockpit, and bottom-bracket stay pinned to `location = none` instead of exposing fake front/rear row targeting in the job editor.
- first-wave Viñabike drivetrain mappings now exist for `Regulación de Cambios`, `Reemplazo de fundas y piolas + regulación de cambios`, `Mantención de Cambio`, `Limpieza/Cepillado de Cadena`, and `Limpieza sistema transmisión`; upstream drivetrain wizard reuse is now live for those services, drivetrain kernel questions now prefill/hide only from confirmed bike-profile truth, and `derailleurs` no longer auto-collapses from weak upstream profile values while `service_wizard_dialog.dart` still handles the narrow rear-only `front_chainring_count = 1` case inside the wizard.
- drivetrain diagnosis-linked wizard answers `chain_wear` and `cable_condition` now round-trip with the structured diagnosis sheet: `chain_wear` prefills from and writes back to `DrivetrainDiagnosisSheet.chainWearPercent`, while `cable_condition` is stored explicitly as `DrivetrainDiagnosisSheet.cableCondition` inside the shifter slice instead of being left in guided-note text.
- the first shared diagnosis-field definition layer now exists in `lib/modules/bikeshop/config/diagnosis_field_definitions.dart`, and `mechanic_job_form_page.dart` only marks wizard questions as diagnosis-linked when their normalized key, question type, and option set match that registry.
- drivetrain diagnosis-linked normalization now also lives in `lib/modules/bikeshop/config/drivetrain_canonical_data.dart` plus `lib/modules/bikeshop/services/service_wizard_service.dart`, so `cable_condition` uses anchored present-state labels in the app layer instead of inheriting weak service-history wording from live profile rows.
- `supabase/sql/core_schema.sql` now also seeds canonical `derailleur_adjustment.cable_condition` options, and `supabase/migrations/20260427235930_normalize_drivetrain_cable_condition_options.sql` has already been applied to production so that live row no longer emits `Ya reemplazados` / `Deshilachados - reemplazar` wording.
- the global `derailleur_adjustment` profile now also exposes `front_chainring_count`, `rear_cog_count`, and `freehub_type` as the upstream drivetrain-kernel review seam; when those answers are captured for a bike with missing drivetrain truth, `mechanic_job_form_page.dart` promotes canonical `drivetrainConfig`, `drivetrainSpeeds`, and `freehubType` back into `bike_profiles.technical_profile.values` on job save.
- live production inspection on 2026-04-27 confirmed that Viñabike still has `0` historical `mechanic_job_items.service_configuration_data` rows, so there is no safe historical drivetrain backfill to run yet; do not invent one until real structured service rows exist.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now also creates a base `bike_profile` on demand during service-wizard promotion when the selected bike has none yet, so explicit drivetrain/brake/bottom-bracket confirmations from real service flows are no longer blocked on pre-existing profile rows.
- `lib/modules/bikeshop/pages/pegas_table_page.dart` now hides the `Tests` filter/tab from non-debug sessions and exposes a debug-only `Prueba rápida` launcher that creates explicit DB-backed workshop fixtures for compatibility/backbone validation. Built-in scenarios currently cover a fresh `drivetrain_no_profile` bike plus reusable `rim_brake_city`, `hydraulic_disc_mtb`, `pressfit_trail_dub`, and `bmx_single_speed` bikes across `intake`, `diagnostic`, `in_progress`, `completed`, and `delivered` stages; use that harness instead of ad hoc manual setup when validating compatibility/backbone changes.
- `derailleurs` remains a service-execution field rather than the primary upstream drivetrain truth source; keep its suppression conservative and do not infer exact drivetrain layout from it when the explicit kernel questions are absent, except for the narrow wizard-local case where `front_chainring_count = 1` already proves a rear-only derailleur layout and the redundant `derailleurs` prompt should collapse automatically.
- `mechanic_job_items.service_configuration_data` now persists structured service wizard answers for executed service rows; `notes` remains the editable human-readable summary, while diagnosis-linked truths still round-trip through `mechanic_job_bikes.diagnosis_sheet_data`.
- `lib/modules/bikeshop/widgets/service_wizard_dialog.dart` now treats regular `single_select` questions as compact dropdown fields and `multi_select` questions as picker fields; do not reintroduce chip walls for ordinary wizard answer sets. Choose a checkbox, switch, segmented control, or picker for a binary value from its semantics, available width, and input capabilities rather than from a universal visual recipe.
- the same dialog now blocks confirm when required wizard questions are still empty and shows inline field-level errors instead of silently saving incomplete required fields.
- `lib/modules/bikeshop/pages/mechanic_job_form_page.dart` now stages missing rim-brake-family confirmations from brake service wizards into the selected bike profile immediately in local state and promotes them into `bike_profiles.technical_profile.values` through `BikeshopService.upsertBikeProfile()` when the job is saved, so later brake services stop re-asking the same refinement.
- the same mechanic-job wizard flow now also treats the richer bottom-bracket kernel as upstream truth for bottom-bracket services: when the bike profile already confirms `bottomBracketFamily`, `bbShellWidthMm`, `bbShellDiameterMm`, or `spindleInterface`, the wizard consumes and hides those seams; when the mechanic confirms them during `Ajuste de motor` / `Mantención de Motor`, the answers are promoted back into `bike_profiles.technical_profile.values` on save instead of staying trapped in service notes.
- `lib/modules/bikeshop/pages/bike_form_dialog.dart` now treats `freehubType` as an explicit review field with an `unknown` option, applies the safe BMX `bmx_driver` default upstream, defaults new bikes to `mountain_hardtail`, and still allows `Guardar rápido` to create the bike from the minimum upstream identity set (bike type, brand, model) before the technical kernel has been reviewed.
- `lib/modules/inventory/pages/product_form_page.dart` now gives `ProductType.service` a profile-first workflow form: regular product categories are suppressed, service codes can be generated as `SRV-<family>-<operation>-NNN`, and saving the form updates `service_product_profile_mappings` so the service catalog irrigates the workshop backbone directly instead of behaving like an almost-normal stock product.
- `supabase/sql/core_schema.sql` now seeds the missing global `service_profile_targets` row for `wheel_truing`, and `DEPLOY_VINABIKE_WHEEL_TRUING_MAPPING.sql` maps only the clearly matching service `Centrado de rueda (C/U)` to that profile; keep `Centrado Express` and `Enrayado + Centrado` intentionally unmapped until their distinct wheel profiles exist.
- `supabase/sql/core_schema.sql` now also seeds the next wheel/steering service workflow profiles `wheel_build_and_true`, `hub_service`, `tube_replacement`, `tubeless_conversion`, and `headset_service`, with `wheels` / `cockpit` target families aligned to the shared controller backbone.
- `DEPLOY_VINABIKE_WHEEL_HUB_HEADSET_MAPPINGS.sql` maps the clearly matching Viñabike services `Enrayado + Centrado`, `Servicio de Mazas (C/U)`, `Mantención Maza`, `Cambio de cámara (no incluye cámara)`, `Tubeless Viñabike`, `Tubeless Bettabikes`, and `Mantención De Dirección`; keep `Ajuste de dirección` and `Instalación Juego de Dirección` intentionally deferred until the dedicated `headset_adjustment` / `headset_install` profiles exist.
- `supabase/sql/core_schema.sql` now also seeds the bottom-bracket workflow profiles `bottom_bracket_adjustment` and `bottom_bracket_service`, both targeted to `bottom_bracket` with canonical `bottom_bracket_family`, `bb_shell_width_mm`, `bb_shell_diameter_mm`, and `spindle_interface` question values aligned to the bike intake vocabulary.
- `DEPLOY_VINABIKE_BOTTOM_BRACKET_WORKFLOW.sql` maps the live Viñabike services `Ajuste de motor`, `Limpieza y engrase de caja de motor`, and `Mantención De Motor`, and bridges the stocked `Motor`, `Ejes de motor`, and `Rodamientos Motor` categories into `category_tech_mappings.technical_family = bottom_bracket` so the existing compatibility scorer can finally rank pedalier stock against upstream bike truth.
- live audit on 2026-04-20 also confirmed that the coarse product-side technical-family bridge was still effectively brake-only in production; stocked wheel/headset categories had no active `category_tech_mappings` coverage yet despite meaningful populations in `Maza`, `Mazas`, `Llantas`, `Rayos`, `Cámaras`, `Juego de dirección`, and `Rodamientos`.
- `DEPLOY_VINABIKE_WHEEL_CATEGORY_TECH_FAMILIES.sql` is now live for those unambiguous wheel/headset categories (`hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, `bearing`) while mixed buckets like `Tubeless` / `Tripas Tubeless` remain intentionally deferred for a later template split.
- `supabase/sql/core_schema.sql` now also seeds the first real wheel/headset product ficha layer with system `spec_definitions`, `spec_templates`, and `spec_template_fields` for `hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, and `bearing`, aligned to the current bike kernel fields such as `wheel_size`, `hub_spacing_mm`, `spoke_holes`, `freehub_type`, and `valve_type`.
- `DEPLOY_VINABIKE_WHEEL_SPEC_TEMPLATES.sql` is now live and attaches those system templates to the existing Viñabike category bridge, so the product form no longer treats those wheel/headset categories as ficha-less rows.
- the `rim` template has already been expanded beyond the first thin bridge layer: the ficha now exposes workshop-useful rim detail fields such as `rim_tubeless_ready`, internal/external width, ETRTO text, ERD, material, eyelet type, wall construction, symmetry, and asymmetric offset. Do not collapse rim ficha back to just wheel size + holes + valve.
- `DEPLOY_VINABIKE_SAFE_WHEEL_PRODUCT_SPECS.sql` is live as the first conservative product-value seed for this slice. It writes only explicit truths present in product names and should stay that way until richer product data sources exist; do not bulk-guess missing widths, ERD, eyelet subtypes, or other fine rim measurements from category alone.
- chain-related drivetrain ficha in `lib/modules/inventory/pages/product_form_page.dart` is now inference-aware: `lib/modules/inventory/services/spec_engine_service.dart` passes through `spec_template_fields.helper_text`, and shared helpers in `lib/modules/bikeshop/config/drivetrain_canonical_data.dart` can auto-fill missing `chain_speeds`, suggest `chain_profile_family`, and infer `drivetrain_platform` for `chain` / `chain_link` templates only from structured width-family, speed, platform, profile, and indexing signals. Manual edits still win, stale auto-derived values are cleared when the template/category changes, and commercial brand/category/name metadata is no longer allowed into that runtime inference path.
- the same chain ficha layer now also needs `chain_outer_width_mm` as the precision seam below `chain_width_family`: internal width alone is too coarse for modern derailleur chains, so inference and compatibility must use standardized outer-width values before collapsing a narrow chain into a broad `9-11v` claim.
- do not add live Dart-side parsing of product name or description to auto-fill drivetrain ficha truth. If packaging text later needs to backfill chain/drivetrain specs, do it as an explicit DB fulfillment or migration workflow, not as runtime UI logic.
- historical 2026-04-27 drivetrain ficha used the explicit ecosystem split through `drivetrain_primary_ecosystem` and `drivetrain_declared_compatible_ecosystems`. Any historical brand-based suggestion is not technical evidence and is not authorized as the target behavior. The 2026-09-05 contract replaces the universal singular-ecosystem hierarchy with scoped relationships. The legacy `drivetrain_compatibility_family` field was removed from the active production schema on 2026-04-27 after a zero-usage audit; runtime code may still tolerate it as historical migration input, but it is no longer an active ficha field.
- live verification on 2026-04-27 confirmed two things at once: the safe structured-only backfill inserted `0` product rows in production, and the live catalog still declares speed first, width sometimes, and platform/compatibility claims only occasionally in product names. The next schema/UI step is therefore to populate and consume the explicit ecosystem split more reliably from real packaging evidence, instead of reviving or densifying the legacy interim field.
- that 2026-04-27 verification is **not** a green light for broad compatibility population yet. Population remains intentionally blocked while shifter and bottom-bracket/crankset seams stay incomplete.
- current shifter compatibility is still intentionally conservative: exact right/rear matches can rank `compatible`, but left/front and pair/universal cases must remain in `caution` until the front pull/indexing seam is modeled and tested better.
- the detailed shifter scorer now also routes `shifter_position = universal` through the same conservative two-sided path as `pair`, so live/seeded schema options no longer skip the speed/front-count checks while broad population remains blocked.
- the detailed bottom-bracket and crankset scorer now also stays conservative on nominal matches: matching family/shell/spindle or front-count facts no longer upgrades those families to `compatible`, because chainline, mounting, crank-length, and exact shell/adapter semantics are still incomplete.
- bottom-bracket ficha behavior now also gates from `bottom_bracket_family`: pressfit/BB30 families hide `bb_thread_standard` but keep `bb_shell_diameter_mm` visible as the bore seam, threaded/external-cup families suppress that raw shell-diameter field, square-cartridge families narrow `spindle_interface` to JIS/ISO, and `Hollowtech / 24mm externo` locks the interface and hides loose spindle-length/diameter fields so the product form stops allowing obviously contradictory cartridge-style combinations.
- current bottom-bracket and crankset compatibility is also intentionally incomplete: family/shell/interface seams exist, but chainline, mounting, crank-length, and related crankset-standard seams are not finished enough for broad catalog population.
- `lib/modules/bikeshop/services/bike_product_compatibility_service.dart` now provides the brake-first product compatibility scorer, `lib/shared/widgets/product_autocomplete_field.dart` can surface optional compatibility ranking/badges when a caller provides bike context, and `lib/shared/widgets/smart_product_field.dart` now forwards that context so the mechanic-job line editor no longer bypasses the same compatibility-aware search path.
- `lib/modules/bikeshop/widgets/tasks_tab_view.dart` now also resolves the current job's primary bike/profile and forwards that same compatibility context into its legacy add/edit catalog dialogs, so the older detail/calendar task surfaces do not keep bypassing the current bike-aware ranking path.
- the same scorer now also emits first-wave coarse family hints for the newly bridged wheel/headset families (`hub`, `rim`, `spoke`, `tube`, `rim_strip`, `tubeless_valve`, `tubeless_consumable`, `headset`, `bearing`, `bottom_bracket`), and when a product actually has the new wheel ficha rows it now upgrades to detailed spec-driven checks for `hub`, `rim`, `tube`, `rim_strip`, and `tubeless_valve`. `headset`, `bearing`, and `tubeless_consumable` remain advisory until upstream bike/profile truth grows beyond the current kernel.
- live inspection on 2026-04-20 confirmed that Viñabike production already uses the coarse technical-family bridge through `category_tech_mappings` + `spec_templates`: mapped brake product populations include `Pastillas` (`brake_pad`), `Calipers` (`brake_caliper`), `Manillas` (`brake_lever`), `Herraduras` (`rim_brake`), `Rotores` / `Rotor BMX` (`rotor`), and `Frenos hidráulicos completos` (`hydraulic_disc_brake` via template key).
- the current brake-first compatibility scorer now consumes that controlled bridge as the coarse fallback before detailed `product_spec_values`, so obvious family-level mismatches no longer depend entirely on ficha coverage; detailed specs still remain the stronger within-family refinement layer.
- a first live rotor-spec enrichment pass on 2026-04-18 seeded canonical rotor fields on explicit 160/180/203 mm rotor rows in Viñabike production, improving brake-spec coverage but not replacing the need for the coarse technical-family fallback.

Before continuing this implementation in a fresh chat, also read:

- `lib/modules/bikeshop/pages/pegas_table_page.dart`
- `lib/modules/bikeshop/widgets/bike_system_controller.dart`
- `lib/modules/bikeshop/config/brake_canonical_data.dart`
- `/memories/repo/bike-workshop-component-intelligence-correction.md`
- `/memories/repo/bike-workshop-memory-reconciliation.md`
- `/memories/repo/bike-workshop-service-taxonomy-audit.md`
- `/memories/repo/bike-workshop-service-wizard-profile-gating.md`
- `/memories/repo/bike-workshop-fresh-agent-handoff-2026-04-16.md`

Immediate next queue:

Validation rule for every queue item below: use the debug-only `Prueba rápida` harness in `lib/modules/bikeshop/pages/pegas_table_page.dart` and extend it if the nearest built-in scenario is insufficient.

1. Improve upstream `bike_profiles.technical_profile.values` coverage for drivetrain (`drivetrainConfig`, `drivetrainSpeeds`, `freehubType`) only through real service/profile flows, with caution around the `derailleurs` multi-select template behavior. Historical backfill stays blocked until live structured `service_configuration_data` rows exist.
2. Finish the next bottom-bracket / crankset seam before population: the bike form/read model/debug harness and bottom-bracket service flows now cover `bottomBracketFamily`, shell width, shell diameter, and spindle interface, but the broader chainline, mounting, crank-length, and exact shell/adapter seams still need tighter doctrine and scorer behavior.
3. Do not start broad compatibility population yet. Only after those bottom-bracket/crankset seams are tighter should the catalog move into cautious packaging-backed population of explicit compatibility fields.
