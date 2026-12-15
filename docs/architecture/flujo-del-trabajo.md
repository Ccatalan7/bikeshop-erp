# Flujo del trabajo, de raíz

Estado: activo, desde el 2026-12-14. Bloques 1 y 2 publicados (1.0.110 y
1.0.111); bloque 3, «Recibir», construido el 2026-12-15.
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
| 2 | El presupuesto: versiones, «Reenviar» cuando cambió, una sola aprobación | Versiones en la base y en pantalla el 2026-12-15; falta la casilla del sí y bajar el PDF de una versión |
| 3 | El comienzo: «Recibir» en vez del formulario completo, con el sí del mesón | Construido el 2026-12-15, con su interruptor |
| 4 | La factura y el abono, y el tipo del trabajo que hoy cambia al facturar | Pendiente |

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

## 4. Bloque 2: el presupuesto

Bloque 2, el presupuesto. Medido el 2026-12-14, en los 90 días anteriores:
31 trabajos con un presupuesto enviado por WhatsApp (desde el 2026-11-05) y
34 envíos. Sólo 3 se reenviaron, siempre con el mismo monto; en cambio, 12 de
los 31 tienen hoy un total distinto del que vio el cliente (4 subieron y 8
bajaron). Lo que falta es que el cambio se vea y se reenvíe en un toque, no
otra forma de mandarlo.

Lo que existe: un solo aviso `quote_ready` por trabajo, que cada reenvío pisa;
de los envíos anteriores sólo queda el mensaje con su monto. El sí ya guarda la
foto de lo aprobado (`mechanic_job_quotation_content_snapshot`). El botón
«Reenviar presupuesto» ya lo propone el bloque 1 cuando el total cambió.

El bloque, según el lienzo:

- Cada envío que sale guarda su versión: número, total, la foto de las líneas,
  el mensaje y la hora. Un reenvío sin cambios suma el envío a la misma
  versión.
- La versión dice qué cambió frente a la anterior y frente a lo que hay hoy
  («+ Pastillas de freno, $14.000»), en la ficha y en la franja del chat. El
  botón compara las líneas, no sólo el total.
- El sí queda atado a la versión que vio el cliente.
- Si el cliente no contesta en dos días, un recordatorio por WhatsApp. Ya
  existía desde el ciclo del trabajo (B6.2, `taller_presupuesto_recordatorio_v1`)
  y estaba en sombra; se encendió el 2026-12-14 con su revisión.
- Cada envío guarda también su PDF.
- La casilla `approved_by_customer` deja de ser un dato propio: se lee del
  hecho (`mechanic_job_approvals`).
- Cómo se prueba (lienzo): los presupuestos ya enviados cuentan su historia
  completa, con sus envíos, montos y el sí.

Hecho el 2026-12-15 (`20261215040000_job_quote_versions`): cada envío guarda
su versión y la ficha, la tabla y el chat dicen «Enviado v1» y lo que cambió
desde el envío, con «Reenviar presupuesto». La historia de los 29 presupuestos
enviados se rehízo de sus mensajes. El diseño de la pantalla es el tablero
«Lo que vio el cliente, al lado del sí» del lienzo. Falta: que
`approved_by_customer` se lea del hecho y poder bajar el PDF de una versión
anterior (lo que dibuja el PDF ya queda guardado).

## 5. Bloque 3: así parte un trabajo

Medido el 2026-12-15, los trabajos creados en los 90 días anteriores: 168
nacieron como presupuesto con bicicleta, 15 como componente, 3 como cotización
sin objeto, 2 como garantía y 1 como «Facturar ahora». Ninguno como «Venta /
cobro». De 237 trabajos en 120 días, 5 tenían una entrega comprometida. Los
componentes recibidos en un año: rueda trasera 12, rueda delantera 5, cámara 2.
El aviso «Trabajo recibido» no salió por falta de celular 9 veces en 90 días
(`no_mobile`).

Hecho, según el tablero «Así parte un trabajo» del lienzo:

- «Recibir» es el modo de alta del formulario de siempre, no otra pantalla: el
  mismo guardado (`_saveJob`), el mismo editor de líneas y las mismas reglas.
  Pregunta quién es, qué deja (Bicicleta, Componente, Sólo cotiza, Garantía),
  qué pide y el presupuesto. El tipo lo decide «Deja» y el documento no se
  elige: todo trabajo nace con su presupuesto.
- «Aprobó en el mesón» anota el sí en persona después de las líneas; el bloque
  1 deja el trabajo en COMENZAR. Ensayado en producción dentro de `begin …
  rollback`: alta en Pendiente, sí en persona, presupuesto aprobado y COMENZAR.
  El aviso «Trabajo recibido» lo encola cada minuto el proceso de avisos desde
  el recibo del alta, y COMENZAR no lo descarta.
- «Sin celular» se ve al elegir al cliente, con «Agregar celular», que guarda
  sólo el teléfono.
- «Nuevo trabajo» de la tabla ya no pregunta el tipo, y «Venta / cobro» sale del
  alta.
- Interruptor `company_settings.job_intake_mode`: con `on` abre «Recibir»;
  apagado, sin fila o sin poder leerlo, el formulario de antes. Se prendió el
  2026-12-15; las versiones anteriores de la app no lo leen.

Decisión que no estaba en el lienzo: **el tipo del trabajo va con el bloque
4.** Los 12 trabajos abiertos con bicicleta que figuran como cotización lo
están porque el tipo pasa de cotización a servicio al facturar
(`convert_mechanic_job_to_billable_service_internal`). Ese momento es el que
rehace el bloque 4 (la factura nace al terminar), y 52 funciones de la base
leen `workflow_kind = 'quotation'` como «presupuesto todavía sin factura». Se
cambian juntos, con la prueba de los reportes antes y después.

## 6. Después de los cuatro bloques

El lienzo también aprobó «La fila abierta»: «⋯» abre la fila en su sitio, sin
menú flotante, con las etapas ordenadas (atrás, aquí, adelante), las esperas
aparte, el documento (presupuesto, aprobado, factura, pago) y lo que le llegó
al cliente. Reemplaza al menú de estados, así que va recién cuando el botón
esté probado («no toca el menú de hoy hasta que esté probado»). Después,
Claude en la operación: aprieta los mismos botones que un coworker, con su
nombre en el registro y con «Deshacer».
