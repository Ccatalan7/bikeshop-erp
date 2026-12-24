-- Lectura de 20261223580000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when has_function_privilege('authenticated', 'public.product_sheet_doubts_v1()', 'EXECUTE')
  and not has_function_privilege('anon', 'public.product_sheet_doubts_v1()', 'EXECUTE') then 1 else 0 end) as la_lista;
select 1 / (case when to_regprocedure('public.product_sheet_doubts_seen_v1(uuid)') is null
  and has_function_privilege('authenticated', 'public.product_sheet_doubts_seen_v1(uuid,boolean)', 'EXECUTE') then 1 else 0 end) as listo_se_deshace;
select 1 / (case when jsonb_typeof(public.product_sheet_doubts_v1()) = 'array' then 1 else 0 end) as responde;
