-- 20261231002000 · «Hoy» en el orden de lo que pesa. Sólo lectura: divide por cero si algo falta.
select 1 / (case when count(*) = 4 and not bool_or(has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')
                                                   or has_function_privilege('service_role', p.oid, 'execute')) then 1 else 0 end) as cuatro_funciones_cerradas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and proname in ('agent_today_weight_rules_internal', 'agent_today_join_repeated_internal', 'agent_today_paid_internal', 'agent_today_arranged_internal');

-- La lectura de siempre sigue ahí para quien no la ve por peso.
select 1 / (case when d like '%''items'', coalesce(v_arranged, (%' and d like '%''by_weight'', v_arranged is not null%'
                  and d like '%n.rank, n.sort_at nulls last, (n.data#>>''{chat,at}'')::timestamptz desc nulls last, n.item_key)%'
                  and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute') then 1 else 0 end) as la_lista_se_ordena
  from (select pg_get_functiondef('public.agent_today_v1()'::regprocedure) as d) f;
select 1 / (case when pg_get_functiondef('public.assistant_list_today_v1(integer)'::regprocedure) like '%agent_today_arranged_internal(v_rows%' then 1 else 0 end) as el_asistente_igual;

-- Dos cotizaciones de una persona son una; en sombra y sin ajuste, a nadie le cambia.
select 1 / (case when jsonb_array_length(public.agent_today_join_repeated_internal('[{"item_key": "a", "kind": "web_quote", "data": {"customer": {"name": "Ana"}}}, {"item_key": "b", "kind": "web_quote", "data": {"customer": {"name": "ana"}}}]')) = 1
                  and not public.agent_today_weight_rules_internal('00000000-0000-4000-8000-000000000000', null) then 1 else 0 end) as junta_y_no_cambia_sola;
