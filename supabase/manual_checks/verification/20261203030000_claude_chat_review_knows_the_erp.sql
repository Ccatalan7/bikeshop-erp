-- Read-back of 20261203030000. Fails before the migration and passes after:
-- * the review reads the ERP through its own lookup, which only the function
--   can call;
-- * the job card, the done-check and the settle are internal: nobody reaches
--   them through the API;
-- * the screen and the notes settle what is pending before reading it, so
--   they are no longer read-only functions;
-- * a reason may quote what the ERP shows.

select 1 / (case when
  has_function_privilege('service_role',
    'public.chat_review_lookup(uuid,text,jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_lookup(uuid,text,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.chat_review_lookup(uuid,text,jsonb)', 'EXECUTE')
then 1 else 0 end) as consultas_solo_de_la_revision;

select 1 / (case when
  not has_function_privilege('authenticated',
    'public.chat_review_job_card_internal(public.mechanic_jobs)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.chat_review_job_card_internal(public.mechanic_jobs)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_task_done_reason_internal(public.chat_review_actions)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_settle_action_internal(uuid)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.chat_review_settle_internal(uuid,uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_job_started_internal(public.mechanic_jobs)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_message_json_internal(public.messages)', 'EXECUTE')
then 1 else 0 end) as internas_cerradas;

select 1 / (case when (
  select count(*)
    from pg_proc proc
   where proc.oid in (
           'public.chat_review_overview_v1(uuid)'::regprocedure,
           'public.chat_review_notes_v1(uuid,uuid,uuid)'::regprocedure)
     and proc.provolatile = 'v'
) = 2
  and has_function_privilege('authenticated',
    'public.chat_review_overview_v1(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.chat_review_notes_v1(uuid,uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.chat_review_notes_v1(uuid,uuid,uuid)', 'EXECUTE')
then 1 else 0 end) as la_pantalla_pone_al_dia;

select 1 / (case when exists (
  select 1
    from pg_constraint constraint_row
   where constraint_row.conrelid = 'public.chat_review_actions'::regclass
     and constraint_row.conname = 'chat_review_actions_reason_check'
     and pg_get_constraintdef(constraint_row.oid) like '%900%'
) then 1 else 0 end) as motivo_con_el_dato_del_erp;
