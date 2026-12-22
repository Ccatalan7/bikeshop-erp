-- Sólo lectura. Debe fallar antes de la migración y pasar después.
with lectores(firma) as (values
  ('public.mechanic_job_phase_facts_internal(uuid,uuid[])'),
  ('public.mechanic_job_wait_origin_internal(uuid,uuid,text)'),
  ('public.job_move_plans_internal_v1(uuid,uuid[])'),
  ('public.chat_review_job_started_internal(public.mechanic_jobs)'),
  ('public.chat_review_task_done_reason_internal(public.chat_review_actions)'),
  ('public.shop_manual_facts_internal(uuid,timestamptz)')
)
select 1 / (case when count(*) = 6 and bool_and(
    p.prosrc ~ 'public\.mechanic_job_standing_moves ' and p.prosrc !~ 'public\.mechanic_job_status_transitions '
    and not has_function_privilege('anon', p.oid, 'EXECUTE')
    and not has_function_privilege('authenticated', p.oid, 'EXECUTE')) then 1 else 0 end) as leen_lo_que_sigue_en_pie
  from lectores join pg_proc p on p.oid = to_regprocedure(firma);

select 1 / (case when
    (select count(*) from public.mechanic_job_standing_moves)
      = (select count(*) from public.mechanic_job_status_transitions)
      - (select count(*) from public.mechanic_job_status_transitions where undoes_transition_id is not null)
      - (select count(*) from public.mechanic_job_status_transitions t
          where t.undoes_transition_id is null and exists (select 1 from public.mechanic_job_status_transitions u
            where u.tenant_id = t.tenant_id and u.undoes_transition_id = t.id))
    and not has_table_privilege('authenticated', 'public.mechanic_job_standing_moves', 'SELECT')
  then 1 else 0 end) as la_vista_deja_fuera_lo_deshecho;

select 1 / (case when
    (select position('job_dates_before' in prosrc) > 0 from pg_proc where oid = to_regprocedure('public.capture_mechanic_job_status_transition()'))
    and (select position('job_dates_before' in prosrc) > 0 from pg_proc where oid = to_regprocedure('public.normalize_mechanic_job_lifecycle_timestamps()'))
  then 1 else 0 end) as deshacer_devuelve_las_fechas;

-- Ningún trabajo, ni archivado, queda sin el id de su estado, y el comando que
-- los crea lo completa si la app manda sólo el texto.
select 1 / (case when count(*) = 0 then 1 else 0 end) as todos_con_su_estado
  from public.mechanic_jobs where status_id is null;
select 1 / (case when count(*) = 1 and bool_and(p.prosecdef and position($q$p_job - 'status_id'$q$ in p.prosrc) > 0
    and has_function_privilege('authenticated', p.oid, 'EXECUTE') and not has_function_privilege('anon', p.oid, 'EXECUTE'))
  then 1 else 0 end) as nacen_con_su_estado
  from pg_proc p where p.oid = to_regprocedure('public.create_mechanic_job_v1(text,jsonb)');

select 1 / (case when count(*) = 3 and bool_and(tgenabled = 'O') then 1 else 0 end) as disparadores_encendidos
  from pg_trigger where tgrelid = 'public.mechanic_jobs'::regclass and tgname in (
    'trg_job_status_timestamp', 'trg_mechanic_jobs_lifecycle_timestamp_guard', 'trg_mechanic_jobs_status_transition_ledger');
