-- La caja se cuenta al cerrar y lo que falta se explica (20261218008000).
select 1 / case when to_regclass('public.cash_counts') is not null
    and (select relrowsecurity from pg_class where oid = 'public.cash_counts'::regclass)
    and not has_table_privilege('authenticated', 'public.cash_counts', 'insert')
    and not has_table_privilege('anon', 'public.cash_counts', 'select')
  then 1 else 0 end as los_conteos_se_leen_y_no_se_tocan;

select 1 / case when (
    select bool_and(has_function_privilege('authenticated', f::regprocedure, 'execute')
                    and not has_function_privilege('anon', f::regprocedure, 'execute'))
      from unnest(array['public.cash_count_context_v1()', 'public.list_cash_counts_v1(integer)',
        'public.record_cash_count_v1(text, numeric, jsonb, jsonb, text, uuid)', 'public.record_freight_expense_v1(text)']) f)
  and (select not bool_or(has_function_privilege('authenticated', f::regprocedure, 'execute'))
      from unnest(array['public.record_cash_item_internal(uuid, uuid, uuid, text, jsonb)',
        'public.record_freight_expense_internal(uuid, uuid, text)', 'public.ring_erp_notice_internal(uuid, uuid)',
        'public.explain_cash_count_internal(uuid, uuid, timestamptz, jsonb)',
        'public.agent_today_cash_internal(uuid, uuid, timestamptz)']) f)
  then 1 else 0 end as permisos;

select 1 / case when pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure) like '%''apps'', ''cash''%'
    and pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure) like '%Contar la caja%'
  then 1 else 0 end as hoy_trae_la_caja;

select 1 / case when (select count(*) from pg_trigger
    where not tgisinternal and tgname in ('zzzz_unexplain_cash_count', 'link_freight_when_purchase_registered')) = 2
  then 1 else 0 end as disparadores;
