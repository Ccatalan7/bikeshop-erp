# Quién usa el computador del taller

El computador del mesón lo usan varias personas. Este documento dice quién
marca su turno en él, con qué cuenta queda y cómo se cambia. Para leer quién
hizo un cambio después, está
[quien-hizo-cada-cambio.md](quien-hizo-cada-cambio.md); para dejarle lo
pendiente a quien sigue, [repartir-y-traspaso.md](repartir-y-traspaso.md).

## El reloj control

`KioskModePage` («Kiosko RRHH» en la barra derecha y en Herramientas del
teléfono; `/hr/kiosk`) sirve con la cuenta de cualquiera que trabaje en el
taller (`CurrentUserProfile.canUseClock`). La app no escribe en `attendances`:
pregunta y marca por dos funciones (20261231086000).

| Función | Qué contesta |
|---|---|
| `staff_clock_v1()` | A quién puede marcar esta cuenta: nombre, cargo, foto y desde cuándo está adentro. Ni sueldo, ni RUT, ni horas |
| `staff_clock_mark_v1(persona, in\|out, salida olvidada)` | Marca, con la hora de la base. Devuelve la hora que quedó |

- **A quién marca cada cuenta.** Quien maneja personal, a todos. El resto, a sí
  mismo y a quien no tiene cuenta, que si no nunca podría marcar desde ahí. Un
  compañero con cuenta marca con la suya.
- **Corregir una hora** sigue siendo sólo de quien maneja personal: las reglas
  de la tabla no cambiaron.
- **Apretar dos veces** no hace dos marcas, tampoco si la respuesta se perdió:
  la segunda contesta la hora de la primera.
- **Desde dónde** queda en `location_check_in` y `location_check_out`:
  «Tienda», «Teléfono» o «Navegador», según la cabecera de la app. Una cabecera
  rota nunca detiene una marca.
- **La lista** se pone al día cuando alguien marca en otro aparato, por el aviso
  de `attendances`. Antes releía dos tablas cada minuto con el panel abierto.
- **Las horas** se muestran en la hora del taller (`shopTime`), no en la del
  equipo.
- **En el computador del taller**, con el cambio de turno encendido, marca a
  cualquiera, esté la cuenta que esté: lo respalda el equipo y no la sesión
  (`shop_clock_v1`). El panel es otro (`ShopClockPanel`), con los mismos nombres
  de la pantalla de entrada.

Hasta el 2026-12-29 el reloj escribía directo en la tabla, donde sólo escribe
quien maneja personal. Con otra cuenta ni aparecía, y para marcar había que
volver a la compartida.

Pruebas: `supabase/tests/each_one_marks_with_their_own_account.sql` y
`test/widget/kiosk_opens_today_test.dart`.

### La salida que se olvidó (apagado, 2026-12-30)

Quien se iba sin marcar quedaba adentro toda la noche. A la mañana siguiente el
reloj le ofrecía «salida» con la hora de ahora: para entrar había que cerrar
antes una jornada de 24 horas, y alguien la corregía después a mano.

Con el interruptor encendido, una entrada de un día del taller que ya terminó
(`shop_day_ends_internal`, las cuatro de la mañana) no es estar adentro. El reloj
la dice aparte, en `forgot`: cuándo entró, qué hora se sugiere y de dónde sale. Al
marcar la entrada se abre «Salida de ayer» (`askForgottenExit`) con esa hora, que
se cambia ahí mismo.

| Qué hace la persona | Qué queda |
|---|---|
| «Guardar y entrar» | La de ayer cerrada a esa hora y la de hoy abierta, de una vez |
| «Entrar sin la hora» | La de hoy abierta. La de ayer en `review`: no suma horas y sale en Asistencias como «Sin salida» |
| Cierra la ventana | Nada. Al volver a marcar la entrada, pregunta de nuevo |
| Marca con una app anterior | Lo mismo que «Entrar sin la hora» |

- **Marcar todo junto al cierre no es olvidarse.** En el taller casi todas las marcas
  se escriben más tarde, muchas la entrada y la salida juntas al cerrar, con la hora
  corregida a mano. El mismo día no se pregunta nada, y una jornada escrita otro día,
  de una vez o en dos pasos, no queda como puesta después.
- **No detiene a nadie.** Una hora que no calza con esa jornada, o una que la tabla
  rechaza, deja la de ayer por revisar; la entrada de hoy ya está puesta.
- **La hora sugerida** es la que esa persona suele marcar ese día de la semana: la
  del medio de las últimas seis, con tres al menos, al cuarto de hora. A menos de un
  cuarto de hora del cierre, o sin historia, es la de cierre. Con las marcas de seis
  meses acertó más que el cierre solo, que la salida de un compañero ese día y que
  sumarle a la entrada lo que suele trabajar.
- **En los cuatro lugares donde se marca la entrada:** el reloj control
  (`KioskModePage`), su panel en el computador del taller (`ShopClockPanel`), la
  pantalla de entrada (`ShopLockScreen`) y «Marcar» en «Hoy» (`ShopMarkEntry`).
- **Quien marca por otro** ve la misma ventana, con el nombre de quien no marcó. La
  firma es de la cuenta que la puso.
- **Con el cambio de turno**, la salida de ayer puesta hoy no saca del computador a
  quien ya entró hoy (`shop_computer_someone_left`).
- **La hora queda firmada como puesta después** en `record_changes` (clase
  `attendance`), la ponga el reloj o una persona en Asistencias, y también lo que se
  le corrija más tarde. Una salida marcada al irse no deja nada
  ([quien-hizo-cada-cambio.md](quien-hizo-cada-cambio.md)).
- **No le avisa a nadie y no toca los sueldos.** Las horas se cuentan como siempre
  al recibir su salida; una jornada sin salida no suma en Inicio ni en Asistencias.

Se enciende con `company_settings.forgotten_exit_mode` en `on`; sin fila, el reloj
contesta y marca como antes (20261231350000). Al apagarlo, lo que quedó en `review`
sigue en Asistencias hasta que alguien le ponga su hora.

Pruebas: `supabase/tests/the_exit_someone_forgot.sql`,
`test/unit/forgotten_exit_test.dart`, `test/widget/forgotten_exit_test.dart` y
`test/widget/attendance_exit_put_later_test.dart`.

## Cada persona con su cuenta (apagado, 2026-12-30)

Medido en 75 días: 555 acciones quedaron a nombre de una cuenta cuya persona no
estaba. 387 después de que se fue, 142 en días en que no vino y 26 antes de que
llegara. Un tercio no era el cambio de turno: era abrir en la mañana con la
sesión de ayer.

El computador del taller sabe quién lo está usando. Se entra una vez al día con
el teléfono, se vuelve con un toque, y al marcar la salida se deja de estar.
**Sólo pasa en los equipos agregados como del taller**: el resto sigue igual.

### Encenderlo y apagarlo

Configuración › Computador del taller (`ShopComputersPage`,
`/settings/shop-computer`), con la cuenta de quien maneja al equipo:

1. «Cada persona entra con su cuenta» lo enciende (`shift_session_set_mode_v1`,
   que escribe `company_settings.shift_session_mode`). Solo, no cambia nada.
2. En el computador del taller, «Agregar» lo marca y le pone nombre. Ahí aparece
   la pantalla de entrada.

Apagarlo devuelve los equipos a como estaban y cierra las sesiones que quedaban a
un toque; la que está en la pantalla sigue. Sirve desde cualquier aparato, también
desde el teléfono de quien administra.

La app de prueba lo ve apagado (`trying_new_things_internal`, 20261231209000), con
los datos de verdad. Ahí no suena ningún teléfono ni le llega un aviso a nadie, y
entrar con el número no se completa: se entra con la clave.

### Entrar

| Cómo | Cuándo | Qué comprueba la base (`shop_computer_entered_v1`) |
|---|---|---|
| Con el teléfono (`phone`) | La primera vez del día | El pedido lo aprobó esa persona, para ese equipo, hace menos de tres minutos |
| Con su clave (`password`) | Cuando quiera, desde «Entrar con la contraseña» | Su sesión se abrió con la clave recién |
| Con un toque (`touch`) | Si ya entró hoy y no ha marcado su salida | La misma sesión de esa entrada, en ese equipo |
| Como quedó (`kept`) | Cerca del horario y después de haber intentado | Que se pueda; a su dueña le llega un aviso. Nada puede frenar una venta |

**Con el teléfono:** el computador muestra un número, el teléfono suena y muestra
tres. Se toca el que es y se pone la huella o Face ID (`PhoneSignInPage`,
`/settings/entrar/:id`). Vale una vez, un minuto, para ese equipo. Un número que
no era lo bota y se pide otro. «No fui yo» para los pedidos de ese equipo por
cinco minutos.

- La primera vez que alguien entra, su teléfono crea una llave
  (`person_phone_keys`): una passkey en el navegador, una llave del almacén seguro
  en la app de Android. A la base llega sólo la parte pública; la huella no sale
  del teléfono.
- La función `shift-session` comprueba la firma y entrega el ingreso, de un solo
  uso. No guarda ni anota nada que sirva para entrar.
- El aviso (`push-notification`, tipo `SHOP_SIGN_IN`) suena a cualquier hora, porque
  lo pidió esa persona frente al computador, y no lleva el número.

**Entrar marca la entrada sólo si se aprieta** «Marcar» o «Marcar entrada»: de las
marcas salen los sueldos.

### Cambiar, irse y cerrar

- **Cambiar:** los nombres arriba a la derecha (`ShopPeoplePill`). Con un toque si ya
  entró hoy; si no, con su teléfono.
- **La cuenta es de alguien que no está** y hay otra persona: una línea arriba lo
  dice y ofrece el cambio (`ShopAccountBand`). No tapa nada.
- **Marcar la salida** es la señal. La hoja (`TodayCheckOutDialog`) pasa lo pendiente
  y ofrece en el mismo botón el cambio a quien sigue. Sin nadie con cuenta, ofrece
  cerrar. Quien trabaja sin cuenta marca igual y sale en la lista, pero no se le
  ofrece la cuenta: la hoja dice «Sin cuenta».
- **Quien se fue deja de estar a un toque**, marque desde donde marque
  (`shop_computer_someone_left`). Si era quien estaba en la pantalla, el computador
  termina primero y pide quién sigue.
- **Cerrar** deja la pantalla de entrada (`ShopLockScreen`), con quién está, a qué
  hora entró y el reloj control.

### Lo que pide además la huella

Sueldos, banco, contabilidad, usuarios y esta misma configuración
(`erpIsPrivate`, `ShopPrivateGate`). Con un toque se abre la cuenta y se trabaja;
esas páginas piden que su dueña se confirme, y se vuelven a tapar con cinco minutos
sin uso si hay otra persona adentro. Lo que estaba abierto se tapa y no se pierde.

Es para que nadie lea de pasada lo ajeno. **Lo que cada cuenta puede leer lo sigue
decidiendo la base**, y ningún permiso cambió. Inicio y «Hoy» muestran lo que ya
muestran a cada cuenta.

### Lo que estaba a medio escribir

Vuelve a quien lo escribió, y la persona que entra no lo ve.

| Qué | Dónde queda | Cuándo vuelve |
|---|---|---|
| Venta rápida: productos, cantidades, precios, método y lo recibido | Borrador en el equipo, por persona (`DocumentDraftKeeper`, `venta:rapida`) | Al abrir otra vez el panel, hasta 12 horas |
| Carro del punto de venta | Borrador en el equipo, por persona (`POSService.keepFor`, `venta:pos`) | Al entrar de nuevo, hasta 12 horas |
| Formularios con borrador: cliente, producto, proveedor, gasto, la ficha de la bici y los textos de un trabajo | `FormDraftScope`, como siempre | Al abrir el formulario |
| Mensajes y adjuntos sin enviar | `ChatProvider`, en la memoria | Al entrar de nuevo, si la app sigue abierta |
| Una tarea a medio crear, el panel abierto y las pestañas | `RightToolbarService.takePlace`, `WorkspaceManager` | Al entrar de nuevo |

Lo que no se puede guardar solo, como una bici que se está recibiendo o las líneas de
un trabajo, se muestra antes con el nombre de su pestaña: «Sin guardar de Ana ·
Trabajo nuevo». Se vuelve a guardarlo o se cambia igual
(`UnsavedWork.namesLost`; cada editor contesta con `lostToAnother`: nulo es que
vuelve solo, vacío que no hay nada que perder).

El cambio **espera lo que se está guardando** y no corta un cobro a la mitad
(`ErpShopHandover`). Una venta que se mandó y no contestó vuelve con la misma llave:
cobrarla otra vez no la duplica, tampoco si antes se vuelve al carro sin cambiar nada.

La venta rápida que vuelve lo dice, con el interruptor prendido o apagado: «Venta de
hace 2 horas» y «Vaciar», en el carro y al cobrar. Sin eso, lo que un cliente dejó a
medias se le cobraba al siguiente. Si el panel se cerró a mitad de un cobro, al abrirlo
espera en qué quedó: cobrada no vuelve.

### Cómo está hecho

- Base: `20261231090000_the_shop_computer_knows_who_uses_it.sql`. Las cinco tablas
  están cerradas y sólo se llega por funciones. Ninguna guarda una sesión.
- App: `lib/modules/shop_computer/`. `ShopComputerController` decide qué se ve;
  `ShopComputerGate` desarma el ERP de quien se va antes de abrir la otra sesión:
  nada de una persona se dibuja ni se guarda con la cuenta de otra.
- Quién entró, cómo y cuándo queda en `shop_computer_events`, y
  `shop_person_at_internal` lo usa para decir quién hizo cada cosa
  ([quien-hizo-cada-cambio.md](quien-hizo-cada-cambio.md)).
- En un trabajo real, con la cuenta de un mecánico (ensayado en producción con
  `rollback`, 2026-12-30): recibe una bici, le pone un repuesto, la avanza, vende,
  recibe y elimina un abono, cuenta la bodega y escribe en el chat del equipo, y todo
  queda a su nombre.

Pruebas: `supabase/tests/the_shop_computer_knows_who_uses_it.sql`,
`supabase/tests/the_shift_change_is_turned_on_from_settings.sql`,
`test/unit/shop_computer_controller_test.dart`, `test/unit/shift_leftovers_test.dart`,
`test/widget/shop_lock_screen_test.dart`, `shop_people_pill_test.dart`,
`shop_check_out_test.dart`, `shop_private_gate_test.dart`,
`shop_computers_page_test.dart`, `phone_sign_in_page_test.dart`,
`quick_sale_draft_test.dart` y `job_form_shift_change_test.dart`.
