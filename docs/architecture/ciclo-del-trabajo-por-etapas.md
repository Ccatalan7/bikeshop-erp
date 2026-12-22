# Plan del ciclo del trabajo, por etapas

Estado: activo, desde el 2026-12-06.
Diseño: lienzo de Claude Design «Ciclo del trabajo, rediseñado» y recorrido
«Del mesón a la entrega».
Raíz: R-25, R-26 y R-27 de `docs/development/AGENT_ROOT_FIX_PLAN.md`.
Las capas de la bici: `BIKE_WORKSHOP_MASTER_SCHEMA.md`. Pantallas y tablas del trabajo:
`docs/architecture/trabajos-del-taller.md`.

El dueño pidió rediseñar entero el ciclo del trabajo, no parcharlo. Lo pidió
«conectado al lado contable… al lado de trabajo… al lado de diagnóstico de las
bicicletas». Este archivo es el plan escrito y el registro de su ejecución.
Al cerrar una ronda se anota aquí qué quedó probado y cuál es el primer bloque
pendiente. Una corrección puntual no crea otro plan: se verifica y el trabajo
vuelve aquí.

## 1. Cuando esté terminado

- La aprobación del cliente es un solo hecho, con su prueba: quién, cuándo,
  por dónde y por cuánto. La escriben igual:
  - el botón de WhatsApp;
  - un «aceptado» escrito;
  - el mesón;
  - el teléfono;
  - la autorización del taller.
- Aprobar no congela nada. Un cambio después de la aprobación muestra
  «Aprobado · Actual · diferencia». Quien atiende elige «Pedir aprobación»,
  «Notificar» o «Registrar aprobación»; no hay monto fijo.
- Los 16 estados de los coworkers se quedan, ordenados en cinco etapas:
  - Recepción;
  - Con el cliente;
  - En el taller;
  - Para retirar;
  - Cerrado.

  Dentro de una etapa se mueven libres. Para pasar adelante, una puerta hace
  lo que corresponde. Para volver atrás entre etapas se pide un motivo, que
  queda anotado.
- Terminado confirma la factura: salen del stock los repuestos y queda el
  asiento. Cancelado la anula con su reverso. Entregado deja pagado o escrito
  lo que se debe.
- El chat de WhatsApp muestra el trabajo del que se habla y cambia su estado
  ahí mismo. Lo que pasa en el trabajo queda como una línea en la
  conversación.
- Los avisos salen solos en cada etapa, con botones que usan el mismo comando
  que el ERP.

## 2. Reglas de ejecución

- **Riguroso, nunca rígido** (`CLAUDE.md`). Ninguna regla detiene un trabajo:
  avisa y ofrece el arreglo en un toque. Una regla nueva:
  - nunca deshace lo escrito;
  - nunca esconde datos;
  - parte en sombra;
  - tiene un interruptor que la apaga sin publicar la app.

  El único candado es el documento contable confirmado.
- **Los estados son de los coworkers.** No se borran ni se renombran.
  Desglosar se oculta (nadie lo usa desde agosto).
- **Cambio mínimo en lo que usan hoy.** La tabla, el formulario y el chat
  cambian sólo en lo numerado del lienzo. La pantalla habla con etiquetas,
  cifras y estados.
- **Lo contable se prueba antes:**
  - se ensaya en `begin … rollback` contra producción;
  - se cuadra antes y después;
  - lo mal hecho se corrige con su reverso, nunca borrándolo.
- **Horario.** Un cambio que se nota en el taller se aplica fuera del horario
  en Chile: lunes a viernes de 10:30 a 19:00 y sábado de 10:30 a 15:30.
- **Publicar.** Cada bloque que cambia la app se publica al cerrarlo: el
  dueño dio su palabra para todos («anda haciendo release en cada bloque,
  tienes permiso para hacerlos todos, no pares», 2026-12-07).
- **Lo que sigue pidiendo la palabra del dueño:**
  - enviar plantillas nuevas de WhatsApp a Meta;
  - las decisiones de la sección 5.
- **Cómo se vuelve atrás.** Cada migración que reemplaza funciones deja las
  definiciones de producción anteriores, tal cual, en
  `supabase/manual_checks/recovery/rollback_<versión>_*.sql`: se copian a una
  migración nueva y se despliegan con su `--verify`. Un commit por bloque, con
  su registro abajo.
- **Cada bloque cierra completo:**
  - prueba pgTAP o de Dart;
  - migración con su `--verify` y read-back en producción;
  - el contrato que corresponda al día y, si cambia una pantalla,
    `canonical-ui-surfaces.md` y su registro de cambios.

## 3. Etapas y bloques

### Etapa 0 · Las etapas por dentro (nada visible)

- **B0.1 La etapa de cada estado.** Columna `job_statuses.stage`, llenada
  por el código del estado en todos los talleres. Un estado nuevo con código
  conocido la recibe solo; uno desconocido queda sin etapa y nunca se frena.
  Además, la vista `mechanic_job_stage_moves` clasifica cada cambio del
  registro: inicio, libre, adelante, atrás, cancelación o reapertura.
- **B0.2 La sombra.** Lectura semanal de esa vista: qué cambios habrían
  pedido motivo, y qué trabajos entraron al taller sin aprobación. Es la
  medida antes de mostrar cualquier regla.

Pasa si la vista cuenta lo mismo que el registro, cambio por cambio.

### Etapa 1 · La aprobación en un solo lugar (R-25)

- **B1.1 El hecho y su comando.** Es aditivo:
  - tabla `mechanic_job_approvals`, con canal, monto, foto de las líneas,
    prueba (mensaje o nota de Claude) y quien la registró;
  - comando `register_mechanic_job_approval_v1`;
  - lectura del estado de aprobación;
  - relleno desde el historial y los eventos del botón.
- **B1.2 Todos los caminos escriben por el comando:**
  - el botón de WhatsApp;
  - la nota de Claude (`quote_approval`);
  - el enlace del cliente;
  - el mesón.

  El evento `approved` del historial lo escribe sólo el comando.
- **B1.3 Aprobar deja de congelar.** Los guardias de líneas y bicis dejan de
  mirar `quotation_status = approved`. Queda el candado de la factura
  confirmada. Sin «Reabrir y agregar». «Facturar presupuesto» de un servicio
  quedó fuera hasta el 2026-12-12 (`20261212183000`): rechazaba lo cambiado
  después del sí.
- **B1.4 En la app:**
  - la tarjeta «Aprobación» del formulario;
  - el bloque «Sin aprobación · Registrar aprobación ▾» del menú de estado,
    con en persona, por teléfono y autorización del taller.

  Se publica al cerrarlo.

Pasa si cada aprobación de la semana aparece una sola vez y en todos lados
igual.

### Etapa 2 · El chat con el trabajo (R-27)

- **B2.1** La lectura de los trabajos de una conversación, desde
  `conversation_contexts` y los abiertos de su cliente, con estado, etapa,
  aprobación y saldo. Sólo la base.
- **B2.2** La franja:
  - número;
  - estado con el menú de la tabla;
  - aprobado y saldo;
  - una acción según la etapa.

  Además, el menú del chat con cuatro acciones. El nombre del vínculo se lee
  del trabajo, no de la página cargada: así deja de verse «Trabajo
  ce919e58». Se publica al cerrarlo.
- **B2.3** Los hechos del trabajo como líneas en la conversación:
  presupuesto enviado, aprobado y estado.

Pasa si quien lee el chat sabe el estado y lo aprobado sin abrir otra
pantalla.

### Etapa 3 · Los cambios después de la aprobación

- **B3.1** El estado de aprobación de cada línea (aprobada, por aprobar, «no
  aceptó») y la foto de lo aprobado.
- **B3.2** La barra «Aprobado · Actual · diferencia» con sus tres acciones.
  El botón lleno es el último usado con ese cliente.
- **B3.3** Dos plantillas nuevas para Meta: pedir aprobación de un cambio y
  notificar un cambio, y los botones que las mandan. Las plantillas las crea
  Claude (dueño, 2026-12-09: «tu tienes que hacer todo»).
- **B3.4** Los repuestos apartados siguen a las líneas: un reemplazo suelta
  el anterior y aparta el nuevo.

Pasa si cada cambio de la semana queda con su decisión y su prueba, sin
reabrir nada.

### Etapa 4 · Los estados por etapas

- **B4.1** Una semana en sombra con lo de B0.2, y con interruptor. El
  registro congela también la etapa de cada cambio.
- **B4.2** En la tabla, el formulario y el teléfono:
  - el menú agrupado por etapa;
  - el motivo en un toque al volver;
  - «Deshacer» por unos minutos;
  - reabrir con motivo y aviso al dueño;
  - la columna Etapa;
  - Desglosar oculto.
- **B4.3** La cola «Revisar», con los trabajos que hoy no calzan con su
  etapa, uno por uno.

Pasa si ningún trabajo nuevo queda en un estado imposible, y cuando la cola
queda vacía.

### Etapa 5 · Las puertas contables (R-26)

- **B5.1** Terminado confirma la factura. Si algo no cuadra, pasa igual y la
  factura queda en «Revisar». La conversión a servicio lee el hecho de la
  aprobación, no la casilla `quotation_status` (hallado en B3.1: un sí
  anotado con la cotización pendiente frenaba el cobro).
- **B5.2** Las otras puertas:
  - Cancelado anula con su reverso;
  - Entregado deja pagado o escrito lo que se debe;
  - la bici se mueve sólo con «Recibir» y «La vinieron a buscar».
- **B5.3** Un solo nombre por estado de factura. Sale el código muerto de los
  disparadores.

Pasa si los cuadres dan igual antes y después, y si ningún trabajo terminado
queda sin factura fuera de «Revisar».

### Etapa 6 · Lo automático

- **B6.1** «Lista para retiro» al pasar a Terminado (hoy sale en Probado), y
  «Puede retirarla» en Retiro sin servicio.
- **B6.2** Los recordatorios: presupuesto sin respuesta y bici sin retirar.
- **B6.3** «Sin celular» en Recepción: en 30 días no salieron 27 avisos por
  eso.
- **B6.4** La pausa y la vuelta por repuesto, y el diagnóstico desde las
  líneas. La ficha de la bici muestra lo recomendado que el cliente no
  aceptó (`mechanic_job_declined_items` ya lo guarda con su bici desde B3.1).

Pasa si nadie tiene que acordarse de avisar ni de recordar.

## 4. Registro

Primer bloque pendiente: **la revisión del 2026-12-14**. Lee la semana en
sombra (B4.1, B5.1, B5.2 y los recordatorios de B6.2) y enciende lo que la
sombra apruebe.

- 2026-12-14, 22:40 de Chile · **los recordatorios (B6.2), encendidos**
  (`workshop_notice_reminders_mode = on`). La semana en sombra anotó cuatro
  y los cuatro hicieron lo correcto: tres se saltaron porque el cliente
  estaba en contacto o ya había contestado, y uno habría salido (el retiro
  de un trabajo terminado sin noticias del cliente en tres días). Salen en
  la hora abierta siguiente del taller. Se apagan con el mismo interruptor.
- Las reglas contables (B5.1 y B5.2) se encendieron el 2026-12-15 en el bloque
  4 del flujo del trabajo (`docs/architecture/flujo-del-trabajo.md`), con su
  ensayo contra los cuadres. La regla de las etapas (B4.1) y la espera por repuesto
  (B6.4) siguen en sombra: su revisión queda pendiente. La de repuestos se rehízo
  el 2026-12-18 (`job-parts-contract.md`).

B3.3 cerró el 2026-12-09. Su base y sus funciones están en producción desde
las 08:09, y la app salió en la 1.0.92. Sus dos plantillas y las tres de la
etapa 6, que mandó Claude, las aprobó Meta ese día como Utilidad (leído a las
07:38; §5 tiene su texto).
- B5.1 y B5.2 están en `on` desde el 2026-12-15 (20261215070000 y
  20261215220000).
- B5.3 está hecho.
- B6.1 y B6.4 están aplicados en producción desde el 2026-12-08 (20:29–20:30,
  con su relectura): tocaban la pasada de los avisos y los guardados de
  trabajos y stock, y se aplicaron fuera del horario del taller.
- B6.3 está hecho. «Puede retirarla» (B6.1) y los recordatorios (B6.2)
  están en la base desde el 2026-12-09 a las 07:23. Con sus plantillas
  aprobadas ese mismo día, «Puede retirarla» sale sola; los recordatorios
  siguen en sombra hasta la revisión del 2026-12-14.
- Después de B6.4 queda la semana en sombra y, con su revisión del
  2026-12-14, encender lo que la sombra apruebe.
- Publicados el 2026-12-09, una versión por bloque: B3.4 con B4.1 en la
  1.0.87, B4.2 en la 1.0.88, B4.3 con B5 y el calendario en la 1.0.89, B6.3
  con la base del 2026-12-08 en la 1.0.90 y la app de B3.3 en la 1.0.92. El
  Mac del taller los recibe al abrir la app: el 2026-12-07 todavía trabajaba
  en la 1.0.79.

- 2026-12-07 · B0.1 aplicado y verificado: `20261207070000_job_status_stages.sql`,
  con pgTAP `supabase/tests/job_status_stages.sql` (20/20 en local). Los 90
  días hasta ese día contaron 647 cambios: 487 hacia adelante, 117 libres,
  21 hacia atrás, 5 reaperturas y 17 cancelaciones.
- 2026-12-07 · B1.1 aplicado y verificado:
  - `20261207080000_mechanic_job_approvals.sql`, con pgTAP
    `supabase/tests/mechanic_job_approvals.sql` (22/22 en local);
  - se rellenaron 11 aprobaciones reales: 10 del botón y el «aceptado» de
    PG-00743;
  - `20261207083000_fix_written_approval_backfill.sql` corrige la hora y el
    monto de esa última.
- 2026-12-07 · B1.2 y B0.2 aplicados y verificados:
  - `20261207090000_approval_paths_write_the_fact.sql`: el botón, el enlace
    del cliente, el sí escrito de Claude (y deshacerlo) y el adicional
    aceptado por escrito anotan la aprobación por el comando; el «Aprobada»
    del ERP queda como «En el ERP»; la línea «aprobado» del historial la
    escribe sólo el comando;
  - la prueba con la forma de producción encontró que el autor del historial
    apuntaba a `customers`: la aprobación de un coworker habría fallado. Se
    arregló en la misma migración;
  - pruebas: `mechanic_job_approval_paths.sql` 19/19 en local y en la forma
    de producción; `chat_review_act.sql` 61/61 y `chat_review_knows_the_erp.sql`
    52/52 en la forma de producción, más las 8 suites que tocan esos caminos;
  - volver atrás: `supabase/manual_checks/recovery/rollback_20261207090000_approval_paths.sql`;
  - la sombra `mechanic_job_workshop_entries`, primera medida (seis semanas
    al 2026-12-07): de 61 presupuestos que entraron al taller, 54 lo hicieron
    sin una aprobación registrada; 6 la traían del botón y 1 escrita. Se lee
    cada semana en la revisión del plan de raíz.
- 2026-12-07 · B1.3, la base, aplicado y verificado (05:45 de Chile):
  - `20261207100000_approval_stops_freezing.sql`: los guardias de líneas,
    bicis y contenido congelan sólo lo rechazado o vencido; facturar como
    venta no frena un presupuesto cambiado después de aprobar; registrar el
    sí desde el ERP o por Claude deja el presupuesto aprobado, y deshacer la
    última aprobación lo devuelve a pendiente;
  - un adicional aceptado por chat cuenta como cambio sólo si ya había una
    aprobación vigente: si no, no aprueba el presupuesto entero;
  - pruebas: `mechanic_job_approval_freeze.sql` 13/13 en local y en la forma
    de producción; `mechanic_job_mode_redesign.sql` 162/162 (sus cinco
    afirmaciones de congelar pasaron a decir lo contrario o a lo rechazado),
    `chat_review_act.sql` 61/61 y las otras suites de los caminos;
  - la app de hoy sigue mostrando de sólo lectura un presupuesto aprobado:
    eso cambia con B1.4;
  - volver atrás: `supabase/manual_checks/recovery/rollback_20261207100000_approval_stops_freezing.sql`.
- 2026-12-07 · B1.4 y la app de B1.3, en la versión 1.0.82:
  - la tabla, la lista del teléfono y el detalle por bici dicen bajo el estado
    «Aprobado · WhatsApp», «Sin aprobación» o «Sin presupuesto», leídos de
    `mechanic_job_approvals` en una sola lectura por taller;
  - el menú de estado y el formulario traen el bloque de la aprobación:
    «Enviar presupuesto», «Registrar aprobación ▾» (en persona, por teléfono,
    autorización del taller, «No aceptó…»), «Deshacer» con motivo opcional, y
    «+$X sin aprobar» cuando el total cambió;
  - un presupuesto aprobado deja de ser «Solo lectura»
    (`hasFinalProposalDecision` mira sólo rechazado o vencido);
  - la columna Estado pasa a 192 px para el nombre entero (el cambio 1 del
    lienzo); el resto de ese cambio, la columna Etapa, es de B4.2;
  - «Vencer» a mano salió del menú: nadie lo usó en 180 días y el vencimiento
    por fecha sigue;
  - pruebas: `job_approval_service_test.dart` y `job_approval_block_test.dart`
    (claro y oscuro), más las 34 que leen esos archivos; capturas de la app de
    prueba contra producción en escritorio y teléfono, claro y oscuro;
  - volver atrás: revertir el commit de B1.4 y publicar; la base queda igual.
- 2026-12-07 · B2.1 aplicado y verificado (06:30 de Chile):
  - `20261207110000_conversation_jobs_read.sql`: `conversation_jobs_v1` lee
    en un viaje los trabajos de un chat, los vinculados y los abiertos de su
    cliente, con estado, etapa, bici, cliente, aprobación vigente y saldo;
  - pruebas: `conversation_jobs_read.sql` 17/17 en local y en la forma de
    producción;
  - leída en producción como una sesión del taller: el chat de PG-00743 trae
    «Terminado · para_retirar», el sí escrito y el saldo igual a lo
    aprobado, como en el lienzo; un chat de tres trabajos trae los tres; 13 ms;
  - el nombre del vínculo pasó a B2.2, que es la app;
  - volver atrás: `supabase/manual_checks/recovery/rollback_20261207110000_conversation_jobs_read.sql`
    (sólo después de quitarla de la app).
- 2026-12-07 · B2.2, la franja del chat, en la versión 1.0.83:
  - arriba de cada chat con un cliente: número y bici, el estado con su
    etapa, «Aprobado $X · Saldo $X» y una acción según la etapa («Cobrar» con
    factura y saldo al retirar; «Enviar presupuesto» antes del sí, sólo por
    WhatsApp);
  - el estado abre el mismo menú de la tabla: `JobStatusManager` salió de
    `pegas_table_page.dart` a su propio archivo, un solo dueño para los dos;
  - con más de un trabajo, el número abre la lista; el menú del chat suma
    Ver trabajo, Cambiar trabajo, Enviar presupuesto y QR de la cuenta;
  - «Vincular chat» lee del servidor el nombre del vínculo actual: deja de
    verse «Trabajo ce919e58»;
  - el chat del formulario del trabajo queda igual, sin franja;
  - de paso: la pestaña «Clientes» del teléfono se cortaba por 13 px a 400 px
    de ancho; ahora lleva lo pendiente en el ícono, como las otras;
  - pruebas: `conversation_jobs_service_test.dart` y
    `conversation_job_strip_test.dart` (claro, oscuro y teléfono), las cinco
    que leían el menú en la tabla, y la suite completa; capturas de la app de
    prueba contra producción en escritorio y teléfono, claro y oscuro, sin
    abrir chats con mensajes sin leer;
  - volver atrás: revertir el commit de B2.2 y publicar; la base queda igual.
- 2026-12-07 · B2.3, los hechos del trabajo en la conversación, en la versión
  1.0.84:
  - `20261207120000_conversation_job_events.sql`: `conversation_job_events_v1`
    lee el presupuesto enviado, las aprobaciones (y las deshechas) y los
    cambios de estado de los trabajos del chat; sólo lee;
  - la app los pone como una línea centrada después del último mensaje
    anterior: «Presupuesto enviado · $43.000 · 12:33», «Aprobado · WhatsApp ·
    $43.000 · 12:36», «Estado: Terminado · 15:48»; no son mensajes; un hecho
    de otro día que el mensaje anterior lleva el día;
  - leída en producción, la conversación de PG-00743 traía también el relleno
    de B1.1 con la hora equivocada y su corrección («Aprobado» a las 12:32 y
    «Aprobación deshecha» hoy a las 03:56): `20261207121000` deja fuera una
    aprobación rellenada y deshecha (1 de 12), antes de publicar. Releída
    después: PG-00743 trae cuatro hechos (presupuesto 12:33, aprobado 12:36,
    COMENZAR 14:49, Terminado 15:48), en 19 ms;
  - pruebas: `conversation_job_events.sql` en la forma de producción,
    `conversation_job_events_test.dart` y
    `conversation_job_event_line_test.dart` (claro, oscuro y teléfono);
  - volver atrás: revertir el commit de B2.3 y publicar, y después
    `rollback_20261207121000_conversation_job_events_skip_corrected_backfill.sql`
    y `rollback_20261207120000_conversation_job_events.sql`, en ese orden.

  Con B2.3 cierra la etapa 2: quien lee el chat ve el trabajo, su estado,
  lo aprobado y lo que pasó, sin abrir otra pantalla.
- 2026-12-07 · B3.1, cada línea frente a la aprobación, en la versión 1.0.85:
  - `20261207130000_mechanic_job_line_approvals.sql`:
    `mechanic_job_line_approvals_v1` compara cada línea con la foto de la
    aprobación vigente (aprobada, cambió, por aprobar, quitada) y trae lo que
    no aceptó; `decline_mechanic_job_line_v1` saca la línea del trabajo y la
    guarda entera en `mechanic_job_declined_items`, con su bici;
    `restore_mechanic_job_declined_line_v1` la devuelve con su mismo id;
  - la foto vacía de todas las aprobaciones de producción no era un error:
    las 12 eran rellenos de B1.1, que no tienen foto a propósito; la lectura
    usa la hora en esos casos, y la primera aprobación registrada en vivo
    trae su foto (lo prueba `mechanic_job_approvals.sql`);
  - leída en producción: 11 trabajos aprobados; en 3 entraron repuestos
    después del sí (dos ejes; una cadena; caliper y disco), los tres ya
    entregados y cobrados, donde la línea dice «Sin aprobar» en gris; 2,5 ms;
  - en la app, el formulario dice «aprobado» en los datos de cada línea
    aprobada y «Por aprobar» en ámbar (con «aprobado $X» si cambió) en la que
    entró o cambió después del sí, comparando lo que se está escribiendo;
    «No aceptó…» en el menú de una línea guardada sin aprobar, y el bloque
    «No aceptó» con «Deshacer» bajo las líneas (desde el 2026-12-17 ese bloque es
    «Quedó fuera», con toda línea que sale). El diálogo de motivo pasó a
    `showJobReasonDialog`, que suelta su campo al terminar de cerrarse (el de
    «Deshacer aprobación» lo soltaba antes y fallaba al cerrar);
  - hallado de paso y arreglado: el relleno de B1.1 no abrió la puerta de
    facturar, y PG-00731 y PG-00743 tenían el sí anotado con la cotización
    pendiente; al cobrarlos, la conversión a servicio la habría pedido
    aprobada sin un toque que lo destrabara. `20261207131000` la abrió como
    al registrar el sí (ensayado en `begin … rollback`, verificado y
    releído: las dos aprobadas, un solo sí cada una);
  - pruebas: `mechanic_job_line_approvals.sql` 31/31 en local y en la forma
    de producción, `job_line_approvals_test.dart`,
    `job_declined_lines_test.dart` (claro, oscuro y teléfono; desde el
    2026-12-17, `bike_pending_work_block_test.dart`) y
    `job_approval_block_test.dart`; en la app de prueba contra producción,
    PG-00731 con sus cuatro líneas aprobadas y una línea agregada sin guardar
    con «Por aprobar» (descartada; la base sigue igual);
  - volver atrás: revertir el commit de B3.1 y publicar; después
    `rollback_20261207130000_mechanic_job_line_approvals.sql`. El arreglo de
    la puerta no se vuelve atrás (su archivo dice por qué).
- 2026-12-07 · B3.2, el sí a un cambio, en la versión 1.0.86:
  - `20261207140000_register_change_approval.sql`:
    `register_mechanic_job_approval_v1` anota un cambio (`scope = change`) si
    ya hay un sí vigente, con el total de hoy y la foto de las líneas de hoy;
    antes, con una aprobación vigente, la app no ofrecía registrar otra y un
    cambio aprobado en el mesón no tenía dónde quedar;
  - en la app, la barra «Aprobado $X · Actual $Y · +$Z» arriba de las
    líneas, sólo cuando lo de hoy supera lo aprobado (con lo que se está
    escribiendo), con «Registrar aprobación ▾» (en persona, por teléfono,
    autorización del taller); el bloque del menú de estado ofrece el mismo
    menú cuando dice «+$X sin aprobar». `JobApprovalRegisterMenu` pasó a ser
    el dueño de ese menú. Con cambios sin guardar, registrar el sí pide
    guardar primero: aprobaría lo guardado y no lo que se ve;
  - «Pedir aprobación» y «Notificar» esperan sus plantillas (B3.3); el botón
    lleno es hoy «Registrar aprobación», el único;
  - pruebas: `mechanic_job_change_approval.sql` 11/11 en local y en la forma
    de producción, junto con las de aprobaciones, caminos, congelar, líneas,
    hechos del chat, lectura del chat, modos (162/162) y revisión de Claude
    (61/61); `job_approval_difference_bar_test.dart` (claro, oscuro y
    teléfono) y `job_approval_block_test.dart`; en la app de prueba contra
    producción, PG-00743 con un eje agregado sin guardar muestra «Aprobado
    $43.000 · Actual $45.990 · +$2.990» (descartado; la base sigue igual);
  - volver atrás: revertir el commit de B3.2 y publicar; después
    `rollback_20261207140000_register_change_approval.sql`.
- 2026-12-07 · B3.4, el stock de cada repuesto, en la versión 1.0.87:
  - `20261207150000_mechanic_job_line_stock.sql`:
    `mechanic_job_line_stock_v1` da por línea de repuesto el stock de hoy,
    lo que apartan los otros trabajos, los pedidos web y lo que queda. Es una
    lectura: `workshop_inventory_commitments` cuenta en la guardia de saldo
    del producto y frenaría una venta del mesón, así que no se escribe;
  - leída en producción, contaba como pedido todo trabajo abierto: un
    presupuesto rechazado en julio le quitaba la única unidad a un trabajo
    de octubre («también en» el rechazado), y dos presupuestos pendientes en
    recepción se avisaban entre sí. `20261207151000` cuenta sólo los que
    siguen adelante (un servicio; un presupuesto en el taller o para
    retirar, aunque el sí no esté anotado; uno con el sí) y agrega
    `job_holds`. Releída: 8 trabajos con 21 repuestos; 9 líneas de 4
    trabajos apartan; 2 sin stock (las del rechazado), 0 donde no alcanza y
    3 compartidas; otro taller no lee nada; 0,3 s por todos;
  - en la app, cada repuesto que aparta (el aprobado, o uno sin aprobación
    de por medio en un trabajo que sigue adelante) dice «Apartado · stock
    N»; si no alcanza, «Sin stock», «Stock N · también en PG-…», «pedido
    web» o «falta/faltan N». Una línea por aprobar o cambiada todavía no
    aparta;
  - pruebas: `mechanic_job_line_stock.sql` 15/15 en local y en la forma de
    producción, y `job_line_stock_test.dart`; en la app de prueba contra
    producción, PG-00743 (aprobado) y PG-00744 (en el taller sin el sí
    anotado) con «Apartado · stock N» en cada repuesto, en escritorio claro
    y teléfono oscuro, sin guardar;
  - volver atrás: revertir el commit de B3.4 y publicar; después
    `rollback_20261207151000_mechanic_job_line_stock_holds.sql` y
    `rollback_20261207150000_mechanic_job_line_stock.sql`, en ese orden.

  Con B3.4 queda la etapa 3 salvo B3.3, que espera las plantillas.
- 2026-12-07 · B4.1, la etapa congelada y el interruptor, aplicado y
  verificado (08:45 de Chile):
  - `20261207160000_job_stage_rules_shadow.sql`: cada cambio de estado
    guarda su etapa de origen y destino, su clase, si la regla pide motivo
    (atrás entre etapas, cancelar o reabrir, como en el lienzo) y el modo de
    la regla; el disparador nunca frena un cambio. Las 1.083 filas de antes
    quedaron clasificadas;
  - el interruptor `company_settings.job_stage_rules_mode` (sin fila:
    `shadow`), con `job_stage_rules_mode_v1` y `job_stage_rules_set_mode_v1`;
  - releída en producción como una sesión del taller: el modo es `shadow`;
    90 días con 487 hacia adelante, 117 libres, 21 hacia atrás, 17
    cancelaciones y 5 reaperturas (las 43 piden motivo); la última semana, 8
    de 88;
  - la semana en sombra corre desde el 2026-12-07 y se lee en la revisión
    semanal del plan de raíz; el motivo en pantalla es de B4.2 y sale
    encendido sólo con `on`;
  - pruebas: `job_stage_rules_shadow.sql` 27/27 en local y en la forma de
    producción, con `mechanic_job_lifecycle_ledger.sql` 12/12 (arrastraba
    la identidad del arranque del taller como autor del trabajo: arreglada
    la prueba), `job_status_stages.sql`, caminos de aprobación, Claude en
    los chats y las lecturas del chat. Las dos de restaurar fallan igual con
    y sin la migración: la forma de producción no trae `vault` ni el bucket
    de fotos;
  - volver atrás: `rollback_20261207160000_job_stage_rules_shadow.sql`
    (quita el disparador y el interruptor; las columnas se quedan con lo que
    congelaron).
- 2026-12-07 · B4.2, primera parte (el menú por etapas), en la versión
  1.0.88:
  - el menú de estado (tabla, teléfono y franja del chat) agrupa los
    estados en las cinco etapas, con la aprobación arriba, y sólo elige:
    crear, editar, ordenar y borrar estados pasó a «Estados personalizados»,
    a un toque desde «Editar estados». Su editor suma «Etapa» y el
    interruptor «Solicitar captura de repuestos», que vivía en el menú.
    **Reemplazado el 2026-12-15:** el menú abre sólo los estados de la fase en
    que va el trabajo, la aprobación se registra desde las fases y los estados
    se editan desde el menú lateral (`flujo-del-trabajo.md` §3);
  - el orden manual de los estados venía mezclado entre fases (REPUESTOS
    antes que COMENZAR): los conocidos van en el orden del trabajo del
    lienzo y los propios del taller después;
  - la columna «Etapa» reemplaza a «Flujo» (mismo lugar y ancho guardados);
    los tiempos siguen en la lista del teléfono y en el detalle. Desde el
    2026-12-15 muestra las tres fases con sus pasos;
  - el formulario muestra «● ESTADO · Etapa ▾» junto al título (desde el
    2026-12-15, «● ESTADO ▾» y las fases al lado) y cambia el
    estado por el mismo comando; con cambios sin guardar, primero guardar;
  - Desglosar queda oculto, salvo que sea el estado de un trabajo;
  - pruebas: `job_status_stage_groups_test.dart` (hoy
    `job_status_phases_test.dart`),
    `job_stage_indicator_test.dart` y las 420 que leen esos archivos; en la
    app de prueba contra producción, la tabla, el menú y el formulario de
    PG-00744 en escritorio claro y teléfono oscuro, sin cambiar ningún
    estado;
  - lo que sigue de B4.2: el motivo en un toque al volver (encendido sólo
    con el interruptor en `on`), «Deshacer» por unos minutos y el aviso al
    dueño al reabrir;
  - volver atrás: revertir el commit y publicar; la base queda igual.
- 2026-12-07 · B4.2, segunda parte (el motivo, «Deshacer» y el aviso al
  reabrir), base aplicada y verificada (09:13 de Chile); la app sale en la
  misma versión que la primera parte, que no se publica sola:
  - `20261207170000_job_stage_move_reason_and_undo.sql`:
    `transition_mechanic_job_status_v2` lleva el motivo, la nota y el
    cambio que deshace, y responde la fila del registro; el registro guarda
    `reason_code`, `reason_note` y `undoes_transition_id`; un deshacer vale
    diez minutos y sólo si es el último cambio; reabrir con la regla en `on`
    avisa al dueño en `erp_notifications`. Releída como una sesión del
    taller: modo `shadow`, la segunda versión se puede llamar, la vista lee
    el motivo (1.083 filas, ninguna con motivo todavía) y ningún aviso;
  - la app: la bandeja llama a la segunda versión; con la regla en `on`, el
    menú de estado pide el motivo en el mismo lugar, como en el lienzo
    (cancelar tiene sus motivos), y después de cada cambio la tabla, el
    formulario y la franja del chat dicen «Estado: X · Deshacer» diez
    segundos. En sombra, como hoy, nadie ve la pregunta;
  - hallado en la prueba: desde la primera parte, la lista del diálogo
    centrado de escritorio (el menú por bici) era una columna fija y se
    desbordaba; vuelve a desplazarse. Por eso la primera parte no sale sola;
  - no preguntan, y con la regla en `on` el registro los marca: el menú de
    una bici de un trabajo de varias, el cambio en lote, el menú propio del
    calendario y el guardado del formulario. El calendario todavía tiene su
    lista plana de estados: que abra el mismo menú queda para B4.3;
  - pruebas: pgTAP `job_stage_move_reason_and_undo.sql` 23/23 en local y en
    la forma de producción, con las vecinas (`job_stage_rules_shadow`,
    `mechanic_job_lifecycle_ledger`, caminos de aprobación, Claude en los
    chats y eventos del chat) completas; Flutter
    `job_stage_move_reason_test.dart`, `job_stage_move_reason_panel_test.dart`,
    `job_status_undo_snackbar_test.dart` y las 754 que leen los archivos
    tocados. En la app de prueba contra producción, con la regla encendida
    sólo en esa sesión y una guarda que no dejaba enviar: la hoja del motivo
    en escritorio claro (PG-00735) y teléfono oscuro (PG-00744), sin cambiar
    ningún estado (releído: cero cambios en la hora);
  - volver atrás: revertir el commit de la app y publicar; la base, con
    `rollback_20261207170000_job_stage_move_reason_and_undo.sql`, que deja
    la segunda versión como paso directo a la primera.
- 2026-12-07 · B4.3, la cola «Revisar una vez», en la app (sale en su propia
  versión, después de B4.2):
  - como en el lienzo (cambio 5 de la tabla): la píldora «Revisar una vez ·
    N» junto a «Estado ▾» (en el teléfono, bajo la franja de mando) muestra
    sólo los trabajos que no calzan con su etapa, y la segunda línea del
    estado dice qué falta: «Revisar: sin el sí», «Revisar: sin factura»,
    «Revisar: borrador» o «Revisar: ¿la retiraron?». Sin ninguno, la
    píldora no aparece;
  - la regla es de la app y corre sobre los mismos trabajos de «Activos»
    que la tabla ya cargó: una regla aparte en SQL habría contado otro
    universo (medido: 24 trabajos no cerrados en la base contra 14 activos
    en la tabla);
  - medida en producción el 2026-12-07: 7 de 14 activos. Sin el sí,
    PG-00744, PG-00735 y PG-00721; sin factura, PG-00743; borrador,
    PG-00747; más de 30 días para retirar, PG-00658 (Retiro sin servicio)
    y PG-00414. PG-00731, que el lienzo tenía con el sí borrado, ya está
    aprobado;
  - hallado al medir: la factura anulada de PG-00518 dice `cancelado` y no
    `cancelled`; es lo de B5.3 (un solo nombre por estado de factura);
  - cada uno se arregla con lo que la fila ya tiene: «Registrar aprobación
    ▾» del menú de estado, el chip de la factura o «Entregado». La cola se
    vacía sola a medida que se arreglan;
  - pruebas: `job_review_finding_test.dart` (los siete casos y los que
    calzan) y las 176 que leen la tabla y la insignia de estado; en la app
    de prueba contra producción, la tabla con la cola en escritorio claro y
    la lista del teléfono en oscuro, sólo filtrando;
  - volver atrás: revertir el commit y publicar; no toca la base.
- 2026-12-07 · B6.1, «lista para retiro» al pasar a Terminado, en la base:
  - `20261207200000_ready_notice_at_terminado.sql`: el momento «lista» es
    entrar a la etapa Para retirar (Terminado, o un estado que termina el
    trabajo), nunca Probado —el control de calidad, en el taller— ni Retiro
    sin servicio, que espera su propia plantilla;
  - medido: en 90 días hubo 5 pasos a Probado y 142 a Terminado; 3 avisos
    salieron de Probado;
  - hallado al medir: PG-00674 pasó a Probado y volvió a En Curso al minuto;
    su aviso se omitió (`job_moved_on`) y, como hay una fila por trabajo,
    tipo y canal, el Terminado del día siguiente ya no avisó. Ahora un falso
    comienzo se rearma con el momento de verdad («lista» y «entregada»); lo
    que salió, o se omitió por otra razón, sigue valiendo una vez;
  - probado en la forma de producción: su suite 19 de 19 y las 12 de avisos
    y conversaciones; `supplier_order_morning_send` falla igual sin el
    cambio (la copia no trae los feriados);
  - volver atrás: `rollback_20261207200000_ready_notice_at_terminado.sql`
    (las tres funciones tal como estaban).
- 2026-12-07 · B6.4, en la base (la pausa por repuesto se reemplazó el
  2026-12-18 por el seguimiento de cada repuesto, `job-parts-contract.md`: se
  retiraron sus disparadores y sus funciones; quedan el interruptor y
  `mechanic_job_parts_waits`):
  - la pausa y la vuelta por repuesto, en sombra
    (`20261207210000_job_parts_wait_shadow.sql`): `mechanic_job_parts_waits`
    anota cuándo un trabajo que aparta sus repuestos se pausaría porque
    falta uno (lo que pide, sumado por producto, supera el stock físico menos
    lo reservado en la web) y cuándo volvería a la fila. Se mira al cambiar
    las líneas, una aprobación, el estado, la factura o el stock; no se
    miran filas viejas ni una restauración. Interruptor
    `job_parts_wait_mode` (sin fila, `shadow`); `on` todavía no mueve
    nada. Las reglas de B3.4 quedaron con un solo dueño
    (`mechanic_job_holds_parts`, `product_counts_job_stock`), y su lectura
    sigue igual (15 de 15);
  - el diagnóstico desde las líneas ya estaba: desde R-02 (1.0.79), un
    trabajo terminado escribe el estado de cada sistema que tocaron sus
    líneas (`job_item_sync`). Medido: 50 de 57 trabajos terminados en 30
    días; la bici de PG-00743 dice «Reemplazo: Pastillas…» en frenos y
    «Mantención de cambio» en transmisión. El «sin revisar» del lienzo era de
    antes de eso;
  - lo no aceptado, en la ficha de la bici
    (`20261207220000_declined_items_in_bike_memory.sql`): cada «no aceptó»
    deja «No aceptó: Eje trasero · PG-…» en la memoria de la bici, en el
    sistema de la línea, y se va si la línea vuelve. Lo cubren el ERP y el
    «No, gracias» de WhatsApp; el guardado del trabajo no lo borra;
  - probado en la forma de producción: la sombra 27 de 27 y 20 suites de
    stock, ventas y trabajos; lo no aceptado 9 de 9, con B3.1 (31) y la
    memoria (14). Fallan igual sin el cambio las de R-30 y
    `restore_workshop_graph` (la copia no trae `vault.secrets`);
  - sus disparadores de INSERT llevan la cláusula de la recuperación del
    taller (R-31): al restaurar un respaldo no corren, y la nota de la bici
    vuelve con su memoria;
  - volver atrás: `rollback_20261207210000_job_parts_wait_shadow.sql` y
    `rollback_20261207220000_declined_items_in_bike_memory.sql`.
- 2026-12-07 · B6.3, «Sin celular» en Recepción, en la app:
  - medido: los 27 avisos omitidos por `no_mobile` en 30 días eran de 11
    clientes, todos con el teléfono vacío; hoy ningún trabajo activo está
    así, así que la marca aparecerá en las recepciones nuevas;
  - en la tabla, un trabajo en Recepción cuyo cliente no recibe el WhatsApp
    del taller dice «Sin celular» en la celda Cliente (con el número, si hay
    uno que no es celular) y junto al nombre en la tarjeta del teléfono.
    Tocar al cliente abre su ficha, donde se agrega el número. No frena
    nada;
  - la regla (`customer_notice_reach.dart`) repite
    `normalize_whatsapp_phone` y el `^569` de la base, no la de la tienda,
    que con ocho dígitos agrega sólo «56»;
  - probado con `customer_notice_reach_test` (8 de 8) y en la app sobre las
    dos filas reales de Recepción, con un cambio local que ignoraba el
    teléfono sólo para la captura (escritorio y teléfono, claro y oscuro);
  - volver atrás: revertir el commit; no toca la base.
- 2026-12-07 · Lo que faltaba de B4.2, el calendario:
  - el estado de un trabajo en el calendario abre el mismo `JobStatusManager`
    que la tabla. Dentro de Trabajos es el menú de la tabla, anclado; en
    `/taller/calendario`, el calendario lo abre solo, con el motivo y
    «Deshacer». Antes eran dos listas planas de estados, sin etapas ni
    motivo;
  - de paso, el detalle del calendario ya no se corta en un panel angosto:
    la cabecera se desbordaba 160 px y «Diagnóstico» 4 px;
  - la pestaña elegida usa los roles del tema, porque el azul fijo no se
    leía en oscuro;
  - probado en la app (escritorio, teléfono y oscuro, sin guardar) y con
    `pegas_calendar_responsive_test` (8 de 8);
  - volver atrás: revertir el commit; no toca la base.
- 2026-12-07 · B5.1 y B5.2 en sombra (las puertas contables), en la base:
  - `20261207180000_job_accounting_gates_shadow.sql`: al pasar a Terminado,
    Cancelado o Entregado, el registro anota qué habría hecho la puerta con
    la factura, leída antes del cambio, sin hacerlo; con su interruptor
    `job_accounting_gates_mode` (sin fila, `shadow`). La conversión lee el
    hecho de la aprobación, no sólo la casilla;
  - medido antes, en 90 días de pasos a Terminado: 124 servicios terminaron
    pagados, 7 presupuestos quedaron sin factura (5 sin el sí, 2 aprobados)
    y hay un borrador;
  - hallado al probar: el disparador viejo `handle_mechanic_job_change` ya
    toca la factura después del cambio. Al entregar pasa un borrador a
    `enviado`; al cancelar la deja en `cancelado`, cambiando sólo el estado.
    Por eso la puerta se lee antes. Es lo que B5.3 unifica y saca;
  - el chequeo de cuadres (`just db-accounting`) da los tres casos que
    esperan al coworker (FV-00326, FV-00391, PG-00006 y el asiento AS-01303
    del gasto de AliExpress); ninguno viene de una cancelación;
  - el modo `on` todavía no hace nada distinto: actuará cuando la semana en
    sombra diga qué pasa y se ensaye contra los cuadres en `begin …
    rollback`;
  - aplicado el 2026-12-07 a las 10:03 con su verificación (4 de 4); leído
    como personal, el modo es `shadow`;
  - volver atrás:
    `rollback_20261207180000_job_accounting_gates_shadow.sql` (quita los dos
    disparadores y las funciones; las columnas se quedan con lo anotado; no
    hay reverso contable porque nada se movió).
- 2026-12-07 · B5.3, un solo nombre por estado de factura, en la base:
  - `20261207190000_invoice_status_one_name.sql`: el traductor
    `a00_sales_invoices_status_one_name` deja el nombre canónico (draft,
    sent, confirmed, paid, overdue, cancelled) cualquiera sea el que llegue,
    sin rechazar nunca; los datos viejos quedaron canónicos (24 `cancelado`
    y 1 `enviado`), con los disparadores de la factura apagados sólo durante
    ese cambio;
  - por qué: para la contabilidad los dos nombres eran iguales (no
    contabilizados), pero cada consulta tenía que acordarse de los dos y
    varias sólo miraban `cancelled` (`create_sales_invoice_journal_entry`,
    `assistant_query_workshop_jobs_v3`, `redeem_chat_review`);
  - `handle_mechanic_job_change` sin su código muerto (cuatro marcas que
    calculaba y nunca usaba, y asignaciones a NEW en su paso AFTER) y con los
    nombres canónicos. Al cancelar un trabajo ya no anula una factura
    contabilizada: lo hacía desde dentro de su disparador y el de la factura
    se saltaba la devolución de stock y el reverso (profundidad > 1). En los
    datos no pasó: ninguna de las 41 anuladas tiene asiento. Una confirmada
    de un trabajo cancelado queda confirmada hasta anularla con su reverso
    (en Ventas, o la puerta de Cancelado cuando se encienda);
  - ensayado en producción dentro de `begin … rollback`: 41 anuladas y 5
    enviadas, ningún trabajo tocado, y el libro y el stock iguales (8.425
    líneas y 3.212 movimientos, contando todos los talleres);
  - aplicado el 2026-12-07 a las 10:04 con su verificación (4 de 4). Antes y
    después, sólo Viñabike: 8.422 líneas, debe = haber = $116.260.296,97,
    3.209 movimientos de stock, y los mismos tres casos del chequeo de
    cuadres. Leído como personal: `cancelled` 41, `sent` 5, ningún nombre
    viejo;
  - volver atrás: `rollback_20261207190000_invoice_status_one_name.sql`
    (devuelve el disparador viejo tal como estaba; los nombres canónicos se
    quedan, porque eran equivalentes).
- 2026-12-09 · B3.3, pedir o contar un cambio, en la base y en las funciones
  (08:09 de Chile, antes de abrir el taller); la app salió en la 1.0.92
  (fuente `84c9dab11`, Mac 678, Android 2167, 09:14 de Chile):
  - `20261209130000_job_change_requests.sql`:
    - `request_mechanic_job_change_v1(job, 'approval'|'notice', texto,
      clave)`: lo pide una persona y sale en el momento, sin el horario de
      los avisos solos. Guarda lo escrito, lo que sube, el total, lo aprobado
      y las líneas por aprobar con su versión en `workshop_customer_notices
      .details`, una fila por vez (`occurrence`). La misma clave es un solo
      mensaje. Lo que no sale vuelve con su motivo (`job_closed`,
      `no_description`, `description_too_long`, `no_customer`, `no_mobile`,
      `no_approval`, `no_increase`, `template_not_approved`, `send_failed`);
      sin la plantilla aprobada el pedido queda anotado sin salir, para
      registrar el sí a mano;
    - «Notificar» anota el sí como autorización del taller, con el aviso de
      prueba (`register_mechanic_job_approval_internal`, scope `change`);
    - «Sí, háganlo» anota el sí al cambio con el total que vio el cliente
      (`whatsapp_button`); «No, gracias» deja no aceptadas las líneas nuevas
      tal como estaban al pedir, y una que alguien cambió después se queda
      por aprobar (`kept` en la respuesta). Las dos responden en el chat
      (`change_approved`, `change_declined`);
    - `mechanic_job_change_context_v1(job)`: el saludo y la bici como los
      escribe la plantilla (la vista previa de la barra es el mensaje que
      sale), el último camino con ese cliente (el botón lleno), el pedido que
      espera respuesta y por qué no saldría;
    - la revisión de Claude nombra los dos avisos;
  - `whatsapp-send` y `whatsapp-deliver` con `whatsapp_job_action_buttons.ts`:
    «Sí, háganlo» y «No, gracias» llevan su clave de un solo uso;
  - pruebas en la forma de producción: `job_change_requests.sql` 46 de 46,
    y sin cambios las del presupuesto en dos toques, las respuestas de las
    tarjetas, el toque repetido, el sí a un cambio, las líneas, las
    aprobaciones y sus caminos, los avisos (con B6), la revisión de Claude,
    el acceso a mensajería y el presupuesto de un solo sentido; Deno 1.006;
  - la app (`165184866`):
    - «Pedir aprobación» y «Notificar» abren bajo la barra un campo con lo
      que se encontró o se hizo, y el mensaje exacto que lee el cliente;
    - va lleno el camino que el taller usó la última vez con ese cliente;
    - un toque manda una vez, y el mismo texto reintenta con la misma clave;
      lo que no sale lo dice ahí mismo y deja el texto escrito;
    - sin celular, sin canal o con la plantilla en revisión, los dos botones
      quedan apagados con su motivo y «Registrar aprobación» va lleno;
    - pruebas: la barra en claro, oscuro y teléfono, el reintento, el bloqueo
      y el botón lleno, y 325 pruebas que leen lo cambiado;
  - volver atrás: la app sin los botones y después
    `rollback_20261209130000_job_change_requests.sql` (las seis funciones
    como estaban; la columna y los tipos se quedan).
- 2026-12-09 · B6.1 «Puede retirarla» y B6.2 los recordatorios, en la base
  (07:23 y 07:34 de Chile, antes de abrir el taller):
  - `20261209100000_workshop_notices_released_and_reminders.sql`:
    - Retiro sin servicio avisa «Puede retirarla» (`released`) a los 10
      minutos, con `taller_puede_retirar_v1`: el mapa, el horario y «Ver mi
      trabajo»; también por correo (`workshop_notice_templates.ts`);
    - `quote_reminder` a los 2 días del presupuesto, si el cliente no
      contestó en ese chat, sigue por decidir y el trabajo no entró al
      taller, con «Revisar y aprobar» del presupuesto;
    - `pickup_reminder` a los 3, 10 y 30 días de «lista», si la bici sigue
      en Para retirar y el cliente no escribió en 3 días, con el mapa;
    - se anotan en la hora abierta siguiente del taller
      (`business_hours_json`, sin feriados), y la pasada vuelve sola a esa
      hora (`workshop_notices_next_due_internal`);
    - en sombra (`company_settings.workshop_notice_reminders_mode`: sin
      fila, `shadow`; `on` los manda; `off` los apaga). La sombra anota la
      fila con motivo `shadow`; lo que se calla anota su motivo
      (`customer_replied`, `customer_in_contact`, `no_mobile`,
      `customer_opted_out`);
    - una fila por trabajo, tipo, canal y vez (`occurrence`); lo de antes es
      la vez 1;
    - la revisión de Claude nombra los avisos nuevos y no ve la sombra;
  - `20261209101000_pickup_reminders_each_on_its_own.sql`: cada recordatorio
    de retiro se mira solo. En la primera, el de los 10 días esperaba al de
    los 3, y una bici lista antes de los recordatorios, o con un «paso el
    viernes» el día 2, nunca habría tenido el suyo;
  - leído al aplicar: ningún recordatorio por venir. Ninguna bici avisada
    como lista en 31 días sigue sin retirar, ningún presupuesto de 4 días
    sigue pendiente, y la única bici en Para retirar (PG-00414, de agosto)
    nunca tuvo el aviso de lista;
  - antes, `send-transactional-order-email`, `whatsapp-send` y
    `whatsapp-deliver` con el catálogo de las cinco plantillas
    (`whatsapp_templates.ts`); 1.001 pruebas de las funciones;
  - pruebas en la forma de producción: la suite nueva 42 de 42 y 15 suites
    de avisos, despacho, pasada única, presupuesto y revisión de Claude;
  - volver atrás:
    `rollback_20261209100000_workshop_notices_released_and_reminders.sql`
    (las funciones como estaban; la columna y los tipos nuevos se quedan).
- 2026-12-09 · Relectura de la tarde (17:00 de Chile), sólo lectura:
  - el Mac del taller usó la 1.0.92 todo el día (13 comandos, 12:15–16:30);
    la 1.0.93 le llega al abrir la app;
  - salieron 1 «recibida», 3 presupuestos y 1 «lista», todos por WhatsApp;
    los correos se callaron por `no_email`;
  - el presupuesto en dos toques funcionó con un cliente real: PG-00744 se
    aprobó con el botón de WhatsApp (`whatsapp_button`, scope `quote`)
    3 h 45 min después del envío;
  - nadie usó «Pedir aprobación» ni «Notificar» (B3.3), y nadie marcó Retiro
    sin servicio, así que no salió «Puede retirarla»;
  - ningún recordatorio en sombra todavía, como se leyó al aplicar. Los
    primeros posibles: los presupuestos de hoy el viernes 11 si siguen sin
    decisión, y el retiro de la bici lista hoy el sábado 12.
- 2026-12-09 · R-48, el calendario del taller, en la base (20:56 de Chile,
  `20261209214700_workshop_calendar_days.sql`, con su relectura):
  - los recordatorios se anotan en el turno abierto siguiente del calendario
    del taller (`workshop_calendar_days`), no de la tabla nacional: el 25-dic
    y el 1-ene van al sábado siguiente a las 10:30, como ya iban, y el Sábado
    Santo (27-mar-2027), que el taller trabaja, ya no los corre al lunes;
  - un día que pasa a cerrado corre lo que iba a salir ese día, también lo
    anotado en sombra, con la misma vida; la sombra anota igual;
  - leído al aplicar: la próxima pasada de los avisos vuelve sola el viernes
    11 a las 17:15, con los presupuestos de hoy; ninguna pasada con error;
  - probado en la forma de producción: la suite nueva 39 de 39 y la de
    recordatorios 42 de 42, igual que sin el cambio;
  - volver atrás: `rollback_20261209214700_workshop_calendar_days.sql`.

## 5. Decisiones del dueño que faltan

- **Las cinco plantillas, aprobadas por Meta el 2026-12-09** (mandadas entre
  las 06:40 y las 07:10, `APPROVED` y `UTILITY` en `whatsapp_template_reviews`
  a las 07:38: menos de una hora). Las crea Claude
  (corrige el «no se mandan sin su palabra» del 2026-12-07; dueño,
  2026-12-09: «porque conchatumadre? tu tienes que hacer todo»). Las cinco
  son Utilidad, en español de Chile, con el pie «Viñabike · Taller de
  bicicletas». La revisión de categoría de Meta marcó como Marketing las
  primeras versiones de la 1 y la 3: «¿Lo hacemos?» y «retomar el
  presupuesto» sonaban a venta, y el título «Actualización de tu servicio»
  las dejó como aviso.
  - `taller_cambio_aprobacion_v1` (B3.3), con el título «Actualización de tu
    servicio»: «Hola {{1}}, durante el servicio de tu {{2}} encontramos
    {{3}}. Este cambio tiene un valor de {{4}} y necesitamos tu confirmación
    antes de hacerlo.», con «Sí, háganlo», «No, gracias» y «Tengo una
    consulta». «Sí, háganlo» registra el sí al cambio (`whatsapp_button`,
    `scope = change`); «No, gracias» deja las líneas por aprobar como no
    aceptadas (B3.1).
  - `taller_cambio_aviso_v1` (B3.3), con el mismo título: «Hola {{1}},
    hicimos un cambio en el servicio de tu {{2}} y te lo contamos: {{3}}. Con
    esto, el total queda en {{4}}. Si tienes alguna duda, lo conversamos por
    aquí.», con «Tengo una consulta».
  - `taller_puede_retirar_v1` (B6.1, Retiro sin servicio), con el mapa del
    taller: «Hola {{1}}, tu {{2}} ya está disponible para el retiro en el
    taller. Puedes pasar {{3}}. Si necesitas coordinar el retiro, avísanos
    por aquí.», con «Ver mi trabajo».
  - `taller_presupuesto_recordatorio_v1` (B6.2): «Hola {{1}}, te escribimos
    por el presupuesto de tu {{2}} que te enviamos hace unos días y que
    todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo
    conversamos por aquí.», con «Revisar y aprobar» y «Tengo una consulta»
    (los mismos botones y el mismo comando del presupuesto).
  - `taller_retiro_recordatorio_v1` (B6.2), con el mapa: «Hola {{1}}, te
    recordamos que el trabajo de tu {{2}} está terminado y listo para el
    retiro. Puedes pasar {{3}}. Si necesitas coordinar el retiro, avísanos
    por aquí.», con «Ver mi trabajo».
- ¿Se cobra la revisión cuando el cliente no aprueba? Propuesta: no, salvo
  que se marque en el trabajo.
- Los días de los recordatorios, decididos el 2026-12-09 (el dueño: «tu
  toma las decisiones en pos de lo mejor para el negocio»):
  - presupuesto sin respuesta en el chat, a los 2 días;
  - bici sin retirar, a los 3, 10 y 30 días, cada uno por su cuenta;
  - todos en la hora abierta siguiente del taller.

  Medido en 90 días (al 2026-12-07): de 43 presupuestos, 11 esperaron 2
  días o más (10 se respondieron después y 1 sigue esperando); de 142 bicis
  terminadas, 27 esperaron 3 días o más para el retiro, 6 diez y 2 treinta.
  Con esos días habrían salido unos 46 recordatorios, 3 o 4 por semana.
- Garantía: pasa a ser un tipo de trabajo, y su estado puede quedar como
  etiqueta en Recepción.
- Lo que sólo sabe el coworker:
  - qué pasó con los 7 trabajos de «Revisar»;
  - si PG-00658 y PG-00414 siguen en el local.
