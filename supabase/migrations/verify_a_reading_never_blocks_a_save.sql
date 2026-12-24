-- Lectura de 20261223540000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when pg_get_functiondef('public.spec_save_product_with_specs_internal_v2(jsonb,boolean,uuid,integer,jsonb,bigint,text,text,timestamptz,jsonb,jsonb,integer)'::regprocedure)
  like '%product_sheet_only_read_since_internal%product_sheet_read_added_internal%' then 1 else 0 end) as el_guardado_distingue_una_lectura;
select 1 / (case when pg_get_functiondef('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)'::regprocedure) like '%before_it%after_it%' then 1 else 0 end) as la_lectura_anota_su_version;
select 1 / (case when not has_function_privilege('authenticated', 'public.product_sheet_read_added_internal(uuid,uuid,jsonb)', 'EXECUTE') then 1 else 0 end) as queda_adentro;
