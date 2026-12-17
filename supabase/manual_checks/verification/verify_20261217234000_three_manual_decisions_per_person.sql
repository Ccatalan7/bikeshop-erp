-- Tres decisiones por día, de cada persona (20261217234000).
select 1 / case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shop_manual_questions' and column_name = 'dropped_by')
    and position('reviewed_by = p_actor' in pg_get_functiondef('public.shop_manual_next_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
    and position('p_today - 7' in pg_get_functiondef('public.shop_manual_pending_internal(uuid,date)'::regprocedure)) > 0
    and position('dropped_by' in pg_get_functiondef('public.answer_shop_manual_question_v1(uuid,text)'::regprocedure)) > 0
  then 1 else 0 end as cuenta_por_persona;

-- Un guardado con su llave, y una sola función con ese nombre.
select 1 / case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'save_shop_manual_entry_v1') = 1
    and exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'shop_manual_entries_one_operation')
    and has_function_privilege('authenticated', 'public.save_shop_manual_entry_v1(jsonb, uuid, text)', 'execute')
    and not has_function_privilege('anon', 'public.save_shop_manual_entry_v1(jsonb, uuid, text)', 'execute')
  then 1 else 0 end as guardar_una_vez;

select 1 / case when has_function_privilege('authenticated', 'public.reopen_shop_manual_question_v1(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.answer_shop_manual_question_v1(uuid, text)', 'execute')
    and not has_function_privilege('anon', 'public.reopen_shop_manual_question_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.answer_shop_manual_question_v1(uuid, text)', 'execute')
    and not has_function_privilege('authenticated', 'public.shop_manual_next_internal(uuid, uuid, timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'public.shop_manual_pending_internal(uuid, date)', 'execute')
  then 1 else 0 end as permisos;
