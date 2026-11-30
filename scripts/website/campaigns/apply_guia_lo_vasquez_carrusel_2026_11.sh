#!/usr/bin/env bash
# «En bici a Lo Vásquez»: a carousel of three images opens the guide on a
# phone (the route, what to carry, brakes), above its title and under the
# site's header; hidden on tablet and desktop.
# Editor-native data: a Carousel block with its visibility per screen, each
# slide a Canvas with one image layer the inspector reopens.
# See guia_lo_vasquez_carrusel_2026_11.md.
#
#   apply     puts the block first in the guide when production still holds
#             the reviewed blocks (or says it is already applied)
#   rollback  takes it out and puts the others back in their places
#   validate  reads what production has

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
PAGE_ID="d1de5adb-0151-4da7-bea8-62c1103cd59b"
BLOCK_ID="26d5fbc6-46c7-4250-8cb7-5ff29d50c50a"
# The reviewed block, and the guide's other ten blocks as they were reviewed
# (ids and contents, in order): either one changed means someone edited the
# guide since, and this does not write over that.
BLOCK_MD5="288300006a0d5d4c2000527a99326438"
OTHERS_MD5="630c6f193b6ae22fc9f05e303a10fa53"
OTHERS_COUNT="10"
BLOCK_JSON="$ROOT/scripts/website/campaigns/guia_lo_vasquez_carrusel_2026_11.block.json"
ASSETS_DIR="$ROOT/assets/images/campaigns/guia-lo-vasquez-2026-11"
STORAGE_BUCKET="vinabike-assets"
STORAGE_PREFIX="website-images/guia-lo-vasquez-2026-11-"
PUBLIC_PREFIX="https://${EXPECTED_PROJECT_REF}.supabase.co/storage/v1/object/public/${STORAGE_BUCKET}/"

for command in jq md5; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
[[ -f "$BLOCK_JSON" && -d "$ASSETS_DIR" ]] || {
  printf 'The reviewed block or its images are missing.\n' >&2
  exit 66
}
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

scalar() {
  "$ROOT/scripts/db/query.sh" production --format csv --sql "$1" | tail -n 1 | tr -d '[:space:]"'
}

# «absent», «applied» or «other», and whether the other blocks are the
# reviewed ones in their places for that state.
state() {
  scalar "with page as (
            select b.* from website_blocks b
             where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid
          ), mine as (
            select * from page where id = '${BLOCK_ID}'::uuid
          ), others as (
            select md5(string_agg(id::text || ':' || md5(block_data::text), '|' order by order_index, id)) as md5,
                   count(*) as n, min(order_index) as first, max(order_index) as last
              from page where id <> '${BLOCK_ID}'::uuid
          )
          select case
                   when others.md5 <> '${OTHERS_MD5}' or others.n <> ${OTHERS_COUNT} then 'other'
                   when not exists (select 1 from mine)
                        and others.first = 0 and others.last = ${OTHERS_COUNT} - 1 then 'absent'
                   when exists (select 1 from mine where block_type = 'carousel' and is_visible
                                  and order_index = 0 and md5(block_data::text) = '${BLOCK_MD5}')
                        and others.first = 1 and others.last = ${OTHERS_COUNT} then 'applied'
                   else 'other'
                 end
            from others"
}

validate() {
  "$ROOT/scripts/db/query.sh" production --format table --sql \
    "select b.order_index, b.block_type, b.is_visible,
            b.block_data->'visibility' as visibility,
            jsonb_array_length(coalesce(b.block_data->'slides', '[]'::jsonb)) as slides,
            left(md5(b.block_data::text), 8) as md5,
            (select count(*) from storage.objects o
              where o.bucket_id = '${STORAGE_BUCKET}' and o.name like '${STORAGE_PREFIX}%') as stored_images
       from website_blocks b
      where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid
      order by b.order_index, b.id"
}

if [[ "$MODE" == "validate" ]]; then
  printf 'state: %s\n' "$(state)"
  validate
  exit 0
fi

live="$(state)"
if [[ "$MODE" == "apply" ]]; then from="absent"; to="applied"; else from="applied"; to="absent"; fi
if [[ "$live" == "$to" ]]; then
  printf 'The guide already holds the reviewed state for «%s».\n' "$MODE"
  validate
  exit 0
fi
[[ "$live" == "$from" ]] || {
  printf 'Refusing %s: the guide is neither as reviewed before nor after (%s).\n' "$MODE" "$live" >&2
  exit 65
}

payload="$(jq -c .block_data "$BLOCK_JSON")"
[[ "$(jq -r .id "$BLOCK_JSON")" == "$BLOCK_ID" && "$(jq -r .block_type "$BLOCK_JSON")" == "carousel" ]] || {
  printf 'The block file is not the reviewed block.\n' >&2
  exit 65
}
[[ "$payload" != *'$carrusel$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }

if [[ "$MODE" == "apply" ]]; then
  # Every image a slide names is one of the reviewed files, and each of those
  # is in the media picker's bucket with the same bytes.
  while IFS= read -r url; do
    file="${url#"${PUBLIC_PREFIX}${STORAGE_PREFIX}"}"
    [[ "$file" != "$url" && -f "$ASSETS_DIR/$file" ]] || {
      printf 'Refusing apply: a slide names an image outside the reviewed set: %s\n' "$url" >&2
      exit 65
    }
  done < <(jq -r --arg p "$PUBLIC_PREFIX" '.. | strings | select(startswith($p))' "$BLOCK_JSON" | sort -u)

  values=""
  for asset in "$ASSETS_DIR"/*.webp; do
    name="$(basename "$asset")"
    [[ "$name" =~ ^[a-z0-9.-]+$ ]] || { printf 'Unexpected image name: %s\n' "$name" >&2; exit 65; }
    values+="('${STORAGE_PREFIX}${name}','$(md5 -q "$asset")'),"
  done
  different="$(scalar "with reviewed(name, md5) as (values ${values%,})
                       select count(*) from reviewed r
                         left join storage.objects o
                           on o.bucket_id = '${STORAGE_BUCKET}' and o.name = r.name
                        where o.id is null
                           or trim(both '\"' from o.metadata->>'eTag') <> r.md5")"
  [[ "$different" == "0" ]] || {
    printf 'Refusing apply: %s reviewed images are missing from storage or differ.\n' "$different" >&2
    exit 65
  }
fi

mkdir -p "$ROOT/.tmp"
sql_file="$(mktemp "$ROOT/.tmp/guia-lo-vasquez-carrusel.XXXXXX")"
trap 'rm -f "$sql_file"' EXIT
if [[ "$MODE" == "apply" ]]; then
  change="
  update website_blocks
     set order_index = order_index + 1, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and page_id = '${PAGE_ID}'::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> ${OTHERS_COUNT} then
    raise exception 'Expected ${OTHERS_COUNT} blocks to move, moved %', v_rows;
  end if;
  if md5(v_next::text) <> '${BLOCK_MD5}' then
    raise exception 'The payload is not the reviewed one: %', md5(v_next::text);
  end if;
  insert into website_blocks (id, tenant_id, page_id, block_type, block_data, is_visible, order_index, updated_at)
  values ('${BLOCK_ID}'::uuid, '${TENANT_ID}'::uuid, '${PAGE_ID}'::uuid, 'carousel', v_next, true, 0, clock_timestamp());"
else
  change="
  delete from website_blocks
   where id = '${BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'carousel'
     and md5(block_data::text) = '${BLOCK_MD5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected to take out one block, took %', v_rows;
  end if;
  update website_blocks
     set order_index = order_index - 1, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and page_id = '${PAGE_ID}'::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> ${OTHERS_COUNT} then
    raise exception 'Expected ${OTHERS_COUNT} blocks to move back, moved %', v_rows;
  end if;"
fi
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_next jsonb := \$carrusel\$${payload}\$carrusel\$::jsonb;
  v_others text;
  v_count integer;
  v_mine integer;
  v_rows integer;
begin
  -- The editor's own lock for this page's blocks (replace_page_blocks).
  perform pg_advisory_xact_lock(
    hashtextextended('website_page_blocks:${TENANT_ID}:${PAGE_ID}', 0));
  perform 1 from website_pages
   where id = '${PAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid for update;
  if not found then
    raise exception 'The guide is not there';
  end if;
  select md5(string_agg(id::text || ':' || md5(block_data::text), '|' order by order_index, id)), count(*)
    into v_others, v_count
    from website_blocks
   where tenant_id = '${TENANT_ID}'::uuid and page_id = '${PAGE_ID}'::uuid
     and id <> '${BLOCK_ID}'::uuid;
  select count(*) into v_mine from website_blocks
   where id = '${BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid and page_id = '${PAGE_ID}'::uuid;
  if v_others <> '${OTHERS_MD5}' or v_count <> ${OTHERS_COUNT}
     or v_mine <> $([[ "$MODE" == "apply" ]] && printf 0 || printf 1) then
    raise exception 'The guide changed after the preflight (% blocks, %, mine %)', v_count, v_others, v_mine;
  end if;
${change}
end
\$patch\$;

select b.order_index, b.block_type, left(md5(b.block_data::text), 8) as md5
  from website_blocks b
 where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid
 order by b.order_index, b.id;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
after="$(state)"
[[ "$after" == "$to" ]] || {
  printf 'Read-back says «%s», expected «%s».\n' "$after" "$to" >&2
  exit 70
}
printf 'state: %s\n' "$after"
validate
