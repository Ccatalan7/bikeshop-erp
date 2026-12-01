#!/usr/bin/env bash
# The home's mid-page video («Vive la Aventura») gives its place to the
# collage of the shop's Instagram (2026-12-01): «En vez de ese video…
# un collage… conectado a Instagram», approved by the owner in the canvas
# «Portada con Instagram» and built in the editor as the gallery's «Collage»
# with «Lo último de Instagram». See inicio_instagram_2026_12.md.
#
# Editor-native: a «Galería» block whose every key has its control in the
# panel (Diseño «Collage», Fotos «Lo último de Instagram», the texts and the
# button, «De borde a borde», and «Fotos de Instagram»: what is hidden, each
# framing and the two links), placed where the video was; the video is
# hidden, not deleted, so «Mostrar» brings it back from the editor.
#
#   validate  reads production and says where the video and the collage are
#   preview   writes the home's blocks as «apply» would leave them to the
#             file named next, and nothing to production
#   apply     adds the collage where the video is and hides the video
#   rollback  deletes the collage and shows the video again where it was
#
# The write takes the editor's own lock for the page (replace_page_blocks)
# and checks, inside its transaction, that the blocks are as they were read.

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
    ;;
  *)
    printf 'Usage: %s <apply|rollback|validate|preview out.json>\n' "$0" >&2
    exit 64
    ;;
esac

EXPECTED_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
PAGE_ID="99b789da-9b2b-44f3-b8d5-5c7bbaf7d5c4"
VIDEO_ID="15b81012-7f72-4250-bc49-728c582e99b6"
REVIEWS_ID="5148a804-15aa-4db4-a281-8da4256bf179"
COLLAGE_ID="1a571a00-c011-4a6e-8000-202612010001"
PLAN_JSON="$ROOT/scripts/website/campaigns/inicio_instagram_2026_12.plan.json"
SITE="https://vinabike.cl/"

for command in jq curl /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
[[ -f "$PLAN_JSON" ]] || { printf 'The reviewed plan is missing.\n' >&2; exit 66; }
jq -e '.layout == "collage" and .source == "instagram"' "$PLAN_JSON" >/dev/null || {
  printf 'The plan is not the reviewed collage.\n' >&2
  exit 66
}
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/inicio-instagram.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

# The home's blocks as production holds them, in order.
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 0 --sql \
  "select coalesce(json_agg(json_build_object(
            'id', b.id, 'block_type', b.block_type, 'order_index', b.order_index,
            'is_visible', b.is_visible, 'block_data', b.block_data)
          order by b.order_index, b.id), '[]') as blocks
     from website_blocks b
    where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

status=0
/usr/bin/python3 - "$MODE" "$work" "$VIDEO_ID" "$REVIEWS_ID" "$COLLAGE_ID" "$PLAN_JSON" <<'PY' || status=$?
import csv, json, sys

mode, work, video_id, reviews_id, collage_id, plan_path = sys.argv[1:7]
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2 or rows[0] != ['blocks']:
    sys.exit('The home could not be read.')
blocks = json.loads(rows[1][0])
by_id = {block['id']: block for block in blocks}
video, reviews, collage = by_id.get(video_id), by_id.get(reviews_id), by_id.get(collage_id)
plan = json.load(open(plan_path, encoding='utf8'))

def line(block):
    return (f"  {block['order_index']:>2}  {block['block_type']:<14}"
            f"{'visible' if block['is_visible'] else 'oculto':<9}{block['id'][:8]}")

report = ['El inicio en producción:'] + [line(block) for block in blocks]
open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
if video is None or reviews is None:
    sys.exit('The video or the reviews block is not where it was reviewed.')

state = {
    'before': collage is None and video['is_visible'] and video['order_index'] == 4
              and reviews['order_index'] == 5,
    'after': collage is not None and collage['order_index'] == 4 and not video['is_visible']
             and video['order_index'] == 5 and reviews['order_index'] == 6,
}
open(f'{work}/state.txt', 'w').write('after' if state['after'] else 'before' if state['before'] else 'other')
if mode == 'validate':
    sys.exit(0)
if mode in ('apply', 'preview'):
    if state['after']:
        sys.exit(3)
    if not state['before']:
        sys.exit(4)
    nxt = []
    for block in blocks:
        if block['id'] == video_id:
            nxt.append({**block, 'is_visible': False, 'order_index': 5})
            nxt.append({'id': collage_id, 'block_type': 'gallery', 'order_index': 4,
                        'is_visible': True, 'block_data': plan})
        elif block['id'] == reviews_id:
            nxt.append({**block, 'order_index': 6})
        else:
            nxt.append(block)
    json.dump(sorted(nxt, key=lambda b: b['order_index']),
              open(f'{work}/next.json', 'w', encoding='utf8'), ensure_ascii=False)
    sys.exit(0)
# rollback
if state['before']:
    sys.exit(3)
if not state['after']:
    sys.exit(4)
sys.exit(0)
PY
cat "$work/report.txt"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada: el inicio no está como se revisó (alguien lo cambió en el editor).\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
if [[ "$MODE" == "validate" ]]; then
  printf 'Estado: %s\n' "$(cat "$work/state.txt")"
  exit 0
fi
if [[ "$MODE" == "preview" ]]; then
  cp "$work/next.json" "$PREVIEW_OUT"
  printf 'Sin escribir nada: los bloques como quedarían están en %s\n' "$PREVIEW_OUT"
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  # The store must already draw collages: a server built before them would
  # draw this gallery as an empty mosaic. The live server says which source
  # it was built from; it has to be this checkout's.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_COLLAGE:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    exit 65
  fi
  payload="$(jq -c . "$PLAN_JSON")"
  [[ "$payload" != *'$collage$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
  change="$(cat <<SQL
  insert into website_blocks (id, tenant_id, page_id, block_type, block_data, is_visible, order_index)
  values ('${COLLAGE_ID}'::uuid, '${TENANT_ID}'::uuid, '${PAGE_ID}'::uuid, 'gallery',
          \$collage\$${payload}\$collage\$::jsonb, true, 4);
  update website_blocks set order_index = 6, updated_at = clock_timestamp()
   where id = '${REVIEWS_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid and order_index = 5;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The reviews changed after they were read: nothing written'; end if;
  update website_blocks set is_visible = false, order_index = 5, updated_at = clock_timestamp()
   where id = '${VIDEO_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and order_index = 4 and is_visible;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The video changed after it was read: nothing written'; end if;
SQL
)"
else
  change="$(cat <<SQL
  delete from website_blocks
   where id = '${COLLAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'gallery';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The collage is not where it was: nothing written'; end if;
  update website_blocks set is_visible = true, order_index = 4, updated_at = clock_timestamp()
   where id = '${VIDEO_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid and order_index = 5;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The video changed: nothing written'; end if;
  update website_blocks set order_index = 5, updated_at = clock_timestamp()
   where id = '${REVIEWS_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid and order_index = 6;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The reviews changed: nothing written'; end if;
SQL
)"
fi

sql_file="$work/change.sql"
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$change\$
declare
  v_rows integer;
begin
  -- The editor's own lock for this page's blocks (replace_page_blocks).
  perform pg_advisory_xact_lock(
    hashtextextended('website_page_blocks:${TENANT_ID}:${PAGE_ID}', 0));
${change}
end
\$change\$;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
# Not `exec`: it would skip the EXIT trap and leave the work folder in .tmp.
"$0" validate
