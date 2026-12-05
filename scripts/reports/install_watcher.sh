#!/usr/bin/env bash
# Instala (o reinstala) el vigilante de reportes como LaunchAgent del usuario:
# parte al iniciar sesión en el Mac y launchd lo levanta de nuevo si se cae.
#
#   bash scripts/reports/install_watcher.sh            # instala y arranca
#   bash scripts/reports/install_watcher.sh --remove   # lo saca
#
# El taller sale de la base (el único taller activo) y queda sólo en el plist
# de ~/Library/LaunchAgents: el repositorio es público y no lleva ids.
# Procedimiento: docs/development/PROBLEM_REPORTS.md
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LABEL="com.vinabike.report-watcher"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/vinabike-report-watcher.log"
DOMAIN="gui/$(id -u)"

if [[ "${1:-}" == "--remove" ]]; then
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  if [[ -f "$PLIST" ]]; then
    mkdir -p "$HOME/.Trash/limpieza-$(date +%Y-%m-%d)"
    mv "$PLIST" "$HOME/.Trash/limpieza-$(date +%Y-%m-%d)/"
  fi
  echo "Vigilante de reportes sacado."
  exit 0
fi

NODE_BIN="$(command -v node || true)"
[[ -n "$NODE_BIN" ]] || { echo "No encuentro node." >&2; exit 1; }

tenant_json="$("$REPO/scripts/db/query.sh" production --format json \
  --sql "select coalesce(jsonb_agg(id), '[]'::jsonb) as ids from public.tenants where is_active is true" 2>/dev/null)"
TENANT_ID="$(printf '%s' "$tenant_json" | "$NODE_BIN" -e '
  let raw = ""; process.stdin.on("data", (c) => raw += c).on("end", () => {
    const ids = JSON.parse(raw.slice(raw.indexOf("[")))[0]?.ids ?? [];
    if (ids.length !== 1) { console.error(`Talleres activos: ${ids.length}; se esperaba uno.`); process.exit(1); }
    console.log(ids[0]);
  });')"

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat >"$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$NODE_BIN</string>
    <string>$REPO/scripts/reports/watcher.mjs</string>
  </array>
  <key>WorkingDirectory</key><string>$REPO</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>VINABIKE_REPORTS_TENANT_ID</key><string>$TENANT_ID</string>
    <key>PATH</key><string>$HOME/.local/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>LANG</key><string>es_CL.UTF-8</string>
    <key>LC_ALL</key><string>en_US.UTF-8</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
sleep 3
echo "Vigilante de reportes instalado. Bitácora: $LOG"
tail -5 "$LOG" 2>/dev/null || true
