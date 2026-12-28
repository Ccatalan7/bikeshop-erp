-- Sólo lectura: lo propuesto son paquetes enteros, y lo que falta siempre trae
-- algo que pedir.
select 1/(case when pg_get_functiondef('public.stock_needs_now_internal(uuid)'::regprocedure) like '%where paid >= 0.05 and filled = size%' then 1 else 0 end) as de_a_paquetes,
       1/(case when not has_function_privilege('authenticated', 'public.stock_needs_now_internal(uuid)', 'execute') then 1 else 0 end) as interna;

select t.id as taller, count(*) as necesidades, count(*) filter (where n.suggest > 0) as por_pedir, sum(n.suggest) as unidades,
       1/(case when bool_and(n.suggest >= 0 and n.topup >= 0 and (n.suggest = 0 or n.topup = 0)) then 1 else 0 end) as se_propone_o_se_suma,
       1/(case when bool_and(n.buy #>> '{ali,state}' is distinct from 'ok'
                             or (n.suggest % (n.buy #>> '{ali,units}')::integer = 0 and n.topup % (n.buy #>> '{ali,units}')::integer = 0)) then 1 else 0 end) as paquetes_enteros
  from public.tenants t cross join lateral public.stock_needs_now_internal(t.id) n group by t.id;
