# Flujo del trabajo, de raíz

Estado: activo, desde el 2026-12-14. Bloque 1 aplicado y prendido.
Diseño: lienzo de Claude Design «Flujo del trabajo, de raíz» (Hoy, Corregido,
Qué cambia y Paso a paso), aprobado entero por el dueño el 2026-12-14.
Sigue a `docs/architecture/ciclo-del-trabajo-por-etapas.md` (etapas, aprobación
como hecho, puertas contables). Arquitectura: `BIKE_WORKSHOP_MASTER_SCHEMA.md`,
sección «El siguiente paso».

El dueño pidió arreglar la raíz de la tabla de trabajos antes de planificar que
Claude participe en la operación: «está todo vomitado en una pura lista». La
tabla tenía un menú con 16 estados; el coworker elegía un estado y hacía aparte
lo que ese estado significa (mandar el presupuesto, anotar el sí, facturar,
cobrar). Este archivo es el plan escrito y el registro de su ejecución.

## 1. Cuando esté terminado

- El coworker aprieta lo que hizo: Diagnosticar, Armar presupuesto, Enviar
  presupuesto, Aprobó, Empezar, Terminar, Cobrar y entregar. El estado, el
  aviso, el documento y el stock salen solos.
- Los 16 estados se quedan con su nombre, y el menú sigue ofreciéndolos todos.
- Un documento por trabajo que crece: versiones del presupuesto, una sola
  aprobación, la factura al terminar y el pago. El abono entra desde que está
  aprobado.
- Las esperas (REPUESTOS, En Pausa, Contactar) recuerdan de dónde salió el
  trabajo y vuelven ahí.
- Volver atrás arrastra lo que corresponde: la aprobación, la factura con su
  reverso, el stock y el aviso.
- Claude puede apretar después los mismos botones que un coworker, sin chocar
  con ellos.

## 2. Los bloques, en orden

| Bloque | Qué | Estado |
|---|---|---|
| 1 | El siguiente paso: un botón por trabajo, en la tabla, el teléfono, el formulario y el chat | Aplicado y prendido el 2026-12-14 |
| 2 | El presupuesto: versiones, «Reenviar» cuando cambió, una sola aprobación | Pendiente |
| 3 | El comienzo: «Nuevo trabajo» y los trabajos abiertos que figuran como cotización | Pendiente |
| 4 | La factura y el abono | Pendiente |

Cada bloque trae su interruptor, parte en sombra cuando cambia lo que hace el
taller, y se verifica con los trabajos reales antes de prenderlo.

## 3. Bloque 1: el siguiente paso

Hecho: `20261215003000_job_next_step` y `20261215013000_job_next_step_stage_by_code`,
con sus verificaciones en `supabase/manual_checks/verification/` y su vuelta
atrás en `supabase/manual_checks/recovery/`. Pruebas: `supabase/tests/job_next_step.sql`
y `test/unit/job_next_step_test.dart`. El detalle de la base está en el Master
Schema; el de las pantallas, en la fila «El siguiente paso» de
`docs/architecture/canonical-ui-surfaces.md`.

Lo que el bloque arregló, medido antes en producción:

- Desde que existe «Enviar presupuesto» (2026-12-03), 8 de los 10
  presupuestos que salieron con él dejaron el trabajo en Diagnóstico. Ahora el
  envío deja el trabajo en Esperando Aprobación.
- Los 10 que el cliente aprobó con el botón de WhatsApp esperaron a que una
  persona moviera el trabajo, desde un minuto hasta casi dos días. Ahora el sí,
  por cualquier canal, deja en COMENZAR al trabajo que no había entrado al
  taller.
- En 90 días hubo 78 recorridos distintos en 189 trabajos.

Decisiones que no estaban en el lienzo:

- **«Retiró» cierra en Cancelado.** El lienzo decía «Entregar» para el retiro
  sin servicio, pero Entregado manda el comprobante de entrega con garantía. El
  taller ya cerraba esos trabajos como Cancelado (4 de 8 en 90 días).
- **Un trabajo viejo sin estado elegido** toma la etapa de su texto: proponía
  «Diagnosticar» a uno terminado (R-94 de `AGENT_ROOT_FIX_PLAN.md`).

Cómo se mide si el botón acierta: `mechanic_job_step_agreement` cruza cada
cambio con lo que el botón proponía antes. Antes de prenderlo, con las líneas
que existían en cada momento, coincidía con el botón en el 45,9 %, con una
salida en el 18,4 %, quedaba en la misma etapa en el 7,6 % y era distinto en
el 27,6 %, casi siempre un salto de varios pasos. La revisión de la primera
semana con el botón prendido compara esas cifras y mira los «distinto»: si se
repite un salto, la regla le debe una salida.

## 4. Primer bloque pendiente

Bloque 2, el presupuesto. Medido el 2026-12-14, en los 90 días anteriores:
31 trabajos con un presupuesto enviado por WhatsApp (desde el 2026-11-05) y
34 envíos. Sólo 3 se reenviaron, siempre con el mismo monto; en cambio, 12 de
los 31 tienen hoy un total distinto del que vio el cliente (4 subieron y 8
bajaron). Lo que falta es que el cambio se vea y se reenvíe en un toque, no
otra forma de mandarlo.
