-- Lectura de 20261223530000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when to_regclass('public.product_sheet_reads') is not null
  and not has_table_privilege('authenticated', 'public.product_sheet_reads', 'SELECT')
  and not has_table_privilege('anon', 'public.product_sheet_reads', 'SELECT') then 1 else 0 end) as la_fila_existe_y_es_privada;
select 1 / (case when (select count(*) from pg_trigger where tgrelid = 'public.products'::regclass and tgname in ('zzz_product_sheet_read_new', 'zzz_product_sheet_read_change') and tgenabled <> 'D') = 2 then 1 else 0 end) as se_anota_al_crear_y_al_cambiar;
select 1 / (case when not has_function_privilege('authenticated', 'public.product_sheet_read_take_v1(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.product_sheet_read_finish_v1(uuid,text,jsonb,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.dispatch_product_sheet_reads(uuid)', 'EXECUTE')
  and has_function_privilege('service_role', 'public.product_sheet_read_take_v1(uuid,text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.product_sheet_read_ask_v1(uuid)', 'EXECUTE') then 1 else 0 end) as cada_uno_con_su_permiso;
select 1 / (case when exists (select from public.claude_model_routes where route = 'product_sheet_read') then 1 else 0 end) as tiene_su_modelo;
select 1 / (case when pg_get_functiondef('public.product_sheet_v1(uuid)'::regprocedure) like '%reading%' then 1 else 0 end) as la_ficha_trae_su_lectura;
select 1 / (case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%product_sheet_reads%' then 1 else 0 end) as el_respaldo_la_conoce;
