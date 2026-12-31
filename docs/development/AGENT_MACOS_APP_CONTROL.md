# Driving the app and reading Design from an agent session

Everything an agent needs to verify UI work on this repository **without**
10-minute rebuilds, without asking the owner to click, and without
re-discovering the same five traps. Read this before touching UI.

Verified working on 2026-07-30 (macOS 25.5, Flutter 3.38.5 via FVM).

> **El procedimiento vive en
> [`AGENT_VISUAL_WORKFLOW.md`](AGENT_VISUAL_WORKFLOW.md).** Este archivo
> es la referencia de cada herramienta y de las trampas que encierra.
> Si vienes a probar la app o a compararla con un frame, empieza por allá.

## Analiza antes de recargar, y recarga antes de reiniciar

**2026-08-10, costo real: dos flujos completos de AliExpress rehechos.**

`dart analyze` sobre los archivos que uno toca no basta. Agregar un valor a un
`enum` compartido rompe todos los `switch` exhaustivos del repositorio —
`ProductDuplicateMatchTier.ruledOut` rompió
`lib/modules/inventory/widgets/product_duplicate_review_dialog.dart`, un archivo
que el cambio no tocaba—. La app arranca igual y falla al compilar el hot
reload, y desde afuera eso se ve idéntico a «el reload no confirmó». El orden es:

1. `dart analyze lib test` completo cuando el cambio toca un tipo compartido
   (enum, clase sellada, firma pública). Sobre los archivos propios sólo cuando
   el cambio es local.
2. `scripts/dev/native_session.sh reload`.
3. `restart` **sólo** si el reload no basta.

Un reinicio no es gratis: borra el estado de la sesión y obliga a rehacer el
flujo entero —en el OCR de compras, volver a juntar los pedidos del día, releer
la factura y volver a pagar el análisis de IA de cada línea—. El dueño lo dijo
en esas palabras; cada reinicio innecesario le cuesta minutos y cuota.

Lo que un reload **no** recalcula es el estado ya computado: los candidatos de
una fila se resolvieron una vez y siguen ahí. Para volver a medirlos sin
reiniciar, se vuelve a disparar el trabajo desde la propia pantalla —«Buscar
pendientes», el reintento de una fila, o abrir el overlay de parecidos, que
consulta de nuevo al matcher— en vez de rehacer el flujo desde el navegador.

**Un `final` global ya leído tampoco se recalcula (2026-09-27).** Un índice
top-level o `static final` armado desde una lista `const` —
`_contractsByFamilyAndKey` sobre `kServiceQuestionContracts`— se inicializa la
primera vez que se lee y el reload no lo vuelve a correr: la lista nueva
compila, las pruebas pasan, y la app sigue usando el índice viejo. En F.2
«Tipo de eje» siguió saliendo en «De este servicio» después de pasar a
destino ficha, y casi se reportó como defecto del código. Si el cambio toca
una lista de configuración que alimenta un índice así, el `restart` es el
camino corto; después del reinicio las coordenadas de antes ya no sirven
(`shot` nuevo antes de cualquier `click`): reutilizar una del frame anterior
abrió la ficha de un producto en vez del buscador del trabajo.
Reincidencia el 2026-09-28: `kIsoWheelBsdOptions` era un `final` derivado de
un mapa y el editor siguió mostrando la lista vieja de 15 BSD tras el reload
(una ronda de verificación). Si la lista la escribes tú, hazla `const`
explícita en vez de derivarla: el reload sí la actualiza y no hay que
reiniciar ni rehacer la navegación.

**Una firma que cambia con la app de prueba en uso se reinicia
(2026-12-13).** Agregué un parámetro obligatorio al constructor de
`SupplierAvailabilityService` y sólo hice reload. La herramienta del
asistente que lee proveedores se arma una vez al iniciar la app y guarda
una función que construye ese servicio: siguió llamándolo con la firma vieja,
el error cayó en un `catch` que lo tomaba como «sin sonda», y la pregunta
real del dueño en esa misma app leyó Andes sin su buscador ni su sesión
(«no se pudo leer»). Las pruebas y mi lectura de prueba pasaban porque
construían todo de nuevo. Cuando cambia la firma de algo que una herramienta,
un servicio o un `Provider` creado al inicio ya tiene guardado, el camino es
`stop` y `start`, y la prueba en vivo pasa por el objeto que la app ya
tenía, no por uno armado para la prueba.

**Un reload rechazado deja al `restart` sin compilar (2026-10-06, costo: tres
rondas de verificación).** Quitar un campo de una clase `const`
(`_PreviewNavAction.isDivider`) hace que el reload falle con «Const class
cannot remove fields… Try performing a hot restart». El `restart` siguiente
contestó «Restarted application in 1,040ms» y la app siguió corriendo el código
viejo: la barra sobre el bloque seguía diciendo `FEATURES` en azul con el
archivo nuevo en disco. Señal: un reinicio de ~1 s tras un reload rechazado.
Ahí no sirve un segundo `restart`: `native_session.sh stop` y `start` (unos
3 min). Lo mismo cuando una aserción de Flutter deja la sesión a medias: el
`restart` queda en «Performing hot restart…» y `status` dice que el VM
service no responde — `stop` + `start`, sin repetir el reinicio.

## The three surfaces, and when to use each

**Borrar o renombrar un dibujo con la sesión abierta deja al Mac sin red (2026-12-22).**
La sesión sigue teniendo el archivo en su lista; al recargar, Flutter no lo encuentra y
reintenta sin pausa ni fin (un ciclo sin salida en su `devfs.dart`). En medio minuto gastó
los 16.000 puertos locales: ninguna app del Mac podía conectarse, el seguimiento de una
publicación murió y 31 pruebas «fallaron». Señal: `can't assign requested address`
(errno 49) en cualquier parte, y miles de `TIME_WAIT` en `netstat -an -p tcp`.
`native_session.sh reload|restart` ahora lo detecta y parte la sesión de nuevo; si pasa
por otro camino, `native_session.sh stop` devuelve la red en unos segundos.

**2026-09-06 — model and draft transitions during hot reload.** The product ficha
introduced constructor fields and controller listeners while an older editor
was open. Reload does not rerun constructors or `initState`: old instances
returned null for new non-null fields, and model edits did not refresh reference
choices until listeners were rebound. Use a backward-compatible field read and
fresh metadata hydration; rebind the affected listeners idempotently in
`reassemble` when preserving that already-open editor. Do not restart merely to
make the problem disappear. Capture the old draft before refreshing a new
category/revision key. The first refresh here lost the user's unsaved test
selections (stored product data was unchanged); the corrected transition was
verified by refreshing HV408 with 6/7/8, 11/128 and 7.1 still selected, then
binding/unbinding a reference without discarding those manual values. See the
[result](product-specs-research-2026-09-05/implementation-result.md). This is a
specific preserved-session transition, not a reason to add reassembly hooks to
every widget.

| Surface | Loop | Use it for |
|---|---|---|
| **macOS debug session** (`scripts/dev/native_session.sh`) | hot reload 2–5 s | Default for every desktop/tablet UI round. Real data, real services. |
| **iOS Simulator** (`mcp__Claude_Code_iOS_Simulator__control`) | build once, then tap/screenshot | Not installed since 2026-12-20: the owner approved removing it (13 GB, unused since 13 November). Phone layouts are checked by resizing the debug app to 384–412 px. Do not download it again (10 GB) unless he asks. |
| **Web preview** (`scripts/dev/web_preview.sh`, see `WEB_PREVIEW.md`) | release build ~10 min | Only when the browser is the point. Not an iteration loop. |

## 1. macOS debug session — the main loop

```bash
scripts/dev/native_session.sh start      # ~1-2 min the first time
scripts/dev/native_session.sh reload     # after edits · ~2-5 s
scripts/dev/native_session.sh restart    # state reset · ~3-5 s
scripts/dev/native_session.sh errors     # compile errors / exceptions
scripts/dev/native_session.sh status
scripts/dev/native_session.sh stop
```

`errors` y `log` tapan las claves antes de imprimir (2026-12-03). Una
excepción del websocket de realtime trae su URL entera, con
`apikey=<clave de la app>`, y `errors` la dejaba tal cual en el transcript del
agente. Quien lea el log por otro camino (`tail` directo del archivo) hace lo
mismo: nunca se imprime una línea con `apikey=` o un `eyJ…`.

La sesión canónica usa por defecto el mismo gateway moderno del release. El
owner acepta sólo los defines cerrados; no acepta un fragmento arbitrario de
shell. La clave pública se resuelve en el proceso que lanza la sesión, primero
desde `NATIVE_SESSION_SUPABASE_PUBLISHABLE_KEY` y luego desde el Keychain
aprobado, y no se escribe en el repositorio ni en el log. Por eso el arranque
normal es simplemente:

```bash
scripts/dev/native_session.sh start
```

Si la entrada de Keychain no existe, el launcher falla antes de compilar en vez
de abrir una sesión cuyo primer mensaje inevitablemente fallará. Un valor de
entorno explícito sigue siendo válido para una sesión acotada.

El asistente legado queda disponible sólo como rollback explícito y visible:

```bash
NATIVE_SESSION_AI_AGENT_GATEWAY_ENABLED=false \
  scripts/dev/native_session.sh start
```

Un hot reload no puede cambiar un `dart-define`: para activar o revertir este
rollout se reemplaza deliberadamente la sesión completa.

The session lives in a detached `screen` named `payroll`. The owner can take
it over at any time with **`screen -x payroll`** (`Ctrl+A`, then `D` to
detach). Both sides share the same terminal, so nobody has to hand over.

Traps this encodes, each of which cost a full round when hit:

1. **Never pipe `flutter run` to `tee`.** Losing the TTY silently disables the
   single-key commands: `r` does nothing, forever. Logging goes through
   screen's own `logfile` directive (macOS ships screen 4.x, which has no
   `-Logfile` flag — it must come from a `screenrc`).
2. **Keys need `-p 0`:** `screen -S payroll -p 0 -X stuff 'r'`. Without the
   window selector the keystroke is swallowed.
3. **One session at a time.** If VS Code is running its own debug session,
   stop it first (⏹). `start` refuses instead of creating a second one.
4. **A hot reload rebuilds the routed page**, so the module returns to its
   default scope. Re-navigate before judging what you see.
5. **A wedged incremental compiler looks like a dead session, and isn't**
   (2026-07-31). Symptom: `reload` times out, the log freezes mid
   `Performing hot reload... ⣷⣯`, and **the app keeps running and answering
   screenshots** — so every capture shows the OLD code and nothing you write
   ever appears. `flutter run` never reports it. More reloads do nothing.

   Run **`native_session.sh doctor`**, which names the cause instead of
   guessing: it checks whether the log is still growing, probes the VM service
   with a **read-only `getVM`**, and prints `COMPILADOR TRABADO — Error while
   starting Kernel isolate task` when the kernel task is stuck. The only fix
   is restarting the process: `native_session.sh stop && native_session.sh start`.

   > **`doctor` no pide un `reloadSources`, y no debe pedirlo.** Una versión
   > anterior lo hacía «para comprobar», y eso disparaba un segundo reload
   > encima del que ya corría: los dos morían y el doctor reportaba trabado un
   > compilador que él mismo acababa de trabar. Un diagnóstico es de sólo
   > lectura — si para medir algo hay que moverlo, no se está midiendo. El
   > script actual usa `getVM`; esta guía decía lo contrario hasta el
   > 2026-08-01.

6. **La app puede arrancar sin que el tool llegue a su loop interactivo**
   (2026-08-01). Síntoma engañoso: `status` dice `app: pid NNNNN` —está viva y
   cargando datos reales— pero `vm: sin URI en el log`, y **todo
   `app_control.sh` queda inservible** porque va por el VM service. No es que
   la app haya fallado: es que `flutter run` nunca imprimió la línea
   `A Dart VM Service … is available at:`.

   Cómo se confirma en dos comandos, sin tocar nada:

   ```bash
   lsof -nP -p <pid> -a -iTCP -sTCP:LISTEN     # sí escucha: 127.0.0.1:NNNNN
   curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:NNNNN/   # 403
   ```

   El `403` es la prueba: el puerto existe, pero el VM exige el **código de
   autenticación**, y ese código **sólo viaja en la línea de stdout que nunca
   salió**. No se puede reconstruir ni adivinar. Otra señal del mismo cuadro:
   `screen -S payroll -p 0 -X stuff 'h'` deja una `h` literal al final del log
   en vez de imprimir la ayuda — el proceso no está leyendo teclas.

   **La única salida es reemplazar la sesión deliberadamente**
   (`stop` y luego `start`, comprobando antes los PID y la `screen`), y **exigir
   la URI del VM antes de seguir**. Con el build caliente cuesta poco. Lo que no
   se puede es seguir trabajando «a ciegas» sobre una app que responde a la
   vista pero no al control: cada `read`/`shot` fallaría y se leería como un
   defecto de la pantalla.

7. **`stop` dejaba huérfano todo el árbol, y por eso el `start` siguiente se
   negaba** (2026-08-01). `stop` era una sola línea: `screen -S <s> -X quit`.
   Eso mata **screen**, no a sus descendientes: `login → flutter → frontend`
   pasan a colgar de `init` y siguen vivos. Se observó **dos veces en una
   jornada** —dos árboles completos quemando CPU— y el síntoma con el que
   aparece es engañoso: el `start` siguiente responde `hay una app debug viva
   sin sesión screen`, que se lee como «quedó una app abierta» cuando en
   realidad quedó un `flutter run` entero.

   Peor: una vez que screen murió, **ya no hay manera de saber qué
   descendientes eran suyos** sin adivinar por patrón — y matar por patrón es
   justo lo que este runbook prohíbe, porque acierta a la sesión del dueño con
   la misma facilidad.

   El owner corregido hace las cuatro cosas en orden: **captura el árbol antes
   de tocar screen**, pide salida grácil con `q` (que es como `flutter run`
   termina solo, cerrando la app y liberando el VM service), y sólo si no salió
   cierra screen y termina **ese** árbol, hoja primero; al final **verifica que
   no quede descendiente y lo dice si queda**. Un `stop` que informa éxito sin
   comprobarlo es exactamente lo que produjo los huérfanos.

   Do **not** blame `screen -ls` saying `(Attached)`. An attached owner does
   NOT block reloads — that misreading cost a full round on 2026-07-31, and
   `doctor` now prints the attach as informational precisely so nobody
   confuses it with the cause again.

8. **Nunca pongas `reload`/`restart` dentro de un loop o background task**
   (2026-08-01). Un loop dejado esperando sobrevivió al primer reemplazo y,
   como la sesión nueva reutiliza el nombre `payroll`, le inyectó una `r`
   durante el build. La sesión recién creada llegó al VM y quedó trabada de
   inmediato en `Performing hot reload...`; repetir `stop && start` sin matar
   primero el productor sólo recreó el mismo defecto.

   `native_session.sh reload` ya espera y confirma una sola ronda. Si queda
   colgado, **interrumpe primero el comando, loop o task que envió la tecla**;
   después usa `doctor` y reemplaza la sesión una vez. Nunca dejes un poller
   que ejecute acciones: observar `status` puede repetirse, enviar `r`/`R` no.

9. **Recicla la sesión (`stop && start`) en rondas pesadas de WebView**
   (2026-08-05). Un hot restart (`R`) reinicia el código Dart pero **no corre
   `dispose()`**: cada restart puede dejar huérfano el WKWebView nativo de
   cada workspace abierto, y esa memoria no vuelve nunca dentro del mismo
   proceso. Costo real: tras ~24 h de sesión con 5 recorridos completos de
   AliExpress y ~6 hot restarts, el proceso llegó a **41 GB de RSS**, macOS
   agotó la memoria del sistema y pausó todas las aplicaciones — los
   «cuelgues» que parecían bugs del flujo OCR eran el proceso congelado por el
   sistema. Regla: antes de una ronda que navegue mucho dentro de WebViews
   (importación AliExpress, pruebas largas del navegador), y después de 2-3
   hot restarts con workspaces de navegador abiertos, reemplaza el proceso
   completo. En producción no aplica (no hay hot restart) y desde el
   2026-08-05 la app además se defiende sola: `MemoryHygiene` (watchdog de RSS
   + `didHaveMemoryPressure`) libera las cachés transitorias registradas, el
   ImageCache del framework y la caché en memoria de los WebView.
   **También se recicla al partir el día** (2026-12-29): una sesión de 36 horas,
   sin WebView de por medio, ocupaba más de 4 GB; con seis chats probando a la
   vez el Mac llegó a carga 99 y 11 GB de intercambio, y ni el hot reload
   contestaba.

10. **Una sesión lanzada por el agente no puede hacer hot reload en esta
    máquina** (2026-08-06). macOS protege los contenedores de las demás apps:
    un `flutter run` lanzado desde el shell del agente (hijo de Claude.app, con
    o sin sandbox propio) no puede escribir el DevFS en
    `~/Library/Containers/com.vinabike.vinabikeErp.debug/Data/tmp/` — «Operation not
    permitted». El arranque en frío funciona (instala por el bundle), pero el
    **primer** `r`/`R` imprime «Flutter failed to create file/directory at
    .../Data/tmp/...» y `flutter run` **muere**, llevándose el `screen`. El
    síntoma engaña doble: parece que «algo mata la sesión a los minutos», y el
    primer archivo que DevFS intenta crear (p. ej. un asset) parece el
    culpable. Costó cinco sesiones en una noche. Opciones reales: (a) el dueño
    lanza `scripts/dev/native_session.sh start` desde su Terminal y el agente
    se adhiere con `screen -x` — el modo histórico, con reload de 2-5 s; (b) el
    dueño concede a Claude acceso a datos de otras apps / Full Disk Access
    cuando macOS lo pregunte; (c) sin permiso, el agente trabaja sólo con
    arranques en frío (~1-2 min por iteración de código; navegar y probar no
    necesita reload).

11. **Nunca vacíes `.tmp/native-session/run.log`** (2026-08-06). `app_control.sh`
    saca la URL del VM service de ese archivo: truncarlo para «leer el log
    limpio» deja toda la herramienta ciega con «sin VM service en el log», y
    los `tap`/`read` fallan en silencio mientras la sesión sigue viva. Para
    leer sólo lo nuevo, usa `tail -c`/`tail -n` o marca la posición antes de
    empezar; para empezar de cero, reemplaza la sesión (`stop && start`), que
    reescribe la línea del VM service.

12. **Una app de debug colgada se cierra en cuanto el error queda capturado**
    (2026-10-06). Una aserción de Flutter lanzada en plena medición (layout)
    deja el frame a medias, el `run.log` se corta en medio de la pila y el
    proceso empieza a comer memoria: llegó a **35 GB en ~12 minutos**, un
    minuto después de un arranque limpio, mientras el agente leía el código de
    Flutter con la app colgada abierta. macOS agotó la memoria, pausó todas
    las apps (Claude incluido) y la ronda se perdió. No era «llevar mucho rato
    sin relanzar»: era el cuelgue. Regla: copia la pila (`errors`, `log`), haz
    `stop` **antes** de investigar y reproduce el error en una prueba de
    widgets, que tarda segundos y no deja proceso vivo; vuelve a la app sólo
    para verificar el arreglo y ciérrala al terminar. Mira el RSS
    (`ps -o rss= -p <pid>`) cuando una pantalla deje de responder.

### Debug y la app instalada no comparten identidad (2026-08-27)

La copia instalada y el build Debug llegaron a ejecutarse simultáneamente con
el mismo bundle ID, `com.vinabike.vinabikeErp`. Para macOS eran la misma app:
ambas quedaron dentro de un solo sandbox y escribieron el mismo registro de
Supabase en SharedPreferences. El último inicio de sesión reemplazaba la sesión
persistida de las dos; la otra ventana podía conservar el usuario antiguo en
memoria hasta un reinicio o refresh y entonces cambiar de cuenta. El mismo
choque alcanzaba preferencias, SQLite y datos persistentes de WebKit.

La separación obligatoria es:

- Debug: `com.vinabike.vinabikeErp.debug`;
- Release y Profile: `com.vinabike.vinabikeErp`.

La identidad se resuelve por configuración en
`macos/Runner/Configs/{Debug,Release}.xcconfig`; no se arregla cambiando sólo la
clave local de Supabase, porque eso dejaría todas las demás cachés compartidas.
`native_session.sh start` lee los build settings efectivos de Xcode y falla
antes de lanzar Flutter si Debug y Release vuelven a coincidir o si cambia la
identidad estable de Release.

El primer arranque con la identidad separada crea un contenedor Debug limpio;
no copies preferencias desde el contenedor Release, porque eso reintroduciría
la sesión y datos locales que justamente se aislaron. Las dos apps pueden quedar
abiertas con usuarios distintos. Sus ejecutables aún se llaman
`vinabike_erp`, así que todo control sigue resolviendo la ruta Debug y el PID
exactos, nunca el nombre del proceso.

### Verifying dark and compact without leaving a trace

Both are required before a surface is declared done, and both are reachable
from the same session:

- **Dark**: Configuración → Apariencia → `Oscuro`. It writes the owner's
  persisted preference, so **put it back on `Claro` when you finish** — the
  app is theirs, not a test rig. El atajo es el pie del menú lateral:
  `app_control.sh tap --key sidebar-appearance-entry` (por `--label
  "Apariencia"` toca el texto, no el botón) y en la hoja, `Sistema · Claro ·
  Oscuro`; se cierra con `key 53`.
- **No se cambia tamaño ni tema con una ficha de trabajo sin guardar**
  (2026-12-15, R-96). El router vuelve a pasar la ficha por su guardia de
  salida, la guardia abre su diálogo en medio del dibujo y la app de prueba
  ya no abre diálogos ni el menú de Apariencia hasta un `restart`. Primero
  se achica la ventana o se cambia el tema, y después se escribe en la ficha.
- **Otro tamaño, claro u oscuro: `view`, sin mover la ventana (2026-12-30).**
  La ventana es del dueño, y con la pantalla del Mac bloqueada, o con él en
  otro espacio, macOS ni la muestra: esa noche no se podía mirar un teléfono.
  La app se dibuja sola a ese tamaño, en la página en que estaba, y el tema no
  toca la preferencia de nadie (`lib/dev/agent_frame.dart`):

  ```bash
  scripts/dev/app_control.sh view 384x832 dark   # el celular del dueño, oscuro
  scripts/dev/app_control.sh shot salida.png --scale 2   # sólo la app, a 2 px por punto
  scripts/dev/app_control.sh view 1246x780       # más ancha que la ventana: entra achicada
  scripts/dev/app_control.sh view off            # como estaba; un `restart` también
  ```

  `read`, `find`, `tap` y `enter-text` siguen igual. Las coordenadas de `click`
  se leen de un `shot` sin `--scale`. Las áreas seguras van en cero y no hay
  teclado: eso, y el gesto de verdad, se ven en el emulador.
- **`resize` cambia la ventana de verdad**, para lo que depende de ella (una
  vista nativa, los menús del sistema):

  ```bash
  scripts/dev/app_control.sh resize 430 928
  ```

  `app_control.sh geometry` prints the pid and confirms the new size. Restore
  the size it had afterwards.

  **Anota `geometry` antes y devuelve tamaño y posición (2026-12-10).** El
  tamaño de partida no siempre es 1672x928; ese día era 1498x858. `resize`
  cambia sólo el tamaño, y después de una ronda de capturas la ventana quedó
  igual de grande pero corrida a `x = -133`, con un borde fuera de la
  pantalla del dueño. La posición se devuelve con System Events sobre el pid
  exacto, igual que hace `resize`: `set position of window <la más grande>
  to {x, y}`.

  Do not address `front window` yourself. On 2026-08-01 the exact debug process
  retained a residual 66×20 window while its real Flutter frame was 1360×768;
  `window 1`, process-frontmost, and name-based resizing all selected the
  residue and made working controls look broken. The wrapper resolves the
  exact debug PID and chooses its largest accessible window for `geometry`,
  `resize`, OS screenshots and OS-input fallback.

**Lo que cambia lo que el dueño ve se avisa antes y se deshace al tiro
(2026-11-07).** El dueño mira la sesión de debug mientras el agente trabaja.
Probando el selector «Inteligente | Normal» del correo, dejé la app en
«Normal» (la bandeja de antes) varios minutos y la reinicié así, con el menú
abriendo la bandeja vieja. Él lo leyó como que había deshecho todo el correo
nuevo y se enfureció. Antes de una prueba que cambie lo que la app muestra (un
modo, una preferencia guardada, el tema, el tamaño de la ventana) se dice en
el chat, y apenas termina la captura se vuelve exactamente al estado en que
estaba, antes de reiniciar o de seguir con otra cosa.

## 2. Eyes and hands on the running app

```bash
scripts/dev/app_control.sh shot out.png      # the app's own rendered frame
scripts/dev/app_control.sh geometry          # pid · window · frame size
scripts/dev/app_control.sh click X Y         # current `shot` only; never reuse
APP_CONTROL_MOUSE=1 APP_CONTROL_PRESS_MS=200 scripts/dev/app_control.sh click X Y
                                             # un mouse, apretado como una persona
scripts/dev/app_control.sh scroll X Y -5
scripts/dev/app_control.sh hscroll X Y 300   # lista horizontal: + muestra lo de la derecha
scripts/dev/app_control.sh drag X Y X2 Y2
scripts/dev/app_control.sh hover X Y [X2 Y2] # pasa un mouse sin apretar
scripts/dev/app_control.sh type "texto"
scripts/dev/app_control.sh key 36            # 36 return · 53 esc · 48 tab
scripts/dev/app_control.sh choose-file /ruta/absoluta/cartola.png
scripts/dev/app_control.sh web-eval 'js'     # la página de una vista web nativa (la «Vista HTML» del editor)
scripts/dev/app_control.sh web-shot out.png  # esa página: en `shot` sale en blanco
```

### Una lista horizontal no construye lo que no se ve (2026-10-06)

Los chips de diapositivas del carrusel (y cualquier fila horizontal con scroll)
sólo construyen los que caben: `find --label` del tercero respondía «sin
coincidencias» aunque `read` lo listara. La rueda vertical (`scroll`) no la
mueve. `hscroll X Y 300` manda el desplazamiento horizontal por el mismo canal
(`ext.vinabike.input.scroll` con `dx`) y después `tap --label` lo encuentra.
No se arrastra la fila para moverla: los chips llevan asa de «Reordenar» y un
arrastre puede cambiar el orden de las diapositivas en producción.

Un campo sin `ValueKey` cuyo texto es sólo el `labelText` de su decoración
(el buscador de la biblioteca de imágenes) no lo encuentra `enter-text
--label`. Con la app al frente, `click` sobre el campo en el frame actual y
luego `type "texto"` sí escriben; `read` lo confirma (`= texto · [campo con
foco]`).

### `hover`: un mouse sintético dentro de la app (2026-10-01)

Un defecto de hover (filas que se encienden, menús que se arman al entrar)
no se veía sin mover el cursor real del dueño, que suele estar usando el
Mac. `hover` manda un mouse propio (`ext.vinabike.input.hover`, dispositivo
9301) por el canal de depuración: recorre de `X Y` a `X2 Y2` en 24 pasos de
16 ms y **se queda donde terminó**, así que la fila sigue encendida en el
`shot` siguiente; `APP_CONTROL_HOVER_LEAVE=1` lo retira. Con
`APP_CONTROL_SETTLE=0` el `shot` cae justo al terminar el barrido, que es
cuando se ve lo que deja una animación de salida. La extensión se registra
al arrancar: después de agregarla hace falta un hot restart, no un reload.

### Un `tap` que responde `ok` y no hace nada es de la app (2026-11-16)

Con el cursor en el campo «Para» de Redactar, `tap --key` sobre una
sugerencia, sobre CC/CCO y sobre «Cerrar» respondieron `ok` y no pasó nada; un
`click` igual funcionó en cuanto el campo perdió el foco. Parecía la
herramienta (toques de tipo touch) y no lo era: el clic de un mouse real se
perdía igual. Las asas invisibles del campo nacían con una zona de
`CopyableTextScope` del tamaño de la pantalla y ganaban la arena
(`lib/shared/widgets/copyable_text_scope.dart`). Si un toque válido no hace nada, se reproduce en una
prueba de widgets con la estructura real (el `CopyableTextScope.host` del
armazón, `showDialog`, `TargetPlatformVariant.only(TargetPlatform.macOS)` y
`kind: PointerDeviceKind.mouse`) y se mira quién gana con
`debugPrintGestureArenaDiagnostics = true`. Costó media ronda.

### Evaluar una expresión dentro de la app: `app_eval.mjs` (2026-12-13)

**Corrige las dos notas de abajo** (2026-12-02 y 2026-12-05), que dicen que
el servicio de la VM no evalúa código y que los `debugPrint` de la app no
llegan a ninguna parte. El 2026-12-13, con la sesión abierta por
`native_session.sh start`, las dos cosas funcionaron:

- `node scripts/dev/app_eval.mjs <uri de la librería> <archivo>` evalúa una
  expresión Dart en el alcance de esa librería (ve sus clases y sus imports)
  por la dirección que `flutter attach` deja en el log de la sesión. Una
  función asíncrona llamada al tiro, `(() async { … })()`, deja correr varias
  sentencias. Devuelve una referencia, no el valor: el resultado se imprime
  con `debugPrint('MARCA …')`. Con `--value '<expresión>'` se espera un
  `Future` y se muestra lo que da, entero; `--out archivo` lo guarda sin que
  pase por la terminal (2026-12-31). Así se leyó un adjunto del correo del
  taller con la sesión de la app, en segundos y sin tocar la pantalla.
- Lo que la app imprime queda en `.tmp/native-session/app.out` (la sesión la
  abre con `open --stdout`); `native_session.sh log` no lo trae porque sólo
  muestra lo de `flutter attach`. Se lee con
  `scripts/dev/native_session.sh out [n] [texto]`, que tapa las claves igual
  que `log`.

Para qué sirvió: probar el navegador sin ventana contra el portal de un
proveedor sin pasar por el asistente. Cada pregunta al asistente tardaba unos
40 s y costaba plata del modelo; la misma lectura llamada desde acá tardó
3 s, y en una hora dejó medido cómo busca ese portal (por comienzo del
nombre, en Windows-1252, páginas de 10). También dejó borrar las cookies de
ese portal en la app de prueba para repetir un ingreso desde cero.

**Para pasarle un archivo a la app** (2026-12-21): la app de prueba no lee el
disco fuera de su caja y el selector de archivos no se maneja por identidad.
Se sirve la carpeta con `python3 -m http.server 8377 --bind 127.0.0.1` y, desde
una librería que importe `supabase_flutter`, se baja con
`SupabaseStorageClient('http://127.0.0.1:8377/storage/v1', {}).from('b').download('foto.jpg')`;
el archivo va en `storage/v1/object/b/foto.jpg`. Así se probó la lectura de una
foto con el formulario real, sin tocar la pantalla.

**Un complemento con cámara se prueba sin teléfono** (2026-12-21): una app mínima
con sólo esa pantalla compila en 90 s, contra varios minutos del ERP entero, y
corre en `~/Library/Android/sdk/emulator/emulator -avd <nombre> -read-only
-no-window -no-snapshot -camera-back virtualscene -camera-front emulated`. Con
`-camera-front none`, CameraX no parte: «Expected camera missing from device».
`adb emu rotate` la acuesta, y ahí apareció un desborde que la prueba no tenía.

Límites: corre contra producción con la sesión de quien abrió la app, así
que sólo lecturas; lo que mueve plata, le escribe a un cliente o borra sigue
yendo por su control. El «No compilation service available» (113) del
2026-12-02 era por llamar a `evaluate` por HTTP: el compilador lo registra
`flutter attach` y sólo se llega a él por el WebSocket, que es el que usa
`app_eval.mjs` (comprobado el 2026-12-31 con la misma expresión por los dos).

### Lo que cambia algo con la sesión del dueño va por un control (2026-12-02)

Para crear en Meta la plantilla `taller_presupuesto_pdf_v3` hacía falta la
sesión del dueño. Eso se hace por un control de la app, no evaluando código. Si
el control no existe, se agrega en la app y se recarga
(`native_session.sh reload`).

En este caso bastó sumar la v3 a `ownTemplateNames` del aviso «Presupuesto
listo». Con eso, «Avisos y garantía» mostró «Crear plantillas en Meta», y un
`tap --key workshop-notices-create-templates` la mandó a revisión.

Esa página le vuelve a preguntar a Meta sólo al construirse, y tocar su ítem
del menú no la reconstruye. Para refrescar `whatsapp_template_reviews` se abre
otra página del mismo menú y se vuelve.

Costo: una vuelta.

**Para leer el estado en vivo, una etiqueta de accesibilidad (2026-12-05).**
Tampoco llegan los `debugPrint` de la app: la sesión la abre con `open` y
`native_session.sh log` sólo trae lo de `flutter attach` (cero líneas
`[AI_CTX]` en 2.000). Lo que sí funcionó: sumar el estado, marcado
`// TEMP-DIAG`, a la etiqueta `Semantics` del control que se investiga,
`native_session.sh reload` y `app_control.sh read --filter "<etiqueta>"`. Dijo
en un paso por qué el selector de modelo no pedía nada (`st=ready req=false
err=-`: el pedido nunca había corrido). Para saber si la app llamó al
servidor, `scripts/db/hosted_logs.sh` sobre `function_edge_logs` por
`log_attributes['request.url']` (en esa fuente no hay `request.path`). Antes de
cerrar, `grep -rn TEMP-DIAG lib` vacío.

### `type` y `key` se caen solos; `enter-text` no (2026-08-21)

`type` y `key` son los **únicos** subcomandos que salen por AppleScript
(`System Events`). Esa autorización es del proceso que corre el shell, así que
puede estar concedida a una sesión y **denegada a la siguiente sin que cambie
nada en el repo**: `osascript` devuelve `-1743 Not authorized to send Apple
events`, `app_control.sh type` lo traga con `>/dev/null 2>&1` y sale 1 **en
silencio**. El campo se ve enfocado, con cursor y borde activo, y el texto
simplemente no llega — se parece exactísimo a un `TextField` deshabilitado.

`click`, `tap`, `scroll`, `drag`, `find`, `read` y `enter-text` van por el
canal de depuración de Flutter y siguen funcionando con la autorización
denegada. Por eso el síntoma es «los clics andan pero no puedo escribir», que
manda a buscar el defecto en la app.

Escribe siempre con `enter-text --key`, no con `type`:

```bash
scripts/dev/app_control.sh enter-text --key ai-assistant-message-input \
  --text "contacta al cliente Test"
scripts/dev/app_control.sh tap --label "Enviar mensaje al asistente"
```

Confirma con el eco que imprime (`texto ingresado (N caracteres) en <key>`).
`type` queda para el caso en que **no haya** `ValueKey` y haga falta el camino
real del sistema operativo; comprueba entonces su salida en vez de descartarla.

Costó cinco rondas el 2026-08-21 dando por rota la app.

**Y cuando `type` sí llega (2026-09-19), puede llegar a otro lado.** Un clic
por coordenada sobre un campo no garantiza el foco: las letras cayeron en el
buscador global de la app, que se abre con cualquier tecla, y quedaron
escritas ahí («Esunaportedecapitalmio…», sin espacios). Se cierra con
`key 53`. `enter-text --label` tampoco sirve para un campo cuyo rótulo es el
`labelText` del `InputDecoration`: ese `Text` no es editable ni tocable. Hace
falta la `ValueKey`; si la llave lleva un id interno
(`bank-reconciliation-ai-answer-<sha12>:<fila>`), se calcula con la misma
sonda que usa el servicio sobre el PDF, en vez de probar coordenadas.

**`type` pierde los espacios también con el foco correcto (2026-11-02).** El
motivo de anular una cotización llegó al campo del diálogo, el que tenía el
foco, como «Pruebainternadelsistema…»: la causa no es el foco sino el camino
de AppleScript hacia un campo de Flutter. Costó una ronda: el campo era nuevo y
no tenía `ValueKey`, así que no quedaba `enter-text`. Un campo que un agente va
a llenar lleva su llave desde el primer commit (`customer-quote-dialog-text`);
sin ella, el único camino es palabra por palabra con `key 49` entre medio.

**Palabra por palabra también pierde letras y borrados (2026-11-09).** Fue en
el campo «Mensaje» del chat (`ChatWindow`), que no tiene `ValueKey`, en la
prueba de respuesta por Instagram:
- Una letra con tilde corta el `type`: con «envío» se perdió todo lo que venía
  después, sin error. En ese campo se escribe sin tildes o se le pone la llave.
- Cuarenta `key 51` seguidos borraron 11 letras de 26. Para vaciar el campo:
  `osascript -e 'tell application "System Events" to keystroke "a" using command down'`
  (después de un `key` que enfoca la app) y un solo `key 51`.
- Palabra por palabra, con `sleep 0.3` entre `type` y `key 49`, llegó entero.

Antes de tocar «Enviar», se mira el campo en un recorte del `shot`.

**Texto con tildes en un campo sin llave: se pega (2026-11-09).** Así se llenó
una pregunta nueva de la página de privacidad en el editor del sitio, cuyos
campos (`_EditorTextField`) no tienen `ValueKey`:
1. Se guarda lo que el dueño tenía en el portapapeles con `pbpaste`.
2. `printf '%s' "texto" | LC_CTYPE=UTF-8 pbcopy` deja el texto listo.
3. Se toca el campo con un `click` leído del `shot` actual, y se manda
   `keystroke "a" using command down` y después `keystroke "v" using command down`.
4. Al terminar, se devuelve el portapapeles del dueño con `pbcopy`.

Llegó entero, con tildes y párrafos, a la primera.

Otras dos trampas de ese mismo trabajo:
- **`scroll` con un número positivo sube.** Para bajar una lista se usa un
  número negativo (`scroll X Y -15`); el valor por omisión es -5.
- **Un `type` sin foco abre el buscador general.** Pasó con «privacidad»
  escrito sobre «Ir a página» y se cierra con `key 53`. En ese diálogo las
  páginas legales (nosotros, términos, privacidad, devoluciones, envíos) van
  al final de la lista.

**Una tecla con Mayúscula no abre el buscador; escríbela dentro de él
(2026-09-26).** Las acciones rápidas se abren con «/», que en el teclado
español es Mayúscula+7. `keystroke "/"` enviado sin un campo enfocado se
pierde a ratos —1 de cada 5 en una medición; cero veces con una letra—, y
se parece exactamente a «el atajo no captura»: costó tres rondas buscando
el defecto en `GlobalSearchShortcut`. Abre el buscador con una letra (`a`),
bórrala (`key 51`) y escribe `/tarea` ya dentro del campo enfocado. Antes de
cada tecla, pon la app al frente por su PID; y lee el resultado con `read`
(«ACCIONES RÁPIDAS»), no lo supongas.

**`read` ve más que `find`.** `read` recorre la semántica, que incluye las
filas que un `ListView` mantiene en caché fuera de pantalla; `find`, `tap` y
`enter-text` sólo aceptan lo que el hit test alcanza. Si `read` muestra la
fila y `find` dice «sin coincidencias», la fila está arriba o abajo del
viewport: desplaza **sobre la lista** (`scroll X Y N`, positivo sube, negativo
baja) y vuelve a buscar.
**Precisión 2026-10-03:** `find` también puede devolver una fila de esa caché
(«Cirilo Marte», arriba del encabezado fijo de la lista de clientes, con sus
coordenadas) y aun así `tap --label` responde «sin coincidencias: nada que
controlar». Que `find` la encuentre no prueba que esté a la vista: compáralo
con el `shot` y toca una fila que se vea.

**Un comando guardado en una variable no corre en zsh, y una captura con nombre
repetido miente (2026-12-18).** `A="bash scripts/dev/app_control.sh"; $A key 53`
no separa la variable en palabras: zsh busca un programa que se llame así,
entero, y con `>/dev/null 2>&1` no queda rastro. Ninguna tecla llegó a la app, y
el `shot` siguiente, también silenciado, no escribió nada: la imagen que se leyó
era la de una prueba anterior con el mismo nombre y mostraba otra búsqueda.
Costó dos rondas sospechando del pegado. Cada línea lleva el comando entero, la
salida de `shot` se mira (imprime la ruta y el tamaño) y cada captura lleva un
nombre nuevo.

### El selector de archivos es una ventana del sistema (2026-08-01)

`Elegir archivo` abre un panel de macOS que no pertenece al árbol semántico de
Flutter. No intentes manejarlo con coordenadas guardadas ni mandes
`Cmd+Shift+G` a ciegas: con el panel abierto detrás de Claude, el atajo terminó
seis veces en el buscador interno de Claude y luego otro intento perdió varios
minutos bajando carpeta por carpeta.

Abre el panel tocando el botón Flutter por identidad y entrega el archivo con
el owner versionado:

```bash
scripts/dev/app_control.sh tap --label "Elegir archivo"
scripts/dev/app_control.sh choose-file \
  /Users/Claudio/Dev/bikeshop-erp/tmp/pdfs/cartola_analysis/page-01.png
```

**2026-09-04 — Galería y Archivo no exponen el mismo panel nativo.**
`ImagePicker` puede abrir un `AXSheet` con descripción `open` dentro de la ventana,
mientras `FilePicker` abre una ventana `Open`. El wrapper reconoce ambas formas
antes de enviar teclas y al comprobar el cierre. Buscar sólo ventanas por nombre
rechazaba una Galería correctamente abierta; no era un fallo del adjunto.

`choose-file` exige un archivo real y una ruta absoluta, resuelve el panel
`Open` del PID debug exacto, lo trae al frente y abre `Go to Folder`. **La ruta
se pega desde el portapapeles en una sola operación; no se teclea carácter a
carácter.** Teclearla compite con la animación de la hoja y pierde caracteres,
mientras que `Cmd+Shift+G` + paste ya fue el mecanismo probado. El owner
preserva y restaura todos los formatos del portapapeles, confirma el archivo y
falla si el panel no se cerró. No lanza otra copia de la app ni toca una
ventana de Claude o Terminal. Después confirma el resultado por semántica
(`read`) —por ejemplo, nombre del archivo y cantidad de movimientos— antes de
seguir.

El PID debe permanecer en el *specifier* de AppleScript en cada acceso. No
guardes `first process whose unix id is …` en una variable para reutilizarla:
System Events serializa después esa referencia por **nombre**, y si la copia
instalada y la debug se llaman ambas `vinabike_erp`, `tell targetProcess`
resuelve la primera homónima. El síntoma engañoso fue `name of every window`
como lista anidada y `-1700`, aunque el PID inicial era correcto. Tampoco uses
`open -a` para enfocar: aunque Debug y Release ya tienen identificadores
distintos, ambos ejecutables conservan el nombre `vinabike_erp` y resolver por
nombre puede activar la copia instalada. `choose-file` mantiene ahora el
predicado de PID inline y enumera cada ventana por índice; esta trampa costó una
ronda completa el 2026-08-01.

**Varios archivos a la vez (2026-09-18).** Para un selector que acepta
varios (Conciliación bancaria → «Elegir archivos»), copia sólo los archivos
deseados a una carpeta propia y pasa **la carpeta**:
`app_control.sh choose-file /ruta/a/la/carpeta`. El owner entra a la carpeta,
selecciona todo y abre. Dos trampas, cada una costó un intento: sin la `/`
final, «Go to Folder» se queda en la carpeta padre con la carpeta resaltada y
`Cmd+A` elige los archivos del padre (una captura de pantalla terminó enviada
a Veryfi como si fuera una cartola); y en la vista de columnas el foco queda
fuera de la carpeta, así que `Open` sigue deshabilitado hasta mover el foco
con la flecha derecha. El owner ya hace las dos cosas.

### Tap by identity; pixels are a one-frame fallback (2026-07-31)

```bash
scripts/dev/app_control.sh find --label "Confirmar semana"
scripts/dev/app_control.sh find --key payroll-confirm-week
scripts/dev/app_control.sh tap  --key payroll-confirm-week
scripts/dev/app_control.sh enter-text --key ai-assistant-message-input \
  --text "Resume los trabajos activos"
```

**Why a reused `click X Y` keeps missing.** `shot` returns physical pixels —
1360×757 on one run, 3024×1632 on a Retina display, 2312×1410 after a resize —
while Flutter hit testing uses logical coordinates. The script bridges those
spaces for the **current** frame: the normal app backend queries the live DPR
and divides the physical frame coordinates before creating `PointerEvent`s;
the OS backend maps the same physical pixels into the current window and title
bar. That translation does not make a saved coordinate durable. Navigation,
layout, resize, display/DPR changes or an app restart can move the target, so a
coordinate read from an earlier capture is stale. On an app running against
**production**, reusing one caused the 2026-07-30 navigation tap to land on
`Quitar de la semana` and write for real.

**Since 2026-10-13 a coordinate outside the current frame is refused**
(exit 3, «cae fuera del frame actual (WxH): toma un shot nuevo»), and the
script does not fall back to OS events. That day the window had been resized
to a phone between two shots — someone else was using the debug app — and a
click aimed at the desktop chat header (2247, 184 on a 2456-wide frame) went
to a point past the right edge of an 828-wide one: the synthetic pointer hit
nothing and the round was lost guessing why. The guard only catches a frame
that shrank; one of the same size but another layout still needs `tap`, or
a fresh `shot` read before the click. A window that changes size by itself
means a person is on the app: stop driving it.

`find` resolves the target from the live element tree by `ValueKey<String>` or
by semantic/`Text` label, and prints its real rectangle in logical coordinates.
`tap` locates and taps in one step, and **prints what it hit** — so you keep
awareness of where the event landed instead of inferring it.

Three properties that matter:

- **Ambiguity is an error, not a coin flip.** With more than one candidate
  `tap` refuses and lists them. `--index N` is a zero-based integer into that
  list; a missing index for multiple matches, non-integer, negative, or
  out-of-range value is rejected before any pointer event is sent.
  **Read that list before choosing the index (2026-09-02).** `tap --label
  Archivos --index 0` hit the sidebar module «Archivos» and replaced the
  owner's workspace tab; the chat-panel tab I wanted was not in the list at
  all, because its text carries a count badge. `--index 0` is not "the one I
  mean", it is "the first thing that matched". When the target is missing
  from the list, use `click X Y` from the current frame instead.
- **The target must be live and usable now.** Its chosen point must be inside
  the current logical viewport and its branch must win the live hit test.
  Offstage, ignored, absorbed, semantics-disabled, disabled-button, covered,
  off-viewport, detached, and zero-size candidates are not returned.
- **`tap --label` takes the whole text (2026-10-13).** `find` matches part
  of a label; `tap` did too, and `tap --label Cerrar` — meant for an order
  dialog that had already closed — hit «Cerrar Sesión» and signed the owner
  out of the debug app. Now `tap` and `enter-text` refuse a partial match and
  list it; pass the full text, or `--partial` when the partial one really is
  the target. Before closing something with a generic word, `find` first:
  if the thing to close is not on screen, there is nothing to tap.
- **Coordinates expire.** If an identity does not exist, take a fresh `shot`
  and use its point immediately. Never carry a coordinate across navigation,
  layout changes, resize, display/DPR changes, reload, or restart.

Keep `click X Y` for what has no identity — a canvas, a chart, a spot inside an
image — and for testing the OS event path itself. For anything with a key or a
label, use `tap`; never reuse a coordinate from an earlier frame.

**2026-12-23 — El clic automático no es el de una persona.** Por defecto es un
dedo que suelta a los 40 ms. Quien usa el ERP en el computador aprieta un mouse
por más de 100 ms, y recién ahí Flutter parte a marcar texto: por eso las listas
que subían solas estuvieron 39 días sin aparecer en ninguna prueba. En lo que se
usa con mouse, `APP_CONTROL_MOUSE=1 APP_CONTROL_PRESS_MS=200` con `click`, y
`APP_CONTROL_MOUSE=1` con `drag` para marcar texto. Y con la lista desplazada: a
cero la falla no existía.

**2026-09-18 — `find` imprime lógicos; `click` y `scroll` piden píxeles del
`shot`.** Pasarle a `click` el rectángulo que dio `find` lo manda a la mitad de
la pantalla en Retina (DPR 2): tres clics perdidos sobre «Resolver» de una fila
de la conciliación. Si `find` lista el objetivo, se toca con
`tap --label … --index N`; `click` sólo con coordenadas leídas del `shot`
actual.

**2026-09-15 — una coincidencia única puede ser el control equivocado.** La
búsqueda por etiqueta admite subcadenas: `Productos` dentro del formulario
coincidió con el texto del interruptor «Los productos inactivos…», no con el
módulo de inventario, y cambió el estado activo del borrador. Se cerró sin
guardar y una lectura autenticada confirmó el estado original. Ante una
etiqueta corta o un cambio de contexto, ejecutar `find`, comprobar la etiqueta
completa y el tipo de control, y sólo entonces `tap`. La unicidad no sustituye
esa identificación. En esta misma sesión, los clics AX movían el foco sin
activar `Añadir configuración`; el backend `app` del wrapper sí produjo el
cambio comprobado en la semántica y en un frame actual.

**2026-10-01 — recorrer varias fichas de producto seguidas.** Hay dos trampas, y
costaron cuatro rondas:

- **«Atrás» no vuelve a la lista.** El «Atrás» de la barra superior
  (`Semantics` «Atrás», 1524,16) recorre la historia de espacios de trabajo y
  puede llevar a otro módulo (de un formulario de producto a Taller →
  Trabajos).
- **La flecha del formulario deja la pestaña abierta.** La flecha propia del
  formulario (sin etiqueta semántica, a la izquierda de «Editar producto»)
  vuelve a la lista, pero deja abierta la pestaña «Espacio de trabajo Editar
  Producto». Desde entonces `tap --label "Editar producto"` encuentra dos
  coincidencias y se niega en silencio dentro de un script.

Para entrar a otra ficha: `enter-text --key inventory-search-field`, tocar la
fila, y luego `tap --label "Editar producto" --index 0` sólo después de
comprobar con `find` que el índice 0 es el botón (1472,896) y no la pestaña.
Para el menú lateral, una búsqueda de `Productos` también coincide con
«Ver productos y servicios…» del taller.

### Text fields: update Flutter, not only the macOS AX proxy (2026-08-03)

Computer Use can focus a Flutter macOS `TextField` and report it as settable,
while `set_value` changes only the native accessibility proxy. The AX tree then
shows the requested value even though the rendered field and its
`TextEditingController` remain empty; `Return` consequently submits nothing.
`type_text`/key injection can fail through the same bridge. This was reproduced
both in the AI composer and the inventory search field, so a feature-local
`Semantics(onSetText:)` does not repair it.

For the debug app, enter text through the existing process-local input owner:

```bash
scripts/dev/app_control.sh enter-text \
  --key ai-assistant-message-input \
  --text "Dame un resumen de los trabajos activos"
scripts/dev/app_control.sh tap --key ai-assistant-send-message
```

`enter-text` resolves one live `ValueKey<String>`, rejects missing, ambiguous,
disabled, read-only and non-editable targets, and updates the real
`EditableTextState` through Flutter's user-edit pipeline. Formatters,
`onChanged`, selection, rendering and submit callbacks therefore receive the
same value. An empty `--text ""` deliberately clears the field. The extension
exists only in Debug and a newly added extension requires a hot restart before
the running isolate exposes it.

Hot reload also cannot retrofit every change to the shape of an already-live
object. If adding a non-null instance field produces an otherwise impossible
`Null` subtype error immediately after reload, capture that exact first error
and hot restart the **same canonical session** once before diagnosing app
logic. Do not launch a second Flutter session; verify the restarted isolate is
clean and continue from there.

If restoring the current route can trigger production writes, arm and verify
the repository's no-write seam **before** any hot restart. A restart rebuilds
the isolate and may restore the routed workspace immediately, before an agent
can navigate it somewhere harmless; parking the old frame is not protection
against that restoration. After the restart, prove the seam is active before
opening the write-capable surface and read the affected production invariant
back again when the visual round ends.

Do not treat a changed AX value as evidence. Completion evidence is the same
text in a fresh rendered frame/semantics read and the expected result after the
real submit control is tapped.

### Two ways of seeing, and they answer different questions

```bash
scripts/dev/app_control.sh shot out.png          # cómo se VE
scripts/dev/app_control.sh read                  # qué ESTÁ
scripts/dev/app_control.sh read --filter pagar
```

`shot` returns the exact rendered frame through the VM service — real pixels,
not a photo of a screen. It is the only way to judge design fidelity, and it
stays mandatory for that: comparing a frame against the app is what this whole
contract is built on.

But a picture does not say what *is*. Whether a button is disabled, a row
selected, a field focused, a disclosure open — reading those off colour is
inference, and inference is how an agent ends up asserting something false.

`read` walks the **semantics tree**, the same structure Flutter hands to
VoiceOver, so it reflects the app as a person who is not looking at it receives
it. It prints label, value, state flags and size, indented by hierarchy, and
costs text instead of an image. `--filter` narrows it to one region.

Use both: **structure from `read`, appearance from `shot`.** When they
disagree, the semantics tree is what a screen reader will announce — that
disagreement is itself the bug.

**2026-09-07 — empty OCR tree is not evidence of a blank app.** In the live
Flutter 3.38.5 session, closing the supplier picker over `DataTable` could
produce the SDK assertion `owner!._nodes.containsKey(id)` in
`RenderTable.assembleSemanticsNode`, followed by an empty `read`. Fresh frames
still showed the completed supplier selection and code edits. Check the
exception and verify the changed value in a new frame plus identity-based
input before calling the business operation stuck. Keeping a persistent
semantics handle passed an isolated test but did not recover this session;
that exploratory patch was removed. The SDK/reader failure remains open.
Do not restart the owner's session to investigate it while other workspaces
contain unsaved edits.

**Un `shot` viejo: arreglado de raíz el 2026-12-22.** Con la ventana tapada, el
Mac bloqueado o la pantalla dormida, el ciclo de vida de la app cae a `hidden` y
Flutter deja de pedir frames (`scheduleFrame()` no hace nada). La captura era la
imagen de antes del último cambio, y una página recién abierta ni se montaba:
costó una ronda en agosto, dos en octubre, otra en noviembre y otra ese día. No
era macOS: el frame que se pide a la fuerza (`scheduleForcedFrame`) sí llega.
Ahora `read`, `find`, `tap`, `enter-text` y `shot` los piden así, y `shot`
espera a que terminen los pendientes (`ext.vinabike.input.settle`). Dormida, una
captura tarda unos 5 s. Reemplaza las notas de cambiar el ancho ±1, llevar la
app al frente o esperar a que el dueño esté frente al Mac.

**Con la pantalla bloqueada, además macOS la dormía (2026-12-30).** Sin nadie
mirando, App Nap le baja la prioridad a 4 (`ps -o pri -p <pid>`; despierta es 46 o
más) y le atrasa los relojes: un reinicio tardó 313 s, cada lectura salía «sin
conexión» a los 15 s y `shot` se colgaba, así que parecía una falla de la app.
`native_session.sh start` la abre con `NSAppSleepDisabled` puesto en su propio
identificador, que sólo tiene la app de prueba.

**Para mostrársela al dueño: `shot archivo.png --scale 2`** (2026-12-23). La
captura normal sale a la densidad del monitor, que en el externo es 1, y en su
teléfono se ve borrosa. Ésta dibuja la misma pantalla de nuevo a 2 píxeles por
punto (hasta 3), con los datos reales, así que no hace falta montar un widget de
prueba. No trae las vistas nativas (el editor del sitio se pide con `web-shot`).

Desde el 2026-12-28, una captura que falla no deja la anterior: `shot` borra el
archivo antes de pedir el frame, repite tres veces si la app está cargando y, si no hay
frame, sale con el motivo y sin archivo. Antes caía con `KeyError: 'result'` y la imagen
vieja se leía como la de ahora.

Si aun así `shot` y `read` discrepan, el build corriendo es anterior a eso:
`native_session.sh restart`. `window` no rescata el caso: fotografía el
rectángulo de la pantalla, con lo que el dueño tenga abierto encima. Y antes de
concluir que un `click` no llega, revisa las unidades: pide píxeles del `shot`,
no los puntos lógicos de `find`.

### Two input backends — the default does not touch the owner's cursor

`click`, `scroll` and `drag` are delivered **inside the app** by default, through
the debug service extensions in `lib/dev/agent_input.dart`. They hand synthetic
`PointerEvent`s to `GestureBinding`, the same way widget tests do.

| | default (`app`) | `APP_CONTROL_BACKEND=os` |
|---|---|---|
| Owner's cursor | untouched | **moves — you fight over one mouse** |
| Window focus | not required | required, and stolen |
| Installed build stealing clicks | impossible | a real trap |
| Proves the OS event path | no | yes |

The default exists because the agent and the owner previously shared one
physical pointer: either could land a click in the middle of the other's
gesture. Now the owner keeps using the Mac while the agent drives the app, even
with the window in the background.

Use `APP_CONTROL_BACKEND=os` only to test the OS path itself — a window that
receives no events at all is invisible to synthetic pointers, by construction.

The channel is registered from `main.dart` behind `kDebugMode`, so no release
build exposes it. A build that predates it simply lacks the extension and the
script falls back to CGEvents on its own.

How the CGEvent backend works, and why it is not obvious:

- **`shot` goes through the Dart VM service** (`_flutter.screenshot`), so it
  returns exactly what the engine painted. No Screen Recording permission, no
  other window can cover it, and it works while the app is in the background.
  `window` uses `screencapture -R` instead when you need to see native chrome.
- **Clicks are CGEvents.** AppleScript's `click at` is accepted and then
  ignored by the Flutter window — it looks like nothing happened. The Swift
  driver in `scripts/dev/mouse_events.swift` posts real HID events; the script
  compiles it on demand into `.tmp/dev-tools/mouse`.
- **Coordinates begin as physical frame pixels** — the same numbers read from
  the current `shot`. The default app backend queries the live DPR and converts
  them to Flutter logical coordinates. The CGEvent backend independently maps
  them into current window points and offsets Y for the title bar. Neither
  mapping permits coordinate reuse after the rendered state or geometry moves.
- **Always target the debug app by executable path**, never by process name.
  An installed build (`~/Applications/Vinabike`) shares the name
  `vinabike_erp`; targeting by name silently drives the old app and every
  observation is wrong. If two windows appear, check
  `pgrep -f build/macos/Build/Products/Debug`.

### macOS permissions (one time, by the owner)

`System Settings → Privacy & Security → Accessibility` must list **both**
Claude entries:

- `Claude` — the desktop app.
- `claude` (lowercase) — the Claude Code helper at
  `~/Library/Application Support/Claude/claude-code/<version>/claude.app`.
  **This is the one that actually runs the agent's shell**; with only the
  uppercase entry enabled every call fails with
  `osascript is not allowed assistive access (-1719)`.

Screen Recording is only needed for `app_control.sh window` and for reading
the Design window.

**Sin ese permiso, `window` le abre al dueño el aviso del sistema
(2026-11-21).** El helper que corría la sesión era `claude-code/2.1.330`,
instalado esa misma tarde, y no tenía Grabación de pantalla: `window` sacó el
aviso «"claude" quiere grabar la pantalla» encima de lo que el dueño estaba
haciendo. Ese aviso es un ajuste de seguridad del sistema y lo contesta él: no
se pulsa, no se reintenta `window` y no se rodea con `screencapture`. Lo que
dibuja Flutter se prueba con `shot`; si de verdad hace falta ver una superficie
nativa, se le dice al dueño qué permiso falta y para qué.

## 3. Claude Design

Since 2026-12-06 there are no UI rule documents (owner: «todas las "reglas"
antiguas de UI, sácalas TODAS»): the ERP look is Claude's to create, and no
value has to come from a Design file. The tools that read or compared Design
frames (`design_window.sh`, `visual_compare.py` and the handoff contract) were
retired that day. A visible change is still proposed first on a Claude Design
canvas with real data and proven with real app screenshots; see `CLAUDE.md`,
«El diseño del ERP: sin reglas de aspecto».

Never type into Design's composer or send it a message: that acts on the
owner's behalf and needs his explicit permission each time.

## 4. iOS Simulator — phone verification

**Bloqueo medido 2026-09-30, Xcode 27 + runtime iOS 26.5 en este Mac:** el
proyecto Runner todavía declaraba iOS 14 aunque el Podfile exigía 16. Se
alinearon `Runner.xcodeproj` y `AppFrameworkInfo.plist` a 16 y el build
genérico del simulador terminó. Aun así, los Pods de MLKit excluyen arm64 del
simulador, por lo que el ejecutable resultó sólo x86_64. Instalarlo en el
iPhone 17e estándar arrancado como arm64 funcionó, pero `launchd_sim` negó
el arranque con `EBADARCH` (Bad CPU type). Arrancar ese dispositivo con
`simctl boot --arch=x86_64` tampoco dio una sesión utilizable en esta ronda;
se apagó. El viejo dispositivo `Vinabike iPhone 17 Pro x86` no es un atajo:
su falta de display está documentada en
`PAYROLL_5N_TRANSITION_MATRIX_2026-08-02.md`. **No calificar una pantalla de
teléfono por un build o instalación exitosos.** Antes de repetir este smoke,
verificar soporte real de un conjunto de dependencias para arm64-simulator o
un runtime x86 con display. La [lista oficial de problemas conocidos de
ML Kit](https://developers.google.com/ml-kit/known-issues) todavía indica
(actualizada el 2026-09-24) que sus simuladores en Mac M1 no son compatibles;
no asumir que un cambio de `EXCLUDED_ARCHS` o una subida de versión de Pods
lo resuelve. Un arnés iOS sin ML Kit puede verificar el widget y los insets,
pero no califica el binario completo ni su ruta autenticada. La prueba sin
Auth/Storage para ese arnés ya está en
`integration_test/workshop_completion_ios_smoke_test.dart`.

**Lo que sí se prueba hoy en el simulador: el ERP web en Safari
(2026-10-08).** No hay app de iOS publicada; en un iPhone el ERP se usa en el
navegador, y eso se mide sin compilar nada. `xcrun simctl boot <udid>`,
`attach`, y el ERP web local (`scripts/dev/web_preview.sh build|start
--local`, con `services/storefront_html/tool/run_local_checkout.sh` para la
vista HTML del editor): `localhost` del simulador es el del Mac. Trampas
medidas:

- En el primer arranque tras instalar un runtime, `open_url` y
  `simctl openurl` se agotan (`Operation timed out`) mientras el simulador
  compila sombreadores; la carga del Mac pasó de 150. Esperar a que Safari
  muestre la página y no reintentar en cadena.
- Un `text` enviado antes de que el teclado termine de subir se pierde o se
  revuelve en un campo de Flutter web («…poise-iphone-staff@example.testeq»).
  Tocar el campo, comprobar con una captura que el teclado está arriba y
  recién escribir. La barra de direcciones de Safari también se comió letras:
  las direcciones van por `simctl openurl`.
- La contraseña de la cuenta de prueba nunca se escribe con `text` (quedaría
  en el registro): `xcrun simctl pbcopy <udid> < archivo-privado`, mantener
  apretado el campo (`tap` con `duration` 1,2) y elegir **Paste** en el menú
  de iOS.
- El ✓ del teclado sólo lo cierra; el formulario se envía con su botón.

Use the `mcp__Claude_Code_iOS_Simulator__control` tool. Order matters:

1. `attach` **first** — it opens the live panel instantly on a booted device
   and surfaces the one-time device-access prompt while the owner is present.
   On a cold machine it returns a clear error; boot or build, then retry.
2. `build` (`mcp__Claude_Code_iOS_Simulator__build`) or the repo's own build
   command produces the `.app`.
3. `launch` with the built `.app` path.
4. `screenshot`, `tap`, `swipe`, `text`, `touch_path` to drive and verify —
   these are headless and do not need the panel.

Notes that save time: coordinates are **device points**, origin top-left, and
`launch` reports the device's point size. A `swipe` starting within 4 pt of an
edge performs the OS gesture (back, notification shade, Control Center), not a
drag — start further in when scrolling content near a bezel. The Simulator
cannot be replaced by resizing the macOS window when what you are checking is
touch targets, safe areas or the software keyboard.

This tool drives **simulators only**. "On my iPhone" means building for the
device with the normal toolchain; say so instead of silently using a simulator.

### Website Builder phone keyboard smoke

The editor has an auth-free integration harness for the exact compact host,
CTA contextual sheet and iOS software-keyboard inset. Reuse it instead of
copying a Supabase session into a simulator:

```bash
fvm flutter test \
  integration_test/website_phone_authoring_ios_smoke_test.dart \
  -d <simulator-udid> --reporter expanded
```

Disconnect **I/O > Keyboard > Connect Hardware Keyboard** for this smoke, then
restore it afterward. The test unregisters Flutter's synthetic text input,
focuses the real field and requires a non-zero iOS `viewInsets.bottom`; it also
proves that the sheet and `Listo` end above the keyboard.

For a host-side PNG, use the checked-in extended driver:

```bash
fvm flutter drive \
  --driver=test_driver/website_phone_authoring_ios_smoke_test.dart \
  --target=integration_test/website_phone_authoring_ios_smoke_test.dart \
  -d <simulator-udid>
```

It writes `/private/tmp/website-phone-authoring-ios-keyboard.png`. A plain
`simctl io screenshot` taken while `flutter test` runs is misleading: XCTest
can present its own `Test finished` surface even while the Flutter test is
still reporting. Use the integration screenshot and the measured inset, not
that external frame.

## 4.b El escritorio dibuja a **0,8**: la captura no está en el espacio del spec

**2026-08-18, costo real: casi «arreglo» una columna que ya era correcta.**

`WindowZoomService._defaultScale` es **0,8** —el dueño lo pidió así, «equivalent
to pressing Cmd- twice»— y `window_zoom_scope.dart` lo aplica con un
`Transform.scale` sobre **todo** el contenido de escritorio. La consecuencia no
es cosmética: la captura y el spec hablan **dos idiomas distintos**.

- `shot` y `find` devuelven **píxeles pintados**: ya multiplicados por 0,8.
- `read` (árbol de semántica) devuelve **tamaños lógicos**: sin multiplicar.
- El contenido compone contra `ancho de ventana / 0,8`. Con la ventana en 1681
  el módulo no ve 1681, ve ~2101, y por eso elige composición de escritorio
  donde la captura «parece» de tablet.
- Bajo 900 px de ancho de ventana el scope aplica escala **1,0**
  (`appliedScale = constraints.maxWidth < desktopMin ? 1.0 : scale`), así que
  las capturas de teléfono y tablet **sí** son 1:1.

Síntoma exacto: el paso Necesidad medía **621 px** en la captura y el handoff
declara `column_max: 780`. No había defecto — 780 × 0,8 = 624, que es lo que
`find` devuelve para el `SingleChildScrollView` de la columna, y el árbol de
semántica confirma 780 lógicos para la misma fila. Sin esta corrección, cada
medida de escritorio parece un 20 % chica y se «corrige» geometría que ya
cumplía el contrato.

Regla: **para contrastar con un spec, divide la captura por 0,8, o mide con
`read`, que ya viene en lógicos.** Y nunca elijas el breakpoint mirando el
ancho de la captura.

## 4.c Emulador Android: lo nativo sin sesión, la pantalla con una vista previa (2026-09-29)

El Mac tiene el AVD `Medium_Phone_API_36.1`; se arranca sin ventana
(`emulator -avd Medium_Phone_API_36.1 -no-window -no-audio -no-boot-anim -no-snapshot-save`
en segundo plano) y se maneja con `adb`. **`-no-snapshot-save` no es
opcional (2026-11-24):** sin él, el emulador guarda al cerrarse un arranque
rápido (`snapshots/default_boot`) de 2,1 GB. Así el AVD volvió a 4,4 GB doce
días después de que la limpieza del 2026-11-12 moviera sus datos, con el
disco ya bajo 50 GB. `scripts/e2e/run_android_local_journey.sh` ya lo pasaba;
el comando de esta guía no. La app corre contra producción y un
agente no escribe contraseñas reales, así que contra producción el emulador
**no tiene sesión** (desde el 2026-09-30 sí la tiene contra el stack local: ver
«Con sesión, contra el stack local» abajo). Sin sesión se prueba en dos capas:

- **Lo nativo, de verdad.** Intents, copias, permisos y el ciclo de las
  actividades no necesitan sesión: `run-as com.vinabike.erp ls -lR <carpeta>`
  (build debug) muestra lo que quedó, y
  `dumpsys activity activities | grep "Hist.*vinabike"` cuenta las
  `MainActivity` (tiene que haber una).
- **La pantalla, con una entrada desechable.** Un `main` de vista previa en
  `build/preview/*.dart` (ignorado por git) monta el widget real con datos de
  ejemplo: `flutter build apk --debug --target-platform android-arm64 -t
  build/preview/x.dart`. Es un render real en Android, con fuentes reales;
  se borra al cerrar la ronda.

Trampas que costaron una vuelta cada una:

- **El teléfono del dueño aparece solo en `adb`, por la red, al lado del
  emulador** (2026-12-30). Una orden sin destino falla con «more than one
  device» o, peor, le llega a él: es su teléfono, con sus datos. Toda orden va
  con `-s emulator-…`, también las de Gradle (`ANDROID_SERIAL=emulator-…`).
- **`adb shell am start --grant-read-uri-permission` no sirve para fotos de la
  galería:** el shell no tiene permiso sobre MediaStore y la concesión se
  rechaza en silencio (el receptor recibe el intent y no puede leer nada). Un
  envío real se hace desde la app Archivos (`com.google.android.documentsui`):
  mantener pulsado, tocar los demás, Compartir. Manejarla por identidad con
  `uiautomator dump` (texto/`content-desc` → centro del `bounds`), nunca por
  píxeles.
- **El shell remoto expande `*/*`.** `adb shell cmd package query-activities -t
  '*/*'` pregunta por otra cosa; hay que citar dentro de la línea remota:
  `adb shell "cmd … -t '*/*'"`.
- **El emulador se llena**: con ~450 MB libres `installd` purga la caché de las
  apps al minuto y `adb install -r` falla con `INSTALL_FAILED_INSUFFICIENT_STORAGE`
  (necesita espacio para dos APK de ~190 MB). `pm trim-caches 2G` y, si no
  alcanza, `adb uninstall com.vinabike.erp` antes de instalar.
- **Recién instalada, la app no sale en la primera fila del menú Compartir**:
  Android la ordena por uso. Está en la lista completa (deslizar la hoja hacia
  arriba); después del primer uso sube sola.
- **Dos entradas de la misma app se agrupan** bajo el nombre de la app
  («vb-ERP ▾»); `uiautomator` no ve «WhatsApp ERP» hasta tocar el grupo, que
  abre un diálogo con las dos. Con una sola entrada se ve su propio `label`.
- **Un video de prueba grabado con `screenrecord` pesa nada** si la pantalla
  está quieta (12 s a 20 Mbps dieron 168 KB). Para probar compresión se arma
  uno de verdad en el Mac con `avconvert --preset Preset1920x1080 --source
  "/System/Library/Wallpapers/.default/Golden Gate.mov" --output x.mov` (hay
  uno vertical en `/System/Library/Desktop Pictures/.wallpapers/Sonoma/`), y
  se mide la salida con AVFoundation (`naturalSize` + `preferredTransform`) en
  un `swift` de una página. El codificador del emulador queda bajo la tasa
  pedida (1,3–1,5 Mbps por 4); un teléfono real la respeta mejor.
- **El gate corre en Linux**: `Platform.isMacOS` en una prueba pasa en el Mac y
  falla en CI. Lo que dependa del sistema anfitrión se fija en la prueba
  (`debugCanShareFilesOverride`).

### Un widget de la pantalla de inicio (2026-12-06)

El widget de ingresos y gastos (`FinanceWidget.kt`) se probó con la entrada
desechable de siempre: un `build/preview/*.dart` que le pasa cifras por el
canal y le pide a la pantalla de inicio agregarlo (`requestPinAppWidget`; la
hoja del sistema se acepta tocando «Add to home screen», que se ubica con
`uiautomator dump`). Lo que costó una vuelta:

- **La pantalla de inicio no aplica una letra propia a los textos de un
  widget.** `android:fontFamily="@font/…"` en el XML del widget compila, pero
  el lanzador dibuja Roboto regular y pierde también el peso. Si el diseño
  depende de la letra, el contenido se dibuja en un `Bitmap` con la Barlow que
  ya trae la app (`flutter_assets/assets/fonts/…` por `AssetManager`, sin
  copiarla a `res/font`) y TalkBack lee la descripción de la imagen.
- **Claro y oscuro sin la app:** desde Android 12,
  `RemoteViews.setIcon(id, "setImageIcon", claro, oscuro)` deja las dos
  versiones al lanzador y él elige al cambiar de tema. Medido: cero avisos al
  widget durante dos cambios (`logcat`, «notify widget update»).
- **`cmd uimode night yes|no` tarda en llegar al widget:** una captura a los
  5 s mostró la plantilla inicial sin datos y pareció una falla del widget. Se
  espera unos 20 s antes de capturar.
- **`am force-stop` deja el widget gris con el ícono de la app** en Android 16
  (paquete detenido) hasta abrir la app otra vez: no sirve para simular «app
  cerrada». `am kill` lo bloquea el hook; para el cambio de tema no hace falta,
  porque el lanzador no llama a la app.
- **`uiautomator dump` puede devolver el archivo de la vez anterior** si el
  volcado falla callado: se borra `/sdcard/ui.xml` antes de volcar. Y no ve
  los botones de una pantalla Flutter sin semántica: ahí se ubica el toque con
  una captura.
- **Achicar o agrandar:** mantener apretado (`input motionevent DOWN`, 1,7 s,
  `UP`) muestra el marco; el punto de abajo se arrastra con `DOWN`, varios
  `MOVE` y `UP`. Sacar un widget arrastrándolo a «Remove» no resultó con
  `motionevent`; para tener una pantalla de inicio limpia (fondo del lienzo),
  `adb uninstall com.vinabike.erp` saca sus widgets. `input swipe x y x y
  1600` (mismo punto) también abre el marco, y otro `input swipe` desde el
  punto de abajo lo agranda una fila (~300 px a 420 dpi).
- **Un control dentro del widget (el selector del pie, 2026-12-06):** un
  widget no admite deslizar de lado dentro de él; el selector se dibuja en el
  `Bitmap` y se toca por vistas transparentes encima, con las mismas medidas
  en `values/finance_widget.xml`. Se verifica con `uiautomator dump`: las
  vistas traen su nombre («Hoy», «Semana», «12 meses, elegido») y sus
  límites, que tienen que caer sobre lo dibujado en la captura.
- **Tras arrancar en frío, «System UI isn't responding»** tapa la pantalla y
  los toques no llegan: se toca «Wait» (se ubica con `uiautomator dump`).
- **Cambiar de tema devuelve el lanzador a la primera página:** antes de
  capturar se desliza hasta la página del widget.
- **Recortar una captura:** `/usr/bin/python3` trae PIL (el `python3` de
  Homebrew, no; corregido el 2026-12-30). Sin él, `sips -c` recorta siempre
  desde el centro. Sirve Chrome sin cabeza con `playwright-core` (ya está en
  `node_modules`): la imagen en una página y `screenshot` con `clip`, o un
  `div` con `border-radius` y `omitBackground` para dejar transparentes las
  esquinas de la tarjeta (las imágenes del selector de widgets).
- **Medir cuándo pregunta y qué cuesta (2026-12-30).** El widget no se juzga
  mirándolo: se le pone un servidor de ensayo en el Mac (`http.server` en el
  8099, que contesta como `finance_widget_read_v1` y anota hora, bytes y marca
  de cada pregunta) y la entrada desechable lo enlaza a `http://10.0.2.2:8099`.
  Con eso se lee solo:
  - **La pantalla manda:** `adb shell input keyevent 223` la apaga y `224` la
    prende. `am broadcast` no sirve: la alarma va sin despertar el teléfono, y
    lo que se prueba es que Android la suelte al prender la pantalla.
  - **El sueño profundo:** `dumpsys battery unplug` y `dumpsys deviceidle
    force-idle`; sin desenchufarlo, el emulador nunca duerme. Se cambia la cifra
    del servidor dormido, se despierta (`deviceidle unforce`, `224`) y se
    captura: tiene que traer la nueva en ese segundo.
  - **Sin señal:** se detiene el servidor; a los dos minutos dice «sin
    conexión · hora» con lo último que supo.
  - Lo medido: prendida, una pregunta de 52 bytes cada 95 a 105 s; apagada,
    ninguna; al prenderse, en menos de un segundo si ya le tocaba, y si no,
    cuando se cumple su minuto.
  - En el teléfono del dueño se confirma con los registros, sin pedirle nada:
    las lecturas de `finance_widget_read_v1` en `scripts/db/hosted_logs.sh`.
- **Las imágenes que van al repo llevan cifras inventadas de verdad:** unas
  cifras reales multiplicadas por un factor se pueden deshacer dividiendo. La
  entrada desechable tiene un botón con cifras armadas de cero para eso.

### Con sesión, contra el stack local (2026-09-30)

`scripts/e2e/run_android_local_journey.sh --journey task-form|workshop` es el
lanzador común (`run_task_form_android_local.sh` quedó como atajo): un APK debug de
`lib/main.dart` con los defines **públicos** del stack local (JSON privado que
se borra al compilar), sellado con la URL y la huella de la llave; nunca se
instala uno sin sello. `adb reverse tcp:54321 tcp:54321` deja al emulador usar
`http://127.0.0.1:54321` igual que el Mac: no hace falta tocar el bootstrap por
`10.0.2.2`, porque `network_security_config` ya admite HTTP local. Las cuentas
sintéticas las crea la API de administración y cada recorrido es un driver
Python sin dependencias sobre `scripts/e2e/android_ui.py` (árbol, gestos,
frames, selector del sistema, login y tema), que toca por nombre leyendo
`uiautomator dump`. Un recorrido nuevo agrega su driver, su fixture y un
caso en el lanzador; no copia el lanzador. La primera compilación bajó ~7 GB a
`~/.gradle/caches` en 519 s; las siguientes, 27 s. `--reuse-apk` reusa un APK
sellado para el mismo stack. Si el emulador ya está arriba, el lanzador lo
reusa y no lo apaga: arrancarlo a mano ahorra ~1,5 min por corrida al iterar.

**`--hold` y `--release` (2026-09-30).** Con `--hold`, si el driver falla, la
app queda con su sesión y el taller sintético como quedaron: se sigue desde ahí
con las funciones de `android_ui.py` (un `python3 -` que importa el módulo con
`ANDROID_E2E_SERIAL`/`_ADB`/`_PACKAGE`/`_FRAMES_DIR` en el entorno) en vez de
rehacer login, cliente, bici y líneas en cada vuelta. `--release` retira lo
retenido (app, archivos, reverse y fixture). El recorrido del taller se
descubrió así, paso a paso, en una sola sesión retenida; después se escribió el
driver con los nombres reales. `--surface web` corre el mismo recorrido, con
las mismas cuentas, fixture, readback y retirada, en Chrome de escritorio
(`e2e/workshop_local.spec.ts`; trampas en `WEB_PREVIEW.md`): el escritorio
nativo de macOS no se usa mientras su sesión debug sea del dueño.

Lo que costó una corrida cada uno:

- **Cómo nombra Flutter los nodos en Android 9+.** Un `IconButton` con sólo
  `tooltip` recibe el tooltip como `content-desc` (el embedding lo copia cuando
  no hay etiqueta); con etiqueta y tooltip, sólo la etiqueta. Un campo con valor
  se llama «valor + pista» (la pista va en `hint`): se busca la pista al final.
  Un botón suma el texto de sus hijos: «Ver detalles de X X Detalles».
- **Nunca «el nodo más chico que contiene el título».** En la lista de tareas
  es el `CheckBox` «Marcar X como completada», y tocarlo completó la tarea. Se
  toca la acción propia de la fila («Ver detalles de X»).
- **El fondo modal también se llama «Cerrar»** y cubre toda la pantalla: tocar
  su centro cae sobre el diálogo. Se filtra por `class=Button`.
- **Lo que está fuera de la vista no está en el árbol.** En teléfono el
  formulario de tarea mide 700 px lógicos: «Guardar» y los adjuntos quedan bajo
  el borde, y al reabrir con `focusAttachments` el título «Editar Tarea» queda
  arriba; se reconoce por «Actualizar». Contar «Pendiente» sin desplazar da 0, y
  «Pendiente» a secas debe ser exacto (existe «Estado Pendiente»).
- **Diálogos del sistema.** Con 2 GB el AVD avisa «System UI isn't responding»
  al arrancar («Wait»); la primera apertura pide notificaciones («Don’t
  allow»). Con la pantalla apagada `uiautomator` devuelve `null root node`:
  `input keyevent 224` y `wm dismiss-keyguard` tras el arranque.
- **Atrás cierra la app en el panel.** El tema en teléfono está en menú
  principal → «Apariencia» (una hoja); atrás sólo mientras la hoja está abierta
  y el menú con «Cerrar menú». Atrás sin teclado cierra el diálogo o sale de la
  página, así que «hay teclado» se lee bien: `mImeWindowVis` (bit 2) o
  `mInputShown=true` en `dumpsys input_method`. **`mIsInputViewShown` miente**:
  en Android 16 queda en `true` con el teclado ya oculto (2026-09-30), y con él
  «bajar el teclado» mandó atrás y salió de la ficha de la bici.
- **Un teclado que se está cerrando sigue «arriba» un instante.** Al elegir un
  resultado del buscador de ítems el teclado baja solo; el atrás mandado en ese
  medio segundo cae en la página y abre «¿Descartar cambios?» (dos veces el
  2026-09-30). `hide_keyboard()` vuelve a mirar tras 0,7 s antes de mandarlo.
- **Un gesto sobre el teclado escribe.** Gboard desliza letras: un `input
  swipe` para desplazar con el teclado arriba metió una «o» en el título de la
  tarea. `scroll_into_view()` baja el teclado antes de cada gesto.
- **Los buscadores con panel pierden lo tecleado antes del panel.** El campo
  «Agregar repuesto o parte» abre su panel («Motor de compatibilidad») después
  del primer toque; lo que `input text` mandó antes no llega. Se toca, se
  espera el panel y recién se teclea.
- **Un menú emergente entra al árbol al terminar de abrirse**: un `dump`
  inmediato no lo ve. Se espera por su opción, no por el tiempo.
- **El «Cerrar» de una hoja inferior es su asa de arrastre**: cierra con la
  acción semántica (TalkBack), no con un toque; `input tap` no hace nada. La
  hoja se cierra tocando el «Sombreado» o eligiendo una opción.
- **Un panel a pantalla completa no saca del árbol lo que tapa.** Con «Ver la
  tarea» abierto (panel de herramientas) la lista del taller sigue en el
  `dump` con sus coordenadas: esperar «Vista:» dio por cerrado el panel y el
  toque cayó sobre él. Se espera a que desaparezca el panel mismo
  («Tareas, herramienta…»).
- **Un gesto para apartar un aviso empieza sobre el aviso**: desde más arriba
  desplaza la lista y el aviso queda.
- **Un aviso con acción queda fijo en Flutter 3.38** (`SnackBar.persist` vale
  `true` cuando hay `action`) y en teléfono tapa la hoja «Cambiar vista» y la
  lista hasta tocarlo. No es una trampa del driver: se corrige en el aviso con
  `persist: false` (el de «Presupuesto aprobado», 2026-09-30), y el recorrido
  anota si se fue solo.
- **El primer `cmd uimode night yes` tarda más de 2 s en pintarse**: la captura
  «oscura» salió clara. Se espera a que el `screencap` difiera del claro y quede
  quieto.
- **DocumentsUI multiselección**: los archivos copiados con `adb push` y
  `content call --uri content://media --method scan_file --arg <ruta>` salen en
  «Recent»; mantener el primero, tocar el segundo, esperar «2 selected» y
  «Select».

El gate focal C3/C4 (2026-09-30, `.tmp/e2e/android-workshop-20260930-143342`)
agregó:

- **Una tarjeta sin semántica por fila es un solo nodo.** La memoria técnica de
  la bici publica todo su texto en un nodo: `scroll_into_view` lo da por visto
  en cuanto asoma su borde superior y la fila buscada (el servicio, última de
  la tarjeta) queda bajo la pantalla; así salió el frame 16 del 095345.
  `reveal_end()` desplaza hasta que el borde inferior del nodo quede dentro
  de su área. **Recortado, el nodo informa el borde del área, no el suyo**, y
  si es más alto que el área conserva los mismos bordes aunque el contenido
  se mueva: el avance se mide comparando `screencap`, no bordes.
- **El historial de la bici desplaza su propia área, bajo las pestañas** (en
  1080×2400 empieza en y≈1234). Un `swipe_down()` genérico empieza en y≈912,
  sobre las pestañas, y no mueve nada; los gestos van dentro del área.
- **El mapa con pines animados no deja asentar el oscuro** («la app no cambió
  a oscuro»): la captura se toma con el mapa fuera de la pantalla.
- **`input text /tarea` de una vez perdió dos teclas** («/taa»): la primera
  tecla abre el buscador global y lo que llega mientras se abre se pierde en
  ocasiones. `open_action()` manda «/», espera el campo con foco, escribe el
  resto y comprueba su valor.
- **La ficha del trabajo en teléfono** dice «Ficha del trabajo» en su
  cabecera (en escritorio, «Editar Trabajo»), y su sección «Adjuntos» muestra
  las miniaturas como `ImageView` sin botón «Adjuntar archivo».

**El recorrido del taller necesita más que el esquema de referencia
(2026-09-30).** `workshop_journey_local_fixture.sql` en modo `preflight` lo
exige por nombre y el lanzador no sigue sin eso:

- **El motor de fichas.** La base local nace sin `spec_facts` ni los lectores
  (`spec_active_product_values_internal_v1`, `product_spec_bindings_internal_v1`,
  `get_product_spec_contexts_v1`), aunque sí trae las funciones de cambio de
  partes que los llaman: sus pgTAP reemplazan el lector dentro de la
  transacción, así que pasan igual. Sin el motor, un repuesto no dice su medida
  y el cierre no revisa nada. Se instala con el replay de
  `docs/development/product-specs-research-2026-09-05/local-engine-restore-2026-09-16.md`
  (sección del 2026-09-30).
- **El BSD del neumático.** Las publicaciones de familias no pueden aplicarse en
  local (exigen los ids de producción); `supabase/tests/fixtures/part_change_tire_bsd_local_seed.sql`
  agrega la definición de producción y su campo en la plantilla `tire`.
- **El cierre como en producción.** El `handle_mechanic_job_change` de la base
  de referencia descuenta stock y asienta al terminar un trabajo; el de
  producción no. `supabase/tests/fixtures/job_lifecycle_production_local_seed.sql`
  pone los tres cuerpos de producción (el preflight compara el del cierre por
  md5).

Antes de compilar, el lado del servidor se ensaya sin la app: la misma historia
con el rol de mecánico, en una transacción que se revierte (cierre rechazado
por el neumático que no calza, corregido, encargo a la compañera). Costó
minutos y encontró lo que una corrida nativa habría encontrado en horas.

La retirada no nombra tablas ni decide su orden: borra las filas del taller
sintético tabla por tabla (toda tabla con `tenant_id`), suspendiendo sólo
para ese borrado el disparador de inmutabilidad de la tabla (anota cuál y
cuántas filas) y reactivándolo enseguida. Un borrado que choca con una llave o
una guardia porque otra tabla todavía apunta a sus filas se deshace entero,
disparador incluido, y se reintenta en la pasada siguiente; si una pasada no
avanza, falla con el último error. Después recorre todas las tablas con
`tenant_id` y exige cero filas. Una ficha de empleado con acceso al ERP no se
borra mientras siga ligada (`employee_erp_unlink_required`): primero
`user_profiles` y `user_id`. Historia: la primera versión nombraba cuatro
tablas de eventos y el libro de estados la detuvo; la segunda suspendía
disparadores en un orden cualquiera y, cuando el recorrido empezó a facturar
(2026-09-30), la detuvieron tres veces seguidas `inventory_accounting_checkpoints`
(que nombra la operación de inventario), la guardia de la bandeja al soltar la
bici de una tarea (23514) y la traza de inventario al anular el cliente de la
factura (P0001). Ninguna era un defecto: era el orden.

**El recorrido del taller en teléfono, como es (2026-09-30).** Lo que un driver
escrito desde el código suponía y la app no hace:

- La bici nueva no se guarda sin familia de pedalier: «Guardar» devuelve a la
  sección 3 (`Sistema técnico` → `Pedalier / BB` → «Familia pedalier / BB»).
- Un trabajo nuevo nace «Presupuestar primero»; el presupuesto aprobado es de
  sólo lectura hasta facturarlo («Más» → «Facturar presupuesto» → «Crear
  factura»). Un cierre rechazado sobre un presupuesto sin facturar lleva a
  líneas que no se pueden corregir: se factura antes.
- El estado se cambia desde el chip de la fila («Cambiar o abrir estado»).
- «Solo compatibles» esconde el neumático que no calza; «Mostrar todo» lo
  muestra como «No compatible». Elegir la rueda de la línea («Sin fijar lado» →
  «Delantero»/«Trasero», `CheckBox`) es lo que deja la marca que la ficha
  aplica al terminar.
- «Cambiar por otro artículo» deja la línea sin lado: se vuelve a elegir.
- /tarea en la lista: los cuatro pasos (persona, trabajo, qué hacer, revisar) y
  «Ver la tarea» abre el panel de herramientas con dos «Volver».
- La ficha de la bici se lee desde la clienta («Abrir cliente …» → «Abrir
  bicicleta …»); «Abrir Bicicleta: …» en la fila abre el editor.

### `shot` no ve un WebView; `window` sí (2026-10-13)

`app_control.sh shot` toma el frame que dibuja Flutter, y un WebView nativo
(`WebViewWidget`, el WKWebView de macOS) es una vista del sistema encima de
ese frame: en la captura su zona sale **en blanco**, aunque en la pantalla el
correo se vea bien. La vista previa del correo de despacho salió vacía así y
parecía un defecto. Para una pantalla con WebView se captura con
`app_control.sh window` (captura del sistema de la ventana, incluye la barra
de título: restar ~32 px de alto a las coordenadas antes de tocar con
`click`). Tampoco `read` ve lo de adentro del WebView.

### Un WebView de la app, por dentro (2026-10-08)

Para la vista HTML del editor (o cualquier `InAppWebView`) en el emulador, la
app de depuración publica las DevTools del WebView: `adb shell cat
/proc/net/unix | grep -o "webview_devtools_remote_[0-9]*"`, `adb forward
tcp:9333 localabstract:<ese nombre>` y un `Runtime.evaluate` por el WebSocket
de `http://127.0.0.1:9333/json` lee y mide la página (rectángulos, selección,
`innerHeight` con el teclado abierto). El socket cambia con cada arranque de
la app: volver a enlazarlo. El APK con el servidor HTML local lleva
`STOREFRONT_HTML_ORIGIN=http://127.0.0.1:4328` y `adb reverse tcp:4328
tcp:4328` además del 54321.

Trampas que costaron una vuelta cada una:

- Recién arrancado, el emulador corta un `input text` largo (el correo quedó
  en «…@example.»): leer el campo y completar lo que falte.
- `adb install -r` puede no instalar con `INSTALL_FAILED_INSUFFICIENT_STORAGE`
  y una tubería con `tail -1` lo esconde: `pm trim-caches 4G`, reinstalar y
  comprobar `dumpsys package <pkg> | grep lastUpdateTime`.
- Con el teclado abierto la página visible es la mitad: un toque «fuera»
  calculado para la pantalla entera cae sobre el teclado y escribe una letra.
- Píxeles: la página en CSS por `devicePixelRatio` (2,625 en este AVD) más
  el alto de la barra del editor da la coordenada de `input tap`.

## 5. Cost discipline

The mechanism is cheap; **looking** is what costs. A screenshot is ~2 k
tokens of context, a hot reload is a few hundred bytes of log.

- Verify by text first: `flutter analyze`, the focused suites, and
  `native_session.sh errors`. Hundreds of these fit in one screenshot's budget.
- Capture only when the judgement is visual: layout, hierarchy, colour,
  density, overflow.
- Navigate blind, capture at the end. Do not screenshot after every click "to
  see if it worked" — the next capture already proves it.

## 6. What still needs the owner

- Granting the two Accessibility entries (once).
- Stopping their own VS Code debug session before the agent starts one.
- Destructive financial/data repair, credential rotation, an ambiguous target,
  or a materially broader publication. Normal reviewed deployment and database
  rollout that complete an implementation/fix/ship are agent-owned and are
  routed from Claude to Codex when the Claude guard denies them.
- Anything typed into Design, or any message sent on their behalf.

## `shot` no ve el navegador integrado, ni ninguna vista nativa (2026-08-23)

`app_control.sh shot` pide `_flutter.screenshot` al VM service, así que devuelve
**el frame que dibuja Flutter**. El navegador integrado es un `WKWebView`: una
vista nativa que macOS compone *encima* de la superficie de Flutter. En ese
frame no existe, y sale **en blanco siempre** — haya cargado la página o no.

**El costo real:** reporté dos veces al dueño que el CTA «Entrar al portal»
abría el sitio y la página quedaba en blanco, como posible defecto del producto.
No lo era: teknobike.cl cargaba perfecto y él lo vio en su propia pantalla. Dos
rondas perdidas y un defecto inventado.

Para cualquier superficie compuesta por el sistema —navegador integrado, visor
de PDF, video, mapas— la captura es `app_control.sh window`, que hace
`screencapture` del marco real de la ventana. Cuesta permiso de Grabación de
pantalla y la ventana no puede estar tapada, pero es lo único que muestra lo que
el operador ve.

Regla corta: **si lo que quieres verificar no lo dibuja Flutter, `shot` no
sirve como evidencia de que falta; sólo prueba que Flutter no lo dibujó.**

### Tampoco le llegan los clics de `app_control`, y el zoom la desalinea (2026-10-07)

Dos trampas más de una vista nativa (la «Vista HTML» del editor del sitio, una
`InAppWebView` sobre el lienzo), que costaron media hora:

- **`app_control.sh click`/`tap` no llegan a la vista web.** Inyectan el
  toque en Flutter, y una vista nativa no lo recibe: el primer clic de prueba
  atravesó la vista y seleccionó un bloque del lienzo Flutter de abajo. Para
  clics dentro de una vista nativa sirve un clic real del sistema (la
  herramienta de control del computador, con la app al frente: con la ventana
  en segundo plano el clic llega pero WebKit no lo procesa). Y una vista que
  tapa a otra se marca opaca al puntero (`Listener(behavior: opaque)`) para
  que nada la atraviese.
- **Bajo el zoom de ventana del ERP (0,8) AppKit decide los clics por el
  marco de la vista nativa, sin la escala con que Flutter la dibuja.** La
  vista medía 1248 lógicos, la página se armó a 1559 px CSS, se dibujó
  achicada en ~998 puntos y un clic en la segunda sección cayó en la primera.
  **Corrección (mismo día, más tarde):** la primera compensación (armarla a
  «ancho × zoom²», dibujarla con `Transform.scale(1 / zoom²)` y
  `pageZoom = zoom`) dejaba bien el dibujo y `innerWidth` (1247), pero no los
  clics: el marco para clics era el 80 % del dibujo, cada clic caía 1,32 px
  CSS por punto más corto de lo que se veía, y nada del quinto derecho o de
  abajo llegaba a la página —los botones de la barra del bloque nunca
  respondieron—. Costó media ronda creer que fallaban los botones. Lo que
  vale: armarla a «ancho × zoom» y dibujarla con `Transform.scale(1 / zoom)`
  (escala neta 1: el marco es el dibujo) con `pageZoom = 1`; da `innerWidth`
  1247 y la misma escala en dibujo y clics. **Medir con clics, no con
  `innerWidth`:** un escucha de `mousedown` que devuelve `clientX/clientY`
  por el canal del visor, comparado con dos puntos de pantalla conocidos.
  Estructura `ClipRect > SizedBox.expand > Align > Transform.scale >
  SizedBox` (con un `OverflowBox` dio 1948 px). Código: `_ZoomedNativeView`
  en `website_html_draft_view.dart`. El navegador del ERP compensa sólo
  «× zoom» y podría tener el mismo desfase (pendiente de verificar).
- **Tampoco le llegan los movimientos del puntero** (medido el mismo día, con
  movimientos reales del sistema): ni `mouseover` ni `:hover` en la página.
  Flutter sí los recibe sobre la vista (`MouseRegion.onHover`), así que el
  editor se los pasa a la página como fracciones de su ventana
  (`vbDraftHover(fx, fy)` + `elementFromPoint`), una llamada a la vez.
- **El teclado llega sólo a un texto que la página está escribiendo**
  (2026-10-07): con la app al frente, lo que se escribe con la herramienta de
  control del computador entra al texto editable de la página, ⌘↵ y Esc
  incluidos. **Un clic no le da el teclado** (corregido el mismo día): tras
  un clic en una capa, `document.hasFocus()` sigue en `false`, ni
  `window.focus()` lo cambia, y las flechas, Esc y ⌘Z no llegan a la página
  —se las queda Flutter—. Las flechas de la vista HTML parecieron andar en
  las pruebas de la página (lógica correcta) y en la app no hacían nada.
  Corrección: el editor toma el foco de Flutter al recibir un clic de la
  página (`_holdKeys`) y le pasa las teclas (`vbDraftKey`) o hace el comando
  él mismo. Para verlo: una sonda temporal con `onConsoleMessage` →
  `debugPrint` y un `keydown`/`mousedown` que imprima `document.hasFocus()`
  (ver el punto de abajo).
- **Un diálogo de Flutter sobre la vista web sí recibe los clics reales**
  (2026-10-07, la tarjeta de un botón de la vista HTML): no se los lleva la
  vista nativa de abajo. Ese mismo día un `app_click` en segundo plano sobre
  un botón de la página sí lo procesó WebKit (`raw input on AXWebArea`), a
  diferencia de la nota de arriba; confirmar siempre con una captura.
- **Los campos de ese diálogo no los ven `app_control.sh find` ni
  `enter-text`** («sin coincidencias»), aunque `read` los lista. Para
  escribir en ellos: teclado real con la app al frente (`computer_batch`:
  ⌘A y escribir). `app_type` en segundo plano no llega a un campo de
  Flutter: lo dejó en otro `AXTextArea` de la ventana y el campo siguió
  igual. Costó dos intentos.
  **Reincidí el 2026-10-30 en la app instalada**, con el campo Facebook del
  pie en el editor del sitio. Las teclas en segundo plano abrieron la búsqueda
  global y el editor quedó en «Cambios sin guardar» sin ningún cambio mío.
  Si se guarda así, se publica un cambio que nadie hizo. Hay que tocar
  «Descartar» y escribir con teclado real (`computer_batch`). Para alcanzar
  el inspector, agrandar la ventana con `app_menu` Window › Zoom: a 800 px el
  editor no lo muestra.
- **Para ver qué pasa dentro de la página**, `evaluateJavascript` no avisa de
  sus errores y la consola de WebKit no llega al log de Flutter. Lo que sirvió
  (media hora menos la próxima vez): un `onConsoleMessage` temporal que haga
  `debugPrint`, y desde el editor evaluar una sonda que devuelva
  `JSON.stringify({...})` del estado (clases, `getBoundingClientRect`,
  `getComputedStyle(...).display`). Así salió que el carrusel del inicio
  tenía dos elementos con el mismo `data-block-id` (copias por banda) y la
  página marcaba el oculto. Se quita antes del commit.

### La captura de una ventana en segundo plano es vieja (2026-10-07)

Con el ERP detrás de otra app, `app_screenshot` de la herramienta de control
del computador devuelve **el último cuadro que la ventana pintó**, no el
actual: después de navegar a otra página, la barra seguía diciendo la de antes
y la vista HTML no había cambiado; no era un defecto. `app_control.sh window`
captura la región de la pantalla, así que muestra lo que esté encima (la app de
Claude). Para ver el estado real: traer la app al frente (control de pantalla
completa) y capturar ahí, o leer la semántica (`app_control.sh read`), que sí
es actual. Y `app_control.sh type` sin un campo con foco no escribe en el
lienzo: el ERP lo toma como «escribir abre el buscador» y abre la paleta
global.

### Editar un lienzo del sitio desde el inspector (2026-10-08)

Lo que sirvió para mover 80 valores de capas en producción sin un error (la
diapositiva de cámaras):

- **Las filas de «Canvas Elements» van en el orden del documento, cada 40
  px.** `find`/`tap` sólo alcanzan las que están a la vista, y varias capas
  repiten nombre («Forma», o el mismo texto en escritorio y teléfono). Se
  sube el panel (`scroll 1685 600 200`), se baja una cantidad fija y se mide
  una vez dónde cae una fila conocida: la fila k queda en `base + 40·k`. La
  base cambia cuando cambia el alto de lo que va arriba (en Tablet, con un
  ancho de diseño propio, bajó 23 px): se vuelve a medir.
- **Antes de escribir se compara la geometría de la capa elegida** (X, Y,
  Ancho, Alto leídos con `read`) con la esperada; si no calza, no se escribe.
  Los campos se rotulan «X: Común», «X: Heredado» o «X: Personalizado para
  Tablet»: el rótulo se toma de `read` hasta el primer punto y se usa en
  `enter-text --label`.
- **En Tablet o Móvil hay que elegir el alcance de escritura del dispositivo**
  (barra superior, «Alcance de escritura: Común | Tablet»). Con «Común», lo
  que se escribe en Tablet cambia el escritorio.
- **Un deslizador (tamaño de letra) se fija tocando su riel, no
  arrastrando.** El arrastre pierde el umbral del gesto: de 72 a «64» quedó en
  70. Un `click` en `x = inicio + (valor − mín) / (máx − mín) × largo` deja el
  valor exacto; el riel se mide en un recorte del `shot`.
- **«Guardar» saca al editor del modo edición.** Para seguir hay que tocar
  «Editar» (en la barra) y volver a elegir el bloque.

### Cuando el dueño usa la misma app de debug (2026-10-10)

La sesión de debug es la del Mac del dueño, y él puede estar usándola mientras
el agente la maneja. Señales en `run.log` que el agente no causó:
`[WorkspaceManager] External navigation triggered to: …`, `[MainLayout]
Navigating to /dashboard…` o `resync reason=application foreground`. Ese día
un `type` del agente cayó en un campo del dueño que ya decía «trabajos» (el
foco era suyo), y un toque por coordenada habría caído en otra pantalla.

- Si aparecen esas señales, preguntar o esperar; no seguir tocando a ciegas.
- Con el dueño activo, **sólo toques por identidad** (`tap --label`) y nada de
  `type`/`key`: el teclado va a quien tenga el foco, sea de quien sea.
- Para cambiar tamaño o tema (capturas de teléfono y oscuro), abrir una
  pestaña de trabajo propia («Nuevo espacio de trabajo»), anotar `geometry` y
  el tema elegido, y al terminar devolver los dos y cerrar esa pestaña.
- **Un cambio de `lib/` que el dueño va a mirar se recarga en su sesión en la
  misma ronda (2026-11-10).** La sesión corre el código del último reload, no
  el de `main`. Ese día el nombre del contacto de Instagram ya estaba en la
  burbuja desde un commit de la noche anterior, y el dueño igual vio
  «Cliente»: su sesión no se había recargado. Costó un reclamo («en la
  burbuja solo dice cliente»). `scripts/dev/native_session.sh reload` y leer
  la pantalla antes de decirle que ya está.

### El Mac está en hora del Pacífico, y un detalle no cambia de forma al agrandar (2026-10-13)

- El reloj del Mac del dueño está en PDT (`date +%Z` → `PDT-0700`). Hasta el
  2026-10-14 cualquier hora que la app formateara con `toLocal()` salía 3–4 h
  antes que en Chile; desde ese día `main()` pone el proceso en
  `America/Santiago` (`useShopClockForProcess`) y una sesión arrancada antes
  de ese cambio necesita un hot restart (no basta un reload) para tomarlo. Una
  hora distinta de la base en `America/Santiago` es un defecto, no el Mac.
- Un diálogo decide teléfono o escritorio **al abrirse**. Si se agranda la
  ventana con el detalle abierto, queda la versión de teléfono estirada y la
  captura no prueba el escritorio: cerrarlo y volver a abrirlo después del
  `resize`.
- Pedidos online en el cajón del teléfono: el menú no se desplaza con
  `scroll`; un `drag` vertical sí. «Sitio Web» está al final, con «Órdenes /
  Notificaciones» adentro.

### Un campo nuevo en un modelo no entra por reload (2026-10-13)

Agregar `final bool isTest` a `OnlineOrder` y recargar dejó toda la app en
«Algo salió mal — type 'Null' is not a subtype of type 'bool'»: los pedidos
cargados antes del reload son instancias viejas, el campo nuevo vale `null` en
ellas y el primer `if (order.isTest)` revienta. No es un defecto del código
(las instancias nuevas lo leen `false`). Con un campo nuevo no anulable en un
modelo que ya está en memoria se va directo a `native_session.sh restart`; la
sesión de Supabase sobrevive y sólo se pierde la pantalla abierta. Vale igual
para un objeto que vive en el `State` de un diálogo abierto (la lectura de la
boleta del envío, el mismo día): el diálogo queda en «Algo salió mal» y, si no
se cierra desde afuera (`barrierDismissible: false`), ni Esc lo saca. Se
reinicia antes de recargar, no después.

Un estático que cambia de tipo falla igual (2026-12-28: a `Expando<(…)>` le
creció un campo y salió «type 'Expando<…>' is not a subtype of type
'Expando<…>'»): conserva el valor que creó el código anterior. También va
`restart`.

### AliExpress pide entrar tras abrir varias veces la misma publicación (2026-12-28)

Cinco aperturas de una publicación en una tarde, entre la app de prueba y el
navegador, y la página empezó a pedir la sesión. Es la misma conexión con que
compra el dueño. La página se abre una vez, al final, y lo demás se comprueba
con la base (`stock_cart_identify_v1`, `aliexpress_sku_internal`) y las pruebas
de la franja.

## Probar un atajo de teclado: tres trampas, una detrás de otra (2026-09-17)

Verificar `⌘K` y «escribir abre el buscador» costó cuatro rondas, todas gastadas
en el arnés y ninguna en la app. En orden:

**1. La app instalada contesta por el mismo nombre.** Hay dos procesos vivos:
la Release instalada (`com.vinabike.vinabikeErp`,
`~/Applications/Vinabike ERP.app`) y la sesión de debug
(`com.vinabike.vinabikeErp.debug`, `build/macos/.../Debug/vinabike_erp.app`).
Pedir acceso por el nombre visible **«Vinabike ERP» resuelve a la Release**, y
su `window_id` acepta clics y capturas sin que nada falle: se está manejando la
app equivocada, con datos reales, creyendo que es la sesión. Se pide el bundle
`…​.debug` explícito y se confirma cruzando el tamaño de ventana con el de
`app_control.sh shot`. `lsappinfo list | grep -A3 vinabike` muestra los dos con
su ruta y su pid.

**2. Una tecla sintética por accesibilidad no llega al motor de Flutter.**
`app_batch`/`app_key` entregan «raw input on AXGroup» y el propio resultado
avisa que no hay acción de accesibilidad para esa tecla. Flutter no la ve:
`HardwareKeyboard.instance.addHandler` no se dispara y la pantalla no cambia.
Eso **no prueba que el atajo esté roto**. Lo que sí llega es
`osascript -e 'tell application "System Events" to keystroke "k" using command down'`,
y sólo con el proceso de debug al frente:

```bash
osascript -e 'tell application "System Events" to set frontmost of (first process whose unix id is <PID_DEBUG>) to true'
osascript -e 'tell application "System Events" to keystroke "felipe"'
```

Sin el `frontmost`, las teclas se las lleva la app que esté adelante —
típicamente la Release del punto 1 — y el log de la sesión queda mudo. Un
`debugPrint` temporal en el handler más `native_session.sh log` distingue en una
ronda «no llega la tecla» de «llega y la lógica la descarta»; es más barato que
mirar capturas.

**3. `app_control.sh type` se come los espacios.** `type "nueva factura"` llega
como `nuevafactura` y la pantalla contesta que no encuentra nada, que parece un
defecto del buscador. Para texto con espacios se usa
`enter-text --key <clave> --text "…"`, que escribe la cadena completa en el
campo por identidad. (Complementa la nota anterior de que `type` no escribe en
un campo enfocado por identidad.)

**3.b Un campo sin `ValueKey` (2026-09-27): se pega, con UTF-8.** El prompt de
`showVbReasonPrompt` (notas, motivos) no tiene llave, así que ni `enter-text`
ni `type` sirven para texto con espacios. Se pega: guardar el portapapeles del
dueño, `printf '%s' "texto" | LC_ALL=en_US.UTF-8 pbcopy`, `type ""` para traer
la app al frente, `keystroke "v" using command down`, y devolver el
portapapeles (`LC_ALL=en_US.UTF-8 pbpaste` antes y `pbcopy` después, también
con UTF-8). **Sin `LC_ALL`** la shell de agente no trae locale y `pbcopy`
guarda los bytes UTF-8 como MacRoman: «está» llegó a la app como «est√°». Costó
dos notas de prueba con el texto roto en producción (retiradas, pero el ledger
las conserva).

### 4. Cuando las teclas «dejan de funcionar»: mirar el respondedor nativo (2026-09-30)

El dueño reportó que el buscador «funciona con 2 búsquedas, después ya no».
No era el buscador: después de cerrar su panel **ninguna** tecla llegaba a
Flutter —ni a `HardwareKeyboard`, ni a un campo—, sin un solo error en el log.
La pregunta que lo resuelve en una ronda es quién es el primer respondedor de
macOS:

```bash
osascript -e 'tell application "System Events" to tell (first process whose unix id is <PID_DEBUG>) to get role of (value of attribute "AXFocusedUIElement")'
```

`AXGroup` es la vista de Flutter (sano); `AXWindow` es la ventana, y con eso
las teclas se pierden antes del framework. Con un campo enfocado la consulta
falla, y es normal. La causa fue que el campo del panel usaba como controlador
el buffer del atajo, que se vaciaba al cerrar con el campo todavía montado: ver
el comentario de `_GlobalSearchPanelState._text`. Regla: **un `TextField` no
usa un controlador que otro vacía o reemplaza después de cerrarlo**; si hay
que traspasar texto, se copia.

**Trampa de la medición:** entre una llamada y la siguiente, la app de Claude
vuelve al frente, y un ciclo de teclas sin `set frontmost` antes de **cada**
`keystroke` mide teclas que nunca llegaron a la app. Costó dos rondas creer
que el arreglo no servía. El A/B que discriminó: seis ciclos abrir-cerrar con
el buffer compartido → `AXWindow` desde el primer cierre; sin él → `AXGroup`
los seis.

### 5. `set frontmost` no basta: la ventana tiene que ser la clave (2026-11-02)

Con el proceso de debug al frente (`frontmost` = `true`) y el foco nativo en
`AXGroup`, `keystroke "n"` y hasta `keystroke "k" using command down` no
abrieron el buscador global: cinco intentos, sin error y sin nada en el log.
Lo que lo destrabó fue **un clic real del sistema sobre una zona neutra**
(un título, nunca un control): ese clic hace a la ventana de Flutter la
ventana clave y desde ahí las teclas llegan. El clic de `app_control.sh click`
normal va por el canal de depuración y no la vuelve clave; hay que pedir el
backend del sistema operativo:

```bash
open -a "$PWD/build/macos/Build/Products/Debug/vinabike_erp.app"
APP_CONTROL_BACKEND=os scripts/dev/app_control.sh click <x> <y>   # título del shot actual
osascript -e 'tell application "System Events" to tell (first process whose unix id is <PID_DEBUG>) to set frontmost to true' \
  -e 'delay 0.5' -e 'tell application "System Events" to keystroke "k" using command down'
scripts/dev/app_control.sh find --key global-search-field   # confirma que abrió
```

`⌘K` es más confiable que una letra: abre aunque haya un campo con foco
(`enter-text` deja enfocado el campo que llenó, y entonces una letra se va ahí
o se pierde). Aun así se pierde una de cada tantas: se comprueba con `find`
antes de seguir, y se repite el clic y el atajo.

### 6. «Atrás» por etiqueta es el del espacio, no el de la ficha (2026-11-02)

`tap --label "Atrás"` resuelve al botón de la barra superior (26×26, arriba a
la derecha), que **retrocede en el historial del espacio**, no al de la ficha
del producto. La flecha de la ficha se llama «Volver»: `tap --label Volver`.
Costó una prueba entera: «volver de la ficha» terminó en otra pantalla del
historial (Servicios), y casi se concluye algo falso sobre cómo la lista
restaura su estado al volver.

**Corrige lo escrito esa misma mañana** («la flecha no tiene etiqueta de
semántica, se toca por coordenada»): la tenía, como *tooltip*. Un
`IconButton(tooltip: …)` le da su nombre a VoiceOver por
`SemanticsData.tooltip`, no por `label`, y `read` imprimía sólo `label`: todo
botón de ícono salía como `[botón] · 48x48`, sin nombre, y `find`/`tap --label`
tampoco miraban el `Tooltip`. Desde la tarde del 2026-11-02
`lib/dev/agent_input.dart` imprime el tooltip (`Volver · [botón] · 48x48`, o
`… · tooltip «…»` cuando difiere de la etiqueta), marca `[enlace]` y busca por
el mensaje del `Tooltip`; lo cuida `test/widgets/agent_input_safety_test.dart`.
Antes de concluir que un control no tiene nombre accesible, se lee su
`tooltip` en el código.

## Un cambio de entitlements no entra por reload ni por restart (2026-09-17)

**Costo real: una ronda entera creyendo que el código nuevo no se había
aplicado.**

`reload` y `restart` reutilizan el bundle ya firmado. Los entitlements se
graban al **construir y firmar** `vinabike_erp.app`, así que agregar
`com.apple.security.files.downloads.read-write` y recargar deja al sandbox
exactamente igual de estricto, con el mismo síntoma de antes: la escritura
falla, la cadena de respaldo la esconde, y desde afuera se ve como «el cambio
no se aplicó». El ciclo correcto es `stop` + `start`, y se comprueba leyendo lo
que quedó firmado, no lo que dice el archivo fuente:

```bash
codesign -d --entitlements - build/macos/Build/Products/Debug/vinabike_erp.app
```

Dos trampas más de esa misma ronda, ambas al verificar un panel **nativo**:

- **`app_control.sh shot` no ve los paneles del sistema.** Devuelve el frame que
  pinta Flutter; un `NSSavePanel` es una ventana de AppKit y no está ahí.
  Para verlo hay que usar `window`, o `screencapture -x` cuando el panel queda
  fuera del marco de la ventana.
- **El panel se abre detrás si la app no está al frente,** y entonces parece que
  nunca se abrió mientras bloquea la app. Antes de clicar algo que abra un panel
  nativo, traer el PID exacto al frente:
  `osascript -e 'tell application "System Events" to set frontmost of (first process whose unix id is <pid>) to true'`.
  Su contenido **no** se puede recorrer por accesibilidad —vive en un servicio
  XPC aparte, y `entire contents` viene vacío—, así que se maneja por teclado:
  `cmd+a`, el nombre, `return`. El nombre de la ventana (`Guardar archivo`) sí
  se ve, y sirve para confirmar que está abierto; recuerda apuntar al PID de
  debug, porque el Release instalado comparte el nombre del proceso.

## Probar la bandeja del taller sin cortar la red ni escribir bicis reales (2026-09-28)

Lo que costó una ronda al dar evidencia del ítem 3 contra producción:

- **`evaluate` de la VM no funciona en esta sesión.** Devuelve «No compilation
  service available; cannot evaluate from source»: el servicio que compila
  expresiones es del `flutter run` y no se alcanza por la URL del log. Lo que
  haya que accionar desde afuera va como extensión de depuración registrada en
  `registerAgentInputExtensions()` (`lib/dev/agent_input.dart`), que sí se
  llama por la misma URL (`GET <vm>/ext.nombre?isolateId=…&param=…`). La de la
  bandeja: `ext.vinabike.outbox.armFault?fault=offlineBeforeSend&times=2`
  (o `loseResponseAfterCommit`: escribe y pierde la respuesta y el recibo).
  Una extensión nueva entra con `restart`, no con `reload`.
- **Las preferencias de la app de debug viven en su contenedor.** Se leen con
  `defaults export ~/Library/Containers/com.vinabike.vinabikeErp.debug/Data/Library/Preferences/com.vinabike.vinabikeErp.debug -`;
  el `.plist` en disco va atrasado (cfprefsd lo baja cuando quiere) y leerlo
  directo mostró una bandeja vieja. Un `defaults write` a esa ruta lo ve la
  bandeja **en su próxima lectura, sin reiniciar** (relee las preferencias
  cada vez); así se siembra un estado —por ejemplo el que deja un guardado
  sin red— para probar la reanudación contra el RPC real.
- **Corrección 2026-09-28: un `restart` envía lo sembrado antes de que
  alcances a armar la falla.** El reinicio borra la falla armada (vive en
  memoria) y la reanudación del inicio de sesión corre en seguida, sin espera:
  lo sembrado sale a producción. Para probar lo pendiente sin enviarlo: arma
  la falla, después siembra, y no reinicies; si hace falta cargar código
  nuevo con `restart`, borra antes la siembra (`defaults delete`) y vuelve a
  sembrarla después de armar. Como red de seguridad, un alta sembrada lleva un
  campo que `save_bike_aggregate` rechaza antes de escribir
  («unsupported or server-owned fields»). Costó una vuelta de siembra al
  probar el aviso de alta pendiente.
- **Para reanudar lo sembrado sin `restart`, saca la app del frente y
  vuélvela a traer** (2026-09-28): `osascript -e 'tell application "Finder"
  to activate'` y después `set frontmost` del PID de debug. El
  `AppLifecycleState.resumed` llama `resumeNow()` y la bandeja relee lo
  sembrado; el log muestra `🧰 Bandeja del taller: <tipo>:<resultado>`. El
  aviso de la reanudación dura 8 s: captura con `shot` a los 2–3 s, no
  después de revisar el log (la primera captura del descarte llegó tarde).
  Borra después los intentos `…:a:` de tus llaves de prueba: sin
  `20260928051000` en producción no se vacían solos y subirían al desplegarla.
- **Un comando que el servidor de producción todavía no tiene no se prueba en
  esta sesión** (2026-09-28): la app de debug corre contra producción, así
  que `save_mechanic_job_lines_v1` sin desplegar hace fallar cualquier
  guardado de trabajo. Su prueba es el pgTAP local más el contrato: el pedido
  que arma Dart, pasado por la función local dentro de una transacción que
  se deshace. Abrir un trabajo sí se prueba: reanuda antes lo que la bandeja
  tenga de ese trabajo (con la bandeja vacía no envía nada) y el log muestra
  `Loading job` después; no guardes. Si un guardado de prueba llegó a
  respaldarse, producción lo rechaza al tiro (`PGRST202`, la función no
  existe) y sale de la bandeja; queda sólo su intento `…:a:`.
- **Un cambio de forma en la bandeja pide `restart`, no `reload`.** Un campo
  `final` nuevo que se asigna en el constructor de `WorkshopCommandOutbox`
  queda sin valor en la instancia viva después de un `reload`: el singleton se
  creó antes.
- **Sólo la bici fixture.** La de «Test Taller»
  (`DBG-DRIVETRAIN-NO-PROFILE-…`, del arnés «Prueba rápida») acepta escrituras
  de prueba; su marca y modelo son texto libre, así que el formulario no la
  deja guardar sin elegirlos del catálogo, y crear una marca para eso sería
  ensuciar el catálogo real: se siembra el comando en vez de guardarlo desde
  el formulario.
- **Un conflicto no se prueba contra producción** mientras la función lance
  `40001`: abre un bucle en PostgREST (ver
  `docs/development/AGENT_DATABASE_CONTRACT.md`). Se prueba con pgTAP local.
- **Una decisión de garantía pendiente sí se ve en la app real (2026-09-29).**
  Casi la di por imposible («se enviaría a producción») sin haber leído esta
  sección; el orden que funcionó, sin reiniciar:
  1. Arma `offlineBeforeSend` con `times=20`, el tope.
  2. Siembra el `c:` con `defaults write`, bajo cada `<taller>:<persona>` que
     muestre `vinabike_appearance_v2`; la persona que no está en sesión no se
     lee ni se envía.
  3. Pon `p_operation_key` vacío en `params`. Si la falla se agotara, el RPC lo
     rechaza antes de escribir («requiere una clave de operación»). La llave
     del comando va aparte, en `operation_key`.
  4. Pulsa **Actualizar** en la tabla y la tabla relee lo pendiente. Abrir el
     trabajo gasta una falla y deja un `a:` `offline`.
  5. Al terminar, borra los `c:` y `a:` de tu llave y desarma con
     `fault=none` (queda `×0`).
  6. Confirma en producción que `operation_key like 'dbg-…'` da 0.

  `scroll` sube con positivo y **baja con negativo**; con positivo la ficha no
  se mueve y parece que el scroll no llega.

## Probar un push con la app abierta (2026-11-21)

- **El Mac no recibe FCM**, así que lo que hace el shell con un push en
  primer plano no se puede ver esperando uno real.
  `scripts/dev/app_control.sh push clave=valor …` lo mete por el mismo
  stream que `FirebaseMessaging.onMessage`
  (`ext.vinabike.push.simulate`), sin Firebase y sin escribir nada. Cada
  argumento es un campo de `data`. El de nómina:
  `push kind=payroll_voucher "route=/hr/payroll?voucher=<id>" "title=Nómina
  lista para pagar" "body=…" voucher_id=<id>`. Una compilación anterior no
  trae la extensión: `restart`.
- **La misma clave no se anuncia dos veces.** `ErpNotificationGate` recuerda
  `push:<kind>:<voucher_id>` hasta el próximo `restart`. Para repetir la
  prueba, cambia `voucher_id` y deja la `route` real.
- **La píldora dura 4 s y entra con una animación.** Un `shot` inmediato la
  captura a medio aparecer, transparente sobre el encabezado: se toma 1 s
  después. Se toca por su texto entero, `"<título>: <cuerpo>"`, porque
  `tap --label` no toca una coincidencia parcial.
- **La notificación del sistema no sale en el Mac de depuración.**
  `com.vinabike.vinabikeErp.debug` no está entre las apps de las
  notificaciones de macOS (`defaults read com.apple.ncprefs apps`), así que el
  sonido suena y la notificación nunca aparece. Esa parte se prueba en un
  teléfono.
- **Avisa antes al dueño en el chat.** Escucha el sonido y ve la píldora en
  la app que está mirando.

## Abrir una ruta de la app de debug desde la terminal (2026-11-21)

Sin tocar el menú: el enlace de compartir de la app, mandado sólo a la de
debug con `open -a` (la instalada registra el mismo esquema y se quedaría con
un `open` a secas):

```bash
open -g -a /Users/Claudio/Dev/bikeshop-erp/build/macos/Build/Products/Debug/vinabike_erp.app "vinabike://app/open?route=%2Fwebsite%2Fnavigation"
```

**Sólo con la sesión viva** (`native_session.sh status`): si la app está
cerrada, el enlace abre una suelta, sin sesión de Flutter ni recarga, y
bloquea la siguiente (2026-12-29).

La ruta va codificada en `route` y tiene que estar bajo una raíz de
`RouteShareService` (`/purchases`, `/website`, `/sales`…). El log dice
`[DeepLink] Opening shared route` y `[WorkspaceManager] External navigation`,
y la pestaña activa cambia de ruta. Sirve también para devolver la app al
lugar donde el dueño la dejó.

**Una página que lee su consulta sólo al nacer no la relee.** El asistente de
compras con `?supplier=…&order=…` siguió en «Necesidad» en tres intentos (la
misma pestaña, después de pasar por Proveedores, y en una pestaña nueva):
`workspacePageKey` no mira la consulta y `_openIncomingOrder` corre en
`initState`. Agregarle `didUpdateWidget` tampoco lo abrió, así que la página
no recibe la consulta nueva por ese camino; la causa sigue sin confirmar. Desde
Pedidos web «Enviar al proveedor» hace `push`, que sí crea la página. Para
mirar el envío de un pedido, ese es el camino; hoy no hay venta a pedido que
lo abra.

## Probar «sin conexión» y los borradores sin escribir en producción (2026-11-04)

- **`scripts/dev/app_control.sh offline on|off`** corta la red de la app de
  depuración desde adentro (`ext.vinabike.network.simulateOffline`): con `on`
  **nada sale del equipo**, el aviso dice «Sin conexión · Reintentando» y un
  guardado agota sus reintentos (~40 s) y queda en «Cambios sin guardar».
  Así se prueba un guardado real sin que llegue a producción. **Antes de
  `offline off`, descarta en el panel lo que hayas guardado de prueba**: al
  volver, lo seguro (comandos con llave, ediciones que no salieron) se
  reenvía solo. Una compilación anterior al 2026-11-04 no trae la extensión:
  `restart`.
- **El panel y el aviso se tocan por su etiqueta hablada**, que lleva el
  estado entero: `tap --label "Sin conexión. Reintentando · 1 sin guardar.
  Revisar"` (en teléfono, «Sin conexión. 1 sin guardar. Revisar»).
- **El aviso «Cambios recuperados» se va cuando la persona sigue
  escribiendo o lo cierra** (un minuto como máximo): toca «Deshacer» antes de
  escribir en otro campo. Con la versión de 15 s, el primer `tap` llegó tarde
  y falló con «sin coincidencias».
- **Para probar un borrador:** escribe en un formulario nuevo, sal por el menú
  lateral (no por «Guardar») y vuelve a abrirlo; debe volver lo escrito con
  el aviso. «Deshacer» lo deja vacío y borra el borrador. En un trabajo,
  «Cancelar → Descartar» también lo borra. Nada de esto escribe en la base.
- **`find --label` no encuentra un campo de texto por su etiqueta** (no es
  un objetivo tocable por sí mismo): se hace `click X Y` sobre él, desde el
  `shot` actual, y después `type`. `type` se come los espacios.

## Grabar un video para una revisión (2026-11-09)

Para la revisión de Meta hubo que grabar el ERP web en Chrome y el Instagram
del teléfono del dueño, y montarlos con subtítulos en inglés. En el Mac no hay
`ffmpeg`; alcanzó con lo que trae macOS.

- **Una ventana, aunque esté tapada:** `screencapture -x -v -V <segundos>
  -l<id> salida.mov` graba sólo esa ventana y deja libre la pantalla del
  dueño. El `id` sale de `CGWindowListCopyWindowInfo`, en un script Swift de
  diez líneas que lista dueño, título e id.
- **El teléfono (Android, por USB):**
  - grabar: `adb shell screenrecord --time-limit N --bit-rate 8000000 /sdcard/Movies/x.mp4`;
  - traerlo con `adb pull` y **borrarlo del teléfono** después;
  - escribir: `adb shell input text` (los espacios van como `%s`);
  - tocar: `uiautomator dump` da los `bounds` para `input tap`;
  - abrir el chat de una cuenta de Instagram: `am start -a android.intent.action.VIEW -d https://ig.me/m/<cuenta> -p com.instagram.android`.
- **El montaje, con AVFoundation en Swift:**
  - un `AVMutableComposition` con una instrucción por clip;
  - cada instrucción lleva `setTransform` y además `setCropRectangle`. Sin el
    recorte, la barra de Chrome quedaba dentro del cuadro aunque la
    transformación la dejara fuera;
  - los subtítulos se pintan en un bitmap y entran con
    `AVVideoCompositionCoreAnimationTool`. Un `CATextLayer` salió invisible
    en la exportación.
- **Subirlo con la extensión de Chrome:** `file_upload` acepta 10 MB por
  llamada. `AVAssetExportSession` no deja elegir la tasa (140 s en 1080p
  pesaron 25 MB). Se recodifica con `AVAssetWriter` en H.264, con
  `AVVideoAverageBitRateKey`: a 610 kbps quedaron 9,8 MB con el texto
  legible.
- **La extensión se ve en el video.** Dibuja «Claude is active in this tab
  group» abajo al centro de cada pestaña que maneja. En las páginas de
  Facebook, que tienen otro zoom, es más grande y tapa el pie del diálogo.
  Taparla en el montaje dejó parches sobre el botón «Confirmar» de Meta, así
  que quedó visible.
- **«Abrir Meta» puede no abrir nada:** el primer clic de la segunda toma no
  abrió la ventana de Facebook, aunque el aviso del ERP dijo que sí. Repetir
  el clic la abrió. Antes de seguir grabando, mira que la ventana exista.

## Una animación se prueba a medio camino con el reloj lento (2026-12-18)

Un `shot` tarda más que una transición de 150 ms: dos capturas muestran el
antes y el después, nunca el movimiento, y eso no prueba si algo «parpadea» o
«se desliza». La app de debug expone `ext.flutter.timeDilation` en el mismo
VM service que usa `shot`: con el reloj 15 veces más lento, un `hover` de
`app_control.sh` y `_flutter.screenshot` en bucle dan unos 50 frames reales de
la transición. La posición se lee de los píxeles de cada frame (en el Mac no
hay PIL: el PNG se decodifica con `zlib` en veinte líneas de Python) y se
elige qué frames mostrar. **El reloj se devuelve a `1.0` en un `finally`**:
si queda lento, todo el ERP de prueba se arrastra para la sesión siguiente.
Así se midió la marca del buscador: de y=263 a y=161 sin saltos, ~100 ms al
90 % a velocidad real.

## El teléfono del dueño por adb (2026-11-09)

- **adb deja de verlo.** Tras un bloqueo de pantalla o al reconectar el
  cable, `adb devices` sale vacío, pero `ioreg -p IOService -l -r -n
  SAMSUNG_Android` sigue mostrando la «ADB Interface». El servidor de adb
  llevaba dos semanas vivo y no vio la reconexión.
  - **Arreglo:** `adb kill-server` y después `ADB_LIBUSB=0 adb start-server`,
    con el backend nativo de macOS. Con el de siempre se volvió a perder a
    los pocos minutos.
- **Una nota de voz de prueba desde su WhatsApp a Viñabike:**
  - **El número:** lee el de `whatsapp_channels` con `is_active` a un
    archivo del scratchpad y úsalo desde ahí, sin imprimirlo. La primera
    fila por fecha es el «Test Number» de Meta (+1 555…), que no está en
    WhatsApp: abrirlo deja un diálogo «isn't on WhatsApp».
  - **El chat:** `am start -a android.intent.action.VIEW -d
    https://wa.me/<número> -p com.whatsapp`. En su teléfono el chat se llama
    «Viñabike ERP».
  - **El botón:** `uiautomator dump` da los `bounds` de
    `com.whatsapp:id/voice_note_btn`.
  - **Grabar y enviar:** `input swipe x y x y 6500` lo mantiene apretado
    (graba) y al soltarlo se envía. Mientras tanto, `say` en el Mac dice una
    frase, y la nota lleva una voz que no es la de nadie.
  - **Cuidado, hay dos WhatsApp:** `com.whatsapp` y `com.whatsapp.w4b`. La
    prueba de cliente sale del personal, `com.whatsapp`.

## Una historia de Instagram con botón propio (2026-11-29)

El enlace de una historia de Instagram es un sticker con la letra y el ícono
de Instagram. Para que no se vea, el botón diseñado se pone encima como
«sticker de foto», y eso sólo existe en la app del teléfono (Meta Business
Suite no deja poner una imagen encima). El dueño enchufa el teléfono con
Instagram abierto; lo demás se hace por `adb`, sin publicar hasta su sí. La
razón y las medidas de diseño están en
`docs/wiki/sitio-web/paginas/marca-y-tema.md`, «El enlace de una historia no
va suelto».

**Una historia publicada no se edita.** Su menú trae borrar, archivar,
guardar, enviar, destacar y poco más. Cambiarle el enlace o el botón es
subirla de nuevo y borrar la anterior, y la nueva parte de cero en vistas.
Eso se le dice al dueño antes de proponer rehacerla: después de dos historias
rehechas preguntó «¿no se podía simplemente editar las originales?».

Medido en su Galaxy (pantalla en 1080 × 2316, Android 17, Instagram 457):

- **`adb` no está en el `PATH`:** `~/Library/Android/sdk/platform-tools/adb`.
- **Ningún toque a una coordenada recordada.** `scripts/dev/phone_touch.sh
  tap <expresión>` lee la pantalla y toca sólo lo que encuentra por su texto,
  descripción o id. Dos accidentes con toques a ciegas el primer día: la
  bandeja de stickers no había abierto y la dirección del enlace quedó
  escrita en una caja de texto de la historia; y el selector de fotos abrió
  sin el aviso previo, así que el toque que iba al aviso marcó una foto
  personal del dueño (se desmarcó al tiro).
- **Cuenta:** la app suele estar en su cuenta personal. Mantener apretada la
  pestaña de perfil abre el cambio de cuenta; ahí está `vina.bike`. Se deja
  como se encontró.
- **Las imágenes:** `adb push` a `/sdcard/Pictures/Vinabike/` y `content call
  --uri content://media --method scan_file --arg <ruta>`. `adb push` conserva
  la fecha del archivo y la galería ordena por ella: se hace `touch` antes de
  copiar para que queden primeras.
- **Los avisos de permiso son del dueño.** Al tocar «Create», Android pregunta
  por las fotos: eligió acceso limitado, y en el selector del sistema se
  marcan sólo las imágenes copiadas (después, «Manage» › «Select more
  photos»). La pestaña STORY pide cámara y micrófono: no hacen falta, y el
  aviso se cierra con Atrás, sin responder. Negarlo dos veces lo deja en «no
  volver a preguntar». Detrás queda el botón de la galería, que alcanza.
- **El editor:** el lienzo ocupa de `0,94` a `1080,2014`, y la imagen se
  dibuja un píxel más abajo: `y` de pantalla = `y` de la historia + 95.
  «Your story» publica al tiro; hasta el sí del dueño no se toca.
- **El sticker de enlace:** «Stickers» › «Link Sticker», la dirección, y
  «Customize sticker text». `adb shell "input text '<dirección>'"` con la
  dirección entre comillas simples; en el texto, los espacios van como `%s`.
  `input text` sólo escribe letras sin tilde: el texto del sticker, que queda
  tapado, se elige sin tildes ni eñes («Ver la ruta al santuario»). Se lee de
  vuelta cada campo en el volcado antes de confirmar.
- **El enlace cubre el botón casi entero.** Sólo abre quien toca encima del
  sticker. El 2026-12-15 quedó chico en el centro, con el «VER CUADRO →»
  afuera, y lo notó el dueño. Un texto largo lo ensancha («VER CUADRO 715IND
  ENDURO HT 29» entra de 908 × 116) y un pellizco lo baja al alto del botón.
  Con un enlace puesto el formulario no vuelve a abrir y tocarlo sólo le
  cambia el color: para otro texto se arrastra al basurero y se pone de nuevo.
- **Dónde quedó cada sticker:** `scripts/dev/phone_touch.sh stickers`. El
  editor expone cada uno con sus `bounds` exactos; no hace falta medir en la
  captura.
- **El sticker de foto respeta la transparencia del PNG.** Un botón con
  forma propia (inclinado, con esquinas suyas) sale tal cual, sin caja ni
  sombra. A una imagen opaca la app le redondea las esquinas (radio 9,33 %
  del ancho). Entra a 540 px de ancho. Tocarlo le cambia la forma: se
  arrastra, no se toca. Si entró redondeado, un toque le devuelve la forma del
  PNG; los siguientes lo recortan en cuadrado y en círculo, y el ciclo vuelve a
  empezar (2026-12-15: un botón con margen transparente de 4 px también entró
  redondeado y así recuperó su corte).
- **Agrandar o achicar:** `phone_touch.sh pinch`; el `input` de Android no
  hace el gesto de dos dedos. Escala `D1 / (D0 + 16)` al abrir y
  `D1 / (D0 − 15)` al cerrar, en pasos de cerca de 1 %. Los dos dedos parten
  sobre el sticker: fuera de él, lo que se escala es la foto de fondo.
- **Mover:** `phone_touch.sh drag`. El sticker no se mueve hasta que el dedo
  pasa unos 22 px, y esa parte del recorrido se pierde. La herramienta avanza
  en pasos de 12 ms: con 700 ms son 58 pasos, y se pierde hasta el primero
  que pasa los 22 px (22,6 px en un arrastre de 195; 25,4 en uno de 246).
  Para caer exacto se pide `R` tal que `R − k·R/58` sea la distancia, con `k`
  el primer paso que supera 22 px. Un empujón de menos de 25 px no mueve
  nada.
- **Los stickers se imantan entre sí:** el borde de uno contra el centro del
  otro. Un arrastre corto queda pegado ahí. Lo que funcionó: alejarlo y
  traerlo de vuelta con un solo arrastre calculado; cayó a medio píxel.
- **Orden:** primero el enlace en su lugar (achicado, si hace falta, para que
  quepa entero bajo el botón), después «Photo sticker» con el botón; el
  último puesto queda arriba.
- **Compartir:** la flecha abre la hoja. «Sharing options» pregunta si va
  también a Facebook: «Not now» si la historia es sólo de Instagram. Después
  de «Share» sale «Also share to», con botones «Send» para mensajes: se
  cierra con Atrás. Y «Your notifications are off»: «Not now».
- **Comprobar:** se abre la historia propia desde la cuenta del negocio y se
  toca el botón: tiene que salir «Visit Link» con la dirección. En el visor
  la historia va 161 px más abajo que su `y` (66 más que en el editor). No se
  comprueba desde la bandeja de la cuenta personal: la bandeja se reordena,
  el toque abre otra historia y el visor sigue con las de otras personas, que
  quedan como vistas a nombre del dueño. Un toque fuera del botón también
  pasa a la historia siguiente.
- **Comprobar sin el teléfono** (2026-12-15): `instagram.com/stories/<cuenta>/`
  en el Chrome del dueño. La flecha derecha del teclado pasa a la siguiente; un
  clic a la derecha del marco cierra el visor. Un clic en el botón muestra
  «Visit link», y la dirección se lee del `<a>` de ese globo sin abrirla, para
  no sumar una visita propia en GA4.
- **Los números de una historia:** en el visor, «Activity» muestra las
  historias vivas con sus espectadores; «Stories Insights» da vistas, toques
  al enlace («Link clicks») y cómo salió la gente. Se leen **antes** de
  borrar: después no están.
- **Borrar una historia:** en esa misma hoja, elegir la miniatura, confirmar
  por su número de espectadores que es la que se quiere, «Delete story» y
  confirmar. Queda 24 horas en «Recently deleted».
- **Un volcado fallido deja el anterior.** Con un video en pantalla,
  `uiautomator dump` responde «could not get idle state» y el archivo viejo
  sigue ahí: se borra antes de cada volcado. Dos veces leí una pantalla que ya
  no estaba.
- **El dueño toma el teléfono apenas lee «listo».** Si aparece una pantalla
  que el agente no abrió, es él: se deja de tocar. Un toque mío para ir al
  inicio cayó en el campo de comentario del video que él estaba mirando.
- **Al cerrar:** se borran del teléfono las imágenes copiadas y
  `scripts/dev/phone_touch.sh clean` saca la herramienta.

## «Method not found» en una página nueva: falta en la lista `show` (2026-12-17)

Las páginas del ERP se cargan diferidas, así que una página nueva se nombra en
**tres** partes: su `export` en `erp_routes_barrel.dart`, la lista `show` de su
área en `app_router.dart` (`deferred as workshop`, `sales`, `stock`…) y su
`GoRoute`, que dice esa misma área. Si falta en la
lista, la recarga dice `Method not found: '…Page'` aunque el archivo exista, y
parece el compilador incremental dañado. No lo es: el analizador lo dice al tiro.
Costó media hora porque la salida del analizador se leyó con `tail` y el error
quedó más arriba: se filtra con `grep -E "error|warning"`, no se mira la cola.

## `app_control.sh type` pega el texto; no lo teclea (2026-12-04)

`keystroke` de System Events perdía los espacios y las tildes en la app de
Flutter: «¿Cuántos trabajos hay?» llegaba como «Cuantostrabajoshay?». Costó una
prueba entera del asistente y un reclamo del dueño. Ahora `type` copia el texto
con localización UTF-8 (sin ella `pbcopy` lo lee como MacRoman y las tildes
llegan rotas), lo pega con ⌘V en el campo que tiene el foco y devuelve el
portapapeles si tenía texto. Dos cosas que siguen valiendo:

- El texto va al campo **con foco**. Antes de escribir se comprueba con
  `app_control.sh read --filter "con foco"`; si el foco está en el buscador
  global, el texto cae ahí.
- Un campo sin `Key` ni etiqueta propia (el del asistente) no se alcanza con
  `tap --label` ni con `enter-text --key`: se le da foco con un clic por
  coordenada sacada del frame actual (o con `app_click` de Computer Use) y
  recién entonces se escribe.

## La app de prueba se abre sola y pide sus propios permisos (2026-12-04)

`native_session.sh start` ya no lanza `flutter run`: compila la app Debug
(`flutter build macos --debug`), la abre con `open` y se conecta con
`flutter attach --debug-url` dentro de la misma screen, con las mismas teclas
`r`/`R`. La causa: macOS le pide los permisos de privacidad (micrófono,
reconocimiento de voz) al **proceso responsable**, y una app hija de
`flutter run` tiene como responsable al terminal que la lanzó, que no trae los
textos de permiso de la app: al pedir el micrófono, macOS cerraba la app. Por
eso la voz del asistente estaba apagada en Debug desde hacía meses. Abierta con
`open`, su padre es `launchd` y pide sus propios permisos.

- La compilación lleva `--dart-define=VINABIKE_OWN_PERMISSIONS=true`, que es lo
  que enciende la voz en Debug (`ai_chat_bubble.dart`). Una app Debug lanzada
  desde VS Code no la tiene y sigue con la voz apagada, a propósito.
- La salida de la app (donde publica su VM service) queda en
  `.tmp/native-session/app.out`; la del attach, en el log de siempre.
- `stop` cierra el attach con `q` y, si la app sigue viva, le pide salir por su
  bundle ID (no es descendiente de la screen).
- La primera vez que se usa la voz, macOS pregunta por el micrófono y por el
  reconocimiento de voz de «vinabike_erp»: eso lo contesta el dueño.

