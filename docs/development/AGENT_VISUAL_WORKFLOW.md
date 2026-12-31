# Cómo un agente prueba la UI real

Este documento es **el procedimiento** para probar la app real: la sesión de
debug, tocar por identidad, leer la pantalla y capturar el frame. Si algo acá
contradice a otro documento, gana éste para el ciclo de trabajo.

**Desde el 2026-12-06 no hay reglas de aspecto** (dueño: «todas las "reglas"
antiguas de UI, sácalas TODAS»). Cómo se ve el ERP lo crea Claude, con la vara
de Driver Earnings y LifeVault: `CLAUDE.md`, «El diseño del ERP: sin reglas de
aspecto». Ese día se retiraron también las herramientas para comparar la app
contra frames de Design (`visual_compare.py`, `design_window.sh` y el contrato
de traspaso), y lo que este documento decía de ellas se borró. Lo visible se
propone primero en un lienzo de Claude Design con datos reales y se demuestra
con capturas de la app: escritorio y teléfono, claro y oscuro.

Existe porque el mismo trabajo se improvisó cinco veces con cinco resultados
distintos, y porque cada improvisación costó una ronda: clics que caían donde
no debían, una captura de otra ventana, un compilador trabado leído como otra
cosa.

---

## 0. Las tres reglas que no se negocian

1. **Se toca por identidad.** La app corre contra **producción**: un clic que
   cae donde no debe escribe de verdad. Una coordenada se admite sólo para un
   objetivo sin identidad, tomada del `shot` actual y usada de inmediato;
   **nunca se reutiliza** después de navegar, redimensionar o reiniciar.
2. **Estructura de `read`, apariencia de `shot`.** Si un botón está
   deshabilitado o una fila seleccionada, eso se lee de la semántica. Deducirlo
   del color es inventar.
3. **La app de prueba se usa siempre, aunque el dueño esté en el Mac.** Lo dijo
   el 2026-12-15 («para con esa mierda de "no te interrumpo", usa la wea
   nomás») y corrige la regla del 2026-12-09, que mandaba soltarla. Si la
   pantalla cambió sola entre dos lecturas, la movió él: se vuelve a leer
   dónde está y se sigue, sin reutilizar coordenadas ni el `read` anterior.
   No se anuncia ni se pide permiso. Lo que el agente cambia para probar (un
   modo, el tema) se devuelve como estaba apenas está la captura.

---

## 1. La sesión de debug

```bash
scripts/dev/native_session.sh start      # ~1-2 min la primera vez
scripts/dev/native_session.sh status     # screen + pid + VM service
scripts/dev/native_session.sh reload     # tras editar · 2-5 s
scripts/dev/native_session.sh doctor     # POR QUÉ no responde
scripts/dev/native_session.sh stop
```

### Cuando el reload no vuelve

**Corre `doctor`. No lo diagnostiques a ojo.** Nombra la causa real:

| Lo que dice | Qué significa | Qué hacer |
|---|---|---|
| `hay un reload EN CURSO o colgado` | el log terminó en el spinner | **NO mandes otro**: dos reloads simultáneos se matan entre sí. Espera ~2 min |
| `el VM service no responde` | la app murió | `stop && start` |
| `hay un 'screen -x' abierto` | el dueño está mirando | **informativo, no bloquea nada** |

Ese último es el que engañó el 31/07: un attach del dueño se leyó como la causa
y se perdió una ronda. Un attach nunca impide recargar.

### Cuando la app se cuelga con un error

Copia la pila (`errors`, `log`) y haz `stop` **antes** de investigar: una app
de debug colgada en una aserción de layout llegó a 35 GB en ~12 minutos y agotó
la memoria del Mac (2026-10-06). Reproduce el error en una prueba de widgets y
vuelve a la app sólo para verificar el arreglo
(`AGENT_MACOS_APP_CONTROL.md` §1.12).

### Cuando `start` se niega

`hay una app debug viva sin sesión screen` significa que quedó un proceso
huérfano de un ciclo anterior. Se cierra por su ventana, nunca con un kill por
patrón:

```bash
P=$(pgrep -f "Debug/vinabike_erp.app/Contents/MacOS/vinabike_erp" | head -1)
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $P) to click button 1 of window 1"
```

**Si eso responde `Can't get window 1 … Invalid index (-1719)`, el huérfano no
tiene ventana** (2026-08-01). Pasa cuando el proceso sobrevive a su propia
interfaz: `status` lo ve vivo, el VM contesta, y no hay nada que cerrar. Un
`quit` de aplicación sí funciona, y no es una señal de proceso:

```bash
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $P) to quit"
```

**No lo resuelvas con `kill`.** El guard lo deniega —«generic process signaling
is blocked»— y tiene razón: apunta a un proceso que puede no ser el que crees.

Dos formas de esa trampa, que juntas cuestan una ronda:

1. **El guard escanea el comando completo.** Un `kill` al final de un bloque
   compuesto hace que se deniegue **todo lo que iba antes**, incluido el `quit`
   que sí habría funcionado. Manda el `quit` solo.
2. **`kill -0` no señala nada** —es la forma canónica de preguntar «¿sigue
   vivo?»— y el guard igual lo deniega, porque lee el verbo, no el flag. Para
   comprobar liveness usa **`ps -p <pid>`**, que dice lo mismo sin la palabra
   prohibida.

Y cuando lo que necesitas es apagar la sesión, la respuesta no es rodear el
guard: es **`native_session.sh stop`**, que es el owner canónico y desde el
2026-08-01 captura y limpia su árbol entero.

### Si la ventana queda tapada, `shot` MIENTE — y no avisa

La trampa más cara del 31/07, y la que hay que revisar **antes** de creerle a
una captura.

Cuando otra ventana tapa por completo la de `vinabike_erp`, macOS la marca
oculta, `framesEnabled` pasa a `false` y el engine **deja de rasterizar**. La
app sigue perfectamente viva: responde el VM service, acepta toques, cambia de
ruta. Lo único que no hace es dibujar.

Y `shot` no falla: devuelve **el último frame que el engine alcanzó a
rasterizar**. Navegué tres pantallas seguidas y las tres capturas salieron
idénticas y viejas, sin una sola señal de que lo fueran. Así es exactamente como
un agente termina afirmando algo falso sobre una pantalla que nunca vio.

Cómo se detecta en un comando —`read` sale en ~0,2 s cuando no hay frames,
porque ni siquiera intenta esperarlos:

```bash
start=$(python3 -c "import time;print(time.time())")
scripts/dev/app_control.sh read --filter zzz >/dev/null 2>&1
python3 -c "import time;t=time.time()-$start;print('engine', 'dibujando' if t>1 else 'DETENIDO: ventana tapada')"
```

`read` avisa por sí solo con `# el engine no entregó frame …` y sigue siendo
fiable —desde el 31/07 dibuja el frame a mano si no llega—, así que **la
estructura se puede verificar con la ventana tapada; los píxeles no**.

> **Esa sonda da FALSOS POSITIVOS y ya costó una afirmación equivocada
> (2026-08-01).** `read --filter zzz` **también** vuelve en 0,2 s cuando el
> filtro simplemente no encuentra nada, que es exactamente lo que hace `zzz`.
> Con esa lectura escribí en un handoff que la confirmación visual quedaba
> pendiente por ventana tapada; un `shot` de control mostró la app
> perfectamente rasterizada. **Para saber si el engine dibuja, mira el frame o
> el aviso que el propio `read` imprime (`# el engine no entregó frame …`), no
> un cronómetro sobre un filtro que no matchea.** Un filtro que sí matchea algo
> presente en pantalla sirve; `zzz` no.

**Cuando la ventana sí está tapada, la única solución es que asome un pedazo.** Moverla o traerla al
frente por AppleScript no basta si igual queda cubierta, y no es algo que el
agente pueda resolver solo: se le pide al dueño y, si no se puede, se declara
que la confirmación visual quedó pendiente. Deducirla de un `shot` viejo es
inventar.

### `window` captura POR REGIÓN DE PANTALLA: puede traerte otra aplicación

**Trampa nueva, 2026-08-01, y es de privacidad.** Con `shot` devolviendo un
frame viejo, el reflejo es probar `app_control.sh window`, que hace una captura
del sistema operativo. Pero recorta **el rectángulo donde está la ventana**, no
la ventana: si `vinabike_erp` no está al frente, ahí encima hay otra cosa. En
esa ronda devolvió, a pantalla completa, **una página web ajena abierta en otro
navegador** — contenido privado del dueño que nada tenía que ver con la tarea.

Se borró en el acto y no se usó. La regla:

- **`window` sólo después de comprobar que la app está al frente**, y aun así
  mirando lo que devolvió antes de razonar sobre ello.
- Si lo que devuelve no es la app, **bórralo de inmediato** y no lo describas:
  es contenido privado que se coló en el contexto.
- Para verificar la app, el camino es `shot` (va por el VM service y **no puede**
  capturar otra aplicación), con la app traída al frente primero.
- Si `shot` responde `Connection refused`, la app quedó sin VM: es un huérfano.
  No se prueba `window`. El 2026-12-06 se hizo así, y devolvió la ventana de
  Claude con la conversación del dueño. Al huérfano se le cierra la ventana
  (§1; ese día `quit` no bastó) y se arranca la sesión.

### Traer la app al frente: `open -a`, no `set frontmost`

```bash
open -a "$PWD/build/macos/Build/Products/Debug/vinabike_erp.app"
```

`osascript … to set frontmost of (process whose unix id is …) to true` **falla
en silencio** con esta app: devuelve sin error y el frontmost sigue siendo otro
—comprobado el 2026-08-01, quedó al frente un navegador—. `open -a` sobre el
bundle **no relanza** la app si ya corre (el PID no cambia): sólo la activa.

**Antes, mira si alguien está usando el Mac (2026-12-22).** `type`, `key` y
`open -a` le quitan el teclado a la persona. Esto dice hace cuántos segundos
nadie toca el teclado ni el mouse:

```bash
ioreg -c IOHIDSystem -r -k HIDIdleTime | awk '/HIDIdleTime/{print int($NF/1000000000); exit}'
```

Con menos de 30, sigue sin traerla: `tap`, `click`, `find` y `read` funcionan con
la ventana tapada, y sólo escribir y capturar la necesitan al frente. Al terminar,
devuelve el frente a la app que lo tenía y deja abierto el panel que estaba. Ese
día le cerré un panel y le cambié el tamaño a la ventana mientras la usaba.

Importa porque una app en segundo plano no rasteriza: `read` sigue diciendo la
verdad del árbol, pero `shot` devuelve el último frame viejo. **Síntoma exacto:
el árbol dice que el popover está abierto y el PNG muestra la pantalla sin él.**

### Después de cambiar el brillo, REABRE la ruta antes de capturar

Una ruta que ya estaba en la pila puede conservar píxeles del tema anterior. El
2026-08-01 el diálogo de 5g salió con su fondo oscuro y su texto claro **encima
de una app ya conmutada a claro**, y por un momento pareció un defecto de
contraste del componente. No lo era: era el frame rancio de la ruta.

Cierra la ruta, vuelve a una pantalla neutra, comprueba **ahí** que el brillo
cambió, y recién entonces reabre la ruta que vas a capturar.

### El ciclo completo es más confiable que el reload

El hot reload de este proyecto **se cuelga con frecuencia**, incluso en una
sesión recién levantada y sin nadie mirando. Cuando necesites ver un cambio con
certeza, `stop && start` cuesta ~1 min y nunca miente. Es una limitación real
del proyecto, no un error de operación: no la escondas en el reporte.

### Capturar el código de un worktree sin otra compilación (2026-12-10)

La sesión canónica compila desde el checkout compartido. Para mostrar el
código de un worktree no se para esa sesión ni se compila otra desde el
worktree: es otra compilación nativa completa y varios GB, con el disco en
~30 GB. Lo que funcionó dos veces ese día («Días cerrados» y «Métricas del
taller»), pidiéndole antes la app a la sesión que la maneja:

1. `git -C <checkout compartido> status --short` vacío. Si no, no se copia.
2. Se copian al checkout compartido los archivos de `lib/` del worktree que
   difieren de su `main`, modificados y nuevos. Uno que el worktree borró se
   puede dejar: si nadie lo importa, la recarga no lo compila.
3. `scripts/dev/native_session.sh restart` desde el checkout compartido (de 3
   a 33 s). Cada arreglo que salga de las capturas se copia otra vez y se
   recarga igual. Un cambio de `pubspec`, assets o código nativo no lo toma
   una recarga: eso se conversa antes.
4. Capturas sólo de lectura.
5. Se devuelve todo: cada modificado con `git show HEAD:<ruta> > <ruta>` (el
   hook niega `checkout` y `restore`), los nuevos a
   `~/.Trash/limpieza-<fecha>/`, `status --short` vacío, otro `restart`, y la
   app en la pantalla, el tema y el tamaño en que estaba.

Tres cosas de ese recorrido:

- Con el zoom de ventana del ERP (0,8) la app mide 1873 × 1033 lógicos en una
  ventana de 1498 × 858. Una tarjeta flotante que supone un alto fijo para
  decidir si abre hacia abajo queda cortada abajo: se ubica con el alto que
  mide (`CustomSingleChildLayout`), y su prueba reproduce esa geometría.
- `find` da coordenadas lógicas y `hover` pide píxeles del `shot`: el doble
  en Retina, también con el zoom 0,8 (`find` 1138,493 → `hover 2276 986`).
  `APP_CONTROL_HOVER_LEAVE=1` saca el puntero simulado después; sin eso
  queda encima y deja un aviso flotante («Abrir menú principal») en la
  captura siguiente.
- El panel de «Apariencia» no se cierra con `tap --label "Cerrar"` («nada que
  controlar»): se cierra con `key 53` (Escape).

**Con el checkout compartido ocupado, la captura sale de una prueba con el
JSON vivo (2026-12-12).** «Fuera de horario» no se pudo mostrar en la sesión:
el checkout compartido tenía 28 cambios sin commitear de otra sesión (paso 1).
Lo que funcionó, sin tocar la sesión ni el repo:

- La lectura de producción, armada con la consulta de la función y guardada
  como JSON en el scratchpad. Va sin `*`: el guardia de `query.sh` pide
  columnas con nombre sobre `messages`.
- Una prueba fuera del repo que monta la vista real con un servicio falso
  que devuelve ese JSON, y `matchesGoldenFile` con `--update-goldens`. Cinco
  capturas en una corrida pasan si nada inicializa Supabase.
- `TZ=America/Santiago flutter test …`: la prueba toma la zona del Mac (PST)
  y `toLocal()` corría las horas.
- La letra del tema se carga con su nombre (`FontLoader('Manrope')`, no como
  `Roboto`). Los íconos de marca de `font_awesome_flutter` se cargan como
  `packages/font_awesome_flutter/FontAwesomeBrands` desde
  `packages/font_awesome_flutter/lib/fonts/fa-brands-400.ttf`; sin eso salen
  cuadrados.

No es la app real y se dice así. La captura en la sesión queda pendiente
hasta que el checkout compartido esté limpio. Esa misma noche, cuando la sesión
que guiaba commiteó lo suyo, la rama se juntó al `main` local con `git merge
--no-ff <rama>` (sin empujar) y un `restart` de 6 s mostró la pestaña con los
datos vivos: sin copiar archivos ni devolverlos después.

### Tras un `restart`, el primer `shot` puede ser el frame de antes (2026-10-02)

Un `shot` tomado 6 s después de `restart` devolvió la ficha de la bici que
estaba abierta, con el defecto que se estaba arreglando; la app en realidad
había vuelto al Dashboard. Se leyó como «el arreglo no funcionó» y se buscó la
causa en otro lado durante una ronda. Antes de juzgar lo que un `restart`
cambió, confirma con `read` en qué pantalla está la app; si no es la que
esperabas, el `shot` era viejo.

### Un color que se ve mal se mide en una prueba, no a ojo (2026-10-02)

El lápiz de «Editar bicicleta» salía azul marino sobre la cabecera azul marino
del teléfono en oscuro. Tres rondas de reload y captura no dijeron por qué. Una
prueba de widget de diez líneas que monta `MainLayout` y lee el color del
`RichText` del ícono lo dijo en una corrida (`#082230` contra el
`chrome.foreground` esperado) y quedó como regresión
(`test/widgets/main_layout_compact_actions_test.dart`). Si un color no calza,
escribe la prueba que lo lee antes de la segunda captura.

Un `IconButton` que sólo tiene `tooltip` —atrás, menú, las acciones de la
cabecera compacta— no aparece con texto en `read` ni lo encuentra
`find --label`: sale como `[botón]` sin etiqueta. Se toca por coordenada del
`shot` actual (regla 3). Si el botón es de la pantalla que estás trabajando,
lo mejor es darle nombre en su dueño (`Icon(semanticLabel: 'Ocultar Cadenas')`
o `Semantics(label:)`, que diga **de qué** es): queda tocable por identidad y
un lector de pantalla deja de anunciar diez «Ocultar» iguales. Así se hizo con
las filas de «Navegación» el 2026-10-25, y desempatar dos iguales es
`tap --label X --index N`.

### Cuando producción no tiene el dato, la captura sale de una prueba (2026-11-02)

El pedido de una cotización aceptada no existía en producción el día que se
construyó: la app de debug no tenía qué mostrar, y crear uno de prueba ensucia
la base. La captura salió de una prueba de widget con el tema y las letras de
la app: `test/widget/customer_quote_detail_dialog_test.dart` (`QUOTE_SHOTS`) y
`test/widgets/online_orders_phone_layout_test.dart` (`ORDERS_PHONE_SHOTS`), con
`--update-goldens`. Hay tres trampas:

- Sin cargar `MaterialIcons-Regular.otf` (está en
  `.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/`), cada ícono sale como
  un cuadrado.
- Hasta el 2026-12-16, dos archivos juntos con `--update-goldens` fallaban con
  `MissingPluginException` de `app_links` (por `Supabase.initialize`). Ese día
  se arregló para todas las pruebas en `test/flutter_test_config.dart`.
- Las cifras de `VbMoneyText` salen como **barras negras**: usan IBM Plex
  Mono por `google_fonts`, que en la prueba no baja nada de internet y marca
  «google_fonts was unable to load font IBMPlexMono-…» aunque escribe el PNG.
  Se registra antes una mono local con el nombre de familia que busca
  `google_fonts`, `IBMPlexMono_<peso>` (`regular`, `500`, `700`…), y se apaga
  la descarga (`GoogleFonts.config.allowRuntimeFetching = false`): así la
  prueba no falla (2026-12-12).
- No es la app real, y se dice así en el reporte. La captura real se saca
  cuando exista el primer dato.

**La herramienta, desde el 2026-12-12, en el Mac y en la nube.** Las trampas
de arriba ya vienen resueltas en `test/support/frame_capture.dart`:
`setUpAll(prepareFrameCapture)` carga las letras (Barlow como la de las
pruebas, Manrope), los íconos y la mono de la máquina (SF Mono en el Mac,
DejaVu o Liberation Mono en Linux, Roboto si no hay ninguna), y
`await captureFrame('<nombre>')` guarda el frame donde se quiere la foto. Se
corre con `bash scripts/dev/capture_widget.sh <prueba> [--plain-name "<prueba>"]
[--out <carpeta>]`; sin esa corrida la prueba no carga letras ni escribe nada.
Las pruebas de la franja «Ya existe» de la factura ya la usan
(`test/widget/ocr_product_review_workspace_test.dart`). Para ver una pantalla
con datos de producción se escribe una prueba desechable en `test/` (fuera
de `test/` no resuelve `test/support`) que arma el widget con lo que leyó
`scripts/db/query.sh`, y se borra al terminar.

Dos trampas más, resueltas en el mismo archivo el 2026-12-12 tras costar una
vuelta de capturas de los pantallazos del asistente:
- una imagen (`Image.memory`, `Image.file`) se decodifica fuera del reloj
  falso de la prueba y salía **en blanco**, como si la miniatura estuviera
  rota: `captureFrame` la decodifica antes de guardar;
- con `debugDefaultTargetPlatformOverride` en macOS, iOS o Windows, el tema de
  Material pide la letra del sistema por nombre (`.AppleSystemUIFont`,
  `CupertinoSystemText`, `Segoe UI`) y el texto salía en **cajas**. Pasaba
  sólo si la primera prueba que armaba el tema era de esa plataforma (con
  `--plain-name`, o un archivo que parte por el escritorio), porque
  `AppTheme.lightTheme` y `darkTheme` son estáticos: se arman la primera vez
  que se leen, con la plataforma de ese momento, y las pruebas siguientes
  heredaban la tipografía de la de Android. `prepareFrameCapture` registra SF (o Roboto) con esos nombres,
  así que la captura de la plataforma del Mac sale con la letra que de verdad
  usa la app ahí.

### Igualar el lienzo a lo construido: los textos salen del widget (2026-12-10)

Al terminar «Métricas del taller», el lienzo tenía que decir lo mismo que la
app con las cifras del día. Copiar los textos a mano del código deja
diferencias que nadie ve hasta la captura (en el detalle de «Etapa» cambió en
qué hito va cada duración, y el estado se llama «Terminado», no
«Finalizado»). Lo que funcionó, sin tocar la sesión nativa ni el repo:

- Una prueba desechable **fuera del repo** (en el scratchpad) que arma el
  widget real con el JSON vivo de la lectura (`scripts/db/query.sh
  production --format csv --sql "select jsonb_pretty(…)"`) y lista
  `find.byType(RichText)` con `toPlainText()`. Se corre desde la raíz del
  paquete con `flutter test /ruta/absoluta/al/archivo_test.dart`: resuelve
  `package:vinabike_erp` aunque el archivo esté afuera. Imprime «Resolving
  dependencies» pero no cambia `pubspec.lock`. Un `￼` en la lista es un
  `WidgetSpan` (una marca de color con su propio texto en la línea
  siguiente).
- Las cifras con el mismo formateador de la app, en la misma prueba
  (`NumberFormat('#,##0.0', 'es_CL')` redondea 3,15 a «3,1» y 4,05 a «4,0»:
  calcularlas a mano daba «3,2»).
- Cada tablero se dibuja con `scripts/dev/design_board_shot.cjs` del
  checkout principal (el worktree no tiene `node_modules`) y se mira antes
  de subirlo. Un recorte de ese PNG sin PIL ni ImageMagick: una página de
  Chrome sin ventana con la imagen en `data:` y `screenshot({clip})`; con
  `file://` dentro de `setContent` sale en blanco.

### Una foto del lienzo se sube: con dirección externa sale rota (2026-12-11)

`design_board_shot.cjs` carga un `<img>` con dirección `https://`, y las fotos
de Supabase Storage salen bien en el PNG. El lienzo de Claude Design, en
cambio, las muestra rotas: sólo carga lo que está subido al artefacto. Pasó
con las siete mesas de «Ocultar de la web sin perder Google»; se vio al abrir
el lienzo en el visor y costó una publicación más.

- Las fotos se bajan al scratchpad, se achican (`sips -s format jpeg -Z 320`:
  de 10–300 KB a 10–40 KB) y se suben con `upload_asset`. Cada una queda en
  `/_blob/<id>`, y eso es lo que va en el HTML.
- En local se dibuja con `--blob <id>=<archivo>`. En zsh, una lista de
  `--blob` guardada en una variable llega como un solo argumento, igual que
  `click $C` más abajo, y las fotos salen rotas sin aviso: la llamada se arma
  desde Python o con `${=ARGS}`.

### La confirmación de algo destructivo no se toca en la sesión (2026-10-31)

La sesión escribe en producción, y el clasificador del agente niega el toque
final de una acción destructiva aunque el efecto sea inocuo. Pasó con
«Eliminar» sobre un producto que ya estaba inactivo: sólo le habría cambiado
`updated_at`. Esa escritura se prueba con pgTAP. En la app se recorre hasta el
diálogo, se captura y se cierra con «Cancelar»; abrir el diálogo no escribe
nada. El resultado (el aviso de después) se prueba con un test del texto. Así
se verificó «Eliminar archiva» (`1e03595a`).

En zsh, `click $C` con `C="779 191"` pasa **un** argumento y `click` responde
con su uso. zsh no parte una variable sin comillas como bash: se escribe
`click ${=C}` o se pasan las dos coordenadas por separado.

### Ver lo que aparece antes de guardar, contra producción: una guarda temporal (2026-12-07)

La hoja del motivo de B4.2 sólo sale con la regla encendida y justo antes de
cambiar un estado: en la sesión contra producción, un toque de más cambia un
trabajo real. Se probó así, sin escribir nada:

1. En el código, con la marca `// TEMPORAL-<bloque>` en cada línea: el
   interruptor forzado (`stageRulesMode => JobStageRulesMode.on`) y una guarda
   `if (true) return;` antes del envío.
2. Una marca visible en la misma recarga (por ejemplo «Estado · prueba»)
   y `read` hasta verla **antes** de tocar nada: si la marca no está,
   la recarga no entró y la guarda tampoco.
3. Al terminar, `grep -rn "TEMPORAL-" lib` vacío, recarga, y un read-back en
   producción de que no hubo cambios (por ejemplo, filas de
   `mechanic_job_status_transitions` del taller en la última hora).

Un arrastre del mouse (`drag`) no desplaza una lista de Flutter en escritorio:
el mouse no es un dispositivo de arrastre. Si lo que hay que tocar queda bajo
el borde de un menú anclado, se elige otro caso cuyo menú quepa (otro
trabajo), no se arrastra.

### Ver la app como la vería otra cuenta (2026-12-29)

Son dos preguntas y se miran por separado, sin crear una cuenta ni pedir una
contraseña:

- **Qué le ofrece la app**: el getter `profile` de
  `lib/shared/services/current_user_profile_service.dart` devuelve por un rato
  un `CurrentUserProfile` inventado, con el rol y los permisos que se quieren
  mirar y la marca `// TEMPORAL-perfil`. `reload`, recorrer el menú y las
  pantallas, capturar. Después `git show HEAD:<archivo> > <archivo>`, `reload`
  y `grep -rn "TEMPORAL-" lib` vacío. La base sigue contestando como la sesión
  de verdad: una lista llena ahí no dice que esa cuenta la vea.
- **Qué le contesta la base**: en un `begin … rollback` contra producción se le
  da el permiso a una cuenta que exista, se toma su identidad
  (`set local role authenticated` y `request.jwt.claims` con su `sub`) y se
  cuentan las filas de cada tabla, al lado de las mismas cuentas como
  administración. Así se vio que quien compra ve todas las compras y ninguna
  nómina, antes de que la primera cuenta tuviera el permiso.

### Un cierre mandado no es un cierre hecho: se confirma con `read` (2026-12-15)

Costó un trabajo real. En el ancho de teléfono se abrió la hoja de las fases de
un trabajo para mirarla, se mandó Escape y, en la misma orden, un clic por
coordenada a lo que quedaba debajo. La hoja seguía abierta, el clic cayó en «No
aceptó» y el trabajo pasó a «Retiro sin servicio» con el presupuesto
rechazado. Se deshizo en 49 segundos por el mismo comando de la app y se anuló
un WhatsApp al cliente que había quedado en espera.

- Después de cada cierre va un `read` que compruebe que ya no está, en una
  orden aparte. El toque siguiente se manda recién con esa respuesta a la
  vista, no encadenado ni en paralelo.
- Un toque por coordenada no va nunca detrás de un cierre. Si lo siguiente
  tiene clave o etiqueta, `tap` por identidad: sobre una hoja abierta falla en
  vez de apretar lo que haya.
- En la hoja del teléfono, la etiqueta «Cerrar» del asa es una acción del
  lector de pantalla: `tap --label "Cerrar"` responde y no cierra nada. Se
  cierra con Escape (`key 53`), y también se confirma.
- Un panel que ofrece acciones sobre un trabajo se abre en uno del cliente
  «Test»: alcance «Tests» de la tabla y el número en la búsqueda, para que en
  pantalla no quede ningún trabajo real. Con uno real se captura la fila.
- Si aun así pasa: deshacer por la app (`undoes_transition_id`, hasta 10
  minutos), y revisar `workshop_customer_notices` en la base: un cambio de
  estado puede dejar un aviso en espera para el cliente.

### Abrir no siempre es leer: el QR de la cuenta y el comprobante escriben (2026-11-06)

«QR de la cuenta» (ficha del trabajo y menú de la tabla) saca al abrirse un
código de cuenta nuevo con `issue_customer_portal_claim_code_v1`; el
diálogo del comprobante, para un cliente sin cuenta, también lo pide, y
`ensure_job_delivery_document_v1` arma el comprobante si faltaba. Para una
captura se abren sólo sobre el cliente «Test»; con un cliente real se
captura el botón y no la ventana.

### Capturas para una guía del equipo (2026-11-06)

El dueño pidió una guía con las pantallas reales en vez de texto («puro texto
es fome y no se entiende tan bien»). Lo que funcionó:

- Cada pantalla se captura con `shot` sobre el cliente «Test», y se recorta y
  se tapa **en los píxeles** antes de salir del Mac: teléfonos, correos,
  nombres de otros clientes, un QR vivo. Un recuadro encima en el HTML no
  basta; la imagen se puede abrir sola.
- El recorte y las tapas van con Playwright del repo
  (`node_modules/playwright`, `channel: "chrome"`: no hay navegadores de
  Playwright instalados) dibujando en un canvas, y `cwebp -q 82` deja 14
  pantallas en 632 KB.
- Los números van en el HTML como recuadros en porcentaje de la imagen, no
  pintados en ella. Se comprueban cargando la página local con Playwright y
  capturando cada figura (`elementHandle.screenshot`), en escritorio,
  teléfono y oscuro: así se vio que dos capturas lado a lado quedaban
  ilegibles y se apilaron.
- Lo que le llega al cliente sale de los textos reales: los correos se
  renderizan desde sus plantillas con datos inventados, y los WhatsApp se
  copian del chat de «Test» en Mensajería.

**Corregido el mismo día, dos veces:** una página larga con todas las
capturas no le sirvió («hazlo guiado weon, no todo vomitado en 1 solo
lienzo»), y por imágenes se refería a dibujos de lo que pasa en el día a día
(«imágenes que esquematizaran las situaciones cotidianas, como el cliente
llegando al taller»). La guía que quedó:

- Es una visita guiada: un momento por pantalla, con «Siguiente», los pasos
  numerados arriba y las flechas del teclado o el deslizar del dedo. Las
  tablas de consulta van aparte, en «Consultas».
- Cada paso parte con un dibujo de la situación: el cliente en el mesón, el
  mecánico con la bici en el soporte, el celular del cliente con la
  notificación. Los dibujos son SVG hechos en la misma página, con figuras
  planas y los colores del tema. Después va la captura del ERP: la cámara se
  acerca a lo que se toca (transform calculado en JS) y oscurece lo demás
  con un `box-shadow` enorme. Al final, lo que le llega al cliente.
- Para que no se note el borde del dibujo en un escenario más alto que el
  dibujo: `preserveAspectRatio="xMidYMax meet"`, `overflow: visible`, y el
  fondo y el piso dibujados más allá del `viewBox`. El texto dentro del
  dibujo va en 18 unidades o más, porque en un teléfono queda a la mitad; lo
  largo va en el panel, en HTML.
- La revisión recorre todos los momentos con Playwright y comprueba que el
  recuadro quede dentro del escenario. Las capturas se juntan en una sola
  imagen para mirar seis de una vez.

### Capturas de la tienda pública para una presentación (2026-11-12)

El dueño rechazó un mazo de láminas («ese ppt de mierda») y pidió el mismo
formato de la guía del equipo para una propuesta: escenas dibujadas,
«pantallazos reales de cómo se ve la página» con una compra paso a paso,
diagramas y láminas de materia. Lo que costó una vuelta cada uno:

- **`fullPage` pinta lo pegajoso en la mitad.** El checkout salió con el
  encabezado cruzando el formulario y el resumen encima de los campos. Sirve
  capturar el viewport en cada posición de scroll —es lo que ve el cliente,
  con el resumen acompañando— o, para una página larga, agrandar el viewport
  al alto de la página antes de capturar.
- **Una búsqueda de prueba escribe en producción.** La caja de búsqueda manda
  `POST /buscar/sin-resultados` y el término queda en «Búsquedas» del
  catálogo. El script bloquea esa ruta junto con la analítica; no bloquearla
  dejó una fila («gx eagle») que no es de un cliente.
- **El checkout se puede mostrar sin crear nada.** Con datos inventados sólo
  llama a `quote_public_online_shipping` y a `google-places-proxy`. «Realizar
  pedido» crea el pedido y aparta la unidad: no se toca, y el pago se cuenta
  con un dibujo.
- **La propuesta se muestra sobre la página real.** Se cambia el nodo en el
  DOM antes de capturar (la fila de stock y la caja de compra de un producto
  agotado) y el momento va marcado como propuesta. Antes y después con la
  cámara en el mismo lugar se lee mejor que un mockup.
- **Una pantalla del ERP para alguien de afuera se tapa en los píxeles:** el
  nombre del cliente, el margen del producto y el correo de la cuenta. Para
  editarla en un canvas, la imagen entra como `data:`; cargada desde
  `file://` el canvas queda manchado y `toDataURL` falla.
- **Un recuadro ancho no acerca la cámara.** Si lo que se marca ocupa más del
  40 % del ancho, el encuadre por omisión muestra la página entera y el texto
  no se lee. Cada momento puede fijar su encuadre (`view`, en % de la
  imagen), y un formulario con resumen al lado se cuenta en dos momentos
  sobre la misma imagen: la cámara se desliza de uno al otro.
- **El recorrido de revisión espera el cambio de escena** (el fundido dura
  170 ms) antes de decidir cuánto esperar. Si no, captura el dibujo antes de
  que aparezcan sus piezas con retardo y parecen faltar.

---

## 2. Interactuar con la app como un usuario

### Ubicar y tocar — por identidad

```bash
scripts/dev/app_control.sh find --label "Confirmar semana"
scripts/dev/app_control.sh find --key payroll-confirm-week
scripts/dev/app_control.sh tap  --key payroll-confirm-week
scripts/dev/app_control.sh tap  --label "Nóminas" --index 0
```

`find` resuelve el objetivo en el árbol vivo por `ValueKey<String>` o por
etiqueta de semántica/`Text`, y devuelve su rectángulo real. `tap` ubica y toca
en un paso, y **dice qué tocó**.

Un candidato sólo cuenta si su punto de toque está dentro del **viewport
lógico actual**, no está bajo `Offstage`, `IgnorePointer` o `AbsorbPointer`, no
declara semántica deshabilitada ni es un botón deshabilitado, y su propia rama
gana el **hit-test vivo** en ese punto. Por eso `find` no ofrece un control
fuera de pantalla, cubierto por otra capa, bloqueado o deshabilitado como si
fuera seguro tocarlo.

**Con más de un candidato, `tap` se niega y los lista.** `--index N` es un
índice entero base cero sobre esa lista: falta de índice ante ambigüedad,
texto no entero, valor negativo o fuera de rango son errores y producen
**cero eventos de puntero**. Esa negativa es una función, no un estorbo: tocar
«alguno» es exactamente cómo se dispara una acción que nadie pidió.

> **Dos espacios, una traducción explícita.** `shot` devuelve píxeles físicos;
> Flutter recibe eventos en coordenadas lógicas. En el backend normal (`app`),
> el script consulta el DPR vivo y divide las coordenadas del frame actual
> antes de crear el evento. En `APP_CONTROL_BACKEND=os`, transforma esos mismos
> píxeles físicos a la ventana actual y compensa su barra de título. Esto hace
> válido un punto tomado del **frame actual**; no vuelve válida una coordenada
> guardada. Después de navegar, cambiar layout/ventana/pantalla/DPR o reiniciar,
> toma otro `shot`. `click` queda sólo para lo que no tiene identidad —un punto
> dentro de un canvas, gráfico o imagen— y para probar la capa de eventos del
> sistema operativo. Nunca reutilices sus coordenadas.
>
> `find` imprime coordenadas **lógicas** (la mitad de los píxeles en Retina);
> `click` espera los **píxeles del `shot`**. Pasarle a `click` lo que dijo
> `find` toca la mitad de la distancia: el 2026-12-07 cayó fuera de un menú
> anclado y lo cerró. Con identidad se usa `tap`; sin ella, el punto se lee
> en el `shot`.

### Leer la pantalla

```bash
scripts/dev/app_control.sh read
scripts/dev/app_control.sh read --filter "pagar"
```

Recorre el **árbol de semántica** —lo mismo que Flutter le entrega a VoiceOver—
y devuelve etiqueta, valor, **estado** y tamaño, indentado por jerarquía:

```
Nóminas · [botón seleccionado] · 250x26
62 pendientes en Correo · [DESHABILITADO] · 268x38
Semana 27, 29 jun – 05 jul, $225.000 por pagar, SIN CONFIRMAR · [botón seleccionado] · 292x71
```

Cuesta texto en vez de una imagen, así que se puede usar seguido. Y si `read` y
`shot` discrepan, **esa discrepancia es el defecto**: lo que anuncia un lector
de pantalla es la semántica.

**Los estados que dice (2026-12-10):**
- `seleccionado`: una pestaña o un ítem de menú;
- `elegido`: el segmento o la opción de radio que vale. Sólo el elegido lo lleva;
- `marcado` / `sin marcar`: una casilla;
- `encendido` / `apagado`: un interruptor.

Antes de esa fecha, `read` sólo conocía «seleccionado». Un `SegmentedButton`,
como el tema Sistema/Claro/Oscuro, se marca con *checked* y un interruptor con
*toggled*, así que se leían iguales elegidos y no elegidos. Eso pasaba con la
app, que sí los anuncia bien a VoiceOver, y no era un defecto de ella. Ese día
hubo que recortar un `shot` para saber qué tema tenía el dueño antes de
devolvérselo.

### Ver el frame exacto

```bash
scripts/dev/app_control.sh shot salida.png
scripts/dev/app_control.sh geometry        # pid · ventana · tamaño del frame
```

`shot` va por el VM service, así que devuelve el frame **renderizado**, no una
foto de la pantalla: no lo ensucia otra ventana encima ni el cursor del dueño.

### Cambiar de breakpoint

```bash
scripts/dev/app_control.sh view 384x832        # teléfono; con `dark`, en oscuro
scripts/dev/app_control.sh view off            # como estaba
```

No mueve la ventana ni toca la preferencia de tema, y sirve con la pantalla
bloqueada (2026-12-30, runbook macOS). Anchos útiles: **384** (el celular del
dueño) · **430** · **880** (tableta) · **1246** (la ventana de siempre) · **1672**
(escritorio grande).

**Bajo 900 de ancho la ventana pierde el zoom de escritorio (2026-12-18).**
`WindowZoomScope` aplica el 80 % sólo desde 900: una ventana de 312 puntos es
un teléfono de 312 de ancho lógico, más angosto que cualquiera real, y los
títulos salían cortados con «…» sin estarlo en un teléfono. El del dueño
(Galaxy S23 Ultra) mide 384; se prueba entre 360 y 430.

**Si el dueño está usando la ventana de debug**, no se le cambia de pantalla ni
de tamaño (con `view` también lo vería) para revisar un diseño: se dibuja el widget en una prueba a
PNG (`RepaintBoundary` → `toImage`, con Manrope cargada como en
`home_screen_widgets_test.dart`) y se mira la imagen; la captura de la app real
se toma cuando la suelta. Un toque se manda por identidad
(`app_control.sh tap --label X`), no por coordenada: ese día dos toques por
coordenada a ancho de teléfono no cambiaron la pestaña y no se encontró por
qué. Para gestos táctiles reales y áreas seguras de verdad, el emulador de
Android; para mirar sólo la composición, basta `view`.

**2026-12-15 — `OverlayEntry.remove()` síncrono al cruzar un breakpoint con `LayoutBuilder`, y la trampa de `entry.mounted`.**
Si una celda de tabla (como `JobPhaseCell`) tiene un `OverlayEntry` abierto o
escucha `ScrollPosition` y al redimensionar de escritorio a teléfono un
`LayoutBuilder` desmonta la tabla dentro de `performLayout`, llamar a
`entry.remove()` o `setState()` de forma síncrona en `dispose()` o en el
listener de scroll lanza `_RenderLayoutBuilder was mutated in
_RenderLayoutBuilder.performLayout` y deja el árbol corrupto hasta un
`restart`. Cuando `SchedulerBinding.instance.schedulerPhase ==
SchedulerPhase.persistentCallbacks`, diferir `entry.remove()` y `setState` a
`WidgetsBinding.instance.addPostFrameCallback`. **No condicionar `entry.remove()`
a `if (entry.mounted)`**: entre `overlay.insert(entry)` y el primer frame
construido, `entry.mounted` es `false` aunque ya esté insertado en el
`Overlay`; si se cierra en ese intervalo (por scroll, hover a otra fila o
desmontaje), `if (entry.mounted)` omite el `remove()`, limpia la referencia y
en el frame siguiente el popup aparece como zombi imposible de cerrar. Llevar
un booleano propio `_removed` idempotente desde `overlay.insert`.

---

## 3.b Recetas: las operaciones de todas las rondas, para copiar y pegar

Esta sección existe porque el 31/07 un agente perdió **media hora** atascado en
poner la app en oscuro. Tenía los frames bajados y el procedimiento leído; lo
que faltaba era la secuencia concreta. Un procedimiento sin recetas se paga en
minutos de tanteo, cada vez y por cada agente.

**Si te atascas en una operación que no está acá, agrégala al terminar.**

### Llegar a un módulo

```bash
scripts/dev/app_control.sh tap --label "RR.HH."
scripts/dev/app_control.sh tap --label "Nóminas" --index 0
```

Si `tap` se queja de varios candidatos, `find --label X` los lista y `--index N`
desempata. Nunca por coordenada.

**Una semana de Nóminas fuera de la tira no se encuentra (2026-11-08).** Al
entrar, Nóminas selecciona la semana abierta más antigua y la tira muestra
cuatro tarjetas; con ocho semanas abiertas, `find --label "Semana 45"` dice
«sin coincidencias» aunque `read` liste su etiqueta completa («Semana 45, 02 –
08 nov, $245.900 por pagar, SIN CONFIRMAR»), porque `find` sólo ofrece lo que
está en el viewport. Se arrastra la tira con `drag` horizontal a la altura de
las tarjetas (escritorio `drag 2300 230 300 230`, teléfono `drag 800 272 60
272`, tomadas del `shot` actual) hasta que `find` la encuentre, y se toca por
esa etiqueta completa. Tras un restart la selección vuelve a la semana más
antigua, y ese día también volvió tras un hot reload: el encabezado dice cuál
está elegida (`read --filter "por resolver"` → «S45 · 3 por resolver · …») y
se vuelve a elegir antes de capturar.

**La rueda no mueve la lista de la revisión OCR; el drag sí (2026-09-05).**
`scroll X Y N` con el punto dentro del batch no desplazó nada;
`drag 1000 800 1000 300` sí. Para tocar una fila fuera de pantalla: `find
--key` en bucle con un `drag` corto entre intentos, y se declara «no
alcanzable» si tras cinco no aparece.

**En el picker, `--index` cuenta botones en el orden del árbol, no el visual
(2026-09-05).** «Seleccionar producto» índice 1 vinculó el candidato que se
veía primero. Se localiza el botón por la coordenada `y` del nombre del
candidato (`find --label "<nombre>"`) y se toca el `find --label "Seleccionar
producto"` de esa misma fila; o se escribe en el buscador del picker hasta que
quede un solo botón.

### Mandar un correo del negocio a un cliente (2026-12-02)

El conector Gmail de la sesión abre el correo personal del dueño. El del negocio
sale desde la app. `query.sh` no entrega el correo del cliente porque lo frena
la guardia de datos personales: se lee en la ficha del pedido o del cliente,
dentro de la app.

```bash
# «Correo» en la barra lateral no tiene identidad: se toca con un punto del shot actual.
scripts/dev/app_control.sh tap --label "Redactar"
scripts/dev/app_control.sh enter-text --key mail-compose-to --text "<correo>"
scripts/dev/app_control.sh enter-text --key mail-compose-subject --text "<asunto>"
scripts/dev/app_control.sh enter-text --key mail-compose-body --text "$(cat cuerpo.txt)"
scripts/dev/app_control.sh read | grep -n "Desde\|Enviar · "   # Desde: contacto@vinabike.cl
# Sólo después de mostrarle el texto al dueño y con su «envíalo»:
scripts/dev/app_control.sh tap --label "Enviar"
scripts/dev/app_control.sh read | grep "Correo enviado"
```

`enter-text` reemplaza el valor entero del campo y acepta saltos de línea y
tildes. `type` escribe con el teclado del sistema y trae la app al frente,
encima de lo que el dueño esté usando.

Un campo sin clave ni nombre (el buscador de la venta rápida) se toca con
`click` y se escribe con `enter-text --focused --text "…"` (2026-12-30), que
escribe en el que tiene el foco. Ese día `type` no escribió nada, con la
pantalla del Mac apagada. `click` va en píxeles de la captura entera (el doble
de lo que dice `find`): con la mitad se tocó otro control.

### Cambiarle el estado a un trabajo de prueba (2026-11-05)

La tabla de Trabajos esconde los trabajos de prueba en todos sus filtros,
«Todos» incluido, y su buscador tampoco los encuentra: «Test» y «00333»
daban «No se encontraron resultados» con el trabajo vivo en la base. Lo
decide `mechanicJobMatchesTestFixture`
(`lib/modules/bikeshop/services/mechanic_job_visibility_policy.dart`): un
cliente o una bici que se llama «Test …» o «Prueba …», o un texto con
«[test», «[prueba», «test perfil», «test data», «sandbox» o «dummy». Sólo la
app de depuración tiene el filtro **«Trabajos: Tests»**, que muestra
únicamente esos.

**Una prueba se crea como prueba desde el principio** (2026-12-24): con el
cliente «Test», nunca con una ficha real a la que después se le agrega la
marca. El centro de notificaciones decide al llegar el aviso, y el dueño
encontró «3 trabajos nuevos» que eran tres ensayos nuestros («para que no
confundan»). Si una prueba igual entró como real, su aviso se saca:

```sql
delete from public.erp_notifications notice
 where notice.tenant_id = '<tenant>' and public.erp_notice_is_test_internal(notice);
```

La ficha del trabajo no tiene control de estado: el estado se cambia desde
la tabla, con el chip «Cambiar estado y ver acciones» de la fila. El buscador
global los encuentra y abre la ficha (para «Comprobante», «QR de la cuenta» o
el chat).

```bash
scripts/dev/app_control.sh tap --label "Trabajos"
# «Trabajos: Activos» → «Tests»; el chip de estado de la fila abre el panel.
scripts/dev/app_control.sh scroll X Y -10    # negativo baja: COMPLETADO va al final
scripts/dev/app_control.sh tap --label "Cambiar estado a Entregado"
```

`tap` cierra el panel y cambia la fila al instante. Un `click` en la misma
coordenada abre el panel de **otra** fila: tras un toque se saca un frame
nuevo antes de volver a tocar.

### Probar los avisos del taller por WhatsApp de punta a punta (2026-11-08)

La ficha «Test» lleva el celular del dueño: es la única forma de ver un aviso
en un teléfono sin escribirle a un cliente real. PG-00672 recorrió los cuatro
avisos con las plantillas nuevas en 32 minutos:

- **Cliente.** El buscador de «Seleccionar cliente» no se toca por rótulo:
  `click` con la coordenada del `shot`, `read` hasta `[campo con foco]` y
  `type "Test"`. Primero sale «test» en minúscula, otra ficha con correo. La del
  dueño es `tap --label "Test" --index 1`; se confirma por el teléfono de la fila.
- **Bicicleta.** «Seleccione una bicicleta» → «Test 1». Servicio y «Presupuestar
  primero» vienen marcados, así que queda `quotation` con `intake_kind = bike`.
- **Solicitud del cliente.** Su clave es `clientRequest_<id de la pestaña>`, así
  que `enter-text` no la encuentra, y `type` se come los espacios. Se pega con un
  AppleScript que:
  1. guarda `the clipboard as record`;
  2. pone el texto;
  3. trae al frente el proceso del PID debug y hace `keystroke "v" using command down`;
  4. devuelve el portapapeles.
- **La línea.** El presupuesto en PDF exige líneas y total mayor que cero
  (`workshop_notice_document_ready_internal`). En «Productos y Servicios»:
  `click` en «Agregar repuesto o parte», `type "cambios"` y
  `tap --label "SKU: M004"` («Regulación de cambios», $4.000). Por el nombre no
  resulta: `find` lista dos, porque la línea de piolas también lo contiene, y
  `tap --index 1` responde «fuera de rango (1)».
- **Guardar.** La app vuelve a «Trabajos: Activos». El trabajo se ve en «Tests».
  En el panel de estado, «Terminado» y «Entregado» quedan bajo el borde: hay que
  hacer `scroll` dentro del panel antes del `tap`.
- **Presupuesto con botón.** El trabajo se guarda en «Pendiente», y el aviso
  `quote_ready` sale sólo en `ESPERANDO_APROBACION`. Para que salga:
  1. abrir el estado de la fila: `click` en el chip con la coordenada **física**
     del `shot`; `find` entrega coordenadas lógicas, la mitad, y ese clic cae en
     otra parte;
  2. `tap --label "Cambiar estado a Esperando Aprobación"`.

  El presupuesto sale 5 minutos después.
- **Para tocar «Aprobar presupuesto» de nuevo hace falta otro trabajo** (2026-11-08):
  - WhatsApp apaga el botón después del primer toque;
  - la base manda un solo aviso de cada tipo por trabajo
    (`workshop_customer_notices_once`), así que devolver el mismo trabajo a
    «Esperando Aprobación» no manda otra tarjeta.

  PG-00673 se armó así a las 19:52. Su tarjeta siguió `pending` después de que
  Meta la entregó, y el toque del dueño la aprobó a las 20:04, unos 10 segundos
  después de tocarlo.
- **El presupuesto en dos toques se prueba con el número en la lista**
  (2026-12-02). El número va en `company_settings.workshop_quote_review_step`.
  La v3 tiene que estar `APPROVED` en `whatsapp_template_reviews` **antes** de
  pasar el trabajo a «Esperando Aprobación». Si no, sale la v2 y ese trabajo
  ya gastó su único aviso de presupuesto.

  PG-00736 se armó por SQL, como trabajo de «Test» con una Trek 3500 nueva y
  las líneas de un presupuesto real:
  - Insertarlo directo no deja recibo de alta, así que no manda «Bici
    recibida».
  - Las líneas no llevan producto del catálogo, así que aprobarlo no reserva
    stock.
  - Las líneas de un mismo `insert` comparten `created_at` y salen en el orden
    de su id. El orden del resumen se arregló corriendo `created_at` un segundo
    por línea.

**Cuándo sale cada aviso.**
- Cada uno espera antes de salir (`workshop_notice_enqueue_internal`): recibido
  2 minutos, presupuesto 5, lista 10 y entregado 2. Sólo sale de 9:00 a 21:00,
  todos los días.
- Si el trabajo cambia de estado antes, ese aviso se omite (`job_moved_on`).
  Antes de mover al estado siguiente se espera `state = 'sent'` en
  `workshop_customer_notices`.
- La entrega en el teléfono se lee en `messages.external_status`, por `message_id`.
- Cada PDF deja nombre y tamaño en `messages.metadata`
  (`workshop_notice_document_filename` y `…_size`), y su código queda con
  `workshop_notice_document_tokens.reads = 1`.

**El pedido de reseña no se puede probar con el número del dueño hasta
noviembre de 2027.** Sale 3 horas después de la entrega, y se omite
(`asked_this_year`) si a esa ficha **o a ese teléfono** ya se le mandó uno en
365 días. «Test» recibió uno el 2026-11-05, y las otras fichas con el mismo
número tampoco sirven. `resena_google_v2` se verifica leyendo el primer envío
real.

**Qué deja la prueba en la base.** Aprobar el presupuesto, desde WhatsApp o
desde el ERP, sólo pone `quotation_status = approved`
(`transition_mechanic_job_quotation`). Entregar un trabajo `quotation` no crea
factura, asiento ni stock: `handle_mechanic_job_change` ya no los hace y
`guard_mechanic_job_quotation_invoice` impide la factura. Sólo quedan el trabajo
y su aviso «Nuevo trabajo» en la campana.

### Llegar a un módulo EN COMPACTO (por el drawer)

Por debajo de 900 no hay barra lateral, y el drawer no se deja tocar por
identidad a la primera. Tres trampas seguidas, cada una cuesta un intento:

```bash
scripts/dev/app_control.sh click 28 28          # abre el drawer (el hamburger
                                                # no tiene identidad; coordenada
                                                # del frame actual, un solo uso)
scripts/dev/app_control.sh scroll 174 400 -6    # el módulo suele estar bajo el
                                                # pie: si no se ve, `find` dice
                                                # «nada que tocar», y tiene razón
scripts/dev/app_control.sh tap --label "RR.HH."
scripts/dev/app_control.sh read | grep -n "Nóminas"   # ← espera a que expanda
scripts/dev/app_control.sh tap --label "Nóminas" --index 0
```

1. **El hamburger no tiene etiqueta**: `find --label "Abrir menú"` no encuentra
   nada. Es el caso legítimo de coordenada.
2. **Lo que está bajo el pie del drawer no es tocable**, y `find` lo rechaza con
   «sin coincidencias: nada que tocar». No es un fallo del script: es su
   contrato. Se hace `scroll` primero.
3. **La fila padre tarda en expandir.** Un `find --label "Nóminas"` disparado
   justo después del `tap` sobre `RR.HH.` devuelve «sin coincidencias» aunque el
   `read` de un segundo después la muestre como `[botón]`. Comprueba con `read`
   antes de concluir que no está.

### Mirar un chat sin marcarlo leído (2026-12-07)

Abrir un chat en la app de prueba lo marca leído **para todo el equipo**: la
app corre contra producción y el contador «sin leer» del coworker se apaga.
Para mirar la franja del trabajo (B2.2) se eligió un chat cuyo último mensaje
era nuestro y se dejó sin abrir el que tenía «1
sin leer». En la lista, un chat fuera de pantalla no es tocable: se hace
`scroll` en píxeles del frame hasta que `find --label` lo encuentre.

### Abrir «Configurar» de una línea de servicio sin aplicar nada (2026-09-27, rehecho con G3)

Para capturar la configuración de un servicio sobre un trabajo real (la app
corre contra producción):

```bash
scripts/dev/app_control.sh tap --label "Buscar trabajos..."   # falla, pero enfoca
scripts/dev/app_control.sh type "PG-00414"
scripts/dev/app_control.sh tap --label "<cliente> · <bici> · <estado>"  # la fila
scripts/dev/app_control.sh tap --label "Productos y Servicios"
scripts/dev/app_control.sh tap --label "Acciones de Línea N, <servicio>"  # el «⋯»
scripts/dev/app_control.sh tap --label "Configurar servicio"
scripts/dev/app_control.sh tap --key service_configuration_cancel      # cerrar
```

- En escritorio se abre **bajo la línea**; en 430 px, en una hoja inferior.
  El chip «Falta: …» de la línea también lo abre.
- **Se cierra por clave, no por rótulo:** `tap --label "Cancelar"` puede
  resolver el «Cancelar» del trabajo, que sale del formulario. Las acciones
  del panel son `service_configuration_cancel` y `service_configuration_apply`.
  Escape también cierra con el foco dentro. «Aplicar» cambia la línea (sin
  guardar) y obliga a descartar al salir: no se toca para una captura.
- **En teléfono (430)** el «⋯» de abajo no es tocable hasta entrar al
  viewport: `drag 430 1500 430 600` en bucle hasta que `find` lo vea.
- `click` y `scroll` piden píxeles del `shot`, y `find` imprime lógicos; con
  `scroll`, las líneas negativas bajan (`scroll X Y -12`).
- **Escribir sin un campo con foco abre el buscador global** (2026-09-28):
  un `click` con coordenadas lógicas cayó fuera del campo de cantidad y el
  `type "1,5"` siguiente abrió la paleta de búsqueda con «1,5». Antes de
  `type`, un `read` debe mostrar `[campo con foco]` con el tamaño del campo
  que querías; la paleta se cierra con `key 53` (Esc). Los campos de
  cantidad y precio de escritorio no tienen clave: se tocan con `click` en
  píxeles del `shot`.
- Al salir: «Cancelar» del trabajo no pregunta si no hubo cambios; en la lista
  de trabajos, `tap --label "Inicio"` coincide con 11 textos de los hitos:
  `--index 0` es el del menú.

### Una línea de General en un trabajo con varias bicis, sin guardar (2026-09-28)

En producción no hay dónde verlo abierto: los 14 trabajos vigentes con dos
bicis tienen la factura pagada (sus líneas van con candado y sin `⋯`). Se arma
un trabajo nuevo y se descarta:

```bash
scripts/dev/app_control.sh tap --label "Nuevo trabajo" --index 0
scripts/dev/app_control.sh tap --label "Seleccionar cliente"
# click en el buscador (píxeles del shot), `read` hasta ver [campo con foco]
scripts/dev/app_control.sh type "Marte"        # el segundo Cirilo Marte tiene bicis
scripts/dev/app_control.sh tap --label "Cirilo Marte" --index 1
scripts/dev/app_control.sh tap --label "Productos y Servicios"
# agregar las líneas AHORA, antes de cualquier bici
scripts/dev/app_control.sh tap --label "Seleccione una bicicleta"
scripts/dev/app_control.sh tap --label "Monk Negra MTB"
# «+» de las pestañas (click), luego:
scripts/dev/app_control.sh tap --label "Totem 4423"
scripts/dev/app_control.sh tap --label "Bicicleta General"   # en 430 px; en escritorio "General" --index 0
```

- **Las líneas van antes que las bicis.** General vacía no tiene pestaña; lo
  que se agrega sin bici queda suelto y pasa a General al elegir la primera.
- **`type` se come los espacios**: «Cirilo Marte» llegó como «CiriloMarte» y
  el buscador no halló a nadie. Se busca una sola palabra.
- **El buscador de trabajos busca dentro del alcance elegido**: con
  «Trabajos: Activos» un entregado (PG-00187) no aparece. Se cambia a
  «Todos» y al final se vuelve a «Activos» (queda guardado en el equipo).
- Al contar trabajos reales, se excluye `deleted_at`: PG-00523 salía con dos
  bicis y estaba eliminado.
- Salir de PG-00187 (pagado) después de sólo cambiar de pestaña pidió
  «¿Descartar cambios?»; «Descartar» (`--index 1`) no escribe nada.

### Capturar un estado que sólo existe MIENTRAS carga

El esqueleto de carga (5k) se dibuja sólo en el **primer** montaje de la
página: una recarga conserva los datos y se queda en la vista real. Para verlo
no hace falta reiniciar la sesión —basta **salir del módulo y volver**, que
remonta la ruta— y la captura tiene que ir pegada al toque que entra:

```bash
scripts/dev/app_control.sh tap --label "Nóminas" --index 0
scripts/dev/app_control.sh shot frame.png     # sin nada en medio
```

Cualquier comando intercalado —incluso un `read`— pierde la carrera contra una
lectura de producción. Y **preparar la navegación antes**: expandir el menú, o
abrir y desplazar el drawer, en comandos aparte.

### Cambiar a oscuro, y volver

No hay comando: se hace por la UI del módulo de Configuración.

```bash
scripts/dev/app_control.sh tap --label "Configuración"
scripts/dev/app_control.sh tap --label "Apariencia"
scripts/dev/app_control.sh tap --label "Oscuro"      # o "Claro"
```

**Escribe la preferencia persistida del dueño**, así que no la dejes donde te
quedó por casualidad. **El valor al que se vuelve lo declara el handoff vigente
en su fila `Sesión canónica`**, no esta receta: durante la migración de Nóminas
ese valor es `Oscuro`, y una versión anterior de esta línea decía `Claro`, que
contradecía al handoff y hacía que cada ronda lo dejara distinto. Comprueba el
check en su sitio antes de cerrar.

**El camino corto es el popover «Apariencia» del sidebar (2026-09-02).** El
botón `Apariencia` al pie del menú lateral abre un popover con los segmentos
`Sistema · Claro · Oscuro`, cuyos textos llevan clave: `theme-mode-light` y
`theme-mode-dark`. Se cambia con `tap --key theme-mode-dark` y se vuelve con
`tap --key theme-mode-light`; espera ~3 s antes de capturar, porque el frame
siguiente al toque todavía puede traer el tema anterior. Dos trampas que
costaron una ronda: **mientras el popover está abierto, su velo se traga todo
`tap --label` del resto de la app** («sin coincidencias: nada que controlar»
sobre el sidebar, la búsqueda y el panel, aunque `read` los liste), y **no se
cierra por identidad**: se cierra con un `click X Y` sobre el velo, tomado del
`shot` actual, lejos del popover. Confirma el estado final con el `shot` del
popover reabierto —el segmento activo se ve resaltado— y ciérralo otra vez.

**Precisión 2026-09-05: `tap --label "Oscuro"` resolvió el `Text` (clave
`theme-mode-dark`, 39×16) aunque `read` liste el botón de 106×32, y el tema no
cambió; la ronda perdió tres capturas «oscuras» en claro.** Lo que sí cambia
el tema es un `click X Y` sobre el segmento, con la coordenada del `shot`
actual (el popover siempre se abre en la misma esquina), y el popover se
cierra con un `click` sobre el velo lejos de él. Confirma con un `shot` del
popover reabierto y luego `find --label "Oscuro"`: si no aparece, el popover
está cerrado.

**Si el toggle se resiste, no insistas a ciegas.** El pase oscuro también se
verifica sin la UI: `payroll_redesign_dark_host_test.dart` monta las superficies
en 6 presets × 2 modos y `payroll_visual_tokens_test.dart` verifica capas,
escalera de elevación y que un sheet no se confunda con el fondo. Para juzgar la
**composición** contra el frame igual necesitas la captura, pero no te bloquees:
sigue con un frame que no dependa del oscuro y vuelve después.

### Cambiar de breakpoint

```bash
P=$(scripts/dev/app_control.sh geometry | sed -n 's/^pid \([0-9]*\).*/\1/p')
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $P) to set size of window \"Viñabike ERP\" to {430, 928}"
```

**430** compacto · **880** tablet · **1180** sidebar expandido · **1672**
escritorio. Devuélvela como estaba al terminar.

> **La ventana se nombra, no se toma como «la de adelante».** El proceso expone
> **dos** ventanas —la real y una auxiliar de 66×20—, y `front window` resuelve
> a veces a la auxiliar: el `set size` **devuelve sin error y no pasa nada**.
> El 2026-08-02 costó tres intentos y un desvío diagnosticando permisos de
> Accesibilidad que estaban bien. Compruébalo con
> `... to get {name, size} of every window`, y redimensiona siempre
> `window "Viñabike ERP"`. Un `geometry` después del resize es la confirmación
> barata de que la ventana que cambió es la que estás mirando.

### Si un panel ignora `scroll`, usa `drag`

```bash
scripts/dev/app_control.sh drag 900 700 900 300     # arrastra hacia arriba
```

**2026-08-01.** El panel «Salario y Horas» de la ficha de trabajador **no se
movió** con `scroll` —cuatro intentos, dos posiciones distintas— y una ronda
anterior lo dio por bloqueado, dejando ese estado sin verificar. `drag` lo movió
a la primera: es un gesto de arrastre, que el `Scrollable` de Flutter atiende
aunque los eventos de rueda no le lleguen.

Antes de declarar una pantalla inalcanzable, prueba el otro gesto. Y comprueba
con `find` en vez de con `read`: `read` lista el nodo aunque esté fuera de la
vista, mientras que `find` sólo devuelve lo que de verdad se puede tocar — la
diferencia entre «existe» y «llego».

**2026-08-02: al DRAWER le pasa lo mismo.** Con `RR.HH.` ya expandido, `scroll`
sobre el drawer no movió nada y `find --label "Nóminas"` seguía diciendo «sin
coincidencias»; `drag 174 700 174 380` lo movió a la primera. O sea no es una
rareza de un panel: **es el patrón**. Si `find` no encuentra algo que `read` sí
lista, el gesto es `drag`, no más `scroll`.

Y al revés, el `scroll` de la **página** de Configuración sí funciona — tan bien
que se pasa de largo. Si `find` falla después de desplazar, mira la captura
antes de insistir: el 02/08 «Apariencia» ya había quedado **arriba** de la vista,
no abajo, y dos scrolls más sólo alejaban el objetivo.

### `dart format` sobre un DIRECTORIO toca archivos de otros

```bash
.fvm/flutter_sdk/bin/dart format lib/shared/widgets/vb_short_select.dart   # sí
.fvm/flutter_sdk/bin/dart format test/                                     # NO
```

**2026-08-01, y costó una limpieza entera.** Un `dart format test/` reescribió
**32 archivos ajenos** —toda la familia de Website Builder y storefront— con
cambios de puro reformateo. En un checkout compartido eso aparece como
movimiento concurrente en la revisión de diff de otro agente, que es exactamente
lo que este repositorio prohíbe.

**Formatea por archivo, siempre los tuyos y sólo los tuyos.** Si ya pasó, la
reversión segura no es `git checkout --` a ciegas (además el guard lo deniega, y
con razón): por cada archivo, guarda una copia del árbol, escribe encima la
versión de `HEAD` con `git show HEAD:<ruta> > <ruta>`, formatéala y **compárala
con la copia**. Si son idénticas, el único cambio era tu formato y revertir es
correcto; si difieren, había trabajo ajeno y se restituye la copia intacta.

### En widget test, arrastrar desde el CENTRO de la lista lo come el TextField

`scrollUntilVisible` / `dragUntilVisible` arrastran desde el **centro** del
`Scrollable` que se les pasa. Si en ese centro hay un campo de texto —el de
«Razón de confirmación» de una fila desplegada, por ejemplo— el gesto lo consume
la selección de texto, la lista **no se mueve**, y al agotar las iteraciones el
error que sale es `Bad state: No element` **sobre el objetivo**, no sobre el
campo: parece que el widget buscado no existe cuando en realidad nunca se llegó
a él. Costó una ronda el 2026-08-10.

La forma que sí funciona es arrastrar desde un punto propio, pegado al borde:

```dart
final list = find.byType(ListView).first;
final origin = tester.getTopLeft(list) + const Offset(12, 40);
for (var i = 0; i < 20 && objetivo.evaluate().isEmpty; i++) {
  await tester.dragFrom(origin, const Offset(0, 400));  // + baja: sube la vista
  await tester.pump();
}
await tester.ensureVisible(objetivo);
```

Un `drag` sobre ese punto no dispara el `onTap` de la fila que haya debajo: son
gestos distintos.

### Un desborde en widget test: de dónde viene y cuánto creerle (2026-11-13)

`tester.takeException()` devuelve sólo «A RenderFlex overflowed by 3.0 pixels»:
el volcado con la fila culpable se pierde, y adivinarla costó cuatro corridas.
Se captura así, dentro de la prueba y devolviendo el manejador:

```dart
final previous = FlutterError.onError;
final seen = <String>[];
FlutterError.onError = (d) => seen.add(d.toDiagnosticsNode().toStringDeep());
await pumpTheWidget();
FlutterError.onError = previous;
print(seen.join('\n'));   // «The relevant error-causing widget was: Row …:728»
```

El manejador se devuelve antes del primer `expect`, o en un `finally`: un
`expect` que falla con `FlutterError.onError` cambiado no hace fallar la
prueba, la deja colgada hasta su tiempo límite y sin decir cuál fue
(2026-12-10).

Y el ancho que mide una prueba no es el de la app: sin cargar una fuente, el
texto se dibuja con Ahem, donde cada letra es un cuadrado del tamaño de la
fuente. «Atardece 20:22» medía 224 px en la prueba y unos 110 en la app. El
desborde igual era un defecto (un texto sin `Flexible` dentro de un `Row`),
pero una medida de ancho tomada en una prueba no se reporta como la real.

### `Semantics(header: true)` sin `container: true` se traga a sus vecinos (2026-11-13)

Marcar un título como encabezado con `Semantics(header: true, child: Text(…))`
no crea un nodo propio: la marca sube al contenedor y todos los textos sueltos
de la sección se funden con ella. `app_control.sh read` mostró la sección
entera («Clima en Viña del Mar / Puede lloviznar… / Fuentes:») como un solo
encabezado de 434×341. Con `container: true` el título queda como nodo aparte
y lo demás vuelve a su sitio. Se ve en `read`, no en la captura.

### Un singleton que gana un campo queda roto tras el hot reload (2026-11-13)

El hot reload no vuelve a correr constructores: una instancia viva (un
`static _instance`, un servicio en un `Provider`) conserva sus campos viejos y
el campo nuevo queda en `null` aunque sea `final` y no anulable. Al agregarle
`_invoke` a `WeatherForecastService`, la pestaña mostró «No se pudo cargar el
clima» y pareció que la función recién desplegada fallaba; el log decía
`type 'Null' is not a subtype of type '(Map<String, dynamic>) => Future<Object?>'`.
Después de cambiar los campos o el constructor de un objeto que vive toda la
sesión, `native_session.sh restart` (vuelve a Inicio: se avisa y se navega de
nuevo), y antes de culpar al servidor se lee `.tmp/native-session/run.log`.

Lo mismo le pasa al `State` de una página abierta (2026-12-11): un campo con
inicializador (el mapa de columnas de Facturas de compra) no gana la clave
nueva, y la columna agregada no aparece aunque el reload diga «Reloaded».
No hace falta `restart`: salir de la página y volver a entrar crea otro
`State`. Si además cambió lo que se lee (un campo nuevo en el modelo de
lista), la caché del servicio sigue con las filas viejas hasta que se fuerza
la lectura (el botón «Actualizar» de la página).

### `tap --label` no encuentra una opción de `VbSegmented` (2026-11-13)

`read` lista «Días · [botón]», pero `find --label "Días"` sólo devuelve el
grupo («Pronóstico por horas o por días») como coincidencia parcial y `tap` se
niega. La opción se toca con `click X Y` sobre el `shot` actual, y se confirma
con `read`. Vale también para «Sistema · Claro · Oscuro» de Apariencia.

### Generar las capturas de HARNESS de una etapa inalcanzable en vivo

Cuando una superficie sólo existe tras una precondición prohibida —subir un
archivo real, confirmar una semana— las seis celdas se generan desde el arnés,
con fixture sintético, y **se declaran como de harness**:

```bash
SHOTS=$(mktemp -d)                       # directorio nuevo; nada que borrar
PAYROLL_SHOT_DIR="$SHOTS" .fvm/flutter_sdk/bin/flutter test <suite> \
  --plain-name "<nombre exacto y único del generador>"
ls -l "$SHOTS"                           # exactamente seis PNG
```

**El comando tiene que terminar en `exit 0`.** Un generador que sale distinto de
cero es un generador roto: mientras lo esté, no se puede distinguir «falló la
descarga de una fuente» de «la captura salió en blanco» o «la pantalla
desbordó», que es justo lo que estas imágenes existen para delatar.

**El obstáculo real y cómo se resuelve** (2026-08-01). `GoogleFonts.textStyle`
lanza la carga de la fuente como un future *fire-and-forget* y le hace `.then`
**sin `onError`**; en `flutter_test` toda petición HTTP vuelve 400, así que ese
future **rechaza** y el error llega a la zona como asíncrono no capturado. Y no
ocurre una sola vez: el `catch` de `loadFontIfNecessary` hace
`_loadedFonts.remove(...)` antes del `rethrow` (`google_fonts 6.3.2`,
`google_fonts_base.dart`), o sea **borra la marca de carga y reintenta en la
siguiente resolución de estilo** — por eso no hay drenaje ni precalentamiento
que sirva.

Sólo estalla al capturar porque el rechazo se materializa cuando el future
completa, y eso exige el event loop real: fuera de `runAsync` la zona falsa de
`flutter_test` nunca lo deja completar. La captura es el único punto que necesita `runAsync`
—el encoder de `toImage`/`toByteData` corre ahí—, así que ahí aterrizaban todos
los rechazos.

La solución es **que el error no nazca**, no taparlo: se sustituye el cliente
HTTP del paquete por uno cuyo `send` devuelve un `Completer` que nunca completa,
de modo que las cargas quedan **pendientes** en vez de rechazar. Un `Completer`
pelado no tiene timer ni I/O, así que no deja temporizadores al cerrar. Se
restaura el cliente original y se limpia la caché en `addTearDown`.

Lo que **no** se hace, y por qué:

- **No se drena con `takeException`.** Silencia también los errores ajenos —un
  overflow, por ejemplo—, que son exactamente los que la captura debe delatar.
- **No se apaga `allowRuntimeFetching`.** Sin la fuente entre los assets lanza
  al resolver **cada** estilo, o sea en cada frame: es peor.
- **No se captura fuera de `runAsync`.** `toByteData` se queda esperando el
  event loop y el test se cuelga (medido: bloqueado en `S`, 0 % CPU).

Y lo que sí queda declarado como límite, dicho por lo que se ve y no por lo que
se supone: en estas capturas **el texto sale como bloques** —los glifos de la
tipografía de prueba del arnés—, así que **no se puede leer ni una palabra en
ellas**. Demuestran **composición**: qué hay, dónde, de qué tamaño y con qué
color. **No son evidencia de tipografía** —ni de familia, ni de peso, ni de
kerning— y no se debe afirmar cuál se dibujó: eso no se midió. El texto se cubre
con aserciones de copy, nunca con la imagen.

El generador va **`opt-in`** por variable de entorno y **fuera de la batería**:
es herramienta de evidencia, no regresión — pero verde, como cualquier otra.

### Ciclo tras editar código

```bash
scripts/dev/native_session.sh reload || scripts/dev/native_session.sh doctor
```

Si `doctor` dice compilador trabado: `stop && start`, y si `start` se niega por
un proceso huérfano, ciérralo por su ventana (§1). **Tras un reinicio la app
vuelve al Inicio: hay que volver a navegar antes de juzgar lo que se ve.**

---

## 4. Medir la app y no duplicar superficies

### Medir la app: pregúntale al árbol, no recortes la captura

`find` devuelve el rectángulo real (`centro x,y` + `ancho×alto`) del nodo vivo,
y eso es la medida buena. El 2026-08-02 se intentó recortar un PNG con `sips`
para mirar de cerca una banda del header y **`sips -c` recorta SIEMPRE desde el
centro; `--cropOffset` lo ignora en silencio** y devuelve un recorte de otra
parte de la pantalla, sin error y sin aviso. Dos intentos perdidos, y el riesgo
real no es perderlos: es **describir la zona equivocada creyendo que es el
header**. El cromo móvil se cerró midiendo con `find` —`nav 56 + borde 1 +
alcance 48`— en un solo comando.

### Antes de escribir una superficie, revisa si ya existe

Dos veces se escribió un widget con el diseño correcto que **nunca se
instanció**, mientras la pantalla renderizaba otra cosa:

```bash
grep -rn "NombreDelWidget" lib/ test/ | grep -v "<archivo donde se declara>"
```

Si sólo aparece su propia declaración, está muerto. Decide: instalarlo o
borrarlo. Dejarlo es lo que hace creer que una pantalla ya está implementada.

---

## 5. El ciclo de una pantalla, de principio a fin

1. Proponerla en un lienzo de Claude Design con datos reales, abierto por
   Claude sin que el dueño lo pida (`CLAUDE.md`). El código puede avanzar en
   paralelo, pero no va delante del lienzo.
2. Levantar o verificar la sesión (`status`, y `doctor` si no responde).
3. Navegar con `tap --label` / `tap --key`. Para un objetivo sin identidad,
   usar una coordenada del `shot` actual una sola vez; nunca reutilizarla.
4. `read` para el estado, `shot` para la apariencia.
5. **Evaluar la propuesta contra el negocio real** (§5.b): que lo que dibuja
   exista acá, que las palabras sean las de un taller chileno y que navegue
   como el resto del ERP.
6. Implementar. Analyzer + formato + la batería del módulo en verde.
7. Verificar en las **seis celdas**: claro y oscuro, en escritorio, tablet y
   teléfono. Una superficie sólo en claro-escritorio **no está entregada**.
8. Mostrarle al dueño las capturas reales, no una descripción.

---

## 5.b Seis preguntas antes de construir lo que dibuja un lienzo

Un lienzo, sea de Claude o de quien sea, es una propuesta sobre el aspecto y
una hipótesis sobre todo lo demás: el dominio, los servicios, cómo navega el
resto del ERP y cómo se habla en Chile. Implementar sin evaluar produce dos
daños que ya ocurrieron: una pantalla preciosa que afirma algo falso, y un ERP
donde cada módulo navega distinto.

### Las seis preguntas. Se responden por escrito, por pantalla

| # | Pregunta | Se resuelve mirando |
|---|---|---|
| 1 | **¿Existe en este negocio?** ¿El control, el estado o el dato que dibuja es real acá? | los datos de producción (`scripts/db/query.sh production --sql …`) |
| 2 | **¿La palabra es la correcta?** ¿Es la que usa el dueño, en chileno, y dice lo que la cosa hace? | el vocabulario ya fijado del módulo |
| 3 | **¿La funcionalidad es posible?** ¿El backend expone esto, o es capacidad nueva? | los servicios y RPC reales |
| 4 | **¿La navegación calza con el ERP?** ¿Rutas, retorno, superficies canónicas? | `canonical-ui-surfaces.md` y el contrato de retorno |
| 5 | **¿El layout aguanta las SEIS CELDAS?** Son **dos ejes**, no una lista: brillo (claro · oscuro) **×** host (escritorio · tablet · móvil/compacto). Se responden las seis, deliberadamente, con los recursos que este ERP ya usa | la app corriendo en cada celda |
| 6 | **¿Reinventa un control compartido?** Un control compartido se cambia en su dueño y lo hereda todo el ERP; no se copia suelto | `lib/shared/widgets/` y quién lo usa |

> **Precisión del dueño, 2026-08-01.** La dimensión 5 decía «las tres vistas»
> —claro, oscuro, compacto—, y una corrección intermedia las listó como «cinco
> vistas» en fila. **Las dos formulaciones estaban mal por la misma razón: no
> es una lista, son dos ejes que se multiplican.**
>
> | | escritorio | tablet | móvil/compacto |
> |---|---|---|---|
> | **claro** | ? | ? | ? |
> | **oscuro** | ? | ? | ? |
>
> **Seis celdas, y ninguna se deduce de otra.** Enumerarlas en fila deja creer
> que «claro» y «escritorio» son dos casillas que se tachan por separado,
> cuando lo que hay que demostrar es *claro en escritorio*, *claro en tablet*,
> *oscuro en móvil*… Escritorio y tablet se responden **deliberadamente**, no se
> dan por supuestos porque este ERP haya nacido en escritorio.
>
> La app, el repositorio y los datos reales son la fuente de funcionalidad,
> UX, lenguaje y reglas; una propuesta dibujada no lo es.

### Qué hacer con cada resultado

- **Calza** → se construye.
- **No aplica acá** → se descarta, y **se dice por qué**. Ejemplos ya
  resueltos: un rail vertical de iniciales cuando la app ya tiene su menú; un
  control de orden para cinco filas, que es adorno —ése debe ser el orden por
  defecto—; un `Ordenar: pendientes primero` que nadie va a tocar.
- **Falta algo que acá sí se usa** → se agrega, y se dice que se agregó.
  Design no distinguía entre el registro fuente de Asistencias y el snapshot
  editable de Nóminas. Se conservaron la salida a Asistencias para corregir el
  origen y los campos del editor canónico para ajustar horas/tarifa sólo en el
  preview o borrador, hasta confirmar.
- **Dice algo falso** → se corrige, siempre. Un `$0` que se muestra como
  «Pagado» es una pantalla mintiendo sobre dinero. Que el frame lo dibuje así
  no lo hace correcto.
- **Necesita capacidad nueva** → **no se inventa a medias**: se implementa lo
  que el backend sí permite, y lo que falta se declara como pendiente con su
  nombre.

### Cómo se registra

En el ledger del plan, al cerrar la pantalla, **separado explícitamente**:

```
De 5f se copia:  el desglose rotulado, la nota de que esta confirmación ES el
                 comprobante, «Entregado por» como única traza.
De 5f se descarta: nada.
Se agrega:       qué pasa al desmarcar el anticipo — aplicarlo es lo esperado
                 pero es una decisión, y el saldo no se pierde.
```

Sin esa separación, nadie puede distinguir después una decisión de un descuido.
Y una decisión ya tomada **no se deshace sin decirlo**: si un frame posterior
contradice una decisión vigente, gana la decisión, salvo que el frame resuelva
el mismo problema *mejor* — y entonces se dice que se cambió y por qué.

### El caso que justifica toda esta sección

5a dibuja `Quitar de la semana` para alguien sin horas cerradas. La ronda
anterior lo implementó tal cual. Evaluado contra el dominio: Asistencias es
dueña del registro fuente, mientras Nóminas sólo puede ajustar su snapshot
`draft` sin writeback. Ese botón mezclaba ambas autoridades y —en una app que
corre contra producción— es justo el que el 30/07 se disparó por accidente y
escribió de verdad. Se descartó: la fila sin horas queda explícita y fuera del
cálculo hasta que el operador ajuste el borrador o corrija el origen en
Asistencias. **Se conservó el hecho que el frame quería comunicar; se cambió el
mecanismo.** Eso es evaluar, no desobedecer.

---

## 5.c Los errores que ya se cometieron. No los repitas

Cada uno costó tiempo real. Están acá con su **causa**, no con la anécdota,
porque la causa es lo que se repite. Si cometes uno nuevo, agrégalo.

### Un aserto acotado por un solo lado deja pasar el defecto entero

**2026-08-01.** El popover de `S-05` se estiraba a **1.672 px colgando de un
campo de 206** —cada opción es un `Row` con `Expanded`, así que la columna
adoptaba el ancho máximo admitido—. La prueba de contrato existía, decía
`ancho >= ancho del campo`, y estaba **verde**: un menú del ancho de la pantalla
cumple esa condición de sobra. Lo encontró la app viva, no el harness.

La causa no es «faltaba una prueba»: es que **la prueba traducía a `>=` una
regla que en el archivo de Design dice «mismo ancho o más»**, donde ese «más» es
el de la opción más larga. Una restricción con un solo extremo no es la regla.

Al escribir un aserto sobre una medida, pregúntate qué valor absurdo lo pasaría.
Si existe uno, acota por los dos lados. Y compruébalo con una mutación: si el
aserto no se pone rojo al romper el código, no está midiendo nada.

### Medir un ancho en la captura y denunciarlo como defecto

**2026-08-02, falso positivo mío.** El panel de respaldo de pago declara
`desktopWidth: 520` y en la captura medía ~416. Lo reporté como divergencia y me
puse a buscar la causa en el código del panel. **No había defecto:** la sesión
corre bajo `WindowZoomScope` con `appliedScale 0.8`, así que **520 lógicos son
416 físicos** — el valor observado era el correcto.

Dos causas, y las dos se repiten sin querer:

1. **Un píxel de la captura no es un píxel lógico.** Antes de restar anchos,
   averigua a qué escala corre la sesión; con zoom aplicado, toda medida de una
   PNG está multiplicada por ese factor.
2. **El ancho semántico de un `Text` no mide su contenedor.** `find` devuelve el
   tamaño del `RenderParagraph` —el texto pintado—, no el ancho disponible.
   Deducir el ancho del panel sumando padding a un rótulo da un número que
   parece riguroso y no lo es.

Si de verdad quieres el ancho de un contenedor, mídelo por su propio nodo o
compruébalo en el código del owner; y **antes de abrir un defecto de layout,
descarta la escala**.

### Auditar evidencia en la carpeta equivocada, y declararla falsa

**2026-08-02, y el error fue mío.** Declaré en el handoff que tres capturas de
`5n` «no existían en el disco» y que otras dos eran duplicados: **falso**.
Existen, con los hashes que el otro agente citaba, y sin un solo duplicado. Lo
que pasó es que hay **dos carpetas con el mismo nombre**:

```
/Users/Claudio/Dev/bikeshop-erp/Screenshots vinabikeProject/…   ← la real, y está en .gitignore
/Users/Claudio/Screenshots vinabikeProject/…                    ← otra, vieja, que no cita nadie
```

Audité la de `$HOME`, encontré duplicados **reales pero de una carpeta muerta**,
y los reporté como si fueran de la que el handoff cita. Acusar de falsa una
evidencia que sí existe cuesta más caro que no haberla mirado: manda a rehacer
trabajo hecho y quema la confianza en el resto del reporte.

**La regla, en dos partes.** Primero, **una carpeta de evidencia se cita con su
ruta absoluta**, nunca con `~` ni con el nombre suelto: el `~` es justo lo que
hizo que dos carpetas distintas se leyeran igual. Segundo, **antes de declarar
que algo falta, comprueba que estás mirando donde el documento apunta** —
`git check-ignore -v <ruta>` confirma de paso que es la carpeta versionada como
evidencia.

Con la ruta correcta, el chequeo que sí vale la pena:

```bash
cd "/Users/Claudio/Dev/bikeshop-erp/Screenshots vinabikeProject/<carpeta>"
shasum -a 256 *.png | awk '{print $1}' | sort | uniq -d
```

Y ojo con el falso positivo simétrico: **dos capturas del mismo estado canónico
salen byte a byte idénticas** —`07` y `14` de esa carpeta, tomadas con dos horas
de diferencia en sesiones distintas—. Ahí el hash repetido **prueba** que la
restauración fue exacta; no es un `cp` mal puesto. El hash dice «mismo píxel»,
no dice «mismo error»: la conclusión la pone el contexto, no el hash.

### Una batería recortada no dice que el módulo esté verde

**2026-08-02.** Las últimas rondas corrían **tres** suites y anotaban
`163 pasadas · 0 fallidas`. Cierto de esas tres. La batería completa que este
mismo repositorio manda correr tenía **tres pruebas rojas**, dos de ellas por un
`static` nuevo que rompe el candado de arquitectura de tema y una por un salto
de 1 px entre la silueta de carga y los datos. Llevaban ahí desde el cierre
anterior, declarado «CERRADO».

La causa es de encuadre: se recorta el alcance para que la corrida sea rápida
—razonable— y después **se cita el resultado como si el alcance fuera el
módulo**. Un conteo se dice con **su fecha, su árbol y su alcance**, y el
alcance es la parte que se olvida.

### «Ya sé por qué falla» — y no lo comprobé

- **La sesión no recargaba.** Vi `screen -ls` diciendo `(Attached)` y concluí
  que el dueño la tenía tomada. **Falso**: un attach no bloquea nada. Era el
  compilador incremental trabado, y la app seguía viva respondiendo capturas,
  así que cada captura mostraba código viejo. **Costó una ronda entera.**
- **22 tests rojos «por cambios de texto».** Eran 31, y la mayoría no era
  texto: 7 suites no compilaban por un parámetro nuevo en un servicio
  compartido, y **tres eran defectos reales** que llevaban días escondidos.

> **La regla:** antes de actuar sobre una causa, compruébala. Lo primero que
> parece explicarlo casi nunca es lo que pasa, y "arreglar" el síntoma
> equivocado cuesta más que investigar.

### El log compacto de `flutter test` no prueba qué corrió

El reporter por defecto reescribe **la misma línea** con `\r`. Grepear ese log
por rutas de archivo para saber si una suite corrió da un resultado que cambia
entre corridas idénticas: en dos ejecuciones con el mismo conteo `+330`,
faltaban tres archivos en una y **otros cuatro** en la otra. Ninguno faltaba —
lo que faltaba era su línea, pisada por la siguiente.

Lo que sí demuestra cobertura:

```bash
flutter test --reporter json <archivos> > out.json
# eventos {"type":"suite"} → una entrada por archivo, sin sobrescribir
# evento  {"type":"done","success":true}
```

> **La regla:** para afirmar «corrieron los N archivos», cuenta **eventos de
> suite**, no líneas de un log que se pisa a sí mismo. Y si dos corridas dan el
> mismo total pero distinta lista de «ausentes», el que está mal es tu método
> de medición, no la corrida.

### Concluir por ausencia en una lista truncada

Quise comprobar si un `reload` había entrado y busqué la fila que el código
nuevo elimina:

```bash
scripts/dev/app_control.sh read --filter "sueldos por pagar" | head -4   # ← la trampa
```

No apareció, y di el reload por bueno. **Estaba en la línea 5.** El `shot`
posterior mostró la fila intacta: el reload nunca había entrado y yo ya había
escrito que sí.

> **La regla:** `read` es una lista, y `head` la corta. **Una ausencia sólo
> prueba algo si miraste la lista entera** — filtra con `grep -n` sobre la
> salida completa, o mira el `shot`. Y para decidir si un cambio entró,
> pregúntale a lo que el código nuevo **agrega**, no a lo que quita: una
> presencia se ve en cualquier posición, una ausencia hay que demostrarla.

### Un arnés de prueba sin tema no prueba la app

`payroll_redesign_surface_test.dart` montaba `MaterialApp(home: …)` **sin
`theme:`**, así que sus 40+ pruebas ejercitaban Nóminas contra el default de
Flutter. Pasaban todas, y aun así no estaban mirando la aplicación: sin el tema
del resolver no existe `VinabikeThemeRoles`, y por lo tanto **ningún componente
compartido puede montarse ahí**. Se descubrió al intentar usar el primero: el
widget se negó a pintar con `VinabikeThemeRoles is missing`.

```dart
MaterialApp(
  theme: AppTheme.resolve(preset: AppearancePresets.all.first,
                          brightness: Brightness.light),
  home: …,
)
```

Montarlo no rompió una sola prueba, que es la parte incómoda: el hueco llevaba
tiempo abierto y era gratis de cerrar.

> **La regla:** un guard que se niega a funcionar en el arnés casi nunca está
> mal configurado — está diciendo que el arnés no representa a la app. Antes de
> degradar el componente para que quepa en la prueba, comprueba si la prueba es
> la que está mintiendo. Degradarlo habría dejado un widget pintando colores
> sin procedencia, que es justo lo que el contrato prohíbe.

**Ampliación del 2026-08-01, y es la parte incómoda:** ese hueco no se cerró
con el arreglo anterior, sólo dejó de verse. `VbNotice` y `VbMoneyText` vivían
dentro de un diálogo que casi ningún arnés abre, así que **tres arneses más
seguían sin tema y nadie se enteró**. Bastó montar el esqueleto `X-01` en el
gate de carga —el primer frame de **todo** montaje de la página— para que 22
pruebas se pusieran rojas de golpe con el mismo `VinabikeThemeRoles is missing`.
Los tres mentían distinto: uno sin `theme:`, otro con el `pump` bueno pero
cuatro `MaterialApp.router` sueltos sin tema, y el tercero con
`ThemeData.light()/dark()` mientras decía cruzar «todas las paletas» —lo que
cruzaba era el tema **anidado** del chrome, no el del resolver—. Se arreglaron
los tres montando lo que monta `lib/main.dart`
(`AppTheme.resolve(preset: appearance.appearancePreset, …)`) y **no cambió una
sola aserción**.

> **La regla que faltaba:** un arnés sin tema no se detecta arreglando el que
> falló, sino **metiendo el componente compartido en el camino que toda prueba
> recorre**. Mientras el componente viva en una rama que casi nadie visita, el
> resto de los arneses siguen mintiendo en silencio.

### Sobrescribir `MediaQuery` con una `MediaQueryData` nueva borra el tamaño

Para que `pumpAndSettle` no se quedara colgado contra el barrido infinito del
esqueleto, envolví la página en `MediaQuery(data: MediaQueryData(disableAnimations: true))`.
Eso **reemplaza la data entera**: el tamaño se fue a `Size.zero`, la página se
creyó compacta a 1440 y la prueba estuvo midiendo la composición móvil mientras
afirmaba medir la de escritorio. No falló por eso —falló tres aserciones más
abajo, con números que no cuadraban.

```dart
Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: …,
  ),
)
```

> **La regla:** a `MediaQuery` se le **copia** la data ambiente y se le cambia
> el campo; construir una `MediaQueryData` desde cero apaga todo lo demás. Y si
> una prueba responsiva empieza a dar números de otro breakpoint, sospecha del
> `MediaQuery` del arnés antes que del widget.

### Un pipe se come el código de salida de la batería

Corrí `flutter test … | tail -25` en segundo plano. El runner reportó **«exit
code 0»** y di la batería por verde. **No lo estaba**: `306 +1 fallo`. El código
de salida que se propaga es el del **último** comando de la tubería —`tail`—,
que siempre sale 0.

```bash
flutter test <archivos> > bat.log 2>&1; echo "EXIT=$?"   # así no miente
set -o pipefail                                          # o así, si hay pipe
```

> **La regla:** un resultado de pruebas se lee del **texto** (`All tests
> passed!` / `Some tests failed`), no del código de salida de una tubería. Y si
> lo que informa el verde es un runner en segundo plano, comprueba qué comando
> le dio ese código.

### Diagnosticar con algo que muta

Escribí un `doctor` que, para "comprobar" si el compilador respondía, **pedía un
reload**. Eso disparaba un segundo reload encima del que ya corría, los dos
morían, y el doctor reportaba trabado un compilador que él mismo acababa de
trabar.

> **La regla:** un diagnóstico es de **sólo lectura**. Si para medir algo tienes
> que moverlo, no estás midiendo.

### Afirmar que un dato falta sin comprobar la fuente

La app decía «el asiento contable no quedó registrada». Se leía
`expense_payments.payment_account_id`, nulo en los 78 pagos. **El asiento estaba
completo y cuadrado** en `journal_entries`/`journal_lines`. Esa frase habría
hecho al dueño desconfiar de una contabilidad sana.

> **La regla:** antes de decir que un dato falta, comprueba que no sea tu
> lectura la que falla. Las lecturas de producción son autónomas:
> `scripts/db/query.sh production --sql "…"`.

### Parchar un defecto compartido dentro del módulo

Los avatares en oscuro chocan con el acento de Pacific. Lo arreglé dentro de
Payroll y el guard de inventario congelado lo rechazó — **con razón**: el choque
lo tiene cualquier módulo con avatares en ese preset. Parcharlo acá era esconder
un defecto compartido.

> **La regla:** arregla donde **nace**, no donde duele. Si un guard te frena,
> probablemente está diciendo algo cierto: piénsalo antes de rodearlo.

### Escribir mientras otro publica

Escribí un `.md` mientras Codex corría su gate local, y apareció como movimiento
concurrente en su revisión del diff. No costó la publicación, pero pudo.

> **La regla:** comprueba el estado de publicación **antes** de la primera
> escritura (§ el bloque del handoff). Y la advertencia sin matiz es igual de
> mala: dejó a otro agente esperando algo que ya no lo afectaba.

### Hacer algo a mano y no escribirlo

Puse la app en oscuro con clics por coordenada, me falló, insistí, y **nunca lo
documenté**. El agente siguiente perdió media hora exactamente ahí, con los
frames ya bajados.

> **La regla:** si tuviste que tantear una operación, es candidata a receta
> (§3.b). Lo que a ti te costó diez minutos, al siguiente le cuesta treinta.

### Dar por implementado lo que sólo está escrito

Tres veces apareció un widget con el diseño correcto de Design que **nadie
monta**, mientras la pantalla renderiza otra cosa. Verlo en el archivo hace
creer que el frame está hecho.

> **La regla:** grepea antes (§4). Si sólo aparece su declaración, está muerto:
> instálalo o bórralo, pero no lo dejes.

### Entregar un comando antes de comprobar si ya estaba corriendo

Vi un run de publicación en curso, no comprobé quién lo había disparado, y le
pasé al dueño el comando para lanzarlo «por si acaso». Resultó que el que veía
era el de **Android** —los dos targets comparten workflow y `gh run list` los
muestra igual— así que el comando lanzó un macOS que faltaba, no un duplicado.
Peor: al «arreglar el duplicado» cancelé la publicación de macOS de verdad.

> **La regla:** un comando que dispara algo externo se entrega **después** de
> mirar qué hay corriendo, no antes con un «si ya lo hiciste, ignórame». Y el
> estado se lee por el campo que identifica la cosa (`displayTitle`), no por el
> que se parece (`workflowName`).

### Una prueba nueva que pasa a la primera es sospechosa: múta el código

El 2026-08-01, en el paso 4, escribí cuatro regresiones y **las cuatro pasaron
en la primera corrida**. Dos no probaban nada:

- «un descarte automático no se cuenta como *Excluidos por ti*» seguía verde con
  el contador **roto a propósito**: su fixture usaba un abono entrante, que ni
  siquiera entra en la lista sobre la que el contador itera.
- «el total es lo que las semanas dejan de deber» seguía verde **quitando los
  anticipos del total**: el fixture no creaba ninguno.

Las dos veces **el fixture estaba mal, no la aserción** — la misma causa que ya
había costado tres pruebas decorativas en el paso 2, sólo que ahí el síntoma era
un `if` y acá era un escenario que no se construía.

```bash
# el único chequeo que no se puede engañar a sí mismo
<rompe la línea que la prueba dice vigilar>
flutter test <suite> --plain-name "<la prueba>"   # tiene que salir ROJO
<restaura desde la copia>
```

> **La regla:** una regresión no vale por estar verde, vale por **ponerse roja
> cuando corresponde**. Mutar la línea que dice vigilar cuesta un minuto y es lo
> único que distingue una prueba de un adorno. Y si la mutación no la enrojece,
> arregla el **fixture** —que el escenario ocurra— antes de tocar la aserción.

### Prometer y detenerse

Cerré un turno diciendo «sigo ahora mismo, no me detengo» y terminé el turno.

> **La regla:** si dices que sigues, sigue. Y si el trabajo es largo, el ledger
> se escribe **al cerrar cada pantalla**, no al final: es lo único que sobrevive
> si el chat se acaba.

### Un control declarado y nunca pasado no aparece en ninguna captura

**2026-08-19.** El módulo de compras declaraba `onOpenCriteria` en la barra de
necesidad y **nadie se lo pasaba**: la CTA «Criterios» que el contrato nombra
era código muerto, y la ranura del resumen recibía el origen de la necesidad en
vez de sus criterios. Miradas al lado del frame, esas pantallas se veían
completas: lo que faltaba no dejaba hueco.

Lo mismo con el `»` de colapsar del inspector, y con el título del plan vacío.
Los tres son ausencias, y una ausencia no se ve.

> **La regla:** una superficie no se audita sólo comparando lo que hay. Se
> recorren `blocks` y `acciones` del contrato **entrada por entrada**, y de cada
> control declarado se comprueba que exista **y que alguien lo pase**. Un
> parámetro opcional que nadie provee es exactamente igual a no tenerlo.
>
> **El corolario para las pruebas:** una prueba sobre el widget suelto no ve
> nada de esto, porque el widget siempre estuvo bien. La que muerde es la que
> monta la pantalla real y afirma que el control llegó.

### Dos agentes no caben en una sesión de debug

**2026-08-19.** Con otro agente trabajando en el mismo checkout, la app se fue
sola a Correo, a Taller y a un borrador de factura en mitad de tres
verificaciones. No es un fallo de la herramienta: es que la sesión nativa es
**una** y el runbook prohíbe abrir una segunda.

La vista web **no** es la salida: pide credenciales, y un agente no las teclea.

> **La regla:** cuando la sesión está ocupada por otro agente, se le **pide**
> —`list_sessions` da quién está activo— y mientras tanto se cierra todo lo que
> no depende de la pantalla. Disputarle la ventana pierde el turno de los dos.

### Un grep de una línea no verifica una migración tipográfica

**2026-08-19.** El módulo se declaró con `textTheme.` en cero contándolo con
`grep -c 'textTheme\.'`. Ese patrón **no** encuentra la forma partida:

```dart
style: Theme.of(context)
    .textTheme
    .labelSmall
    ?.copyWith(color: tone.onContainer),
```

Quedaba una conversión viva en un módulo declarado al 100 %.

> **La regla:** para contar usos de un miembro encadenado, el patrón cruza
> saltos de línea — `textTheme\s*\.\s*\n?\s*[a-zA-Z]` — o se cuenta con el
> analizador, no con `grep -c`.

### La celda que ninguna prueba montó es la que explota en la app

**2026-09-03, rediseño de la ficha del proveedor.** La batería de la ficha
estaba verde —once pruebas, claves auditadas, retorno— y la app real abría la
ficha en blanco: `BoxConstraints forces an infinite height` en la fila de
bloques de cifra. Las pruebas montaban la ficha a 390 (donde esa fila envuelve
y nunca es una `Row`) y a 1100 sólo con fixtures **sin actividad económica**
(donde la fila no existe). La combinación escritorio × datos reales no tenía
prueba, y era la única que el dueño iba a mirar.

> **La regla:** antes de dar por verde una superficie, cruza el fixture con
> el host. Cada rama de `LayoutBuilder` necesita al menos una prueba con los
> datos que la hacen aparecer, en el ancho que la elige. Y una `Row` con
> `CrossAxisAlignment.stretch` dentro de una `Column` sin alto acotado pide
> alto infinito: va dentro de `IntrinsicHeight` o no lleva `stretch`.

### El segmento del popover se toca por su botón, no por su texto

**2026-09-03.** `tap --key theme-mode-dark` resolvía el `Text` del segmento
(39×16), imprimía la fila como si hubiera tocado, y el tema no cambiaba; el
`click` de cierre sobre el velo tampoco cerraba, y cuatro capturas «oscuras»
salieron en claro con el popover encima. Lo que sí cambia el tema es tocar el
**botón** (`tap --label "Oscuro"`, que `read` lista como `[botón] · 106x32`),
y el popover se cierra volviendo a tocar `Apariencia`. Comprueba con
`find --label "Oscuro"`: si sigue encontrándolo, el popover sigue abierto y
todo `tap` sobre el resto de la app se pierde.

### Un `--index` después de un diálogo que no abrió cae en la lista de atrás

**2026-09-05, revisión OCR, y el error fue mío.** `tap --label "Buscar en
inventario" --index 5` falló con «índice fuera de rango» porque sólo cinco
filas eran tocables en el viewport; el `enter-text` siguiente falló por no
haber diálogo; y el `tap --label "Seleccionar producto" --index 0` que iba
dirigido al picker **tocó la fila 5 de la lista de fondo** y vinculó un
portabotellas a unas pegatinas. Fue una decisión local y se deshizo con
«Cambiar selección», pero en otra pantalla habría escrito.

> **La regla:** en una cadena, cada `tap` que depende de un diálogo abierto
> se condiciona a que el diálogo esté (`find` de un control que sólo exista
> dentro), y un `--index` se elige leyendo la lista **en ese momento**, no
> contando filas de una lectura anterior. `find` sólo devuelve lo tocable en
> el viewport: al desplazar, los índices cambian.

---

## 5.d Lo que sólo se ve en el teléfono

Hay defectos que **no existen** en macOS ni en el navegador y que la batería no
puede ver. Se descubren mirando la pantalla del dueño, y su causa suele estar
en la plataforma, no en el widget.

### La barra de estado en Android 15+

`targetSdk` es **36**. Desde **Android 15 (API 35) `Window.setStatusBarColor`
está ignorado** —el modo edge-to-edge es obligatorio— y eso es exactamente lo
que hay debajo de `SystemUiOverlayStyle.statusBarColor`. Pedirle un color al
sistema no hace nada; sobre la franja transparente se ve el `windowBackground`
del tema Android, que en claro es **blanco**.

**La franja la pinta la app.** Se pide `SystemUiMode.edgeToEdge` al arrancar
(`lib/main.dart`) y el `AppBar` del shell extiende su fondo hasta arriba. El
color sigue viajando en el overlay style para versiones donde aún se respeta;
el brillo de los iconos nunca dejó de funcionar en ninguna.

El 31/07 se «arregló» sólo con el color y **la actualización salió sin cambio
alguno**. Un contrato lo fija ahora: `system_status_bar_contract_test.dart`
exige la llamada de edge-to-edge, con la causa escrita al lado.

> **La regla:** cuando algo de chrome del sistema no cambia pese a que el
> código lo declara, **comprueba primero si la API sigue vigente en el
> `targetSdk` real**, antes de tocar el widget. `flutter.targetSdkVersion`
> avanza solo con cada actualización del SDK, así que una API que funcionaba
> puede quedar ignorada sin que nadie cambie una línea.

### Publicar: dos plataformas, dos anclas distintas

Las novedades se atan a un rango, y **cada plataforma tiene su propio ancla**:
la última release de macOS y la última de Android no son el mismo commit. Un
candidato atado a la de Android hace fallar a macOS con
`The shared release-note base does not match the authoritative macOS range` —
y no falla el build, falla el paso de novedades, así que se lee como otra cosa.

El ancla real la resuelve el propio `prepare_erp_update.sh` y **la imprime**:

```
Notes base: fa698597cc50aac657f7eae5eb1387906a70413b
```

Se construye el candidato contra **esa** base, no contra la que uno supone.

---

## 6. Qué ejecuta el agente y qué sí necesita al dueño

**Corrección del dueño, 2026-08-09:** implementar, arreglar, terminar, ship o
deploy incluye los efectos normales, no destructivos y revisados necesarios
para que el resultado quede activo: migraciones, funciones, despliegue,
read-back y smoke. Claude los corre por su camino canónico y no vuelve al
dueño por una confirmación rutinaria.
Un `local-only`, `draft` o `no production writes` limita sólo el subtask mientras
sea la instrucción vigente y no sobrevive a una orden posterior de terminar.

Sí vuelven al dueño mover plata de verdad, un mensaje enviado en su nombre y
borrar algo sin vuelta atrás (`CLAUDE.md`, «Claude es el único agente»,
2026-12-06). Publicar la app o la tienda dejó de ser suyo el 2026-12-12. Antes de esa fecha también volvían
la reparación destructiva, la rotación de credenciales, un target ambiguo y la
expansión ajena al resultado pedido; hoy Claude los resuelve con evidencia.

### El guard mecánico mide capacidad, no permiso

Son dos cosas distintas: el hook decide qué proceso puede ejecutar una acción;
el alcance vigente decide si el resultado incluye esa acción. Un deploy
in-scope que el hook le niega a Claude va por su camino canónico
(`scripts/db/deploy_migration.sh`, `scripts/supabase_cli.sh functions deploy`,
los publicadores de `scripts/`); no se transforma en trabajo del dueño ni en un
módulo local incompleto. Si no hay camino canónico, se construye o se reporta
con la evidencia; el guard no se rodea.

| | Hoy el hook `.claude/hooks/guard-dangerous-bash.sh` |
|---|---|
| **Deja pasar** | `git add` · `commit` · `push` · `restore -- <rutas nombradas>` · `scripts/publish_*` · `scripts/releases/*` |
| **Sigue denegando** | `git rebase` · `restore` de alcance abierto · `supabase db\|migration` · `firebase deploy` · `supabase functions deploy` · `scripts/deploy.sh` · `production_validation.sh refresh` |

La tabla describe capacidad de Claude, no una exigencia de segunda
confirmación. Antes de mover `origin` se comprueba que otra sesión no esté
publicando desde este checkout ni haya dejado un commit esperando su propio
despliegue (`docs/development/AGENT_SESSIONS.md`). El guard no se rodea: un
efecto normal in-scope va por su camino canónico; sólo los casos de arriba
vuelven al dueño.

### Publicar: dos targets, un solo workflow

`gh run list` **no distingue la plataforma**. macOS y Android comparten
`macos-release.yml`, así que los dos aparecen con el mismo `workflowName`
(«Build macOS Desktop Release») y una lista de runs se lee como si hubiera
duplicados donde hay uno de cada. Lo que distingue es el **`displayTitle`**:

```bash
gh run list --limit 8 --json displayTitle,status,conclusion,databaseId,headSha \
  --jq '.[] | select(.headSha | startswith("<sha>")) |
        "\(.status)/\(if .conclusion == "" then "pendiente" else .conclusion end)  \(.databaseId)  \(.displayTitle)"'
```

`Android publish · <sha> · notes <hash> · from <base>` vs `macOS publish · …`.
El 01/08 confundir uno con otro costó cancelar la publicación de macOS a mitad
de camino. **Antes de cancelar o relanzar un run, léele el título.**

Dos detalles de `gh` que muerden en el mismo comando: `conclusion` viene como
cadena **vacía** mientras el run corre, no `null`, así que `// "corriendo"` de
`jq` no sustituye y un bucle de espera cree que ya terminó; y el workflow tiene
`cancel-in-progress` para macOS, así que **relanzarlo cancela el anterior** —
eso es lo correcto, no un fallo.

Enviarle un prompt a Design es actuar en nombre del dueño: **requiere permiso
por mensaje**. Al pegarlo, la codificación va en la llamada a `pbcopy`, si no
los acentos salen rotos:

```bash
printf '%s' "$(cat prompt.txt)" | \
  __CF_USER_TEXT_ENCODING=0x1F6:0x8000100:0x8000100 pbcopy
```

## Lo que está apagado se prueba igual (2026-12-29)

- **Interruptor de la app** (`NewScreens`): la de prueba lo ve prendido siempre.
- **Interruptor de la base** (`today_handoff_mode` y los que se sumen): la app de prueba manda `x-vinabike-trying: on` y la base se lo
  muestra sólo a ella, si la cuenta administra el taller (`trying_new_things_internal`, `20261231209000`). Para sumar otro, su función de
  interruptor pregunta también por ésa.
- **Lo que se hace ahí queda en producción.** Pasarle una cosa a alguien desde la app de prueba la anota de verdad, pero no suena ni la ve
  nadie más mientras siga apagado. Se deshace antes de cerrar la ronda.

