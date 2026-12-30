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
| `staff_clock_mark_v1(persona, in\|out)` | Marca, con la hora de la base. Devuelve la hora que quedó |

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

Hasta el 2026-12-29 el reloj escribía directo en la tabla, donde sólo escribe
quien maneja personal. Con otra cuenta ni aparecía, y para marcar había que
volver a la compartida.

Pruebas: `supabase/tests/each_one_marks_with_their_own_account.sql` y
`test/widget/kiosk_opens_today_test.dart`.
