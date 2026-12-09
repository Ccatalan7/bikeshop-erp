-- Rollback of 20261207230000_workshop_recovery_reviews_every_effect.sql (R-31).
--
-- Puts back, exactly as production had them on 2026-12-07 before R-31:
--   - the review, the packet opener and the list of reviewed triggers;
--   - the fourteen INSERT triggers without the hook;
-- and drops the helper. The recovery of the workshop graph then refuses
-- again on eight tables, as it did from 2026-12-04 to the deploy of R-31.
--
-- Apply only with the owner's reason to undo R-31, through
-- scripts/db/query.sh production --write (VINABIKE_DB_WRITE_CONFIRM=production).

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';
set local search_path = pg_catalog, public, pg_temp;

CREATE OR REPLACE FUNCTION public.workshop_restore_effects_review_internal(p_relation regclass)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    if v_trigger.review = 'hook'
       and position(public.workshop_restore_hook_when_internal(v_table, v_trigger.tgname)
                    in pg_get_triggerdef(v_trigger.oid)) > 0 then
      continue;
    end if;
    return 'trigger ' || v_trigger.tgname;
  end loop;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_suppress_internal(p_invocation_id uuid, p_relation regclass)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
  for v_trigger in
    select review.trigger_name, t.oid
      from public.workshop_restore_trigger_review_internal() review
      left join pg_trigger t on t.tgrelid = p_relation and t.tgname = review.trigger_name
        and not t.tgisinternal and t.tgenabled in ('O', 'A')
     where review.table_name = v_table and review.review = 'hook'
  loop
    if v_trigger.oid is null
       or position(public.workshop_restore_hook_when_internal(v_table, v_trigger.trigger_name)
                   in pg_get_triggerdef(v_trigger.oid)) = 0 then
      raise exception 'Recovery hook is missing on %.%', v_table, v_trigger.trigger_name
        using errcode = '22023';
    end if;
    insert into public.workshop_restore_effect_packets(invocation_id, relation_oid, trigger_name)
      values (p_invocation_id, p_relation, v_trigger.trigger_name);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_trigger_review_internal()
 RETURNS TABLE(table_name text, trigger_name name, review text, function_md5 text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_restore_trigger_review_without_private_copies_internal()
  union all select 'workshop_legacy_asset_copies', 'workshop_legacy_asset_copy_guard'::name,
    'keep', 'c9cf3791c21e9f75f9acc399a647a178'
$function$;

drop trigger if exists table_changes_broadcast_insert on public.customers;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.customers REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes();

drop trigger if exists trg_customers_greeting_default on public.customers;
CREATE TRIGGER trg_customers_greeting_default BEFORE INSERT ON public.customers FOR EACH ROW EXECUTE FUNCTION customer_greeting_default_internal();

drop trigger if exists trg_guard_customer_recent_duplicate on public.customers;
CREATE TRIGGER trg_guard_customer_recent_duplicate BEFORE INSERT ON public.customers FOR EACH ROW EXECUTE FUNCTION guard_customer_recent_duplicate();

drop trigger if exists table_changes_broadcast_insert on public.job_statuses;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.job_statuses REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes();

drop trigger if exists table_changes_broadcast_insert on public.mechanic_jobs;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.mechanic_jobs REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes();

drop trigger if exists table_changes_broadcast_insert on public.mechanic_job_bikes;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.mechanic_job_bikes REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes('job_id');

drop trigger if exists table_changes_broadcast_insert on public.mechanic_job_tasks;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.mechanic_job_tasks REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes('job_id');

drop trigger if exists table_changes_broadcast_insert on public.smart_tasks;
CREATE TRIGGER table_changes_broadcast_insert AFTER INSERT ON public.smart_tasks REFERENCING NEW TABLE AS changed_rows FOR EACH STATEMENT EXECUTE FUNCTION broadcast_table_changes('user:assigned_to');

drop trigger if exists trg_mechanic_job_status_transitions_accounting_gate on public.mechanic_job_status_transitions;
CREATE TRIGGER trg_mechanic_job_status_transitions_accounting_gate BEFORE INSERT ON public.mechanic_job_status_transitions FOR EACH ROW EXECUTE FUNCTION mechanic_job_status_transitions_accounting_gate();

drop trigger if exists trg_mechanic_job_status_transitions_freeze_stage on public.mechanic_job_status_transitions;
CREATE TRIGGER trg_mechanic_job_status_transitions_freeze_stage BEFORE INSERT ON public.mechanic_job_status_transitions FOR EACH ROW EXECUTE FUNCTION mechanic_job_status_transitions_freeze_stage();

drop trigger if exists trg_mechanic_job_status_transitions_notify_reopen on public.mechanic_job_status_transitions;
CREATE TRIGGER trg_mechanic_job_status_transitions_notify_reopen AFTER INSERT ON public.mechanic_job_status_transitions FOR EACH ROW EXECUTE FUNCTION mechanic_job_status_transitions_notify_reopen();

drop trigger if exists work_wake_insert on public.mechanic_job_status_transitions;
CREATE TRIGGER work_wake_insert AFTER INSERT ON public.mechanic_job_status_transitions FOR EACH ROW EXECUTE FUNCTION work_wake_from_row('workshop_notices');

drop trigger if exists work_wake_insert on public.mechanic_job_creations;
CREATE TRIGGER work_wake_insert AFTER INSERT ON public.mechanic_job_creations FOR EACH ROW WHEN ((new.job_id IS NOT NULL)) EXECUTE FUNCTION work_wake_from_row('workshop_notices');

drop trigger if exists work_wake_insert on public.mechanic_job_delivery_events;
CREATE TRIGGER work_wake_insert AFTER INSERT ON public.mechanic_job_delivery_events FOR EACH ROW WHEN ((new.event_kind = 'delivered'::text)) EXECUTE FUNCTION work_wake_from_row('workshop_notices');

drop function if exists public.workshop_restore_trigger_hooked_internal(text, name, text);

commit;
