-- Qué pedido contesta cada línea lo dice primero su código (20261229160000).
select 1/(case when pg_get_functiondef('public.supplier_chat_quote_internal(public.supplier_chat_reads,jsonb,boolean)'::regprocedure) like '%order by (asked.product_id = known.id) desc%' then 1 else 0 end) as manda_el_codigo;
select 1/(case when not has_function_privilege('service_role', 'public.supplier_chat_quote_internal(public.supplier_chat_reads,jsonb,boolean)', 'execute') then 1 else 0 end) as sigue_cerrada;
