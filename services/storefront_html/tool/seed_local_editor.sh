#!/bin/bash
# The site editor against the LOCAL stack, to try the editor's «Vista HTML»
# end to end without touching production:
#
#   1. the test store of local_checkout_seed.sql (seeded again);
#   2. the home of vinabike.cl copied into it: its blocks and its theme, read
#      from production read-only (public content only: no customer, order or
#      account is read);
#   3. a synthetic admin of that store (`editor-e2e@vinabike.invalid`) with a
#      random password, kept private in .tmp/e2e/local-editor/password (0600),
#      never printed.
#
#   bash services/storefront_html/tool/seed_local_editor.sh
#
# Then the store's HTML server on the same stack and the ERP built for it:
#
#   bash services/storefront_html/tool/run_local_checkout.sh --no-seed   # :4328
#   scripts/dev/web_preview.sh build --local && scripts/dev/web_preview.sh start --local   # :54334
#
# and sign in at http://localhost:54334 with that account (Sitio web › Editor,
# the «Vista HTML» on). Running this again replaces the copy and the password.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$REPO"

TEST_TENANT=7e570000-0000-4000-8000-000000000001
SOURCE_TENANT=5443b130-cc28-45af-a420-cd500b288890
EMAIL=editor-e2e@vinabike.invalid
PRIVATE="$REPO/.tmp/e2e/local-editor"
mkdir -p "$PRIVATE"
chmod 700 "$PRIVATE"
WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

STATUS="$(bash scripts/supabase_cli.sh status -o env 2>/dev/null)"
API_URL="$(printf '%s\n' "$STATUS" | sed -n 's/^API_URL="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')"
SERVICE_ROLE_KEY="$(printf '%s\n' "$STATUS" | sed -n 's/^SERVICE_ROLE_KEY="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p')"
unset STATUS
[[ "$API_URL" =~ ^http://(127\.0\.0\.1|localhost):[0-9]{2,5}$ ]] || {
  echo "The local Supabase stack is not running (scripts/db/ensure_local.sh)." >&2
  exit 1
}
[[ -n "$SERVICE_ROLE_KEY" ]] || { echo "No local service key." >&2; exit 1; }
printf 'apikey: %s\nAuthorization: Bearer %s\n' "$SERVICE_ROLE_KEY" "$SERVICE_ROLE_KEY" \
  >"$WORK/admin.headers"
unset SERVICE_ROLE_KEY

# 1. The test store.
bash scripts/db/query.sh local --file services/storefront_html/tool/local_checkout_seed.sql >/dev/null

# 2. The home of vinabike.cl, read-only.
bash scripts/db/query.sh production --format json --sql "
  select b.block_type, b.block_data, b.is_visible, b.order_index
    from public.website_blocks b
    join public.website_pages p on p.id = b.page_id and p.tenant_id = b.tenant_id
   where p.tenant_id = '$SOURCE_TENANT' and p.is_home
   order by b.order_index" 2>/dev/null >"$WORK/blocks.json"
bash scripts/db/query.sh production --format json --sql "
  select key, value from public.website_settings
   where tenant_id = '$SOURCE_TENANT' and key like 'theme\_%'
   order by key" 2>/dev/null >"$WORK/settings.json"

python3 - "$WORK" "$TEST_TENANT" <<'PY'
import json, sys, uuid
work, tenant = sys.argv[1], sys.argv[2]
def rows(name):
    text = open(f'{work}/{name}').read()
    return json.loads(text[text.index('['):])
blocks, settings = rows('blocks.json'), rows('settings.json')
if not blocks:
    sys.exit('the production home has no blocks to copy')
page = '7e570000-0000-4000-8000-0000000000a1'
def lit(value):
    tag = '$vb' + uuid.uuid4().hex[:8] + '$'
    return f'{tag}{value}{tag}'
sql = [
    "-- Local only: a database with secrets in vault is production.",
    "select 1 / (case when not exists (select 1 from vault.secrets) then 1 else 0 end);",
    "begin;",
    f"delete from public.website_blocks where tenant_id = '{tenant}';",
    f"delete from public.website_pages where tenant_id = '{tenant}';",
    "insert into public.website_pages (id, tenant_id, slug, title, is_published, is_home, published_at)"
    f" values ('{page}', '{tenant}', 'inicio', 'Inicio', true, true, now());",
]
for block in blocks:
    sql.append(
        "insert into public.website_blocks (id, tenant_id, page_id, block_type, block_data, is_visible, order_index)"
        f" values (gen_random_uuid(), '{tenant}', '{page}', {lit(block['block_type'])},"
        f" {lit(json.dumps(block['block_data'], ensure_ascii=False))}::jsonb,"
        f" {str(bool(block['is_visible'])).lower()}, {int(block['order_index'])});"
    )
for setting in settings:
    sql.append(
        f"delete from public.website_settings where tenant_id = '{tenant}' and key = {lit(setting['key'])};"
    )
    sql.append(
        "insert into public.website_settings (tenant_id, key, value)"
        f" values ('{tenant}', {lit(setting['key'])}, {lit(setting['value'])});"
    )
sql.append("commit;")
open(f'{work}/home.sql', 'w').write('\n'.join(sql) + '\n')
print(f'{len(blocks)} blocks, {len(settings)} theme settings')
PY
bash scripts/db/query.sh local --file "$WORK/home.sql" >/dev/null

# 3. The synthetic admin, with a new random password.
bash scripts/db/query.sh local --sql "
  delete from public.user_profiles where user_id in (select id from auth.users where lower(email) = '$EMAIL');
  delete from auth.identities where user_id in (select id from auth.users where lower(email) = '$EMAIL');
  delete from auth.users where lower(email) = '$EMAIL';" >/dev/null
PASSWORD="ed-$(openssl rand -hex 16)"
( umask 077; printf '%s' "$PASSWORD" >"$PRIVATE/password" )
E2E_EMAIL="$EMAIL" E2E_PASSWORD="$PASSWORD" python3 -c \
  'import json,os; print(json.dumps({"email": os.environ["E2E_EMAIL"], "password": os.environ["E2E_PASSWORD"], "email_confirm": True, "user_metadata": {"display_name": "Editor E2E"}, "app_metadata": {"account_type": "erp_staff"}}))' \
  >"$WORK/user.json"
unset PASSWORD
status="$(curl -sS -o "$WORK/user.out" -w '%{http_code}' -X POST \
  -H @"$WORK/admin.headers" -H 'Content-Type: application/json' \
  --data @"$WORK/user.json" "$API_URL/auth/v1/admin/users")"
[[ "$status" == 200 || "$status" == 201 ]] || { echo "Auth did not create $EMAIL (HTTP $status)" >&2; exit 1; }
bash scripts/db/query.sh local --sql "
  insert into public.user_profiles (user_id, tenant_id, role, is_active)
  select id, '$TEST_TENANT', 'admin', true from auth.users where lower(email) = '$EMAIL';" >/dev/null
echo "Local editor ready: sign in as $EMAIL (password in .tmp/e2e/local-editor/password)."
