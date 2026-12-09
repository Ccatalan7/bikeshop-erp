-- R-31: recovering the workshop graph had been refusing since 2026-12-04
-- (docs/development/AGENT_ROOT_FIX_PLAN.md).
--
-- Recovering a job from a backup (`restore_workshop_graph`) writes 40 tables
-- and only runs the effects someone reviewed: a validator registered as `keep`
-- with the md5 of its function, or a trigger carrying the clause
-- `WHEN (NOT workshop_restore_effect_suppressed(<table>, <trigger>))` and
-- registered as `hook`, which the recovery turns off for its own statement.
-- Any other INSERT trigger makes it refuse before writing anything
-- («tiene un efecto que la recuperación no revisó»).
--
-- Measured in production on 2026-12-07: 15 INSERT triggers on 8 of the 40
-- tables were reviewed by nobody, so the recovery refused on customers,
-- statuses, jobs, job bikes, tasks, creations, deliveries, status changes and
-- smart tasks:
--   - `table_changes_broadcast_insert` on six tables (live notices,
--     20261204090000);
--   - `work_wake_insert` on creations, deliveries and status changes (the
--     single pass, 20261204100000);
--   - the default greeting and the recent-duplicate guard of customers;
--   - the default stage of a status (B0.1), and the frozen stage, the
--     accounting gate and the reopen notice of a status change (B4.1, B5.1,
--     B4.2), all from 2026-12-07.
-- Nobody noticed because the suite that guards this could run nowhere: the
-- production-shaped copy had no `vault.secrets`, which the suite reads to
-- make sure it is not in production, and the local database lags behind.
--
-- What changes:
--   1. A hook is the WHEN clause itself. A trigger that carries it is
--      reviewed and turned off during the recovery, without a row in the
--      list: the list made every new trigger a second edit in a central
--      function, and rolling a block back left a row that made the recovery
--      fail («Recovery hook is missing»). The rows already in the list keep
--      being checked as before.
--   2. The clause may close a condition the trigger already had:
--      `WHEN ((<condition>) AND (NOT workshop_restore_effect_suppressed(…)))`.
--      Before, a trigger with its own WHEN could not be hooked at all.
--      Only the last operand of a top-level AND counts; inside an OR it does
--      not turn the trigger off, so it is not accepted.
--   3. The 14 effects above carry the clause: the recovery puts back what was
--      there, byte for byte, without broadcasting, waking the single pass,
--      notifying a reopen, re-deriving a greeting or a frozen stage, or
--      rejecting a customer restored next to one created ten minutes ago.
--   4. The default stage of a status runs during the recovery (`keep`): a
--      backup from before B0.1 has no stage, and the trigger is what gives
--      it one.
--
-- The suite `workshop_recovery_reviews_every_effect` runs in every copy of
-- `scripts/db/test_production_shape.sh` (2026-12-07): a new INSERT trigger on
-- a table the recovery writes fails there before reaching production.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- 1 and 2. Whether a trigger definition carries the hook.
create or replace function public.workshop_restore_trigger_hooked_internal(
  p_table text,
  p_trigger name,
  p_definition text
)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- Alone: ` WHEN ((NOT workshop_restore_effect_suppressed('t'::regclass, 'n'::name))) `.
  -- Closing a condition: `… AND (NOT workshop_restore_effect_suppressed('t'::regclass,
  -- 'n'::name)))) EXECUTE `, where the four parentheses close the call, the
  -- NOT, the AND and the WHEN: the hook is the last operand of the top-level
  -- AND. Inside an OR there would be one more parenthesis, and no match.
  select position(public.workshop_restore_hook_when_internal(p_table, p_trigger) in p_definition) > 0
      or position(format(
           ' AND (NOT workshop_restore_effect_suppressed(%L::regclass, %L::name)))) EXECUTE ',
           p_table, p_trigger) in p_definition) > 0
$function$;

revoke all on function public.workshop_restore_trigger_hooked_internal(text, name, text)
  from public, anon, authenticated;

create or replace function public.workshop_restore_effects_review_internal(p_relation regclass)
returns text
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_table text;
  v_trigger record;
begin
  select c.relname into v_table from pg_class c
   where c.oid = p_relation and c.relnamespace = 'public'::regnamespace
     and c.relkind = 'r' and not c.relispartition;
  if v_table is null then return 'relation'; end if;
  if exists (select 1 from pg_rewrite r where r.ev_class = p_relation
              and r.ev_type = '3' and r.ev_enabled in ('O', 'A')) then
    return 'rule';
  end if;
  for v_trigger in
    select t.oid, t.tgname, t.tgqual, review.review, review.function_md5,
      md5(replace(pg_get_functiondef(t.tgfoid), E'\r\n', E'\n')) as actual_md5
      from pg_trigger t
      left join public.workshop_restore_trigger_review_internal() review
        on review.table_name = v_table and review.trigger_name = t.tgname
     where t.tgrelid = p_relation and not t.tgisinternal
       and t.tgenabled in ('O', 'A') and (t.tgtype::integer & 4) <> 0
  loop
    if v_trigger.review = 'keep' and v_trigger.tgqual is null
       and v_trigger.actual_md5 = v_trigger.function_md5 then
      continue;
    end if;
    -- A hook is the WHEN clause itself (R-31, 2026-12-07).
    if public.workshop_restore_trigger_hooked_internal(
         v_table, v_trigger.tgname, pg_get_triggerdef(v_trigger.oid)) then
      continue;
    end if;
    return 'trigger ' || v_trigger.tgname;
  end loop;
  return null;
end;
$function$;

create or replace function public.workshop_restore_suppress_internal(p_invocation_id uuid, p_relation regclass)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_table text;
  v_trigger record;
  v_count integer := 0;
begin
  select c.relname into v_table from pg_class c
   where c.oid = p_relation and c.relnamespace = 'public'::regnamespace;
  if v_table is null or pg_trigger_depth() <> 0
     or not exists (select 1 from public.workshop_restore_invocations i
                     where i.id = p_invocation_id and i.transaction_id = txid_current()
                       and i.backend_pid = pg_backend_pid())
     or exists (select 1 from public.workshop_restore_effect_packets p
                 where p.invocation_id = p_invocation_id) then
    raise exception 'Invalid or unclosed recovery packet' using errcode = '22023';
  end if;
  -- A trigger the list names as a hook must still exist and carry it.
  for v_trigger in
    select review.trigger_name, t.oid
      from public.workshop_restore_trigger_review_internal() review
      left join pg_trigger t on t.tgrelid = p_relation and t.tgname = review.trigger_name
        and not t.tgisinternal and t.tgenabled in ('O', 'A')
     where review.table_name = v_table and review.review = 'hook'
  loop
    if v_trigger.oid is null
       or not public.workshop_restore_trigger_hooked_internal(
         v_table, v_trigger.trigger_name, pg_get_triggerdef(v_trigger.oid)) then
      raise exception 'Recovery hook is missing on %.%', v_table, v_trigger.trigger_name
        using errcode = '22023';
    end if;
  end loop;
  -- Every trigger of the relation that carries the hook is turned off for
  -- the next statement, listed or not (R-31, 2026-12-07).
  for v_trigger in
    select t.tgname
      from pg_trigger t
     where t.tgrelid = p_relation and not t.tgisinternal and t.tgenabled in ('O', 'A')
       and public.workshop_restore_trigger_hooked_internal(v_table, t.tgname, pg_get_triggerdef(t.oid))
     order by t.tgname
  loop
    insert into public.workshop_restore_effect_packets(invocation_id, relation_oid, trigger_name)
      values (p_invocation_id, p_relation, v_trigger.tgname);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- 4. The default stage of a status runs during the recovery.
create or replace function public.workshop_restore_trigger_review_internal()
returns table(table_name text, trigger_name name, review text, function_md5 text)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select * from public.workshop_restore_trigger_review_without_private_copies_internal()
  union all select 'workshop_legacy_asset_copies', 'workshop_legacy_asset_copy_guard'::name,
    'keep', 'c9cf3791c21e9f75f9acc399a647a178'
  -- A backup from before B0.1 has no stage: this trigger gives it one
  -- (R-31, 2026-12-07).
  union all select 'job_statuses', 'trg_job_statuses_default_stage'::name,
    'keep', 'b79704811ba261e463cdaddee69efde4'
$function$;

-- 3. The effects carry the hook. Each definition is taken as production has
-- it and only gains the clause; a trigger that is missing, disabled, or whose
-- WHEN is not the one expected stops the migration.
do $hook$
declare
  v_spec record;
  v_oid oid;
  v_qual text;
  v_enabled "char";
  v_definition text;
  v_hooked integer := 0;
begin
  perform set_config('search_path', 'pg_catalog, public, pg_temp', true);
  for v_spec in
    select * from (values
      ('customers', 'table_changes_broadcast_insert', null::text),
      ('customers', 'trg_customers_greeting_default', null),
      ('customers', 'trg_guard_customer_recent_duplicate', null),
      ('job_statuses', 'table_changes_broadcast_insert', null),
      ('mechanic_jobs', 'table_changes_broadcast_insert', null),
      ('mechanic_job_bikes', 'table_changes_broadcast_insert', null),
      ('mechanic_job_tasks', 'table_changes_broadcast_insert', null),
      ('smart_tasks', 'table_changes_broadcast_insert', null),
      ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_accounting_gate', null),
      ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_freeze_stage', null),
      ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_notify_reopen', null),
      ('mechanic_job_status_transitions', 'work_wake_insert', null),
      ('mechanic_job_creations', 'work_wake_insert', '(new.job_id IS NOT NULL)'),
      ('mechanic_job_delivery_events', 'work_wake_insert', '(new.event_kind = ''delivered''::text)')
    ) as spec(table_name, trigger_name, current_when)
  loop
    select t.oid, t.tgenabled into v_oid, v_enabled
      from pg_trigger t
     where t.tgrelid = to_regclass('public.' || v_spec.table_name)
       and t.tgname = v_spec.trigger_name and not t.tgisinternal;
    if v_oid is null or v_enabled <> 'O' then
      raise exception 'R-31: trigger %.% is missing or not enabled for origin writes',
        v_spec.table_name, v_spec.trigger_name;
    end if;
    v_definition := pg_get_triggerdef(v_oid);
    if public.workshop_restore_trigger_hooked_internal(v_spec.table_name, v_spec.trigger_name, v_definition) then
      -- Applied twice: already hooked.
      v_hooked := v_hooked + 1;
      continue;
    end if;
    if position(' EXECUTE FUNCTION ' in v_definition) = 0 then
      raise exception 'R-31: unexpected definition of %.%', v_spec.table_name, v_spec.trigger_name;
    end if;
    v_qual := substring(v_definition from ' WHEN \((.*)\) EXECUTE FUNCTION ');
    if v_qual is distinct from v_spec.current_when then
      raise exception 'R-31: %.% has WHEN % and % was expected',
        v_spec.table_name, v_spec.trigger_name, coalesce(v_qual, 'none'), coalesce(v_spec.current_when, 'none');
    end if;
    execute format('drop trigger %I on public.%I', v_spec.trigger_name, v_spec.table_name);
    if v_spec.current_when is null then
      execute regexp_replace(v_definition, ' EXECUTE FUNCTION ',
        format(' WHEN (NOT public.workshop_restore_effect_suppressed(%L::regclass, %L::name)) EXECUTE FUNCTION ',
          'public.' || v_spec.table_name, v_spec.trigger_name));
    else
      execute replace(v_definition,
        format(' WHEN (%s) EXECUTE FUNCTION ', v_spec.current_when),
        format(' WHEN (%s AND NOT public.workshop_restore_effect_suppressed(%L::regclass, %L::name)) EXECUTE FUNCTION ',
          v_spec.current_when, 'public.' || v_spec.table_name, v_spec.trigger_name));
    end if;
    select t.oid into v_oid
      from pg_trigger t
     where t.tgrelid = to_regclass('public.' || v_spec.table_name)
       and t.tgname = v_spec.trigger_name and not t.tgisinternal;
    if v_oid is null
       or not public.workshop_restore_trigger_hooked_internal(
         v_spec.table_name, v_spec.trigger_name, pg_get_triggerdef(v_oid)) then
      raise exception 'R-31: the hook did not render as reviewed on %.%',
        v_spec.table_name, v_spec.trigger_name;
    end if;
    v_hooked := v_hooked + 1;
  end loop;
  if v_hooked <> 14 then
    raise exception 'R-31: expected 14 hooked effects, got %', v_hooked;
  end if;
end;
$hook$;

-- Nothing the recovery writes may be left unreviewed.
do $check$
declare
  v_open text;
begin
  select string_agg(g.table_name || ': ' || review.reason, '; ' order by g.ord)
    into v_open
    from public.workshop_restore_tables_internal() g
    cross join lateral (
      select public.workshop_restore_effects_review_internal(to_regclass('public.' || g.table_name)) as reason
    ) review
   where g.policy <> 'preserve' and review.reason is not null;
  if v_open is not null then
    raise exception 'R-31: the recovery still refuses on %', v_open;
  end if;
end;
$check$;

commit;
