-- Read-back of 20261203010000. Fails before the migration and passes after:
-- * an action keeps what it changed and what was there before;
-- * the schedule has its third argument and the old signature is gone, and
--   nobody dispatches, applies or undoes through the API directly;
-- * the shop's staff read and act only through the four `_v1` functions;
-- * the tables stay closed.

select 1 / (case when (
  select count(*)
    from information_schema.columns
   where table_schema = 'public'
     and table_name = 'chat_review_actions'
     and column_name in ('applied_at', 'applied_by', 'applied_auto', 'undone_at',
                         'undone_by', 'dismissed_at', 'dismissed_by', 'before',
                         'result', 'apply_error')
) = 10 and exists (
  select 1
    from information_schema.columns
   where table_schema = 'public'
     and table_name = 'chat_review_runtime'
     and column_name = 'monthly_cap_usd'
) then 1 else 0 end) as columnas;

select 1 / (case when
  to_regprocedure('public.dispatch_chat_reviews(uuid[],boolean)') is null
  and to_regprocedure('public.dispatch_chat_reviews(uuid[],boolean,boolean)') is not null
  and not has_function_privilege('authenticated',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_apply_action_internal(uuid,uuid,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.chat_review_apply_action_internal(uuid,uuid,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.chat_review_undo_action_internal(uuid,uuid)', 'EXECUTE')
  and exists (
    select 1 from cron.job
     where jobname = 'vinabike_chat_reviews' and schedule = '*/5 * * * *'
  )
then 1 else 0 end) as agenda_y_internas_cerradas;

select 1 / (case when
  has_function_privilege('authenticated', 'public.chat_review_overview_v1(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.chat_review_notes_v1(uuid,uuid,uuid)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.chat_review_set_mode_v1(uuid,text)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.chat_review_action_command_v1(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.chat_review_overview_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.chat_review_action_command_v1(uuid,uuid,text)', 'EXECUTE')
  and has_function_privilege('service_role',
    'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'EXECUTE')
then 1 else 0 end) as lo_que_usa_el_erp;

select 1 / (case when
  not has_table_privilege('authenticated', 'public.chat_review_actions', 'SELECT')
  and not has_table_privilege('authenticated', 'public.chat_reviews', 'SELECT')
  and not has_table_privilege('anon', 'public.chat_review_actions', 'SELECT')
then 1 else 0 end) as tablas_cerradas;
