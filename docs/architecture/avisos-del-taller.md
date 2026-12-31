# Los avisos del taller al cliente

Qué se le escribe al cliente, cuándo, por dónde y con qué aprobación.

Salió del Master Schema el 2026-12-22, con su texto completo. La arquitectura de la bici
(capas, datos, compatibilidad, memoria) está en
[`BIKE_WORKSHOP_MASTER_SCHEMA.md`](../../BIKE_WORKSHOP_MASTER_SCHEMA.md) y manda sobre esto.

Un «en sombra», «apagado» o «en el espejo» del texto es de la fecha de esa sección. Lo que
está encendido hoy se lee en la base (`app.*`, ajustes del taller), no aquí.

**Los papeles que viajan con los avisos** (la recepción con sus condiciones, el
presupuesto y la entrega) tienen su propio contrato:
[`documentos-para-el-cliente.md`](documentos-para-el-cliente.md). Desde el 2026-12-23
(20261224020000) hay dos avisos más: `reception_copy`, la copia de la recepción ya
aceptada o firmada, y `storage_notice`, unos días antes de que empiece el bodegaje. La bici lista
dice hasta cuándo se retira sin costo (`taller_lista_v5`). Los dos primeros pasos salen
sólo con «Recepción con condiciones» encendida.

## Avisos del taller al cliente (2026-11-05)

El dueño pidió que el cliente sepa de su bici sin preguntar: «te llegará un
mail de confirmación que dejaste la bicicleta… los estatus, que le lleguen
notificaciones», «correo y WhatsApp las dos, dale con todo»
(20261105130000).

**El saludo (2026-11-21, 20261121200000).** Cada aviso —WhatsApp y correo—
empieza con el nombre que eligió la ficha del cliente («Cómo saludarle», en
su hoja «Datos» o en «Mi cuenta» de la tienda), armado por
`customer_greeting_internal`; la bandeja guarda ese mismo texto y
`whatsapp-send` no lo recorta (`greeting_name_source = contact_preference`).
Antes la base mandaba el nombre entero y el servidor lo cortaba con una regla
de nombres compuestos.

- **Cuatro momentos, uno por trabajo y canal.** La bici recibida (una fila de
  `mechanic_job_creations`), el presupuesto listo (un cambio de estado a
  `ESPERANDO_APROBACION`), la bici lista (entrar a la etapa Para retirar:
  Terminado o un estado que termina el trabajo, sin ser la entrega; desde
  20261207200000 nunca Probado ni Retiro sin servicio) y la entrega (un
  evento `delivered` de `mechanic_job_delivery_events` por cambio de estado).
  Avisa todo trabajo con una bici o un componente recibido (`intake_kind`
  `bike` o `component`), en cualquier modo salvo la venta; una cotización
  suelta (`unspecified`) no avisa nada. **Corregido el 2026-11-05
  (20261105185000):** la primera versión filtraba `workflow_kind = service`,
  pero casi todo trabajo nace con «Presupuestar primero» (`quotation` con la
  bici recibida) y sigue así hasta facturarse. En los 60 días anteriores, con
  el modo que tenía el trabajo en cada momento, 64 de 71 recepciones, 17 de
  18 «Esperando aprobación», 55 de 87 «Terminado» y 31 de 108 «Entregado»
  ocurrieron en `quotation`: con ese filtro, la mayoría no avisaba. Lo
  destapó la prueba con el cliente «Test», cuyo trabajo nuevo nació
  `quotation`. El modo comercial no dice si la bici está en el taller; lo dice
  `intake_kind`. Un presupuesto de un trabajo en `quotation` se decide en
  `quotation_status` (`approved_by_customer` recién se marca al pasar a
  `service`), así que uno aprobado, rechazado o vencido ya no se anuncia
  como listo. `workshop_customer_notices` guarda una fila por trabajo, momento y
  canal (`email`, `whatsapp`): enviada, omitida con su motivo
  (`no_email`, `no_mobile`, `customer_opted_out`, `already_delivered`,
  `job_moved_on`, `template_not_approved`, `expired`, `channel_off`…) o por
  salir. Un trabajo que vuelve a «lista» no avisa otra vez, salvo el falso
  comienzo de 20261207200000 (abajo).
- **En el mesón se pide nombre y celular, no correo** (dueño, 2026-11-06:
  «es muy engorroso estar pidiendo email; los emails esperamos irlos
  capturando a medida que la gente se cree las cuentas»). El correo llega a
  la ficha cuando el cliente une su cuenta: `link_portal_account_to_customer_internal`
  escribe `customers.email`, que es de donde sale el aviso por correo. Por eso
  WhatsApp es el canal de todo cliente con celular y el correo el de quien
  tiene cuenta; `no_email` es lo normal y no pide nada al taller. Un flujo
  nuevo no debe exigir correo en el mesón. Sin celular no sale ningún
  WhatsApp (`no_mobile`: 27 avisos en los 30 días hasta el 2026-12-07, todos
  de clientes con el teléfono vacío). Desde B6.3 la tabla dice «Sin celular»
  en un trabajo en Recepción cuyo cliente no tiene un celular chileno
  (`jobRowShowsMissingMobile`, con la misma regla que
  `normalize_whatsapp_phone`), cuando todavía se le puede pedir; no frena
  nada.
- **Las tablas del taller no escriben avisos: sólo dicen que pasó algo.**
  `process_workshop_customer_notices_v1` mira lo pasado en las últimas 12
  horas y nunca antes de `company_settings.workshop_notices_started_at` (la
  hora en que la tienda los encendió: publicar o encender no avisa trabajos
  viejos). Hasta el 2026-12-04 la corría una tarea propia cada minuto, hubiera
  o no algo que mirar. Desde `20261204100000` la llama la pasada única
  (`run_due_work_v1`) cuando una escritura lo anuncia en `work_wakeups`: una
  creación con su trabajo, un cambio de estado, una entrega, un trabajo que
  pasa a ser bici o componente recibido, un aviso que queda esperando o un
  interruptor de canal. Esos disparadores sólo agregan una fila a esa lista;
  no leen ni escriben nada del taller y no pueden rechazar el guardado. Un
  aviso que espera el horario (09:00–21:00) se mira cuando el horario abre,
  no cada minuto de la noche (`workshop_notices_next_due_internal`). La tabla de avisos y las preferencias quedan fuera del respaldo:
  restaurar reinserta los cambios de estado con su hora original y no debe
  repetir lo ya avisado.
- **Cada aviso espera y se vuelve a mirar el trabajo al salir**
  (`workshop_notice_stale_reason_internal`): 2 minutos la recepción y la
  entrega, 5 el presupuesto, 10 la bici lista. Si la retiraron antes, el
  «está lista» no sale; si el cliente ya aprobó, el presupuesto tampoco. **Si
  una persona ya le dijo que está lista** con el botón del chat (desde un día
  antes, y sin otra bici del cliente en el taller), ese mensaje es el aviso:
  la fila queda `sent` con `reason = 'told_by_person'`, su mensaje y su hora,
  y los recordatorios de retiro se cuentan desde ahí
  (`workshop_notice_told_by_person_internal`, 20261216080000, el mismo
  interruptor que la reseña). Eran 9 de 55 en 60 días, todos minutos antes. La
  recepción vence a las 6 horas sin salir; los demás, a las 24.
- **El correo** lo reclama el worker de los correos del pedido y de las
  cotizaciones (`claim_workshop_customer_notices_v1` →
  `send-transactional-order-email` → `complete_workshop_customer_notice_v1`),
  con el remitente y la marca de la tienda
  (`workshop_notice_templates.ts`). **El WhatsApp** sale desde la base por la
  cola durable del equipo, a nombre de quien hizo el cambio y en la
  conversación del cliente con el trabajo como contexto, entre las 9:00 y las
  21:00 de Chile, con las plantillas `taller_recibida_v1`,
  `taller_presupuesto_v1`, `taller_lista_v1` y `taller_entregada_v1` cuando
  Meta las aprobó. Mientras tanto el presupuesto sale con
  `seguimiento_presupuesto_bicicleta` y la bici lista (sólo una bici, no un
  componente) con `bicicleta_lista_retiro`; la recepción y la entrega esperan
  su plantilla hasta vencer.
- **Lo que Meta dice de cada plantilla** vive en `whatsapp_template_reviews`:
  lo escribe `whatsapp-template-manager` cada vez que lista y el worker de
  correo lo refresca cada 30 minutos. Una aprobación que nadie consultó en una
  semana no cuenta.
- **«Puede retirarla» y los recordatorios (B6.1 y B6.2, 20261209100000 y
  20261209101000).** Retiro sin servicio avisa `released` como «lista» avisa
  Terminado: a los 10 minutos, con el mapa y el horario
  (`taller_puede_retirar_v1`), y por correo. Los recordatorios no los
  anuncia una escritura: los arma la pasada cuando vencen
  (`workshop_notice_reminders_due_internal`, la misma lista que le dice a la
  pasada cuándo volver), sólo por WhatsApp:
  - `quote_reminder`, a los 2 días de enviado el presupuesto, si el cliente no
    contestó en ese chat, el presupuesto sigue pendiente y vigente, y el
    trabajo está en Recepción o Con el cliente;
  - `pickup_reminder`, a los 3, 10 y 30 días del aviso de lista, cada uno por
    su cuenta, si la bici sigue en Para retirar y el cliente no escribió en
    los últimos 3 días.

  Un recordatorio vencido se anota para la hora abierta siguiente del taller
  (`workshop_notice_open_slot_internal`: los turnos de `business_hours_json`
  menos los días cerrados del calendario del taller desde 20261209214700;
  antes saltaba todos los feriados de `chile_public_holidays`, también los
  sábados que el taller trabaja). Si un día pasa a cerrado, lo que iba a
  salir ese día, y lo anotado en sombra, se corre al turno abierto siguiente
  con la misma vida (`trg_workshop_calendar_moves_reminders`). Lo que
  no sale anota por qué (`customer_replied`, `customer_in_contact`,
  `no_mobile`, `customer_opted_out`), así no vuelve a vencer. Parten en sombra:
  con `company_settings.workshop_notice_reminders_mode` sin fila o en
  `shadow` se anotan con motivo `shadow` y no salen; `on` los manda y `off`
  los apaga (`update_workshop_customer_notice_settings_v1`,
  `reminders_mode`). Desde entonces la fila es una por trabajo, tipo, canal y
  vez (`occurrence`, en `workshop_customer_notices_once`); todo lo de antes
  es la vez 1.
- **Para cuándo llega el repuesto, y si se atrasó (20261218032000).** Tipos
  `part_ordered` y `part_late`. Los arma la pasada de los pedidos a proveedores
  (`job_parts_tell_internal`), sólo para un trabajo en REPUESTOS con todo lo que falta
  ya pedido, media hora después y con el taller abierto. Prometen la fecha más tarde
  que ha demorado ese proveedor. Justo antes de salir se miran otra vez
  (`job_parts_tell_due_internal`): si llegó, si cambió la fecha o si se lo dijo una
  persona en el chat, no sale lo viejo. Lo que se prometió queda en
  `details.promised_on`. Nacen apagados: `company_settings.job_parts_tell` dice `on`, o
  los números con que se prueba. Reglas: `docs/architecture/job-parts-contract.md`.
- **El aviso de mantención que pide el cliente (20261218015000).** El
  comprobante de entrega pregunta al final si quiere que le avisen cuando a esa
  bicicleta le toque la próxima mantención (`taller_entregada_pdf_v3`, con el mes
  en el texto). Es el mismo mensaje de antes, no uno más, y sólo por una bicicleta:
  una rueda suelta sale con la `_v2`. «Sí, avísame» queda en
  `maintenance_reminders`: para cuándo, qué se le preguntó tal cual, cuándo y con
  qué mensaje lo aceptó. Ése es el permiso; sin él no se le escribe. A la mitad se
  le ofrece a los cinco meses y a la otra a los siete, siempre igual para el mismo
  trabajo (`maintenance_on_internal`): comparando los dos grupos se sabe si el
  aviso sirve, sin dejar a nadie afuera.
  - Ese día a las 11, en horario del taller, sale `taller_mantencion_v1`
    (`maintenance_remind_internal`, tipo `maintenance_reminder`): qué pidió, cuándo
    fue la última y qué quedó pendiente (`bike_pending_work_internal`). «Más
    adelante» lo corre dos meses; «No avisarme más», o decirlo en el chat con sus
    palabras, lo termina y no se vuelve a preguntar en un año.
  - Con la bicicleta en el taller no sale, y al entregarla de nuevo la fecha se
    cuenta desde ahí. Sin celular o con los avisos apagados en su cuenta, se cierra
    con su motivo.
  - Las respuestas las lee un disparador de `messages` (`maintenance_answer_v1`),
    que sólo mira textos cortos de WhatsApp y nunca impide guardar el mensaje.
  - Quien lo pide en el mesón se anota en la ficha de la bicicleta
    (`set_bike_maintenance_reminder_v1`), a los seis meses de la última entrega.
  - Entre que se pide y se manda pasan meses: la cuenta de quien creó el trabajo
    puede ya no estar activa. `workshop_notice_actor_internal` usa entonces la de
    administración más antigua del taller; antes el aviso, de cualquier tipo, se
    perdía con `no_actor`.
  - Nace apagado: `company_settings.maintenance_reminder` dice `on`, o una lista de
    números para probarlo. En Viñabike, `on` desde el 31-dic-2026, con los dos textos
    aprobados por Meta como «utility».
- **El calendario del taller (R-48, 20261209214700).** `workshop_calendar_days`
  guarda, por taller, sus días cerrados y los feriados que trabaja
  (`closed = false`). Cada feriado de `chile_public_holidays` entra solo a
  cada taller con la regla medida con Viñabike en 2025–2026: cerrado de lunes
  a viernes, abierto un sábado salvo los irrenunciables del comercio (1-ene,
  1-may, 18 y 19-sep, 25-dic). Entran los del año que traiga la pasada de
  cada hora y, en un taller nuevo, todos; lo que el taller decidió no se pisa.
  Se lee con `workshop_calendar_v1` (con las horas que la semana abre ese día)
  y se corrige con `set_workshop_calendar_day_v1` (permiso de ajustes): un
  feriado se abre o se cierra, uno irrenunciable no se abre, y un cierre
  propio se anota con su nombre y se borra al abrirlo.
- **El enlace** lleva a `/cuenta/servicios` si el cliente ya tiene cuenta, o a
  `/cuenta/vincular#c=<código>` con un código nuevo de 120 días
  (`customer_portal_claim_codes`, `reception` o `delivery`).
- **Con botón desde el 2026-11-07 (20261107120000).** El dueño, al ver los
  avisos en su teléfono: «parecen de esos SPAM que te mandan desde la cárcel».
  Los `_v1` salen como texto con un link largo al azar. Las `_v2`
  (`taller_recibida_v2`, `taller_presupuesto_v2`, `taller_lista_v2`,
  `taller_entregada_v2`) sacan el link del texto: llevan título, el pie
  «Viñabike · Taller de bicicletas» y un botón («Seguir mi trabajo», «Ver
  presupuesto», «Ver mi trabajo», «Ver comprobante»). El botón abre la dirección
  fija `https://vinabike.cl/cuenta/vincular#c=` con el código como sufijo; el
  `#` va en la parte fija porque Meta codifica los caracteres especiales de la
  variable. Con botón, el código se genera siempre
  (`workshop_notice_claim_code_internal`), también para quien ya tiene cuenta:
  la página del código lo manda a entrar con la suya.
  «Listo para retirar» trae arriba el mapa del taller, con el punto de la ficha
  de Google del sitio (`seo_geo_latitude`/`seo_geo_longitude`, de
  `google-public-data-refresh`), el nombre y la dirección
  (`workshop_notice_location_internal`). El texto dice el horario como lo dice
  una persona, sacado de `business_hours_json`: «de lunes a viernes de 10:30 a
  19:00 y los sábados de 10:30 a 15:30» (`workshop_notice_hours_internal`).
  Sin horario o con dos turnos en un día dice «en nuestro horario de
  atención»; sin el punto, sale la `_v1`. La base elige la primera plantilla
  aprobada en este orden: `_v2`, `_v1` y, para el presupuesto y la bici lista,
  la de antes. El texto que guarda la bandeja es el cuerpo aprobado, sin el
  código.
- **El presupuesto y el comprobante en PDF (2026-11-07, 20261107130000).**
  Sobre el lienzo de los avisos el dueño eligió la versión con documento
  («perfecto, me gustaron todos menos el que tiene esa "imagen" de la bici»).
  `taller_presupuesto_pdf_v1` lleva el presupuesto en PDF arriba, el monto en
  el texto y dos respuestas rápidas: «Aprobar presupuesto» aprueba de verdad
  —la base pide a whatsapp-send la tarjeta `approve_quote` del trabajo, que
  pone la clave de un solo uso en la respuesta, y al tocarla
  `apply_whatsapp_job_action` aprueba la cotización como en el ERP— y «Tengo
  una consulta» sólo abre la conversación. `taller_entregada_pdf_v1` lleva el
  comprobante de entrega y garantía de siempre y el botón «Guardar en mi
  cuenta». El PDF no viaja en la cola: al despachar, la base deja un código de
  un solo uso (`workshop_notice_document_tokens`, sólo su huella, 2 días, 10
  lecturas) y whatsapp-send lo canjea en la tienda (`POST
  https://<store_url>/cuenta/aviso.pdf` → `workshop_notice_document_v1`), sube
  el PDF a Meta y lo manda por id; sin PDF no sale nada (502). El presupuesto
  (`job_quote_document_projection_internal`) muestra cada línea con cómo está
  según el diagnóstico y lo que quedó para más adelante, nunca una nota del
  taller («Los papeles que recibe el cliente», 2026-12-17); su total es el de
  las líneas menos el descuento, que es `total_cost`. Se prefieren sólo
  con la tienda lista (`company_settings.workshop_notice_documents_enabled`),
  aprobadas por Meta y con un trabajo que puede llevarlas: un presupuesto en
  cotización pendiente y vigente, con líneas y total, o una entrega con su
  comprobante; si no, sale la `_v2`.
- **El presupuesto se aprueba en dos toques (2026-12-02, 20261202200000).**
  Un toque aprobaba sin querer («aprietan el mensaje para ver el presupuesto
  y sin querer marcan aprobado»). El dueño aprobó el lienzo «Presupuesto por
  WhatsApp».

  `taller_presupuesto_pdf_v3` lleva el PDF, la bici y el total, con «Revisar y
  aprobar» y «Tengo una consulta».

  «Revisar y aprobar» (`review_quote`) no toca la cotización. Manda un
  resumen: una línea por línea del trabajo, con la rueda (de
  `service_configuration_data.which_wheel` en un servicio) o el lado (de
  `location_key` en un repuesto), la medida de la rueda y el precio. Termina
  con el total y la fecha si el trabajo tiene plazo. Las notas del mecánico
  no salen.

  El resumen trae «Sí, apruebo», «Todavía no» y «Tengo una consulta»:
  - Sólo «Sí, apruebo» aprueba, y marca aprobada también la tarjeta de la
    plantilla.
  - «Todavía no» contesta y deja el resumen abierto para aprobar después.

  Sale donde `company_settings.workshop_quote_review_step` lo enciende: `on`,
  o la lista de números de prueba. Además, Meta tiene que haber aprobado la
  v3. Si no, sale la `_v2` como antes. **Encendido para todos el 2026-12-03**
  (`on`), con la v4 aprobada: hasta ese día sólo lo recibía el número de
  prueba del dueño, y los clientes seguían con la `_v2` de un toque.
- **Un solo camino para enviar el presupuesto (2026-12-03, 20261203180000).**
  Un mecánico avisó que «varios clientes dicen que tienen problemas al abrir
  los presupuestos» y que había dos formas de mandarlos. El dueño: «tiene que
  quedar unificado… no puede ser que una u otra forma sean distintas».

  Eran distintas de verdad. El cambio a «Esperando aprobación» mandaba, cinco
  minutos después, el aviso con el PDF. El chat tenía «Solicitudes al cliente
  › Aprobación de presupuesto», que mandaba una tarjeta con «Por favor revisa
  y responde el presupuesto de PG-…» y los botones «Rechazar» y «Aprobar»:
  **sin PDF, sin líneas y sin total**. En las tres semanas anteriores salieron
  16 avisos con PDF y 13 de esas tarjetas. 5 fallaron con 131047 (una tarjeta
  no es una plantilla: necesita que el cliente haya escrito en 24 horas). En 4
  de las 8 que llegaron el cliente escribió que no podía leerlo o que no le
  aparecía ningún archivo, y dos aprobaron sin haber visto nada. El mecánico
  la mandaba encima del aviso porque en el chat no se ve nada durante los
  cinco minutos de espera.

  Desde ese día hay **una orden**, `send_job_quote_v1(p_job_id,
  p_conversation_id)`, para todo envío que pide una persona. Desde
  20261217180000 la orden es `job_quote_send_internal`, la misma para
  `send_job_quote_v1` y para la hoja de ajuste: un presupuesto ajustado sale
  escrito en el chat, con cada línea, el total y «Sí, apruebo», si el cliente
  escribió hace menos de 23 h 45 min; si no, el PDF de siempre.
  - Deja el aviso `quote_ready` de WhatsApp del trabajo y lo despacha en la
    misma transacción con `workshop_notice_dispatch_whatsapp_internal`: la
    misma plantilla, el mismo PDF y los mismos botones que el cambio de
    estado. No existe otro armado del mensaje.
  - Sigue habiendo una fila por trabajo y canal
    (`workshop_customer_notices_once`). Si el aviso automático esperaba sus
    cinco minutos, sale ése; si ya salió, la fila se vuelve a armar y sale de
    nuevo con el presupuesto como está ahora, y la tarjeta anterior queda
    reemplazada («superseded by a newer card»). El reenvío lleva su propia
    clave (`workshop-notice:<id>:<intento>`). No reenvía antes de 2 minutos
    del anterior (`sent_just_now`): tres toques seguidos son un mensaje.
  - La fila guarda quién lo pidió (`requested_by`, `requested_at`). Con ese
    dato el despacho no exige «Esperando aprobación» ni el horario de 9 a 21;
    sí que el presupuesto siga pendiente y vigente. El aviso del cambio de
    estado conserva sus reglas.
  - Va al número del chat desde donde se pide, que tiene que ser del cliente
    del trabajo (`conversation_mismatch`); sin chat, al celular de la ficha.
  - No mira la preferencia de avisos del cliente: ésa apaga los avisos
    automáticos, y esto lo pide una persona en la conversación.
  - Contesta como la cola de WhatsApp cuando acepta un mensaje. Si no puede
    salir, `ok: false` con el motivo en palabras del taller
    (`job_quote_send_refusal_internal`): sin líneas, suma $0, ya aprobado,
    rechazado, vencido, sin celular, chat de otro cliente.

  En la app, la acción del chat se llama «Enviar presupuesto» y llama esa
  orden (`ChatWindow._sendJobQuote` → `WhatsAppService.sendJobQuote`). Dice
  de qué trabajo es («El de PG-00123…»): el chat de un cliente toma el
  trabajo de su contexto, y un cliente puede tener dos abiertos.
  **La tarjeta sin PDF está retirada también en el servidor**: whatsapp-send
  no la arma, y una versión anterior de la app que todavía la pide recibe
  este mismo envío (`_shared/whatsapp_quote_send.ts`). El arreglo no espera a
  que nadie actualice.

  La plantilla «Presupuesto / aprobación» del selector de mensajes de
  WhatsApp (`seguimiento_presupuesto_bicicleta`) pasó a llamarse «Recordar
  presupuesto enviado»: no lleva el presupuesto, y con el nombre anterior se
  mandó como si lo fuera («No me ha llegado el presupuesto»).
- **Cada línea dice su rueda o su lado donde el cliente la lee (2026-12-03,
  20261203180000).** Un cliente preguntó si le cobraban dos veces el mismo
  servicio: eran dos enrayados, uno por rueda, y el PDF sólo decía nombre,
  cantidad y precio. `job_line_side_internal` decide qué se dice, y lo usan
  el PDF del presupuesto, el comprobante de entrega y el resumen de «Revisar
  y aprobar»:
  - La rueda de un servicio que la pregunta (`which_wheel` del asistente):
    siempre. «Rueda delantera», «Rueda trasera», «Ambas ruedas».
  - El lado de un repuesto (`location_key`): siempre. Sólo se le ofrecen los
    lados en que de verdad puede ir.
  - El lado del chip de un servicio sin esa pregunta: **sólo cuando el
    presupuesto repite la línea**. El chip se ofrece en todo servicio, y en
    los 90 días anteriores 4 de 31 líneas así eran un servicio de toda la
    bici marcado «delantero» («Mantención Full», «Armado de bicicleta»). Dos
    «Regulación de frenos» sí salen «Delantero» y «Trasero».

  `job_line_customer_detail_internal` le suma la medida y los rayos («Rueda
  trasera · 26" · 32H»). El detalle viaja como `detail` en cada línea, sólo
  cuando existe; un comprobante emitido antes no lo tiene y se lee como
  antes. Desde 20261217230000 el PDF y el comprobante toman el lado del mismo
  lugar que el mensaje y lo dicen igual: «Atrás», «Adelante y atrás». El PDF del presupuesto nombra además el botón del mensaje con que
  viaja (`approve_button`, de la plantilla del aviso): decía «Aprobar
  presupuesto» bajo un mensaje cuyo botón es «Revisar y aprobar».
- **Un aviso sale sólo con una plantilla de servicio (2026-11-07,
  20261107140000).** Meta dejó `taller_lista_v2` como MARKETING al crearla,
  aunque se pidió UTILITY: la categoría la pone Meta al revisar el texto y
  `allow_category_change` no la sostiene. Un mensaje de publicidad cuesta más,
  Meta no se lo entrega a quien ya recibió mucha publicidad (131049) y supone
  que el cliente aceptó recibirla. La base elige sólo entre las aprobadas que
  Meta deja como UTILITY (`workshop_notice_template_usable_internal`; una
  revisión sin categoría sigue valiendo), y la página de avisos dice «Meta la
  dejó como publicidad». `taller_lista_v3` dice lo mismo con «Puedes
  retirarlo …» en vez de «Te esperamos …», y Meta la dejó como UTILITY al
  crearla `[2026-11-07]`. Volvió a pasar el 2026-12-23 con
  `taller_bodegaje_aviso_v1`, que partía ofreciendo «Puedes pasar sin costo
  hasta el …»: la v2 nombra el trabajo y las condiciones que el cliente aceptó.
  La categoría se sabe recién al aprobarse, no al crearla: se mira antes de dar
  por lista una plantilla. **Corregido el 2026-11-07:** la página leía de la
  base sólo las `_v1` y mostraba «Falta crearla en Meta» para las `_v2` en
  revisión; la prueba de la página no lo vio porque su ficticio le daba las
  `_v2` directo. Ahora lee todas las `taller_*`, con su categoría.
- **Un correo sin tiempo para reintentar queda fallido (20261107120000).**
  Antes, un correo que fallaba cerca de su plazo se reprogramaba después de
  vencer: la fila violaba `expires_at > available_at` y la llamada del worker
  se caía. Lo destapó el pgTAP de los avisos al correr dos días después de sus
  fechas fijas.
- **El cliente elige** en «Mi cuenta › Perfil» si los recibe por correo, por
  WhatsApp o por los dos (`customer_workshop_notice_preferences`; sin fila,
  por los dos). La tienda apaga o enciende cada canal en Taller › Avisos y
  garantía; apagar un canal omite lo que estaba por salir.
- **La bici lista es Terminado, no Probado (B6.1, 2026-12-07,
  20261207200000).** Probado es el control de calidad, en el taller; el
  momento «lista» es entrar a la etapa Para retirar
  (`workshop_notice_ready_status_internal`: un estado que termina el
  trabajo, `FINALIZADO`, o uno de etapa `para_retirar` que no sea
  `RETIRO_SIN_SERVICIO`, que espera su propia plantilla). La usan la pasada
  y la mirada de antes de enviar. Medido en 90 días: 5 pasos a Probado y 142
  a Terminado; 3 avisos salieron de Probado. Al medir apareció PG-00674:
  pasó a Probado, volvió a En Curso al minuto y su aviso se omitió
  (`job_moved_on`); como hay una fila por trabajo, momento y canal, el
  Terminado del día siguiente ya no avisó. Ahora el `on conflict` rearma una
  fila omitida por `job_moved_on` cuando llega un momento posterior
  (`workshop_notice_rearms_internal`, sólo «lista» y «entregada»); lo
  enviado, o lo omitido por otra razón, vale una vez.

## La historia del trabajo no anota los «leído» de WhatsApp (2026-12-03)

`mechanic_job_timeline` acepta trece tipos de evento (`created`,
`status_changed`, `assigned`, `diagnosis_added`, `parts_added`, `labor_added`,
`photo_added`, `note_added`, `approved`, `invoiced`, `paid`, `completed`,
`delivered`) y `TimelineEventType` en la app conoce esos mismos trece: un tipo
que no conoce lo muestra como «Creado».

Desde marzo, `record_whatsapp_message_status` intentaba anotar además un
`whatsapp_read` por cada mensaje leído en una conversación ligada a un
trabajo. El tipo no existía, el insert fallaba y se llevaba el estado del
mensaje: ningún «leído» de esas conversaciones llegó al chat, y Meta repetía
cada aviso durante días (3.488 rebotes el 2026-12-03). `20261204013000` quita
esa anotación: que el cliente leyó es el estado del mensaje y se ve en el
chat del trabajo; la historia no lo repite.

- Un tipo de evento nuevo entra por tres lados en la misma tarea: la regla de
  la tabla, `TimelineEventType` con su texto en español, y quien lo escribe.
  `supabase/tests/whatsapp_read_and_inbound_always_land.sql` falla si una
  función escribe un tipo que la tabla no tiene.
- `mark_whatsapp_job_quote_sent` y `mark_whatsapp_conversation_quote_sent`
  escriben `whatsapp_quote_sent`, que tampoco existe: nunca terminaron bien,
  nadie las llama desde julio y desde la 1.0.71 el envío del presupuesto es el
  cambio de estado. Son para borrar (`docs/architecture/whatsapp-outbox.md`,
  «Lo que Meta nos avisa siempre queda guardado»).

## El correo de un trabajo vive en su panel de chat (2026-11-06)

Correo que trabaja (`lib/modules/mail/work/`, base `20261106200000`…
`20261106250000`) guarda el correo de las casillas encendidas de la empresa y
lo liga a sus registros en `mail_message_links` (`record_type` `job`,
`customer`, `supplier`, `purchase_invoice`, `online_order`, `expense`,
`sales_invoice`). En el trabajo, esos correos aparecen en el mismo
`EntityChatSidebar` de sus chats, debajo de las conversaciones
(`MailRecordHistory`, `mail_record_messages_v1`), y cada uno se lee encima sin
salir del trabajo. En la ficha del cliente van en la pestaña «Mensajes»,
debajo de sus chats. Nada paralelo: no hay una pestaña ni un bloque «Correo»
aparte, y el estado de un correo (pagado, registrado, respondido) se calcula
del registro cada vez, nunca se guarda en el correo. Al 2026-11-06 había 0
correos ligados a trabajos (los números de trabajo casi nunca vienen en un
correo) y 1 a un cliente: lo que más se liga son proveedores (207), pedidos
web (8), gastos (4) y compras (2).

Desde `20261204040000` el número de «Correo» y sus listas miran sólo el
correo que puede pedir algo: el tipo de un correo dice si puede tener un
botón pendiente (`mail_can_ask_internal`), y el estado se calcula una vez y
sólo para esos. Las promociones, avisos, pedidos y despachos —cinco de cada
seis correos— no se calculan nunca. La regla de arriba no cambió: el estado
sigue saliendo del registro cada vez. Un tipo nuevo de correo que pida algo
se agrega en `mail_can_ask_internal` **y** en `mail_message_state_internal`,
que decide con esa misma pregunta; el porqué y las cifras están en
`docs/development/AGENT_DATABASE_CONTRACT.md`, «El número de «Correo»».

## Pedido de reseña de Google después de la entrega (2026-10-08)

- Una entrega por cambio de estado (`mechanic_job_delivery_events`,
  `delivered`, `source = status_transition`) dispara, entre 3 horas y 3 días
  después y sólo de 10:00 a 20:00 de Chile, un WhatsApp con el enlace de
  reseña del lugar de Google del sitio (`website_settings.google_maps_place_id`).
  Lo hace la tarea `vinabike_whatsapp_review_requests` (cada 10 min) con
  `process_whatsapp_review_requests_v1`; no hay disparador en la tabla de
  entregas, así que la recuperación de respaldos no cambia.
- Sale por la cola durable de WhatsApp a nombre de quien entregó la bici, en
  la conversación del cliente con el trabajo como contexto, con la plantilla
  `resena_google_v1`. Una re-entrega o garantía no vuelve a pedir; tampoco un
  segundo trabajo del mismo cliente o número en 365 días.
- **A quien reclamó no se le pide (20261216080000).** Si el cliente escribió
  por WhatsApp palabras de reclamo entre la entrega y el pedido
  (`customer_complained_internal`), queda omitida con `open_complaint`. Había
  pasado una vez en 68 pedidos: a un cliente que escribió que iría al Sernac
  el ERP le pidió una reseña una hora y media después. Se mira desde la
  entrega, porque antes «no frena» es lo que vino a arreglar. Interruptor:
  `company_settings.customer_message_restraint_mode` (`off`, `shadow`, `on`;
  sin fila, `shadow`: anota y no cambia nada). Viñabike en `on` desde el
  2026-12-16, después de repasar 60 días de datos reales.
- **Con botón desde el 2026-11-07 (20261107120000):** apenas Meta aprueba
  `resena_google_v2`, el pedido sale sin el link de Google en el texto. Lleva
  el pie del taller y el botón «Dejar una reseña», con el lugar de Google como
  sufijo de `https://search.google.com/local/writereview?placeid=`. Mientras
  tanto sale la `_v1`, y la tarjeta de Configuración › WhatsApp dice «sale con
  la anterior».
- `whatsapp_review_requests` guarda una fila por trabajo (enviada con su
  mensaje, u omitida con su motivo) y queda fuera del respaldo para que
  restaurar no repita pedidos. Se enciende por tienda en Configuración ›
  WhatsApp (`company_settings.whatsapp_review_request_enabled`), y la tarjeta
  sólo deja encenderlo con la plantilla ya aprobada por Meta.
- **A quien ya la dejó no se le pide nunca (20261227000000).** Queda omitida con
  `already_reviewed`, también si vino en otra ficha con el mismo celular. Antes
  de eso, a una clienta que la dejó el 23 de octubre se le pidió el 21 de
  noviembre.
- **Pedida es el mensaje que salió (20261227020000).** `google_review_asks_internal`
  lo lee de los mensajes: el de una entrega y el que manda una persona desde el
  chat, con el enlace o con la plantilla, mientras WhatsApp no lo haya rechazado.
  La pantalla no lo anota: al apretar el botón todavía puede no salir nada (sin
  conversación en 24 horas se abren las plantillas). Con los datos reales, 2 de
  los 94 pedidos nunca llegaron y esos clientes figuraban como pedidos todo el año.

### De qué cliente es cada reseña (2026-12-26)

El dueño: «que tenemos un registro de las personas que ya han dejado review,
como en su perfil formal de cliente… para no volver a ofrecerle». La tabla es
`google_reviews`: una fila por reseña del local, con `customer_id` y cómo se
supo (`match_basis`).

- **La reconoce la base** (`google_review_customer_internal`), en este orden: el
  nombre calza y se le había pedido en los 30 días anteriores (`asked`); calza y
  vino en los 60 días anteriores (`visit`); calza sólo el nombre de pila y se le
  pidió hasta tres días antes (`asked`); calza el nombre completo y nada más
  (`name`). «Calza» es que un nombre contiene entero al otro con dos palabras o
  más; una letra distinta se perdona sólo con el pedido o la visita. Si calzan
  dos personas, ninguna; dos fichas con el mismo celular son una.
- **La hora sola no basta.** Medido con datos reales: una reseña llegó ocho
  minutos después de que otro cliente leyera su pedido, y no era de él. Por eso
  el rato desde que leyó sólo ordena las opciones que ve la persona.
- **Una persona manda** (`set_google_review_customer_v1`): lo que descarta no se
  le vuelve a poner solo (`not_customer_ids`). Si el cliente la dejó y no
  aparece, se anota sin reseña (`mark_google_review_left_v1`, `source = person`).
- **De dónde salen.** `google-public-data-refresh` lee las cinco más nuevas
  (Places) y, con la cuenta de Google conectada (Configuración › Horario de
  atención), todas (`_shared/google_reviews.ts`). Toca una vez al día y apenas
  llega el correo de Google que avisa de una nueva (`google_reviews_due_v1`).
- **El texto y la foto son de Google** y se guardan hasta 30 días sin volver a
  leerlos ([su política](https://developers.google.com/my-business/content/policies));
  después se borran solos. Que ya la dejó, las estrellas y el día se quedan. Sin
  la cuenta conectada, sólo se ve el texto de las cinco últimas.
- La primera carga (2026-12-26) fueron las 51 que mostraba Google, 29 con su
  cliente. De las antiguas se sabe el mes o el año (`reviewed_precision`).
