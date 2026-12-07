-- Read-back de 20261207070000_job_status_stages.
select 1 / (case when exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'job_statuses' and column_name = 'stage')
  and to_regprocedure('public.job_status_default_stage(text)') is not null
  and to_regprocedure('public.job_stage_move_kind(text,text,text)') is not null
  and exists (select 1 from pg_trigger
    where tgname = 'trg_job_statuses_default_stage'
      and tgrelid = 'public.job_statuses'::regclass)
  and to_regclass('public.mechanic_job_stage_moves') is not null
  and not has_table_privilege('anon', 'public.mechanic_job_stage_moves', 'SELECT')
  and has_table_privilege('authenticated', 'public.mechanic_job_stage_moves', 'SELECT')
then 1 else 0 end) as columna_funciones_y_vista;

-- Todo estado con código conocido tiene su etapa, en todos los talleres.
select 1 / (case when not exists (
    select 1 from public.job_statuses
    where public.job_status_default_stage(code) is not null
      and stage is distinct from public.job_status_default_stage(code))
then 1 else 0 end) as estados_conocidos_con_su_etapa;

-- La vista cuenta lo mismo que el registro, cambio por cambio.
select 1 / (case when (select count(*) from public.mechanic_job_stage_moves)
  = (select count(*) from public.mechanic_job_status_transitions)
then 1 else 0 end) as vista_igual_al_registro;
