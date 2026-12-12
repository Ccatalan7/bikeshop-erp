#!/usr/bin/env bash
# Qué puede hacer hoy esta máquina, sin escribir nada: la base, la API de
# Supabase (funciones, registros), GitHub, Flutter, las capturas y Chrome.
# Deja una línea por capacidad: OK, NO o «-» (no se probó), con lo que
# respondió. Se corre en una sesión de la nube para saber qué le falta, o en
# el Mac para comparar. docs/development/PROBLEM_REPORTS.md, «En la nube».
#
#   bash scripts/cloud/check_capabilities.sh            # ~15 s
#   bash scripts/cloud/check_capabilities.sh --flutter  # además instala Flutter
#                                                      # y saca una captura
#
# Nunca imprime una llave: en la nube no tiene ninguna (las pone el proxy);
# en el Mac la del CLI de Supabase va a curl por la entrada estándar.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
repo="Ccatalan7/bikeshop-erp"
ref="$(tr -d '[:space:]' <"$root/supabase/.temp/project-ref")"
cloud=false
[[ "${CLAUDE_CODE_REMOTE:-}" == true ]] && cloud=true
with_flutter=false
[[ "${1:-}" == --flutter ]] && with_flutter=true

line() { printf '%-30s %-3s %s\n' "$1" "$2" "$3"; }

# Código HTTP de un pedido a la Management API de Supabase. En la nube no se
# manda Authorization; en el Mac, la del CLI por la entrada estándar.
supabase_api() {
  local method="$1" path="$2" body="${3:-}" token=""
  if [[ "$cloud" != true ]]; then
    token="$(security find-generic-password -w -s "Supabase CLI" -a supabase 2>/dev/null || true)"
    case "$token" in go-keyring-base64:*) token="$(printf '%s' "${token#go-keyring-base64:}" | base64 -d)" ;; esac
  fi
  {
    printf 'url = "https://api.supabase.com/v1/projects/%s%s"\n' "$ref" "$path"
    [[ -n "$token" ]] && printf 'header = "Authorization: Bearer %s"\n' "$token"
  } | if [[ -n "$body" ]]; then
    curl -sS -o /dev/null -w '%{http_code}' --max-time 30 -X "$method" \
      -H 'Content-Type: application/json' --data "$body" -K - 2>/dev/null
  else
    curl -sS -o /dev/null -w '%{http_code}' --max-time 30 -X "$method" -K - 2>/dev/null
  fi
}

verdict() { [[ "$1" == 2?? ]] && echo OK || echo NO; }

echo "Máquina: $(uname -s) · nube: $cloud · $(date -u '+%Y-%m-%d %H:%M UTC')"

# La base, por el camino de siempre.
if out="$(bash "$root/scripts/db/query.sh" production --format csv --sql "select 1 as ok" 2>&1)" &&
  grep -q '^1' <<<"$out"; then
  line "Base (query.sh)" OK "lectura de producción"
else
  line "Base (query.sh)" NO "$(tail -1 <<<"$out")"
fi

code="$(supabase_api GET /functions)"
line "Funciones: listar" "$(verdict "$code")" "HTTP $code (permiso «Edge Functions»)"
code="$(supabase_api GET '/analytics/endpoints/logs?sql=select%201')"
line "Registros (logs)" "$(verdict "$code")" "HTTP $code (permiso «Logs»)"

if [[ "$cloud" == true ]]; then
  # ¿El proxy reemplaza un Authorization que trae el pedido? Si sí, un CLI
  # que exige su propia llave (supabase, gh) funciona con una de mentira.
  # Se arma al correr: escrita entera, GitHub la bloquea como llave real.
  placeholder="sbp_$(printf '0%.0s' {1..40})"
  code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 30 \
    -H "Authorization: Bearer $placeholder" \
    -H 'Content-Type: application/json' --data '{"query":"select 1"}' \
    "https://api.supabase.com/v1/projects/$ref/database/query" 2>/dev/null)"
  line "Proxy reemplaza la llave" "$(verdict "$code")" "HTTP $code con una llave de mentira"
else
  line "Proxy reemplaza la llave" - "sólo en la nube"
fi

# GitHub: ¿la API responde con la cuenta del dueño? (/user pide identidad)
code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 30 https://api.github.com/user 2>/dev/null)"
line "GitHub API con identidad" "$(verdict "$code")" "HTTP $code en /user sin llave propia"
if command -v gh >/dev/null 2>&1; then
  if out="$(gh api "repos/$repo/actions/workflows" --jq .total_count 2>&1)"; then
    line "gh: leer Actions" OK "$out flujos"
  else
    line "gh: leer Actions" NO "$(tail -1 <<<"$out")"
  fi
  if out="$(gh api "repos/$repo" --jq .permissions.push 2>&1)"; then
    line "gh: permiso de escritura" "$([[ "$out" == true ]] && echo OK || echo NO)" "push=$out"
  else
    line "gh: permiso de escritura" NO "$(tail -1 <<<"$out")"
  fi
else
  line "gh: leer Actions" NO "gh no está instalado"
fi
# Preparar una versión exige estar en main, y la sesión de la nube parte sin
# rama: se prueba en un worktree aparte de main, sin tocar el checkout.
limit="$(command -v timeout || command -v gtimeout || true)"
prep_dir="$root"
worktree=""
if [[ "$(git -C "$root" branch --show-current)" != main ]]; then
  git -C "$root" fetch -q origin main 2>/dev/null || true
  git -C "$root" show-ref --verify --quiet refs/heads/main ||
    git -C "$root" branch -q main origin/main 2>/dev/null || true
  worktree="$(mktemp -d "${TMPDIR:-/tmp}/capabilities-main.XXXXXX")/main"
  # The cloud restores a saved clone whose local main can be days old: the
  # worktree is moved forward to what GitHub has.
  if git -C "$root" worktree add -q "$worktree" main 2>/dev/null &&
    git -C "$worktree" merge -q --ff-only origin/main 2>/dev/null; then
    prep_dir="$worktree"
  else
    worktree=""
  fi
fi
# Un `gh` intermediario anota qué subcomando pide GraphQL, que GitHub no deja
# usar desde la nube: así un fallo dice cuál reemplazar por `gh api`.
shim="$(mktemp -d "${TMPDIR:-/tmp}/capabilities-gh.XXXXXX")"
real_gh="$(command -v gh || true)"
if [[ -n "$real_gh" ]]; then
  cat >"$shim/gh" <<SHIM
#!/usr/bin/env bash
GH_DEBUG=api "$real_gh" "\$@" 2> >(grep -q 'Request to https://api.github.com/graphql' && echo "gh \$(echo "\$*" | cut -c1-60)" >>"$shim/graphql.log"; cat >/dev/null)
SHIM
  chmod +x "$shim/gh"
fi
if out="$(cd "$prep_dir" && PATH="$shim:$PATH" ${limit:+$limit 120} node scripts/releases/release_version.mjs --prepare --macos 2>&1)" &&
  grep -q 'notes_base' <<<"$out"; then
  line "Versión: preparar (lectura)" OK "$(grep -o '"notes_base":"[0-9a-f]\{8\}' <<<"$out" | head -1) en main"
else
  line "Versión: preparar (lectura)" NO "$(tail -1 <<<"$out" | cut -c1-120)"
  [[ -s "$shim/graphql.log" ]] && line "  pide GraphQL" NO "$(sort -u "$shim/graphql.log" | tr '\n' ';')"
fi
rm -rf "$shim"
[[ -z "$worktree" ]] || git -C "$root" worktree remove --force "$worktree" >/dev/null 2>&1 || true

# El CLI de Supabase en la nube: se baja de GitHub y habla con la API por
# el proxy (scripts/cloud/supabase.sh, scripts/supabase_cli.sh).
if [[ "$cloud" == true ]]; then
  if out="$(bash "$root/scripts/cloud/supabase.sh" 2>&1)"; then
    line "CLI de Supabase" OK "$(tail -1 <<<"$out")"
    if out="$(bash "$root/scripts/supabase_cli.sh" functions list --project-ref "$ref" -o json 2>&1)"; then
      line "CLI: listar funciones" OK "$(node -e 'try{console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).length+" funciones")}catch{console.log("respondió")}' <<<"$out")"
    else
      line "CLI: listar funciones" NO "$(tail -1 <<<"$out" | cut -c1-120)"
    fi
  else
    line "CLI de Supabase" NO "$(tail -1 <<<"$out" | cut -c1-120)"
  fi
fi

for tool in gcloud supabase docker; do
  if command -v "$tool" >/dev/null 2>&1; then line "Comando $tool" OK "$(command -v "$tool")"; else line "Comando $tool" NO "no está"; fi
done
chrome="$(command -v google-chrome || command -v chromium || command -v chromium-browser || true)"
mac_chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[[ -z "$chrome" && -x "$mac_chrome" ]] && chrome="$mac_chrome"
if [[ -n "$chrome" ]]; then line "Chrome" OK "$("$chrome" --version 2>/dev/null | head -1)"; else line "Chrome" NO "no está"; fi
mono="$(fc-list 2>/dev/null | grep -iE 'DejaVu Sans Mono|Liberation Mono' | head -1 | cut -d: -f1)"
if [[ -z "$mono" && -f /System/Library/Fonts/SFNSMono.ttf ]]; then mono=/System/Library/Fonts/SFNSMono.ttf; fi
line "Letra mono para capturas" "$([[ -n "$mono" ]] && echo OK || echo NO)" "${mono:-ninguna (las cifras salen con Roboto)}"

if [[ "$with_flutter" == true ]]; then
  if [[ "$cloud" == true || "$(uname -s)" == Linux ]]; then
    bash "$root/scripts/cloud/flutter.sh" >/dev/null 2>&1 || true
  fi
  if [[ -x "$root/.fvm/flutter_sdk/bin/flutter" ]]; then
    line "Flutter" OK "$("$root/.fvm/flutter_sdk/bin/flutter" --version 2>/dev/null | head -1)"
    shots="$(mktemp -d "${TMPDIR:-/tmp}/capabilities-shots.XXXXXX")"
    bash "$root/scripts/dev/capture_widget.sh" test/widget/ocr_product_review_workspace_test.dart \
      --plain-name 'a new line whose product was already found offers it in place' \
      --out "$shots" >/dev/null 2>&1 || true
    png="$(ls "$shots"/*.png 2>/dev/null | head -1)"
    if [[ -n "$png" ]]; then
      line "Captura de un widget" OK "$png ($(wc -c <"$png" | tr -d ' ') bytes)"
    else
      line "Captura de un widget" NO "no salió el PNG (corre scripts/dev/capture_widget.sh a mano)"
    fi
  else
    line "Flutter" NO "no se pudo instalar"
  fi
else
  line "Flutter y captura" - "con --flutter"
fi
