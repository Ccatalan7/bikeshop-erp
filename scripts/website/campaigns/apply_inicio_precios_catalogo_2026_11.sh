#!/usr/bin/env bash
# The home carousel's prices read from the catalog: the eight prices typed by
# hand in 17 text and button layers become `{precio}` with the products they
# are read from («Precio del catálogo» in the layer's panel), so a price
# changed in the ERP changes on the home by itself.
# Editor-native data: each layer keeps its words, with `{precio}` where the
# price was, and names its products in `priceProductIds` (`priceMode` for a
# «desde»); the inspector reopens every one of them.
# See inicio_precios_catalogo_2026_11.md.
#
#   validate  reads production and says, layer by layer, what it holds
#   preview   writes the carousel as «apply» would leave it to the file named
#             next, and nothing to production: to draw the home with it first
#   apply     binds the layers that still carry the typed price
#   rollback  types the price back and unbinds them
#
# A patch by layer, not a replacement of the block: whatever else changed in
# the carousel since this was written stays as it is. A layer whose words no
# longer carry the price this file expects is left alone and named.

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
BLOCK_ID="0d155450-981e-4afd-8c74-c5bff74837b8"
MAP_JSON="$ROOT/scripts/website/campaigns/inicio_precios_catalogo_2026_11.map.json"
SITE="https://vinabike.cl/"

for command in jq md5 curl /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
[[ -f "$MAP_JSON" ]] || { printf 'The reviewed map is missing.\n' >&2; exit 66; }
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/inicio-precios.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

# The block as production holds it: its data and the md5 the database gives
# its text, which the write checks again inside its transaction.
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select md5(b.block_data::text) as md5, b.block_data
     from website_blocks b
    where b.id = '${BLOCK_ID}'::uuid and b.tenant_id = '${TENANT_ID}'::uuid
      and b.page_id = '${PAGE_ID}'::uuid and b.block_type = 'carousel'" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

# Reads the block, applies MODE to the layers of the map and writes the
# next block data (next.json), the md5 read (md5.txt) and what it did to
# each layer (report.txt). Exit 3: nothing to change. Exit 4: refused.
status=0
/usr/bin/python3 - "$MODE" "$MAP_JSON" "$work" <<'PY' || status=$?
import csv, json, sys

mode, map_path, work = sys.argv[1], sys.argv[2], sys.argv[3]
PLACEHOLDER = '{precio}'
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2 or rows[0] != ['md5', 'block_data']:
    sys.exit('The home carousel is not where it was reviewed.')
md5, block = rows[1][0], json.loads(rows[1][1])
plan = {entry['layer']: entry for entry in json.load(open(map_path, encoding='utf8'))['layers']}

def words_key(layer):
    return 'text' if layer.get('type') == 'text' else 'label'

seen, changed, report, odd = set(), 0, [], 0
for index, slide in enumerate(block.get('slides', [])):
    for layer in slide.get('elements', []):
        entry = plan.get(layer.get('id'))
        if entry is None:
            continue
        seen.add(layer['id'])
        key = words_key(layer)
        words = layer.get(key) or ''
        ids = layer.get('priceProductIds') or []
        bound = PLACEHOLDER in words and ids == entry['productIds'] \
            and (layer.get('priceMode') or 'sum') == entry.get('mode', 'sum')
        typed = entry['typed'] in words and PLACEHOLDER not in words and not ids
        state = 'del catálogo' if bound else 'escrito' if typed else 'OTRO'
        if state == 'OTRO':
            odd += 1
        shown = words.replace('\n', ' / ')
        if mode == 'apply' and typed:
            after = words.replace(entry['typed'], PLACEHOLDER)
        elif mode == 'rollback' and bound:
            after = words.replace(PLACEHOLDER, entry['typed'])
        else:
            report.append(f"  {state:<13} {layer['id']:<28} {shown}")
            continue
        for action in layer.get('actions') or []:
            if isinstance(action, dict):
                for name in ('label', 'text'):
                    if action.get(name) == words:
                        action[name] = after
        layer[key] = after
        if mode == 'apply':
            layer['priceProductIds'] = entry['productIds']
            if entry.get('mode', 'sum') != 'sum':
                layer['priceMode'] = entry['mode']
        else:
            layer.pop('priceProductIds', None)
            layer.pop('priceMode', None)
        changed += 1
        report.append(f"  {'CAMBIA':<13} {layer['id']:<28} {shown}  ->  {after.replace(chr(10), ' / ')}")

missing = sorted(set(plan) - seen)
for layer in missing:
    report.append(f"  {'NO ESTÁ':<13} {layer}")
open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
open(f'{work}/md5.txt', 'w', encoding='utf8').write(md5)
if mode == 'validate':
    sys.exit(0)
if odd or missing:
    # A layer someone rewrote, or one that is gone: say it and change none.
    sys.exit(4)
if changed == 0:
    sys.exit(3)
json.dump(block, open(f'{work}/next.json', 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
PY
printf 'El carrusel de la portada (md5 %s):\n' "$(cut -c1-8 "$work/md5.txt")"
cat "$work/report.txt"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada: hay capas que ya no están como se revisaron (OTRO o NO ESTÁ).\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0
if [[ -n "$PREVIEW_OUT" ]]; then
  # The page's blocks with the carousel as it would be left, as a block list
  # the store's engine can draw before anything is written.
  jq -c --arg id "$BLOCK_ID" \
    '[{id: $id, block_type: "carousel", block_data: ., is_visible: true, order_index: 0}]' \
    "$work/next.json" > "$PREVIEW_OUT"
  printf 'Sin escribir nada: el carrusel como quedaría está en %s\n' "$PREVIEW_OUT"
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  # The store must already draw `{precio}`: a server built before it would
  # print the placeholder to every visitor. The live server says which source
  # it was built from; it has to be this checkout's.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_CATALOG_PRICE:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    printf 'Si ya dibuja {precio} desde una publicación posterior: STOREFRONT_DRAWS_CATALOG_PRICE=yes.\n' >&2
    exit 65
  fi
fi

payload="$(cat "$work/next.json")"
[[ "$payload" != *'$precios$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
read_md5="$(cat "$work/md5.txt")"
[[ "$read_md5" =~ ^[a-f0-9]{32}$ ]] || { printf 'Unexpected md5.\n' >&2; exit 70; }

sql_file="$work/patch.sql"
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_next jsonb := \$precios\$${payload}\$precios\$::jsonb;
  v_rows integer;
begin
  -- The editor's own lock for this page's blocks (replace_page_blocks).
  perform pg_advisory_xact_lock(
    hashtextextended('website_page_blocks:${TENANT_ID}:${PAGE_ID}', 0));
  update website_blocks
     set block_data = v_next, updated_at = clock_timestamp()
   where id = '${BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'carousel'
     and md5(block_data::text) = '${read_md5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'The carousel changed after it was read: nothing written';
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
