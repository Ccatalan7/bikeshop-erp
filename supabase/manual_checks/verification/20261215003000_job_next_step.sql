-- Read-back de 20261215003000 (flujo del trabajo, bloque 1: el siguiente
-- paso). El registro guarda lo que proponía el botón, los dos disparadores
-- están puestos (el de la fila del registro con la cláusula de la
-- recuperación), el comando nuevo es del taller, las piezas internas no se
-- llaman desde afuera, el sí y el envío siguen el paso, y todo parte en sombra.
select 1/(case
  when (select count(*) from information_schema.columns
         where table_schema = 'public'
           and table_name = 'mechanic_job_status_transitions'
           and column_name in ('next_step_mode', 'next_steps', 'next_step_targets',
                               'step', 'step_source', 'step_approval_id')) = 6
  then 1 else 0 end) as el_registro_guarda_el_paso;

select 1/(case
  when exists (select 1 from pg_trigger
                where tgrelid = 'public.mechanic_jobs'::regclass
                  and tgname = 'trg_mechanic_jobs_capture_next_step'
                  and tgenabled = 'O')
   and exists (select 1 from pg_trigger t
                where t.tgrelid = 'public.mechanic_job_status_transitions'::regclass
                  and t.tgname = 'trg_mechanic_job_status_transitions_next_step'
                  and t.tgenabled = 'O'
                  and pg_get_triggerdef(t.oid) like '%workshop_restore_effect_suppressed%')
  then 1 else 0 end) as los_dos_disparadores_estan_puestos;

select 1/(case
  when has_function_privilege('authenticated',
         'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE')
   and not has_function_privilege('anon',
         'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE')
   and to_regprocedure('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)') is null
   and has_function_privilege('authenticated', 'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE')
   and not has_function_privilege('anon', 'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE')
  then 1 else 0 end) as el_comando_y_la_lectura_son_del_taller;

select 1/(case
  when not has_function_privilege('authenticated',
         'public.mechanic_job_follow_step_internal(uuid,uuid,text,text,uuid)', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.mechanic_job_step_plans_internal(uuid,uuid[])', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.mechanic_job_remember_plan_internal(uuid,uuid)', 'EXECUTE')
   and not has_function_privilege('authenticated',
         'public.mechanic_job_unfollow_step_internal(uuid,uuid,uuid)', 'EXECUTE')
  then 1 else 0 end) as las_piezas_internas_no_se_llaman_desde_afuera;

select 1/(case
  when position('mechanic_job_follow_step_internal' in pg_get_functiondef(
         'public.register_mechanic_job_approval_internal(uuid,text,text,numeric,jsonb,text,uuid,timestamptz,text,boolean)'::regprocedure)) > 0
   and position('mechanic_job_follow_step_internal' in pg_get_functiondef(
         'public.send_job_quote_v1(uuid,uuid)'::regprocedure)) > 0
   and position('mechanic_job_unfollow_step_internal' in pg_get_functiondef(
         'public.undo_mechanic_job_approval_internal(uuid,text,uuid)'::regprocedure)) > 0
  then 1 else 0 end) as el_si_y_el_envio_siguen_el_paso;

select 1/(case
  when public.mechanic_job_next_step_codes(
         'DIAGNOSTICO', 'recepcion', null, 'quotation', 'bike', 'pending',
         55000, false, null, 55000, false, null, true, false)
       = array['send_quote', 'approve', 'finish']
   and public.mechanic_job_next_step_codes(
         'FINALIZADO', 'para_retirar', null, 'service', 'bike', null,
         73000, false, null, 73000, false, null, true, false)
       = array['collect_deliver', 'back_to_workshop']
  then 1 else 0 end) as la_funcion_dice_que_sigue;

select 1/(case
  when public.job_next_step_mode('5443b130-cc28-45af-a420-cd500b288890') = 'shadow'
  then 1 else 0 end) as parte_en_sombra;
