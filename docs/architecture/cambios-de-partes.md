# Los cambios de partes

Qué escribe en la ficha de la bici cada pieza que se instala, pieza por pieza, y qué pasa cuando no calza.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

**Donde el texto diga «local, sin desplegar», ya está en uso:** la base desde el 2026-09-29 y
la app desde el 2026-10-01. Y donde diga que una incompatibilidad rechaza el cierre o la línea,
está apagado desde el 2026-11-30 (Master Schema §6.1).

## Lo instalado lo escribe la transición (2026-09-28)

`20260928060000_job_installed_bike_facts.sql`. De las dos salidas que el
ítem dejaba abiertas —un comando que reciba el trabajo con sus líneas y la
ficha, o que la transición a FINALIZADO derive lo instalado de las líneas
guardadas— se tomó la segunda. El guardado del trabajo es hoy una secuencia de
llamadas desde la app (encabezado, garantía, líneas, bicis, descuento,
factura) con 16 disparadores en las líneas y 23 en los trabajos: juntarlo en
un comando es otro proyecto, y lo instalado no lo necesita.

- **Una sola regla, en el servidor.** `apply_job_installed_bike_facts_internal`
  deriva lo instalado de las líneas guardadas —la rueda de la línea (su
  ubicación, o `which_wheel` si es `none`) y su `hole_count`; «ambas» o sin
  rueda no instala— y lo escribe por la misma puerta,
  `patch_bike_technical_facts_v1`, con la llave de siempre
  (`job_completion:<línea>:<n>:<datos>`). Un cliente ya publicado encuentra
  el recibo y no escribe de nuevo. `n` crece sólo si la línea instala otra
  cosa: una corrección de la ficha hecha después no se pisa, y 28H → 32H →
  28H escribe los tres. La app ya no calcula lo instalado ni busca recibos;
  `wheelInstalledFacts` queda sólo para anunciarlo en el asistente.
- **En la misma transacción que termina el trabajo.**
  `transition_mechanic_job_status` lo aplica al dejar el trabajo FINALIZADO o
  ENTREGADO (el mismo corte que exige el parche; en producción son los únicos
  estados que marcan término), también al repetir el estado terminado, y
  devuelve `installed_bike_facts` (`applied`, `problems`) cuando el cierre
  tiene éxito. **Corrección desplegada y verificada el 2026-09-29:**
  `20260929060000_guard_job_completion_bike_facts.sql` reemplaza el cierre
  parcial anterior. `apply_job_installed_bike_facts_internal`
  conserva sus diagnósticos por línea, pero la transición rechaza todo el
  cierre si devuelve `rejected`, `out_of_range`, `no_wheel`, `invalid_value`,
  `line_without_bike`, `incompatible`, `stale_change`, `mixed_change` o
  `conflicting_build`. Una excepción exterior deshace el `UPDATE` del estado,
  cualquier parche ya aplicado, sus eventos y el recibo del comando. El
  detalle `job_completion_blocked` devuelve todas las líneas; el cliente
  comparte una sola traducción y diálogo de corrección. Un rechazo transitorio
  del parche sale como `55P03`/`job_completion_retry` para que la bandeja
  conserve la llave, incluso si el parche había atrapado el error; jamás sale
  `40001` al PostgREST 14. `pending` y `no_longer_installed` siguen en la
  respuesta de un cierre exitoso como incertidumbre/aviso, no como hecho
  confirmado. Las pruebas de trabajos históricos que antes terminaban
  parcialmente usan fixtures explícitos de estado legado para seguir
  comprobando la puerta de edición y la autoría sin simular un cierre nuevo.
  **Corrección del dueño, 2026-11-30: la compatibilidad está apagada en el
  taller** («no más chequeo de compatibilidad por ahora»). En 45 días ese
  freno rechazó 31 cierres de 4 trabajos. Uno de trece líneas no se pudo
  cerrar y terminó cancelado sin factura. Además, «Configurar» detuvo dos
  guardados porque la ficha había cambiado. Desde
  `20261130210000_workshop_compatibility_checks_off.sql` hay un interruptor,
  `workshop_compatibility_checks_enabled()`. Lee
  `app.workshop_compatibility_checks` y sólo `on` lo enciende; producción no
  lo fija.

  Con el interruptor apagado:
  - El cierre no se detiene por la ficha. Lo que calza limpio se escribe;
    lo demás queda como aviso en la historia de la bici (los avisos que ya
    anota `apply_job_installed_bike_facts_internal`) y en
    `bike_facts_not_applied` de la respuesta. `installed_bike_facts.problems`
    va vacío, así que ni la app instalada lo muestra. Tampoco espera a una
    ficha ocupada: lo que no entró se reintenta al guardar el trabajo.
  - `sync_job_installed_bike_facts_v1` funciona igual.
  - `job_line_gate_check_internal` no rechaza la línea de un trabajo
    terminado.
  - `save_mechanic_job_lines_v1` guarda las líneas aunque la ficha no tome
    lo de «Configurar» (cambió, PT409, o no acepta el dato). Esa bici queda
    fuera de `bike_facts` y el recibo la nombra en `bike_facts_skipped`. Un
    error pasajero sigue deshaciendo el guardado para que la bandeja lo
    reintente.

  En la app, `kWorkshopCompatibilityChecks = false`
  (`lib/modules/bikeshop/config/workshop_compatibility.dart`) quita el motor
  del buscador del trabajo y de la pestaña de tareas, que antes escondía lo
  que juzgaba incompatible. También quita de la línea los chips que juzgan:
  `fits`, `pending`, `incompatible` y `caution`. Los que dicen qué cambia en
  la ficha y en qué rueda siguen. Las pruebas del motor encienden el
  interruptor en su transacción; `workshop_compatibility_checks_off.sql`
  prueba el taller apagado.
- **Una línea corregida en un trabajo terminado**
  (`20260928070000_job_line_installed_bike_facts.sql`). Con el trabajo
  FINALIZADO o ENTREGADO, agregar una línea con perforaciones o cambiarle la
  configuración, la ubicación o la bici aplica lo instalado en la misma
  transacción que la guarda (disparadores en `mechanic_job_items`; el de
  cambio sólo corre si esas columnas cambiaron de verdad, porque la app manda
  la fila completa). **Si lo que esa línea instala no entra a la ficha** —sin
  empleado en la sesión, la bici tomada por otra escritura, un rechazo— **o la
  línea no se puede instalar** —sin rueda, sin bici en un trabajo de varias,
  un número imposible—, **el guardado de la línea falla** (`23514`, con el
  motivo en palabras de taller): línea y ficha no quedan distintas por una
  edición. La primera versión guardaba la línea y se callaba (revisión del
  dueño, 2026-09-28). Borrar una línea terminada o quitarle las
  perforaciones no se impide —la ficha puede estar bien—, pero lo que escribió
  y ya no respalda queda en la historia de la bici en la misma transacción
  (abajo), y si ese aviso no se puede anotar, el borrado o el guardado falla:
  la línea no se va sin su aviso (revisión del dueño, 2026-09-28: la primera
  versión atrapaba el fallo del aviso y confirmaba el borrado). La app sigue llamando `sync_job_installed_bike_facts_v1` después de
  guardar: reintenta lo pendiente de otras líneas y devuelve los avisos. Locks:
  línea → trabajo `for no key update` (el nivel que ya toma
  `update_mechanic_job_costs`) → bici → ficha → llave; ningún disparador del
  trabajo toca líneas. Prueba: `supabase/tests/job_line_installed_bike_facts.sql`
  (la ficha cambia sin la llamada de después; una línea deshecha no deja
  nada; el precio o un trabajo en curso no escriben; una línea agregada
  instala; sin empleado o con 99H la línea no se guarda y línea y ficha siguen
  iguales; con la historia rechazando avisos —forzado con un disparador de la
  prueba— borrar o desconfigurar falla y la línea sigue, mientras la llamada
  de después responde sin fallar y la siguiente lo anota; borrar y
  desconfigurar dejan el aviso sin la app, una sola vez; y una transición que
  no pudo escribir deja lo instalado pendiente en la historia; 30 en total).
- **Lo que no entra a la ficha queda en la historia de la bici.** Además de
  la respuesta, la regla anota en `bike_events` (`severity = 'warning'`,
  fuente `installed_fact_notice`, una vez por recibo) lo instalado que quedó
  pendiente (`installed_fact_pending`: la transición terminó el trabajo pero
  la ficha no lo tomó; se reintenta con la misma llave) y lo que una línea ya
  no respalda (`installed_fact_unsupported`). El panel de la bici ya muestra
  su historia. Cuándo es obligatorio: lo que anota el disparador de una línea
  borrada, desconfigurada o editada lo es (sin aviso, la línea no cambia). Lo
  que anotan la transición y la llamada que sigue al guardado es de mejor
  esfuerzo: si la historia no lo acepta, el trabajo termina igual, el
  problema va en la respuesta y la llamada siguiente lo recalcula desde los
  recibos y lo anota. Esa ruta **no garantiza el aviso durable**: si la app
  se cierra antes de mostrar la respuesta, lo sabe la próxima llamada, no la
  historia.
- **Lo que una línea escribió y ya no respalda no se deshace solo: se
  avisa.** Una línea que pasa a otra bici, a la otra rueda o se borra deja
  en la primera ficha lo que escribió. No se compensa: el recibo guarda el
  valor anterior pero no si estaba confirmado ni de dónde venía, y no se sabe
  cuál asignación era la equivocada (compensar un traslado erróneo dejaría
  mal las dos fichas). Cada vez que se aplica lo instalado de ese trabajo,
  lo último que cada línea escribió en cada bici y clave, y que la línea ya
  no reclama, vuelve como problema (`no_longer_installed`, con la bici y lo
  que decía antes) mientras la ficha lo siga diciendo con el origen de esa
  línea (`job_completion`) y ningún recibo posterior haya escrito esa clave
  en esa bici (revisión del dueño, 2026-09-28). Guardar la ficha por otro
  campo no lo apaga: el formulario manda la ficha completa y conserva el
  origen de lo que no se tocó, y `save_bike_aggregate` deja igual su
  `profile_updated` (la primera versión se apagaba con cualquier guardado).
  Confirmarlo es volver a elegir el dato en su campo, que lo deja `mechanic`;
  el desplegable avisa aunque se elija el mismo valor.
- **`PT409` en la transición.** Su conflicto «el vínculo financiero cambió»
  era un `40001`: PostgREST lo reintentaba sin fin.
- **Revisión de Codex (2026-09-28), corregido:** una línea que pasa a otra
  bici con las mismas perforaciones no llegaba a la otra (ahora se compara
  también la bici del último recibo; lo que quedó en la primera no se deshace
  solo, se avisa: arriba); dos sincronizaciones a la vez calculaban la
  misma llave y la segunda
  chocaba con el recibo (ahora toman el trabajo `for update`); un cliente
  publicado tomaba la llave y esperaba el trabajo mientras la transición
  tenía el trabajo y esperaba la llave (el parche, con fuente
  `job_completion`, toma ahora el trabajo primero); las líneas sin rueda o
  con un número ilegible se saltaban en silencio (ahora vuelven como
  problema; «ambas» sigue sin escribir porque el asistente ya lo avisa); y
  las bicis se toman en orden de bici, no de línea. Los alias de rueda que
  acepta Dart (`delantero`, `position`) no aparecen en las opciones vivas del
  Enrayado (`front`/`rear`), y el parche ya exigía el valor tal cual.
- **Evidencia.** `supabase/tests/job_installed_bike_facts.sql` (34: lee las
  dos fichas de la línea trasladada; con `save_bike_aggregate` real, un
  guardado de notas no apaga el aviso y elegir el dato a mano sí; y el cambio
  de rueda en la misma bici), y sin
  cambios `mechanic_job_status_transition` (22) y `bike_technical_fact_patch`
  (61). Read-back en `supabase/manual_checks/verification/`, que pasa en local
  y falla en producción. En producción ninguna línea tiene hoy `hole_count`:
  no hay datos reales que migrar.
- **Orden de despliegue.** Después de `20260928052000` (y
  `20260928070000` después de ésta) y antes que el cliente: una app nueva contra un servidor sin esta migración no recibe
  `installed_bike_facts`, llama al comando que falta y avisa «no se revisó»
  al terminar cada trabajo.

**Lo que falta del ítem 4.**

- ~~La promoción de «Configurar» se sigue escribiendo después de guardar el
  trabajo~~ — desde el 2026-09-28 viaja con las líneas en un solo comando
  (`guardado-del-taller.md`, «Líneas y ficha en un solo comando»).
- Fotos del trabajo, trabajo y ficha no son una transacción (abajo,
  «Checkpoint: fotos, cierre con ficha pendiente y partes»).
- Terminar el trabajo no se impide por la ficha: si lo instalado no entra
  (sin empleado, la bici tomada), el trabajo queda terminado y la ficha
  atrás hasta el próximo guardado o cambio de estado. Queda anotado como
  pendiente en la historia de la bici, pero no es atómico como la edición de
  una línea.
- Una línea terminada que no se puede instalar porque ya estaba mal antes de
  terminar (sin rueda, sin bici, un número imposible) sólo se dice en la
  respuesta de la transición: no tiene bici donde anotarse, o su bici no
  cambia.
- Los avisos de la historia no se cierran solos: dicen lo que pasó y
  cuándo; la respuesta de la llamada siguiente dice si sigue pendiente.

**Lo que falta de los cambios de partes** (arriba, «La ficha es el estado real
de la bici»):

- Hoy sólo instala en la ficha el Enrayado (perforaciones por rueda). Los
  repuestos con ficha técnica (cassette → velocidades y driver, llanta →
  perforaciones, neumático → medida, freno → tipo y fluido, rotor → tamaño) no
  proponen su cambio: falta la relación concepto + posición entre
  `spec_facts` y las claves de la ficha, en un solo lugar. (2026-09-28, en
  local: la relación existe y ya la siguen el rotor, el neumático, el
  cassette/piñón de rosca y la maza, puntos 3 a 6 del checkpoint; el cassette
  calza con el driver y no escribe «velocidades», que en la ficha es el total;
  la maza pone driver y anclaje del rotor, y sus perforaciones sólo se revisan
  contra la rueda que arma el trabajo.)
- La comprobación de compatibilidad antes de proyectar (una llanta de 28H
  sólo con maza de 28H, o maza nueva en el mismo trabajo). Desde el punto 6
  la maza ya se revisa contra la llanta y el Enrayado del mismo trabajo
  (patrones de Sheldon Brown); falta que la llanta instale sus datos.
- Qué sale de la bici cuando entra la parte nueva (el valor anterior en la
  historia, y la memoria de piezas).
- Mostrar el cambio en la línea («Cambia la ficha: 32H → 28H») y aplicarlo
  al terminar: la puerta ya existe, `apply_job_installed_bike_facts_internal`
  dentro de la transición (ítem 4); cada parte nueva es otra regla ahí, con su
  clave en el comando y en el vocabulario del parche.
- Las dos reglas de repuestos del Sangrado que aún condicionan en
  `fluid_type = mineral`/`dot`.

## Checkpoint: fotos, cierre con ficha pendiente y partes (2026-09-28)

Punto de partida: las ocho migraciones del taller (`20260928052000` →
`050000` → `051000` → `060000` → `070000` → `080000` → `090000` →
`100000`) están en local, sin desplegar, y el cliente depende de ellas. La app de debug corre contra
producción: hasta desplegarlas, lo que sigue se prueba con pgTAP local, el
pedido de Dart pasado por la función local y abrir trabajos sin guardar.

**1. Fotos del trabajo — hecho en local el 2026-09-28 (sin desplegar).**

- Antes: `_saveJob` subía `_newImages` a
  `vinabike-assets/mechanic_jobs/<cliente>/job_<cliente>_<ms>.jpg` antes del
  comando y la tabla (`pegas_table_page.dart`) a la misma carpeta. Un error
  de subida se tragaba (`debugPrint`): el trabajo se guardaba sin la foto y
  nadie lo sabía. Ningún adjunto se anotaba en la bandeja, la ruta no
  llevaba taller y todo se nombraba `.jpg`, también un PDF. La tabla, además,
  reescribía la fila completa del trabajo desde su caché
  (`updateJob(job.copyWith(imageUrls: …))`), también lo que otra persona
  había cambiado mientras tanto.
- Producción (lectura del 2026-09-28): 6 trabajos con foto, 8 objetos bajo
  `mechanic_jobs/`, 2 sin trabajo que las muestre (la última del
  2026-02-13), ninguna URL rota. Esos se quedan donde están.
- Ahora (`20260928090000_job_images_bucket.sql`, `job_attachments.dart`):
  bucket `job-images` (fotos y PDF, 20 MB, lectura por URL como antes),
  ruta `<taller>/<trabajo>/<uuid>.<ext>` con la extensión real y reglas por
  taller (sólo su personal sube, lista y borra, con el trabajo en la ruta;
  sin reemplazo). `BikeshopService.uploadJobAttachment` anota cada adjunto en
  la bandeja (con su trabajo, sesión y formulario) antes de subirlo, y el
  guardado del trabajo lo reclama por su cabecera (`image_urls`): el
  comando sin respuesta lo conserva; escrito, sale de la bandeja; si ningún
  guardado lo lleva, lo borra el formulario al cerrarse o el barrido de la
  próxima sesión, y nunca uno que algún trabajo o bici muestra (el barrido
  pregunta también a `mechanic_jobs`). Un adjunto que no sube, o que no es
  foto ni PDF, detiene el guardado con aviso; uno ya subido no se sube otra
  vez al reintentar. La tabla sube igual y lo agrega con el mismo comando,
  sólo `image_urls` con lo recién leído como lo visto
  (`addJobAttachments`): si otro cambió los adjuntos en ese instante, se
  rechaza sin pisar nada.
- Desde el 2026-09-29 (punto 2d) lo que el barrido va a borrar queda
  marcado antes, bajo el candado; ningún comando lo toma, y la base rechaza
  una URL nueva de `job-images` o `bike-images` cuyo archivo no está o que es
  de otra carpeta.
- Las cuatro reglas de `vinabike-assets` siguen pidiendo sólo `authenticated`
  (chat, WhatsApp y los adjuntos anteriores): va como tarea aparte.
- Evidencia: `workshop_command_outbox.sql` 29 (el taller sube en su carpeta
  bajo el trabajo, no en la de otro, no sin trabajo en la ruta; otro taller
  no lista ni borra; el taller borra el huérfano); read-back
  `20260928090000` 2; `workshop_command_outbox_test.dart` (el adjunto va con
  el guardado sin respuesta y sobrevive al barrido y al cierre del
  formulario, se queda al escribirse; sin guardado se borra, nunca el que un
  trabajo muestra; se relee del equipo como del trabajo; sin que el guardado
  reclame su cabecera, falla) y `job_attachments_test.dart`. No se probó
  subiendo en la app de debug: corre contra producción, donde el bucket no
  existe hasta desplegar.
- Orden de despliegue: `20260928090000` antes que el cliente, con las otras
  seis; sin ella, todo adjunto nuevo del trabajo detiene su guardado.

**2. Terminar con la ficha pendiente — el cambio de estado, hecho en local
el 2026-09-28; la regla de dominio, pendiente del dueño.**

- Antes: el estado se escribía después del comando de líneas, con su llave
  sólo en el formulario (`MechanicJobStatusTransitionCoordinator`: reenvía
  y relee mientras la pantalla sigue abierta). Un cierre entre el guardado y
  el estado dejaba líneas, ficha y factura sin el estado nuevo, y nadie lo
  reanudaba; y un cambio de estado desde la tabla podía adelantarse a un
  guardado del mismo trabajo que seguía sin respuesta.
- Ahora `transitionJobStatus` (formulario, tabla, lista y calendario) sale
  por la bandeja del equipo (`job_status_transition` →
  `transition_mechanic_job_status`), en la cola del trabajo: el comando y su
  llave se respaldan antes de enviarse, un guardado del mismo trabajo sin
  respuesta va primero, una respuesta perdida la cierra el comprobante
  (`mechanic_job_status_transition_events`, por taller) y sólo sale uno que
  dice este trabajo, este estado y esta llave. Sin respuesta queda ahí
  (`MechanicJobStatusTransitionPending`): el formulario da el trabajo por
  guardado, avisa que el estado se aplica solo y conserva la llave; las
  otras pantallas lo dicen sin rojo. Si lo aplica la bandeja sin la pantalla
  (otra sesión, después de cerrar la app), corren igual la historia de la
  bici y la memoria de piezas, y el aviso dice lo que la ficha no tomó.
- Evidencia: `workshop_command_outbox_test.dart` (el estado espera detrás del
  guardado sin respuesta y, tras reiniciar, van en orden, una vez cada uno;
  respuesta perdida sin aplicar dos veces; un comprobante de otro cambio no
  lo retira; el aviso dice lo que la ficha no tomó),
  `workshop_command_outbox.sql` 30 (el intento se anota),
  `workshop_job_status_cache_reconciliation_test.dart` (la tabla recarga
  también ante el pendiente). No se probó contra producción: sin
  `20260928051000` el intento no se anota, y la app de debug no cambia
  estados de trabajos reales.
- Queda, decisión de dominio con el dueño: ¿un conflicto real (la ficha dice
  otra cosa que lo instalado) impide terminar, o termina y queda como tarea?
  Un lock no debería impedirlo (se reintenta, como hoy). La recomendación es
  que el conflicto pida resolver antes de terminar, porque la ficha es el
  estado real de la bici; cambia el comportamiento y se decide antes de
  construirlo.
- ~~Queda, técnico: la decisión de garantía (`decideWarrantyClaim`) sigue
  fuera de la bandeja~~ — hecho en local el 2026-09-29 (abajo).

**2b. La decisión de garantía en la bandeja — hecho en local el 2026-09-29
(sin desplegar).**

- Antes: `decideWarrantyClaim` llamaba al RPC con la llave sólo en memoria
  (`MechanicJobWarrantyCommandCoordinator`: reenvía y relee mientras la
  pantalla sigue abierta). En el formulario, las líneas se guardaban sin
  factura (la decisión es la dueña del documento) y la decisión iba después:
  un cierre entre las dos dejaba el trabajo con las líneas, sin decisión y
  sin documento, y nadie la reanudaba. Desde la tabla, una respuesta perdida
  mostraba un error aunque la decisión se hubiera aplicado, y la decisión
  podía adelantarse a un guardado del mismo trabajo que seguía sin
  respuesta.
- Ahora la decisión es un comando de la bandeja
  (`job_warranty_decision` → `decide_mechanic_job_warranty_claim`, el mismo
  RPC, su seguridad y sus eventos, sin cambios), en la cola del trabajo:
  - **Respaldada con lo que la antecede.** Cuando un guardado del
    formulario decide la garantía, la decisión (y el cambio de estado que el
    mismo guardado pide) se respaldan **en la misma escritura** que las
    líneas, detrás de ellas y con dependencia explícita (`depends_on`): un
    cierre después de respaldar ya no pierde nada, y al volver salen en
    orden líneas → decisión → estado, una vez cada uno. Una dependencia
    espera aunque su comando vaya en otra cola, y deja de esperar cuando ése
    se escribe.
  - **Lo que depende de algo que no se escribió sale con él.** Si las líneas
    se rechazan, chocan (`stale`) o se descartan, la decisión y el estado de
    detrás salen de la bandeja sin enviarse, cada uno anotado como
    `discarded` con `prerequisite_not_written`, y el aviso lo dice («la
    decisión de garantía y el cambio de estado que lo seguían no se
    enviaron: vuelve a pedirlo al guardar de nuevo»). Si la decisión se
    rechaza (la garantía con pagos, sin justificación), el estado de detrás
    sale igual.
  - **Comprobante exacto.** Sólo retira la decisión un evento `decision` de
    este taller, este trabajo y esta llave, con el mismo resultado y el
    mismo motivo; la respuesta directa se mide igual, y una repetición
    (`replay: true`, sin `operation_id`) se concilia sin otra decisión. La
    consulta del recibo filtra por taller (también la del registro, que no
    lo hacía).
  - **`40001` no es un rechazo aquí.** El RPC lo lanza cuando el vínculo con
    la factura cambió entre la lectura y el bloqueo: se reintenta con la
    misma llave.
  - **Sin duplicados.** El RPC es idempotente por llave; además, volver a
    pedir la misma decisión (mismo resultado y motivo) reusa la llave de la
    última pendiente de ese trabajo, también después de reiniciar; otra
    decisión va detrás de ella con llave nueva. Y el siguiente guardado del
    formulario resuelve primero la decisión pendiente de ese trabajo (la de
    la tabla también), después del guardado de líneas pendiente y antes de
    escribir nada: las líneas nuevas no pueden adelantarse a ella.
  - **Nunca se muestra como aplicada.** Sin respuesta queda en la bandeja
    (`MechanicJobWarrantyDecisionPending`): la fila de la tabla sigue con la
    cobertura del servidor; el Estado de la tabla y el panel de garantía del
    formulario dicen «La decisión «X» todavía no se aplica» (un solo aviso,
    `WarrantyDecisionPendingNotice` sobre `VbNotice`); el formulario no da
    la decisión por confirmada ni hace la factura genérica. Elegir otra vez
    la pendiente en la tabla la reenvía con su llave y su motivo, sin
    pedirlo de nuevo. Si la aplica la bandeja sin la pantalla, el aviso dice
    «se aplicó la decisión de garantía «X» que había quedado pendiente» y
    qué pasó con su documento.
  - El registro de la garantía (`register_mechanic_job_warranty_claim`)
    sigue por el coordinador, fuera de la bandeja: va antes que las líneas y
    un corte ahí no deja nada a medias (el formulario lo repite con su
    llave). Desde el 2026-09-29 eso vale sólo para un trabajo ya guardado;
    el de una garantía nueva va por la bandeja, detrás de sus líneas
    (punto 2c).
  - **Revisión de Codex (2026-09-29), seis hallazgos confirmados y
    corregidos:**
    - «La misma escritura» no era una: cada llave se guarda aparte. Un corte
      después de respaldar las líneas y antes de la decisión dejaba unas
      líneas sin factura y sin decisión. Ahora se escribe primero lo que
      depende y después su comando. Lo que quedó sin su comando previo (un
      corte al respaldar o al sacar la cadena) no se muestra como pendiente,
      nunca se envía y sale al reanudar, anotado y avisado («no se envió
      porque lo que iba antes no quedó guardado»). Antes se enviaba como si
      su comando se hubiera escrito.
    - Un cambio de estado pedido aparte (tabla, lista, calendario) con una
      decisión pendiente del mismo trabajo depende de ella. Si el servidor
      la rechaza, el estado no se aplica sobre la cobertura de antes.
    - Reenviar una decisión ya respaldada con la hora de ahora la ponía
      detrás del estado que la seguía: siempre decía «en cola». `submit`
      ordena ahora con el comando como quedó guardado.
    - La reutilización de la llave se decide bajo el candado de la bandeja.
      Dos ventanas que leían antes de respaldar hacían dos decisiones
      iguales.
    - El recibo de la decisión exige el `id` del evento y el taller de la
      bandeja.
  - **Segunda revisión de Codex, cuatro más, corregidos:**
    - Un estado que pasa a depender de la decisión va también después de
      ella en la cola. Con la misma hora y una llave que ordenaba antes, cada
      uno esperaba al otro para siempre.
    - Lo que depende de un comando que esta versión no sabe leer (otra
      versión de la app) no es huérfano.
    - Una decisión igual a la pendiente, con un estado detrás, reusa la
      pendiente y le cuelga el estado.
    - Un `id` en blanco no vale como recibo.
- Evidencia:
  - `workshop_warranty_decision_outbox.sql` 13 (el RPC tal cual, con dos
    talleres):
    - las líneas guardadas sin documento y la decisión después dejan un
      documento con esas líneas;
    - la consulta del recibo está vacía antes y trae el mismo evento
      después, también como `authenticated`;
    - la repetición devuelve el mismo evento: 1 evento, 1 factura;
    - la decisión antes que las líneas deja el documento sin ellas (por eso
      el orden);
    - un rechazo no deja nada; la llave con otra decisión choca (`23505`);
    - otro taller da `42501` y su consulta no ve nada;
    - el estado FINALIZADO después de la decisión confirma el documento y
      descuenta el stock.
  - `workshop_command_outbox.sql` 31 (los intentos de la decisión se
    anotan, también el descartado por su dependencia).
  - `workshop_command_outbox_test.dart`, 29 casos de la decisión (93 en
    total, con los de las dos revisiones):
    - reinicio después de las líneas;
    - líneas pendientes: la decisión no se adelanta;
    - líneas rechazadas o descartadas: lo de detrás sale y se dice;
    - respuesta perdida conciliada;
    - sin respuesta ni recibo: queda, y la repetición se concilia;
    - el recibo de otra decisión no la retira;
    - una decisión rechazada saca el estado;
    - `40001` queda pendiente;
    - el orden en la cola de la tabla;
    - otra cuenta u otro taller no la envían;
    - la reutilización de la llave;
    - la dependencia entre colas;
    - los avisos;
    - de la revisión: un corte tras 1 y tras 2 de las 3 escrituras, lo que
      quedó sin su comando previo, el estado aparte que depende de la
      decisión (y el de otro trabajo que no), el reenvío con otra hora, dos
      ventanas a la vez, y los recibos de otro taller, sin `id` o con `id`
      en blanco;
    - de la segunda revisión: la misma hora y una hora anterior, el
      comando ilegible, y la decisión igual con estado detrás.

    Los 27 mutantes de esa lógica mueren. Dos sobrevivían:
    - reusar la llave sin mirar el trabajo;
    - aceptar cualquier evento: el caso fallaba por el taller y no por la
      decisión.

    Se corrigieron los casos que debían matarlos.
  - Guardias de arquitectura: la decisión sólo sale por la bandeja y el
    formulario la respalda con las líneas, antes de ellas el estado, y la
    resuelve antes de guardar.
  - `warranty_decision_pending_notice_test.dart`: claro y oscuro, 320 px,
    se anuncia entero.
  - Suites vecinas sin cambio: `save_mechanic_job_lines` 148,
    `mechanic_job_status_transition` 22, `job_installed_bike_facts` 34,
    `job_line_installed_bike_facts` 30.
  - En la app de debug, contra producción, con una decisión «No cubierto»
    sembrada para PG-00265 y la bandeja sin poder enviar (falla
    `offlineBeforeSend`, y `p_operation_key` vacío como red):
    - en el Estado de la tabla, en escritorio y en teléfono, «Cubierto»
      sigue marcado, «No cubierto» lleva el reloj y el aviso dice que
      todavía no se aplica;
    - en el formulario, «Cobertura: Cubierto» y debajo el mismo aviso;
    - después: siembra borrada, falla desarmada, 0 eventos de prueba en
      producción, las mismas 6 decisiones, PG-00265 sigue cubierta.

    Sin captura: el modo oscuro en la app real (sí en la prueba del aviso).
- Límites:
  - lo pendiente vive en la bandeja del equipo que lo pidió; otro equipo ve
    la cobertura del servidor hasta que se aplique;
  - sin red, una decisión pendiente detiene el siguiente guardado de ese
    trabajo en ese equipo, para no escribir encima (igual que un guardado de
    líneas pendiente); no hay «descartar» en pantalla (Codex lo marcó; queda
    así a propósito);
  - en un navegador sin Web Locks, el candado de la bandeja es de cada
    pestaña (así era antes, para todos los comandos); dos pestañas pueden
    intercalar lecturas y escrituras;
  - un formulario abierto antes de que otra ventana aplicara la misma
    decisión la vuelve a pedir con otra llave: el RPC anota otro evento
    igual y resincroniza el documento (no hace otro). Es el camino de la
    re-emisión de un espejo heredado, con 0 casos en producción; cerrarlo
    pide que el RPC distinga «misma decisión ya aplicada», y eso cambia el
    RPC que se pidió reutilizar;
  - un guardado que no decide la garantía sigue enviando el estado después
    del recibo de las líneas, con su propio respaldo: entre el recibo y ese
    respaldo queda la ventana de antes;
  - producción tiene 7 garantías, las 7 registradas y ninguna activa
    (lectura del 2026-09-29): el camino del formulario que decide en el
    guardado (espejo heredado sin registro) tiene 0 casos hoy.
- Orden de despliegue: `20260928051000` (acepta `job_warranty_decision` en
  el registro de intentos) antes que el cliente, con las otras.

**2c. El alta de un trabajo nuevo en la bandeja — hecho en local el
2026-09-29 (sin desplegar).**

- Antes: el formulario creaba el trabajo con un `insert` directo
  (`createJobOnce`, con el id que elegía el formulario) y **después**
  respaldaba sus líneas en la bandeja. Un cierre entre el alta y su
  respuesta dejaba el trabajo creado sin líneas ni factura, y nadie lo
  continuaba: había que encontrarlo en la tabla y rehacer las líneas.
  «Trabajo creado» lo anotaba la app después del alta, y la recuperación
  por `23505` lo volvía a anotar. Una garantía nueva, además, registraba su
  trabajo original por el coordinador antes del alta.
- Producción (lectura del 2026-09-29, sin atribuirlo a este corte):
  - 13 de los 173 trabajos recientes no tienen líneas; los hay abiertos a
    propósito;
  - un trabajo tiene «Trabajo creado» dos veces. No se limpió.
- Ahora (`20260929010000_create_mechanic_job.sql`):
  - **Comando con llave y recibo.** `create_mechanic_job_v1(p_operation_key,
    p_job)` crea el trabajo con el id que eligió el formulario; la llave es
    ese id.
    - **Taller.** El trabajo va al taller del perfil activo de quien llama.
      Si `p_job` trae otro, da `42501`.
    - **Columnas.** Sólo entran las que el formulario manda en un alta;
      otra da `22023`. Los disparadores del trabajo corren igual.
    - **Historia.** Anota «Trabajo creado» en la bici en la misma
      transacción.
    - **Recibo.** Lo guarda `mechanic_job_creations`, único por taller y
      llave, y por taller y trabajo.
    - **Repeticiones.** La misma llave con el mismo contenido devuelve el
      recibo (`replayed: true`) sin escribir. Da `23505` si la misma llave
      llega con otro contenido, o si otra llave trae un id que ya existe.
    - **Dos envíos a la vez.** Se esperan: hay un candado por id, y el
      segundo devuelve el recibo del primero.
    - **Consulta.** `get_mechanic_job_creation_v1(p_operation_key, p_job)`
      lee el recibo por llave y taller cuando la respuesta se perdió. Con el
      contenido enviado dice si es el que escribió esa llave
      (`payload_matches`, la misma huella que compara el alta).
    - **Permisos.** Sólo `authenticated` ejecuta las dos funciones. La tabla
      no da nada a `anon` ni `authenticated`, tampoco TRUNCATE, REFERENCES
      ni TRIGGER: los privilegios por defecto los daban y el RLS no los
      cubre.
  - **Respaldado antes del primer envío.** El formulario respalda en una
    sola escritura de la bandeja, cada uno dependiente del anterior:
    - el alta (`job_create`);
    - sus líneas (`job_line_save`);
    - en una garantía nueva, su registro (`job_warranty_registration`,
      nuevo comando de la bandeja);
    - la decisión de garantía y el estado, si el guardado los pide, detrás.

    Se escribe primero lo que depende y el alta al final. Un corte a mitad
    deja sólo dependientes sin su comando, que salen sin enviarse; nunca un
    alta sin sus líneas. Al volver, la reanudación envía alta → líneas →
    registro → decisión → estado, una vez cada uno.
  - **El registro de una garantía nueva va detrás de las líneas.** Registra
    sobre el trabajo ya creado y agrega su bici si falta (el RPC hace
    upsert). En un trabajo ya guardado sigue por el coordinador.
  - **Nada se da por creado sin recibo.** El formulario adopta el trabajo
    (id, número, versión) sólo del recibo del alta.
    - **Sin respuesta**, queda abierto con un aviso neutro («todavía no está
      creado… Puedes seguir editando: el próximo Guardar lo envía primero»).
    - **El Guardar siguiente** resuelve el alta pendiente y adopta el
      trabajo creado. Lo cambiado después va como parche sobre lo que el
      alta escribió; la cabecera, contra lo que el alta dejó.
    - **Si otra ventana o la reanudación la está enviando**, espera y lo
      dice.
    - **Si el alta se rechaza**, lo que la seguía sale sin enviarse y el
      aviso lo dice.
    - **Sin la pantalla**, el aviso de la bandeja dice «se creó el trabajo
      PG-… que había quedado pendiente en este equipo; sus líneas van
      detrás».
  - **Recibo exacto.**
    - El alta la retira sólo un recibo con operación, el trabajo del mismo
      id y el taller de la bandeja. Si llega por la consulta, además, del
      mismo contenido.
    - El registro lo retira sólo el evento de este trabajo, este trabajo
      original y esta llave, del taller. También vale el registro que ya
      estaba, que el servidor devuelve como repetición.
  - **Adjuntos.** Los subidos antes del alta los lleva el alta
    (`image_urls`). Mientras esté pendiente, ni el barrido ni cerrar el
    formulario los borran.
  - **Factura.** Sus reglas no cambian: la hace el guardado de líneas, en su
    transacción. En pgTAP, servicio, componente y venta la crean; cotización
    y garantía nueva, antes de su decisión, no.
  - **Salir sin «Guardar» pregunta (2026-11-30).** El alta sale sólo con
    «Guardar», pero el cliente y la bici que se crean dentro del formulario
    se guardan al tiro. Salir por la barra lateral, un aviso o un enlace
    botaba la pega sin aviso; el borrador devolvía sólo el texto. Así se
    perdieron tres pegas el 27 y el 28 de noviembre, sin rastro en el
    servidor ni en `workshop_command_attempts` (nunca se respaldaron). Ahora
    la ruta pregunta (`RouteExitGuard`, «Seguir editando», «Salir sin
    guardar» o «Guardar»), también al cerrar la pestaña; ver
    `docs/architecture/write-durability-contract.md`, «Salir con algo sin
    guardar». Una pega que falta con cliente y bici recién creados y sin
    alta detrás, o una rehecha cuyo ingreso es la hora del formulario nuevo,
    es la huella de este caso.
  - **Otros caminos de alta.** No hay otro. La conversión de una cotización
    es sobre la misma fila; el portal sólo lee. «Prueba rápida» del debug
    (`createJob`) llama al mismo RPC, sin líneas.
  - **Avisos.** Los de la bandeja muestran el mensaje del servidor, no la
    forma de depuración de la excepción. Vale también para la decisión: su
    prueba fijaba la forma cruda.
  - **Revisión de Codex (2026-09-29): nueve hallazgos.** Seis se
    confirmaron y se corrigieron. Uno quedó así a propósito, otro es
    anterior a este bloque y el último sólo existe en depuración.
    - Un corte a mitad de respaldar dejaba líneas y registro huérfanos. Si
      el mismo trabajo nuevo se guardaba otra vez, la llave del alta volvía,
      lo viejo revivía delante de ella y cada uno esperaba al otro para
      siempre; además se habrían mandado las dos tandas de líneas. Ahora
      `enqueue` saca los huérfanos en su propia escritura antes de respaldar
      nada.
    - Al sacar una cadena rechazada, los borrados iban en el orden de
      lectura, que es el de escritura: primero lo dependiente. Un corte
      dejaba el alta sola, y la reanudación la enviaba sin líneas. Ahora
      `_save` borra cada comando antes que lo que dependía de él. Vale para
      toda cadena, también la de la decisión de garantía.
    - Tras un fallo local a mitad de respaldar, el formulario olvidaba sus
      llaves. Reusaba la del alta con otro contenido mientras la anterior
      seguía en la bandeja. Ahora las conserva (con el alta completa) y el
      próximo Guardar resuelve primero lo que haya quedado.
    - El recibo consultado no probaba el contenido. Ahora la consulta lleva
      el contenido y un recibo de otro contenido no retira el alta.
    - Otra pestaña, o la reanudación, podía enviar el alta entre el respaldo
      y el envío de ésta, que mostraba un error aunque el trabajo existía.
      Ahora `runOrReconcile` pregunta al recibo. El formulario también
      resuelve así el alta pendiente, y el servicio ya no llama al RPC
      directo.
    - Los privilegios de la tabla de recibos (arriba).
    - **No se cambió: los adjuntos se suben antes de respaldar el alta.**
      Un alta respaldada con la URL de un archivo que no alcanzó a subir
      dejaría el trabajo con un enlace roto. Si la app se cierra entre la
      subida y el respaldo no queda nada escrito, el barrido borra el
      archivo, y nunca se dijo «guardado».
    - ~~**Anterior a este bloque: el barrido de adjuntos** vuelve a mirar
      la bandeja bajo el candado, pero borra en Storage después de
      soltarlo~~ — cerrado el mismo día (punto 2d).
    - **Sólo en depuración: «Prueba rápida»** (`kDebugMode`) crea sin la
      bandeja y agrega la bici en otra escritura.
  - **Segunda revisión de Codex, sobre las correcciones: cuatro más,
    corregidos.** Dio por buenas la de los huérfanos, la del contenido del
    recibo y la de los privilegios.
    - Un segundo fallo local al resolver lo pendiente también olvidaba las
      llaves. Ahora las conserva, las del alta y las de las líneas.
    - El borrado del almacenamiento del equipo ignoraba el `false` de la
      plataforma y seguía con los dependientes. Ahora se detiene, como la
      escritura.
    - Un recibo de otro contenido, con el alta ya fuera de la bandeja,
      quedaba como espera sin fin. Ahora es definitivo y se dice («esa llave
      ya se usó con otro contenido… búscalo en Trabajos»).
    - `submit` con una decisión de garantía reusada buscaba el comando otra
      vez y podía no hallarlo si otra pestaña la sacaba. Ahora usa el que
      quedó respaldado.
- Evidencia:
  - `create_mechanic_job.sql`, 55 casos:
    - el recibo vacío antes de escribir;
    - un corte forzado al insertar el recibo no deja trabajo ni evento;
    - el alta con el id del formulario, su número, taller, autor y un solo
      «Trabajo creado» con el payload exacto;
    - la repetición con la misma operación, también leída como
      `authenticated`;
    - la consulta con el mismo contenido lo confirma; con otro, dice que no
      es el suyo; sin contenido, no afirma nada;
    - `23505` con otro contenido y con otra llave para el mismo id;
    - `22023` sin id, con un campo no permitido o con llave vacía;
    - otro taller: `42501`, su consulta vacía, y el mismo id da `23505`;
    - `anon` sin ejecución, y la tabla sin ningún privilegio para `anon` ni
      `authenticated`;
    - las líneas detrás: el servicio crea una factura con su línea, bici y
      descuento, y repetirlas no hace otra. La cotización, el componente
      (queda `component`/`item_service`, sin revisión pendiente) y la venta,
      cada uno con su regla;
    - la garantía nueva: líneas sin documento, registro con su bici
      marcada de garantía, decisión cubierta y documento con el producto.
  - `scripts/db/job_creation_race_probe.sh`, dos conexiones reales en
    local. A crea y retiene 15 s; B manda la misma alta 10 s antes del
    commit de A, espera y recibe el recibo de A como repetición. Queda 1
    trabajo, 1 evento y 1 recibo. Con la función sin el candado, B falla
    con `mechanic_jobs_pkey` (`23505`), que la bandeja habría tomado por
    rechazo y habría sacado las líneas.
  - `workshop_command_outbox_test.dart`, grupo «el alta del trabajo» y
    adjuntos (115 en total):
    - un corte tras 0, 1 y 2 de las 3 escrituras: no sale nada y no queda
      el alta;
    - la app se cierra tras el alta: al volver salen líneas y registro, una
      vez cada uno y en orden;
    - sin red: nada sale, el aviso dice «todavía no está creado», las líneas
      pedidas por su llave esperan al alta, y al volver sale todo en orden;
    - respuesta perdida conciliada por el recibo;
    - sin recibo a la vista queda pendiente, y el reenvío se concilia sin
      otro trabajo;
    - el alta rechazada saca líneas y registro, y lo dice;
    - recibos de otro trabajo, de otro taller o sin trabajo no la retiran;
    - el registro de otra garantía no lo retira, y el que ya estaba sí;
    - la cola del trabajo;
    - otra ventana que reanuda mientras ésta envía: un trabajo, y las
      líneas nunca antes;
    - los adjuntos del alta sobreviven al barrido y al cierre sin red;
    - de la revisión:
      - un corte tras 0, 1 y 2 borrados al sacar un alta rechazada, que
        nunca la deja sin sus líneas;
      - un corte al respaldar y el mismo trabajo guardado otra vez: lo
        viejo sale sin enviarse y la cola no se traba;
      - otra pestaña que envía el alta entre el respaldo y el envío (cada
        una con su candado): el recibo la da por creada;
      - el recibo de la misma llave con otro contenido no la confirma. En la
        bandeja sigue pendiente; fuera de ella se rechaza y se dice;
      - la misma decisión reusada con un estado detrás, que otra pestaña
        envía antes: se concilia por su recibo.

    Diecinueve mutantes mueren:
    - en la bandeja: orden de escritura, id y taller del recibo del alta,
      recibo del registro, adjuntos, repetición del registro, cola del
      trabajo;
    - por la revisión: borrado sin orden, huérfanos sin sacar, `submit`
      sin consultar el recibo, recibo sin comparar el contenido, consulta
      sin el contenido;
    - de la segunda revisión: conflicto como espera, `submit` sin el
      comando respaldado, borrado sin mirar la plataforma;
    - en el formulario: olvidar las llaves tras un fallo local, al guardar
      y al resolver;
    - en el servicio: el orden de la cadena y resolver el alta sin
      `runOrReconcile`.

    Siete los mata sólo una guardia de texto: el sondeo real, el
    almacenamiento real, el formulario y el servicio. Ninguno tiene prueba
    de comportamiento.
  - Guardias de arquitectura (17):
    - el alta sólo sale por el comando, antes de las líneas y encadenada
      con ellas;
    - nada inserta en `mechanic_jobs` directo;
    - la cabecera mostrada se conserva;
    - el orden alta → adopción → líneas al resolver lo pendiente;
    - la consulta lleva el contenido;
    - el formulario conserva sus llaves tras un fallo local, al guardar y
      al resolver;
    - el almacenamiento no ignora un borrado fallido.
  - Barrido Dart del área: 488 pasan; fallan las 3 conocidas de
    `bike_form_dialog_layout_test`.
  - `workshop_command_outbox.sql` 31.
  - Read-back de `20260929010000`, 3 de 3. Antes de corregir falló en
    local: `anon` y `authenticated` tenían TRUNCATE, REFERENCES y
    TRIGGER.
  - App de debug (contra producción, sin guardar): tras la recarga,
    «Nuevo Trabajo» abre con sus cinco tipos y Cancelar vuelve a Trabajos:
    Activos con los 18 trabajos. El alta no se probó guardando: el RPC no
    existe en producción.
- Límites:
  - lo pendiente vive en la bandeja del equipo que lo pidió. Otro equipo no
    ve el trabajo hasta que se crea;
  - un cambio de cabecera hecho mientras el alta sigue sin respuesta vive
    sólo en el formulario hasta el Guardar siguiente. Si la app se cierra
    antes, el trabajo se crea con lo del primer intento; nunca se dijo
    guardado;
  - en un navegador sin Web Locks el candado de la bandeja es de cada
    pestaña, como para todos los comandos. El candado del RPC cubre el
    doble envío;
  - los 13 trabajos sin líneas y el evento doble de producción siguen como
    están;
  - «Prueba rápida» del debug no funciona hasta desplegar;
  - tras un fallo local a mitad de respaldar, el Guardar siguiente
    pregunta al servidor si el alta se escribió. Sin red se detiene con el
    aviso de alta pendiente, aunque quizá nada quedó.
- Orden de despliegue, antes que el cliente:
  - `20260928051000`, que acepta `job_create` y `job_warranty_registration`
    en los intentos;
  - `20260929010000`.

  Sin ellas ningún trabajo nuevo se crea.

**2d. La carrera del barrido de adjuntos — cerrada en local el 2026-09-29
(sin desplegar).**

- Antes: el barrido de la bandeja comprobaba bajo el candado que nadie
  llevaba un adjunto, y soltaba el candado antes de borrarlo en Storage.
  - En ese intervalo otra ventana podía ponerlo en un alta o en un guardado
    de líneas.
  - El trabajo se creaba con la URL y el archivo desaparecía.
  - Reproducido con dos ventanas y un borrado controlado (abajo), en el
    alta y en la edición de líneas.

  Además:
  - un adjunto se protegía sólo por la llave del comando que lo reclamó;
  - un borrado fallido se reintentaba sólo al abrir la sesión;
  - la base aceptaba cualquier URL.
- **Ahora, en el equipo** (`workshop_command_outbox.dart`):
  - **Marca antes de borrar.** Un adjunto que se va a borrar queda
    «borrándose» (`deletingAt`) en la misma escritura, bajo el candado, que
    comprueba que nadie lo lleva. Recién entonces se borra en Storage.
    - Borrado, queda como lápida (`deletedAt`) 30 días.
    - Si el borrado falla o un cierre lo corta, sigue marcado, y cada
      reanudación lo reintenta.
    - La marca no se quita: el archivo puede ya no estar.
  - **Nadie toma un adjunto retirado.** El respaldo rechaza, antes de
    escribir nada, un comando o lo que lo sigue si trae:
    - un adjunto nuevo marcado o con lápida;
    - uno anotado para otro trabajo u otra bici.

    Es nuevo lo que el guardado de líneas no vio ya en el trabajo; en un alta
    o una bici, todo. Una URL que el trabajo ya muestra no se juzga. El envío
    tampoco manda un comando que lleve un adjunto retirado: sale rechazado,
    con lo que lo seguía.
  - **Lo protege quien lo lleva.** Un adjunto no se borra si cualquier
    comando pendiente lo lleva, no sólo el que lo reclamó. Un corte entre
    escribir el comando y su reclamo, o dos pendientes con la misma URL, lo
    dejaban sin dueño.
  - **Otros detalles:**
    - sin Web Locks (cada pestaña con su candado) no se borra lo de otra
      sesión, sólo lo de un formulario propio que se cerró;
    - `discard` no saca un comando que una sesión viva está enviando;
    - si falla la consulta de referencias no se toca nada;
    - una subida que termina después de que el barrido la borró vuelve a
      quedar borrándose;
    - la tabla usa un dueño por intento de carga.
  - **Los formularios.** El del trabajo saca el adjunto rechazado de la
    lista y lo dice: «Un adjunto nuevo ya no está… No se guardó nada: vuelve
    a adjuntarlo y guarda». El de la bici hace lo mismo con la foto y no lo
    trata como resultado incierto. Hay que volver a elegir el archivo.
- **Ahora, en la base** (`20260929020000_managed_image_urls_exist.sql`): el
  disparador de `mechanic_jobs` y el de `bikes` rechazan (`22023`) una URL
  nueva de `job-images` o `bike-images` si:
  - su archivo no está en `storage.objects`; o
  - no está bajo `<taller>/<ese trabajo o bici>/`.

  Detalles:
  - vale para todo escritor: el alta, el guardado de líneas, la tabla, la
    bici o una escritura directa;
  - lo que la fila ya tenía, quitar URLs y otros buckets (`vinabike-assets`)
    no se juzgan;
  - la consulta y el fragmento de la URL no cuentan como nombre.

  Es la garantía que no depende de lo que recuerde el equipo: otro equipo,
  una pestaña sin Web Locks o una lápida vencida no guardan un enlace a un
  archivo que no está.
- **Evidencia:**
  - **Dart:** `workshop_command_outbox_test.dart`, 129 en total.
    - La carrera: en el alta y en la edición de líneas, B barre y su borrado
      queda en camino mientras A guarda con ese adjunto. En el código de
      antes el trabajo quedó mostrando el archivo borrado (reproducido);
      ahora A recibe el rechazo, no se respalda nada y ningún trabajo muestra
      un archivo borrado.
    - Borrado que falla, reinicio y reintento aunque la dueña vuelva.
    - La lápida dura 30 días y después sale.
    - Lo que el trabajo ya muestra no se juzga; un adjunto de otro trabajo
      no entra; lo que va detrás también se juzga.
    - De la revisión: el corte entre el comando y su reclamo; dos pendientes
      con la misma URL; el comando con un adjunto marcado sin candado
      compartido; sin Web Locks; `discard` en vuelo; el reintento en la
      reanudación; la subida tardía.

    21 mutantes mueren; 4 sólo por guardias de texto (formularios y tabla).
    La prueba anterior «descartado mientras volaba» cambió al contrato nuevo:
    mientras vuela no se descarta, y al terminar sin red se descarta y no
    revive.
  - **pgTAP:** `managed_image_urls_exist.sql` pasa 18 de 18: disparador en
    trabajo y bici, foto principal, otra carpeta, otro taller, lo que ya
    estaba, quitar, `vinabike-assets`, consulta en la URL, el alta y el
    guardado de sólo adjuntos como empleado. Sin los disparadores fallan 12.
  - **Read-back** de `20260929020000`: 2 de 2, y falla antes de aplicar.
  - **Vecinos:** `create_mechanic_job` 55, `save_mechanic_job_lines` 148,
    `atomic_bike_aggregate_save` 56, `workshop_command_outbox` 31 (las
    reglas de Storage por taller), `workshop_warranty_decision_outbox` 13,
    `mechanic_job_status_transition` 22. `supply_need_inventory_commitments`
    falla 3 de 57 (fotos de productos), lo mismo sin estos disparadores:
    anterior.
  - **Producción, sólo lectura:** 6 trabajos muestran 6 archivos, todos en
    `vinabike-assets`, ninguno falta. Ninguna bici muestra fotos. Todavía no
    hay URL de `job-images` ni `bike-images`.
  - **Revisión de Codex en dos vueltas.**
    - Primera: 8 hallazgos; se corrigieron 7. El de otro equipo queda como
      límite (abajo).
    - Segunda: 4 más; se corrigieron 2 (consulta en la URL, subida tardía).
      Quedan el mismo de otro equipo y la restauración (abajo).
  - **Barrido Dart del área:** 508 pasan; fallan las 3 conocidas de
    `bike_form_dialog_layout_test`.
  - **App de debug:** recargada sin errores, en Trabajos: Activos con los 18
    trabajos. No se subió ni se guardó nada: corre contra producción, donde
    ni los buckets ni el disparador existen.
- **Límites:**
  - Otro equipo que guardara la URL entre la consulta de referencias y el
    borrado no lo impide nadie. Pero la bandeja de un equipo sólo borra lo
    que ese equipo subió, con un nombre al azar que ningún otro conoce: no
    es un flujo real.
  - Sin Web Locks, los archivos abandonados de otra pestaña quedan en
    Storage hasta que los barra una sesión con candado compartido.
  - Una ventana dormida más de 30 días que vuelve con un adjunto nuevo ya
    no recibe el aviso temprano del equipo, pero la base rechaza el guardado
    si el archivo no está.
  - El disparador no mira el dominio de la URL: una URL de otro proyecto de
    Supabase con la misma ruta se juzga como propia. No hay flujo que las
    traiga.
- ~~**Decisión del dueño, pendiente:** qué hace una restauración con una URL
  de `job-images` o `bike-images` cuyo archivo ya no está~~ — decidida el
  2026-09-29 por Codex y Claude con la delegación del dueño: se omite sólo
  esa URL, con informe (2e, abajo).
- **Orden de despliegue:** `20260929020000` después de `20260928050000` y
  `20260928090000` (los buckets), y antes que el cliente, con las demás.

**2e. Restaurar un respaldo cuando falta un archivo — SQL desplegado el
2026-09-29; cliente Flutter local.**

- Antes: el respaldo guarda filas, no archivos de Storage. Desde 2d, un
  trabajo o una bici no acepta una URL de `job-images` o `bike-images` cuyo
  archivo no está, y restaurar reinserta las filas: un solo archivo que
  faltara hacía fallar la restauración entera, con un error de base en la
  pantalla (y la app decía «Error: null», porque leía `error` y la negativa
  venía en `message`).
- **Decisión (Codex y Claude, con la delegación del dueño):** se restauran los
  datos y se omite sólo la URL que el disparador no admitiría
  (`managed_image_url_problem`). Esa URL es la de un archivo que ya no está o
  de la carpeta de otro trabajo o bici. Nada queda apuntando a un archivo que
  no existe o que es de otro registro, y nada se omite en silencio.
  - La respuesta trae `omitted_attachments`, uno por registro y campo: tabla,
    registro, rótulo (número del trabajo, marca y modelo de la bici), campo
    (`image_urls` o la foto principal `image_url`), URL y motivo. Una lista
    vacía dice que no faltó nada.
  - El respaldo guarda el informe en `database_backups.restore_report`
    (fecha y lista), que se ve después en Respaldos → Ver detalles.
  - El respaldo mismo no cambia: sigue nombrando la URL para quien lo
    descargue. Las URL de otros buckets o sitios no se juzgan, como en el
    disparador.
  - Si la restauración falla por otra cosa, no se restauró nada y la
    respuesta no informa omisiones.
- **Lo que apareció al revisarla con datos reales, y la revisión de Codex.**
  - El respaldo guarda 38 tablas y la restauración las borra y reinserta,
    pero el esquema creció. En producción, de las llaves foráneas que
    apuntan a esas tablas desde otras que el respaldo no guarda:
    - 173 bloquean ese borrado;
    - 70 borrarían en cascada lo que el respaldo no devuelve: fichas
      técnicas, historia de las bicis, bicis y tareas de los trabajos, fotos
      y fichas de productos, líneas de facturas de compra;
    - 48 dejarían vínculos en null.
  - Hoy la restauración falla en los 10 talleres por
    `payment_terminal_terms_method_fk` (cada taller trae sus terminales al
    crearse), y ese fallo era lo único que protegía lo demás.
  - En el taller principal, 100 tablas no respaldadas tienen filas que
    dependen de lo que se borraría. Por ejemplo:
    - 189 fichas técnicas y 837 eventos de historia de las bicis;
    - 473 bicis y 370 tareas de los trabajos;
    - 4.604 valores de fichas de productos;
    - 391 eventos de estado de los trabajos.
  - **Codex encontró un caso peor:** un respaldo antiguo no trae todas las
    tablas. Al único completado del taller principal (2025-12-09) le faltan
    las 7 de la mensajería, porque es anterior a `20260508164500`.
    Restaurarlo borraba todos los mensajes de hoy sin reponerlos, y daba
    éxito. Las 11 tablas que ese respaldo guarda en `null` estaban vacías;
    `create_backup` guarda así una tabla vacía.
  - Decisión: **restaurar nunca borra lo que no devuelve.**
    - `restore_backup` se niega antes de tocar nada en dos casos:
      - al respaldo le falta una tabla (`restore_backup_incomplete`, «es de
        una versión anterior y no guarda mensajes, …»);
      - hay filas que dependen de lo que borraría y que no vuelven, sea de
        tablas que el respaldo no guarda o de otro taller
        (`restore_would_lose_uncovered_data`).

      Las dependencias se leen del catálogo de llaves, así que una tabla
      nueva aparece sola. Su alcance es, tabla por tabla, la condición exacta
      del borrado (`restore_backup_covered_scope`): las tablas hijas se
      borran por su padre, no por su taller.
    - **El motor repite las dos comprobaciones** después de cercar
      (`share row exclusive`) las 38 tablas que va a reemplazar y de tomar
      (`for update`) las filas del taller.
      - La negativa vale para quien llame a `restore_backup_internal`
        directo, que admite `service_role`.
      - Vale también para una fila que otra sesión cuelgue entre la consulta
        y el borrado: esa sesión espera, y después falla o apunta a la fila
        restaurada.
      - El cerco evita otra carrera que vio Codex en la segunda vuelta: una
        fila nueva, como un cliente con su dirección, creada entre la cuenta
        y el borrado.
      - El cerco frena, mientras dura, las escrituras de todos los talleres
        en esas tablas, como ya hacía el de proveedores y facturas. Un
        interbloqueo con un escritor aborta la restauración entera, sin nada
        a medias.
    - La app pregunta lo mismo antes de ofrecer el botón
      (`restore_backup_preflight`), y también si cambiaron los proveedores o
      las facturas de compra, que el motor exige con los mismos ids
      (`restore_backup_foundation_blocker`).
      - Mientras revisa, no hay botón.
      - Si no se puede, dice por qué y ofrece Descargar JSON: las tablas que
        faltan, lo que se perdería (lo nombrado antes que lo técnico) o el
        cambio de proveedores.
      - Si se puede, nombra cada archivo que no volverá, contado una vez
        aunque la foto principal esté también en la galería.
    - Después de restaurar con omisiones, un diálogo las lista registro por
      registro.
    - Si falla la recarga de la lista después de restaurar, el resultado
      sigue siendo éxito (antes se informaba como fallo).
  - **Discrepancia con Codex, resuelta con evidencia:** Codex propuso negar
    el respaldo entero si una URL es de la carpeta de otro registro. Queda la
    omisión con motivo, porque esa URL no se puede reinsertar (la rechaza el
    disparador de 2d) y apuntaría al archivo de otro registro, que su dueño
    puede borrar. Negar todo por una referencia inválida deja al taller sin
    nada. El aviso dice «Volverá sin N archivos», con el motivo de cada uno.
  - **Una promesa falsa que salió:** el aviso y este documento decían que,
    si se recupera el archivo, basta restaurar de nuevo. No es así: un
    respaldo restaurado queda `restored`, y `restore_backup` exige
    `completed`.
- **Límites, y lo que sigue:**
  - Con los datos de hoy, la restauración se niega en todos los talleres.
    Es honesto, porque ya fallaba en todos, ahora sin perder nada y
    diciendo por qué.
  - Reconstruir la restauración para que cubra el esquema entero es trabajo
    técnico pendiente, no una decisión del dueño: respaldar y restaurar
    también las tablas dependientes, o restaurar sin borrar.
  - Reinsertar un medio de pago con tarjeta vuelve a sembrar sus terminales
    (`zz_seed_terminal_from_legacy_card`), y esa reconstrucción tiene que
    contarlo.
  - Las filas que muestra la negativa son las de la llave con más filas en
    cada tabla («al menos»).
  - Una llave diferible se cuenta como si bloqueara, lo que da una negativa
    conservadora.
  - Cuando la restauración vuelva a ser posible, hay que medir con volumen
    real cuánto dura el cerco y probar interbloqueos con dos sesiones. En
    pgTAP sólo se prueba que las 38 tablas están cercadas cuando cuenta.
- **Dónde está:**
  - `20260929030000_restore_backup_omits_missing_images.sql`: la función de
    antes queda como `restore_backup_legacy_rows_internal`, sin cambios, y
    `restore_backup_legacy_unsafe_internal` es el motor con las negativas, el
    bloqueo y la copia limpia (`backup_rows_without_missing_images`);
  - `lib/shared/models/backup.dart`: `BackupResult` (`error` cae en
    `message`), `OmittedAttachment`, `UncoveredDependent`, `RestorePreflight`
    y `RestoreReport`;
  - `BackupService.restorePreflight`;
  - `backup_restore_dialogs.dart` y `backup_management_page.dart`.
- **Pruebas (local):**
  - **pgTAP `restore_backup_missing_images`: 45 de 45.** Usa respaldos reales
    (`create_backup`) y la llamada real (`restore_backup`, con un
    administrador del taller). Cubre:
    - la negativa y la consulta previa con datos que no guarda;
    - el motor llamado directo, contando con las 38 tablas cercadas;
    - archivos presentes, dos faltantes (adjunto de RB-50 y foto principal
      de una bici, en `image_url` y en `image_urls`), uno de
      `vinabike-assets`, varios trabajos y bicis, y una bici sin fotos;
    - el respaldo sin cambios y sin copias de trabajo;
    - un segundo respaldo con informe `[]`;
    - uno roto que no deja nada a medias;
    - uno antiguo sin mensajes ni trabajadores, negado en la consulta, en la
      entrada y en el motor;
    - una bici de otro taller con un cliente de este;
    - un proveedor nuevo desde el respaldo;
    - otro taller, que recibe `42501`.
  - **Mutantes:** 9 de 9 mueren:
    - sin cerco de tablas: 1;
    - sin limpiar: 10 fallas;
    - entrada sin guardia: 2 (la negativa del motor cambia el código);
    - motor sin guardia: 3;
    - sin tablas faltantes: 4;
    - sin informe: 3;
    - sin otro taller: 1;
    - consulta previa sin proveedores: 2;
    - informar omisiones cuando falla: 1.

    Del primer juego, «limpiar el original en vez de una copia» es
    equivalente: el único llamador ya pasa una copia de trabajo.
  - **Read-back** de `20260929030000`: 5 de 5, incluidos el cerco y la
    igualdad del alcance con el texto de cada `delete`. Falla antes de aplicar, en local
    y en producción.
  - **Dart:**
    - `backup_restore_dialogs_test` 11 de 11: revisando, bloqueado por
      pérdida, por tablas faltantes y por proveedores, listo, error, el
      resultado, el modelo y el archivo contado una vez (también en «Ver
      detalles»);
    - `backup_restore_preflight_contract_test` 3 de 3: el único camino a
      `restore_backup` pasa por la consulta, lo omitido se muestra, y la
      recarga fallida no convierte el éxito en fallo.
  - **Vecinos:**
    - `auth_tenant_provisioning_hardening` falla 3 de 364 en funciones de
      proveedores, `tenant_business_date` y la tienda: ninguna es de este
      corte.
    - `supplier_relationship_foundation` se detiene en su línea 3903
      (`auto_update_purchase_list_on_invoice_status`, uuid vacío) antes de
      su restauración. Si llegara, la negaría esta guardia, como antes la
      negaba `payment_terminal_terms`.
  - En la verificación local previa al despliegue la app real no podía mostrar
    la consulta, porque producción aún no tenía la función. El SQL ya está
    desplegado; el cliente Flutter sigue sin publicarse.
- **Orden de despliegue:** después de `20260929020000`, que trae
  `managed_image_url_problem`.

**2f. Instrucción y tarea en la pestaña Tareas — SQL desplegado el
2026-09-29; cliente Flutter local.**

- Antes: cada línea nueva con un producto o servicio del catálogo creaba
  tareas desde su descripción. Lo hacían dos escritores:
  - el disparador `trg_auto_parse_item_description` (renglones con viñeta o
    `1.`);
  - el cliente publicado, con `generateAutoTasksFromDescription` (cada
    renglón, con su viñeta; salió del código local el 2026-09-28).

  La pestaña Tareas (`TasksTabView`, en el detalle del trabajo) las mostraba
  con casilla y las contaba en el avance.
- **Lo que dicen los datos (producción, 2026-09-29, sólo lectura):**
  - 370 tareas automáticas en 63 trabajos, 46 de ellos entregados, y
    **ninguna marcada hecha**. Ninguna tarea manual ni cobrable en toda la
    base: la pestaña no se usa como lista de trabajo.
  - 34 grupos repetidos en una misma línea («Cadena» junto a «-Cadena»).
  - Las 20 descripciones de servicios se publican tal cual en la tienda
    (`show_on_website`, sin descripción web aparte). Son el «qué incluye» que
    lee el cliente.
  - En esas descripciones la marca no dice qué es paso:
    - las viñetas marcan advertencias al cliente («-VIÑABIKE SE GUARDA EL
      DERECHO A DIAGNOSTICAR UN POSIBLE CAMBIO DE MAZA») o sub-ítems de un
      encabezado («…Regulación de:» → «- Cadena»);
    - los `1)` son títulos de sección;
    - los pasos reales van sin marca («Desarme ⏎ Limpieza ⏎ Engrasado»).

    Con la regla de hoy, sólo 4 servicios darían tareas, y en «Mantención
    Maza» serían justo las dos advertencias. Las descripciones de repuestos
    son de venta («+ Instalación en $45.000»).
- **Decisión (Codex y Claude, con la delegación del dueño):** la dirección
  propuesta, afinar la regla con viñetas, `1.` y `1)`, la refutan los datos:
  ninguna marca separa instrucción de tarea en este catálogo. En su lugar:
  - **La descripción del servicio es la instrucción de la línea.** Se
    muestra entera, como está escrita, en un bloque «Qué incluye · Del
    catálogo, como está hoy · lo que ve el cliente» sin casillas
    (`JobLineInstructions`). Van con las «Indicaciones de este trabajo» de la
    línea (`mechanic_job_items.notes`). Si pasa de cinco renglones se ven
    cuatro y «Ver todo». Los repuestos no la muestran.
  - **Una tarea accionable la crea una persona,** en la línea («Agregar
    tarea») o suelta («Tareas del trabajo»). Tiene casilla, cuenta en el
    avance y puede llevar cobro (`sync_adhoc_task_to_item`, sin cambios).
  - **En la base** (`20260929040000_job_tasks_are_explicit.sql`):
    - salen el disparador y el parser, con la versión de cinco argumentos
      que producción conserva y que escribía una columna que ya no existe;
    - `trg_mechanic_job_task_is_explicit` rechaza (`23514`, pista
      `job_task_from_description`) una tarea nueva con
      `parsed_from_description`, o marcar así una tarea de persona;
    - `trg_mechanic_job_task_same_tenant` rechaza (`42501`, pista
      `job_task_other_tenant`) una tarea cuyo trabajo, línea, línea de cobro
      o bici es de otro taller o de otro trabajo.
      - La política de inserción mira sólo el taller de la tarea. Una
        persona del taller B podía colgar una tarea suya del trabajo o de la
        línea de A (reproducido en local).
      - Codex temía que una tarea con cobro cambiara los totales de A. No
        pasaba: la guardia de líneas («Workshop item must belong to the
        parent job tenant») ya lo frenaba.
      - En producción no hay ninguna tarea cruzada.

    El cliente publicado las intenta al guardar una línea, atrapa el error y
    sigue: no queda ninguna tarea ruidosa.
  - **Las 370 heredadas se conservan con su marca.** Se pueden cerrar, pero
    la app no las lee: `getTasksForJob` filtra
    `parsed_from_description = false`, y de ahí salen la lista, el avance y
    el estado de cada línea. Repetían la descripción que ahora se ve entera.
  - **Reintentos y recibos:**
    - nada crea tareas al guardar, así que ni un reintento, ni la
      reanudación, ni la consulta del recibo pueden repetirlas;
    - `save_mechanic_job_lines_v1` (desplegado) sigue trayendo
      `tasks_created` en el recibo, porque los recibos guardados y el
      cliente publicado lo leen, y desde hoy es 0.
  - La pestaña quedó en palabras de taller (estaba en inglés: «Add
    Sub-Task», «Standalone Tasks», «Overall Progress»). Sus lecturas y
    escrituras filtran `tenant_id`, que `getTasksForJob`, `_fetchItems` y
    las ediciones por id no filtraban.
  - **En teléfono** la pestaña no existía: el compacto abría Trabajo,
    Ítems, Bici, Factura, Pago y PDF. Ahora la tarjeta del trabajo → «Más»
    → sección «Taller» → «Tareas e instrucciones» abre la misma vista
    (`_buildMobileTasksWorkspace`), con «Volver a trabajos».
  - Una tarea suelta se ve aunque el trabajo no tenga líneas; antes, el
    aviso de «sin líneas» la tapaba.
  - **Vista en la app real** (PG-00580, sin guardar), que encontró dos
    defectos anteriores que se corrigieron:
    - una línea sin tareas se pintaba verde de «terminada», porque 0 de 0
      contaba como todo hecho. Ahora queda neutra, y el contador no aparece
      sin tareas;
    - en oscuro, el fondo de cada línea era un `shade50` fijo: línea blanca
      y nombre ilegible. Ahora pasa por los roles del tema (éxito, atención,
      `surfaceContainerLow`).
- **Límites:**
  - La descripción que se muestra es la de hoy en el catálogo, y el rótulo
    lo dice («Del catálogo, como está hoy»). La línea no guarda una copia
    fechada: `mechanic_job_items.description` repite sus notas (sólo 8 de
    125 coinciden con el catálogo). Guardar esa copia exige una columna en
    la línea, que el comando de guardado admita el campo y cambiar
    `MechanicJobItem`: queda pendiente. Las tareas heredadas conservan el
    texto de entonces.
  - La tarea que un mecánico crea a mano no tiene llave de reintento: dos
    toques en «Agregar» del mismo diálogo son imposibles, porque el diálogo
    se cierra primero, pero un segundo diálogo crea otra.
  - `smart_tasks` (la bandeja: quién y cuándo) no cambia.
  - «Agregar artículo» de la pestaña crea la línea directo, fuera del
    comando de guardado, como antes en escritorio; ahora también desde el
    teléfono.
- **Pruebas (local):**
  - **pgTAP `job_tasks_are_explicit` 15 de 15**, con descripciones del
    catálogo real (advertencias con viñeta, `1)`, `1.`, prosa, fin de línea
    de Windows, promoción de repuesto). Cubre:
    - líneas de servicio y de repuesto sin tareas;
    - el rechazo que ve el cliente publicado;
    - una persona crea en la línea y suelta, como la app (RLS);
    - una tarea de persona no se vuelve heredada;
    - una heredada se cierra y conserva su marca;
    - otro taller no ve ni crea tareas, ni cuelga las suyas de un trabajo o
      una línea de este;
    - una tarea de un trabajo no se cuelga de la línea de otro.

    Mutantes: sin la guardia de descripción, 3 fallas; con el parser de
    vuelta, 3; sin la guardia de taller, 3.
  - **`save_mechanic_job_lines` 148 de 148**, ajustado: la línea nueva nace
    sin tareas, el recibo dice 0, y el reintento y la consulta no crean
    ninguna.
  - **`create_mechanic_job` 55 de 55.**
  - **`workshop_payment_tax_ownership`** falla 4 de 96 en el tratamiento
    tributario de pagos, anterior y ajeno. Su tarea «que debe sobrevivir»
    pasa.
  - **Read-back** de `040000`: 3 de 3; falla antes de aplicar, en local y en
    producción; reaplicar no cambia nada.
  - **Dart:**
    - `job_line_instructions_test` 4 de 4: renglones tal como están, sin
      casillas, «Ver todo», indicaciones, 390 px sin desborde, oscuro;
    - `job_tasks_are_explicit_contract_test` 6 de 6: ninguna tarea desde
      una descripción en `lib`; la lectura filtra taller y heredadas; cada
      línea monta su instrucción; el teléfono la abre desde «Más»; la tarea
      suelta se ve sin líneas; 0 de 0 no es «terminada». Mata los
      mutantes «sin filtro de heredadas» y «sin indicaciones»;
    - `job_line_save_test` y `bike_aggregate_persistence_architecture_test`
      en verde; los del compacto (`workshop_mobile_jobs_surface_test`,
      `workshop_mobile_multibike_workspace_test`,
      `workshop_table_operational_semantics_test`) 32 de 32, y
      `navigation_return_contract_test` en verde.
- **Orden de despliegue:** independiente de las demás. Desplegarla antes que
  el cliente nuevo es seguro: el cliente publicado atrapa el rechazo.

**3. Cambios de partes — el rotor, primer corte vertical, hecho en local el
2026-09-28 (sin desplegar).**

- Antes: sólo el Enrayado instalaba algo en la ficha. Un repuesto no la
  tocaba: un RT56 de 180 mm puesto atrás dejaba la ficha en 160. Y la línea de
  repuesto ni siquiera ofrecía la rueda (el selector era sólo de servicios).
- Producción (lectura del 2026-09-28, taller principal): 38 líneas de rotor;
  26 sin rueda, 3 delanteras, 1 trasera, 5 con cantidad 2 («ambas»); sólo 9
  de sus bicis tienen ficha, todas de disco (la Scott Scale 960, por ejemplo:
  203 adelante y 160 atrás confirmados, y recibió un RT56 de 180). De 17
  rotores del inventario, 16 tienen `rotor_diameter_mm_value` (160, 180, 203)
  y el lector de la app da lo mismo que el espejo en los 16; ninguna pastilla
  ni cáliper propone nada. Las 667 líneas de repuesto no tienen
  configuración.
- Ahora (`20260928100000_part_change_bike_facts.sql`,
  `part_bike_fact_change.dart`):
  - **Relación única** `bike_fact_spec_links`: `rotor_diameter_mm_value` +
    delantera → `frontRotorSizeMm`, + trasera → `rearRotorSizeMm`, con lo que
    la pieza pide de la bici (`brakeType` en `mechanical_disc` /
    `hydraulic_disc`). La leen el servidor y el formulario; la app no la
    escribe. El valor del producto se lee con el lector de la app
    (`spec_active_product_values_internal_v1`, sin campos retirados): el
    diámetro viejo `rotor_diameter_mm` (pares 180/160) no cuenta.
  - **En la línea:** un repuesto con concepto enlazado ofrece la rueda y dice
    el cambio: «Cambia la ficha al terminar: rotor trasero 160 → 180 mm»
    («al guardar» si el trabajo ya está terminado; con la precaución de
    adaptador y cáliper), «La ficha ya dice…», «Rotor 180 mm: elige la rueda
    para cambiar la ficha» o «No calza: en la ficha el freno es «Llanta
    (rim)»…». **Elegir la rueda confirma el cambio** y deja en la línea la
    marca de lo que el mecánico vio (`service_configuration_data.part_change`
    = `{key, value}`). La marca nace sólo de esa acción, nunca de un guardado:
    una línea con rueda y sin marca (las 4 antiguas, o un repuesto
    reemplazado) dice «Rotor delantero 160 mm: toca para que cambie la ficha»
    y no cambia nada hasta que el mecánico toque el chip o vuelva a elegir la
    rueda. Cambiar el repuesto borra la marca; una marca que ya no calza con
    la ficha técnica del producto se suelta al guardar; una línea protegida la
    conserva tal cual. (Corrección del 2026-09-28, antes de cerrar: la
    primera versión recalculaba la marca en cada guardado, y volver a guardar
    un trabajo entregado con un rotor con rueda habría reescrito la ficha de
    su bici con un dato de hace meses.)
  - **Sólo al terminar o entregar**, por la puerta de siempre:
    `apply_job_installed_bike_facts_internal` → `patch_bike_technical_facts_v1`
    (`job_completion`, llave `job_completion:<línea>:<n>:rearRotorSizeMm=180`,
    recibo, historia de la bici, reintento con la misma llave y aviso de lo que
    una línea ya no respalda). La línea sin marca no cambia nada: las 4 líneas
    antiguas con rueda no reescriben fichas al volver a guardar trabajos
    viejos. Una sola regla (`job_line_part_change_internal`) decide si la marca
    vale —la clave es la de la rueda de la línea y el valor es el del producto
    hoy— y la usan el servidor que aplica y el parche que valida.
  - **Compatibilidad con la bici real:** si la ficha confirma un freno que no
    es de disco, el rotor no se escribe; vuelve como problema `incompatible` y
    queda el aviso en la historia de la bici. Un freno sin confirmar no lo
    refuta. Una marca que ya no calza con el repuesto o la rueda
    (`stale_change`) tampoco se escribe. En un trabajo terminado, agregar o
    corregir una línea así no se guarda (disparador de `070000`, que ahora
    cuenta también el cambio de repuesto).
- Revisión de Codex (2026-09-28), 8 hallazgos, todos confirmados por código
  y corregidos en la misma migración:
  - La condición de la línea en el parche era `if not (…)`: una línea
    delantera sin `hole_count` dejaba pasar 28H por un nulo. **Venía de
    `20260928020000`**, no del rotor; ahora es `(…) is not true`.
  - El parche directo no miraba la compatibilidad, y el aplicador leía el
    tipo de freno antes de tomar la ficha: una sola regla
    (`bike_fact_part_misfit_internal`) evaluada con la bici y la ficha ya
    tomadas, en el aplicador y en el parche.
  - La bici de una línea de General: una sola regla (`job_line_bike_internal`)
    para los dos; antes el parche aceptaba la bici de la cabecera aunque la
    única fila de bicis fuera otra.
  - Con otra llave, el parche ya no vuelve a imponer lo que la línea escribió
    en esa bici: una corrección posterior de la ficha se respeta también ante
    una llamada directa.
  - Una línea con perforaciones y repuesto a la vez (`mixed_change`) no
    escribe ninguno; en un trabajo terminado no se guarda.
  - Una línea que instala algo no se mueve a otro trabajo (disparador con
    `job_id`; nada en la app lo hace).
  - El rango de taller vive en la relación (`min_value`/`max_value`, 100–260):
    la app no propone ni marca una medida imposible (99, 261, 1800).
  La segunda pasada de Codex dio los ocho por cerrados (incluido el
  Enrayado de un cliente ya publicado, que sigue entrando) y encontró dos
  cosas más, corregidas: la línea antigua sin marca en una bici con freno de
  llanta invitaba a «tocar para que cambie la ficha» antes de decir que no
  calza (ahora lo que no calza va primero), y la prueba del orden
  lock → compatibilidad podía pasar sin demostrarlo (ahora exige la llamada
  dentro de la sentencia que toma la ficha, después de la bici; dos mutantes
  del orden la hacen fallar).
- Evidencia: `part_change_bike_facts.sql` 57: reemplazo 160 → 180 sólo al
  terminar, sin tocar el 203 confirmado ni la línea sin marca; replay de la
  transición, entregar y sincronizar con un solo recibo; el parche rechaza un
  rotor sin marca, con otro valor o en la otra rueda, 28H de una línea sin
  perforaciones, un rotor en la Trek, la Scott de la cabecera y reimponer 180
  tras una corrección a 160; línea borrada antes de terminar no cambia nada,
  borrada después deja el aviso sin deshacer la ficha; Trek 820 con V-brake:
  problema, sin recibo, un aviso, y la línea nueva no se guarda en el trabajo
  terminado; marca vencida no se escribe y, corregida, se escribe con la
  línea; cambiar rueda, repuesto o trabajo sin volver a marcar no se guarda;
  línea mixta. Trece mutantes (uno por regla y dos del orden de locks) hacen
  fallar pruebas distintas;
  el de `if not (…)` en vez de `is not true` hace fallar las dos del nulo y
  la del rotor sin marca. Las suites de lo instalado, del parche, del guardado
  de líneas, de la bandeja y las demás que nombran esas funciones no cambian;
  las fallas de `mechanic_job_service_warranty_ledger` (114–116),
  `messaging_access_hardening` (19), `smart_task_work_tray_kernel` (152–153),
  `workshop_payment_tax_ownership` (55, 63–65) y `supply_need_kernel` (8) son
  idénticas con esta migración revertida. `part_bike_fact_change_test.dart`
  16 y `test/unit` completo más las pruebas del formulario (6.100) en verde.
  La base local no trae el motor de fichas: el pgTAP reemplaza el lector
  dentro de su transacción con los valores de producción; el lector real se
  comprobó en producción en solo lectura (16 de 16 rotores iguales al
  espejo) y lo vuelve a comprobar el read-back, también con otro taller. En la
  app de debug (contra producción, sin la tabla) el trabajo PG-00582 abre su
  RT56 de 160 como antes, sin chip ni errores; el chip no se ha visto en la
  app real: aparece recién con la migración desplegada.
- Queda, decisión del dueño: si un conflicto real impide terminar sigue
  abierta; hoy un rotor que no calza vuelve como problema y el trabajo
  termina igual.
- Queda, técnico, en este orden:
  - «Ambas ruedas» en una línea (5 de 38 líneas de rotor tienen cantidad 2):
    hoy una línea instala una rueda; hay que partirla en dos o llevar dos
    marcas.
  - ~~La montura del rotor (6 pernos / Centerlock) frente a la maza: la ficha
    de la bici no la tiene~~ — resuelto en el punto 6: `frontRotorMount` /
    `rearRotorMount` los pone la maza y el rotor se revisa contra ellos.
  - ~~Una ficha técnica con datos pendientes de revisión propone igual su
    medida~~ — resuelto en el punto 4: lo que no está verificado entra
    **declarado** (valor sin confirmar). Los 16 rotores son lecturas del
    nombre; con el punto 3 solo, se habrían escrito como confirmados.
  - La línea borrada después de terminar se nombra «una línea que ya no está»
    (igual que en el Enrayado): el recibo no guarda el nombre.
  - Siguientes conceptos, con la misma relación y otra fila:
    ~~neumático (medida por rueda)~~ (punto 4) → ~~piñón/cassette (velocidades y
    driver)~~ (punto 5) → ~~maza (perforaciones, eje)~~ (punto 6: driver y
    anclaje; las perforaciones sólo se revisan y el eje es del cuadro) →
    llanta, que exige comprobar la maza instalada antes de proyectar. La regla
    de la marca acepta medidas enteras y códigos, y una línea puede marcar
    varios datos.
- Orden de despliegue: `20260928100000` después de `060000` y `070000`, con
  las otras siete y antes que el cliente. Sin ella el cliente no muestra
  cambios ni guarda marcas (la tabla no existe) y nada falla.

**4. Cambios de partes — el neumático, hecho en local el 2026-09-28 (sin
desplegar).**

- Lo que dicen las fichas y los productos reales (producción, solo lectura,
  2026-09-28):
  - 110 de 122 neumáticos tienen `bead_seat_diameter_mm` (305, 406, 507,
    559, 584, 622); 9 de 44 llantas también lo tienen; ninguna cámara.
    **Ninguno está verificado**: 110 son texto de proveedor, 4 importación, 4
    investigación y 1 lectura del nombre. De los 4.604 hechos de productos,
    0 están confirmados (`spec_facts.confirmed`). Los 16 rotores del punto 3
    son lecturas del nombre.
  - El ancho del catálogo (`tire_width_mm`) es la pulgada nominal convertida
    (2,25″ → 57,1), no el ETRTO: no se proyecta.
  - `bikes.wheel_size` en 473 bicis: 195 son 29″/700c escritos de seis
    maneras (un solo BSD, 622), 44 son 27,5 (584), 93 son 26 (cinco BSD
    posibles), 13 son 24, 10 son 20, 5 son 16, 1 es 12; 113 vacías y 3 que no
    se leen sin adivinar (`27.5" - 26"`, `28`, `14''`).
  - 26 líneas de neumático en trabajos; ninguna con rueda y 7 con cantidad 2.
- Premisas que no se sostenían, y el corte que quedó:
  - **La ficha de la bici no tenía la medida de cada rueda**: sólo el aro
    escrito, que para 26″ puede ser 559, 571, 584, 590 o 597 (el 650B se
    vendió como «26 × 1 1/2»). El hecho nuevo es el BSD de cada llanta
    (`frontWheelBsdMm` / `rearWheelBsdMm`, ISO 5775, de 150 a 700 mm).
  - **Un neumático no cambia la rueda, calza con ella.** Un rotor de otro
    diámetro es un cambio; un neumático de otro BSD es otra rueda. La relación
    lleva ahora la regla (`on_mismatch`: `change` para el rotor, `conflict`
    para el BSD) y la familia (`template_key = 'tire'`: una llanta también
    dice `bead_seat_diameter_mm` y no usa la fila del neumático). Una fila por
    concepto, rueda y familia (índice único con la familia).
  - **Una ficha técnica pendiente de revisión no es certeza**: lo que no está
    verificado entra **declarado** (`op = 'declare'`: el valor, con su fuente,
    sin confirmar); sólo un dato verificado del producto se escribe
    confirmado. Declarar lo mismo que la ficha ya dice no cambia nada: no le
    quita la confirmación a lo que midió el mecánico. Vale también para el
    rotor.
- Ahora (`20260928110000_part_change_tire_bsd.sql`, `part_bike_fact_change.dart`,
  `wheel_canonical_data.dart`):
  - **Calce** (`bike_fact_part_conflict_internal`, la misma regla en el
    aplicador y en el parche, con la bici y la ficha ya tomadas, y decidida
    por la fila que usó la línea —`job_line_part_change_internal` devuelve
    su `link_id` y su `on_mismatch`—, no por la clave): el BSD del neumático
    tiene que ser el que dice la ficha de esa rueda —venga de donde venga,
    confirmado o no—, salvo que lo haya escrito esta misma línea y siga
    siendo suyo: el último recibo de esa bici que tocó la clave es de esta
    línea, con `set`/`declare` y ese valor (`bike_fact_line_wrote_internal`;
    si dos recibos tienen el mismo instante, gana el de otra línea: ante la
    duda no es suyo), y la fuente sigue siendo `job_completion` (si el
    mecánico lo volvió a elegir en la ficha, aunque sea el mismo número, ya
    es su medida). Si la ficha no lo dice, el aro
    escrito, pero **sólo si es un solo diámetro**: 29″/700c = 622 y
    27,5″/650b = 584 (`iso_bsd_candidates_for_wheel_size`, la misma tabla y
    la misma gramática que `kIsoBsdCandidatesByWheelLabel` y
    `canonicalBikeWheelSizeLabel`). 26″ son al menos seis diámetros (559,
    571, 584, 590, 597, 599) y 24″, 20″, 16″ y 14″ tampoco tienen un
    conjunto completo (Sheldon Brown, «Tire Sizing»): no refutan. Lo que no
    se lee (`28`, `2 9`, dos aros) tampoco. Lo que no calza vuelve como `incompatible`
    (`requires_key` = la clave de la rueda o `bikes.wheel_size`), queda el
    aviso en la historia de la bici y, en un trabajo terminado, la línea no se
    guarda.
  - **En la línea:** «La ficha lo anota al terminar: rueda trasera 622
    (29″/700c)», «La ficha ya dice…», «Neumático 622 (29″/700c): elige la
    rueda para anotarlo en la ficha», «No calza con el aro 29" de la bici…»,
    «No calza: en la ficha la rueda delantera es 584 (27,5″/650b)» o, si la
    misma línea se corrige, «Corrige la ficha al guardar: rueda delantera 584
    → 622 (29″/700c)». Esa corrección sólo se promete si el servidor dice
    que el valor lo escribió esta línea (`job_part_change_writers_v1`, sólo
    lectura, del taller del trabajo; antes de desplegar no existe y ninguna
    línea se toma como autora). El chip ya no dice que «confirma» nada: lo
    declarado no confirma.
  - **En la ficha de la bici:** «Llanta (BSD)» en cada rueda. Se ofrecen las
    nueve del taller —622 (29″/700c), 584 (27,5″/650b), 559 (26″), 507,
    406, 355, 305, 254 y 203— y las otras 37 de la tabla ISO de Sheldon Brown
    entre 150 y 700 mm (686 (32″), 642 (28″ 700A)… hasta 152 (10″)) con
    «Otra medida…» en el formulario o buscando en «Editar ficha».
    **Corrección 2026-11-25:** hasta ese día se ofrecían las 46 de entrada y
    el taller las vio como «todas las medidas habidas y por haber»; la tabla
    entera sigue siendo la que nombra y refuta. Es la corrección manual:
    elegirlo lo deja confirmado por el mecánico. El resumen dice «Llantas (BSD): 622
    (29″/700c)» o una línea por rueda.
  - La app lee la relación con todas sus columnas: con sólo `100000`
    desplegada, una fila sin familia vale para todas y sin regla es un cambio.
- Revisión de Codex (2026-09-28), cinco hallazgos, los cinco reproducidos y
  corregidos en la misma migración:
  - **P1:** «lo escribió esta misma línea» miraba el último recibo *de la
    línea*, y declarar lo mismo que ya decía la ficha deja recibo sin
    aplicar nada: una segunda línea con el mismo 584 podía después cambiar a
    622 y pisar el 584 de otra. Ahora es el último recibo de la bici que
    tocó la clave.
  - **P2:** las listas de 16″, 20″ y 24″ eran incompletas (Schwalbe: 340,
    428, 541) y refutaban medidas reales; al comprobarlo con Sheldon Brown,
    la de 26″ tampoco tenía el 599. Sólo refutan los dos rótulos de un solo
    diámetro, que es lo que el dueño había pedido.
  - **P2:** la regla de calce se decidía por clave; con una fila de llanta
    (`change`, misma clave) el neumático y la llanta se habrían confundido.
    Lo encontramos los dos por separado.
  - **P2:** la app tomaba como propia de la línea cualquier marca guardada:
    con dos neumáticos de la misma medida en la misma rueda (un recambio),
    prometía «Corrige la ficha» y el servidor lo rechazaba. Ahora lo pregunta
    al servidor.
  - **P3:** SQL y Dart leían distinto una tabulación y juntaban «2 9» en
    «29»: una gramática explícita, la misma en los dos.
  Segunda pasada de Codex: cerró la familia por fila y la gramática, y dejó
  tres abiertos, corregidos: el orden de recibos sin desempate (ahora gana
  el de otra línea), el selector sin 642 (700A) —la tabla completa de la
  fuente tenía 46 medidas, no 33— y el chip que todavía deducía la autoría
  de la marca.
- Evidencia: `part_change_tire_bsd.sql` 41, con nombres y rótulos reales:
  el Ardent atrás en la Oxford 29″ entra declarado con su llave; un 584 en la
  29″ no se escribe, deja un aviso y replay/entregar/sincronizar no agregan
  recibo ni aviso; el parche choca con lo esperado viejo (PT409) y no acepta
  confirmar lo declarado; en la 26'' el 559 entra y el 622 no; la línea
  borrada después de terminar deja el valor y el aviso; en la Trek «27.5" -
  26"» entran 584 adelante y 559 atrás; la línea cambiada con su marca
  corrige lo suyo con la llave 2; otro neumático sin marca no se guarda; la
  llanta con marca de BSD no vale; la corrección del mecánico (584
  confirmado) no la pisa ni la reclama el trabajo siguiente, ni una llamada
  directa con la llave siguiente, y un 622 posterior no calza; el mecánico
  que vuelve a confirmar el 559 que escribió la línea bloquea la corrección
  de esa línea; un 584 igual a la medida del mecánico no la desconfirma; en
  la Bianchi 26'' la segunda línea con el mismo 584 deja un recibo vacío y
  no puede cambiar a 622; con una fila de llanta junto a la del neumático, la
  llanta 29" cambia la rueda a 622 y un neumático de 584 ya no calza; el
  formulario lee que la Trek corregida y la primera Voltage escribieron su
  BSD, y ni la trasera que el mecánico volvió a medir ni la segunda Voltage;
  otro taller no lo lee; con dos recibos en el mismo instante el valor no es
  de ninguna línea, y uno posterior decide. (En la
  26'' la primera versión rechazaba un 622; ahora lo anota, porque 26″ no
  refuta.) Diecisiete mutantes, todos muertos por pruebas distintas: fuente,
  autocorrección, aro, BSD de la ficha, familia, gramática suelta («29er»),
  aplicador sin aro, siempre confirmar, nunca confirmar (lo mata la suite
  del rotor), parche sin regla, declarado que desconfirma, parche que acepta
  confirmar lo declarado, 26″ que vuelve a refutar, dueño por el último
  recibo de la línea (P1), regla por clave (P2), sin desempate y lectura
  del formulario sin fuente. Rotor 61, parche 61,
  instalado 34 y 30, guardado de líneas 148, bandeja 30, guardado de la bici
  56 y transición 22, todas en verde. Dart: `part_bike_fact_change_test`
  29, `wheel_canonical_data_test` 6 (con los mismos 30 rótulos del pgTAP, y
  una que lee las dos funciones de la migración y las compara con las tablas
  de Dart: un nombre cambiado en un solo lado la hace fallar), y las
  suites del parche, los mensajes, la matriz, el guardado de líneas y el
  formulario en verde; las 3 fallas de `bike_form_dialog_layout_test`
  («Guardar rápido», desborde de acciones en teléfono, hoja del nombre de
  referencia) son idénticas sin este cambio.
- En la app real (debug contra producción): el editor de la Oxford Raptor
  (26″) muestra «Llanta (BSD)» en la rueda delantera, en escritorio y
  teléfono, claro y oscuro; la lista, con los 46 BSD (622, 584 y 559
  primero), comprobada después en escritorio; no se guardó nada. La primera etiqueta («Diámetro de llanta delantera
  (BSD)») se cortaba en la grilla de dos columnas y se acortó. El chip de la línea no se puede ver
  hasta desplegar: la tabla de la relación no existe en producción.
- Límites, en este orden:
  - «Ambas ruedas» (7 de 26 líneas de neumático tienen cantidad 2): una línea
    instala una rueda.
  - El ancho no se proyecta: el catálogo tiene la pulgada nominal, no el
    ETRTO. Con el ancho real habría que mirar el ancho interno de la llanta.
  - La llanta (cambia el BSD de la rueda) es otra fila con `change` y exige
    comprobar la maza y los rayos instalados antes de proyectar.
  - La matriz de compatibilidad tiene su propia tabla de aros (26″ sin 584
    ni 599; 24″ y 20″ incompletos): sugiere lo probable; ésta sólo refuta lo
    imposible. Unificarlas es decidir qué pesa cada diámetro en la matriz.
  - Un 26″, 24″ o 20″ escrito no refuta ningún neumático: el primero que se
    instala anota el BSD de su rueda, y desde ahí refuta la ficha. Un 622 en
    una bici 26'' sin BSD en la ficha se anota.
  - La app no sabe si el dato del producto está verificado
    (`get_product_spec_contexts_v1` no lo entrega): el chip dice la regla
    («entra sin confirmar salvo que esa ficha esté verificada»), no el caso.
  - Los recibos se ordenan por `completed_at` (`clock_timestamp()`): los de
    una bici se escriben con la bici tomada, en orden; un reloj del servidor
    que retrocede podría desordenarlos. El empate se resuelve contra la
    línea.
- Orden de despliegue: `20260928110000` después de `20260928100000` (usa su
  tabla, su aplicador y el parche que aquella dejó); después, el cliente. Su
  read-back falla hoy en producción (la tabla no existe).

**5. Cambios de partes — el cassette y el piñón de rosca, hecho en local el
2026-09-28 (sin desplegar).**

- Lo que dicen las fichas y los productos reales (producción, sólo lectura,
  2026-09-28):
  - 32 cassettes (plantilla `cassette`) y 29 piñones de rosca (`freewheel`).
    El nombre no los separa: «Piñón Shimano Cs-Hg200-7…» es un cassette; la
    familia del producto sí.
  - Los cassettes dicen sus estrías (`cassette_spline_standard`) en 19 de 32
    (HG M 13, HG S 4, Micro Spline 1, HG L2 1) y sus piñones
    (`sprocket_count`) en los 32. De los piñones de rosca, 21 dicen cuántas
    coronas (7, 6 u 8); los 8 sin cuenta son de una corona, y uno es fijo
    («PIÑON 15T FIJO MOD. PMA7-15T»).
  - 51 fichas de bici dicen el driver (`freehubType`: 25 rueda libre
    roscada, 20 Shimano HG, 3 Micro Spline, 1 SRAM XD, 2 desconocido) y la
    transmisión (`drivetrainConfig`: 3x7 22, 3x6 5, 3x8 4, singlespeed 4,
    1x12 3…), todas con la gramática del parche. `drivetrainSpeeds` es el
    **total**: 3x7 → 21, 2x8 → 16, 3x9 → 27.
  - Mazas: dicen su núcleo (`hub_drive_receiver_kind`) 9 de 52 y su
    posición 47 (Trasera 24, Delantera 15, Juego 8). Mandos: posición 33 de
    36 (Derecho (trasero) 16, Izquierdo (delantero) 10, Par 7), posiciones
    indexadas 14.
  - 44 líneas reales (18 cassettes, 26 piñones de rosca): la velocidad nunca
    cambió (7 en 3x7, 8 en 1x8, 9 en 1x9); dos choques de driver, ambos sin
    rueda en la línea (ninguna línea histórica cambia la ficha): PG-00457
    (cancelado), un FW-71 en la Bianchi Stone Mountain 29sx con ficha Shimano
    HG; y PG-00459 (entregado), un CS-HG200-7 en una Oxford Orion 4 con
    ficha de rueda libre, en un trabajo que también cambió la maza.
- Premisas que no se sostenían, y el corte que quedó:
  - **Las «velocidades» del cassette no son las de la ficha.**
    `drivetrainSpeeds` es platos × piñones; el cassette no la escribe. Sus
    piñones se comparan con los de `drivetrainConfig` (la misma lectura que
    la matriz, `drivetrain_rear_cog_count` / `drivetrainRearCogCount`), y esa
    fila sólo revisa (`on_mismatch = 'check'`): nunca se marca ni se escribe.
  - **El driver es de la maza.** El cassette y el piñón de rosca calzan con
    él (`conflict`), como el neumático con su rueda; si la ficha no lo sabe
    (o dice «desconocido»), lo instalado lo dice, declarado.
  - **HG no es un cuerpo.** Estrías S y M → `shimano_hg`; L →
    `shimano_hg_road_11`; L2 y XD SLIM no tienen código en la ficha de la
    bici y no se anotan (tampoco un cassette sin estrías). Un cassette HG en
    un núcleo HG Road 11, o uno XD en XDR, **calza** con separador de 1,85 mm
    (uno de 7 piñones lleva además el de 4,5 mm; K09 y K32 de
    `bicycle-compatibility-knowledge.md`) (`fits`) y la ficha no cambia.
  - **La familia `freewheel` no asegura una rueda libre**: sólo un piñón de
    rosca de dos o más coronas lo es por construcción
    (`product_condition = {sprocket_count ≥ 2}`). Uno de una corona puede
    ser fijo: no se anota.
  - **Defecto previo:** el parche aceptaba `drivetrainSpeeds` de 1 a 14, pero
    el asistente y la ficha guardan el total: un servicio de transmisión en
    una bici de tres platos se rechazaba entero. Ahora 1–42 (3 × 14).
- Ahora (`20260928120000_part_change_rear_cogs.sql`,
  `part_bike_fact_change.dart`, `drivetrain_canonical_data.dart`,
  `wheel_service_facts.dart`, el chip en `mechanic_job_form_page.dart`):
  - **La relación** gana `value_map` (del valor del producto al código de la
    ficha), `constant_value` (lo que dice la familia, con
    `spec_key = '_family'`), `fits` y `product_condition`, y la regla
    `check`. Cuatro filas: estrías del cassette → driver trasero; familia del
    piñón de rosca → rueda libre roscada; piñones del cassette y del piñón →
    transmisión (sólo revisa). Una fila con código no tiene rango de taller.
  - **La regla** (`job_line_part_change_internal`) lee códigos y medidas con
    `bike_fact_link_value_internal`, exige la condición del producto, no
    marca las filas `check`, y devuelve la familia. Lo que dice la familia
    nunca es un dato verificado.
  - **Calce** (`bike_fact_part_conflict_internal`, en el aplicador y el
    parche, con la bici tomada): si la ficha dice otro driver —salvo lo que
    escribió esta misma línea y sigue siendo suyo, con fuente
    `job_completion` (sin fuente no es suyo)—: calza con separador → `fits`,
    la ficha no cambia; si el mismo trabajo instala una maza no delantera en
    esa bici → `pending` (`hub_change`); si no → `incompatible`. Después, los
    piñones del producto contra los de la transmisión: distintos, con un
    mando no delantero en el trabajo → `pending` (`shifter_change`); si no →
    `incompatible` (`requires_key = drivetrainConfig`). Lo que no se lee no
    refuta, ni una cuenta fuera de 1–14 (un error de la ficha técnica); el
    piñón de rosca sólo anota con 2 a 14 coronas. `fits` no corta la
    revisión de piñones. `job_installs_rear_family_internal` decide «el
    trabajo cambia la maza / el mando»: otra línea del mismo trabajo y bici,
    de la familia `hub`/`shifter`, no en la rueda delantera y **trasera con
    evidencia**: la rueda trasera en la línea o la posición del producto
    (Trasera, Juego; Derecho (trasero), Par). Una maza o un mando sin rueda
    ni posición (5 de 52 mazas, 3 de 36 mandos) no se supone trasero.
  - **Pendiente** no escribe ni rechaza: la línea se guarda aun en un
    trabajo terminado, la respuesta lo dice (`reason = 'pending'`) y la
    historia de la bici guarda `installed_fact_needs_decision` («Pendiente:
    la ficha espera una decisión»). Una llamada directa al parche con lo
    pendiente se rechaza («waits for a decision»); `fits` se salta después de
    comparar lo esperado (el PT409 sigue valiendo).
  - **Autoría con códigos y sin instalación posterior:**
    `bike_fact_line_wrote_internal(…, jsonb)` (reemplaza la de medidas) y
    `job_part_change_writers_v1` devuelven también códigos. Y una línea deja
    de ser la autora si otra línea instaló después en esa clave de esa bici,
    aunque su recibo no cambiara nada (declaró lo mismo, o calzaba): el
    primer trabajo no puede corregir el driver bajo un cassette que otro
    instaló después. Vale también para el neumático: en la Bianchi 26'' la
    primera Voltage ya no es autora del 584 que la segunda instaló después.
  - **El total de velocidades es platos × piñones.** El parche rechaza
    escribir `drivetrainSpeeds` o `drivetrainConfig` si la ficha queda con
    un total distinto (`drivetrain_total_speeds`); en producción ninguna
    ficha es incoherente (3x7 → 21 en las 22; 3 tienen total sin
    transmisión) y el asistente deriva los dos de los mismos conteos.
  - **En la línea:** «La ficha lo anota al terminar: driver trasero Shimano
    HG», «La ficha ya dice…», «Calza con la ficha: driver trasero Shimano HG
    Road 11», «No calza: en la ficha el driver trasero es «Shimano HG»», «No
    calza: la transmisión de la ficha es 3x8 (8 piñones atrás)»,
    «Pendiente: el trabajo cambia la maza trasera; elige su driver en la
    ficha», «Pendiente: el trabajo cambia el mando trasero; revisa la
    transmisión 3x8 en la ficha», «Corrige la ficha al terminar: driver
    trasero Micro Spline → Shimano HG». **Corrección del dueño,
    2026-10-01** («acaso existe un piñón delantero?»; «sin lado tampoco
    tiene sentido»): un repuesto ofrece lado sólo si puede ir en más de una
    rueda según lo que su producto le escribe a la ficha
    (`partWheelPositions`: cassette y rueda libre sólo atrás; rotor, llanta,
    neumático y maza según su producto). Uno de una sola rueda queda en ella
    al llegar su ficha técnica, sin chip ni pregunta; uno de dos ruedas
    ofrece Delantero/Trasero y, sin rueda, «Elegir rueda»; nunca «sin
    lado». **Desde el 2026-11-14 el servidor aplica la misma regla:** si la
    línea quedó guardada sin rueda, `job_line_part_change_internal` verifica
    la marca en la única rueda del repuesto (`part_line_single_wheel_internal`,
    la misma cuenta que `partWheelPositions`). Un repuesto de toda la bici
    sigue con sus filas `none`, y uno de dos ruedas sigue pidiendo la rueda
    (`20261115063000`). Antes, un trabajo de dos bicis no se pudo entregar
    porque su cassette tenía la marca del driver y la línea sin rueda. El
    cierre lo rechazaba como `stale_change` con «vuelve a elegir la rueda»,
    pero en un cassette no hay rueda que elegir. La línea había quedado así
    porque volver a elegir el mismo repuesto le borraba la rueda y le dejaba
    la marca; ahora la conserva (`lineLocationAfterProductChoice`). En un servicio de dos lados (freno, ruedas) «sin lado» se lee
    «Ambos», que es como el asistente de ruedas guarda «ambas». Antes: «Sin
    rueda: toca para elegir la rueda trasera» y un menú con «Sin fijar
    lado» también en el piñón. Un cassette de 7
    piñones sobre `shimano_hg` agrega que lleva un separador de 4,5 mm (el
    código es la familia del núcleo, no su largo). El chip de una línea de
    General usa la única bici del trabajo, como el servidor (desde el
    2026-10-01, ninguna: ver «General y la factura»). Los mensajes
    del servidor (`installedBikeFactProblemMessages`) dicen lo mismo que el
    SQL.
- **Decisiones del dueño, abiertas** (el corte no las supone):
  - **D1 — ¿Cuándo cambia la transmisión de la ficha?** El dueño pidió que
    la ficha cambie «si cambio de transmisión de 7 a 8» (2026-09-27, abajo).
    Un cassette solo no la cambia: sin el mando de esa velocidad no funciona.
    Propuesta: cuando el mismo trabajo instala en la misma bici un cassette o
    piñón de rosca de N piñones **y** un mando trasero de N posiciones
    indexadas, la ficha pasa a F×N, declarada, con el total F·N (los platos
    no cambian). Hoy queda pendiente y el mecánico la corrige en la ficha.
    Con 14 de 36 mandos con posiciones, la regla sólo alcanzaría a esos, y no
    resuelve la compatibilidad de indexación, cambio y rango (K10): esa
    sigue siendo de la matriz, aparte de lo que se instaló.
  - **D2 — ¿La maza nueva escribe el driver?** Es el concepto de la maza
    (núcleo en 9 de 52 mazas, `hub_drive_receiver_kind`): hasta entonces el
    cassette con una maza nueva queda pendiente.
  - **D3 — Rosca fija.** Un piñón de rosca enrosca en una maza de rosca fija
    (`fixed_threaded`), sin la contratuerca: hoy es incompatible. Ninguna
    ficha de producción tiene ese driver.
  - **Revisión de un caso, no del esquema — PG-00457** (Bianchi Stone
    Mountain 29sx, cancelado): la ficha dice Shimano HG y la línea un FW-71.
    Si ese trabajo se reabre y termina, la línea quedará incompatible: hay
    que mirar la maza y corregir la ficha o la línea.
- Revisión de Codex (2026-09-28, sólo lectura), siete hallazgos:
  - **P1 — «el reintento oculta una incompatibilidad nueva».** Reproducido
    por lectura: la segunda línea con el mismo HG deja recibo vacío, la
    primera corrige a Micro Spline y guardar el trabajo de la segunda no
    dice nada. Codex propuso volver a evaluar en cada sincronización toda
    línea ya aplicada. **No se hizo así**: marcaría incompatible cualquier
    trabajo viejo cada vez que la bici cambia legítimamente (una rueda nueva
    después de un neumático, D2), y contradice lo probado en el neumático
    (la corrección del mecánico no se reclama). La causa está antes: la
    primera línea no debía poder corregir bajo una instalación posterior.
    Ahora no puede (autoría, arriba).
  - **P2 — maza o mando sin posición tomados como traseros**: corregido
    (evidencia positiva).
  - **P2 — `shimano_hg` no dice el largo del cuerpo**: el chip lo dice
    (separador de 4,5 mm para 7 piñones) y queda como límite.
  - **P2 — el chip de una línea de General no veía la bici del servidor**:
    corregido (la única bici del trabajo; también para rotor y neumático;
    desde el 2026-10-01, ninguna).
  - **P2 — total incoherente con la transmisión y cuentas fuera de rango**:
    corregido (coherencia en el parche, rango en la revisión, techo en la
    condición). Mi prueba había escrito 24 en una 2x8.
  - **P3 — el chip afirmaba «sigue sin confirmar»** sin saber si la ficha
    técnica está verificada: ahora dice la regla.
  - **P3 — faltaba cruzar `fits` con otros piñones**: la Roubaix (HG Road
    11, 2x8) con un HG200 9v es incompatible por la transmisión, también por
    el parche directo.
  Segunda pasada: aceptó la corrección de P1 y la paridad del resto, y
  encontró dos más, corregidos: un total escrito `24.0` eludía la
  coherencia (se comparaba el texto; ahora el valor, también en el
  read-back), y el asistente no reparaba un total incoherente cuando la
  transmisión ya coincidía (ahora también mira el total). Queda la hipótesis
  heredada del reloj que retrocede entre dos recibos (límite del neumático).
- Evidencia: `part_change_rear_cogs.sql` 52, con nombres reales: la regla
  marca el CS-HG200-7 (estrías) y el FW71 (familia), y no marca el 105 L2,
  el SRAM NX sin estrías, el piñón fijo, los libres de una corona o sin
  cuenta, otra estría, la transmisión ni la rueda delantera; las estrías
  verificadas se confirman y la familia nunca; la Giant 2x8 sin driver toma
  Shimano HG declarado, con replay/entregar/guardar sin recibo nuevo; PT409
  con lo esperado viejo y el parche no confirma lo declarado; la Marlin 5 HG
  no pierde su confirmación; el HG200 9v calza en el núcleo HG Road 11 de la
  Addy y la ficha no cambia; FW-61 en HG y Micro Spline en HG incompatibles,
  con aviso, rechazados por el parche directo y por la puerta del trabajo
  terminado; FW71 7v en la 1x6 y HG200 9v en la 3x8 (sólo mando delantero)
  incompatibles por la transmisión; una maza en juego montada adelante no
  deja pendiente; la Ozark con driver sin fuente no se corrige sola; con
  maza trasera o mando trasero nuevos, pendiente sin recibos, con su aviso,
  rechazado por el parche directo, y la línea pendiente se guarda; decidido
  en la ficha, guardar el trabajo no escribe y no queda pendiente; la Radost
  sin ficha toma rueda libre y «desconocido» en la Kona se llena; dos líneas
  con el mismo driver: la segunda deja recibo vacío y no se apropia del
  driver, y la primera tampoco puede corregirlo (la segunda instaló
  después); en la Radost, la línea que escribió la rueda libre la corrige a
  HG con la llave 2, y lo que el mecánico confirma —o un driver que perdió
  su fuente— ya no lo corrige la línea; la Roubaix calza por núcleo y no por
  piñones; una maza sin posición ni rueda no deja pendiente, y en la rueda
  trasera sí; 99 coronas ni marcan ni refutan; la línea borrada deja el
  valor y el aviso; el trabajo no escribe la transmisión; el asistente no
  escribe 24 en una 2x8, sí 3x8 con 24, compara 16.0 por valor, y el parche
  rechaza 43. Treinta mutantes: veintinueve muertos (calce sin `fits`, `fits` al revés, `fits`
  que corta la revisión, autoría sin recibo, con fuente nula y sin
  instalación posterior, sin pendiente por maza, sin revisar piñones,
  revisión sin rango, «desconocido» refuta, maza sin evidencia, posición
  trasera ignorada, ubicación delantera, mando leído como maza, sin
  condición de coronas, una corona basta, sin techo de coronas, la regla
  marca la revisión, parche escribe lo que calza, parche sin pendiente,
  trabajo escribe transmisión, total 1–14, parche sin coherencia del total,
  total con decimales que se salta la coherencia,
  aplicador sin pendiente, calzar es problema, autoría sólo medidas,
  códigos nunca iguales, cuatro platos); uno equivalente: marcar la familia como
  verificada, porque ningún lector da verificado un campo `_family` (la
  guarda queda como regla escrita). Concurrencia con dos conexiones
  (`scripts/db/part_change_rear_cogs_race_probe.sh`): dos trabajos de la
  misma bici terminan a la vez, uno con cassette HG y otro con FW71; el
  segundo no puede leer la ficha mientras el primero la tiene (el comando
  espera la bici 750 ms), no escribe, y su reintento da incompatible con el
  Shimano HG del primero: un driver, un recibo, un aviso. Rotor 61, neumático
  41, parche 61, instalado 34 y 30, guardado de líneas 148, bandeja 30,
  transición 22 y guardado de la bici 56, en verde (en el neumático cambió
  una expectativa, la autoría de la primera Voltage). Dart: 232 pruebas de
  las suites que leen estos archivos, con `part_bike_fact_change_test` 40
  (paridad del mapa de estrías, los nombres del driver y la lectura de
  piñones contra la migración).
- **Una línea de General en un trabajo con varias bicis** (revisión del
  dueño, 2026-09-28; vale también para rotor y neumático). El formulario la
  guarda con `job_bike_id = null`, y `job_line_bike_internal` la hace de la
  única bici del trabajo; con varias, de ninguna: al terminar, el aplicador
  la informa `line_without_bike` y no escribe, y en un trabajo terminado la
  línea no se guarda («no dice de qué bici del trabajo es»). Pero el chip
  prometía «La ficha lo anota al terminar» y elegir la rueda dejaba la
  marca. Ahora el cliente resuelve la bici igual que el servidor
  (`partLineBike`): la de su pestaña; en General, la única; con varias, el
  estado `chooseBike` («Cassette (driver Shimano HG): asígnalo a su bici
  para anotarlo en la ficha», aviso, sin toque) y **sin marca** —ni al
  elegir la rueda ni al tocar—; sin bicis, «el trabajo no tiene bici; la
  ficha no cambiará». Una marca que la línea ya tenía (el trabajo tenía una
  bici y se agregó otra) se conserva al guardar, para que el servidor siga
  informando `line_without_bike` en vez de callar; su aviso (y el rechazo de
  la puerta en un trabajo terminado) dice cómo resolverlo: «Asígnala a su
  bici («Asignar a…» en el menú de la línea) y guarda». Evidencia: pgTAP con la Oxford Rally y la Altitude K10 en un mismo
  trabajo —el cassette en General no escribe en ninguna, se informa, la
  puerta no guarda la línea, y asignada a la Rally la anota con un solo
  recibo—; con una bici, todas las líneas de la suite son de General y
  escriben; el mutante «General con varias bicis toma una» muere. Dart:
  1 y 2 bicis para chip y marca en cassette, rotor y neumático, y dos
  mutantes (sin la rama y «varias bicis resuelven») muertos.
  **Desde el 2026-10-01** una línea de General no es de ninguna bici también
  con una sola (`20261001195000`, `partLineBike` → `general`): lo de arriba
  vale igual para un trabajo de una bici. Ver «General y la factura».
- **«Asignar a <bici>»** (revisión del dueño, 2026-09-28): la corrección de
  arriba evitaba la promesa falsa, pero una línea que ya estaba en General
  no tenía salida: reagregarla creaba otra línea (otro id, sin su precio,
  descripción ni vínculos) y la marca vieja seguía dando
  `line_without_bike`. Ahora, en General de un trabajo con dos o más bicis,
  el menú ⋯ de cada línea tiene un grupo «Asignar a Monk Negra MTB»,
  «Asignar a Totem 4423»… (`_assignTargetsFor`, `assignJobLineToBike`):
  - **Pasa la misma línea**: el mismo `JobPartItem` con su id, producto,
    cantidad, precio, descripción, rueda y respuestas de «Configurar»; se
    saca de General y se agrega una sola vez a la pestaña elegida. Al
    guardar va por su id y la versión que vio el formulario
    (`_seenLineVersions`), y el comando la actualiza en su lugar con el
    nuevo `job_bike_id` (con una bici recién agregada, por `job_bike_key`):
    nada de borrar e insertar.
  - **Suelta la marca**: lo confirmado para la ficha se vio sin bici; en la
    pestaña de la bici el chip vuelve a pedir la confirmación (rueda) y el
    aviso lo dice: «… quedó en Totem 4423. Confirma ahí su cambio de
    ficha.»
  - **Protegida, no se mueve**: con cotización final, pagos, estado de pago
    desconocido o factura confirmada la línea no tiene menú
    (`_isCommercialSnapshotLocked`), y si otro cliente la manda igual, el
    comando la rechaza (55000 `invoice_posted`, «línea: …»), y el disparador
    de las líneas lo haría sin nombrarla. Una línea que se está
    configurando espera a que se cierre «Configurar», y mientras se guarda
    la acción espera al recibo, como agregar o quitar una bici: el comando
    ya lleva la línea donde estaba y el recibo no reconcilia pestañas
    (revisión de Codex).
  - **La vista sigue a la línea**: General vacía se esconde, así que al
    pasar la última la vista va a esa bici; con otras en General se queda
    ahí para asignar las demás, y el aviso lleva «Ver <bici>». El aviso nuevo
    reemplaza a los anteriores (`clearSnackBars`) y se va solo
    (`persist: false`).
  - Datos reales (lectura de producción, 2026-09-28): 14 trabajos vigentes
    con dos bicis, todos con la factura pagada; 7 tienen líneas en General
    (25 en total, p. ej. PG-00187 con su maza trasera en General). Ahí la
    acción no aparece: lo cobrado se corrige desde la factura.
  - Límite que ya existía: las líneas no guardan su posición y se leen sin
    orden (tampoco «Subir/Bajar» se guarda); al reabrir, la línea asignada
    puede no quedar al final de su bici. Se ven agrupadas por sistema.
  - Evidencia: pgTAP (`part_change_rear_cogs.sql`, 60): la línea 200 de un
    trabajo con dos bicis pasa a la Bianchi con el mismo id, producto,
    cantidad, precio y descripción, sin marca (1 actualizada, 0
    insertadas); terminar sin reconfirmar no escribe ni informa nada;
    reconfirmada, anota el driver en la Bianchi con un solo recibo y el
    trabajo sigue con una línea; a una bici agregada en el mismo guardado
    (la Orion, por `job_bike_key`) pasa igual, actualizada y sin marca; con
    la factura confirmada se rechaza, con y sin otra diferencia que la bici,
    y la misma línea sin cambios pasa.
    Mutantes muertos: «la factura confirmada ignora la bici» y «el rechazo
    sin cómo resolverlo». Dart (`part_bike_fact_change_test`, 47): mismo id
    y datos sin marca, doble toque sin duplicar, la fila guardada con su bici
    y sin marca, el aviso con «Asignar a…», y el contrato del menú (sólo
    General, dos o más bicis, protegida sin menú, espera mientras se guarda,
    la vista sigue a la línea). En la app, sin guardar: un trabajo nuevo con la Monk y la Totem
    de un cliente real y dos líneas en General, en escritorio y en 430 px;
    PG-00187 (pagado) muestra sus líneas de General con candado y sin menú.
- **General y la factura** (dueño, 2026-10-01; local, sin desplegar). El
  dueño vio PG-00142 —una sola bici— con sus cinco productos en General y
  pidió revisar la arquitectura. **General es a propósito, también con una
  sola bici**: lo que el cliente compra aparte en el mismo trabajo (un casco,
  un bombín, luces), que no es de la bici (dueño, corrigiendo una primera
  versión que obligaba toda línea de un trabajo de una bici a su bici). Lo
  que estaba mal era que trabajo de la bici caía en General sin que nadie lo
  eligiera. Producción, lectura: en los trabajos de una bici, General tenía
  352 líneas —214 servicios, 13 ítems de la categoría «Servicio», 103
  componentes y 22 accesorios, mantenimiento o sin categoría—; PG-00142 es de
  enero, antes de las líneas por bici, y desde marzo todas las nuevas nacieron
  después de su factura, de a varias en el mismo segundo.
  - **Causa, la factura → el trabajo**
    (`sync_invoice_items_to_job_workshop_internal`): un ítem sin `id` sólo se
    emparejaba con líneas de General (`job_bike_id is not distinct from` la
    bici del ítem, que no traía) y sólo si había una igual. La línea de la
    bici quedaba sin pareja: se **borraba** —y con ella sus tareas, por
    `mechanic_job_tasks.parent_item_id ON DELETE CASCADE`— y volvía como
    línea nueva de General con otro id (PG-00309: cuatro líneas recreadas el
    2026-07-03, factura del 1 de abril con dos ítems sin `id`). Una factura
    que repetía el mismo `id` abortaba con
    `duplicate key … workshop_desired_items_pkey`.
  - **Arreglo** (`20261001200000_invoice_sync_keeps_job_lines`): la línea que
    continúa cada ítem se busca por su `id` (la primera vez que aparece); sin
    `id`, por su contenido entre las líneas que nadie tomó —la n-ésima igual
    con la n-ésima igual, esté en una bici o en General, y si el ítem nombra
    bici, sólo en esa—; y si cambió el precio o la cantidad, por el mismo
    producto (un ítem libre, por su nombre). La línea conserva su lugar, sus
    tareas y su configuración. Un ítem nuevo de la factura sigue naciendo en
    General: quien edita la factura no dice de qué bici es.
  - **Los datos**: en la misma migración, en los trabajos de una sola bici,
    los servicios y los ítems de «Componentes» o «Servicio» que quedaron en
    General pasan a su bici (328 líneas de 122 trabajos; la cotización
    decidida PG-00511 es inmutable y queda). Los 22 accesorios se quedan en
    General. Sólo cambia de quién es la línea —ninguna tiene un total
    distinto de cantidad × precio—, bajo la marca de la sincronización desde
    la factura (la guardia de lo pagado la deja pasar como a esa
    sincronización; no se reescriben facturas ni totales del trabajo), y el
    subtotal de la bici se rehace con la regla única (abajo). Todo o
    nada: si un trabajo no se deja, la migración entera se deshace
    nombrándolo. Los trabajos de varias bicis y los 47 con la bici sólo en la
    cabecera no se tocan.
  - **El formulario**: el menú ⋯ de una línea lleva a cualquier otra pestaña
    —«Asignar a <bici>» desde General (también con una sola bici), «Pasar a
    <bici>» entre bicis y «Pasar a General» desde una bici, con la bolsa como
    ícono—, con la misma línea y sin marca de ficha. Lo agregado antes de
    elegir la bici sigue yendo a General, como antes. Una línea protegida no
    tiene menú, así que los trabajos pagados se corrigen sólo con la
    reparación de datos.
  - **General no es de ninguna bici, tampoco con una sola**
    (`20261001195000`; el dueño: «of course I need you to do that, not doing
    so it contrary of what master schema propose»). La bici de una línea es
    la de su fila y nada más: `job_line_bike_internal` dejó de dar a una
    línea de General la única bici del trabajo y, sin filas de bicis, la de
    la cabecera. Así el aplicador de lo instalado, la puerta de cambio de
    partes, la rueda que arma el trabajo y el parche de la ficha no cuentan
    General como de la bici; una línea de General que dice un cambio de
    ficha se informa `line_without_bike` y se asigna con «Asignar a…». La
    memoria tampoco: `syncBikeMemoryFromJob` ya no anota General
    (`job_general_item_sync`); ese origen se sigue borrando al volver a
    sincronizar un trabajo. En el formulario, `partLineBike` da `general`
    para toda línea de General con bicis: el chip pide asignarla y no deja
    marca. Los trabajos viejos con la bici sólo en la cabecera ya cargaban
    sus líneas en General («no se pueden atribuir con verdad»), y ahora el
    servidor dice lo mismo. Producción, lectura del 2026-10-01: ninguna
    línea de General tiene marca de ficha, así que ningún dato instalado
    cambia; de lo que la memoria anotó desde General (152 intervenciones, 31
    ciclos de componente), todo menos un protector de plato es trabajo de la
    bici que la reparación pasa a su bici, así que esa historia sigue siendo
    verdad y no se borra. Desplegar la migración antes que la app: con la app
    nueva y sin la reparación, volver a sincronizar un trabajo borraría esa
    memoria sin reponerla.
  - **Una sola regla de costos** (`20261001190000`). Había tres reglas para
    repartir las líneas y un cuarto escritor: `recalculate_job_bike_costs`
    (la bici) contaba producto o sin tipo como repuesto y servicio como mano
    de obra, y un ítem libre en ninguna; la factura → el trabajo, el ítem
    libre en mano de obra; `recalculate_mechanic_job_costs` (el trabajo),
    todo lo que no es servicio como repuesto. Y `update_mechanic_job_costs`,
    que corre después en cada cambio de línea, escribía `total_cost =
    repuestos + mano de obra`, sin descuento ni IVA: en un trabajo facturado
    el total que ve el cliente pasaba del de la factura al neto. Ahora la
    regla vive en `job_line_cost_bucket` —servicio es mano de obra; todo lo
    demás, repuesto—, la usan la bici, el trabajo y la factura, la guardia
    de la cotización pendiente ya la tenía, y el disparador pide la cuenta
    del trabajo en vez de hacer la suya. La migración `20261001200000`
    rehace una vez lo que quedó desalineado (lectura del 2026-10-01, fuera
    de las bicis que ya rehace la reparación): 27 bicis (8 sin su ítem libre,
    8 con el ítem libre en mano de obra, 11 sin recalcular tras un cambio),
    8 repartos de trabajos facturados y 22 trabajos facturados que no
    decían lo de su factura (9 en el total, 13 sólo en el IVA sin
    redondear): el total y el IVA se leen de la factura, como los escribe
    la sincronización. Los 33 trabajos sin factura ya cuadraban. Sólo
    cambia cómo se lee lo que ya está: ni líneas, ni facturas, ni stock, ni
    asientos.
  - **Revisión de Codex** (sólo lectura) de General sin bici y la regla
    única: cinco hallazgos. Corregidos: la reparación de líneas por
    categoría corre una sola vez, cuando reemplaza la sincronización vieja
    (su cuerpo de producción, `586c672c…`), porque después del arreglo un
    componente en General puede ser una compra aparte y volver a correr la
    migración no debe moverlo —su cuenta en el read-back es informativa—;
    los espejos de la factura incluyen el IVA; y una función temporal con
    `create` que impedía repetir la migración en la misma conexión.
    Medidos y sin cambio: los totales con descuento sin factura (0 de 33
    distintos en producción; queda como chequeo del read-back) y la memoria
    anotada desde General (181 de 183 filas son trabajo de la bici que la
    reparación pasa a su bici; las otras dos, un protector de plato que sí
    se instaló). En la segunda pasada Codex confirmó esos arreglos y agregó
    dos que se corrigieron: si el cuerpo de la sincronización no es ni el
    viejo ni el nuevo, la migración se detiene en vez de saltarse la
    reparación en silencio, y la función queda privada aunque se cree de
    cero. Queda como residuo conocido la memoria de ese protector de plato,
    que se borra si alguien vuelve a sincronizar su trabajo.
  - Revisión independiente de Codex (sólo lectura) sobre la primera versión:
    seis hallazgos. Sigue corregido el que tocaba la factura (con otro precio
    sin id se borraba la línea y sus tareas); los otros eran de la regla que
    se retiró, salvo el subtotal de bici con `adhoc`, que es el hallazgo
    aparte de abajo.
  - Evidencia (local, base alineada con producción por md5 en todo el
    camino): `workshop_invoice_sync_keeps_job_lines.sql` —contra el código
    anterior fallan la línea borrada, la tarea perdida y el precio cambiado,
    y la factura con el `id` repetido aborta—; la reparación, probada con su
    propio texto sobre un trabajo con servicio, componente y luz (la luz se
    queda); `part_change_*`, recuperación y atribución de la factura verdes,
    sin regresiones contra la línea base. Read-back verde en local. Dart:
    `part_bike_fact_change_test` y las suites del formulario, verdes. En la
    app de debug, sin guardar: un casco pasado a General con una sola bici, y
    desde General «Asignar a Norco Charger».
  - Evidencia de General sin bici y de la regla única (local):
    `workshop_job_line_costs.sql` (14) —contra los cuerpos de producción
    fallan 7: la bici sin su ítem libre, el descuento que se perdía, el ítem
    libre en mano de obra desde la factura y el total facturado que pasaba al
    neto—; las suites de cambio de partes, lo instalado y el parche,
    reescritas para que una línea instale desde la pestaña de su bici, con
    los casos de General que ahora no instalan (Marlin 6 de una bici, Orion
    6 sin filas, la maza de General que no es de la Orion 8). Suite pgTAP
    completa con y sin el cambio: fuera de esos archivos, los mismos 110
    rojos de siempre en las mismas pruebas. Read-back de las tres verde en
    local; las tres se reaplican sin cambios (la reparación avisa que se
    salta). Los pasos 2 y 3, con su propio texto, sobre un trabajo pagado de
    una bici sembrado como los de producción (IVA sumado sobre una factura
    sin impuesto): pasan a la bici el disco y la mantención, la luz se queda,
    la bici suma, el trabajo dice el total y el IVA de su factura, y ni la
    factura, ni asientos, ni stock, ni el pago cambian; sin la marca de la
    sincronización, la guardia de lo pagado sigue sin dejar mover la línea.
- En la app real: la sesión de debug recargó sin errores; el chip no se
  puede ver hasta desplegar (la tabla no existe en producción).
- Límites, en este orden:
  - El aviso de reintento de una línea que no pudo tomar la bici tampoco
    entra mientras otro trabajo la tiene (el aviso necesita la fila de la
    bici y es de mejor esfuerzo): queda en la respuesta y el reintento lo
    resuelve.
  - La cuenta de piñones se compara con la transmisión escrita; una bici sin
    transmisión no refuta.
  - `freehubType` guarda la familia del núcleo, no su largo ni el
    separador: un cassette HG de 7 piñones «calza» con `shimano_hg` y el
    chip avisa del separador de 4,5 mm. Guardar el largo del cuerpo sería
    otro dato de la ficha.
  - Una línea ya aplicada no vuelve a mirar la ficha en cada guardado: si
    después la cambia el mecánico, o otra instalación legítima, el trabajo
    viejo no avisa (ver P1).
  - Las estrías sin código en la ficha de la bici (L2, XD SLIM) y las fichas
    técnicas de cassette sin estrías (13 de 32) no anotan nada.
- Orden de despliegue: `20260928120000` después de `20260928110000` (usa su
  relación, su aplicador y el parche que aquella dejó); después, el cliente.
  Su read-back falla hoy en producción (la tabla no existe). El read-back de
  `110000` mira funciones que `120000` reemplaza (la autoría con medidas, el
  texto de su ayudante de calce): se verifica cada una justo después de su
  despliegue, como hace `deploy_migration.sh --verify`, no las dos al final.

**6. Cambios de partes — la maza, hecho en local el 2026-09-28 (sin
desplegar).** Migración `20260928130000_part_change_hub.sql`, pgTAP
`part_change_hub.sql`, read-back
`supabase/manual_checks/verification/20260928130000_part_change_hub.sql`.

- Lo que dicen las fichas y los productos reales (producción, sólo lectura,
  2026-09-28):
  - 52 mazas (plantilla `hub`), **ninguna verificada**. Dicen su posición 47
    (Trasera 24, Delantera 15, Juego 8), perforaciones 36, ancho (OLD) 20,
    diámetro del eje 14, tipo de eje 10, «para disco» 14, núcleo 9 («Rosca
    para piñón (rueda libre)» 3, «Driver BMX» 1, «Núcleo de cassette» 5) y
    anclaje del rotor **1** (Shimano HB-RM66, Centerlock).
  - Con el mapa de la migración: 5 mazas proponen un dato (3 rueda libre,
    1 BMX, 1 Center Lock adelante); 33 sólo se revisan; los 8 juegos no
    instalan. Rotores con anclaje: 3 (SM-RT10 ×2 Center Lock, «Disco freno
    G3 AE 160mm Genérico con tornillos» 6 pernos); 3 flotantes (Deckas y
    Cyclami) no dicen su anclaje. Las 44 llantas dicen sus perforaciones.
  - Las 29 líneas reales de maza vienen todas con un «Enrayado + Centrado»
    en el mismo trabajo, ninguna con rueda elegida. PG-00459: una Novatec de
    32H en la Orion 4, cuya ficha dice 36 atrás y rueda libre, con un
    CS-HG200-7.
  - Bicis: ancho entre punteras en columnas de `bikes` (46/45), eje 1/1,
    perforaciones 46/45, driver 51. Ningún anclaje de rotor.
- Lo que el pedido suponía y las fuentes corrigieron:
  - **Las perforaciones de la rueda son de la llanta, no de la maza.** Una
    maza con más perforaciones que la llanta se raya con patrones especiales
    y la rueda queda con las de la llanta (Sheldon Brown, «Spoking patterns
    for large hubs»: 36 en 32, 32 en 24, 48 en 36…); con menos, no se puede.
    La maza **no escribe** `front/rearSpokeHoles`: se revisa (`check`) contra
    la rueda que queda — el Enrayado de esa rueda en el mismo trabajo (su
    `hole_count`), si no la llanta nueva de esa rueda, si no la ficha
    (`job_wheel_spokes_internal`, `hub_lacing_fits`). Dos Enrayados o dos
    llantas que dicen otra cantidad no refutan.
  - **El ancho y el eje son del cuadro u horquilla.** Una maza distinta se
    adapta con tapas o adaptadores de su fabricante (o un cuadro de acero se
    abre); la maza no los cambia. Ni se escriben ni se rechazan: el chip lo
    dice como condición de armado (la maza mide 135 y la bici 142), igual que
    la matriz.
  - **Lo que sí es de la maza:** el driver trasero (el núcleo es parte de la
    maza), sólo cuando su tipo de receptor es un código de la ficha
    (`threaded_freewheel`, `bmx_driver`, `fixed_threaded`; «Núcleo de
    cassette» no dice HG, Micro Spline o XD y no marca nada), y el
    **anclaje del rotor de su rueda**, un dato nuevo de la ficha
    (`frontRotorMount` / `rearRotorMount`: `six_bolt` o `centerlock`).
  - **La posición es explícita.** La fila de la maza trasera vale para un
    producto «Trasera», «Universal» o sin posición dicha (la rueda la elige
    el mecánico); una «Delantera» marcada atrás no vale, y un juego no
    instala nada (una línea es una rueda). `product_condition` acepta ahora
    `{spec_key, values, missing_ok}` además de `{spec_key, min, max}`.
  - **Varios datos por línea.** Una maza trasera puede decir driver y
    anclaje: `part_change` acepta una lista de marcas (una marca sigue siendo
    un objeto). Cada marca vale por su clave
    (`job_line_part_change_internal(tenant, línea, clave)`); el recibo de la
    línea es uno solo con todo lo que escribió
    (`job_completion:<línea>:<n>:freehubType=…,rearRotorMount=…`), y si un dato
    no entra lleva sólo lo escrito. `job_part_change_writers_v1` devuelve un
    objeto por un dato y una lista por varios. La llanta lo va a necesitar
    (BSD y perforaciones).
- El cruce, siempre con lo que instala el mismo trabajo en esa rueda antes
  que con la ficha vieja:
  - **Cassette / piñón de rosca ↔ maza trasera (D2 con dato):** si la maza
    del trabajo dice su driver, el cassette se compara con él (igual, calza
    con separador, o no calza con fuente `job_hub`); si no lo dice, queda
    pendiente como antes. Una maza sin rueda en la línea ni posición no
    decide.
  - **Rotor ↔ anclaje de su maza** (`check` del rotor): contra la maza del
    trabajo si dice su anclaje, si no contra la ficha (desconocido no
    refuta). Un 6 pernos entra en Center Lock con el adaptador Shimano
    SM-RTAD05, que Shimano no admite con araña de aluminio (SM-RT86 y
    SM-RT76; se lee de `rotor_floating`, el único dato del catálogo que la
    delata); un Center
    Lock no va en 6 pernos.
  - **Maza ↔ rueda** (perforaciones, arriba).
  - **En un trabajo terminado, también la otra línea.** Una maza, una llanta
    o un Enrayado que cambia no puede dejar mal otra línea de esa rueda que
    ya tiene su recibo (un cassette HG aplicado y una maza de rueda libre
    agregada después; rayar a 40 la rueda de una maza de 36): la puerta
    (`apply_installed_bike_facts_on_job_line_change`) la rechaza y la nombra
    («… del mismo trabajo, no calza con esta maza (…)»). Lo que se agrega en
    otra rueda, o no se mide con esa pieza, no queda preso. El mensaje de la
    propia línea dice con qué no calza (la ficha, o la maza, la llanta o la
    rueda del trabajo).
- Revisión de Codex (sólo lectura, 2026-09-28), reproducida antes de
  corregir:
  - **P1, cambiar el repuesto conservando la marca**: una Betta de 32H en
    lugar de la maza de 36H de la Totem, con la misma marca de rueda libre,
    dejaba el mismo recibo; el aplicador saltaba por el recibo antes de mirar
    las perforaciones y la puerta lo guardaba. Ahora lo que depende del
    repuesto (`bike_fact_part_checks_internal`: perforaciones, anclaje,
    piñones) se vuelve a revisar aunque el recibo ya exista, sin tomar la
    bici (no se escribe); si no calza se informa y, en un trabajo terminado,
    la puerta lo rechaza.
  - **P1, dos Enrayados de la misma rueda**: con 36 y 40 la rueda quedaba
    «sin saber» y la maza no se revisaba; la ficha quedaba en 40. Ahora
    ninguno escribe (`conflicting_build`) y la puerta lo rechaza: «otro
    Enrayado del mismo trabajo arma la rueda trasera a 36 rayos». Uno fuera
    de 12–48 es un error de tipeo y no cuenta (lo informa su rango).
  - **P2, qué maza cuenta**: una maza cuya posición dice la otra rueda ya no
    es la maza de ésta. Una maza sin marca en un trabajo terminado ahora pasa
    por la revisión de la otra línea. Se mantiene a propósito que un juego y
    una maza sin marca cuenten para el cruce (sus mazas se instalan; 120000
    ya usaba una maza sin marca para «pendiente»): la ficha no toma su
    driver ni anclaje hasta registrar cada maza en su línea (límite abajo).
  - **P2, el patrón especial no es un calce confirmado**: el servidor no lo
    refuta, pero el chip lo avisa («Revisa el rayado: maza 36H en una rueda
    de 32», o una nota en la ayuda de una maza con datos): Sheldon Brown lo
    documenta para mazas grandes con pestañas firmes.
  - **P3**: el formulario leía un `hole_count` con espacios; ahora lo lee
    como el servidor (texto tal cual, 12–48).
  - Re-revisión de Codex sobre lo corregido: confirmó P1-1 cerrado y encontró
    tres caminos más, corregidos y probados: dos Enrayados contradictorios ya
    presentes **al terminar** dejaban pasar una maza de 32H (ahora la rueda
    ambigua refuta: «la rueda que arma el trabajo lleva 36 o 40 rayos», y
    nada se escribe); quitarle la marca a la maza mientras se cambia saltaba
    la revisión de la otra línea (ahora una maza o llanta sin marca pasa por
    ella); y el salto por recibo perdía un «pendiente» (un cassette de 7 → 8
    con mando nuevo: ahora espera la decisión igual que en el camino
    normal).
- Evidencia:
  - pgTAP `part_change_hub.sql`, 57: relación, nombres y permisos; marcas por
    clave (un anclaje mal marcado, un juego o una delantera atrás no valen);
    la Totem sin ficha toma la rueda libre declarada y el Enrayado las 36;
    PG-00459 no escribe y lo dice; la Scott toma el Center Lock de la HB-RM66
    y la rueda armada a 36 calza aunque la ficha dijera 32; driver y anclaje
    en un recibo; la llanta nueva y el Enrayado mandan sobre la ficha; el
    cassette HG con la maza de rueda libre no calza y el FW71 sí, en
    cualquier orden de líneas; los rotores con su anclaje (Center Lock en 6
    pernos no; 6 pernos en Center Lock sí; flotante no; desconocido no
    refuta); parche directo; la puerta del trabajo terminado en las dos
    direcciones; borrar la maza deja el dato y el aviso; y los casos de la
    revisión de Codex (repuesto cambiado con la misma marca, dos Enrayados
    agregados después y presentes al terminar, maza sin marca o con la marca
    quitada, maza de la otra rueda, cassette de 7 → 8 con mando nuevo).
  - 27 mutantes muertos (patrones, posición, marca por clave, driver de la
    maza del trabajo, flotante, adaptador, anclaje por ficha, Enrayado,
    llanta, evidencia de rueda, recibo parcial, la otra línea, su rueda, su
    fuente, el mensaje, la revisión al saltar por recibo, los Enrayados
    contradictorios, la maza sin marca, la posición contraria, la rueda
    ambigua, la marca quitada, el pendiente al saltar). Suites
    vecinas en verde: rotor 61, neumático 41,
    cassette 60, parche 61, instalados 34 y 30, transición 22, líneas 148,
    bandeja 30, bici 56. La sonda de carrera de 120000 pasa con el aplicador
    nuevo (bici y ficha se toman antes de mirar; el orden no cambió).
  - Dart (`part_bike_fact_change_test`, 60) y 16 mutantes muertos: filas y
    nombres iguales a la migración (incluidos los 12 patrones), un chip por
    dato, la rueda del trabajo (y lo que no cuenta: la maza de la otra
    rueda, un Enrayado fuera de rango o con otro lado; una rueda con dos
    cantidades no da por buena la maza), el ancho y el patrón
    especial como avisos, el cassette y el rotor con la maza del trabajo, y
    las marcas de varios datos al guardar y cargar.
  - App real (sesión de debug contra producción, sin guardar): el anclaje del
    rotor en la ficha de la Scott Scale 960, escritorio y 430 px, claro y
    oscuro. Los chips de la línea no se ven hasta desplegar (la relación no
    existe en producción).
- Límites, explícitos:
  - Una maza sin datos que escribir (33 de las 52) no tiene marca: el
    servidor no la revisa al terminar; sólo el chip avisa (rayos, ancho).
  - «Núcleo de cassette» no dice su estriado: no escribe driver, y un
    cassette en el mismo trabajo queda pendiente.
  - Un juego no instala: se registra una línea por maza. Un juego o una maza
    sin marca sí cuentan como la maza del trabajo para el cruce; mientras no
    se marquen, la ficha no toma su driver ni su anclaje, y un rotor o
    cassette aceptado contra ellos puede dejar la ficha con el anclaje o
    driver viejo.
  - El patrón de rayado especial no se refuta en el servidor: sólo el chip lo
    avisa.
  - Revisar de nuevo al saltar por recibo informa también lo que dejó de
    calzar por un cambio posterior a mano de la ficha (una vez: el aviso se
    anota con su llave; el problema sigue en la respuesta mientras dure).
  - En un trabajo terminado, reemplazar a la vez la maza y lo que se mide con
    ella (Center Lock + rotor Center Lock por 6 pernos + rotor flotante de 6
    pernos) en un solo guardado se rechaza: el comando guarda línea por línea
    y la puerta revisa cada cambio en el momento, así que siempre queda un
    paso intermedio que no calza (revisión de Codex, P2). Salida: quitar la
    línea vieja del rotor, cambiar la maza y agregar el rotor nuevo. Arreglarlo
    exige diferir la puerta al final de la transacción, que cambia el momento
    de todos sus rechazos: queda para una decisión aparte.
  - El eje de la maza no se compara con el de la bici (tipos de montaje y
    códigos distintos); el ancho sí, como condición.
  - «Para disco» sin anclaje dicho no dice nada; una maza de disco en una
    bici de llanta igual anota su anclaje (es de la maza, no del freno) y el
    editor lo muestra aunque el freno no sea de disco.
  - Con una maza que no se raya en la rueda, sus dos datos informan el mismo
    problema (uno por dato); el chip lo dice una vez.
  - La araña del rotor no es un campo del catálogo: un rotor de araña de
    aluminio que no diga `rotor_floating` (un SM-RT86 o RT76; hoy no hay en
    inventario) pasaría con el adaptador. Fuente de la exclusión: Shimano
    DM-MDBR001 (K47 de `bicycle-compatibility-knowledge.md`).
- Orden de despliegue: `20260928130000` después de `20260928120000` (reemplaza
  su calce, su aplicador, la puerta y parchea el parche con anclas exactas);
  después, el cliente. Su read-back falla hoy en producción (la tabla no
  existe).

**7. Cambios de partes — la llanta, hecho en local el 2026-09-28 (sin
desplegar).** Migración `20260928140000_part_change_rim.sql`, pgTAP
`part_change_rim.sql`, read-back
`supabase/manual_checks/verification/20260928140000_part_change_rim.sql`.

- Lo que dicen los datos (producción, sólo lectura, 2026-09-28):
  - 44 llantas (plantilla `rim`), ninguna verificada ni con posición. Las 44
    dicen sus perforaciones (28, 32, 36); **sólo 9 dicen su BSD** (559, 584,
    622) y 5 su ETRTO. Las otras 35 dicen «26», «27,5», «29» o «700c» en el
    nombre: eso es la pulgada nominal, y 26″ son al menos seis BSD.
  - 10 líneas de llanta, todas ENTREGADAS, ninguna con rueda elegida (dos con
    cantidad 2) y todas con un «Enrayado + Centrado». PG-00389 (Oxford Orion
    4, ficha 32/32): llanta FOSS F22 32H, maza Eclipse 32H, neumático Kenda
    622 y el Enrayado, juntos.
- Lo que se decidió:
  - **La llanta cambia la rueda**: sus perforaciones (`front/rearSpokeHoles`)
    y su BSD (`front/rearWheelBsdMm`), en la rueda que elige el mecánico. Dos
    filas por rueda (familia `rim`, `change`, sin condición de posición). El
    BSD sólo sale de `bead_seat_diameter_mm`: nunca del nombre ni del
    `wheel_size` de la plantilla. Una marca por dato y un recibo por línea
    (`job_completion:<línea>:<n>:rearSpokeHoles=32,rearWheelBsdMm=622`),
    aplicado sólo al FINALIZADO/ENTREGADO, como la maza.
  - **La llanta es una pieza**: si no calza por un dato, no escribe ninguno
    (como la maza con lo que se revisa). Se mide con lo que dice su ficha
    técnica, marcado o no, así que cambiar el repuesto conservando una sola
    marca también se revisa.
  - **Con qué calza**, en este orden (`bike_fact_rim_checks_internal`):
    el BSD con otra llanta del trabajo en esa rueda (el mismo) y con el
    neumático de esa rueda — el del trabajo; si no hay, el que queda, que es
    el BSD que la ficha decía **antes de este trabajo** — y con el aro escrito
    (29″/700c y 27,5″/650b refutan; 26″ no), salvo que esa ficha sepa un BSD
    que el aro no admite: entonces el aro es el que quedó viejo y no refuta
    (con el mismo BSD tampoco). Las
    perforaciones con la rueda que arma el trabajo (el Enrayado de esa rueda
    u otra llanta: la misma cuenta) y con la maza en que se raya — la del
    trabajo (si dos mazas dicen otra cuenta, no calza); si no hay, la que
    queda, según la ficha de antes del trabajo —: igual, o una maza con más en
    un patrón de Sheldon Brown (el chip lo avisa); con menos, no. Una pieza
    del trabajo que no dice su medida no esconde a otra que sí: un neumático
    de 584 y otro sin BSD dicen 584; una maza de 28 y otra sin cuenta, 28.
  - **«La ficha de antes de este trabajo»** (`bike_fact_before_job_internal`):
    si el último recibo que tocó el dato es de este trabajo, el valor de antes
    del primero de sus recibos seguidos; si el mecánico lo eligió después en
    la ficha (fuente `mechanic`) o lo escribió otro trabajo, lo que dice ahora.
    Sin esto el orden de las líneas decidía: un Enrayado de 32 escrito antes
    que la llanta borraba la maza de 28 que queda y la llanta pasaba.
  - **El neumático se mide con la llanta del trabajo** en su rueda antes que
    con la ficha (como el cassette con la maza). Una llanta del trabajo sin
    BSD no refuta y la ficha vieja ya no es su rueda; el aro escrito sigue
    refutando, con la misma salvedad de la llanta.
  - En un trabajo terminado, un neumático que cambia (con marca o sin ella)
    tampoco puede dejar mal la llanta de su rueda (`job_tire`), y el mensaje
    de la puerta nombra el dato que no calza (el BSD con el neumático o el
    aro; las perforaciones con la maza o la rueda).
  - Cómo se dice: «la maza trasera tiene 28 perforaciones», «el neumático
    trasero es 584 (27,5″/650b)», «la llanta trasera es 622 (29″/700c)», con
    su consejo; el del aro escrito es ahora de la pieza, no del neumático
    («Revisa la medida de la pieza y el aro de la bici…»).
- **El guardado conjunto (evaluado con casos reales, pedido del dueño):** el
  límite de la maza (punto 6) también bloqueaba la llanta. En la Totem 4423
  terminada (maza 36H, llanta 36H y Enrayado 36), pasar la rueda a 32 línea
  por línea siempre choca: el Enrayado de 32 solo deja mal la llanta de 36, y
  la llanta de 32 sola no calza con el Enrayado de 36; como las 29 mazas y
  las 10 llantas reales vienen con su Enrayado, cambiar una rueda armada en un
  trabajo terminado no se podía. La solución acotada: el comando
  `save_mechanic_job_lines_v1` (el camino de la app) abre una espera de su
  transacción antes de escribir (una fila en
  `mechanic_job_line_gate_deferrals`, por `txid_current()` y trabajo); el
  disparador sólo anota qué línea cambió, y al final —después de lo que
  confirmó «Configurar», que puede cambiar el aro— el comando borra esa fila
  y corre la misma puerta una vez sobre lo que quedó
  (`mechanic_job_line_gate_internal`: aplica una vez y revisa cada línea con
  `job_line_gate_check_internal`, el mismo código del disparador). Así la
  rueda completa a 32 se guarda, y la maza + rotor del punto 6 también; un
  resultado que no calza se rechaza con el mismo mensaje y no queda nada a
  medias. **No cambia la puerta de nadie más:** cualquier otro escritor (una
  actualización directa, otra función) sigue con la puerta inmediata por
  fila, y la espera se cierra antes de que el comando siga (probado en la
  misma transacción). La tabla es privada (RLS sin políticas, sin grants a
  `anon`, `authenticated` ni `service_role`): sólo la escriben las funciones
  del dueño. El borrador usaba una variable de sesión, que cualquier
  escritor con SQL transaccional podía fijar para saltarse la puerta
  (revisión de Codex); una variable fijada a mano ya no abre nada (probado).
  Si el comando falla, la transacción o la subtransacción deshacen la fila.
  **El punto 6 sigue siendo un límite para los escritores directos**: su
  texto queda como está.
- **Las bicis del trabajo deciden de quién es cada línea** (revisión de
  Codex, 2026-09-29): la de su fila, si la fila sigue en el trabajo; en
  General, la única fila, ninguna con dos, y sin filas la bici de la
  cabecera. Agregar la segunda bici a un trabajo terminado dejaba la marca
  de General de la primera bici sin línea que la respalde y sin aviso,
  porque la línea no cambia y ninguna puerta miraba las bicis. Ahora
  agregar, quitar, mover o cambiar una bici del trabajo (o la de la cabecera
  de un trabajo sin filas de bicis) pasa **todas** sus líneas por la puerta
  de siempre (`gate_job_lines_on_job_bike_change`, en `mechanic_job_bikes` y
  `mechanic_jobs`): una marca que se queda sin bici se rechaza con «Asígnala
  a su bici…» (asignada en el mismo guardado, entra); una línea con bici que
  se medía contra una pieza de General sin marca se vuelve a medir sin ella;
  y una fila de bici que se va a otro trabajo no deja sin bici las líneas de
  su pestaña. La segunda revisión de Codex encontró esos dos últimos huecos
  en una primera versión que sólo miraba las líneas de General. Dentro del
  comando se anota y corre al final, como las líneas. En producción hay 58 trabajos
  terminados sin filas de bicis y 187 con líneas de General (2026-09-29, sólo
  lectura).
  - Trampa encontrada al probarlo: una línea con configuración nula dejaba la
    cuenta «instalaba antes» nula; anotada, `set_config(…, null)` vaciaba la
    lista y el comando no aplicaba nada (lo delató la Bianchi de la suite del
    cassette). Ahora es `coalesce(…, false)`, y la familia de una línea que
    no instala se lee recién con el trabajo terminado (antes se leía en cada
    guardado de cualquier línea).
- **Revisión de Codex (2026-09-29, sólo lectura), seis hallazgos:** (1) la
  puerta final corría antes de «Configurar»: una llanta de 584 pasaba y el
  mismo guardado dejaba el aro en 29″ — ahora corre después; (2) la segunda
  bici, arriba; (3) una pieza sin medida escondía la que sí la dice — ahora
  cuenta la que la dice, en SQL y en el chip; (4) el aro escrito refutaba
  aunque la ficha supiera un BSD que lo contradice — ahora no, en SQL y en el
  chip; (5) el chip y el servidor leen distinto la maza de antes del trabajo
  (la Upland) — se queda como límite, abajo; (6) la señal de sesión —
  reemplazada por la tabla privada. Cada uno con su caso en la suite y su
  mutante. Una segunda revisión de Codex dio por correctos 1, 3, 4 y 6 y
  encontró los dos huecos de las bicis descritos arriba, ya cerrados.
- Evidencia:
  - pgTAP `part_change_rim.sql`, 71: relación, textos y permisos; marcas por
    dato (la FOSS F22 «29» sin BSD, sin rueda, en otra rueda); PG-00389 calza;
    la Xcaliber anota 622 y 32 en un recibo; la Rockrider pasa de 32 a 28H; la
    Rocket 26″ toma 584 atrás y 559 adelante; la llanta de 36 con la Betta de
    32 no calza en las dos direcciones; el Enrayado de 36 con una de 32; llanta
    y neumático de otro BSD; la llanta 622 con el neumático de 584 que queda;
    la maza de 28 que queda, también con su Enrayado escrito antes; el
    mecánico que elige 32 después; la maza nueva manda; dos mazas o dos
    llantas que no dicen lo mismo; dos bicis en un trabajo; replay, autoría y
    el hecho posterior del mecánico; otro trabajo después; la marca quitada;
    la puerta con llanta, neumático con y sin marca, otra rueda y borrado;
    mover de trabajo; el guardado conjunto (rueda a 32, a 28 que no calza,
    maza + rotor, línea sin configuración, la variable de sesión que ya no
    abre nada); y lo de la revisión de Codex: neumáticos 584 + sin BSD y
    mazas 28 + sin cuenta contra la llanta, el Gaspio 2 (ficha 584, aro 29″,
    llanta y neumático 584: entran), el aro que «Configurar» deja en 29″ (se
    rechaza) o en 27,5″ (entra) en el mismo guardado, la segunda bici por el
    comando (rechazada, y asignada en el mismo guardado, entra) y directa
    (rechazada), la bici de la cabecera de un trabajo sin filas, quitar la
    otra bici (la llanta de General se instala), la llanta de una pestaña que
    pierde su maza de General (rechazada) y la fila de bici movida a otro
    trabajo (rechazada).
  - 40 mutantes SQL muertos (M01–M40; M34 era equivalente y se cambió por uno
    que sí quita la puerta) y 17 Dart (D01–D17). Vecinas en verde: rotor 61,
    neumático 41 (ajustado: su lector de prueba ahora dice la familia como el
    real, su fila de llanta de prueba es la real y la llanta 29″ cambia la
    rueda con su neumático de 622), cassette 60, maza 57, parche 61 (su
    fixture arma a mano un trabajo terminado con dos bicis y una línea de
    General: ahora la puerta lo rechaza, así que ese paso se arma con el
    disparador apagado y la prueba del parche queda igual), instalados 34 y
    30, transición 22, líneas 148, bandeja 30, bici 56; sonda de carrera PASS
    (una corrida anterior falló por una carrera del candado de
    `ensure_local.sh`, no de la base: tarea aparte). Read-back de reglas en
    verde en local.
  - Dart: `part_bike_fact_change_test` 73 y `wheel_service_facts_test` (83);
    365 pruebas unitarias del área; los widgets del trabajo y la ficha con
    las 3 fallas conocidas de `bike_form_dialog_layout_test` (cambios ajenos
    sin commit).
  - App real (sesión de debug contra producción, sin guardar): PG-00389 con
    sus cuatro líneas en escritorio y 430 px, claro y oscuro, sin chips (la
    relación no existe en producción) y sin errores; tras la revisión de
    Codex, recarga en caliente sin errores y PG-00389 igual en escritorio.
- Límites:
  - «Ambas ruedas» (cantidad 2, 2 de 10 líneas): una línea instala una rueda.
  - La maza que queda se lee de las perforaciones de la rueda en la ficha: si
    la rueda vieja era una maza de 36 rayada en 32, la ficha dice 32 y una
    llanta nueva de 36 se rechaza hasta que el mecánico corrija la ficha o
    agregue la maza.
  - El chip no sabe qué había antes de lo que escribió el mismo trabajo (su
    Enrayado, o esta misma línea): después de terminar compara con la ficha
    ya escrita, o no compara si la escribió la línea, y puede prometer una
    corrección que el servidor rechaza (con el mensaje correcto). Antes de
    terminar, que es cuando el chip sirve, son la misma ficha. Arreglarlo es
    que `job_part_change_writers_v1` entregue también el valor de antes.
  - Una llanta sin BSD (35 de 44) no se mide con el neumático ni el aro.
  - El ancho interno y el tubeless no se proyectan.
  - Un guardado que sólo cambia la ficha (sin tocar líneas ni bicis) no vuelve
    a mirar las líneas del trabajo terminado: lo que el mecánico confirma
    después manda, como en cualquier edición de la ficha.
  - Cuando cambian las bicis la puerta mira todas las líneas del trabajo: una
    línea que al terminar quedó con un problema informado (terminar no se
    bloquea por eso) impide agregar o quitar bicis hasta corregirla, con su
    propio mensaje.
  - Cambiar la bici de la cabecera de un trabajo terminado sin filas de bicis
    instala sus líneas de General en la nueva; la vieja conserva lo escrito
    con el aviso de siempre («ya no lo respalda»).
- Orden de despliegue: `20260928140000` después de `20260928130000` (redefine
  el calce, las revisiones, la maza del trabajo, la puerta, crea la tabla
  privada de la espera y los disparadores de las bicis, y parcha el
  aplicador y el comando de guardado con anclas exactas); después, el
  cliente. Su read-back falla hoy en producción (la tabla no existe).

**8. Cambios de partes — dirección y cockpit, hecho el 2026-10-02
(`20261002170000_cockpit_bike_facts.sql`).**

- La sección 6 de la ficha guarda siete datos con los conceptos del
  inventario: `steererFit`, `headsetUpperShis`, `headsetLowerShis`,
  `handlebarClampMm`, `controlsBarDiameterMm`, `seatpostDiameterMm`,
  `seatpostKind` (wiki `direccion.md` y `manubrio-potencia-y-tija.md`).
- Las piezas de toda la bici van sin rueda: `bike_fact_spec_links.position`
  admite `none`, el `location_key` de esas líneas, y `value_decimals` deja
  medidas con décimas (31,8) sin redondear. Cambian la ficha (`change`) la
  horquilla, el manubrio y la tija (un suplemento no); tienen que calzar
  (`conflict`) manillas, mandos y puños con la zona de mandos, que no tiene
  laina. La potencia no está en la relación: una más grande aprieta el
  manubrio con laina y una de 28,6 va en un tubo recto o en un cónico, así que
  su medida no dice la de la bici; la revisa la matriz de la app al buscarla
  (más chica que el manubrio no entra, más grande va con laina).
- La marca de una línea de toda la bici no espera a que alguien toque el chip:
  una línea nueva en la pestaña de su bici la lleva sola
  (`bikeWidePartMarker`); una guardada no, porque su marca nace de una acción
  y nunca de volver a guardar el trabajo; pasar una línea a su bici también la
  marca. Una pieza que no calza bloquea terminar el trabajo con el mensaje de
  siempre (`bike_fact_requirement_text` / `_advice` con coma decimal).
- La pasada sobre el historial la hizo la migración con la misma relación:
  lo último instalado de cada bici y dato en trabajos terminados o entregados,
  sólo donde la ficha no lo sabía, origen `job_completion` sin confirmar
  (salvo ficha verificada) y un evento de la bici. No marca líneas viejas (la
  factura pagada las protege) ni deja recibos de línea (el aplicador los
  leería como algo que la línea ya no respalda).
- La regla del tipo: ruta y gravel 23,8 en la zona de mandos, plano 22,2. Es
  una sugerencia que la hoja dice y se usa con un toque; sola no se guarda.
- Al buscar una pieza para el trabajo, `assessCockpitCompatibility` la compara
  con la ficha (o con el tipo, para la zona de mandos) y dice la razón.
