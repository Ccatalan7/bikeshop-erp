#!/usr/bin/env bash
# Instala (o reinstala) el vigilante de reportes como LaunchAgent del usuario:
# parte al iniciar sesión en el Mac y launchd lo levanta de nuevo si se cae.
#
#   bash scripts/reports/install_watcher.sh                 # instala y arranca
#   bash scripts/reports/install_watcher.sh --tenant <id>   # con más de un taller
#   bash scripts/reports/install_watcher.sh --remove        # lo saca
#
# El taller sale de la base y queda sólo en el plist de ~/Library/LaunchAgents:
# el repositorio es público y no lleva ids. Si hay un solo taller activo, es
# ése; si hay más (el 2026-12-04 había 8: el taller real y 7 creados solos al
# registrarse), se elige con --tenant y la base confirma que está activo.
# Procedimiento: docs/development/PROBLEM_REPORTS.md
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LABEL="com.vinabike.report-watcher"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/vinabike-report-watcher.log"
DOMAIN="gui/$(id -u)"

TENANT_ARG=""
if [[ "${1:-}" == "--tenant" ]]; then
  TENANT_ARG="${2:-}"
  if [[ ! "$TENANT_ARG" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
    echo "--tenant espera el id del taller (uuid en minúsculas)." >&2
    exit 1
  fi
fi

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

# Los talleres activos con su gente y sus trabajos: con --tenant, el elegido
# tiene que estar entre ellos; sin él, tiene que haber uno solo.
tenant_json="$("$REPO/scripts/db/query.sh" production --format json \
  --sql "select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.shop_name,
           'users', (select count(*) from public.user_profiles p where p.tenant_id = t.id),
           'jobs', (select count(*) from public.mechanic_jobs j where j.tenant_id = t.id))
           order by t.created_at), '[]'::jsonb) as shops
         from public.tenants t where t.is_active is true" 2>/dev/null)"
TENANT_ID="$(printf '%s' "$tenant_json" | TENANT_ARG="$TENANT_ARG" "$NODE_BIN" -e '
  let raw = ""; process.stdin.on("data", (c) => raw += c).on("end", () => {
    const shops = JSON.parse(raw.slice(raw.indexOf("[")))[0]?.shops ?? [];
    const wanted = process.env.TENANT_ARG;
    if (wanted) {
      if (!shops.some((shop) => shop.id === wanted)) {
        console.error("Ese id no es un taller activo."); process.exit(1);
      }
      console.log(wanted); return;
    }
    if (shops.length === 1) { console.log(shops[0].id); return; }
    console.error(`Talleres activos: ${shops.length}. Elige uno con --tenant <id>:`);
    for (const shop of shops) {
      console.error(`  ${shop.id}  ${shop.name}  (${shop.users} personas, ${shop.jobs} trabajos)`);
    }
    process.exit(1);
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
