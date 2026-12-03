-- Read-back of 20261202230000. Fails before the migration and passes after:
-- * the three tables and the runtime row exist;
-- * the schedule runs every 5 minutes;
-- * only the service role redeems and finishes, and nobody dispatches by API;
-- * the tables stay closed to staff: the ERP reads them through the
--   `chat_review_*_v1` functions of 20261203010000.

select 1 / (case when
  to_regclass('public.chat_review_runtime') is not null
  and to_regclass('public.chat_reviews') is not null
  and to_regclass('public.chat_review_actions') is not null
  and (select count(*) from public.chat_review_runtime
        where singleton and endpoint like '%/functions/v1/chat-review') = 1
then 1 else 0 end) as tablas_y_runtime;

select 1 / (case when exists (
  select 1 from cron.job
   where jobname = 'vinabike_chat_reviews' and schedule = '*/5 * * * *'
) then 1 else 0 end) as agenda;

select 1 / (case when
  has_function_privilege('service_role', 'public.redeem_chat_review(uuid,text)', 'EXECUTE')
  and has_function_privilege('service_role',
    'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.redeem_chat_review(uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'EXECUTE')
  -- Desde 20261203010000 la agenda tiene un tercer argumento.
  and not has_function_privilege('authenticated',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and not has_table_privilege('authenticated', 'public.chat_review_actions', 'SELECT')
  and not has_table_privilege('authenticated', 'public.chat_reviews', 'SELECT')
then 1 else 0 end) as permisos_cerrados;
