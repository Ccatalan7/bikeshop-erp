#!/usr/bin/env bash
# «Medidas de neumáticos de bicicleta»: the guide at
# /guias/medidas-de-neumaticos-de-bicicleta and the three places that lead
# to it, as editor data. See guia_medidas_2026_12.md.
#
#   validate        reads production and says what each place holds
#   images          uploads the guide's three drawings to the media picker's
#                   folder, the ones that are not there yet
#   preview <dir>   writes to <dir> the guide, the puncture guide and the
#                   catalog's category pages as «apply» would leave them, and
#                   nothing to production
#   sql             writes the change «apply» would run to
#                   .tmp/guia-medidas/patch.sql, and nothing to production
#   apply           creates the page with its seven blocks, puts a button to
#                   it in the puncture guide and points the category guides
#                   of «Cámaras» and «Neumáticos» to it
#   rollback        hides the page, takes the button out and puts the two
#                   category links back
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
  apply|rollback|validate|images|sql) ;;
  preview)
    PREVIEW_DIR="${2:-}"
    [[ -n "$PREVIEW_DIR" && -d "$PREVIEW_DIR" ]] || {
      printf 'Usage: %s preview <existing dir>\n' "$0" >&2
      exit 64
    }
    ;;
  *)
    printf 'Usage: %s <validate|images|preview dir|sql|apply|rollback>\n' "$0" >&2
    exit 64
    ;;
esac

PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
CAMPAIGN="$ROOT/scripts/website/campaigns"
PAGE_JSON="$CAMPAIGN/guia_medidas_2026_12.page.json"
LINKS_JSON="$CAMPAIGN/guia_medidas_2026_12.links.json"
ASSETS_DIR="$ROOT/assets/images/campaigns/guia-medidas-2026-12"
STORAGE_BUCKET="vinabike-assets"
STORAGE_PREFIX="website/media/${TENANT_ID}/guia-medidas-2026-12-"
SETTING_KEY="catalog_category_presentations_v1"
SITE="https://vinabike.cl/"

for command in jq md5 curl /usr/bin/python3; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
for file in "$PAGE_JSON" "$LINKS_JSON" "$ASSETS_DIR/neumatico.webp"; do
  [[ -f "$file" ]] || { printf 'The reviewed file is missing: %s\n' "$file" >&2; exit 66; }
done
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$PROJECT_REF" >&2
  exit 65
}
PAGE_ID="$(jq -r '.page.id' "$PAGE_JSON")"
SLUG="$(jq -r '.page.slug' "$PAGE_JSON")"
OTHER_SLUG="$(jq -r '.guia_de_pinchazos.slug' "$LINKS_JSON")"
BUTTON_ID="$(jq -r '.guia_de_pinchazos.bloque.id' "$LINKS_JSON")"

# The reviewed images that are missing from the bucket or have other bytes.
images_missing() {
  local values="" asset name
  for asset in "$ASSETS_DIR"/*; do
    name="$(basename "$asset")"
    [[ "$name" =~ ^[a-z0-9.-]+$ ]] || { printf 'Unexpected image name: %s\n' "$name" >&2; return 65; }
    values+="('${name}','$(md5 -q "$asset")'),"
  done
  "$ROOT/scripts/db/query.sh" production --format csv --sql \
    "with reviewed(name, md5) as (values ${values%,})
     select r.name, case when o.id is null then 'falta' else 'otra' end
       from reviewed r
       left join storage.objects o
         on o.bucket_id = '${STORAGE_BUCKET}' and o.name = '${STORAGE_PREFIX}' || r.name
      where o.id is null or trim(both '\"' from o.metadata->>'eTag') <> r.md5
      order by 1" 2>/dev/null | tail -n +2
}

if [[ "$MODE" == "images" ]]; then
  missing="$(images_missing)"
  [[ -n "$missing" ]] || { printf 'Las tres imágenes ya están.\n'; exit 0; }
  if grep -q ',otra$' <<<"$missing"; then
    printf 'Hay una imagen con ese nombre y otros bytes: no se sube nada.\n%s\n' "$missing" >&2
    exit 65
  fi
  while IFS=, read -r name _; do
    VINABIKE_SUPABASE_STORAGE_WRITE_CONFIRM="$PROJECT_REF" \
      "$ROOT/scripts/supabase_cli.sh" storage cp "$ASSETS_DIR/$name" \
      "ss:///${STORAGE_BUCKET}/${STORAGE_PREFIX}${name}" --linked --experimental \
      --content-type image/webp --cache-control "max-age=31536000, immutable"
  done <<<"$missing"
  exec "$0" validate
fi

# Written over on each run, never cleaned: the page's own public words.
work="$ROOT/.tmp/guia-medidas"
mkdir -p "$work"

"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select
     (select to_jsonb(p) from website_pages p
       where p.tenant_id = '${TENANT_ID}'::uuid
         and (p.id = '${PAGE_ID}'::uuid or p.slug = '${SLUG}') limit 1) as page,
     (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'block_type', b.block_type,
               'block_data', b.block_data, 'is_visible', b.is_visible,
               'order_index', b.order_index) order by b.order_index, b.id), '[]'::jsonb)
        from website_blocks b
       where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid) as page_blocks,
     (select to_jsonb(p) from website_pages p
       where p.tenant_id = '${TENANT_ID}'::uuid and p.slug = '${OTHER_SLUG}') as other_page,
     (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'block_type', b.block_type,
               'block_data', b.block_data, 'is_visible', b.is_visible,
               'order_index', b.order_index, 'md5', md5(b.block_data::text))
               order by b.order_index, b.id), '[]'::jsonb)
        from website_blocks b join website_pages p on p.id = b.page_id
       where b.tenant_id = '${TENANT_ID}'::uuid and p.tenant_id = b.tenant_id
         and p.slug = '${OTHER_SLUG}') as other,
     (select jsonb_build_object('md5', md5(s.value), 'value', s.value)
        from website_settings s
       where s.tenant_id = '${TENANT_ID}'::uuid and s.key = '${SETTING_KEY}') as categories,
     (select coalesce(jsonb_agg(p.id), '[]'::jsonb)
        from products p
       where p.tenant_id = '${TENANT_ID}'::uuid and p.is_active and p.is_published and p.show_on_website) as products,
     to_regprocedure('public.get_public_product_size_fits_v1(uuid,uuid[])') is not null as sizes" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

# Exit 3: nothing to change. Exit 4: a place is neither what was reviewed nor
# what this leaves: refused.
status=0
/usr/bin/python3 - "$MODE" "$PAGE_JSON" "$LINKS_JSON" "$work" "$PREVIEW_DIR" <<'PY' || status=$?
import csv, json, sys

mode, page_path, links_path, work, preview_dir = sys.argv[1:6]
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2:
    sys.exit('Unexpected read.')
live = dict(zip(rows[0], rows[1]))
load = lambda raw: json.loads(raw) if raw else None
saved, saved_blocks = load(live['page']), load(live['page_blocks'])
other_page, other = load(live['other_page']), load(live['other'])
categories, products = load(live['categories']), set(load(live['products']))
reviewed = json.load(open(page_path, encoding='utf8'))
links = json.load(open(links_path, encoding='utf8'))
puncture, category = links['guia_de_pinchazos'], links['categorias']
button = puncture['bloque']
compact = lambda value: json.dumps(value, ensure_ascii=False, separators=(',', ':'))
report, odd = [], False

def show(place, state, words=''):
    global odd
    odd = odd or state == 'OTRO'
    report.append(f'  {state:<10} {place:<32} {words}'.rstrip())

def write(name, value):
    with open(f'{work}/{name}', 'w', encoding='utf8') as out:
        out.write(value if isinstance(value, str) else json.dumps(value, ensure_ascii=False))

# The guide. One that someone edited since is left alone: it is theirs now.
if saved is None:
    page_state = 'ausente'
elif saved['id'] == reviewed['page']['id'] and saved_blocks == reviewed['blocks']:
    page_state = 'publicada' if saved['is_published'] else 'oculta'
else:
    page_state = 'OTRO'
show('la guía', page_state, f'{len(saved_blocks or [])} bloques')
for block in reviewed['blocks']:
    for product in block['block_data'].get('productIds') or []:
        if product not in products:
            show('producto de la guía', 'OTRO', f'{product} ya no está en la tienda')
sizes = live['sizes'] == 't'
show('qué medida calza cada cámara', 'lista' if sizes else 'falta',
     '' if sizes else 'aplica 20261231640000 primero')

# The puncture guide: as reviewed, with the button or without it.
rest = [b for b in other if b['id'] != button['id']]
mine = [b for b in other if b['id'] == button['id']]
ids = [b['id'] for b in rest]
at = ids.index(puncture['despues_de']) + 1 if puncture['despues_de'] in ids else None
want = {**button, 'order_index': at}
if [[b['id'], b['md5']] for b in rest] != puncture['revisada'] or at is None:
    other_state = 'OTRO'
elif not mine:
    other_state = 'antes'
else:
    other_state = 'después' if {k: mine[0][k] for k in want} == want else 'OTRO'
show('guía de pinchazos', other_state, 'el botón a esta guía')

# The guides of the two categories, inside the catalog's presentations. They
# are written back whole: they have to come out as they came in but for the
# links.
registry = json.loads(categories['value'])
intact = compact(registry) == categories['value']
linked = {'antes': [], 'después': [], 'OTRO': []}
for place in category['lugares']:
    found = [item for item in registry.get('items', []) if item.get('slug') == place['slug']]
    link = (found[0].get('guide') or {}).get('link') if len(found) == 1 and intact else None
    state = 'antes' if link == category['antes'] else 'después' if link == category['despues'] else 'OTRO'
    linked[state] += found
    show(f"guía de la categoría {place['nombre']}", state, (link or {}).get('label', 'sin enlace'))

def done(code):
    write('report.txt', '\n'.join(report) + '\n')
    sys.exit(code)

if mode == 'validate':
    done(0)
if odd:
    done(4)
forward = mode != 'rollback'
if mode == 'preview':
    json.dump(reviewed, open(f'{preview_dir}/guia.json', 'w', encoding='utf8'), ensure_ascii=False)
    keys = ('id', 'block_type', 'block_data', 'is_visible')
    drawn = [{k: b[k] for k in keys} for b in rest]
    drawn.insert(at, {k: button[k] for k in keys})
    words = ('id', 'slug', 'title', 'template', 'meta_title', 'meta_description', 'og_image_url')
    json.dump({'page': {k: other_page[k] or '' for k in words},
               'blocks': [{**b, 'order_index': i} for i, b in enumerate(drawn)]},
              open(f'{preview_dir}/pinchazos.json', 'w', encoding='utf8'), ensure_ascii=False)
    for item in linked['antes']:
        item['guide']['link'] = category['despues']
    json.dump(registry, open(f'{preview_dir}/categorias.json', 'w', encoding='utf8'), ensure_ascii=False)
    done(0)

plan = {'page': '', 'button': '', 'category': '', 'at': at, 'registry_md5': categories['md5'],
        'other_page': other_page['id']}
turn = linked['antes' if forward else 'después']
if forward:
    plan['page'] = {'ausente': 'create', 'oculta': 'publish'}.get(page_state, '')
    plan['button'] = 'add' if other_state == 'antes' else ''
else:
    plan['page'] = 'hide' if page_state == 'publicada' else ''
    plan['button'] = 'remove' if other_state == 'después' else ''
plan['category'] = 'write' if turn else ''
if not (plan['page'] or plan['button'] or plan['category']):
    done(3)
if forward and mode == 'apply' and not sizes:
    report.append('  Falta la función que dice qué calza cada cámara.')
    done(4)
for item in turn:
    item['guide']['link'] = category['despues' if forward else 'antes']
write('plan.json', plan)
write('registry.json', compact(registry))
write('page_row.json', reviewed['page'])
write('page_blocks.json', reviewed['blocks'])
write('button.json', want)
write('revisada.json', puncture['revisada'])
done(0)
PY
printf 'Guía de medidas en producción:\n'
cat "$work/report.txt"
missing="$(images_missing)"
printf '  %-10s %-32s %s\n' "$([[ -z "$missing" ]] && printf 'listas' || printf 'faltan')" 'las tres imágenes' "$(tr '\n' ' ' <<<"$missing")"
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada: algo no está como se revisó.\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0
if [[ "$MODE" == "preview" ]]; then
  printf 'Sin escribir nada: guia.json, pinchazos.json y categorias.json están en %s\n' "$PREVIEW_DIR"
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  # The store must already draw «Imagen», «Tabla» and the finder: a server
  # built before them leaves those blocks out of a guide.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_GUIDE_BLOCKS:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    printf 'Si ya dibuja los bloques desde una publicación posterior: STOREFRONT_DRAWS_GUIDE_BLOCKS=yes.\n' >&2
    exit 65
  fi
  [[ -z "$missing" ]] || {
    printf 'No se aplica: faltan imágenes. Corre «%s images».\n' "$0" >&2
    exit 65
  }
fi

lit() {
  local payload
  payload="$(cat "$work/$1")"
  [[ "$payload" != *'$medidas$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
  printf '$medidas$%s$medidas$' "$payload"
}
plan() { jq -r ".$1" "$work/plan.json"; }
AT="$(plan at)"
MD5="$(plan registry_md5)"
OTHER_PAGE_ID="$(plan other_page)"
[[ "$AT" =~ ^[0-9]+$ && "$MD5" =~ ^[a-f0-9]{32}$ && "$OTHER_PAGE_ID" =~ ^[a-f0-9-]{36}$ ]] || {
  printf 'Unexpected plan.\n' >&2
  exit 70
}

sql_file="$work/patch.sql"
{
  cat <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_page jsonb := $(lit page_row.json)::jsonb;
  v_blocks jsonb := $(lit page_blocks.json)::jsonb;
  v_button jsonb := $(lit button.json)::jsonb;
  v_reviewed jsonb := $(lit revisada.json)::jsonb;
  v_rows integer;
begin
  -- The editor's own lock for the blocks of each page (replace_page_blocks).
  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:${TENANT_ID}:${PAGE_ID}', 0));
  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:${TENANT_ID}:${OTHER_PAGE_ID}', 0));
SQL
  case "$(plan page)" in
    create)
      cat <<SQL
  insert into website_pages (id, tenant_id, slug, title, meta_title, meta_description,
                             og_image_url, is_published, is_home, is_system,
                             template, published_at, created_at, updated_at)
  values ((v_page->>'id')::uuid, '${TENANT_ID}'::uuid, v_page->>'slug', v_page->>'title',
          v_page->>'meta_title', v_page->>'meta_description', v_page->>'og_image_url',
          true, false, false, v_page->>'template',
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
      cat <<SQL
  update website_pages
     set is_published = $([[ "$(plan page)" == "publish" ]] && echo true || echo false), updated_at = clock_timestamp()
   where id = '${PAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The page is not where it was read'; end if;
SQL
      ;;
  esac
  if [[ -n "$(plan button)" ]]; then
    cat <<SQL
  -- The puncture guide's other blocks are still the reviewed ones.
  if v_reviewed is distinct from (
       select jsonb_agg(jsonb_build_array(b.id, md5(b.block_data::text)) order by b.order_index, b.id)
         from website_blocks b
        where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${OTHER_PAGE_ID}'::uuid
          and b.id <> '${BUTTON_ID}'::uuid) then
    raise exception 'The puncture guide changed after it was read: nothing written';
  end if;
SQL
  fi
  if [[ "$(plan button)" == "add" ]]; then
    cat <<SQL
  update website_blocks set order_index = order_index + 1, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and page_id = '${OTHER_PAGE_ID}'::uuid and order_index >= ${AT};
  insert into website_blocks (id, tenant_id, page_id, block_type, block_data, is_visible,
                              order_index, updated_at)
  values ((v_button->>'id')::uuid, '${TENANT_ID}'::uuid, '${OTHER_PAGE_ID}'::uuid,
          v_button->>'block_type', v_button->'block_data', true, ${AT}, clock_timestamp());
SQL
  elif [[ "$(plan button)" == "remove" ]]; then
    cat <<SQL
  delete from website_blocks
   where id = '${BUTTON_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${OTHER_PAGE_ID}'::uuid and block_data = v_button->'block_data';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'Expected to take out one button, took %', v_rows; end if;
  update website_blocks set order_index = order_index - 1, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and page_id = '${OTHER_PAGE_ID}'::uuid and order_index > ${AT};
SQL
  fi
  if [[ -n "$(plan category)" ]]; then
    cat <<SQL
  update website_settings set value = $(lit registry.json), updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and key = '${SETTING_KEY}' and md5(value) = '${MD5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'The catalog presentations changed after they were read: nothing written';
  end if;
SQL
  fi
  printf 'end\n$patch$;\ncommit;\n'
} > "$sql_file"

if [[ "$MODE" == "sql" ]]; then
  printf 'Sin escribir nada: el cambio está en %s\n' "$sql_file"
  exit 0
fi
VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
exec "$0" validate
