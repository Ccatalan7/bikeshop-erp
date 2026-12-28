-- Lectura después de aplicar 20261229040000_an_amount_nobody_said_is_not_zero.sql.
select 1/(case when pg_get_functiondef('public.supplier_chat_item_internal(public.supplier_chat_reads,jsonb,boolean)'::regprocedure) like '%nullif(public.clp_round(public.tax_number_internal(p_item->>''monto'')), 0)%'
  and not has_function_privilege('authenticated', 'public.supplier_chat_item_internal(public.supplier_chat_reads,jsonb,boolean)', 'execute') then 1 else 0 end) as sin_monto_no_es_cero;
select 1/(case when (select count(*) from pg_trigger where tgrelid = 'public.supplier_dues'::regclass and tgname like 'table_changes_broadcast_%') = 2 then 1 else 0 end) as avisa;
