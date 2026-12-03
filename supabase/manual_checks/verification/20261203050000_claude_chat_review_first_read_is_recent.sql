-- Read-back of 20261203050000. Fails before the migration and passes after:
-- a conversation read for the first time starts at its last fortnight, and
-- the schedule stays closed to every API role.

select 1 / (case when
  pg_get_functiondef(
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure)
    like '%interval ''14 days''%'
  and not has_function_privilege('authenticated',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.dispatch_chat_reviews(uuid[],boolean,boolean)', 'EXECUTE')
  and exists (
    select 1 from cron.job
     where jobname = 'vinabike_chat_reviews' and schedule = '*/5 * * * *'
  )
then 1 else 0 end) as primera_lectura_reciente;
