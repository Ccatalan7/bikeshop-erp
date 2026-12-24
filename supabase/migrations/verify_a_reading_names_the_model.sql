-- Lectura de 20261223550000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when pg_get_functiondef('public.product_sheet_read_finish_v1(uuid,text,jsonb,text)'::regprocedure) like '%v_named%model_saved%before_it%' then 1 else 0 end) as la_lectura_anota_el_modelo;
select 1 / (case when pg_get_functiondef('public.spec_save_product_with_specs_internal_v2(jsonb,boolean,uuid,integer,jsonb,bigint,text,text,timestamptz,jsonb,jsonb,integer)'::regprocedure)
  like '%product_sheet_read_added_internal%model_saved%' then 1 else 0 end) as guardar_no_lo_borra;
select 1 / (case when pg_get_functiondef('public.product_sheet_read_status_v1(uuid)'::regprocedure) like '%model_saved%' then 1 else 0 end) as la_ficha_lo_dice;
