#!/usr/bin/env bash
# One read-only query over the project's hosted logs: the API gateway, the
# database, PostgREST, Auth, Storage, Realtime and the Edge Functions. It is
# the store the dashboard's Logs Explorer reads, through the Management API.
#
# Why this exists: the answer to «what hit the database at 18:00?» is here
# and nowhere in Postgres, and the Supabase connector's `query_logs` is not
# always connected to the session. On 2026-12-03 it showed in two queries
# that PostgREST had logged 4,973 lines in one hour (150 is a normal one),
# 3,359 of them «canceling statement due to statement timeout» on
# `get_public_product_page_v2`: a crawler on the store.
#
#   hosted_logs.sh --sql "SELECT ..." [--since 3h | --from ISO --to ISO]
#   hosted_logs.sh --file query.sql  [--format table|json]
#
# The dialect is ClickHouse SQL since Supabase's 2026 migration of the
# endpoint (`logs.all` answers 410). What changed, each of which cost a round:
#   - one table, `logs`; the source is the column `source` ('edge_logs',
#     'postgres_logs', 'postgrest_logs', 'function_logs', 'function_edge_logs',
#     'auth_logs', 'storage_logs', 'realtime_logs', 'supavisor_logs');
#   - nested fields are `log_attributes['request.path']`,
#     `log_attributes['response.status_code']`,
#     `log_attributes['response.origin_time']`,
#     `log_attributes['parsed.error_severity']`: strings, cast them
#     (`toInt32OrZero(toString(...))`);
#   - `SELECT *` is refused; name the columns (`timestamp`, `event_message`);
#   - a window is at most 24 hours, and the default here is the last hour.
#
# Examples:
#   lines per hour and source, to see when something started:
#     SELECT toStartOfHour(timestamp) AS h, source, count() AS n
#       FROM logs GROUP BY h, source ORDER BY h, source
#   what PostgREST complained about:
#     SELECT substring(event_message, 1, 100) AS msg, count() AS n FROM logs
#      WHERE source = 'postgrest_logs' GROUP BY msg ORDER BY n DESC LIMIT 20
#
# The gateway only sees who called Supabase: for the store that is the HTML
# server, never the visitor. Who asked the store is in Cloud Run's request
# log (`gcloud logging read`, by `httpRequest.userAgent`), and there the
# address is Google's proxy, not the visitor's.
#
# Saved queries live in scripts/db/log_queries/: the same request by where
# it entered the network (a reading of «the API is slow» that was distance,
# 2026-12-04) and what the ERP asks for, most frequent first.
#
# The CLI's token is read from the Keychain (or SUPABASE_ACCESS_TOKEN) into
# a variable and handed to curl on stdin: never printed, never in the
# process arguments. Rows may carry addresses and paths: read them, do not
# paste them into the repository.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

sql=""
since="1h"
from=""
to=""
format="table"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --sql)
      sql="${2:-}"
      shift 2
      ;;
    --file)
      [[ -f "${2:-}" ]] || die "Query file does not exist: ${2:-}"
      # The query files open with what they are for, as `--` lines; the
      # check below wants the SELECT first (2026-12-05: both files under
      # scripts/db/log_queries/ were refused as written).
      sql="$(grep -v -E '^[[:space:]]*--' "$2")"
      shift 2
      ;;
    --since)
      since="${2:-}"
      shift 2
      ;;
    --from)
      from="${2:-}"
      shift 2
      ;;
    --to)
      to="${2:-}"
      shift 2
      ;;
    --format)
      format="${2:-}"
      shift 2
      ;;
    -h | --help)
      sed -n '2,49p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -n "$sql" ]] || die "A query is required: --sql or --file"
[[ "$format" == "table" || "$format" == "json" ]] ||
  die "--format is table or json"
# The endpoint only reads; a query that is not one is a mistake worth saying
# before the request leaves.
shopt -s nocasematch
[[ "$sql" =~ ^[[:space:]]*(select|with)[[:space:]] ]] ||
  die "The logs take one SELECT (or WITH ... SELECT)"
shopt -u nocasematch

require_command curl
require_command python3

project_ref="$(tr -d '[:space:]' <"$DB_ROOT/supabase/.temp/project-ref")"
[[ -n "$project_ref" ]] || die "Production project ref is unavailable"

window="$(
  python3 - "$since" "$from" "$to" <<'PY'
import datetime
import re
import sys

since, start, end = sys.argv[1:4]
now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)


def parse(text):
    return datetime.datetime.fromisoformat(
        text.replace('Z', '+00:00')).astimezone(datetime.timezone.utc)


if start:
    begin = parse(start)
    finish = parse(end) if end else now
else:
    match = re.fullmatch(r'(\d+)([mhd])', since)
    if not match:
        sys.exit('--since takes a number and m, h or d (90m, 3h, 1d)')
    unit = {'m': 'minutes', 'h': 'hours', 'd': 'days'}[match.group(2)]
    begin = now - datetime.timedelta(**{unit: int(match.group(1))})
    finish = now
if finish <= begin:
    sys.exit('The window ends before it starts')
if finish - begin > datetime.timedelta(hours=24):
    sys.exit('A window is at most 24 hours: ask day by day')
print(begin.strftime('%Y-%m-%dT%H:%M:%SZ'), finish.strftime('%Y-%m-%dT%H:%M:%SZ'))
PY
)" || die "The window is not valid"
read -r window_start window_end <<<"$window"

work="$(mktemp -d "${TMPDIR:-/tmp}/hosted-logs.XXXXXX")"
trap 'rm -f "$work/query.sql" "$work/answer.json"; rmdir "$work" 2>/dev/null || true' EXIT
printf '%s' "$sql" >"$work/query.sql"

# On the Mac the CLI's token goes to curl on stdin. In a cloud session
# (`CLAUDE_CODE_REMOTE=true`) nothing is sent from here: the agent proxy adds
# the environment's network secret for api.supabase.com, which needs the
# «Analytics» read permission (docs/development/PROBLEM_REPORTS.md).
token=""
if [[ "${CLAUDE_CODE_REMOTE:-}" != true ]]; then
  token="$(credential_value "Supabase CLI" "supabase" "SUPABASE_ACCESS_TOKEN")"
  # The CLI's keyring stores it base64-wrapped.
  case "$token" in
    go-keyring-base64:*)
      token="$(printf '%s' "${token#go-keyring-base64:}" | base64 -d)"
      ;;
  esac
fi
code="$(
  {
    printf 'url = "https://api.supabase.com/v1/projects/%s/analytics/endpoints/logs"\n' "$project_ref"
    if [[ -n "$token" ]]; then
      printf 'header = "Authorization: Bearer %s"\n' "$token"
    fi
  } | curl -sS -G -o "$work/answer.json" -w '%{http_code}' --max-time 90 \
    --data-urlencode "sql@$work/query.sql" \
    --data-urlencode "iso_timestamp_start=$window_start" \
    --data-urlencode "iso_timestamp_end=$window_end" \
    -K -
)"
token=""
if [[ "$code" == 401 || "$code" == 403 ]] && [[ "${CLAUDE_CODE_REMOTE:-}" == true ]]; then
  die "The logs endpoint answered HTTP $code: the environment's Supabase token needs the Analytics read permission (docs/development/PROBLEM_REPORTS.md, «En la nube»)"
fi
[[ "$code" == "200" ]] || die "The logs endpoint answered HTTP $code"

echo "window: $window_start → $window_end (UTC)" >&2
python3 - "$work/answer.json" "$format" <<'PY'
import json
import sys

answer = json.load(open(sys.argv[1], encoding='utf-8'))
if answer.get('error'):
    sys.exit(f'ERROR: {str(answer["error"])[:800]}')
rows = answer.get('result') or []
if sys.argv[2] == 'json':
    json.dump(rows, sys.stdout, ensure_ascii=False, indent=1)
    print()
    sys.exit()
if not rows:
    print('(no rows)')
    sys.exit()
columns = list(rows[0].keys())
cells = [[str(row.get(column, '')) for column in columns] for row in rows]
widths = [
    min(100, max(len(column), *(len(line[index]) for line in cells)))
    for index, column in enumerate(columns)
]
print(' | '.join(column.ljust(width) for column, width in zip(columns, widths)))
print('-+-'.join('-' * width for width in widths))
for line in cells:
    print(' | '.join(
        cell[:width].ljust(width) for cell, width in zip(line, widths)))
print(f'({len(rows)} rows)')
PY
