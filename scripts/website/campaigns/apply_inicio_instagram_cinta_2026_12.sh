#!/usr/bin/env bash
# The home's Instagram block becomes the ribbon (2026-12-02). The owner, from
# the canvas «Portada con Instagram»: «Entrar ahora la opción 1 del banner de
# Instagram en la página web. Ya no lo vas a hacer con el collage». See
# inicio_instagram_2026_12.md.
#
# Editor-native: what «Diseño» → «Cinta» writes on the «Galería» block
# (`layout: ribbon`). The photos, their marks («Destacada», «Es una
# gráfica», framing, links) and the texts stay as they are: the ribbon reads
# them as the collage did.
#
#   validate  reads production and says the block's layout
#   apply     collage → ribbon
#   rollback  ribbon → collage
#
# The write takes the editor's own lock for the page (replace_page_blocks)
# and changes the block only if its layout is still the one read.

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
BLOCK_ID="1a571a00-c011-4a6e-8000-202612010001"

linked_ref="$(tr -d '[:space:]' < "$ROOT/supabase/.temp/project-ref")"
[[ "$linked_ref" == "$EXPECTED_PROJECT_REF" ]] || {
  printf 'Refusing: linked Supabase project is %s, expected %s.\n' "$linked_ref" "$EXPECTED_PROJECT_REF" >&2
  exit 65
}

mkdir -p "$ROOT/.tmp"
work="$(mktemp -d "$ROOT/.tmp/inicio-cinta.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

"$ROOT/scripts/db/query.sh" production --format csv --max-rows 0 --sql \
  "select coalesce(b.block_data->>'layout', '') as layout,
          coalesce(b.block_data->>'source', '') as source
     from website_blocks b
    where b.tenant_id = '${TENANT_ID}'::uuid and b.page_id = '${PAGE_ID}'::uuid
      and b.id = '${BLOCK_ID}'::uuid and b.block_type = 'gallery'" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}

current="$(sed -n 2p "$work/live.csv" | cut -d, -f1)"
source_kind="$(sed -n 2p "$work/live.csv" | cut -d, -f2)"
[[ -n "$current" ]] || { printf 'The Instagram block is not on the home.\n' >&2; exit 66; }
printf 'Diseño del bloque: %s (fotos: %s)\n' "$current" "$source_kind"
[[ "$MODE" == "validate" ]] && exit 0

case "$MODE" in
  apply) from="collage"; to="ribbon" ;;
  rollback) from="ribbon"; to="collage" ;;
esac
if [[ "$current" == "$to" ]]; then
  printf 'Nada que cambiar para «%s».\n' "$MODE"
  exit 0
fi
[[ "$current" == "$from" ]] || {
  printf 'Refusing: the block is «%s», expected «%s».\n' "$current" "$from" >&2
  exit 67
}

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
     set block_data = jsonb_set(block_data, '{layout}', to_jsonb('${to}'::text), true),
         updated_at = clock_timestamp()
   where id = '${BLOCK_ID}'::uuid and tenant_id = '${TENANT_ID}'::uuid
     and page_id = '${PAGE_ID}'::uuid and block_type = 'gallery'
     and block_data->>'layout' = '${from}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then raise exception 'The block changed after it was read: nothing written'; end if;
end
\$change\$;
commit;
SQL

VINABIKE_DB_WRITE_CONFIRM=production \
  "$ROOT/scripts/db/query.sh" production --file "$sql_file" --write --format table
printf 'Escrito. Así quedó:\n'
# Not `exec`: it would skip the EXIT trap and leave the work folder in .tmp.
"$0" validate
