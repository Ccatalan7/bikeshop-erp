-- Read-back of 20261203040000. Fails before the migration and passes after:
-- the bell notice of a review opens the job when everything it brings belongs
-- to one job, and nobody calls the notifier through the API.

select 1 / (case when
  pg_get_functiondef('public.chat_review_notify_internal(uuid)'::regprocedure)
    like '%/taller/pegas/%'
  and pg_get_functiondef('public.chat_review_notify_internal(uuid)'::regprocedure)
    like '%/taller/claude%'
  and not has_function_privilege('authenticated',
    'public.chat_review_notify_internal(uuid)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.chat_review_notify_internal(uuid)', 'EXECUTE')
then 1 else 0 end) as la_campana_abre_el_trabajo;
