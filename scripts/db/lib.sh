#!/usr/bin/env bash

set -euo pipefail

DB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DB_CACHE_DIR="$DB_ROOT/.tmp/db"
SUPABASE_CLI_WRAPPER="$DB_ROOT/scripts/supabase_cli.sh"
mkdir -p "$DB_CACHE_DIR"

export PATH="/opt/homebrew/opt/libpq/bin:$PATH"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "$1 is required; run the project bootstrap"
}

run_supabase_cli() {
  "$SUPABASE_CLI_WRAPPER" "$@"
}

# True when SQL read on stdin manages its own transaction. The remote
# read-only path of query.sh refuses such SQL, and a DO block trips it too:
# its «; begin» and «end if;» look the same. deploy_migration.sh checks its
# read-backs with it before applying anything (2026-12-07).
contains_transaction_control() {
  tr '\r\n\t' '   ' |
    grep -Eiq \
      '(^|;)[[:space:]]*(begin([[:space:]]+(work|transaction))?|commit([[:space:]]+(work|transaction))?|rollback([[:space:]]+(work|transaction))?|end([[:space:]]+(work|transaction))?|set[[:space:]]+transaction)([[:space:];]|$)'
}

# True when SQL read on stdin has a read-back assertion that cannot fail:
# «select 1 / count(*)» prints 0 with two rows or more, and a «having» on the
# assertion itself drops its only row when the promise is broken. Both pass
# in silence. Written down on 2026-12-09 and 2026-12-11, it still reached a
# deploy again on 2026-12-12; deploy_migration.sh refuses it before applying.
# A «having» inside a subquery (depth > 0) is fine: the outer count fails.
# Since 2026-12-22 it also refuses a file with no division at all, where
# nothing can fail («select (…)::int as ok» prints 0 and goes on), and a
# literal «1/0» in a branch, which Postgres computes before the case and so
# fails always: that day a migration was left applied and unstamped.
contains_silent_assertion() {
  sed -e 's/--.*$//' | tr '\r\n\t' '   ' | awk '
    BEGIN { RS = ";"; found = 0 }
    {
      s = tolower($0)
      sub(/^ +/, "", s)
      if (s ~ /^(select|with)[ (]/) { asks++; if (s ~ /\//) divides++ }
      if (s ~ /[^0-9.]1 *\/ *0([^0-9.]|$)/) { found = 1; exit }
      if (s !~ /^select +1 *\//) next
      if (s ~ /1 *\/ *count *\(/) { found = 1; exit }
      depth = 0
      n = length(s)
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (c == "(") depth++
        else if (c == ")") depth--
        else if (depth == 0 && substr(s, i, 7) == " having") { found = 1; exit }
      }
    }
    END { exit found || (asks && !divides) ? 0 : 1 }'
}

sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

sha256_text() {
  if command -v shasum >/dev/null 2>&1; then
    printf '%s' "$1" | shasum -a 256 | awk '{print $1}'
  else
    printf '%s' "$1" | sha256sum | awk '{print $1}'
  fi
}

# Resolve one current forward migration and expose its exact identity through
# MIGRATION_ABSOLUTE, MIGRATION_RELATIVE, MIGRATION_FILENAME and
# MIGRATION_VERSION. New deployable migrations use a unique 14-digit version;
# older historical files with shorter or duplicated versions are reference
# material and cannot enter the governed deployment path.
resolve_forward_migration() {
  local requested="$1" directory duplicate_count migration_root
  [[ -n "$requested" ]] || die "A migration file is required"

  directory="$(cd "$(dirname "$requested")" 2>/dev/null && pwd -P)" ||
    die "Migration directory does not exist: $(dirname "$requested")"
  MIGRATION_FILENAME="$(basename "$requested")"
  MIGRATION_ABSOLUTE="$directory/$MIGRATION_FILENAME"
  [[ -f "$MIGRATION_ABSOLUTE" ]] ||
    die "Migration file does not exist: $requested"

  migration_root="$(cd "$DB_ROOT/supabase/migrations" && pwd -P)"
  case "$MIGRATION_ABSOLUTE" in
    "$migration_root"/*) ;;
    *) die "Deployable SQL must live under supabase/migrations/: $requested" ;;
  esac

  if [[ "$MIGRATION_FILENAME" =~ ^([0-9]{14})_[a-z0-9_]+\.sql$ ]]; then
    MIGRATION_VERSION="${BASH_REMATCH[1]}"
  else
    die "Deployable migrations require YYYYMMDDHHMMSS_slug.sql: $MIGRATION_FILENAME"
  fi

  duplicate_count="$(find "$migration_root" -maxdepth 1 -type f \
    -name "${MIGRATION_VERSION}_*.sql" -print | wc -l | tr -d '[:space:]')"
  [[ "$duplicate_count" == 1 ]] ||
    die "Migration version $MIGRATION_VERSION is not unique ($duplicate_count files)"

  MIGRATION_RELATIVE="${MIGRATION_ABSOLUTE#"$DB_ROOT"/}"
  export MIGRATION_ABSOLUTE MIGRATION_RELATIVE MIGRATION_FILENAME MIGRATION_VERSION
}

json_escape() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  printf '%s' "$value"
}

# Append one audit line per guarded database invocation. Records identity and
# outcome only: never SQL text, result values, or credentials.
journal_append() {
  local environment="$1" mode="$2" sql_sha="$3" source="$4" format="$5"
  local max_rows="$6" allow_pii="$7" duration_s="$8" status="$9"
  printf '{"ts":"%s","environment":"%s","mode":"%s","sql_sha256":"%s","source":"%s","format":"%s","max_rows":%s,"allow_pii":%s,"duration_s":%s,"exit_status":%s}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "$(json_escape "$environment")" \
    "$(json_escape "$mode")" \
    "$sql_sha" \
    "$(json_escape "$source")" \
    "$(json_escape "$format")" \
    "$max_rows" "$allow_pii" "$duration_s" "$status" \
    >>"$DB_CACHE_DIR/journal.jsonl" 2>/dev/null || true
}

ensure_docker() {
  require_command docker
  # Se apaga sola a los quince minutos sin uso: aquí se dice que alguien la usa.
  bash "$DB_ROOT/scripts/db/local_rest.sh" used
  if ! docker info >/dev/null 2>&1 && command -v colima >/dev/null 2>&1; then
    colima status >/dev/null 2>&1 || colima start --cpu 4 --memory 8 --disk 60 >/dev/null
  fi
  docker info >/dev/null 2>&1 || die "Docker is unavailable; start Docker Desktop or Colima"
}

# El contenedor de la base de pruebas, prendida y lista. Recién prendida demora
# unos segundos en aceptar consultas.
local_db_container() {
  local container="" i
  ensure_docker
  for ((i = 0; i < 60; i++)); do
    container="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -m1 '^supabase_db_' || true)"
    if [[ -n "$container" ]] &&
      docker exec "$container" pg_isready -q -U postgres >/dev/null 2>&1; then
      printf '%s\n' "$container"
      return 0
    fi
    sleep 1
  done
  die "The local Supabase database is not running (scripts/db/ensure_local.sh)"
}

local_db_url() {
  local output url
  output="$(run_supabase_cli status -o env 2>/dev/null || true)"
  url="$(printf '%s\n' "$output" | awk -F= '$1=="DB_URL"{print substr($0,index($0,"=")+1)}')"
  url="${url%\"}"
  url="${url#\"}"
  printf '%s\n' "${url:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
}

credential_value() {
  local service="$1"
  local account="$2"
  local env_name="$3"
  if [[ -n "${!env_name:-}" ]]; then
    printf '%s\n' "${!env_name}"
  elif command -v security >/dev/null 2>&1; then
    security find-generic-password -w -s "$service" -a "$account" 2>/dev/null || die "Missing credential '$service' / $env_name"
  else
    die "Missing environment credential $env_name"
  fi
}

# How hosted SQL reaches production (2026-12-11). On the Mac: psql through the
# pooler. In a cloud session of Claude Code (`CLAUDE_CODE_REMOTE=true`) the VM
# only leaves through an HTTP proxy, with no Postgres port and no database
# password: there the same statements go to the SQL endpoint of the Supabase
# Management API, and the agent proxy adds the token (a network secret of the
# environment for api.supabase.com). `VINABIKE_DB_TRANSPORT` forces either one;
# on the Mac, `management-api` tries the cloud path with the CLI's own token.
db_transport() {
  local environment="$1"
  if [[ "$environment" != production ]]; then
    printf 'psql\n'
    return
  fi
  case "${VINABIKE_DB_TRANSPORT:-}" in
    psql | management-api) printf '%s\n' "$VINABIKE_DB_TRANSPORT" ;;
    "")
      if [[ "${CLAUDE_CODE_REMOTE:-}" == true ]]; then
        printf 'management-api\n'
      else
        printf 'psql\n'
      fi
      ;;
    *) die "VINABIKE_DB_TRANSPORT must be psql or management-api" ;;
  esac
}

PRODUCTION_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"

# Sends the SQL text of file $1 to production through the Management API and
# writes the JSON answer to file $2: the rows of its last statement that
# returns rows (the endpoint runs every statement and answers with that one).
# It runs as `postgres`, like the pooler. Returns non-zero on any HTTP error,
# after printing the database's message. The token is never printed: on the
# Mac it goes to curl on stdin; in a cloud session nothing is sent from here.
management_api_query() {
  local sql_file="$1" answer_file="$2" body_file code token=""
  require_command curl
  require_command node
  body_file="${answer_file}.body"
  node -e 'const fs = require("fs");
    process.stdout.write(JSON.stringify({ query: fs.readFileSync(process.argv[1], "utf8") }));' \
    "$sql_file" >"$body_file"
  if [[ "${CLAUDE_CODE_REMOTE:-}" != true ]]; then
    token="$(credential_value "Supabase CLI" "supabase" "SUPABASE_ACCESS_TOKEN")"
    case "$token" in
      go-keyring-base64:*) token="$(printf '%s' "${token#go-keyring-base64:}" | base64 -d)" ;;
    esac
  fi
  code="$(
    {
      printf 'url = "https://api.supabase.com/v1/projects/%s/database/query"\n' "$PRODUCTION_PROJECT_REF"
      if [[ -n "$token" ]]; then
        printf 'header = "Authorization: Bearer %s"\n' "$token"
      fi
    } | curl -sS -o "$answer_file" -w '%{http_code}' --max-time 170 \
      -H 'Content-Type: application/json' --data-binary "@$body_file" -K - || true
  )"
  token=""
  rm -f "$body_file"
  case "$code" in
    2??) return 0 ;;
  esac
  local message=""
  if [[ -s "$answer_file" ]]; then
    message="$(node -e 'const fs = require("fs");
      try { const a = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
            process.stdout.write(String(a.message ?? a.error ?? JSON.stringify(a))); }
      catch { process.stdout.write(fs.readFileSync(process.argv[1], "utf8").slice(0, 800)); }' "$answer_file")"
  fi
  message="${message#Failed to run sql query: }"
  echo "${message:-The Management API answered HTTP ${code:-000}}" >&2
  if [[ "$code" == 401 || "$code" == 403 ]]; then
    echo "HTTP $code: the Supabase token was refused. In a cloud session the environment needs a network secret for api.supabase.com (docs/development/PROBLEM_REPORTS.md, «En la nube»)." >&2
  fi
  return 1
}

configure_remote_pg() {
  local environment="$1"
  case "$environment" in
    production)
      local project_ref
      project_ref="$(tr -d '[:space:]' <"$DB_ROOT/supabase/.temp/project-ref")"
      [[ -n "$project_ref" ]] || die "Production project ref is unavailable"
      PGUSER="postgres.$project_ref"
      PGPASSWORD="$(credential_value 'Vinabike ERP Supabase database password' postgres SUPABASE_DB_PASSWORD)"
      ;;
    *) die "Unsupported remote environment: $environment" ;;
  esac
  export PGHOST="aws-1-sa-east-1.pooler.supabase.com"
  export PGPORT=5432
  export PGDATABASE=postgres
  export PGUSER PGPASSWORD
}
