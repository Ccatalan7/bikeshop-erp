-- Read-back de 20261207090000_approval_paths_write_the_fact (B1.2).
select 1 / (case when pg_get_constraintdef(
    (select oid from pg_constraint where conname = 'mechanic_job_approvals_channel_check'
       and conrelid = 'public.mechanic_job_approvals'::regclass)) like '%''erp''%'
  and public.mechanic_job_approval_channel_label('erp') = 'En el ERP'
then 1 else 0 end) as canal_en_el_erp;

select 1 / (case when pg_get_constraintdef(
    (select oid from pg_constraint where conname = 'mechanic_job_timeline_created_by_fkey'
       and conrelid = 'public.mechanic_job_timeline'::regclass)) like '%auth.users%'
then 1 else 0 end) as autor_del_historial_es_del_taller;

select 1 / (case when
  position('Customer approved the work' in pg_get_functiondef('public.handle_mechanic_job_change()'::regprocedure)) = 0
  and position('mechanic_job_quotation_approval_fallback_internal' in
    pg_get_functiondef('public.transition_mechanic_job_quotation(uuid,text,text,uuid)'::regprocedure)) > 0
  and position('whatsapp-button:' in
    pg_get_functiondef('public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
  and position('customer-link:' in
    pg_get_functiondef('public.respond_to_action_request(uuid,text,text,jsonb)'::regprocedure)) > 0
then 1 else 0 end) as caminos_escriben_el_hecho;

select 1 / (case when to_regclass('public.chat_review_actions') is null or (
  position('chat_review_register_approval_internal' in
    pg_get_functiondef('public.chat_review_apply_action_internal(uuid,uuid,boolean)'::regprocedure)) > 0
  and position('undo_mechanic_job_approval_internal' in
    pg_get_functiondef('public.chat_review_undo_action_internal(uuid,uuid)'::regprocedure)) > 0
  and position('chat-review-lines:' in
    pg_get_functiondef('public.chat_review_action_command_v1(uuid,uuid,text)'::regprocedure)) > 0)
then 1 else 0 end) as revision_de_claude_escribe_el_hecho;

select 1 / (case when
  not has_function_privilege('authenticated',
    'public.mechanic_job_register_messaging_approval_internal(uuid,text,text,jsonb,text,timestamptz,uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_register_messaging_approval_internal(uuid,text,text,jsonb,text,timestamptz,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_quotation_approval_fallback_internal(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.undo_mechanic_job_approval_internal(uuid,text,uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.undo_mechanic_job_approval_v1(uuid,text)', 'EXECUTE')
  and not has_table_privilege('anon', 'public.mechanic_job_workshop_entries', 'SELECT')
  and has_table_privilege('authenticated', 'public.mechanic_job_workshop_entries', 'SELECT')
then 1 else 0 end) as permisos;

-- La sombra cuenta lo mismo que el registro: un trabajo por primera entrada al taller.
select 1 / (case when (select count(*) from public.mechanic_job_workshop_entries)
  = (select count(distinct (move.tenant_id, move.job_id))
       from public.mechanic_job_stage_moves move
       join public.mechanic_jobs job
         on job.id = move.job_id and job.tenant_id = move.tenant_id and job.deleted_at is null
      where move.to_stage = 'taller' and move.from_stage is distinct from 'taller')
then 1 else 0 end) as sombra_cuenta_lo_mismo_que_el_registro;
