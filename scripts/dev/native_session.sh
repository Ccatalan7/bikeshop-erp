#!/bin/bash
# Owner of the canonical macOS debug session for agent-driven verification.
#
#   native_session.sh start     # build, open the app on its own, `flutter attach` in screen
#   native_session.sh status    # session + app + VM service state
#   native_session.sh reload    # hot reload  (r)  ~2-5 s
#   native_session.sh restart   # hot restart (R)  ~3-5 s
#   native_session.sh log [n]   # tail the run log
#   native_session.sh out [n] [texto]  # lo que imprime la app (sus debugPrint)
#   native_session.sh errors    # only compile/exception lines
#   native_session.sh doctor    # WHY it is not responding (wedged compiler…)
#   native_session.sh stop      # end the session it owns
#
# Read docs/development/AGENT_MACOS_APP_CONTROL.md before using this.
#
# Hard rules encoded here (they cost real time when broken):
#   - Only ONE Flutter session may be alive. `start` refuses if one exists.
#   - The app is opened with `open` (LaunchServices), not as a child of
#     `flutter run`: macOS asks the RESPONSIBLE process for privacy
#     permissions, and a child of a terminal has none of the app's usage
#     texts, so asking for the microphone closed the app (2026-12-04). Opened
#     on its own, the debug app asks for its own permissions; `flutter attach`
#     then gives the same reload/restart keys.
#   - `flutter run` must keep a TTY. Piping it to `tee` silently disables the
#     single-key commands, so logging goes through screen's own logfile.
#   - Keystrokes need an explicit window: `screen -S <s> -p 0 -X stuff`.
#     Without `-p 0` the key is swallowed and the reload never happens.
#   - This script never pattern-kills Flutter/Dart. `stop` captures the exact
#     descendant tree of ITS screen before closing it, asks `flutter run` to
#     quit gracefully with `q`, and only then terminates that captured tree —
#     leaf first — verifying nothing survives. Closing screen alone leaves
#     login/flutter/frontend orphaned on init (observed twice on 2026-08-01).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT" || exit 1

SESSION="${NATIVE_SESSION_NAME:-payroll}"
RUN_DIR="$REPO_ROOT/.tmp/native-session"
LOG="${NATIVE_SESSION_LOG:-$RUN_DIR/run.log}"
SCREENRC="$RUN_DIR/screenrc"
FLUTTER="$REPO_ROOT/.fvm/flutter_sdk/bin/flutter"
TARGET="${NATIVE_SESSION_TARGET:-lib/main.dart}"
DEBUG_APP_GLOB="build/macos/Build/Products/Debug/vinabike_erp.app/Contents/MacOS/vinabike_erp"
XCODE_PROJECT="$REPO_ROOT/macos/Runner.xcodeproj"
EXPECTED_DEBUG_BUNDLE_ID='com.vinabike.vinabikeErp.debug'
EXPECTED_RELEASE_BUNDLE_ID='com.vinabike.vinabikeErp'

# Closed compile-time rollout inputs. The canonical development session runs the
# same modern AI gateway as release builds by default; legacy is available only
# as an explicit rollback with `NATIVE_SESSION_AI_AGENT_GATEWAY_ENABLED=false`.
# Both values are emitted as dart-defines so the selected runtime is visible in
# the process arguments instead of being inferred from an absent flag. The
# owner must preserve argument boundaries and never eval caller-controlled text.
# The modern Supabase key is public, but it is still kept out of this script and
# its logs.
FLUTTER_ROLLOUT_ARGS=()
AI_AGENT_GATEWAY_MODE="${NATIVE_SESSION_AI_AGENT_GATEWAY_ENABLED:-true}"
case "$AI_AGENT_GATEWAY_MODE" in
  true) FLUTTER_ROLLOUT_ARGS+=(--dart-define=AI_AGENT_GATEWAY_ENABLED=true) ;;
  false) FLUTTER_ROLLOUT_ARGS+=(--dart-define=AI_AGENT_GATEWAY_ENABLED=false) ;;
  '') echo "NATIVE_SESSION_AI_AGENT_GATEWAY_ENABLED no puede estar vacío" >&2; exit 64 ;;
  *) echo "NATIVE_SESSION_AI_AGENT_GATEWAY_ENABLED debe ser true o false" >&2; exit 64 ;;
esac
# The app is opened on its own (see the header), so it may ask macOS for the
# microphone and speech recognition itself.
FLUTTER_ROLLOUT_ARGS+=(--dart-define=VINABIKE_OWN_PERMISSIONS=true)

# The site editor's «Vista HTML» asks the store's HTML server for its drafts:
# production's, unless this names a server of this computer
# (`PORT=4326 services/storefront_html/run_local.sh`). That is how the page's
# own script (`editor_draft_view.dart`) is tried in the real app before it is
# deployed; on 2026-12-10 five stages of it had only been seen on a stand-in
# page. Start the session without it again when the round ends: with the local
# server down, the editor draws nothing.
if [ -n "${NATIVE_SESSION_STOREFRONT_HTML_ORIGIN:-}" ]; then
  if [[ ! "$NATIVE_SESSION_STOREFRONT_HTML_ORIGIN" =~ ^http://(127\.0\.0\.1|localhost):[0-9]{2,5}$ ]]; then
    echo "NATIVE_SESSION_STOREFRONT_HTML_ORIGIN sólo acepta http://127.0.0.1:<puerto> o http://localhost:<puerto>" >&2
    exit 64
  fi
  FLUTTER_ROLLOUT_ARGS+=("--dart-define=STOREFRONT_HTML_ORIGIN=$NATIVE_SESSION_STOREFRONT_HTML_ORIGIN")
fi

# The public client key is process configuration, not repository state. Prefer
# an explicit per-launch value, otherwise use the approved Keychain entry. A
# gateway launch without it used to compile successfully and fail only after
# the operator sent a message, which made a broken session look healthy.
NATIVE_PUBLISHABLE_KEY="${NATIVE_SESSION_SUPABASE_PUBLISHABLE_KEY:-}"
if [ -z "$NATIVE_PUBLISHABLE_KEY" ] && [ "$AI_AGENT_GATEWAY_MODE" = true ] \
   && command -v security >/dev/null 2>&1; then
  NATIVE_PUBLISHABLE_KEY="$(security find-generic-password \
    -s 'Vinabike ERP Supabase publishable key' \
    -a supabase -w 2>/dev/null || true)"
fi
if [ -n "$NATIVE_PUBLISHABLE_KEY" ]; then
  case "$NATIVE_PUBLISHABLE_KEY" in
    sb_publishable_*)
      FLUTTER_ROLLOUT_ARGS+=(
        "--dart-define=SUPABASE_PUBLISHABLE_KEY=$NATIVE_PUBLISHABLE_KEY"
      )
      ;;
    *) echo "NATIVE_SESSION_SUPABASE_PUBLISHABLE_KEY no es una publishable key válida" >&2; exit 64 ;;
  esac
elif [ "$AI_AGENT_GATEWAY_MODE" = true ]; then
  echo "El gateway IA requiere la publishable key en Keychain o NATIVE_SESSION_SUPABASE_PUBLISHABLE_KEY." >&2
  exit 64
fi

app_pid() { pgrep -f "$DEBUG_APP_GLOB" | head -1; }
# `screen -ls` exits 1 even when sessions exist, so under `set -o pipefail` a
# direct `screen -ls | grep -q` pipeline always reports "no session" — which
# silently disabled reload/restart/stop AND let `start` open a second session.
# Capture the listing first so only grep decides the status.
session_alive() {
  local listing
  listing="$(screen -ls 2>/dev/null | tr -d "\r")"
  printf '%s\n' "$listing" | grep -q "\.${SESSION}[[:space:]]"
}

# The address may come on the line after: past 80 columns the terminal wraps
# it, and the sentence itself was read as the address (2026-12-10).
vm_uri() {
  grep -a -A1 "Dart VM Service on macOS is available at:" "$LOG" 2>/dev/null |
    tr -d '\r' | grep -ao 'http://[^ ]*' | grep -v devtools | tail -1 |
    tr -d ' \n'
}

effective_bundle_id() { # effective_bundle_id <Debug|Release>
  local configuration="$1" settings
  command -v xcodebuild >/dev/null 2>&1 || return 1
  settings="$(xcodebuild \
    -project "$XCODE_PROJECT" \
    -target Runner \
    -configuration "$configuration" \
    -showBuildSettings 2>/dev/null)" || return 1
  printf '%s\n' "$settings" |
    sed -n 's/^[[:space:]]*PRODUCT_BUNDLE_IDENTIFIER = //p' |
    sed -n '1p'
}

verify_bundle_id_separation() {
  local debug_bundle_id release_bundle_id
  debug_bundle_id="$(effective_bundle_id Debug)" || {
    echo 'no pude resolver el bundle ID efectivo de Debug con Xcode.' >&2
    return 1
  }
  release_bundle_id="$(effective_bundle_id Release)" || {
    echo 'no pude resolver el bundle ID efectivo de Release con Xcode.' >&2
    return 1
  }

  if [ "$debug_bundle_id" != "$EXPECTED_DEBUG_BUNDLE_ID" ]; then
    echo "Debug resolvería el bundle ID inseguro '$debug_bundle_id'." >&2
    echo "Esperado: $EXPECTED_DEBUG_BUNDLE_ID" >&2
    return 1
  fi
  if [ "$release_bundle_id" != "$EXPECTED_RELEASE_BUNDLE_ID" ]; then
    echo "Release resolvería un bundle ID inesperado '$release_bundle_id'." >&2
    echo "Esperado: $EXPECTED_RELEASE_BUNDLE_ID" >&2
    return 1
  fi
  if [ "$debug_bundle_id" = "$release_bundle_id" ]; then
    echo 'Debug y Release compartirían sesión, preferencias y cachés de macOS.' >&2
    return 1
  fi
}

# `grep -c` prints the count but exits 1 when it is zero, so the old
# `grep -ac … || echo 0` emitted TWO lines ("0\n0") and every numeric test
# died with "integer expression expected". Let grep print, ignore its status.
hide_keys() { # filtro: tapa claves y tokens antes de imprimir el log
  sed -E 's/(apikey=)[^&[:space:]"]+/\1<oculta>/g; s/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/<jwt oculto>/g'
}

marker_count() { # marker_count <pattern>
  local n
  n="$(grep -ac "$1" "$LOG" 2>/dev/null || true)"
  printf '%s' "${n:-0}"
}

# Un dibujo que la app lleva y que ya no está en el repositorio.
missing_asset() {
  local bundle="$REPO_ROOT/build/macos/Build/Products/Debug/vinabike_erp.app/Contents/Frameworks/App.framework/Versions/A/Resources/flutter_assets" file
  [ -d "$bundle/assets" ] || return 0
  while IFS= read -r file; do
    [ -e "$REPO_ROOT/$file" ] || { printf '%s' "$file"; return 0; }
  done < <(cd "$bundle" && find assets -type f)
}

# Con un archivo así, Flutter reintenta copiarlo sin pausa y sin fin: en `devfs.dart`
# (`_startWrite`) el ciclo sigue después de darse por vencido. El 2026-12-22 agotó en
# medio minuto los 16.000 puertos del Mac: ninguna app podía conectarse, y se cayeron el
# seguimiento de una publicación y 31 pruebas. No se arregla recargando: se parte de nuevo.
start_over() {
  echo "$1: la sesión parte de nuevo (~1-2 min)" >&2
  "$0" stop && exec "$0" start
}

send_key() {
  session_alive || { echo "no hay sesión '$SESSION'; usa start" >&2; return 1; }
  screen -S "$SESSION" -p 0 -X stuff "$1"
}

wait_for() { # wait_for <regex> <seconds>
  local pattern="$1" limit="$2" start
  start=$(date +%s)
  until grep -aq "$pattern" "$LOG" 2>/dev/null; do
    [ $(( $(date +%s) - start )) -ge "$limit" ] && return 1
    sleep 1
  done
  return 0
}

case "${1:-}" in
  start)
    if session_alive; then
      echo "ya existe la sesión '$SESSION'. Usa reload/restart, o stop primero." >&2
      exit 1
    fi
    other="$(app_pid)"
    if [ -n "$other" ]; then
      echo "hay una app debug viva (pid $other) sin sesión screen." >&2
      echo "ciérrala desde su ventana (o desde VS Code) antes de continuar." >&2
      exit 1
    fi
    verify_bundle_id_separation || exit 1
    mkdir -p "$RUN_DIR"
    : > "$LOG"
    # screen 4.x (el de macOS) no acepta -Logfile: el destino se declara aquí.
    printf 'logfile %s\nlogfile flush 1\ndeflog on\n' "$LOG" > "$SCREENRC"
    echo "compilando la app de prueba… (~1-2 min)"
    if ! "$FLUTTER" build macos --debug -t "$TARGET" "${FLUTTER_ROLLOUT_ARGS[@]}" \
        > "$RUN_DIR/build.log" 2>&1; then
      echo "falló la compilación; revisa $RUN_DIR/build.log" >&2
      exit 1
    fi
    APP_OUT="$RUN_DIR/app.out"
    : > "$APP_OUT"
    # Con la pantalla bloqueada macOS la duerme (App Nap, prioridad 4): el
    # 2026-12-30 un reinicio tardó 313 s y cada lectura salía «sin conexión».
    defaults write "$EXPECTED_DEBUG_BUNDLE_ID" NSAppSleepDisabled -bool YES
    open -n --stdout "$APP_OUT" --stderr "$APP_OUT" \
      "$REPO_ROOT/build/macos/Build/Products/Debug/vinabike_erp.app"
    debug_url=""
    for _ in $(seq 1 120); do
      debug_url="$(grep -aoE 'http://127\.0\.0\.1:[0-9]+/[A-Za-z0-9_=-]+/?' "$APP_OUT" | head -1)"
      [ -n "$debug_url" ] && break
      sleep 1
    done
    if [ -z "$debug_url" ]; then
      echo "la app abrió pero no publicó su VM service; revisa $APP_OUT" >&2
      exit 1
    fi
    screen -c "$SCREENRC" -dmS "$SESSION" "$FLUTTER" attach -d macos \
      --debug-url "$debug_url" -t "$TARGET" "${FLUTTER_ROLLOUT_ARGS[@]}"
    echo "conectando… (los reload son de segundos)"
    if wait_for "Flutter run key commands" 900; then
      echo "app arriba · pid $(app_pid) · VM $(vm_uri)"
    else
      echo "no llegó a arrancar; revisa: $0 errors" >&2
      exit 1
    fi
    ;;

  status)
    if session_alive; then
      echo "screen: activa (sesión=$SESSION)"
      echo "attach: screen -x $SESSION  # sirve aunque ya figure Attached"
      echo "control: $0 reload | $0 restart"
    else
      echo "screen: no existe (sesión esperada=$SESSION)"
    fi
    pid="$(app_pid)"
    [ -n "$pid" ] && echo "app:    pid $pid" || echo "app:    no corre"
    uri="$(vm_uri)"
    [ -n "$uri" ] && echo "vm:     $uri" || echo "vm:     sin URI en el log"
    ;;

  reload|restart)
    key='r'; label='Reloaded'
    [ "$1" = "restart" ] && { key='R'; label='Restarted application in'; }
    gone="$(missing_asset)"
    [ -n "$gone" ] && start_over "$gone ya no existe"
    stuck='Could not update files on device'
    stuck_before=$(marker_count "$stuck")
    before=$(marker_count "$label")
    send_key "$key" || exit 1
    start=$(date +%s)
    while [ "$(marker_count "$label")" -le "$before" ]; do
      [ "$(marker_count "$stuck")" -gt "$stuck_before" ] &&
        start_over "Flutter no pudo copiar un archivo"
      if [ $(( $(date +%s) - start )) -ge 90 ]; then
        # "sin respuesta" no dice nada: la causa hay que nombrarla. Las tres
        # que existen se distinguen sin ambigüedad desde acá.
        echo "el reload no confirmó en 90 s. Causa:" >&2
        "$0" doctor >&2
        exit 1
      fi
      sleep 1
    done
    grep -a "$label" "$LOG" | tail -1
    ;;

  # Por qué no responde la sesión. Existe porque el 2026-07-31 un compilador
  # trabado se leyó como "el dueño tiene tomada la sesión" y se perdió una
  # ronda entera mirando el síntoma equivocado.
  doctor)
    session_alive || { echo "  · no hay sesión '$SESSION'. Usa: $0 start"; exit 0; }
    pid="$(app_pid)"
    [ -n "$pid" ] || echo "  · la app no corre aunque el screen existe: $0 stop && $0 start"

    # 1. ¿El log sigue vivo? screen escribe cada segundo mientras haya salida.
    if [ -f "$LOG" ]; then
      age=$(( $(date +%s) - $(stat -f %m "$LOG") ))
      if [ "$age" -gt 60 ]; then
        echo "  · el log lleva ${age}s sin crecer (última línea: $(tail -c 200 "$LOG" | tr -d '\r' | tail -1))"
      fi
    fi

    # 2. ¿Hay un reload colgado? Se reconoce por el log: la última línea quedó
    #    en el spinner y nunca llegó su "Reloaded".
    #
    #    Este diagnóstico es de SÓLO LECTURA a propósito. La primera versión
    #    pedía un `reloadSources` al VM service para "comprobar", y eso disparaba
    #    un segundo reload encima del que ya corría: los dos morían con
    #    "Error while starting Kernel isolate task" y el doctor reportaba
    #    trabado un compilador que él mismo acababa de trabar. **Nunca
    #    diagnostiques con una llamada que muta.**
    last="$(tail -c 400 "$LOG" 2>/dev/null | tr -d '\r' | tail -1)"
    case "$last" in
      *"Performing hot reload"*|*"Performing hot restart"*)
        echo "  · hay un reload EN CURSO o colgado (el log terminó en el spinner)."
        echo "    NO mandes otro: dos reloads simultáneos se matan entre sí."
        echo "    Espera, y si no avanza en ~2 min: $0 stop && $0 start" ;;
    esac

    uri="$(vm_uri)"
    if [ -n "$uri" ]; then
      # Sólo lectura: confirma que la app respira, sin tocar el compilador.
      if python3 - "$uri" <<'PY' >/dev/null 2>&1
import json, sys, urllib.request
uri = sys.argv[1].strip().rstrip('/')
with urllib.request.urlopen(f"{uri}/getVM", timeout=15) as response:
    json.load(response)['result']['isolates'][0]['id']
PY
      then
        echo "  · el VM service responde (la app está viva)"
      else
        echo "  · el VM service no responde: $0 stop && $0 start"
      fi
    fi

    # 3. ¿Hay alguien mirando? Informativo: NO impide recargar, y confundirlo
    #    con la causa fue justamente el error del 31/07.
    if screen -ls 2>/dev/null | tr -d '\r' | grep -q "\.${SESSION}[[:space:]].*Attached"; then
      echo "  · hay un 'screen -x $SESSION' abierto (informativo: no bloquea el reload)"
    fi
    ;;

  # 2026-12-03 · una excepción del websocket de realtime trae su URL entera,
  # con `apikey=<clave de la app>`, y `errors` la imprimía tal cual en el
  # transcript del agente. Es la clave pública del cliente, pero la regla es no
  # imprimir ninguna: se tapa aquí, en el único lugar que muestra el log.
  log)   tail -n "${2:-40}" "$LOG" | hide_keys ;;
  # 2026-12-13 · lo que la app imprime (`debugPrint`) no pasa por
  # `flutter attach`: la sesión la abre con `open --stdout`, y queda en
  # app.out. `log` no lo trae, y por eso se creyó que no llegaba a ninguna
  # parte. Mismo filtro de claves que `log`.
  out)
    if [ ! -f "$RUN_DIR/app.out" ]; then
      echo "no hay salida de la app en $RUN_DIR/app.out" >&2
      exit 1
    fi
    grep -a -- "${3:-}" "$RUN_DIR/app.out" | tail -n "${2:-40}" | hide_keys
    ;;
  errors)
    grep -aiE "Compiler message|^lib/.*(Error|error:)|EXCEPTION|Unhandled|overflowed" \
      "$LOG" 2>/dev/null | hide_keys | tail -n "${2:-20}"
    ;;

  stop)
    session_alive || { echo "no hay sesión '$SESSION'"; exit 0; }

    # 2026-08-01 · `stop` era sólo `screen -X quit`. Eso mata screen y deja
    # `login → flutter → frontend` colgando de init: dos árboles huérfanos
    # quemando CPU, y el `start` siguiente negándose por "app debug viva sin
    # sesión screen". El árbol se captura ANTES de cerrar screen, porque en
    # cuanto screen muere ya no hay forma de saber cuáles descendientes eran
    # suyos sin adivinar por patrón — que es justo lo que este script no hace.
    screen_pid="$(screen -ls 2>/dev/null | awk -v s="$SESSION" '
      $1 ~ ("\\." s "$") { split($1, a, "."); print a[1]; exit }')"

    # FALLA CERRADO. Si no se puede resolver la screen o su árbol, lo que NO se
    # puede hacer es cerrar screen igual y declarar «sin descendientes»: eso es
    # exactamente cómo se produjeron los huérfanos. Se aborta y se dice.
    if [ -z "$screen_pid" ]; then
      echo "no se pudo resolver el pid de la screen '$SESSION'." >&2
      echo "NO se cierra nada: cerrarla a ciegas dejaría su árbol huérfano." >&2
      exit 1
    fi

    owned_tree=""
    collect_tree() {
      local p="$1" c
      owned_tree="$owned_tree $p"
      for c in $(pgrep -P "$p" 2>/dev/null); do collect_tree "$c"; done
    }
    # TODOS los hijos directos, no el primero: `screen` puede tener más de una
    # ventana, y quedarse con `head -1` deja las demás fuera de la limpieza.
    for root in $(pgrep -P "$screen_pid" 2>/dev/null); do collect_tree "$root"; done

    if [ -z "${owned_tree// /}" ]; then
      echo "la screen '$SESSION' (pid $screen_pid) no declara descendientes." >&2
      echo "NO se cierra: sin árbol capturado no hay forma de limpiar." >&2
      exit 1
    fi

    # 1 · Salida grácil: `q` es como `flutter run` termina por sí mismo, y así
    #     cierra la app y libera el VM service en orden.
    screen -S "$SESSION" -p 0 -X stuff 'q' 2>/dev/null || true
    for _ in $(seq 1 20); do session_alive || break; sleep 1; done

    # 2 · Si no salió sola, se cierra screen y se termina SÓLO lo capturado
    #     arriba, hoja primero. Nunca por patrón, nunca a un pid ajeno.
    session_alive && { screen -S "$SESSION" -X quit 2>/dev/null || true; }
    for p in $(echo "$owned_tree" | tr ' ' '\n' | tail -r); do
      [ -n "$p" ] && kill -0 "$p" 2>/dev/null && kill "$p" 2>/dev/null || true
    done
    for _ in $(seq 1 10); do
      still=""
      for p in $owned_tree; do kill -0 "$p" 2>/dev/null && still="$still $p"; done
      [ -z "${still// /}" ] && break
      sleep 1
    done
    for p in $owned_tree; do
      kill -0 "$p" 2>/dev/null && kill -9 "$p" 2>/dev/null || true
    done

    # 3 · Se comprueba que no quede descendiente, y si queda **se dice**: un
    #     stop que miente es lo que produjo los huérfanos anteriores.
    leftovers=""
    for p in $owned_tree; do kill -0 "$p" 2>/dev/null && leftovers="$leftovers $p"; done
    if [ -n "${leftovers// /}" ]; then
      echo "sesión '$SESSION' cerrada, PERO quedaron vivos:$leftovers" >&2
      exit 1
    fi
    # 4 · La app se abre con `open` (ver el encabezado): no es descendiente de
    #     screen. `q` de `flutter attach` la termina; si sigue viva, se le pide
    #     salir por su bundle ID, como al cerrarla desde el Dock.
    if [ -n "$(app_pid)" ]; then
      osascript -e "tell application id \"$EXPECTED_DEBUG_BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
      for _ in $(seq 1 15); do [ -z "$(app_pid)" ] && break; sleep 1; done
    fi
    if [ -n "$(app_pid)" ]; then
      echo "sesión '$SESSION' cerrada, PERO la app de prueba sigue abierta (pid $(app_pid))" >&2
      exit 1
    fi
    echo "sesión '$SESSION' cerrada, sin descendientes vivos"
    ;;

  *)
    sed -n '2,20p' "$0"
    exit 1
    ;;
esac
