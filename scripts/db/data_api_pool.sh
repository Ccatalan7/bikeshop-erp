#!/usr/bin/env bash
# The database pool of the production project's Data API (PostgREST): how
# many connections it may open and how long it keeps an idle one.
#
# Why this exists: on 2026-12-04 the pool was on automatic, which on this
# compute is 20 connections, and an idle connection is dropped after 30
# seconds. With some 0.6 requests a second spread over 20 connections, each
# one waits longer than that for its next turn: in 75 seconds the database
# showed 42 different sessions of the API, 33 of them used once. A new session
# reads the catalog again for whatever it runs, in a schema with 441 tables,
# 1,845 functions and 769 policies. The cost is in the pool's two numbers, not
# in any query, so no query plan shows it.
#
# What `pool=5 idle=60` fixed that day: the sessions stopped being renewed,
# and what is asked from next to the database took half (the store's stamp 32
# to 18 ms, the product page 159 to 87 ms). What it did not: a read of
# `user_profiles` that took 0.1 ms inside the database still took 200 ms at
# the gateway. That was the trip from where the request enters to the
# database's region, not the pool: see scripts/db/log_queries/.
#
#   data_api_pool.sh
#       reads the four settings
#   VINABIKE_DB_WRITE_CONFIRM=production data_api_pool.sh --set pool=5 idle=60
#       changes the ones named (pool, idle, lifetime, acquire); `auto` puts
#       one back on the provider's default
#
# A change is a setting of the provider, not a migration: it needs the
# owner's word, and the Data API restarts to take it (requests can fail for a
# few seconds; on 2026-12-04, `pool=5 idle=60` cost one 503). Read the state
# before and after with
# `supabase/manual_checks/diagnostics/data_api_connections.sql`.
#
# Limits of the Management API: idle 0–60 s, lifetime 0–3600 s.
#
# The answer of the endpoint carries the project's JWT secret. It is parsed
# in memory and only the four numbers are printed; it is never written to a
# file. The CLI's token is read from the Keychain (or SUPABASE_ACCESS_TOKEN)
# into a variable and handed to curl on stdin: never printed, never in the
# process arguments.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

declare -a changes=()
mode="read"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --set)
      mode="set"
      shift
      while [[ $# -gt 0 && "$1" != --* ]]; do
        changes+=("$1")
        shift
      done
      ;;
    -h | --help)
      sed -n '2,39p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_command curl
require_command python3

body=""
if [[ "$mode" == "set" ]]; then
  [[ ${#changes[@]} -gt 0 ]] || die "--set takes at least one of pool=, idle=, lifetime=, acquire="
  [[ "${VINABIKE_DB_WRITE_CONFIRM:-}" == "production" ]] ||
    die "Changing the pool needs VINABIKE_DB_WRITE_CONFIRM=production and the owner's word"
  body="$(
    python3 - "${changes[@]}" <<'PY'
import json
import sys

FIELDS = {
    'pool': ('db_pool', 1, 100),
    'idle': ('db_pool_max_idletime', 0, 60),
    'lifetime': ('db_pool_max_lifetime', 0, 3600),
    'acquire': ('db_pool_acquisition_timeout', 1, 120),
}
body = {}
for change in sys.argv[1:]:
    name, separator, value = change.partition('=')
    if not separator or name not in FIELDS:
        sys.exit(f'Not a pool setting: {change} (pool, idle, lifetime, acquire)')
    field, low, high = FIELDS[name]
    if field in body:
        sys.exit(f'{name} is given twice')
    if value == 'auto':
        body[field] = None
        continue
    if not value.isdigit() or not low <= int(value) <= high:
        sys.exit(f'{name} takes a whole number from {low} to {high}, or auto')
    body[field] = int(value)
print(json.dumps(body))
PY
  )" || die "The change is not valid"
fi

project_ref="$(tr -d '[:space:]' <"$DB_ROOT/supabase/.temp/project-ref")"
[[ -n "$project_ref" ]] || die "Production project ref is unavailable"

token="$(credential_value "Supabase CLI" "supabase" "SUPABASE_ACCESS_TOKEN")"
# The CLI's keyring stores it base64-wrapped.
case "$token" in
  go-keyring-base64:*)
    token="$(printf '%s' "${token#go-keyring-base64:}" | base64 -d)"
    ;;
esac

# The answer goes from curl straight into the parser: the secret it carries
# never touches the disk. The last line is the HTTP status.
call() {
  local method="$1" data="$2"
  {
    printf 'url = "https://api.supabase.com/v1/projects/%s/postgrest"\n' "$project_ref"
    printf 'request = "%s"\n' "$method"
    printf 'header = "Authorization: Bearer %s"\n' "$token"
    if [[ -n "$data" ]]; then
      printf 'header = "Content-Type: application/json"\n'
      # Only digits, letters, quotes and punctuation of a JSON of numbers.
      printf 'data = "%s"\n' "${data//\"/\\\"}"
    fi
  } | curl -sS --max-time 60 -w '\n%{http_code}' -K - | python3 -c '
import json
import sys

raw = sys.stdin.read()
payload, _, status = raw.rpartition("\n")
if status.strip() not in ("200", "201"):
    sys.exit(f"The Management API answered HTTP {status.strip()}")
try:
    settings = json.loads(payload)
except ValueError:
    sys.exit("The Management API did not answer JSON")
if not isinstance(settings, dict):
    sys.exit("The Management API answered something else")
labels = (
    ("db_pool", "connections it may open", "automatic: 20 on the Micro of 2026-12"),
    ("db_pool_max_idletime", "seconds an idle one is kept", "30"),
    ("db_pool_max_lifetime", "seconds any one lives", "1800"),
    ("db_pool_acquisition_timeout", "seconds a request waits for one", "10"),
)
for key, meaning, default in labels:
    value = settings.get(key)
    shown = f"{value}" if value is not None else f"not set ({default})"
    print(f"  {meaning:<34} {shown}")
'
}

if [[ "$mode" == "read" ]]; then
  echo "Data API pool of $project_ref:"
  call GET ""
else
  echo "Data API pool of $project_ref, before:"
  call GET ""
  echo "Changing: $body"
  echo "After:"
  call PATCH "$body"
fi
unset token
