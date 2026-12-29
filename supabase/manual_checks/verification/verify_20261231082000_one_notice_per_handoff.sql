-- 20261231082000 · Un solo aviso por traspaso. Sólo lectura: divide por cero si algo falta.
select 1 / (case when 'today_handoff' = any (public.work_workers_internal()) then 1 else 0 end) as en_la_pasada;
select 1 / (case when pg_get_functiondef('public.work_run_internal(text)'::regprocedure) like '%today_handoff_run_internal(clock_timestamp())%'
                  and pg_get_functiondef('public.work_next_due_internal(text, timestamptz)'::regprocedure) like '%today_handoff_next_due_internal(p_now)%' then 1 else 0 end) as con_su_reloj;
select 1 / (case when count(*) = 5 then 1 else 0 end) as quien_lo_despierta from pg_trigger t
 where not t.tgisinternal and t.tgenabled = 'O' and (t.tgname like 'work_wake_today_handoff%' or (t.tgrelid = 'public.attendances'::regclass and t.tgname like 'table_changes_broadcast_%'));
select 1 / (case when count(*) = 0 then 1 else 0 end) as cerrado
  from unnest(array['today_handoff_plan_internal(timestamptz)', 'today_handoff_next_due_internal(timestamptz)', 'today_handoff_words_internal(uuid, uuid[])', 'today_handoff_run_internal(timestamptz)']) f
 cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute');
-- Apagado: no hay a quién avisarle.
select 1 / (case when public.work_next_due_internal('today_handoff', now()) is null then 1 else 0 end) as nada_por_avisar;
select 1 / (case when count(*) = 0 then 1 else 0 end) as sigue_apagado from public.tenants t where public.today_handoff_mode_internal(t.id) = 'on';
