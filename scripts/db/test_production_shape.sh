#!/usr/bin/env bash
# pgTAP against the shape of production, without its data.
#
# Usage: test_production_shape.sh [--reuse | --offline] [--apply <migration.sql>]... <test.sql>...
#
# The local database is not production: on 2026-11-02 it lacked 530 functions,
# 863 columns and 113 triggers that production has (`just db-drift`), so a
# pgTAP of the order, payment, purchase or inventory kernel run there proves
# the local bodies, not the live ones. This dumps production's structure only
# (`--schema-only`: no rows ever leave production), restores it into a
# disposable database of the local Supabase container, applies the candidate
# migrations in order, runs each test file there and drops the database.
# Nothing is written to production and the dump never touches the disk.
#
# The disposable database has no pg_net or vault: their functions are stubs
# that answer like an empty queue, so a trigger that posts a push or reads a
# secret runs instead of failing for a reason production does not have.
#
# --reuse keeps the restored structure as a template database of the local
# container (`forma_prod_plantilla`) and clones it for each run: the dump
# takes ~9 minutes through the pooler and is load on production, a clone
# takes seconds. The template remembers the last migration production had
# when it was dumped and the digest of the code that built it, and is
# rebuilt when either changed: a run never tests against a shape older than
# production, nor against a copy that lacks what this script now brings
# (reference rows, pg_cron). Use it while iterating on one change; without it
# every run dumps again, as before. Runs from several sessions or worktrees
# take turns with the template; each one tests in its own copy.
#
# --offline runs on the template that is already there and asks production
# nothing, not even its last migration: for whoever writes SQL without access
# to production, or from a network that does not reach it. It says where the
# template stands. It is for iterating: what is going to be deployed still
# needs its run with --reuse, which does compare with production.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

applies=()
tests=()
reuse=false
offline=false
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --reuse)
      reuse=true
      shift
      ;;
    --offline)
      reuse=true
      offline=true
      shift
      ;;
    --apply)
      [[ -f "${2:-}" ]] || die "--apply needs an existing migration file"
      applies+=("$2")
      shift 2
      ;;
    -h | --help)
      sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      [[ -f "$1" ]] || die "No such test file: $1"
      tests+=("$1")
      shift
      ;;
  esac
done
[[ "${#tests[@]}" -gt 0 ]] || die "Usage: test_production_shape.sh [--reuse | --offline] [--apply <migration.sql>]... <test.sql>..."

# Contracts every copy checks, whatever it was asked for. They are cheap and
# guard what no single suite owns: an INSERT trigger added to a table the
# workshop recovery writes made that recovery refuse in production for three
# days, unseen, because only its own suite looked (R-31, 2026-12-07).
readonly STANDING_TESTS=(supabase/tests/workshop_recovery_reviews_every_effect.sql)
for standing in "${STANDING_TESTS[@]}"; do
  standing_path="$DB_ROOT/$standing"
  already=false
  for requested in "${tests[@]}"; do
    [[ "$(cd "$(dirname "$requested")" && pwd)/$(basename "$requested")" == "$standing_path" ]] && already=true
  done
  [[ "$already" == true ]] || tests+=("$standing_path")
done
require_command docker
[[ "$offline" == true ]] || require_command psql

container="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -m1 '^supabase_db_' || true)"
[[ -n "$container" ]] || die "The local Supabase database is not running (scripts/db/ensure_local.sh)"

readonly SHAPE_PROJECT_REF="xzdvtzdqjeyqxnkqprtf"
if [[ "$offline" == false ]]; then
  configure_remote_pg production
  [[ "$PGUSER" == "postgres.$SHAPE_PROJECT_REF" ]] || die "The linked project is not the approved production project"
  export PGCONNECT_TIMEOUT=20 PGAPPNAME=vinabike_shape_test
fi

# The process id keeps two runs started in the same second apart: with the
# second alone, the later run failed to create the database, and its cleanup
# dropped the earlier run's copy mid-test (2026-12-09).
scratch="forma_prod_$(date +%s)_$$"
mkdir -p "$DB_ROOT/.tmp/db"
log="$DB_ROOT/.tmp/db/production-shape-$(date +%Y%m%d-%H%M%S)-$$.log"
# The template lock (--reuse): one for every worktree of this repository,
# kept in the git directory they share, because they all use this one
# container. It holds the owner's process id, so a lock left by a run that
# died is taken over instead of waited on forever.
template_lock="$(git -C "$DB_ROOT" rev-parse --path-format=absolute --git-common-dir)/vinabike-shape-template.lock"
template_lock_held=false
take_template_lock() {
  local owner waited=0
  until mkdir "$template_lock" 2>/dev/null; do
    owner="$(cat "$template_lock/pid" 2>/dev/null || true)"
    if [[ -n "$owner" ]] && ! ps -p "$owner" >/dev/null 2>&1; then
      echo "Taking over the template lock of a run that ended (pid $owner)"
      rm -f "$template_lock/pid"
      rmdir "$template_lock" 2>/dev/null || true
      continue
    fi
    if (( waited % 60 == 0 )); then
      echo "Waiting for another run to finish with the template (pid ${owner:-?})…"
    fi
    sleep 2
    waited=$((waited + 2))
  done
  echo "$$" > "$template_lock/pid"
  template_lock_held=true
}
release_template_lock() {
  [[ "$template_lock_held" == true ]] || return 0
  rm -f "$template_lock/pid"
  rmdir "$template_lock" 2>/dev/null || true
  template_lock_held=false
}
cleanup() {
  release_template_lock
  docker exec "$container" dropdb -U postgres --if-exists --force "$scratch" >/dev/null 2>&1 || true
}
trap cleanup EXIT

in_database() { docker exec -i "$container" psql -U postgres -d "$1" -X "${@:2}"; }
in_scratch() { in_database "$scratch" "$@"; }

# pg_restore always ends with its known errors, so the pipe's status says
# nothing; the dump's own status does. On 2026-11-20 the connection dropped
# mid-dump («SSL SYSCALL error: EOF detected»): the copy came out without
# half the tables and the migration failed on «relation … does not exist»,
# which reads like a defect of the migration.
dump_failed() {
  die "pg_dump of production stopped (exit $1) and the copy is incomplete, so whatever fails next is not your change. The connection most likely dropped: run it again."
}

# The rows of the global lookups that the structure points at (no tenant, no
# person): without them a foreign key fails for a reason production does not
# have — `purchase_invoices.source_document_kind` → `tax_invoice` did, the
# first day. Add a table here only if it is a fixed catalog.
# `bike_fact_spec_links` is the rule set of the part changes (27 rows, no
# tenant): without it every part_change pgTAP dies before its first assertion
# (2026-11-14). `chile_public_holidays` is the calendar of the business days:
# without it `supplier_order_morning_send` failed on «the holiday of 8
# December is skipped», a holiday production has (2026-12-07).
# `storage.buckets` are the ten buckets' settings (public or private, size
# and file types; no owner): without them every upload of a suite died on
# `objects_bucketId_fkey` and every read of a bucket's settings was NULL —
# six assertions of `workshop_command_outbox` and the private attachment
# and backup-image suites (2026-12-07, R-34). `product_spec_references` are
# the manufacturers' spec references (11 rows, no tenant) that a spec sheet
# may cite: without them a sheet that cites one died on its key (R-34).
readonly REFERENCE_TABLES=(public.purchase_source_document_kinds public.bike_fact_spec_links public.chile_public_holidays storage.buckets public.product_spec_references)
# The spec catalog is shared the same way: 901 definitions, 107 templates,
# 1.399 template fields and 1.675 values, all without a shop, seeded by the
# migrations. Without them 32 `product_spec_*` suites failed on «Una ficha
# necesita su plantilla», on the foreign key of a template field or on
# «chainring_bcd_mm cannot be zero» (2026-12-07, R-34).
readonly REFERENCE_SHARED_ROWS=(public.catalog_search_terms public.spec_definitions public.spec_templates public.spec_template_fields public.spec_definition_values)

# The stubs of pg_net and vault. They go into every copy, not only into the
# template: a stub added here works on the next run, without waiting for
# production to have a new migration. `vault.secrets` is what a suite reads
# to make sure it is not running against production; without it three suites
# died on their first line (2026-12-07).
apply_stubs() {
  in_database "$1" -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema if not exists net;
create table if not exists net.http_request_queue (id bigserial primary key, url text, body jsonb, headers jsonb);
create or replace function net.http_post(
  url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000
) returns bigint language sql as $$
  insert into net.http_request_queue (url, body, headers) values (url, body, headers) returning id
$$;
-- pg_net's answers, same columns: the cloud wake-up of problem reports reads
-- them, and its suite died on its first call without the table (R-126,
-- 2026-12-18). Empty in the copy: nothing ever answers.
create table if not exists net._http_response (
  id bigint, status_code integer, content_type text, headers jsonb, content text,
  timed_out boolean, error_msg text, created timestamptz not null default now());
create schema if not exists vault;
create table if not exists vault.decrypted_secrets (id uuid default gen_random_uuid(), name text, decrypted_secret text, created_at timestamptz default now());
create table if not exists vault.secrets (id uuid default gen_random_uuid(), name text, description text, secret text, key_id uuid, nonce bytea, created_at timestamptz default now(), updated_at timestamptz default now());
-- Supabase's own two writers, same signatures: a suite that stores a secret
-- with them, and a function that reads `decrypted_secrets`, meet (R-34).
create or replace function vault.create_secret(new_secret text, new_name text default null,
  new_description text default '', new_key_id uuid default null)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into vault.secrets (id, name, description, secret, key_id)
  values (v_id, new_name, new_description, new_secret, new_key_id);
  insert into vault.decrypted_secrets (id, name, decrypted_secret)
  values (v_id, new_name, new_secret);
  return v_id;
end;
$$;
create or replace function vault.update_secret(secret_id uuid, new_secret text default null,
  new_name text default null, new_description text default null, new_key_id uuid default null)
returns void language plpgsql as $$
begin
  update vault.secrets
     set secret = coalesce(new_secret, secret), name = coalesce(new_name, name),
         description = coalesce(new_description, description), key_id = coalesce(new_key_id, key_id),
         updated_at = now()
   where id = secret_id;
  update vault.decrypted_secrets
     set decrypted_secret = coalesce(new_secret, decrypted_secret), name = coalesce(new_name, name)
   where id = secret_id;
end;
$$;
-- Realtime: production's messages (partitioned by day, as hosted; a suite
-- creates its day) and its `send`, same body. Without them every broadcast
-- of the live notices returned at its first line and their suites could not
-- run (2026-12-07, R-34).
create schema if not exists realtime;
create table if not exists realtime.messages (
  topic text not null,
  extension text not null,
  payload jsonb,
  event text,
  private boolean default false,
  updated_at timestamp not null default timezone('utc', clock_timestamp()),
  inserted_at timestamp not null default timezone('utc', clock_timestamp()),
  id uuid not null default gen_random_uuid(),
  binary_payload bytea,
  skip_broadcast boolean not null default false,
  expires_at timestamp
) partition by range (inserted_at);
create or replace function realtime.topic() returns text language sql stable as $$
  select nullif(current_setting('realtime.topic', true), '')::text
$$;
alter table realtime.messages enable row level security;
create or replace function realtime.send(payload jsonb, event text, topic text, private boolean default true)
returns void language plpgsql as $$
declare
  generated_id uuid;
  final_payload jsonb;
begin
  begin
    generated_id := gen_random_uuid();
    if jsonb_typeof(payload) <> 'object' or payload ? 'id' then
      final_payload := payload;
    else
      final_payload := jsonb_set(payload, '{id}', to_jsonb(generated_id));
    end if;
    execute format('SET LOCAL realtime.topic TO %L', topic);
    insert into realtime.messages (id, payload, event, topic, private, extension)
    values (generated_id, final_payload, event, topic, private, 'broadcast');
  exception
    when others then
      raise warning 'WarnSendingBroadcastMessage: %', sqlerrm;
  end;
end;
$$;
-- net and realtime are open to clients in production (RLS filters
-- realtime's rows); Vault is read by the service role only, as there.
grant usage on schema net, realtime to public;
grant all on all tables in schema net, realtime to public;
grant all on all sequences in schema net to public;
revoke all on schema vault from public;
revoke all on all tables in schema vault from public;
revoke execute on all functions in schema vault from public;
grant usage on schema vault to service_role;
grant all on all tables in schema vault to service_role;
grant execute on all functions in schema vault to service_role;
-- A structure dump leaves materialized views unfilled, and reading one then
-- fails («has not been populated»); filled here, each on its own (R-34).
do $refresh$
declare
  v_view record;
begin
  for v_view in select schemaname, matviewname from pg_matviews where not ispopulated loop
    begin
      execute format('refresh materialized view %I.%I', v_view.schemaname, v_view.matviewname);
    exception when others then
      raise warning 'refresh of %.% failed: %', v_view.schemaname, v_view.matviewname, sqlerrm;
    end;
  end loop;
end;
$refresh$;
SQL
}

# Production's structure, restored into a new database of the local container.
build_structure_into() {
  local target="$1" dump_status restore_errors table
  docker exec "$container" createdb -U postgres "$target"
  in_database "$target" -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema if not exists extensions;
create extension if not exists vector schema public;
create extension if not exists pg_trgm schema public;
create extension if not exists unaccent schema public;
create extension if not exists fuzzystrmatch schema public;
create extension if not exists pgcrypto schema extensions;
create extension if not exists "uuid-ossp" schema extensions;
create extension if not exists pgtap schema extensions;
SQL
  apply_stubs "$target"

  echo "Dumping production structure (no rows)…"
  dump_status=0
  docker exec -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE \
    -e PGCONNECT_TIMEOUT -e PGAPPNAME "$container" \
    pg_dump --schema-only --format=custom --no-owner \
      --schema=public --schema=private --schema=assistant_runtime --schema=auth --schema=storage |
    docker exec -i "$container" pg_restore -U postgres -d "$target" --no-owner \
      >"$log" 2>&1 || dump_status="${PIPESTATUS[0]}"
  [[ "$dump_status" == 0 ]] || dump_failed "$dump_status"
  restore_errors="$(grep -c '^pg_restore: error' "$log" || true)"
  echo "Restored production structure into $target (pg_restore errors: $restore_errors, see $log)"

  for table in "${REFERENCE_TABLES[@]}"; do
    dump_status=0
    docker exec -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE \
      -e PGCONNECT_TIMEOUT -e PGAPPNAME "$container" \
      pg_dump --data-only --format=custom --no-owner --table="$table" |
      docker exec -i "$container" pg_restore -U postgres -d "$target" --no-owner --disable-triggers \
        >>"$log" 2>&1 || dump_status="${PIPESTATUS[0]}"
    [[ "$dump_status" == 0 ]] || dump_failed "$dump_status"
  done

  # A table that also holds each shop's own rows gives only the rows of no
  # shop: the shared catalog every shop reads. Without the shared words of
  # the search (`catalog_search_terms`, 119 rows that its migrations seed)
  # the copy answered «{}» to every search that leans on them, and 35
  # assertions of the catalog_search_* files failed for a reason production
  # does not have (2026-12-04).
  for table in "${REFERENCE_SHARED_ROWS[@]}"; do
    dump_status=0
    docker exec -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE \
      -e PGCONNECT_TIMEOUT -e PGAPPNAME "$container" \
      psql -X -q -v ON_ERROR_STOP=1 \
        -c "begin transaction read only" \
        -c "copy (select * from $table where tenant_id is null) to stdout" \
        -c "rollback" |
      docker exec -i "$container" psql -U postgres -d "$target" -X -q -v ON_ERROR_STOP=1 \
        -c "set session_replication_role = replica" \
        -c "copy $table from stdin" >>"$log" 2>&1 || dump_status="${PIPESTATUS[0]}"
    [[ "$dump_status" == 0 ]] || dump_failed "$dump_status"
  done

  # Who may read which Broadcast topic: production's policies on
  # realtime.messages, rebuilt on the stub table. Supabase manages that
  # schema and it is not dumped; the policies come from our migrations, so
  # they are read, not copied into this script (2026-12-07, R-34).
  local policy_status=0
  { docker exec -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE \
    -e PGCONNECT_TIMEOUT -e PGAPPNAME "$container" \
    psql -X -q -At -v ON_ERROR_STOP=1 \
      -c "begin transaction read only" \
      -c "select format('drop policy if exists %I on realtime.messages; create policy %I on realtime.messages as %s for %s to %s using (%s)%s;',
            policy.polname, policy.polname,
            case when policy.polpermissive then 'permissive' else 'restrictive' end,
            case policy.polcmd when 'r' then 'select' when 'a' then 'insert' when 'w' then 'update' when 'd' then 'delete' else 'all' end,
            coalesce((select string_agg(quote_ident(role.rolname), ', ') from pg_roles role where role.oid = any(policy.polroles)), 'public'),
            coalesce(pg_get_expr(policy.polqual, policy.polrelid), 'true'),
            coalesce(' with check (' || pg_get_expr(policy.polwithcheck, policy.polrelid) || ')', ''))
          from pg_policy policy where policy.polrelid = 'realtime.messages'::regclass" \
      -c "rollback" |
    docker exec -i "$container" psql -U postgres -d "$target" -X -q -v ON_ERROR_STOP=1 >>"$log" 2>&1
  } || policy_status=$?
  # Either side failing leaves a copy that answers who-may-read wrongly.
  [[ "$policy_status" == 0 ]] ||
    die "Could not rebuild production's realtime policies in the copy (exit $policy_status, see $log)"

  # pg_cron can live only in the `postgres` database, so no copy has it: its
  # two tables and schedule/unschedule are rebuilt here, with production's
  # jobs (23 on 2026-12-07; their commands call functions and carry no
  # credentials). Built with the template, not on every run, so a copy of an
  # older template keeps having no cron at all instead of an empty one.
  # Suites that check what runs on a schedule read these rows (R-34).
  in_database "$target" -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
create schema if not exists cron;
create sequence if not exists cron.jobid_seq;
create sequence if not exists cron.runid_seq;
create table if not exists cron.job (
  jobid bigint primary key default nextval('cron.jobid_seq'),
  schedule text not null,
  command text not null,
  nodename text not null default 'localhost',
  nodeport integer not null default coalesce(inet_server_port(), 5432),
  database text not null default current_database(),
  username text not null default current_user,
  active boolean not null default true,
  jobname text
);
create unique index if not exists jobname_username_uniq on cron.job (jobname, username);
create table if not exists cron.job_run_details (
  jobid bigint,
  runid bigint primary key default nextval('cron.runid_seq'),
  job_pid integer,
  database text,
  username text,
  command text,
  status text,
  return_message text,
  start_time timestamptz,
  end_time timestamptz
);
create or replace function cron.schedule(job_name text, schedule text, command text)
returns bigint language sql as $$
  insert into cron.job (jobname, schedule, command)
  values (job_name, schedule, command)
  on conflict (jobname, username)
  do update set schedule = excluded.schedule, command = excluded.command
  returning jobid
$$;
create or replace function cron.schedule(schedule text, command text)
returns bigint language sql as $$
  insert into cron.job (schedule, command) values (schedule, command) returning jobid
$$;
create or replace function cron.unschedule(job_id bigint)
returns boolean language sql as $$
  with gone as (delete from cron.job where jobid = job_id returning 1)
  select exists (select 1 from gone)
$$;
create or replace function cron.unschedule(job_name text)
returns boolean language sql as $$
  with gone as (delete from cron.job where jobname = job_name and username = current_user returning 1)
  select exists (select 1 from gone)
$$;
SQL
  local cron_status=0
  { docker exec -e PGHOST -e PGPORT -e PGUSER -e PGPASSWORD -e PGDATABASE \
    -e PGCONNECT_TIMEOUT -e PGAPPNAME "$container" \
    psql -X -q -v ON_ERROR_STOP=1 \
      -c "begin transaction read only" \
      -c "copy (select jobid, schedule, command, nodename, nodeport, database, username, active, jobname from cron.job) to stdout" \
      -c "rollback" |
    docker exec -i "$container" psql -U postgres -d "$target" -X -q -v ON_ERROR_STOP=1 \
      -c "copy cron.job (jobid, schedule, command, nodename, nodeport, database, username, active, jobname) from stdin" \
      -c "select setval('cron.jobid_seq', greatest((select max(jobid) from cron.job), 1))" \
      >>"$log" 2>&1
  } || cron_status=$?
  [[ "$cron_status" == 0 ]] ||
    die "Could not copy production's scheduled jobs into the copy (exit $cron_status, see $log)"

  # The grants come with the dump (the same roles exist in the local stack),
  # so a test of who may call what answers as production does.
  in_database "$target" -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
grant usage on schema extensions to anon, authenticated, service_role;
SQL
}

if [[ "$reuse" == true ]]; then
  # The template is only as good as the day it was dumped: it carries the
  # last migration production had then, and is rebuilt when production has
  # another one now.
  readonly TEMPLATE_DB="forma_prod_plantilla"
  # Reading the stamp, rebuilding and cloning hold the template lock. On
  # 2026-12-10 two sessions found the template stale at once: the second
  # dropped it with --force while the first was restoring into it, and the
  # first went on to stamp a half-built copy. A run that waits finds the
  # stamp fresh and reuses it.
  take_template_lock
  template_stamp="$(in_database postgres -At -c \
    "select coalesce(shobj_description(oid, 'pg_database'), '') from pg_database where datname = '$TEMPLATE_DB'" 2>/dev/null || true)"
  if [[ "$offline" == true ]]; then
    [[ -n "$template_stamp" ]] ||
      die "There is no finished template to use offline: one run with --reuse leaves it, where production answers"
    echo "Offline, production was not asked. $TEMPLATE_DB as it is: $template_stamp"
  else
    # The stamp is the last migration, how many there are and a fingerprint of all of
    # them: a migration applied after one with a higher number (R-121's four went in
    # after 20261218222000, 2026-12-18) leaves the maximum where it was, and a stamp of
    # only the maximum reused a copy without them.
    production_stamp="$(bash "$DB_ROOT/scripts/db/query.sh" production --format csv --max-rows 0 \
      --sql "select coalesce(max(version)::text, 'none') || '.' || count(*) || '.' || left(md5(coalesce(string_agg(version::text, ',' order by version), '')), 8) as stamp from supabase_migrations.schema_migrations" |
      tail -n 1 | tr -d '\r"')"
    [[ "$production_stamp" =~ ^[0-9]+\.[0-9]+\.[0-9a-f]{8}$ ]] || die "Could not read production's migrations (got '$production_stamp')"
    # What the template brings besides production's structure (reference rows,
    # pg_cron, realtime policies) is written in this script: a template built
    # by an older version lacks it and fails suites for a reason production
    # does not have (2026-12-07: the shared spec catalog, added that morning,
    # stayed out of every reused copy until production moved). Only the code
    # that builds it counts: with the digest of the whole file, fixing how the
    # results are counted dumped production again, ten minutes (2026-12-19).
    template_builder="$(sed -n '/^readonly REFERENCE_TABLES=/,/^if \[\[ "\$reuse" == true \]\]; then$/p' "${BASH_SOURCE[0]}" |
      grep -vE '^[[:space:]]*(#|$)')"
    [[ "$template_builder" == *'build_structure_into() {'* ]] || die "Could not read the code that builds the template"
    runner_digest="$(sha256_text "$template_builder" | cut -c1-16)"
    wanted_stamp="production=$production_stamp runner=$runner_digest"
    if [[ "$template_stamp" == "$wanted_stamp" ]]; then
      echo "Reusing the structure dumped at production migration $production_stamp ($TEMPLATE_DB)"
    else
      [[ -z "$template_stamp" ]] || echo "Rebuilding $TEMPLATE_DB: it was built as '$template_stamp', this run wants '$wanted_stamp'"
      docker exec "$container" dropdb -U postgres --if-exists --force "$TEMPLATE_DB" >/dev/null
      build_structure_into "$TEMPLATE_DB"
      # Stamped last: a dump that stopped half way leaves no stamp and is
      # rebuilt by the next run.
      in_database postgres -q -v ON_ERROR_STOP=1 -c \
        "comment on database $TEMPLATE_DB is '$wanted_stamp'" >/dev/null
    fi
  fi
  docker exec "$container" createdb -U postgres -T "$TEMPLATE_DB" "$scratch"
  release_template_lock
else
  build_structure_into "$scratch"
fi

# A database's own settings are not copied from its template.
in_database postgres -q -v ON_ERROR_STOP=1 -c \
  "alter database \"$scratch\" set search_path = public, extensions" >/dev/null
apply_stubs "$scratch"

# macOS bash 3.2 treats an empty array as unbound under set -u.
for migration in ${applies[@]+"${applies[@]}"}; do
  echo "Applying ${migration#"$DB_ROOT/"}"
  in_scratch -q -v ON_ERROR_STOP=1 -f - <"$migration" >>"$log" 2>&1 ||
    { tail -20 "$log" >&2; die "Migration failed in the production-shaped database: $migration"; }
done

# A suite read from stdin inside the container cannot reach the files its
# `\ir` lines name, so they are inlined here, resolved against the suite's own
# folder as psql does. Before, every include failed with psql's lowercase
# «error:», which no count saw, and 21 spec suites fell over later for a
# reason production does not have (2026-12-07, R-34).
expand_includes() {
  local file="$1" dir line target
  dir="$(cd "$(dirname "$file")" && pwd)"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^\\ir[[:space:]]+([^[:space:]]+)[[:space:]]*$ ]]; then
      target="${BASH_REMATCH[1]}"
      [[ "$target" == /* ]] || target="$dir/$target"
      [[ -f "$target" ]] || die "Include not found: $line (in ${file#"$DB_ROOT/"})"
      expand_includes "$target"
    else
      printf '%s\n' "$line"
    fi
  done <"$file"
}

failed=0

# deploy_migration.sh runs these once the SQL is already in production, and
# then refuses to stamp it. A list that decided on its own which invoices
# count as a sale got that far with every suite green here (2026-12-19).
output="$(in_scratch -q -At -v ON_ERROR_STOP=0 -f - <"$DB_ROOT/scripts/db/deploy_invariants.sql" 2>&1 || true)"
printf '%s\n' "$output" >>"$log"
if printf '%s\n' "$output" | grep -qE '(^|: )(ERROR|FATAL):|: error:'; then
  failed=1
  echo "scripts/db/deploy_invariants.sql .. FAILED"
  printf '%s\n' "$output" | grep -vxE '1?' | sed -n '1,40p' || true
else
  echo "scripts/db/deploy_invariants.sql .. ok"
fi

for test_file in "${tests[@]}"; do
  output="$(expand_includes "$test_file" | in_scratch -q -At -v ON_ERROR_STOP=0 -f - 2>&1 || true)"
  printf '%s\n' "$output" >>"$log"
  planned="$(printf '%s\n' "$output" | sed -nE 's/^1\.\.([0-9]+)$/\1/p' | head -1)"
  # psql escribe «psql:<stdin>:» y el aviso por separado: un «ok» puede caer en
  # medio y quedar con ese prefijo. Sin contarlo, 79 aciertos salían «FAILED
  # (ok 78, not ok 0)» (2026-12-19).
  passed="$(printf '%s\n' "$output" | grep -cE '^(psql:<stdin>:)?ok [0-9]+' || true)"
  not_ok="$(printf '%s\n' "$output" | grep -cE '^(psql:<stdin>:)?not ok [0-9]+' || true)"
  errors="$(printf '%s\n' "$output" | grep -cE '^(psql:.*)?ERROR:|^psql:[^ ]*: error:' || true)"
  if [[ -n "$planned" && "$passed" == "$planned" && "$not_ok" == 0 && "$errors" == 0 ]]; then
    echo "${test_file#"$DB_ROOT/"} .. ok ($passed/$planned)"
  else
    failed=1
    echo "${test_file#"$DB_ROOT/"} .. FAILED (ok $passed, not ok $not_ok, errors $errors, plan ${planned:-?})"
    # Warnings and notices are left out: the stub's broadcasts warn once per
    # change and used to fill the 40 lines before the first `not ok`. `sed`
    # reads to the end, where `head` closed the pipe early and, under
    # pipefail, ended the whole run after the first long failure without
    # running the rest (2026-12-07).
    printf '%s\n' "$output" |
      grep -E '^(not ok|#|psql:[^ ]*: (ERROR|FATAL|error):|ERROR:|DETAIL:|CONTEXT:|HINT:)' |
      sed -n '1,40p' || true
  fi
done
echo "Full output: ${log#"$DB_ROOT/"}"
exit "$failed"
