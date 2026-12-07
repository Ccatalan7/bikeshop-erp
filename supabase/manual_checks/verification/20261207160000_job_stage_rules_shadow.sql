-- Read-back de 20261207160000 (B4.1): el registro congela la etapa de cada
-- cambio, las filas de antes quedaron clasificadas y las reglas parten en
-- sombra en todos los talleres.
select 1/(case
  when exists (
    select 1 from pg_trigger
     where tgrelid = 'public.mechanic_job_status_transitions'::regclass
       and tgname = 'trg_mechanic_job_status_transitions_freeze_stage'
       and tgenabled = 'O')
  then 1 else 0 end) as un_disparador_congela_la_etapa;

select 1/(case
  when not exists (select 1 from public.mechanic_job_status_transitions where move_kind is null)
  then 1 else 0 end) as cada_cambio_de_antes_tiene_su_clase;

select 1/(case
  when (select count(*) from public.mechanic_job_stage_moves)
     = (select count(*) from public.mechanic_job_status_transitions)
  then 1 else 0 end) as la_vista_cuenta_lo_mismo_que_el_registro;

select 1/(case
  when not exists (select 1 from public.company_settings where key = 'job_stage_rules_mode')
  then 1 else 0 end) as las_reglas_parten_en_sombra;

select 1/(case
  when not has_function_privilege('authenticated', 'public.job_stage_rules_mode(uuid)', 'EXECUTE')
   and has_function_privilege('authenticated', 'public.job_stage_rules_mode_v1()', 'EXECUTE')
   and has_function_privilege('authenticated', 'public.job_stage_rules_set_mode_v1(text)', 'EXECUTE')
   and not has_function_privilege('anon', 'public.job_stage_rules_set_mode_v1(text)', 'EXECUTE')
  then 1 else 0 end) as el_interruptor_es_del_taller;
