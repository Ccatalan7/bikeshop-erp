-- Lectura de control de 20261220163000.
select 1 / ((
  exists (select from pg_proc where oid='public.bank_facts_internal(uuid,uuid)'::regprocedure
    and not prosecdef and provolatile='s'
    and strpos(prosrc,'v_start date := today-119')>0
    and strpos(prosrc,'r.booking_date between v_start-45-12 and today')>0
    and strpos(prosrc,'r.booking_date<v_start or public.bank_held_internal(t,a,r)')>0
    and strpos(prosrc,'r.booking_date>=v_start and public.bank_undone_internal(t,a,r)')>0)
  and not has_function_privilege('anon','public.bank_facts_internal(uuid,uuid)','EXECUTE')
  and not has_function_privilege('authenticated','public.bank_facts_internal(uuid,uuid)','EXECUTE')
  and not has_function_privilege('service_role','public.bank_facts_internal(uuid,uuid)','EXECUTE')
)::integer) as a_rival_past_the_window_still_counts;
