-- Lo que va a quedar se dice en miles (20261218012000).
select 1 / case when pg_get_functiondef('public.assistant_available_funds_v1(numeric)'::regprocedure) like '%round((v_spend->>''left'')::numeric, -3)%'
     and pg_get_functiondef('public.assistant_available_funds_v1(numeric)'::regprocedure) like '%round((v_ahead->>''short'')::numeric, -3)%'
  then 1 else 0 end as said_in_thousands;
select 1 / case when (select string_agg(r, ', ' order by r) from unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, 'public.assistant_available_funds_v1(numeric)'::regprocedure, 'execute')) = 'authenticated'
  then 1 else 0 end as only_one_door;
