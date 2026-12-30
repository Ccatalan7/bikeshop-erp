-- Falla antes de 20261231350000 y pasa después. No cambia nada.
select 1/(case when to_regprocedure('public.staff_clock_mark_v1(uuid,text,timestamptz)') is not null
                and to_regprocedure('public.shop_clock_v1(uuid,text,uuid,text,timestamptz)') is not null
                and to_regprocedure('public.staff_clock_mark_internal(uuid,uuid,text,text,timestamptz)') is not null
                and to_regprocedure('public.staff_clock_mark_v1(uuid,text)') is null
                and to_regprocedure('public.shop_clock_v1(uuid,text,uuid,text)') is null
                and to_regprocedure('public.staff_clock_mark_internal(uuid,uuid,text,text)') is null
               then 1 else 0 end) as una_sola_de_cada_una;
select 1/(case when has_function_privilege('authenticated', 'public.staff_clock_v1()', 'execute')
                and has_function_privilege('authenticated', 'public.staff_clock_mark_v1(uuid,text,timestamptz)', 'execute')
                and has_function_privilege('authenticated', 'public.shop_clock_v1(uuid,text,uuid,text,timestamptz)', 'execute')
                and has_function_privilege('anon', 'public.shop_clock_v1(uuid,text,uuid,text,timestamptz)', 'execute')
                and not has_function_privilege('anon', 'public.staff_clock_mark_v1(uuid,text,timestamptz)', 'execute')
                and not has_function_privilege('authenticated', 'public.staff_clock_mark_internal(uuid,uuid,text,text,timestamptz)', 'execute')
                and not has_function_privilege('authenticated', 'public.staff_clock_forgotten_internal(uuid,uuid)', 'execute')
                and not has_function_privilege('authenticated', 'public.forgotten_exit_on_internal(uuid)', 'execute')
               then 1 else 0 end) as con_sus_permisos;
-- Apagado, el reloj contesta lo de siempre: nadie aparece con una salida por cerrar.
select 1/(case when count(*) filter (where s.value is null and public.staff_clock_forgotten_internal(worker.tenant_id, worker.id) is not null) = 0
               then 1 else 0 end) as apagado_no_pregunta, count(*) as personas, count(s.value) as con_el_interruptor
  from public.employees worker
  left join public.company_settings s on s.tenant_id = worker.tenant_id and s.key = 'forgotten_exit_mode' and lower(btrim(s.value)) = 'on'
 where worker.status = 'active';
-- La tabla acepta una jornada por revisar, y la salida puesta después queda firmada.
select 1/(case when (select pg_get_constraintdef(c.oid) like '%review%' from pg_constraint c where c.conrelid = 'public.attendances'::regclass and c.conname = 'attendances_status_check')
                and (select pg_get_constraintdef(c.oid) like '%attendance%' from pg_constraint c where c.conrelid = 'public.record_changes'::regclass and c.conname = 'record_changes_record_kind_check')
                and exists (select from pg_trigger t where t.tgrelid = 'public.attendances'::regclass and t.tgname = 'zz_exit_put_later' and t.tgenabled = 'O')
               then 1 else 0 end) as la_tabla;
-- Quienes cuentan horas la conocen.
select 1/(case when count(*) filter (where p.proname = 'calculate_attendance_hours' and p.prosrc like '%in (''ongoing'', ''review'')%') = 1
                and count(*) filter (where p.proname = 'strategic_dashboard_metrics_internal' and p.prosrc like '%''canceled'', ''review'')%') = 1
                and count(*) filter (where p.proname = 'agent_today_team_internal' and p.prosrc like '%= clock.today then p_now end) at time zone%') = 1
                and count(*) filter (where p.proname = 'change_events_internal' and p.prosrc like '%p_kind = ''attendance''%') = 1
                and count(*) filter (where p.proname = 'shop_crew_json_internal' and p.prosrc like '%''forgot'', late.told%') = 1
                and count(*) filter (where p.proname = 'shop_computer_someone_left' and p.prosrc like '%p.entered_at <= new.check_out%') = 1
                and count(*) filter (where p.proname = 'exit_put_later' and p.prosrc like '%between old.created_at and clock_timestamp()%') = 1
               then 1 else 0 end) as las_lecturas
  from pg_proc p where p.pronamespace = 'public'::regnamespace;
-- Nadie está adentro dos veces, y ninguna por revisar tiene horas.
select 1/(case when count(*) = 0 then 1 else 0 end) as adentro_una_vez
  from (select a.employee_id from public.attendances a where a.status = 'ongoing' and a.check_out is null group by 1 having count(*) > 1) twice;
select 1/(case when count(*) filter (where a.check_out is not null or a.worked_hours is not null) = 0 then 1 else 0 end) as por_revisar_sin_horas, count(*) as por_revisar
  from public.attendances a where a.status = 'review';
