# Flujo del trabajo, de raíz

Estado: activo, desde el 2026-12-14. Bloques 1, 2 y 3 publicados (1.0.110,
1.0.111 y 1.0.112) y los tramos 1 a 3 del bloque 4 prendidos; las fases, que
reemplazan la pantalla del bloque 1, construidas el 2026-12-15 (§3).
Diseño: lienzo de Claude Design «Flujo del trabajo, de raíz» (Hoy, Corregido,
Qué cambia y Paso a paso), aprobado entero por el dueño el 2026-12-14, y
«Fases del trabajo», aprobado el 2026-12-15.
Sigue a `docs/architecture/ciclo-del-trabajo-por-etapas.md` (etapas, aprobación
como hecho, puertas contables). Arquitectura:
`docs/architecture/claude-en-los-chats.md`, sección «El siguiente paso».

El dueño pidió arreglar la raíz de la tabla de trabajos antes de planificar que
Claude participe en la operación: «está todo vomitado en una pura lista». La
tabla tenía un menú con 16 estados; el coworker elegía un estado y hacía aparte
lo que ese estado significa (mandar el presupuesto, anotar el sí, facturar,
cobrar). Este archivo es el plan escrito y el registro de su ejecución.

## 1. Cuando esté terminado

- El coworker aprieta lo que hizo: Diagnosticar, Armar el presupuesto,
  Enviarlo, cómo aprobó, Empezar, Terminar, Cobrar y, ese día u otro,
  Entregar. El estado, el aviso, el documento y el stock salen solos.
- Los 16 estados se quedan con su nombre. La pantalla abre los de la fase en
  que va el trabajo; los de las otras dos están a un toque.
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
| 1 | El siguiente paso en la tabla, el teléfono, el formulario y el chat | Regla activa desde el 2026-12-14. Fases desde el 2026-12-15. «Estado» y «Sigue» juntos en la tabla, en prueba desde el 2026-12-19 |
| 2 | El presupuesto: versiones, «Reenviar» cuando cambió, una sola aprobación | Versiones en la base y en pantalla el 2026-12-15; falta la casilla del sí y bajar el PDF de una versión |
| 3 | El comienzo: «Recibir» en vez del formulario completo, con el sí del mesón | Construido el 2026-12-15, con su interruptor |
| 4 | La factura y el abono, y el tipo del trabajo que hoy cambia al facturar | Tramos 1 a 3 (la factura nace al terminar o entregar, se anula al cancelar y se reabre al volver) aplicados y prendidos el 2026-12-15; tramos 4 a 6 pendientes (§6) |

Cada bloque trae su interruptor, parte en sombra cuando cambia lo que hace el
taller, y se verifica con los trabajos reales antes de prenderlo.

## 3. Bloque 1: el siguiente paso

Hecho: `20261215003000_job_next_step` y `20261215013000_job_next_step_stage_by_code`,
con sus verificaciones en `supabase/manual_checks/verification/` y su vuelta
atrás en `supabase/manual_checks/recovery/`. Pruebas: `supabase/tests/job_next_step.sql`
y `test/unit/job_next_step_test.dart`. El detalle de la base está en el Master
Schema; el de las pantallas, en la fila «Las fases del trabajo» de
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
  «Diagnosticar» a uno terminado (R-94 de `AGENT_ROOT_FIX_PLAN.md`). Desde el 2026-12-28 la base no deja que el texto y el
  elegido digan cosas distintas.

Cómo se mide si el botón acierta: `mechanic_job_step_agreement` cruza cada
cambio con lo que el botón proponía antes. Antes de prenderlo, con las líneas
que existían en cada momento, coincidía con el botón en el 45,9 %, con una
salida en el 18,4 %, quedaba en la misma etapa en el 7,6 % y era distinto en
el 27,6 %, casi siempre un salto de varios pasos. La revisión de la primera
semana con el botón prendido compara esas cifras y mira los «distinto»: si se
repite un salto, la regla le debe una salida.

### Las fases (2026-12-15)

La primera pantalla del bloque 1 fue una columna «Siguiente» con un botón
lleno por fila. El dueño la rechazó el mismo día: repetía lo que ya decían
«Estado» y «Etapa», y una columna entera de botones llenos no guía a nadie.
Definió lo que faltaba: «no son solamente 5 etapas, hay diferentes fases», cada
una con sus estados y sus pasos, y el resto de las columnas muestra lo que
corresponde a la fase.

Hecho (`20261215100000_job_phases`, aplicada el 2026-12-15 con su verificación
y su vuelta atrás; el detalle está en `metricas-de-operacion-del-taller.md` y en la fila «Las fases
del trabajo» de `docs/architecture/canonical-ui-surfaces.md`):

| Fase | Pasos | Estados |
|---|---|---|
| Recepción | Diagnóstico, Presupuesto, Aprobación | Pendiente, Diagnóstico, Presupuesto, Contactar, Esperando Aprobación |
| Taller | Comenzar, En curso, Terminado | COMENZAR, En Curso, En Pausa, REPUESTOS, Probado |
| Entrega | Factura, Pago, Entrega | Terminado, Retiro sin servicio, Entregado |

Cancelado no tiene fase: se llega desde cualquiera. Los estados y las cinco
etapas de la base no cambian; las etapas siguen rigiendo las reglas (motivo al
volver, esperas, puertas contables) y cada una cae en una fase.

- **Cobrar y entregar son dos pasos.** El dueño: hay quien paga cuando está
  terminada y la retira días después. Medido en 60 días: 22 trabajos se pagaron
  antes de entregarse (hasta 25 días antes) y 8 se entregaron antes de pagarse.
  `collect_deliver` ya no se propone; la base todavía lo entiende, por las apps
  que no se han actualizado.
- **Lo que falta de una fase anterior va primero.** Con un presupuesto en el
  taller, o ya terminado, sin la aprobación anotada, la regla proponía
  «Empezar» o «Cobrar» al lado de un estado que dice «Revisar: sin el sí».
- **Se vuelve atrás desde el mismo lugar.** En 120 días hubo 796 cambios de
  estado y 25 hacia una fase anterior.
- **Un retiro sin servicio puede no pasar por el taller:** ahí el taller
  muestra sólo lo que alcanzó a pasar.

Lo que enseñó: antes de agregar algo a la tabla, mirar si ya hay una pieza que
diga lo mismo. Si la hay, se rediseña ésa; una columna nueva al lado la
repite.

### Estado y Sigue en la tabla (2026-12-21, pendiente de publicación)

El riel de Etapa confundía el paso actual con el siguiente y tapaba otras
filas al cruzarlas con el mouse. La tabla y la tarjeta del teléfono usan
`JobStatusStepCell`. La ficha y la franja del chat conservan `JobPhaseCell`.

- **Estado** conserva el color y el menú de estados. Debajo va el tiempo desde
  el cambio y la aprobación o el presupuesto. Si hay algo que revisar o
  repuestos pendientes, ese aviso va primero. Se mantienen los motivos al
  volver, cancelar o reabrir, las decisiones de garantía y los repuestos.
  Cada bici tiene su propio menú. En una venta manda la factura y en un
  eliminado queda el motivo.
- **Sigue** muestra el destino del primer paso de `JobNextPlan`. Con
  `job_move_mode` activo, Hoy, el cierre y el asistente conservan «que el cliente
  apruebe» cuando ya vio el presupuesto vigente, aunque Sigue permita pasar
  al taller. Una espera sin repuesto individual conserva «Llegó». Rechazar la
  garantía o cubrirla fuera de plazo o sin fecha pide una línea de motivo
  en el mismo recuadro. Cuando corresponde armar, enviar o reenviar un
  presupuesto, o anotar un sí sin mover la bici, muestra la acción. El envío
  por WhatsApp requiere confirmación. Si el plan falta, ya cambió de estado
  o no propone un paso, se omite la derecha. Tampoco aparece en una bici de
  la fila expandida ni en un trabajo entregado y pagado.
- **Al pulsar** se usa `runJobNextStep`. Si falta el sí se pregunta cómo
  aprobó. «Sin aprobación» sólo aparece en los cambios que ya lo admitían.
  Con saldo y ambos pasos disponibles se elige entre cobrar o entregar sin
  cobrar. Después del pago el aviso ofrece entregar si corresponde. Una
  bici ya entregada con saldo sólo ofrece cobrar. «Diagnóstico» y «Armar
  presupuesto» abren el diagnóstico rápido si a la bici le falta (R-250). Los
  cambios de estado tienen «Deshacer» abajo diez segundos y, hasta los diez
  minutos, arriba del menú de Estado (R-369). El segundo clic en Sigue antes
  de 450 ms se descarta incluso si la fila cambió de lugar.
- **Estado ▾ → Pasos del trabajo** conserva las tres fases, las marcas y
  fechas, las horas de taller abierto del tramo, las versiones, los montos
  y las acciones de cada fase. Ahí se puede diagnosticar, armar, enviar,
  reenviar o ajustar, aprobar por canal, deshacer el sí, rechazar, pedir o
  notificar cambios, contactar, empezar, pausar, retomar, gestionar
  repuestos, terminar, volver, cobrar, entregar o registrar un retiro sin
  servicio. Sin plan vigente sólo se muestra el resumen que permite el
  estado. Los hitos completos siguen en «Tiempos del trabajo».

En la tabla la pieza mide 262 × 48, con 214 para Estado y 48 para Sigue.
El ícono y la flecha quedan a la vista. El paso se desliza sobre el estado
al apuntar a Sigue o darle foco. Pasar por la fila no abre el detalle.
En teléfono el control ocupa el ancho disponible y reserva 56 × 54 para
Sigue. El primer toque muestra el paso, el segundo lo ejecuta. Tocar fuera
o dejar pasar seis segundos lo cierra. El lector de pantalla lo activa en
un paso. Estado conserva el orden guardado y la ordenación de la tabla.
Si se guardó sólo Etapa se aprovecha ese lugar.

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

## 6. Bloque 4: la factura y el abono (plan)

Según el lienzo: «Terminar» deja la factura confirmada con lo instalado, y ese
mismo día sale el stock y queda el asiento; «Facturar presupuesto» deja de
existir; el abono se recibe desde que hay aprobación y se descuenta al cobrar;
volver atrás anula la factura con su reverso. Es B5.1 y B5.2 del ciclo del
trabajo, que anotan en sombra desde el 2026-12-07
(`mechanic_job_accounting_gate_action`, interruptor `job_accounting_gates_mode`).

La semana en sombra, revisada el 2026-12-15 (20 pasos por las puertas):

- **Terminado, 10.** «convertir» en 4: PG-00731 se facturó y pagó ese día;
  PG-00744 tiene la factura en borrador desde el 12-12 y la puerta la habría
  confirmado el 10-12; PG-00745 pasó dos veces y quedó confirmada el 12-12.
  «revisar_sin_si» en 4: en dos (PG-00735, PG-00755) el sí se anotó después y
  se pagó ese día, así que el sí que llega con el trabajo ya terminado tiene que
  facturar en ese momento; PG-00756 sigue terminado sin el sí y PG-00753 volvió
  a COMENZAR. «nada» en 2: una garantía en $0 y PG-00758, que en ese momento
  sumaba $0.
- **Entregado, 9.** Seis pagados, uno confirmado sin saldo, uno sin factura y uno
  con la factura en borrador: los dos últimos ya los marca «Revisar».
- **Cancelado, 1**, sin factura.

Tramos, cada uno con su migración, su ensayo en `begin … rollback` contra los
cuadres (`just db-accounting`, documento por documento) y su relectura:

1. **Terminado factura.** En `on`: confirmar el borrador; convertir el
   presupuesto con el sí y facturarlo; crear la factura de un servicio sin
   ella. Sin el sí no hace nada y el trabajo queda en «Revisar»; si el sí llega
   con el trabajo terminado, la puerta corre en ese momento. Nunca frena el
   cambio de estado: si algo no cuadra, pasa igual y queda marcado.
2. **Cancelado y Entregado** (B5.2): anular con su reverso, descartar el
   borrador, dejar escrita la deuda.
3. **Volver desde Terminado o Entregado** reabre la factura sin pagos, con su
   reverso. El plan decía «anula»; quedó en borrador con su mismo número, igual
   que «Deshacer» y que «Volver a borrador» en Ventas: el próximo «Terminar»
   confirma ese documento, en vez de gastar un número por cada vuelta.
4. **El abono**: «Registrar abono» desde la aprobación, a una cuenta de
   anticipos de clientes, descontado al cobrar.
5. **La pantalla**: sale «Facturar presupuesto»; «Cobrar» cobra el saldo (la
   entrega ya es otro paso, §3); «Lista para el retiro» dice el total y lo que
   falta.
6. **El tipo del trabajo** deja de cambiar al facturar (§5), con los reportes
   antes y después.

### Tramo 1, aplicado (20261215070000, prendido el 2026-12-15)

El detalle está en `docs/architecture/claude-en-los-chats.md` («La factura nace al
terminar»).

**Prueba.** `supabase/tests/job_invoice_at_finish.sql` pasa sus 33 casos. Las
13 pruebas que ya tocaban el comando de estado, el sí y las puertas siguen en
verde.

**Ensayo contra producción,** dentro de `begin … rollback`, con la migración
en la misma transacción:
- **PG-00752**, presupuesto con el sí: se convirtió y quedó facturado con la
  fecha del día. Su asiento lleva $52.000 de venta y $11.724 de costo contra
  inventario, y las piezas salieron del stock.
- **PG-00471**, con la factura en borrador: quedó confirmada con su asiento.
- **PG-00754**, sin el sí: terminó sin factura.
- **PG-00750**, ya confirmada: no se tocó.
- **«Deshacer»** sobre PG-00752 devolvió el borrador, borró el asiento y
  repuso el stock.
- **Los cuadres** (`accounting_integrity.sql`, antes, después y tras deshacer)
  no cambiaron.
- No se gastó ningún número de trabajo, factura ni asiento.

### Tramo 1b, aplicado (20261215110000, 2026-12-15)

Un sí que llega con el trabajo ya terminado por el botón de WhatsApp o el
portal deja la factura en ese momento, igual que registrado en la app. Los tres
caminos llaman una sola puerta (`mechanic_job_invoice_late_approval_internal`)
al final de su comando, nunca desde un disparador ni a mitad de él.

- **Prueba.** `supabase/tests/job_late_approval_invoices.sql` (21 casos). La
  primera vuelta encontró que el portal no facturaba: ahí aprueba el cliente,
  con su sesión, y la conversión exige ser del taller. Las 15 pruebas vecinas
  siguen en verde.
- **Ensayo contra producción,** en `begin … rollback`: PG-00753 terminado sin
  la aprobación y aprobado con el botón quedó facturado por $12.000, con su
  asiento cuadrado; los cuadres no cambiaron.
- **Lo escrito en el chat** con el trabajo en marcha lo registra una persona
  («Por WhatsApp» en las fases). Claude en los chats cierra su propuesta cuando
  el trabajo ya partió; desde el 2026-12-04 pasó con 2 de 5, y las dos ya
  tenían su aprobación por otro canal.

**Lo que cambia en el taller.** Con la factura confirmada al terminar, el
formulario protege productos y precios, que se corrigen desde la factura (ella
rehace stock y asiento). En los 60 días anteriores, 9 de 92 trabajos
terminados recibieron una línea nueva después de terminar. Con el tramo 3,
volver el trabajo al taller los deja corregir en su formulario.

### Tramos 2 y 3, aplicados (20261215220000, 2026-12-15)

El detalle está en `docs/architecture/claude-en-los-chats.md` («La factura sigue al
trabajo»). Es sólo base: rige para cualquier versión de la app.

**Lo medido, en 120 días:**
- 58 de 211 entregas no pasaron por Terminado; en la mitad, la factura se hizo
  recién después de entregar.
- 16 vueltas desde Terminado o Entregado, contando Retiro sin servicio y sin
  contar Contactar; 10 de esos trabajos tienen hoy la factura pagada, así que
  «con pagos no se toca» es el caso más común.
- 24 cancelados; ninguno tiene hoy la factura viva.

**Prueba.** `supabase/tests/job_invoice_follows_the_job.sql` (60 casos) y las 60
pruebas que tocan estados, aprobaciones o anulaciones, en verde. Encontró que
deshacer una vuelta sobre un trabajo entregado no reponía la factura: el
disparador viejo ya la había pasado a `sent`.

**Ensayo contra producción,** en `begin … rollback`, con seis trabajos reales:
- **PG-00745**, confirmada sin pagos: al volver quedó en borrador, sin asiento y
  con su pieza en stock; al deshacer, confirmada con su fecha; al cancelar,
  anulada; al deshacer, repuesta.
- **PG-00744**, con la factura en borrador, y **PG-00752**, presupuesto aprobado:
  entregados, quedaron facturados con su asiento y su stock. Cancelado y
  retomado, el segundo siguió con una sola factura.
- **PG-00718**, pagado: volver y cancelar no tocaron nada.
- **PG-00756**, sin aprobación: se entregó sin factura y la aprobación la dejó.
- **PG-00749**, garantía cubierta: su documento siguió llevándolo su disparador.
- **Los cuadres** (`accounting_integrity.sql`) no cambiaron.

**En la pantalla,** un cancelado con la factura viva (con pagos, o porque no se
pudo anular) entra a «Revisar una vez» con «Revisar: con factura».

## 7. Después de los cuatro bloques

El lienzo también aprobó «La fila abierta»: «⋯» abre la fila en su sitio, sin
menú flotante, con las etapas ordenadas (atrás, aquí, adelante), las esperas
aparte, el documento (presupuesto, aprobado, factura, pago) y lo que le llegó
al cliente. Reemplaza al menú de estados, así que va recién cuando el botón
esté probado («no toca el menú de hoy hasta que esté probado»). Después,
Claude en la operación: aprieta los mismos botones que un coworker, con su
nombre en el registro y con «Deshacer».

## Tramo 4, el abono: en la base y apagado (2026-12-15)

`20261215230000_job_deposits.sql` está en producción con
`company_settings.job_deposits_mode` en `off`: nada cambia hasta prenderlo.

- **Prendido**, lo que se cobra con el trabajo sin terminar es un abono: el pago
  se registra ese día, la factura sigue en borrador, el trabajo se sigue
  editando y el dinero queda en 2140 «Anticipos de Clientes». «Terminar» o
  «Entregar» confirman la factura con el abono aplicado
  (`sales_payment_applications`). Volver, cancelar y «Deshacer» no lo pierden.
- **Ensayado** en `begin … rollback` con siete trabajos reales: los cuadres no
  cambiaron y los anticipos igualaron a los abonos en espera. `just
  db-accounting` lo sigue comparando.
- **Falta la pantalla antes de prenderlo:** «Abonado» y «Pagado» sobre un
  borrador, «Revisar: con abono» en un cancelado, el nombre del asiento en el
  diario y `chat_review_lookup`. Se prende cuando el Mac del taller tenga esa
  versión (`workshop_command_attempts.app_version`).
- **Límite conocido:** un abono se devuelve eliminando el pago; no hay un
  reembolso con su propia fecha. En 180 días ningún trabajo cancelado tenía
  pagos.
