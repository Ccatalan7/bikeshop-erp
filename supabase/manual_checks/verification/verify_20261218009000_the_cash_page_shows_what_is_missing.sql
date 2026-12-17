-- La página «Caja» trae los fletes sin anotar y desde cuándo está afuera lo que
-- se llevó a depositar (20261218009000).
select 1 / case when pg_get_functiondef('public.list_cash_counts_v1(integer)'::regprocedure) like '%freight_to_record_internal%'
    and pg_get_functiondef('public.list_cash_counts_v1(integer)'::regprocedure) like '%handed_since%'
  then 1 else 0 end as la_pagina_muestra_lo_que_falta;

select 1 / case when has_function_privilege('authenticated', 'public.list_cash_counts_v1(integer)', 'execute')
    and not has_function_privilege('anon', 'public.list_cash_counts_v1(integer)', 'execute')
  then 1 else 0 end as permisos;
