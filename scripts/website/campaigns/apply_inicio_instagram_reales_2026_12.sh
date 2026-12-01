#!/usr/bin/env bash
# The home's Instagram collage gives its first places to the real photos
# (2026-12-01). The owner, seeing the two promotions just made for Instagram
# in its two tall places: «dale prioridad a que se vean fotos reales… del
# taller… gente trabajando… esas historias… artificiales… está bien que
# salgan, pero no… en la primera capa». See inicio_instagram_2026_12.md.
#
# Editor-native: what the switches of each row of «Fotos de Instagram»
# write. The four pieces made in a design tool are marked «Es una gráfica»
# (`instagramItems.<id>.graphic`): the collage puts the publications of the
# profile first, then the stories, and these four last. The blue bike reel is
# marked «Destacada» (`featured`): «pon la de la bici azul al centro». Two
# reels that move to a wide strip get their framing there («Encuadre»): the
# table outside the shop with the faces in, the rider with his helmet.
#
#   validate  reads production and says what is marked
#   apply     marks them, keeping each one's framing, link and visibility
#   rollback  takes the marks off
#
# The write takes the editor's own lock for the page (replace_page_blocks)
# and checks, inside its transaction, that the photos' settings are as read.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT"

MODE="${1:-}"
case "$MODE" in
  apply|rollback|validate) ;;
  *)
    printf 'Usage: %s <apply|rollback|validate>\n' "$0" >&2
    exit 64
    ;;
esac

EXPECTED_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
PAGE_ID="99b789da-9b2b-44f3-b8d5-5c7bbaf7d5c4"
COLLAGE_ID="1a571a00-c011-4a6e-8000-202612010001"

for command in jq /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/inicio-reales.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

"$ROOT/scripts/db/query.sh" production --format csv --max-rows 0 --sql \
  "select coalesce(b.block_data->'instagramItems', '{}'::jsonb) as items
     from website_blocks b
    where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid
      and b.id = '${COLLAGE_ID}'::uuid and b.block_type = 'gallery'" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

status=0
/usr/bin/python3 - "$MODE" "$work" <<'PY' || status=$?
import csv, json, sys

mode, work = sys.argv[1], sys.argv[2]
# The two stories made for Instagram on 2026-11-29 (Navidad, Lo Vásquez) and
# the two product announcements of June (Novatec hub, Wake stems).
GRAPHICS = [
    'archive-2026-11-29-regalos',
    'archive-2026-11-29-lo-vasquez',
    '17856187716675164',
    '18092903222154642',
]
# The blue Pantani road bike reel of 2024-06-19.
FEATURED = ['17920732100923833']
# The table outside the shop (2025-01-01) and the rider (2024-12-16).
FRAMES = {'18043824740002477': 0.37, '17889598536148720': 0.12}

csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2 or rows[0] != ['items']:
    sys.exit('The collage is not on the home.')
items = json.loads(rows[1][0])
report = ['Gráficas:'] + [
    f"  {'sí' if items.get(i, {}).get('graphic') is True else 'no'}  {i}" for i in GRAPHICS
] + ['Destacadas:'] + [
    f"  {'sí' if items.get(i, {}).get('featured') is True else 'no'}  {i}" for i in FEATURED
] + ['Encuadres:'] + [
    f"  {i} focalPointY={items.get(i, {}).get('focalPointY')}" for i in FRAMES
]
open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
if mode == 'validate':
    sys.exit(0)
nxt = {key: dict(value) for key, value in items.items()}
for key, ids in (('graphic', GRAPHICS), ('featured', FEATURED)):
    for i in ids:
        entry = nxt.get(i, {})
        if mode == 'apply':
            entry = {**entry, key: True}
        else:
            entry = {k: v for k, v in entry.items() if k != key}
        if entry:
            nxt[i] = entry
        else:
            nxt.pop(i, None)
for i, focal_y in FRAMES.items():
    entry = dict(nxt.get(i, {}))
    if mode == 'apply':
        entry['focalPointY'] = focal_y
    else:
        entry.pop('focalPointY', None)
    if entry:
        nxt[i] = entry
    else:
        nxt.pop(i, None)
if nxt == items:
    sys.exit(3)
json.dump(items, open(f'{work}/old.json', 'w', encoding='utf8'), ensure_ascii=False)
json.dump(nxt, open(f'{work}/next.json', 'w', encoding='utf8'), ensure_ascii=False)
PY
cat "$work/report.txt"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0

old="$(jq -c . "$work/old.json")"
next="$(jq -c . "$work/next.json")"
[[ "$old$next" != *'$items$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }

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
  update website_blocks
     set block_data = jsonb_set(block_data, '{instagramItems}', \$items\$${next}\$items\$::jsonb, true),
         updated_at = clock_timestamp()
   where id = '${COLLAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'gallery'
     and coalesce(block_data->'instagramItems', '{}'::jsonb) = \$items\$${old}\$items\$::jsonb;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The photos changed after they were read: nothing written'; end if;
end
\$change\$;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
# Not `exec`: it would skip the EXIT trap and leave the work folder in .tmp.
"$0" validate
