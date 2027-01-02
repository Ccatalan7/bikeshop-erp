# Agent Database Contract

Single entry point for Claude Code — the only agent since 2026-12-06 — doing
Supabase/database work in this repository. Read this before the first
database command of a task.

This file routes. It does not duplicate policy.

| Question | Authoritative document |
|---|---|
| What may I use, what is safe, what needs a human? | `docs/runbooks/STAGING_SUPABASE.md` |
| Which exact command do I run? | `docs/development/SUPABASE_WORKFLOW.md` |
| Backup and recovery | `docs/runbooks/DATABASE_BACKUP_AND_RESTORE.md` |
| Key migration and rotation | `docs/development/SECURITY_REMEDIATION_2026-07-12.md` |

If those two first documents ever disagree, `STAGING_SUPABASE.md` wins and the
disagreement is a bug to fix in the same task.

## The one rule that resolves most confusion

**All SQL goes through `scripts/db/query.sh`. The Supabase CLI never runs SQL.**

The CLI is control-plane/metadata only — projects, secrets, Edge Functions,
backups, and post-verification migration-history registration — and is invoked
through `scripts/supabase_cli.sh`, never as the bare binary.

`functions delete` cuenta como cambio destructivo del plano de control: el
wrapper lo rechaza salvo que `VINABIKE_SUPABASE_DESTRUCTIVE_CONFIRM` sea el
project ref revisado (verificado 2026-09-03 al borrar una función de prueba
propia). Un deploy no lo necesita.

**Ensayar en producción una migración que altera una tabla caliente
(2026-12-11).** Un `alter table` toma la tabla entera (`ACCESS EXCLUSIVE`)
hasta el `rollback`, y desde el Mac cada sentencia cuesta ~200 ms: con treinta
afirmaciones sueltas, `products` quedaba ~8 s sin tienda ni caja. Así se hizo
`supabase/tests/hidden_products_leave_google.sql`:
- la migración crea primero sus funciones y deja el `alter table` y el
  disparador al final;
- la prueba prepara antes del marcador `-- @migration` todo lo que no es esa
  tabla y crea sus afirmaciones como una función de la sesión
  (`pg_temp`), que se llama una sola vez;
- las filas de la tabla alterada se insertan **después** de la migración: un
  `insert` antes deja eventos de disparador pendientes (los diferidos de
  `products`) y el `alter table` responde «cannot ALTER TABLE "products"
  because it has pending trigger events».
El ensayo es la prueba con la migración pegada en el marcador, sin su
`begin`/`commit`; `products` quedó tomada ~1 s.

**Nunca se ensaya en producción lo que junta el taller entero en memoria
(2026-12-20).** La captura de `create_backup` armaba 75 tablas en un `jsonb`.
Llamarla dos veces en un ensayo con `rollback` reinició la base: la máquina
tiene 904 MB y un `rollback` no devuelve la memoria. Fue un domingo a la 1:45 y
volvió sola en segundos. Esa captura ya no existe (R-146).
- Un `jsonb` armado con `jsonb_agg` pide en memoria más de diez veces lo que pesa
  guardado. Lo que junta muchas tablas va por partes: una fila por tabla, en una
  sola sentencia (`insert … select`), con una función `stable` que arma cada una.
- La memoria de algo así se mide en la copia local con filas inventadas del mismo
  tamaño, leyendo `VmHWM` del proceso en `/proc/<pid>/status` del contenedor.
- Antes de ensayar una función que junta filas, se mira cuánto junta con el
  catálogo (`pg_table_size`, `reltuples`), que no lee las tablas.
- Que una lista de tablas cambió bien se prueba comparando las listas y contando
  filas, no capturando.
- Un ensayo que no vuelve no se repite. Primero se lee
  `pg_postmaster_start_time()`: si la base partió hace poco, la tumbó el ensayo, y
  la conexión local se queda esperando para siempre. Después se revisan las
  tareas programadas y las colas de `net`, que se vacían.

**Medir una función en producción sin dejar rastro (2026-09-03):** un archivo
`begin; set local track_functions = 'all'; …; select * from
pg_stat_xact_user_functions order by total_time desc; rollback;` corrido con
`scripts/db/query.sh production --write --file` (el rechazo de `begin`/`end`
aplica a las lecturas remotas, no a `--write`) devuelve el tiempo de cada
función y trigger anidado con datos reales y no commitea nada; `explain
(analyze)` sobre el insert reparte el costo por trigger. `\timing` incluye
~200 ms de viaje por sentencia. Así se vio que el insert de `messages` cuesta
2 ms y el upkeep del binding 150–350 ms.

**En una sesión en la nube de Claude Code (2026-12-11) la regla es la misma y
el camino por dentro, otro.** La máquina de la nube sale sólo por un proxy
HTTP: no hay puerto de Postgres ni contraseña de la base. Con
`CLAUDE_CODE_REMOTE=true`, `query.sh production` manda el mismo SQL, con las
mismas guardas y la misma envoltura de sólo lectura, al endpoint SQL de la
Management API (`db_transport` y `management_api_query` en
`scripts/db/lib.sh`); el token lo agrega el proxy, como secreto de red del
entorno para `api.supabase.com`, y nunca está en la máquina. Corre como
`postgres`, igual que el pooler, y contesta con las filas de la última
sentencia que devuelve filas. `deploy_migration.sh` sella con un `insert` en
`supabase_migrations.schema_migrations` porque `migration repair` se conecta a
Postgres directo; un archivo que escribe sin transacción propia corre entero
en una transacción implícita (si falla, no queda nada a medias, y por lo
mismo no admite `create index concurrently`). Desde el Mac el camino se prueba
con `VINABIKE_DB_TRANSPORT=management-api` y el token de la CLI. Quién lo usa:
los reportes de los coworkers, `PROBLEM_REPORTS.md` «En la nube».

These are not agent SQL paths, in any environment, for any reason: any
`supabase db …` subcommand, ad hoc hosted `psql`, and the hosted SQL Editor.
They bypass the read-only transaction,
statement timeout, project-identity check, row cap, sensitive-column guard, and
audit journal that the wrapper supplies.

## Start of a database task

```bash
just db-preflight
```

Prints linked project identity, CLI authentication, credential presence
(`credential-ready` / `missing` / `inaccessible`, never values), and local stack
status. Run it once per task, not per command.

## Autonomy boundary

Agents run everything in the left column themselves, without asking. Do not
hand the user a query, a test, or a migration the repository can execute.

> **Decisión del dueño, 2026-08-05 — corrige la fila de escrituras.** «Los
> agentes deben correr los querys siempre, sin pedir confirmación.» Las
> escrituras guiadas (`--write` con `VINABIKE_DB_WRITE_CONFIRM`) pasan a la
> columna autónoma; el marcador de deliberación y el journal se mantienen. El
> costo de la regla anterior fue real: un admin recién invitado quedó fuera
> por metadatos corruptos, el arreglo era un `UPDATE` de una fila, y la regla
> lo devolvía a un Codex sin cupo. La denegación mecánica vivía en
> `.claude/hooks/guard-dangerous-bash.sh` (antiguo bloque «Production database
> writes»). Ese bloqueo general ya no existe: el hook conserva la denegación de
> bypasses/raw paths, mientras el write guardado in-scope se ejecuta por el
> wrapper canónico.

| Autonomous | Requires the owner's explicit go-ahead in the task |
|---|---|
| Guarded reads on `local` and `production` | A write during an analysis-only, diagnosis-only, draft, local-only, or ambiguous-target task |
| The smallest reviewed `--write` required by an implementation/fix/ship request, with exact read-back | Destructive deletion/repair, broad corrective backfill, credential rotation, or an unrelated pending migration |
| `just db-test`, `just db-gate`, pgTAP; the `BEGIN`/`ROLLBACK` rehearsal of the fix being shipped (since 2026-12-06, below) | Any other mutating probe on production, even in `BEGIN`/`ROLLBACK` |
| Registration of the exact deployed migration after successful live read-back | Arbitrary migration-history repair or registration without a verified matching deployment |
| `db-trace`, `db-fingerprint`, `db-drift`, `db-health`, `db-smoke`, `db-accounting` (cuadres de la plata) | Secret removal or function deletion |
| Control-plane reads and deployment of an in-scope reviewed Edge Function | `--allow-pii` (star projection over a sensitive table) |
| Reading a hosted PII column by explicit name | Creating a hosted test database (Supabase project or branch); there is none since staging was deleted on 2026-10-30 |

**Corregido el 2026-12-18: el ensayo del arreglo no pide permiso.** Desde el
2026-12-06 (`CLAUDE.md`, «Claude es el único agente»), el procedimiento de
`docs/development/AGENT_SESSIONS.md` exige ensayar el arreglo que se va a
publicar dentro de `begin … rollback` contra producción, con
`scripts/db/query.sh --write --file`. Esta tabla seguía poniendo todo ensayo
con escritura en la columna del permiso, y contradecía ese procedimiento.
- Lo que sigue pidiendo el sí es otro ensayo: probar algo que no se va a
  publicar, o tantear la base.
- Un ensayo que toma candados (`alter policy`, `create trigger`) corre fuera
  del horario del taller, porque bloquea esas tablas hasta el `rollback`.

**Decisión del dueño, 2026-08-17 — las copias de esquema dejan de ser gate.**
No ejecutar `production_validation.sh` ni presentar un restore `schema-only`
como evidencia de compatibilidad. Una copia omite filas de catálogo sembradas,
estado de vistas materializadas, historia efectiva y comportamiento administrado
por el proveedor; los falsos verdes y falsos rojos cuestan más que lo que
detectan. La división válida es: pgTAP con rollback en local para la lógica,
lecturas guardadas directamente sobre producción para su estado actual y,
cuando el cambio está autorizado, deploy mínimo más read-back ejecutable en la
base real. Si una propiedad del SQL nuevo no puede observarse antes de
desplegarlo, queda declarada como gate pendiente; no se sustituye por un clon.

**2026-11-02, cuando la lógica no puede correr en local.** La migración que
convierte una cotización aceptada en pedido (`20261103010000`) ni siquiera
aplicaba en la base local: le faltaban `online_order_shipments` y, en total,
530 funciones y 863 columnas de producción. Alinear local era otro proyecto.
Para correr la lógica de su pgTAP se usó `scripts/db/test_production_shape.sh`:
copia la estructura de producción (`--schema-only`, ninguna fila) a una base
desechable del contenedor local, aplica las migraciones candidatas, corre los
pgTAP y borra la base. La decisión de arriba sigue en pie: esto **no es gate ni
evidencia de compatibilidad**. El gate fue el read-back en producción. Tiene
los falsos rojos que la decisión anticipa: las filas de catálogo (sólo se
copian las tablas fijas de `REFERENCE_TABLES`; `purchase_source_document_kinds`
faltó el primer día y tumbó una FK) y los buckets de storage
(`online_order_shipment_receipt.sql` muere igual sin el cambio). También el
vocabulario del buscador (`catalog_search_terms` y compañía no se copian):
`catalog_search_out_of_stock.sql` falla 7 de 9 con y sin la migración, porque
«camara fv» no encuentra nada sin la fila que dice que fv es francesa
(2026-11-04). Se lee sólo comparando con y sin la migración, prueba por prueba. En zsh, varios archivos
van en un arreglo (`T=(a.sql b.sql); bash … "${T[@]}"`): una variable sin
partir llega como un solo nombre y la herramienta termina callada.

**Trampas de una copia de la base en curso (2026-11-20).**
- **Su `pg_dump` le toma a producción todas las tablas mientras copia.** Un
  despliegue lanzado en ese rato cae en su `ALTER TABLE` con «canceling
  statement due to lock timeout»: le pasó a `20261120210000` en
  `customer_quote_purchase_orders`. La transacción se devolvió entera y el
  segundo intento, ya sin la copia corriendo, pasó. **No se despliega
  mientras corre `test_production_shape.sh`.**
- **El respaldo de GitHub hace lo mismo, y no avisa (2026-12-28).** «Database Backup»
  corre cada tres días a la hora que le toca, no a la pedida, y su `pg_dump` dura entre
  9 y 14 minutos con todas las tablas tomadas, también
  `supabase_migrations.schema_migrations`. `20261228230000` se aplicó y se verificó, y
  quedó dos veces sin registrar («canceling statement due to lock timeout»), porque
  `migration repair` altera esa tabla. Desde ese día `deploy_migration.sh` mira quién la
  tiene antes de aplicar y espera hasta media hora (`VINABIKE_DB_COPY_WAIT`), así que no
  se espera a mano. Si aun así una queda aplicada sin registro, se repite el mismo
  comando cuando la copia termina: por eso cada bloque de la migración tiene que poder
  correr dos veces.
- **Para saber si hay una copia en curso no sirve `pgrep -f`
  (2026-12-09).** `pgrep -f test_production_shape` también encuentra el
  `zsh -c` de otra sesión que está esperando, porque su texto nombra el
  script: dos esperas así se ven una a la otra y no parten. Desde
  `f8184c340` la corrida espera sola su turno (el candado de la plantilla,
  más abajo), así que no se espera a mano. Para no desplegar durante un
  `pg_dump` se mira el candado (`.git/vinabike-shape-template.lock/pid`,
  vivo si `ps -p <pid>` lo encuentra) o, en producción, una conexión
  `vinabike_shape_test` en `pg_stat_activity` (su `PGAPPNAME`).
- **Si la conexión se corta a mitad de la copia** («SSL SYSCALL error: EOF
  detected»), la base desechable queda sin la mitad de las tablas. La
  migración fallaba entonces en «relation … does not exist», que parece un
  defecto propio. El script no lo veía, porque `pg_restore` siempre termina
  con sus errores conocidos (9 ese día) y el `|| true` de la tubería se tragaba
  el estado de `pg_dump`. Desde ese día el script se detiene con el estado de
  `pg_dump` (`PIPESTATUS[0]`) y lo dice: se vuelve a correr.

**La copia es de cuando empezó, y `--reuse` vuelve a copiar si producción
avanzó (2026-12-06).** Dos migraciones aplicadas a producción durante la copia
no quedaron en ella. El pgTAP falló en la que no iba en `--apply`: probaba el
cuerpo viejo. Y como producción ya tenía migraciones más nuevas que la
plantilla, el `--reuse` siguiente copió de nuevo, otros ~13 minutos.
- Toda migración que el pgTAP necesita va en `--apply`, aunque ya esté en
  producción, mientras la copia sea anterior a ella. Si la copia se rehízo
  después, ya la trae y se corre sin `--apply`: una migración que comprueba
  el cuerpo que reemplaza se niega a aplicarse dos veces (2026-12-19:
  «month_checks_internal no es la que se revisó (0 coincidencias)», y la
  corrida murió antes de la primera prueba).
- **Varias migraciones seguidas se prueban y se aplican juntas** (2026-12-23). Cada una que se
  aplica cambia el sello y la corrida siguiente vuelve a copiar, unos 10 minutos: ese día se copió
  tres veces por aplicarlas de a una. `--apply` acepta todas las que hagan falta.
- **Mientras se copia, ningún `alter table` entra.** `pg_dump` tiene `ACCESS SHARE` sobre todas las
  tablas; lo que pide `ACCESS EXCLUSIVE` espera, y detrás de él espera la tienda. Con
  `lock_timeout = '3s'` se cae y se vuelve a correr después.
- **Tampoco con una tanda propia escribiendo** (2026-12-23): una migración y un relleno de datos sobre
  las mismas tablas se bloquearon entre sí y la migración se deshizo sola. Primero termina la tanda.
- Se aplica a producción después de la corrida, no durante: además de la
  regla de arriba, cada aplicación vuelve vieja la plantilla.

**Dos corridas a la vez se turnan la plantilla (2026-12-10).** Dos sesiones
encontraron vieja la plantilla al mismo tiempo. La segunda la borró con
`dropdb --force` mientras la primera restauraba en ella. La primera siguió
sin enterarse, porque `pg_restore` siempre termina con errores, y le puso su
sello a una copia a medias.

Desde ese día, leer el sello, reconstruir y clonar toman un candado. Está en
el directorio git que comparten todos los worktrees
(`.git/vinabike-shape-template.lock`) y guarda el pid de quien lo tiene; uno
de una corrida muerta se toma. Una corrida que espera encuentra el sello al
día y reusa la plantilla. Cada una prueba en su propia copia.

Un worktree con el script viejo no conoce el candado: trae main antes de
correrlo.

**Un archivo de `query.sh --file` termina su última sentencia con `;`
(2026-12-06).** La lectura le agrega `rollback;` al final, y sin el punto y
coma la base lee «…order by x rollback» y responde «syntax error at or near
"rollback"».

### Production completion is part of database ownership

Standing owner authorization recorded on 2026-07-29: when an implementation
task creates or changes a production-bound forward migration/query, deploying
that exact reviewed change through the guarded production workflow, verifying
it live, and registering its migration version are part of completing the same
task. A second routine confirmation is not required unless the task explicitly
says `local-only`, `draft`, or `no production writes`.

**2026-08-09 clarification:** those scope labels are not sticky across later
owner instructions. If the owner subsequently asks to implement, fix, finish,
ship, or deploy the same result, the newest instruction controls and the normal
non-destructive production completion above resumes. Do not preserve an older
read-only handoff as a permanent blocker, and do not call a backend-dependent
client surface complete while its production objects are absent.

Never call database work complete while its production SQL is merely local,
and never hide a pending deployment in the final notes. If credentials, drift,
or a safety gate prevents deployment, report that immediately as a blocking
condition and keep the task incomplete.

This standing authorization does not cover unrelated pending migrations,
destructive data removal, broad data correction/backfill, secret changes,
creating a hosted test database, or any expansion beyond the task's reviewed
target.
Those operations retain their explicit authorization requirements.

Human handoff is valid only for the cases listed in `STAGING_SUPABASE.md`
("Agent ownership and valid handoffs"): missing provider access, billing/MFA/legal
UI, ambiguous target or authorization, destructive scope expansion, or a failed
gate needing a business decision. Convenience is not a valid handoff.

In Claude Code this boundary is also mechanical: `.claude/settings.json` — the
committed, machine-shared file, not the git-ignored `settings.local.json` —
pre-approves the guarded read and test commands so they never interrupt the
user, and denies the bypass paths (`supabase db …`, ad hoc `psql`, forced
redump and `production_validation.sh`). An in-scope write is always prefixed with
`VINABIKE_DB_WRITE_CONFIRM=…`; this is a deliberate, task-bound execution
marker, not a request for another owner confirmation. Never remove the marker
or pre-approve a bypass path merely to avoid a routing boundary.

**Decisión del dueño, 2026-08-19 — producción se pre-aprueba.** «Asegúrate de
que correr querys por agentes de IA sea muy fácil y no tengan ningún problema.»
Hasta ese día el allowlist sólo cubría `query.sh local`, así que cada consulta a
producción levantaba un prompt aunque este documento ya prometiera que las
lecturas no interrumpen, y un test exigía justamente que producción **no**
estuviera pre-aprobada. Las tres cosas se alinearon: las lecturas alojadas y la
forma canónica de la escritura guiada —con el prefijo del marcador, que ninguna
otra regla cubría— están en el allowlist, y el test las verifica.

**Antes de decir «estoy bloqueado», inténtalo.** El bloque que denegaba
escrituras a producción no existe desde el 2026-08-05, y durante dos semanas los
agentes lo citaron sin comprobarlo y devolvieron trabajo al dueño por nada.
Además, hasta el 2026-08-19 las reglas de PII y de `production_validation.sh`
comparaban subcadenas contra el comando entero: *mencionarlas* en un documento,
un mensaje de commit o un `grep` se denegaba sin que hubiera consulta alguna.
Hoy se reconocen en posición de comando. Lo que sigue denegado es corto y está
en la tabla de arriba; comprobarlo cuesta un comando.

## Un read-back alojado se escribe en SQL plano, nunca con `do $$ … $$`

**2026-08-19.** El guard de transacciones de `query.sh` busca `end` después de
un `;`, y el `end;` que cierra un bloque plpgsql calza. Resultado: cualquier
archivo con `do $$ … end; $$` se rechaza con «Remote read-only SQL files cannot
manage transactions», aunque corra perfecto en `local`, donde la lectura no es
read-only y el guard no aplica. Un read-back escrito con DO parece verde en
local y no se puede correr contra producción jamás.

Las afirmaciones van en SQL plano. Para que muerdan a nivel SQL —que es lo que
`deploy_migration.sh` exige antes de sellar la migración— se dividen por cero
cuando el invariante falta:

```sql
select 1 / (case when <invariante> then 1 else 0 end) as afirma_lo_que_sea;
```

Precede la afirmación con un `select` de diagnóstico que imprima el estado
real: el error dirá sólo «division by zero», y esa fila es lo que le explica al
operador qué faltó. Ejemplo completo en
`supabase/manual_checks/verify_whatsapp_message_reactions.sql`.

**Una afirmación con `having` pasa callada (2026-12-11).** `select 1 /
count(*) … having count(*) = 5` no divide nada cuando el invariante falta:
el `having` quita la única fila y la consulta no devuelve filas, sin error.
Y `1 / count(*)` con dos filas o más imprime `0` sin fallar, que se lee como
falla. El conteo va dentro del `case`: `select 1 / (case when count(*) = 5
then 1 else 0 end)`. Pasó en `verify_hidden_products_leave_google.sql`: el
despliegue selló con dos afirmaciones que no podían fallar; se corrigió el
archivo y se volvió a correr contra producción. **Desde el 2026-12-12 lo
rechaza `deploy_migration.sh` antes de aplicar** (`contains_silent_assertion`
en `scripts/db/lib.sh`): escrito dos veces, igual volvió a aparecer en el
read-back de `20261212200000` y se vio sólo en el ensayo. Un `having` dentro
de una subconsulta sigue permitido, porque la cuenta de afuera sí falla.

**Desde el 2026-12-22 rechaza también dos formas más.** Un archivo sin ninguna
división no tiene con qué fallar: `select (…)::int as ok` devuelve 0 y el
despliegue sella igual. Y `case when <promesa> then 1 else 1/0 end` falla
siempre, porque Postgres calcula el `1/0` constante antes de evaluar el `case`:
ese día dejó `20261223200000` aplicada y sin registrar. La forma que sirve es
una sola: `select 1/(case when <promesa> then 1 else 0 end) as <nombre>;`.

Un probe con lógica plpgsql sí es válido, pero es de `local` y se corre con
`query.sh local --file` (ver `scripts/db/probes/`).

**En una afirmación, `like` lee `\` como escape (2026-12-04).** Para
comprobar que una expresión regular de palabras enteras empieza con `\m(` y
termina con `)\M`, se escribió `rx like '\m(%)\M'`: `like` toma `\m` por una
`m` literal, la afirmación no podía pasar y `deploy_migration.sh` se detuvo con
la migración ya aplicada y sin sellar (se completó corrigiendo el archivo y
repitiendo el mismo comando, porque la migración era repetible). Para texto con
barras invertidas se comparan los extremos (`left(rx, 3) = '\m('`) o se usa
`like … escape '!'`; y el read-back se corre solo con `query.sh production
--file` antes del despliegue cuando no depende de la migración.

Una lectura de producción que necesita SQL dinámico (contar filas en tablas
que se leen del catálogo, por ejemplo) tampoco necesita DO: `query_to_xml`
ejecuta el texto y `xpath` saca el número, en un `select` plano
(`(xpath('/row/count/text()', query_to_xml(format('select count(*) …'), false,
true, '')))[1]::text::bigint`). Así se midió el 2026-09-29 qué borraría
restaurar un respaldo en producción, con `--max-rows 0`.

## Antes de afirmar que un dato falta, comprueba que no falle tu lectura

Reads are autonomous precisely so this is cheap. Use it.

**Lo que pasó el 2026-07-30.** El respaldo de pago de Nóminas mostró
`Haber · no quedó registrada`. Se leía `expense_payments.payment_account_id`,
que efectivamente está nulo en los 78 pagos de sueldo. Pero el asiento contable
real vive en `journal_entries` + `journal_lines` y **está completo y cuadrado
en los 78**. La app declaró rota una contabilidad sana.

La regla:

- Un campo vacío significa **que ese campo está vacío**, no que el hecho no
  exista. Antes de decírselo al dueño, busca dónde vive el hecho de verdad.
- Un campo denormalizado (`*_id`, `*_label` copiados a una tabla vecina) es una
  conveniencia de lectura, **no la fuente**. La fuente suele ser la tabla que
  registra el evento.
- Una consulta que carga las mismas filas por dos caminos distintos puede traer
  columnas distintas: si un dato aparece en una pantalla y no en otra, sospecha
  de la consulta antes que de los datos. (Pasó el mismo día: las líneas de
  nómina se leen por dos rutas y sólo una traía el join de la cuenta.)
- Cuando un valor no se puede resolver, la salida correcta es decir que no se
  pudo — nunca un valor plausible, y nunca la mitad de un hecho que debe
  cuadrar.
- **El tenant del negocio se elige por `tenants.subdomain = 'vinabike'`**
  (2026-11-14). `tenants` no tiene `name` (es `shop_name`), y el tenant de
  pruebas `testbike` es dos días más viejo: «el primero con *bike* en el
  nombre» toma el de pruebas, que tiene un solo producto, y la consulta
  devuelve 0 filas sin error. Antes de creerle a un 0, revisa qué tenant leíste.

Una consulta de verificación cuesta segundos:

```bash
scripts/db/query.sh production --sql "select … "
```

Afirmar sin ella puede costar la confianza del dueño en sus propios datos, que
es mucho más caro que la consulta.

## Un encabezado liquidado no es el ledger de caja

**2026-08-15 — el detalle de Panorama financiero fechaba un anticipo cuando se
aplicó a Nóminas.** La serie agregada ya sumaba `expense_payments.payment_date`
y `employee_advances.paid_at`, pero su drill-down reconstruía todo desde
`expenses.paid_at`. Ese campo resume cuándo quedó liquidado el gasto: puede ser
la última cuota o la aplicación posterior de un anticipo y no identifica el
momento en que salió el dinero.

En base caja, el detalle y su agregado deben compartir los mismos dueños: cada
`purchase_payments.date`, `expense_payments.payment_date` y
`employee_advances.paid_at` es un movimiento; `expenses.paid_at` se admite sólo
como fallback explícito para registros heredados sin ninguno de esos ledgers.
Una prueba mínima incluye un gasto dividido en dos fechas y un anticipo pagado
antes de su aplicación, y exige tanto las fechas como el total del período.

## Un `text` con `CHECK` es un enum disfrazado: lee `pg_constraint`

**El dominio de una columna no está en `information_schema.columns`.** Esa vista
dice el *tipo de almacenamiento*, no los valores admitidos. Una columna
declarada `text` puede tener un `CHECK` que la reduce a tres literales, y ese
`CHECK` no aparece por ningún lado en la vista de columnas.

**Lo que pasó el 2026-08-01.** Se leyó `employees.bank_account_type` en
`information_schema.columns`, salió `text`, y de ahí se concluyó —y se escribió
en el código y en el handoff— que era **texto libre**. Design dibujaba un select
para ese campo y se le llevó la contraria «porque el esquema no tiene catálogo».
Era falso: `employees_bank_account_type_check` admite exactamente
`Cuenta Corriente`, `Cuenta Vista` y `Cuenta de Ahorro`. El editor de fichas
llevaba además una cuarta etiqueta inválida —`Cuenta Ahorro`— que la base
rechazaba al guardar. Costó una ronda entera de diagnóstico y una corrección de
Design que no correspondía.

La regla:

- Antes de declarar el dominio de una columna —y **siempre** antes de escribir
  un desplegable, una validación o un enum de cliente contra ella— consulta sus
  constraints, no sólo su tipo.
- El dominio se **cita**, no se transcribe: un `enum` de Dart que repite la
  lista a mano vuelve a divergir en el primer cambio. Que la lista tenga un
  único dueño que la tome del constraint.
- **2026-08-15 — una migración aditiva conserva todo el dominio vivo.** Una
  migración posterior de Nóminas agregó `audited_reversal` reemplazando un
  CHECK compartido, pero borró `advance_audit_attach`. Como consecuencia,
  `register_employee_advance_v3` revertía cada anticipo estructurado al llegar
  al paso de adjuntar su auditoría. Antes de reemplazar un CHECK compartido,
  haz inventario de todos sus escritores actuales y migra a la unión de valores
  existentes y nuevos; prueba además un escritor anterior después de aplicar
  la migración nueva. Nunca redefinas el dominio sólo desde los literales del
  feature que estás agregando.
- Vale igual para `NOT NULL`, `DEFAULT`, `UNIQUE` y las FK: lo que la base
  acepta lo definen sus constraints, y la vista de columnas sólo cuenta una
  parte.

```bash
scripts/db/query.sh production --sql "
  select conname, pg_get_constraintdef(oid)
  from pg_constraint
  where conrelid = 'public.employees'::regclass"
```

## Un campo nuevo en una RPC del asistente rompe su herramienta

**2026-08-24 — costo real: la herramienta de «a quién le compramos X» murió el
día entero, y el operador leía un error transitorio que era permanente.**

El Edge Function valida cada sobre con `hasExactKeys`: la fila que devuelve la
RPC tiene que traer **exactamente** los campos declarados en la lista `fields`
de `supabase/functions/_shared/ai_agent/tool_executor.ts`. Una clave de más **no
se ignora** — bota cada fila, descarta el sobre completo y sale como
`tool_source_unavailable`.

`20260824530000_cost_with_or_without_freight.sql` agregó
`averageBaseUnitCostNet` a `purchase_supplier_concentration_internal_v1`, el
motor detrás de `assistant_rank_purchase_suppliers_v1`, y la lista del ejecutor
no se tocó. Read-back: **7 de 7 llamadas correctas el 23-08, 6 de 6 caídas el
24-08**, con la base respondiendo `status: success`. El modelo reintentaba hasta
cuatro veces, quemaba medio presupuesto de herramientas y el turno moría en
`agent_budget_exhausted`; en pantalla eso es «No pude procesar esa solicitud
ahora. Intenta de nuevo en unos segundos», y reintentar no iba a funcionar
nunca.

La regla, porque es un despliegue en dos piezas y la base va primero:

- Una migración que **agrega, renombra o quita** un campo de una RPC
  `assistant_*` actualiza `fields` en la **misma tarea**. No es opcional ni
  aditivo: el validador es exacto en los dos sentidos.
- El read-back es diferencial, y se lee de la fuente, no del código:

  ```sql
  select jsonb_object_keys(
    (public.assistant_rank_purchase_suppliers_v1('camaras 29', null, null, 5))
      ->'items'->0);
  ```

  Comparado contra la lista `fields`, sobra o falta exactamente la clave
  culpable.
- Diagnóstico previo obligatorio: **llama la RPC directamente** fijando el JWT
  en sólo lectura (ver `scripts/db/query.sh production --file` con
  `set_config('request.jwt.claims', …)`). Si devuelve `status: success`, el
  defecto vive **después** de la base y perseguir al modelo es tiempo perdido.

## `core_schema.sql` es una guía histórica incompleta, no una autoridad

2026-08-05. Al planear un aviso en `Usuarios y roles` había que saber si el
cliente podía leer `user_invitations`. `core_schema.sql:488-497` describe dos
políticas de `select` —una para `authenticated` filtrada por tenant y otra
**para `anon` con `using (status = 'pending')` y sin filtro de tenant**. Leída
sola, esa segunda línea parece una fuga: cualquier anónimo enumerando correos,
roles y tenants ajenos.

En producción no existe ninguna de las dos. La tabla tiene RLS activo y **cero
políticas**: sólo la alcanzan las Edge Functions con service role.

La causa es que ese archivo acumula `create policy` históricos que después se
reemplazaron o se dejaron de aplicar, y nada garantiza su reconciliación. Vale
como contexto de búsqueda, no como estado, baseline reproducible ni fuente de
verdad. Dos consecuencias prácticas: no se reporta una vulnerabilidad leyéndolo,
y **no se diseña una consulta de cliente confiando en que la política existe** —
el widget habría compilado, pasado sus pruebas con datos falsos y devuelto cero
filas para siempre en la app real.

```bash
scripts/db/query.sh production --sql "
  select c.relrowsecurity, p.polname, p.polcmd::text
  from pg_class c left join pg_policy p on p.polrelid = c.oid
  where c.oid = 'public.user_invitations'::regclass"
```

## Guarded read defaults you should know

Hosted reads run in `BEGIN READ ONLY` with a 30-second statement timeout and are
rolled back. Two additional defaults apply to hosted reads only:

- **Row cap.** Single-statement `SELECT`/`WITH` queries are capped at 200 rows.
  Raise it with `--max-rows N`, disable it with `--max-rows 0`. The cap is
  announced on stderr so a truncated result is never mistaken for a complete one.
- **Sensitive-column guard.** A star projection (`select *`) over a table listed
  in `scripts/db/sensitive_tables.txt` is rejected. Name the columns you need.
  `--allow-pii` overrides it and is recorded in the journal; use it only when
  the task genuinely requires the full row.

Neither default applies to `local`, which holds only synthetic data.

**2026-08-16 — el guard de proyección es exclusivamente de lectura.** El
wrapper llegó a ejecutar esa comprobación antes de distinguir `--write`, por
lo que una migración revisada que definía una vista con `select alias.*` fue
rechazada como si fuera a volcar una tabla sensible al transcript. Una
escritura alojada sigue requiriendo identidad, confirmación y journal, pero no
usa `--allow-pii`: el guard de divulgación se evalúa sólo para lecturas, tal
como indica el contrato. La regresión mínima exige que una lectura con estrella
siga fallando antes de `psql` y que una escritura con esa sintaxis alcance el
camino guardado normal.

Every invocation appends one line to `.tmp/db/journal.jsonl`: timestamp,
environment, read/write mode, SQL SHA-256, format, caps, duration, and exit
status. No SQL text, no values, no credentials. The file is git-ignored evidence,
not a deliverable.

## Una verificación que no ejecuta no verifica nada (2026-08-17)

Un read-back que sólo hace `like` sobre `pg_get_functiondef` **pasa en verde
con una función rota**. PostgreSQL acepta un `create function` cuya consulta no
resuelve hasta ejecutarla: `purchase_priority_feed_v1` se desplegó y se selló
llamando a `need.product_name`, columna que no existe, y el único síntoma fue
que un panel no aparecía en la app.

Todo read-back de una función **la ejecuta**, con un tenant real, y exige la
forma de la respuesta. Comprobar la definición sirve para fijar invariantes de
forma —que el contrato de imágenes siga publicado, que la ACL sea la correcta—,
nunca como única prueba de que la función sirve.

Dos trampas del camino guardado, ambas costaron un intento:

- **No admite bloques que manejen transacción.** Un `do $$ … $$` es rechazado
  con «Remote read-only SQL files cannot manage transactions». La ejecución va
  como consulta normal, y el contexto de tenant se fija en una **sentencia
  aparte**: dentro de un CTE el planificador puede evaluar la función antes de
  que `set_config` haya corrido.
- **Corre con un rol privilegiado, sin RLS.** Una aserción que escanea una
  vista entera toca todos los tenants, y cualquier función que exija membresía
  —como `tenant_business_date`— lanza. La aserción no es falsa: es
  **inevaluable** ahí. Se acota al tenant del contexto o se comprueba a través
  de una función que ya lleva su propio ámbito.

## Optimizar sin `EXPLAIN` es adivinar, y adivinar en producción cuesta más que el defecto (2026-08-17)

`rank_purchase_candidates_v1` por texto libre tardaba 32 s contra su propio
`statement_timeout` de 4,5 s. Se atacó tres veces por corazonada:

1. `tenant_business_date` se evalúa por fila porque recibe una columna. Sacarla
   a un CTE **no bajó el tiempo**, y como la función exige membresía activa,
   evaluarla para todos los tenants hizo que lecturas amplias empezaran a
   lanzar 42501.
2. Acotarla derivándola del agregado obligó a materializar todo antes de
   filtrar y **rompió el camino por producto exacto**, que era el único que la
   aplicación usa y el único que funcionaba.
3. Hubo que revertir a la definición conocida-buena.

Un defecto que no afectaba al usuario estuvo a un paso de convertirse en uno
que sí. **Antes de tocar una definición compartida por rendimiento: `EXPLAIN`
primero.** El plan de este caso mostró de inmediato lo que tres intentos no
vieron — un costo estimado de 686 contra 32 s reales, estimaciones de filas
rotas, y un CTE inlineado dentro de un Nested Loop.

Y al medir, medir lo que se ejecuta: `count(*)` deja al planificador saltarse
columnas caras y da un número tranquilizador que no tiene nada que ver con la
consulta real.

La base local con datos de fixture **no reproduce** un problema de volumen:
1,5 ms contra 32 s. Una hipótesis de rendimiento que sólo se puede validar en
producción se documenta y se espera; no se despliega para ver qué pasa.

**Cómo terminó, para que la lección no quede colgando.** El `EXPLAIN` señaló la
causa real —`tenant_business_date` escaneaba `pg_timezone_names`, 1.194 filas
sin índice, en cada llamada— y el arreglo fue dejar que `at time zone` valide la
zona y capturar `invalid_parameter_value`:
`20260817130000_tenant_business_date_cheap_validation.sql`, ~67 ms → ~6 ms por
llamada. Está APPLIED y su read-back de producción pasa completo. La lección de
arriba sigue vigente; el defecto que la produjo, no.

## Una función plpgsql no siempre guarda su plan (2026-12-09)

Que plpgsql guarda el plan entre llamadas es verdad a medias. Con
`plan_cache_mode = auto`, el de producción, las cinco primeras ejecuciones
llevan un plan hecho para ese valor, y después Postgres compara: si el plan
genérico le parece más caro que el promedio de los otros, sigue planificando
en cada llamada. La estampa del armazón de la tienda (R-40), una consulta de
doce subconsultas, gastaba así ~1 ms de cada 2,7 en planificar.
- **Cómo se ve:** `prepare s(uuid) as select …;` y `explain (analyze,
  timing off) execute s(…)` con `set local plan_cache_mode` en
  `force_custom_plan` y en `force_generic_plan`. Si `auto` mide como el
  primero, está planificando cada vez.
- **Arreglo:** si el plan no depende del valor (aquí, el taller), la función
  lleva `set plan_cache_mode = force_generic_plan`. Si el mejor plan cambia
  con el valor, no.
- **Para medir filas chicas, `timing off`:** con `timing`, cada nodo mide
  cada fila, y en una consulta de cientos de filas chicas esa medición pesa
  más que la diferencia entre dos variantes.
- **Un costo fijo es un plan (2026-12-19, R-132).** `get_public_products`
  costaba 4 ms fuera para 1 producto o para 61: rehacía el plan en cada
  llamada, y la ficha de la tienda la llama 3 veces o más. El genérico le
  salía caro porque el filtro opcional iba escrito como «o no se pidió, o es
  uno de estos» (`p_ids is null or p.id = any (p_ids)`): sin saber el valor,
  eso recorre la tabla. Se arregla con una rama por forma de pedir que repite
  la condición sola, donde el índice sirve sin saber el valor; la regla sigue
  en su única dueña. 4,0 → 0,45 ms.
- **`plan_cache_mode` en una función alcanza a las que llama.** La de afuera
  va en `force_generic_plan` y la de adentro, que sí depende de lo pedido, se
  devuelve a `auto` con su propio `set`.
- **Para saber cuál gasta, el perfil por función:** con `set local
  track_functions = 'all'`, `self_time / calls` de
  `pg_stat_xact_user_functions`. Una función SQL que se llama una vez y gasta
  milisegundos propios casi siempre está planificando (trampa 9 de «La ficha
  de la tienda»). `explain analyze` no lo muestra y además infla: en esta
  misma ficha dio 12,7 ms donde había 1,3.
- **Ese costo se multiplica por fila en un permiso (R-133).** Una política que
  pregunta por fila con una función que a su vez llama a otras en `language
  sql` las planifica en cada fila: los 41 mensajes de una conversación
  costaban 46 ms por preguntas de 0,03. Las ayudantes que una política llama
  con un dato de la fila van en plpgsql. El cuerpo no cambia: `begin return
  (<la misma consulta>); end`. Antes de reemplazar se guardan las respuestas
  de todas, porque se llaman entre ellas.
- **Y `tenant_id = user_tenant_id()` la llama por fila (R-134).** Una función
  estable se calcula una vez sólo si sirve para entrar a un índice; como
  filtro corre en cada fila que mira. El gráfico de Inicio la llamaba 25.731
  veces. Se escribe `= (select public.user_tenant_id())`, igual que en las
  políticas (R-121). `supabase/tests/accounting_reads_ask_the_shop_once.sql`
  lleva la lista de las que faltan, y sólo puede achicarse.
- **Al comparar dos versiones, contar los errores aparte.** Las versiones
  viejas del gráfico daban el mismo error antes y después (la llamada era
  ambigua entre dos firmas), y «0 diferencias» no probaba nada. Se compararon
  con copias temporales de otro nombre.

**Un `left join` con la fecha en la unión no filtra la suma (2026-12-19).**
`accounts a left join journal_lines jl … left join journal_entries je on
je.id = jl.entry_id and je.entry_date >= …` deja pasar la línea aunque su
asiento no calce: `je` queda nulo y `sum(jl.debit_amount)` la suma igual. El
balance de comprobación y tres lecturas de saldos sumaban así todas las fechas
(las vio GPT; ninguna pantalla las usaba). Se suma con `filter (where je.id is
not null)`, y se prueba contra el saldo de cada cuenta por sí sola y con debe
igual a haber.

## Una estampa que viaja con un valor sale de la misma foto (2026-12-09)

Cuando una función devuelve un valor junto con la estampa que dice si cambió
(`get_public_storefront_shell_if_changed_v1`), las dos salen de la misma foto
(snapshot) de la base.
- **Las versiones de fila sí:** `xmin` y `ctid`, leídos en la misma consulta
  que arma el valor.
- **Los contadores de `pg_stat` no.** `pg_stat_get_tuples_*` se leen fuera de
  toda foto. Una escritura que se confirma entre la foto y esa lectura deja
  un valor viejo guardado bajo una estampa nueva, y nada lo corrige hasta la
  escritura siguiente. La estampa de las páginas los usa bien porque el
  servidor la lee *antes* de armar, en otra transacción.
- **`xmin` solo no ve la segunda escritura** de una fila en la misma
  transacción: sus versiones comparten `xmin`. Una prueba pgTAP, que escribe
  y lee en una sola transacción, no vio ninguna. Con `xmin:ctid` sí.
- **Para afirmar que una función no se llamó:** en el read-back de producción,
  `set local track_functions = 'all'` y `pg_stat_xact_user_functions`, con
  otra función contada al menos una vez para probar que el conteo está
  prendido. En la copia, `postgres` no puede fijar `track_functions`
  («permission denied»): la prueba reemplaza la función, dentro de su
  transacción, por una que revienta, y usa `lives_ok` y `throws_ok`.

## Pendiente: `complete_run_v2` rechaza a veces la respuesta final (2026-08-23)

4 corridas en toda la historia mueren con
`assistant_unavailable_complete_run_v2_rpc_invalid_response`: el turno hizo todo
—buscó, armó tarjetas, redactó— y el RPC de cierre lo rechaza. El operador lee
«no pude procesar esa solicitud», después de pagarse el turno completo.

Descartado con evidencia, para que la próxima vuelta no lo repita:

- **No son las tarjetas.** `assistant_cards_valid_v1` acepta el conjunto exacto
  que produce esa respuesta (probado con 1 a 5 tarjetas, con y sin opciones).
- **No es el largo del texto.** El runtime corta en 16 KB y el RPC admite 64 KB.
- **No es el tope de tarjetas.** Ambos lados cortan en 6.
- **No es un `$` ni un símbolo raro** en el contenido.

Queda por descartar: el cuerpo de atestación de `assistant_complete_run_v2`
—valida claves exactas— y la verificación HMAC/replay cuando dos respuestas
idénticas se cierran seguidas. Es intermitente (2 de 3 con la MISMA pregunta
repetida), lo que apunta justo ahí.

Para diagnosticarlo hace falta el mensaje real del RPC, que hoy se aplana a
`rpc_invalid_response`: ver «Una función agrupada se prueba EJECUTÁNDOLA» para
llamar el RPC con identidad en sólo lectura.

**Mientras tanto, ya no cuesta la respuesta.** `completeWithoutLosingTheAnswer`
reintenta el cierre una vez sin tarjetas: el texto ES la respuesta y las
tarjetas son atajos para abrir pantallas. Un segundo rechazo sí es terminal,
porque entonces el problema está en el contenido. Si al revisar los recibos
aparece una corrida cerrada con cero tarjetas y texto largo, ahí está la prueba
de que el conjunto de tarjetas era la causa — y con eso se cierra el
diagnóstico.

## Una función agrupada se prueba EJECUTÁNDOLA, no leyéndola (2026-08-23)

`assistant_inspect_inventory_schema_v3` quedó con una subconsulta que
referenciaba `definition.id` mientras el `GROUP BY` sólo agrupaba por
`definition.key`. Postgres **acepta el `CREATE FUNCTION`** —el cuerpo de una
`plpgsql` no se planifica hasta ejecutarse— y falla recién con el primer dato
que llega a esa rama:

```text
ERROR:  subquery uses ungrouped column "definition.id" from outer query
```

Resultado: 28 llamadas fallidas contra 5 exitosas en un día, reportadas como
`tool_source_unavailable`, en la herramienta que resuelve la categoría antes de
buscar. Nadie lo vio porque la migración se aplicó verde.

**Un read-back que sólo comprueba que la función existe no prueba nada.** Para
cualquier función con `GROUP BY`, ventanas o subconsultas correlacionadas, el
`--verify` tiene que ejecutar esa misma forma contra datos reales del tenant.

Cómo llamar a una RPC del asistente para diagnosticar, en sólo lectura:

```sql
select set_config('request.jwt.claims',
  json_build_object('sub','<uuid del usuario>','role','authenticated')::text, true);
select set_config('role','authenticated', true);
select public.assistant_<lo_que_sea>_v1('...', null);
```

Eso devuelve el error real en un segundo, en vez de tres rondas de hipótesis.

### El tope del ejecutor y el de la consulta son el mismo tope

La misma función limitaba el catálogo a 40 filas y **después** agregaba tres
campos operativos fijos: 43 ítems contra un `maxItems` de 40, así que el sobre
se rechazaba entero. Fallaba justo en las consultas amplias —«freno», «rueda»,
«piñón»—, que son las comunes. Si una función agrega filas fuera de su `limit`,
el reparto se calcula completo: 37 + 3, no 40 + 3.

## Agregar un parámetro con default NO reemplaza la función: la duplica (2026-08-22)

`create or replace function f(a, b, c, d default null)` sobre una `f(a, b, c)`
existente **no reemplaza nada**. Postgres identifica una función por su lista de
argumentos, así que quedan las dos, y desde ese instante toda llamada de tres
argumentos falla con:

```text
ERROR:  function public.f(uuid, jsonb, boolean) is not unique
HINT:  Could not choose a best candidate function.
```

No es un error de sintaxis ni aparece al aplicar la migración: aparece cuando
alguien llama. El día que pasó, la migración se aplicó y se verificó verde —el
read-back llamaba con cuatro argumentos—, y las 38 herramientas del asistente
que llamaban con tres murieron calladas. En la app se leía «La fuente autorizada
respondió como no disponible», que es honesto sobre el síntoma y no dice nada de
la causa; el diagnóstico salió de `assistant_tool_receipts`, no del mensaje.

Al cambiar la firma de una función existente, en la MISMA migración:

- `drop function if exists` la firma anterior, con sus tipos explícitos; o
- mantén el mismo número de argumentos.

Y el read-back tiene que ejercitar la firma **vieja**, no sólo la nueva: si el
llamador real pasa tres argumentos, el `--verify` que sólo prueba cuatro no
cubre nada. Ver también «Un read-back que no falla antes de aplicar no prueba
nada».

## Un read-back que no falla antes de aplicar no prueba nada (2026-08-19)

`deploy_migration.sh` corre las verificaciones **después** de aplicar, así que
un read-back mal escrito pasa igual y firma un despliegue que nadie comprobó.
La forma barata de saber que muerde es correrlo **contra producción antes**: si
no revienta ahí, no está mirando lo que cree.

Al desplegar `20260819100000` esa comprobación encontró un read-back roto: la
firma se comparaba con `pg_get_function_identity_arguments`, que devuelve
`p_plan_id uuid, p_expected_plan_version bigint, …` —con los **nombres**— y no
`uuid, bigint, …`. Pasaba en producción por la razón equivocada y habría pasado
también sin la función. Se compara con `to_regprocedure('…(uuid,bigint,…)')`,
que resuelve la firma real o devuelve `NULL`.

> **La regla:** antes de `deploy_migration.sh`, correr cada `--verify` contra
> producción con `query.sh` y **exigir que falle**. Después, que pase. Las dos
> mitades, o el read-back es decorado.

**Una cuenta exacta se divide por la comparación, nunca con `having`
(2026-12-09).** `select 1 / count(*)::integer … having count(*) = 2` no
muerde cuando la cuenta no cuadra.
- Si falta una de las dos funciones, el `having` borra la fila y la consulta
  devuelve cero filas, sin error.
- Con las dos, devuelve `1 / 2 = 0`.

Se escribe `select 1 / (count(*) = 2)::integer`. El ensayo de R-46 lo
mostró: tres comprobaciones del read-back devolvieron 0 en vez de 1. Antes de
aplicar, el read-back sí fallaba, pero en otra línea, la primera. Por eso, en
el ensayo dentro de `begin … rollback` se lee el valor de cada comprobación,
no sólo que no haya error.

**Y ensayar también que pase (2026-11-25).** La junta de clientes repetidos
(`20261125191800`) se armó contando grupos por teléfono, y su read-back los
cuenta por teléfono y nombre. Al correr el read-back sobre producción sin las
filas que la migración borra, quedaba un grupo: dos fichas idénticas creadas
con 58 ms de diferencia cuyo teléfono comparte otra persona, así que por
teléfono el grupo tenía tres filas y una ventana de meses. Un duplicado se
cuenta por la identidad entera (teléfono **y** nombre normalizado), no por una
parte; y el read-back se ensaya en las dos mitades —con los datos de hoy debe
fallar, y con la consulta que simula el después debe pasar— antes de pedir el
despliegue.

La mitad que pasa se ensaya gratis: la migración y su read-back juntos en un
`begin … rollback`. El 2026-12-19 no se hizo con `20261219045000` y quedó
aplicada sin sello: el read-back exigía para `service_role` un permiso que dos
de las funciones le niegan desde que nacieron. Los permisos se leen en vivo
(`proacl`), no se suponen. Y la guardia de huellas de una migración acepta la
versión de antes **y la que ella misma deja**: si sólo acepta la primera, el
mismo comando no puede completar un despliegue a medias.

**Mirarlo en la app, después de recargar (2026-11-26).** Aplicada esa junta,
con el read-back en verde y una sola Karla en la base, el panel de Mensajería
de la app de prueba seguía mostrando seis al buscarla. No era la base: el
panel guarda la lista de clientes en su estado desde que se abre
(`_loadWhatsAppContacts`) y sólo la vuelve a pedir con «Recargar». Para
comprobar en la app un arreglo de datos, primero se recarga la vista (o se
reabre la app); lo que muestra una vista abierta antes del despliegue no prueba
nada. Al dueño se le avisa que en un equipo del taller con la app abierta
desde antes también hay que recargar.

**Y una que no hay que hacer:** el cache de esquema de PostgREST no se refresca
a mano. Producción tiene `pgrst_ddl_watch` y `pgrst_drop_watch` activos, así
que una RPC nueva queda expuesta al terminar el DDL. Compruébalo con
`pg_event_trigger` si dudas; no agregues un `NOTIFY pgrst` a la migración.

## Ensayar una función nueva sobre los datos reales, sin desplegarla (2026-11-16)

Una función `language sql` de una sola sentencia se puede correr como
consulta de sólo lectura en producción: su cuerpo con los parámetros
reemplazados por literales, y la tabla que la migración cambia reemplazada
por una subconsulta que ya tiene el cambio (`from (select … from tabla union
all values …) v`). Así se ensayó el buscador de `20261116234500` con 43
búsquedas, el cuerpo viejo contra el nuevo, y aparecieron dos regresiones
antes de desplegar: «manilla de freno» traía manillas de cambio y «bolsa de
hidratación» cualquier mochila. Lo que depende de una tabla derivada que la
migración reconstruye (los documentos del buscador) no se ensaya así; eso lo
cubre el read-back. El generador del ensayo no va al repositorio: se arma
desde el cuerpo de la migración en el momento.

**Una afirmación negativa se escribe después de leer la lista completa.** El
read-back de esa migración afirmaba que «v brake» no traía cálipers de disco:
el ensayo, mirado sólo en sus primeras filas y en el total (de 34 a 27),
parecía haberlos sacado. Seguían más abajo, y con razón: su ficha dice «tiro
largo, V-brake», porque se usan con manillas de V-brake. La migración quedó aplicada sin sello y costó otra vuelta de
`deploy_migration.sh`. Se repitió sin daño porque era idempotente. Un «no
aparece X» se afirma sólo después de mirar todo lo que el ensayo devuelve.

## Un comando que exige sesión se corre como la cuenta del taller (2026-10-13)

Los comandos de negocio (`void_sales_invoice`, `create_sales_credit_note`,
`set_online_order_test_flag`…) leen `auth.uid()` y `user_tenant_id()`; corridos
tal cual por `query.sh production --write` mueren con «Se requiere una sesión
de empleado autenticada». No se rodean con un `update` directo: en la misma
transacción del `--write` se fija el JWT de la cuenta admin del taller
(`vinabikechile@gmail.com`, la que usa la app) y se llama el comando, que
deja su actor, su motivo, su huella y su asiento como si lo hubiera hecho
alguien en la app:

```sql
begin;
select set_config('request.jwt.claims',
  json_build_object('sub','<uuid de la cuenta>','role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', '<uuid de la cuenta>', true);
select public.<comando>(...);  -- llaves de reintento fijas: un segundo intento repite el recibo
select 1 / case when <invariante> then 1 else 0 end;  -- read-back antes del commit
commit;
```

Con `ON_ERROR_STOP` del wrapper, un error a mitad deja la transacción sin
`commit`: así se anularon las ventas de prueba de la tienda, y cuando la
primera tanda falló en la nota de crédito de un producto borrado no quedó
nada a medias (se comprobó leyendo los estados antes del segundo intento).

**El `begin;` no es decoración.** `query.sh --write --file` le pasa el
archivo a `psql -f` en autocommit: sin `begin;`/`commit;` explícitos cada
sentencia se confirma sola, el `set_config(…, true)` del JWT muere con la
primera y un error a mitad deja confirmado lo anterior. El 2026-10-23 el
registro de categorías se escribió y `record_website_version` falló después
con `website_version_forbidden` (`auth.uid()` ya era nulo); hubo que leer la
huella para saber qué había quedado y registrar la versión aparte.

**La ficha del proveedor reemplaza sus asignaciones (2026-11-14).**
`save_supplier_relationship_profile` acepta un perfil parcial: sólo cambian
las llaves presentes, y un `display_name` vacío conserva el nombre. En cambio,
`p_roles`, `p_capabilities` y `p_tags` son el conjunto completo, y lo que no
viene se cierra con `valid_to`. Para corregir un dato suelto (los correos de
cinco proveedores) se reenvían las asignaciones vigentes con su `id`, `code` y
`metadata`, sin las `observed`, porque incluirlas aborta con «requires
candidate review». El read-back compara una foto de antes con la de después.
`save_supplier_contact`, en cambio, reemplaza la ficha entera del contacto:
el payload se arma desde la fila actual dentro de la misma sentencia, así el
teléfono no se imprime.

**Crear o corregir productos como la ficha del ERP (2026-11-20).** Un producto
se crea o se corrige con `save_product_with_specs_v2`, como la ficha, y no con
un `insert` propio. Así deja su recibo por `p_operation_key` y su ficha técnica
pasa por las mismas reglas. Al publicar 25 productos de MKR salieron, uno por
intento, cuatro rechazos que la firma no anuncia:

- `p_member_profiles` es un comando y no un objeto vacío:
  `{"schema_version":1,"upserts":[],"archive_ids":[]}`. Con `'{}'` muere con
  «Comando de perfiles de componentes inválido».
- `p_template_id` y `p_contract_version` tienen que ser los que resuelve
  `spec_template_resolution_internal_v1(tenant, categoría, spec_template_id)`
  para ese producto. Un producto puede tener plantilla propia sin que su
  categoría la tenga: el bombín usa `pump` en «Bombines», una categoría sin
  plantilla. Con otra plantilla la función responde «La plantilla cambió».
  `spec_template_id` no entra por `p_product`. Sin plantilla, `p_values` va
  vacío.
- Una corrección (`p_is_new := false`) también lleva `name` y `sku` en
  `p_product`, más `p_expected_revision` (`spec_revision`) y
  `p_expected_updated_at` leídos en la misma sentencia; sin nombre y SKU muere
  con «El producto requiere nombre y SKU». El stock nunca entra (se ajusta
  aparte).
- **`p_values` es la ficha entera, no un parche.**
  `spec_write_scope_payload_internal_v1` borra todo dato de la plantilla que
  no viene en `p_values` (salvo los `legacy`). Una corrección sólo de
  descripción con `p_values := '{}'` deja el producto sin ficha técnica. El
  2026-11-20 así se borraron los datos de los dos minibombines Radical Mountain
  (de 4 a 0); se rehicieron con los datos de MKR, sin poder recuperar los
  originales, porque los recibos guardan sólo la huella. Antes de corregir un
  producto que tiene plantilla, se leen sus `spec_facts` y se reenvían
  completos, o se corrige desde la ficha del ERP, que los carga.
- Una fila de un campo con filas (`rows_schema`) lleva `id`, `values` y
  `sources`. `sources` es un arreglo de URLs válidas y puede ir vacío: un texto
  como «Ficha de MKR» se rechaza («Fuente de fila inválida»).
- Un campo con rol `legacy` en `form_contract->'roles'` de la plantilla no
  admite valores, por ejemplo `bb_shell_width_mm` en `bottom_bracket`. Antes de
  armar `p_values`, se leen los roles. Los números van como texto canónico
  (`"110.5"`), igual que `productSpecNumberWireValue`.

Un producto nuevo con stock 0 ya no entra solo a ninguna lista de compras: la
que se llenaba por código se retiró el 2026-12-16 (`20261216200000`). Si cubre
algo que el taller usa siempre, lo muestra «Lo que no puede faltar»
(`stock_needs`), que se recalcula cada hora y por eso no hay que avisarle.

## Lo que cambia la conducta de la versión publicada va aparte (2026-11-03)

Una migración que agrega piezas **y** cambia lo que hace un comando que la
versión publicada ya usa se parte en dos. La parte que sólo agrega (columna,
tabla, lecturas nuevas, comandos que aceptan una clave opcional) se aplica al
tiro: la app publicada no la lee y sigue igual, y la app nueva se verifica
contra producción con datos reales. La que cambia la conducta (un rechazo
nuevo en la solicitud de una cotización) se aplica con la publicación del
cliente que ya la explica; antes, el cliente publicado ofrecería algo que la
base rechazaría recién al enviar. Así salieron `20261103070000` (aditiva) y
`20261103080000` (la regla), y la selección de marcas se escribió entre las
dos sin que la tienda en vivo cambiara.

**Al partirla se parte también su read-back.** El de `070000` se escribió
antes del corte y seguía exigiendo la regla que pasó a `080000`: el despliegue
paró en la verificación con el SQL ya aplicado («division by zero»). La salida
correcta fue la que indica el script: leer el estado vivo condición por
condición, corregir el archivo de verificación y repetir el mismo comando, que
es idempotente. Costó una vuelta de despliegue.

## Schema changes

One required deployable artifact: a uniquely versioned, idempotent forward
migration in `supabase/migrations/`. That standalone file owns the change.

`supabase/sql/core_schema.sql` is an optional, incomplete historical/local
reference. Mirroring a final definition there can improve search context, but
it is not required for deployment, is not a reproducible baseline, and must
never be used to decide whether a production object exists. Never delay or
reinterpret a migration because the historical guide differs.

`just db-gate` rebuilds the disposable local `public` schema from that
historical file; it does **not** replay pending standalone migrations. Running
it after applying local candidate migrations removes those definitions from the
test database. Use it only as the explicitly named legacy-fixture check, never
as a production-compatibility gate, and reapply the exact pending forward stack
before any focused contract that depends on it.

The authoritative deployment stamp is the exact version row in
`supabase_migrations.schema_migrations`, read from production after deployment.
A comment in the SQL file, a Git commit, a successful `psql` exit or a local
receipt is not that stamp. The full deployment, executable read-back, and
registration contract is in `STAGING_SUPABASE.md` ("Production change
contract"); the commands are in `SUPABASE_WORKFLOW.md` ("Authorized production
writes").

**2026-08-17 — se eliminó la separación que producía estados ambiguos.** El
repositorio todavía llamaba “canónico” a `core_schema.sql` en varios documentos
y permitía aplicar un forward file con `query.sh` para después recordar, en un
paso manual separado, verificarlo y reparar history. Eso dejó una migración del
asistente de compras correctamente probada pero sin respuesta única sobre si
estaba desplegada. Ahora `query.sh` rechaza tanto `core_schema.sql` en hosted
como una migración invocada directamente; `deploy_migration.sh` es el único
coordinador de apply → assertions → stamp → read-back, y
`migration_status.sh` consulta la autoridad remota. El receipt local ayuda a la
auditoría, pero no sustituye el stamp.

**2026-09-27 — una migración desplegada queda congelada byte a byte.** El
receipt guarda el SHA-256 de la migración y de cada `--verify`. Cambiar después
aunque sea el comentario `-- Deployment status` de la primera línea deja el
archivo distinto del que se aplicó, y el receipt ya no lo prueba: pasó con
`20260927030000` y lo detectó la revisión de Codex. El estado vive en
`schema_migrations` y en el receipt; una migración nueva no lleva comentario de
estado, y la de un archivo desplegado no se corrige.

**2026-10-30 — con varias sesiones desplegando el mismo día, una versión
redonda puede estar tomada.** Escribí `20261030020000` en un worktree, y otra
sesión había desplegado minutos antes `20261030020000_income_expense_series_shop_day`
desde el checkout compartido. `deploy_migration.sh` se negó («already stamped
APPLIED»), así que no se pisó nada, pero hubo que renombrar el archivo, el
`--verify` y la prueba. Antes de nombrar una migración, mira
`supabase_migrations.schema_migrations` y `supabase/migrations/` del checkout
compartido, no sólo los del worktree, y usa minutos no redondos (`…031500`).

**2026-12-09 — minutos no redondos tampoco bastaron.** Dos sesiones eligieron
`20261209234100` la misma noche (R-08, el correo, y R-40, el armazón de la
tienda); se vio porque la otra corría su copia con ese archivo
(`pgrep -fl test_production_shape`). Además del checkout compartido se miran
los `supabase/migrations/` de **todos** los worktrees
(`.claude/worktrees/*/supabase/migrations`), y la versión lleva segundos
distintos de cero (`…235117`): nadie más los usa.

**2026-09-10 — una migración que otra migración «salta» sigue pendiente, y el
cliente ya la llama.** `20260723023000_add_audited_sales_payment_corrections`
nunca se estampó; `20260819180000` redefinía `correct_sales_payment` dentro de
un `do` que, si faltaba la tabla de eventos, hacía `raise notice … skipping` y
seguía. Se desplegó verde y el módulo de pagos de venta llevó siete semanas
respondiendo `PGRST202` a cada corrección hasta que un operador lo reportó por
WhatsApp. Tres reglas que salen de ahí:

- Un `skip` guardado dentro de una migración **no** cierra la pendiente que
  esquiva; hay que dejarla registrada como bloqueo o resolverla en la misma
  ronda. `migration_status.sh` sobre el archivo viejo la sigue diciendo
  `NOT_APPLIED`; se corre para cada RPC que el cliente llama antes de dar por
  desplegada una superficie.
- El archivo viejo **no se despliega tal cual** cuando una migración posterior
  ya estampada redefine algo que él también toca: el de julio redefinía
  `validate_sales_payment_integrity()` con el cuerpo de julio y habría
  retrocedido el IVA por medio de pago del 19-08. Se escribe un forward nuevo
  con los cuerpos finales, se afirma en un `do` previo que lo que no se toca ya
  está en su versión final, y el archivo viejo queda marcado `SUPERSEDED` en su
  cabecera (no está aplicado, así que editar el comentario no rompe historia).
- Local no representa a producción en ninguna de las dos direcciones: tenía
  los objetos de julio (por `core_schema.sql`) y no tenía los cuerpos de
  agosto. Antes de un pgTAP que dependa de la función, reaplicar en local el
  stack pendiente real (`query.sh local --write --file` del 0819) y comprobar
  con `pg_get_functiondef` que el cuerpo es el de producción.

**2026-10-14 — la regla de arriba era manual y volvió a pasar; ahora es un
paso de la publicación.** La app llamaba cuatro funciones que no existían en
producción desde julio (`get_storefront_publication_status`,
`retry_storefront_publication`, `ensure_default_footer_navigation`,
`get_my_employee_self_service`): sus migraciones estaban en git y nadie corrió
`migration_status.sh` por RPC. El centro SEO dijo «no se pudo consultar» tres
meses y el dueño lo vio en el inicio nuevo de Sitio web: «volvimos al tema de no
desplegar querys en supabase??? pensé que habíamos eliminado ese problema por
completo». Una regla que depende de acordarse no elimina nada.
`scripts/db/client_schema_drift.py` lee cada `.rpc('…'` / `…Rpc = '…'` y
`.from('…')` del código Dart que se publica y pregunta a producción si existe
(función o tabla en `public`, o bucket); sale con 1 si falta algo y
`prepare_erp_update.sh` no prepara la versión. Se resuelve aplicando la
migración con su read-back —revisando antes si una posterior ya redefinió algo
que toca: `20260728223000` redefinía `get_public_store_data` con el cuerpo de
julio y se desplegó sólo su parte vigente como `20261014170000`— o quitando la
llamada si es código muerto (`get_products_missing_embeddings` no tenía
migración ni llamador). Nunca saltándose el paso. El chequeo no ve cambios de
firma ni de columnas: eso sigue siendo del pgTAP y del read-back.

El read-back tuvo su propia trampa: `pg_get_triggerdef` imprime los eventos en
orden canónico (`BEFORE DELETE OR UPDATE`), no en el orden del `create
trigger`. Un `like` con el orden del archivo divide por cero en local aunque
el trigger exista.

## Antes de un recorrido local, comparar su camino con producción (2026-09-30)

Un recorrido por la app contra la base local prueba lo que corre **en local**.
El 2026-09-30, antes del C1/C4 del taller, `just db-drift local production` y
una comparación de `md5(pg_get_functiondef)` sobre cada función del camino
del recorrido encontraron dos cosas que ninguna prueba había visto:

- **Faltaba el motor de fichas entero**, aunque sus consumidores estaban: los
  pgTAP de cambio de partes reemplazan el lector y pasaban. Instalación y lista
  exacta: `docs/development/product-specs-research-2026-09-05/local-engine-restore-2026-09-16.md`.
- **El cierre de un trabajo no era el de producción.** El
  `handle_mechanic_job_change` de `core_schema.sql` descuenta stock y crea el
  asiento al pasar a EN_CURSO/FINALIZADO; el de producción calcula esas
  banderas y nunca las ejecuta. El cuerpo no tenía dueño en el repositorio
  al detectar la diferencia. `20260930152000_capture_workshop_job_lifecycle.sql`
  lo captura ahora sin cambiar el comportamiento, APPLIED a 15:34:04 UTC;
  el readback compara definición normalizada, ACL y dos triggers. Otros dos cuerpos del mismo
  camino estaban atrasados (`normalize_mechanic_job_lifecycle_timestamps`, de
  `20260805210000`, y `create_mechanic_job_erp_notification` con su trigger, de
  `20260817170000`). Local se alinea con
  `supabase/tests/fixtures/job_lifecycle_production_local_seed.sql`, copia
  verificada por md5 de producción. El forward captura exactamente el cuerpo
  ya ejercido en ese seed; una corrección local por sí sola no lo reconstruye.

La regla: para cada comando y disparador que el recorrido ejerce, cuerpo local
= cuerpo de producción por md5, o la diferencia queda explicada antes de
compilar. Los comandos del taller (`save_bike_aggregate`,
`create_mechanic_job_v1`, `save_mechanic_job_lines_v1`,
`transition_mechanic_job_status`, `smart_task_create_v1` y toda la puerta de
cambio de partes) ya eran idénticos; sólo el cierre heredado difería.

**2026-10-01, otra diferencia del mismo tipo:** el
`sync_job_items_to_invoice_statement` local era el back-sync de antes del
2026-03-19 (activo); en producción es un no-op. Una prueba de líneas del
taller en local reescribía la factura y en producción no. Se alineó local
reaplicando `20260319_disable_job_items_invoice_backsync.sql`.

## Un pgTAP rojo en local no es tuyo hasta compararlo sin tu cambio (2026-10-01)

Con la primera versión de `20261001200000` aplicada, 20 archivos del taller
salieron rojos. Sin la
migración (deshecha sólo en local con un script inverso), los mismos 18
fallaban en las mismas pruebas: fixtures que ya no cumplen una FK
(`mechanic_jobs_created_by_fkey`), `update_workshop_supply_need_v1` ausente en
local, un `job_subjects` duplicado. Los dos de verdad nuevos eran los que
describían la regla vieja. El método: correr los mismos archivos sin el
cambio y comparar número de prueba por número de prueba. Ojo con resumir el
log con `grep -v "Failed: 0"`: un archivo que muere antes de su plan sale con
`Tests: 0 Failed: 0` y queda fuera del filtro; se leen todas las líneas
`Wstat`.

**Ampliado el 2026-10-01, con la suite completa.** Lo que `just db-test`
imprime al fallar son las últimas 120 líneas: con 261 archivos, el resumen
queda cortado y una comparación hecha sobre esa cola pierde archivos (la
primera, con `20261001190000`–`200000`, dio un «archivo nuevo en rojo» que no
lo era). El log entero queda en `.tmp/db/pgtap-<fecha>-<hora>.log`; se compara
ése. Cuando el cambio es el cuerpo de funciones, «sin el cambio» se arma sin
escribir a mano un inverso: se leen los cuerpos de producción con
`pg_get_functiondef` por `query.sh production --format json`, se aplican en
local en una transacción, se corre la suite, y se reaplican las migraciones
(por eso tienen que ser idempotentes: un `create function` sin `or replace`
lo impide). Ese día, 110 de los 261 archivos estaban rojos en local por la
deriva conocida, idénticos prueba por prueba con y sin el cambio; el
2026-11-02 eran 33 de 305, todos por tablas o funciones que la base local no
tiene (`spec_fact_readings`, `whatsapp_outbox_runtime`,
`process_public_checkout_order`…) o por datos que sólo tiene producción
(`storefront_sales_contact`): agrupar los `ERROR:` del log entero por mensaje
basta para ver que ninguno toca el cambio. Y
`query.sh <entorno> --file` exige que el archivo termine en `;`: sin él, el
`rollback` que agrega para la lectura sale como `syntax error at or near
"rollback"`.

## Cambiar una regla rompe las pruebas que arman su dato, no sólo las que la nombran (2026-12-18)

`20261218040000` hizo que una factura «enviada» dejara de ser venta. Se
probó con las tres pruebas que nombran el estado de la factura, que
pasaron, y se aplicó. Cuatro pruebas más quedaron rojas en `main` sin que
nadie lo viera: `bank_reconciliation_candidates_v2`, `month_review`,
`business_cuts` y `ai_assistant_figures_match_the_screens`. Ninguna nombra
la regla. Arman una factura `'sent'` como venta o como deuda y esperan
verla contada. Aparecieron horas después, por casualidad, al probar otro
arreglo al lado. No hay CI que corra el pgTAP, así que una prueba roja no
avisa a nadie.

Antes de aplicar un cambio de regla, se corren también las pruebas que
siembran el valor que cambia de sentido. Se buscan cruzando ese valor con
su tabla, por ejemplo: `grep -l "'sent'" supabase/tests/*.sql`, y de ésas
las que nombran `sales_invoices`. Ese día fueron 17, y las cuatro rojas
estaban entre ellas.

Al corregir la prueba se cambia el fixture al valor que hoy significa lo
mismo: una venta sin pagar es `'confirmed'`. No se restaura la regla vieja
ni se borra el caso.

## Un disparador del INSERT se prueba con la fila que escribe el comando, no con la terminada (2026-12-18)

R-127: el disparador de los mensajes movía el cursor de lectura del equipo con
cualquier saliente a nombre de una persona, también los avisos automáticos. El
primer arreglo decidía por `metadata.source`, y su prueba insertaba los mensajes
con `source` puesto: pasaba. En producción no habría arreglado nada:
`enqueue_whatsapp_message_v1` escribe la primera fila sin `source` (no confía en
lo que manda quien llama) y el despachador la agrega después con un UPDATE,
cuando el disparador del INSERT ya corrió. Lo vio GPT al revisar el arreglo
antes de construirlo. Medir la tabla en producción tampoco lo muestra: se ve la
fila terminada.

Un disparador del INSERT se prueba llamando al comando real que escribe la fila
(la bandeja, la RPC), o insertando exactamente la forma de la primera fila que
deja ese comando, y se afirma esa forma (`source` vacío) para que la prueba
falle si alguien la cambia. Para decidir en el INSERT, se usa un dato que el
comando sí escribe de entrada: ahí fue la llave del mensaje (`client_message_id`).

## Trampas de un día con seis migraciones a la vez (2026-12-29)

- **El `with check` de una política se mira después de los disparadores `before`.** Si la
  política exige que una columna venga vacía (`messages.message_direction is null`), un
  disparador que la llene hace que se rechace la fila. El dato se deduce al leer, o se
  cambia la política.
- **Una migración que usa una función de otra con número mayor** pasa en producción, donde
  la otra entró antes, y falla en una base nueva, que las aplica por número. En una función
  `language sql` el cuerpo se revisa al crearla: `set local check_function_bodies = off;`,
  o `plpgsql`, que la busca al correr.
- **Dos ensayos a la vez que reemplazan la misma función se esperan**, y el segundo muere
  por `lock_timeout`: de a uno. También si el otro sólo lee (2026-12-30): dentro de
  `begin … rollback` una lectura deja la tabla tomada hasta el final, y el `alter table` de
  la migración no entra. No queda nada a medias; se repite cuando el otro termina.
- **`tenant_business_date` falla sin nadie conectado** («Active tenant membership required»), y lo que se calcula en el `declare` queda fuera del `exception`
  del bloque: una función de «Hoy» que lee el cierre del día desde el reloj se caía entera. Ahí va `(p_now at time zone workshop_time_zone_internal(taller))::date`,
  dentro del cuerpo.
- **Un permiso escrito como `not (a = b or …)` deja pasar cuando `a` es nulo.** Cada comparación con una columna que puede venir vacía va con `coalesce(…, false)`.
- **Un trabajador nuevo de la pasada de cada minuto** son cuatro cosas: su rama en `work_run_internal`, su reloj en `work_next_due_internal`, su nombre en
  `work_workers_internal` y quién lo despierta (`work_wake_from_row`). `today_handoff` es el ejemplo más corto.
- **Mover un trabajo dentro del guardado de un mensaje, no.** Toma dos tercios de segundo, y una comprobación diferida puede fallar recién al confirmar:
  ahí el mensaje se pierde aunque el disparador atrape sus errores. La fila despierta a la pasada de cada minuto (`work_wake_from_row`).
- **`elsif case … end then` no compila en plpgsql**: el `case` va entre paréntesis. Y `select count(*) over (), fila.* into n, fila` tampoco: dos consultas.
- **Una función `claude_…` nueva con permiso para la app hace fallar `claude_models_in_one_place.sql`**, que las lista todas. Lo de los chats quedó afuera
  de esa lista (`claude_act_`) con su propia prueba.

## Cambiar políticas con tráfico: los candados de una vez, y el ensayo sin tocarlas (2026-12-18)

R-121 reescribe 203 políticas en cuatro lotes. `ALTER POLICY` toma un candado exclusivo
de su tabla y lo guarda hasta el `commit`. El primer ensayo contra producción (un
`begin … rollback` que cambiaba las políticas y comparaba lo que veía cada identidad)
murió a las 19:08 por **deadlock**: tenía `mechanic_jobs` y esperaba `messages`, y una
consulta de la app tenía `messages` y esperaba `mechanic_jobs`. Postgres canceló el
ensayo y no pasó nada, pero un despliegue armado igual habría fallado igual, y mientras
tanto la app esperaba.

- **Un lote que toma candados de varias tablas los pide todos al principio, en una sola
  sentencia y sin esperar:** `lock table a, b, … in access exclusive mode nowait;`. Si
  una está ocupada falla al tiro sin cambiar nada y se reintenta (el despliegue de R-121
  reintenta seis veces cada lote). Así nunca se espera teniendo otra tabla tomada, que es
  lo que arma un deadlock.
- **La equivalencia se ensaya sin cambiar las políticas.** En una transacción que se
  deshace se crean las funciones nuevas (eso no toma candados de tablas) y, para cada
  identidad real, se cuenta fila por fila
  `count(*) filter (where (expresión vieja) is distinct from (expresión nueva))` como
  superusuario con los claims de esa identidad. Sólo lee: no bloquea a nadie y compara
  exactamente lo que importa, expresión por expresión. Comparar «lo que ve cada uno» con
  las políticas cambiadas obliga a tener todas las tablas tomadas mientras se cuenta.

## Una reparación por heurística corre una vez, cuando reemplaza al escritor roto (2026-10-01)

`20261001200000` pasa a su bici las líneas de General que parecen de la bici
(servicios, «Componentes», «Servicio»). Eso vale para lo que dejó la
sincronización vieja; después del arreglo, un componente en General puede ser
una compra aparte, y la regla de «migración idempotente» hacía que volver a
correrla lo moviera (revisión de Codex). La marca es el cuerpo exacto del
escritor roto: antes del paso que lo reemplaza, una tabla temporal `on commit
drop` guarda si `md5(prosrc)` es el de producción antes del cambio, y la
reparación sólo corre si lo es. Un recálculo puro (subtotales, espejos de la
factura) sí se repite sin marca. Y el read-back no puede exigir «ninguna
línea queda así»: eso es lo que hizo la migración, no una regla del sistema;
va como columna informativa.

Para probar una reparación sobre un estado viejo, ese estado se siembra con
`set local session_replication_role = replica`. Con los disparadores vivos,
vincular la factura al trabajo corre la factura → el trabajo, que reescribe
líneas y espejos, y una factura `paid` sin pago vuelve a `confirmed`: el
fixture deja de parecerse a producción (costó dos corridas). Se agrega un
control: sin la marca de la sincronización, la guardia de lo pagado sigue
rechazando el mismo cambio.

## Un disparador nuevo en una tabla del respaldo del taller se registra en la recuperación (2026-10-01)

`workshop_restore_effects_review_internal` rechaza la recuperación
(`unreviewed_effect`) si una tabla del respaldo tiene un disparador de INSERT
que no está en `workshop_restore_trigger_review_internal`. Un disparador nuevo
—también uno de UPDATE que incluya INSERT— se crea con exactamente
`when (not public.workshop_restore_effect_suppressed('public.<tabla>'::regclass, '<nombre>'::name))`
(sin otras condiciones: la revisión compara el texto que imprime
`pg_get_triggerdef`) y se agrega al registro renombrando la función y
uniéndola, como `20260930181000`. Con eso la recuperación lo apaga y devuelve
las filas tal como se respaldaron. El read-back de cada migración fija los
totales (30/12 en `181000`). Se probó con una primera versión de
`20261001200000` que agregaba dos disparadores; el dueño la corrigió y esa
versión no se desplegó.

**Corrección del 2026-12-07 (R-31, `20261207230000`):** la cláusula sola ya
es la revisión. Un disparador que la lleva queda revisado y apagado durante
la recuperación sin fila en el registro, y ya no se renombra ni se une la
función. Además, la cláusula puede cerrar una condición propia:
`WHEN ((<condición>) AND (NOT workshop_restore_effect_suppressed(…)))`, como
último operando de un AND de primer nivel, nunca dentro de un OR. El registro
queda sólo para lo que debe correr durante la recuperación (`keep`). La
prueba `workshop_recovery_reviews_every_effect` corre en cada copia de
`test_production_shape.sh` y falla antes de producción si un disparador de
INSERT nuevo no la lleva. Lo confirmó el 2026-12-18 `20261218200000`: tres
disparadores con la cláusula sola y la prueba en 14/14, sin tocar el registro.

## Una búsqueda por palabras usa la regla de plurales (R-149, 2026-12-20)

Una función que busca lo que dijo una persona en nombres de productos arma cada palabra con
`search_word_pattern_internal(palabra)` y compara con `~`, sobre el texto sin tildes ni
mayúsculas. No se corta la «s» a mano: «luces» es «luz», «ejes» es «eje» y «topes» no es
«Topeak». `a_plural_finds_its_singular.sql` falla si aparece otra copia. Se prueba con las
palabras de las categorías, no con el ejemplo que la motivó.

## Una tabla del taller requiere una decisión de respaldo (R-129, 2026-12-20)

Al crear o renombrar una tabla de `public` con `tenant_id`, o agregarle esa
columna, actualizar `workshop_backup_policy_internal()` en la misma migración.
Cada nombre va explícito, con el motivo para recuperarlo, conservar las filas
vivas sin escribirlas o excluirlo. Para recuperar, indicar el orden respecto de
sus padres y si sólo vuelve con su raíz. Revisar los efectos de INSERT (R-31)
y probar la pérdida real, la consulta previa y la mezcla. Al retirar una tabla,
considerar también cómo leer las claves de copias ya guardadas.

La prueba fija de la copia local nombra cada tabla sin clase. Ni el prefijo ni
la presencia de una llave foránea bastan para decidir. Una fila que se borra
con el trabajo puede ser una fecha que hay que recordar o un permiso que no se
debe reactivar. La captura y la mezcla salen de esta clasificación.

## Borrar un cliente borra sus bicis y sus trabajos (2026-10-03)

`DELETE FROM customers` no se detiene ante la actividad del cliente: las
llaves foráneas **borran en cascada** `bikes`, `mechanic_jobs`, `vehicles`,
`customer_addresses` y la fidelización, y **dejan en NULL** el cliente de
`sales_invoices`, `orders`, `online_orders`, `smart_tasks` y
`whatsapp_conversation_bindings`. La lista de clientes antigua ofrecía
«Eliminar» en cada fila con una confirmación, así que un clic podía llevarse
las bicis y los trabajos de un cliente y dejar sus facturas sin dueño. Desde
este día la app sólo ofrece eliminar en la página del cliente y sólo si no
tiene bicis, trabajos ni facturas.

**Desde `20261003220000` la base lo impide** (`trg_guard_customer_delete_activity`,
BEFORE DELETE): borrar un cliente con bicis, trabajos —también uno con
`deleted_at`—, vehículos, facturas o pedidos falla con `customer_has_activity`
(SQLSTATE 23503, PostgREST 409; el detalle dice qué tiene), venga de la app,
de SQL o de otra función. Revisar primero y borrar después, en dos consultas,
**no** bastaba: la primera versión de la app lo hacía así y Codex mostró la
ventana; se reprodujo en local con dos sesiones (una bici confirmada 50 ms
antes del borrado se fue en la cascada) y con la guardia el borrado espera a la
bici, la ve y se niega. Funciona porque Postgres bloquea la fila antes de un
BEFORE DELETE y la llave de la fila hija pide `FOR KEY SHARE` sobre ella. El
borrado en cascada desde otra tabla (`tenants`) pasa por
`pg_trigger_depth() > 1`. `sales_orders` y `work_orders` no tienen acción y su
propia llave ya devuelve 23503. En local `sales_orders` sí borra en cascada y
`work_orders` no existe: el `--verify` de la llave sólo se cumple en producción.

## JSONB backup redaction preserves structure and derived metadata

**2026-08-09 — supplier historical-backup gate.** Removing sensitive keys
from a JSONB snapshot is a structural rewrite, not just a security predicate.
When the payload contains arrays, expand them `WITH ORDINALITY` and aggregate
with an explicit `ORDER BY`; otherwise PostgreSQL does not guarantee that the
restored business rows retain their original order. In the same atomic update,
recalculate every payload-derived field such as `backup_size_bytes`, and make
the command result report the persisted post-redaction value rather than the
pre-redaction estimate.

The minimum regression is one sequence: dry-run identifies the exact manifest
without mutation; apply removes only the intended keys while preserving row,
array order and unrelated JSON; read-back reports zero candidates and correct
derived metadata; a second apply is a no-op with byte-identical payload and
metadata. A production gate must additionally scan the complete JSON tree
read-only, because checking only the canonical array can turn an unexpected
legacy shape into a false zero.

## La CLI sin sesión no deja registrar la versión: el registro va por el wrapper (2026-10-06)

`deploy_migration.sh` aplicó y verificó `20261006090000` en producción y falló
al registrar: `migration repair` respondió `FGA Authentication Error.
Unauthorized`, y lo mismo `projects list` y el conector MCP de Supabase.
La página de estado de Supabase estaba en verde: es la autorización de la
cuenta (el token de la CLI y el del conector), no una caída. El
`just db-preflight` lo dice antes: «CLI authentication missing or invalid».

La migración ya estaba en producción y verificada. Registrar esa versión exacta
es autónomo, y es una fila: `version`, `name` (el nombre del archivo sin la
versión) y `statements`. La CLI guarda en `statements` cada sentencia
separada por los `;` de nivel superior, con sus comentarios delante y sin el
`;`. Se escribe esa misma fila con `query.sh production --write` (las
sentencias entre comillas de dólar propias) y se confirma con
`migration_status.sh` → `APPLIED`. Esto **no** sirve para registrar una versión
que no se aplicó y verificó: eso sigue siendo una reparación que decide el
dueño.

Lo que la CLI sin sesión sí deja fuera es el plano de control (desplegar
funciones Edge, secretos): eso necesita volver a iniciar sesión en la cuenta.

## Insertar una tienda cambia el sujeto de la petición (2026-10-06)

En un sembrado o un pgTAP, `insert into public.tenants` deja el id de la
tienda en `request.jwt.claim.sub`. Si después se inserta un producto con
`tax_rate`, el disparador de la clasificación de IVA registra a `auth.uid()`
como autor y la llave a `auth.users` falla con el id de la tienda. Los
`set_config` del autor van **después** de crear la tienda. Una tienda nueva
nace además con ajustes por defecto (`site_title`…): los de la prueba van con
`on conflict (tenant_id, key) do update`.

Lo mismo con un trabajo (2026-12-07): `set_mechanic_job_created_by` llena
`mechanic_jobs.created_by` con `auth.uid()`, que era el id de la tienda, y la
llave falló. Tras crear las tiendas se limpian los dos,
`request.jwt.claims` y `request.jwt.claim.sub`, antes de sembrar trabajos.

Una suite que pasa en la forma de producción y falla en la base local suele
ser la base local atrasada: no aplica sola las migraciones nuevas. El
2026-12-07 `mechanic_job_lifecycle_ledger.sql` falló 2 de 12 en local con los
disparadores nuevos apagados y pasó 12 de 12 en la forma de producción. Manda
la forma de producción (`scripts/db/test_production_shape.sh`).

## Cloud sessions: the wrapper cannot reach production, the Supabase MCP can

**2026-09-15, decisión del dueño.** A Claude Code session running in the
cloud (claude.ai/code) has no keychain, no `SUPABASE_DB_PASSWORD`, no Supabase
CLI, and its network policy blocks TCP 5432/6543 to
`aws-1-sa-east-1.pooler.supabase.com` (`pg_isready` gets no response). The
wrapper is therefore unusable there, and a CPU alert stayed undiagnosed for a
round because the agent reported "no credentials" instead of using an
integration. The owner's instruction: «dime cuál es la mejor integración de
Claude con Supabase y configurémosla, no seas limitado».

The accepted path for cloud sessions is the official Supabase MCP connector,
scoped to the production project and read-only:

```
https://mcp.supabase.com/mcp?project_ref=xzdvtzdqjeyqxnkqprtf&read_only=true
```

added in claude.ai → Settings → Connectors → *Add custom connector*, then
authorised with the owner's Supabase login. The owner connected it on
2026-09-15 and the session found it **writable** (`create temp table`
succeeded), so `read_only` is not something to rely on blindly: probe it, and
behave as read-only unless the task is an implementation/fix with the owner's
go-ahead. The connector does not carry the wrapper's journal, row cap, or
sensitive-column guard: name the columns you need, never star-project a table
listed in `scripts/db/sensitive_tables.txt`, add `limit` to every
row-returning query, and keep results out of committed files. Governed
migrations still go through the wrapper from a machine that holds the
credential; a live emergency fix applied through the connector (2026-09-15:
one `create or replace function` that stopped a 900-request/s retry storm) is
recorded as a migration file in the same task and read back live, exactly as
a wrapper write would be.

**Governance gap found the same day.** A cloud session clones the default
branch, `main`, which on 2026-09-15 was 94 commits and five weeks behind the
working branch `smartpegas1.0`; and the working branch itself was eight days
behind the Mac checkout: the function burning the instance had been pushed
(`20260829160000_supply_need_refinement_modes.sql`, on `smartpegas1.0`), but
the twenty migrations deployed to production between 2026-09-08 and
2026-09-15 existed only on the Mac until the owner's local session committed
them that afternoon. Two rules follow. A cloud session fetches
`origin/smartpegas1.0` (until `main` is the working line, see
`docs/runbooks/MAIN_BRANCH_CUTOVER.md`) before claiming that anything is
absent from the repository. And a deploy through the guarded wrapper is not
finished until its migration file is pushed: production must never be ahead
of `origin`.

**El Mac también pierde el pooler, y vuelve solo (2026-10-08).** En una ronda
de mensajería `query.sh production` se quedó colgado sin error durante cerca de
una hora: el pooler de `sa-east-1` no contestaba desde la red del Mac, con la
credencial y la CLI en orden. No es un problema de sesión: las lecturas
siguieron por el conector MCP (con las reglas de arriba) y la migración esperó.
Al volver la red, el `--verify` falló antes de aplicar como debía y el despliegue
salió entero por `deploy_migration.sh`. Una escritura no se adelanta por el
conector por esta causa: se espera y se reintenta el wrapper. Y en zsh de este
Mac no existe `timeout`; un `timeout 60 query.sh …` no corre nada y no imprime
nada, que se lee igual que el cuelgue.
Se repitió el 2026-12-02: `psql` decía «Operation timed out» en las tres IP del
pooler, en 5432 y en 6543, aunque HTTPS y SSH salían bien. Para descartar
en un minuto un bloqueo de la IP o una caída de Supabase:
`nc -z -G 5 aws-1-sa-east-1.pooler.supabase.com 5432` no conecta,
`scripts/supabase_cli.sh network-bans get --project-ref <ref> --experimental`
devuelve la lista vacía y `status.supabase.com` dice que todo opera normal. Eso
es la red del Mac. Esa vez la causa fue el lugar: el dueño estaba en un café y
esa red no deja pasar los puertos de Postgres («es el mismo error de siempre,
que no estoy en la casa»). Lo arregla cambiar de red: con internet compartido
desde su celular conectó al primer intento. Esperar no sirve. Se le dice apenas aparece el
timeout, antes de investigar a Supabase. No se levanta un bloqueo que no existe.

**Otra falla distinta: el nombre no se resuelve (2026-12-09).** `psql` dijo
«could not translate host name "aws-1-sa-east-1.pooler.supabase.com"»: el DNS
de la red respondía REFUSED a los nombres de Supabase, aunque resolvía otros
y el puerto 5432 estaba abierto. No es un problema de puertos, y volvió solo
en unos minutos. Se espera en segundo plano con
`until host aws-1-sa-east-1.pooler.supabase.com; do sleep 20; done` y se
sigue con lo que no necesita la base. No se rodea el DNS de la red con otro
resolvedor ni con `PGHOSTADDR`: esa noche se hizo una vez para unas
lecturas, y no es el camino.

## Credentials

**Formato de resultados (2026-09-15).** `query.sh --format json` envuelve la
consulta completa en una subconsulta. Un archivo local con `BEGIN`, fixtures y
`ROLLBACK` debe usar el formato table predeterminado, no JSON; no es un fallo
del candidato. Evita también llamar `result` a una columna de salida JSON:
coincide con el alias del wrapper y PostgreSQL puede serializar esa columna
directamente en lugar de la fila. Usa un nombre explícito como `readback` y
comprueba la forma devuelta antes de consumirla. Estos dos supuestos causaron
un ensayo local fallido y una preparación detenida; ninguna escritura llegó a
producción por esos intentos. Por la misma razón, una escritura con
`RETURNING` (`UPDATE … RETURNING`) va en el formato predeterminado: dentro de
la subconsulta es un error de sintaxis y no se escribe nada (2026-11-18, la
escritura de las filas de /servicios; se confirmó con el md5 del valor que no
había cambiado y se repitió sin `--format json`).

Un archivo que parte con `\set` también va en formato table. En csv y json el
texto viaja con `-c`, y la consola toma su primera línea como una sola orden:
no corre lo que sigue y termina en 0. El 2026-12-31 un ensayo en producción
«salió bien» así, sin haber corrido nada; se notó porque no imprimió filas.
Desde ese día `query.sh` lo rechaza y dice qué formato usar.

Check presence, never print values, connection strings, or credential-bearing
commands. Sources and per-consumer scope are in `SUPABASE_WORKFLOW.md`
("Credentials and what each one does"). A publishable/anon key is public client
identity and does not bypass RLS; a secret key is privileged and is never an
ordinary test identity.

## Tres trampas de una migración de catálogo grande (2026-09-16)

Salieron del bloque 1 de carga residual (487 políticas reescritas, 44
cambios de índices), y cada una costó una pasada:

- **Postgres deparsea `(select f())` como `( SELECT f() AS f)`**, en
  mayúsculas y con alias. Un read-back que busque «llamada sin envolver» con
  `~ '(?<!select )…'` cuenta como sin envolver todo lo que acaba de envolver;
  en local dio 426 «pendientes» tras una migración correcta. Se compara con
  `~*` (o con `lower()`), y el generador que envuelve también ignora
  mayúsculas para no envolver dos veces.
- **Cada sentencia por el pooler cuesta ~200 ms de viaje.** 550 `ALTER
  POLICY` sueltos dentro de una transacción son ~110 s con ACCESS EXCLUSIVE
  sobre ~290 tablas. Se agrupa cada sección en un `do $block$ … end $block$`
  con `execute $ddl$ … $ddl$` por sentencia: un viaje por sección, la
  transacción dura segundos y `lock_timeout = '5s'` sigue cubriendo la
  espera. El archivo sigue siendo legible sentencia por sentencia.
- **Un índice único sin constraint no tiene «constraint propio».** Al contar
  `pg_constraint.conindid = <índice>` para afirmar cuántas FKs cuelgan de un
  índice, un `uq_*` creado con `create unique index` cuenta sólo FKs (17),
  mientras que su gemelo `*_key` creado con `unique (…)` cuenta 1 propio más
  las FKs. Restarle «uno» a todos por igual hizo fallar el read-back después
  de aplicar; el deploy quedó aplicado sin stamp y se cerró en una segunda
  pasada idempotente. Leer `contype` antes de escribir el número.

## Lo nuevo dice qué es: el asistente lee los comentarios (2026-12-19)

Desde R-137 el asistente del ERP escribe sus propias consultas. Busca por el nombre y por el
comentario de cada tabla, columna y función, así que un dato sin explicación lo obliga a adivinar:
contó por enviados presupuestos que nadie había mandado, con la consulta bien escrita.

- Una tabla nueva lleva `comment on table` en la misma migración: qué es y qué filas cuentan
  («valen las filas con deleted_at vacío»). `the_assistant_reads_the_shop.sql` falla si sube el
  número de tablas sin explicación.
- Una columna lleva comentario cuando su nombre engaña: `total_cost` es lo presupuestado, no un
  costo; `stock_movements.quantity` cambió de signo según la época.
- Una regla que las pantallas aplican y la base no dice (qué trabajo es de prueba, cuál está
  activo) se ofrece como función `stable` con su comentario, para `authenticated` y no para `anon`.
  Así la encuentra sola: no hay lista que actualizar.
- Nombre o cuerpo con `token`, `secret`, `credential` o `password` la deja afuera, y también una
  función que entregue el texto de un chat.
- Se comprueba con los datos antes de escribirlo: un comentario equivocado es peor que ninguno.

**Sólo lectura dentro de una función volátil.** `set_config('transaction_read_only', 'on', true)`
deja escribir antes (la firma, el registro) y nada después, y PostgreSQL no permite volver atrás en
la misma transacción. En un pgTAP, cada llamada va en un bloque que se deshace: si no, el resto de la
prueba queda en sólo lectura.

## `greatest` y `least` ignoran los nulos (2026-12-17)

`greatest(null, 0.6)` da `0.6`, no nulo. En «Disponible» la temporada de un mes se
acotaba con `least(greatest(x, 0.6), 1.15)`: sin un año de datos, `x` era nulo y el mes
quedaba con 40 % menos de ventas en vez de «no sé». Ninguna prueba lo notó, porque el
resultado era una cifra razonable; lo mostró calcularlo para 24 semanas pasadas. Un nulo
se resuelve antes de acotar: `case when x is null then 1 else least(greatest(x, 0.6), 1.15) end`.

## Un alias que se llama como una columna es la columna (2026-12-24)

`job_reception_json_internal(document)`, con `mechanic_job_reception_documents document` en el
`from`, no recibe la fila: esa tabla tiene una columna jsonb `document`, y gana la columna. Falla con
«function …(jsonb) does not exist», que parece una firma o un permiso que falta. Una tabla que se pasa
entera a una función lleva un alias que no sea columna suya («paper»).

## Una función nueva nace con `service_role`, y un pgTAP ordenado compara con ICU (2026-09-16)

Supabase declara `alter default privileges in schema public grant all on functions to
anon, authenticated, service_role`. Cada función que una migración crea nace con esos tres
grants **explícitos**; `revoke all … from public` no toca ninguno. La fachada
`get_public_product_facets_v2` pasó la revisión de lectura y falló el pgTAP de fachadas
públicas (`service_role` seguía con EXECUTE): costó una corrida y una reaplicación local.

- Toda migración que cree una función escribe primero
  `revoke all on function … from public, anon, authenticated, service_role;` y después el
  `grant execute … to …` que corresponde (patrón de `20260722200000_add_public_catalog_facets.sql`).
  Un núcleo privado llamado desde una fachada `security definer` no lleva grant alguno.
- En pgTAP, un `order by` sobre texto usa la collation ICU de la base: la puntuación se ignora
  en el primer nivel y `spec:x_len` sale antes que `spec:x:`. Cuando el orden de un
  `results_eq` importa, `order by columna collate "C"` en ambos lados; la expectativa entonces
  vale en local, en CI y en producción.

**Corrección (2026-12-09, R-33): en producción una función nueva nace para `PUBLIC`.** El
default del esquema que se lee hoy (`pg_default_acl`) da EXECUTE sólo a `postgres` y
`service_role`: 20260726020000 le quitó `anon` y `authenticated`. Pero Postgres suma el default
global, que da EXECUTE a `PUBLIC`, y la línea de esa misma migración
`alter default privileges in schema public revoke execute on functions from public` no hace
nada: un default por esquema no resta lo que da el global. Cada función nueva queda entonces
para cualquiera (`=X/postgres` en su ACL), `anon` incluido. Así nacieron once funciones con
privilegios entre agosto y diciembre, cuyas migraciones no traían el `revoke` de arriba;
ninguna entregó datos.
- La regla de arriba sigue: `revoke all … from public, anon, authenticated, service_role;` y
  el `grant` que corresponde, en la misma migración. Una de disparador no se concede a nadie.
- `deploy_migration.sh` lee `scripts/db/deploy_invariants.sql` después de las lecturas de
  cada migración y antes del sello: no sella si una función con privilegios quedó para
  `PUBLIC` o una de disparador para un usuario, y nombra cuál.
  Desde el 2026-12-19 `test_production_shape.sh` corre el mismo archivo después de aplicar
  y antes de las suites: una lista que decidía por su cuenta qué factura es una venta pasó
  todas las pruebas y recién cayó con el SQL ya en producción, sin sellar.
- Cerrar el default global (`alter default privileges for role postgres revoke execute on
  functions from public`) se midió en la copia y se descartó: 18 de 47 suites con funciones
  de ayuda que corren como usuario fallan con `permission denied for function`.
- Una función con privilegios nueva para `anon` entra, en la misma tarea, en la lista
  permitida de `auth_tenant_provisioning_hardening` (el aserto «anonymous SECURITY DEFINER
  execution is limited…»).
- Una función con privilegios que un usuario puede llamar lee el rol con `auth.role()` y el
  usuario con `auth.uid()`, nunca `auth.jwt()` ni `request.jwt.*` a mano: la misma suite lo
  revisa para que una autorización por `user_metadata` no pase inadvertida. Quien cambia
  `request.jwt.*` para firmar como otro, lo devuelve como lo encontró
  (`workshop_notice_dispatch_whatsapp_internal`), y quien lo llama no tiene que reponerlo.
- **`set local role anon` no basta para probar lo que llama la tienda (2026-12-24).**
  `auth.role()` lee `request.jwt.claims`: con `{}` contesta vacío, y las guardias creen que
  llama el servidor. La firma desde el WhatsApp pasó sus 40 pruebas y falló con el dueño: la
  guardia de los mensajes enviados rechazó a `anon`. Antes de llamar va
  `set_config('request.jwt.claims', '{"role": "anon"}', true)`, y en un ensayo contra
  producción también.
- **Lo principal no se pierde por lo que viene después.** En un comando que llama un cliente,
  marcar un mensaje o pedir un aviso va en su propio bloque con `exception`, que lo deja en el
  registro con `raise warning` (`sign_job_reception_by_link_v1`).

**Un pgTAP no borra de `storage.objects` sin la marca de la API (2026-09-29).** El
disparador `storage.protect_delete` rechaza un `delete` directo («Direct deletion from
storage tables is not allowed»), también como `postgres`, y la prueba se corta ahí sin
plan. La API de Storage borra con `select set_config('storage.allow_delete_query', 'true',
true);` dentro de la transacción; la prueba hace lo mismo. Estaba sólo en un comentario de
`workshop_command_outbox.sql` y costó una corrida en `managed_image_urls_exist.sql`.

**Con las tablas pasa lo mismo, y los privilegios son siete (2026-09-29).** Una tabla nueva
nace con todos para `anon` y `authenticated`. `revoke select, insert, update, delete` deja
TRUNCATE, REFERENCES y TRIGGER, y el RLS no cubre TRUNCATE. Así nació
`mechanic_job_creations` (recibos del alta). Su read-back miraba sólo los cuatro de siempre y
pasó; lo encontró la revisión de Codex. Una tabla que la API no toca lleva
`revoke all on … from public, anon, authenticated`. Su verificación recorre los siete con
`has_table_privilege` (patrón en
`supabase/manual_checks/verification/20260929010000_create_mechanic_job.sql`).

## Un trigger diferido se prueba nombrándolo, nunca con `set constraints all` (2026-09-26)

Un pgTAP corre en una transacción que nunca hace commit, así que un `constraint trigger …
deferrable initially deferred` no dispara solo: hay que forzarlo con `set constraints`.
`set constraints all immediate` fuerza **todos** los diferidos pendientes de la base, también
los de identidad de otros módulos. La sincronía de cuentas de `smart_tasks` lo usó y
`link_erp_user_to_employee` cayó con `employee_erp_link_inconsistent` a mitad de la fixture,
un falso rojo que costó una ronda de diagnóstico.

- Se nombran sólo los triggers bajo prueba, y se devuelven a diferidos enseguida:
  `set constraints trg_a, trg_b immediate; set constraints trg_a, trg_b deferred;`, dentro
  de un ayudante `pg_temp` que simula el commit (patrón `pg_temp.commit_sync()` de
  `supabase/tests/smart_task_employee_assignee.sql`).
- La verificación `--verify` de un trigger así afirma `tgdeferrable`/`tginitdeferred` y
  `tgenabled in ('O','A')`: un trigger en modo `R` (réplica) existe, pero no dispara en
  una sesión normal.

## Antes de llevar un efecto de la app a un comando, mira los triggers de la tabla (2026-09-28)

Lo que la app hacía «después de la respuesta» se pierde cuando otro confirma el comando (la
bandeja tras un reinicio, la consulta del recibo), y la corrección natural es meterlo en el
comando. Antes de escribirlo, lista los triggers de cada tabla que el comando escribe
(`select tgname, pg_get_triggerdef(oid) from pg_trigger where tgrelid = '<tabla>'::regclass
and not tgisinternal`): puede que la base ya lo haga. `trg_auto_parse_item_description`
(AFTER INSERT en `mechanic_job_items`) creaba las tareas de cada línea del catálogo desde su
descripción, y la app las volvía a crear con otra regla: 32 nombres repetidos en 8 líneas de
producción. La primera corrección del comando de líneas agregó una tercera copia; su pgTAP
pasaba porque la línea de prueba no tenía `product_id` y el trigger no la tocaba. El dueño es
el trigger; se quitan las copias y la prueba usa una fila que sí lo dispara.

## El archivo `--verify` no admite bloques ni constantes plegables (2026-08-19)

Un read-back de `deploy_migration.sh` corre por la ruta de **lectura remota**, y
ahí hay dos trampas que cuestan un intento de despliegue cada una:

- **Nada de `do $$ begin ... end $$`.** El guard de transacciones busca `begin`
  después de `;` y el bloque PL/pgSQL lo dispara: *«Remote read-only SQL files
  cannot manage transactions»*. Se escribe con `select` planos. Ese rechazo
  llegaba después de aplicar la migración, que quedaba en producción sin su
  sello; el 2026-12-07 cuatro read-backs con bloques `DO` estuvieron en la
  lista de esa noche hasta que se pasaron uno por uno por esa ruta. Desde
  ese día `deploy_migration.sh` revisa cada `--verify` con el mismo guard
  antes de aplicar nada. La copia de la forma no lo nota: aplica los
  read-backs con `psql` directo.
- **La rama que el `CASE` no toma igual se evalúa.** El planificador pliega
  constantes: `else (1 / 0)::text` revienta aunque la condición sea verdadera, y
  `'public.fn(args)'::regprocedure` revienta cuando la función no existe aunque
  ese `when` nunca se alcance. El divisor va como agregado sobre un conjunto
  vacío —`(select (1 / count(*))::text from pg_class where relname = '__x__')`—
  y la existencia de una función se resuelve con `to_regprocedure(...)::oid`,
  que devuelve NULL en vez de fallar.
- **Nada que escriba ni bloquee filas (2026-11-07).** El read-back corre en
  `BEGIN READ ONLY`: llamar a una función que hace `select … for update`
  —aunque sea sólo para contar una lectura— revienta con *«cannot execute
  SELECT FOR UPDATE in a read-only transaction»*, y revienta **después** de
  aplicar. `20261107130000` quedó aplicada sin sello por un read-back que
  canjeaba un código de PDF bien formado. Se dejó en el read-back sólo el
  código mal formado (responde antes de buscar la fila; el pgTAP cubre el
  resto) y se volvió a correr `deploy_migration.sh`, que reaplicó sin daño
  porque la migración era idempotente (`create or replace`, `if not exists`),
  verificó y estampó. Costó una vuelta de despliegue. Con una migración que
  no se puede repetir esa vuelta no existe: el read-back se corre contra
  producción antes de desplegar, como pide «Un read-back que no falla antes
  de aplicar no prueba nada».

Ejemplo completo: `.tmp/db/payment-level-sales-tax-readback.sql`.

**Y producción no tiene todas las migraciones del árbol.** `20260723023000`
(correcciones auditadas de pago) nunca se desplegó, así que
`sales_payment_edit_events` y `correct_sales_payment` no existen allá y una
migración que las asuma falla a medio aplicar. Antes de reemplazar una función,
compruébalo con `to_regclass`/`to_regprocedure` contra producción y haz esa
sección condicional.

## Una vista `_metrics_` puede tener una fila por producto, no por par (2026-08-23)

`purchase_candidate_metrics_v1` parece el sustrato natural para «a quién le
compramos esto»: trae `supplier_id`, `supplier_name`, `purchase_count`,
`purchased_units` y costo aterrizado. **Tiene una fila por producto**, no una
por producto×proveedor —medido: 267 filas, 267 productos distintos, 12
proveedores—, así que agregar por proveedor ahí le atribuye TODA la historia de
un producto a su último proveedor.

El hecho es la línea: `purchase_line_landed_cost_observations_v1`, que además
prorratea el flete (`landed_unit_cost_net`). Comparar por precio unitario base
premia al importador barato contra el distribuidor local por una diferencia que
el flete se come.

Antes de agregar por una dimensión, comprueba la granularidad real con
`count(*)` contra `count(distinct <dimensión>)`. El nombre de la vista no la
declara.

### Un forward que agrega una clave ajena tiene que poder volver a correr

Una `foreign key` compuesta cuelga del índice único al que apunta, así que un
`drop constraint if exists` sobre ese índice falla mientras la clave ajena
exista. Si el forward crea las dos, retira **primero** la clave ajena y después
el índice; si no, el archivo se aplica una vez y falla en el segundo intento
—que es exactamente lo que pasa al probarlo en local antes de desplegarlo—.
Costó dos vueltas el 2026-08-31.

## Producción tiene un arreglo a mano que el repositorio no tiene (2026-09-02)

`public.auto_update_purchase_list_on_invoice_status()` difiere entre producción
y lo que generan las migraciones: producción envuelve el `product_id` con
`nullif(…, '')::uuid` dentro de un `begin … exception` y las migraciones
siguen con el cast directo. La batería local completa (`just db-gate`, 173
archivos) muere por eso en `supplier_relationship_foundation.sql`, prueba 38
(`invalid input syntax for type uuid: ""`), **antes** de llegar a cualquier
bloque que se agregue al final de ese archivo. Un bloque nuevo ahí no se
ejecuta y su verde es mentira.

**Un archivo de migración no es el cuerpo vivo (2026-11-26).** Antes de un
`create or replace` de una función que ya existe, el punto de partida es
`pg_get_functiondef` de producción, comparado por md5 del cuerpo con el texto
del repositorio. `enforce_messaging_tenant_consistency()` —la guardia de cada
mensaje— tiene en `20260721233000` un texto posterior (con los chequeos de
`messages` anidados) que producción nunca corrió: lo vivo, en producción y en
local, es el de `supabase/sql/core_schema.sql` (md5 `f94314ae…`). Copiar del
archivo de migración habría desplegado una reescritura sin probar de todos los
inserts de mensajes en vez de las dos líneas que cambiaban. Costó una vuelta:
la primera comparación dio md5 distinto y obligó a leer el cuerpo vivo.

**Una regla de acceso tampoco (2026-12-31, R-378).** Las de `storage.objects`
de febrero salieron de un guion que se corrió a mano
(`supabase/manual_checks/archive/`), no de una migración: R-377 cambió las que
nombra el repositorio y se le pasó una. Al cerrar un espacio o una tabla se
parte de `pg_policies` **de producción**, con todas sus reglas y sus `roles`, y
la prueba entra como cada uno: `anon`, un cliente con cuenta, el equipo.

Mientras el arreglo no vuelva al repositorio como migración, un comando nuevo
se prueba en **su propio archivo pgTAP** con sus propias fixtures y
`request.jwt.claims` en `service_role` (ver
`supabase/tests/supplier_sales_rep_command.sql`), y se corre solo con
`just db-test <archivo>`. Ojo: `db-gate` reconstruye local desde las
migraciones pero no siempre deja aplicada la última recién escrita (dijo
«historical fixture hash unchanged» y la función no existía); comprobar con
`to_regprocedure` y, si falta, aplicarla en local con `query.sh local --write
--file`.

Quien tome el arreglo del trigger: escribir la migración con la versión de
producción (`pg_get_functiondef` en `production` es la fuente), no la copia
local.

## Un comando que escribe la tabla directo puede estar muerto desde que nació (2026-09-17)

**Costo real: una función del ERP que nunca funcionó y nadie había reportado.**

`Agregar imagen…` en la ficha del proveedor fallaba siempre con
`PostgrestException(message: permission denied for table suppliers, code:
42501)`. La causa no era RLS —una política que niega contesta *«new row
violates row-level security policy»*— sino la **ausencia de grants**: el rol
`authenticated` no tiene ningún privilegio sobre `public.suppliers`, ni
`UPDATE` ni `SELECT`. Todo lo que el cliente hace con proveedores va por RPC
`security definer`; ese comando era el único del módulo que intentaba
`.from('suppliers').update(...)`, y por eso era el único roto.

Lo que queda:

- **Antes de escribir una tabla desde el cliente, mirá los grants, no las
  políticas.** `select grantee, privilege_type from
  information_schema.role_table_grants where table_name = '<tabla>'`. Si
  `authenticated` no aparece, esa tabla no se toca desde la app: tiene una RPC,
  o hay que escribirla.
- **El vecindario manda.** Si los comandos hermanos del mismo gateway van por
  RPC y uno va por tabla, ese uno está mal, aunque compile y aunque nadie se
  haya quejado. Los 42501 sólo aparecen cuando alguien usa la función.
- **Una RPC nueva nace con el grant por defecto de `public`.** Se retira y se
  entrega explícito (`revoke all … from public; grant execute … to
  authenticated, service_role`), y el read-back lo comprueba con
  `has_function_privilege` para los dos roles —el que debe y el que no—.

El read-back también afirma lo que **no** cambió: que `authenticated` sigue sin
poder escribir la tabla directo. Una migración que abre la puerta que intentaba
forzar el cliente arregla el síntoma y pierde el aislamiento.

## `create or replace view` borra las `reloptions` (2026-09-17)

**Costo real: una vista quedó sin `security_invoker` en producción, entre el
apply y el read-back.**

Agregar una columna a `supplier_profile_read_model` con `create or replace view
… as select …` aplicó bien la columna **y dejó `reloptions` vacío**: la vista
pasó de `security_invoker=true` a ejecutarse con los permisos de su dueño, que
es exactamente lo contrario de lo que esa vista necesita. No hay aviso; hay que
volver a declararlo:

```sql
create or replace view public.<vista>
with (security_invoker = true) as
  select …;
```

Dos cosas que sí funcionaron y conviene repetir:

- **El read-back lo atrapó.** La aserción afirmaba lo que no debía cambiar —que
  la vista sigue siendo invoker y que `authenticated` la sigue leyendo—, no sólo
  que la columna nueva existiera. Un read-back que sólo comprueba lo agregado
  habría dejado el agujero abierto y sellado la migración.
- **`create or replace` sólo agrega columnas al final.** La columna nueva va
  después de la última; reordenar o insertar en medio exige `drop view`, que se
  lleva los grants y las dependencias.

## Un relleno masivo desde fuera se mira antes de escribirlo (2026-09-17)

Rellenar `suppliers.image_url` con el icono que publica cada sitio dejó 27 filas
nuevas en producción. Lo que evitó los peores errores no fue el código: fue
**montar las 27 imágenes en una hoja de contacto y mirarlas** antes del
`update` —aunque mirarlas **no bastó**; ver la corrección de abajo—. Tres cosas
que sólo se ven mirando, y que ninguna validación de tamaño o de tipo habría
detenido:

- **El favicon puede ser el de la plataforma, no el de la marca.** `cge.cl`
  servía la W de WordPress en 80×80: un PNG válido, del dominio correcto, y
  completamente equivocado como logo de CGE.
- **`qlmanage` convierte un SVG roto en un PNG perfectamente válido.** El de
  AliExpress no parseaba, y Quick Look rindió *el mensaje de error* en 512×512.
  Pasó el filtro de dimensiones y de formato; se cayó al verlo.
- **Un logotipo claro sobre fondo transparente desaparece.** Se compone sobre el
  fondo que lo deja ver —la luminancia media de lo opaco decide blanco u
  oscuro—, no sobre el que uno supuso.

Dos notas de herramienta para la próxima:

- **`supabase storage cp` sube al bucket**, con `--experimental`, y resuelve el
  proyecto **desde el directorio de trabajo**: corriéndolo fuera del repo
  contesta `LegacyProjectNotLinkedError` aunque el enlace exista. Es el camino
  para subir un archivo sin service-role key, y deja el objeto donde la app ya
  los pone (`vinabike-assets/suppliers/<tenant>/<supplier>/`).
- **Después del `update`, comprobar que cada URL guardada responde una imagen.**
  Una fila con una URL muerta se ve igual que una fila sin imagen hasta que
  alguien abre la pantalla. Un `HEAD` por fila cuesta segundos.

### Corrección (2026-09-17, misma tarde): el favicon no es el logo de la marca

La pasada de arriba **no quedó correcta**. El dueño la rechazó al verla en el
directorio: de las 28 imágenes, 12 eran favicons de 32 a 64 px que se
desarmaban al agrandarlos, la de Andes Industrial eran barras blancas
ilegibles, y la de **Pullman Cargo era la «S» de Svelte** —el favicon por
defecto del framework del sitio—, que pasó la hoja de contacto. Hubo que
rehacer 14 y buscar desde cero las demás.

**Causa:** la hoja mostraba *un* candidato por proveedor, sin nada al lado con
qué compararlo. «¿Es esta la marca de Pullman?» no se contesta mirando una
imagen sola; se contesta al ponerla junto al logo del encabezado del sitio y al
avatar de su página, donde la ajena salta a la vista. La hoja de revisión se
arma **por proveedor, con todos los candidatos en una fila**.

Dónde está el mejor candidato, en el orden en que rindió (91 proveedores, 53
con imagen al cerrar; los 38 restantes son personas o comercios sin ninguna
imagen propia publicada):

1. **El avatar de su página de Facebook.** Es el cuadrado que la marca misma
   eligió para verse chica, casi siempre a 720 px:
   `https://graph.facebook.com/<página>/picture?type=large&width=720&height=720`,
   sin token, para páginas públicas. La `<página>` se saca de los enlaces a
   `facebook.com/…` del propio sitio, no se adivina. Un nombre de página que no
   existe responde **HTTP 400**; una página sin foto responde **200 con la
   silueta gris genérica** en 720×720 —una imagen válida que hay que descartar
   comparándola con la silueta conocida—.
2. **Lo que el sitio declara:** el `<img>` del encabezado cuyo `src`, `alt` o
   `class` dice *logo*, el `og:image`, los íconos del `manifest` y el
   `apple-touch-icon`. El favicon va al final.
3. **Wikimedia Commons** para las marcas nacionales grandes cuyo sitio bloquea
   bots (Copec, Esval, SII tienen su SVG oficial): la API de búsqueda en el
   espacio `6` y `imageinfo` con `iiurlwidth`, siempre con `User-Agent`.
4. **Instagram**, para el comercio que sólo existe ahí: su API contesta 401 sin
   sesión; el navegador integrado sí muestra la foto de perfil, a 150 px, con
   una URL firmada del CDN que se descarga sin cookies. **Nunca se inicia
   sesión.**
5. **Una marca corta que sólo se publica como favicon de 32 px** (la A de
   Atletis, la B de Blue Express) se recorta del logotipo grande, por
   **componente conexo** y no por caja fija: en una tipografía itálica las
   letras se montan y una caja arrastra la vecina.

Y al reemplazar, la fila cambia sólo si su imagen sigue siendo la leída antes
de subir (`where image_url = '<leída>'`, o `is null`): si el dueño cambió una a
mano entretanto, el relleno no se la pisa.

Nota de herramienta: **Pillow está en `/usr/bin/python3`** (10.4), no en el
Python de Homebrew; y **`qlmanage -t -s 1600 hoja.html`** rinde a PNG una hoja
de revisión HTML con imágenes locales, que el navegador integrado sólo muestra
como instantánea estática, sin captura posible. **Precisión 2026-11-03:** ese
Pillow vive en el *site* del usuario, así que `python3 -I` no lo encuentra;
los scripts que lo usan corren con `-E` desde su propia carpeta.

### Logos de fabricante: el mismo orden, tres trampas más (2026-11-03)

Los logos de las marcas (`product_brands.logo_url`, 20261103120000; 58 de las
que traen los proveedores) siguen el orden de arriba, con tres diferencias que
costaron una vuelta cada una:

- **Buscar por nombre devuelve otra marca.** Commons contestó «Shimano» con
  los logos de Ultegra y Dura-Ace; «RockShox», «Zipp» y «Truvativ» con la «S»
  de SRAM, y «Galfer» con medallas de un atleta. Nunca se pone el logo de la
  casa madre en una submarca. Commons, además, corta con **429** a la tercera
  búsqueda seguida (y `upload.wikimedia.org` también).
- **Corrección 2026-11-04: que Commons falle no deja la marca en iniciales.**
  Con esa regla quedaron con monograma RockShox, Zipp, Truvativ, Hope, Knipex
  y Marzocchi, y el dueño lo vio: «¿por qué esas marcas tan conocidas quedaron
  con iniciales? Está lleno de logos por todos lados». Todas tenían su marca
  publicada; se buscó en un solo lugar. Hubo que hacer una ronda entera para
  pasar de 58 a 139 de las 269 marcas de proveedores. Antes de dejar
  iniciales, se revisan estas fuentes, en el orden en que rindieron:
  1. **El avatar de la página de Facebook** de la marca, sacado del sitio o
     adivinado sólo si el nombre es propio (no «Best» ni «Falcon»). Puede
     llegar en **AVIF**: Pillow 10.4 no lo abre y `sips -s format png` sí lo
     convierte. Se descartan el aviso, el producto y el logo de otra empresa
     con el mismo nombre (de 56 nombres adivinados, salieron 8).
  2. **La tira de marcas del distribuidor chileno**, que publica el logo de
     cada marca que trae: Droppbike en `wp-content/uploads/…/<Marca>_1.png`,
     Outside Sports en `/web/image/…` (300×300), MKR en `mkr.cl/img/Brands/`,
     RBX en `…-marca.png`, TeknoBike en Wix. Con buscar el nombre en el `alt`
     o el archivo de los `<img>` de su portada salieron 28 en una pasada, entre
     ellas Novatec, Alexrims, Weinmann, Neco y Vuelta USA.
  3. **El propio sitio**: el `og:image` (SRAM sirve
     `globalassets/publicsites/brand-logos/<marca>-social-tag.jpg`), el `<img>`
     del encabezado y el SVG del logo, con el navegador integrado cuando `curl`
     recibe 403 o 429. Un bucle de redirecciones (Chaoyang) se resuelve con
     `curl -c/-b`, que guarda la cookie.
  4. **La marca que es el mismo proveedor** (MKR, RBX, Andes Industrial,
     RaceLub) usa la imagen que ya tiene el proveedor.
- **Un certificado vencido o ajeno no se salta.** El clasificador bloquea
  `curl -k` y cualquier verificación TLS desactivada. Novatec, TSG y Vuelta USA
  salieron por su distribuidor o por Facebook.
- **Lo que queda con iniciales tiene motivo.** Son marcas sólo de marketplace
  (Risk, Deemount, HASSNS, Goldix, Deckas, 10Ten: el buscador no encuentra ni
  sitio ni página propia) o marcas genéricas de importador («COMPATIBLE /
  GENERICO» en Andes Industrial). Lo que se rescata de un AliExpress pasa por
  su control antibots, que no se salta.
- **Los sitios grandes cierran el paso a `curl`.** El sitio y los recursos de
  Shimano responden 403 aun con User-Agent de navegador; el navegador integrado
  sí los abre, y un `fetch` desde `javascript_tool` devuelve el archivo en
  base64 para escribirlo a disco. Sin iniciar sesión, como siempre.
- **Una marca sobre placa blanca con mucho margen se lee como un punto** a
  22–32 px (las fichas del Resumen del proveedor y su tabla de marcas). Antes de
  componer el cuadrado opaco de 256 px se recorta el margen y se dejan 16 % de
  aire. Y el avatar de Facebook también puede ser el **placeholder del tema**
  de la página (Kinlin), no sólo la silueta gris.
- **Corrección 2026-11-22: un avatar que es un monograma no es el logo.** El
  de SunRace era su foto de perfil de Facebook, un círculo rojo con «SR», y
  pasó por logo porque Facebook va primero en el orden. El dueño lo vio en el
  menú de marcas de vinabike.cl: «¿de dónde sacaste ese logo de mierda de
  SunRace? El que es de verdad es mucho mejor». La preferencia por la marca
  corta era para el directorio de proveedores a 34 px, no un permiso para
  cambiar el logotipo de una marca por sus iniciales. Si el avatar son
  iniciales y la marca publica su logotipo (el SVG del encabezado de su
  sitio), va el logotipo, en el cuadrado blanco: SunRace quedó con su palabra
  al 88 % del ancho, porque mide 9 a 1.
- **Reemplazar el logo de una marca compartida no pisa el archivo.**
  `storage cp` contesta 409 `KeyAlreadyExists` y el envoltorio niega
  `storage rm`. El nuevo se sube a `brands/<brand_id>-<fecha>.png` y la fila
  cambia con la guardia `where logo_url = '<leída>'` (2026-11-22). El
  almacenamiento sirve las marcas con `cache-control: private, no-cache`, así
  que el cambio se ve al tiro.

Nota de herramienta: `scripts/supabase_cli.sh storage cp` sube las marcas
compartidas a `ss:///vinabike-assets/brands/<brand_id>.png` (la app sube las
del tenant a `brands/<tenant>/<id>/`). Corre desde el repo, que es donde
resuelve el proyecto, así que una ruta relativa al scratchpad no existe: va
**absoluta**; y dentro de un `while read` se come el resto de la lista por
stdin si no lleva `< /dev/null`. Las 58 URLs se comprobaron con un `HEAD`
(200, `image/png`) antes de cerrar. El wrapper exige
`VINABIKE_SUPABASE_STORAGE_WRITE_CONFIRM=<ref del proyecto>` para copiar al
Storage enlazado: sin esa variable rechaza las 43 subidas de una tanda y la URL
contesta 400. Es la confirmación prevista para producción, no una forma de
saltarse el guardia.

### Las marcas de un proveedor son dato duro, con su evidencia (2026-11-03)

`supplier_brands(tenant_id, supplier_id, brand_id)` (20261103090000) dice qué
marcas trae cada proveedor; Shimano es una sola fila de `product_brands` aunque
la traigan Andes Industrial y Comercial Ciclo. Para escribirla desde fuera de
la app:

- **La app escribe por `save_supplier_brand_v1` / `remove_supplier_brand_v1`.**
  Un agente que revisa el catálogo de un proveedor inserta filas con
  `source = 'catalog'` y `evidence.catalog = {url, checked_on, claim}`, que el
  comando no lleva. El trigger `supplier_brands_guard` corre igual: la marca
  tiene que ser visible para el tenant, estar activa y no ser un genérico
  («sin marca», «china», «aliexpress»…). El `insert` va con
  `on conflict do nothing`: una fila con `removed_at` la quitó una persona y no
  se vuelve a poner.
- **«Compras» son documentos, no líneas** (20261103110000). La primera versión
  contaba líneas de factura: tres pastillas y un cable en una misma factura
  eran «4 compras».
- **La regla nocturna** (`vinabike_supplier_brands_from_records`, 07:17 UTC)
  agrega lo que dicen las facturas recibidas o pagadas y los productos que
  tienen al proveedor como principal; a mano,
  `refresh_supplier_brands_from_records_internal(<tenant>)`.
- **Primero se clasifica, después se asignan marcas.** De los 91 proveedores,
  26 traen marcas; el resto son servicios, recursos, tres empleados registrados
  como proveedor y 16 importaciones de Zoho sin ningún movimiento. La
  clasificación va por `save_supplier_relationship_profile`, que reemplaza los
  arreglos enteros (ver «Unificar proveedores duplicados», abajo).
- **Un sitio que pide verificación no se rodea** (Derman, AndesLife): ese
  proveedor queda con lo que dicen nuestras compras.

## Unificar proveedores duplicados sin perder nada (2026-09-18)

Tres pares de fichas duplicadas —«garozzo»/«Bicicletas Garozzo»,
«Transvayve»/«Transportes Vayve», «Pernos y Gomas»/«Comercial Gomas y
Pernos»— se unificaron con la instrucción del dueño «que no se pierda nada».
Lo que hace falta saber para repetirlo:

- **Primero se mide lo que cuelga de cada ficha, en todas partes.** Hay 49
  claves foráneas hacia `suppliers` (algunas `on delete restrict`, otras
  `cascade`: borrar arrastraría roles, contactos y credenciales) y además
  referencias **sin** clave foránea: `conversations.context_id`,
  `conversation_contexts.context_id`, `app_files.context_id`,
  `erp_notifications.entity_id` y la identidad en `external_parties` (mismo id
  que el proveedor) con sus `external_party_identifiers`. La consulta de conteo
  se arma de las dos listas y se corre **antes y después**: tiene que dar lo
  mismo fila por fila.
- **Se desactiva, no se borra.** La ficha retirada queda `is_active = false`
  con una nota que nombra a la que la absorbe; la sobreviviente guarda su
  nombre como alias y su ID de Zoho en la nota. El trigger
  `prepare_supplier_external_party` refleja `is_active` en `external_parties`
  solo, así que un `update` directo de `suppliers` deja las dos tablas
  coherentes. Si la retirada tuviera movimientos, se re-apuntan antes; estas no
  tenían ninguno, y los datos bancarios y la plantilla OCR estaban vacíos en
  las seis.
- **No usar `save_supplier_relationship_profile` para un cambio parcial.** Es
  un comando de ficha completa: los campos del perfil sólo cambian si vienen en
  el JSON, pero roles, capacidades y etiquetas **se reemplazan enteros** con los
  arreglos que se le pasen —un arreglo vacío los borra—.
- **Ensayo con `rollback` y aserciones al final.** El archivo termina con un
  `select 1 / (case when <estado final esperado> then 1 else 0 end)` por
  bloque: si una fila no quedó como se esperaba, la división por cero aborta la
  transacción entera. Cada `update` va guardado por el `updated_at` leído, para
  no pisar una edición hecha entretanto.
- **El buscador global también tiene que saberlo.** No leía `aliases` ni
  marcaba inactivos; tras unificar, «transvayve» sólo encontraba la ficha
  retirada. Ver la fila del buscador en `canonical-ui-surfaces.md`.

### Unir dos marcas repetidas (2026-11-04)

«Ahlonga» era Alhonga mal escrita, con 3 productos de Andes Industrial
publicados en la tienda. No hay un comando para unir marcas. El dueño lo pidió
(«junta Ahlonga con Alhonga») y se hizo con una sola escritura guiada. Lo que
hay que saber para repetirlo:

- **El producto guarda la marca dos veces: `brand_id` y `brand` (texto).** La
  edición en lote de la app escribe las dos. Ningún disparador rellena el texto
  desde el vínculo. La tienda prefiere el nombre de la marca vinculada y sólo
  cae al texto si no la encuentra (`PublicInventoryService`), pero el índice de
  búsqueda arma `brand_n` con el texto. Si sólo se cambia el vínculo, el
  buscador sigue encontrando la marca vieja.
- **Qué apunta a `product_brands`:** `products.brand_id` (al borrar, queda en
  null), `supplier_brands`, `customer_quote_sold_out_brands` y `part_grades`, su
  nota de calidad (se borran en cascada: la nota del equipo se pasa antes a la
  marca que queda) y `supply_need_commercial_revisions.preferred_brand_id`, que impide
  el borrado. Fuera de esas claves foráneas, también nombran marcas
  `bikes.brand_id`, `bike_models.brand_id` y el texto de `bike_catalog`,
  `product_gama_overrides` y `product_spec_references`. Todo eso se cuenta en
  **todos** los tenants antes de borrar una marca compartida
  (`tenant_id is null`).
- **Si el proveedor ya trae la marca buena**, la fila de la repetida en
  `supplier_brands` se va en cascada con la marca. La regla nocturna lee el
  `brand_id` actual de los productos, así que no la vuelve a crear.
- **El índice de búsqueda se rehace solo.** `catalog_search_documents` toma el
  producto cambiado en el siguiente minuto (pg_cron), siempre que el `update`
  mueva `updated_at`. La tienda lo ve al recargar; el HTML para Google cambia
  con el build diario.

## Un asiento se prueba en los dos sentidos (2026-09-19)

`post_journal` de la conciliación bancaria escribía sus dos líneas eligiendo
el monto por dirección dos veces, y para la plata que **sale** dejaba la
cuenta al Haber y el banco al Debe. Nació el 2026-08-14 con un pgTAP que sólo
clasificaba un **abono**; el primer «Aplicar» real (13 cargos, $31.443) dejó el
banco $62.886 por encima de la cartola hasta que la migración
`20260919100000` corrigió el kernel y los asientos. Toda función que escribe
un asiento contra el banco se prueba con un movimiento de entrada **y** uno de
salida, afirmando la cuenta y el lado (`account_code, debit, credit`), no sólo
que cuadre: un asiento al revés también cuadra. Y después de la primera
escritura real se lee de vuelta el lado de la línea del banco contra el
sentido del movimiento.

## Dos trampas de PL/pgSQL y pgTAP que costaron una corrida (2026-09-19)

- **Un `record` sin asignar revienta aunque su rama no corra.**
  `case when v_journal_id is null then '{}' else jsonb_build_object('id',
  v_account.id) end` falla con `record "v_account" is not assigned yet` cuando
  el bloque que llena `v_account` no se ejecutó: PL/pgSQL resuelve los campos
  del record al preparar la expresión. El jsonb se arma dentro del `if` que
  asignó el record. Lo detectó `bank_reconciliation_pays_payroll.sql`, no la
  prueba nueva: por eso se corren todas las pruebas de la función que se tocó.
- **Una escritura y una lectura `stable` en la misma sentencia no se ven.**
  `select ok((guardar_borrador(...))->>'revision' = '3' and (select ... from
  listar(...)))` lee la lista con la foto de antes de guardar. Se escribe en
  una sentencia y se afirma en la siguiente.
- **Una guardia nueva en un kernel se prueba con todos sus llamadores.** El
  tope de $1.000 para vínculos `manual` (`20260919110000`) pasó las nueve
  pruebas `bank_*` y rompió las liquidaciones de tarjeta: el adaptador de
  terminales llama al mismo kernel y envía sus estimaciones como `manual`.
  Su prueba (`payment_terminal_settlement_accounting.sql`) no tiene el
  prefijo. Lo encontró la revisión de Codex; estuvo una hora en producción.
  Antes de desplegar se corren **todas** las pruebas que nombran la función:
  `grep -l <función> supabase/tests/*.sql`.

## Una alternativa que puede dar nulo abre un `if not (…)` (2026-09-28)

`if not (regla_vieja or f(x) @> y) then raise` deja pasar **todo** lo que
debía rechazar cuando `f` devuelve nulo: `false or null` es `null`,
`not null` es `null` y un `if null` no entra. Pasó al agregarle al parche de
la ficha (`20260928100000`) la prueba de un repuesto como segunda
alternativa: con las líneas del Enrayado, `job_line_part_change_internal`
es nulo y el parche aceptó «32H» de una línea que armó 28H. Lo atraparon las
pruebas viejas (`bike_technical_fact_patch.sql` 48–52), no la nueva. Toda
alternativa que pueda dar nulo dentro de una guardia negada va con
`coalesce(…, false)`, y al tocar una guardia se corren las pruebas de sus
casos anteriores, no sólo las del caso que se agrega.

## Un parche por bloque DO con marcador no se reaplica en local (2026-09-28)

Las migraciones que cambian `patch_bike_technical_facts_v1` lo hacen con un
bloque DO que lee `pg_get_functiondef`, reemplaza anclas y sale sin tocar
nada si ya encuentra su marcador: así se puede volver a correr en producción.
En local, la misma protección esconde la iteración. Al cambiar la firma de
`bike_fact_part_conflict_internal` (`20260928110000`) y reaplicar la
migración, la función del parche siguió llamando a la firma vieja: el
marcador ya estaba, el bloque no hizo nada, y la suite del rotor falló con
`function … does not exist` como `rejected`. Costó una corrida en entender
que no era la regla. Si cambias el **texto que inserta** un bloque así en
una migración ya aplicada en local, arregla la función local con un script
aparte en el scratchpad (el mismo `replace` sobre `pg_get_functiondef`) y no
agregues a la migración `drop` ni reparaciones de una firma que producción
nunca tuvo. Las anclas que busca no cambian, así que la corrida real sobre la
versión anterior sigue valiendo.

## Una variable de sesión no es una señal de confianza (2026-09-29)

Para que el comando de guardado corriera la puerta del trabajo terminado una
sola vez al final, el borrador de `20260928140000` hacía que el disparador de
las líneas esperara mientras `current_setting('vinabike.job_line_gate_job')`
dijera ese trabajo. La revisión de Codex lo encontró: cualquier escritor con
`UPDATE` y SQL transaccional hace `set local` de esa variable, cambia una línea
incompatible y confirma sin puerta. `set_config` no tiene dueño ni permiso.
Cuando un disparador tiene que creerle a un comando, la señal va en una tabla
privada (RLS sin políticas y `revoke all` a `anon`, `authenticated` y
`service_role`) con la fila por `txid_current()` que abre y borra el mismo
comando `security definer`; el disparador sólo le cree a esa fila. Y una
columna `not null` sobre lo que se anota en ella hace ruido donde la variable
callaba: `set_config(nombre, null)` vaciaba la lista sin error (un mutante lo
demostró con la tabla). Pruébalo fijando la variable vieja a mano y
esperando el rechazo de siempre.

## Un adaptador que normaliza el payload rompe la idempotencia del kernel (2026-09-19)

`apply_bank_reconciliation_actions_v2` traduce lo que le llega antes de
llamar al kernel, y el kernel guarda el hash de **lo que recibió**. Cuando el
adaptador empezó a marcar sus liquidaciones (`20260919160000`), el payload
normalizado cambió: repetir una operación aplicada antes de ese despliegue
—exactamente para lo que existen las claves de operación, cuando el cliente
perdió la respuesta— devolvía `bank_reconciliation_idempotency_conflict`, sin
nada que el operador pudiera hacer.

Regla: **la idempotencia se juzga sobre lo que mandó el llamador**, no sobre
lo que la capa de traducción produjo. El adaptador guarda su propio
`source_payload_hash`, toma el mismo bloqueo que el kernel, y si la operación
ya existe con esa acción y ese hash devuelve el recibo guardado sin llamar al
kernel (`20260919170000`). Un payload distinto bajo la misma clave se sigue
rechazando. Cualquier cambio en la normalización de un adaptador con
idempotencia se prueba **entre versiones**: aplicar, reescribir el
`payload_hash` guardado como lo dejaba la versión anterior, y reintentar.

## Una carrera de dos conexiones se prueba con dos conexiones (2026-09-19)

pgTAP corre en una sola sesión, así que una guardia de concurrencia no se
puede afirmar ahí: el `verify` sólo comprueba que el texto del bloqueo esté.
`scripts/db/payroll_lock_probe.sh` es el patrón —como
`atomicity_rollback_probe.sh`—: dos invocaciones de `scripts/db/query.sh
local --file`, una que toma el bloqueo canónico y duerme dentro de su
transacción, otra que arranca un segundo después, y afirmaciones sobre el
**error exacto** y sobre el read-back. Sus SQL viven en
`supabase/manual_checks/probes/` y la sonda limpia su propia fixture al
terminar.

Lo que probó: con el bloqueo de Nómina tomado antes de leer el saldo, la
conciliación espera, ve la semana que cambió y rechaza con
`bank_reconciliation_payroll_line_changed`. Sin él pasa su propia validación
y sólo la versión optimista del comando canónico la detiene
(`payroll_payment_version_conflict`), ya dentro de Nómina. **No hay pago
doble en ninguno de los dos casos**; lo que se pierde sin el bloqueo es la
protección propia de la revisión, y por eso la sonda afirma el error exacto y
no «que falle».

**Esperar no es volver a leer (2026-09-27).** `patch_bike_technical_facts_v1`
leía el estado FINALIZADO del trabajo sin bloqueo y después escribía lo
instalado. En la sonda (`scripts/db/bike_fact_completion_lock_probe.sh`) la
escritura **sí esperó** a la cancelación: el `insert` de su recibo y de su
evento chequea la llave foránea a `mechanic_jobs`, y ese chequeo toma
`for key share`, que choca con el `for update` de la transición. Cuando la
cancelación confirmó, el chequeo pasó (la fila seguía ahí) y la función siguió
con la decisión que ya había tomado: trabajo CANCELADO, ficha en 28H y un
recibo. Una espera que aparece en los tiempos no prueba nada; lo que protege
es leer la condición bajo el bloqueo (`select … where status in (…) for
share`), que en READ COMMITTED se reevalúa sobre la versión confirmada. Desde
20260928010000 la escritura ve el trabajo cancelado y se rechaza.

Dos detalles de la sonda que costaron una corrida: `query.sh` tarda varios
segundos en arrancar, así que con `pg_sleep(4)` la segunda conexión llegó
después del commit y «pasó» sin competir (la sesión que retiene duerme 15 s);
y el hook de Bash rechaza un comando cuyo texto trae SQL («Raw SQL and
Supabase database commands bypass…»), también en un heredoc que sólo escribe
un archivo. El SQL de una sonda se escribe como archivo en
`supabase/manual_checks/probes/` y el script sólo nombra rutas. Basta la
palabra del cliente de Postgres en cualquier parte del texto, incluso como
patrón de un `grep` sobre un log (C2, 2026-09-30): se busca por otra palabra.

**Una sonda que pasa por un comando hereda su `lock_timeout` (2026-09-28).**
`transition_mechanic_job_status`, `sync_job_installed_bike_facts_v1` y
`save_mechanic_job_lines_v1` llevan `SET lock_timeout TO '750ms'`
(20260928060000/080000): la segunda conexión **no espera** los 15 s de la
primera, corta con 55P03 y el aplicador lo devuelve como `rejected`, sin
escribir. La sonda de dos trabajos que terminan con la misma bici
(`scripts/db/part_change_rear_cogs_race_probe.sh`) afirma ese rechazo, que la
primera seguía reteniendo cuando la segunda terminó, y el **reintento**
después del commit, en vez de medir cuánto esperó (la primera versión exigía
«esperó más de 5 s» y falló por eso). El aviso de reintento tampoco entra
mientras la bici está tomada: escribir en la historia de la bici chequea su
llave foránea, y ese aviso es de mejor esfuerzo por diseño.

**La limpieza de una sonda no se deshace entera (2026-09-28).** Si la sonda
reemplaza una función (el lector del motor de fichas, que la base local no
trae), devolverla va en su propia transacción, **antes** de borrar la
fixture: la primera limpieza de esa sonda falló en una llave foránea
(`mechanic_job_status_transition_events`) y su rollback se llevó también la
restauración, dejando el lector falso en la base local hasta la siguiente
corrida. Una fixture que pasó por comandos deja filas en tablas que el seed
no conoce (eventos de transición, compromisos de inventario, lista de
compras, más lo que siembra un taller nuevo); la limpieza borra por
`tenant_id` en todas las tablas de `public` que lo tienen, con
`session_replication_role = replica` sólo en esa transacción, y termina
leyendo que no quedó nada y que la función real volvió.

## Una reversa se fecha el día del movimiento que anula (2026-09-19)

`reverse_payroll_settlement_v1` escribía el contra-pago con
`statement_timestamp()`, y el asiento hereda esa fecha. Anular un pago del
27 de agosto dejaba agosto con $30.000 de sueldo que nunca se pagaron y
septiembre con un «Gasto · Salario · -$30.000»: los dos meses mal por el
mismo monto, y en el panorama del dueño un sueldo negativo. Lo vio él, no
una prueba.

La regla: **un contra-movimiento no es plata moviéndose el día en que se
descubre el error, sino la retirada de un movimiento**, así que lleva la
fecha del original (`payment_date` del pago, `applied_at` de la asignación).
`created_at` y la razón quedan como pista de auditoría de cuándo y por qué
se corrigió. `20260919180000` lo corrige en la función y repara en su lugar
lo ya escrito.

Dos cosas que cuestan una corrida si no se saben:

- **Las filas de plata de Nómina están protegidas contra edición**
  (`payroll_money_receipt_movement_is_immutable`, por
  `payroll_money_operation_movements`). Una reparación versionada apaga la
  guardia acotada —`trg_aaa_payroll_expense_payment_balance`,
  `trg_guard_payroll_workspace_expense_payment`,
  `trg_aaa_payroll_advance_allocation_evidence`—, corrige, la vuelve a
  encender y revalida antes de terminar.
- **Cambiarle la fecha a un asiento le cambia el número.** `AC-02788` pasó a
  ser `AC-02875` al moverlo a agosto; el vínculo con su original
  (`reversal_of_id`, `source_document_id`) es lo que se sigue, nunca el
  número.

## Un gasto sin contraparte se lee como dato faltante (2026-09-19)

109 de los 195 gastos del taller son sueldos, y un sueldo no tiene proveedor:
quien recibe la plata es el trabajador. El ERP lo sabía —lo escribía en las
notas y en la línea del gasto— pero dejaba vacío `supplier_name`, que es el
único campo que leen la lista de gastos, la ficha, el panorama y la
notificación. El dueño abrió el Resumen diario y vio «GTO-00196 · Proveedor
no informado · $10.000» una y otra vez.

`supplier_name` es en este ERP **el nombre libre de la contraparte** cuando no
hay ficha de proveedor —así lo escribe la conciliación bancaria para Google,
Meta o el arriendo—, así que ahí va el trabajador
(`ensure_payroll_line_expense`) o el beneficiario del concepto adicional
(`apply_payroll_payment_workspace_v1`, cuyo beneficiario vive en
`payroll_payment_workspace_legs.beneficiary_employee_id`, no en la
disposición: un concepto «adicional» no cuelga de una línea de la semana).
`supplier_id` sigue nulo, así que las guardias de procedencia que miran
`supplier_id` no cambian: [[guard-procedencia-gasto-sin-proveedor]] sigue
valiendo, un gasto sin proveedor es legítimo.

Lo que queda sin contraparte después del relleno son gastos que el dueño
escribió a mano sin decir a quién: no se inventa. **Decisión del dueño
(2026-09-19): los seis que quedan se dejan así** —cuatro «Gastos Varios», uno
de «Costo de Ventas» y un sueldo de diciembre de 2025 cargado a la cuenta
madre `6101`, que es de todos—. No son deuda técnica ni un relleno pendiente:
son gastos cuya contraparte no consta, y el ERP lo dice en vez de inventarla.
Ninguna guardia los marca: el verificador de `20260919230000` sólo exige
nombre cuando la línea carga la cuenta de salario de un trabajador.

## Una suite que no corre completa esconde tres cosas distintas (2026-09-19)

`payroll_statement_reconciliation.sql` llevaba semanas cortándose. Al
repararla aparecieron tres causas que no se parecen:

- **Una trampa de la semilla.** Borrar los métodos de pago del bootstrap
  falla por `payment_terminal_terms_method_fk`; hay que sacar antes términos
  y perfiles de terminal bajo `session_replication_role = replica`. Estaba en
  tres suites más (`payroll_dated_partial_payments_and_advances`,
  `payroll_included_concept_reclassification`, `payroll_payment_workspace`).
- **Una regla derogada.** Varias aserciones fechaban el pago **dentro** de la
  semana; desde `20260812021000` un movimiento anterior al cierre operativo es
  un anticipo, con cartola o sin ella. Eso no se arregla moviendo la fecha y
  ya: la aserción que decía «acepta fechas dentro de la semana» pasó a decir
  «va del cierre operativo al cierre + 5», que es la regla viva.
- **Una regresión real.** La prueba 67 de
  `hr_payroll_authorization_hardening.sql` fallaba porque
  `20260827210000`, al reescribir la identidad, perdió la mitad de la
  comprobación de bloqueo: cualquier `banned_until`, aunque hubiera vencido,
  cerraba el Portal del Trabajador para siempre (`20260919210000`).

**Antes de tocar una fixture, preguntar cuál de las tres es.** Y una prueba
que lleva tiempo roja no es ruido: ésta escondía un bloqueo permanente.

**Cerrado el mismo día, y con una lección de método.** Dije que «otras seis
funciones» trataban cualquier `banned_until` como bloqueo vigente, contando
las que devolvía `grep banned_until is null`. Cuatro ya tenían la condición
completa: `banned_until is null` **es la primera mitad** de «is null or <=
statement_timestamp()», así que buscar esa frase las señala en falso. Lo
encontró Codex revisando, después de que mi reemplazo automático corrompiera
`get_erp_employee_directory` —alias distinto, `directory_auth_user`— y el
`create or replace` no fallara: SQL válido, función rota.

Dos reglas de esto: **una condición se cuenta leyendo su contexto, no
greppeando media frase**, y **una función regenerada desde
`pg_get_functiondef` se prueba ejecutándola**, no sólo aplicándola. Las dos
puertas que sí estaban estrictas —`guard_worker_portal_identity` y
`switch_erp_user_to_worker`— quedaron corregidas en `20260919220000`, con
`supabase/tests/expired_ban_is_not_a_ban.sql` (7 aserciones) encima. Ese
trigger, además, sólo vigila `tenant_id, employee_id, auth_user_id,
is_active`: una prueba que cambia otra columna no lo despierta y pasa sin
probar nada.

Lo que esto **no** resuelve, y conviene decirlo: un bloqueo temporal no es una
suspensión. Si a alguien se le quita el acceso de verdad, va en los estados
(`user_profiles.is_active`, `employees.status`, la cuenta de portal), no en
una fecha que vence sola.

## Un cliente publicado que llama una RPC sin desplegar deja la tienda sin vender (2026-09-23)

La tienda publicada llamaba `get_public_checkout_capabilities` para decidir qué
medios de pago mostrar. Esa función venía en
`20260728220000_harden_public_checkout_capabilities`, cuya primera línea decía
`-- NOT DEPLOYED.` y que nunca se desplegó. PostgREST respondía 404 y el
checkout decía «No pudimos verificar los medios de pago disponibles»: **nadie
pudo pagar en la web** y el último pedido web fue del 19 de julio. Nadie lo
vio en dos meses, porque el error sólo aparecía en el paso de pago y la
tienda no mide eventos.

- Un archivo `NOT DEPLOYED` que el cliente ya llama no es un borrador: es una
  caída de producción. Antes de publicar un cliente, cada RPC que agrega se
  pasa por `migration_status.sh` (o `to_regprocedure` en producción) y tiene
  que estar `APPLIED`.
- Tampoco se despliega el archivo viejo tal cual: se compara cada función que
  reescribe contra `pg_get_functiondef` de producción y contra las
  migraciones posteriores. Ésta sólo agregaba, pero la revisión de Codex
  encontró que la foto de la tienda caía al correo del dueño; se desplegó como
  `20260923200000` y el archivo de julio quedó `SUPERSEDED`.
- `migration_status.sh` sobre las 721 migraciones desplegables da 118
  `NOT_APPLIED`. Muchas son antiguas y se aplicaron por otra vía sin stamp, así
  que **ese número no es una lista de objetos faltantes**: para cada una hay
  que preguntar por el objeto en producción. Las tres del 28 de julio que tocan
  la web sí faltaban (checkout, menú del sitio y publicación).

## `get_public_products` con una lista vacía devuelve todo el catálogo (2026-11-20)

`p_product_ids := '{}'` no significa «ninguno»: la lectura canónica lo toma como
«sin filtro de ids» y devuelve los 491 productos publicables (medido el
2026-11-20, con `p_only_in_stock := false`). Una función nueva que le pasa
`coalesce(array_agg(...), '{}')` de una lista que puede quedar vacía lee el
catálogo entero en cada llamada: en la ficha, cada producto suelto habría
leído toda la tienda para buscar su modelo.

- Una lectura que recibe ids **vuelve antes** si la lista está vacía (en
  PL/pgSQL, `if cardinality(...) = 0 then return; end if;`), y la llama por
  `case when … then (lista) else '{}' end` sólo cuando hace falta. Así quedaron
  `product_model_summaries_internal_v1`, `get_public_product_models_v1` y
  `get_public_product_model_v1` (20261120230000).
- Una función `invoker` (la ficha, `get_public_product_page_v2`) no puede leer
  una tabla privada nueva: `anon` tiene `select` por columna sobre `products`,
  no sobre lo que se crea con `revoke all`. Lo que necesita de ella va por una
  función `security definer` concedida a `anon` que sólo devuelve lo que la
  tienda ya muestra.

## Permisos por columna cuando el RLS abre la fila a anónimo (2026-09-23)

El RLS decide **qué filas** se ven, nunca **qué columnas**. `products` tenía
`public_products_select` para `anon` y el grant de tabla por defecto, así que
cualquiera leía `cost` y `supplier_name` de 1.599 productos con la clave
pública. Lo que funcionó (`20260923180000`):

- `revoke all on table ... from anon` también retira los grants por columna
  (INSERT/UPDATE en 97 columnas); se comprobó en local con `has_column_privilege`.
- `grant select (lista) ... to anon` con **la unión de las listas que pide la
  tienda más las columnas por las que filtra u ordena**. La lista sale del
  código y se contrasta con los registros de la API (`edge_logs`, parámetro
  `select` por rol): un filtro sobre una columna sin grant falla igual que un
  `select`.
- Las RPC SECURITY DEFINER, la clave de servicio y los embebidos que no pasan
  por `anon` no cambian. Las funciones SECURITY INVOKER que anónimo puede
  ejecutar sí: `search_products` devolvía `p.*` y era otra puerta al costo
  (`20260923201000`).
- **`authenticated` no se arregla así**, porque el staff usa el mismo rol y
  necesita el costo. La rama «publicado» de `products_select` dejaba a
  cualquier cuenta de cliente (registro abierto con correo o Google) leerlo
  todo. Se cerró quitando esa rama (`20260923190000`) y haciendo que la
  tienda lea el catálogo con un cliente anónimo aunque haya sesión
  (`PublicCatalogClient`).
- Read-back real: como anónimo por REST (`select=cost` → 42501) y, en
  producción y sólo lectura, con `set local role authenticated` y los claims
  de una cuenta de cliente existente (0 filas) y de un usuario del staff (sus
  productos, con costo).

## La base local se reconstruye a mitad de ronda (2026-09-23)

`ensure_local.sh` rearma el esquema local desde `core_schema.sql` cuando
cambia el hash de sus entradas, y la base local es compartida entre sesiones y
worktrees. A mitad de una tanda de pruebas se reconstruyó y borró las
migraciones candidatas que había aplicado: una prueba que había pasado volvió
a fallar, y otra dio un «antes» sobre una versión que no era la de producción.

Antes de confiar en un resultado local de «antes y después», se compara
`md5(prosrc)` de cada función involucrada contra producción. Si difieren, se
carga en local el cuerpo exacto de producción (`pg_get_functiondef`), se corre
la prueba —tiene que fallar— y recién entonces se aplica la migración.

## Lo que no se lee sin sesión se prueba por REST, relación por relación (2026-09-24)

Contar filas como `anon` en las 177 relaciones con grant de SELECT
(`set local role anon` + `query_to_xml(format('select count(*) ... %I'))`,
porque un read-back alojado no admite `do $$`) encontró las dos puertas que el
RLS no cubre, y ambas se confirmaron con la clave pública por REST antes de
cerrarlas (`20260924020000`):

- **Una vista materializada no tiene RLS.** `product_gama_bands_mv` llevaba el
  costo neto promedio de compra por marca y categoría, con grant a `anon` y a
  `authenticated`: 107 filas para cualquiera, y los costos de todos los
  tenants para cualquier sesión. Una vista `security_invoker` encima no
  protege nada si lee la materializada. Sus consumidores eran SECURITY
  DEFINER, así que el grant sobraba. El linter de Supabase la marca como
  `materialized_view_in_api`.
- **pgTAP instalado en `public` queda en la API.** 1.074 funciones y dos
  vistas: `GET /rest/v1/tap_funky` lista cada función del esquema con su
  `is_definer`, y `POST /rest/v1/rpc/lives_ok` (cuerpo `text/plain`) ejecuta
  el SQL que recibe. Sus objetos son de `supabase_admin`: un `revoke` de
  `postgres` termina sin error y sin quitar nada. Lo que funcionó fue
  `drop extension pgtap; create extension pgtap with schema extensions` (es
  una extensión privilegiada de supautils; `postgres` puede hacerlo), y las
  pruebas lo siguen resolviendo sin prefijo porque `extensions` está en el
  search_path de `postgres` en producción y en local. `anon` y
  `authenticated` necesitan USAGE en ese esquema para las pruebas que cambian
  de rol: la base de `production_validation.sh` lo creaba sin grants y
  `products_anon_public_columns` falló con `function lives_ok(unknown,
  unknown) does not exist` hasta que se replicó el grant de Supabase. Esa
  base instala pgTAP en `extensions`, igual que producción: instalado en
  `public` escondería una prueba que dependa de ese esquema.
- **Una función SECURITY DEFINER que anónimo puede ejecutar no es un
  hallazgo por sí sola.** De las 29 que marca el linter, las de la tienda son
  la fachada pública, las que devuelven `trigger` no las expone PostgREST y
  las del asistente exigen `assistant_require_capability_internal_v1` adentro.
  Se lee el cuerpo antes de revocar.

## Una fixture fecha con el mismo reloj que la función que prueba (2026-09-24)

`purchase_candidate_metrics_v1` mide la antigüedad de la última compra con
`tenant_business_date(tenant)` (hora de Chile), y el fixture de
`supply_need_external_candidates.sql` fechaba las compras con
`current_date - 30` (UTC). Entre las 21:00 y las 24:00 de Chile las dos
fechas difieren en un día, la antigüedad sale 29 y los puntajes exactos
fallan. Fallaba tres horas al día y pasaba el resto: la misma prueba falló a
las 01:47 UTC y pasó a las 04:30 sin tocar nada. Una fixture de fechas usa la
función que usa el código (`tenant_business_date(...) - n`), no
`current_date` ni `now()`. Ante una prueba que pasa y falla sin cambios, la
primera pregunta es a qué hora corrió.

La fecha fija también vence (2026-12-18). `mail_server_store.sql` sembraba los
correos con las fechas de octubre en que se escribió; `20261209234100` pasó a
contar los espacios de los últimos 60 días, y el 18-dic el correo del 19-oct
salió de la ventana: la prueba quedó roja sin que nadie tocara nada (R-126). Un
fixture se fecha relativo al reloj (`now() - interval '20 days'`), con las mismas
distancias entre sus filas, aunque la regla de hoy no mire ventanas.

En el mismo repaso, dos pruebas que parecían regresiones eran reglas vigentes
de producción: el peso de la gama se había movido al núcleo de puntaje, y un
valor de ficha sólo es evidencia si el campo está activo en la plantilla del
producto (`spec_product_field_is_active_internal_v1`). Antes de «arreglar»
producción para que pase una prueba, se busca dónde vive hoy la regla.

**Una fecha fija en una compra caduca (2026-10-30).** Desde `20261030010000`,
`purchase_invoices.date` y `supplier_invoice_date` sólo aceptan días desde el
1 de enero del año pasado hasta mañana, al insertar o al cambiar de día. Dos
fixtures llevan compras con fecha fija: `supplier_variant_resolution_graph.sql`
(2026-01-15) y `bank_reconciliation_candidates_v2.sql` (2026-06-30). Pasan
hasta el 2027-12-31 y desde el 2028-01-01 fallan con `22023`. Una compra nueva
en una fixture se fecha con `tenant_business_date(...) - n`.

**Horas fijas contra `clock_timestamp()` (2026-11-07).** `workshop_customer_notices.sql`
siembra los avisos el 5 de noviembre a horas fijas (vencen ese día) y después
llama a `complete_workshop_customer_notice_v1`. Esa función programa el
reintento con el reloj real (`clock_timestamp()` + espera). Dos días después,
el reintento caía pasado el vencimiento y la fila violaba
`workshop_customer_notices_window`: 34 pruebas bien y 66 errores, con o sin
el cambio que se probaba. No era sólo la prueba: un correo que fallaba cerca
de su plazo hacía caer la llamada del worker en producción. Se corrigió en
`20261107120000`, donde un reintento sin tiempo queda `failed`. Una prueba con
horas fijas que llama a una función con reloj real pone ese plazo contra
`clock_timestamp()`, y el caso «sin tiempo» se prueba aparte.

**Dos hechos en una transacción llevan la misma hora (2026-12-29).** `now()` no
avanza dentro de una transacción, y un pgTAP es una sola: una compra que entra al
stock y después se deshace queda con dos movimientos de la misma `date` y el mismo
`created_at`, y `product_cost_replay_v1`, que ordena por ellos, desempata por `id`,
al azar. En producción son dos momentos. `the_goods_go_out_before_the_purchase.sql`
pasó sola y falló en la tanda, con un costo que parecía un error de la función.
Donde el orden importa, la prueba separa los hechos (`created_at - interval
'1 hour'`), y una que compara un costo o un orden se corre varias veces antes de
darla por buena.

## Una columna que no existe no falla: se muestra vacía (2026-09-25)

Las páginas que leen una fila de Supabase como `Map<String, dynamic>` no
avisan cuando piden una columna que no existe: `row['description']` devuelve
`null`, la página no pinta nada y ninguna prueba falla. En el portal de
clientes pasó dos veces desde que se escribió: «Taller» leía
`mechanic_jobs.description` (no existe; lo que el cliente pidió está en
`client_request`, lleno en 409 de 505 trabajos) y «Soporte» leía
`conversations.last_message` (no existe; el último mensaje viene en las filas
`messages` que trae la misma consulta). El cliente nunca vio qué había pedido
ni el último mensaje. Antes de atar un campo nuevo a una pantalla se leen las
columnas reales (`information_schema.columns` por `scripts/db/query.sh`) y
cuántas filas lo traen lleno; lo segundo decide si vale la pena mostrarlo.

## Contar productos de una categoría como los ve el cliente (2026-09-25)

`get_public_products_faceted_v2(tenant, array[<categoría>], …)` filtra por
`category_id` exacto: con una categoría padre («Ruedas», «Transmisión»)
devuelve cero filas, porque los productos cuelgan de las hojas. La página de
catálogo expande el subárbol en el cliente (`_getCategoryAndDescendantIds`),
así que para contar lo que un cliente ve en una categoría se pasa el arreglo
del subárbol completo (CTE recursiva sobre `product_categories.parent_id`).
Y se cuenta con esa función, no con `is_active and show_on_website and
is_published`: esa condición daba 128 cámaras y la tienda muestra 22. Así se
eligió la grilla de la portada del 2026-09-25 (Ruedas 152, Transmisión 63,
Accesorios 61, Frenos 61, Cambios 58, Dirección 33 visibles). Una categoría
sólo es destino público con `show_on_website`; el 2026-09-25 había 7 de 137.

## Un vocabulario del registro dentro de una RPC se prueba en local y se iguala en producción (2026-09-27)

La base local no trae el registro de especificaciones que usan las fichas:
el 2026-09-27 no tenía `spec_definition_values` ni las definiciones
`axle_type` y `fluid_type`, así que una RPC que validara contra el registro
en tiempo de ejecución no se podía probar con pgTAP. En
`20260928030000_bike_technical_fact_fluid_and_axle.sql` los códigos van
escritos en la función, como los demás vocabularios del comando, y el
read-back comprueba en producción las dos direcciones: cada código activo y
global del registro, sin «Desconocido / sin confirmar», está en el cuerpo, y
el registro tiene exactamente tantos como el cuerpo nombra. Si alguien agrega
un eje al registro, el siguiente read-back falla y el comando lo rechaza con
«unknown value» hasta su migración: el desfase se ve, no se come.
«Desconocido / sin confirmar» del registro es un código `catalog_…`, no el
texto `unknown`: la guardia que rechaza confirmar lo desconocido tiene que
nombrar ese código aparte.

## Un conflicto con `40001` no llega al cliente: PostgREST lo reintenta sin fin (2026-09-28)

PostgREST 14 —el de producción, 14.5— trata un `40001`
(`serialization_failure`) lanzado por una función como transitorio y
reejecuta la transacción él mismo, sin tope. El cliente recibe un **504** del
gateway, no el conflicto, y la base sigue ejecutándola. La historia completa y
la corrección del diagnóstico del 15-09 están en
`docs/development/SUPABASE_WORKFLOW.md` («Corrección 2026-09-28»).

- **Regla:** un conflicto de negocio (versión vieja, recibo superado, fila
  que ya no existe) se lanza con `PT409` (HTTP 409, `code` = `PT409`) o clase
  23, con `detail`. `40001` sólo si repetir la misma transacción puede
  resultar distinto.
- **Si un bucle está vivo:** en `pg_stat_activity` se ven conexiones de
  `PostgREST 14.x` alternando `active` e `idle in transaction (aborted)` sobre
  la misma sentencia, con `query_start` renovado cada pocos milisegundos
  (`pg_stat_statements` no lo muestra: sólo cuenta lo que termina bien).
  Primero se corta la fuente (la app o la bandeja que reenvía); después
  `pg_terminate_backend(pid)` de esas conexiones, con
  `VINABIKE_DB_WRITE_CONFIRM=production` y el `pid` y la sentencia en el
  mismo `where`. `pg_cancel_backend` no basta: PostgREST empieza otra vuelta.
- **Cuáles quedan: cuatro, a propósito** (`20261231760000`, 2026-12-31, que
  cambió las otras 77). En `sync_job_to_invoice`,
  `create_billable_invoice_from_mechanic_job`, `classify_mechanic_job_as_sale`
  y `decide_mechanic_job_warranty_claim` la factura del trabajo cambió entre
  leerla y tomarla: repetida, la transacción lee la de ahora y pasa. Una nueva
  la frenan `supabase/tests/a_conflict_answers_at_once.sql` y
  `test/unit/a_conflict_answers_at_once_test.dart`. En la app, un choque se
  reconoce con `changedMeanwhile(code)` (`error_words.dart`), no comparando el
  código a mano: la nómina lo compara en minúsculas.
- **Costo:** una prueba del ítem 3 con la bici fixture abrió tres bucles en
  producción durante ~20 minutos hasta que se terminaron a mano; ninguno
  escribió (el conflicto aborta cada vuelta).

## Lo que borra y reinserta se mide contra todas las llaves, no contra su lista (2026-09-29)

`restore_backup` borra y reinserta, por taller, las 38 tablas que guarda el
respaldo; el esquema creció alrededor. Leído del catálogo en producción: 173
llaves foráneas desde tablas que el respaldo no guarda bloquean ese borrado,
70 borrarían en cascada (fichas técnicas, historia de las bicis, tareas,
líneas de facturas de compra…) y 48 dejarían vínculos en null. La restauración
fallaba en todos los talleres por `payment_terminal_terms`, que cada taller
trae al crearse, y **ese fallo era lo único que protegía el resto**: arreglar
el síntoma (apagar la llave, o sembrar las terminales en el respaldo) habría
dejado pasar las cascadas. Casi se cierra así el corte de adjuntos faltantes:
el pgTAP falló en la llave de las terminales, no en lo que se probaba.

Antes de reparar o reemplazar una función que borra y reinserta un conjunto de
tablas, lista las llaves foráneas **hacia** ese conjunto **desde fuera** de él
(`pg_constraint`, `confdeltype`) y cuenta las filas por taller: `c` pierde
datos, `n`/`d` los desconecta, el resto bloquea. `restore_backup_uncovered_dependents`
lo hace en vivo y es la guardia de `restore_backup`; el read-back de
`20260929030000` compara su lista de tablas con los `delete from` de la
función, para que no se separen.

Codex encontró el caso peor en la revisión: la restauración borra las 38
tablas pero reinserta sólo las que el respaldo trae, y al único respaldo
completado del taller principal (2025-12-09) le faltan las 7 de la
mensajería. Restaurarlo vaciaba los mensajes y daba éxito. Ojo al medirlo:
`create_backup` guarda una tabla vacía como `null`, así que «falta» es **la
clave ausente** (`not (data ? tabla)`), no `jsonb_typeof(...) <> 'array'`. Con
la segunda condición conté 18 faltantes y el pgTAP negó todos sus propios
respaldos recién hechos.

Dos datos del taller de prueba que cuestan una corrida si no se saben: un
taller nuevo nace con `payment_terminal_terms` (2), `payment_terminal_profiles`
(1) y `expense_categories` (1), y cada trabajo insertado crea su
`mechanic_job_status_transitions`; y reinsertar un medio de pago con tarjeta
vuelve a sembrar sus terminales (`zz_seed_terminal_from_legacy_card`), así que
una segunda restauración en la misma prueba las encuentra de nuevo. El
medio de pago y la terminal se apuntan entre sí: soltar la terminal exige
poner `terminal_profile_id` en null antes, o la reinserción del medio de pago
falla en `payment_methods_terminal_profile_fk`.

## Un cambio de catálogo se ensaya contra producción, no sólo en local (2026-10-01)

La base local sólo tiene 99 definiciones globales y ninguna tabla con filas
(`rows_schema`): una migración que edita definiciones del catálogo pasa en
local con `UPDATE 0` y no prueba nada de lo que hará en producción. La
`20261002150000` apartaba `spec_rows_definition_guard`, quitaba la
obligación de las columnas de fuente en 88 tablas y volvía a encender el
guardia; en local, verde. Ensayada en producción falló con `cannot ALTER
TABLE "spec_definitions" because it has pending trigger events`: el `update`
dispara disparadores diferidos (revisión de contrato, guardias de reglas) y
Postgres no deja tocar los disparadores de la tabla con eventos pendientes.
Arreglo: `set constraints all immediate;` antes del `enable trigger`, como ya
hacía `20260919253000`.

Cómo se ensaya sin desplegar: `scripts/inventory/fill_expert_values.py
--mode dry --prelude <cuerpo-de-la-migración>` corre, en cada transacción
que termina en `rollback`, el cuerpo de la migración (sin `begin`/`commit`)
y después las llamadas reales como el actor. Sirve para cualquier migración
que el llenado necesite y que producción todavía no tiene. Ojo: un `alter
table` del cuerpo bloquea las escrituras (no las lecturas) de esa tabla
mientras dura cada tanda; tandas cortas.

## La guardia de identidad también frena a las funciones confiables (2026-11-04)

- **Una guardia `BEFORE UPDATE` que congela `customers.auth_user_id` frenaba
  `provision_current_public_store_customer`** al ligar por correo una ficha
  que el taller ya tenía: «Customer tenant and Auth identity are immutable», la
  entrada fallaba y el portal cerraba la sesión. Nadie lo había visto porque
  sólo 9 fichas tenían cuenta, pero 74 con correo iban a fallar en cuanto el
  cliente la creara. La excepción no puede ser algo que declare el llamador
  (cualquiera lo declara): es una marca de transacción que pone la función
  definer justo antes de su `UPDATE` y borra después
  (`vinabike.portal_claim_relink` = `txid_current():<id de la ficha>`), y la
  guardia la compara con `txid_current()` y la fila (20261104200000,
  20261104240000). Antes de ligar o mover identidad desde una función nueva,
  leer las guardias de `customers` (`pg_trigger` de la tabla) y correr el
  camino normal, no sólo el nuevo.
- **Un paso que dos funciones necesitan se saca a una sola función.** El QR y
  el teléfono confirmado ligan igual (`link_portal_account_to_customer_internal`,
  20261105010000); sacarlo del QR se probó con las 60 aserciones que ya tenía
  el QR antes de usarlo en el teléfono.
- **La guardia de pagos decide por `auth.uid()`, y un botón del equipo lo
  trae puesto (2026-11-20).** `guard_sales_payment_correction_command` deja
  cambiar `sales_payments.idempotency_key` sólo sin sesión, porque el webhook y
  los crons corren sin `auth.uid()`. «Revisar si llegó» llama al mismo
  `process_mercadopago_payment_observation` que el barrido de cada 10 minutos,
  pero con la sesión de quien aprieta: la guardia rechazaba estampar la llave
  del pago, el `exception when others` lo tragaba y la venta no salía, sin
  error a la vista. Venía así desde el botón de la cotización (etapa 5) y nadie
  lo vio porque producción no había tenido ningún pedido esperando al
  proveedor. Costó una corrida de pgTAP, que sólo lo pilló porque la prueba
  aprieta el botón como `authenticated` además de correr el barrido. El
  arreglo (20261120210000): la función `security definer`, que ya comprobó que
  quien llama es del taller, vacía `request.jwt.claims`, `.claim.sub` y
  `.claim.role` sólo alrededor de esa llamada y los repone después del bloque
  `exception`. Una función que reprocesa un pago desde un comando con sesión se
  prueba por los dos caminos: el botón con sesión y el barrido sin ella.

## Cuatro trampas de un pgTAP y un read-back de cambios de partes (2026-10-02)

Costaron tres corridas de `just db-test part_change_cockpit` y una revisión de
Codex antes del despliegue de `20261002170000`.

- **Insertar el tenant pone `request.jwt.claim.sub` con su id.** Un
  `created_by` posterior falla por la llave foránea a `auth.users`. Se reponen
  los claims del empleado de prueba después de insertar el tenant, como hace
  `part_change_rim.sql`. Quien lo pone es `seed_payment_methods_for_tenant`,
  y `trg_mechanic_jobs_created_by` lo toma como autor. **Se repitió el
  2026-11-30** en `workshop_compatibility_checks_off.sql`, armado sin leer
  esta lista: costó una corrida de `test_production_shape.sh` (~10 min).
- **En `like`, la barra invertida es el escape.** `like '%(\.[0-9]+)?$%'` sobre
  `pg_get_functiondef` nunca coincide aunque el texto esté. Un read-back que
  busca un fragmento literal usa `position(... in ...) > 0`.
- **Una línea `incompatible` o `stale_change` bloquea terminar el trabajo**
  (`job_completion_blocked`) y revierte todo lo que ese cierre escribía, eventos
  incluidos. Un caso que espera el bloqueo va en un trabajo propio; si comparte
  trabajo con casos que escriben, se lleva sus aserciones. **Desde el
  2026-11-30 sólo con la compatibilidad encendida**
  (`workshop_compatibility_checks_enabled()`, 20261130210000): las pruebas del
  motor la encienden con `set_config('app.workshop_compatibility_checks', 'on',
  true)` al empezar; sin eso el cierre no se bloquea.
- **Una pasada sobre el historial no pasa por la puerta.** No puede marcar
  líneas viejas (la factura pagada las protege), así que escribe la ficha
  directo; entonces tiene que repetir lo que la puerta revisa —rango y
  vocabulario de cada dato—, o escribe lo que la puerta habría rechazado. Lo
  encontró Codex leyendo la migración, no el pgTAP: el read-back final lo
  habría detectado sólo después de escribir.


## Antes de guardar un resultado, quitar el trabajo que sobra (2026-10-07)

Las lecturas del catálogo público pasaban el tope de 3 s de `anon` con unas
doce visitas a la vez. El primer arreglo fue guardar lo que se recalculaba en
cada visita (texto de búsqueda y valores técnicos de cada producto) en tablas
mantenidas por disparadores en la misma transacción del cambio. **Se
descartó entero** después de dos revisiones de Codex que encontraron nueve
defectos, siete de concurrencia: candados consultivos que se suben de
compartido a exclusivo, órdenes de candado invertidos entre la fila del
producto, la cola y el candado consultivo, una reconciliación nocturna que
escribía texto viejo sobre el nuevo, un cambio compartido que no ve el hecho
aún sin confirmar de otra transacción, y `TRUNCATE`, que salta todos los
disparadores. Costó unas tres horas. Una tabla derivada mantenida por
disparadores es un diseño de concurrencia, no una optimización: se paga en
cada escritura y en cada camino que escribe.

Lo que sí funcionó fue **hacer que la lectura haga menos y devuelva lo
mismo** (`20261007020000`): ligar plantillas en un solo `join` en vez de una
vista por producto, leer el contrato de cada plantilla una vez, calcular los
valores técnicos sólo de los productos de las categorías pedidas y no
normalizar texto cuando no hay búsqueda. Filtros 391 → ~120 ms en la raíz y
399 → ~65 ms en una categoría; listado ~130 → ~25 ms. Sin tablas, disparadores
ni candados nuevos. Primero se quita el trabajo que sobra; guardar resultados
viene después, si todavía hace falta.

**Cómo se prueba que devuelve lo mismo, en producción y sin escribir:**

- Se copia la definición viva (`pg_get_functiondef`) antes de tocarla y se
  compara su `md5(prosrc)` con la de producción justo antes del despliegue.
- El cuerpo anterior va **en línea** en la consulta: el read-back corre en
  `begin read only` y ahí no se puede crear una función, ni temporal. Los
  casos van en un `values` y el cuerpo, una sola vez, en un `cross join
  lateral` o en una subconsulta escalar por caso. Se compara
  `md5(string_agg(fila::text, '|' order by rn))` con `row_number() over ()`
  (mismo orden) y `except all` en los dos sentidos (mismas filas, mismas
  repeticiones).
- Al poner en línea un cuerpo: los `p_x` se reemplazan por la columna del
  caso, pero **no** los de una llamada con nombre (`p_x := p_x` conserva el
  nombre a la izquierda); el caso necesita un alias que el cuerpo no use (el
  de los filtros ya tenía su propio `k`, y `k.p_tenant_id` «no se puede
  referenciar desde esta parte de la consulta»); `= any((select ids from …))`
  compara con un arreglo de arreglos y falla, se escribe `in (select
  unnest(…))`.
- En pgTAP, el cuerpo anterior sí va como función `pg_temp` y la prueba compara
  sobre un fixture que cubre cada camino (plantilla propia que gana a la de la
  categoría, plantilla propia inactiva sin caer a la categoría, ligazón
  pendiente, rol retirado, etiqueta del contrato…).

**Trampas de Postgres que salieron del intento descartado** y siguen
valiendo:

- `after update of <columnas>` no ve lo que escribe un BEFORE: el disparador
  se dispara sólo si la columna está en la lista del `UPDATE`
  (`trg_sync_product_denormalized_fields` llena `category_name`). Se usa
  `when (old.x is distinct from new.x …)`, que compara la fila final.
- Una llave foránea desde una tabla nueva a una tabla del respaldo
  (`products`, entre otras) hace que `restore_backup_uncovered_dependents`
  rechace toda restauración.
- Una tabla de transición sirve a un solo evento: `referencing` no se acepta
  en un disparador `insert or update`.
- `TRUNCATE` no dispara los disparadores de fila ni de sentencia de
  `insert/update/delete`.

**La otra mitad no era la base.** Con las lecturas ya baratas, doce páginas
a la vez seguían dando algún 503: el servidor HTML mandaba unas ochenta
consultas juntas a la instancia actual (pequeña, de CPU compartida: 60
conexiones, 256 MB de `shared_buffers`) y cada una tardaba diez veces más. El servidor ahora deja pasar cuatro a la vez
(`DatabaseGate`, `services/storefront_html/lib/src/database_gate.dart`) y las
demás esperan su turno en el servidor, donde esperar no cuesta nada.

## Una regla por fila sin subconsultas, y medida antes y después (2026-10-10)

La regla única de venta online (`catalog_product_web_block_v1`) se aplica a
cada fila de las lecturas públicas. La primera versión preguntaba por la
categoría con un `exists (...)` y **el listado público pasó de ~50 a ~110 ms**:
una función `language sql` sólo se incrusta en la consulta que la llama si no
tiene `security definer`, ni `set`, ni **subconsultas**; con una, Postgres la
llama fila por fila. Se movió esa pregunta a su propia función
(`catalog_category_visible_v1`) y volvió a ~51 ms (`20261010020000`, su
read-back afirma que el cuerpo no tiene `exists`).

- Antes de tocar una función que usan las lecturas públicas, guardar el
  `EXPLAIN (ANALYZE)` de la lectura en producción; repetirlo después.
- Un permiso por columna nuevo para `anon` (aquí `website_price_mode`) va en
  la misma migración que la función `security invoker` que lo lee, y el
  read-back afirma ambas cosas (`20261010030000`).

## Una lectura que hace veinte cosas (2026-12-30, R-333)

«Hoy» llama a 298 funciones por lectura y ninguna es la culpable: la parte más
cara, el stock, es el 22 %. Se le sacó todo lo que se calculaba dos veces, sin
guardar ninguna respuesta. Contestaba igual en todo y **se descartó**: con los
datos reales bajó de 853 a 605 ms (29 %), y la vara puesta de antemano era un
tercio. Veinte funciones reescritas por un cuarto de segundo no se pagan. Lo
que quedó sirve para la próxima:

- **Cuánto tiene que bajar se dice antes de escribirlo, y se mide en
  producción** (`ensayo.sh`, la vieja y la nueva en la misma vuelta). Con el
  trabajo ya hecho, cualquier mejora parece bastante.
- **Contar llamadas antes que milisegundos.** El perfil por función
  (`track_functions`) encuentra lo que sobra: la zona horaria del taller 1.707
  veces en una lectura, de qué parte es una línea 140, los pedidos a
  proveedores tres veces con los mismos datos. La más lenta suele estar
  haciendo trabajo de verdad.
- **Lo que se calcula y se bota.** Una función en un `left join lateral f(…)
  on <condición>` corre para cada fila; la condición sólo bota su respuesta.
  Va antes: `from (select 1 where <condición>) x cross join lateral f(…)`.
- **Una regla por fila cuesta por compilar, no por mirar.** PostgreSQL guarda
  32 expresiones regulares compiladas por conexión y compilar una cuesta 60 a
  130 µs. Con más de 32 en la misma lectura se compilan todas cada vez, y la
  demora aparece en cualquier función, no en la que las trae. Lo que no
  necesita `\m` ni repeticiones se escribe `like any (array[…])`; lo que sí,
  pregunta antes por una raíz (R-135).
- **Una función `language sql` se planifica en cada ejecución de la consulta
  que la llama, y sin saber el valor.** Dentro de otra que corre 28 veces, 28
  planes: una regla va sin `set` para que se incruste. Y como el plan no
  conoce el valor, `coalesce(columna, …) = …` le hace creer que viene una fila
  y compara todo con todo: 81.668 comparaciones para 1.224 líneas vendidas. Se
  ve con `prepare` y `set local plan_cache_mode = force_generic_plan`, no con
  el `explain` del valor puesto. Se arregla comparando la columna sola, o
  leyéndola antes en un `materialized`.
- **La zona, el día o el taller, como subconsulta:** `x at time zone (select
  zona(…))` es una vez; la llamada escrita ahí, o en un `with` de una fila sin
  `materialized`, es una por fila.

**Comparar la forma vieja y la nueva en la misma foto.** Dentro de `begin …
rollback` se cargan las viejas en un esquema `antes` (`pg_get_functiondef` con
`public.<nombre>(` cambiado por `antes.<nombre>(` en las 295; las `language c`
de las extensiones no se pueden copiar) y después la migración. Una sola
consulta llama a las dos con el mismo `p_now`: así una diferencia es del
cambio, y no de lo que alguien movió entremedio.

## Un `timestamptz` sin zona se guarda corrido por la zona del equipo (2026-10-29)

`DateTime.now()` es hora local y su `toIso8601String()` sale sin `Z` ni
offset (`2026-10-30T02:10:06.627`). La sesión de PostgREST corre en
`TimeZone = UTC`, así que Postgres guarda esa hora de pared como si fuera UTC:
la fila queda atrasada exactamente el offset del reloj de la app. En macOS,
iOS y Android el proceso corre en la hora del taller (`useShopClockForProcess`,
`lib/shared/utils/shop_clock_process.dart`): son −3 h en verano y −4 h en
invierno aunque el Mac esté en Seattle; en la web y en Windows manda la zona
del equipo. Nada falla y nada avisa; se
descubrió a mano, comparando con `now()`: una subida masiva de imágenes dejó
`products.updated_at` de seis productos 3 h 00 m antes que el `created_at`
(`default now()`) de su fila en `product_bulk_edit_history`. `lib/` tenía 44
`DateTime.now().toIso8601String()`; las escrituras (edición masiva,
importación de Zoho, apariencia, sitio, F29, asistencia, conversaciones,
lista de compras, notificaciones) se corrigieron ese día.

- A una columna `timestamptz` se manda `DateTime.now().toUtc().toIso8601String()`,
  la forma de `DatabaseService._applyTimestamps`. Con cualquier otro
  `DateTime`, `.toUtc()` antes de serializar: en uno que ya es UTC no cambia
  nada y en uno local lo corrige (así estaba `job_subjects.created_at`).
- Si un disparador de la tabla ya pone `new.updated_at := now()` en esa
  operación, el cliente no lo manda: se pisa igual y sólo confunde. `products`
  no tiene ninguno (27 disparadores leídos en producción), así que ahí el
  cliente es el único que lo escribe. Desde el 2026-12-15 la base sólo pone la
  fecha cuando falta (`20261215213512`): 127 productos creados por SQL no la
  tenían, y como la ficha técnica la exige para saber qué versión se edita, no
  abría ni dejaba guardar. Un `update` por SQL igual la manda
  (`updated_at = now()`), o una ficha abierta pisa el cambio sin enterarse.
  `backup_schedules`, `bike_component_lifecycles`, `bike_interventions` y
  `job_subjects` sí tienen uno. `DatabaseService.insert/update` también lo
  sellan en UTC, salvo con `applyTimestamps: false`.
- A una columna `date` va la fecha sin zona: ahí `.toUtc()` corre el día
  después de las 21:00 (nota del 2026-10-12 en `.github/copilot-instructions.md`,
  que cubre los filtros).
- Al leer, `DateTime.parse` de un `timestamptz` da un `DateTime` UTC y
  `DateFormat` no lo convierte: se muestra con `shopTime(...)`
  (`lib/shared/utils/shop_time.dart`). Corregir el escritor sin mirar al lector
  cambia lo que se ve: el valor corrido se veía bien por casualidad, y un F29
  presentado a las 14:00 habría pasado a decir «Presentado: 17:00». Ese día se
  pasaron por `shopTime` el F29, la lista de compras (agregado y recepción) y
  la fecha de la ficha de producto.

Si un disparador ya sella la columna (bits de `tgtype`: 2 BEFORE, 4 INSERT,
16 UPDATE):

```sql
select t.tgname, p.proname, t.tgtype & 4 = 4 as on_insert, t.tgtype & 16 = 16 as on_update
from pg_trigger t join pg_proc p on p.oid = t.tgfoid
where t.tgrelid = 'public.<tabla>'::regclass and not t.tgisinternal
  and t.tgtype & 2 = 2 and p.prosrc ~* 'new\.updated_at\s*(:=|=)'
```

Para contar filas corridas sin reescribirlas no hay hora de commit por fila
(`track_commit_timestamp` está apagado): se compara con un reloj del servidor
que haya anotado la misma escritura, y la diferencia sale en horas redondas.
El 2026-10-29, de 1.694 productos del taller ninguno tenía `updated_at`
posterior a `now()` ni anterior a `created_at`; contra
`product_bulk_edit_history` seguían corridos 7 (los seis del 2026-10-30 a
−3 h y uno de canales del 2026-06-16 a −4 h). De los 142 productos tocados
alguna vez por edición masiva, 114 ya habían sido reescritos por otro camino y
no se pueden juzgar así. No se reescribió ninguno.

**Auditoría de las 324 (2026-10-29, la misma noche).** Cada
`.toIso8601String()` sin `.toUtc()` de `lib/` se siguió hasta su columna, con
los tipos leídos en producción (`information_schema`: 845 `timestamptz`, 62
`date` y ningún `timestamp` sin zona; `sales_payments.date`,
`purchase_payments.date`, `stock_movements.date` y los `date` de las facturas
son `timestamptz` pese al nombre).

- La fuente más grande no era un `DateTime.now()` en un servicio sino el
  `toJson()` del modelo: el constructor pone `createdAt ?? DateTime.now()`,
  hora local, y `DatabaseService.insert` sólo rellena `created_at` si falta
  (`??=`), así que gana la del modelo. Un `toJson`/`toMap` que llega a un
  insert, un update o una RPC manda sus instantes con `.toUtc()`.
- Se mide sin tocar filas: en ese insert `updated_at` lo sella
  `_applyTimestamps` en UTC en la misma escritura, y en las filas que nadie
  volvió a editar `updated_at - created_at` sale en horas exactas. Quedaron 3,
  4 o 7 h antes (7 h = web o Windows en Seattle) 458 de 475
  `bike_interventions`, 1.169 de 1.185 `bike_observations`, 693 de 1.108
  `bike_events`, 488 de 848 `bike_system_states`, 457 de 1.790 `customers` y
  310 de 354 `mechanic_job_tasks`; es un piso, porque una fila editada después
  ya no se juzga así. El ajuste de stock mandaba `p_effective_at` sin zona: 61
  de 261 ajustes de conteo están a 3 o 4 h exactas del `created_at` del
  servidor.
- Se corrigieron los `toJson`/`toMap` que sí se escriben (memoria de la bici y
  trabajos, gastos con sus pagos, líneas, enlaces y plantillas, pagos de
  compra, productos, categorías, marcas, clientes y fidelización, RR. HH.,
  métodos de pago, banners y presets del sitio, respaldos programados) y los
  servicios: `p_effective_at`, `p_payment_date` de
  `confirm_online_order_payment`, `due_date` de las tareas, la fecha estimada
  de quiebre de stock y los filtros de asistencia (`check_in`), de ventas de 90
  días y de 30 días de reseñas y WhatsApp. `bikes.purchase_date` y
  `warranty_until` son `date` y viajan como `yyyy-MM-dd`.
  `test/unit/timestamptz_writes_offset_test.dart` captura esos payloads.
- No se tocó lo que no llega a una columna como instante: claves y logs,
  almacenamiento del equipo, lo que se le pasa al modelo de IA, un `toJson` sin
  escritor y los modelos muertos (`shared/models/invoice.dart`,
  `purchase_order.dart`, `accounting_models.dart`, `BikeHistory` contra una
  tabla `bike_history` que no existe).
- Los informes contables no se cambian a ciegas: sus parámetros son
  `timestamptz`, pero en devengado comparan `journal_entries.entry_date`
  (`date`) y ahí la medianoche sin zona es el límite correcto. En caja comparan
  sólo instantes, así que `get_income_statement_data` en caja pasó a
  `_instantParam`, igual que el detalle del período (nota del 2026-10-12).
- Al mostrar, pasa por `shopTime` el valor que es un momento del día (última
  confirmación de la ficha en el trabajo, «Cliente desde», creación en la
  limpieza de OCR). Una fecha de calendario guardada en `timestamptz` (emisión
  de un gasto, plazo de una tarea) no: la medianoche local cae el mismo día en
  UTC (03:00 o 04:00 Z), y la fila vieja, guardada a 00:00 Z, se vería el día
  anterior.

**Lo que el servidor sella, también por `shopTime` (2026-10-30).** Las series
del gráfico (`get_income_expense_daily_timeseries_internal` y
`get_income_expense_timeseries_internal`) comparaban los instantes de caja con
la medianoche UTC y tomaban el mes en curso en UTC; `20261030020000` usa la
medianoche y el mes del taller (`tenants.timezone`) y deja igual la ventana que
manda la app. Su read-back compara, como un miembro del taller, cada barra
diaria de caja de los últimos 60 días con los cobros de ese día del taller:
antes de aplicar no calzaban 2 de 61 días; después, 0. Y se pasaron por
`shopTime` las pantallas que mostraban en UTC un instante sellado por el
servidor (respaldos, anticipo al pagar sueldos, fecha de un pedido web en el
chat, mediciones de la bici). Quedan como están, a propósito, las que mezclan
fecha de calendario e instante en la misma columna (`expenses.paid_at` en la
lista de gastos, la actividad económica del proveedor) y las que ya convierten
con `toLocal()`.

**Pendiente:** `metadata.recurrence_started_at` de las plantillas de gasto,
`after_values.effective_at` del historial de edición masiva y los
`business_hours_*` del sitio siguen sin zona porque nadie los lee como
instante; si alguien empieza a leerlos, van con `.toUtc()`. Las filas
históricas no se reescribieron: una reparación tiene que separar la corrida de
la correcta con un reloj del servidor de la misma escritura, como arriba.

## Con RLS, un choque de llave única no dice con qué fila (2026-11-04)

Postgres no pone los valores de la llave en el detalle de un 23505 cuando la
tabla tiene RLS para quien inserta: el mensaje nombra la restricción
(`customers_pkey`) y el detalle (`Key (id)=(…) already exists.`) llega vacío.
PostgREST lo devuelve como 409 con `details: null`. Un cliente que busca su
`id` en el texto del error para reconocer su propia fila no lo encuentra
nunca. La fila propia se reconoce **leyéndola por su identidad** con la misma
sesión (`docs/architecture/write-durability-contract.md`, «Altas con
identidad»). La primera versión de las altas con identidad lo buscaba en el
texto y habría tratado como rechazo cada reintento que sí había llegado.

Se descubrió con un ensayo en producción que escribía y terminaba en
`rollback` (como `authenticated`, con `request.jwt.claims`). Ese ensayo está en
la columna derecha de «Autonomy boundary» («Mutating probes on production, even
in `BEGIN`/`ROLLBACK`») y se corrió sin pedir el sí del dueño: no quedó nada,
pero la regla vale igual. Un comportamiento del motor (RLS, restricciones,
mensajes de error) no depende de los datos y se prueba en la base local
(`just db-test`, o `scripts/db/test_production_shape.sh` si la migración no
aplica en local); lo que depende de los datos se prueba con una lectura
guardada.

## Dos trampas que sólo salen al correr, no al crear (2026-11-05)

- **Una expresión regular de Postgres no admite más de 255 repeticiones.**
  `check (name ~ '^[a-z0-9_]{1,512}$')` se crea sin error y falla en la
  primera fila que la evalúa: «invalid repetition count(s)». La migración de
  los avisos del taller (20261105130000) pasó el `create table` y murió en la
  primera escritura de su pgTAP. Para un largo mayor se separa la forma del
  largo: `~ '^[a-z0-9_]+$' and length(name) <= 512`.
- **La copia de la forma de producción no tiene `pg_cron`.**
  `test_production_shape.sh` restaura la estructura sin la extensión, así que
  un `select cron.schedule(...)` suelto tumba la migración allí aunque en
  producción funcione. Se programa dentro de un `do $$` que primero mira
  `to_regprocedure('cron.schedule(text,text,text)')`, como hacen las
  migraciones de cotizaciones desde el 2026-11-02; en producción la tarea queda
  igual y el read-back la comprueba (`cron.job`, nombre, horario y comando).


## La copia de la forma de producción no trae datos sembrados (2026-11-22)

`test_production_shape.sh` restaura la **estructura** de producción, no sus
filas. Una migración ya desplegada que sembró datos (los feriados de Chile de
20261122030000) deja su tabla vacía en la copia, y una prueba de una migración
posterior que dependa de esos datos falla por la razón equivocada: «el 8 de
diciembre es hábil». Se vuelve a pasar la migración que siembra con otro
`--apply` antes de la nueva (`--apply …030000.sql --apply …040000.sql`); una
migración idempotente lo soporta.

## Todas las pruebas de la base en la copia local (R-126, 2026-12-20)

```bash
bash scripts/db/test_production_shape.sh --offline --all
```

Requiere la plantilla local de `--reuse`. Aplica en orden lo pendiente, revisa
`deploy_invariants.sql` y corre cada pgTAP a la hora real, a las 21:30 de Chile
y a esa hora el último día del mes. Usa tres bases en paralelo (`--jobs 1` a
`4`). Sin red. La salida muestra fallas, totales y la ruta del detalle.

Un sello antiguo sólo conoce el máximo. Al renovar la plantilla, `--reuse`
guarda las versiones para detectar también números intermedios desde que se
sella cada despliegue (R-37). Las migraciones aún en evaluación van en
`DEFERRED` de `shape_suite.py` con su prueba y motivo. Cada una se ensaya en
su propia copia, fuera de la base común y del aval para desplegarla.

Si falta un archivo, un plan o un aserto, hay un salto o falla una prueba,
la corrida falla. Sólo la vuelta completa deja un recibo verde en
`.tmp/db/shape-suite.json`. Al desplegar se avisa si falta, cambió lo probado
o la migración no se aplicó en la base común. Para investigar se puede sumar
`--clock actual`, `--clock noche` o `--clock fin-de-mes`, sin generar recibo.

## Una corrida que no dice nada no pasó: contar los archivos (2026-12-18)

En zsh, una lista de archivos guardada en una variable llega como **un solo
argumento**: `T=$(git grep -l … -- supabase/tests)` y después
`test_production_shape.sh … $T` muere al instante con «No such test file: <la
lista entera>». Se pasa con `${=T}` (o `set -- ${=T}` y `"$@"`). Ese día se
desplegó `20261218230000` creyendo que 15 pruebas del buscador habían pasado:
el filtro `grep -v " ok ("` sólo mostraba fallas, y no mostró nada porque nada
había corrido. Las cuatro pruebas nombradas una por una sí habían corrido, y
las 15 se corrieron después, con el cambio siguiente.

Un filtro de sólo fallas no distingue «no corrió nada» de «pasó todo». Se
cuenta: tantas líneas `… .. ok` como archivos se pidieron, y la salida
completa se guarda en un archivo para mirarla si no cuadra.

## Una suite que falla en la copia: compararla primero sin el cambio (2026-12-07)

Antes de culpar a la migración nueva, se corre la misma suite sin su
`--apply`. Con `--reuse` cuesta un minuto. Si da los mismos conteos (`ok`,
errores, plan), la falla es de la suite, no del cambio.

Al probar B5.3, cinco suites de facturas fallaron así con y sin la
migración: sus datos de prueba son anteriores a la guardia de procedencia de
asientos. La causa y el arreglo están en R-30 de `AGENT_ROOT_FIX_PLAN.md`.

**Lo que la copia no traía, ya lo trae (2026-12-07).** Tres suites morían en
su primera línea porque leen `vault.secrets` para no correr en producción, y
la copia sólo tenía `vault.decrypted_secrets`. Una de ellas era la única que
cuidaba la recuperación del taller, que se negaba en producción desde hacía
tres días (R-31). Desde ese día:
- los reemplazos de `pg_net` y `vault` se aplican en cada copia, no sólo al
  crear la plantilla: uno nuevo sirve en la corrida siguiente. Llevan los
  permisos de producción: `net` y `realtime` abiertos a los clientes,
  `vault` sólo para `service_role` (abierto, una suite de permisos lo
  notó);
- la copia trae los feriados (`chile_public_holidays`) y los buckets de
  Storage (`storage.buckets`) con los catálogos globales, y el catálogo
  compartido de fichas (`spec_definitions`, `spec_templates`,
  `spec_template_fields`, `spec_definition_values`, todo sin taller) con las
  palabras del buscador; llegan con la próxima plantilla;
- **la plantilla se rehace sola cuando producción tiene otra migración y
  también cuando cambió lo que `test_production_shape.sh` le pone**: lleva la
  huella de ese código (las tablas de referencia, los reemplazos y
  `build_structure_into`). Antes sólo miraba producción, y lo que el script
  aprendía a traer (el catálogo de fichas, `pg_cron`) no llegaba a ninguna
  copia `--reuse` hasta la migración siguiente: una suite de fichas falló el
  2026-12-07 con «Unknown specification template» en una plantilla de esa
  mañana. Hasta el 2026-12-19 la huella era del archivo entero, y corregir
  cómo se cuentan los aciertos volvió a copiar producción (~10 minutos).
  Tras editar ese código, la primera corrida `--reuse` vuelve a copiar y lo
  dice;
- la copia trae `realtime`: su tabla de mensajes (por día, como en
  producción) y su `send` con el mismo cuerpo, en cada corrida, y las
  políticas de quién lee qué tema, que lee de producción al crear la
  plantilla (vienen de nuestras migraciones; no se copian a mano al
  script). Antes, cada aviso en vivo volvía en su primera línea y sus
  suites no podían correr;
- la copia trae `pg_cron` (sus dos tablas, `schedule` y `unschedule`) con
  las tareas de producción, y `product_spec_references`; los dos se arman
  con la plantilla, no en cada corrida: un `cron` vacío en una copia de una
  plantilla vieja haría fallar a quien pregunta si una tarea existe;
- una suite se manda al contenedor con sus `\ir` ya expandidos: leída por
  la entrada estándar, `psql` no encontraba esos archivos, fallaba con un
  `error:` en minúscula que nada contaba, y 21 suites de fichas caían
  después por eso. El corredor cuenta ahora ese `error:`;
- `test_production_shape.sh` no se edita mientras una corrida lo usa: bash
  lee el script a medida que avanza, y una línea agregada arriba corre la
  lectura de la corrida en curso a cualquier parte. Pasó con una
  construcción sin plantilla en plena descarga; se detuvo y se repitió;
- **toda copia corre además los contratos que ninguna suite tiene como
  propios** (`STANDING_TESTS` del script). El primero es
  `workshop_recovery_reviews_every_effect`: un disparador de INSERT en una
  tabla que la recuperación escribe tiene que llevar la cláusula
  `WHEN (NOT public.workshop_restore_effect_suppressed(…))` o estar anotado
  como validador. Si falla, el mensaje dice qué agregar.

## `drop trigger if exists` pide la tabla entera (2026-12-09)

El ensayo de `20261209214700` (R-48) se cortó por `lock timeout` en
`drop trigger if exists … on public.tenants`, aunque el disparador no
existía. Borrar un disparador pide la tabla en modo exclusivo, y eso espera
a cualquier lectura abierta; `tenants` se lee en cada pedido. Crear uno pide
un candado que las lecturas no estorban.

- En una tabla viva, un disparador se crea con `create or replace trigger`
  (Postgres 14 o más), que vuelve a correr sin el `drop`.
- Para apagarlo en una vuelta atrás, `alter table … disable trigger`, con el
  mismo candado que crearlo.
- El ensayo en `begin … rollback` lo muestra antes de aplicar: con
  `lock_timeout` corto, la migración espera unos segundos y no deja nada.

## Un `set_config` local dura toda la transacción, no la función (2026-12-07)

`set_config(nombre, valor, true)` dentro de una función vale hasta el final
de la transacción que la llamó, no hasta que la función termina. Crear un
taller dejaba así el resto de su transacción actuando como el taller:
`seed_payment_methods_for_tenant` fijaba `request.jwt.claim.sub` al id del
taller y no lo devolvía, y todo lo que anotaba `auth.uid()` después caía en
la llave hacia `auth.users` o anotaba al taller como autor. Ninguna prueba lo
vio en meses porque la suite que lo pisaba moría antes por otra causa (R-30).

Una función que fija un claim o una marca para trabajar guarda el valor
anterior (`current_setting(nombre, true)`) y lo devuelve antes de cada
`return`. Las marcas `app.*` que abren una guardia (`app.syncing_…`,
`app.skip_…`) se rigen igual: si quedan puestas, la guardia queda abierta
para todo lo que siga en esa transacción.

## Los datos de prueba envejecen con la regla que los rechaza (2026-12-07)

Cuatro suites pasaron meses sin cuidar nada porque su primer `insert` ya no
era posible en producción, y el error abortaba el resto:
- una compra contabilizada sin proveedor: la guardia de procedencia pide su
  contraparte; se siembra el proveedor (su disparador crea la contraparte) y
  la compra lo nombra;
- una factura «pagada en parte» con `paid_amount` escrito a mano: lo pagado
  sale de los pagos; se siembra un pago;
- un trabajo de otro taller sembrado con el empleado del primero actuando:
  la guardia de taller lo rechaza; se siembra sin nadie actuando, como el
  resto de los datos de prueba, y se vuelve a actuar para el aserto;
- una marca de sesión (`app.allow_posted_document_purge`) que la guardia
  dejó de aceptar a propósito: el aserto dice ahora eso.

Cuando una suite muere en su primera línea, primero se lee si ese dato
todavía puede existir en producción. Si no puede, el arreglo es el dato de
prueba, sembrado por el camino que producción usa; si puede, es un defecto.

La segunda tanda del mismo día dejó cuatro trampas más:
- **La sesión de producción es UTC.** Comparar una columna `date` con un
  `timestamptz` convierte la fecha a medianoche en la zona de la sesión: una
  prueba escrita con la base local en hora de Chile pasa ahí y falla en la
  copia. Se compara fecha con fecha (`payment_date::date`).
- **Insertar un producto deja pendiente su revisión diferida de ficha**
  (`product_spec_identity_constraint`), y un `alter table products enable
  trigger` posterior falla con «pending trigger events». En una prueba, la
  revisión se corre justo antes (`set constraints … immediate`) y se vuelve a
  diferir.
- **Una fila única sembrada por una migración es un dato.** La copia trae
  sólo estructura, y producción puede haberla cambiado (el programador de
  Mercado Pago está encendido). Lo que se cuida de una instalación nueva es
  el valor por defecto de la columna.
- **Una suite que lee la configuración real de Viñabike no es una prueba.**
  Ninguna copia sin datos la puede pasar; va a
  `supabase/manual_checks/diagnostics/` como lectura con `select` planos.

Y una suite roja puede ser un arreglo que nunca llegó: la de las categorías
de gasto fallaba porque `20260728013000` nunca se desplegó (R-35). Antes de
cambiar el aserto, se mira si producción tiene lo que la prueba pide.

**El año nuevo botó trece a la vez (2027-01-01).** Ninguna falla era del ERP:
- Seis ponían su propio horario, abierto todos los días, pero el calendario del
  taller trae los feriados de verdad y ese día estaba cerrado. La que necesita el
  taller abierto borra los suyos de `workshop_calendar_days` después de crear el
  taller. Ya había pasado el 25 de diciembre con otras tres.
- Cuatro llevaban una fecha o un período fijos: un plazo «15-01», un mes sin su año,
  la parte de compras de hoy, y un pedido de «hace tres días» que en viernes cae
  después del lunes que se mira. La fecha se calcula desde hoy.
- Tres fijaban una regla que cambió a propósito el 31 de diciembre: el conflicto
  que ahora es `PT409` y la reseña que sólo pide respuesta si trae a su autor.

## La copia de la forma se reutiliza, y trae las palabras compartidas (2026-12-04)

Dos cosas que hacían que las pruebas del catálogo no se pudieran correr en
ninguna parte: la base local no tiene las columnas de producción
(`website_price_mode` falla en el primer `insert`), y la copia con la forma de
producción no traía las 119 palabras compartidas del buscador
(`catalog_search_terms`, que sus migraciones siembran), así que 35 pruebas de
los archivos `catalog_search_*` respondían «{}» por una razón que producción
no tiene. Y cada corrida eran ~9 minutos de `pg_dump` contra una base que se
estaba quedando sin memoria.

- `scripts/db/test_production_shape.sh --reuse` guarda la estructura
  restaurada como plantilla en el contenedor local (`forma_prod_plantilla`) y
  la clona en cada corrida: **7 segundos en vez de 9 minutos**, y ninguna
  carga para producción. La plantilla recuerda la última migración que tenía
  producción cuando se copió y se rehace sola cuando producción tiene otra,
  así que nunca se prueba contra una forma más vieja. Sin `--reuse` copia de
  nuevo cada vez, como antes.
- **`--offline` corre sobre la plantilla que ya está y no le pregunta nada a
  producción** (2026-12-19): para quien escribe SQL sin acceso a producción
  y para una red desde la que la base no conecta. Dice en qué migración está
  la plantilla. Sirve para iterar; lo que se va a desplegar se corre también
  con `--reuse`. Nació porque una migración de 2.158 líneas se entregó sin
  ejecutar, por falta de una forma de probarla sin credenciales, y murió en
  el primer comando por un nombre ambiguo entre variable y columna.
- Dos corridas con `--reuse` pueden ir en paralelo una vez sellada la
  plantilla. Hasta el 2026-12-09 la base de cada corrida se llamaba sólo por
  el segundo en que partía: dos lanzadas juntas chocaban, y la limpieza de la
  que no pudo crear la suya borraba la de la otra a media prueba («database …
  was concurrently dropped»). Ahora el nombre lleva el número de proceso.
- `REFERENCE_SHARED_ROWS` copia, de una tabla que también guarda filas de cada
  tienda, sólo las de ninguna (`tenant_id is null`). Hoy
  `catalog_search_terms`. Una tabla entra ahí sólo si esas filas son un
  catálogo fijo que siembran las migraciones.

**Se corre primero sin el cambio.** Con la copia sembrada, de los 22 archivos
que tocan el catálogo público quedaban tres en rojo antes de tocar nada, y
ninguno por el cambio: `auth_tenant_provisioning_hardening.sql` (115, 116,
127), `catalog_search_documents.sql` (no hay `cron.job` en la copia) y tres
pruebas de `product_models_variants.sql` que esperaban los relacionados de
antes de `20261121020000` y llevaban dos semanas rojas sin que nadie lo
viera. **El CI no corre pgTAP** (`.github/workflows` no lo nombra): un pgTAP
sólo falla cuando alguien lo corre. Esas tres se corrigieron el 2026-12-04.

Una prueba que compara contra un texto guardado de otra fecha deja de valer
cuando la lectura aprende algo: `public_catalog_reads_do_less.sql` comparaba
la búsqueda «Válvula 48» con el cuerpo del 2026-10-07 y sólo pasaba donde
faltaban las palabras compartidas.

## Dos rojos de la copia de la forma que no son tuyos: la factura confirmada (2026-11-30)

En `test_production_shape.sh`, `save_mechanic_job_lines.sql` cae en la
sección de la factura confirmada. Falla «sin escribir nada: ni la línea, ni la
factura, ni el recibo» y después aparece un `invalid input syntax for type
json` que aborta el resto, unos 84 errores. `part_change_rear_cogs.sql` falla
sus pruebas 49 a 51. La causa es la misma: el guardado de líneas contra una
factura confirmada devuelve `22023` sin pista donde la prueba espera
`55000`/`invoice_posted`. Se comprobó corriendo el archivo original contra las
funciones originales (`--apply` de sus definiciones previas): falla igual, así
que no viene de un cambio nuevo. No se investigó si es la copia (no trae datos
sembrados) o una diferencia real de producción. Mientras siga, estos dos
archivos se leen comparando prueba por prueba con y sin el cambio.

## Sembrar lo que el sitio y el carrito dejan pasar (2026-11-30)

El pgTAP de la vitrina (`storefront_showcase_products.sql`) costó tres corridas
de ~10 min en la copia de la forma por lo que pide la regla, no por la vitrina:

- **Un producto sembrado necesita `tax_rate`** (0, 0.19 o 19) si pasa por
  `catalog_product_web_block_v1`. Sin él, la regla lo bloquea como
  `missing_tax`, y la función devolvió cero filas sin ningún error.
- **`products.sku` es único entre empresas** (`products_sku_key`). El producto
  de la otra tienda de la prueba no puede repetir un SKU de la primera.
- **«Se vende a pedido» sembrado no basta para que se venda.**
  `product_on_order_offer_internal_v1` pide `supplier_id` en los términos.
  - **Sin lector del proveedor:** vende hasta el tope.
  - **Con lector:** un `supplier_catalog_feeds` habilitado necesita una
    lectura de menos de 3 horas y stock por sobre lo que se le deja al
    proveedor (5 bajo $200.000, 1 sobre eso).
  - **El caso «sólo se cotiza»** se siembra con un lector fresco y menos stock
    que esa reserva.

  Con `session_replication_role = replica` las FK no se revisan, pero los
  CHECK sí. Por eso el lector lleva `format = 'mkr_csv_v1'` y un
  `endpoint_template` `https://…/{token}`.

**Medir lo que cuesta una función**:
- Lo que funciona es `explain (analyze, timing off, summary on)` por
  `query.sh`, que da «Execution Time».
- Un `clock_timestamp()` dentro de una CTE dio 0 ms: se evalúa antes de lo
  medido.
- Un `do $$ … raise notice` lo niega la lectura remota («cannot manage
  transactions»).

## La cola de `pg_net` se lee con `left()`, no con `like '\x%'` (2026-11-21)

Las pruebas de avisos leen `net.http_request_queue` para ver qué se encoló.
En `pg_net` el cuerpo es `bytea`, y `to_jsonb(q) ->> 'body'` lo entrega como
texto `\x7b22…`; en la copia de `test_production_shape.sh` la cola es una
tabla con cuerpo `jsonb`. La vista de `customer_quote_push_alert.sql`
distinguía los dos casos con `like '\x%'`, pero en un `like` la barra es el
escape: el patrón significa «empieza con x» y el cuerpo `bytea` nunca
calzaba. Iba a la rama `jsonb` y fallaba con «invalid input syntax for type
json». No se notó porque esa prueba sólo corre en la copia, donde el cuerpo ya
es `jsonb`. La de nóminas (`payroll_voucher_push_alert.sql`) sí corre en
local, con `pg_net` de verdad, y el error salió en su primera corrida. El
prefijo se compara con `left(to_jsonb(q) ->> 'body', 2) = '\x'`. Las dos
pruebas lo usan desde ese día. Costo: una corrida.

## `company_settings` guarda secretos: se lee la clave, no la tabla (2026-12-02)

Para ver qué interruptores tenía el taller listé `key` y `value` de
`company_settings`. La salida trajo `document_relay_token` entero. La tabla no
está en `scripts/db/sensitive_tables.txt` porque también guarda los
interruptores que los agentes leen (`workshop_notice_documents_enabled`,
`workshop_quote_review_step`), así que la guardia no la frena.

Se listan sólo las claves (`select key`). El valor se lee filtrando por una
clave nombrada que no sea credencial.

**`website_settings` también (2026-12-09).** Buscando el horario del taller
listé `key` y `left(value, 200)` de las claves `google%` y `business_%`, y
salió entera `google_places_api_key`. La regla es la misma: primero
`select key`, después el valor de una clave nombrada. El horario vive ahí
(`business_hours_json`), no en `company_settings`; con
`business_hours_source = google_places` lo reescribe cada mañana
`google-public-data-refresh` desde Google, salvo que el ERP lo haya fijado
(`erp_settings`).

## Un secreto de Edge Function se mira por su nombre, en JSON (2026-12-02)

`scripts/supabase_cli.sh secrets list --project-ref …` no imprime la tabla del
CLI. Imprime una sola línea JSON, `{"secrets":[{"name":…,"value":…}]}`, donde
`value` es el SHA-256 del valor, no el valor.

Lo leí como tabla (`awk -F'|'`, saltando dos líneas). Dos veces dio «no existe
`ANTHROPIC_API_KEY`», y la segunda el dueño ya la había guardado. La tercera
vez imprimí la línea entera con los hashes de todos los secretos.

Se pregunta por el nombre:
`scripts/supabase_cli.sh secrets list --project-ref xzdvtzdqjeyqxnkqprtf | jq -r '.secrets[].name' | grep -x NOMBRE`.

## En la forma de producción, `net.http_request_queue.body` es `jsonb` (2026-12-02)

Una prueba que revisa lo que una agenda mandó por `pg_net` lee
`request.body::jsonb`. `convert_from(request.body, 'utf8')` es de la versión
en que `body` era `bytea`, y en la copia de la forma de producción falla con
«function convert_from(jsonb, unknown) does not exist» y aborta todo el pgTAP
desde esa línea.

## Cinco trampas de fixtures y de limpieza del taller y sus chats (2026-12-03)

Salieron armando las pruebas de la revisión de chats y limpiando un trabajo de
prueba en producción. Cada una costó una corrida.

- **`erp_actor_display_name(p_user_id, p_tenant_id)`, en ese orden.** Los dos
  son `uuid`: con el orden cambiado no falla, devuelve `null`, y una lectura
  suelta concluye «la historia no guarda quién fue». Antes de afirmar que
  falta un nombre, mirar la firma en `pg_proc`.
- **`messages.type` tiene `CHECK`.** Un audio de WhatsApp llega como
  `type = 'file'` con `metadata.content_type = 'audio/ogg'`, y un sticker como
  imagen con `raw_payload.message.type = 'sticker'`. Una fixture con
  `type = 'audio'` porque «así se llama» no inserta.
- **`messages.message_sequence` es una secuencia global**, no 1, 2, 3 por
  conversación. Una prueba no la fija a mano: inserta y lee de vuelta la que
  la base asignó.
- **Crear un trabajo ya deja una fila en
  `mechanic_job_status_transitions`.** Una prueba que cuenta transiciones
  parte de la que dejó el alta, no de cero.
- **Una tarea con historia no se borra** (`smart_task_events_task_id_fkey`).
  Un script de limpieza que termina con `delete from smart_tasks` aborta
  **entero**, también lo que sí tenía que quedar: aquí devolvió la
  cancelación del trabajo de prueba y hubo que repetirla. Una tarea de prueba
  se completa o se cancela; borrarla no es parte de limpiar.

## El aviso «Disk IO Budget» de Supabase es memoria, no disco (2026-12-03)

Supabase escribe «Your project is depleting its Disk IO Budget» y el dueño lee
«nos quedamos sin disco». No es espacio (ese día el disco de datos iba en 0,7
de 8 GB) y casi nunca son los datos. Diagnosticarlo la primera vez costó una
hora; con lo de abajo son tres comandos.

**Qué es.** Los tamaños de cómputo chicos pueden pasar su ritmo base de disco
sólo por ratos; ese margen es el presupuesto, y al gastarlo la máquina queda en
el ritmo base (Micro: 500 operaciones y 11 MB por segundo, leído en la
documentación de Supabase el 2026-12-03) y todo se pone lento.

**Por qué no son los datos.** La máquina tiene dos discos: el del sistema,
donde vive el swap, y el de datos (`/data`). Con 904 MB de memoria y unos
800 MB ocupados en reposo, cuando varias consultas pesadas corren juntas el
sistema manda memoria al disco y la trae de vuelta: esa es la actividad que
cuenta el presupuesto. Postgres no la ve: `pg_stat_database` decía 99,999 %
de lecturas desde memoria y 277 MB leídos en cinco días, mientras el disco
del sistema llevaba 603 GB leídos.

```bash
just db-machine            # memoria, swap y los dos discos desde que partió
just db-machine --watch 5  # más el ritmo de cada uno de los cinco minutos siguientes
```

El 2026-12-03 respondió: swap 493 de 1.024 MB en reposo; disco del sistema
603,6 GB leídos y 219,1 escritos; disco de datos 13,5 y 76,7; 152 GB traídos
desde swap. El 98 % de lo leído era memoria. Los contadores se refrescan una
vez por minuto: muestrear más seguido repite el mismo valor.

**Cuándo empezó.** Las tareas de pg_cron de cada minuto tardan ~0,04 s; cuando
la máquina se ahoga tardan segundos o no parten («job startup timeout»). Por
hora, sin leer `command` (lleva secretos):

```sql
select to_char(date_trunc('hour', start_time at time zone 'America/Santiago'), 'DD HH24') as hora,
       count(*) as corridas,
       count(*) filter (where status <> 'succeeded') as fallidas,
       round((percentile_cont(0.5) within group (
         order by extract(epoch from end_time - start_time)))::numeric, 2) as p50_s
  from cron.job_run_details
 where start_time > now() - interval '44 hours'
 group by 1, date_trunc('hour', start_time at time zone 'America/Santiago')
 order by date_trunc('hour', start_time at time zone 'America/Santiago');
```

Ese día: sano hasta las 16:00 (p50 0,04 s, cero fallas), 183 de 502 fallidas
entre las 18:00 y las 19:00 con p50 de 6,96 s.

**Quién fue.** `just db-logs` lee los registros alojados (puerta de entrada,
Postgres, PostgREST, funciones); el conector de Supabase no siempre está en
la sesión. Dos consultas bastaron:

```bash
just db-logs --since 6h --sql "SELECT toStartOfHour(timestamp) AS h, source, count() AS n FROM logs GROUP BY h, source ORDER BY h, source"
just db-logs --since 3h --sql "SELECT substring(event_message, 1, 100) AS msg, count() AS n FROM logs WHERE source = 'postgrest_logs' GROUP BY msg ORDER BY n DESC LIMIT 20"
```

PostgREST escribió 4.973 líneas en una hora (150 es lo normal): 3.359
«canceling statement due to statement timeout», casi todas de
`get_public_product_page_v2` pedido por la tienda. La puerta de entrada sólo
ve al servidor de la tienda; quién le pedía a la tienda está en el registro
de Cloud Run, por agente:

```bash
gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="storefront-html" AND logName:"run.googleapis.com%2Frequests" AND timestamp>="2026-12-03T20:40:00Z" AND timestamp<="2026-12-03T22:45:00Z"' \
  --project project-vinabike --limit 40000 \
  --format='csv[no-heading,separator="\t"](timestamp,httpRequest.status,httpRequest.latency,httpRequest.requestUrl,httpRequest.userAgent)'
```

Un rastreador (`crwl/0.1`) pidió las 1.391 fichas a dos por segundo en horario
de taller. La base se atrasó, cada lectura se cortó a los 3 s de `anon`, el
rastreador repitió cada ficha hasta ocho veces y el servidor siguió mandando:
4.133 pedidos en 96 minutos, 3.202 de 4.608 respuestas de la tienda en 503 y
262 corridas de pg_cron sin partir. El mismo recorrido el 27 de noviembre, de
madrugada, tomó doce minutos con tres errores: la ficha costaba lo mismo
(~200 ms de base); lo que cambió fue que cayó encima del día del taller.

**Después del atasco, mirar qué guardados del taller fallaron.** Las lecturas
se repiten solas; un guardado que falló a las 18:30 puede no haberse repetido
nunca, y nadie avisa. Los registros de la puerta de entrada dicen cuáles:

```bash
just db-logs --from 2026-12-03T20:50:00Z --to 2026-12-03T22:45:00Z --sql "SELECT log_attributes['request.method'] AS method, log_attributes['request.path'] AS path, countIf(toInt32OrZero(toString(log_attributes['response.status_code'])) >= 500) AS failed, countIf(toInt32OrZero(toString(log_attributes['response.status_code'])) < 400) AS ok FROM logs WHERE source = 'edge_logs' AND log_attributes['request.method'] IN ('POST','PATCH','PUT','DELETE') AND log_attributes['request.path'] NOT LIKE '%/rpc/get_%' AND log_attributes['request.path'] NOT LIKE '%/rpc/claim_%' GROUP BY method, path HAVING failed > 0 ORDER BY failed DESC LIMIT 25"
```

Ese día: cinco intentos de pasar un trabajo a cobro
(`convert_mechanic_job_to_billable`) y cuatro de actualizar una factura
(`PATCH sales_invoices`, ninguno pasó) entre las 18:14 y las 18:59, y 49
estados de mensajes de WhatsApp sin registrar. Con eso se mira la base: una
factura había quedado en borrador con su saldo completo. Las colas
(`whatsapp_outbox`, `transactional_email_outbox`, `workshop_customer_notices`)
no perdieron nada: lo que entra ahí sale cuando la base vuelve. Un cobro a
medias no se completa desde aquí —no se sabe con qué pagó el cliente—: se le
dice al dueño con el número del documento.

**Lo que quedó hecho.** El servidor de la tienda deja de mandarle trabajo a
una base que no puede (`DatabaseStrain` y `MachineTurns`,
`services/storefront_html/lib/src/machine_turns.dart`): ver
[rendimiento](../wiki/sitio-web/paginas/rendimiento.md).

**Antes de hablar de una máquina más grande, se busca el desperdicio
(dueño, 2026-12-03).** La primera salida que se le propuso fue subir a Small
(~US$5 netos al mes). Su respuesta: «somos solo un negocio chico… y estamos
agotando los servicios a cada rato, y teniendo que pagar más plata, ¿tú
crees que somos millonarios?». Tenía razón: el desperdicio estaba, y salió
en una hora de mirar. Paga US$25 más IVA (el plan, con la Micro incluida; se
lee en `GET /v1/projects/<ref>/billing/addons`) y el aviso no es un cobro.
Lo que se encontró y se arregló esa noche, sin costo:

- **La memoria propia de Postgres no cabía en la máquina.** `shared_buffers`
  venía en 256 MB (el valor de Supabase para Micro) y los programas de
  Supabase ocupan cerca de la mitad de los 904 MB: de la memoria compartida
  sólo 87 MB estaban en RAM (`node_memory_Shmem_bytes`); el resto, en swap.
  Un «acierto de caché» de Postgres era entonces una lectura de disco, y por
  eso `pg_stat_database` decía 99,999 % desde memoria mientras el disco del
  sistema leía 603 GB. Quedó en 128 MB:

  ```bash
  scripts/supabase_cli.sh postgres-config get --project-ref <ref> --experimental
  scripts/supabase_cli.sh postgres-config update --project-ref <ref> --config shared_buffers=128MB --experimental
  ```

  Reinicia la base (1 minuto y medio ese día, de 21:21:27 a 21:23:00; la
  tienda respondió a las 21:23:21) y **el reinicio borra
  `pg_stat_statements`**: la lista de qué consume la base se guarda antes.
  Es una decisión del dueño por el corte, no por plata. Se deshace con
  `postgres-config delete --config shared_buffers`. Cambiar el tamaño de la
  máquina obliga a revisar este ajuste: un valor propio manda sobre el que
  Supabase calcula.
- **Una tarea de cada 30 minutos gastaba 18 s de base para guardar menos de
  diez filas.** La lectura del catálogo de un proveedor manda sus 10.852
  productos en tandas de 3.000, y `apply_supplier_catalog_feed_rows_v1`
  tardaba ~4,6 s por tanda: cruzaba dos CTE (`incoming` y `before`) cuatro
  veces, y entre dos CTE Postgres no tiene índice ni estadísticas, así que
  las recorría una contra la otra: cuatro bucles de 3.000 × 3.000. Con
  `explain analyze` del cuerpo de sólo lectura, 6,8 s, el 97 % en esos
  bucles; el trabajo real, 0,17 s. `20261204004000` pone cada fila una vez al
  lado de la guardada (un `left join` a la tabla por su llave) y lee de ahí
  lo nuevo, el stock, el precio y el contenido. Ensayada en sólo lectura
  contra la forma vieja sobre 3.007 filas reales con cambios inventados
  (mismos conjuntos) y con sus 54 pruebas en local antes y después.
  Su pgTAP no corre en la copia de la forma de producción
  (`vault.create_secret` no existe ahí y la prueba aborta en su línea 26,
  con o sin el cambio); se corrió en local aplicando antes la migración que
  crea el feed. Esa copia tardó 8 minutos y mandó ~170 MB a swap al partir:
  en esta máquina es carga real, no un trámite.
  En vivo: la lectura de las 21:19 gastó 16,7 s de base en sus cuatro
  tandas y la de las 21:49, ya con el cambio, 1,4 s (la corrida entera, de
  19,8 a 4,3 s).

**Cómo se busca el desperdicio.** Tres listas, y las tres antes de reiniciar
o de opinar sobre capacidad:

1. **El tiempo de base lo dice la base**: `extensions.pg_stat_statements` por
   `total_exec_time` (sin el texto de las sentencias que nombren secretos). Una
   sentencia con pocos usos y muchos segundos cada una (188 al día a 4,5 s) es
   un defecto; una barata con miles de usos es un reloj que pregunta de más.
2. **Los errores que se repiten**: el registro de Postgres agrupado por
   mensaje (más abajo). Un error que vuelve cada pocos segundos es trabajo
   botado y, casi siempre, un dato que no se está guardando.
3. **El tiempo por llamada de la API** (`origin_time` del registro de la puerta
   de entrada) sirve para ver qué pide quién y cada cuánto, **no** para medir
   la base:

```bash
just db-logs --from <ISO> --to <ISO> --sql "SELECT log_attributes['request.path'] AS path, count() AS calls, round(quantile(0.5)(toFloat64OrZero(toString(log_attributes['response.origin_time'])))) AS p50_ms, round(sum(toFloat64OrZero(toString(log_attributes['response.origin_time']))) / 1000) AS total_s FROM logs WHERE source = 'edge_logs' AND log_attributes['request.path'] LIKE '/rest/v1/%' GROUP BY path ORDER BY total_s DESC LIMIT 22"
```

**`origin_time` no es tiempo de base (corregido el 2026-12-03, esa misma
noche).** La primera lista de desperdicio de ese día se ordenó por
`origin_time` y puso `email_accounts` (887 s al día) y `user_profiles`
(844 s) entre lo más caro, con 300 a 560 ms por lectura de tablas de cinco
filas. Medidas por dentro (`explain (analyze)` como `authenticated`, con
`set local role` y `request.jwt.claims`): 0,05 ms. Tampoco aparecían en
`pg_stat_statements`. `origin_time` cuenta desde el punto de Cloudflare por
donde entró el pedido hasta São Paulo, y esas lecturas las hace una Edge
Function que la app invoca y que corre lejos de la base: cada una paga el
viaje (200 ms con la conexión abierta, 600 a 700 la primera). Las mismas
tablas leídas por las tareas que dispara `pg_cron` —que corren al lado de la
base— tardan 17 ms. Antes de «arreglar» una lectura lenta se mira quién la
hace (`request.headers.user_agent` y `x_client_info`: `Dart` es la app,
`Deno` una Edge Function) y cuánto tarda **dentro**. Casi se reescriben
reglas de acceso que no gastaban nada.

Lo que la base gasta de verdad, por `pg_stat_statements` (2026-12-04: 3 h 51
min de noche, con tres ERP abiertos y el taller cerrado; la primera lectura,
de 63 minutos, daba el mismo orden):

| Qué | Parte del tiempo de base | Cada llamada | El defecto |
|---|---|---|---|
| Realtime leyendo los cambios (`postgres_changes`: 21 tablas, 26 suscripciones en 14 servicios de la app) | 35 % | 12 ms y 3.000 bloques, 96 veces por minuto, pase algo o no | La app escucha tablas enteras con el mecanismo que sondea el WAL. El reemplazo existe desde el 2026-09-16 (`TenantBroadcastListener` y `realtime.send`) y sólo lo usan mensajería, avisos y la proyección financiera. **Pendiente**: es cambio de la app |
| `mail_counts_v2`, el número de «Correo» del menú: cada 3 minutos por ERP abierto, cada minuto con la pantalla del correo | 14 % | 0,46 s y 24.000 bloques | Calculaba el estado de cada correo tres veces, para todos, leyendo la fila entera. **Arreglado** ese día (abajo) |
| No leídos del chat, la bandeja y sus últimos mensajes (`conversation_unread_counts`, `inbox_latest_messages_v1`, `inbox_conversations_v1`): cada ~2 minutos por ERP | 12 % | 138 + 111 + 17 ms | El permiso se decidía conversación por conversación después de haberlo decidido por taller, y contar recorría mensajes de toda la tabla. **Arreglado** ese día (abajo) |
| La ficha de producto de la tienda (`get_public_product_page_v2`) | 10 % | 0,23 s y 19.000 bloques | Cada visita recalcula la ficha y planifica cuatro veces 36 kB de SQL (abajo). **Pendiente** |
| Las tareas de `pg_cron` de cada minuto | 8 % entre todas | 20 a 72 ms y 700 a 2.000 bloques | Varias recorren su tabla para concluir que no hay nada que hacer. **Pendiente** |
| `database_strain_watch_v1`, el aviso propio | 2 % | 423 ms | Recorría su historial entero en cada pasada: error del día anterior. **Arreglado** (abajo) |

Todo junto es el 6 % de un núcleo: **a esta base no le falta procesador, le
falta memoria**, y cada una de esas lecturas es memoria que entra y sale.

**Es un mismo vicio en seis partes: preguntar todo de nuevo cada minuto y
recorrer todo para responder.** El dueño, 2026-12-04: «si identificáis ese
tipo de cosas, no hagáis un workaround… no hagas un plan B para seguir
haciendo que esa misma base mal implementada funcione de otra forma, como un
parche nomás… hay que arreglarlas desde la raíz». Lo que se encuentre en esa
lista se
arregla en su dueño —la función, la tabla o el mecanismo que lo hace caro—;
no se le pone encima un caché, un «cada más minutos», un límite ni una
máquina más grande. Una defensa (el turno de los rastreadores, el aviso al
teléfono) se reporta como defensa, aparte de los arreglos.

**El número de «Correo» (`20261204040000`).** El medio segundo no estaba donde
parecía. Medido por partes con `explain (analyze, buffers)`:

- calcular el estado de los 744 correos de la ventana, una vez: ~120 ms;
- pero el contador lo pedía en una subconsulta `lateral` y lo usaba en tres
  cuentas, y Postgres mete esa subconsulta en cada uso: **tres cálculos por
  correo**, 2.232 por llamada;
- 627 de los 744 no pueden pedir nada (promociones, avisos, pedidos,
  despachos) y eso lo dice su tipo, sin calcular;
- la regla de las listas y el armado de cada fila recibían el correo entero,
  y para pasar una fila Postgres trae también su texto y su índice de
  búsqueda (la tabla pesa 16 MB; sin ellos, 1,4 MB);
- cada correo de transferencia recorría los 1.151 pagos del taller buscando
  su monto.

Ahora el tipo del correo dice si puede pedir algo (`mail_can_ask_internal`, la
misma pregunta con que decide `mail_message_state_internal`), el estado se
calcula una vez y sólo cuando decide una lista
(`mail_state_matters_internal`), las reglas reciben los campos que miran, el
armado recibe el id, y el pago se busca por un índice. La regla del dueño no
cambió: el estado nunca se guarda, se calcula del registro.
Medido en producción antes y después, como una cuenta de personal:

| Lectura | Antes | Después |
|---|---|---|
| `mail_counts_v2` (el número del menú) | 461 ms y 24.000 bloques | 47 a 53 ms y 1.830 bloques |
| `mail_inbox_v2('today')` (la lista, 41 correos) | calculaba 400 estados y traía 400 correos enteros | 114 ms y 3.084 bloques |
| `mail_morning_summary_v1` | el estado de los 45 días completos | 49 ms y 1.195 bloques |

Y las respuestas son las mismas: el contador, el de cada casilla, nueve
listas (hoy, esperando, archivados, bandeja, por espacio y buscando), 60
detalles, los correos de 26 registros, el resumen de la mañana y el estado de
los 927 correos, guardados antes y comparados después, sin una diferencia
(la bandeja cambia sólo el orden entre correos de la misma hora, que ahora
desempata por id). Las doce pruebas del correo —245 comprobaciones— pasan
sobre la forma de producción; la nueva
(`supabase/tests/mail_reads_only_what_can_ask.sql`) arma el «camino largo»
—el estado de todos y la regla como estaba escrita— y exige el mismo
resultado, y cuenta las lecturas por la llave: una o dos por correo que puede
pedir algo, ninguna por los demás.

Lo que queda del contador son los correos de transferencia: 20 en la ventana,
1,6 ms cada uno, dos tercios del total. Es comparar el nombre de quien
transfirió con el del cliente de cada pago del mismo monto
(`mail_names_match_internal`), y Postgres 17 planifica de nuevo una función
SQL con `from` cada vez que otra consulta la llama. No se tocó: 50 ms cada
tres minutos no es lo que le pesa a esta base.

**El número de «Correo», otra vez: el estado se guarda con sus escrituras
(`20261209234100`, R-08, 2026-12-09).** Cinco días después seguía siendo el
tercer consumidor, el 6,2 % (8.387 llamadas a 82,6 ms). De 150 ms del cuerpo,
148 eran calcular el estado de 61 correos en cada llamada (2,4 ms cada uno;
las 18 transferencias, 41 ms), y la app preguntaba cada 3 minutos porque un
pago o una compra cambian ese estado sin tocar el correo y nadie avisaba.
Ahora el estado de cada correo que puede pedir algo se guarda
(`mail_message_states`): quien escribe sólo anota qué quedó viejo
(`mail_message_states_pending`), el trabajador `mail_states` de la pasada de
cada minuto lo recalcula con la misma regla, y lo anotado se calcula en el
momento mientras tanto. Medido en un ensayo sobre producción (`begin …
rollback`), como una cuenta del taller:

| Lectura | Antes | Después |
|---|---|---|
| `mail_counts_v2` | 44,8 ms y 1.810 bloques (57,8 la primera) | 11,3 ms y 1.299 bloques |
| Su cuerpo (los estados y las cuentas) | 150 ms y 4.641 bloques | 5,4 ms y 924 bloques |
| `mail_inbox_v2('today')` | 107 ms | 75 ms (el resto es lo que se muestra, que se sigue calculando) |

Las 11 lecturas que compara la migración (el número de todas las casillas y
de cada una, «Para hoy» de cada casilla y de todas, «Esperando», la bandeja,
los archivados, el resumen de la mañana y el estado de los 955 correos)
respondieron igual antes y después. Se aplicó el 2026-12-10 a las 03:40; en
vivo, el número midió de 11,4 a 12,9 ms y 1.298 bloques, y la bandeja de
«Para hoy», 76 ms. Lo que enseñó:

- **Un estado que lee otras tablas se guarda sólo con la lista entera de
  quién lo cambia**: 20 disparadores en 10 tablas (el correo y su hilo, las
  casillas, pagos, pedidos web, facturas y su cliente, nombres de clientes,
  compras, gastos, RUT de proveedores, cartolas). Lo que falte en la lista
  queda viejo sin que nadie lo note: por eso el trabajador recalcula todo una
  vez al día y anota en `work_runs` cuántos difirieron (`drift`), y la prueba
  exige `drift` 0 después de una escritura de cada tabla.
- **Una anotación de «quedó viejo» corre también al restaurar.** La prueba
  38 de `supplier_relationship_foundation.sql` pide que todo disparador
  UPDATE de `purchase_invoices` lleve en su WHEN
  `supplier_foundation_invoice_rehydrate_is_active`, para que la
  restauración en el lugar no dispare escritores derivados (inventario,
  asientos). El de `mail_states` no lo lleva a propósito, igual que
  `table_changes_broadcast_update` y `work_wake_update`: sólo anota qué
  recalcular, y saltarlo dejaría viejo el estado del correo después de
  restaurar. Esa prueba ya fallaba sin él (el camino antiguo de
  restauración, R-34): quien la arregle exime los disparadores que sólo
  avisan o anotan.
- **Lo que depende de la hora no se guarda.** «Vencido» se calcula al leer;
  el conteo dice cuándo cambia sólo por el reloj (`changes_at`, contado desde
  `as_of`, la hora de la base).
- **Anotar no espera a nadie.** Una fila por escritura, sin llave única: un
  `on conflict` sobre la misma llave hace esperar a la transacción de al lado
  hasta que confirme, y dos pagos a la vez se habrían esperado. Tampoco se
  recuerda lo ya anotado en la transacción: si el trabajador corre en ella
  (la pasada de cada minuto escribe), la primera anotación ya se borró.
- **Una función SQL con una subconsulta no se incrusta** (`hasSubLinks`):
  pasar la lectura de listas de plpgsql a SQL no ahorró nada (12 ms igual).
- **Un dato «roto» de una prueba puede no romper nada.** Un monto que no es
  número sólo falla si el plan llega a evaluar el `::numeric`, y el plan
  filtró antes por fecha: la prueba esperaba un error que no ocurrió. El
  camino de error se prueba reemplazando un momento una regla por una que
  falla, y devolviéndola (como `work_wakeups.sql`).

**La bandeja del chat (`20261204050000`).** Mismo método: el cuerpo de cada
lectura bajo `explain (analyze, buffers)`, como una cuenta de personal y con
las 123 conversaciones del taller.

- De los 134 ms de los no leídos, 92 eran preguntar el permiso: la función
  ya calcula una vez los talleres donde la cuenta es personal
  (`staff_tenants`), y después llamaba a `messaging_can_access_conversation`
  o a `messaging_can_read_conversation_messages` por cada conversación, que
  vuelven a buscar el taller, el perfil y la conversación (~0,5 ms cada una,
  200 lecturas de `tenants` por llamada). En los últimos mensajes, 59 de 70.
- Los otros 41 ms eran contar: «después de la marca por número, **o** por
  fecha si no hay número» no puede entrar por el índice de cada conversación,
  y por cada una leía los ~900 mensajes posteriores de todas.
- Los tres últimos mensajes se sacaban ordenando la conversación entera.

Para el personal y una conversación de atención de su taller, esas funciones
exigen exactamente lo que `staff_tenants` ya comprobó, así que no se les
pregunta; a todos los demás (un chat interno, un cliente en su conversación)
se les sigue preguntando con las mismas funciones. Los no leídos se cuentan
por la marca que la conversación tiene, cada una con su índice, y los últimos
mensajes tienen un índice en el orden en que se piden. Las reglas de acceso y
las políticas no se tocaron.

| Lectura | Antes | Después |
|---|---|---|
| No leídos (`inbox_unread_counts_v1`) | 134 ms y 3.000 bloques | 6 ms y 432 bloques |
| Últimos mensajes de las 123 conversaciones | 70 a 111 ms y 3.600 bloques | 6 ms y 792 bloques |

Una regla de acceso se cambia con la prueba puesta del lado de quien podría
ver de más: se guardó, para cada una de las 17 cuentas que existen (personal,
personal apagado, clientes del portal) y una que no existe, una huella de lo
que responden los no leídos y los últimos mensajes de **todas** las
conversaciones —también las que esa cuenta no puede ver—, antes y después:
18 de 18 idénticas. La prueba nueva
(`supabase/tests/inbox_reads_decide_staff_access_once.sql`) guarda las dos
funciones como estaban y exige la misma respuesta para personal, personal
apagado, otro taller, un taller apagado, un cliente participante, un cliente
que sólo creó la conversación, un cliente metido en la conversación de un
proveedor y una sesión sin cuenta. `messaging_access_hardening` (115) y
`messaging_atomic_commands` (124) pasan sobre la forma de producción.

Cuántas veces se pregunta un permiso se cuenta por las lecturas de una tabla
que sólo tocan las funciones de acceso (`tenants`: 205 antes, 5 después). Las
búsquedas por la llave de `conversations` no sirven: dependen de cómo el
planificador una las tablas, y esa prueba falló una de cada cuatro corridas
hasta cambiarla.

**Cuatro trampas de una función que lee mucho (2026-12-04).**

1. Una subconsulta `lateral` con una función `stable` no se calcula una vez
   por fila: el planificador la mete en cada lugar donde se usa su columna.
   Tres usos son tres llamadas. Se fija con un CTE `materialized`.
   **Lo mismo con un CTE sin `materialized` (2026-12-09, R-39).** Una
   columna calculada en un CTE que se lee en varios CTE siguientes se copia
   en cada uno. La marca sugerida de `catalog_web_items_v1` corría 754
   veces para 205 productos, porque la sugerencia se leía en cuatro lugares.
   **Y dentro de una función SQL, un CTE de una fila se despliega en la
   búsqueda:** `with text_words as (select normalizar(p_text))` volvía a
   normalizar el nombre para cada una de las 178 marcas, 2,1 ms por llamada.
   Con `as materialized`, 0,14 ms. El `explain` de la función no lo
   muestra: se ve en las llamadas de `pg_stat_xact_user_functions`.
2. Pasarle una fila entera a una función (`f(m)`, `m as msg`, `select * into`)
   trae todas sus columnas, también las guardadas aparte (TOAST). A una regla
   se le pasan los campos que mira; a quien arma una respuesta, el id.
3. Una función SQL con `set search_path` (o `security definer`) no se
   incrusta en la consulta que la llama: ~10 µs por llamada. Una regla que
   corre por fila y sólo usa operadores del sistema va sin `set`, nadie de
   afuera la puede ejecutar y quien la llama fija su propio `search_path`.
   **Tampoco se incrusta si un argumento que usa varias veces le llega como
   subconsulta (2026-12-09, R-39).** `catalog_product_web_block_v1(p, (select
   policy.v from policy))` se llamaba 1.863 veces (70 ms). Con la política
   leída antes en una variable de plpgsql, que llega como valor, se incrusta,
   también en el plan genérico.
4. Un `or` entre «lo último, por la llave» y «todo» no puede usar la llave:
   recorre la tabla. Fue el error del aviso propio (`20261204021000`): 3.158
   bloques por pasada, 423 ms de promedio y hasta 2 s cuando esos 22 MB
   estaban en swap; con el piso elegido antes de leer (`20261204030000`), 797
   bloques y 2 ms. Y fue lo que hacía lento contar los no leídos del
   chat: «por número o por fecha» se parte en dos lecturas, cada una con su
   índice.

**Cuánto lee una función se prueba con los contadores de la transacción**,
que no piden privilegios: `pg_stat_get_xact_numscans('<índice>'::regclass)`
antes y después dice cuántas veces se fue por esa llave, y
`pg_stat_xact_all_tables` da `seq_tup_read` e `idx_tup_fetch`.
**`track_functions` sí se puede (corregido el 2026-12-09):** por defecto es
`none` y `postgres` no es superusuario, pero `set local track_functions =
'all'` funciona en una lectura de `query.sh production`, como dice «Medir una
función en producción sin dejar rastro». Con eso,
`pg_stat_xact_user_functions` da las llamadas y el tiempo de cada función
anidada, también las SQL que no se incrustan. En un archivo de
verificación va todo en **una** sentencia (CTE `materialized` encadenados:
antes, llamada, después, para que el orden sea ése); un bloque
`do $$ begin … end $$` lo rechaza el lector de sólo lectura («cannot manage
transactions») **después** de que la migración ya se aplicó, y el despliegue
queda sin sello hasta corregir el archivo y repetir el mismo comando.

**Antes de cambiar una lectura, se guarda lo que responde.** Para el correo se
guardaron el contador, cada lista, 60 detalles y el estado de los 927 correos
como una cuenta de personal (`set_config('request.jwt.claims', …, true)` en un
CTE `materialized`, en la misma sentencia de sólo lectura), y se compararon
con los de después. Con `--format json` el archivo va envuelto en un `select`:
tiene que ser una sola sentencia, sin `;` final.

**Los errores que se repiten: el registro de Postgres agrupado por mensaje
(2026-12-03).** Buscando el desperdicio apareció lo que ninguna otra lista
mostraba:

```bash
just db-logs --since 24h --sql "SELECT log_attributes['parsed.user_name'] AS usuario, substring(replaceRegexpAll(event_message, '[0-9]+', 'N'), 1, 95) AS msg, count() AS n, min(timestamp) AS primera, max(timestamp) AS ultima FROM logs WHERE source = 'postgres_logs' AND log_attributes['parsed.error_severity'] IN ('ERROR', 'FATAL', 'PANIC') GROUP BY usuario, msg ORDER BY n DESC LIMIT 30"
```

Los del usuario `postgres` son las consultas de los agentes; los de
`authenticator` son la aplicación. Ese día había dos, y los dos eran avisos
de WhatsApp que rebotaban con un 400: el webhook le contesta 500 a Meta
cuando algo no se guardó, y **Meta lo reintenta durante siete días**, así que
un error fijo se vuelve una tormenta (876 intentos por hora esa noche, 3.488
en el día). Uno era el «leído» de toda conversación ligada a un trabajo, roto
desde marzo; el otro, cada mensaje entrante de un contacto cuyo número estaba
en dos fichas de cliente, que nunca había entrado al chat. Causas y arreglo
en `docs/architecture/whatsapp-outbox.md`, «Lo que Meta nos avisa siempre
queda guardado». Al minuto de desplegar `20261204013000`, cero fallas y los
«leído» atrasados entrando solos con los reintentos.

La lección de método: **después de un atasco, y en toda búsqueda de
desperdicio, se agrupa el registro de errores**. Un 400 que se repite no
aparece en `pg_stat_statements` (falla rápido), ni en los tiempos de la API
(es barato), ni en la app (nadie mira un check azul que no llega).

**El aviso propio (2026-12-03).** La base avisa al teléfono de los
administradores cuando sus tareas programadas empiezan a partir tarde:
`database_strain_watch_v1`, cada cinco minutos, y el push `DATABASE_STRAIN`
(`docs/NOTIFICATION_IMPLEMENTATION.md` §1.8). Aquella tarde habría sonado a
las 18:02; el correo de Supabase llegó a las 19:35. La misma regla sirve
después para saber cuándo empezó y terminó un atasco:

```bash
just db-query production "select public.database_strain_reading_internal('2026-12-03 21:02:00+00')"
```

**El tamaño de la máquina** sigue siendo decisión del dueño y no se propone
mientras quede algo de esa lista sin revisar: Small son 2 GB y el doble de
ritmo base de disco por ~US$15 al mes contra ~US$10.

**La ficha de la tienda: leer un producto pasaba por el buscador
(2026-12-04, `20261204060000` y `20261204070000`).** La ficha le costaba a la
base 220 ms de promedio y 19.000 bloques (932 fichas en una noche: el 14 % de
todo su tiempo, lo más caro de la tienda). No era el tamaño del catálogo. Eran
cuatro cosas mal armadas, y cada una se arregló en su dueña:

- **Una sola sentencia hacía de catálogo y de buscador.** Toda lectura
  pública —la ficha, los relacionados, «va con», las tallas de un modelo, el
  carrito, los listados— pasaba por
  `get_public_products_without_inventory_reservations`, 37 kB de SQL hechos
  para buscar. Postgres 17 planifica una función SQL en cada llamada: traer UN
  producto por su id costaba 25 ms de plan y 8 ms de preparar una búsqueda que
  no ocurría; leerlo, menos de 1 ms. La ficha la llamaba nueve veces. Ahora
  hay una dueña de «qué se puede mostrar»
  (`catalog_public_eligible_products_internal_v1`), una de «cómo se ve cada
  producto» (`catalog_public_product_rows_internal_v1`), el buscador sólo
  responde cuáles y con qué puntaje
  (`catalog_public_search_hits_internal_v1`), y el listado decide si hay
  búsqueda: sin palabras no la llama.
- **La lectura pública volvía a leer todos los productos.**
  `get_public_products` unía cada fila con `products` para saber si era pack o
  servicio, con un plan que recorría la tabla entera en cada llamada. Ahora
  esos dos datos vienen en la fila del listado. Un producto por id: 2 pasadas
  por la tabla → 0; 35 ms → 4,5 ms la primera vez en una conexión y 0,3 ms
  después.
- **«Relacionados» calculaba para todos lo que usa en pocos.** Tres lecturas
  del nombre (medida, ancho de cadena, «de niño») para los 563 productos
  ofrecidos, en cada ficha: 42 de sus 70 ms. El arreglo del 2026-11-21 había
  bajado cuántos productos se miraban; la causa era que el primer paso de la
  consulta se guardaba completo en memoria con todo calculado, y que cada
  llamada a esas funciones costaba una consulta (trampas 7 y 8 de abajo).
- **«Va con» armaba todos los neumáticos y cámaras antes de mirar el
  producto**: 18 ms en la ficha de una cadena. Ahora parte de la ficha técnica
  del producto, por su llave.

Medido después, como `anon`: la ficha 310–347 ms → 62–105 ms en una conexión
ya usada (185 ms la primera ficha de una conexión nueva, que antes eran 347);
relacionados 70–95 → 40 ms; «va con» 18–20 → 0,4 ms (7 ms un neumático).
Queda: relacionados todavía une cinco tablas para cada producto ofrecido
(11 ms) y pide la ficha técnica de sus 18 candidatos (11 ms), y la ficha
técnica del producto se valida entera en cada visita
(`spec_validate_draft_internal_v1`, 11–25 ms).

**Cómo se comprobó que nada cambió** (el método, para la próxima lectura que
se parta):

1. *En la copia*, un pgTAP que guarda los textos que estaban vivos como
   funciones temporales y compara fila por fila y en orden cada caso
   (`catalog_read_without_search.sql`: 68 listados y búsquedas × 2, 20
   lecturas con stock × 4 reglas del sitio).
2. *En producción, antes de desplegar, sólo leyendo*: la función viva contra
   el texto nuevo escrito en línea, con las dueñas metidas a mano donde el
   planificador las mete. 28 listados y 25 búsquedas reales, 0 filas
   distintas. Así un dato raro del catálogo real (12 nombres repetidos, SKU
   con espacios y minúsculas) aparece antes de publicar.
3. *Huellas* de 29 lecturas públicas reales (17 fichas, listados con filtros,
   vitrina, carrito) tomadas dos veces antes —para saber que son estables— y
   una después.
4. *Después de desplegar*, en una misma sentencia, el texto antiguo en línea
   contra la función nueva: un mismo instante de la base, así una venta en el
   medio no inventa una diferencia. 126 lecturas, 8.937 filas, 0 distintas; y
   los 291 neumáticos y cámaras y 115 productos para relacionados.

Un `--format json` envuelve la consulta como `to_jsonb(result)`: una columna
propia llamada `result` devuelve esa columna y no la fila.

**Seis trampas más de integrar funciones (2026-12-04, la ficha).** Siguen la
numeración de las cuatro de arriba.

5. Una función SQL que sí se integra **deja de integrarse según el
   argumento**: si un parámetro se usa más de una vez y lo que se le pasa es
   una subconsulta (o algo caro), el planificador la llama como función.
   `catalog_product_web_block_v1(p, (select catalog_web_policy_v1(…)))` corrió
   por fila, con la fila entera: 84 ms para 1.854 productos y, en frío, 358
   bloques de TOAST leídos del disco (1 s). El ajuste se lee una vez a una
   variable de plpgsql o a una columna de un CTE, y se pasa eso.
6. Una función `immutable` cuyo cuerpo llama a una `stable` no se integra, y
   `array_to_string` es `stable`. No avisa: se ve en
   `explain (verbose)`, donde una función integrada no aparece por su nombre.
7. Una función escalar con `FROM` tampoco se integra. Si necesita un mismo
   resultado dos veces, plpgsql lo guarda en una variable: 17,6 → 6,4 µs por
   llamada en la misma máquina, contra escribir dos copias de una expresión
   regular.
8. Un CTE que se guarda (`materialized`, o cualquiera que se lee dos veces)
   **calcula toda su lista de columnas para todas sus filas**, también las
   que después usan diez. Con `not materialized` cada expresión se calcula
   donde se usa. Fue lo que escondía el costo de «relacionados».
9. plpgsql guarda el plan de cada sentencia en la conexión; SQL no (hasta
   Postgres 18). Pasar una lectura caliente a plpgsql es envolver su misma
   sentencia en `return query`, con `#variable_conflict use_column` (las
   columnas de `returns table` son variables ahí) y los tipos exactos: plpgsql
   no convierte como lo hace una función SQL. La primera llamada de una
   conexión paga los planes; PostgREST reutiliza las suyas.
   **La ficha misma seguía en SQL (2026-12-19, R-132):** ella, su ficha
   técnica, seis ayudantes y las tres de las ofertas de lo agotado. Esta
   trampa estaba escrita hacía 15 días y nadie había vuelto sobre las que ya
   existían. `supabase/tests/public_reads_keep_their_plans.sql` nombra las que
   la tienda pide en cada visita y falla si una vuelve a SQL antes de
   Postgres 18: una lectura nueva de la ficha se agrega ahí.
10. Una función SQL **de conjunto** sin `SET`, `STRICT` ni `SECURITY DEFINER`
    se integra como una vista con parámetros: el planificador ve las tablas y
    usa sus llaves. Así una regla tiene una sola dueña y dos lectores, sin
    guardar nada. Se prueba mirando el plan (ningún «Function Scan»), y en una
    tabla del tamaño de una real: con las 18 filas de un fixture cualquier
    plan cuesta lo mismo y el planificador elige cualquier índice. Se llena
    (2.000 filas, `analyze`) antes de afirmar por dónde lee.

**Las tareas de cada minuto: una conexión nueva paga por cada tabla que nombra
(2026-12-04).** pg_cron abre una conexión nueva para cada corrida
(`cron.use_background_workers = off`), y una conexión nueva no sabe nada: antes
de leer una sola fila carga del catálogo cada tabla, índice, operador y
función que la sentencia nombra. Ese es el costo de una tarea que «no hace
nada», y se mide en bloques:

| Tarea de cada minuto (605 corridas desde el reinicio) | ms | bloques |
|---|---|---|
| `catalog_search_documents_refresh_v1` | 75,7 | 2.220 |
| `process_workshop_customer_notices_v1` | 59,6 | 1.994 |
| `process_supplier_order_dispatches_v1` | 40,7 | 2.232 |
| `invoke_transactional_email_worker` | 27,7 | 754 |
| `recover_whatsapp_outbox_v1` | 23,0 | 930 |
| `invoke_mercadopago_preference_worker` | 21,2 | 707 |
| `invoke_storefront_publication_dispatcher` | 11,9 | 341 |
| `dispatch_whatsapp_outbox_v1` | 6,6 | 236 |

Unos 30 µs por bloque, casi 270 ms y 9.400 bloques por minuto entre las ocho,
con todas las colas vacías. La vara, medida en la copia de la forma de
producción con una sesión nueva por llamada (`docker exec … psql -c "explain
(analyze, buffers) select public.<función>()"`): una función vacía, 12
bloques; preguntarle a una tabla chica si tiene filas, 151; borrar de ella,
172; planear un `with … delete … returning` con `array_agg(distinct …)`, 365.
La copia da los mismos bloques que producción (`dispatch_whatsapp_outbox_v1`
237 contra 236; `recover_whatsapp_outbox_v1` 919 contra 930), así que el costo
en frío de una tarea se conoce **antes** de desplegarla.

- **El buscador (`20261204080000`).** La tarea comparaba la huella de los
  1.530 productos listados con sus 1.637 documentos para saber, casi siempre,
  que nada cambió. Quien sabe que un documento quedó viejo es la escritura que
  cambió lo que lee, así que ahora lo anota: `catalog_search_documents_pending`
  recibe una fila cuando un producto listado se crea, entra a la tienda o
  cambia su huella (`catalog_search_source_md5_v1` sigue siendo la única
  definición de «lo que el documento lee»), y cuando un documento se borra, lo
  borre quien lo borre (un dato de la ficha, el vocabulario, una plantilla, una
  migración). La pasada de cada minuto pregunta primero si hay anotaciones
  —plpgsql planea cada sentencia la primera vez que la corre, así que el resto
  no cuesta nada en un minuto vacío— y rehace sólo esos. Medido en la copia:
  de 1.114 bloques a 209 en frío; en producción, de 75,7 ms y 2.220 bloques
  por pasada a 7,6 ms y 212. La comparación de todo quedó como **defensa**, una vez
  cada noche (`catalog_search_documents_reconcile_v1`, 04:23 de Chile): cubre
  lo escrito con los disparadores apagados y un cambio en cómo se arma el
  documento. Antes el rehacer diario caía 24 h después de la última vez que se
  olvidó todo, a la hora que fuera.
- **Una lista de pendientes no lleva llave única.** Con una, quien anota
  (`insert … on conflict do nothing`) espera a la tarea cuando ésta acaba de
  tomar esa misma fila, y la tarea espera a quien anota cuando va a guardar el
  documento que el otro acaba de borrar: cada uno tiene la fila que el otro
  necesita. Sin llave, quien escribe sólo agrega y nunca espera; la tarea
  agrupa las repetidas. Dos anotaciones del mismo producto son una
  reconstrucción.
- **Un disparador no decide en su `WHEN` con funciones internas.** El `WHEN` lo
  evalúa quien escribe, no el dueño de la función: con
  `catalog_search_source_md5_v1` cerrada al personal, guardar un producto
  habría fallado por permisos. La comparación va dentro de la función del
  disparador, que es `security definer`.
- **Medir la tarea por `scripts/db/query.sh` engaña cinco veces.** Entra por
  el pooler, cuyas conexiones al servidor ya tienen el catálogo cargado: las
  dos sentencias de la tarea vieja dieron 16 ms ahí y 76 en la corrida real.
  Tampoco sirve `pg_stat_statements` para ver adentro
  (`pg_stat_statements.track = top`: las sentencias de una función no
  aparecen). Lo que sí dice la verdad: las duraciones de
  `cron.job_run_details` por percentil y los bloques en frío de la copia.
- **Una compuerta por tarea no paga.** Preguntar a cada cola antes de
  despertar a su programa cuesta lo mismo que despertarlo: cinco tablas son
  unos 600 bloques, y `invoke_transactional_email_worker` gasta 754. Además
  cada programa hace más de una cosa por llamada, y una compuerta escrita
  mirando sólo la cola deja la otra sin correr: el de correos toma tres colas
  (`claim_transactional_email_outbox_for_tenant`,
  `claim_customer_quote_messages_v1`, `claim_workshop_customer_notices_v1`) y
  cada media hora le pregunta a Meta por las plantillas; el de Mercado Pago
  vence preferencias (el paso a `expired` ocurre dentro del `claim`) y cierra
  los pedidos sin pagar. El 2026-12-04 a las 07:40 las cinco colas tenían cero
  filas sin terminar y los dos programas se despertaban igual, 1.440 veces al
  día cada uno; el de publicación de la tienda no tiene destino activo y
  también se pregunta cada minuto.
- **Las otras siete, de una vez (`20261204100000`).** Compartían el defecto:
  cada una abría su conexión para preguntarle a sus tablas si había trabajo.
  Quien lo sabe es la escritura que lo crea, o un reloj que una pasada
  anterior ya leyó (un arriendo que vence, un reintento, el horario de
  atención, la hora de envío de un proveedor). Ahora lo dicen:
  `work_wakeups` recibe una fila «este trabajador tiene algo que mirar, a
  esta hora», y **una sola tarea por minuto** (`run_due_work_v1`, cron
  `vinabike_due_work`) lee esa lista. Un minuto sin nada vencido lee la
  lista y nada más: 215 bloques y una conexión, contra 7.400 y siete.
  - **Las pasadas no cambiaron; cambió cuándo corren.** Mientras a un
    trabajador le quede algo sin terminar se le llama cada minuto, como
    antes; cuando no, nadie pregunta. Después de cada llamada se le pregunta
    cuándo necesita mirar otra vez (`<trabajador>_next_due_internal`, que
    repite las condiciones de su pasada o de su `claim`) y eso también va a
    la lista. Quien cambie una condición de una pasada cambia su reloj.
  - **Los siete trabajadores** son las ramas de `work_run_internal`: el
    buscador, la cola de WhatsApp (recuperar y despachar), los avisos del
    taller, los pedidos a proveedor, y quienes llaman a los programas de
    correos, Mercado Pago y publicación de la tienda. El de correos se llama
    además cada media hora, porque le pregunta a Meta por las plantillas; el
    de publicación, cada minuto mientras su destino esté encendido (hoy
    apagado: nadie pregunta).
  - **Quién avisa** está en una sola lista dentro de la migración: 44
    disparadores en 25 tablas, por fila y después de la escritura, con una
    condición sobre columnas de la fila. Por fila a propósito: una sentencia
    que no cambia ninguna fila no dice nada, así que una pasada que no
    encuentra qué actualizar no se despierta sola (un disparador por
    sentencia se dispara igual con cero filas y la dejaba corriendo cada
    minuto). La condición no llama funciones: la evalúa quien escribe.
  - **Un trabajador que falla no frena a los otros.** Cada uno corre en su
    bloque: lo suyo se deshace, el error queda en `work_runs` y se le vuelve
    a llamar al minuto siguiente. Los dos que actúan como una persona
    (`supplier_orders`, `workshop_notices`: ponen los claims de la sesión)
    van al final, para que nadie corra con lo que dejan.
  - **La defensa, y es defensa:** cada cinco minutos `work_heartbeat_v1`
    despierta a los siete diga lo que diga la lista. Si esa llamada encuentra
    trabajo vencido que nadie había anunciado, la corrida queda en
    `work_runs` con `unannounced = true`: es un aviso que falta en la lista de
    disparadores y se arregla ahí, no es el mecanismo funcionando. Esa pasada
    cuesta lo que costaban las siete juntas, una vez cada cinco minutos; se
    espacia cuando pasen días sin ningún `unannounced`.
  - **La defensa no reemplaza al reloj (`20261204120000`).** La primera
    mañana apareció un `unannounced` que no lo era. Después de cada llamada
    la pasada anota el reloj del trabajador, salvo que ya haya un aviso
    anterior en la lista; «un aviso anterior» contaba también los de la
    defensa. A las 11:03 la defensa escribió los suyos mientras la pasada de
    ese minuto corría los avisos del taller: la pasada vio uno, no anotó el
    reloj (11:03:25), y la llamada de las 11:04 llegó sólo con la defensa,
    encontró el aviso vencido, lo mandó y quedó registrada como «trabajo que
    nadie anunció». El mensaje salió en el mismo minuto en que habría salido;
    lo que se dañó fue el registro que dice si falta un aviso, y se habría
    repetido cada vez que coincidieran. Ahora un aviso de la defensa nunca
    vuelve innecesario el del reloj: cuando coinciden, la llamada lleva los
    dos y se registra como lo que es. La fila de `workshop_notices` del
    2026-12-04 11:04 con `sources = {heartbeat}` es ese caso y se dejó como
    quedó escrita. La regla que deja: **una defensa nunca ocupa el lugar del
    mecanismo que vigila**, o deja de poder decir si el mecanismo falla.
  - **Medido la primera mañana (10:17–11:17, taller abierto):** 60 corridas,
    ninguna fallida; la mitad de los minutos cuesta 11 ms y el promedio es de
    46 ms porque las llamadas con trabajo de verdad (un mensaje que sale, un
    aviso del taller) cuestan entre 60 y 400 ms. Antes eran unos 195 ms
    todos los minutos, hubiera o no trabajo.
  - **Una cola nueva no trae una tarea de cada minuto.** Se suma como
    trabajador: su rama en `work_run_internal`, su reloj, sus avisos, y su
    nombre en `work_workers_internal`. El read-back exige que
    `vinabike_due_work` sea la única tarea con horario `* * * * *`.
  - **Desde el 2026-12-23 también `web_transfers`** (`20261223330000`): el pedido web que nadie confirmó.
  - **Ya son once** (2026-12-14): se sumaron `mail_states`,
    `problem_reports_cloud`, `chat_after_hours` y `product_photos` (las copias
    de fotos que quedaron a medias, `20261214234000`). `work_wakeups.sql` los
    contaba a mano y llevaba seis días en rojo sin que nadie lo viera: ahora
    cuenta con `work_workers_internal()`, y trae la tabla `net._http_response`
    que la copia de la forma de producción no tiene.
  - **Un trabajador con reloj diario deja su aviso después de la defensa
    (2026-12-09).** `mail_states` (el estado guardado del correo,
    `20261209234100`) revisa todo a las 05:00 de Chile: después de cada
    pasada queda su `rearm` para esa hora, así que «nadie a quien llamar»
    cuenta a los demás (`supabase/tests/work_wakeups.sql`). Son ocho.
  - **Para mirar cómo va:** `select worker, ran_at, sources, outcome, error,
    next_due_at, unannounced from public.work_runs order by id desc` (guarda
    14 días; una defensa que no encuentra nada no escribe) y
    `public.work_wakeups` (quién espera y hasta cuándo).
  - **La alarma de «base lenta» juzga con menos corridas.** Contaba los
    arranques de las tareas de los últimos diez minutos y pedía veinte para
    opinar: con siete tareas por minuto eran ochenta, ahora son unas
    veinticuatro y hubo ventanas de diecisiete. Pide quince. Repasada sobre
    la semana guardada (2.114 ventanas, sólo con las tareas que quedan)
    suena en las mismas 19 que antes.
  - **Trampas que costaron.** Un `where` con varias condiciones no promete
    el orden: `jsonb_typeof(v) = 'number' and (v #>> '{}')::numeric > 0`
    puede convertir primero y fallar con un `true`; va en un `case`. Probar
    un disparador con filas sembradas sin llaves foráneas: `set local
    session_replication_role = replica` duerme todos los disparadores y
    `alter table … enable always trigger <el propio>` despierta sólo el que
    se prueba (`supabase/tests/work_wakeups.sql`). Una columna `NOT NULL`
    con `default clock_timestamp()` hace que «todavía sin terminar» no
    exista: `mechanic_job_creations.completed_at` nace puesta, y el aviso
    mira `job_id`.

**Realtime: lo que cuesta es preguntar, no los cambios (2026-12-04).**
`realtime.list_changes` era el 35,5 % del tiempo de la base desde el reinicio:
54.620 llamadas, 96 por minuto, 11 ms y 3.004 bloques cada una, de noche, con
el taller cerrado y sin una fila escrita en 20 de las 21 tablas publicadas.
Mientras exista **una** suscripción a `postgres_changes`, Realtime lee la
ranura de replicación y la vista `pg_publication_tables` en cada vuelta (2,5
ms y 547 bloques por lectura: 21 tablas, 580 columnas). No depende de cuánto
cambie la base ni de cuántas suscripciones haya: tres equipos con el ERP
abierto mantenían 30, sobre 12 tablas, y se vuelven a suscribir cada media
hora.

- **Quién está suscrito se lee en `realtime.subscription`** (tabla, filtro,
  `claims->>'sub'`). Su `created_at` es `timestamp` sin zona, en UTC: pasarlo
  por `at time zone 'America/Santiago'` lo corre tres horas hacia adelante.
  Cuando esa tabla queda vacía, Realtime deja de preguntar.
- **Mover la mitad no sirve.** El costo es por vuelta, no por tabla: sacar
  unas suscripciones deja el 35 % igual. Sólo cuenta llegar a cero en todos
  los equipos conectados.
- **El arreglo (`20261204090000`).** Cada tabla que la app muestra en vivo
  avisa ella misma «cambió esta fila»: `broadcast_table_changes()`, por
  sentencia y con tablas de transición, manda un mensaje por sentencia y por
  tienda a `table-changes:<tenant_id>` con la tabla, la operación, cuántas
  filas y, hasta 50, su id y las columnas de ruta que nombra el disparador.
  Más de 50 filas dice sólo cuántas y quien escucha recarga. Es el mecanismo
  que `20260916010000` ya usaba para la bandeja y las notificaciones, una
  sola función para veinte tablas.
- **Nunca viaja contenido.** Unirse al tema prueba que se es de la tienda, no
  que se puede ver cada fila: la app vuelve a leer la fila por PostgREST, con
  la RLS de quien mira, antes de mostrar nada.
- **Quien entra sin perfil de tienda tiene su propio tema.** El portal del
  trabajador no tiene fila en `user_profiles` (`user_tenant_id()` le da nulo)
  y no puede unirse al tema de la tienda. Una columna de ruta escrita
  `user:<columna>` manda además el aviso a `my-table-changes:<user_id>`; la
  política deja entrar a cada quien sólo al suyo.
- **La función no puede romper una escritura.** Nombra sólo `id` y
  `tenant_id`, que las veinte tablas tienen (la migración lo comprueba al
  instalar, no en la primera escritura); una columna de ruta se lee por
  nombre del JSON de la fila, así que una que se borre después da nulo, y
  `realtime.send` se traga sus propios errores. Medido en la copia: +40 µs
  por sentencia; 27 pruebas que escriben en esas tablas dan lo mismo antes y
  después.
- **Las tablas siguen publicadas.** Las versiones de la app que todavía se
  suscriben a `postgres_changes` siguen funcionando. Vaciar la publicación es
  un paso aparte, cuando `realtime.subscription` muestre que ningún equipo del
  ERP queda en el camino antiguo; el chat del cliente de la tienda (mensajes,
  reacciones, conversaciones, participantes) se queda en él porque el cliente
  tampoco tiene perfil de tienda.
- **La copia de la forma de producción no trae el esquema `realtime`.** Una
  prueba de avisos pone ahí un `realtime.send` que guarda lo enviado
  (`supabase/tests/table_changes_broadcast.sql`); el de verdad agrega un `id`
  al mensaje, así que se comparan claves y no el mensaje entero.
- **Lo que se mandó mientras nadie escuchaba se puede preguntar
  (`20261204110000`).** Broadcast no repite, pero Realtime guarda tres días
  lo que la base le pidió mandar en `realtime.messages` (por día, con el
  índice `messages_replay_index` sobre tema y hora para los mensajes privados
  de Broadcast). `table_changes_since_v1(p_since)` devuelve lo enviado desde
  ese momento a los dos temas de quien pregunta —el de su tienda y el
  propio, derivados de su sesión, nunca de un argumento—: tabla, operación e
  ids, sin el sobre de Realtime. Mira dos minutos hacia atrás (un mensaje se
  sella al escribirse y se ve al confirmar su transacción), dice
  `complete = false` si pasan de 500 o si se pregunta por más de un día, y
  con `p_since` nulo sólo dice la hora de la base. Existe porque los sockets
  aquí se cortan (uno cada 51 segundos el 2026-10-31; cada hora en una app
  en segundo plano, cuando vence su token) y releer veinte listas en cada
  vuelta habría sido un gasto nuevo. `inserted_at` es `timestamp` sin zona
  en UTC: se compara con `p_since at time zone 'UTC'`.

**Trampas de las herramientas.**
- El punto de registros es ClickHouse desde la migración de Supabase
  (`logs.all` responde 410): una tabla `logs`, la columna `source`, campos
  anidados como `log_attributes['request.path']` (texto: se convierten con
  `toInt32OrZero(toString(...))`), `SELECT *` rechazado y ventana de 24 horas
  como mucho. El script lo dice en su encabezado.
- En el registro de Cloud Run, `httpRequest.remoteIp` es el proxy de Google
  (Hosting reenvía a Cloud Run), no el visitante: Googlebot, Meta y el
  rastreador salían todos de las mismas redes. No sirve para identificar ni
  limitar por dirección.
- La sesión del panel de Supabase en Chrome puede estar vencida: el
  diagnóstico no depende de él.
- Con la base ahogada, cada consulta de diagnóstico es carga: primero las
  vistas de estadísticas (`pg_stat_io`, `pg_stat_activity`, `cron`) y los
  registros, que no pasan por la base; nunca un recorrido de la tienda.

## Rápido en la base y lento en la app: sesiones nuevas (2026-12-04)

**Aplicado el 2026-12-04 a las 16:02 con el sí del dueño: `pool=5 idle=60`.
Arregló una parte y desmintió la otra.**

Lo que cambió, medido diez minutos después (801 pedidos, ningún error; el
reinicio costó un solo 503, tres segundos después del cambio, en un sondeo de
la tienda):

- La app quedó con cinco sesiones en la base, las mismas de hace diez
  minutos, en vez de veinte que se renovaban doce veces por minuto.
- Lo que pide un servidor que está al lado de la base bajó: el sello de la
  tienda de 32 a 18 ms y la ficha de producto de 159 a 87 ms (mediana en la
  puerta de entrada). Eso es lo que costaba la sesión nueva.

Lo que **no** cambió: las lecturas que hace el ERP. `user_profiles`
196 → 212 ms, `email_accounts` 216 → 192, `erp_notifications` 205 → 192,
`messages` 193 → 188 (todos los equipos mezclados). Con las sesiones ya
tibias siguen en unos 190 ms, así que ese tiempo no era la sesión nueva.

**El error de lectura, para no repetirlo.** La tabla de abajo compara dos
relojes de la misma lectura, y de ahí salió «0,1 ms en la base, 374 ms en la
app: es la sesión en frío». La comparación mezclaba dos cosas:

- El reloj de la puerta de entrada (`response.origin_time`) cuenta desde el
  punto donde entró el pedido hasta que el origen responde. Un pedido del
  taller entra por Chile y el origen está en São Paulo; uno de la tienda o de
  una función entra al lado. Dos rutas no se comparan sin saber quién las
  pide.
- `mail_mailboxes` (22 ms) parecía la prueba de la sesión tibia. Es rápida
  porque la pide la sincronización de correo, que corre junto a la base.

**Dónde se iban los 190 ms: en el viaje (medido el mismo día, 16:30).** El
mismo pedido, separado por la puerta de entrada de Cloudflare
(`request.cf.colo`), tres horas:

| Pedido | Al lado de la base (GRU) | Taller, Chile (SCL) | Un equipo lejos de la región |
| --- | --- | --- | --- |
| `messages` | 19 ms | 84 ms | 211 ms |
| `mechanic_jobs` | — | 75 ms | 203 ms |
| `erp_notifications` | — | 96 ms | 223 ms |
| `user_profiles` | 21 ms | — | 346 ms (una función, ver abajo) |
| `email_accounts` | 28 ms | — | 250 ms (una función) |

La base y su API responden en unos 20 ms. Lo demás es la distancia entre
donde entra el pedido y São Paulo: unos 60 ms desde Chile, unos 180 desde un
equipo lejos de la región. Las cifras de arriba («`user_profiles` 196 → 212 ms») eran la
mezcla de los tres, dominada por un equipo lejano; los dos equipos del taller
pagan menos de la mitad. Un pedido suelto desde ese equipo lejano, por una
conexión ya abierta, tardó 245–255 ms al primer byte con
`x-envoy-upstream-service-time: 3`: tres milisegundos en el origen.

Tres cosas que salen de ahí:

- **São Paulo es la región más cercana a Chile.** No hay nada que mover; el
  costo es **por viaje**, así que lo que se arregla es cuántos viajes hace
  una pantalla o un guardado (ver «Un cambio, un aviso» y
  `docs/architecture/async-data-loading-contract.md`).
- **Una función corre cerca de quien la llama, no cerca de la base.** Las
  Edge Functions que dispara un equipo lejano salen de la región de ese
  equipo y pagan el viaje completo por **cada** lectura que hacen a la base:
  ésas eran las de `user_profiles` y `email_accounts` a 250–350 ms. Una
  función que hace varias lecturas seguidas las multiplica.
- **Lo que mide un agente desde su equipo es la experiencia de ese equipo.**
  Antes de decir que algo es lento «en la puerta de entrada» se separa por
  entrada y se cuentan los equipos:

```bash
just db-logs --since 3h --file scripts/db/log_queries/api_latency_by_entry.sql
just db-logs --since 6h --file scripts/db/log_queries/erp_requests_ranked.sql
```

**Si de repente todo tarda, primero se mira si es el servidor o el camino**
(2026-12-28):

```bash
just db-logs --since 6h --file scripts/db/log_queries/api_latency_by_hour.sql
```

Cuando el servidor está lento, todas las entradas se ponen lentas a la vez. Ese día
sólo Seattle (`SEA`, el computador del dueño): desde las 14:30 de Chile la mitad de sus
pedidos pasó de 0,4 a 2,9 segundos, uno de cada cien tardaba 29 y algunos volvían con un
525, mientras el taller (`SCL`) seguía en 0,15 y las funciones (`GRU`) en 0,02. No había
aviso en la página de estado de Supabase ni en la de Cloudflare. Eso no se arregla en el
ERP, y medir la app desde ese computador en ese rato no dice nada de cómo está la app.

`erp_requests_ranked.sql` dice qué pide la app y cuánto: ese día (2026-12-04) el 42 % eran lecturas del
chat, el 23 % el tablero del taller releyéndose y el 12 % sondeo de fondo. El
chat se mide de nuevo con la 1.0.72 instalada: hasta la 1.0.71 cada aviso
recargaba la bandeja entera por el error del sobre.

| Lectura | Dentro de la base (`pg_stat_statements`) | En la puerta de entrada (`just db-logs`) |
| --- | --- | --- |
| `user_profiles` | 0,1 ms | 374 ms |
| `email_accounts` | 0,2 ms | 261 ms |
| `erp_notifications` | 2,3 ms | 226 ms |
| `employees` | 10,8 ms | 170 ms |
| `mechanic_job_supply_attention_v1` | 10,7 ms | 261 ms |
| `mail_mailboxes` | 0,4 ms | 22 ms |

**La causa.** El programa que atiende a la app (PostgREST, el «Data API»)
guarda un grupo de conexiones a la base. Está en automático, que en esta
máquina son 20, y una conexión ociosa se bota a los 30 segundos. Con unos 0,6
pedidos por segundo repartidos entre 20, a cada una le toca su turno más tarde
que eso: en 338 segundos pasaron 90 sesiones distintas, **12 nuevas por
minuto**, y de las que alcanzaron a cerrarse el 57 % sirvió para un solo
pedido. Una sesión nueva vuelve a leer del catálogo todo lo que nombra lo que
corre, en un esquema de 441 tablas, 1.845 funciones y 769 políticas; una sola
llamada a `get_public_product_page_v2` deja 8,6 MB en la sesión que la corrió
(de 2,1 a 12,2 MB, medido con `pg_backend_memory_contexts`). Es el mismo
defecto de las tareas de cada minuto —abrir una sesión para hacer poco—, y
ésas eran siete por minuto.

Esto sí quedó comprobado al aplicar el ajuste: con cinco conexiones no se
abren sesiones nuevas y lo que se pide desde al lado de la base tarda la
mitad.

**Cómo se mira.**

```bash
just db-api-pool               # los cuatro números del grupo de conexiones
bash scripts/db/query.sh production --file supabase/manual_checks/diagnostics/data_api_connections.sql
```

El segundo se corre varias veces con segundos de diferencia: `abiertas` se
queda en 20 mientras `mas_vieja_s` casi nunca pasa de un par de minutos. El
registro de Postgres no anota las conexiones nuevas (`log_connections`
apagado), así que la cuenta sale de muestrear `pg_stat_activity`.

**El arreglo.** Menos conexiones, usadas más seguido, se mantienen tibias:
`pool=5 idle=60` (la API de Supabase no deja pasar de 60 segundos de ociosa).
Con 0,6 pedidos por segundo a cada una de cinco le toca cada 8 segundos. Lo
que hay que seguir mirando, contra los números de arriba: la espera en la
puerta de entrada de `user_profiles` y `email_accounts`, las sesiones nuevas
por minuto, y los 5xx y los pedidos sobre 3 segundos por hora (ese día cero y
cero): con cinco conexiones una ráfaga hace fila, y un pedido que espera más
de 10 segundos una conexión recibe un 504. Si aparece uno, el número sube
(`pool=8`) antes de volver a automático.

```bash
VINABIKE_DB_WRITE_CONFIRM=production scripts/db/data_api_pool.sh --set pool=5 idle=60
```

El programa se reinicia para tomar el cambio (pueden fallar pedidos unos
segundos; ese día fue uno). `auto` devuelve un número al valor del proveedor.

**Lo que no está medido.** Cuánta de la memoria de la máquina se debe a esto.
La máquina no entrega la memoria por proceso: de los 904 MB, a las 11:30 había
370 MB de memoria privada en uso y unos 350 más en swap, con 38 sesiones de
Postgres abiertas (21 de PostgREST, 7 de Realtime). No se afirma que el grupo
de conexiones sea la causa del swap; sí que cada sesión nueva es trabajo y
memoria que se piden de nuevo.

**La otra mitad está en quién pregunta.** De unos 6.900 pedidos en tres
horas, un tercio es trabajo de fondo que nadie pidió en ese momento —apps
abiertas y tareas programadas preguntando solas—: `email_accounts` cada 23
segundos, `user_profiles` cada 34, y cada minuto `mail_counts_v2`,
`employees` y `get_checked_in_employees`. Y un cambio en un trabajo del
taller eran 162 pedidos en cinco segundos a las 11:25 (50 a
`mechanic_job_supply_attention_v1`, 36 a `mechanic_job_service_warranty_view`,
24 a `get_mechanic_job_time_metrics`). Esas ráfagas son las que abren las 20
conexiones de una vez.

Separado esa tarde:

- **`email_accounts` y `user_profiles` las leen las funciones del correo.**
  Cada ERP abierto con una cuenta de correo llama a `zoho-oauth` y
  `gmail-oauth` cada minuto y medio (124 y 123 veces en tres horas desde un
  solo equipo), y cada llamada lee esas dos tablas. Desde un equipo lejos de
  la región la función corre lejos de la base y tarda 1,5 a 2 segundos.
- **El tablero no pide «por trabajo y por aspecto».** Pide por lotes de 100
  ids, pero relee de más: cada aviso relee su trabajo entero, y el equipo
  que guarda bota la lista completa y la baja de nuevo. Está desarmado en
  «Un cambio, un aviso».

## Un cambio, un aviso: la fila que una transacción escribe varias veces (2026-12-04)

**Medido la primera tarde con el ERP escuchando los avisos de la base.** Un
guardado de un trabajo del taller (`save_mechanic_job_lines_v1`: un pedido,
una transacción de 455 ms) mandó diez avisos en 213 ms: seis «cambió este
trabajo» y cuatro «cambió esta bici del trabajo», de un trabajo y una bici.
Un mensaje de WhatsApp mandó doce, diez de ellos «cambió esta conversación».
En seis horas:

| Tema | Tabla | Avisos | Filas distintas | Avisos por fila |
| --- | --- | --- | --- | --- |
| `messaging` | `conversations` | 336 | 9 | 37,3 |
| `messaging` | `messages` | 183 | 68 | 2,7 |
| `financial-projections` | asientos | 148 | 69 | 2,1 |
| `table-changes` | `mechanic_jobs` | 99 | 9 | 11,0 |
| `financial-projections` | cuentas | 55 | 5 | 11,0 |
| `table-changes` | `sales_invoices` | 43 | 5 | 8,6 |

Cada aviso es una sentencia que volvió a escribir la misma fila, y cada ERP
abierto respondía a cada uno releyendo la fila con sus proyecciones (tres o
cuatro pedidos): un equipo que sólo miraba leyó un mismo trabajo 42 veces en
veinte segundos.

**La causa.** Los avisos salen por sentencia (o por fila escrita), y un
comando escribe la misma fila varias veces. Realtime entrega lo que mandó una
transacción cuando confirma, todo junto, y quien escucha lee la fila como
quedó: el segundo aviso igual no dice nada que el primero no haya dicho.

**El arreglo (`20261204130000`).** Los que avisan preguntan antes a
`notice_repeats_in_transaction_internal(clave, firma)`, que recuerda durante
la transacción el **último** aviso mandado sobre cada fila y responde si éste
es el mismo:

- `update`, `update`, `update` de una fila → un aviso;
- `insert`, `update` → los dos (hay quien escucha sólo los cambios);
- `insert`, `delete`, `insert` del mismo id → los tres: se guarda el último
  aviso, no un conjunto, así que una fila que vuelve se dice de nuevo.

Cada uno arma su clave y su firma:

| Quién avisa | Clave | Firma |
| --- | --- | --- |
| `broadcast_table_changes` (por sentencia) | tema, tabla y las filas que nombra (o `*` si son más de 50) | la operación |
| `broadcast_messaging_change` | tema, tabla e id de la fila | el aviso entero: un «entregado» después de un «enviado» es otro aviso |
| `broadcast_financial_projection_change` | tema, tabla e id de la fila | la operación |

Las notificaciones del ERP llevan la fila misma y quedan como estaban.

La memoria es un ajuste local de la transacción (`vinabike.notices_sent`):
termina con ella, y un `savepoint` que se deshace deshace el aviso y su
memoria juntos, así que lo recordado es exactamente lo que se va a entregar.
Guarda 200 filas; una transacción que toca más avisa el resto cada vez, como
antes. No puede romper una escritura: sólo hace operaciones de texto que no
tienen caso de falla, y un argumento nulo responde «no es repetido».

**Quien agregue un aviso nuevo** pregunta a la misma función antes de
`realtime.send`. Lo exige `test/unit/table_changes_broadcast_contract_test.dart`
para los tres de hoy y lo comprueba el read-back
(`supabase/manual_checks/verification/20261204130000_…`).

**Una tabla que avisa y la pantalla que la escucha se suben juntas.** La misma prueba falla si la
base avisa de una tabla que nadie escucha. El 2026-12-29 se subió la base sola y frenó una
publicación. En la app la tabla va con su nombre escrito en `TenantTableChanges.instance.listen`:
dentro de un `for` la prueba no la ve.

**Cómo se mira.**

```bash
bash scripts/db/query.sh production --file supabase/manual_checks/diagnostics/notices_per_row.sql
```

**Trampas que costaron una respuesta equivocada cada una.**

- **`xmin` no es la transacción.** `realtime.send` inserta dentro de su
  propio bloque de excepción, así que cada mensaje de `realtime.messages`
  lleva el id de una subtransacción distinta. Contar `xmin` distintos dio
  «un aviso por transacción» para todas las tablas, que era falso.
- **`inserted_at` es `clock_timestamp()`**, no el inicio de la transacción:
  los mensajes de una misma transacción difieren en milisegundos. Lo que los
  delata es la separación: milisegundos entre ellos, decenas entre dos
  pedidos.
- **Un pgTAP es una sola transacción.** Dos escrituras iguales sobre la misma
  fila en la misma prueba ahora dan un aviso. Lo que el fin de la transacción
  vacía solo se vacía a mano entre secciones:
  `select set_config('vinabike.notices_sent', '', true);`.
- **La copia de la forma de producción no trae `realtime`.** Las dos pruebas
  que leen `realtime.messages` (`realtime_broadcast_notifications`,
  `financial_projection_realtime`) se corrieron ahí con una tabla y un
  `realtime.send` de la misma forma que los de verdad, aplicados con
  `--apply` antes de la migración: mismos resultados antes y después.

**Lo que esto no arregla, y sigue.**

- Menos avisos no es una sola lectura: el aviso del trabajo y el de su
  factura siguen siendo dos. La app junta las lecturas de una misma fila
  (`KeyedCoalescedReads`, desde la versión siguiente a la 1.0.72;
  `docs/architecture/async-data-loading-contract.md`).
- El equipo que **guardaba** releía el tablero entero: los 664 trabajos, las
  575 bicis y las 614 bicis de trabajos (2,3 MB de JSON) para enterarse de lo
  que le pasó a uno; sólo 20 trabajos estaban activos ese día. Desde la
  versión siguiente a la 1.0.72 `_afterJobLineWrite` relee ese trabajo y sus
  bicis (`docs/architecture/async-data-loading-contract.md`). Sigue igual al
  **crear** un trabajo, y las listas todavía vencen cada 5 minutos y se bajan
  enteras.
- Un guardado rehace la memoria de la bici desde la app con unos 20 pedidos
  seguidos (`_clearDerivedBikeMemoryForJob` y lo que sigue): 2 a 3 segundos
  desde el taller, y sin transacción. Va a un solo comando del servidor.
- Un comando escribe la misma fila seis veces (cada una con sus
  disparadores). Aquí se deja de avisar seis veces; escribirla una es un
  cambio del comando.
- Las proyecciones financieras avisan por fila: un asiento de 30 líneas son
  30 avisos. Quien escucha sólo usa el tipo; pasarlo a un aviso por
  sentencia es el siguiente paso de ese emisor.
- El chat se mide de nuevo cuando los equipos tengan la 1.0.72: hasta la
  1.0.71 cada aviso recargaba la bandeja entera por el error del sobre.
