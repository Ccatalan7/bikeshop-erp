-- Read-back of 20261207230000_workshop_recovery_reviews_every_effect.sql (R-31).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. Each 1/(case …) divides by zero,
-- and so fails, when what the migration promises is absent.

-- 1. The hook is recognized alone and closing a condition, not inside an OR.
select 1/(case
  when to_regprocedure('public.workshop_restore_trigger_hooked_internal(text,name,text)') is not null
  then 1 else 0 end) as ayudante_existe;

select 1/(case
  when public.workshop_restore_trigger_hooked_internal('t', 'n',
         'CREATE TRIGGER n AFTER INSERT ON public.t FOR EACH ROW WHEN (((new.a IS NOT NULL) AND (NOT workshop_restore_effect_suppressed(''t''::regclass, ''n''::name)))) EXECUTE FUNCTION f()')
   and not public.workshop_restore_trigger_hooked_internal('t', 'n',
         'CREATE TRIGGER n AFTER INSERT ON public.t FOR EACH ROW WHEN (((new.a = 1) OR (NOT workshop_restore_effect_suppressed(''t''::regclass, ''n''::name)))) EXECUTE FUNCTION f()')
  then 1 else 0 end) as clausula_reconocida_y_no_dentro_de_un_or;

-- 2. Nothing the recovery writes is left unreviewed (the list says what, if any).
select g.table_name, review.reason as sin_revisar
  from public.workshop_restore_tables_internal() g
  cross join lateral (
    select public.workshop_restore_effects_review_internal(to_regclass('public.' || g.table_name)) as reason
  ) review
 where g.policy <> 'preserve' and review.reason is not null
 order by g.ord;

select 1/(case
  when not exists (
    select 1
      from public.workshop_restore_tables_internal() g
     where g.policy <> 'preserve'
       and public.workshop_restore_effects_review_internal(to_regclass('public.' || g.table_name)) is not null
  )
  then 1 else 0 end) as la_recuperacion_no_se_niega;

-- 3. The fourteen effects carry the hook, and the default stage is kept.
select 1/(case
  when (
    select count(*)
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
       and t.tgname = spec.trigger_name
       and not t.tgisinternal
       and t.tgenabled = 'O'
     where public.workshop_restore_trigger_hooked_internal(
       spec.table_name, spec.trigger_name, pg_get_triggerdef(t.oid))
  ) = 14
  then 1 else 0 end) as catorce_efectos_con_clausula;

select 1/(case
  when exists (
    select 1
      from public.workshop_restore_trigger_review_internal() review
     where review.table_name = 'job_statuses'
       and review.trigger_name = 'trg_job_statuses_default_stage'
       and review.review = 'keep'
       and review.function_md5 = md5(replace(pg_get_functiondef(
         'public.job_statuses_default_stage()'::regprocedure), E'\r\n', E'\n'))
  )
  then 1 else 0 end) as etapa_por_defecto_revisada;

-- 4. The single pass keeps its own conditions.
select 1/(case
  when exists (
    select 1
      from pg_trigger t
     where t.tgrelid = 'public.mechanic_job_delivery_events'::regclass
       and t.tgname = 'work_wake_insert'
       and pg_get_triggerdef(t.oid) like '%WHEN (((new.event_kind = ''delivered''::text) AND (NOT workshop_restore_effect_suppressed(%'
  )
  then 1 else 0 end) as la_entrega_conserva_su_condicion;

select 'R-31 verified: the workshop recovery reviews every effect' as result;
