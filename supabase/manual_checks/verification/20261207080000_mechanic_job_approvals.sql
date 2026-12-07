-- Read-back de 20261207080000_mechanic_job_approvals.
select 1 / (case when to_regclass('public.mechanic_job_approvals') is not null
  and (select relrowsecurity from pg_class where oid = 'public.mechanic_job_approvals'::regclass)
  and exists (select 1 from pg_policies where schemaname = 'public'
              and tablename = 'mechanic_job_approvals' and policyname = 'mechanic_job_approvals_select')
  and not has_table_privilege('anon', 'public.mechanic_job_approvals', 'SELECT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_approvals', 'INSERT')
  and not has_table_privilege('authenticated', 'public.mechanic_job_approvals', 'UPDATE')
then 1 else 0 end) as hecho_por_taller_y_solo_por_comando;

select 1 / (case when has_function_privilege('authenticated',
    'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.undo_mechanic_job_approval_v1(uuid,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mechanic_job_approval_states_v1(uuid[])', 'EXECUTE')
  and not has_function_privilege('anon', 'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.register_mechanic_job_approval_internal(uuid,text,text,numeric,jsonb,text,uuid,timestamptz,text,boolean)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.register_mechanic_job_approval_internal(uuid,text,text,numeric,jsonb,text,uuid,timestamptz,text,boolean)', 'EXECUTE')
then 1 else 0 end) as comandos_con_sus_permisos;

select 1 / (case when pg_get_constraintdef(
    (select oid from pg_constraint where conname = 'mechanic_job_timeline_event_type_check'
       and conrelid = 'public.mechanic_job_timeline'::regclass)) like '%approval_undone%'
then 1 else 0 end) as historial_acepta_deshacer;

-- Cada aprobación del botón de WhatsApp quedó una vez como hecho.
select 1 / (case when (select count(*) from public.mechanic_job_approvals
                       where channel = 'whatsapp_button' and evidence->>'backfill' = 'true')
  = (select count(*) from public.mechanic_job_mode_events
     where event_type = 'quotation_status_changed' and to_quotation_status = 'approved'
       and reason like 'Cotización aprobada por cliente vía WhatsApp (%')
then 1 else 0 end) as botones_de_whatsapp_rellenados;

-- Cada sí escrito que aplicó la revisión de Claude quedó una vez como hecho.
select 1 / (case when (select count(*) from public.mechanic_job_approvals
                       where channel = 'whatsapp_text' and evidence->>'backfill' = 'true'
                         and undone_at is null)
  = (select count(*) from public.chat_review_actions
     where kind = 'quote_approval' and state = 'applied' and undone_at is null and job_id is not null)
then 1 else 0 end) as si_escritos_rellenados;
