-- Read-back de 20261207170000 (B4.2, segunda parte): el comando con motivo
-- existe y lo llama sólo quien tiene sesión, el registro guarda el motivo y
-- el deshacer, y el aviso al reabrir está puesto.
select 1/(case
  when has_function_privilege('authenticated',
         'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)', 'EXECUTE')
   and (select prosecdef from pg_proc
         where oid = 'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)'::regprocedure) = false
  then 1 else 0 end) as el_comando_con_motivo_es_del_taller;

select 1/(case
  when (select count(*) from information_schema.columns
         where table_schema = 'public'
           and table_name = 'mechanic_job_status_transitions'
           and column_name in ('reason_code', 'reason_note', 'undoes_transition_id')) = 3
  then 1 else 0 end) as el_registro_guarda_motivo_y_deshacer;

select 1/(case
  when exists (
    select 1 from pg_trigger
     where tgrelid = 'public.mechanic_job_status_transitions'::regclass
       and tgname = 'trg_mechanic_job_status_transitions_notify_reopen'
       and tgenabled = 'O')
   and position('vinabike.job_status_undo_of' in
         pg_get_functiondef('public.mechanic_job_status_transitions_freeze_stage()'::regprocedure)) > 0
  then 1 else 0 end) as el_disparador_lee_el_motivo_y_avisa_al_reabrir;

select 1/(case
  when (select count(*) from public.mechanic_job_stage_moves)
     = (select count(*) from public.mechanic_job_status_transitions)
  then 1 else 0 end) as la_vista_cuenta_lo_mismo_que_el_registro;
