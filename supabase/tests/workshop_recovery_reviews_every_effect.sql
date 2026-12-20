-- R-31: recovering the workshop graph runs only reviewed effects, and every
-- INSERT trigger on a table it writes is reviewed.
--
-- `scripts/db/test_production_shape.sh` runs this file in every copy, after
-- the suites it was asked for: a migration that adds an INSERT trigger to a
-- table the recovery writes fails here, before production. The fix it asks
-- for is in the message of the first assertion.
--
-- Transactional: a probe table and its triggers, rolled back at the end.
begin;

-- R-129. Las copias anteriores a la migración y la vuelta atrás siguen
-- comprobando los efectos. La suite del contrato exige además su instalación.
select to_regprocedure('public.workshop_backup_policy_issues_internal()') is not null as classified \gset
\if :classified
select plan(15);
select is(
  (select string_agg(table_name || ' (' || issue || ')', ', ' order by table_name)
     from public.workshop_backup_policy_issues_internal()),
  null::text,
  'Toda tabla de public con tenant_id necesita una decisión. Actualiza workshop_backup_policy_internal() '
  || 'en la misma migración con la razón para recuperar, conservar o excluir cada tabla indicada.'
);
\else
select plan(14);
\endif

-- 1. The standing contract.
select is(
  (select string_agg(g.table_name || ' (' || review.reason || ')', ', ' order by g.ord)
     from public.workshop_restore_tables_internal() g
     cross join lateral (
       select public.workshop_restore_effects_review_internal(to_regclass('public.' || g.table_name)) as reason
     ) review
    where g.policy <> 'preserve' and review.reason is not null),
  null::text,
  'every INSERT trigger on a table the recovery writes is reviewed. If not: add '
  || 'WHEN (NOT public.workshop_restore_effect_suppressed(''public.<table>''::regclass, ''<trigger>''::name)) '
  || 'to an effect (it closes an existing condition with AND), or register a validator as keep '
  || 'in workshop_restore_trigger_review_internal()'
);

select is(
  (select count(*)::integer
     from (values
       ('customers', 'table_changes_broadcast_insert'),
       ('customers', 'trg_customers_greeting_default'),
       ('customers', 'trg_guard_customer_recent_duplicate'),
       ('job_statuses', 'table_changes_broadcast_insert'),
       ('mechanic_jobs', 'table_changes_broadcast_insert'),
       ('mechanic_job_bikes', 'table_changes_broadcast_insert'),
       ('mechanic_job_tasks', 'table_changes_broadcast_insert'),
       ('smart_tasks', 'table_changes_broadcast_insert'),
       ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_accounting_gate'),
       ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_freeze_stage'),
       ('mechanic_job_status_transitions', 'trg_mechanic_job_status_transitions_notify_reopen'),
       ('mechanic_job_status_transitions', 'work_wake_insert'),
       ('mechanic_job_creations', 'work_wake_insert'),
       ('mechanic_job_delivery_events', 'work_wake_insert')
     ) as spec(table_name, trigger_name)
     join pg_trigger t
       on t.tgrelid = to_regclass('public.' || spec.table_name)
      and t.tgname = spec.trigger_name and not t.tgisinternal
    where public.workshop_restore_trigger_hooked_internal(
      spec.table_name, spec.trigger_name, pg_get_triggerdef(t.oid))),
  14,
  'the fourteen effects of 2026-12-04 and 2026-12-07 carry the hook'
);

select ok(
  (select pg_get_triggerdef(t.oid)
     from pg_trigger t
    where t.tgrelid = 'public.mechanic_job_creations'::regclass
      and t.tgname = 'work_wake_insert')
    like '%WHEN (((new.job_id IS NOT NULL) AND (NOT workshop_restore_effect_suppressed(%',
  'a hooked effect keeps the condition it had: creations without a job still do not wake the pass'
);

select ok(
  exists (
    select 1 from public.workshop_restore_trigger_review_internal() review
     where review.table_name = 'job_statuses'
       and review.trigger_name = 'trg_job_statuses_default_stage'
       and review.review = 'keep'
       and review.function_md5 = md5(replace(pg_get_functiondef(
         'public.job_statuses_default_stage()'::regprocedure), E'\r\n', E'\n'))),
  'the default stage of a status runs during the recovery, pinned to its reviewed body'
);

-- 2. The rule, on a probe table.
create table public.zz_r31_probe (id integer, job_id uuid);
create table public.zz_r31_fired (trigger_name text);
create function public.zz_r31_record() returns trigger
language plpgsql as $$
begin
  insert into public.zz_r31_fired values (tg_name);
  return null;
end;
$$;

create trigger t_plain after insert on public.zz_r31_probe
  for each row execute function public.zz_r31_record();

select is(
  public.workshop_restore_effects_review_internal('public.zz_r31_probe'::regclass),
  'trigger t_plain',
  'a trigger without the hook is refused'
);

drop trigger t_plain on public.zz_r31_probe;

create trigger t_simple after insert on public.zz_r31_probe
  for each row
  when (not public.workshop_restore_effect_suppressed('public.zz_r31_probe'::regclass, 't_simple'::name))
  execute function public.zz_r31_record();
create trigger t_combined after insert on public.zz_r31_probe
  for each row
  when (new.job_id is not null
        and not public.workshop_restore_effect_suppressed('public.zz_r31_probe'::regclass, 't_combined'::name))
  execute function public.zz_r31_record();
create trigger t_statement after insert on public.zz_r31_probe
  referencing new table as changed_rows
  for each statement
  when (not public.workshop_restore_effect_suppressed('public.zz_r31_probe'::regclass, 't_statement'::name))
  execute function public.zz_r31_record();

select is(
  public.workshop_restore_effects_review_internal('public.zz_r31_probe'::regclass),
  null::text,
  'the clause is the review: alone, closing a condition, or on a statement trigger with its rows'
);

create trigger t_or after insert on public.zz_r31_probe
  for each row
  when (new.id = 1
        or not public.workshop_restore_effect_suppressed('public.zz_r31_probe'::regclass, 't_or'::name))
  execute function public.zz_r31_record();

select is(
  public.workshop_restore_effects_review_internal('public.zz_r31_probe'::regclass),
  'trigger t_or',
  'inside an OR the clause does not turn the trigger off, and it is refused'
);

drop trigger t_or on public.zz_r31_probe;

-- 3. Outside a recovery every hooked trigger runs.
insert into public.zz_r31_probe values (1, gen_random_uuid());

select is(
  (select array_agg(trigger_name order by trigger_name) from public.zz_r31_fired),
  array['t_combined', 't_simple', 't_statement'],
  'outside a recovery the hooked triggers run as before'
);

delete from public.zz_r31_fired;

-- 4. Inside a recovery, the packets turn them off for exactly one statement.
insert into public.tenants (id, shop_name)
values ('7e310000-0000-4000-8000-000000000001', 'R-31 probe');

create temporary table r31_invocation as
  select public.workshop_restore_open_internal('7e310000-0000-4000-8000-000000000001') as id;

select is(
  public.workshop_restore_suppress_internal((select id from r31_invocation), 'public.zz_r31_probe'::regclass),
  3,
  'the recovery opens one packet per hooked trigger, none of them listed'
);

insert into public.zz_r31_probe values (2, gen_random_uuid());

select is(
  (select count(*)::integer from public.zz_r31_fired),
  0,
  'during the recovery statement no hooked trigger runs: row, combined or statement'
);

select is(
  public.workshop_restore_release_internal((select id from r31_invocation)),
  3,
  'the packets close with the statement'
);

insert into public.zz_r31_probe values (3, null);

select is(
  (select array_agg(trigger_name order by trigger_name) from public.zz_r31_fired),
  array['t_simple', 't_statement'],
  'after the statement they run again, and the combined one keeps its own condition'
);

select ok(
  public.workshop_restore_close_internal((select id from r31_invocation)),
  'the invocation closes'
);

-- 5. A trigger the list names as a hook still has to exist and carry it.
create or replace function public.workshop_restore_trigger_review_internal()
returns table(table_name text, trigger_name name, review text, function_md5 text)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $review$
  select * from public.workshop_restore_trigger_review_without_private_copies_internal()
  union all select 'zz_r31_probe', 't_missing'::name, 'hook', null::text
$review$;

create temporary table r31_second_invocation as
  select public.workshop_restore_open_internal('7e310000-0000-4000-8000-000000000001') as id;

select throws_ok(
  $$ select public.workshop_restore_suppress_internal(
       (select id from r31_second_invocation), 'public.zz_r31_probe'::regclass) $$,
  '22023',
  'Recovery hook is missing on zz_r31_probe.t_missing',
  'a trigger the list names as a hook and that is gone stops the recovery, as before'
);

select * from finish();
rollback;
