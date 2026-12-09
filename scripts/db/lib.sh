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
  if ! docker info >/dev/null 2>&1 && command -v colima >/dev/null 2>&1; then
    colima status >/dev/null 2>&1 || colima start --cpu 4 --memory 8 --disk 60 >/dev/null
  fi
  docker info >/dev/null 2>&1 || die "Docker is unavailable; start Docker Desktop or Colima"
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
