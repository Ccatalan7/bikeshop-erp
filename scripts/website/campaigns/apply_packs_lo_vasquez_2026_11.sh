#!/usr/bin/env bash
# «Packs Lo Vásquez»: the page /pagina/packs-lo-vasquez and the links that
# lead to it, as editor data. See packs_lo_vasquez_2026_11.md.
#
#   validate        reads production and says what each place holds
#   items           creates the three packs in the catalog (M017, M018,
#                   M019) when absent: packs_lo_vasquez_2026_11.items.sql
#   preview <dir>   writes to <dir> the page, the home carousel and the
#                   guide's blocks as «apply» would leave them, and nothing
#                   to production: to draw them with the store's engine first
#   apply           creates the page with its three Canvas blocks and points
#                   the home's slide, the guide's carousel (the packs slide
#                   in place of the brakes one, first) and the guide's
#                   «En el taller» section to it
#   rollback        unpublishes the page, puts the home's link, the guide's
#                   slides (in their order) and its section back as they
#                   were, and takes the three packs off the site
#
# Each place is compared with what it held when this was reviewed and with
# what this leaves: one that is neither (someone edited it since) stops the
# whole run, and nothing is written.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT"

MODE="${1:-}"
PREVIEW_DIR=""
case "$MODE" in
  apply|rollback|validate|items) ;;
  preview)
    PREVIEW_DIR="${2:-}"
    [[ -n "$PREVIEW_DIR" && -d "$PREVIEW_DIR" ]] || {
      printf 'Usage: %s preview <existing dir>\n' "$0" >&2
      exit 64
    }
    ;;
  *)
    printf 'Usage: %s <validate|items|preview dir|apply|rollback>\n' "$0" >&2
    exit 64
    ;;
esac

EXPECTED_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
PAGE_ID="8359e2ae-f3c2-487f-90e8-ccdc77062384"
HOME_PAGE_ID="99b789da-9b2b-44f3-b8d5-5c7bbaf7d5c4"
HOME_BLOCK_ID="0d155450-981e-4afd-8c74-c5bff74837b8"
GUIDE_PAGE_ID="d1de5adb-0151-4da7-bea8-62c1103cd59b"
GUIDE_CAROUSEL_ID="26d5fbc6-46c7-4250-8cb7-5ff29d50c50a"
GUIDE_PRODUCTS_ID="1e847cf8-65da-4df4-8296-83bcc395a5c1"
PACK_IDS="'385df36a-5295-4e91-91da-3a7b73195169','0abd6ce9-3d65-4834-97b1-b51d2a7a928f','eda737ca-84a0-43a9-9dc1-2e2a1e4099f4'"
CAMPAIGN="$ROOT/scripts/website/campaigns"
PAGE_JSON="$CAMPAIGN/packs_lo_vasquez_2026_11.page.json"
LINKS_JSON="$CAMPAIGN/packs_lo_vasquez_2026_11.links.json"
ITEMS_SQL="$CAMPAIGN/packs_lo_vasquez_2026_11.items.sql"
ASSETS_DIR="$ROOT/assets/images/campaigns/packs-lo-vasquez-2026-11"
STORAGE_BUCKET="vinabike-assets"
STORAGE_PREFIX="website-images/packs-lo-vasquez-2026-11-"
SITE="https://vinabike.cl/"

for command in jq md5 curl /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
for file in "$PAGE_JSON" "$LINKS_JSON" "$ITEMS_SQL" "$CAMPAIGN/guia_lo_vasquez_carrusel_2026_11.block.json"; do
  [[ -f "$file" ]] || { printf 'The reviewed file is missing: %s\n' "$file" >&2; exit 66; }
done
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

if [[ "$MODE" == "items" ]]; then
  VINABIKE_DB_WRITE_CONFIRM=production \
    "$ROOT/scripts/db/query.sh" production --file "$ITEMS_SQL" --write --format table
  exec "$0" validate
fi

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/packs-lo-vasquez.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

# What production holds of every place this touches, in one read: the page
# and its blocks, the home carousel, the guide's carousel and its «En el
# taller» section (data and the md5 the write checks again), and the packs.
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select
     (select to_jsonb(p) from website_pages p
       where p.tenant_id = '${TENANT_ID}'::uuid
         and (p.id = '${PAGE_ID}'::uuid or p.slug = 'packs-lo-vasquez')
       limit 1) as page,
     (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'block_type', b.block_type,
               'block_data', b.block_data, 'is_visible', b.is_visible,
               'order_index', b.order_index) order by b.order_index, b.id), '[]'::jsonb)
        from website_blocks b
       where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid) as page_blocks,
     (select jsonb_build_object('md5', md5(b.block_data::text), 'data', b.block_data)
        from website_blocks b
       where b.id = '${HOME_BLOCK_ID}'::uuid and b.tenant_id = '${TENANT_ID}'::uuid
         and b.page_id = '${HOME_PAGE_ID}'::uuid and b.block_type = 'carousel') as home,
     (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'block_type', b.block_type,
               'block_data', b.block_data, 'is_visible', b.is_visible,
               'order_index', b.order_index, 'md5', md5(b.block_data::text))
               order by b.order_index, b.id), '[]'::jsonb)
        from website_blocks b
       where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${GUIDE_PAGE_ID}'::uuid) as guide,
     (select coalesce(jsonb_agg(jsonb_build_object('sku', p.sku, 'price', p.price,
               'mode', p.website_price_mode, 'public', p.is_published and p.show_on_website)
               order by p.sku), '[]'::jsonb)
        from products p
       where p.tenant_id = '${TENANT_ID}'::uuid and p.id in (${PACK_IDS})) as packs" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

# Compares each place with the reviewed «before» and «after», reports it and
# writes what MODE leaves (next.json) and the md5 each write checks.
# Exit 3: nothing to change. Exit 4: a place is neither: refused.
status=0
/usr/bin/python3 - "$MODE" "$PAGE_JSON" "$LINKS_JSON" "$work" "$PREVIEW_DIR" \
  "$HOME_BLOCK_ID" "$GUIDE_CAROUSEL_ID" "$GUIDE_PRODUCTS_ID" <<'PY' || status=$?
import copy, csv, json, sys

mode, page_path, links_path, work, preview_dir, home_id, carousel_id, products_id = sys.argv[1:9]
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2:
    sys.exit('Unexpected read.')
live = dict(zip(rows[0], rows[1]))
load = lambda raw: json.loads(raw) if raw else None
saved_page, saved_blocks = load(live['page']), load(live['page_blocks'])
home, guide, packs = load(live['home']), load(live['guide']), load(live['packs'])
reviewed = json.load(open(page_path, encoding='utf8'))
links = json.load(open(links_path, encoding='utf8'))
# The guide's slides as they were reviewed (the guide's own block file): the
# packs slide takes the place of the third one (brakes) and goes to
# `position` (first: «haz que la de los packs sea la primera», 2026-11-29).
guide_file = links_path.rsplit('/', 1)[0] + '/' + links['guide_slide']['before_from']
slides_before = json.load(open(guide_file, encoding='utf8'))['block_data']['slides']
index = links['guide_slide']['index']
position = links['guide_slide'].get('position', index)
packs_slide = links['guide_slide']['after']
others = [s for i, s in enumerate(slides_before) if i != index]
slides_after = others[:position] + [packs_slide] + others[position:]
report, odd = [], 0

def show(place, state, words=''):
    global odd
    if state == 'OTRO':
        odd += 1
    report.append(f'  {state:<12} {place:<34} {words}')

# The packs.
for pack in packs:
    show(f"pack {pack['sku']}", 'público' if pack['public'] else 'oculto',
         f"${int(float(pack['price'])):,}".replace(',', '.') + (' desde' if pack['mode'] == 'from' else ''))
if len(packs) != 3:
    show('packs del catálogo', 'OTRO', f'{len(packs)} de 3: corre «items» primero')

# The page.
want_blocks = [{k: b[k] for k in ('id', 'block_type', 'block_data', 'is_visible', 'order_index')}
               for b in reviewed['blocks']]
if saved_page is None:
    page_state = 'ausente'
elif saved_page['id'] == reviewed['page']['id'] and saved_blocks == want_blocks:
    page_state = 'publicada' if saved_page['is_published'] else 'oculta'
else:
    page_state = 'OTRO'
show('página /pagina/packs-lo-vasquez', page_state, f"{len(saved_blocks or [])} bloques")

# The home: the slide's link on desktop, and the same on a phone.
home_data = home['data'] if home else None
def home_layers(data):
    found = {}
    for si, slide in enumerate((data or {}).get('slides', [])):
        for li, layer in enumerate(slide.get('elements', [])):
            if layer.get('id') in ('lovasquez_d_enlace', 'lovasquez_m_enlace', links['home']['phone_after']):
                found[layer['id']] = (si, li, layer)
    return found
layers = home_layers(home_data)
desk = layers.get('lovasquez_d_enlace', (None, None, None))[2]
phone = layers.get('lovasquez_m_enlace', (None, None, None))[2]
if desk == links['home']['before'] and phone is None:
    home_state = 'antes'
elif desk == links['home']['after'] and phone == links['home']['phone']:
    home_state = 'después'
else:
    home_state = 'OTRO'
show('inicio: enlace de la diapositiva', home_state, (desk or {}).get('label', 'no está'))

# The guide: its third slide and its «En el taller» section.
by_id = {b['id']: b for b in guide}
carousel, section = by_id.get(carousel_id), by_id.get(products_id)
slides = (carousel or {}).get('block_data', {}).get('slides', [])
if slides == slides_before:
    slide_state = 'antes'
elif slides == slides_after:
    slide_state = 'después'
elif packs_slide in slides and [s for s in slides if s != packs_slide] == others:
    # The packs slide in, at another place: apply and rollback both move it.
    slide_state = 'otro orden'
else:
    slide_state = 'OTRO'
show('guía: diapositivas', slide_state, ' · '.join(s.get('title', '?') for s in slides) or 'no está')
keys = links['guide_products']['before'].keys()
held = {k: (section or {}).get('block_data', {}).get(k) for k in keys}
section_state = ('antes' if held == links['guide_products']['before'] else
                 'después' if held == links['guide_products']['after'] else 'OTRO')
show('guía: sección «En el taller»', section_state, held.get('viewAllText') or 'sin enlace')

open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
if mode == 'validate':
    sys.exit(0)
if odd:
    sys.exit(4)

forward = mode in ('apply', 'preview')
plan = {'page': None, 'home': None, 'carousel': None, 'section': None, 'packs': None}
if forward:
    if page_state == 'ausente':
        plan['page'] = 'create'
    elif page_state == 'oculta':
        plan['page'] = 'publish'
else:
    if page_state == 'publicada':
        plan['page'] = 'hide'
    if any(p['public'] for p in packs):
        plan['packs'] = 'hide'

# The home carousel as MODE leaves it.
if (forward and home_state == 'antes') or (not forward and home_state == 'después'):
    data = copy.deepcopy(home_data)
    si, li, _ = home_layers(data)['lovasquez_d_enlace']
    elements = data['slides'][si]['elements']
    elements[li] = copy.deepcopy(links['home']['after' if forward else 'before'])
    if forward:
        _, after_index, _ = home_layers(data)[links['home']['phone_after']]
        elements.insert(after_index + 1, copy.deepcopy(links['home']['phone']))
    else:
        data['slides'][si]['elements'] = [e for e in elements if e.get('id') != 'lovasquez_m_enlace']
    plan['home'] = data
if (forward and slide_state in ('antes', 'otro orden')) or (not forward and slide_state in ('después', 'otro orden')):
    data = copy.deepcopy(carousel['block_data'])
    data['slides'] = copy.deepcopy(slides_after if forward else slides_before)
    plan['carousel'] = data
if (forward and section_state == 'antes') or (not forward and section_state == 'después'):
    data = copy.deepcopy(section['block_data'])
    data.update(copy.deepcopy(links['guide_products']['after' if forward else 'before']))
    plan['section'] = data

if not any(plan.values()):
    sys.exit(3)
compact = lambda value: json.dumps(value, ensure_ascii=False, separators=(',', ':'))
json.dump({'plan': {k: (v if isinstance(v, str) or v is None else 'write') for k, v in plan.items()},
           'home_md5': home['md5'] if home else None,
           'carousel_md5': (carousel or {}).get('md5'),
           'section_md5': (section or {}).get('md5')},
          open(f'{work}/plan.json', 'w', encoding='utf8'))
for name in ('home', 'carousel', 'section'):
    if isinstance(plan[name], dict):
        open(f'{work}/{name}.json', 'w', encoding='utf8').write(compact(plan[name]))
if mode == 'preview':
    page = copy.deepcopy(reviewed)
    json.dump(page, open(f'{preview_dir}/pagina.json', 'w', encoding='utf8'), ensure_ascii=False)
    json.dump([{'id': home_id, 'block_type': 'carousel', 'block_data': plan['home'] or home_data,
                'is_visible': True, 'order_index': 0}],
              open(f'{preview_dir}/inicio.json', 'w', encoding='utf8'), ensure_ascii=False)
    drawn = []
    for b in guide:
        data = b['block_data']
        if b['id'] == carousel_id and isinstance(plan['carousel'], dict):
            data = plan['carousel']
        if b['id'] == products_id and isinstance(plan['section'], dict):
            data = plan['section']
        drawn.append({k: b[k] for k in ('id', 'block_type', 'is_visible', 'order_index')} | {'block_data': data})
    json.dump(drawn, open(f'{preview_dir}/guia.json', 'w', encoding='utf8'), ensure_ascii=False)
PY
printf 'Packs Lo Vásquez en producción:\n'
cat "$work/report.txt"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada: hay lugares que ya no están como se revisaron (OTRO).\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0
if [[ "$MODE" == "preview" ]]; then
  printf 'Sin escribir nada: pagina.json, inicio.json y guia.json están en %s\n' "$PREVIEW_DIR"
  exit 0
fi

plan() { jq -r ".plan.$1 // empty" "$work/plan.json"; }
if [[ "$MODE" == "apply" ]]; then
  # The store must already draw `{precio}`: a server built before it would
  # print the placeholder to every visitor.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_CATALOG_PRICE:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    printf 'Si ya dibuja {precio} desde una publicación posterior: STOREFRONT_DRAWS_CATALOG_PRICE=yes.\n' >&2
    exit 65
  fi
  # Every image the page and the links name is one of the reviewed files,
  # in the media picker's bucket with the same bytes.
  values=""
  for asset in "$ASSETS_DIR"/*; do
    name="$(basename "$asset")"
    [[ "$name" =~ ^[a-z0-9.-]+$ ]] || { printf 'Unexpected image name: %s\n' "$name" >&2; exit 65; }
    values+="('${STORAGE_PREFIX}${name}','$(md5 -q "$asset")'),"
  done
  different="$("$ROOT/scripts/db/query.sh" production --format csv --sql \
    "with reviewed(name, md5) as (values ${values%,})
     select count(*) from reviewed r
       left join storage.objects o on o.bucket_id = '${STORAGE_BUCKET}' and o.name = r.name
      where o.id is null or trim(both '\"' from o.metadata->>'eTag') <> r.md5" | tail -n 1 | tr -d '[:space:]"')"
  [[ "$different" == "0" ]] || {
    printf 'No se aplica: %s imágenes revisadas faltan en el almacenamiento o son distintas.\n' "$different" >&2
    exit 65
  }
  while IFS= read -r url; do
    file="${url##*/${STORAGE_PREFIX}}"
    [[ "$file" != "$url" && -f "$ASSETS_DIR/$file" ]] || {
      printf 'No se aplica: se nombra una imagen fuera de las revisadas: %s\n' "$url" >&2
      exit 65
    }
  done < <(cat "$PAGE_JSON" "$LINKS_JSON" | grep -o "https://[^\"]*/${STORAGE_PREFIX}[^\"]*" | sort -u)
fi

quote_tag() {
  # A dollar-quoting tag none of the payloads holds.
  for payload in "$work"/*.json "$PAGE_JSON"; do
    [[ "$(cat "$payload")" != *'$packs_json$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
  done
}
quote_tag
lit() { printf '$packs_json$%s$packs_json$::jsonb' "$(cat "$1")"; }
page_row="$(jq -c '.page' "$PAGE_JSON")"
page_blocks="$(jq -c '.blocks' "$PAGE_JSON")"
printf '%s' "$page_row" > "$work/page_row.json"
printf '%s' "$page_blocks" > "$work/page_blocks.json"

sql_file="$work/patch.sql"
{
  printf 'begin;\nset local lock_timeout = %s;\nset local statement_timeout = %s;\n\n' "'3s'" "'30s'"
  printf 'do $patch$\ndeclare\n  v_rows integer;\n'
  printf '  v_page jsonb := %s;\n' "$(lit "$work/page_row.json")"
  printf '  v_blocks jsonb := %s;\n' "$(lit "$work/page_blocks.json")"
  printf 'begin\n'
  # The editor's own locks for the blocks of each page touched
  # (replace_page_blocks).
  for page in "$PAGE_ID" "$HOME_PAGE_ID" "$GUIDE_PAGE_ID"; do
    printf "  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:%s:%s', 0));\n" "$TENANT_ID" "$page"
  done
  case "$(plan page)" in
    create)
      cat <<SQL
  insert into website_pages (id, tenant_id, slug, title, meta_title, meta_description,
                             meta_keywords, og_image_url, is_published, is_home, is_system,
                             template, published_at, created_at, updated_at)
  values ((v_page->>'id')::uuid, '${TENANT_ID}'::uuid, v_page->>'slug', v_page->>'title',
          v_page->>'meta_title', v_page->>'meta_description', v_page->>'meta_keywords',
          v_page->>'og_image_url', true, false, false, v_page->>'template',
          clock_timestamp(), clock_timestamp(), clock_timestamp());
  insert into website_blocks (id, tenant_id, page_id, block_type, block_data, is_visible,
                              order_index, updated_at)
  select (b->>'id')::uuid, '${TENANT_ID}'::uuid, '${PAGE_ID}'::uuid, b->>'block_type',
         b->'block_data', (b->>'is_visible')::boolean, (b->>'order_index')::integer,
         clock_timestamp()
    from jsonb_array_elements(v_blocks) b;
  get diagnostics v_rows = row_count;
  if v_rows <> jsonb_array_length(v_blocks) then
    raise exception 'Expected % blocks, inserted %', jsonb_array_length(v_blocks), v_rows;
  end if;
SQL
      ;;
    publish|hide)
      flag="$([[ "$(plan page)" == "publish" ]] && echo true || echo false)"
      cat <<SQL
  update website_pages set is_published = ${flag}, updated_at = clock_timestamp()
   where id = '${PAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The page is not where it was read'; end if;
SQL
      ;;
  esac
  write_block() {
    local name="$1" id="$2" page="$3" type="$4" md5
    [[ -f "$work/$name.json" ]] || return 0
    md5="$(jq -r ".${name}_md5" "$work/plan.json")"
    [[ "$md5" =~ ^[a-f0-9]{32}$ ]] || { printf 'Unexpected md5 for %s.\n' "$name" >&2; exit 70; }
    cat <<SQL
  update website_blocks
     set block_data = $(lit "$work/$name.json"), updated_at = clock_timestamp()
   where id = '${id}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${page}'::uuid and block_type = '${type}'
     and md5(block_data::text) = '${md5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'The block % changed after it was read: nothing written', '${name}';
  end if;
SQL
  }
  write_block home "$HOME_BLOCK_ID" "$HOME_PAGE_ID" carousel
  write_block carousel "$GUIDE_CAROUSEL_ID" "$GUIDE_PAGE_ID" carousel
  write_block section "$GUIDE_PRODUCTS_ID" "$GUIDE_PAGE_ID" products
  if [[ "$(plan packs)" == "hide" ]]; then
    cat <<SQL
  update products set is_published = false, show_on_website = false, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and id in (${PACK_IDS});
SQL
  fi
  printf 'end\n$patch$;\ncommit;\n'
} > "$sql_file"

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
# Not `exec`: it would skip the EXIT trap and leave the work folder in .tmp.
"$0" validate
