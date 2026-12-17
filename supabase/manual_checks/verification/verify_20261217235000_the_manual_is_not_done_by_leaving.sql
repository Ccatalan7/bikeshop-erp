-- El manual no queda «hecho» porque se fue quien sabe (20261217235000).
select 1 / case when position($q$n.kind not in ('source_down', 'questions')$q$ in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) > 0
    and not exists (select 1 from public.agent_today_items item where item.kind = 'questions' and item.outcome is distinct from 'moved')
  then 1 else 0 end as no_se_da_por_hecho;

select 1 / case when has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
    and not has_function_privilege('anon', 'public.agent_today_v1()', 'execute')
  then 1 else 0 end as permisos;

select 1 / case when position($q$'demora', 'mantención', 'arreglo'$q$ in pg_get_functiondef('public.shop_manual_facts_internal(uuid,timestamptz)'::regprocedure)) > 0
    and not has_function_privilege('authenticated', 'public.shop_manual_facts_internal(uuid, timestamptz)', 'execute')
    and not exists (select 1 from public.shop_manual_entries entry
                     where entry.fact_key = 'plazo' and entry.retired_at is null and not 'mantención' = any(entry.keywords))
  then 1 else 0 end as el_plazo_con_sus_palabras;
