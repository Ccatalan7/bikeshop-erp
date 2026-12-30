# Los servicios del taller

Cómo se clasifica un servicio, qué pregunta «Configurar» y a qué perfil pertenece.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

## Lo contestado, como lo lee el cliente (2026-12-30)

Lo que se contesta en «Configurar» queda escrito en la línea del trabajo
(`mechanic_job_items.notes`), y de ahí pasa al presupuesto, a la factura y al
papel de entrega. Por eso va como un dato y no como la pregunta:

| Lo que ve el taller al agregarlo | Lo que queda en la línea y lee el cliente |
|---|---|
| ¿Qué desviadores? Trasero, Delantero | Desviadores: delantero y trasero |
| ¿Cambiar también la funda? Sí | Cambio de funda: sí |
| Estado de piolas y fundas: Alta fricción / recorrido duro | Piolas y fundas: duras |
| ¿Revisar los desviadores? No | (nada) |

- **El dueño es `serviceAnswerText`** (`lib/modules/bikeshop/config/service_answer_copy.dart`): el
  nombre de cada dato por la clave de su pregunta, y la respuesta corta. Lo usan
  `ServiceWizardService.buildSummary`, el trabajo y el diálogo.
- **Un «no» no se escribe**: en la línea va lo que se hace y lo que se encontró. La
  respuesta entera sigue en `service_configuration_data`.
- El formato `Dato: respuesta · Dato: respuesta` no cambia: `jobLineNote` lo
  separa de la indicación que alguien escribió.
- **Una pregunta nueva** necesita su nombre ahí. Si falta, sale la pregunta sin los
  signos, y `service_wizard_summary_test.dart` lo avisa cuando se actualiza la foto
  de las preguntas vivas.
- El texto de las preguntas vive en la base (`service_profile_questions.label` y
  `options_json`), con las palabras del taller desde `20261231361000`. Los de freno
  y transmisión los completa la app (`brake_canonical_data.dart`,
  `drivetrain_canonical_data.dart`).

## El formulario de un servicio (2026-12-30)

`/inventory/services/new` y `/inventory/services/:id/edit` (`ProductFormPage` con
`ProductType.service`). Se llena: nombre, categoría, «Al agregarlo, pregunta»,
código, precio, costo si se conoce, IVA, qué incluye, foto y tienda. Debajo de «Al
agregarlo, pregunta» van las preguntas del elegido.

- **Guardar no toca lo que pregunta si no se alcanzó a leer** (`_knowsServiceProfile`).
  Antes, cambiar el precio con el formulario recién abierto le borraba las
  preguntas al servicio.
- Las reglas de abajo (qué capa es dueña de cada respuesta) son para quien
  programa: no van en la pantalla. Estuvieron ahí hasta ese día, en dos pestañas y
  tres tarjetas.

## Guided Service Layer

Current schema anchors:

- `service_profiles`
- `service_product_profile_mappings`
- `service_profile_questions`

Purpose:

- centralized question definitions for known service products
- wizard metadata and summaries for service configuration

Important architectural rule:

The service wizard is not allowed to become a parallel technical truth source.

That means:

- questions are centrally defined
- answers are useful only if they either:
  - update diagnosis-relevant fields in the diagnosis sheet, or
  - remain execution/configuration notes on the service row

Answers should not silently become a second unofficial diagnosis model.

### Diagnosis-Linked Wizard Field Contract

If a wizard question projects into structured diagnosis, it must match the canonical diagnosis field semantics exactly.

That means:

- the question key alone is not enough; its allowed values and labels must also match the shared diagnosis field definition
- a diagnosis-linked wizard question is not allowed to introduce weaker local shorthand once that answer is used as visit truth
- if the live profile options are vaguer, more action-oriented, or more history-oriented than the canonical diagnosis field, do not expand that question further into the backbone until the profile is normalized
- execution-only questions may remain looser, but they must stay on the service row and must not be promoted silently into `diagnosis_sheet_data`, `bike_profiles`, or bike memory projections

### Current implementation status

Current brake/drivetrain adapter behavior:

- diagnosis-relevant overlaps from wizard answers can project into the diagnosis sheet
- diagnosis-linked drivetrain answers now round-trip through structured visit truth instead of only lifting overall status: `chain_wear` maps to `DrivetrainDiagnosisSheet.chainWearPercent`, and `cable_condition` maps to `DrivetrainDiagnosisSheet.cableCondition`
- diagnosis-linked brake and drivetrain wizard questions are now gated in the app layer by a shared semantic field-definition registry in `lib/modules/bikeshop/config/diagnosis_field_definitions.dart`; a question is only marked as diagnosis-linked when its normalized key, question type, and option set match that shared definition exactly
- drivetrain diagnosis-linked normalization now lives in `lib/modules/bikeshop/config/drivetrain_canonical_data.dart` plus `ServiceWizardService`, so `cable_condition` no longer depends on page-local labels and can expose anchored present-state meanings such as high friction, corrosion, or housing damage instead of service-history wording
- execution/configuration answers stay in the service row summary
- row location is preferred over wheel/position text inside the wizard
- the job form now pre-fills and hides redundant brake wizard questions when the selected bike profile plus row targeting already resolve them

Live production note verified on 2026-04-14:

- `service_profiles` and `service_profile_questions` currently resolve as global template rows with `tenant_id = null`
- tenant scoping currently lives on `service_product_profile_mappings`

This matters because service-wizard investigation must not assume the profile/question rows are tenant-scoped just because the mapping rows are.

### Current architectural gap

The wizard is not yet fully profile-aware.

Examples of what still needs to happen:

- brake flows should keep expanding beyond `brake_type` so more service families consume upstream profile truth consistently
- drivetrain flows still need broader reuse of upstream compatibility truth beyond the currently safe `2x/3x` derailleur prefill case
- if profile says `rim`, every remaining downstream service flow should keep suppressing rotor-only assumptions
- the first semantic field-definition layer now exists for the current brake/drivetrain diagnosis-linked questions, but the broader diagnosis/editor system is still not fully schema-driven and some live mapped questions outside that normalized subset remain too vague or encode service-history semantics instead of present diagnosis truth
- verified 2026-09-27 on the live `Enrayado y Centrado` profile (`service_family = wheels`): `wheel_size`, `hole_count` and `brake_type` restate upstream truth that `bike_profiles` already carries (wheel size, front/rear spoke holes, `brakeType`), yet `_buildServiceWizardDialogConfig` has no `wheels` branch, `_buildPromotedBikeProfileFromServiceWizard` promotes nothing for wheels and `_applyWizardAnswersToDiagnosis` ignores the family. For wheel services the wizard is today a parallel truth store, which the Prohibited Drift Patterns forbid. The job-row redesign must close this: known facts are shown and not asked, missing ones are promoted, rim and spoke state is edited on the `rear_wheel`/`front_wheel` diagnosis target, and only `hub_selected`, `rim_selected`, `spoke_model` and `build_pattern` stay in `service_configuration_data`. Brakes promote only `rimBrakeFamily`, so a disc `brake_type` chosen in a brake service is not yet written back to the ficha either

### Live service catalog audit verified on 2026-04-14

Production reality for Viñabike currently looks like this:

- there are many billable service products in `products` with `is_service = true`
- only a small subset is mapped through `service_product_profile_mappings` into structured `service_profiles`
- current `products.category_name` is not a reliable workflow taxonomy for services
  - most service rows have an empty category
  - a smaller subset is just labeled `Servicio`

This means the current service catalog is operationally useful for billing, but still too weak as a technical workflow model.

The service form must respond to that weakness directly:

- service creation/edit should treat `service_product_profile_mappings` as the primary workshop linkage
- weak display metadata such as `products.category_name` may remain optional catalog info, but should not be the main control that decides workshop semantics for service rows
- when a service is linked to a `service_profile`, the form should expose that downstream backbone explicitly at creation time: structured profile, target family / position mode, and concise client-facing summary guidance

## Service Taxonomy Direction

The service layer should not be modeled as a flat list of billable names.

It should be modeled with the same backbone logic as diagnosis, products, and bike memory.

This is also not brake-specific.

Every service family must eventually follow the same upstream/downstream contract:

- durable technical specs live in catalog + bike profile truth
- visit findings live in diagnosis
- execution-only details live on the service row
- product/service compatibility reuses the same canonical keys as the bike profile

If a future wheel, suspension, headset, bottom-bracket, hub, e-bike, or cockpit service needs a new durable compatibility fact, that fact must be added to the upstream bike/profile/product vocabulary instead of being invented first as a wizard-only answer.

### Core rule

Every structured service should be classifiable by at least:

- top-level system
- component or target slot
- operation / service type

Examples:

- rotor truing = system `brakes`, component `rotor`, operation `true`
- rotor decontamination = system `brakes`, component `rotor`, operation `decontaminate`
- brake bleed = system `brakes`, component `hydraulic_circuit`, operation `bleed`
- derailleur adjustment = system `drivetrain`, component `derailleur`, operation `adjust`
- wheel truing = system `wheels`, component `rim_spoke_system`, operation `true`

### Recommended hierarchy

Use this logical order:

1. system
2. component slot
3. service profile / operation
4. concrete billable product/service row

This is the important distinction:

- `service_profiles` should become the normalized operational templates
- service products in `products` should remain the sellable catalog rows that point to those templates
- diagnosis, service wizards, product suggestions, and bike memory should all reason through the same system/component vocabulary

### Top-level systems

The first-level system taxonomy should be small and workshop-native.

Recommended v1 set:

- drivetrain
- brakes
- steering
- wheels
- suspension
- tires
- frame
- cockpit
- e_bike_drive
- general

Do not explode the top level too early.

### Component slot examples

Within a system, use component slots that can be shared across diagnosis, parts, and services.

Examples:

- brakes: rotor, brake_pad, caliper, lever, hose, hydraulic_circuit, cable_housing
- drivetrain: chain, cassette, chainring, derailleur_front, derailleur_rear, shifter
- wheels: rim, spoke, hub_front, hub_rear, nipple
- steering: headset, stem, handlebar
- suspension: fork, rear_shock
- tires: tire, tube, tubeless_valve, sealant

### Why this is better than a flat category field

Because the same taxonomy can power:

- diagnosis target selection
- service-aware wizard filtering
- product/part recommendations
- bike memory observations and interventions
- timeline grouping and reporting

The current `category_name` field on products is too weak and too inconsistent to do that job.

### Relationship to existing code

This direction intentionally reuses the existing targeting language already present in workshop flow:

- `system_key`
- `component_slot_key`
- `location_key`

Those keys already exist in job-item and bike-memory orchestration, so the service taxonomy should evolve by strengthening that vocabulary, not by inventing a second parallel category model.

### Practical mapping rule

For each service product:

- keep the product row for pricing, billing, and tenant catalog management
- map it to one normalized `service_profile`
- ensure the profile declares at least the intended system and default component slot
- let the row-level target metadata refine front/rear/left/right or explicit component targeting at execution time
- make that mapping visible in the service form itself so the operator is not editing a blind billable row with hidden workshop semantics

### Current migration implication

The service area is underdeveloped today because most service products are still unmapped.

That means the next normalization pass should focus on:

1. mapping existing live service products into normalized profiles
2. assigning each structured profile a clear system and component slot
3. letting diagnosis and wizards consume those same targets
4. only then expanding into richer customization and product recommendation logic
