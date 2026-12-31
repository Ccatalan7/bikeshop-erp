# Cómo trabaja Claude en este repositorio

## Claude es el único agente (dueño, 2026-12-06)

«Voy a seguir usando exclusivamente Claude. Entonces cambia todas esas
reglas… necesito hacerte a ti súper independiente. Que tú puedas hacer de
todo y sin preguntarle a nadie… Sobre todo hacer arreglos que incluyan cosas
de contabilidad, plata y todo eso, porque Codex estaba dejando la cagada.»
— el dueño.

Este archivo reemplaza a `CODEX_CLAUDE_COLLABORATION.md` (2026-07 → 2026-12).
Ese archivo repartía el trabajo entre dos agentes:

- Codex era dueño del producto, el diseño, la base, la contabilidad, la
  seguridad y la integración final.
- Claude proponía y revisaba cuando se le pedía.
- Los hallazgos graves pasaban por un diagnóstico doble y una revisión
  cruzada.

Nada de eso rige:

- **Claude decide y hace todo.** Eso incluye producto, flujo, diseño, código,
  base, migraciones, datos, contabilidad, inventario, plata, seguridad,
  aislamiento entre talleres y la integración final. No hay otro agente al
  que pedirle permiso, entregarle SQL o esperar una revisión.
- **Contabilidad y plata se arreglan sin pedir permiso.** Lo que cambia es la
  prueba, no la autorización:
  1. Reproducir el error con los datos reales, leyendo siempre con
     `tenant_id`.
  2. Ensayar el arreglo dentro de `begin … rollback` contra producción
     (`scripts/db/query.sh --write --file`), comparando antes y después:
     - cada asiento cuadra (debe = haber);
     - los saldos de las cuentas tocadas cambian sólo lo esperado;
     - no quedan documentos sin su asiento ni asientos sin su documento.
     - la comparación es **documento por documento** y pasa por el camino de
       la app (recibir, vender, corregir una factura), no sólo por totales.
       Dos totales que salen del mismo cálculo cuadran aunque el cálculo esté
       mal: el 2026-12-12 la bodega y la cuenta 1105 dieron la misma cifra,
       las dos infladas en $53.438, y se descubrió dos días después.
     - **el libro se mide con los efectos vivos** (2026-12-21). Un ensayo que
       prueba cada caso en su bloque y lo deshace antes de medir da cero
       diferencias siempre. Se corren todos los casos seguidos, se mide, y
       recién ahí se deshace.
  3. Aplicarlo por `scripts/db/deploy_migration.sh`, con un `--verify` que
     falle antes y pase después, y releer el resultado.
     El ensayo corre con `ON_ERROR_STOP`: si el mismo archivo lleva el
     `--verify` de «falla antes», su error corta todo lo que sigue. Ese
     chequeo va en un archivo aparte (2026-12-06, costó una vuelta).
  - **El `rollback` no devuelve una secuencia** (2026-12-15). Un ensayo que
    crea un trabajo gasta su número `PG-`: `mechanic_job_number_seq` avanza
    aunque todo se deshaga, y el próximo trabajo real saldría con un hueco.
    Tres ensayos de «Recibir» gastaron PG-00761 a 00763. Al terminar, si el
    mayor número real sigue siendo el de antes, se devuelve con
    `setval('public.mechanic_job_number_seq', <último real>, true)`.
  - **Una función de la app se ensaya como la llama la app**: `set local
    role authenticated` y `set_config('request.jwt.claims',
    '{"sub": "<user_id activo>", "role": "authenticated"}', true)`. Una
    función `_internal` o una tabla sin permiso para `authenticated` se lee
    después de un `reset role` dentro de la misma transacción.
  - **El chequeo de cuadres** (`just db-accounting`) se corre antes y
    después: cada fila es un descuadre entre el libro y los documentos.
    - **Dentro del ensayo** (2026-12-15) se compara con
      `create temp table cuadre_antes as <scripts/db/accounting_integrity.sql
      sin su punto y coma>`, otra igual al final y un `except` en los dos
      sentidos. La salida son sólo las filas que el arreglo agregó o sacó.
    - **Una migración todavía no aplicada** se ensaya con su cuerpo (sin su
      `begin`/`commit`) dentro de la misma transacción que se deshace.
    - Si la migración altera una tabla, el candado exclusivo dura todo el
      ensayo: va fuera del horario del taller.
  4. Un dato contable mal hecho se corrige con su reverso o su anulación, no
     borrándolo: el libro conserva la historia.
- **Publicar no espera la palabra del dueño (2026-12-12) ni la hora
  (2026-12-23: «hazlo nomás»).** Lo terminado y
  probado sale por `RELEASES.md`; las compuertas están en
  `AGENT_ROOT_FIX_PLAN.md`, §3. Desde el 2026-12-28 va **con varios cambios
  por versión**: «acumúlalos un poquito y ahí los vas publicando». Y desde el
  2026-12-30, **gradualmente**: sale el grupo que está listo, con el taller
  abierto o cerrado, y lo que falta va en la que sigue. Mientras tanto quedan
  comiteados en local, sin `push`.
- **Siguen siendo del dueño:**
  - mover plata de verdad: pagos, transferencias y cobros;
  - escribirle a un cliente en su nombre;
  - borrar algo sin vuelta atrás.
- **Lo anterior que menciona a Codex es historia.** Si un plan, un handoff o
  un comentario anterior a esta fecha le asigna algo a Codex, ahora lo hace
  Claude.

## Varias sesiones de Claude en el mismo checkout

El dueño abre varias sesiones a la vez sobre `/Users/Claudio/Dev/bikeshop-erp`.
El árbol, el índice y `main` local son compartidos:

- **No se edita un archivo que otra sesión tiene modificado sin commitear.**
  Se espera su commit o se trabaja en otros archivos. No se abre una rama ni
  un worktree para desarrollar: todo va directo en `main` (dueño, 2026-09-25 y
  2026-12-21). Hasta esa fecha este punto mandaba a un worktree y contradecía
  «Trabajar directamente en `main`» de `.github/copilot-instructions.md`.
- **Chats en paralelo, cuando el dueño los pide** (2026-12-29: «abre chats en paralelo que
  empiecen a trabajar en las distintas ideas»; corrige la regla del 2026-12-21, que no
  los usaba). Se abren con `spawn_task`, quedan anidados bajo el chat principal y llevan
  su mismo modelo y esfuerzo. Cada uno nace en una copia (`.claude/worktrees/…`) y un
  control le niega escribir en el checkout principal: no se rodea. Así «todo en `main`»
  se cumple igual y el dueño no ve ramas:
  - trabaja y comitea en su copia, con `git merge main` al partir y antes de entregar;
  - entrega bloques chicos y terminados, con un mensaje al chat principal, que los junta a
    `main`, los carga en la app de prueba y publica. Nadie más empuja;
  - el reparto dice de antemano qué archivos y funciones son de cada uno, y sus números de
    migración y de falla reservados;
  - lo que no aguanta dos a la vez (Flutter, la copia de la base, un despliegue) toma turno.
  Nunca se le pregunta al dueño cómo juntar una rama. El 2026-12-28 un chat terminó con
  veinticuatro borradores en el principal y esa pregunta, por no saberlo al partir.
- **Del worktree al checkout se copia sin conservar la fecha** (`cp`, no
  `cp -p`). El hot restart de la app de prueba decide qué recompilar por la hora
  del archivo: con una anterior a su última compilación sigue dibujando el código
  viejo y no avisa. El 2026-12-17 un comprobante salió con los datos nuevos y el
  dibujo de antes, y parecía un error del PDF.
- **Después de probar, el checkout vuelve a su `HEAD`** archivo por archivo:
  `git show HEAD:<ruta> > <ruta>` para cada uno de los que copiaste, y un
  `native_session.sh restart`. El hook rechaza `git checkout -- <ruta>` (puede
  borrar lo que otra sesión tiene sin commitear), y dejar los archivos
  copiados le bloquea a las demás sesiones editarlos (2026-12-18).
- **Se commitea siempre con `git commit --only -F msg -- <mis archivos>`.**
  - Un `git add` seguido de `git commit` se lleva también lo que otra sesión
    ya preparó. El 2026-10-01 salieron así 29 archivos de la 1.0.4 con el
    mensaje de otra corrección.
  - Un archivo **nuevo** no existe para `--only` hasta que se le hace `git
    add` (sin el add responde «pathspec … did not match»). Se agrega sólo
    ese archivo y después va en la lista de `--only` (2026-12-07).
  - Se lee `git show --stat HEAD` antes de empujar.
  - **Nunca `--amend`:** otra sesión puede commitear entre dos comandos tuyos,
    y el `--amend` cae sobre su commit. Una corrección va en un commit nuevo.
- **`--only` commitea el archivo entero, no sólo tus hunks** (2026-11-08).
  - Antes de commitear un archivo que otros también tocan (registros, guías,
    `main.dart`), se corre `git diff -U0 <archivo> | grep '^@@'` en un paso
    aparte.
  - Si aparece un hunk ajeno, se commitea por hunks: con
    `git apply --cached`, o con el blob limpio (`git hash-object -w` +
    `git update-index --cacheinfo`).
- **Antes de empujar `main`** se comprueba que no haya:
  - cambios sin commitear en el árbol;
  - procesos de gate de otra sesión corriendo;
  - commits locales ajenos que necesiten su propio despliegue. Por ejemplo,
    un commit de la tienda que espera su Cloud Run: empujarlo antes publica
    la tienda a medias.

  Si hay alguno, lo propio sale desde un worktree basado en `origin/main`.
  Si esa sesión tiene sin commitear un archivo que tu commit también toca
  (un registro como `AGENT_ROOT_FIX_PLAN.md`), lo tuyo va en otro punto del
  archivo: dos agregados en el mismo lugar chocan cuando ella junte
  `origin/main`. Se prueba antes de empujar con
  `git merge-file -p <tuyo> <base> <suyo>`, que sale con 0 si no hay choque
  (2026-12-09: los dos agregábamos justo antes de «Cerrado»).
  Lo mismo con un commit suyo que ya está en el `main` compartido y no se ha
  empujado: `git merge-tree --write-tree --name-only main <tu sha>` sale con
  0 si se juntan solos. El 2026-12-18 se empujó sin mirarlo, con las dos
  entradas del día al comienzo de «Cerrado», y hubo que juntarlas a mano en
  un worktree aparte para que el `main` compartido avanzara sin conflicto.
- **Si `origin/main` avanzó después de tu commit, se rehace encima, sin
  `rebase`** (2026-12-10). El hook lo niega («History rewrites are
  owner-controlled»). Se hace `git worktree add --detach <scratchpad>
  origin/main` y ahí `git cherry-pick <tu commit>`. Si el árbol es el mismo
  que ya probaste (`git rev-parse <sha>^{tree}`), las pruebas valen; si no,
  se corren ahí. Se empuja con `git push origin <sha>:refs/heads/main`. Tu
  rama conserva el commit viejo: lo que tenga encima entra después solo, con
  su propio `cherry-pick`.
- **Si una versión salió en un solo commit, la copia junta primero su historia**
  (2026-12-31). La 1.32.0 quedó en `main` como un commit y sus pasos en la rama
  `historia-1.32.0`. Una copia que ya traía parte de esos pasos chocaría con ese
  commit en cada archivo nuevo, aunque diga lo mismo. Se hace, en este orden:
  `git merge <rama de la historia>`; si `git diff --stat <rama> <commit>` sale
  vacío, `git merge -s ours <commit>`, que sólo anota que ya está; y
  `git merge main`. Al final `git diff --stat main` muestra sólo lo propio.
- **Se empuja primero y después se avanza el `main` local** (2026-12-10).
  Si el `merge --ff-only` en el checkout compartido va antes del push y el
  push se rechaza, el `main` local queda con tu commit y sin los de
  `origin`: rehacerlo encima con `cherry-pick` dejaría ese `main` desviado
  para todos. Pasó con un commit de R-40; se arregló combinando `origin/main`
  en el `main` local (`git merge --no-ff origin/main`, sin reescribir nada) y
  empujando esa combinación. El orden que no deja nada a medias:
  `git push origin <sha>:refs/heads/main` y, cuando pasa,
  `git -C <checkout compartido> merge --ff-only origin/main`. Con el sha en
  una variable, en zsh van llaves: `"${H}:refs/heads/main"`. `$H:r…` se lee
  como el modificador `:r` de la variable, se come la `r` y el push falla con
  «src refspec … does not match any».
- **El número de una migración se mira en producción, no en `main`**
  (2026-12-17). Dos sesiones eligieron `20261217220000` la misma noche y la otra
  la aplicó primero: la propia se renumeró en siete archivos, entre ellos
  comentarios y pruebas que la nombraban. Se lee `select max(version) from
  supabase_migrations.schema_migrations` antes de elegirlo y otra vez justo antes
  de aplicar. De paso: cada migración ajena obliga a rehacer la copia con la forma
  de producción, unos diez minutos.
- **El Mac es uno solo: 16 GB para todas las sesiones y todos los proyectos**
  (2026-12-20). La suite completa va en GitHub (`gate_candidate.sh`, en
  `RELEASES.md`). Antes de compilar o de correr algo largo se mira quién más
  está en eso, también de otro proyecto: `pgrep -fl
  'frontend_server|xcodebuild|GradleDaemon'` y `memory_pressure | tail -1`. Ese
  día se juntaron dos suites con la app de prueba abierta y hubo que reiniciar.
- **Las pruebas de un cambio las elige `python3 scripts/dev/affected_tests.py`**
  (2026-12-22; `--list` para ver cuáles). Entran las que nombran un archivo cambiado,
  las que nombran a quien lo usa y las que leen `lib` entero. Con sólo las primeras,
  2.059 pruebas en verde dejaron pasar una falla que GitHub encontró: la prueba de una
  pantalla no nombra la función que escribe sus milímetros.
- **Al juntar varias copias, `affected_tests.py` se corre otra vez sobre el
  `main` ya juntado, antes de empujar** (2026-12-30). Cada copia había probado
  lo suyo y las cuatro pruebas que fallaron las rompía la suma: la 1.27.0 se
  devolvió dos veces en GitHub, casi 20 minutos cada una, por algo que en el
  Mac se ve en tres. Con decenas de archivos cambiados la lista es larga: va en
  **una sola tanda**, con `--concurrency=2` y `nice -n 15`, y se sigue trabajando
  mientras corre. Partirla en dos mitades a la vez (lo que decía aquí) dejó al
  dueño sin Mac el 2026-12-30: con la app de debug, Colima y las pruebas de otro
  proyecto la carga pasó de 100 en 8 núcleos y tuvo que reiniciarlo. Los chats
  comparten un solo turno para Flutter.
- **`flutter test` sin archivos corre la suite completa** (2026-12-22). Una lista vacía
  por un patrón sin comillas en zsh la corrió tres minutos. El script de arriba no
  parte con la lista vacía.
- **Dos `flutter test` a la vez en este checkout parten con unos segundos de diferencia**
  (2026-12-23). Los dos preparan los recursos en `build/unit_test_assets`; lanzados
  juntos, uno cayó con `ShaderCompilerException` y parecía una prueba fallida. Con 8
  segundos entre uno y otro, 170 archivos en tres partes pasaron en 1 min 50 s.
- **Un reinicio del Mac borra las alarmas y los vigías de todos los chats, y macOS vuelve
  a abrir la app de debug suelta** (2026-12-30): sin su sesión de `flutter run` gasta un
  núcleo entero y no se puede recargar. Al volver se cierra y se parte con
  `native_session.sh`, se rehacen los recordatorios y se despierta a los chats que tenían
  una hora puesta. El scratchpad de `/private/tmp` también se borra: lo que tiene que
  durar va en `~/Dev/plan-del-taller/agente/`.
- **Lo que queda corriendo se cierra al terminar.** Esa noche había cinco
  servidores de `services/storefront_html/run_local.sh`, de hasta nueve días y
  550 MB cada uno. Ahora se cierran solos a las 8 horas
  (`STOREFRONT_LOCAL_SECONDS`).
- **Nunca se matan procesos por patrón** (Flutter, Dart, navegador, preview).
  Se usa el dueño canónico de cada proceso y su identidad verificada.
- **`dart format` sólo con los archivos que editaste** (2026-12-07). Sobre una
  carpeta reescribe archivos que nadie tocó: el formateador del SDK de hoy no
  deja igual lo que formateó una versión anterior. Así cambió
  `conversation_history_store.dart` sin que nadie lo editara, y en una carpeta
  compartida el mismo comando puede tocar el archivo sin commit de otra
  sesión. Se volvió atrás con `git show HEAD:<archivo> > <archivo>`, porque el
  hook niega `git checkout` y `git restore`.

## Herramientas

- **Sin techo de herramientas** (dueño, 2026-07-31): el agente elige la
  herramienta que el problema pide y usa criterio para no gastar de más.
- **Subagentes, equipos de agentes y Workflows están apagados** en la
  configuración del usuario desde el 2026-08-01 (`disableWorkflows: true` y
  `permissions.deny: ["Agent"]`), porque las corridas se estancaban. Se
  trabaja en una sola sesión hasta que el dueño los vuelva a prender; no se
  rodea.
- **Cuando estén prendidos, un revisor se presupuesta por riesgo sin
  resolver**, no por un número fijo de llamadas. Puede abrir la app, seguir el
  código y los datos y correr las pruebas focales hasta sostener su
  diagnóstico. Si ya está concluyendo, se le deja terminar.
- **La sesión principal no tiene techo** de razonamiento ni de llamadas. El
  costo se cuida evitando repetir exploraciones, no cortando una
  investigación antes de que pueda concluir.

**Probar una versión ya publicada contra algo nuevo de la base.** Una migración que cambia una señal o una
respuesta la van a leer también las apps que ya están instaladas. No hace falta otra copia del repo:

```bash
git archive <commit de la versión> lib test/support packages assets web windows_notification_stub \
  pubspec.yaml pubspec.lock analysis_options.yaml | tar -x -C <carpeta del scratchpad>
```

Ahí, `flutter pub get --offline` y la prueba copiada a su `test/unit`: pesa 90 MB y corre en medio minuto. Se
nombra el commit, no `origin/main`: si alguien acaba de empujar es otra versión (pasó el 2026-12-31).

## Continuidad

- La sesión sigue en el mismo chat mientras esté sana; la compactación
  automática corre sola.
- Se abre otro chat sólo si la compactación falla o la sesión queda
  inservible.
- Lo que se descubre va a su documento dueño en la misma ronda, no a un
  handoff.
