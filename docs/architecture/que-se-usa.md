# Qué se usa de la app

El dueño, 2026-12-29: «que esté a la vista lo que precisamente tiene que estar a la vista». Eso se
decide con lo que el taller usa de verdad, y hay dos lugares donde mirarlo:

| Qué | Dónde |
|---|---|
| Qué se **guarda** (cobros, medios de pago, gastos, estados, mensajes) | Las tablas de cada cosa, con cuántas veces y por quién |
| Qué se **abre** (pantallas y paneles de la barra derecha) | `screen_opens` (`20261231300000`), desde la versión 1.25.0 |

`screen_opens` es una cuenta por cuenta de usuario, día y pantalla. La dirección va sin números, nombres
ni consulta («/taller/pegas/:id»; un panel es «panel:quicksale»). No guarda qué había en la pantalla, de
quién era ni a qué hora.

- **La app** suma en memoria y manda junto cada cinco minutos (`ScreenOpens`,
  `lib/shared/services/screen_opens.dart`). Si no llega, se pierde sin aviso: es una cuenta, no un dato.
  La app de prueba no cuenta, porque ahí abrimos pantallas nosotros.
- **La base** la recibe con `note_screen_opens_v1`: sólo del equipo, y lo que no calza se ignora.
- Un control que no es una pantalla (importar, columnas) se cuenta con su nombre:
  `ScreenOpens.shared.panel('productos:importar')`.

## Cómo se lee

Con `scripts/db/query.sh`, de a dos semanas por lo menos, y separando la cuenta del computador del taller:

```sql
select screen, sum(opens) veces, count(distinct user_id) cuentas, count(distinct day) dias
  from public.screen_opens
 where tenant_id = '<taller>' and day > current_date - 14
 group by 1 order by 2 desc;
```

Lo que nadie abrió en un mes sale del menú; lo que cada cuenta abre todos los días va arriba. Que se
abra poco no siempre es motivo para sacarlo: un cierre de mes se abre una vez y no puede faltar.
