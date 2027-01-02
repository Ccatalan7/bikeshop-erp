# Claude en los chats

Qué hace Claude con los mensajes de los clientes: durante el horario, fuera de él y al revisar.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

Un «en sombra», «apagado» o «en el espejo» del texto es de la fecha de esa sección. Lo que
está encendido hoy se lee en la base (`app.*`, ajustes del taller), no aquí.

## Claude en los chats: actúa solo y conoce el ERP (2026-12-03)

El dueño, sobre la sombra: «dale, constrúyelo y déjalo actuando solo». Y al
verla ofrecer «marcar pagado» un trabajo que llevaba siete horas pagado:
«¿cómo propones un sistema de ayuda con un agente que no tiene acceso a data?
es ridículo». Esta sección manda sobre la de la sombra, que queda abajo como
historia de cómo empezó. Producción quedó en `act` y encendida ese día.

**La regla que ordena todo:** Claude no registra lo que se dijo en el chat,
registra **lo que el chat acordó y el ERP todavía no muestra**. Primero
entiende qué se acordó, después mira qué dice el ERP sobre eso, y sólo si
falta, lo deja. Cada acción lleva `payload.erp`: el dato del ERP que demuestra
que sigue pendiente, y la app lo muestra como «En el ERP: …».

### Las etapas de los estados (20261207070000)

Es el primer bloque del plan del ciclo del trabajo
(`docs/architecture/ciclo-del-trabajo-por-etapas.md`). Los estados son de los
coworkers: no se borran ni se renombran, y cada uno pertenece a una etapa en
`job_statuses.stage`:

| Etapa | Valor | Estados |
|---|---|---|
| Recepción | `recepcion` | Pendiente, Diagnóstico, Garantía, Desglosar |
| Con el cliente | `con_cliente` | Presupuesto, Contactar, Esperando Aprobación |
| En el taller | `taller` | COMENZAR, En Curso, En Pausa, REPUESTOS, Probado |
| Para retirar | `para_retirar` | Terminado, Retiro sin servicio |
| Cerrado | `cerrado` | Entregado, Cancelado |

- `job_status_default_stage(code)` es el mapa por código. El disparador
  `trg_job_statuses_default_stage` se lo pone a un estado nuevo que no trae
  etapa. Un código desconocido queda sin etapa, y sin etapa nada frena.
- La vista `mechanic_job_stage_moves` (`security_invoker`) clasifica cada
  fila de `mechanic_job_status_transitions` con
  `job_stage_move_kind`: `inicio`, `libre`, `adelante`, `atras`,
  `cancelacion`, `reapertura` o `sin_etapa`. Todavía nada la lee para
  decidir: es la medida en sombra. En los 90 días hasta el 2026-12-07 contó
  647 cambios: 487 hacia adelante, 117 libres, 21 hacia atrás, 5 reaperturas y
  17 cancelaciones.
- **La etapa congelada y el interruptor (B4.1, 20261207160000).** Cada fila
  del registro guarda, el día del cambio, `from_stage`, `to_stage`,
  `move_kind`, `needs_reason` (la regla pide motivo: atrás entre etapas,
  cancelar o reabrir) y `stage_rules_mode`. Las pone el disparador
  `trg_mechanic_job_status_transitions_freeze_stage` antes de insertar; nunca
  falla (si algo sale mal, la fila queda sin etapa y el cambio pasa) y una
  fila que ya trae su etapa, como una restauración, la conserva. Las 1.083
  filas anteriores se rellenaron con la etapa de sus estados al 2026-12-07.
  La vista lee lo congelado y suma `needs_reason` y `stage_rules_mode`.
  El interruptor es `company_settings.job_stage_rules_mode` por taller
  (`off`, `shadow` u `on`; sin fila, `shadow`), lo lee la app con
  `job_stage_rules_mode_v1()` y lo cambia quien edita la configuración con
  `job_stage_rules_set_mode_v1`, sin publicar. En sombra nada se muestra y
  la semana se lee en la revisión del plan de raíz: la primera, al
  2026-12-07, 8 de 88 cambios habrían pedido motivo (43 en 90 días).
- **En la app (B4.2).** El menú de estado agrupa por etapa
  (`groupJobStatusesByStage`; los estados conocidos en el orden del trabajo,
  los propios del taller después). En la tabla, «Estado» y «Sigue» comparten
  una columna. El formulario cambia el estado con el mismo menú y el
  mismo comando (`transition_mechanic_job_status`, por la bandeja). La etapa
  de un estado se elige en «Estados personalizados»; `JobStageMoveKind` es el
  espejo de `job_stage_move_kind` para la app.
- **El motivo, «Deshacer» y el aviso al reabrir (B4.2, segunda parte,
  20261207170000).** La bandeja cambia el estado con
  `transition_mechanic_job_status_v2(job, estado, llave, motivo, nota,
  deshace)`, `security invoker`: valida el motivo (`trabajo_pendiente`,
  `pedido_cliente`, `reclamo`, `no_aprobo`, `duplicado`, `error`, `otro`;
  22023 si no), lo deja en `vinabike.job_status_reason_*` de la transacción
  y llama a `transition_mechanic_job_status`; responde lo mismo más
  `transition_id`, la fila del registro. El disparador del registro guarda
  `reason_code`, `reason_note` y `undoes_transition_id`. Un deshacer sólo
  vale si esa fila sigue siendo el último cambio del trabajo, vuelve a su
  estado de origen y tiene menos de diez minutos (`job_status_undo_expired`,
  P0001); ese regreso no pide motivo. Reabrir con la regla en `on` deja un
  aviso `mechanic_job_reopened` en `erp_notifications` (uno por fila del
  registro, nunca frena). La app pide el motivo sólo con la regla en `on`,
  en el mismo menú (`JobStageMoveReasonPanel`), y después de cada cambio
  muestra «Estado: X · Deshacer» diez segundos
  (`job_status_undo_snackbar.dart`). El menú de una bici de un trabajo de
  varias, el cambio en lote, el calendario y el guardado del formulario no
  preguntan: con la regla en `on`, el registro los marca. La vuelta atrás
  deja la segunda versión como paso directo a la primera, para no frenar a
  una app que ya la llama.
- **La cola «Revisar una vez» (B4.3).** Es de la app y no lee nada nuevo:
  `jobReviewFindingFor` mira, en los trabajos del alcance de la tabla, la
  etapa del estado, la aprobación vigente (`mechanic_job_approvals` sin
  `undone_at`), la factura y los días en el estado. Un presupuesto en el
  taller o terminado sin el sí, terminado o entregado sin factura, entregado
  con la factura en borrador y treinta días para retirar son los hallazgos;
  «Retiro sin servicio» no espera ni el sí ni la factura. Al 2026-12-07
  fueron 7 de 14 activos. Cada uno se arregla con el comando que ya existe
  (la aprobación, la factura o el estado); la regla no frena nada.
- **Las puertas contables, en sombra (B5.1 y B5.2, 20261207180000).** Al
  pasar a Terminado (`FINALIZADO`), Cancelado o Entregado, la fila del
  registro anota `accounting_gate`, `accounting_gate_action`,
  `accounting_gate_invoice_status` y `accounting_gate_mode`: lo que la puerta
  habría hecho con la factura, leída **antes** del cambio. Terminado:
  `confirmar` un borrador, `convertir` un presupuesto con el sí (el hecho de
  `mechanic_job_approvals` o la casilla), `revisar_sin_si`, `crear`,
  `ya_confirmada` o `nada`. Cancelado: `anular` (con su reverso),
  `descartar_borrador` o `nada`. Entregado: `deuda_escrita` (confirmada con
  saldo), `revisar_borrador`, `revisar_sin_factura` o `nada`. La lectura
  previa la deja `trg_mechanic_jobs_capture_accounting_gate` (antes de la
  actualización del trabajo) en `vinabike.accounting_gate_<trabajo>` y la usa
  `trg_mechanic_job_status_transitions_accounting_gate`; una fila restaurada
  de antes no se clasifica. Nada mueve factura, stock ni asiento. El
  interruptor es `company_settings.job_accounting_gates_mode`
  (`job_accounting_gates_mode_v1` / `_set_mode_v1`; sin fila, `shadow`).
- **La factura nace al terminar (B5.1 en `on`, 20261215070000; prendida el
  2026-12-15).** Es el tramo 1 del bloque 4 del flujo. Con el modo en `on`,
  `transition_mechanic_job_status_v2` hacia `FINALIZADO` llama, después del
  cambio, a `mechanic_job_invoice_at_finish_internal`:
  - `convertir`: si la cotización sigue pendiente, primero abre su puerta;
    después `convert_mechanic_job_to_billable_service_internal` con factura
    (`item_service` si entró un componente; llave
    `md5(<llave>:factura-al-terminar)`);
  - `crear`: `create_billable_invoice_from_mechanic_job`;
  - `confirmar`: el borrador que ya había.

  La factura pasa a `confirmed` con la fecha del momento (vence a 30 días)
  y `ensure_sales_invoice_journal_entry_internal`: el stock sale y el asiento
  queda el día en que se terminó, sin pedirle permiso de contabilidad a quien
  termina. Una factura `sent` cuenta como borrador.

  Corre en el comando y no en un disparador, porque
  `handle_sales_invoice_change` no hace nada a más de un nivel de
  disparadores: una factura confirmada desde otro disparador quedaría sin
  stock ni asiento.

  Nunca frena el cambio de estado:
  - cada paso corre en su propia subtransacción;
  - lo que hizo queda en `accounting_gate_result` (`facturada`, `confirmada`,
    `borrador`, `sin_si`, `ya_confirmada`, `nada`, `error`),
    `accounting_gate_error` y `accounting_gate_invoice_id`, y en la clave
    `invoice` de la respuesta;
  - una llave repetida devuelve su recibo sin volver a facturar.

  «Deshacer», dentro de sus diez minutos, devuelve a borrador la factura que
  confirmó si no tiene pagos: el disparador borra el asiento y devuelve el
  stock. La conversión se queda.

  **Un sí que llega con el trabajo ya terminado factura en el momento**
  (20261215110000), por cualquiera de los tres caminos:
  - la app (`register_mechanic_job_approval_v1`);
  - el botón de WhatsApp (`apply_whatsapp_job_action`);
  - el portal (`respond_to_action_request`).

  Los tres llaman, al final de su comando y con el presupuesto ya aprobado, a
  `mechanic_job_invoice_late_approval_internal`, que mira el modo, que el
  trabajo siga en `FINALIZADO` o en `ENTREGADO` (desde 20261215220000) y que no
  tenga factura. En el portal aprueba el
  cliente con su propia sesión: mientras se hace la factura la sesión es la
  del servicio, y después vuelve a la suya. Si no se puede facturar, la
  aprobación queda igual. La respuesta automática del chat no le promete
  empezar a quien aprueba una bici que ya está terminada.

  Un sí escrito en el chat con el trabajo en marcha lo registra una persona
  («Por WhatsApp» en las fases): Claude en los chats cierra su propuesta cuando
  el trabajo ya partió.

  Con la factura confirmada, el formulario protege productos y precios
  («Factura FV-… confirmada»): se corrigen desde la factura, que rehace
  stock y asiento. En los 60 días anteriores, 9 de 92 trabajos terminados
  recibieron una línea nueva después de terminar.

  Se apaga con `job_accounting_gates_set_mode_v1('shadow')`; la vuelta atrás
  está en
  `supabase/manual_checks/recovery/rollback_20261215070000_job_invoice_at_finish.sql`.
- **La factura sigue al trabajo (B5.2 en `on`, 20261215220000; 2026-12-15).**
  Son los tramos 2 y 3 del bloque 4 del flujo. Con el modo en `on`, el mismo
  comando llama después de cada cambio a
  `mechanic_job_invoice_follow_status_internal`, con el estado de antes, el de
  ahora y cómo estaba la factura:

  | Cambio | La factura | `accounting_gate_result` |
  |---|---|---|
  | a Terminado | la deja confirmada (tramo 1) | `facturada`, `confirmada`, `sin_si`… |
  | a Entregado | lo mismo: 58 de 211 entregas en 120 días no pasaron por Terminado | los mismos |
  | a Entregado, desde Retiro sin servicio | nada: no hay servicio que cobrar | — |
  | a Cancelado | confirmada sin pagos: anulada con su reverso de stock y asiento; borrador: anulado | `anulada`, `descartada` |
  | de Terminado o Entregado a cualquier otro, menos Contactar | confirmada sin pagos: vuelve a borrador con su mismo número, y el formulario la corrige | `reabierta` |
  | de Cancelado a cualquier otro | la que se anuló con el trabajo vuelve a borrador | `recuperada` |
  | «Deshacer» una vuelta o un cancelado | queda confirmada otra vez, con su fecha | `repuesta` |

  - Con pagos no se toca (`con_pagos`), ni con una nota de crédito o devolución
    (`con_correcciones`): se corrige en Ventas. Si algo falla, el cambio de
    estado pasa igual y el registro guarda `error` con su motivo.
  - En una vuelta, la fila del registro lleva `accounting_gate = 'volver'`; en
    «Deshacer», `'deshacer'`.
  - La anulación tiene un solo dueño, `void_sales_invoice_internal`: es el
    cuerpo de `void_sales_invoice` (el comando de Ventas, que pone la sesión y
    el permiso `delete_invoices`). Quien cancela el trabajo no necesita ese
    permiso. Ventas sigue sin anular la factura de un trabajo vivo. La operación
    queda con `source_channel = 'mechanic_job_cancel'` y el `job_id`.
  - Una garantía cubierta lleva su documento interno con su propio disparador
    (`sync_covered_warranty_invoice_lifecycle`); la puerta lo encuentra hecho.
  - Si la puerta hizo algo, `job` y `response_snapshot.job` de la respuesta son
    el trabajo como quedó después: antes la app recibía la fila sin su factura
    y con la fecha de cambio vieja, y el próximo guardado chocaba con ella.
  - La vuelta atrás está en
    `supabase/manual_checks/recovery/rollback_20261215220000_job_invoice_follows_the_job.sql`.
- **El disparador viejo** `handle_mechanic_job_change` (después de
  actualizar el trabajo): al entregar pasa un borrador a `sent`, y al cancelar
  anula sólo lo no contabilizado (borrador o enviada). Hasta B5.3
  (20261207190000) escribía `enviado` y `cancelado`, y anulaba también una
  factura confirmada desde dentro de su disparador, donde el de la factura se
  saltaba la devolución de stock y el reverso. Una factura tiene un solo
  nombre por estado: `sales_invoice_status_canonical` y el disparador
  `a00_sales_invoices_status_one_name` traducen cualquier sinónimo.

### El siguiente paso y las fases (20261215003000, 20261215013000 y 20261215100000)

Es el bloque 1 del flujo del trabajo (`docs/architecture/flujo-del-trabajo.md`).
Una sola función de la base dice qué sigue en cada trabajo abierto, y la leen
igual la tabla, el formulario, el chat y el teléfono: el coworker hace una
acción y el estado queda como consecuencia. Los estados y sus nombres no
cambian.

- **Las fases.** Son de la pantalla (`JobPhase`, `job_phase.dart`), no una
  columna nueva: Recepción reúne las etapas `recepcion` y `con_cliente`;
  Taller, `taller`; Entrega, `para_retirar` y `cerrado`. Cancelado no tiene.
  «Contactar» cuelga de la etapa de donde salió. Cada fase tiene tres pasos
  con lo que pasó, su fecha y lo que se puede hacer; el menú de estado abre los
  de la fase en que va el trabajo. Las reglas (motivo al volver, esperas,
  puertas contables) siguen sobre las etapas.

- **Total de Trabajos (2026-12-21).** La tabla y el resumen del teléfono
  agrupan por la etiqueta de `JobTotalSummary` de cada trabajo filtrado.
  `JobListTotals` suma los pesos visibles una vez por trabajo, sin volver a
  sumar sus bicicletas. Una fila con abono conserva su monto y su etiqueta
  «Saldo $…». Un monto sin etiqueta queda aparte. El total de la lista incluye
  las propuestas y no representa deuda ni ventas contabilizadas.

- **La tabla y el teléfono (2026-12-19).** «Sigue» presenta el primer paso
  de la lectura vigente de `mechanic_job_next_steps_v1` y llama a
  `runJobNextStep`. Sólo ofrece elegir entre cobrar y entregar sin cobrar
  cuando el plan trae ambos pasos y hay saldo. El pago y la entrega siguen
  siendo acciones separadas. «Estado ▾ → Pasos del trabajo» da acceso a
  las fases y sus demás acciones. La ficha y el chat conservan su riel.
  Detalle y casos sin paso en §3 de `docs/architecture/flujo-del-trabajo.md`.

- **Flujo unificado de Trabajos (2026-12-21, instalado, apagado por defecto).** La migración `20261221070000_job_move.sql` mantiene la
  lectura anterior mientras `company_settings.job_move_mode` no sea `on`
  en el taller. Con los pasos activos, `mechanic_job_next_steps_v1` trae
  `missing` y comparte la lectura por lote con Hoy y la tabla. Sigue ofrece
  la próxima acción permitida. `job_move_pending_step_internal_v1` conserva
  la aprobación pendiente para Hoy y el asistente si ya se presentó o envió
  el presupuesto vigente. Al esperar repuestos, «Llegó» permite volver al
  origen incluso sin pieza anotada. Un cierre sin saldo queda sin pendientes.
  Menú y Sigue comparten `jobMoveQuestions` y mandan una sola orden por
  `transition_mechanic_job_status_v3`. La bandeja puede seguir enviando v2.
  V3 bloquea factura y trabajo en ese orden, comprueba el estado y el monto
  visto al aprobar o cobrar, y guarda la solicitud y el resultado efectivo
  en `mechanic_job_status_transition_events`. Si cambia el estado, v2 conserva
  su propio recibo, enlazado por `status_event_id`. El historial físico cuenta
  una sola transición en `mechanic_job_status_transitions`.

  `mechanic_jobs.job_move_facts` conserva decisiones y líneas de referencia.
  Una única bici hereda el estado del trabajo (`status_id` nulo). Con varias
  manda la más atrasada y el UUID del vínculo desempata. La primera recepción
  asigna las líneas de la oferta sin inventar un cambio de bici. El producto
  aprobado se compara por `coalesce(service_product_id, product_id)`. La nota
  que la factura copia a la descripción no altera la aprobación.

  La inscripción fija `warranty_eligibility`. Al rechazar o cubrir sin plazo
  vigente, el recuadro y la base exigen `answers.warranty_reason`, separado
  del motivo del movimiento. Las versiones, aprobaciones, avisos, pagos y
  respaldos conservan sus dueños.
  Una pieza dejada pendiente (`supply_needs.job_move_left_open`) se respeta
  también al conciliar, confirmar una factura y actualizar la ficha de la bici.
  Deshacer sólo se ofrece durante diez minutos para la última orden reversible
  intacta. `job_move_undo_internal` conserva como máximo una inversa privada
  por trabajo y compara los hechos antes de aplicarla. Un pago posterior la
  invalida. La versión inicial sólo devolvía la factura a borrador y
  conservaba la conversión a servicio.

  **Corrección 20261222010000 (aplicada el 2026-12-21).** La inversa lleva la
  cabecera comercial y las líneas previas en `decisions.source_before` cuando
  el movimiento convierte la oferta, decide la garantía o la factura cambia
  líneas del servicio. Deshacer recupera el sí anterior y los identificadores
  originales. Si la conversión creó una factura, primero se revierten sus
  efectos, se anula el borrador sin pagos y se desvincula al volver a
  cotización. Una recepción retira sólo el vínculo recién creado si sigue
  sin referencias. No se revierte una venta. Los recibos privados anteriores
  sin versión de inversa caducan. Los eventos históricos se conservan.

  **Movimientos en pie (20261222040000, aplicada el 2026-12-21).** Un
  movimiento deshecho no pasó. `mechanic_job_standing_moves` es la única
  definición: el registro sin los movimientos deshechos ni la fila que los
  deshizo. De ahí leen «Etapa» (`mechanic_job_phase_facts_internal`), el origen
  de una espera (`mechanic_job_wait_origin_internal` y el plan de Sigue), la
  revisión de chats y el manual. Quien pregunta qué le pasó a un trabajo lee la
  vista; `mechanic_job_status_transitions` completa queda para el historial.
  Cada fila guarda en `job_dates_before` las fechas que el trabajo tenía, y
  `normalize_mechanic_job_lifecycle_timestamps` las devuelve al deshacer, con
  el modo encendido o apagado.

  **Integración del 2026-12-21.** La política de respaldo excluye la inversa
  transitoria y conserva el historial. Para un plazo sin tarjeta de Hoy,
  `day_close_agenda_internal` consulta el mismo pendiente que Hoy. Una
  propuesta presentada puede esperar el sí aunque el botón permita avanzar.
  Al retomar una orden v3, la bandeja busca primero el recibo de esa llave.
  La lectura del evento trae el plan y el token de Deshacer en
  `response_snapshot`. Pruebas en `supabase/tests/job_move.sql`,
  `test/unit/job_move_test.dart` y `test/unit/workshop_command_outbox_test.dart`.

  **Deshacer también desde el menú (20261231570000).** La franja dura diez segundos y la base
  acepta diez minutos: de cuatro entregas marcadas por error, dos se notaron después de la
  franja. El plan trae `undo` mientras se pueda: la llave, el estado del trabajo antes del
  cambio, los segundos que quedan (no una hora: el reloj de cada equipo no cuenta), a qué
  estado vuelve cada bici que cambió y qué más se devuelve (`invoice_draft`, `invoice_void`,
  `invoice_back`, `approval`, `quote`, `warranty`, `intake`, `part`). Lo arma
  `job_move_undo_offers_internal_v1` y el comando acepta con esa misma lectura; ya no tiene su
  propia condición. La lectura abierta trae también el trabajo recién cerrado mientras valga.
  Una recepción no se ofrece deshacer si algo ya usa la bici que vinculó. `job_move.sql`
  comprueba en cada movimiento que lo ofrecido es justo lo aceptado.

- **La regla.** `mechanic_job_next_step_codes(...)` es pura: recibe el estado,
  la etapa, la etapa de origen de una espera, el tipo de trabajo, cómo entró,
  el estado de la cotización, el total, el sí (hecho y monto), el saldo, el
  último presupuesto enviado y su total, si el cliente se alcanza por
  WhatsApp y si es una garantía cubierta. Devuelve los pasos en orden: el
  primero es el botón y los demás, salidas. Una espera (REPUESTOS, En Pausa,
  Contactar) primero se cierra; en el taller, un total mayor que el aprobado
  pide su propio sí; en Para retirar, se cobra y se entrega, que son dos pasos,
  o se vuelve al taller. Un presupuesto que ya está en el taller, o terminado,
  sin la aprobación anotada la pide primero y deja lo demás detrás
  (20261215100000). Venta y Cancelado no tienen paso; Cerrado sólo «Cobrar» si
  queda saldo.
- **Los hechos.** `mechanic_job_step_facts_internal` lee de cada trabajo lo
  que la regla necesita. La etapa sale de `job_statuses.stage` o, si el
  trabajo no tiene `status_id`, de `job_status_default_stage(upper(status))`
  (20261215013000: un trabajo viejo sin `status_id` proponía «Diagnosticar»
  estando terminado). El envío es el último aviso `quote_ready` que salió
  (los que WhatsApp marcó `failed` no cuentan), con el total de su tarjeta.
  `mechanic_job_phase_facts_internal` (20261215100000, sin acceso desde
  afuera) trae lo que pasó en cada paso de las fases: diagnóstico, cola,
  comienzo, término y entrega con su fecha (del registro de cambios de estado),
  la última versión del presupuesto que salió, la aprobación vigente con su
  canal y la factura con su número, estado, total, pagado y último pago. Un
  hecho que no ocurrió no viene.
- **El destino.** `mechanic_job_step_target_code(step)`: `diagnose` →
  DIAGNOSTICO; `send_quote` y `resend_quote` → ESPERANDO_APROBACION;
  `approve`, `approve_phone` y `to_workshop` → COMENZAR (el sí de un trabajo
  que ya entró al taller sólo se anota); `decline` y `release` →
  RETIRO_SIN_SERVICIO; `picked_up` → CANCELADO; `start` y `back_to_workshop`
  → EN_CURSO; `missing_part` → ESPERANDO_REPUESTOS; `pause` → EN_PAUSA;
  `finish` → FINALIZADO; `deliver` y `collect_deliver` → ENTREGADO. Cerrar una
  espera vuelve al estado del que salió, leído del registro
  (`mechanic_job_wait_origin_internal`; sin registro, Contactar vuelve a
  PENDIENTE y las demás esperas a COMENZAR). Los pasos sin estado (armar el
  presupuesto, pedir o notificar un cambio, cobrar) abren su pantalla.
- **«Retiró» cierra en Cancelado, no en Entregado.** Entregado manda el
  comprobante de entrega con garantía, y en un retiro sin servicio no hubo
  servicio. El taller ya cerraba esos trabajos como Cancelado (4 de 8 en 90
  días); el paso lo hace con el motivo «no aprobó». El lienzo aprobado decía
  «Entregar»: se cambió por esto.
- **El cambio.** `transition_mechanic_job_status_v2` suma `p_step`,
  `p_approval_channel` y `p_seen_status_id` (SECURITY DEFINER, para
  `authenticated` y `service_role`). Primero mira si la llave ya se aplicó;
  con `p_seen_status_id`, si el estado actual no es ni el visto ni el destino
  responde `job_status_moved` (P0001) sin cambiar nada. Un paso desconocido no
  se anota, pero el cambio de estado sigue. Empezar o terminar sin el sí
  registra la aprobación con el canal elegido en el mismo toque, y deshacer el
  cambio se la lleva, igual que el «no aceptó». Acepta el motivo
  `fallo_prueba` («Falló en la prueba») para volver al taller. Responde con
  `next_steps`, el plan nuevo del trabajo.
- **Las consecuencias.** Con el interruptor en `on`, el sí del cliente con
  alcance `quote`, por cualquier canal, sigue el paso `approve`
  (`register_mechanic_job_approval_internal`): un trabajo que todavía no
  entraba al taller queda en COMENZAR, y deshacer ese sí lo devuelve
  (`undo_mechanic_job_approval_internal` → `mechanic_job_unfollow_step_internal`).
  Un presupuesto que sale por `send_job_quote_v1` sigue `send_quote` y deja el
  trabajo en Esperando Aprobación. Esas filas del registro quedan con
  `step_source = 'accion'`; las del botón, con `'boton'`.
- **El registro.** Cada cambio anota en `mechanic_job_status_transitions` lo
  que el botón proponía antes de que pasara (`next_step_mode`, `next_steps`,
  `next_step_targets`) y el paso tomado (`step`, `step_source`,
  `step_approval_id`). Lo dejan `trg_mechanic_jobs_capture_next_step` (antes
  de actualizar el trabajo) y `trg_mechanic_job_status_transitions_next_step`,
  que no corre al restaurar un respaldo (`workshop_restore_effect_suppressed`).
  `mechanic_job_step_agreement` clasifica cada cambio frente a lo propuesto:
  botón, salida, consecuencia, misma etapa o distinto.
- **La lectura.** `mechanic_job_next_steps_v1(job_ids)`, con los permisos de
  quien lee, da el plan de cada trabajo: el modo, los pasos con su destino, el
  sí y el saldo con que se armó, y en `facts` los hechos de cada fase. Trae
  además `targets`, el estado del taller al que lleva cada paso: la pantalla
  ofrece los de cualquier fase, no sólo los que siguen. Una app anterior ignora
  las dos claves nuevas. Medido el 2026-12-15 en producción, sin ids: 27 planes,
  23 KB, 33 ms.
- **El interruptor.** `company_settings.job_next_step_mode`
  (`job_next_step_mode()`, `job_next_step_set_mode_v1`): `shadow` sin fila
  (anota lo propuesto, no muestra nada ni corre consecuencias), `on` (desde
  el 2026-12-15 00:31 UTC) u `off`. Se apaga sin publicar la app; la vuelta
  atrás completa está en
  `supabase/manual_checks/recovery/rollback_20261215003000_job_next_step.sql`.
- **Medido antes de prender** (90 días, comparando con las líneas que existían
  en cada momento): el cambio que hizo la persona coincidió con el botón en el
  45,9 %, con una salida en el 18,4 %, quedó en la misma etapa en el 7,6 % y
  fue distinto en el 27,6 %, casi siempre un salto de varios pasos.

### Las versiones del presupuesto (20261215040000)

Es el bloque 2 del flujo del trabajo. Antes había un solo aviso `quote_ready`
por trabajo, que cada reenvío pisaba: de los envíos anteriores quedaba el
mensaje con su monto y nada decía qué líneas vio el cliente.

- **La tabla.** `mechanic_job_quote_versions` guarda cada versión que le llegó
  al cliente: número, total, `document` (la proyección del PDF,
  `job_quote_document_projection_internal`, de la que el PDF se vuelve a dibujar
  igual), `content_hash` (por el texto de la ficha y el orden en que se anotó,
  nunca por el nombre del papel), primer y último envío, cuántos envíos, el aviso y los
  mensajes. Lo que vio el cliente no se edita (`trg_mechanic_job_quote_versions_guard`):
  sólo se suman envíos. Va en el respaldo (204) y la restauración la trae antes
  del sí que apunta a ella (37 frente a 42).
- **Quién la escribe.** El aviso que sale (`trg_workshop_notices_quote_version`,
  al pasar a `sent` con un mensaje nuevo, también el que sale después por la
  pasada) llama a `mechanic_job_record_quote_version_internal`: con la misma
  huella suma el envío a la última versión; si no, crea la siguiente. Nunca
  frena el aviso: si falla, sale igual con una advertencia.
- **La huella.** `mechanic_job_quote_content_hash_internal`: cada línea con su
  nombre, cantidad, precio y total, el descuento y el total, normalizados. Otro
  nombre con el mismo total es otra versión.
- **El sí.** `mechanic_job_approvals.quote_version_id` (diferible, `on delete
  set null`): un sí con alcance `quote` apunta a la última versión enviada antes
  de él (`trg_mechanic_job_approvals_quote_version`, que no corre al restaurar).
- **La lectura.** `mechanic_job_quote_versions_v1(job_ids)`: las versiones con
  lo que cambió frente a la anterior (`mechanic_job_quote_diff_internal`, por
  nombre de línea: agregada, quitada o cambiada, con su monto) y `pending`, lo
  que cambió desde la última hasta hoy; nula si no cambió.
- **La historia.** Al aplicarse, los presupuestos ya enviados se rehicieron de
  sus mensajes (los que WhatsApp no devolvió): 31 versiones de 29 trabajos y 32
  envíos, con `source = 'historia'` y sin líneas (`document` nulo), y 14 sí
  atados a su versión. Dos trabajos tuvieron una segunda versión.

### Recibir: así parte un trabajo (bloque 3 del flujo, sin migración)

Un trabajo nuevo se abre con «Recibir» cuando `company_settings.job_intake_mode`
vale `on` (lo lee la app directo, filtrado por `tenant_id`; sin fila, apagado o
sin poder leerlo, abre el formulario completo de antes). No cambia la base: es
el mismo camino de alta con menos preguntas y un paso más al final.

- **El alta.** «Deja» decide los ejes con que se guarda: Bicicleta →
  `workflow_kind = quotation`, `intake_kind = bike` (presupuestar primero, igual
  que antes); Componente → `service` + `component`; Sólo cotiza → `quotation`
  sin objeto, con la solicitud como `subject_notes` si no hay otro detalle;
  Garantía → `warranty` con su trabajo original. El documento inicial no se
  elige y «Venta / cobro» no nace aquí. Guarda `create_mechanic_job_v1`, después
  las líneas (`save_mechanic_job_lines_v1`) y el estado, como siempre.
- **El sí del mesón.** Con «Aprobó en el mesón» y al menos una línea, la app
  llama `register_mechanic_job_approval_v1` con canal `in_person` después de
  las líneas y del estado, con una llave propia del alta. El sí abre la puerta
  del presupuesto (`quotation_status = approved`) y el bloque 1 deja el
  trabajo en COMENZAR. Si falla, el trabajo queda recibido y la pantalla lo
  dice; el sí se registra desde la tabla.
- **El aviso.** «Trabajo recibido» lo encola `process_workshop_customer_notices_v1`
  desde `mechanic_job_creations` (cada minuto, doce horas hacia atrás); pasar a
  COMENZAR no lo descarta (`workshop_notice_stale_reason_internal` sólo lo bota
  si el trabajo se entregó o se canceló). Sin celular sale como `no_mobile`:
  «Recibir» lo muestra al elegir al cliente y guarda el teléfono que se escriba
  (`saveClientData`, sólo esa columna, contra la versión leída).
- **Componentes a un toque.** Los tres con más trabajos en el último año
  (`mechanic_jobs.subject_id`, leído por la app con `tenant_id`).
- **Diagnóstico rápido opcional (2026-12-21, en producción y apagado).** Sólo para bicicleta,
  con `quick_review=on`. Al elegir la primera bici se copiaba el pedido de ese
  momento y una corrección posterior podía abrir una tarea equivocada. El
  alta guiada guarda ahora el último valor de «Pide» en cada bici, incluso
  si se borró. Después del alta y de la eventual aprobación en el mesón,
  `offerIntakeQuickReview` ofrece «Hacer ahora» o «Saltar» por las bicis
  del trabajo que devuelve la misma consulta de Hoy. Un pedido directo sigue
  derecho. Saltar o fallar al leer la tarea deja la recepción guardada y
  conserva lo pendiente. El formulario completo mantiene su diseño. En el
  teléfono el ofrecimiento sube desde abajo; en el mesón es un cuadro chico.

### Cómo refleja el taller un sí (regla de dominio, medida en producción)

- Con el sí del cliente, el equipo **mueve el trabajo al estado de partida**
  (COMENZAR). Hasta el 2026-12-07 el presupuesto seguía
  `quotation_status = 'pending'` durante el trabajo y se aprobaba, convertía
  y facturaba en un solo paso al final, porque aprobar congelaba las líneas.
  Desde B1.3 (20261207100000) aprobar no congela: el sí registrado deja el
  presupuesto aprobado y las líneas se siguen editando (ver «La aprobación
  como hecho»). Un trabajo en COMENZAR o más allá sin aprobación registrada
  es lo que cuenta la sombra `mechanic_job_workshop_entries`.
- Los pagos viven en la factura del trabajo (`mechanic_jobs.invoice_id` →
  `sales_invoices`, `sales_payments` con `deleted_at`). Un trabajo sin factura
  todavía no puede recibir un pago: un comprobante que llega antes queda como
  tarea.
- El ERP avisa solo por WhatsApp al recibir, con el presupuesto, cuando la
  bici está lista y al entregar. «Avisarle cuando esté lista» no es una tarea.
- El 96 % de las líneas de los trabajos son productos o servicios del
  catálogo: un adicional acordado por chat casi siempre existe ahí.

### La aprobación como hecho (20261207080000)

Es el bloque B1.1 del plan del ciclo del trabajo. «Aprobado» dejó de ser una
casilla: `mechanic_job_approvals` guarda cada sí del cliente con:
- el canal: `whatsapp_button`, `whatsapp_text`, `in_person`, `phone`,
  `workshop`, `customer_link` o `erp` (desde B1.2);
- el monto aprobado y la foto del trabajo
  (`mechanic_job_quotation_content_snapshot`);
- la prueba (mensaje, tarjeta o nota de Claude) y quién la registró.

Aprobar no mueve el estado ni congela nada. Desde B1.3 (20261207100000) el
sí registrado desde el ERP o por la revisión de Claude deja el presupuesto
`approved` (la puerta de facturar), y deshacer la última aprobación vigente lo
devuelve a `pending`.

- **Comandos.** `register_mechanic_job_approval_internal` lo llaman los
  caminos de la base y no tiene permiso para `authenticated`.
  `register_mechanic_job_approval_v1` es el del ERP: en persona, por teléfono,
  un «aceptado» que leyó la persona o la autorización del taller. El botón de
  WhatsApp y el enlace del cliente sólo entran por sus caminos. Cada
  aprobación deja una línea `approved` en el historial, con el canal y el
  monto.
- **Deshacer.** Una aprobación no se edita (`trg_mechanic_job_approvals_guard`).
  Se deshace una vez con `undo_mechanic_job_approval_v1`, que deja
  `approval_undone` en el historial, y se registra otra.
- **Lectura.** `mechanic_job_approval_states_v1(job_ids)` da la última
  aprobación vigente de cada trabajo contra su total de hoy, con los permisos
  de quien lee.
- **Relleno.** Se rellenaron sólo los sí reales:
  - los 10 del botón de WhatsApp desde el 2026-07-16, con el monto de la
    tarjeta que vio el cliente; tres tarjetas sólo traían el PDF y quedaron
    sin monto;
  - el «aceptado» escrito de PG-00743, que aplicó la revisión de Claude
    (corregido en 20261207083000 con la hora del último mensaje).

  «Aprobar y facturar» no es un sí del cliente y no se rellenó. El relleno
  no abrió la puerta de facturar que B1.3 abre al registrar: dos
  presupuestos con bici que el taller había reabierto antes de B1.3 quedaron
  con el sí anotado y la cotización `pending`, y al cobrarlos la conversión a
  servicio la pedía aprobada sin un toque que lo destrabara.
  20261207131000 abrió esa puerta por `mechanic_job_approval_open_gate_internal`
  en todo presupuesto vigente con un sí anotado y la cotización pendiente
  (PG-00731 y PG-00743), sin anotar otro sí.
- **Los caminos (B1.2, 20261207090000).** Todo lo que aprueba escribe por el
  comando, y la línea `approved` del historial la escribe sólo él
  (`handle_mechanic_job_change` dejó de escribir «Customer approved the
  work», que salía sobre todo al facturar):
  - el botón de WhatsApp (`apply_whatsapp_job_action`) anota `whatsapp_button`
    con el monto de la tarjeta, antes de cerrar la cotización;
  - el enlace del cliente (`respond_to_action_request`) anota `customer_link`;
  - el sí escrito que aplica la revisión de Claude anota `whatsapp_text`, con
    la hora del mensaje, el monto de la última tarjeta anterior y las palabras
    del cliente como nota; deshacer la nota deshace ese hecho; el adicional
    aceptado por escrito (`lines_added`) anota un cambio (`scope = change`)
    con el total de hoy;
  - el «Aprobada» del ERP (`transition_mechanic_job_quotation` sin canal)
    anota `erp` («En el ERP») si ninguna aprobación vigente cubre el total.
    No se llama «En persona»: en 180 días hubo 208 y 126 fueron el paso de
    «Facturar» a menos de 5 segundos de la factura.

  Los caminos de mensajería marcan el trabajo en la transacción
  (`app.mechanic_job_approval_by_caller`) para que la cotización no anote otro
  «En el ERP»; el mismo monto por dos caminos es una sola aprobación; otro
  total es un cambio. Un rechazo no deshace lo ya aprobado: la lectura muestra
  lo aprobado y la diferencia. Si el hecho no se pudo anotar, el sí sigue su
  camino (aviso `mechanic_job_approval_not_recorded`) y el hueco lo cuenta la
  sombra.
- **Aprobar no congela (B1.3, 20261207100000).** Los guardias
  `guard_final_quotation_item_mutation`, `guard_final_service_budget_bike_graph`
  y `guard_canonical_mechanic_job_mode_transition` congelan sólo un
  presupuesto `rejected` o `expired`, que se reabre con motivo. Un presupuesto
  aprobado sigue aceptando líneas, bicis, diagnóstico y totales; la
  aprobación guarda su foto y `mechanic_job_approval_states_v1` muestra la
  diferencia. Facturar como venta ya no rechaza un presupuesto que cambió
  después de aprobarse: pasa, y el evento lo anota
  (`changed_after_approval`). Facturarlo como servicio («Facturar
  presupuesto», evento `converted_to_billable`) seguía rechazándolo en el
  disparador `enrich_mechanic_job_mode_event_snapshot` hasta
  20261212183000: desde ahí pasa igual, con la foto del último sí, su hash y
  `changed_after_approval` en el evento. `mechanic_job_approval_open_gate_internal` y
  `mechanic_job_approval_close_gate_internal` llevan `quotation_status` con el
  hecho; un presupuesto sin líneas no se aprueba, pero el sí queda anotado.
  Un adicional aceptado por escrito (`lines_added`) es un cambio sólo si ya
  hay una aprobación vigente.
- **En la app (B1.4, 1.0.82).** `JobApprovalService` lee las aprobaciones
  vigentes del taller en una sola consulta y registra y deshace por los
  comandos `_v1`; `JobApprovalBlock` las muestra arriba del menú de estado y en
  la sección «Presupuesto» del formulario, y la tabla las pone bajo el estado.
  Registrar o deshacer un sí cambia `quotation_status` en la base, así que la
  tabla y el formulario releen ese trabajo después del comando
  (`BikeshopService.rereadJobAfterApproval`, 2026-12-12): el aviso de la base
  caía en la ventana en que la tabla ignora los suyos.
  `MechanicJob.hasFinalProposalDecision` dejó de contar lo aprobado: sólo un
  presupuesto rechazado o vencido es de sólo lectura.
- **Autor del historial.** `mechanic_job_timeline.created_by` apuntaba a
  `customers` y ninguna de las 11.934 líneas lo usaba; desde 20261207090000
  apunta a `auth.users`. Con la llave vieja, la aprobación que registraba un
  coworker fallaba.
- **La sombra (B0.2).** `mechanic_job_workshop_entries` da la primera entrada
  de cada trabajo al taller, si venía de un presupuesto (`was_quotation`) y la
  aprobación vigente en ese momento. Se lee; no decide nada. Primera medida
  (2026-12-07, seis semanas): de 61 presupuestos que entraron al taller, 54 lo
  hicieron sin una aprobación registrada.
- **El chat con sus trabajos (B2.1, 20261207110000).**
  `conversation_jobs_v1(p_conversation_id)` devuelve en una lectura los
  trabajos de un chat:
  - los vinculados en `conversation_contexts`, en cualquier etapa;
  - los abiertos del cliente del chat que no están vinculados (el
    2026-12-07 eran 4, de un solo cliente).

  El cliente del chat es su vínculo principal; si no, el de
  `whatsapp_conversation_bindings`; si el principal es un trabajo, el de ese
  trabajo. Cada fila trae el número, el estado con su etapa, la bici (marca y
  modelo; si no hay, el sujeto), el cliente y la aprobación vigente. También
  trae el total, lo pagado y el saldo con la regla de la tabla: la factura si
  existe; si no, el total del trabajo, pagado entero sólo con `is_paid`. Es
  `security invoker` y filtra el chat por `user_tenant_id()`: cada tabla
  responde con su RLS. La lee la franja del chat (B2.2).
- **En la app (B2.2, 1.0.83).** `ConversationJobsService` lee
  `conversation_jobs_v1` y `ConversationJobsController` la guarda por chat;
  `ConversationJobStrip` la muestra arriba de `ChatWindow` en los chats con
  clientes. Se relee cuando cambia uno de esos trabajos o su factura
  (`TenantTableChanges`), lo cambie quien lo cambie, y con un mensaje que hable
  de un trabajo. Hasta el 2026-12-31 se leía con todos, y lo que otra persona
  movía no se veía hasta el siguiente. El estado abre el menú de la tabla, que salió de
  `pegas_table_page.dart` a `JobStatusManager` (`job_status_manager.dart`):
  un solo dueño para la tabla y el chat, con los mismos comandos de estado,
  aprobación, presupuesto y repuestos. «Cobrar» abre el pago de la factura y
  «Enviar presupuesto» usa `send_job_quote_v1` con el número del chat. El
  chat del formulario del trabajo no la lleva (`showJobStrip: false`).
  «Vincular chat» lee el nombre del vínculo actual del trabajo o la factura
  mismos cuando no están en lo cargado: deja de mostrar «Trabajo ce919e58».
- **Los hechos en la conversación (B2.3, 20261207120000).**
  `conversation_job_events_v1(p_conversation_id, p_since)` devuelve los hechos
  de los mismos trabajos de `conversation_jobs_v1`: presupuesto enviado
  (`workshop_customer_notices`, `quote_ready` enviado, con el monto de la
  tarjeta), aprobado o cambio aprobado y aprobación deshecha
  (`mechanic_job_approvals`, con canal y monto) y cambio de estado
  (`mechanic_job_timeline`, con el nombre del estado del taller). Los 300 más
  nuevos, en el orden en que pasaron; sólo lee. La app
  (`placeConversationJobEvents`) pone cada uno después del último mensaje que
  llegó antes que él y lo dibuja como una línea centrada
  (`ConversationJobEventLine`): no es un mensaje, el cliente no lo ve y no
  cuenta como no leído. Con más de un trabajo en el chat, la línea dice de
  cuál, y si el hecho es de otro día que el mensaje que lo precede, lleva
  el día. Una aprobación rellenada desde el historial y después deshecha
  (`evidence.backfill` con `undone_at`) fue una reconstrucción equivocada y
  no da línea (20261207121000). Como `workshop_customer_notices` no existe
  en la base local, la función se crea dentro de un guardia y su pgTAP corre
  en la forma de producción.
- **Cada línea frente a la aprobación (B3.1, 20261207130000).**
  `mechanic_job_line_approvals_v1(p_job_id)` compara las líneas con la foto
  de la aprobación vigente más nueva (`snapshot.items`, por id): `approved`
  si está con la misma cantidad, precio y producto; `changed` si está con
  otros (trae lo aprobado); `pending` si entró después; `removed` lo aprobado
  que ya no está, y `declined` lo que no aceptó. Las 11 aprobaciones
  rellenadas desde el historial no tienen foto (`{}`, a propósito: el
  contenido de entonces no se puede reconstruir); ahí manda la hora (`basis
  = time`): lo creado antes del sí, aprobado. Al 2026-12-07 ninguna
  aprobación de producción tenía foto porque todas eran rellenos; la primera
  registrada en vivo la trae (`register_mechanic_job_approval_internal`).
  «No aceptó» (`decline_mechanic_job_line_v1`, interno
  `decline_mechanic_job_line_internal` con canal para el botón de B3.3) saca
  la línea del trabajo y la guarda entera en `mechanic_job_declined_items`,
  con su bici (la de su `job_bike_id`, o la del trabajo), la aprobación
  vigente, el motivo y quién; deja `line_declined` en el historial.
  `restore_mechanic_job_declined_line_v1` la devuelve con su mismo id (en
  General si su bici ya no está en el trabajo) y deja `line_restored`. Los
  dos usan la llave de operación y el `updated_at` visto, y borran e insertan
  por los mismos disparadores del guardado del formulario (totales, factura,
  tareas, ficha y el candado de la factura pagada).
- **Lo que se saca de un trabajo queda en la bici (20261217110000).** Una línea
  que se quitaba de un presupuesto se perdía: nadie la ofrecía cuando la bici
  volvía. Ahora `mechanic_job_declined_items` guarda toda línea que sale, con
  `origin`: `declined` (alguien marcó «No aceptó»), `left` (se quitó, bajó su
  cantidad o se cambió por otro producto), `cancelled` e `history` (las de antes,
  reconstruidas una vez de las versiones enviadas). La deja el disparador
  `zz_mechanic_job_items_keep_what_left`, que nunca frena el guardado: si falla,
  avisa en el registro de la base. No cuenta lo que no es una decisión sobre el
  trabajo: unir dos fichas de producto, una línea en $0, o borrar la bici o el
  trabajo.
  - **Qué sigue pendiente lo decide `bike_pending_work_internal`**, al leer: lo que
    se marcó «No aceptó», lo que iba en un presupuesto enviado, lo aprobado y lo
    que estuvo una hora o más en el trabajo (menos que eso es alguien armándolo).
    Un trabajo cancelado con su presupuesto enviado deja todo pendiente. Deja de
    estarlo si en el mismo trabajo quedó otra línea que hace lo mismo
    (`job_line_same_work_internal`), si se hizo en otro trabajo de esa bici o si
    alguien lo descartó. Bajar la cantidad de una limpieza no deja nada.
  - Cada una trae por qué se proponía, sacado de la hoja de diagnóstico
    (`job_line_sheet_reason_internal`: «Muy gastada», «Piola deshilachada»), y
    el motivo es de esa línea, no de su grupo. El repuesto va al precio de hoy; el
    servicio, a lo que se ofreció si fue más.
  - **El desgaste se dice en palabras, nunca con un porcentaje (20261217140000).**
    `pad_wear_percent` y `chain_wear_percent` casi siempre no son una medición: el
    servicio guiado pregunta «Buen estado / Desgastadas / Crítico» y el formulario
    guarda 25, 60 o 90 (10, 60 u 85 en la cadena) para moverlo en la barra. Desde 60
    en pastillas y 50 en cadena es «Gastada»; desde 75, «Cambio urgente» o «Muy
    gastada». El espesor del disco sí se mide, y va en milímetros.
  - La app lee `bike_pending_work_v1(bicis, trabajo)` y descarta con
    `dismiss_bike_pending_work_v1`, que se deshace. Las aprobaciones por línea y la
    memoria de la bici leen sólo `origin = 'declined'`.
  - Vuelta atrás: `rollback_20261217110000_what_a_job_left_for_later.sql`. Prueba:
    `supabase/tests/what_a_job_left_for_later.sql` (54).
- **Lo que el diagnóstico pide y nadie puso (20261217160000 y 20261217170000).** El
  servicio guiado pregunta cómo están las pastillas, lo guarda en la hoja y no agrega
  ninguna línea, así que salían presupuestos y bicicletas con algo marcado para cambiar
  y sin cobrar. Una sola regla compara la hoja con las líneas:
  - `job_sheet_asks_internal` dice qué pide cada pieza y con qué se resuelve. Un repuesto
    por cambiar pide su repuesto: la mantención no lo trae, ni siquiera la completa. Lo
    demás lo resuelve cualquier línea de esa parte o una mantención completa. Lo sucio, lo
    desviado y lo contaminado no piden repuesto.
  - `job_sheet_gaps_internal` junta los dos lados en una fila y respeta el lado: un par
    atrás no resuelve el de adelante. Una línea escrita a mano cuenta por su nombre. Lo que
    se sacó del trabajo también resuelve, porque ya se ve en «Quedó fuera», salvo que en su
    lugar haya otra que hace lo mismo.
  - **Patines o pastillas** lo dice `job_bike_has_rim_brakes_internal`: lo que el taller le
    puso y, si no, lo anotado en el diagnóstico o la ficha. Si se contradicen, o si lleva de
    los dos, no elige: «Pastillas o patines».
  - El formulario pregunta con lo que se está escribiendo (`job_diagnosis_gaps_v1`) y ofrece
    hasta cinco opciones (`job_diagnosis_gap_options_v1`): lo que calza con la ficha por
    velocidades, aro, disco o tipo de freno, primero lo que alcanza y más se usa. «Hoy» y el
    asistente leen lo guardado (`data.missing`, con `sent` si el presupuesto ya salió).
  - Lo que nadie puso y la bici se llevó queda en lo que le falta, sin precio: base `sheet`
    de `bike_pending_work_internal`, en los trabajos terminados del último año. Vale la
    hoja más nueva que diga algo de esa pieza.
  - **Avisa y no frena nada.** «No hace falta» (`dismiss_job_diagnosis_gap_v1`) lo apaga para
    esa bici mientras el diagnóstico diga lo mismo; queda en `mechanic_job_declined_items`
    con `origin = 'sheet'`, que no es una línea y nadie más lee.
  - Prueba: `supabase/tests/what_the_diagnosis_asks.sql`.
- **Lo que pidió el cliente, en asuntos (20261218160000).** «Pide» se escribe a mano al
  recibir, y para preparar la revisión y el presupuesto desde ahí el ERP tiene que saber
  qué se pidió. `job_request_asks_internal(texto)` lo lee sin IA y devuelve un asunto por
  pieza: la clave de `job_sheet_asks_internal` cuando la hoja la tiene (`pads:brakes`,
  `bearing:hubs`…) o una propia (`tube:tubes`, `axle:hubs`, `build:assembly`), el lado y
  qué se pide (`change`, `service`, `review` o `full`, el diagnóstico completo).
  - Habla como el taller (`docs/wiki/compatibilidad/paginas/palabras-del-taller.md`):
    «pata de cambio» es el cambio trasero, «motor» el pedalier, «cambio trasero» una pieza
    y «cambio de…» un verbo; «freno de disco» es el freno, no el disco.
  - El lado sale de la pieza y, si no, del trozo; lo unido por «y», «,» o «más» conserva el
    del anterior. «Revisión completa de la transmisión» revisa la transmisión; sólo sin
    pieza nombrada es el diagnóstico completo.
  - Medido con todos los pedidos escritos: menos de 2 de cada 100 quedan sin asunto, y
    ninguno nombraba una pieza. Lo que no entiende no lo inventa.
  - Prueba: `supabase/tests/what_the_customer_asked.sql` (34).
- **Lo pedido que ninguna línea resuelve, a la vista (20261218170000 y 20261218190000).**
  `job_request_gaps_internal` compara los asuntos de «Pide» con las líneas, igual que la
  hoja: un cambio lo resuelve la pieza o una línea que la cambia en su lado; una mantención
  o revisión, cualquier línea de esa pieza o una mantención completa (una revisión, además,
  la hoja que ya miró esa pieza); el diagnóstico completo, cualquier servicio.
  - Sale donde ya salen los vacíos de la hoja: en el formulario, con sus opciones y «No
    hace falta»; en «Hoy» y el asistente; y en lo que la bici se llevó sin hacer, contado
    desde el 18-dic para no cargarle a nadie lo de antes. Si la hoja dice algo de la misma
    pieza, el aviso es el de la hoja.
  - **La mano de obra general es el trabajo hecho (20261230140000).** «Mecánica media» no dice de
    qué pieza es, y con ella se cobra instalar lo que trae el cliente. Desde que el trabajo está
    en el taller, cuenta por lo que se pidió cambiar o arreglar; armando el presupuesto, no. Sin
    eso, 12 de 27 avisos de «sin hacer» desde junio eran de cosas hechas.
  - Avisa y no frena nada. Interruptor sin publicar la app: `company_settings`
    `request_gaps` = `off` (`job_request_gaps_on_internal`).
  - Pruebas: `supabase/tests/what_was_asked_and_no_line_has.sql` y
    `supabase/tests/what_was_asked_shows_up.sql`.
- **Lo pedido trae su precio, sin esperar la revisión (20261223190000).**
  `job_diagnosis_gaps_v1` contesta también con el texto que se está escribiendo (`p_request`),
  aunque el trabajo no exista todavía, y dice con qué se resuelve cada asunto:
  - `best`, lo que se agrega de un toque: el servicio que nombra el verbo
    (`asked_intervention_internal`: «regular» no es «mantener»; de los 85 pedidos de servicio que
    se cobraron en 400 días, en 78 fue ése), o el repuesto, sólo si su ficha y la de la bici
    coinciden y alcanza lo que hay.
  - `about`, el precio del medio entre los que se pusieron en un año, cuando hay que elegirlo
    (`part_offer_internal`, 20261223250000). El del más usado erraba el doble: unos pedales salían en
    $30.000 y se cobran a $15.000. Si nadie ha puesto ninguno, no hay precio. Lo de «revisar» tampoco
    trae. Los tres presupuestos usan el mismo.
  - **La medida que escribió el cliente manda (20261230150000).** «Cadena 10 velocidades» y «cámara
    26» viajan en `search` («cadena 10»), así que el precio, las opciones y «Buscar otro» parten de
    ahí y no de la ficha de la bici, que puede no decirlo o estar cambiando. Sin un producto de esa
    medida no se dice un precio. Antes salía el de la más puesta: ≈ $16.000 por una de 10.
  - Reponer un rayo es «Centrado de rueda», como se cobró en 5 de 8, y un centrado puesto lo
    resuelve. Pedir el cambio de una maza ofrece mazas, no su mantención ni sus ejes (`p_change`).
  - **Lo que no se cambia solo trae su servicio (20261223220000 y 20261223230000).** Medido en un
    año: maza y llanta con «Enrayado + centrado» (29 de 29 y 9 de 9), eje con «Mantención de maza»
    (19 de 22), postiza con la regulación de cambios (7 de 7). Lo demás lleva su instalación dentro
    del precio. Al revés, un repuesto no hace el servicio de su grupo: puestas las pastillas, la
    mantención de frenos que se pidió sigue faltando (`part_leaves_service_internal`).
  - **Sin precio, si no lo tiene.** «Cambio de frenos» se cobró de $9.000 a $50.000, una horquilla
    va de $90.000 a $550.000 y una transmisión o un accesorio pueden ser cualquiera: se elige, y ahí
    aparece. Tampoco lo que piden «instalar»: 13 de 30 lo trajo el cliente (20261223260000).
  - **Cuánto acierta** (2026-12-23): en 115 trabajos de un año con todo lo pedido con precio, 52
    quedan a $3.000 de lo cobrado; en «cambio de cámara», 19 de 21. El resto es casi todo lo que se
    encontró después.
  - El asistente lo lee en `job_quote_kinds_v1` como «Lo pidió», junto a la ficha de la bici
    (`bikes`) y lo que quedó de otra visita (`left_before`).
  - De una pieza que se nombra dos veces vale la frase que pide, no la que cuenta qué le pasa:
    «no frena. Mantención de frenos» (20261223210000).
  - Prueba: `supabase/tests/what_they_asked_has_a_price.sql` (75).
- **Dos bicis en un trabajo, y la que sale (20261220081507).** El formulario guarda en
  `mechanic_jobs.client_request` el texto de la primera pestaña, y una bici sin
  `work_requested` usa ése.
  - **De quién es cada pedido** lo dice `job_request_scope_internal`: el mismo texto en
    varias bicis es uno solo. Se revisa una vez, contra las líneas y las hojas de todas las
    que lo llevan y contra lo que se sacó con una que ya no está en el trabajo. En «Hoy» y
    en la historia sale una vez; en el formulario, en cada pestaña que lo lleva, y «No hace
    falta» vale para todas. Con un texto distinto cada una, se comparan por separado.
  - **Lo pendiente se va con la bici.** `bike_pending_work_internal` la encuentra por las
    líneas que se sacaron con ella aunque ya no esté en ese trabajo, y deja de contarla
    como «para después» en los papeles de la que se quedó.
  - **La bici sin trabajo** (`bikes_without_a_job_internal`): salió en un guardado
    (`mechanic_job_line_saves`: qué bicis quedaron y cuántas salieron), el trabajo siguió
    con otra, es del mismo cliente y no está en ninguno desde entonces. Cambiar una por
    otra, o dejar el trabajo sin bici, es corregir cuál era. `agent_today_bikes_internal`
    la muestra en «Hoy» un mes si tenía algo: lo que se le ofreció con su total, o lo que
    pidió el cliente y el trabajo no tiene. «Recibir» abre un trabajo con ella puesta. La
    base no crea el trabajo ni devuelve la bici.
  - Prueba: `supabase/tests/a_bike_that_leaves_its_job.sql`.
- **Diagnóstico rápido de recepción (en producción desde el 2026-12-21, apagado).**
  - La tarea se calcula por `mechanic_job_bikes.id`. `quick_review_progress_internal`
    usa el pedido de la bici o, si falta, el de la cabecera. El intérprete de pedidos
    clasifica piezas sueltas como `review`. Se exige una solicitud de diagnóstico
    para abrir la revisión específica o las siete partes del diagnóstico completo.
    Sin texto se revisan transmisión, frenos, ruedas y neumáticos. Cada pareja exige
    ambos lados.
  - **Los neumáticos no dejan pendiente una revisión** (`20261223140000`): van en `parts`
    y no en `total` ni `missing`, salvo que el cliente haya pedido mirarlos. Una app
    anterior no los sabe mostrar, y la bici quedaría en «Hoy» para siempre. Lo mismo
    vale para cualquier parte que se agregue.
  - **Un freno «Gastado»** es `pad_wear_percent` 60, lo mismo que anota «Configurar», y
    cuenta como mirado sin otro síntoma. Si además frena poco, cambiar las pastillas o
    los patines no espera. Un rayo cortado propone el centrado: así se ha cobrado.
  - La única hoja es `diagnosis_sheet_data`. En cada freno `symptom_keys = ["none"]`
    excluye los síntomas. En `drivetrain`, `shifting_condition = ok` es global y
    `chain_wear_band = below_50` es un intervalo sin medición. Se mantienen las
    escalas históricas de `chain_wear_percent`. Quitar la última respuesta envía
    `{}` con el valor esperado. Una edición sólo de notas conserva la hoja previa.
  - Sólo `company_settings.quick_review = on` habilita los controles, la lectura
    `quick_review_today_v1()` y el paso al borrador. `shop_quick_reviewer` guarda
    el id de empleado, sin depender de la cuenta de quien anota. La lectura
    devuelve pendientes y antigüedad original, sin precios. Hoy agrupa por
    revisor o bajo «Por revisar» y abre la misma bici que el ingreso.
    La captura privada anterior conserva su propio interruptor.
  - `QuickReviewPage` muestra sólo las partes pedidas por la base. En el
    teléfono abre una a la vez. En el mesón usa pestañas verticales, un
    detalle y un resumen al completar la revisión. En Flutter 3.38, el
    `Focus` que recibe las flechas necesita `includeSemantics: false` para
    que cada `tab` sea hija directa de `tabBar` en el lector de pantalla.
  - `QuickReviewSheet` cambia sólo los campos tocados. El controlador
    serializa los guardados parciales por la bandeja del taller mediante
    `save_mechanic_job_lines_v1`, con la versión leída y sin enviar líneas.
    Al reintentar recupera el recibo con la misma llave. Si dos personas
    editaron la hoja se elige entre volver a leerla o conservar las marcas
    propias sobre la última versión. Al apagar la función se bloquean
    escrituras rápidas nuevas, incluso con la página abierta.
  - `job_quote_proposal_internal` guarda por lado el hallazgo y el servicio de
    `quick_review_interventions` del taller. En ausencia de un servicio activo
    con precio, queda por cotizar. Cadena y piñones conservan repuesto y mano
    de obra pendientes. El desajuste trasero propone regulación en esta lectura
    sin activar avisos nuevos en los documentos ni en la hoja habitual.
  - `quick_review_to_quote_v1(job_bike_id, p_remove, p_restore, p_preview)`
    recibe listas de `slot` (p. ej. `brake:brakes:rear`). Con `p_preview = true`
    entrega la hoja, su progreso y la propuesta sin escribir. Pasar vincula
    esa bici al presupuesto pendiente. El campo
    `mechanic_job_items.quick_review_origin` identifica la respuesta. Sólo la
    copia privada en `quick_review_quotes` permite actualizar la línea intacta.
    Se respetan las bajas y los cambios manuales. Cualquier envío del trabajo,
    aprobación, factura o salida de recepción impide sincronizar.
  - `covered` dice qué hallazgos ya resuelve otra línea del trabajo
    (`quick_review_covered_internal`): un servicio de la misma parte y lado, un
    pack, la línea de la revisión que alguien cambió a mano, o el repuesto que
    pide la hoja con la misma regla de vacíos de «Hoy». La pantalla muestra «En
    el presupuesto» y no la vuelve a ofrecer. Sin esto, una bici recibida con
    mantención completa mostraba la regulación con su precio y al pasar no
    agregaba nada, sin decir por qué.
  - Marcar una falla de freno no salta de parte: puede venir otra del mismo
    lado. Lo demás avanza solo a la que falta.
  - Salir no depende de internet. Un guardado sin respuesta se reintenta hasta
    un minuto, y nadie espera eso con un cliente al frente: a los 1,2 s se sale.
    Lo enviado ya está en la bandeja del equipo y lo marcado después se deja
    detrás (`QuickReviewStore.backUp`), con lo que dejará el anterior como
    versión vista (`JobBikeToSave.after`). Sale apenas responde el primero o en
    la vuelta de `WorkshopOutboxResumer`. Sólo se pregunta si se perdería una
    marca. Hasta el 2026-12-21 «Volver» no hacía nada sin conexión.
  - **Encender y apagar:** `company_settings` `quick_review` = `on`, o cualquier
    otro valor para apagarlo. El mapa del taller (`quick_review_interventions`)
    y quien revisa (`shop_quick_reviewer`) ya están cargados. El servicio de
    cada hallazgo salió de contar qué cobró el taller cuando la hoja lo decía:
    una maza con juego termina casi siempre en mantención de maza y una piola
    dura, en mantención de cambio. Cada app lee el interruptor al abrir, y una
    versión anterior a la que lo trae borra «Menos de 0,50» y «Pasan bien» al
    guardar la hoja: se enciende con todos los equipos actualizados.
  - Ensayo del 2026-12-21 con datos reales, deshecho: apagado, «Hoy», los vacíos
    y las hojas dan lo mismo; en la captura en sombra ninguna bici pierde una
    propuesta y unas pocas suman la regulación de cambios. Dos de cada tres
    bicis recibidas en los últimos 60 días habrían pedido revisión.
  - El formulario guarda la hoja antes de las líneas. El disparador diferido
    espera sus bajas y el comando lo ejecuta antes de emitir el recibo. Sin ese
    orden un ensayo devolvía tres líneas cuando quedaban dos. Al recuperar un
    recibo con `quick_review_synced`, se relee el trabajo para que el formulario
    anterior no quite servicios que nunca vio.
  - Migraciones `20261222011000`, `20261222012000` y `20261222013000`.
    Pruebas en `supabase/tests/quick_review_{tasks,quote}.sql`.
- **El presupuesto en sombra: el instrumento (20261218200000).** Antes de que el ERP
  proponga un presupuesto se mide qué podía saber y cuándo. Para cada bici recibida desde
  el 18-dic guarda lo que habría propuesto en tres momentos, con las entradas congeladas
  (`job_quote_proposals`):
  - `reception`, al insertarse la bici (también sin pedido);
  - `before_lines`, con su primera línea, con la hoja de **antes** de esa transacción
    (`job_diagnosis_snapshots`, una foto por transacción mientras no tiene líneas, porque
    `save_mechanic_job_lines_v1` escribe las bicis antes que las líneas) y si el
    diagnóstico fue independiente, simultáneo o no hubo;
  - `first_send`, con la primera versión enviada (`version = 1`, origen `envio`). Las
    líneas reales quedan congeladas en `job_quote_first_sends`.
  - La propuesta son las reglas de vacíos con las líneas vacías. Revisar o el diagnóstico
    completo es una decisión, no una línea. La acción de un servicio del que sólo se sabe
    la parte queda indeterminada.
  - `quote_shadow_week_internal` compara las tres fotos con el mismo primer presupuesto:
    lo resuelto, lo que sobró, lo anticipado, lo que faltó en pesos, frenos y neumáticos
    aparte, y cuántas líneas tenían evidencia anotada antes de la primera.
  - Nunca impide guardar ni enviar: un error queda en `job_quote_capture_failures`.
    Interruptor: `company_settings` `quote_shadow` = `off`. La recuperación de un trabajo
    no lo dispara (cláusula de R-31). Todo es interno, sin pantalla.
  - Prueba: `supabase/tests/the_quote_in_shadow.sql`.
- **Ajustar un presupuesto cuando el cliente duda (20261217180000).** Con «¿se puede dejar
  algo para después?» se contestaba escribiendo el detalle a mano, se borraban las líneas
  en el formulario y se enviaba otro PDF, o nada. Ahora hay una hoja: se apaga lo que
  espera y, en un solo paso, se envía, se anota que ya aprobó o se guarda.
  - **Se baja el alcance, no el precio.** Una línea sale entera, o de a un lado cuando
    viene de a dos (`job_line_sides_internal`: los dos frenos, las dos ruedas). Una
    limpieza «× 3» es una más larga, no tres. Lo que sale queda en lo que le falta a la
    bici, con su lado, como todo lo que sale de un trabajo.
  - `job_quote_lines_internal` es la única que dice cómo se conversa cada línea: el nombre
    corto, el lado, el motivo del diagnóstico y si dejarla es andar con algo peligroso
    (`job_reason_is_safety_internal`). La usan la hoja, el mensaje y el resumen para
    aprobar, que antes nombraba los repuestos como vienen en la caja. Una línea de dos
    lados junta sus motivos («Suena adelante · Frena poco atrás»): la regla de seguridad
    mira cada uno y basta uno peligroso (2026-12-18, `20261218111000`; antes sólo miraba
    el comienzo y el resultado dependía del orden de los lados).
  - `job_quote_adjust_v1` lee: las líneas, lo último que escribió el cliente, el mensaje y
    por dónde sale. Con `p_out` devuelve sólo el mensaje y el total de lo que quedaría; el
    texto lo escribe siempre la base (`job_quote_text_internal`, hasta 1.024 letras).
  - `adjust_job_quote_v1` aplica, con `p_then` en `send`, `approve` (y su canal) o `save`.
    **Es todo o nada:** si no sale o no se puede aprobar, el presupuesto queda como estaba.
    `p_seen` es la huella de lo que se vio: si otra persona lo cambió, no se aplica nada. La
    misma `p_operation_key` es una sola vez. El total que lee el cliente y el que aprueba
    tienen que ser el mismo, o la orden falla.
  - Deja `quote_adjusted` en el historial del trabajo: cuánto era, cuánto quedó y qué espera.
  - **Nada se apaga solo ni se frena.** Sacar los frenos se ve con su aviso, en la hoja y en
    el mensaje del cliente («patines de freno (gastados)»), y sale igual.
  - **Esencial, Recomendado y Completo a un toque (2026-12-22, `20261223090000`).** Con
    `company_settings.quote_kinds` = `on` cada línea trae desde cuál va (`kind`) y la hoja
    muestra los tres montos arriba; elegir uno deja el resto «para después», y de ahí se
    prende o apaga lo que sea. Sin `kind`, o si los tres dan lo mismo, no aparece. La escala
    está en `BIKE_WORKSHOP_MASTER_SCHEMA.md` §7.6.
  - **«Tope» (`20261223110000`).** «Tengo $60.000»: se escribe en la cuarta casilla y queda
    lo que alcanza, en el orden que trae cada línea (`place`). La suma es de la pantalla, así
    que no va a la base por cada cifra. Elegir otro o mover una línea la borra.
  - **Otra marca (`20261223120000`).** Una línea de repuesto trae en `part` los otros de la
    bodega con que se hace lo mismo y lo que costarían ahí (`same_part_options_internal`). En
    `p_out` va como `{"id": línea, "to": producto}`; se comprueba, se cambia y queda en la
    historia («Disco de freno: Shimano → Tanke») en la misma orden. Si ese repuesto se acabó
    mientras se miraba, el mensaje viene sin huella y la hoja se vuelve a leer. Prueba:
    `supabase/tests/the_same_part_for_less.sql`.
  - Prueba: `supabase/tests/the_quote_can_be_adjusted.sql`. Vuelta atrás:
    `rollback_20261217180000_the_quote_can_be_adjusted.sql`.
- **Claude reconoce la duda en el chat y deja el ajuste listo (20261217200000).** La hoja
  servía si alguien se acordaba de abrirla.
  - **Qué es.** «Creo que es muy caro», «¿se puede prescindir de algo?» o «dale, pero sin
    la cadena», con el presupuesto todavía por decidir (`job_quote_open_internal`), es una
    tarea `ajustar` con `payload.paso = adjust_quote`. `dejar` trae las líneas que
    esperarían, por su id; `acepta` dice que ya dio el sí a lo demás. **Un sí a una parte no
    es aprobar el presupuesto.** Si ya está aprobado, sacar algo es una tarea cualquiera y va
    sin líneas: nunca se ofrece sumarlas.
  - **Qué elige dejar.** Lo que nombró el cliente. Si no nombró nada, se queda lo que pidió
    al traer la bici, lo de seguridad y todo lo de los frenos; puede esperar la mantención
    o la limpieza sin un motivo que apure. Para eso la ficha que lee Claude trae en cada
    línea el motivo del diagnóstico y si es de seguridad, sólo mientras está por decidir.
  - **Nada cambia solo, tampoco en `act`.** «Hoy» pone el trabajo con lo urgente, con
    «Ajustar» y en cuánto quedaría; la hoja abre con esas líneas apagadas
    (`job_quote_adjust_v1.proposal`, con su mensaje ya escrito) y una persona envía, anota
    el sí o las vuelve a prender.
  - **Se va sola** (`chat_review_adjust_done_internal`) cuando el presupuesto se decide,
    alguien lo ajusta o lo vuelve a enviar, o esas líneas ya salieron, por el camino que
    sea. Mover el trabajo de estado no es ajustarlo. Una lectura nueva reemplaza a la
    anterior, y al guardar la hoja se pone al día en la misma orden.
  - Una versión de la app que no conoce el paso la muestra como «Responder».
  - Prueba: `supabase/tests/a_quote_that_seems_expensive.sql`. Vuelta atrás:
    `rollback_20261217200000_a_quote_that_seems_expensive.sql`, **después** de volver a
    publicar la función anterior: la base sin esto guardaría lo que propone dejar como un
    adicional.
- **La bici se le nombra al cliente con lo que se sabe (20261217180000).**
  `bike_name_for_customer_internal` quita lo que se anotó para llenar el casillero
  («Genérica», «xxxx», «sin modelo») y lo repetido; si no queda nada, «bicicleta». Un
  servicio de un solo lado dice cuál en el PDF y en el comprobante de entrega.
- **El sí a un cambio, desde el ERP (B3.2, 20261207140000).**
  `register_mechanic_job_approval_v1` anota un cambio (`scope = change`) si
  ya hay una aprobación vigente, y el presupuesto si no. El monto es el
  total de hoy y la foto cubre las líneas de hoy, así que cada línea vuelve a
  quedar aprobada; deshacer el cambio devuelve el mando a la aprobación
  anterior. En la app, el formulario pone arriba de las líneas la barra
  «Aprobado $X · Actual $Y · +$Z» cuando lo de hoy (con lo que se está
  escribiendo) supera lo aprobado, con «Registrar aprobación ▾»; el bloque de
  la aprobación del menú de estado (tabla y chat) ofrece el mismo menú
  cuando hay «+$X sin aprobar». Con cambios sin guardar, registrar el sí
  pide guardar primero: aprobaría lo guardado, no lo que se ve. «Pedir
  aprobación» y «Notificar» llegan con sus plantillas (B3.3).
- **Pedir o contar un cambio por WhatsApp (B3.3, 20261209130000).**
  `request_mechanic_job_change_v1(job, 'approval'|'notice', texto, clave)`
  manda `taller_cambio_aprobacion_v1` («encontramos {{3}}… un valor de
  {{4}}») o `taller_cambio_aviso_v1` («te lo contamos: {{3}}… el total queda
  en {{4}}») en el momento, como un aviso más de `workshop_customer_notices`
  (`change_approval` / `change_notice`, con lo escrito, los montos y las
  líneas por aprobar con su versión en `details`). La misma clave es un solo
  mensaje; lo que no sale vuelve con su motivo y sin plantilla aprobada queda
  anotado sin salir. «Notificar» anota el sí como autorización del taller con
  el aviso de prueba. En el chat, «Sí, háganlo» anota el sí al cambio con el
  total que vio el cliente (`whatsapp_button`) y «No, gracias» deja como no
  aceptadas las líneas nuevas tal como estaban al pedir: una cambiada después
  se queda por aprobar (`apply_whatsapp_job_action`, familia `change`).
  `mechanic_job_change_context_v1(job)` le da a la barra el saludo y la bici
  de la plantilla (la vista previa es el mensaje que sale), el último camino
  con ese cliente (el botón lleno), el pedido sin respuesta y por qué no
  saldría.
- **El stock de cada repuesto (B3.4, 20261207150000 y 20261207151000).**
  `mechanic_job_line_stock_v1(p_job_id)` da, por línea de repuesto de
  catálogo con stock (no servicios ni juegos), el stock de hoy, lo que
  apartan los otros trabajos que siguen adelante con sus números, los
  pedidos web apartados, lo que queda para esta línea y `job_holds` (si este
  trabajo aparta los suyos). Aparta un trabajo abierto (sin factura y fuera
  de «Cerrado») que es un servicio, una garantía o una venta; un presupuesto
  en el taller o para retirar, aunque el sí no esté anotado; o un
  presupuesto con el sí (aprobación vigente o casilla aprobada). Un
  presupuesto rechazado o vencido nunca aparta, y uno pendiente en
  recepción o con el cliente todavía no: la primera versión los contaba, y
  en producción un rechazado de julio le quitaba la única unidad a un
  trabajo de octubre. Se cuenta por trabajo: una línea agregada después del
  sí ya cuenta para los demás. Es una lectura: no escribe en
  `workshop_inventory_commitments`, que cuenta en
  `guard_product_reserved_inventory_balance` y frenaría una venta del mesón,
  y nunca se usó (0 filas al 2026-12-07). Como se calcula, un reemplazo
  suelta el repuesto anterior y toma el nuevo solo. El formulario dice
  «Apartado · stock 6» en una línea que aparta (`jobLineHoldsStock`: la
  aprobada, o una sin aprobación de por medio en un trabajo que sigue
  adelante) con stock para ella, y un aviso si no alcanza («Sin stock»,
  «Stock 1 · también en PG-00744», «Stock 1 · falta 1», «pedido web»); un
  trabajo con factura ya sacó su stock y no se lee. Medido el 2026-12-07:
  15 productos pedidos por trabajos abiertos, 3 con más pedido que stock y 4
  pedidos por dos trabajos.
- **La pausa por repuesto, en sombra (B6.4, 20261207210000).** Las reglas de
  B3.4 tienen un solo dueño: `mechanic_job_holds_parts` (si el trabajo
  aparta) y `product_counts_job_stock` (si el producto es un repuesto con
  stock); `mechanic_job_line_stock_v1` las usa y su lectura no cambió.
  `mechanic_job_parts_waits` guarda una espera abierta por trabajo: se abre
  cuando un trabajo que aparta pide, sumado por producto, más que el stock
  físico menos lo reservado en la web (lo que piden otros trabajos no
  cuenta: mide si la pieza está, no a quién le toca), con quién la abrió
  (`lines`, `approval`, `status`, `job`, `stock`), lo que faltaba y el
  estado de ese momento; se cierra cuando llega el stock (`stock`), cambian
  las líneas (`lines`) o el trabajo deja de apartar (`not_holding`). La mira
  `mechanic_job_parts_wait_evaluate_internal` desde disparadores `zz_` sobre
  las líneas, las aprobaciones, los cambios de estado, la factura o el
  borrado del trabajo y el stock de un producto; una fila de más de 5
  minutos o la restauración de un respaldo no se miran, y ningún error
  frena el guardado. Interruptor `company_settings.job_parts_wait_mode`
  (`job_parts_wait_mode_v1` / `job_parts_wait_set_mode_v1`; sin fila,
  `shadow`); `on` todavía no mueve ningún estado: lo decide la revisión de
  la semana en sombra.
- **El siguiente paso (20261215003000).** Con `job_next_step_mode = 'on'`,
  registrar un sí con alcance `quote` también sigue el paso `approve`: el
  trabajo que todavía no entraba al taller pasa a COMENZAR, y deshacer ese sí
  lo devuelve. Ver «El siguiente paso».

### Modos y qué registra solo (20261203010000)

`company_settings.chat_review_mode`: `act` (registra solo lo claro), `shadow`
(sólo propone) u `off`. Lo cambia `chat_review_set_mode_v1` desde la pantalla;
`chat_review_runtime.enabled` sigue siendo el interruptor general. **Desde el
2026-12-29 cada tipo tiene además su interruptor, y qué se hace solo, con qué
compuerta y cómo se deshace está en
[lo-que-claude-hace-solo.md](lo-que-claude-hace-solo.md).** Lo de cada acción:

- **El sí escrito a un presupuesto**, sólo con seguridad `alta` y con el
  trabajo en un estado de espera (`chat_review_waiting_statuses`, hoy
  ESPERANDO_APROBACION y CONTACTAR). Pasa al estado de partida
  (`chat_review_approved_status`, hoy COMENZAR) por
  `transition_mechanic_job_status` y anota la aprobación (`whatsapp_text`,
  con las palabras del cliente). Desde B1.3 también deja el presupuesto
  aprobado, que ya no congela las líneas. No le escribe al cliente. Un trabajo que no ha partido pero está
  fuera de la lista de espera (DIAGNOSTICO, PENDIENTE) queda «Por revisar» y
  se mueve cuando una persona aplica.
- **La entrega acordada**, con `alta` o `media`, en un trabajo abierto y con
  una fecha que no pasó.
- **Las tareas** quedan propuestas desde el 2026-12-29 (`claude_act_task`; antes
  entraban solas con `alta` o `media`). Aplicadas, van a la bandeja del equipo y
  sin responsable. `payload.tarea_tipo` dice de qué es: `adicional` (con
  `lineas`, cada una con su `sku` si Claude la encontró en el catálogo),
  `pago` (con `monto`) u `otra`. Un adicional o un pago sobre un trabajo ya
  cerrado no entra solo.

Lo demás queda `proposed`. **Cada acción aplicada se deshace**
(`chat_review_actions.before` guarda lo que había): el trabajo vuelve al
estado en que esperaba si nadie lo movió después, la entrega vuelve a la
anterior si nadie la cambió y la tarea se cancela si no se completó.

### El adicional con precio nunca entra solo al trabajo

Queda como tarea con sus líneas, y el mecánico las agrega desde el formulario
del trabajo con «Agregar al trabajo», por el guardado de siempre:

- la línea con `sku` queda como ese producto o servicio del catálogo, con la
  cantidad y el precio acordados en el chat; la que no, como línea libre, y
  el aviso dice cuántas faltan por cambiar;
- al guardar, `chat_review_action_command_v1(…, 'lines_added')` deja la tarea
  hecha. Si era una propuesta que nadie había aceptado (modo `shadow`), guardar
  las líneas la acepta (`proposed` → `applied`) sin crear tarea: hasta el
  20261216170000 había que aceptarla antes en otra pestaña, y el botón
  «Agregar» de «Hoy» abría el trabajo sin la línea;
- si el cliente ya aprobó el presupuesto con el botón, las líneas están
  cerradas: el botón es «Reabrir y agregar» (`reopen_for_lines`, por
  `transition_mechanic_job_quotation` con la cita como motivo) y, al guardar,
  el presupuesto vuelve a quedar aprobado.

### Terminar sin lo que aceptó se pregunta antes (`20261231219000`)

Hasta el 2026-12-30 nada miraba esa propuesta al terminar la bici: la factura salía sin lo aceptado. El
plan de cada trabajo (`job_move_plans_internal_v1`) trae `accepted` si hay una con líneas o con un cambio
de precio sin agregar: su id, qué es y cuánto suma. El paso común (`runJobMove`) la ofrece antes de dejar
la bici en FINALIZADO o ENTREGADO, desde la tabla, la ficha, el chat o «Hoy» (`JobAcceptedQuestion`):

- **«Agregarlo»** abre sus líneas con lo acordado ya puesto (`?tab=products&claude=<propuesta>`); si al
  volver quedó agregado, el trabajo se termina solo. Si no, no se mueve.
- **«Terminar sin agregarlo»** (o «Entregar») sigue igual y la propuesta queda en «Hoy». No detiene a
  nadie, y cerrar el recuadro no hace nada.

Va fuera de `missing`: una app anterior mostraría «Revisar» por una clave que no conoce. Interruptor:
`company_settings.job_accepted_mode` = `on`; sin fila, apagado. En 30 días hubo seis: dos se agregaron,
tres se descartaron y una seguía pendiente, en una bici por terminar. Prueba:
`supabase/tests/what_was_accepted_goes_in_first.sql` y `test/widgets/job_table_next_step_runner_test.dart`.

### Lo que Claude sabe al empezar (20261203030000)

`redeem_chat_review` entrega, junto a los últimos 60 mensajes (cada uno con
quién lo escribió: el cliente, una persona del equipo por su nombre o «el
ERP, automático»):

- **`trabajos`**: la ficha de cada trabajo del cliente abierto o cerrado en
  21 días (hasta 6), de `chat_review_job_card_internal`. Es lo que vería
  quien abre el trabajo: estado y desde cuándo, bici, mecánico, pedido,
  diagnóstico, plazo, líneas con la hora en que entraron, **cobro** (factura,
  total, pagado, saldo y cada pago con hora y medio), historia del
  presupuesto y de los estados con quién y cuándo, avisos automáticos que
  salieron, garantía y repuestos por conseguir.
- **`taller`**: estado de partida, estados de espera, todos los estados y los
  avisos automáticos.
- **`cliente`**: desde cuándo, cuántos trabajos, cuánto debe, pedidos web y
  cotizaciones a pedido.
- **`tareas`**: las abiertas y las cerradas en 14 días, con quién las dejó.
- **`propuestas_previas`**, con `por_que_no` cuando se descartaron.

### Lo que puede consultar mientras revisa

`chat_review_lookup(p_review_id, p_tool, p_args)`: sólo lectura, sólo
`service_role`, sólo con esa revisión en curso (`running`, con el arriendo
vigente) y sólo del taller de esa revisión, que sale de la revisión y no de
un argumento.

| Consulta | Devuelve |
|---|---|
| `ver_trabajo {numero}` | La ficha de cualquier trabajo del taller, con su cliente y si es el del chat |
| `ver_cliente {}` | Bicis, trabajos con su cobro, compras en tienda, pedidos web y cotizaciones |
| `buscar_catalogo {texto}` | Hasta 8 productos o servicios con precio y stock |
| `ver_adjunto {mensaje_id}` | Una foto o un PDF de **esa** conversación (comprobantes de transferencia) |
| `ver_mensajes_anteriores {antes_de_n}` | Mensajes más viejos que los 60 del contexto |

La función `chat-review` corre un ciclo de herramientas de hasta 5 rondas y
110 segundos, con hasta 3 adjuntos de 4 MB del bucket `chat-attachments`, y
termina con salida estructurada. Si se le acaban las rondas, la revisión
falla con `demasiadas_consultas` y se reintenta.

### La base vuelve a comprobar («la regla va en la base»)

Aunque Claude se equivoque, `chat_review_settle_action_internal` mira el ERP
antes de guardar, antes de aplicar y cada vez que alguien abre la pantalla o
las notas. Lo que ya está hecho queda `skipped` con su motivo en
`result.skip_reason`:

| Motivo | Cuándo |
|---|---|
| `already_started` | El sí de un trabajo que ya partió y no está en espera |
| `already_approved` | El sí ya estaba registrado y no hay nada que mover |
| `job_closed` / `job_gone` | Trabajo cancelado, cerrado o borrado |
| `same_deadline` / `expired` | La entrega ya es ésa, o la fecha ya pasó |
| `already_paid` | La factura quedó sin saldo, o hay un pago de ese monto desde 12 h antes del mensaje |
| `already_added` | Cada línea propuesta ya está en el trabajo con el mismo precio, agregada desde una hora antes del mensaje; o la línea que cambiaba de precio ya lo tiene, lo haya puesto quien sea |
| `changed_since` | La línea que cambiaba de precio ya no cuesta lo que costaba al leer el chat, o ya no está: lo decidió una persona (`20261217050000`) |
| `already_moved` | El paso que decía el chat ya se ve en la tabla, o alguien movió el trabajo después de lo que Claude leyó |
| `already_ordered` | «Ya se pidió», y ese repuesto ya no está por pedir: lo trajo un pedido, o alguien lo anotó |
| `answered` | Tarea de contestar: una persona del taller escribió en ese chat después de lo que Claude leyó |
| `quote_sent` | Tarea de mandar el presupuesto: salió una versión, o alguien adjuntó el PDF, después |
| `job_delivered` | Cualquiera de esas dos, y la bici se entregó después |
| `superseded` | Claude leyó después algo que lo reemplaza (la sección que sigue) |

Una tarea que Claude ya dejó **se cierra sola** cuando el ERP muestra que
alguien lo hizo (`result.closed_reason`); la agenda lo revisa cada 5 minutos
(`chat_review_settle_internal`). La pantalla la muestra como «Pago
registrado», con las líneas agregadas o como «Tarea hecha».

**Claude cierra lo que abre (20261216080000).** Hasta ese día sólo se
cerraban solas las de un pago o un adicional: de 14 tareas abiertas, 11 ya
estaban contestadas, y una vieja tapaba lo nuevo (un cliente volvió a
preguntar y Claude no avisó porque «ya la cubre la tarea pendiente»). Ahora:

- Con qué se cierra lo dice el primer verbo del título
  (`chat_review_task_closes_with_internal`): responder, confirmar, contactar o
  aclarar → una respuesta; armar, mandar o rehacer **el presupuesto** → que
  salga. Lo demás («avisar cuando llegue», «corregir la ficha», una tarea que
  pide dos cosas) espera a una persona. **Un reclamo o una garantía también,
  aunque alguien haya escrito**: contestarlo no es resolverlo.
- Cuenta lo que pasó **después de lo que Claude leyó** (`chat_reviews.
  to_sequence` y la hora de la revisión), no después del mensaje citado. El
  ensayo con los datos reales lo mostró: con la hora de la cita, el «nos
  vemos» de una conversación de diez días antes daba por hecho el seguimiento
  de un reclamo. Un mensaje que no llegó (`failed`) no contesta nada.
- Si una persona reabre la tarea, no se vuelve a cerrar.
- La instrucción de Claude (`_shared/chat_review.ts`) dice lo mismo: una
  tarea cerrada cubre lo que ya se contestó, no lo que el cliente escribió
  después, y cada tarea pide una sola cosa.

### Qué es repetido y qué reemplaza a qué (2026-12-29, `20261231127000`)

**Repetido es lo mismo, sin nada nuevo detrás.** Hasta ese día `finish_chat_review`
botaba lo que tuviera el mismo tipo, trabajo y paso que una propuesta anterior y un
mensaje en común. Un adicional cita siempre la oferta del taller, la misma que ya
había citado la pregunta «¿cuánto sale?»: el sí a un adicional se botó, y «Hoy»
siguió pidiendo terminar la bici, que es facturar sin él y avisarle al cliente que
pase a retirarla. En 45 días botó cinco cosas en 258 lecturas, y las cinco eran
nuevas. pgTAP `supabase/tests/a_new_yes_is_not_a_repeat.sql`.

- `chat_review_repeats_internal` dice a cuál repite: mismo tipo, trabajo, paso,
  clase de tarea y líneas (el mismo total y alguna palabra en común), con un mensaje
  en común, y **ningún mensaje que la sostiene llegó después de aquella lectura**
  (`chat_reviews.to_sequence`).
- **Se mira el último mensaje, no la cita.** En los adicionales la cita es el precio
  que escribió el taller (cinco de cinco), no el «ya, dale» del cliente: compararla
  volvería a perder el sí.
- Un «gracias» a secas no cuenta como mensaje nuevo (`chat_only_thanks_internal`).
  «Ok, gracias» y un pulgar arriba sí: pueden ser un sí.
- **Lo que alguien deshizo vuelve sólo con un mensaje nuevo, y preguntando**: Claude
  no lo hace solo (`ya_se_deshizo`).
- Lo que se bota queda en `chat_reviews.usage.botadas`: qué era, de qué trabajo, qué
  citaba y a cuál repite. También lo que venía incompleto. Antes sólo quedaba la
  cuenta, y hubo que deducir con qué había chocado.
- **Vale lo último.** Un adicional aceptado después de «está lista» reemplaza a
  «Marcar terminada»; un paso, un sí o una fecha dichos de nuevo, a su propuesta
  anterior. Reemplazada es `skipped` con `superseded` y `superseded_by`: sigue en la
  historia. Dos tareas sin paso no se reemplazan, porque pueden pedir dos cosas, y un
  adicional que es sólo una sospecha («baja») tampoco reemplaza. Si el adicional se
  descarta, la bici sigue en la lista con su paso de siempre.
- **No depende de que Claude alcance a leer.** Lo que el cliente escribió después de
  la lectura va en la fila de «Hoy» (`said.after`, y entre sus mensajes): deja de
  decir «Falta en la tabla» y dice «Por confirmar». El botón es el mismo: avisa,
  no frena.
- **Volver a leer desde una lectura que perdió algo**: `dispatch_chat_reviews(array[…],
  true, true)` y, en la misma transacción, el `from_sequence` de la lectura nueva igual
  al de la que lo perdió. Sin ese cambio lee desde el principio.

### El chat va adelante de la tabla (2026-12-16, `20261217040000`)

Quien trabaja le escribe primero al cliente y después, si se acuerda, mueve el
trabajo. Ese día un mecánico escribió «terminé el servicio» y que una línea
subía de precio; la tabla decía «Pendiente» y «Hoy» pedía diagnosticarla. pgTAP
`supabase/tests/the_table_follows_the_chat.sql`.

- **Dos tipos nuevos de tarea.** `estado` trae en `payload.paso` el paso que el
  chat ya dice (`finish`, `decline`, `start`, `missing_part`, `pause`,
  `deliver`), con los códigos de `mechanic_job_next_steps_v1`. `cambio` trae en
  `payload.cambios` la línea que cambia de precio: qué línea es (`linea`), cuánto
  costaba (`antes`) y cuánto cuesta. Nunca va en `lineas`: agregarla la cobraría
  dos veces.
- **Un precio nunca se mueve solo**: queda el botón, y lo aprieta una persona. Los
  pasos «terminar» y «empezar» sí, desde el 2026-12-29, con su compuerta
  ([lo-que-claude-hace-solo.md](lo-que-claude-hace-solo.md)); los demás pasos
  quedan con su botón.
- **El paso cuenta sólo si falta** (`chat_review_step_pending_internal`) y nadie
  movió el trabajo desde que Claude leyó.
- **También se lee lo que escribe el taller** cuando ese cliente tiene un trabajo
  abierto (`dispatch_chat_reviews`); antes sólo lo que escribía el cliente. Un
  aviso automático no cuenta. Son unas dos lecturas más al día.
- **La cita la firma quien la escribió** (`chat_review_quoted_message_internal`).
  Una propuesta se apoya en varios mensajes y se firmaba con el último: 11 de 28
  tareas mostraban las palabras del mecánico con el nombre del cliente.
- Un tercer tipo, `ajustar`, es para quien encontró caro el presupuesto
  (20261217200000): está en «Claude reconoce la duda en el chat y deja el ajuste
  listo».

### «Ya se pidió» (2026-12-31, `20261231710000`)

El taller le cuenta al cliente que ya hizo el pedido y nadie lo anota en el trabajo. Es un
paso más de la tarea `estado` (`ya_se_pidio`, `part_ordered` en `payload.paso`), y es el único
que **no mueve la tabla y no se hace nunca solo**: confirmarlo anota el repuesto como pedido
(`job-parts-contract.md`).

- **La base lo une a un repuesto que falta** (`chat_part_ordered_read_internal`) o lo bota,
  con su motivo en `usage.botadas`: `sin_repuesto`, `no_lo_dijo_el_taller`, `dudosa`,
  `apagada`. Con dos piezas que calzan igual no adivina. **Sin trabajo también se bota**: el
  ensayo con chats de verdad mostró que quedaba como una tarea suelta que no anota nada.
- **El proveedor, sólo si su nombre está en el mensaje**, y la fecha, sólo si está por venir.
- Uno nuevo reemplaza al anterior sólo si nombra todo lo que nombraba: «y el piñón también»
  no borra que ya se pidió la cadena.
- **Medido el 2026-12-31 con 60 días de chats:** uno solo lo decía de verdad, y es el que
  se propone. Ocho parecidos («lo tendría que pedir», «falta un abono», «cómprala tú», «no
  me queda») no tienen que proponer nada: aunque Claude se equivoque en todos, la base bota
  siete, y el que queda es ese mismo cliente antes de pedirlo. Eso lo decide la instrucción,
  y se mide en el examen.
- **Pasó su examen el 2026-12-31:** 74 de 74, los 25 nuevos y los 49 de siempre (dos de ésos
  antes fallaban). Desde ese día es la instrucción de siempre y el interruptor está en `on`.
  Ocho de los nuevos quedaron en el examen para los cambios que vengan.

### El examen de la lectura de los chats (2026-12-17, `20261217190000`)

La instrucción que lee los chats es larga, y cambiarla para un caso puede echar a
perder otro. **No se cambia la instrucción (`_shared/chat_review.ts`) ni el modelo
sin correr el examen.** El cambio se escribe en `chatReviewNextSystemPrompt` y se
publica así: sólo la leen los casos que traen `"instruccion": "siguiente"` en su
contexto. Cuando pasa, reemplaza a `chatReviewSystemPrompt` y se saca la clave de
los casos. Desde el 2026-12-31 va como la lista de lo que cambia (`chatReviewNextEdits`),
para leer sólo eso, y con su propio formato de salida (`chatReviewNextOutputSchema`): un paso
nuevo no se puede contestar con el de siempre.

- `chat_review_cases` guarda lo que Claude habría recibido ese día (`context`), lo
  que tenía que dejar (`debe`) y lo que no (`nunca`). Son conversaciones de
  clientes: no salen de la base ni se copian a una prueba.
- `replay_chat_review_cases(tenant, ids)` lo corre por la misma función de siempre y
  `chat_review_exam_internal(tenant, desde)` da las notas. Una corrida no es una
  revisión: tiene su tabla (`chat_review_case_runs`), no toca trabajos ni cuenta como
  haber leído ese chat. El gasto sí se cuenta en el crédito.
- **De a trece.** Los veintiséis juntos pasan el límite por minuto de la API y uno
  vuelve con `limite`, que no es una mala respuesta.
- La primera vez, la instrucción vieja acertó 14 y la nueva, 26. Un caso real que
  salga mal entra como pregunta nueva antes de corregir el texto.
- Lo que hubo que escribir para pasarlo: sin decir que los frenos se quedan siempre,
  proponía dejar las piolas porque nadie les anotó un motivo; y objetaba si una pieza
  servía, que es algo que ya vio el mecánico.

Prueba: `supabase/tests/chat_review_exam.sql`.

### Lo pendiente se vuelve a mirar (2026-12-16, `20261217020000`)

Las reglas de arriba cierran lo que se puede probar con un dato exacto. Lo demás
—«corregir la ficha», «avisar cuando llegue la llave», una tarea escrita por una
persona— quedaba abierto aunque ya se hubiera hecho por otro lado. Medido ese
día: una tarea llevaba doce días abierta y la ficha se había corregido a los
diez minutos.

- **Cuándo.** Cada 5 minutos, de 9 a 21, y sólo si algo se movió en lo que toca
  a ese pendiente: el trabajo, sus líneas, la ficha, el chat, la factura o una
  compra (`agent_open_moved_internal`). Sin movimiento no se gasta nada.
- **Con qué.** Claude Haiku recibe los pendientes de un cliente o de un trabajo y
  los hechos del ERP desde que quedaron (`agent_open_facts_internal`), y por cada
  uno contesta `done`, `gone` u `open`, con el hecho que lo prueba.
- **Qué hace** (`agent_open_apply_internal`): cierra sólo lo que dejó Claude, sólo
  con una prueba posterior, y nunca un reclamo, una garantía ni algo que alguien
  reabrió. Una tarea escrita por una persona no se toca: «Hoy» la trae como
  «Parece hecha», con el dato, y se termina con un toque (`20261217050000`).
- **Se puede deshacer:** sale en «Hecho hoy» con su prueba y «Volver a abrir»
  (`agent_open_reopen_v1`). Lo reabierto no se vuelve a cerrar solo.
- **Interruptor:** `company_settings.agent_open_checks_mode` (`off`, `shadow`,
  `on`; sin fila, sombra).
- **El examen** (`20261217030000`, `agent_open_cases`): casos sacados de lo que
  pasó de verdad, con su respuesta correcta. `replay_agent_open_cases` los corre
  sin tocar nada y `agent_open_exam_internal` da las notas. **Antes de cambiar la
  instrucción o el modelo se corre tres veces; un solo cierre falso la devuelve a
  sombra.** Lo que una persona reabre entra solo. Los casos traen conversaciones
  de clientes: no salen de la base.

Trampas que costaron una vuelta cada una: mandarle el detalle de la tarea hacía
que pidiera cada palabra de ese detalle y no diera nada por hecho (va sólo el
título y la cita); «la bicicleta ya se entregó» no prueba que se le haya
preguntado algo al cliente; y un vencimiento que pasó no prueba nada.

### Dónde se ve

Registro completo en `docs/architecture/canonical-ui-surfaces.md` («Claude en
los chats»). En corto: la pestaña «Claude en los chats» del Asistente IA, en
la barra derecha (desde el 2026-12-10 la entrada de todos los días; la página
`/taller/claude` es la misma lista a lo ancho), una nota bajo el mensaje que prueba cada cosa en el chat, y en el formulario del
trabajo la nota de la entrega, la del sí y el bloque de líneas del adicional.
El aviso de la campana abre el trabajo cuando todo lo que trae es de uno solo
(20261203040000); si no, la lista. «Ya se pidió» se ve además en el panel de repuestos y
en su fila de «Hoy», y no abre otra.

### Bordes que ya costaron algo

- **La primera lectura parte en las últimas dos semanas (20261203050000).**
  Una conversación que Claude nunca leyó se despachaba desde su primer
  mensaje. En `act` eso habría convertido en tareas cosas de hace meses al
  enlazar un chat antiguo a un cliente. Lo anterior viaja como contexto;
  releer desde el principio es a mano (`p_restart`), chat por chat.
- **Medido con los chats del 2026-12-02:** la sombra dejó 13 propuestas y 6
  sobraban (un pago registrado, tres sí de trabajos ya partidos, un «avisar
  cuando esté lista» y un trabajo de prueba). Con la ficha, las consultas y
  la comprobación de la base, los mismos chats dejan 4 y ninguna sobra.
- **Costo:** entre US$0,04 y US$0,09 por revisión; con unas 7 al día son
  US$10 a US$13 al mes. El tope de US$60 del espacio de trabajo lo cuenta todo
  el ERP (asistente, chats y tareas), y la página lo compara con eso desde el
  2026-12-05; un tope alcanzado queda como `tope_mensual` y se dice a la
  primera.
- **Lo que no hace:** no le escribe al cliente, no registra pagos, no agrega
  líneas ni cierra presupuestos. Un adicional acordado sobre un trabajo ya
  entregado queda para una persona.

## Claude responde fuera de horario (2026-12-11)

El dueño: «cuando se reciban mensajes fuera del horario del taller, que claude
responda… recién llegó un mensaje de una persona preguntando si mañana
abrimos, o muchas veces nos preguntan por instagram». Migraciones
`20261211234457` (la base), `20261211234846` (lo que enseñó el ensayo),
`20261211235327` (nombres de la ficha) y `20261212001106` (productos con
precio y stock); función `chat-after-hours`.

- **Cuándo.** Un mensaje entrante de WhatsApp o Instagram despierta la
  pasada de cada minuto (`work_wake_after_hours`, trabajador
  `chat_after_hours`, sin agenda nueva). Responde si el taller está cerrado
  según su calendario real —horario de la semana, «Días cerrados» y feriados
  (R-48, `workshop_open_periods_internal`)— y el cliente lleva 2 minutos sin
  escribir (`chat_after_hours_runtime.quiet_minutes`). Una vez por
  conversación y por cierre (`closed_from`); un toque de botón no cuenta (lo
  contesta el ERP), ni lo que mandó el propio ERP.
- **Con qué.** Boleto de un solo uso (`redeem_chat_after_hours`): los mensajes
  del cierre, el horario con cuándo abre y las horas permitidas, la
  dirección, la bici del cliente si tiene un trabajo, y una sola consulta,
  `buscar_catalogo` (productos, no servicios; hasta 6). Claude devuelve
  `{tipo, responder, respuesta, por_que}`; sin plan B si se niega: no
  responde.
- **Controles de la base antes de que salga** (`chat_after_hours_check_internal`):
  ningún nombre de proveedor (`supplier_words_v1`), sólo enlaces del taller,
  cada `$precio` visto en el catálogo de esa respuesta y cada hora (`10:30`,
  `10.30 hrs`) dentro de las del horario. Lo que no pasa queda «Detenida» con
  su texto, para verlo.
- **Dice que es automática** (2027-01-01). Lo que Claude manda solo, de noche o de día, termina con la
  línea «Respuesta automática». La pone la función (`signChatAfterHours`), no el modelo, para que nunca
  falte; el borrador que manda una persona no la lleva. Hasta ese día la instrucción le prohibía
  decirlo, y el criterio del SERNAC para el uso de IA con consumidores (Resolución Exenta 33, enero de
  2022) pide [informar si se está hablando con un sistema y no con una
  persona](https://www.garrigues.com/es_ES/noticia/chile-sernac-publica-circular-proteccion-consumidores-frente-riesgos-inteligencia-artificial).
  Va al final y corta: en un [experimento con 6.200 clientes por
  teléfono](https://econpapers.repec.org/RePEc:inm:ormksc:v:38:y:2019:i:6:p:937-947), avisarlo antes de
  partir bajó las compras casi 80 % y decirlo después lo atenuaba. Si preguntan si contesta una persona,
  Claude no lo niega. Y siempre hay paso a una persona, que es lo que [WhatsApp exige a quien
  automatiza](https://whatsappbusiness.com/policy/).
- **Modo** (`company_settings.chat_after_hours_mode`, lo cambia
  `chat_after_hours_set_mode_v1`): `off`, `shadow` (guarda lo que habría
  respondido; así parte cada taller con WhatsApp o Instagram) u `on`.
  `chat_after_hours_runtime.enabled` es el interruptor general. **Prenderlo
  es decisión del dueño**: quien elige «Responde» queda como la cuenta con
  que sale (`chat_after_hours_actor`).
- **Al mandar, se vuelve a mirar todo:** sigue cerrado y es el mismo cierre,
  nadie del equipo contestó después del cierre, y la ventana de 24 h de Meta
  sigue abierta. WhatsApp sale por la bandeja (`enqueue_whatsapp_message_v1`,
  `source = claude_after_hours`); Instagram por
  `begin_meta_outbound_send`, con el envío compartido de `meta-send`
  (`_shared/meta_send_delivery.ts`). La clave `after-hours:<id>` lo hace
  idempotente y el chat lo firma «Claude»
  (`isClaudeAfterHoursReply`).
- **Dónde se ve:** la pestaña «Respuestas» de «Claude en los chats»
  (`ChatAfterHoursLane`): cada caso con los mensajes del cliente, la
  respuesta y el porqué, con lo enviado aparte de lo que sólo se propuso.
  Cuándo responde es una línea que se abre y trae los modos, el horario y lo
  gastado en el mes (2026-12-29; cómo se ve, en su fila de
  `canonical-ui-surfaces.md`).
- **Medido (2026-12-11, 25 casos reales de 60 días):** US$0,022 a US$0,032
  por respuesta y 5 a 8 s; al ritmo de hoy (menos de un chat por noche) no
  llega a US$1 al mes. Seis casos no necesitaban respuesta y Claude no
  respondió.
- **Bordes que enseñó el ensayo:** «1.75-2.40» de una cámara se leía como la
  hora 2:40 (las horas se buscan con dos puntos o «hrs»); nombraba números
  de trabajo; decía «no podemos escuchar audios»; saludaba con el nombre de
  usuario de Instagram (en Instagram no usa el nombre); contestaba el botón
  «Aprobar presupuesto» (ya lo contesta el ERP); y su porqué venía en primera
  persona con nombres de campos. Todo eso quedó en la instrucción o en la
  base.

## Lo que nadie contestó, también de día (2026-12-23, R-185)

Migraciones `20261223280000`, `20261223290000` y `20261223300000`; la misma función
`chat-after-hours`. Prueba: `supabase/tests/the_question_nobody_answered.sql` (59).

- **Lo que se midió (60 días).** En horario, 10 de 18 preguntas por Instagram no las contestó
  nadie y, pasada la primera media hora, casi nunca llega respuesta. Contar «lo que no tiene
  respuesta» engaña: de 59 mensajes sin contestar, unos 8 preguntaban algo; el resto era «voy» o
  «gracias». De noche, 6 de 10 respuestas eran «eso se lo dice el equipo», y lo que más
  preguntaban era por su bici.
- **Con el taller abierto** (`company_settings.chat_cover_mode`, aparte del de noche y con los
  mismos tres modos; parte en sombra y **en Viñabike responde desde el 31-dic-2026**, después de
  leer una por una las seis que propuso en nueve días): Instagram a los 15 minutos y WhatsApp a los 45
  (`chat_after_hours_runtime.wait_*_minutes`), contados desde la primera pregunta sin contestar o
  desde que abrió, y dos minutos después de lo último que escribió. Mandar el presupuesto desde el
  trabajo cuenta como contestar; un aviso automático no. En la tabla, `while_open`, y
  `closed_from` es desde cuándo espera.
- **De día no avisa que alguien va a responder:** si no tiene ningún dato que dar, no manda nada
  (`para_el_equipo`) y sigue en «Hoy».
- **Un solo pendiente entre turnos:** lo que quedó sin contestar en los últimos 45 minutos lo toma
  la respuesta de noche, sólo con el modo de día en «Responde».
- **En qué va su bici** (`job_progress_for_customer_internal`): la base entrega la frase autorizada
  por el estado registrado y Claude sólo la dice. Sólo por WhatsApp, con el chat de un único cliente.
  Nunca un plazo (5 de 125 bicis lo tenían anotado, y 3 de 4 se pasaron) ni un monto; sin frase si
  lleva 14 días quieta o está en pausa. Antes de guardar, la base rechaza un estado que no sea el
  registrado (`estado_no_verificado`) y, si el trabajo cambió mientras escribía, vuelve a preguntar.
- **La deuda no se pierde** (`owes`, campo `queda_para_el_equipo`): contestar una parte ya no saca la
  pregunta de «Hoy». Si a la frase de la bici le falta decir para cuándo, lo marca la base aunque
  Claude no lo haga. Antes, a un cliente se le dijo «ahí le respondemos» y nadie le escribió más.
- **Lo que contesta cierra su propia tarea** (R-396, 2026-12-31): si la lectura del chat había dejado
  «Responder…» y después contestó Claude sin deber nada, esa tarea se cierra como si hubiera contestado una
  persona. Con `owes`, tipo `persona` o un envío que rebotó, sigue abierta.
- **También sabe** los servicios que publica la tienda con su precio («el de su bicicleta se confirma
  al verla») y con qué se puede pagar, leído de los pagos de cuatro meses.
- **Se ensaya con momentos pasados:** `chat_after_hours_replay_v1(chat, hora)` funciona abierto o
  cerrado y usa el estado que tenía la bici entonces. Los 36 casos de noche se volvieron a contestar
  antes de darlo por bueno, y eso mostró una regla mía que callaba ante «el lunes paso por ella».

## Claude revisa los chats del taller (2026-12-02)

El dueño: «los trabajadores… a veces no están ni ahí con ponerlo en la tabla,
son flojos, se les olvida». El «dale» escrito, el plazo prometido y el
adicional con precio quedan sólo en el WhatsApp. Claude lee cada conversación
que se calmó y propone lo que falta registrar, con la cita y el mensaje que lo
prueban. **En sombra todavía no cambia nada del ERP.** Aplicar llega con su
deshacer y con el diseño de dónde se ve.

- **Flujo (20261202230000).** La agenda `vinabike_chat_reviews` corre cada
  5 minutos. Con el interruptor encendido, `dispatch_chat_reviews()` toma, de
  9 a 21 h de Chile, las conversaciones de WhatsApp ligadas a un cliente con
  mensajes nuevos del cliente y 10 minutos de calma.

  **Lo que mueve la tabla no espera (20261231810000).** Un sí con un
  presupuesto esperando, o «ya está lista» escrito por el taller, se leen con
  un minuto de calma, en la pasada de cada minuto (`chat_moves`). Con los diez
  más la vuelta de cada cinco, Claude llegaba después de que alguien ya lo
  había movido a mano.

  Por cada una deja un boleto de un solo uso: `chat_reviews` guarda sólo el
  hash y hasta qué mensaje lee. La función `chat-review` lo canjea con
  `redeem_chat_review` y recibe el contexto:
  - los últimos 60 mensajes;
  - los trabajos del cliente abiertos o cerrados en 14 días, con sus líneas,
    total, plazo y estado del presupuesto;
  - sus tareas abiertas;
  - lo ya propuesto.

  Claude Opus 5.5 contesta con salida estructurada.
  `finish_chat_review` descarta toda acción cuya prueba no sea un mensaje
  leído de esa conversación o cuyo trabajo no sea de ese cliente.
- **Tres acciones:** `quote_approval` (aprobación escrita de un presupuesto
  en ESPERANDO_APROBACION), `deadline` (plazo prometido por el taller o
  acordado) y `task` (adicional con precio, promesa, pregunta sin responder o
  aprobación dudosa). Quedan en `chat_review_actions` como `proposed`.
- **Interruptores.** `chat_review_runtime.enabled` es el general y nace
  apagado. `company_settings.chat_review_mode = shadow` es el de cada taller.
  Forzar una revisión a mano (`dispatch_chat_reviews(array[...], true)`) se
  salta los dos y el horario, nunca el boleto.
- **Si Claude no responde**, la revisión queda `failed` con su código en
  `chat_reviews.error_code` (`sin_saldo`, `clave_invalida`, `limite`,
  `proveedor_caido`…). Esa conversación espera media hora antes de
  reintentarse.
- **Primera corrida, 10 chats reales del 30-11 al 02-12:** US$0,42 (unos
  US$0,04 y 10 segundos por chat) y 9 propuestas, ninguna descartada.
  Encontró un caliper y un disco con precio acordados por chat que no estaban
  en el trabajo, más el plazo «mañana temprano» que el taller había prometido.
- **Regla de dominio que sólo se vio con datos reales.** En 3 de esos 10
  chats el cliente aprobó por escrito un trabajo que ya estaba en COMENZAR o
  FINALIZADO, con `quotation_status = 'pending'` y
  `approved_by_customer = false`. El mecánico empieza sin registrar el sí.
  Por eso la aprobación que aplique Claude no puede exigir
  ESPERANDO_APROBACION: también tiene que registrar el sí de un trabajo que
  ya avanzó, sin moverle el estado.

  **Corregido el 2026-12-03.** Esa conclusión leyó mal lo que vio: que el
  trabajo esté en COMENZAR **es** el sí registrado, porque así lo refleja el
  taller. Proponer «registrar el sí» de un trabajo que ya partió fue ruido en
  3 de las 13 propuestas de la sombra. Desde 20261203030000 ese caso se omite
  (`already_started`) y el sí sólo mueve un trabajo que sigue esperando. Ver
  la sección de arriba.
