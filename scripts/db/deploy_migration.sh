#!/usr/bin/env bash

set -euo pipefail
# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

usage() {
  cat >&2 <<'USAGE'
Usage: scripts/db/deploy_migration.sh \
  --migration supabase/migrations/YYYYMMDDHHMMSS_slug.sql \
  --verify path/to/readback_assertion.sql [--verify another_assertion.sql ...]

This is the only complete hosted schema deployment path:
  1. prove the exact version is not already stamped;
  2. apply the reviewed standalone migration through query.sh;
  3. run every read-only verification file (each must fail at SQL level when
     its expected definition or business invariant is absent);
  4. run scripts/db/deploy_invariants.sql, what every migration leaves true
     (no privileged function executable by PUBLIC, R-33);
  5. register the exact version in Supabase migration history;
  6. read the APPLIED stamp back and write a local evidence receipt.

Requires task authorization and VINABIKE_DB_WRITE_CONFIRM=production.
core_schema.sql is never accepted by this command.
USAGE
  exit 64
}

migration=""
verifications=()
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --migration)
      migration="${2:-}"
      shift 2
      ;;
    --verify)
      verifications+=("${2:-}")
      shift 2
      ;;
    -h | --help) usage ;;
    *) usage ;;
  esac
done

[[ -n "$migration" ]] || usage
[[ "${#verifications[@]}" -gt 0 ]] ||
  die "At least one executable read-back assertion is required (--verify FILE)"
[[ "${VINABIKE_DB_WRITE_CONFIRM:-}" == production ]] ||
  die "Production migration deployment requires VINABIKE_DB_WRITE_CONFIRM=production"

cd "$DB_ROOT"
resolve_forward_migration "$migration"
# resolve_forward_migration assigns these exported identity fields.
# shellcheck disable=SC2153
migration_absolute="$MIGRATION_ABSOLUTE"
# shellcheck disable=SC2153
migration_relative="$MIGRATION_RELATIVE"
# shellcheck disable=SC2153
migration_filename="$MIGRATION_FILENAME"
# shellcheck disable=SC2153
migration_version="$MIGRATION_VERSION"

verified_files=()
for verification in "${verifications[@]}"; do
  verification_dir="$(cd "$(dirname "$verification")" 2>/dev/null && pwd -P)" ||
    die "Verification directory does not exist: $(dirname "$verification")"
  verification_absolute="$verification_dir/$(basename "$verification")"
  [[ -f "$verification_absolute" ]] ||
    die "Verification file does not exist: $verification"
  [[ "$verification_absolute" == *.sql ]] ||
    die "Verification must be a SQL file: $verification"
  verified_files+=("$verification_absolute")
done

# What every migration leaves true, read after its own read-backs and before
# the stamp. Postgres gives EXECUTE to PUBLIC on every new function, and a
# per-schema default cannot take it away; a privileged function whose
# migration forgets its revoke is open to anyone. Eleven were born that way
# between August and December 2026 (R-33). The file says why and the fix.
invariants_absolute="$DB_ROOT/scripts/db/deploy_invariants.sql"
[[ -f "$invariants_absolute" ]] ||
  die "Deploy invariants file is missing: scripts/db/deploy_invariants.sql"

# Each read-back runs through query.sh's remote read-only path, which refuses
# transaction control and DO blocks. Refused there, the migration would already
# be applied and stay without its stamp. On 2026-12-07 four read-backs written
# with DO blocks sat in the night's deploy list until a manual run of each
# through that path caught them; now they are checked before anything runs.
for verification_absolute in "${verified_files[@]}" "$invariants_absolute"; do
  if contains_transaction_control <"$verification_absolute"; then
    die "Read-back ${verification_absolute#"$DB_ROOT"/} manages a transaction or uses a DO block, which the remote read-only path refuses; nothing was applied. Write each assertion as a plain select: select 1/(case when <promise> then 1 else 0 end) as <name>;"
  fi
  if contains_silent_assertion <"$verification_absolute"; then
    die "Read-back ${verification_absolute#"$DB_ROOT"/} has an assertion that cannot fail (no division, 1 / count(*), or a having on the assertion itself) or that always does (a literal 1/0, computed before the case); nothing was applied. Compare inside the division: select 1 / (count(*) = <n>)::integer as <name>;"
  fi
done

history_status() {
  local output
  output="$(bash "$DB_ROOT/scripts/db/query.sh" production \
    --format csv \
    --max-rows 0 \
    --sql "select case when exists (
      select 1 from supabase_migrations.schema_migrations
      where version::text = '$migration_version'
    ) then 'APPLIED' else 'NOT_APPLIED' end as production_status")"
  printf '%s\n' "$output" | tail -n 1 | tr -d '\r"'
}

before_status="$(history_status)"
[[ "$before_status" == NOT_APPLIED ]] ||
  die "$migration_filename is already stamped APPLIED in production; immutable migrations are never rerun or edited"

# A copy of the database (the scheduled backup, the shape suite's) holds every
# table until it ends, the migration history included. A migration that alters
# a live table is cut off by it, and so is the CLI's stamp: on 2026-12-28 one
# was applied and stayed without its stamp twice while the backup ran. Wait for
# the copy before touching anything.
history_held_for() {
  bash "$DB_ROOT/scripts/db/query.sh" production \
    --format csv \
    --max-rows 0 \
    --sql "select coalesce(max(extract(epoch from now() - a.xact_start)), 0)::integer as held_seconds
      from pg_locks l
      join pg_stat_activity a on a.pid = l.pid
      where l.relation = 'supabase_migrations.schema_migrations'::regclass
        and l.pid <> pg_backend_pid()" | tail -n 1 | tr -d '\r"'
}

copy_wait="${VINABIKE_DB_COPY_WAIT:-1800}"
copy_poll="${VINABIKE_DB_COPY_POLL:-15}"
copy_waited=0
while held="$(history_held_for)"; [[ "$held" =~ ^[0-9]+$ ]] && (( held > 5 )); do
  (( copy_waited < copy_wait )) ||
    die "Another session has held the migration history for ${held}s, most likely a copy of the database; nothing was applied. Run this same command when it ends."
  [[ "$copy_waited" -gt 0 ]] ||
    echo "A copy of the database is running (${held}s so far); waiting for it before applying anything"
  sleep "$copy_poll"
  copy_waited=$((copy_waited + copy_poll))
done

# Local evidence only. No missing or stale receipt can interrupt a deploy.
if ! python3 -B "$DB_ROOT/scripts/db/shape_receipt.py" --check "$migration_relative"; then
  echo "AVISO: $migration_filename no tiene una suite completa vigente. El despliegue continúa." >&2
  echo "  bash scripts/db/test_production_shape.sh --offline --all" >&2
fi
# Only a warning too: two copies of the work can number theirs out of order.
python3 -B "$DB_ROOT/scripts/db/migration_order.py" "$migration_absolute" >&2 || true

migration_applied=false
deployment_complete=false
report_partial_deployment() {
  status="$?"
  if [[ "$status" -ne 0 && "$migration_applied" == true && "$deployment_complete" == false ]]; then
    echo "ERROR: The migration SQL reached production but verification/stamping did not complete." >&2
    echo "Do not guess or edit history. Diagnose live state, rerun the idempotent migration if needed, then complete this same command." >&2
  fi
  exit "$status"
}
trap report_partial_deployment EXIT

echo "Applying standalone migration $migration_relative"
VINABIKE_DB_DEPLOY_WORKFLOW="apply-verify-stamp:$migration_version" \
  bash "$DB_ROOT/scripts/db/query.sh" production \
  --write \
  --file "$migration_absolute"
migration_applied=true

for verification_absolute in "${verified_files[@]}"; do
  echo "Running guarded read-back assertion ${verification_absolute#"$DB_ROOT"/}"
  bash "$DB_ROOT/scripts/db/query.sh" production \
    --format table \
    --max-rows 0 \
    --file "$verification_absolute"
done

echo "Running deploy invariants scripts/db/deploy_invariants.sql"
bash "$DB_ROOT/scripts/db/query.sh" production \
  --format table \
  --max-rows 0 \
  --file "$invariants_absolute"

echo "Registering production migration stamp $migration_version"
if [[ "$(db_transport production)" == management-api ]]; then
  # A cloud session cannot run the CLI's repair: it connects to Postgres
  # directly. The stamp is the row the CLI writes (version, name and the
  # migration's statements), with the whole file as one statement.
  stamp_file="$(mktemp "${TMPDIR:-/tmp}/migration-stamp.XXXXXX")"
  stamp_tag="stamp_$(openssl rand -hex 6)"
  grep -q "\$${stamp_tag}\$" "$migration_absolute" && die "Stamp quoting collided; run again"
  migration_name="${migration_filename#"${migration_version}"_}"
  migration_name="${migration_name%.sql}"
  {
    printf "insert into supabase_migrations.schema_migrations (version, name, statements)\n"
    printf "values ('%s', '%s', array[\$%s\$" "$migration_version" "$migration_name" "$stamp_tag"
    cat "$migration_absolute"
    printf "\$%s\$])\non conflict (version) do nothing;\n" "$stamp_tag"
  } >"$stamp_file"
  VINABIKE_DB_WRITE_CONFIRM=production \
    bash "$DB_ROOT/scripts/db/query.sh" production --write --file "$stamp_file"
  rm -f "$stamp_file"
else
  VINABIKE_DB_WRITE_CONFIRM=production \
    "$DB_ROOT/scripts/supabase_cli.sh" migration repair \
    --linked \
    --status applied \
    "$migration_version"
fi

after_status="$(history_status)"
[[ "$after_status" == APPLIED ]] ||
  die "Migration history read-back did not return APPLIED for $migration_version"

receipt_dir="$DB_CACHE_DIR/migration-receipts"
receipt_file="$receipt_dir/$migration_version.receipt"
mkdir -p "$receipt_dir"
{
  printf 'version=%s\n' "$migration_version"
  printf 'migration=%s\n' "$migration_relative"
  printf 'migration_sha256=%s\n' "$(sha256_file "$migration_absolute")"
  printf 'production_status=APPLIED\n'
  printf 'verified_at_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  for verification_absolute in "${verified_files[@]}"; do
    printf 'verification=%s sha256=%s\n' \
      "${verification_absolute#"$DB_ROOT"/}" \
      "$(sha256_file "$verification_absolute")"
  done
  printf 'invariants=scripts/db/deploy_invariants.sql sha256=%s\n' \
    "$(sha256_file "$invariants_absolute")"
} >"$receipt_file"

deployment_complete=true
trap - EXIT
echo "Migration $migration_version is APPLIED and verified."
echo "Local evidence receipt: ${receipt_file#"$DB_ROOT"/}"
