#!/usr/bin/env bash
# The home's «Productos Destacados» becomes the showcase of the canvas
# «Vitrina del inicio» (2026-11-30): «Para tu próxima salida», one sliding
# row with three tabs (Lo más visto, Recién llegados, Bicicletas), mixed on
# every visit and moving by itself.
# Editor-native data: the keys the products block panel writes («Varias
# listas en pestañas», «Mezclar en cada visita», «Avanzar solo», «De borde a
# borde», Diseño carrusel, Mostrar marca, Máximo de productos, título y
# subtítulo); the panel reopens every one of them. See
# inicio_vitrina_2026_11.md.
#
#   validate  reads production and says, key by key, what the block holds
#   preview   writes the block as «apply» would leave it to the file named
#             next, and nothing to production: to draw the home with it first
#   apply     writes the keys of the plan that still hold what they held
#   rollback  writes them back as they were on 2026-11-30
#
# A patch of the keys the plan owns, not a replacement of the block: anything
# else changed in the block since stays. A key someone changed in the editor
# since it was read is left alone and named, and nothing is written.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT"

MODE="${1:-}"
PREVIEW_OUT=""
case "$MODE" in
  apply|rollback|validate) ;;
  preview)
    PREVIEW_OUT="${2:-}"
    [[ -n "$PREVIEW_OUT" ]] || { printf 'Usage: %s preview <out.json>\n' "$0" >&2; exit 64; }
    MODE="apply"
    ;;
  *)
    printf 'Usage: %s <apply|rollback|validate|preview out.json>\n' "$0" >&2
    exit 64
    ;;
esac

EXPECTED_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
PAGE_ID="99b789da-9b2b-44f3-b8d5-5c7bbaf7d5c4"
BLOCK_ID="5bb0b0de-7492-4e38-bdb5-c2b4a5380ea8"
PLAN_JSON="$ROOT/scripts/website/campaigns/inicio_vitrina_2026_11.plan.json"
SITE="https://vinabike.cl/"

for command in jq curl /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
[[ -f "$PLAN_JSON" ]] || { printf 'The reviewed plan is missing.\n' >&2; exit 66; }
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/inicio-vitrina.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

# The block as production holds it: its data and the md5 the database gives
# its text, which the write checks again inside its transaction.
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select md5(b.block_data::text) as md5, b.block_data
     from website_blocks b
    where b.id = '${BLOCK_ID}'::uuid and b.tenant_id = '${TENANT_ID}'::uuid
      and b.page_id = '${PAGE_ID}'::uuid and b.block_type = 'products'" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

# Reads the block, applies MODE to the keys of the plan and writes the next
# block data (next.json), the md5 read (md5.txt) and what it found for each
# key (report.txt). Exit 3: nothing to change. Exit 4: refused.
status=0
/usr/bin/python3 - "$MODE" "$PLAN_JSON" "$work" <<'PY' || status=$?
import csv, json, sys

mode, plan_path, work = sys.argv[1], sys.argv[2], sys.argv[3]
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2 or rows[0] != ['md5', 'block_data']:
    sys.exit('The home products block is not where it was reviewed.')
md5, block = rows[1][0], json.loads(rows[1][1])
plan = json.load(open(plan_path, encoding='utf8'))
before, after = plan['before'], plan['after']
target, source = (after, before) if mode == 'apply' else (before, after)

def shown(value):
    if value is None:
        return '(no está)'
    if isinstance(value, list):
        return ' | '.join(
            (tab.get('label') or tab.get('productSource', '?'))
            + (' · ' + tab['categoryId'][:8] if tab.get('categoryId') else '')
            for tab in value)
    return json.dumps(value, ensure_ascii=False)

report, odd, changed = [], 0, 0
for key in after:
    live = block.get(key)
    if live == after[key]:
        state = 'del lienzo'
    elif live == before[key]:
        state = 'como antes'
    else:
        state = 'OTRO'
        odd += 1
    if mode != 'validate' and live == source[key] and live != target[key]:
        changed += 1
        report.append(f"  {'CAMBIA':<11} {key:<12} {shown(live)}  ->  {shown(target[key])}")
        if target[key] is None:
            block.pop(key, None)
        else:
            block[key] = target[key]
    else:
        report.append(f"  {state:<11} {key:<12} {shown(live)}")

open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
open(f'{work}/md5.txt', 'w', encoding='utf8').write(md5)
if mode == 'validate':
    sys.exit(0)
if odd:
    # A key someone set to something else in the editor: say it, change none.
    sys.exit(4)
if changed == 0:
    sys.exit(3)
json.dump(block, open(f'{work}/next.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
PY
printf 'El bloque de productos del inicio (md5 %s):\n' "$(cut -c1-8 "$work/md5.txt")"
cat "$work/report.txt"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada: hay valores que alguien cambió en el editor (OTRO).\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0
if [[ -n "$PREVIEW_OUT" ]]; then
  # The block as it would be left, as a block list the store's engine can
  # draw before anything is written.
  jq -c --arg id "$BLOCK_ID" \
    '[{id: $id, block_type: "products", block_data: ., is_visible: true, order_index: 1}]' \
    "$work/next.json" > "$PREVIEW_OUT"
  printf 'Sin escribir nada: el bloque como quedaría está en %s\n' "$PREVIEW_OUT"
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  # The store must already draw tabs and the showcase: a server built before
  # them would show the block's own «Destacados» under the new title. The
  # live server says which source it was built from; it has to be this
  # checkout's.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_SHOWCASE:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    printf 'Si ya dibuja las pestañas desde una publicación posterior: STOREFRONT_DRAWS_SHOWCASE=yes.\n' >&2
    exit 65
  fi
fi

payload="$(cat "$work/next.json")"
[[ "$payload" != *'$vitrina$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
read_md5="$(cat "$work/md5.txt")"
[[ "$read_md5" =~ ^[a-f0-9]{32}$ ]] || { printf 'Unexpected md5.\n' >&2; exit 70; }

sql_file="$work/patch.sql"
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_next jsonb := \$vitrina\$${payload}\$vitrina\$::jsonb;
  v_rows integer;
begin
  -- The editor's own lock for this page's blocks (replace_page_blocks).
  perform pg_advisory_xact_lock(
    hashtextextended('website_page_blocks:${TENANT_ID}:${PAGE_ID}', 0));
  update website_blocks
     set block_data = v_next, updated_at = clock_timestamp()
   where id = '${BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'products'
     and md5(block_data::text) = '${read_md5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'The products block changed after it was read: nothing written';
  end if;
end
\$patch\$;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
# Not `exec`: it would skip the EXIT trap and leave the work folder in .tmp.
"$0" validate
