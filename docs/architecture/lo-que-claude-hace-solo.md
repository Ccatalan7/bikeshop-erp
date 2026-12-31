# Lo que Claude hace solo

El dueño, 2026-12-29: «simplemente cuando se aprueban cosas o lo que sea, ir cambiando los estatus en la tabla de
trabajo… los que tú consideres que no necesitan aprobación, que son muy obvios o que uno puede estar muy seguro de
acuerdo a los contextos de las conversaciones con los clientes».

Claude lee el chat; **la base decide si lo hace**. Cada tipo de acción tiene su interruptor, se deshace con un toque y
vuelve solo a proponer si lo deshacen dos veces. Cómo lee los chats está en
[claude-en-los-chats.md](claude-en-los-chats.md); este documento es dueño de qué se hace sin preguntar.

Migraciones: `20261231120000` (los tipos y la compuerta), `20261231120500` («Automático»), `20261231121000` (el botón
«Lista para retiro»), `20261231122000` («empezar» pide el sí), `20261231123000` (cómo le ha ido a cada tipo),
`20261231124000` (se abstiene si alguien tocó el trabajo después), `20261231125000` (desde cuándo volvió a proponer),
`20261231127000` (lo que una persona deshizo vuelve preguntando).

## El nivel de cada cosa

- **Solo:** lo vio el sistema con sus ojos (un botón, una firma, un pago, un correo que calza).
- **Solo, con deshacer:** lo dijo una persona, sin otra lectura posible, y se puede devolver.
- **Propone:** hay que elegir un monto, una línea o una pieza, o el hecho falla más de una vez en veinte.
- **Nunca:** pagar, escribirle a alguien en nombre del taller, borrar.

Un hecho nuevo parte en «propone» y anota si lo habría hecho. Pasa a «solo» con su examen, nunca antes.

## Los tipos

El interruptor es `company_settings.claude_act_<tipo>` (`on` o `propose`; sin fila, propone). Encima de todos manda
`chat_review_mode`: en «Sólo propone» o «Apagado» no se hace nada solo.

| Tipo | Quién lo dice | Qué hace | Parte |
|---|---|---|---|
| `ready_button` | El taller aprieta «Lista para retiro» en el chat | Terminado | prendido |
| `approval` | El cliente aprueba por escrito el presupuesto que se le mandó | Anota la aprobación y pasa a Comenzar | prendido |
| `deadline` | El taller le da un día | La entrega del trabajo | prendido |
| `start` | El taller escribe que ya la está reparando | En curso | prendido |
| `finish` | El taller escribe que ya está lista | Terminado | prendido |
| `paid_gone` | Paga en el local, con tarjeta o en efectivo, una bici que ya estaba lista | Entregado, a los 20 minutos si nadie la marcó | prendido (2026-12-31) |
| `deliver` | El cliente cuenta que ya la tiene, y está pagada | Entregado | propone: ningún caso real lo prueba y le manda el comprobante |
| `task` | Una promesa, una pregunta sin responder | Una tarea en la bandeja | propone: ya se ven en «Hoy» |

Un precio, una línea, un ajuste del presupuesto, «no aceptó», «falta un repuesto», una pausa y el comprobante de un
cliente **siempre** quedan con su botón: ahí hay algo que elegir.

**Pagó en el local una bici lista: se la llevó** (medido el 2026-12-31, corrige lo anterior). En 200 días hubo 106 pagos
así con tarjeta o efectivo; en 94 alguien la marcó dentro de dos horas y en 12 la tabla quedó diciendo «Terminado» hasta el
otro día o más, con el comprobante atrasado. De esas doce, once ya se habían ido. La que no, escribió «ya voy» doce minutos
después de pagar: por eso se esperan veinte, y **si el cliente escribe después de pagar, lo dice una persona**. Una
transferencia se hace desde la casa (12 de 36 la retiraron otro día), y lo pagado antes de estar lista tampoco cuenta: esas
siguen siendo una pregunta en «Hoy».

**Lo que mueve la tabla se lee al minuto** (`20261231810000`). Claude esperaba diez minutos de silencio más la vuelta de
cada cinco, trece en lo típico, y el taller mueve el trabajo quince minutos después del sí y tres después de avisar que
está lista: llegaba tarde siempre, y en tres días hizo una sola cosa. Ahora un sí con un presupuesto esperando, o «ya está
lista» escrito por el taller, se leen con un minuto de silencio (`chat_moves_a_job_internal`). Lo demás espera igual:
leerlo antes no cambia nada y costaría una lectura de más.

## La compuerta

`claude_act_hold_internal(acción)` contesta nulo si se puede hacer, o el motivo. Se pregunta siempre, también con el
tipo apagado: queda en `result.would` (`act` o el motivo), y con eso el examen sigue solo.

| Motivo | Cuándo |
|---|---|
| `no_es_seguro` | La seguridad no es «alta» (la fecha acepta también «media») |
| `siguieron_escribiendo` | Alguien escribió mientras Claude leía: puede ser el «mejor no» |
| `otra_bici` | Ese cliente tiene otra en el taller, o el trabajo es de dos: no se sabe de cuál habla |
| `mensaje_antiguo` | Lo dijo hace más de un día |
| `cambio_despues` | Después del mensaje una persona movió el trabajo o, para «lista», se agregó, cambió o sacó una línea |
| `ya_se_deshizo` | Una persona ya deshizo o sacó eso mismo en ese trabajo: con un mensaje nuevo vuelve, pero preguntando |
| `garantia` | Una garantía la cierra una persona |
| `no_lo_dijo_el_cliente`, `no_lo_dijo_el_taller` | El sí vale si lo escribe el cliente; «lista» y «reparando», si lo escribe el taller |
| `no_esta_escrito` | El sí vino en un audio o una foto |
| `presupuesto_sin_enviar`, `anterior_al_presupuesto`, `presupuesto_cambio` | El sí vale por la versión que el cliente tiene en la mano, línea por línea: un total igual no basta |
| `ya_tiene_fecha` | Hay otra fecha en pie: cambiarla lo decide una persona. Sólo llena la que falta o la vencida |
| `espera_el_si` | «En eso estamos» antes del sí suele ser el diagnóstico |
| `sin_precio`, `precio_por_decidir` | No hay cuánto cobrar, o el mismo chat dejó un precio o una línea pendiente |
| `el_si_lo_leyo_claude` | El sí también lo leyó Claude y ninguna persona movió el trabajo entre medio: dos lecturas no se prueban entre ellas |
| `no_estaba_lista`, `sin_cobrar`, `debe` | Para «entregada» |

## Cómo se hace

- **Por el mismo camino que una persona.** `claude_move_job_internal` llama a `move_mechanic_job_internal`, el cuerpo de
  `transition_mechanic_job_status_v2`: corre la compuerta de la factura, el stock y los avisos. Sin un sí del cliente,
  «Terminado» no factura. El movimiento queda con `step_source = 'claude'`.
- **La fecha y el sí antes que el paso.** Una lectura puede traer un precio nuevo y «ya está lista»: primero se guardan
  todas las propuestas y después se decide, para que el precio frene al paso (`finish_chat_review`).
- **Al cliente no le llega nada de más.** Si el taller ya le escribió que está lista, el aviso automático no sale
  (`workshop_notice_told_by_person_internal`).
- **El botón «Lista para retiro» no espera a la factura.** La fila del mensaje sólo despierta a la pasada de cada minuto
  (`work_wake_ready_button` → `ready_button_run_internal`). Mover el trabajo toma dos tercios de segundo y puede fallar:
  dentro del mismo guardado, el mensaje esperaría o se perdería. Se mira una vez por aviso (`ya_se_miro`: la llave de su
  cambio ya existe), y si alguien movió el trabajo o cambió una línea después, manda esa persona.

## Deshacer, y volver a proponer

- «Deshacer» sirve mientras nadie haya movido el trabajo después, sin límite de minutos; devuelve el estado, la factura
  y la aprobación. Si ya se cobró o alguien lo siguió, no se toca y se dice por qué.
- Cuenta igual si alguien lo devuelve a mano por error dentro de un día (`claude_acts_follow_internal`).
- **Dos deshechas entre las últimas veinte** desde que se prendió, y el tipo vuelve a proponer, con un aviso en la
  campana. Una sola basta si tocó una factura o le mandó algo al cliente (`claude_act_rest_internal`). Que el cliente
  cambie de opinión no cuenta: quien lo devuelve a pedido de él no está corrigiendo a Claude (`pedido_cliente`).

## Dónde se ve

- **«Hoy» › Automático**: qué se movió, de quién es, y con qué se deshace (`claude_did_internal`). Entra también lo que
  movió el botón del cliente; ése no ofrece deshacer, porque devolver la tabla no devuelve su sí.
- **«Acuerdos»** (`/taller/claude`) y los ajustes del asistente. Se cambia rara vez, así que es una línea, «Hace solo
  4 de 6», que se abre: una fila por tipo con qué pasa en el chat, en qué queda —y el documento que sale con eso:
  factura o comprobante—, cómo le ha ido y su interruptor. Lo cambia quien puede editar los ajustes del taller
  (`claude_act_set_v1`). Lo que volvió a proponer se ve ahí mismo tres días, sin abrir el resto.
- Lo que la base dejó para una persona dice por qué, junto a su botón: «Con saldo», «La cambiaron después».

## El examen antes de prender

Los casos son momentos reales del taller, armados con lo que se sabía a esa hora: el estado, las líneas, los pagos y los
mensajes hasta ese minuto. La mitad son **trampas**: «hoy estaría lista», «lo demás está listo», «en eso estamos» cuando
el cliente pregunta por el diagnóstico, «ya pagué, voy en camino», el que aprobó y se arrepintió.

- **La vara es una sola:** ninguna «alta» equivocada. Lo que se le escapa y queda «media» no es una falla: espera su botón.
- **Lo que emite una factura se prende con momentos que no sirvieron para afinar la instrucción**: 40 donde sí y al menos
  10 parecidos donde no, corridos una sola vez. Con los mismos casos con que se corrige la instrucción, el examen sale
  bien siempre. «Ya está lista» pasó el 2026-12-29: de 40, dijo «alta» en 32 y las 32 estaban bien; en 23 parecidos,
  ninguna. De los 40, 7 los escribió el taller, 12 son la plantilla que mandó una persona y 21, frases que escribió otro
  modelo sin saber cómo está hecho el lector, puestas en el minuto real en que se terminó un trabajo.
- Lo que no emite nada se prende con lo que hay: en 60 días hubo seis síes limpios, cinco fechas y tres «la estoy
  reparando». Se deshace con un toque y a la segunda vuelve solo a proponer.
- **Una instrucción nueva se examina antes de leer un chat de verdad.** Un caso con `"instruccion": "siguiente"` en su
  contexto corre con `chatReviewNextSystemPrompt`; un chat nunca la trae. Antes había que publicar la instrucción para
  poder probarla.
- Un modelo nuevo que se equivoque en uno de estos pasos no reemplaza al anterior (`claude_exam_queue_internal` los marca
  como delicados).
- Lo que la instrucción tuvo que aprender: el futuro y el condicional no son «lista»; «empezar» es salir del estado de
  partida, no cualquier «estamos trabajando»; contar cómo anda la bici es habérsela llevado, y pagarla no.

## Lo que ya se mueve solo por otra regla

No se repite aquí. El sí con el botón, el enlace, la firma o en el mesón y el presupuesto enviado:
[claude-en-los-chats.md](claude-en-los-chats.md) («El siguiente paso»). La factura al terminar y al anular:
[flujo-del-trabajo.md](flujo-del-trabajo.md). Los correos de proveedores y couriers, lo que dicen en su chat y la
transferencia que sale de «Hoy» con su comprobante: [lo-que-debe-un-proveedor.md](lo-que-debe-un-proveedor.md) y
[supplier-box-contract.md](supplier-box-contract.md). El banco: [bank-reconciliation-contract.md](bank-reconciliation-contract.md).
Que un trabajo salga de Repuestos cuando llega la pieza sigue en sombra: [job-parts-contract.md](job-parts-contract.md).
Que un repuesto **ya se pidió**, dicho en el chat, se propone y lo confirma una persona siempre: no tiene
`claude_act_` ([claude-en-los-chats.md](claude-en-los-chats.md), «Ya se pidió»).

## Los proveedores

Lo que un proveedor escribe y cambia algo ya se hace: lo que no tiene vuelve a «falta», el precio que subió entra con su
cotización y la deuda se anota ([lo-que-debe-un-proveedor.md](lo-que-debe-un-proveedor.md)). **«Despachado» y «llegó» no se
leen del chat a propósito**: medido el 2026-12-29 pedido por pedido, el correo del proveedor o del courier los dijo antes
en todos menos uno, y en ése el chat decía que todavía no salía. Lo que se demora es lo que viene después: la caja está en
el taller y pasan días hasta que alguien la ingresa.

## Lo que costó algo

- **Tres semanas apagado sin que nadie lo notara.** El modo era un selector de un toque y nada anotaba quién lo cambiaba:
  el 9 de diciembre pasó a «Sólo propone» al recorrer la pantalla. Por eso hay un interruptor por tipo, y quién y cuándo
  se cambia cada ajuste lo guarda la base (`quien-hizo-cada-cambio.md`).
- **Un sí al mismo total no era el mismo presupuesto.** Se compara la versión enviada, línea por línea.
- **«Deshacer» a los diez minutos no servía** para algo que nadie vio hacer: el límite es que nadie lo haya movido.
- **Dijo que está lista y siguió anotando.** De doce «ya está lista» escritos a mano, en dos alguien agregó una línea a
  los pocos minutos: la factura habría salido sin ella. Por eso `cambio_despues`.

Pruebas: `supabase/tests/what_claude_does_alone.sql`, `supabase/tests/chat_review_act.sql`,
`supabase/functions/_shared/chat_review_test.ts`, `test/widget/chat_review_page_test.dart`,
`test/widget/ai_assistant_panel_test.dart`, `test/unit/chat_review_service_test.dart`.
