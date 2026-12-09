#!/usr/bin/env bash
# Retiro de «En bici a Lo Vásquez» después de la noche del 7 al 8 de
# diciembre de 2026. Ver retire_lo_vasquez_2026_12.md.
#
#   validate  dice qué tiene cada lugar en producción
#   apply     saca la diapositiva del inicio y la de los packs de la guía,
#             devuelve la sección «En el taller» de la guía a como era antes
#             de los packs, oculta /pagina/packs-lo-vasquez y saca del sitio
#             los tres packs (M017, M018, M019), que siguen en el ERP
#   rollback  deja todo como estaba el 2026-12-09 en la mañana
#
# Cada lugar se compara con el estado revisado: si alguno no es ni el de
# antes ni el de después (alguien lo editó), no se escribe nada. Los datos
# son los del editor: una persona los reabre y los cambia sin agentes.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT"

MODE="${1:-}"
case "$MODE" in
  apply|rollback|validate) ;;
  *)
    printf 'Usage: %s <validate|apply|rollback>\n' "$0" >&2
    exit 64
    ;;
esac

EXPECTED_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
TENANT_ID="5443b130-cc28-45af-a420-cd500b288890"
PACKS_PAGE_ID="8359e2ae-f3c2-487f-90e8-ccdc77062384"
HOME_PAGE_ID="99b789da-9b2b-44f3-b8d5-5c7bbaf7d5c4"
HOME_BLOCK_ID="0d155450-981e-4afd-8c74-c5bff74837b8"
GUIDE_PAGE_ID="d1de5adb-0151-4da7-bea8-62c1103cd59b"
GUIDE_CAROUSEL_ID="26d5fbc6-46c7-4250-8cb7-5ff29d50c50a"
GUIDE_PRODUCTS_ID="1e847cf8-65da-4df4-8296-83bcc395a5c1"
PACK_IDS="'385df36a-5295-4e91-91da-3a7b73195169','0abd6ce9-3d65-4834-97b1-b51d2a7a928f','eda737ca-84a0-43a9-9dc1-2e2a1e4099f4'"
CAMPAIGN="$ROOT/scripts/website/campaigns"
BEFORE_JSON="$CAMPAIGN/retire_lo_vasquez_2026_12.before.json"
AFTER_JSON="$CAMPAIGN/retire_lo_vasquez_2026_12.after.json"
# md5(block_data::text) de cada bloque, leído en producción el 2026-12-09.
HOME_BEFORE="f886f2153dce731731c6d4c7734ee8ef"
HOME_AFTER="ba1195124dd916f29fff15eb37f2989a"
GUIDE_BEFORE="0bc8524d34b54fa426e8512170a5033a"
GUIDE_AFTER="b0fe67333eb21d8aec7179e048dc4593"
SECTION_BEFORE="eb80571cc3d1c92bb9f357a87a1af634"
SECTION_AFTER="39b9fd99adb9cafdeecd81e425925cd0"

for command in jq; do
  command -v "$command" >/dev/null 2>&1 || {
    printf 'Missing required command: %s\n' "$command" >&2
    exit 69
  }
done
[[ -f "$BEFORE_JSON" && -f "$AFTER_JSON" ]] || {
  printf 'The reviewed states are missing.\n' >&2
  exit 66
}
linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

validate() {
  "$ROOT/scripts/db/query.sh" production --format table --max-rows 0 --sql \
    "select 'inicio: carrusel' as lugar,
            case md5(block_data::text) when '${HOME_BEFORE}' then 'antes'
                 when '${HOME_AFTER}' then 'retirado' else 'editado después' end as estado,
            jsonb_array_length(block_data->'slides')::text as detalle
       from website_blocks
      where id = '${HOME_BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     union all
     select 'guía: carrusel',
            case md5(block_data::text) when '${GUIDE_BEFORE}' then 'antes'
                 when '${GUIDE_AFTER}' then 'retirado' else 'editado después' end,
            (select string_agg(s->>'title', ' · ' order by n)
               from jsonb_array_elements(block_data->'slides') with ordinality t(s, n))
       from website_blocks
      where id = '${GUIDE_CAROUSEL_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     union all
     select 'guía: «En el taller»',
            case md5(block_data::text) when '${SECTION_BEFORE}' then 'antes'
                 when '${SECTION_AFTER}' then 'retirado' else 'editado después' end,
            coalesce(nullif(block_data->>'viewAllText', ''), 'sin enlace')
       from website_blocks
      where id = '${GUIDE_PRODUCTS_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     union all
     select 'página /pagina/packs-lo-vasquez',
            case when is_published then 'publicada' else 'oculta' end, slug
       from website_pages
      where id = '${PACKS_PAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     union all
     select 'packs M017–M019',
            case when bool_and(is_published and show_on_website) then 'en el sitio'
                 when not bool_or(is_published or show_on_website) then 'fuera del sitio'
                 else 'mezclado' end,
            string_agg(sku, ' ' order by sku)
       from products
      where tenant_id = '${TENANT_ID}'::uuid and id in (${PACK_IDS})"
}

if [[ "$MODE" == "validate" ]]; then
  validate
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  payload_file="$AFTER_JSON"; flag=false
  home_from="$HOME_BEFORE"; home_to="$HOME_AFTER"
  guide_from="$GUIDE_BEFORE"; guide_to="$GUIDE_AFTER"
  section_from="$SECTION_BEFORE"; section_to="$SECTION_AFTER"
else
  payload_file="$BEFORE_JSON"; flag=true
  home_from="$HOME_AFTER"; home_to="$HOME_BEFORE"
  guide_from="$GUIDE_AFTER"; guide_to="$GUIDE_BEFORE"
  section_from="$SECTION_AFTER"; section_to="$SECTION_BEFORE"
fi

payload="$(jq -c . "$payload_file")"
[[ "$payload" != *'$retiro$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
mkdir -p "$ROOT/.tmp"
sql_file="$(mktemp "$ROOT/.tmp/retiro-lo-vasquez.XXXXXX")"
trap 'rm -f "$sql_file"' EXIT
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_next jsonb := \$retiro\$${payload}\$retiro\$::jsonb;
  v_rows integer;
begin
  -- Los candados del editor para los bloques de cada página
  -- (replace_page_blocks).
  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:${TENANT_ID}:${HOME_PAGE_ID}', 0));
  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:${TENANT_ID}:${GUIDE_PAGE_ID}', 0));
  perform pg_advisory_xact_lock(hashtextextended('website_page_blocks:${TENANT_ID}:${PACKS_PAGE_ID}', 0));

  if md5((v_next->'home_carousel')::text) <> '${home_to}'
     or md5((v_next->'guide_carousel')::text) <> '${guide_to}'
     or md5((v_next->'guide_products')::text) <> '${section_to}' then
    raise exception 'The payload is not the reviewed one';
  end if;

  update website_blocks set block_data = v_next->'home_carousel', updated_at = clock_timestamp()
   where id = '${HOME_BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${HOME_PAGE_ID}'::uuid and block_type = 'carousel'
     and md5(block_data::text) = '${home_from}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The home carousel changed after it was reviewed: nothing written'; end if;

  update website_blocks set block_data = v_next->'guide_carousel', updated_at = clock_timestamp()
   where id = '${GUIDE_CAROUSEL_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${GUIDE_PAGE_ID}'::uuid and block_type = 'carousel'
     and md5(block_data::text) = '${guide_from}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The guide carousel changed after it was reviewed: nothing written'; end if;

  update website_blocks set block_data = v_next->'guide_products', updated_at = clock_timestamp()
   where id = '${GUIDE_PRODUCTS_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${GUIDE_PAGE_ID}'::uuid and block_type = 'products'
     and md5(block_data::text) = '${section_from}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The guide section changed after it was reviewed: nothing written'; end if;

  update website_pages set is_published = ${flag}, updated_at = clock_timestamp()
   where id = '${PACKS_PAGE_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and is_published = not ${flag};
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The packs page is not as reviewed: nothing written'; end if;

  update products set is_published = ${flag}, show_on_website = ${flag}, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and id in (${PACK_IDS})
     and is_published = not ${flag} and show_on_website = not ${flag};
  get diagnostics v_rows = row_count;
  if v_rows <> 3 then raise exception 'The three packs are not as reviewed: nothing written'; end if;
end
\$patch\$;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
validate
