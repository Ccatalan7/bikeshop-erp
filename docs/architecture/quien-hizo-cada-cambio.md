# Quién hizo cada cambio

El dueño, 2026-12-29: «hints o timestamps o alguna forma ultra minimalista de presentar que los cambios, algunos fueron
ejecutados por inteligencia artificial… poder diferenciar muy fielmente, de forma muy ordenada, pero que no sea invasiva
en términos de UI, la ejecución de acciones por parte de cada usuario, incluido el agente de IA».

La base firma cada cambio en la misma transacción; una sola lectura cuenta la historia de una cosa; una sola pieza la
muestra. Nadie firma por su lado.

| Parte | Dueño |
|---|---|
| Quién está en el taller y frente al computador | `20261231160000` · `shop_people_here_internal`, `shop_person_at_internal`, `shop_person_here_v1` |
| La firma | `20261231161000` · `change_actor_internal`, `sign_change`, la columna `change_actor` |
| Qué era y qué quedó | `20261231170000` · `record_changes`, `record_change` |
| La historia, las marcas y deshacer | `20261231180000` y `20261231191000` · `change_history_v1`, `change_marks_v1`, `undo_change_v1` |
| Quién hizo cada fila de «Hoy» | `20261231190000` · `agent_today_items.done_by` |
| La pieza | `lib/shared/widgets/change_mark.dart`; sus palabras, `change_mark_copy.dart` |

## La firma

`change_actor`: `{kind, source, user_id, name, on, ref, door, auto, depth, tx}`.

| `kind` | Es | `source` |
|---|---|---|
| `person` | Alguien con cuenta del taller, con su mano | `app` · `proposal` (aceptó lo que propuso Claude) · `assistant` · `bank` (confirmó la transferencia que avisó un banco, también con el botón de la notificación) |
| `claude` | Un modelo leyó algo y lo hizo | `chat` · `supplier_chat` · `review` · `after_hours` · `sheet` · `maintenance` (por SQL) |
| `customer` | El cliente, sin nadie entremedio | `whatsapp` · `link` · `web` · `account` |
| `supplier` | Llegó de su lado | `mail` · `portal` |
| `system` | Una regla, un reloj, el banco | `rule` · `clock` · `bank` · `function` · `sql` |

La base lo contesta en este orden: una firma puesta a mano (`change_sign_internal`), la **puerta** por la que entró el
pedido (`request.path`: `finish_chat_review` es Claude; `apply_whatsapp_job_action`, el botón del cliente), la persona, y
si no hay nadie, si fue un reloj o SQL.

- **Un permiso prestado no es una firma.** Un permiso de verdad trae su vencimiento (`exp`); el que una función se presta
  para poder escribir, no. Los avisos automáticos salían a nombre de quien movió el trabajo.
- **Una firma no se inventa ni se reescribe.** Sólo la escribe el disparador `zz_sign_change`. Lo de antes queda vacío.
- **Una puerta que la lista no conoce** queda como `function` con su nombre en `door`, y se muestra sin firma.
- **Nunca detiene un cambio.** Si falla, la fila queda sin firma. Cuesta 0,33 ms con una persona y 0,12 ms con lo demás
  (medido en producción, 29-dic-2026).
- Un guardado repetido no cambia el autor; un reverso es de quien lo hizo; una restauración trae las firmas que había.

**Una función nueva que corre sin sesión** (Edge con `service_role`, enlace de un cliente) se agrega a
`change_door_internal`. **Una historia nueva** lleva la columna, el disparador con su condición de recuperación y su
lugar en `change_events_…_internal`. Para ver qué falta anotar:

```sql
select change_actor->>'door' as puerta, count(*) from mechanic_job_timeline
 where tenant_id = '…' and change_actor->>'source' = 'function' group by 1;
```

## La cuenta no es la persona

El computador del taller queda todo el día con la cuenta de uno, y uno de cada cuatro cambios firmados con ella se hizo
con esa persona fuera y otra adentro. Se guarda la cuenta y el equipo (`on`), y **al leer** se cruza con las marcas de
entrada de esa hora, que se corrigen después:

- la persona estaba, nunca marca (el dueño) o no había nadie más: firma ella. Si también estaba otra que usa el ERP, la
  ficha lo dice («También estaba B.», `also`);
- no estaba y había otros: «Cuenta de V. · En el taller estaba B.» (`there`), con un computador en vez de una letra. Se dice
  dónde estaba cada uno, nunca quién fue;
- un teléfono es de su dueño: ahí no hay duda.

Los nombres de quiénes estaban los ven el dueño de la cuenta y quien lleva la asistencia (`there: []` para los demás).

## La huella

`record_changes` guarda de qué a qué en lo que antes no dejaba nada: del trabajo, plazo, prioridad, cliente, bici,
descuento y textos; de una línea, cantidad y precio; de un producto, nombre, precio web, visible y proveedor (el precio ya
estaba en `product_price_changes`); de un gasto, qué fue, categoría, proveedor, documento, monto, fecha y medio, menos lo de
su primer minuto (se arma en varias escrituras) y los sueldos, que se corrigen en su nómina; de una asistencia, la salida que
no se marcó al irse y se puso después (`exit_put_later`); del taller, cualquier ajuste (de los que parecen clave, sólo el
nombre). Lo que una persona corrige de una sentada, menos de diez
minutos, es un solo cambio; si vuelve a como estaba, no queda ninguno. Un ajuste deja cada toque.

## La lectura

- `change_history_v1(tipo, id, antes_de, cuántos)`: lo último primero.
- `change_marks_v1(tipo, ids[], datos[])`: lo último de cada dato y lo último de todo (`last`). Una lista pide `last`.
- Tipos: `job`, `invoice`, `order`, `task`, `product`, `expense`, `setting` (el id es la clave del ajuste), `attendance` (la leen
  quien lleva la asistencia y la persona de esa marca).
- **El asistente la lee solo**: encuentra los cálculos de la base por su nombre y su descripción (`comment on function`),
  y con eso contesta «¿quién cambió el plazo de este trabajo?». Lo que haya que saber para no acusar a nadie va escrito
  en esa descripción.

La base manda códigos, cifras y nombres; las palabras las pone la app. Lo que se movió solo lo firma `system`, con quien
lo causó en `cause`, y en la historia va dentro de lo que lo causó (`then`). Un aviso que salió por WhatsApp y por correo
es uno solo, a la hora del primero. Una compra registrada trae su monto: un pedido puede tener dos facturas.

`undo_change_v1` deshace lo que aplicó Claude o lo que se movió solo, si sigue siendo lo último de ese dato; si alguien
lo cambió después, contesta `changed_later`. Pagos y facturas se corrigen con lo suyo. La ficha lo ofrece (`undo_id`) para
lo que salió de un chat y, desde `20261231830000`, para lo que una regla pasó a «Terminado» o a «Entregado»: antes decía
«Automático» y había que moverlo a mano, y así la regla no se enteraba de que se había equivocado.

## La marca

**Sale sólo donde el autor importa** (dueño, 2026-12-29: «que esté a la vista lo que precisamente tiene que estar a la
vista»): Claude, el cliente, el proveedor, algo que se movió solo u otra persona. Lo que hizo quien mira (`mine`: lo dice
la base, porque la cuenta no basta) y lo que no se sabe no se marcan; están en la historia.

- **Letras, se sabe quién del taller; dibujos, lo demás.** La inicial en un círculo; `IA`; un computador si la cuenta es de
  alguien que no estaba; silueta del cliente, camión, rayo. Todos chicos y en el mismo gris: ninguno lleva color propio.
- **En una lista larga, sólo lo que nadie del taller movió** (dueño, 2026-12-31: «lo que no he visto son esos hints
  ultraminimalista… que marquen dónde ha participado Claude en acciones automatizadas, como cambios de status en la tabla
  de trabajos»). `IA`, o el rayo si se movió solo por el cliente o por una regla. Lo que cambió con lo que hizo una persona
  (mandó el presupuesto) no se marca: con la firma de todos, cada fila tendría una y ninguna diría nada.
- **La hora sólo donde no se confunde con el dato.** «30/12/2026 IA 16:02» se leía como una entrega a las 16:02: junto a una
  fecha o un estado va el signo solo, en la línea del nombre del dato, y la hora al tocarlo.
- **Un mensaje lo firma quien lo escribió** (`nobodyTyped`, 2026-12-31). Los avisos del taller salen con la cuenta de quien
  movió el trabajo, y lo que contesta Claude, con la de quien lo prendió: la lista de chats decía «Vicente: Comprobante» y
  «Tú: Hola…» de cosas que ninguno escribió: 142 de los 411 mensajes que mandó el taller en dos semanas (130 avisos y 12
  de Claude). Llevan el rayo o `IA` en vez de un nombre. El presupuesto y un cambio por aprobar los manda alguien, y llevan
  el suyo.
- **Un total no lleva la firma del último.** «Pagado» dice «2 pagos ›» y al tocarlo sale cada uno con su autor (`ChangeTally`).
- **Lo que ya está dicho no se repite.** En «Automático» no hay rayos, ni `IA` donde el texto dice «Claude respondió».
- **Se toca y se abre**, pegada en el computador y desde abajo en el teléfono: quién y por dónde, qué era y qué quedó, la
  frase del chat, «Deshacer», «Ver chat» y «Toda la historia». Nada se abre al pasar el mouse.
- **De un texto, lo que decía antes.** Lo nuevo ya está en la pantalla; el diagnóstico que alguien reescribió, no: va
  debajo, «Antes: …». Se guardan 280 letras de cada lado.
- **La historia dice una vez lo que cada fila repetiría** (`changeOrigin`): de quién es la cuenta y quién estaba, una vez
  por día; por dónde avisó el proveedor, mientras no cambie. En voz alta va en todas. Con qué lo hizo el cliente (su
  botón, su firma) no se calla: es la prueba.
- En una pantalla táctil se toca en 48 aunque mida menos (`ChangeMarkReach`), sin quitarle el toque a otro control.

| Dónde | Qué lleva |
|---|---|
| Detalle del trabajo | Estado, prioridad, plazo y cada texto; «Historia» (el reloj) en el encabezado, haya marcas o no |
| Tabla de Trabajos y sus tarjetas | Pegado al tiempo del estado (`IA 2 h`) y al lado del plazo, sólo lo que nadie del taller hizo con su mano (`RecordChange.alone`); el menú del estado dice quién, cuándo y con qué frase, y abre la ficha |
| Lista de chats | Antes de la última línea, `IA` o el rayo en vez del nombre, si no la escribió una persona |
| Chat | El rayo junto a la hora de lo que salió solo; lo que contestó Claude ya dice «Claude». En la franja del trabajo, al lado del estado (`AloneMark`) |
| Producto o servicio | Al lado del precio y del precio web, en el panel y en su ficha |
| Factura | Estado; en «Pagado», cuántos pagos |
| Llegó la caja | Quién la ingresó |
| Gasto | En la línea del monto, lo último que se corrigió; si fue quien mira, el reloj. Uno que nadie tocó no lleva nada |
| Tarea | Cada línea de «Actividad» |
| Asistencias | En la semana, junto a la hora; en el detalle, «Puesta después», también si la puso quien mira |
| «Hoy» | En el margen de lo hecho y lo automático, que en la lista corta son una sola historia; se toca la fila entera, y ahí se deshace |
| «Acuerdos» y ajustes del asistente | Cada interruptor; el modo, sólo en «Acuerdos» |

En una pantalla nueva: `ChangeMarksScope(kind, ids, version)` alrededor y `ChangeMark(recordId, slot)` al lado del dato
(`showTime: false` si la hora se confunde), y `ChangeHistoryButton` en el encabezado.
En una lista, `slots: ['last']` y `showWhat: true` (`IA 16:42 · Plazo`). Si la lectura falla, no hay marcas y la pantalla
sigue igual.

## Interruptores (`company_settings`)

`change_sign_mode` = `off` deja de firmar · `record_changes_mode` = `off` deja de anotar qué cambió · `change_marks_mode`
= `off` deja las pantallas sin marcas. Sin fila, encendidos.

## Trampas

- Lo que falla en el `declare` de una función no lo atrapa su propio `exception`: lo que puede fallar se lee en el cuerpo.
- `now()` es la hora de la transacción: dos cosas de una misma operación tienen la misma. Crear va primero; lo demás, por
  su id. `started_at` de `inventory_accounting_operations` es la del reloj: con ella, en 219 de 550 facturas «Creada»
  quedaba después del pago hecho en el mismo guardado. La hora de crear es la del documento.
- Las palabras se prueban con los códigos que la base permite (sus `check`), no con los que uno recuerda: con datos
  inventados todo se leía bien y, con 262 historias reales, la recepción aceptada no decía cómo porque la base guarda
  `signature_link`. Si la base suma un código, `one_story_per_thing.sql` falla y dice dónde escribirlo.
- La letra del ERP no trae «→»; en la web sale un cuadrado hasta que baja otra. En la marca va dibujada.

Pruebas: `supabase/tests/{who_is_at_the_shop,every_change_is_signed,what_changed_leaves_a_trace,one_story_per_thing,today_says_who_did_it}.sql`,
`test/widget/{change_mark_test,task_activity_test}.dart` y `test/unit/change_mark_copy_test.dart`. Lienzo:
https://claude.ai/artifact/FjAbfvxfCvbzksyysXUVbt.
