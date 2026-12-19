-- Verifica 20261219057000_today_follows_the_workshop_board.sql en solo lectura.
-- Cada comparación devuelve 1 o falla por división por cero.
select 1 / (not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('service_role', p.oid, 'execute')
        and not p.prosecdef and p.provolatile = 'i')::integer as texto_solo_interno
  from pg_proc p where p.oid = 'public.workshop_step_label_internal(text)'::regprocedure;

select 1 / (has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and p.prosrc like '%public.workshop_step_label_internal(plan.code)%')::integer as la_tabla_comparte_el_paso
  from pg_proc p where p.oid = 'public.workshop_board_v1()'::regprocedure;

select 1 / (p.prosrc like '%case jobs.step when ''diagnose'' then ''job_diagnose''%'
        and p.prosrc like '%when ''prepare_quote'' then ''job_quote''%'
        and p.prosrc like '%picked.place = 11 and coalesce(jobs.step,%'
        and p.prosrc like '%when ''recepcion'' then ''job_workshop''%')::integer as hoy_clasifica_por_paso
  from pg_proc p where p.oid = 'public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure;

select 1 / (bool_and(coalesce(public.agent_today_line_internal('job_workshop',
          jsonb_build_object('job', jsonb_build_object('step', v.step, 'number', 'X')), now(), 'UTC')
          like v.caption || '%', false)))::integer as hoy_dice_que_falta
  from (values ('approve', 'Falta que el cliente apruebe'), ('resend_quote', 'Reenviar el presupuesto'),
               ('prepare_quote', 'Falta armar el presupuesto'), (null, 'Falta revisar el trabajo')) v(step, caption);
