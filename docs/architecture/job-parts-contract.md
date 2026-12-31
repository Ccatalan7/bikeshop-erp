# El repuesto de cada trabajo

Cómo se sigue lo que le falta a una bicicleta, de por pedir a puesto, desde el
2026-12-18. La base es `20261218030000_the_part_each_job_waits_for.sql`; la pantalla
está en `canonical-ui-surfaces.md` («El repuesto de cada trabajo»).

## Por qué

El dueño (2026-12-17): «que se pueda ligar formalmente ese repuesto que al principio va
a ser estatus como de a pedirlo, luego que ya quede linkeado al pedido mismo y que se le
haga ahí como que tenga una especie como de seguimiento ahí mismo en el estatus para que
la persona o cuando haya un cambio de turno y todo pueda saber que ya se pidió».

El ERP ya sabía qué lleva cada trabajo, qué hay y qué viene en cada pedido, y nadie lo
juntaba. Lo que faltaba se anotaba a mano (`supply_needs`) y **ninguna de las anotadas
avanzó nunca**, ni las de bicicletas entregadas hacía meses: lo que se anota a mano
tampoco se pone al día a mano. Medido con los trabajos que esperaron uno desde
septiembre: lo típico es una semana, y en los que más demoraron **los días se fueron
antes de pedirlo**, no en el transporte.

## De dónde sale

Nada de esto se anota. `job_parts_settle_internal(tenant)` pone al día la lista entera:

1. **Falta** lo que pide una línea de un trabajo que sigue adelante (con el sí del
   cliente o ya en el taller) y no hay. Lo que hay se reparte **por orden del sí**: una
   unidad es de quien dijo que sí primero. Si no alcanza para otro, se pide ese día y no
   cuando llega la caja.
   Un trabajo **facturado antes de terminar** (un abono) se mira igual: su factura ya
   sacó los repuestos del stock, así que se le devuelven a la cuenta para no restarlos
   dos veces (`20261231560000`). Hasta el 2026-12-31 quedaba fuera y la falta se borraba
   sola, justo cuando el cliente ya había pagado.
2. **Otra marca sirve** en lo que no se elige por marca (`job_part_key_internal`):
   cámara, cadena, missinglink, pastillas, piñón y motor de la misma medida, con las
   necesidades de «Lo que no puede faltar». Un cassette, un neumático o un sillín los
   eligió el cliente: sólo sirve el mismo producto.
3. **Se une a lo que lo trae** (`supply_need_links`, uno vivo por repuesto): el pedido
   leído del correo o del portal, el escrito desde el ERP o el hecho por fuera. Uno
   escrito por chat pasa a ser su pedido en cuanto llega el correo. Un pedido que entró
   sin eso lo suelta.
4. **Llega** cuando entra al stock, y queda **puesto** cuando el trabajo termina.

«Lo que no puede faltar» descuenta lo que llevan esos trabajos antes de decir cuánto queda
(`20261218034000`): primero del estante, después de la caja que llegó y al final de lo que
viene. Lo de un trabajo va aparte en el pedido, en «Para trabajos».

Corre al leer la tabla (`job_parts_v1`) y en la pasada de los pedidos, cada diez
minutos. Dos lecturas a la vez no anotan dos veces: la segunda sólo lee. Los trabajos de
prueba van al final de la fila y no salen en «Hoy».

## Cuándo llega

`supplier_order_arrival_internal` da tres cosas:

- `on`: el día en que debiera llegar. Sin despacho, lo que ese proveedor demora
  normalmente; despachado, lo que demora su transporte. Se corre al próximo día que el
  taller abre.
- `latest`: lo más que ha demorado. **Es la única fecha que se le promete a un cliente.**
- `late_days`: cuánto lleva atrasado.

`supplier_days_internal` lo saca de los últimos ocho pedidos de un año que llegaron. Un
proveedor sin historia va con siete días.

## A quién se le pide

Al último que la vendió y todavía trae esa marca (`buy`). Si a quien se le compraba la dejó y no hay
otro (`left`, 2026-12-31), el trabajo lo dice, «Ya no trae …», ofrece «Buscar quién lo tiene» y no
entra al pedido de nadie. Qué dejó cada proveedor lo dice `supplier_left_brands_internal`
(`hoy-stock-y-precios.md`, «A cuánto sale hoy»).

## Lo que decide una persona

`job_part_decide_v1(need, acción, detalles)`: `here` ya está aquí · `ordered` ya se pidió,
a quién y para cuándo · `not_there` no viene en ese pedido · `drop` ya no hace falta ·
`back` deshacer. Lo que dijo una persona no se discute: no se vuelve a unir a un pedido
que alguien soltó, ni se vuelve a anotar lo que alguien sacó.

**El número del ERP tampoco le discute a quien fue a mirar.** Si alguien anota que falta
algo que el ERP cree tener, sigue faltando hasta que entra una unidad nueva
(`job_part_entered_internal`). Es, además, la mejor señal de que ese producto hay que
contarlo.

En REPUESTOS sin nada que falte, `unknown` viene con los productos que lleva el trabajo
para elegir cuál, y «Hoy» lo pregunta.

### El taller ya le dijo al cliente que lo pidió (2026-12-31, `20261231710000`)

El 30-dic un cliente supo por el chat que sus neumáticos venían la semana siguiente, y el
trabajo siguió «por pedir»: otra persona podía pedirlos de nuevo. Quien ya lee los chats lo
deja propuesto (`claude-en-los-chats.md`, «Ya se pidió») y **una persona lo confirma**; nunca
se anota solo.

- **Un solo dato:** `heard` en cada repuesto que falta (`job_parts_display_internal`): qué se
  escribió, quién, cuándo, para cuándo y de quién. De ahí lo leen el panel, la línea de la
  tabla («por confirmar»), «Hoy», el Inicio, el chat del equipo y el asistente. Una pantalla
  nueva lee ese campo; no busca la propuesta por su cuenta.
- **«Ya se pidió» y «Todavía no»** contestan la propuesta entera
  (`chat_review_action_command_v1`): si el mensaje hablaba de dos piezas, quedan las dos.
  Por dentro es `job_part_decide_v1` con `ordered`. Anotarla a mano también la contesta, y
  «Deshacer» la deja otra vez por confirmar.
- **Mientras espera, no entra sola a un pedido**: se suma a mano (`stock_orders_internal` y
  `StockNeedsController` dicen lo mismo).
- **Confirmada, el cliente ya lo sabe:** el mensaje que se lo dijo queda en `job_part_tells`
  con sus palabras, y no se le ofrece avisarle de nuevo.
- La fecha y el proveedor van sólo si se dijeron. Si no, queda «ya pedido».

Interruptor: `company_settings.chat_part_ordered_mode`: `off`, `shadow` (sin fila: queda
anotado lo que habría propuesto y nadie lo ve) u `on`. En `on` desde el 2026-12-31.

## El cliente

Se entera de dos maneras, y la pantalla, los chats y el ERP saben qué fecha se le dijo
(`job_part_told_internal`):

- **Lo escribe una persona.** «Avisarle» deja el mensaje en su chat. `job_part_tells`
  guarda para cuándo, y **cuenta sólo si salió un mensaje que nombra ese día**.
- **Lo avisa el ERP** (`20261218032000`), como los demás avisos del taller: `part_ordered`
  cuando todo lo que falta ya está pedido, media hora después, por si hay que corregir;
  `part_late` cuando la fecha que se le dijo vence mañana o ya venció y hay otra más
  tarde. Sólo de un trabajo en REPUESTOS. Se mira otra vez justo antes de salir: si llegó,
  si cambió la fecha o si se lo dijo una persona, no sale lo viejo.

El aviso nace apagado: `company_settings.job_parts_tell` dice `on`, o los números con que
se prueba. Las plantillas son `taller_repuesto_pedido_v1` y `taller_repuesto_atraso_v1`.

**Cómo se nombra la pieza** lo dice la base (`job_part_short_internal`,
`job_part_spoken_internal`): primero su categoría, con la misma palabra que lleva el
presupuesto; si no tiene, la palabra con que parte el nombre. Una marca o un código es «un
repuesto». El texto evita concordar: «estamos esperando {pieza}» sirve para el volante y
para las pastillas.

## Claude

- **En el chat de un cliente** lee en qué va cada repuesto, a más tardar cuándo llega y qué
  fecha se le dijo (`chat_review_job_card_internal`): lo que contesta calza con lo dicho.
- **En «Hoy»** pone lo que falta pedir, lo que nadie anotó, y quién espera cada pedido. Un
  pedido atrasado que alguien espera sube arriba. Lo que el taller dijo que ya pidió va en
  esa misma fila, con el mensaje a la vista.
- **En el asistente**, «¿en qué va lo de Marcela?»: `search_workshop_jobs` trae
  `waitingFor` (`assistant_query_workshop_jobs_v4`, `20261218033000`). El servidor del
  asistente exige exactamente los campos que conoce: **un campo nuevo es una versión nueva
  de la función**, y primero va la base.

Claude prepara el pedido y escribe la pregunta al proveedor; pedir, pagar y contestarle al
cliente lo hace una persona.

## El estado del trabajo

`company_settings.job_parts_wait_mode`:

- sin fila, `shadow`: se ve todo y **no se mueve ningún trabajo**;
- `on`: el que está en COMENZAR y le falta algo pasa a REPUESTOS, y vuelve solo a donde
  estaba cuando llega lo último. Uno en curso no se mueve: tiene otras cosas que
  hacerle. Lo que alguien movió se queda donde lo puso;
- `off`: ni mira ni muestra.

**Sigue en sombra (2026-12-17).** De los dos trabajos que habría mirado en nueve días,
uno tenía la pieza en el taller y un stock bajo cero: moverlo habría parado una bicicleta
que se podía hacer. Se enciende cuando la bodega esté contada
(`stock-count-contract.md`). Mientras, la tabla igual lo muestra y «Ya está aquí» lo
corrige en un toque.

`mechanic_job_parts_waits` guarda cada espera: cuándo empezó, cuándo terminó y si el ERP
lo movió.

Reemplazó la sombra de `20261207210000` (B6.4), que miraba con siete disparadores en cada
guardado de una línea, un estado o un producto. Se retiró en `20261218031000`. **Un
disparador de una tabla caliente se quita con el taller cerrado y cada tabla en su
transacción**: ensayarlo en horario, aunque termine en `rollback`, bloqueó a quien estaba
guardando.

## Pruebas

`supabase/tests/the_part_each_job_waits_for.sql`,
`supabase/tests/the_customer_knows_when_the_part_arrives.sql`, `test/unit/job_parts_test.dart`,
`test/widget/job_parts_panel_test.dart` y, para el pedido, `test/unit/stock_needs_test.dart`.
De «ya se pidió»: `supabase/tests/what_the_chat_says_was_ordered.sql` y
`test/widget/agent_today_ordered_test.dart`.

## Falta

- Que el dueño apruebe los textos de los dos avisos, para encenderlos.
- El plazo en el presupuesto, antes del sí.
- «Usar ésta» cuando hay otra marca que sirve: hoy descuenta la que dice la línea y la
  que se puso queda bajo cero.
