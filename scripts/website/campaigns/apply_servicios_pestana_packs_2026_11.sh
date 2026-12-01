#!/usr/bin/env bash
# /servicios: the Lo Vásquez packs in a second tab of the plans (2026-11-30).
# The owner, on the packs that sat among the shop's plans: «pon los de lo
# vasquez en un segundo tab». The category «Servicio / Packs Lo Vásquez»
# (packs_lo_vasquez_2026_11.category.sql) becomes a tab next to
# «Mantenciones»: the services presentation gets the `plan_tabs` the editor's
# «Servicios › Planes › Más pestañas de planes» writes, which the same
# control reopens, renames or removes. When the packs stop being published
# the tab goes by itself; removing it is that control's «Quitar esta
# pestaña» or `rollback` here.
#
#   validate  reads production and says what the services presentation holds
#   apply     adds the tab, while the presentation has no tabs of its own
#   rollback  takes the tab out, while it is still the one written here
#
# A patch of one key of one entry of the registry, compare-and-set on the
# row as read (the editor's own rule for this row): anything else written
# since stays, and a registry changed in between is not overwritten.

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
SETTING_KEY="catalog_category_presentations_v1"
SERVICES_OWNER="@catalog/services"
PLANS_CATEGORY_ID="4e3c16a5-b45b-44a4-9b63-3dae0566dccf"
PACKS_CATEGORY_ID="cdbf163c-f86d-4279-ad19-6b610ce1f2a5"
SITE="https://vinabike.cl/servicios"

for command in curl /usr/bin/python3; do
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
work="$(mktemp -d "$ROOT/.tmp/servicios-pestana.XXXXXX")"
trap 'rm -f "$work"/* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

# The registry as production holds it, with the md5 the database gives its
# text, which the write checks again inside its transaction; and the packs'
# category, which has to be under «Servicio» for the tab to mean anything.
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select md5(s.value) as md5, s.value
     from website_settings s
    where s.tenant_id = '${TENANT_ID}'::uuid and s.key = '${SETTING_KEY}'" \
  > "$work/live.csv" 2>"$work/live.err" || {
  cat "$work/live.err" >&2
  exit 70
}
"$ROOT/scripts/db/query.sh" production --format csv --max-rows 2 --sql \
  "select c.full_path,
          (select count(*) from products p
            where p.tenant_id = c.tenant_id and p.category_id = c.id) as services
     from product_categories c
    where c.id = '${PACKS_CATEGORY_ID}'::uuid and c.tenant_id = '${TENANT_ID}'::uuid" \
  > "$work/packs.csv" 2>"$work/packs.err" || {
  cat "$work/packs.err" >&2
  exit 70
}

# Exit 3: nothing to change. Exit 4: refused (said in report.txt).
status=0
/usr/bin/python3 - "$MODE" "$work" "$SERVICES_OWNER" "$PLANS_CATEGORY_ID" "$PACKS_CATEGORY_ID" <<'PY' || status=$?
import csv, json, sys

mode, work, owner, plans_id, packs_id = sys.argv[1:6]
csv.field_size_limit(10 ** 9)
rows = list(csv.reader(open(f'{work}/live.csv', encoding='utf8')))
if len(rows) != 2 or rows[0] != ['md5', 'value']:
    sys.exit('The catalog presentations are not where they were reviewed.')
md5, registry = rows[1][0], json.loads(rows[1][1])
packs = list(csv.reader(open(f'{work}/packs.csv', encoding='utf8')))
report = []
def done(code):
    open(f'{work}/report.txt', 'w', encoding='utf8').write('\n'.join(report) + '\n')
    open(f'{work}/md5.txt', 'w', encoding='utf8').write(md5)
    sys.exit(code)

if len(packs) != 2 or packs[1][0] != 'Servicio / Packs Lo Vásquez':
    report.append('  La categoría de los packs no es «Servicio / Packs Lo Vásquez».')
    done(4)
report.append(f'  Categoría: {packs[1][0]} ({packs[1][1]} servicios)')
items = [item for item in registry.get('items', []) if item.get('category_id') == owner]
if len(items) != 1:
    report.append(f'  La presentación de Servicios aparece {len(items)} veces.')
    done(4)
services = items[0]
report.append(f"  Diseño: {services.get('layout')} · planes: {services.get('plans_category_id')}")
if services.get('layout') != 'price_list' or services.get('plans_category_id') != plans_id:
    report.append('  Servicios ya no es la lista de precios con «Mantenciones» como planes.')
    done(4)
tab = [{'category_id': packs_id}]
live = services.get('plan_tabs')
state = 'escrita aquí' if live == tab else ('sin pestañas' if not live else 'OTRA')
report.append(f"  Pestañas: {json.dumps(live, ensure_ascii=False) if live else '(ninguna)'} [{state}]")
if mode == 'validate':
    done(0)
if state == 'OTRA':
    report.append('  Alguien dejó otras pestañas en el editor: no se cambia nada.')
    done(4)
if mode == 'apply':
    if state == 'escrita aquí':
        done(3)
    services['plan_tabs'] = tab
else:
    if state == 'sin pestañas':
        done(3)
    services.pop('plan_tabs', None)
report.append(f"  {'AGREGA' if mode == 'apply' else 'QUITA'} la pestaña de los packs")
# As the editor encodes the registry: compact, the letters as they are.
open(f'{work}/next.json', 'w', encoding='utf8').write(
    json.dumps(registry, ensure_ascii=False, separators=(',', ':')))
done(0)
PY
printf 'Presentación de Servicios (md5 %s):\n' "$(cut -c1-8 "$work/md5.txt" 2>/dev/null)"
cat "$work/report.txt" 2>/dev/null || true
case "$status" in
  0) ;;
  3) printf 'Nada que cambiar para «%s».\n' "$MODE"; exit 0 ;;
  4) printf 'No se cambia nada.\n' >&2; exit 65 ;;
  *) exit "$status" ;;
esac
[[ "$MODE" == "validate" ]] && exit 0

if [[ "$MODE" == "apply" ]]; then
  # A server built before the tabs would list the packs again under
  # «Mantenciones»' title only after this write: harmless, but the tab has
  # to be what the visitor sees. The live server says its source.
  wanted="$("$ROOT/services/storefront_html/tool/source_id.sh")"
  live="$(curl -sI --max-time 20 "$SITE" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-storefront-source"{print $2}')"
  if [[ "$live" != "$wanted" && "${STOREFRONT_DRAWS_PLAN_TABS:-}" != "yes" ]]; then
    printf 'No se aplica: la tienda en vivo es %s y este código es %s.\n' "${live:-desconocida}" "$wanted" >&2
    printf 'Primero se publica el servidor (services/storefront_html/deploy_cloud_run.sh).\n' >&2
    printf 'Si ya dibuja las pestañas desde una publicación posterior: STOREFRONT_DRAWS_PLAN_TABS=yes.\n' >&2
    exit 65
  fi
fi

payload="$(cat "$work/next.json")"
[[ "$payload" != *'$pestana$'* ]] || { printf 'Payload collides with the quoting tag.\n' >&2; exit 65; }
read_md5="$(cat "$work/md5.txt")"
[[ "$read_md5" =~ ^[a-f0-9]{32}$ ]] || { printf 'Unexpected md5.\n' >&2; exit 70; }

sql_file="$work/patch.sql"
cat > "$sql_file" <<SQL
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do \$patch\$
declare
  v_next text := \$pestana\$${payload}\$pestana\$;
  v_rows integer;
begin
  perform v_next::jsonb;
  update website_settings
     set value = v_next, updated_at = clock_timestamp()
   where tenant_id = '${TENANT_ID}'::uuid and key = '${SETTING_KEY}'
     and md5(value) = '${read_md5}';
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'The catalog presentations changed after they were read: nothing written';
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
