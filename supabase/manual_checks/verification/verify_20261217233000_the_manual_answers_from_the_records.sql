-- El manual se contesta con los registros (20261217233000).
select 1 / case when (select count(*) from information_schema.columns
                       where table_schema = 'public' and table_name = 'shop_manual_entries'
                         and column_name in ('fact_key', 'refreshed_at', 'priority', 'asked_on')) = 4
    and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shop_manual_questions' and column_name = 'title')
    and exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'shop_manual_entries_one_fact')
  then 1 else 0 end as columnas;

select 1 / case when position('shop_manual_next_internal' in pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
    and position('Hasta tres preguntas' in pg_get_functiondef('public.agent_today_tasks_internal(uuid,uuid,timestamptz)'::regprocedure)) = 0
  then 1 else 0 end as hoy_lleva_la_que_toca;

select 1 / case when has_function_privilege('authenticated', 'public.skip_shop_manual_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.skip_shop_manual_v1(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.shop_manual_facts_internal(uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'public.refresh_shop_manual_facts_internal(uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'public.shop_manual_next_internal(uuid, uuid, timestamptz)', 'execute')
    and has_function_privilege('authenticated', 'public.shop_manual_v1(text, text)', 'execute')
    and has_function_privilege('authenticated', 'public.answer_shop_manual_question_v1(uuid, text)', 'execute')
  then 1 else 0 end as permisos;

-- El taller que lleva un manual tiene sus cifras, una sola vez cada una.
select 1 / case when not exists (select 1 from public.shop_manual_entries e where e.fact_key is not null
                                  group by e.tenant_id, e.fact_key having count(*) > 1)
    and (select count(*) from public.shop_manual_entries e where e.fact_key is not null and e.retired_at is null) >= 6
  then 1 else 0 end as cifras;
