#!/bin/bash
# Eyes and hands on the running macOS debug app, for agent verification.
#
#   app_control.sh shot [out.png]        # exact rendered frame (VM service)
#   app_control.sh shot out.png --scale 2 # the same frame at 2 px per point, sharp on a phone
#   app_control.sh window [out.png]      # OS screenshot of the app window
#   app_control.sh web-eval 'js'|--file F # ask the page of a native web view (the site editor's HTML view)
#   app_control.sh web-shot [out.png]    # that page as it is drawn, even with the window covered
#   app_control.sh click X Y [wait]      # tap in FRAME coordinates
#                                        # (APP_CONTROL_MOUSE=1 APP_CONTROL_PRESS_MS=200:
#                                        #  a mouse, held as long as a person does)
#   app_control.sh scroll X Y [lines]    # scroll wheel at that point
#   app_control.sh hscroll X Y [px]      # horizontal scroll (+ reveals what is right)
#   app_control.sh drag X Y X2 Y2        # press, move, release
#                                        # (APP_CONTROL_DRAG_STEPS=120: as slow as a hand)
#   app_control.sh hover X Y [X2 Y2]     # synthetic mouse passes over, no press
#                                        # (APP_CONTROL_HOVER_LEAVE=1 removes it after)
#   app_control.sh read [--filter text]   # semantics tree, optionally filtered
#   app_control.sh find --key|--label X  # live, hittable targets
#   app_control.sh tap  --key|--label X  # resolve and tap one live target
#   app_control.sh enter-text --key X --text "texto"
#   app_control.sh enter-text --focused --text "texto"   # the field that has the focus
#   app_control.sh type "texto"
#   app_control.sh key <keycode>         # 36=return 53=esc 48=tab 51=delete
#   app_control.sh choose-file /abs/path # file (or every file of a folder) in the Open panel
#   app_control.sh view 412x915 [dark]   # the app at another size or theme, without
#   app_control.sh view dark             # touching its window or the saved theme
#   app_control.sh view off              # (works with the screen locked)
#   app_control.sh resize W H            # largest window of the exact debug PID
#   app_control.sh geometry              # pid + window frame + frame size
#   app_control.sh offline on|off        # simulated network outage (debug only):
#                                        # nothing leaves the device while on
#   app_control.sh push key=value ...    # simulated push with the app open
#                                        # (debug only, the Mac gets no FCM)
#
# Read docs/development/AGENT_MACOS_APP_CONTROL.md first.
#
# Why it is built this way:
#   - `shot` uses the Dart VM service `_flutter.screenshot`, so it returns the
#     app's own rendered frame — no Screen Recording permission needed and no
#     other window can occlude it.
#   - Coordinates are the physical pixels read from `shot`. The app backend
#     divides them by the live device-pixel ratio before creating logical
#     PointerEvents; the OS backend maps them into screen coordinates.
#   - Input is posted as CGEvents. AppleScript `click at` does not reach a
#     Flutter window.
#   - Everything targets the DEBUG app by executable path. Debug and Release
#     have separate bundle IDs/containers, but their executable name remains
#     identical; name-based targeting can still drive the installed copy.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOLS="$REPO_ROOT/.tmp/dev-tools"
MOUSE="$TOOLS/mouse"
LOG="${NATIVE_SESSION_LOG:-$REPO_ROOT/.tmp/native-session/run.log}"
DEBUG_APP_GLOB="build/macos/Build/Products/Debug/vinabike_erp.app/Contents/MacOS/vinabike_erp"

pid="$(pgrep -f "$DEBUG_APP_GLOB" | head -1)"
if [ -z "$pid" ]; then
  echo "la app debug no está corriendo. Usa scripts/dev/native_session.sh start" >&2
  exit 1
fi

ensure_mouse() {
  [ -x "$MOUSE" ] && return 0
  mkdir -p "$TOOLS"
  xcrun -sdk macosx swiftc -O "$REPO_ROOT/scripts/dev/mouse_events.swift" -o "$MOUSE" >/dev/null || {
    echo "no pude compilar el driver de mouse (¿faltan las Command Line Tools?)" >&2
    exit 1
  }
}

window_frame() { # -> "X Y W H" (screen points), largest window of exact PID
  osascript <<EOF 2>/dev/null
tell application "System Events" to tell (first process whose unix id is $pid)
  set bestIndex to 0
  set bestArea to -1
  repeat with candidateIndex from 1 to count of windows
    try
      set candidateSize to size of window candidateIndex
      set candidateArea to (item 1 of candidateSize) * (item 2 of candidateSize)
      if candidateArea > bestArea then
        set bestArea to candidateArea
        set bestIndex to candidateIndex
      end if
    end try
  end repeat
  if bestIndex is 0 then error "the debug process has no accessible window"
  set p to position of window bestIndex
  set s to size of window bestIndex
  return ((item 1 of p) as text) & " " & ((item 2 of p) as text) & " " & ((item 1 of s) as text) & " " & ((item 2 of s) as text)
end tell
EOF
}

# The address may come on the line after: past 80 columns the terminal wraps
# it, and the sentence itself was read as the address (2026-12-10).
vm_uri() {
  grep -a -A1 "Dart VM Service on macOS is available at:" "$LOG" 2>/dev/null |
    tr -d '\r' | grep -ao 'http://[^ ]*' | grep -v devtools | tail -1 |
    tr -d ' \n'
}

# Send a gesture through the app's own debug input extensions.
# Returns non-zero when they are unavailable (release build, older build, no VM
# service) so the caller can fall back to the CGEvent driver.
vm_input() { # vm_input <verb> <x> <y> [a] [b]
  local uri
  uri="$(vm_uri)"
  [ -z "$uri" ] && return 1
  python3 - "$uri" "$@" <<'PY'
import json, sys, urllib.parse, urllib.request
uri = sys.argv[1].strip().rstrip('/')
verb, x, y = sys.argv[2], sys.argv[3], sys.argv[4]
a = sys.argv[5] if len(sys.argv) > 5 else None
b = sys.argv[6] if len(sys.argv) > 6 else None

def call(method, **params):
    url = f"{uri}/{method}?{urllib.parse.urlencode(params)}" if params else f"{uri}/{method}"
    with urllib.request.urlopen(url, timeout=25) as response:
        return json.load(response)

try:
    isolate = call('getVM')['result']['isolates'][0]['id']
    available = call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', [])
    required = {'ext.vinabike.input.info', 'ext.vinabike.input.tap'}
    if not required.issubset(available):
        sys.exit(1)                      # build predates the channel
    info = call('ext.vinabike.input.info', isolateId=isolate).get('result', {})
    dpr = float(info.get('devicePixelRatio') or 0)
    if not (dpr > 0):
        sys.exit(1)
    logical_x, logical_y = float(x) / dpr, float(y) / dpr
    # Coordinates from an older, larger frame point outside the current one:
    # the synthetic pointer then hits nothing and the round is lost guessing
    # why (2026-10-13: the window had been resized to a phone between two
    # shots). Refuse with exit 3 so the shell does not fall back to OS events.
    width = float(info.get('logicalWidth') or 0)
    height = float(info.get('logicalHeight') or 0)
    if width > 0 and height > 0 and not (
        0 <= logical_x < width and 0 <= logical_y < height
    ):
        print(f"({x}, {y}) cae fuera del frame actual "
              f"({int(width * dpr)}x{int(height * dpr)}): toma un shot nuevo",
              file=sys.stderr)
        sys.exit(3)
    # The synthetic pointer is a finger that lifts after 40 ms unless asked
    # for a mouse, or for a press as long as a person's (over 100 ms).
    env = __import__('os').environ
    press = {}
    if env.get('APP_CONTROL_MOUSE') == '1':
        press['mouse'] = 1
    if verb == 'click':
        if env.get('APP_CONTROL_PRESS_MS'):
            press['ms'] = int(env['APP_CONTROL_PRESS_MS'])
        call('ext.vinabike.input.tap', isolateId=isolate,
             x=logical_x, y=logical_y, **press)
    elif verb == 'scroll':
        # The CGEvent driver takes "lines"; positive scrolls the content up.
        # Flutter wants pixels of scroll delta, inverted.
        call('ext.vinabike.input.scroll', isolateId=isolate,
             x=logical_x, y=logical_y,
             dy=-float(a if a is not None else -5) * 40)
    elif verb == 'hscroll':
        # A horizontal list (slide chips, tabs) ignores the vertical wheel and
        # only builds the items it shows: positive pixels reveal the right.
        call('ext.vinabike.input.scroll', isolateId=isolate,
             x=logical_x, y=logical_y,
             dx=float(a if a is not None else 200), dy=0)
    elif verb == 'hover':
        # Synthetic mouse that never presses: from (x, y) to (a, b) if given.
        params = dict(isolateId=isolate, x=logical_x, y=logical_y,
                      steps=24, ms=16)
        if a is not None and b is not None:
            params.update(x2=float(a) / dpr, y2=float(b) / dpr)
        if __import__('os').environ.get('APP_CONTROL_HOVER_LEAVE') == '1':
            params['leave'] = 1           # the synthetic mouse leaves the app
        call('ext.vinabike.input.hover', **params)
    elif verb == 'drag':
        if a is None or b is None:
            sys.exit(1)
        call('ext.vinabike.input.drag', isolateId=isolate,
             x=logical_x, y=logical_y,
             x2=float(a) / dpr, y2=float(b) / dpr,
             # Twelve moves of 12 ms unless asked for more: a drag as slow
             # as a hand's shows what a page does while it lasts.
             steps=env.get('APP_CONTROL_DRAG_STEPS', '12'), **press)
    else:
        sys.exit(1)
except SystemExit:
    raise
except Exception:
    sys.exit(1)
PY
}

frame_shot() { # frame_shot <out.png> [scale] -> prints "W H"
  local out="$1" scale="${2:-}" uri
  uri="$(vm_uri)"
  [ -z "$uri" ] && { echo "sin VM service en el log" >&2; return 1; }
  python3 - "$uri" "$out" "$scale" <<'PY'
import base64, json, os, sys, time, urllib.parse, urllib.request
uri, out, scale = sys.argv[1].strip().rstrip('/'), sys.argv[2], sys.argv[3]
# Si la captura falla no puede quedar la anterior en su lugar: se lee como si
# fuera la de ahora (2026-12-28, dos veces).
if os.path.exists(out):
    os.remove(out)
def call(method, **params):
    query = urllib.parse.urlencode(params)
    url = f"{uri}/{method}?{query}" if query else f"{uri}/{method}"
    # Con la app cargando, el servicio contesta un error en vez de `result`.
    for attempt in range(4):
        with urllib.request.urlopen(url, timeout=30) as response:
            reply = json.load(response)
        if 'result' in reply:
            return reply
        time.sleep(attempt + 1)
    error = reply.get('error') or {}
    sys.exit(f"{method}: {error.get('message', 'sin respuesta')}; no hay captura")
isolate = call('getVM')['result']['isolates'][0]['id']
# Con la ventana tapada o la pantalla dormida la imagen era la de antes: primero
# se corren los frames pendientes.
rpcs = call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', [])
if scale:
    if 'ext.vinabike.input.picture' not in rpcs:
        sys.exit('esta compilación no trae la captura a escala: recarga la sesión')
    png = call('ext.vinabike.input.picture', isolateId=isolate, scale=scale)['result']['png']
else:
    if 'ext.vinabike.input.settle' in rpcs:
        call('ext.vinabike.input.settle', isolateId=isolate)
    png = call('_flutter.screenshot', isolateId=isolate)['result']['screenshot']
raw = base64.b64decode(png)
open(out, 'wb').write(raw)
import struct
width, height = struct.unpack('>II', raw[16:24])
print(f"{width} {height}")
PY
}

focus() {
  # A Flutter process can retain a tiny auxiliary window (66x20 was observed
  # on 2026-08-01). Raising `window 1` or merely making the process frontmost
  # then targets that residue and every OS-backed click appears broken. Raise
  # the largest window of the exact debug PID instead.
  osascript <<EOF >/dev/null 2>&1
tell application "System Events" to tell (first process whose unix id is $pid)
  set frontmost to true
  set bestIndex to 0
  set bestArea to -1
  repeat with candidateIndex from 1 to count of windows
    try
      set candidateSize to size of window candidateIndex
      set candidateArea to (item 1 of candidateSize) * (item 2 of candidateSize)
      if candidateArea > bestArea then
        set bestArea to candidateArea
        set bestIndex to candidateIndex
      end if
    end try
  end repeat
  if bestIndex is not 0 then perform action "AXRaise" of window bestIndex
end tell
EOF
  sleep 0.4
}

# frame_to_screen X Y -> "SX SY"
frame_to_screen() {
  local fx="$1" fy="$2" tmp
  tmp="$(mktemp -t frameshot).png"
  read -r fw fh < <(frame_shot "$tmp") || exit 1
  rm -f "$tmp"
  read -r wx wy ww wh < <(window_frame)
  # The frame is rendered at device pixels (DPR 1 or 2 depending on the
  # display), so derive the scale instead of assuming it; what is left of the
  # window height after the scaled frame is the title bar.
  python3 -c "
scale = $ww / $fw
title = $wh - $fh * scale
print(int($wx + $fx * scale), int($wy + max(title, 0) + $fy * scale))"
}

case "${1:-}" in
  offline)
    # Corte de red simulado (2026-11-04): con `on` nada sale del equipo y la
    # app se comporta como sin internet — aviso «Sin conexión», bandeja de
    # cambios sin guardar —, así que se puede probar sin escribir en
    # producción. `off` vuelve y dispara el reenvío de lo seguro.
    case "${2:-}" in
      on) enabled=true ;;
      off) enabled=false ;;
      *) echo "uso: app_control.sh offline on|off" >&2; exit 2 ;;
    esac
    uri="$(vm_uri)"
    [ -z "$uri" ] && { echo "sin VM service: ¿la sesión de debug está viva?" >&2; exit 1; }
    python3 - "$uri" "$enabled" <<'PY'
import json, sys, urllib.parse, urllib.request
uri, enabled = sys.argv[1].strip().rstrip('/'), sys.argv[2]

def call(method, **params):
    url = f"{uri}/{method}?{urllib.parse.urlencode(params)}" if params else f"{uri}/{method}"
    with urllib.request.urlopen(url, timeout=25) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
name = 'ext.vinabike.network.simulateOffline'
if name not in call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', []):
    sys.exit('esta compilación no trae el corte simulado: reinicia la sesión')
print(call(name, isolateId=isolate, enabled=enabled).get('result', {}).get('result', ''))
PY
    ;;

  push)
    # Push simulado con la app abierta (2026-11-21): el Mac no recibe FCM, así
    # que lo que hace el shell con un push en primer plano (banner, sonido,
    # notificación del sistema y adónde abre) se prueba entrando por el mismo
    # stream que `onMessage`. Cada argumento es un campo de `data`, por
    # ejemplo: push kind=payroll_voucher route=/hr/payroll?voucher=<id>
    # title="Nómina lista para pagar" body="…" voucher_id=<id>
    shift
    [ $# -eq 0 ] && { echo "uso: app_control.sh push clave=valor ..." >&2; exit 2; }
    uri="$(vm_uri)"
    [ -z "$uri" ] && { echo "sin VM service: ¿la sesión de debug está viva?" >&2; exit 1; }
    python3 - "$uri" "$@" <<'PY'
import json, sys, urllib.parse, urllib.request
uri = sys.argv[1].strip().rstrip('/')
data = {}
for pair in sys.argv[2:]:
    key, sep, value = pair.partition('=')
    if not sep or not key:
        sys.exit(f'campo sin clave=valor: {pair}')
    data[key] = value

def call(method, **params):
    url = f"{uri}/{method}?{urllib.parse.urlencode(params)}" if params else f"{uri}/{method}"
    with urllib.request.urlopen(url, timeout=25) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
name = 'ext.vinabike.push.simulate'
if name not in call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', []):
    sys.exit('esta compilación no trae el push simulado: reinicia la sesión')
print(json.dumps(call(name, isolateId=isolate, **data).get('result', {}), ensure_ascii=False))
PY
    ;;

  view)
    # La app a otro tamaño o en oscuro sin mover la ventana del dueño ni tocar
    # su preferencia (`lib/dev/agent_frame.dart`). Lo que no se nombra vuelve a
    # lo de siempre; un `restart` también lo devuelve.
    shift
    size="" theme=""
    [ $# -eq 0 ] && { echo "uso: app_control.sh view ANCHOxALTO [dark|light] | dark | light | off" >&2; exit 2; }
    for word in "$@"; do
      case "$word" in
        off) size="" theme="" ;;
        dark|light) theme="$word" ;;
        [1-9]*x[1-9]*)
          case "${word/x/}" in
            *[!0-9]*) echo "no entiendo el tamaño «$word»: va como 412x915" >&2; exit 2 ;;
          esac
          size="$word" ;;
        *) echo "no entiendo «$word»: 412x915, dark, light u off" >&2; exit 2 ;;
      esac
    done
    uri="$(vm_uri)"
    [ -z "$uri" ] && { echo "sin VM service: ¿la sesión de debug está viva?" >&2; exit 1; }
    python3 - "$uri" "$size" "$theme" <<'PY'
import json, sys, urllib.parse, urllib.request
uri, size, theme = sys.argv[1].strip().rstrip('/'), sys.argv[2], sys.argv[3]

def call(method, **params):
    url = f"{uri}/{method}?{urllib.parse.urlencode(params)}" if params else f"{uri}/{method}"
    with urllib.request.urlopen(url, timeout=30) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
name = 'ext.vinabike.input.view'
if name not in call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', []):
    sys.exit('esta compilación no cambia de tamaño: reinicia la sesión')
wanted = dict(zip(('width', 'height'), size.split('x'))) if size else {}
if theme:
    wanted['theme'] = theme
call(name, isolateId=isolate, **wanted)
print(' · '.join(part for part in (size or 'el tamaño de la ventana', theme) if part))
PY
    ;;

  shot)
    out="${2:-$REPO_ROOT/.tmp/app-shot.png}"
    scale=""
    [ "${3:-}" = "--scale" ] && scale="${4:-2}"
    read -r w h < <(frame_shot "$out" "$scale") || exit 1
    echo "$out (${w}x${h})"
    ;;

  web-eval|web-shot)
    # Inside a native web view (`lib/dev/agent_web_views.dart`): `read`,
    # `shot` and the synthetic pointers stop at its edge.
    uri="$(vm_uri)"
    [ -z "$uri" ] && { echo "sin VM service en el log" >&2; exit 1; }
    verb="$1"; shift
    python3 - "$uri" "$verb" "$@" <<'PY'
import base64, json, struct, sys, urllib.error, urllib.parse, urllib.request
uri, verb, rest = sys.argv[1].strip().rstrip('/'), sys.argv[2], sys.argv[3:]
def call(method, **params):
    query = urllib.parse.urlencode(params)
    url = f"{uri}/{method}?{query}" if query else f"{uri}/{method}"
    try:
        with urllib.request.urlopen(url, timeout=40) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        return json.load(error)
isolate = call('getVM')['result']['isolates'][0]['id']
if verb == 'web-eval':
    if not rest:
        sys.exit("uso: app_control.sh web-eval 'js' | --file ruta.js")
    source = open(rest[1], encoding='utf-8').read() if rest[0] == '--file' and len(rest) > 1 else rest[0]
    answer = call('ext.vinabike.input.webEval', isolateId=isolate, source=source)
    result = answer.get('result')
    if not result:
        sys.exit(json.dumps(answer.get('error', answer), ensure_ascii=False))
    value = result.get('value')
    print(value if isinstance(value, str) else json.dumps(value, ensure_ascii=False))
else:
    out = rest[0] if rest else '.tmp/app-web.png'
    answer = call('ext.vinabike.input.webShot', isolateId=isolate)
    result = answer.get('result')
    if not result:
        sys.exit(json.dumps(answer.get('error', answer), ensure_ascii=False))
    raw = base64.b64decode(result['png'])
    open(out, 'wb').write(raw)
    width, height = struct.unpack('>II', raw[16:24])
    print(f"{out} ({width}x{height})")
PY
    ;;

  window)
    out="${2:-$REPO_ROOT/.tmp/app-window.png}"
    read -r wx wy ww wh < <(window_frame)
    screencapture -x -o -R "$wx,$wy,$ww,$wh" "$out"
    echo "$out (${ww}x${wh} @ $wx,$wy)"
    ;;

  geometry)
    read -r wx wy ww wh < <(window_frame)
    tmp="$(mktemp -t frameshot).png"
    read -r fw fh < <(frame_shot "$tmp") && rm -f "$tmp"
    echo "pid $pid · ventana ${ww}x${wh} @ $wx,$wy · frame ${fw}x${fh}"
    ;;

  resize)
    if [ $# -ne 3 ]; then
      echo "uso: app_control.sh resize ANCHO ALTO" >&2
      exit 2
    fi
    case "$2:$3" in
      *[!0-9:]*|:*|*:) echo "ancho y alto deben ser enteros positivos" >&2; exit 2 ;;
    esac
    if [ "$2" -le 0 ] || [ "$3" -le 0 ]; then
      echo "ancho y alto deben ser enteros positivos" >&2
      exit 2
    fi
    osascript <<EOF >/dev/null 2>&1
tell application "System Events" to tell (first process whose unix id is $pid)
  set frontmost to true
  set bestIndex to 0
  set bestArea to -1
  repeat with candidateIndex from 1 to count of windows
    try
      set candidateSize to size of window candidateIndex
      set candidateArea to (item 1 of candidateSize) * (item 2 of candidateSize)
      if candidateArea > bestArea then
        set bestArea to candidateArea
        set bestIndex to candidateIndex
      end if
    end try
  end repeat
  if bestIndex is 0 then error "the debug process has no accessible window"
  set size of window bestIndex to {$2, $3}
  set gotSize to size of window bestIndex
  if (item 1 of gotSize) is not $2 or (item 2 of gotSize) is not $3 then
    -- macOS no agranda una ventana más allá del borde de la pantalla, y no
    -- avisa: se lleva a la esquina y se pide otra vez (2026-12-29).
    set position of window bestIndex to {16, 66}
    set size of window bestIndex to {$2, $3}
  end if
  perform action "AXRaise" of window bestIndex
end tell
EOF
    sleep 0.5
    read -r wx wy ww wh < <(window_frame)
    echo "pid $pid · ventana ${ww}x${wh} @ $wx,$wy"
    ;;

  # ── Tocar por identidad, no por píxel ─────────────────────────────────────
  #
  # `click X Y` obliga a leer coordenadas de una captura, y captura y clic no
  # viven en el mismo espacio: el frame llega a 1360x757 o a 3024x1632 según
  # devicePixelRatio y tamaño de ventana. Un reinicio basta para que toda
  # coordenada guardada apunte a otro lado, y el clic cae donde no debe — que
  # en una app contra producción es exactamente el accidente del 30/07.
  #
  #   app_control.sh find  --key payroll-confirm-week
  #   app_control.sh find  --label "Confirmar semana"
  #   app_control.sh tap   --key payroll-confirm-week
  #
  # `tap` se niega si hay más de un candidato: tocar "alguno" es como se
  # dispara una acción que nadie pidió. Para desempatar, `--index N`.
  # `--label` en `tap` exige el texto completo: «Cerrar» con el diálogo ya
  # cerrado tocó «Cerrar Sesión» (2026-10-13). `--partial` lo relaja a
  # propósito; `find` sigue buscando por parte del texto.
  # Lee la pantalla como la lee un lector de pantalla: estructura, texto y
  # ESTADO (deshabilitado, seleccionado, con foco, abierto/cerrado). Una
  # captura dice cómo se ve; esto dice qué está. Y cuesta texto, no una imagen.
  #
  #   app_control.sh read
  #   app_control.sh read --filter "confirmar"
  read)
    shift
    filter=""
    if [ $# -gt 0 ]; then
      if [ "$1" != "--filter" ] || [ $# -ne 2 ] || [ -z "${2:-}" ]; then
        echo "uso: app_control.sh read [--filter texto]" >&2
        exit 2
      fi
      filter="$2"
    fi
    uri="$(vm_uri)"
    [ -n "$uri" ] || { echo "sin VM service en el log" >&2; exit 1; }
    python3 - "$uri" "$filter" <<'PY'
import json, sys, urllib.error, urllib.parse, urllib.request
uri, filter_text = sys.argv[1].strip().rstrip('/'), sys.argv[2]

def call(name, **params):
    query = urllib.parse.urlencode({k: v for k, v in params.items() if v != ''})
    url = f"{uri}/{name}?{query}" if query else f"{uri}/{name}"
    # La extensión ya acota su propia espera de frame en 3 s: si acá se supera
    # el margen no es lentitud, es que el build corriendo es viejo.
    with urllib.request.urlopen(url, timeout=20) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
available = call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', [])
if 'ext.vinabike.input.tree' not in available:
    sys.exit('el build corriendo no expone la lectura de pantalla: reinicia la sesión')
try:
    payload = call('ext.vinabike.input.tree', isolateId=isolate,
                   filter=filter_text)['result']
except urllib.error.HTTPError as error:
    sys.exit(error.read().decode())
except TimeoutError:
    sys.exit('la lectura no volvió en 20 s. El build corriendo es anterior al '
             'frame acotado: reinicia la sesión (stop && start)')
for line in payload.get('lines', []):
    print(line)
if payload.get('forcedFrame'):
    print('# el engine no entregó frame en 3 s y se dibujó uno a mano: la app '
          'está ociosa o su ciclo de vida quedó en hidden/paused',
          file=sys.stderr)
PY
    ;;

  find|tap)
    verb="$1"; shift
    key=""; label=""; index=""; partial=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --partial) partial="true"; shift ;;
        --key|--label|--index)
          option="$1"
          if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
            echo "$option requiere un valor" >&2
            exit 2
          fi
          case "$option" in
            --key) key="$2" ;;
            --label) label="$2" ;;
            --index) index="$2" ;;
          esac
          shift 2
          ;;
        *) echo "argumento desconocido: $1" >&2; exit 2 ;;
      esac
    done
    [ -n "$key$label" ] || { echo "usa --key o --label" >&2; exit 2; }
    method="ext.vinabike.input.find"
    [ "$verb" = tap ] && method="ext.vinabike.input.tapOn"
    uri="$(vm_uri)"
    [ -n "$uri" ] || { echo "sin VM service en el log" >&2; exit 1; }
    python3 - "$uri" "$method" "$key" "$label" "$index" "$partial" <<'PY'
import json, sys, urllib.parse, urllib.request
uri, method, key, label, index, partial = (a.strip() for a in sys.argv[1:7])
uri = uri.rstrip('/')

def call(name, **params):
    query = urllib.parse.urlencode({k: v for k, v in params.items() if v != ''})
    url = f"{uri}/{name}?{query}" if query else f"{uri}/{name}"
    with urllib.request.urlopen(url, timeout=30) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
available = call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', [])
if method not in available:
    sys.exit("el build corriendo no expone %s: reinicia la sesión" % method)
try:
    result = call(method, isolateId=isolate, key=key, label=label, index=index,
                  partial=partial)
except urllib.error.HTTPError as error:
    sys.exit(error.read().decode())
payload = result.get('result', result)
if payload.get('ok') is not True:
    sys.exit(str(payload.get('error') or 'la app rechazó la solicitud'))
for candidate_index, match in enumerate(payload.get('matches', [payload.get('tapped')])):
    if not match:
        continue
    print("[%d] %-34s %6.0f,%-6.0f %4.0fx%-4.0f  %-18s %s" % (
        candidate_index,
        (match.get('key') or '—')[:34],
        match['centerX'], match['centerY'],
        match['width'], match['height'],
        match.get('widget', ''),
        match.get('label') or '',
    ))
PY
    ;;

  enter-text)
    shift
    key=""; label=""; index=""; text_value=""; text_seen=0; focused=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --focused) focused=1; shift ;;
        --key|--label|--index|--text)
          option="$1"
          if [ $# -lt 2 ]; then
            echo "$option requiere un valor" >&2
            exit 2
          fi
          case "$option" in
            --key) key="$2" ;;
            --label) label="$2" ;;
            --index) index="$2" ;;
            --text) text_value="$2"; text_seen=1 ;;
          esac
          shift 2
          ;;
        *) echo "argumento desconocido: $1" >&2; exit 2 ;;
      esac
    done
    [ -n "$key$label$focused" ] || { echo "usa --key, --label o --focused" >&2; exit 2; }
    [ "$text_seen" -eq 1 ] || { echo "usa --text (puede ser vacío)" >&2; exit 2; }
    uri="$(vm_uri)"
    [ -n "$uri" ] || { echo "sin VM service en el log" >&2; exit 1; }
    python3 - "$uri" "$key" "$label" "$index" "$text_value" "$focused" <<'PY'
import json, sys, urllib.error, urllib.parse, urllib.request
uri = sys.argv[1].strip().rstrip('/')
key, label, index, text, focused = sys.argv[2:7]
method = 'ext.vinabike.input.enterText'

def call(name, **params):
    query = urllib.parse.urlencode(params)
    url = f"{uri}/{name}?{query}" if query else f"{uri}/{name}"
    with urllib.request.urlopen(url, timeout=30) as response:
        return json.load(response)

isolate = call('getVM')['result']['isolates'][0]['id']
available = call('getIsolate', isolateId=isolate)['result'].get('extensionRPCs', [])
if method not in available:
    sys.exit('el build corriendo no expone enterText: reinicia la sesión')
try:
    result = call(method, isolateId=isolate, key=key, label=label,
                  index=index, text=text, focused=focused)
except urllib.error.HTTPError as error:
    sys.exit(error.read().decode())
payload = result.get('result', result)
if payload.get('ok') is not True:
    sys.exit(str(payload.get('error') or 'la app rechazó la escritura'))
target = payload.get('target') or {}
print('texto ingresado (%d caracteres) en %s' % (
    payload.get('length', 0),
    target.get('key') or target.get('label') or target.get('widget') or 'campo',
))
PY
    ;;

  choose-file)
    if [ $# -ne 2 ]; then
      echo "uso: app_control.sh choose-file /ruta/absoluta/al/archivo|carpeta" >&2
      exit 2
    fi
    file_path="$2"
    case "$file_path" in
      /*) ;;
      *) echo "choose-file exige una ruta absoluta" >&2; exit 2 ;;
    esac
    # A folder selects every file inside it, for pickers that accept several
    # files (e.g. several bank statements at once). Put only the wanted files
    # in that folder.
    select_all=0
    if [ -d "$file_path" ]; then
      select_all=1
      # Without the trailing slash Go to Folder stays in the parent and only
      # highlights the folder; Cmd+A then selects the parent's files.
      case "$file_path" in */) ;; *) file_path="$file_path/" ;; esac
    elif [ ! -f "$file_path" ]; then
      echo "el archivo no existe o no es regular: $file_path" >&2
      exit 2
    fi

    # The Flutter picker is an OS window, so it is outside the VM-service
    # semantics tree used by `tap`. Target the exact debug bundle/PID and
    # require its current Open panel before sending any keyboard shortcut.
    #
    # Do not type the path character by character. The native Go-to-folder
    # sheet was already proven live with paste, while per-character keystrokes
    # race the sheet animation and lose input. Preserve the owner's clipboard
    # (including non-text flavours), paste once, and restore it before exit.
    # This also prevents Cmd+Shift+G from landing in Claude, Terminal, or an
    # installed copy of the ERP — all three happened while the real dialog was
    # open behind another app on 2026-08-01.
    #
    # Do not store the Accessibility process in an AppleScript variable. A
    # process reference selected by unix id is serialized back as its *name*;
    # when an installed build and the debug build are both named
    # `vinabike_erp`, later `tell targetProcess` resolves the wrong one. Keep
    # the exact-PID predicate inline at every access. For the same reason do
    # not use `open -a`: LaunchServices/name resolution is unnecessary when the
    # exact debug PID is already known and can activate the installed copy.
    if ! osascript - "$file_path" "$select_all" <<EOF >/dev/null
on run argv
  set filePath to item 1 of argv
  set selectAll to (item 2 of argv) is "1"
  set savedClipboard to missing value
  try
    set savedClipboard to the clipboard as record
  end try

  tell application "System Events"
    tell (first process whose unix id is $pid)
      set hasOpenPanel to false
      set windowCount to count of windows
      repeat with candidateIndex from 1 to windowCount
        try
          repeat with candidateSheet in sheets of window candidateIndex
            if (description of candidateSheet is "open") or (description of candidateSheet is "abrir") or (exists button "Open" of candidateSheet) or (exists button "Abrir" of candidateSheet) then
              set hasOpenPanel to true
            end if
          end repeat
          set candidateText to name of window candidateIndex as text
          if candidateText is "Open" or candidateText is "Abrir" then
            set hasOpenPanel to true
            exit repeat
          end if
        end try
      end repeat
      if hasOpenPanel is false then error "la app debug no tiene un selector Open visible"
      set frontmost to true
    end tell
  end tell

  try
    set the clipboard to filePath
    tell application "System Events"
      keystroke "g" using {command down, shift down}
      delay 0.5
      keystroke "v" using {command down}
      delay 0.3
      key code 36
      delay 1
      if selectAll then
        -- Column view leaves the folder highlighted with the focus outside
        -- it; Right moves the focus into its files before selecting all.
        key code 124
        delay 0.4
        keystroke "a" using {command down}
        delay 0.5
      end if
      key code 36
    end tell

    repeat with attempt from 1 to 50
      delay 0.1
      set panelStillOpen to false
      tell application "System Events" to tell (first process whose unix id is $pid)
        set windowCount to count of windows
        repeat with candidateIndex from 1 to windowCount
          try
            repeat with candidateSheet in sheets of window candidateIndex
              if (description of candidateSheet is "open") or (description of candidateSheet is "abrir") or (exists button "Open" of candidateSheet) or (exists button "Abrir" of candidateSheet) then
                set panelStillOpen to true
              end if
            end repeat
            set candidateText to name of window candidateIndex as text
            if candidateText is "Open" or candidateText is "Abrir" then
              set panelStillOpen to true
              exit repeat
            end if
          end try
        end repeat
      end tell
      if panelStillOpen is false then exit repeat
    end repeat
    if panelStillOpen then error "el selector no se cerró; no se confirmó el archivo"
  on error errorMessage number errorNumber
    if savedClipboard is not missing value then set the clipboard to savedClipboard
    error errorMessage number errorNumber
  end try

  if savedClipboard is not missing value then set the clipboard to savedClipboard
end run
EOF
    then
      echo "no pude elegir el archivo en el selector de la app debug" >&2
      exit 1
    fi
    echo "archivo elegido en la app debug: $file_path"
    ;;

  hscroll)
    [ $# -ge 3 ] || { echo "uso: app_control.sh hscroll X Y [px]" >&2; exit 2; }
    vm_input "$@" || { echo "hscroll necesita la app debug con ext.vinabike.input.scroll" >&2; exit 1; }
    sleep "${APP_CONTROL_SETTLE:-0.6}"
    ;;

  hover)
    [ $# -ge 3 ] || { echo "uso: app_control.sh hover X Y [X2 Y2]" >&2; exit 2; }
    # Only the in-app channel: a real cursor move would take the owner's mouse.
    vm_input "$@" || { echo "hover necesita la app debug con ext.vinabike.input.hover (hot restart)" >&2; exit 1; }
    sleep "${APP_CONTROL_SETTLE:-0.4}"
    ;;

  click|scroll|drag)
    case "$1" in
      click) [ $# -ge 3 ] || { echo "uso: app_control.sh click X Y" >&2; exit 2; } ;;
      scroll) [ $# -ge 3 ] || { echo "uso: app_control.sh scroll X Y [líneas]" >&2; exit 2; } ;;
      drag) [ $# -ge 5 ] || { echo "uso: app_control.sh drag X Y X2 Y2" >&2; exit 2; } ;;
    esac
    # DEFAULT: deliver the gesture INSIDE the app through the debug service
    # extensions in `lib/dev/agent_input.dart`. The owner's cursor never moves,
    # the window does not need focus, and an installed build cannot intercept
    # the click, because nothing is aimed at a screen coordinate.
    #
    # `APP_CONTROL_BACKEND=os` forces the old CGEvent driver — real system
    # events. Keep it for verifying the OS event path itself (a window that
    # receives no events at all), which synthetic pointers cannot prove.
    vm_status=1
    if [ "${APP_CONTROL_BACKEND:-app}" != "os" ]; then
      vm_input "$@"
      vm_status=$?
    fi
    if [ "$vm_status" -eq 3 ]; then
      exit 3
    elif [ "$vm_status" -eq 0 ]; then
      :
    else
    ensure_mouse
    focus
    read -r sx sy < <(frame_to_screen "$2" "$3")
    case "$1" in
      click)  "$MOUSE" "$sx" "$sy" ;;
      scroll) "$MOUSE" "$sx" "$sy" scroll "${4:--5}" ;;
      drag)
        read -r sx2 sy2 < <(frame_to_screen "$4" "$5")
        "$MOUSE" "$sx" "$sy" drag "$sx2" "$sy2"
        ;;
    esac
    fi
    # Settle time only. The old `${6:-${4:-1}}` fell back to $4, which is a
    # DESTINATION COORDINATE for drag and the scroll amount for scroll — so
    # `drag 600 831 1300 831` slept 1300 seconds and looked like a hang.
    # The settle argument sits in a different position per verb, so read it
    # from a named variable instead of guessing by index.
    settle="${APP_CONTROL_SETTLE:-1}"
    case "$settle" in
      ''|*[!0-9.]*) settle=1 ;;
    esac
    sleep "$settle"
    ;;

  type)
    focus
    # El texto entra pegado, no tecla por tecla. `keystroke` de System Events
    # perdía los espacios y las tildes en la app de Flutter: «¿Cuántos
    # trabajos hay?» llegaba como «Cuantostrabajoshay?» (2026-12-04, costó una
    # prueba entera y un reclamo del dueño). El portapapeles se devuelve como
    # estaba si tenía texto.
    # `pbcopy` sin localización UTF-8 lee los bytes como MacRoman y las
    # tildes llegan rotas («¬øCu√°ntos»).
    previous_clipboard="$(LC_ALL=en_US.UTF-8 pbpaste 2>/dev/null || true)"
    printf '%s' "$2" | LC_ALL=en_US.UTF-8 pbcopy
    osascript -e 'tell application "System Events" to keystroke "v" using command down' >/dev/null 2>&1
    sleep 0.4
    printf '%s' "$previous_clipboard" | LC_ALL=en_US.UTF-8 pbcopy
    ;;

  key)
    focus
    osascript -e "tell application \"System Events\" to key code $2" >/dev/null 2>&1
    ;;

  *)
    sed -n '2,18p' "$0"
    exit 1
    ;;
esac
