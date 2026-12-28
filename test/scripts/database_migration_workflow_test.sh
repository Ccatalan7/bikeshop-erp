#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/vinabike-migration-workflow-test.XXXXXX")"
trap 'rm -rf -- "$TEST_TMP"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2"
  [[ "$haystack" == *"$needle"* ]] ||
    fail "Expected output to contain: $needle"
}

FAKE_REPO="$TEST_TMP/repo"
FAKE_LOG="$TEST_TMP/workflow.log"
FAKE_STAMP_DIR="$TEST_TMP/stamps"
FAKE_BIN_DIR="$TEST_TMP/bin"
mkdir -p "$FAKE_REPO/scripts/db" "$FAKE_REPO/supabase/migrations" \
  "$FAKE_REPO/supabase/.temp" "$FAKE_REPO/supabase/sql" \
  "$FAKE_STAMP_DIR" "$FAKE_BIN_DIR"

cp "$ROOT_DIR/scripts/db/lib.sh" \
  "$ROOT_DIR/scripts/db/migration_status.sh" \
  "$ROOT_DIR/scripts/db/deploy_migration.sh" \
  "$ROOT_DIR/scripts/db/deploy_invariants.sql" \
  "$FAKE_REPO/scripts/db/"
# Keep the literal shell expression in the copied fixture.
# shellcheck disable=SC2016
sed -i.bak 's#export PATH="/opt/homebrew/opt/libpq/bin:$PATH"#export PATH="$PATH"#' \
  "$FAKE_REPO/scripts/db/lib.sh"

cat >"$FAKE_BIN_DIR/psql" <<'FAKE_PSQL'
#!/usr/bin/env bash
printf 'UNEXPECTED_PSQL\n' >>"${FAKE_LOG:?}"
exit 99
FAKE_PSQL
chmod +x "$FAKE_BIN_DIR/psql"

# The low-level guarded query path must reject the historical reference before
# credentials or psql, even if a caller explicitly asks for a hosted write.
cp "$ROOT_DIR/scripts/db/query.sh" "$ROOT_DIR/scripts/db/sensitive_tables.txt" \
  "$FAKE_REPO/scripts/db/"
printf 'xzdvtzdqjeyqxnkqprtf\n' >"$FAKE_REPO/supabase/.temp/project-ref"
printf 'select 1;\n' >"$FAKE_REPO/supabase/sql/core_schema.sql"
if core_guard_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    PATH="$FAKE_BIN_DIR:$PATH" \
    scripts/db/query.sh production --write \
      --file supabase/sql/core_schema.sql 2>&1
)"; then
  fail "Hosted query path accepted core_schema.sql."
fi
assert_contains "$core_guard_output" "core_schema.sql is a historical local reference"
[[ ! -f "$FAKE_LOG" ]] ||
  fail "Hosted core_schema.sql guard reached an external database command."

printf 'begin; select 1; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010101_probe.sql"
if direct_migration_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    PATH="$FAKE_BIN_DIR:$PATH" \
    scripts/db/query.sh production --write \
      --file supabase/migrations/20260817010101_probe.sql 2>&1
)"; then
  fail "Low-level query path accepted a hosted migration without the coordinator."
fi
assert_contains "$direct_migration_output" \
  "Direct hosted migration execution is forbidden"
[[ ! -f "$FAKE_LOG" ]] ||
  fail "Direct migration guard reached an external database command."

cat >"$FAKE_REPO/scripts/db/query.sh" <<'FAKE_QUERY'
#!/usr/bin/env bash
set -euo pipefail

format=table
sql=""
file=""
write=false
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --format) format="$2"; shift 2 ;;
    --sql) sql="$2"; shift 2 ;;
    --file) file="$2"; shift 2 ;;
    --write) write=true; shift ;;
    *) shift ;;
  esac
done

if [[ "$write" == true ]]; then
  # The cloud path stamps through query.sh with an insert (2026-12-11).
  if [[ -n "$file" ]] && grep -q 'insert into supabase_migrations.schema_migrations' "$file"; then
    version="$(grep -Eo "values \('[0-9]{14}'" "$file" | grep -Eo '[0-9]{14}')"
    printf 'API_STAMP %s\n' "$version" >>"${FAKE_LOG:?}"
    touch "${FAKE_STAMP_DIR:?}/$version"
    exit 0
  fi
  printf 'WRITE %s\n' "$(basename "$file")" >>"${FAKE_LOG:?}"
  exit 0
fi

if [[ -n "$file" ]]; then
  printf 'VERIFY %s\n' "$(basename "$file")" >>"${FAKE_LOG:?}"
  [[ "$(basename "$file")" != fail-verification.sql ]] || exit 42
  # A privileged function left executable by PUBLIC breaks the invariants.
  [[ "$(basename "$file")" != deploy_invariants.sql ||
     "${FAKE_FAIL_INVARIANTS:-}" != 1 ]] || exit 43
  printf 'verification_passed\n'
  exit 0
fi

# How long another session has held the migration history: one answer per line
# of FAKE_HELD_FILE, and nobody once they run out.
if [[ "$sql" == *held_seconds* ]]; then
  held=0
  if [[ -s "${FAKE_HELD_FILE:-/nonexistent}" ]]; then
    held="$(head -n 1 "$FAKE_HELD_FILE")"
    sed -i.bak 1d "$FAKE_HELD_FILE"
  fi
  printf 'HELD %s\n' "$held" >>"${FAKE_LOG:?}"
  printf 'held_seconds\n%s\n' "$held"
  exit 0
fi

version="$(printf '%s' "$sql" | grep -Eo '[0-9]{14}' | head -n 1)"
status=NOT_APPLIED
[[ ! -f "${FAKE_STAMP_DIR:?}/$version" ]] || status=APPLIED
printf 'STATUS %s %s\n' "$version" "$status" >>"${FAKE_LOG:?}"
if [[ "$format" == csv ]]; then
  printf 'production_status\n%s\n' "$status"
else
  printf 'filename | version | production_status\nprobe | %s | %s\n' \
    "$version" "$status"
fi
FAKE_QUERY

cat >"$FAKE_REPO/scripts/supabase_cli.sh" <<'FAKE_CLI'
#!/usr/bin/env bash
set -euo pipefail
version="${*: -1}"
printf 'STAMP %s\n' "$version" >>"${FAKE_LOG:?}"
touch "${FAKE_STAMP_DIR:?}/$version"
FAKE_CLI
chmod +x "$FAKE_REPO/scripts/db/"*.sh "$FAKE_REPO/scripts/supabase_cli.sh"

printf 'begin; select 1; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010101_probe.sql"
printf 'select 1 / (count(*) = 1)::integer as verified from (select 1) one;\n' \
  >"$TEST_TMP/verification.sql"

status_before="$(
  cd "$FAKE_REPO"
  FAKE_LOG="$FAKE_LOG" FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/migration_status.sh \
      supabase/migrations/20260817010101_probe.sql
)"
assert_contains "$status_before" "NOT_APPLIED"

deploy_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010101_probe.sql \
      --verify "$TEST_TMP/verification.sql"
)"
assert_contains "$deploy_output" "is APPLIED and verified"
[[ -f "$FAKE_REPO/.tmp/db/migration-receipts/20260817010101.receipt" ]] ||
  fail "Successful deployment did not create its local receipt."
grep -Fx 'WRITE 20260817010101_probe.sql' "$FAKE_LOG" >/dev/null ||
  fail "Standalone migration was not applied."
grep -Fx 'VERIFY verification.sql' "$FAKE_LOG" >/dev/null ||
  fail "Verification file was not executed."
grep -Fx 'STAMP 20260817010101' "$FAKE_LOG" >/dev/null ||
  fail "Exact migration version was not stamped."
# The standing invariants run after the migration's own read-backs and before
# the stamp (R-33).
verify_line="$(grep -nFx 'VERIFY verification.sql' "$FAKE_LOG" | head -n 1 | cut -d: -f1)"
invariants_line="$(grep -nFx 'VERIFY deploy_invariants.sql' "$FAKE_LOG" | head -n 1 | cut -d: -f1)"
stamp_line="$(grep -nFx 'STAMP 20260817010101' "$FAKE_LOG" | head -n 1 | cut -d: -f1)"
[[ -n "$invariants_line" ]] ||
  fail "Deploy invariants were not read."
(( verify_line < invariants_line && invariants_line < stamp_line )) ||
  fail "Deploy invariants did not run between the read-backs and the stamp."
grep -F 'invariants=scripts/db/deploy_invariants.sql sha256=' \
  "$FAKE_REPO/.tmp/db/migration-receipts/20260817010101.receipt" >/dev/null ||
  fail "The receipt does not record the invariants that were read."

status_after="$(
  cd "$FAKE_REPO"
  FAKE_LOG="$FAKE_LOG" FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/migration_status.sh \
      supabase/migrations/20260817010101_probe.sql
)"
assert_contains "$status_after" "APPLIED"

if rerun_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010101_probe.sql \
      --verify "$TEST_TMP/verification.sql" 2>&1
)"; then
  fail "An already stamped migration was rerun."
fi
assert_contains "$rerun_output" "already stamped APPLIED"
[[ "$(grep -Fc 'WRITE 20260817010101_probe.sql' "$FAKE_LOG")" == 1 ]] ||
  fail "An applied migration reached the write path more than once."

printf 'begin; select 2; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010202_verify_failure.sql"
cp "$TEST_TMP/verification.sql" "$TEST_TMP/fail-verification.sql"
if failed_verify_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010202_verify_failure.sql \
      --verify "$TEST_TMP/fail-verification.sql" 2>&1
)"; then
  fail "A migration with failed live verification was stamped."
fi
assert_contains "$failed_verify_output" \
  "migration SQL reached production but verification/stamping did not complete"
[[ ! -f "$FAKE_STAMP_DIR/20260817010202" ]] ||
  fail "Failed verification still created a remote stamp."

# A migration that leaves a privileged function open to PUBLIC is not stamped,
# even when its own read-backs pass.
printf 'begin; select 4; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010404_open_function.sql"
if open_function_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    FAKE_FAIL_INVARIANTS=1 \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010404_open_function.sql \
      --verify "$TEST_TMP/verification.sql" 2>&1
)"; then
  fail "A migration that broke the deploy invariants was stamped."
fi
assert_contains "$open_function_output" \
  "migration SQL reached production but verification/stamping did not complete"
[[ ! -f "$FAKE_STAMP_DIR/20260817010404" ]] ||
  fail "Broken deploy invariants still created a remote stamp."

# A read-back with a DO block is refused before anything is applied: the
# remote read-only path would refuse it only after the migration ran.
printf 'begin; select 3; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010303_do_block_readback.sql"
cat >"$TEST_TMP/do-block-verification.sql" <<'DO_BLOCK'
do $check$
declare
  v_seen integer;
begin
  if 1 = 1 then
    raise notice 'seen';
  end if;
end;
$check$;
DO_BLOCK
if do_block_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010303_do_block_readback.sql \
      --verify "$TEST_TMP/do-block-verification.sql" 2>&1
)"; then
  fail "A read-back with a DO block was accepted."
fi
assert_contains "$do_block_output" "nothing was applied"
! grep -Fq 'WRITE 20260817010303_do_block_readback.sql' "$FAKE_LOG" ||
  fail "A migration whose read-back the remote path refuses was applied."

# A read-back that cannot fail is refused before anything is applied: a
# having on the assertion drops its only row, and 1 / count(*) prints 0 with
# two rows (2026-12-09, 12-11 and 12-12).
printf 'begin; select 4; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010606_silent_readback.sql"
for silent in \
  "select 1 / count(*)::integer as two_functions from pg_proc where proname in ('a', 'b') having count(*) = 2;" \
  "select 1 / count(*) as one_function from pg_proc where proname = 'a';"; do
  printf '%s\n' "$silent" >"$TEST_TMP/silent-verification.sql"
  if silent_output="$(
    cd "$FAKE_REPO"
    VINABIKE_DB_WRITE_CONFIRM=production \
      FAKE_LOG="$FAKE_LOG" \
      FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
      scripts/db/deploy_migration.sh \
        --migration supabase/migrations/20260817010606_silent_readback.sql \
        --verify "$TEST_TMP/silent-verification.sql" 2>&1
  )"; then
    fail "A read-back that cannot fail was accepted: $silent"
  fi
  assert_contains "$silent_output" "cannot fail"
done
! grep -Fq 'WRITE 20260817010606_silent_readback.sql' "$FAKE_LOG" ||
  fail "A migration with a read-back that cannot fail was applied."

# A copy of the database holds the migration history: nothing is applied until
# it ends (2026-12-28, a migration stayed without its stamp twice).
printf 'begin; select 6; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010707_during_a_copy.sql"
printf '90\n105\n' >"$TEST_TMP/held"
copy_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    VINABIKE_DB_COPY_POLL=0 \
    FAKE_HELD_FILE="$TEST_TMP/held" \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010707_during_a_copy.sql \
      --verify "$TEST_TMP/verification.sql"
)"
assert_contains "$copy_output" "A copy of the database is running (90s so far)"
assert_contains "$copy_output" "is APPLIED and verified"
held_line="$(grep -nFx 'HELD 105' "$FAKE_LOG" | head -n 1 | cut -d: -f1)"
write_line="$(grep -nFx 'WRITE 20260817010707_during_a_copy.sql' "$FAKE_LOG" | cut -d: -f1)"
[[ -n "$held_line" && -n "$write_line" ]] && (( held_line < write_line )) ||
  fail "The migration was applied while a copy of the database was running."

# A copy that does not end leaves everything as it was.
printf 'begin; select 7; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010808_endless_copy.sql"
printf '4000\n' >"$TEST_TMP/held"
if endless_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    VINABIKE_DB_COPY_WAIT=0 \
    FAKE_HELD_FILE="$TEST_TMP/held" \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010808_endless_copy.sql \
      --verify "$TEST_TMP/verification.sql" 2>&1
)"; then
  fail "A migration was applied while the history was held."
fi
assert_contains "$endless_output" "nothing was applied"
! grep -Fq 'WRITE 20260817010808_endless_copy.sql' "$FAKE_LOG" ||
  fail "A migration reached the write path while the history was held."

# A cloud session (no Postgres port) stamps the exact version with an insert
# through query.sh, never through the CLI's repair, and reads it back.
printf 'begin; select 5; commit;\n' \
  >"$FAKE_REPO/supabase/migrations/20260817010505_cloud_probe.sql"
cloud_output="$(
  cd "$FAKE_REPO"
  VINABIKE_DB_WRITE_CONFIRM=production \
    VINABIKE_DB_TRANSPORT=management-api \
    FAKE_LOG="$FAKE_LOG" \
    FAKE_STAMP_DIR="$FAKE_STAMP_DIR" \
    scripts/db/deploy_migration.sh \
      --migration supabase/migrations/20260817010505_cloud_probe.sql \
      --verify "$TEST_TMP/verification.sql"
)"
assert_contains "$cloud_output" "is APPLIED and verified"
grep -Fx 'WRITE 20260817010505_cloud_probe.sql' "$FAKE_LOG" >/dev/null ||
  fail "The cloud path did not apply the migration through query.sh."
grep -Fx 'API_STAMP 20260817010505' "$FAKE_LOG" >/dev/null ||
  fail "The cloud path did not stamp the exact version through query.sh."
! grep -Fxq 'STAMP 20260817010505' "$FAKE_LOG" ||
  fail "The cloud path called the CLI's repair, which needs a Postgres connection."

echo "Database migration workflow tests passed."
