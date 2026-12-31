# Releases

The canonical promotion path is:

```text
commit on main (shared checkout) → git push origin main → integrity gate
→ Production environment → post-deploy smoke
```

Owner decision, 2026-09-25: no feature branches and no pull requests. The
owner's account is a repository admin and `enforce_admins` is off, so a direct
push to `main` bypasses the pull-request requirement; every deploy workflow
still runs `erp-integrity-gate.yml` before publishing. See
`.github/copilot-instructions.md` «Trabajar directamente en `main`».

- `main` is protected and rejects force-pushes/deletion.
- Firebase ERP/store and Windows release workflows consume the merged commit.
- Production jobs use the `Production` GitHub Environment; pull-request previews use `staging`.
- A workflow dispatch is diagnostic or exceptional and must still run its integrity dependency.
- Never deploy a dirty working tree or run direct production upload helpers as a normal release path.
- Record commit SHA, actor, environment, timestamps, checks and rollback reference.
- Web builds publish `release.json` and retained SHA-256 evidence. Promotion is
  successful only when the live Firebase target reports the exact merged commit.
- The ERP production job then runs the read-only inventory/payment/journal/trace
  invariant dashboard. A critical violation fails the release record without
  attempting an automatic data repair.

**A job queued without a runner blocks every later ERP web deploy
(2026-10-06).** `firebase-hosting-merge.yml` shares one concurrency group
(`production-erp-main`, `cancel-in-progress: false`). On 2026-10-05 the
`build_and_deploy` job of `1a8346f0` stayed `queued` on `ubuntu-latest` with
no runner for 18 hours (no annotations, no pending environment approval), and
every later push waited behind it as `pending` with no jobs: the ERP web did
not publish for a day while the store, on its own workflow, did. Check
`gh run list --status queued` when a deploy shows `pending` without jobs, and
cancel the stuck run; the next queued one deploys the latest commit.

**GitHub cancela el build de macOS si no consigue un Mac (2026-11-30).** En
la 1.0.67 el job «Build, verify, and package macOS app» quedó `queued` 24
minutos y salió `cancelled` con la anotación «The job was not acquired by
Runner of type hosted even after multiple attempts» (falta de capacidad de los
`macos-15` arm64). `publish_macos_update.sh` terminó con «Nothing was
published» y el resto del release ya estaba verde: el gate, Android, la web y
la tienda. No hay nada que arreglar en el código. Se vuelve a correr
`bash scripts/publish_macos_update.sh --prepared-state auto` con el checkout
intacto y publica el mismo commit (`macos-v1.0.67-588`). La causa se lee con
`gh api repos/<repo>/check-runs/<job-id>/annotations`; el resumen del
publicador dice sólo «unavailable from GitHub jobs API». Volvió a pasar con la
1.0.110, la 1.0.119 y la 1.0.122, y cada vez hubo que notarlo y correrlo de
nuevo a mano. Desde el 2026-12-16 el publicador lee esa anotación y pide la
misma versión otra vez, hasta cuatro veces; cualquier otra falla sigue
deteniéndose.

**El reintento repite la misma corrida, no la despacha de nuevo
(2026-12-18, 1.0.134).** El reintento del 2026-12-16 volvía a correr el
publicador con `--prepared-state`, y el estado preparado exige que `main`
siga en el commit de la versión. Durante los 15 minutos de cola otra sesión
empujó a `main`, el reintento se negó («The live remote branch no longer
matches the prepared ERP update») y el Mac quedó sin la 1.0.134 con Android y
la web ya afuera. Ahora el publicador hace `gh run rerun <run> --failed`: la
misma corrida, con su commit, sus notas y su revisión ya atados, no depende de
dónde esté `main`. Si un publicador viejo se niega así, se hace a mano ese
mismo `gh run rerun`. No se deja una versión del Mac sin publicar: la próxima
toma de base de notas la versión anterior y su revisión exige que esa base
esté en la última del Mac, así que también se caería.

**La segunda vez se pide una Mac con Intel (2026-12-23).** La 1.10.0 no
consiguió máquina en cuatro intentos, una hora larga: GitHub avisó en la
corrida que le faltaban Mac con chip Apple. Una corrida repetida no puede
cambiar de máquina, así que el publicador despacha otra en `macos-15-intel`,
que arma la misma app para los dos procesadores. Sólo si `main` sigue en el
commit de la versión; si no, repite la de siempre. Probado ese día sin publicar
(corrida 51313669007): 19 minutos, y tampoco había una con Intel al primer
intento. Es otra fila donde esperar, no una máquina segura.

**Android hace lo mismo si lo que falló fue una descarga (2026-12-22).** En la 1.0.151
Maven Central le contestó 429 a GitHub y la compilación paró antes de empezar. El
publicador espera un minuto y repite esa corrida, una sola vez; si vuelve a fallar, o si
la falla es del código, se detiene como siempre. Por qué se quedó sin su copia de las
piezas y cómo se evita: R-166 en `AGENT_ROOT_FIX_PLAN.md`.

**Las publicaciones ya no bajan la historia entera (2026-12-28).** Pesa 1 GB, y
esa noche colgó dos máquinas de GitHub: la de Android, 25 minutos en un paso que
toma 28 segundos, y la revisión de registros, hasta su tope. Con
`filter: blob:none` son 90 MB: vienen todos los commits, y los archivos viejos se
piden cuando hacen falta. Las notas de Android y Mac salieron idénticas en las dos
copias. En Android y Mac el paso se corta a los cuatro minutos y se repite solo,
bajando todo. Si otro paso se pega, se ve con `gh run view <run> --json jobs` (el
que sigue `in_progress`), se cancela la corrida y se lanza de nuevo el publicador:
no alcanzó a publicar nada.

**La compilación de Android bajaba una pieza que a veces llega dañada
(2026-12-16, 1.0.122).** «Publish Android» falló a los cinco minutos con
`Error on ZipFile unknown archive` al instalar el NDK. La imagen nueva de GitHub
(`ubuntu-26.04`) ya no trae el que pide Flutter, así que se baja en cada
compilación, y Gradle se rinde al primer archivo malo. Ahora un paso anterior lo
instala, con tres intentos.

**Una revisión que cae por una prueba que el cambio no toca (2026-12-16,
1.0.119).** «macOS artifact gate» falló en una prueba de los bloques del sitio
con `MissingPluginException … com.llfbandit.app_links/events`, y la misma suite
con el mismo commit pasó al lado. `Supabase.initialize` escucha los enlaces que
abren la app; en una prueba ese plugin no existe y su error llega tarde, a la
prueba que esté corriendo: 116 archivos lo inician. Ahora
`test/flutter_test_config.dart` lo reemplaza antes de cada archivo. Una prueba
que falla sólo en la corrida junta se arregla así, en su causa; volver a correr
hasta que salga verde esconde la próxima.

**La revisión de Windows sólo pasaba con el SDK en caché (2026-12-13,
1.0.102).** «Windows artifact gate» falló dos veces seguidas en «Set up
Flutter» con `setup.sh: line 54: unzip: command not found`, sin que el
commit tocara nada de Windows. El caché del SDK de Flutter se había vencido
(«Cache not found for input keys: flutter-windows-stable-…»), la acción bajó
el zip y lo quiso abrir con `unzip`, que el Git Bash de ese corredor no
trae. Mientras el caché existió nunca se llegó a esa línea, y volver a
correr no sirve: el caché no se guarda si el paso falla. El workflow ahora
instala `unzip` antes si falta. Esa revisión no publica nada: Windows se
publica sólo a mano (`publish_release`), así que la versión llegó igual a
Mac, Android y la web.

**Una descarga cortada de Flutter deja la web sin publicar (2026-12-16, 1.0.124).**
El despliegue del ERP a Firebase falló en «Set up Flutter» con `curl: (56)`: la red del
corredor cortó la descarga del SDK, sin nada malo en el commit. Mac, Android y la tienda
siguen su camino, así que hay que mirar los cuatro. `gh run rerun <run> --failed` la deja
bien; no se prepara otra versión.

**Una prueba de tiempo que mide la primera llamada frena una versión
(2026-12-13, 1.0.104).** La parte 0 del «ERP Integrity Gate» falló en
`ocr_product_identity_matcher_test.dart`: su «p95 por línea bajo 150 ms» con
siete líneas es la más lenta de las siete, y la primera paga la compilación
y las cachés en frío. En un corredor cargado de GitHub dio 151 ms (en local,
~7 ms) y los dos publicadores se negaron, sin que nada se hubiera vuelto
lento. Se siguió el camino de abajo (`gh run rerun <run> --failed`,
`qualify_erp_update.mjs --prepared-state auto --dispatch-only` al intento 2 y
los dos publicadores otra vez) y la prueba ahora hace una vuelta sin medir
antes de medir; el límite sigue igual. Una prueba de tiempo mide en
caliente: el límite cuida el algoritmo, no el arranque de la máquina.

**Una parte de la revisión cortada por tiempo frena Mac y Android aunque
ninguna prueba falle (2026-12-05, 1.0.76).** La parte 0 del «ERP Integrity
Gate» al que se ató la versión pasó de su límite de 45 minutos (las otras
tres tardaron 17, y la misma parte de la revisión de la web, 17 también):
GitHub la canceló con «The job has exceeded the maximum execution time of
45m0s», el run quedó `cancelled` y los dos publicadores se negaron a subir
(«Verify the successful exact-SHA integrity run live»). La web, con su propia
revisión, ya estaba en vivo. No se prepara otra versión: `gh run rerun <run>
--failed` repite sólo la parte cortada como intento 2 del mismo run,
`qualify_erp_update.mjs --prepared-state auto --dispatch-only` ata la versión
a ese intento («attempt 2») y se vuelven a lanzar los dos publicadores con el
mismo `--prepared-state auto`. Antes de ese día el corte no dejaba ni el
nombre de la prueba colgada: el registro `--machine` vivía en un temporal que
se borraba y la cancelación llegaba antes del resumen. Ahora
`run_flutter_test_gate.sh` corre `flutter test` en segundo plano y, al recibir
la señal, imprime «STILL RUNNING: <prueba>» con su archivo y línea
(`test/unit/flutter_test_gate_cancellation_test.dart`). Si vuelve a pasar,
esa prueba es lo que se arregla.

**Una versión está entera cuando terminan todas las tareas de su commit
(2026-12-11, 1.0.95).** `card_thumbnails`, la que hace las copias livianas de
las fotos, cayó al minuto de partir mientras Mac, Android y la tienda salían
en verde. El sitio se veía igual, sólo que pesado, y nada lo avisaba: se vio
por mirar el flujo de la tienda a mano. Antes de darla por lista, `gh run
list` del commit con todo en `success`, y lo que esa versión prometía,
medido en vivo. Una página guardada en la memoria del servidor puede tardar
hasta 30 minutos en mostrar lo que su estampa no vigila
(`PageCopies.keptFor`), como esas copias.

**Una prueba que lanza un programa del Mac cae en las máquinas de GitHub
(2026-12-20).** El gate de `f4e6a41ad` quedó rojo porque dos pruebas del motor
del banco abrían `deno`, que está en el Mac y no en el corredor. Node sí está:
la comparación entre Dart y JavaScript corre con él, y lo que sólo Deno puede
hacer se salta cuando falta. Una prueba que necesita un programa externo se
corre también sin él en el `PATH` antes de empujar.

**Una prueba que lee el reloj frena una versión sólo a cierta hora (2026-12-30,
1.30.0).** Dos seguidas, una hora perdida: una leía la hora dos veces y el minuto cambió
entre medio; la otra decía «hace media hora», y a las 00:21 del taller eso ya era ayer:
el texto era más largo y se salía de la fila. La hora de una prueba se lee una vez, y lo
que cambia de día se prueba con su día puesto a mano. `clock-edges.yml` corre la suite
entera un minuto después de la próxima medianoche del taller, cada domingo o a mano
(`gh workflow run clock-edges.yml`), para encontrarlas antes que una versión.

**Storefront correction, 2026-10-01:** when a storefront push fails its gate,
a subsequent fix confined to tests/docs does not trigger its `paths` filter.
Read the live version before reporting delivery; the daily rebuild is pending
work until its release is verified. If the gate only fell on a flaky test
(2026-12-30, 1.30.0: a test read the clock twice across a minute), push the fix
and repeat the failed parts of the *first* commit's two runs, gate and store, at
the same time: `gh run rerun <id> --failed`. The store waits for that gate again
and publishes the same source. `prepare_erp_update.sh` reads the last *finished*
store run, so the app can be prepared as soon as the store run is back in
progress. `workflow_dispatch` requires a real durable
publication UUID, and cannot substitute for the missing production ledger.
The exceptional store-only Mac path documented in
`docs/runbooks/MAIN_BRANCH_CUTOVER.md` remains available under delivery authority:
use a clean export of the approved commit, verify every source byte/mode and
its existing exact-SHA integrity qualification, run SEO/build/budget/snapshot
guards, write truthful `manual-shell` evidence, publish only `hosting:store`,
and compare the release and checksums on both live origins. Preserve shared
changes and stop before upload if the source or another storefront deployment
has advanced. The C5 receipt is
`.tmp/e2e/store-publication-2706b1f8-20261001/evidence.json`.

**La tienda no se publica durante una tanda que cambia productos (2026-12-23).**
El generador de Google lee el catálogo dos veces y se detiene si algo cambió
entre medio (`fetchConsistentSeoOwnerSourceSnapshot`). Ese día una tanda que
llenaba fichas técnicas escribía un producto cada pocos segundos y el
«Storefront push» falló sin que hubiera nada malo en el código. Se espera el fin
de la tanda y se repite sólo lo que falló: `gh run rerun <id> --failed`.

## Por qué volvió a tardar media hora (2026-12-16)

Mac y Android esperaban 16 a 19 minutos en la fila de GitHub, y la tienda salía
40 a 48 minutos después del push. Se leía como falta de equipos. Eran dos cosas
nuestras:

1. **Cinco copias de la suite por cada push.** «ERP Integrity Gate», la web, la
   tienda, la revisión de Mac y la de Windows corrían cada una la suya: 25
   trabajos a la vez. La cuenta corre
   [20](https://docs.github.com/en/actions/reference/limits) y el resto queda en
   fila. En la 1.0.120 Android, la tienda y el Mac partieron a los segundos de
   que terminaran dos partes de la revisión de la web.
   → La suite de un commit corre una vez, en «ERP Integrity Gate», que ahora
   corre en todo push a `main`. Las demás usan `commit-integrity.yml`:
   `await_commit_integrity.mjs` espera ese resultado (si no pasó, se detienen) y
   sólo un commit sin gate corre su copia. La tienda del cron diario lo
   reutiliza al tiro.
2. **Cada parte compilaba la suite entera.** `flutter test --total-shards` corta
   dentro de cada archivo (`_shardSuite` de `test_core`): las cuatro partes
   cargaban los 1.143 archivos y corrían una tajada de cada uno. Por eso un
   cuarto tardaba casi lo mismo que todo, y al crecer la suite llegó a 16–25
   minutos por parte.
   → `run_flutter_test_gate.sh` reparte archivos, en seis partes.

| Medido el 2026-12-16 | `d58e00cce` (1.0.120) | `1cd6a88c5`, ya arreglado |
|---|---|---|
| Cada parte de la suite | 16 a 25 min | 4 a 6 min |
| «ERP Integrity Gate» entero | 25 min 20 s | **7 min 8 s** |
| Trabajos a la vez por un push | 25 | 12 |

Las mismas 11.422 pruebas. Lo que manda ahora es el análisis con la compilación
web (7 min) y, al publicar, la construcción de Mac (12 min) y de Android (15).

Lo que no es nuestro: GitHub tiene pocos Mac. Con sólo 12 trabajos propios, el de
la revisión igual quedó esperando. Por eso el push de una versión ya no pide ese
segundo Mac (`macos-release.yml`, `build`): lo pide su publicación.

`test/unit/commit_integrity_contract_test.dart` falla si una corrida de push
vuelve a llamar la suite directo, si las partes dejan un archivo fuera o lo
repiten, o si vuelve `--total-shards`.

## Cuánto tarda publicar, y por qué (2026-08-07)

Línea base medida en el run 31153201788, antes de tocar nada:

| Etapa | Tiempo | Detalle |
|---|---|---|
| Gate de integridad | 13 min 39 s | 9 min la suite Flutter, 2,5 min compilar web, 1 min analyze |
| Build macOS | ~12 min 30 s | en paralelo con Android |
| Build Android | ~14 min | |

El gate y los publicadores corren **en fila**, así que una publicación completa
son ~28 minutos. La comparación con «en mi máquina son 3 minutos» engaña: un
corredor de GitHub tiene 2 vCPU y parte de cero, mientras el escritorio
reutiliza todo lo compilado. La misma suite tarda 4 min local y 9 en CI.

Lo aplicado:

1. **El gate corre la suite en partes paralelas** (`FLUTTER_TEST_SHARD_INDEX`
   / `FLUTTER_TEST_SHARD_TOTAL` en `run_flutter_test_gate.sh`, matriz en el
   workflow). `fail-fast: false` a propósito: el reporte debe decir todo lo que
   está roto, no lo primero.
2. **Caché de dependencias** (`~/.pub-cache`, y Gradle en Android) en el gate y
   en los dos publicadores. Antes sólo Windows cacheaba. Medido después:
   `pub get` con caché tibio tarda 0,5 s, así que el ahorro real está en Gradle
   (8 de los 12,5 min de Android), no en Dart. La estimación optimista inicial
   era falsa.
3. **Analyze, la compilación web y los contratos corren en un job hermano**
   (`checks`), al lado de las partes.
4. **El gate corre al lado de los builds**, no delante: en macOS `build`
   depende sólo de `source-guard`, y `publish` exige el gate por las dos rutas
   —`qualification` con calificación externa, `integrity` sin ella—; en Android
   `publish` arranca en paralelo y vuelve a verificar en un paso propio,
   inmediatamente antes de firmar y subir. Si el gate falla no se publica nada;
   sólo se gastó CPU compilando.

### Tres cosas que corrigen la intuición (2026-08-07)

**`needs` no es una puerta: es una espera.** Con `if: always()` un job igual
espera a que termine todo lo que nombra en `needs`, pase o falle. Poner
`needs: [source-guard, integrity]` en el build «para conservar la referencia»
deja el gate en fila delante del build igual que antes, y el paralelismo es
sólo aparente. Lo que se paraleliza se saca de `needs`; lo que se exige se
comprueba en el job que publica. El contrato vive en
`test/unit/macos_release_artifact_gate_test.dart`, que ahora afirma justamente
eso: `build` no puede nombrar a `integrity` ni a `qualification`, y `publish`
tiene que nombrar a los tres.

**Repartir no sirve si una parte carga con todo.** La primera medición del gate
en cuatro partes dio 794 s contra 819 s de línea base: 25 segundos. Las partes
1-3 terminaron en 492-571 s y la parte 0 en 794 s, porque analyze, la
compilación web y los contratos colgaban de `matrix.shard == 0`. El gate vale
lo que su parte más lenta; poner el trabajo extra dentro de una parte es
ponerlo en el camino crítico. Por eso existe ahora el job `checks`.

**Un cuarto de la suite tardaba 433 s, no 135** (541 s la suite completa). Aquí
se leyó como un costo fijo de compilación que no se reparte. **Corregido el
2026-12-16: no era fijo, era el reparto** (ver «Por qué volvió a tardar media
hora»).

### Lo medido, y lo que queda (2026-08-07)

| Etapa | Antes | Ahora |
|---|---|---|
| Gate de integridad | 13 min 39 s | **8 min 42 s** (run 31163160950) |
| Publicación completa | ~28 min | **25 min 21 s** |

El gate bajó cinco minutos y eso se cobra en cada publicación y en cada PR. Lo
que sigue en el camino crítico es que **el conductor espera la calificación
completa antes de despachar los publicadores**: los ~9 min del gate quedan en
fila delante de los ~15 de compilación aunque los workflows ya sepan correr en
paralelo.

Las dos piezas para cerrarlo ya están y son la ruta normal desde el momento en
que se use la bandera:

- `qualify_erp_update.mjs --dispatch-only` despacha el gate y escribe su
  referencia apenas existe, sin esperar a que termine.
- `verify_integrity_qualification.mjs --wait-seconds <n>` espera a un run **en
  vuelo** en vez de rechazarlo por «no completado». Ambos publicadores lo
  invocan con 2400 s. Un run ya concluido en fracaso nunca se reintenta: se
  rechaza en el acto.

Con eso el orden pasa a ser: preparar → despachar gate → arrancar los dos
publicadores de inmediato → cada uno compila mientras el gate corre y verifica
ese run exacto antes de firmar y subir.

**Probado el 2026-08-07** en la publicación de `27d2e52e`:

| | Fila (25/06 anterior) | Camino rápido |
|---|---|---|
| macOS | 25 min 21 s | **13 min 58 s** |
| Android | 25 min 21 s | 18 min 29 s |

Y la misma trampa cobró de nuevo, en el sitio que se había «arreglado»:
Android tardó cuatro minutos y medio más que macOS porque su `publish` todavía
nombraba a `qualification` en `needs`. Con `always()` eso lo hacía esperar a
que el gate entero terminara, así que la compilación arrancaba diez minutos
tarde. macOS, que depende sólo de `source-guard`, arrancó de inmediato. La
exigencia del gate no va en `needs`: va en el paso que corre justo antes de
firmar y subir, y ahora el contrato de Android afirma exactamente eso —
`publish` no puede nombrar a `qualification`, y el paso de verificación tiene
que preceder al de compilar/firmar/subir.

**Segunda medición, 2026-08-07** (`07d433d6`, ya sin `qualification` en el
`needs` de Android): macOS **11 min 39 s**, Android **18 min 39 s**. Android no
mejoró, y el desglose dice exactamente por qué:

```text
Require the integrity qualification …  20:45:31 → 20:52:36   (7 min 05 s esperando)
Build, sign, upload, and verify …      20:52:36 → 21:00:39   (8 min 03 s)
```

**En Android compilar y subir son el mismo paso.** Como la verificación tiene
que ir antes de subir, termina yendo antes de compilar, y la espera al gate
vuelve al camino crítico aunque el job arranque de inmediato. macOS no lo sufre
porque `build` y `publish` son jobs distintos: sólo el segundo espera.

**Corregido el 2026-08-07:** el publicador Android ahora separa sus fases dentro
del mismo proceso protegido: resuelve la versión, compila, firma y valida el APK
localmente; después espera la calificación exacta; y sólo entonces permite la
primera escritura a Storage y verifica el read-back. La clave es que el gate no
protege el gasto local de CPU: protege la mutación de producción. Si falla, el
APK construido se descarta sin subir nada. Los contratos fijan el orden
`flutter build` → firma verificada → gate exact-SHA → primera subida, por lo que
no se puede volver a adelantar una escritura remota ni poner la espera delante
del build por accidente. La medición real de esta publicación debe reemplazar
cualquier estimación anterior.

Cómo se corre el camino rápido:

```bash
bash scripts/releases/prepare_erp_update.sh
node scripts/releases/qualify_erp_update.mjs --prepared-state auto --dispatch-only
# y enseguida, sin esperar:
bash scripts/publish_macos_update.sh --prepared-state auto &
node scripts/releases/publish_android_workflow.mjs --prepared-state auto &
```

**Después de publicar, unas horas con uso real (2026-12-10).**
- `gh run list --commit <sha>`: tienen que terminar en verde todas las
  corridas, «Release records» incluida.
- Los `release.json` de la web del ERP y de vinabike.cl dicen el commit.
- `just db-logs --since 5h --file scripts/db/log_queries/erp_failed_requests.sql`
  muestra lo que el ERP pidió y la base rechazó. Con la 1.0.94 no dio ninguna
  fila en 4.086 pedidos.
- La versión que usa cada Mac se lee en `app_installations` (desde la 1.0.120:
  la que corre, la que tiene bajada y qué la detiene) y, para las anteriores, en
  `workshop_command_attempts.app_version`.
- La de un celular también, desde la 1.24.0: `android-v<versión>-<número>`, el mismo
  número del manifiesto (lo pone `publish_direct_release.sh`). De uno que sigue en una
  anterior se sabe sólo por los registros: el nombre del APK que bajó (`request.path` con
  `erp-mobile-releases/…/releases/vinabike-erp-<versión>+<número>`,
  `just db-logs --from … --to …`, siete días). Qué aparato es lo dice `user_fcm_tokens.device_name`.

**En los Mac se instala sola desde la 1.0.120 (2026-12-16).** Publicar no
reinicia a nadie en medio de algo: se instala al abrir la app, tras 45 minutos
quieta o con el primer toque después de tres horas, como mucho una vez cada 12,
y vuelven las mismas pestañas
(`docs/architecture/write-durability-contract.md`). Un Mac con la 1.0.119 o
anterior todavía necesita que alguien apriete «Reiniciar» una vez.

- **Para apagarla:** `company_settings.desktop_auto_update = 'off'`, sin
  publicar la app.
- **Tres cosas dejaban a un Mac pegado sin avisar**, corregidas ese día en
  `install_vinabike_erp_macos.sh` y en `DesktopUpdateService`: el candado de un
  instalador que murió a medias (un Mac que se apaga bajando una versión), un
  error de internet que quedaba escrito hasta que alguien apretara
  «Reintentar», y apretar «Reiniciar» cuando ya había salido otra más nueva.
  El instalador se renueva solo cuando ese Mac baja una versión.

**`prepare_erp_update.sh` publica todo lo que hay en la carpeta (2026-11-06).**
Hace `git add -A`, que también suma los archivos sin seguimiento, y empuja
en la misma corrida, sin preguntar. Imprime la lista «Files to commit and
publish», pero cuando sale ya va empujando. La 1.0.49 (`4270ebb0`) se llevó
así tres archivos que esperaban el sí del dueño: la migración
`20261104091500` de los productos a pedido, su pgTAP y su read-back. GitHub
no aplica migraciones, así que producción no cambió. Pero `main` quedó con
una migración que se ve pendiente, y la regla de aplicar lo pendiente la
habría llevado a producción. Se sacaron de `main` con `git rm --cached`; los
archivos siguieron en el disco, sin seguimiento. El costo fue un push y un
despliegue de más. Antes de preparar, `git status --short` tiene que mostrar
sólo lo que sale. Lo propio se commitea antes con `git add` de cada archivo.
Lo ajeno se saca de la carpeta mientras dura la preparación, o se anota en
`.git/info/exclude` (`git add -A` respeta esa lista; `stash` lo niega el
hook), y después se deja como estaba.

**La exclusión dura hasta que terminan los publicadores (2026-11-13).** En la
1.0.54 devolví `.git/info/exclude` a como estaba apenas terminó
`prepare_erp_update.sh`, y `qualify_erp_update.mjs --dispatch-only` se negó:
«The worktree changed after the shared ERP update was prepared». Los tres
archivos escondidos habían vuelto a aparecer como sin seguimiento. Costó un
minuto porque el error salió al tiro; sin mirarlo, Mac y Android se habrían
quedado sin despachar con el push ya hecho. La lista se restaura después de
que `publish_macos_update.sh` y `publish_android_workflow.mjs` partan (con
`--prepared-state`) o terminen (sin él).

**Trabajar mientras corren los publicadores (corregido el 2026-12-23).** Con
`--prepared-state` el publicador del Mac revisa la carpeta sólo al partir y
después espera a GitHub: ya no hace `git add -A`, y editar en la carpeta mientras
espera no lo toca (visto en `publish_macos_update.sh` y con la 1.12.0 en vuelo).
Lo que sí lo estorba es empujar `main` antes de que tenga su máquina: el push pide
otro Mac y apaga el reintento con Intel. Sin `--prepared-state` sigue valiendo lo
de abajo, que es del 2026-12-02: el de Mac tarda
entre 15 y 35 minutos (medido el 2026-12-04: 14 la 1.0.72 y 33 la 1.0.73,
con Android a los 24; aquí decía «unos 40» y el dueño lo corrigió) y al final hace `git add -A`, commit y push
(`publish_macos_update.sh`): lo que esté a medias en la carpeta sale con él.
Con la 1.0.69 en vuelo, el presupuesto en dos toques se escribió, se probó y
se desplegó desde `git worktree add --detach ../bikeshop-erp-<tema> HEAD`
(`flutter pub get --offline` una vez, con el SDK de `.fvm` de la carpeta
principal). Terminados los publicadores, los archivos se copiaron a la carpeta
principal, que seguía en el mismo `HEAD`, y la copia se quitó con
`git worktree remove`. Ni la publicación ni el trabajo esperaron al otro.

**Con otra sesión a medias en la misma carpeta (2026-11-21).** Otra sesión
tenía 12 archivos sin commit, entre ellos código de la tienda y del núcleo. La
base, los correos, vinabike.cl y la web salieron igual, sin tocar lo suyo:

- El commit propio se arma con `git add` de cada archivo. De un archivo que
  tocaron las dos sesiones entran sólo los trozos propios: el diff entero sin
  los ajenos, con `git apply --cached --recount`.
- `deploy_cloud_run.sh` se niega con código ajeno sin commit en el servidor o
  el núcleo (`source_id.sh`). Se despliega desde una copia limpia del commit:
  `git worktree add --detach <scratchpad>/wt <commit>`, su
  `services/storefront_html/deploy_cloud_run.sh`, y al terminar
  `git worktree remove --force`. Queda en vivo la fuente del commit, la misma
  que después lleva el push.
- `git push origin main` no toca la carpeta. Antes se mira
  `git log origin/main..HEAD` y el sello en producción de las migraciones de
  los commits ajenos que salen con el propio, y si alguno cambia
  `services/storefront_html` o el núcleo, que Cloud Run ya sirva esa fuente:
  el «Storefront push» compara la fuente de Cloud Run con el commit. El
  2026-12-04 el push de otra sesión (`f99a20d0c`) se llevó el buscador con
  «Marcas» (`70235b77a`), que esperaba la palabra del dueño y Cloud Run; llegó
  el «Sí, publica» y Cloud Run se desplegó mientras el build corría sus
  pruebas. Un commit de la tienda que espera al dueño no se deja en el `main`
  de la carpeta compartida sin decirlo en su mensaje.
- Mac y Android no se preparan en esa carpeta. `prepare_erp_update.sh` hace
  `git add -A`, y `.git/info/exclude` sólo esconde lo que no tiene
  seguimiento. Con `git update-index --assume-unchanged`, la otra sesión
  dejaría de ver sus propios cambios mientras commitea.
- **Se preparan desde un clon limpio (2026-11-21, 1.0.62).** No sirve un
  `git worktree`, porque la preparación exige estar en `main` y `main` ya está
  tomada por la carpeta compartida. Los pasos:
  1. `git clone --shared --branch main <repo> <scratchpad>/rel`.
  2. `git remote set-url origin https://github.com/Ccatalan7/bikeshop-erp.git`
     y `git fetch origin`. Con el `origin` local, el push iría a la carpeta
     compartida, que tiene `main` tomada.
  3. Copiar `user.name` y `user.email` de `.git/config`. Sin eso, el commit de
     versión `854dec90` salió a nombre de la cuenta del Mac, con el nombre del
     equipo como correo, en un repo público, y no se reescribe lo publicado.
     **Volvió a pasar el 2026-12-10**, esta vez en el armado de la 1.0.94:
     14 commits del clon con el correo del equipo y un merge con la ruta del
     disco en el mensaje. Se atrapó antes del push y se rehízo en un clon
     nuevo con la identidad del repo: merges con `-m` y
     `git cherry-pick -n` más `git commit -C <commit> --reset-author`. Se
     comprobó que el árbol quedara idéntico al de antes más lo que avanzó
     `main`, y la suite no hubo que repetirla. Costó ~25 minutos. Desde ese día
     `prepare_erp_update.sh` corre `check_public_history.sh` sobre lo que va a
     empujar: se niega con un autor o committer sin la identidad del repo, o con
     una ruta del disco en un mensaje. El paso se hace al clonar, porque la
     guardia avisa recién al final.
  4. El enlace `.fvm/flutter_sdk` y `supabase/.temp/`: la revisión de
     funciones contra producción usa `scripts/db/query.sh`.
  5. `flutter pub get --offline`, la suite completa, `prepare_erp_update.sh`,
     `qualify_erp_update.mjs --dispatch-only` y los dos publicadores, todo
     ahí.
     Con el clon detrás de un enlace simbólico, el de Mac rechazaba lo
     preparado («belongs to a different repository checkout») y el de Android
     no: lo preparado guardaba la ruta del enlace y git contesta la real.
     Desde el 2026-12-30 guarda la real.

  **Una versión por bloque con el `main` local adelantado (2026-12-09,
  1.0.87 a 1.0.90).** El clon `--shared` del paso 1 sale con el `main` local,
  que trae también los bloques que todavía no salen, y moverlo a
  `origin/main` pide `git switch -C`, que el hook niega («Destructive Git
  cleanup»). Sirve `git clone --reference <carpeta compartida> --branch main
  https://github.com/Ccatalan7/bikeshop-erp.git <scratchpad>/relN`: sale en
  `origin/main`, toma los objetos del disco (~1 min) y el bloque entra con
  `git merge --no-ff -m "<mensaje>" <commit>`. Un clon por versión: la suite
  de la siguiente corre en su clon mientras se publica la anterior, sin
  empujar, y se prepara cuando la anterior terminó en Mac y Android (cada una
  ~35 min). El merge va siempre con `-m`: un `git merge FETCH_HEAD` traído de
  la carpeta compartida escribe «Merge branch 'main' of /Users/…», la ruta del
  Mac, y el push la publica en un repositorio público.

  Después, el `main` de la carpeta compartida queda detrás de `origin` por el
  commit de versión. Una sesión con commits propios hace `git merge
  origin/main` antes de empujar (rebase lo niega el hook), y se le avisa.
  Hasta ese merge tampoco valida el registro de la versión siguiente:
  `generate_release_notes.mjs --check-index --from-commit <commit de
  versión>` falla con «git merge-base --is-ancestor … HEAD», porque la base
  nueva no está en el `main` local. El merge va antes de escribir o validar
  los registros, no al empujar (2026-11-21, `8650810f1`).
  **`--check-index` lee el índice, no la carpeta:** un registro nuevo sin
  `git add` no se revisa y el mensaje dice «verified» igual, contando sólo
  los otros. Así salió `store-brand-menu` con un resumen de más de 280
  caracteres en `f146f7254`; se corrigió en `2d866b75` (2026-11-21). Se
  valida después de `git add` del registro y de los archivos que cita.
  **En la carpeta compartida el índice también es de los otros
  (2026-12-04).** Ese día tenía tres archivos borrados que otra sesión dejó
  preparados, y el rango traía sus scripts del vigilante de reportes ya
  empujados sin registro: la validación fallaba por ellos y no decía nada
  del registro propio. Se valida con un índice aparte:
  `GIT_INDEX_FILE=<scratchpad>/index git read-tree HEAD`, `git add` de lo
  propio con la misma variable y `--check-index`. Si lo que falla es sólo
  ajeno, se cubre con un registro de prueba metido nada más que en ese
  índice (`git hash-object -w` y `git update-index --add --cacheinfo`) y se
  valida otra vez; pasó, y el índice se borra. El commit va con
  `git commit -- <rutas>`, que deja intacto lo preparado por el otro en
  otros archivos, **pero se lleva entero cada archivo nombrado**: esa misma
  noche se llevó tres entradas que la otra sesión escribía sin commitear en
  `AGENT_ROOT_FIX_PLAN.md`. Antes de commitear se mira `git diff -- <ruta>`
  de cada archivo; si trae trozos ajenos, el commit se arma en un índice
  aparte con sólo lo propio (la versión de `HEAD` con los cambios propios,
  `git hash-object -w`, `GIT_INDEX_FILE=… git update-index --cacheinfo` y
  `GIT_INDEX_FILE=… git commit`), y en el índice compartido se deja esa
  misma entrada, así lo del otro sigue sin preparar en la carpeta.
  `git commit --amend` sin rutas, en cambio, se lleva el índice entero: ese
  mismo día se llevó los tres borrados ajenos a un commit de documentos. Se
  devolvieron sin tocar la carpeta: `git update-index --add --cacheinfo` con
  las entradas del commit anterior (el hook niega `git restore --source`),
  otro `--amend`, y `git update-index --remove` para dejarlos preparados
  como estaban. Un cambio al mensaje va en un commit nuevo.
  Ese día la suite que corría en la carpeta compartida leía los cambios a
  medias de la otra sesión, que llegaron a los cinco minutos: se paró y se
  corrió en el clon, ~12 min.

**Corrección de la misma tarde (2026-11-21).** El commit `418c4fd17` se llevó
dos pruebas que la otra sesión había agregado en `storefront_handler_test.dart`,
pero no el código que prueban. El gate de la publicación web falló en esas dos
(«a bicycle's buy box says its own shipping») y la web del ERP no salió. Elegir
trozos con `git apply --cached` no basta si nadie los lee:

- Antes del commit, `git diff --cached -- <archivo>` y leer cada trozo. Una
  prueba que nombra algo que el commit no trae no es propia.
- Las pruebas del paquete se corren en una copia limpia del commit
  (`git worktree add --detach`), no en la carpeta compartida, que pasa con el
  código ajeno sin commit.

`prepare_erp_update.sh` se detiene antes de tocar la versión si la app llama
una función o tabla que producción no tiene
(`scripts/db/client_schema_drift.py`, 2026-10-14: cuatro RPC llevaban desde
julio sin su migración). Se aplica la migración con su read-back, o se quita la
llamada muerta; el paso no se salta.

Tampoco prepara si el último build terminado de la tienda en `main` falló
(`scripts/releases/check_storefront_publication_health.mjs`, 2026-10-14:
vinabike.cl no se publicó en 21 builds seguidos durante 20 horas mientras
salían versiones, y nadie miró el workflow). Se arregla el paso que falla, se
sube y se espera ese build en verde; `STOREFRONT_FAILURE_ACKNOWLEDGED="<motivo>"`
deja pasar una emergencia con el fallo impreso.

**Y el analizador del núcleo y del servidor HTML como lo corre CI
(2026-11-05).** El gate corre `dart analyze --fatal-infos` en
`packages/vinabike_public_core` y `services/storefront_html`: ahí un aviso
(`info`) basta para fallar, a diferencia de `flutter analyze` de la app, que
sólo falla por errores. La 1.0.47 (`c642f085`) cayó en el gate por un
`unnecessary_string_escapes` en una prueba del servidor HTML agregada después
del último análisis local; la suite de Flutter no lo mira, y la web del ERP,
la tienda, macOS y Android se negaron a publicar (~25 min perdidos). Después
de tocar cualquier archivo de esas dos carpetas, pruebas incluidas:
`(cd <carpeta> && dart analyze --fatal-infos)`. Va antes del commit que se
despliega en Cloud Run, no sólo antes del push: el 2026-11-20 dos `info` del
núcleo (`use_null_aware_elements`) aparecieron con el servidor ya desplegado,
y el arreglo cambió la fuente que compara la tienda (`source_id.sh`), así que
hubo que desplegarlo otra vez (~6 min).

**Y sus pruebas, después del último cambio (2026-12-09).** La suite completa
del clon (`run_flutter_test_gate.sh`) corre las pruebas de la app Flutter,
no las de esas dos carpetas: las corre el gate («Analyze and test the shared
core and the HTML storefront»).
- R-42 cambió cómo el servidor escribe un salto de línea del lienzo. Su prueba
  nueva pasaba, pero otra prueba vieja del mismo archivo seguía esperando el
  texto de antes.
- El servidor se desplegó y la suite del clon salió verde. El gate de la
  1.0.93 cayó en esa prueba: Mac y Android se negaron, y fallaron el deploy de
  la web del ERP y el build de la tienda de dos commits.
- Hubo que corregir la prueba, empujar y preparar otra vez (~1 h).

Después del último cambio en cualquiera de las dos carpetas, y antes del
despliegue a Cloud Run:

`(cd <carpeta> && dart analyze --fatal-infos && dart test)`.

Una prueba no cambia `source_id.sh`: arreglarla no obliga a desplegar de
nuevo. El build de la tienda no se dispara con un cambio que sólo toca
`services/storefront_html/test/`. Así que el último build de `main` sigue
rojo, y la preparación se niega hasta que otro push lo rearme.
`STOREFRONT_FAILURE_ACKNOWLEDGED` con el motivo la deja pasar. Si la versión
ya estaba subida sin publicar, la preparación no deja commit nuevo
(«Everything up-to-date») y nada rearma la tienda: hay que despachar su
publicación.

**Antes de preparar, la suite completa corre en GitHub (2026-12-20).** Con el
trabajo en un commit y antes de empujar `main`:

```bash
bash scripts/releases/gate_candidate.sh
```

Prueba ese commit exacto con una etiqueta temporal, que no despliega nada, y
nombra la prueba que falla. Son unos 7 minutos contra 12 en el Mac, y
`prepare_erp_update.sh` acepta el resultado. Corrige «se corre en local».

- Ese día dos sesiones corrieron la suya a la vez en el Mac, con la app de
  prueba, Colima y Gradle abiertos. El intercambio llegó a 21 GB, el disco quedó
  en 110 MB, la corrida murió con «No space left on device» y hubo que reiniciar.
- Sin ese resultado se empujó igual a `main`. Una comparación de texto hecha a
  mano (`row_search_contract_test`) frenó la web, la tienda, Mac y Windows:
  unos 40 minutos.
- En el Mac van las pruebas de lo tocado y las que leen el código entero, que
  caen por un cambio que no las nombra. Son 29 archivos y menos de un minuto:
  `grep -rlE "Directory\('(lib|\.)" test --include='*_test.dart' | xargs .fvm/flutter_sdk/bin/flutter test --no-pub`.
- La suite completa en el Mac queda para cuando GitHub no esté, sin nadie más
  compilando: `bash scripts/run_flutter_test_gate.sh .fvm/flutter_sdk/bin/flutter`.

Las pruebas de lo tocado no bastan. El 2026-10-14 la 1.0.36 cayó en el gate por
un contrato que las pruebas puntuales no incluían (`public_tenant_directory_client_contract_test`: sólo
seis archivos pueden leer `tenants`, y el inicio de Sitio web había empezado a
leerlo); macOS, Android, la web del ERP y la tienda se negaron a publicar y la
ronda perdida costó ~35 min.

**La preparación lo exige desde el 2026-12-19.** La regla vivía sólo en este
párrafo y se saltó dos veces. La segunda, la 1.0.141 cambió la barra compartida
del teléfono con las pruebas de esa barra en verde, y cayó una pantalla que no
la nombra (`bank_reconciliation_page_test` a 390 px): ~25 min. Una pieza
compartida no se prueba buscando quién la nombra.

La suite entera, al terminar en verde, anota el árbol que probó
(`full_suite_receipt.sh --write`) y `prepare_erp_update.sh` se niega si el
código cambió desde entonces, nombrando los archivos. Vale también la corrida
verde de «ERP Integrity Gate» sobre ese mismo commit. Cuando de verdad no hace
falta, `FULL_SUITE_ACKNOWLEDGED="motivo"` la deja pasar y lo deja escrito.

**La suite local corre en UTC, como el gate (2026-12-17).** El Mac está en la
hora del Pacífico y GitHub en UTC: la 1.0.132 pasó las 1.177 pruebas aquí y
cayó en el gate por una que leía una fecha sin hora como instante («llega el
dom 20» por «lun 21»). Costó una preparación entera (~20 min) y el número de
versión. Desde ese día `run_flutter_test_gate.sh` exporta `TZ=UTC`
(`FLUTTER_TEST_TZ` elige otra zona para buscar pruebas así).

**Esa suite no va delante de la tienda, y la carga la hace fallar sin
defectos (2026-11-20).** Sólo la exige esta preparación de Mac y Android. Una
tienda que el dueño mandó publicar sale apenas existe el commit: migración,
commit y push (el servidor HTML lo publica el mismo flujo de la tienda desde
el 2026-12-12). La suite corre en paralelo. Ese día la
tienda esperó más de una hora detrás de pruebas que no la frenaban, y el dueño
preguntó por qué no estaba publicada. La suite, corrida a la vez que pgTAP en
Docker, falló sólo con «loading … TimeoutException after 0:12:00» en cuatro
archivos ajenos al cambio. Solos pasaron 17 de 17 en cuatro segundos. Ese
fallo es la máquina, no el cambio: se corren esos archivos solos y se sigue.

**Las pruebas de contrato leen el disco, no git (2026-10-30).** El checkout
compartido tiene archivos que `.gitignore` deja fuera de GitHub y de los
worktrees, y esas pruebas igual los leen. La suite pasó entera en el worktree
que agregó el contrato de `tenant_id` y falló aquí por
`lib/scripts/import_zoho_images.dart`, un script local de julio, ignorado, que
escribía `products` por id sin `tenant_id`. En GitHub no existe, así que no
frenaba la publicación, pero el gate local se niega igual. Si una prueba de
contrato falla sólo aquí, `git check-ignore -v <archivo>` lo dice: se corrige
el archivo local (a ése se le puso el filtro) y no se debilita la prueba.

**Si el rango toca `packages/vinabike_public_core/` o
`services/storefront_html/`, también cambia el servidor HTML** de
vinabike.cl, y lo publica el flujo de la tienda: el trabajo que sube la
tienda (`build_and_deploy`) publica primero Cloud Run desde el commit
empujado, con el mismo `deploy_cloud_run.sh`, y sólo si el servicio no sirve
ya la fuente de ese commit (`source_id.sh`). El push basta, desde el Mac o
desde la nube. La tienda compara el origen que responde Cloud Run con el de
su commit y falla si no calzan (`check_storefront_html_routes.mjs`). Esa
regla estaba sólo en la sección de URLs del documento padre: la 1.0.20
(2026-10-10) publicó macOS, Android y la web del ERP, y la tienda falló dos
veces seguidas, la segunda sólo por esto, con «Desde», «A cotizar» y el
JSON-LD de servicios ya en el código y no en vivo. Se ve con
`git diff --stat <base> HEAD -- packages/vinabike_public_core services/storefront_html`.

**El servidor va dentro del trabajo de la tienda, no en uno aparte
(2026-12-12).** Hasta ese día se publicaba a mano desde el Mac, antes del
push. Pasó a GitHub primero como un trabajo propio, que corría apenas
terminaba la revisión de su corrida, y eso dejaba un cruce. Cada corrida
tarda ~22 min en su revisión y ~6 en subir la tienda, y hay pushes a 30 s o
1 min uno del otro (9-dic 11:35, 7-dic 09:59 y 09:18 UTC). Con dos así, la
corrida nueva publicaba su servidor mientras la anterior subía la tienda, y
la anterior fallaba su revisión de rutas. Dentro de `build_and_deploy` el
servidor comparte el grupo de concurrencia de la tienda, que corre de a una
corrida por rama, y la corrida que publica el servidor es la que lo revisa.
Usa la cuenta con que GitHub publica Firebase (`github-action-…`), que
necesita «Cloud Run Source Developer» en el proyecto y «Service Account
User» sobre la cuenta con que corre el servicio. La llave llega sólo al paso
que publica (`export_environment_variables: false`), que borra su archivo al
terminar: así la limpieza de la acción no lo encuentra, y quedaba en la
máquina de GitHub hasta que se destruye (2026-12-12). Mientras no tenga esos
dos permisos, o si el paso falla por otra cosa, la tienda igual se sube y,
si la fuente cambió, la revisión de rutas sale en rojo. Entonces se publica
a mano como antes: `bash services/storefront_html/deploy_cloud_run.sh` desde
el Mac, o `gh workflow run storefront-html-server.yml -f force=true` desde
cualquier lado. A mano el script no repite una fuente ya publicada
(`--force` para hacerlo igual), y no se lanza mientras corre una publicación
de la tienda de otro commit: la dejaría en rojo, como se explica abajo.

**Desde el 2026-12-17 lo hace `prepare_erp_update.sh` antes del push.** Los dos
permisos siguen faltando, y el paso de GitHub falla sin detener la corrida: la
1.0.127 se empujó sin acordarse de esto, la tienda salió en rojo a los 13
minutos y los clientes siguieron recibiendo los documentos con el dibujo de
antes hasta publicarlo a mano. El guion compara la fuente del commit con la que
responde Cloud Run y sólo publica si cambió; `VINABIKE_SKIP_HTML_SERVER=YES` lo
salta. Un push que no pasa por ese guion lo sigue necesitando a mano: el
2026-12-24 se olvidó otra vez, y desde ese día `gate_candidate.sh` lo dice al
terminar, antes del push. Con la corrida ya en rojo: `deploy_cloud_run.sh` y
después `gh run rerun <run> --failed`; `prepare_erp_update.sh` no sigue mientras
la última publicación de la tienda esté en rojo.

**Una migración que hace cumplir lo que la tienda nueva anuncia va después
de Cloud Run (2026-11-03).** `20261103080000` rechaza en la base cotizar un
agotado que no se ofrece. Aplicada antes que el servidor nuevo, la tienda
vieja habría seguido mostrando «Cotízalo» en todo agotado y el cliente se
habría enterado del rechazo recién al enviar. El orden de la 1.0.46 fue push,
Cloud Run, comprobar en vivo la fuente y la ficha, y recién entonces la
migración con su read-back. Una migración sólo aditiva, que la versión vieja
no lee, va antes, en cualquier momento.

**El servidor que se despliega es el del commit que la tienda está
publicando, no uno más nuevo (2026-10-29).** La comparación es exacta:
`core-<hash>.server-<hash>` sale de los árboles de git de esas dos carpetas
(`services/storefront_html/tool/source_id.sh`). Si mientras corre el build de
la tienda de un commit se despliega Cloud Run desde otro, ese build sube el
hosting y después falla en «Verify the HTML server routes on both live
origins». El sitio queda andando, pero la corrida queda en rojo. Le pasó a
la 1.0.42: el segundo paso del buscador (`eb9e87b6`) se desplegó a mano
mientras corría el build de `0a3a382b`. Desde el 2026-12-12 el flujo no se
cruza solo: publica el servidor en el trabajo de la tienda, y el filtro
`paths` incluye el servidor, así que un commit que sólo lo toca también
dispara su corrida (antes no la disparaba y el rojo seguía hasta la corrida
diaria de las 08:00 UTC). Queda el despliegue a mano: se lanza cuando no hay
una publicación de la tienda en curso.

**Sin la palabra del dueño el push pasa y lo demás no (2026-10-31).** Con el
dueño durmiendo y un «decide tú», el clasificador de Claude Code dejó correr
`prepare_erp_update.sh`, que empuja a `main` (1.0.44, `adad3e81`). Después
frenó como «Production Deploy» tanto `deploy_cloud_run.sh` como
`qualify_erp_update.mjs --dispatch-only`. Ese push tocaba
`services/storefront_html/lib`. La web del ERP se publicó, la tienda quedó
esperando el despliegue de Cloud Run para su comparación de origen, y macOS
y Android quedaron sin despachar. El push es el paso sin vuelta atrás. Antes
de darlo hay que tener la palabra del dueño para los tres despliegues
(«publica»). Si no está, el commit espera en local, o se empuja sin lo que
toca la tienda.

**Una versión que no llegó a Mac ni a Android arrastra sus notas desde la
última que sí llegó (2026-11-01).** La 1.0.44 se empujó el 31-oct sin
despachar Mac ni Android. Al publicarla al día siguiente, CI armó sus notas
desde la 1.0.43 (`d705e27c`), no desde el commit anterior. Android se negó a
publicar, sin subir nada, por un registro que citaba un `.pem` como
evidencia: las notas no aceptan llaves ni certificados, se cita el script que
los crea. El mismo rango juntaba además 4 novedades en «General», y el máximo
es 3. `prepare_erp_update.sh` validaba las notas sólo si había cambios sin
commit, y esta vez no los había. Ahora arma las de macOS y Android desde la
base que va a usar CI antes de mover `main`. Costó dos vueltas de compilación,
~40 min.

**Un test frágil que esto destapó.** `ai_tool_registry_test.dart` se daba 2 ms
de presupuesto real y fallaba con la máquina cargada, sin que nada estuviera
roto. Ya era frágil; correr cuatro procesos a la vez sólo lo hizo visible. Se
le dio holgura sin cambiar lo que afirma. Un test que mide tiempo real necesita
márgenes que aguanten un corredor ocupado.

**Otro de tiempo real, en la suite local completa (2026-11-05).**
`ocr_product_identity_matcher_test.dart` pide un p95 bajo 150 ms por línea
(mide ~7 ms) y marcó 319 ms en la suite completa con la sesión de depuración
viva contra producción; corrido solo, pasó 51 de 51, y el rango no tocaba ese
emparejador. Cuando una prueba de tiempo real falla sólo en la suite completa,
se corre sola antes de buscar el defecto: si pasa, es la carga del Mac.

## Versiones y novedades verificadas (corregido el 2026-10-01)

**El número se sube como lo hace cualquier app** (dueño, 2026-12-22: «¿hasta cuándo
esperáis llegar para cambiar la segunda cifra?… publica como publican todos los
developers»; iba en la 1.0.155 porque cada entrega subía sólo la tercera):

| Qué lleva la entrega | Sube | Ejemplo |
|---|---|---|
| Al menos una función nueva (`"kind": "feature"`) | la segunda, y la tercera parte de cero | 1.0.155 → 1.1.0 |
| Sólo arreglos o ajustes (`"kind": "fix"`), o nada visible | la tercera | 1.1.0 → 1.1.1 |
| Una etapa nueva del producto, que decide el dueño | la primera, a mano en `pubspec.yaml` | 1.9.4 → 2.0.0 |

Lo calcula `release_version.mjs` con los registros que todavía no salen en una versión, y
se niega si uno `release` no dice su `kind`. Es función nueva lo que la persona antes no
podía hacer; que algo funcione como debía es un arreglo. Después del 9 viene el 10
(1.9.4 → 1.10.0). Las apps se actualizan por su número interno de compilación, no por
éste.

`release_version.mjs` lee los manifiestos publicados de escritorio y Android
antes del commit y actualiza `pubspec.yaml`. Respeta una subida
intencional de minor/major; rechaza versiones inferiores a las publicadas. Un
reintento limpio del mismo commit conserva la versión. El contador de bundle
macOS y el código de APK Android siguen siendo crecientes, separados de la
versión que ve la persona. Los publicadores protegidos también rechazan otro
commit con la misma versión visible; no se renumeran artefactos históricos.

La congelación anterior tenía una causa concreta: `pubspec.yaml` seguía en
1.0.3 mientras el publicador avanzaba sólo el código técnico. Las notas tenían
otra: Gemini recibía módulos y cantidades de archivos, no la conducta real.
El rango, rutas y vocabulario pasaban la validación incluso al inventar mejoras
de presupuestos, navegación o rendimiento sobre un cambio sólo de Debug.

Ahora el agente escribe las novedades al implementar y verificar el cambio.
El publicador las reúne automáticamente **sin reescribirlas**. Antes de crear
el commit, preparación exige un registro nuevo en `docs/releases/changes/`:

```json
{
  "schema_version": 1,
  "id": "search-input",
  "source": "ai",
  "scope": "release",
  "kind": "fix",
  "platforms": ["macos", "android"],
  "module": "general",
  "title": "Búsqueda disponible al volver a abrirla",
  "summary": "El buscador vuelve a recibir lo que escribes después de cerrarlo y abrirlo otra vez.",
  "items": ["Puedes cerrar y volver a abrir el buscador sin perder la posibilidad de escribir."],
  "evidence": [{"path": "ruta/real/del/dueno.dart", "sha256": "sha256 exacto del archivo verificado"}]
}
```

El ejemplo ilustra la forma; una evidencia inventada no pasa. El registro real
usa rutas cambiadas en el rango y hashes completos de sus blobs finales. Para
una eliminación se cita el blob anterior. Cada archivo de implementación o
publicación cambiado debe estar cubierto por un registro; documentación y tests
por sí solos no sustentan una conducta publicada. La nota dice qué deja de
fallar o qué puede hacer ahora la persona, sin jerga, relleno, datos privados,
beneficios supuestos ni afirmar que un test equivale a aceptación de producto.
Se revisa cada afirmación contra el código y la verificación real antes de
registrarla. El hash detecta revisiones pendientes; no prueba la veracidad del
texto por sí solo.

`scope` puede ser `release`, `debug` o `internal`. Sólo `release` aparece en
las plataformas declaradas y lleva `kind`. Debug/internal llevan `title`, `summary` vacíos e
`items: []`; no anuncian beneficios. La subida automática de versión genera su
registro interno de metadatos. Si una plataforma sólo tiene cambios internos,
la nota declara que no hay cambios funcionales visibles. Los registros ya
publicados son inmutables: una corrección agrega otro. Para un canal atrasado,
se revisa todo su rango real; nunca se corta el historial para ocultar cambios.

El ensamblador valida evidencia, cobertura, alcance, plataforma, módulo dueño,
texto plano y límites: título 80, resumen 280, 1–5 módulos, hasta 3 ítems de 160
caracteres por módulo y hasta 12 rutas en el manifiesto. Con más de una novedad
visible, el resumen de la plataforma es la unión de sus títulos con «. », y
también tiene el tope de 280: el 2026-10-01 cinco títulos sumaron 281 y la
validación falló. Un título nuevo se escribe corto (unas 45 letras) y se mide
la unión antes de dar el registro por bueno, junto con los registros sin
publicar de las otras sesiones: `--check-index --from-commit <base>` lo mide
todo. El 2026-10-30 seis sesiones pasaron cada una su propio registro y la
web quedó en seis módulos y 305 caracteres: la entrega no pasaba. El tope de tres ítems también es
**por módulo en todo el rango**, no por registro: el 2026-10-02 un registro nuevo
del taller con tres ítems falló («Curate each module into at most three
distinct release items») porque otro del mismo rango, aún sin publicar, ya
tenía tres. Mientras el registro anterior no esté publicado (`A` desde la
base), se funden los dos en él con tres ítems y la evidencia unida; un
registro nuevo sólo cabe si el módulo tiene ítems libres. El registro conserva
la evidencia completa; no se recortan afirmaciones para cumplir los límites.
La evidencia se mide con el archivo **final** del rango: si un commit
posterior de la misma entrega vuelve a tocar un archivo citado, el registro
anterior falla («needs review after its source changed»). Mientras no esté
publicado se actualiza ese registro, o se funden los dos (2026-12-07: B4.2 en
dos commits quedó en un solo registro de tres ítems, con la evidencia de
ambos).
Un registro de todas las plataformas **también cuenta en la web**: el
2026-11-21 el despacho de bicicletas dejó dos registros del sitio (la página
de Envíos del ERP, para las cuatro plataformas, con tres ítems, y la tienda,
sólo web, con dos) y el saludo de «Mi cuenta» otros dos; la web sumaba siete
novedades de «Sitio web» y su publicación habría fallado. Se fundieron en un
ítem por novedad antes de publicar. Una función que toca el ERP y la tienda
reparte sus ítems pensando en la web, que recibe los dos.

**Después de traer `origin/main` a una rama de espera, se mide otra vez
(2026-12-05).** El registro del catálogo pasó `--check-index` en su rama; al
fundirle `main` llegó el de la tienda liviana, con los tres ítems de «Sitio
web», y `prepare_erp_update.sh` se negó por el tope. Ese registro seguía `A`
desde la base (empujado, no publicado en una versión), así que se podía
fundir; se pasó el del catálogo a «General», que su evidencia
(`database_service.dart`) también posee. Lo que el script deja en el índice
al fallar (`version-<x>.json` y `pubspec.yaml`) se deshace sin
`git restore --staged`, que el hook niega: `git rm --cached -q <registro>` y
`git show HEAD:pubspec.yaml > pubspec.yaml && git add pubspec.yaml`.

**Un registro que cita `pubspec.yaml` falla en la preparación (2026-12-12).**
La 1.0.101 traía una dependencia nueva (`super_clipboard`) y su registro
citaba `pubspec.yaml` con la huella del commit. `prepare_erp_update.sh` sube
la versión en ese mismo archivo antes de validar, y se negó con «Change record
… needs review after its source changed: pubspec.yaml». No hace falta deshacer
nada: el `pubspec.yaml` ya subido queda en el árbol, se pone su huella en el
registro y se vuelve a correr la preparación, que conserva la versión (un
reintento del mismo commit no la sube otra vez). Costó una corrida de unos dos
minutos.

Volvió a pasar el 2026-12-20 con la 1.0.145. **Desde ese día la preparación pone
sola esa huella** (`release_version.mjs`), si el registro todavía no sale en una
versión y su huella era exactamente la del `pubspec.yaml` que reemplaza. Repetir
una preparación rechazada tampoco pide la suite otra vez: el comprobante no
cuenta la versión ni los registros que ella misma escribió.

**No hace falta citarlo (2026-12-13).** La preparación escribe el registro
de la versión (`version-<x>.json`), que cita `pubspec.yaml` con su huella ya
subida: con eso el archivo queda cubierto. Un registro propio cita sus
archivos de `lib/` y deja `pubspec.yaml` fuera, aunque el cambio le haya
agregado un asset o una dependencia. Antes de preparar, `--check-index` dice
entonces «Missing reviewed release changes for: pubspec.yaml» y no llega a
medir los topes. Para medirlos se valida en un índice aparte con un registro
de versión de prueba:

```bash
export GIT_INDEX_FILE=<scratchpad>/check_index
git read-tree HEAD   # y `git add` de lo propio que falte commitear
blob=$(git hash-object -w <registro de versión de prueba, con la huella actual de pubspec.yaml>)
git update-index --add --cacheinfo 100644,"$blob",docs/releases/changes/version-<x>.json
node scripts/releases/generate_release_notes.mjs --check-index --from-commit <base>
unset GIT_INDEX_FILE
```

Así se validó la 1.0.102 («verified before commit: 4») sin tocar el índice
de la carpeta.

**El candidato juntado se mide entero antes de decir «lista» (2026-12-10).**
La suite verde no mira los registros. La 1.0.94 se dio por lista con la suite
pasada, y al medirla traía cinco fallas que habrían parado
`prepare_erp_update.sh`:
- un registro con cuatro ítems;
- el módulo Taller con cuatro, sumando dos registros de inspección;
- un ítem de 182 letras;
- dos scripts de agente sin registro;
- las huellas viejas de un registro escrito en una rama de inspección.

La última es nueva. Una rama nacida de un `main` viejo trae su registro con
las huellas de sus archivos de entonces, y al juntarla con lo publicado
después, los archivos citados cambian («needs review after its source
changed»). Se revisa que la regla siga entera en lo juntado y se ponen las
huellas al día; el registro sigue `A` desde la base, así que se puede editar.
En el clon, después del último merge y del último commit:
`node scripts/releases/generate_release_notes.mjs --check-index --from-commit
<commit de la etiqueta anterior>`. Ese día dijo «verified … 6» recién con todo
corregido.

**Una reversa dentro del rango no lleva registro nuevo (2026-11-07).** La
1.0.50 llegó sólo a la web; al día siguiente Inicio volvió a como estaba:
`dashboard_screen.dart` y `strategic_dashboard_deck.dart` quedaron iguales
byte a byte a la 1.0.49, y `mail_today_brief.dart` nació y murió dentro del
rango. Para Mac y Android, que seguían en la 1.0.49, eso no es un cambio: un
registro «Inicio vuelve a ser como era» que cite esos archivos falla con «A
change record cites a file outside the exact source changes», y los registros
de la 1.0.50 que los citan, también. Se resuelve en los registros abiertos
(`A` desde `notes_base`): sale la evidencia de lo que volvió a la base, se
refresca la huella de lo que cambió otra vez y se borra el registro cuya
novedad ya no existe. La versión visible tampoco sube: sigue la 1.0.50 hasta
que Mac y Android la reciban. Se notó porque validé primero contra la base de
la web (`b2730cae`), que pasa; contra `notes_base` (la 1.0.49) no pasaba.

**Una fecha con guiones cuenta como teléfono (2026-10-30).** El texto plano
rechaza cualquier tramo de dígitos con separadores (espacio, punto, guion,
paréntesis) que sume ocho dígitos o más (`containsPrivateIdentifier`), y el
error no lo dice: sale «Release changes need concrete, reviewed plain-language
notes». Así falló el resumen de `purchases-emission-date-must-be-possible`
por «(22-08-2014)»; sin la fecha pasa. Una fecha se escribe con palabras
(«22 de agosto de 2014») o se omite.

**El error no dice qué registro falla (2026-11-08).** «Release changes need
concrete, reviewed plain-language notes» sale igual por el título, el resumen
o un ítem de **cualquier** registro abierto del rango, también uno que otra
ronda ya empujó. El de los avisos del taller llegó a `main` con un resumen de
293 caracteres (el tope es 280) y frenó la validación del registro del correo,
que estaba bien. Para ubicarlo, se mide cada texto de cada registro abierto:

```bash
node -e 'import("./scripts/releases/generate_release_notes.mjs").then(({isPlainUserText})=>{const r=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));for(const t of [r.title,r.summary,...r.items])console.log(isPlainUserText(t),t.length,t.slice(0,48))})' docs/releases/changes/<id>.json
```

**El mismo error sale cuando la unión de títulos de UNA plataforma pasa de
280 (2026-11-19).** Cada texto medía bien y la validación igual fallaba con
«Release-note title or summary is invalid»: el resumen de una plataforma es
`visible.map(title).join(". ")` (`reviewed_release_changes.mjs`), y la web
suma además los registros que sólo son de la web. Con el saludo de
proveedores, macOS quedaba en 278 y la web en 300, así que ningún título nuevo
cabía (sin él la web ya iba en 268). Se arregló acortando el título más largo
de un registro abierto ya cerrado por su sesión (75 → 50 letras), sin cambiar
lo que dice. Medir por plataforma antes de commitear:

```bash
B=<notes_base>; for p in macos windows android web; do printf '%s ' $p; for f in $(git diff --cached --name-only --diff-filter=A $B -- docs/releases/changes/); do node -e 'const r=JSON.parse(require("fs").readFileSync(process.argv[1]));if(r.scope==="release"&&r.platforms.includes(process.argv[2]))console.log(r.title)' $f $p; done | node -e 'const t=require("fs").readFileSync(0,"utf8").trim().split("\n").filter(Boolean);console.log(t.length>1?t.join(". ").length:"una sola")'; done
```

El módulo dueño lo decide `moduleForReleasePath` por palabras de la ruta, en
orden (taller, inventario, ventas…, sitio web después), no por la carpeta:
`lib/public_store/pages/product_catalog_page.dart` cuenta como **Inventario**
por `product_`, y `checkout_page.dart` como Ventas. Un registro `website` cuya
única fuente es una de ésas falla con «A release module needs evidence from
its source owner» (2026-10-07, arreglo del catálogo del editor). Se funde en
un registro abierto del sitio que ya tenga fuente del sitio; poner
`inventory` sería mentirle a quien lee las notas.

**Qué lleva registro y qué no (2026-10-09).** Sólo cuenta como conducta
publicada el código que viaja en una app: `lib/`, `android/`, `macos/`,
`windows/`, `ios/`, `scripts/`, `.github/workflows/`, `pubspec.yaml`, el
núcleo `packages/vinabike_public_core/` y `services/storefront_html/`
(`requiresReviewedChange` en `scripts/releases/reviewed_release_changes.mjs`). Cuenta
también la documentación que vive en esas rutas: un README bajo `scripts/`
pide su registro interno. El 2026-10-29 uno se commiteó sin registro y la
validación del rango habría parado la siguiente publicación de Mac, Windows y
Android; lo atajó otra sesión (`0818f3fe`).
Volvió a pasar el 2026-12-06 con `scripts/db/accounting_integrity.sql`: el
`--check-index` se había corrido antes de ese commit, y lo atajó
`prepare_erp_update.sh` (registro `accounting-integrity-check.json`). El chequeo
se corre después del último commit, no antes.
Y una tercera, el 2026-12-08, con cuatro scripts de `scripts/db/` (el copiador
de la forma de producción y el chequeo de read-backs, `4ad93f558`): lo atrapó
el `--check-index` de la 1.0.90 en el clon, con la 1.0.89 publicándose
(`db-copy-brings-production-and-deploy-checks-readbacks.json`, `e12f65adb`).
**El commit que toca `scripts/` lleva su registro interno en el mismo commit**:
cada vez que quedó para después, se encontró en la publicación.
**Desde el 2026-12-18 lo mira cada push (R-131).** La cuarta vez fueron tres
commits de una tarde (`scripts/db/deploy_invariants.sql`,
`scripts/db/test_production_shape.sh` y dos comentarios de `lib/`), y le
costaron unos 20 minutos a quien preparó la 1.0.137, que escribió registros de
cambios ajenos. El flujo «Release records» corre en cada push a `main`
`scripts/releases/check_release_records_on_main.sh`, la revisión de la
preparación desde la base de los publicadores, y queda en rojo nombrando los
archivos. No frena la web, la tienda ni las apps. Se corre igual antes de
empujar.
Un cambio sólo de `supabase/` (migraciones, Edge Functions) o de `web/` no
lleva registro propio: uno que sólo cite esas rutas falla con «Documentation
or tests alone cannot establish a shipped behavior», aunque no sea
documentación. Sí hay que refrescar la huella de un registro abierto que cite
uno de esos archivos. Pasó con el aviso de pedidos web al teléfono
(`20261009020000` + `push-notification`).
Si desde la última versión sólo hay de eso, el control de cada push lo dice y
queda en verde (2026-12-19): antes se ponía en rojo con «No reviewed release
changes exist in this range», y la única salida era inventar un registro. La
preparación de una versión sigue exigiendo al menos uno.

`--check-index` valida lo que está **en el índice de git**, no el árbol de
trabajo: hay que hacer `git add` del registro y de sus fuentes antes de
correrlo. Sin eso valida la versión anterior y dice «verified» igual; el
2026-10-02 un ítem de 186 letras pasó así y se commiteó, y el error recién
apareció al volver a validar después del commit.

**La base va con el SHA completo (2026-12-01).** `collectReviewedReleaseChanges` exige 40 letras hexadecimales. Con el corto (`--from-commit 88badaa19`) sale «An exact release baseline is required», que parece decir que falta la base. Se pasa `--from-commit "$(git rev-parse <corto>)"`.

**Siempre con `--from-commit <base>`.** Sin él, `--check-index` revisa la
forma y las huellas de los registros del índice, pero no el rango: no ve un
archivo cambiado que ningún registro cubre ni el tope de tres novedades por
módulo. El 2026-10-08 `ae0218a7` salió así con `scripts/dev/web_preview.sh`
sin registro y una cuarta novedad del sitio; lo atrapó la validación con base
del commit siguiente, que tuvo que agregar el registro y fundir novedades.

Se valida antes de **cada** commit, también uno «sólo de CI» o de
configuración: si toca un archivo que un registro abierto cita como evidencia
(un flujo de `.github/workflows/`, `firebase.json`), ese registro necesita su
hash nuevo. El 2026-10-05 un cambio al filtro del flujo de la tienda salió sin
validar y con la huella vieja; lo atrapó la validación del commit siguiente.
Un archivo puede estar citado por **varios** registros abiertos: se buscan
todos y entran al mismo commit. Abierto es el que se **agregó** después de
la base (`git diff --name-status <base> -- docs/releases/changes/`, filas
`A`); un `grep -l <ruta>` también encuentra los ya publicados, y esos no se
tocan aunque citen el archivo: el validador los rechaza («Published change
records are immutable») y no revisa su huella vieja. El 2026-10-07 un
refresco por `grep` cambió 11 registros publicados y hubo que devolverlos.
Se repitió el 2026-11-28 con 48, esta vez por un script que recorría todos
los `.json` de la carpeta buscando la ruta cambiada: un refresco de huellas
parte de la lista de filas `A`, nunca de la carpeta entera. Y la validación no va en una cadena `… | head && git commit`: el
estado de una tubería es el del último comando, así que un validador que
falla deja pasar el commit. El 2026-10-07 un arreglo del carrusel se
commiteó así con la huella vieja en `editor-html-view.json` (también lo
cita) y necesitó un commit aparte.

**La base no es el último commit «chore: publica…» que uno recuerda
(2026-10-09).** Una ronda validó sus registros contra `0e386312` (el
«publica» del 8-oct en la mañana) cuando la 1.0.18 había salido después, de
`615749ba`. Con la base equivocada, tres registros ya publicados en la 1.0.18
parecían abiertos y se les fundieron novedades y huellas nuevas (el de
categorías, el de servicios y el de WhatsApp). Nada lo atajó durante un día:
los despliegues de Firebase y de la tienda **no validan registros**; sólo los
publicadores de macOS, Android y Windows lo hacen, contra la versión
publicada. Apareció recién al preparar la 1.0.19 («Published change records
are immutable»): hubo que devolver los tres a como se publicaron y escribir
dos registros nuevos. La base se lee siempre con
`node scripts/releases/release_version.mjs --prepare --macos` (campo
`notes_base`), también para un commit que sólo publica la web.

**Desde un worktree (2026-10-29).** La preparación busca la última
publicación de Android en la rama actual. En un worktree que creó la app
(rama `claude/…`) no hay ninguna, y falla con «No prior successful Android
publication evidence is available for this paired release» aunque `main` sí
la tenga. Sin `--write` no escribe nada, así que se lee contra el checkout de
`main`: `node --input-type=module -e "import { prepareReleaseVersion } from
'./scripts/releases/release_version.mjs'; console.log((await
prepareReleaseVersion({ repoDir: '<checkout de main>' })).notes_base)"`.
`collectReviewedReleaseChanges` pide además el SHA completo de 40 caracteres
en `toCommit`; uno corto falla con «to-commit must be a full 40-character Git
commit».

La base publicada exacta es la que imprime la preparación («Notes base»):
`resolve_previous_release_commit.sh` da la última versión de escritorio y
`resolve_paired_release_notes_base.mjs` la cruza con la última de Android.
`node scripts/releases/release_version.mjs --prepare --macos` imprime su
`notes_base` por otro camino; **si las dos no coinciden, se para antes de
publicar**. El 2026-10-06 el resolvedor tomaba la primera versión que listaba
la API de GitHub, y la API puso 1.0.9 y 1.0.8 antes de 1.0.10 (no ordena por
fecha). La preparación de 1.0.11 eligió la base de 1.0.9, validó un rango con
registros ya publicados en 1.0.10 y huellas viejas, y los dos publicadores
fallaron sin publicar nada: una ronda entera perdida. Desde ese día ordena por
`published_at`.

```bash
node scripts/releases/generate_release_notes.mjs \
  --check-index --from-commit <base-publicada-exacta>
node scripts/releases/generate_release_notes.mjs \
  --from-commit <base-publicada-exacta> --to-commit <corte-exacto> \
  --platform android --output <notas.json>
```

CI vuelve a validar el rango y los hashes antes de firmar/publicar. Falta de
registro o evidencia obsoleta **bloquea** la entrega: no produce una nota
vacía de valor para que el job quede verde. No usa Gemini ni credenciales de
modelos. El texto sigue siendo escrito y revisado por la IA que implementa;
`source: ai` conserva el contrato de las apps instaladas. El log correcto es
`Release notes source: ai; provider: reviewed-change-records`. Las utilidades
históricas de generación con metadatos quedan fuera del publicador estándar.

Firebase rollback uses the previous Hosting release. Windows rollback uses the previous signed/checksummed artifact. macOS internal rollback restores the previous verified bundle retained under the per-user updater support directory. Database rollback follows the database backup/restore runbook and must not improvise destructive reverse SQL.

For a Firebase rollback, select the last release whose retained evidence and
post-deploy checks passed, restore it through Firebase Hosting release history,
then verify its `release.json` commit and rerun `just db-health production`.
