-- Lo que tiene que quedar después de 20270102270000.
select 1 / (case when pg_get_functiondef('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])'::regprocedure) like '%reductor en el agujero%' then 1 else 0 end) as lectura;
select 1 / (case when (select pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'assistant_runtime' and p.proname = 'assistant_tool_receipt_contract_internal_v1') like '%''what_fits'', ''read'', ''allowed'', 68%' then 1 else 0 end) as recibo;
