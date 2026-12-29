-- 20261231085000 · La lista de gastos habla por cuenta. Sólo lectura: divide por cero si algo falta.
select 1 / (case when not p.prosecdef and p.provolatile = 's' and p.proconfig = array['search_path=pg_catalog, public'] then 1 else 0 end) as lee_como_quien_pregunta
  from pg_proc p where p.oid = 'public.expenses_page_v1(jsonb)'::regprocedure;
select 1 / (case when has_function_privilege('authenticated', 'public.expenses_page_v1(jsonb)', 'execute')
                  and not has_function_privilege('anon', 'public.expenses_page_v1(jsonb)', 'execute')
                  and not has_function_privilege('service_role', 'public.expenses_page_v1(jsonb)', 'execute') then 1 else 0 end) as solo_con_sesion;
select 1 / (case when p.prosrc like '%matched.kind = v_kind%' and p.prosrc not like '%v_category%' then 1 else 0 end) as por_cuenta
  from pg_proc p where p.oid = 'public.expenses_page_v1(jsonb)'::regprocedure;
