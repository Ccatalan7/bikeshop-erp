#!/usr/bin/env bash
# El puente de WhatsApp (scripts/reports/whatsapp_bridge.mjs): prepararlo, correrlo y sacarlo.
#
#   bash scripts/reports/whatsapp_bridge.sh setup --tenant <id del taller> \
#     --reporter <cuenta del ERP de esa persona> --contact-jid <número>@s.whatsapp.net \
#     --name <cómo se llama> --until <fecha ISO en UTC, p. ej. 2026-12-06T02:59:00Z>
#   bash scripts/reports/whatsapp_bridge.sh run       # comando de fondo de una sesión de Claude Code
#   bash scripts/reports/whatsapp_bridge.sh remove
#
# `run` lo lanza una sesión de Claude Code como comando de fondo, no un
# LaunchAgent: macOS sólo deja leer los datos de otra app a quien tenga ese
# permiso. Medido el 2026-12-05: launchd y el Terminal de la app de Claude
# reciben «authorization denied»; la shell de una sesión de Claude Code lee,
# porque el permiso lo tiene la CLI (`claude.app`, que la app lanza
# desligada de sí misma). Dárselo a `node` lo abriría para cualquier script.
#
# El chat y la persona quedan en ~/.config/vinabike/whatsapp-bridge.env (0600),
# fuera del repositorio. Al llegar el plazo, o con `remove`, ese archivo, las
# fotos que copió, su estado y las transcripciones de sus sesiones van a la
# Papelera; el puente que corre lo nota y
# termina solo en menos de un minuto (nunca a mitad de una sesión).
# Procedimiento: docs/development/PROBLEM_REPORTS.md, «El puente de WhatsApp».

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SETUP_FILE="$HOME/.config/vinabike/whatsapp-bridge.env"
WA_DB="${VINABIKE_WHATSAPP_DB:-$HOME/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite}"
STATE_DIR="$REPO/.tmp/reports"

# El chat tiene que estar en el WhatsApp de este Mac, y este proceso tiene que poder leerlo.
check_chat() {
  local found
  if ! found="$(sqlite3 "file:$WA_DB?mode=ro" "select count(*) from ZWACHATSESSION where ZCONTACTJID = '$1'" 2>&1)"; then
    if [[ "$found" == *"authorization denied"* ]]; then
      echo "macOS no deja que este proceso lea WhatsApp: córrelo como comando de fondo de una sesión de Claude Code." >&2
    else
      echo "No pude leer WhatsApp: $found" >&2
    fi
    exit 1
  fi
  [[ "$found" == "1" ]] || { echo "Ese chat no está en el WhatsApp de este Mac." >&2; exit 1; }
}

remove_bridge() {
  local trash
  trash="$HOME/.Trash/limpieza-$(date +%Y-%m-%d)-puente-whatsapp-$(date +%H%M%S)"
  mkdir -p "$trash"
  if [[ -f "$SETUP_FILE" ]]; then mv "$SETUP_FILE" "$trash/"; fi
  if [[ -d "$STATE_DIR/whatsapp" ]]; then mv "$STATE_DIR/whatsapp" "$trash/fotos"; fi
  for file in whatsapp-bridge.json whatsapp-bridge.pid; do
    if [[ -f "$STATE_DIR/$file" ]]; then mv "$STATE_DIR/$file" "$trash/"; fi
  done
  # La transcripción de cada sesión trae el chat palabra por palabra; lo de un
  # reporte queda en su hilo del ERP (2026-12-05: dos se quedaron en
  # .tmp/reports/ después de que el puente se fue).
  local transcript
  for transcript in "$STATE_DIR"/whatsapp-*.jsonl; do
    if [[ -f "$transcript" ]]; then mv "$transcript" "$trash/"; fi
  done
  echo "Puente sacado. Lo que copió quedó en la Papelera ($trash)."
}

case "${1:-}" in
  setup)
    shift
    TENANT_ID="" REPORTER_ID="" CONTACT_JID="" NAME="" UNTIL=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --tenant) TENANT_ID="${2:-}"; shift 2 ;;
        --reporter) REPORTER_ID="${2:-}"; shift 2 ;;
        --contact-jid) CONTACT_JID="${2:-}"; shift 2 ;;
        --name) NAME="${2:-}"; shift 2 ;;
        --until) UNTIL="${2:-}"; shift 2 ;;
        *) echo "Opción desconocida: $1" >&2; exit 64 ;;
      esac
    done
    uuid='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    [[ "$TENANT_ID" =~ $uuid ]] || { echo "--tenant espera el id del taller." >&2; exit 64; }
    [[ "$REPORTER_ID" =~ $uuid ]] || { echo "--reporter espera la cuenta del ERP de esa persona." >&2; exit 64; }
    [[ "$CONTACT_JID" =~ ^[0-9]{6,15}@s\.whatsapp\.net$ ]] || { echo "--contact-jid espera <número>@s.whatsapp.net." >&2; exit 64; }
    [[ "$NAME" =~ ^[[:alpha:]][[:alpha:][:space:].-]{0,59}$ ]] || { echo "--name espera un nombre." >&2; exit 64; }
    [[ "$UNTIL" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?Z$ ]] || { echo "--until espera una fecha ISO en UTC." >&2; exit 64; }
    # La cuenta tiene que ser de ese taller: el reporte se le muestra a esa persona.
    member="$("$REPO/scripts/db/query.sh" production --format csv \
      --sql "select count(*) from public.user_profiles where tenant_id = '$TENANT_ID' and user_id = '$REPORTER_ID' and is_active" 2>/dev/null | tail -1)"
    [[ "$member" == "1" ]] || { echo "Esa cuenta no está activa en ese taller." >&2; exit 1; }
    check_chat "$CONTACT_JID"
    mkdir -p "$(dirname "$SETUP_FILE")"
    (
      umask 077
      {
        printf 'VINABIKE_REPORTS_TENANT_ID=%q\n' "$TENANT_ID"
        printf 'VINABIKE_WHATSAPP_REPORTER_ID=%q\n' "$REPORTER_ID"
        printf 'VINABIKE_WHATSAPP_CONTACT_JID=%q\n' "$CONTACT_JID"
        printf 'VINABIKE_WHATSAPP_NAME=%q\n' "$NAME"
        printf 'VINABIKE_WHATSAPP_UNTIL=%q\n' "$UNTIL"
      } >"$SETUP_FILE"
    )
    echo "Listo hasta $UNTIL. Para que mire: bash scripts/reports/whatsapp_bridge.sh run (comando de fondo de una sesión de Claude Code)."
    ;;
  run)
    [[ -f "$SETUP_FILE" ]] || { echo "Falta prepararlo: bash scripts/reports/whatsapp_bridge.sh setup …" >&2; exit 1; }
    set -a
    # shellcheck disable=SC1090
    . "$SETUP_FILE"
    set +a
    check_chat "$VINABIKE_WHATSAPP_CONTACT_JID"
    cd "$REPO"
    status=0
    # Con el entorno del vigilante (launchd), no con el de quien lo corre: una
    # sesión de Claude Code le heredaría unas 40 variables suyas (su id, su
    # socket, ANTHROPIC_BASE_URL) a las sesiones que lanza el puente. El
    # permiso de leer WhatsApp no viaja en el entorno: lo da quien lo lanzó.
    env -i HOME="$HOME" USER="$USER" LOGNAME="${LOGNAME:-$USER}" SHELL="${SHELL:-/bin/zsh}" \
      TMPDIR="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || echo /tmp/)" \
      PATH="$HOME/.local/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
      LANG=es_CL.UTF-8 LC_ALL=en_US.UTF-8 \
      VINABIKE_REPORTS_TENANT_ID="$VINABIKE_REPORTS_TENANT_ID" \
      VINABIKE_WHATSAPP_REPORTER_ID="$VINABIKE_WHATSAPP_REPORTER_ID" \
      VINABIKE_WHATSAPP_CONTACT_JID="$VINABIKE_WHATSAPP_CONTACT_JID" \
      VINABIKE_WHATSAPP_NAME="$VINABIKE_WHATSAPP_NAME" \
      VINABIKE_WHATSAPP_UNTIL="$VINABIKE_WHATSAPP_UNTIL" \
      VINABIKE_WHATSAPP_SETUP_FILE="$SETUP_FILE" \
      node scripts/reports/whatsapp_bridge.mjs || status=$?
    # Terminó el plazo (sale con 0 y su archivo sigue ahí): se limpia solo.
    if [[ $status -eq 0 && -f "$SETUP_FILE" ]]; then remove_bridge; fi
    exit "$status"
    ;;
  remove)
    remove_bridge
    ;;
  *)
    echo "Uso: whatsapp_bridge.sh setup … | run | remove" >&2
    exit 64
    ;;
esac
