# Running the ERP or the storefront in a browser to verify UI

> Iterating on UI? The browser is **not** the fast loop. A native macOS debug
> session hot-reloads in 2-5 s and can be clicked and screenshotted by an
> agent: see [`AGENT_MACOS_APP_CONTROL.md`](AGENT_MACOS_APP_CONTROL.md). Use
> this document when the browser itself is the thing under test.

Use `scripts/dev/web_preview.sh`. Do not improvise the commands: the traps
below cost real time and every one of them looks exactly like "the app is just
slow".

```bash
scripts/dev/web_preview.sh start --erp --release  # ERP visual: reuse existing bundle or build if absent, then serve on :54330
scripts/dev/web_preview.sh build --erp --release  # rebuild after a verified edit round
scripts/dev/web_preview.sh url /profile   # the URL you must open
scripts/dev/web_preview.sh stop
scripts/dev/web_preview.sh log 40 --erp --release
```

Use plain `start` only when `debugPrint`/DWDS evidence is required. For normal
visual verification, ERP release mode keeps one compiled bundle that opens in
seconds instead of making the browser resolve the debug module graph.

Add `--store` for the public storefront. It is a different app, so it gets a
different entrypoint, port and browser origin, and the two run side by side:

```bash
scripts/dev/web_preview.sh start --store        # storefront on :54331 (debug)
scripts/dev/web_preview.sh url /productos --store
scripts/dev/web_preview.sh stop --all
```

**To simply look at and click through either app, prefer release mode** — one
compiled bundle that boots in seconds and is immune to Traps
1, 2 and 4 below, because there is no module graph to strand and no debug
service to hold state:

```bash
scripts/dev/web_preview.sh start --store --release   # reuse existing bundle or build if absent, then serve on :54331
scripts/dev/web_preview.sh build --store --release   # rebuild after code changes
scripts/dev/web_preview.sh stop --store              # stops both store variants
```

**El preview de producción no trae sesión (2026-10-13).** `:54330` lee
datos de producción, pero la sesión vive por origen y por navegador: en el
navegador integrado de Claude abrió en `/login`, y un agente no entra con la
cuenta del dueño. Costó un build release (~6 min) que no sirvió para las
capturas. Para ver datos reales se usa la sesión nativa
([`AGENT_MACOS_APP_CONTROL.md`](AGENT_MACOS_APP_CONTROL.md)) cuando el dueño no
la está usando; para recorrer un flujo nuevo sin tocar producción, el preview
`--local` con su fixture (abajo).

**Corrección 2026-09-24:** `start --release` comprueba si existe un bundle, no
si corresponde al código actual. En esta ronda reutilizó uno del 16-sep aunque
el código acababa de cambiar; para verificar una edición, ejecutar `build`
antes de `start`. Ese build tampoco genera snapshots por ruta: sin el paso
`generate_product_seo_snapshots.dart`, `/productos/...` cae al `index.html`
base y no ejercita la página instantánea. No declarar verificado su traspaso
por abrir sólo esa ruta en el preview base.

Los snapshots generados son archivos HTML sin extensión. Antes de esta
corrección el servidor release del preview los enviaba como descarga; ahora
los sirve con `text/html`. La comprobación debe leer el `Content-Type` de una
ruta generada y ver la página en un navegador, no sólo recibir HTTP 200.

`web_preview.sh` is the single owner of preview lifecycle — debug and release
are modes of the same script, sharing the port-ownership rules below.
(`store_release_preview.sh` survives only as a deprecated delegate.)

**2026-09-30 — portal con Auth/Storage local:** `build --store --local`
usa `lib/main_store.dart`, el stack local y el origen separado `:54335`.
Se fija la tienda sintética con `VINABIKE_STORE_TENANT_ID` y
`VINABIKE_STORE_SUBDOMAIN`; el sello del bundle incluye ambos. El perfil
hereda las guardas de URL local y clave pública del ERP local. Una ruta
`/cuenta` en el ERP release no acredita el portal: ese montaje depende de
la autoridad ERP y sus parámetros de desarrollo se ignoran en release.
Ese error dejó un spinner mientras se intentaba comprobar la foto privada.
La regresión mínima compila el entrypoint real con defines privados y sello
de stack/tienda; el consumidor se comprueba en el portal real, con su cliente.

```bash
VINABIKE_STORE_TENANT_ID=<fixture-uuid> VINABIKE_STORE_SUBDOMAIN=<fixture-slug> scripts/dev/web_preview.sh build --store --local
scripts/dev/web_preview.sh serve-release --store --local
scripts/dev/web_preview.sh url /cuenta/login --store --local
```

### VS Code interactive Chrome debugger

The launch configurations `Debug Vinabike Store (Chrome)` and `Reset State`
use the dedicated origin `http://localhost:54332`. They intentionally do not
reuse the normal preview origin on `:54331`: a release service worker or an
old debug module graph therefore cannot replace the code being debugged.

Before launch, `store_chrome_debug_preflight.sh` requires `:54332` to be free.
If a prior VS Code session still owns it, stop that session with `Shift+F5`;
the guard reports the exact holder and never silently chooses a random port or
kills a process it cannot prove belongs to the debugger. Debug responses use
`no-store`, and Chrome is launched with background throttling disabled so the
canvas continues pumping frames while VS Code is foregrounded. `Reset State`
also clears the local storefront caches and auth once per new browser tab;
hot reloads within that session preserve the state created after the reset.

The trade-off is explicit: the release preview does not hot-anything and needs
a rebuild (a few minutes) to pick up code changes, but every page load after
that is seconds and never hangs. The debug server remains the right tool for
`debugPrint` logs and DWDS, and the wrong tool for "does the page work".

Lifecycle safety rules the script enforces (and you should not work around):

- before start/stop it resolves who holds the port; it only ever signals
  processes it can positively identify as its own (recorded pids and their
  children, or the release server's exact argv identity). That release
  identity includes the canonical checkout root, target, mode, and port; there
  is no global marker-based process kill. A developer's own `flutter run` on
  the same port looks identical to ours by command line, so resemblance is
  never identity — a foreign holder is reported and the script refuses,
  exit 1. A transitional exception can retire the predecessor release server,
  but only when that exact PID is the configured port's listener and its argv
  ends with this checkout's `build/web_store_preview`, port, and legacy
  `vinabike-store-release-preview` marker. The generic legacy marker is never
  searched globally or treated as ownership;
- process termination is asynchronous, so both `stop` and the stop phase of
  `start` wait until the operating system reports the port genuinely free.
  If it remains occupied past the bounded release timeout, the command fails
  instead of launching a competing server or claiming that the preview
  stopped;
- readiness is bounded (release ~60 s, debug ~600 s), checks child liveness,
  verifies before and after the content probe that the port listener belongs
  to the newly recorded PID/start-stamp tree, and probes real content. This
  prevents a draining old server from satisfying readiness for its
  replacement. The release server returns 404 for missing asset-like paths
  instead of masking them with index.html, so the `main.dart.js` probe cannot
  false-pass; only route-like navigations fall back to index.html;
- release rebuilds compile into an immutable directory under
  `build/web_erp_preview_versions/releases/` or
  `build/web_store_preview_versions/releases/`; only the target's `current`
  symlink is replaced with an atomic filesystem operation after a successful
  build. The served path therefore has no delete/rename gap, and a failed
  build leaves the last good bundle serving;
- PID records include the operating system's process start timestamp. A
  one-line legacy record or recycled PID is discarded without signaling that
  process. Marker-based recovery also captures and revalidates that timestamp,
  argv identity, and listener PID immediately before sending TERM; it never
  escalates to a broad kill or `KILL`.

## The ERP against the local Supabase stack (`--local`, 2026-09-30)

The production ERP preview compiles `lib/main.dart` without Supabase defines,
and `SupabaseConfig` then defaults to **production**. The two local profiles
are ERP `--local` and portal `--store --local`. To click through the ERP
against local Auth, REST and Storage — synthetic users, fault injection,
anything that must not touch real data — use the local profile:

```bash
scripts/dev/web_preview.sh build --local   # compile lib/main.dart for the running local stack
scripts/dev/web_preview.sh start --local   # serve it on http://localhost:54334
scripts/dev/web_preview.sh stop --local    # (stop --all also stops it)
```

- **Release only, its own origin.** Port `54334` (`ERP_LOCAL_WEB_PORT`), its
  own PID/run dir and `build/web_erp_local_preview_versions/`
  (`WEB_PREVIEW_LOCAL_BUILD_STATE_DIR`; the generic override never applies to
  it). A port equal to the production previews' (`54330`/`54331`) is refused:
  browser storage is per origin, and a production session must never share
  one with a local bundle.
- **Defines come from the running stack, privately.** `scripts/supabase_cli.sh
  status -o env` goes to a 0700 temp directory; only `API_URL`, `ANON_KEY`
  and `PUBLISHABLE_KEY` are kept, written to a 0600 JSON passed with
  `--dart-define-from-file`, and deleted right after the compile. The keys are
  never in argv, the log or the terminal. The build refuses a missing stack, a
  URL that is not exactly `http://127.0.0.1:<port>` or `http://localhost:<port>`
  (so `http://127.0.0.1:54321@host` fails), and a key that is not public (a
  `service_role` JWT or an `sb_secret_…` key).
- **The editor's HTML view draws from the local store server.** The ERP
  bundle also gets `STOREFRONT_HTML_ORIGIN=http://127.0.0.1:4328`, the server
  of `services/storefront_html/tool/run_local_checkout.sh` on the same stack
  (`VINABIKE_LOCAL_STOREFRONT_HTML_ORIGIN` changes it; only a local address is
  accepted, and it is part of the stamp). Before 2026-10-08 the local ERP
  asked `https://vinabike.cl` for its drafts with a local session, so the
  HTML view could never draw there. Start that server before opening the
  editor.
- **No bundle crosses over.** The build fails unless the local API URL is
  compiled into the JS, and stamps the release with the stack's URL and a key
  fingerprint (`.vinabike-local-profile`, no key). The local server refuses a
  bundle without that stamp, the production previews refuse one with it, and
  `start --local` rebuilds when the stamp belongs to another stack. Code
  changes still need an explicit `build --local`, as in every release mode.
- **Signing in.** The local bundle has no production session and the login is
  the real one. Use only the disposable synthetic credentials of the named
  local fixture. A launcher can pass them by environment, as
  `scripts/e2e/run_task_form_local.sh` does; Computer Use can enter that same
  fixture's credentials in the verified local origin. Never use or save the
  owner's production password. Keep credential files private and do not
  capture the login tree. The local stack itself is started and inspected
  per [`AGENT_DATABASE_CONTRACT.md`](AGENT_DATABASE_CONTRACT.md).

This is the web client. A narrow window proves the compact web layout, not the
native phone client.

### Ver una pantalla con las funciones reales (`scripts/dev/local_shop`, 2026-12-21)

Cuando lo nuevo es una pantalla **más sus funciones de base**, contestar a mano
cada llamada (la receta de abajo) prueba lo que uno supuso, no lo que hace la
base. `local_shop` levanta un taller inventado sobre la estructura de
producción, con las migraciones pendientes aplicadas, y recorre la app real:

```bash
scripts/db/test_production_shape.sh --reuse supabase/tests/quick_review_tasks.sql  # deja la plantilla (~9 min si cambió producción)
python3 -B scripts/dev/local_shop/up.py up supabase/migrations/<pendiente>.sql     # base y REST, segundos
scripts/dev/web_preview.sh build --local && scripts/dev/web_preview.sh start --local
node scripts/dev/local_shop/drive.cjs '{"route":"/taller/pegas","width":390,"height":844,"touch":true}' \
  '[["tap","Hoy",{"exact":true}],["wait",2500],["shot","hoy"],["read","Falta|Llegó"]]'
python3 -B scripts/dev/local_shop/up.py down
```

- Entra con la sesión de una usuaria inventada y nada sale del equipo. No usa
  la app de debug, que es una sola para todas las sesiones, ni producción.
- `["back"]` y `["forward"]` son los del navegador, y el gesto de volver del
  iPhone. Ninguna otra forma de ver el ERP los prueba.
- `seed.sql` trae tres bicis en recepción. Para otro caso, otra semilla con
  `--seed`. `"dark":true` abre en oscuro. `up` parte siempre de cero.
- Mostró en una hora lo que 700 pruebas en verde no decían: la bici del color
  equivocado, dos flechas de volver, un ofrecimiento de lado a lado de la
  ventana y un presupuesto que al pasar no agregaba nada sin explicarlo.
- Si la app abre en el inicio de sesión, la base copiada está vacía: alguien
  rehacía la plantilla. `up.py` pide el mismo turno que las pruebas y no copia
  una plantilla sin sello.
- La semilla no trae chats ni avisos: lo que dependa de poder escribirle al
  cliente se ve distinto («Aprobación pendiente» en vez de «Presupuesto por
  enviar»).
- **`"iphone":true` abre como Safari de un iPhone** (390 × 844, 2026-12-30), y
  `"icon":true` además como abierta desde la pantalla de inicio. Sin eso la app
  cree estar en un Mac aunque la ventana sea angosta, y no se ve nada de lo que
  decide por ser un iPhone. El motor sigue siendo Chrome: lo que Safari niega
  está en la sección siguiente.
- **Con muchas migraciones pendientes, `up.py up *.sql` se cae** en la primera que
  se aplicó en producción en otro orden que su número. Se aplican por la hora en
  que entraron, no por el nombre.

### Un iPhone: lo que Safari hace distinto (2026-12-30)

Un mecánico usa el ERP desde el ícono de su iPhone. Casi todo se prueba en el Mac
y en Android, y ahí estas diferencias no se ven:

- **Lo que sale del toque.** Compartir, abrir otra pestaña, copiar, sonar, abrir la
  cámara y Face ID valen sólo justo después de un toque. Con una espera antes
  (`await` a la base, armar un PDF), Safari no hace nada y no avisa; `launchUrl`
  contesta que sí igual. Se hace antes de la espera, o se ofrece otro toque
  (`SnackBarAction`). Los dueños: `pdf_save.dart` (todo PDF; lo cuida
  `pdf_in_the_browser_contract_test.dart`), `file_share_web.dart`,
  `voice_note_player_web.dart` y `phone_lock_web.dart`.
- **No hay dictado de la página.** En el ícono de la pantalla de inicio no existe
  ([WebKit 225298](https://bugs.webkit.org/show_bug.cgi?id=225298)) y desde iOS 26.6
  puede quedar escuchando sin decir nada
  ([321436](https://bugs.webkit.org/show_bug.cgi?id=321436)). Dicta el teclado:
  `VoiceDictation.byKeyboard`.
- **Un solo hilo y poca memoria.** `compute` corre en la misma página: decodificar
  una foto de 12 MP con `package:image` la congela 3 a 4 segundos, y comprimir las
  ocho del ingreso de una bici, otros 3. La achica el navegador (`maxWidth` de
  `ImagePicker`) y el JPEG también lo hace él (`jpegBytes`); lo que se muestra
  lleva `cacheWidth`.
- **Un campo que nace de nuevo cierra el teclado.** Si al escribir cambia lo que
  envuelve al `TextField`, se pierde lo que sigue. `tester.enterText` no lo ve,
  porque vuelve a tocar el campo: se prueba con `tester.testTextInput.enterText`.
- **`kIsWeb` no es «computador».** Para eso está `DeviceIdentity.isPhone`, que
  reconoce el navegador de un teléfono, y `isPhoneBrowser`.
- **`test/unit/phone_browser_web_test.dart`** corre en Chrome con la regla de Safari
  puesta a mano (`flutter test --platform chrome`).
- **El motor de Safari, sin ventana ni teléfono:** `webkit_open.swift` abre una
  dirección a 390 × 844, dice cuándo dibujó, cuándo se fue el logo y qué errores hubo, y
  deja una foto. Con la sesión de `local_shop` entra al taller inventado. Es el WebKit
  del Mac; no toca, sólo mira.

  ```bash
  swift scripts/dev/webkit_open.swift http://localhost:54334/taller/pegas foto.png 16 .tmp/local_shop/session.json
  ```
- Queda para un iPhone de verdad: el teclado encima de la caja, el menú Compartir
  desde el ícono, Face ID, el sonido y que lleguen los avisos.

### Qué baja el ERP al entrar, y cómo se mide (2026-12-30)

Un mecánico entra al ERP desde su iPhone, y cada versión nueva le baja el programa
de nuevo. Hasta ese día bajaba el ERP completo antes de ver «Entrar»: la tienda, el
editor del sitio, los chats, la contabilidad y los sueldos.

```bash
node scripts/dev/web_first_load.cjs https://project-vinabike.web.app --red 4g      # lo publicado
node scripts/dev/web_first_load.cjs <la de antes> <la nueva> --veces 3              # alternadas
node scripts/dev/web_first_load.cjs <compilación --local> --red 4g --ruta /dashboard \
  --sesion .tmp/local_shop/session.json --lecturas                                  # qué le pide a la base, y cuándo
```

Ver el Inicio con la sesión abierta, a 390 × 844 y con el procesador a un cuarto. Entre
paréntesis, lo que baja hasta verlo:

| | 4G lento, antes | ahora | 4G, antes | ahora |
|---|---|---|---|---|
| Primera vez | 52,6 s (8,3 MB) | 29,2 s (4,3 MB) | 13,6 s | 7,1 s |
| Después de publicar otra versión | 37,4 s (5,8 MB) | 15,8 s (2,3 MB) | 11,2 s | 5,4 s |
| Segunda vez (no baja nada) | 8,3 s | 3,9 s | 7,8 s | 3,4 s |

De la primera vez, 1,7 MB son el motor de Flutter (2,2 en Safari), que se guarda un año.
De fondo llegan después el taller y los paneles: por versión, 4,4 MB en total en vez de
5,8.

**Dónde va cada cosa:**

- **Una pantalla** sale del pedazo de su área: `workshopPart`, `salesPart`, `stockPart`,
  `moneyPart`, `sitePart`, `officePart`, `homePart`, `entryPart` o `storePart`, en
  `AppRouter`. Cada uno baja la primera vez que se abre algo suyo.
- **Lo que abren la barra derecha, los mensajes del teléfono y el buscador** se pide en
  `toolbar_panels.dart`. Nadie importa el panel que abre.
- **Un servicio que parte con la app** (un proveedor de `main.dart`) trae al arranque
  todo lo que sus métodos llaman, se usen o no. Lo pesado va aparte y se baja al usarlo:
  el dibujo de una etiqueta en `niimbot_label.dart`, la tabla horaria del mundo en
  `store_zone.dart`, el lector de facturas en `pdf_text.dart`.
- **Las letras del sitio** (Oswald y Barlow) llegan con el pedazo que las usa:
  `finish_build.py` las saca de las que el motor baja antes de la primera pantalla.

Lo que cada equipo ya usó baja solo a los 4 segundos (`ProgramPart.loadUsed`), y en un
computador el resto llega al minuto: la página queda abierta por días, y después de
publicar otra versión un pedazo que no bajó ya no se puede bajar.

**Si un pedazo no baja**, en su lugar queda `DeferredLoadNotice`, con el marco alrededor y
la vuelta si se abrió encima de otra pantalla. Sin señal, «Reintentar» lo pide de nuevo ahí
mismo. Si se publicó otra versión, «Recargar», que pregunta cuando hay algo sin guardar
(`confirm_reload.dart`, la misma pregunta de «Actualizar»).

Lo que queda en el programa principal (9,5 MB sin comprimir) es sobre todo Flutter. Lo más
grande que se puede evitar son sus textos y fechas en más de cien idiomas. Una compilación
de prueba con sólo español e inglés baja 93 KB menos: medio segundo con 4G lento y 0,08 s
con 4G normal, sólo con cada versión nueva. Se dejó así, porque obliga a mantener propios
los textos y las fechas.

**Trampas:**

- **Importar no es pesar.** dart2js incluye lo que se alcanza a llamar: usar una
  constante o un método `static` de un archivo no trae su pantalla; crear un objeto trae
  todos sus métodos. Qué pesa de verdad lo dice `web_bundle_attribution.py` sobre una
  compilación con `--source-maps`.
- **En el Mac no se nota.** Ahí todo viene con la app: una página que nombra algo de otro
  pedazo anda en el Mac y en la web dice «Deferred library … was not loaded». Lo revisa
  `test/unit/erp_web_program_parts_test.dart`, que también dice por qué import volvió a
  entrar una pantalla al arranque.
- **Una descarga no termina en el reloj falso de `testWidgets`.** Con `deferred` en el
  lector de facturas, la pantalla que lee una se quedó esperando: 18 pruebas en rojo que
  sólo decían «no aparece Factura leída». Difiere la variante de la web
  (`pdf_text_web.dart`, `store_zone_world_web.dart`, `toolbar_panels_web.dart`); la otra
  trae todo puesto.
- **Los segundos sólo se comparan en la misma corrida y con el Mac tranquilo.** Cargado, la
  misma página dio de 10 a 31; con carga bajo 9, las tres vueltas dan lo mismo al décimo.
  Los megas no cambian.
- **Muchas áreas, muchos archivos.** dart2js deja un pedazo por cada combinación de áreas que
  comparte algo: con doce fueron 441, 380 de menos de 10 KB, y la primera pantalla pedía
  145. Flutter no deja pasarle la opción que los funde (`--merge-fragments-threshold`), así
  que `finish_build.py` junta los diminutos en uno.
- **Una compilación que termina no es una página que parte.** Ese paso la dejó en el logo
  para siempre con todas las pruebas en verde; ahora la compuerta la abre en un Chrome
  (`check_it_starts.py`).
- **Los viajes en fila tampoco se ven en los megas.** El Inicio necesitaba cinco, uno
  detrás de otro, para mostrar sus gráficos: la cuenta, lo que puede hacer, su perfil por
  segunda vez, el nombre del taller y los gráficos. Quedaron tres: con la página ya
  guardada, de 6,3 a 5,0 s con 4G lento y de 4,2 a 3,5 con 4G normal. En el Mac y en
  Android pasaba lo mismo, a unos 0,25 s por viaje. `--lecturas` dice cuándo sale y llega
  cada una.
- **Un plazo fijo no se ve en los megas.** El logo de carga tapaba el ERP 4 segundos con
  la pantalla ya dibujada debajo, en cada apertura, desde diciembre de 2025. Salió de
  comparar el primer cuadro con el momento en que se ve.
- **Qué mira `check_it_starts.py`,** en la compuerta y otra vez antes de publicar. Espera
  hasta leer «Iniciar Sesión»: mirar sólo que Flutter partió daba por buena una caída antes
  de dibujar, y otra sin el pedazo de la entrada, y una foto a plazo fijo
  (`--virtual-time-budget`) a veces salía antes que la pantalla. Si ningún navegador del
  equipo abre ni una página en blanco, avisa y deja pasar.
- **Nada ajeno antes de dibujar.** `main()` esperaba a Firebase, que la página ya no usa: si
  sus dos módulos no bajaban de Google, quedaba en el logo, sin error. Esa revisión abre la
  página sin salida a internet, así que otra espera como ésa no pasa.
- **Nadie espera un pedazo para poder irse.** go_router no navega si la pregunta de salida
  de una ruta (`onExit`) falla: con la de una compra esperando su pedazo, sin señal no se
  salía del aviso ni al Inicio. Una pregunta que vive en un pedazo va con
  `ProgramPart.mayLeave`.
- **Un `catch` ancho se traga lo que no bajó.** El lector de facturas devolvía nulo, y la
  pantalla decía que el PDF era un escaneo. `DeferredLoadFailure.of` distingue ese error.

### The whole ERP with made-up data, without a login or a database (2026-12-10)

Para ver o capturar una pantalla del ERP sin la cuenta del dueño, sin tocar
producción y sin sembrar la base local, se abre el bundle `--local` en Chrome
con Playwright y **el propio script responde por el servidor**. Arranca
autenticado en ~13 s y corre la app real: armazón, barra derecha, buscador,
chats. El 2026-12-10 reemplazó a dos caminos que no servían (el preview de
producción abre en `/login`; la base local no tenía las tablas) y mostró una
falla del teléfono que ninguna prueba veía (R-56). Playwright está en
`node_modules` de la carpeta principal; el script va en el scratchpad.

```js
const { chromium } = require('/Users/Claudio/Dev/bikeshop-erp/node_modules/playwright');
const browser = await chromium.launch({ channel: 'chrome', headless: true,
  args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
const context = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2,
  hasTouch: true, colorScheme: 'dark', locale: 'es-CL', timezoneId: 'America/Santiago' });
// La sesión: un JWT cualquiera, con `exp` a futuro. La llave sale del host local.
await context.addInitScript((s) => localStorage.setItem('sb-127-auth-token', JSON.stringify(s)), SESSION);
const page = await context.newPage();
await page.clock.install({ time: new Date('2026-12-10T13:30:00-03:00') }); // la hora de los datos
await page.routeWebSocket(/realtime\/v1\/websocket/, (ws) => ws.onMessage((raw) => { /* responde phx_reply ok */ }));
await page.route('**/*', (r) => { /* localhost:54334 sigue; 127.0.0.1:54321 lo contesta el script; lo demás, abort */ });
```

Lo mínimo que hay que contestar: `GET user_profiles` (una fila activa con
`tenant_id` y `role`), `GET tenants` (una fila con `shop_name`, `is_active`) y
`rpc/get_my_erp_profile` (`userId`, `tenantId`, `profileId`, `role`,
`permissions: {}`); `[]` sirve para todo lo demás. Con `Accept:
application/vnd.pgrst.object+json` y sin filas va un 406 `PGRST116`. Los
comandos que pide la app quedan en el script: se comprueba qué mandó.

- **Tocar por texto:** un clic en `flt-semantics-placeholder` prende la
  semántica; los controles se buscan con `[id^="flt-semantic-node"]` y se toca
  en el centro de la caja más chica que tenga el texto. No con
  `flt-semantics`: un enlace es un `<a>`, y buscándolo así se encontraba la
  lista entera y el toque caía en otra fila. Lo que está más abajo de la
  pantalla se desplaza antes de tocarlo. Sin semántica, coordenadas: en
  escritorio la app se dibuja a 0,8.
- **Una ficha que se cierra sola** es que el script no la contestó: un trabajo
  pide su fila de `mechanic_jobs` por id, su cliente y su bicicleta.
- **El teléfono** es el viewport angosto con `hasTouch`; sigue siendo la web,
  no la app Android.
- Los datos son inventados: nada de clientes en el script ni en las capturas.

Cinco trampas más, del 2026-12-11 (catálogo, «Ocultos con stock»); cada una
costó una ronda de capturas:

- **Lo que no se aborta:** el bundle baja CanvasKit y Firebase de
  `www.gstatic.com`, y las letras de `fonts.gstatic.com` y
  `fonts.googleapis.com`. Si «lo demás, abort» los corta, la app no dibuja
  nada y parece que el script no contestó. Las fotos de productos vienen del
  almacenamiento público de Supabase: se dejan pasar si la pantalla las
  muestra.
- **El primer clic después de cargar se pierde.** Antes del primero que
  importa van dos neutros: el título de la página y una pestaña inofensiva.
  Sin eso, el paso siguiente falla en otra parte y se culpa al selector.
- **Un botón semántico sin acción no se puede apretar.** Un control con
  `Semantics(button: true, excludeSemantics: true)` y sin `onTap` sale en el
  DOM como botón, pero el clic cae en su nodo semántico, que manda una acción
  que nadie atiende: no pasa nada. Es un defecto real, porque un lector de
  pantalla tampoco lo puede apretar, y `tester.tap` no lo ve porque toca por
  hit test. Se arregla dándole al `Semantics` el mismo `onTap`, no tocando por
  coordenadas.
- **Claro u oscuro no lo decide `colorScheme`:** la app usa su propia
  elección, guardada en
  `localStorage['flutter.vinabike_appearance_v2:<tenant>:<user>']`. El valor
  es texto JSON dentro de otro
  (`JSON.stringify(JSON.stringify({version: 2, tenant_id, user_id,
  theme_mode: 'dark', …}))`) y se pone con `addInitScript` antes de cargar.
- **Una fila que se desplaza de lado en el teléfono** (las pestañas del
  catálogo) no responde a la rueda: se arrastra con un gesto táctil por CDP
  (`Input.dispatchTouchEvent`: `touchStart`, varios `touchMove` y
  `touchEnd`).

### The site editor in the debug app, against this checkout's store (2026-12-10)

The «Vista HTML» asks the published store for its drawing. To see a change of
`services/storefront_html` in it, serve the store from the checkout and start
the debug session with its address:

```bash
PORT=4326 bash services/storefront_html/run_local.sh
NATIVE_SESSION_STOREFRONT_HTML_ORIGIN=http://127.0.0.1:4326 scripts/dev/native_session.sh start
```

- The page is a native view: `read`, `tap` and `shot` do not see it. Ask it
  with `app_control.sh web-eval 'js'` and look at it with `web-shot`. A click
  is an event sent to the element (`new MouseEvent('click', {bubbles: true,
  detail: 1, …})`; `detail: 2` writes on a text) and a drag is `pointerdown`
  on the handle, `pointermove` and `pointerup`.
- It runs against production: what is changed there is an unsaved draft until
  «Guardar», which is never pressed. Undo (`--key editor-dense-undo`) until
  «Guardado» shows again.
- The server does not reload: it is started again after each change. Hot
  reload does not take a class that changes its superclass, nor a view's
  `didChangeDependencies`: restart.
- In zsh, `"$ID:hero"` is not the variable and `:hero`: `:h` is a modifier
  (the folder of a path). Write `"${ID}:hero"` (20 minutes, 2026-12-10).

### The editor's page script without the app (2026-12-10)

What the editor's «Vista HTML» does on the page —marks, bar, handles, drags,
writing— is the script of `services/storefront_html/lib/src/editor_draft_view.dart`,
and it can be driven in a browser without the ERP:

1. Draw the draft with this checkout's server and the store's public reads:
   `dart run tool/draft_harness/render_draft.dart <blocks.json> <draft_home.html>`
   from `services/storefront_html` (its header says the environment). The
   blocks are the page's `website_blocks` rows from a production read.
2. Serve `tool/draft_harness/index.html` with `draft_home.html` and the same
   rows as `blocks.json` beside it. It loads the draft in a `data:` frame as
   the ERP on the web does, signs its messages, answers a drag's write and
   keeps what the page sent in `__msgs`; `pick(id)` picks a block.
3. `?base=` names where fonts and pictures come from: `run_local.sh` (the
   store on production reads, port 4325) or `https://vinabike.cl/` to see the
   published store's answer (R-49 was exactly that difference).

**Live must equal final** (owner, 2026-12-10). To check a handle, drag it
in the harness, note the value the page wrote (`__msgs`), draw the page again
with that value in its rows (`render_draft.dart`) and load it with `?draft=`:
the block's elements must sit where the drag left them. A page of one block
per type, from `websiteBaseBlockDefinitions[type].defaultData`, covers every
family at once; this found R-55's six causes in one pass. Measure at the
editor's real width too (1.247 CSS px on the owner's Mac), not only 1.440.

**No control may move nothing** (owner, 2026-12-10). `serve_draft.dart` of
that folder serves any draft on port 4327 and `editor.cjs` plays the editor
in a Chrome of its own, redrawing as the app does. Two probes run on it:
`probe_styles.cjs` sets each option of «Estilo» on each family of blocks and
measures what changed on the picture, and `probe_letters.cjs` each option of
«Letra» on each text. They found that four families painted over «Color de
fondo» and that eight could not align their texts (R-62).

The harness also plays the editor's part for writing (stage 2, 2026-12-10):
it answers a text's start with its stored words and formatting, a link with
`window.__pickHref` (named `window.__pickName`), and a button's start with
`window.__button`, which overrides the whole answer (`label`, `href`,
`variant`, `size`, `looks`, `sizes`). Give each button the answer the editor
gives: its value as the **normalized** draft holds it (the editor normalizes
on load, so a slide without a link has `/productos`) and its family's looks
and sizes (`WebsiteButtonFields`). An empty `href` there made a slide's
button vanish in the saved drawing, which the real editor never sends.
A photo's session (stage 3) is answered from `window.__photo` (what the
editor says at its start: `url`, `alt`, `framed`, `path`),
`window.__pickPhoto` (the picker's choice) and `window.__uploaded` (a dropped
file's address; none plays a failed upload). A file drop is played inside
the frame with a `DataTransfer` holding a `File` (a canvas's PNG) and
`DragEvent('dragover')`/`DragEvent('drop')` dispatched at the point;
`h.mouse.down/move/up` on `.vb-pan` drags the framing.
`?dark=1` gives the editor's dark colors. Compare a button with the same
probe as a text: its live computed style, then the page drawn with the
committed value.
A card of a list (stage 4) is answered `vbDraftListed` with «written»;
`window.__refuseCards = true` plays the editor's refusal. The bar's «Fondo»
and «Posición» are described as `websiteHtmlDraftMenus` says them (the
tones' colors only stand in) and answered `vbDraftValued`;
`window.__refuseValues = true` refuses. A layer's drag is checked against
the drawing with the sent `overlayOpacity` (and `showOverlay: true`). The harness picks
only blocks of the `blocks.json` beside it: to probe another page (the
home's real category grid, 2026-12-10), give it its own folder with a copy
of `index.html`, its `blocks.json` and its `draft_home.html`, and open
`<folder>/index.html` from the same server. A card's move is checked like a
handle: apply the message's `{index, side}` to the rows, draw them, and the
order must be the one the tag promised («Frenos → 5.º»).

Traps, each of which cost a round on 2026-12-10:

- **The local stack does not draw the HTML view today.** Its store schema is
  older than production's: first `PGRST200` (no `website_blocks_page_id_fkey`,
  because `add column if not exists` skips its `references`; now added in
  `core_schema.sql`), then 404 for `get_public_storefront_shell_if_changed_v1`
  and 15 more store functions missing. `tool/seed_local_editor.sh` seeds the
  production home and a synthetic admin, but the editor there shows the
  panel, not the page.
- **The local database is shared and gets reset.** Hours after seeding it was
  empty (another session's reset): seed again before relying on it.
- **A phone emulation needs a viewport.** Without
  `<meta name="viewport" content="width=device-width">` in the harness page,
  Chrome's mobile emulation lays it out at 980 px and the frame with it.
- **The page needs the keys for Escape.** A drag's `pointerdown` is cancelled,
  so a test (or a person) never focuses the frame by pressing a handle; the
  script focuses itself at the drag start, and on macOS the editor passes
  Escape on (`vbDraftKey`).
- A worktree has no `.fvm/`: `run_local.sh` falls back to the main
  checkout's SDK.
- **On a phone width the toolbar scrolls sideways under a sticky group.**
  «Listo» and ✕ stay pinned at its right end, over the buttons that have not
  scrolled into sight: a forced click on the color button there pressed
  «Listo» and ended the session. Scroll each button into view first
  (`scrollIntoView({ inline: 'center' })`), as a finger would.
- **Check what the page sends, not only how it looks.** Every live drawing
  matched while the page was about to store «RESERVA HOY» for «Reserva hoy»
  (`innerText` applies `text-transform`): read the commit's words in
  `__msgs` against what was typed.
- The page scrolls smoothly: a click waits for a target that is still
  moving. Set `document.documentElement.style.scrollBehavior = 'auto'` in
  the frame before clicking.

### Driving Flutter web with Playwright (2026-09-30)

Ten runs of the task-form journey found these. Each one looked like an
app defect, and one did cost three runs:

- **`locator.isVisible()` does not wait.** A Flutter menu (dropdown,
  `MenuAnchor`) opens with an animation. Until it ends, its items are
  `menuitem`s with **no name** and nothing painted. Checked too early, the
  «Asignar a» menu looked like it held only «Sin asignar» while the directory
  had answered 200 with two people: about 12 minutes chasing a non-defect.
  Use `waitFor({ state: "visible" })`.
- **Typing right after a click loses the first letter** in a field without
  `autofocus`: Flutter mounts the editable DOM element on focus. «Pastillas»
  was saved as «astillas». Wait for `toBeFocused()`, then assert `toHaveValue`.
- **Set `actionTimeout`.** Without it, a click on a missing control waits
  for the whole test timeout (12 minutes in the first run).
- **Accessible names are not the visible text.** Today `VbShellIconButton`
  doubles its name («Capturas Capturas»), the workshop dropdowns carry their
  emoji («📋 Vista: Tabla»), and a row's title lives inside its button's
  name. Match with a pattern, and read the tree (`ariaSnapshot`) when a
  locator fails.
- **Escape does not close a Flutter `Dialog`** once focus sits in the
  semantics DOM. Use its «Cerrar» button, scoped to the `dialog`.
- **A SnackBar opened under a dialog is not in the tree.** It sits behind the
  modal barrier, dimmed, and is never announced. A test that looks for it by
  text fails for that reason, not because the message is missing.
- **Save the tree on failure, never on `/login`.** The DOM password field
  holds what was typed.

The desktop workshop journey (`run_android_local_journey.sh --journey
workshop --surface web`, `e2e/workshop_local.spec.ts`, 2026-09-30) added:

- **Explore a held page instead of rerunning.** With `--hold`, a failed step
  leaves the page open with its session and it runs whatever lands in
  `.tmp/e2e/web-workshop-<fecha>-hold/cmd.js` (an async body with `page`,
  `h`, `expect`; answer in `out.txt`; `exit` ends it). The desktop names were
  learned that way in one sitting, not one run per control. The body has no
  `require`; `Buffer` is there.
- **Roles are not the phone's.** A tappable row or chip that only has a
  label is a `group` (the customer in «Seleccionar cliente», the task's
  line); the wheel-side menu offers `menuitemcheckbox`; the Enrayado wizard
  is inline on desktop and its wheels are `checkbox`es. Desktop also names
  things differently: «Productos y Servicios», «Configurar servicio Falta:
  …», the row's «Cambiar estado y ver acciones …», «Descargar o ver más
  acciones de presupuesto» (where «Facturar presupuesto» lives).
- **A text field's value is not in the tree until it has focus**: the edit
  form's title looked empty in `ariaSnapshot` and was filled on screen.
  `inputValue()` on an unfocused Flutter field is empty too.
- **Names keep their line breaks.** A caption under a field is the button's
  description, and a long group name joins lines with `\n`: `.` does not
  cross them, `[\s\S]` does.
- **`Tooltip` around a `Semantics(label:)` doubles the name and adds a second
  node** (the tooltip) with the same name; the click went to the wrong one.
  An icon button is an `IconButton` with `tooltip`, one node, one name.
- **A node past the table's visible width keeps its scrolled position.** In
  the jobs table the «Factura» column is off to the right; its menu's
  semantics box sat at x≈1236 with the table unscrolled, right on top of the
  «Detalles» cell, and only matched the drawing once the table was scrolled.
  Playwright clicked the box, and the «Detalles» editor opened «by itself»
  three runs in a row; it looked like an app defect after approving. Scroll
  the table with the wheel (`mouse.wheel(900, 0)` over it) before touching
  the right-hand columns, and back afterwards; compare `boundingBox()` with a
  screenshot when a click lands on a neighbour. For a screen-reader user on
  web this is a real mismatch; it is reported, not fixed.

The backup recovery journey (`--journey backup --surface web`,
`e2e/backup_local.spec.ts`, C2 2026-09-30) added:

- **An `AlertDialog` is `alertdialog`, not `dialog`, and its body is one
  `group`.** Title and body do not come as separate nodes: `getByText` on a
  row inside finds nothing. Read the dialog with `ariaSnapshot()`, collapse
  whitespace and match a pattern across rows. A list that shows «y N tipos
  más» after eight rows hides the rest from the tree too: what the test must
  see has to be among the first rows.
- **An `AlertDialog` whose only action is a `VbButton` publishes no node for
  that button on web** (open defect, 2026-09-30). The result's «Entendido»
  and the no-changes review's «Cerrar» are missing from the DOM (30 nodes:
  route, title, body), yet `find.bySemanticsLabel('Entendido')` finds the
  button in a widget test with the same snackbar sequence. The review with
  two actions (Cancelar + Restaurar) exposes both. Relayout and Tab do not
  bring it back. The barrier's «Cerrar» is exposed and Escape closes these
  dialogs (it did in this journey, unlike the workshop `Dialog` above), so
  the spec records `…=sin_nodo_web` and closes with Escape; it does not
  pretend the button exists. Two runs were spent before it was clear the
  button, not the locator, was missing.

A Storage outage is the real container:
`docker stop supabase_storage_bikeshop-erp`. Kong answers 502/503 at once,
and routes again after `docker start` once `/storage/v1/status` is below 500.
The launcher always leaves it started.

## Capturar la tienda HTML con un Chrome sin ventana (2026-12-15)

`services/storefront_html` arma de a una las páginas que piden los programas, y
un Chrome sin ventana se presenta como `HeadlessChrome`: la segunda página
seguida vuelve con 429 y la captura sale en blanco o con el texto del error,
como si la tienda local estuviera rota (`isMachineAgent`, en `machine_turns.dart`).
Se le da el nombre de un navegador de verdad: en Playwright,
`browser.newContext({ userAgent: 'Mozilla/5.0 (Macintosh; …) Chrome/… Safari/537.36' })`.
Un producto por vez y espaciado: cada página lee producción.

Una captura de la página entera de un teléfono puede dejar la foto principal
en blanco aunque en pantalla se vea: se confirma con una captura sólo de la
pantalla antes de buscar una falla.

## Ver la tienda con una respuesta de la base aún no publicada (2026-10-01)

La tienda del preview lee producción. Cuando el cambio de cliente depende de
una migración que todavía no se publica (columnas nuevas de una RPC), la
captura real con producción sólo muestra el cliente con la respuesta vieja.
Para ver el resultado final sin publicar nada:

1. Simular la respuesta nueva con una lectura de producción y los datos de la
   migración, guardarla como JSON y copiarla a
   `build/web_store_preview_versions/current/__spec_override.json` (el servidor
   release la sirve como `application/json`; un `build` nuevo la deja fuera).
2. Abrir la ruta, y **justo después** del `navigate` reemplazar `window.fetch`
   con `javascript_tool` para responder esa RPC desde el JSON: `http`
   (`BrowserClient`) llama al `fetch` global en cada pedido, y Flutter tarda
   ~8 s en arrancar, así que el reemplazo gana la carrera.
3. Navegar dentro de la app (`history.pushState` + `popstate`): recargar pierde
   el reemplazo.

Trampas: el catálogo guarda por sesión la foto de filtros de cada categoría,
así que una categoría ya visitada antes del reemplazo sigue con la respuesta
vieja; y un producto publicado puede responder «Producto no encontrado» por la
política pública de visibilidad (el cassette AE0190 sin stock lo hizo; el
neumático sin stock no): elegir productos que la tienda real muestra. Decirle al dueño qué parte de la captura es simulada; la captura
sin reemplazo prueba el cliente contra la base de hoy.

## Preview a pull request from any device (iPad, phone)

Every pull request that touches app code gets its own ERP web build on a
temporary Firebase Hosting channel, published by
`.github/workflows/firebase-hosting-preview.yml`. The link appears as a
comment on the pull request (posted by `github-actions`) and in the run
summary, about 8-12 minutes after the push; every new push to the PR replaces
it; it expires after 7 days. Open it in Safari on the iPad and sign in with
email and password.

What it is and is not:

- It is the **ERP** (`lib/main.dart`), built with the exact recipe of the
  `main` deployment (`firebase-hosting-merge.yml`). The storefront has its own
  publication contract and is not previewed here.
- It talks to the **production** Supabase project. Every sale, payment or edit
  made on a preview is real. Preview the screens; do not rehearse operations.
- `release.json` on the preview carries `target: "erp-preview"`, the deployed
  commit and the PR number, and the workflow refuses to finish until the
  channel serves that exact commit.
- A pull request opened from a fork gets no preview: GitHub gives forks no
  secrets.
- Google sign-in and e-mail links return to the page that started them, and
  Supabase only accepts allow-listed return addresses. Preview origins are
  dynamic (`https://project-vinabike--pr123-branch-abc123.web.app`), so the
  owner adds one wildcard once in the Supabase dashboard, Authentication →
  URL Configuration → Redirect URLs: `https://project-vinabike--*.web.app/**`.
  Email + password sign-in needs nothing.

One-time setup, owner only: the workflow runs in the GitHub environment
`Preview` and needs the secret `FIREBASE_SERVICE_ACCOUNT_PROJECT_VINABIKE`
there (the same service account the merge workflow reads from `Production`).
If the secret is scoped to `Production`, add it to `Preview` in GitHub →
Settings → Environments. The workflow also accepts a manual run
(Actions → *ERP web preview* → *Run workflow*, on any branch), which is how
the setup is verified without opening a pull request: the run summary shows
the link.

## Trap 0 — the storefront is not the ERP on another route

Production builds the store from its own entrypoint, `lib/main_store.dart`
(see `scripts/deploy.sh`). `lib/main.dart` only renders storefront UI when
`_detectPublicStoreHost()` recognises the host, so previewing the store through
the ERP entrypoint — with `--dart-define=FORCE_SUBDOMAIN=…`, say — boots the
entire ERP behind it: extra providers, extra preloads, extra concurrent
PostgREST traffic against the same project.

Catalog RPCs that normally answer in well under a second then run long enough
to cross the per-role `statement_timeout` (`anon` 3s, `authenticated` 8s) and
come back as `PostgrestException(57014, canceling statement due to statement
timeout)`. The catalog renders "No pudimos cargar el catálogo", which reads as
a broken query, or as something that only breaks on localhost. It is neither —
the same code loads 553 products fine from `--store`.

Two corollaries worth remembering when a page half-loads:

- the elapsed time in the console tells you which role the request used —
  ~4-5s means `anon`, ~12s means a signed-in session;
- `get_public_product_facets_v2` (v1 until 2026-09-16; v2 adds the
  technical-spec facets) is heavy enough to time out intermittently on
  production too. Facets degrade silently, so a 500 there is not the reason a
  catalog is empty.

## Trap 1 — a restarted server strands the open tab

A debug web build is not one bundle; it is thousands of separate module
scripts. When the server restarts, a tab that already loaded the previous
bootstrap keeps asking for modules that no longer exist. The page then sits on
the splash logo **forever**: the server answers requests, the console still
prints application logs, and nothing ever renders.

This is indistinguishable from a slow first compile, and waiting never fixes
it. Measured on this repository: a stranded tab sat at 227 s with the Flutter
view never mounted; the same build, opened with a cache-busting parameter,
rendered in 17 s.

**Always open the URL printed by `web_preview.sh url`.** Its `?cb=<timestamp>`
forces the tab to drop the stale bootstrap. A plain reload is not enough.

Symptom check, from the browser console:

```js
document.querySelectorAll('script').length   // ~16 = stranded, ~2700 = healthy
document.querySelectorAll('flutter-view').length  // 0 = never mounted
```

## Trap 1b — `localhost` and `127.0.0.1` are different origins

The signed-in Supabase session lives in browser storage, which is per origin.
Opening the preview on `127.0.0.1` therefore starts from empty storage and
drops you at the login screen even though the session on `localhost` is still
valid. The script only ever prints `localhost`; do not "helpfully" swap it for
the loopback address.

That session survives server restarts, so one manual login covers a whole
working session. Credentials are never stored in the repository, in
configuration, or in agent instructions.

The two targets already sit on different ports, so they never share storage:
an ERP login on `:54330` cannot leak a session into the storefront on `:54331`.
That is deliberate — a storefront visitor is anonymous, and a stray ERP session
silently changes both the Postgres role and the account UI in the header.

## Trap 2 — there is no hot restart here

The `web-server` device cannot hot restart. It needs the Dart Debug Chrome
extension to accept one, and a failed attempt leaves the running instance
unusable, forcing a full restart anyway.

So the number to optimise is **how many restarts**, not how fast one is:

1. make all the related edits;
2. run `flutter analyze` and the focused tests;
3. restart once;
4. verify every affected screen in that single session.

Restarting after each individual edit is the slowest possible loop.

## Trap 3 — "server ready" is not "app ready"

`flutter run` reports that it is serving as soon as it can answer requests. The
browser then still has to load and boot the whole debug build. No server-side
probe can observe that client render, so `start` deliberately stops waiting
once the real JavaScript asset is available and prints the cache-busted URL.
Open that exact URL and wait for the visible app before taking a screenshot;
an arbitrary sleep only makes fast runs slow and still false-passes slow ones.

## Trap 4 — a backgrounded browser pane pumps zero frames

If the preview is driven through an embedded/automation browser pane rather
than a tab the user is actively looking at, the compositor throttles
`requestAnimationFrame` to **zero** while the pane is not displayed (measured:
0 rAF callbacks in 3 s). Flutter web schedules every frame through rAF, so
while hidden the app cannot paint, cannot run `addPostFrameCallback`s, and
cannot finish boot (`runApp`'s first build waits on the first frame).

What this looks like from the outside — all false alarms:

- the splash logo "never mounts" although all ~2 700 modules loaded;
- screenshots show a stale frame: a disabled button, a spinner, or the
  restrictive `Producto no disponible` SEO title, minutes after the state
  behind them already recovered (the logs show `✅ Found product` while the
  pixels still show the old frame);
- taps do nothing, because gesture resolution needs a frame;
- patching `document.visibilityState` changes nothing — the throttle is the
  compositor's, not the DOM's.

Interacting with the pane makes it worse: each tool call fronts and hides it,
and each re-front fires a lifecycle resume, which triggers the storefront's
freshness monitor (`markCacheStale` → product revalidation), so the app is
disproportionately observed in its 1–2 s "revalidating" window. Verify with
console logs, `localStorage`, and network evidence instead of pixels, and
treat a screenshot of an embedded pane as "last painted frame", not "current
state". A real foregrounded browser tab — the user's own — does not have this
problem, which is why the same build looks fine to a human and broken to the
automation.

The same holds for a tab of the owner's Chrome driven through Claude in
Chrome (2026-10-07): its tab-group tab reported `document.visibilityState ===
'hidden'`, and the published ERP «took 38 s» to show the dashboard — no
request between second 1 and 38, every step waiting for a frame that only
the next screenshot forced. It cost a round of investigating a startup delay
that does not exist. Check `document.visibilityState` before timing anything
there, and time from network entries (`performance.getEntriesByType`), not
from what the screenshots show.

## Trap 5 — the script's tests run on Linux in CI (2026-10-01)

`test/unit/web_preview_local_profile_test.dart` fakes `flutter` and `supabase`
with bash stubs, and the ERP Integrity Gate runs it on Ubuntu. A stub that
used the BSD-only `stat -f %Lp` passed every local gate on the Mac and then
failed three tests in CI (`stat: cannot read file system information for
'%Lp'`), which blocked the web deploy of `e0474159` and cost a second push.
A green local suite on macOS does not prove these tests: anything the stub or
the script calls must exist with the same flags on GNU coreutils (read file
modes with `python3 os.stat`, not `stat -f`/`stat -c`).

## What this does not cover

Flutter web paints into a canvas and does not publish an accessibility tree by
default, so `read_page` / `find` return an empty document and UI automation has
to click screenshot coordinates. Enabling semantics from `main.dart` was tried
and reverted: requesting it during bootstrap leaves the engine without a
mounted renderer and the app never paints. If you retry this, verify a real
rendered screen before keeping the change.
