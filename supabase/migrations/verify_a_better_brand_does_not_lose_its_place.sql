-- Lo que tiene que quedar después de 20270102210000.
select 1 / (case when position('cheapest.least' in pg_get_functiondef('public.aliexpress_offers_internal(uuid)'::regprocedure)) > 0 then 1 else 0 end) as la_mas_barata_va_en_la_opcion;
select 1 / (case when position('{other,least}' in pg_get_functiondef('public.stock_need_position_internal(uuid)'::regprocedure)) > 0 then 1 else 0 end) as cuanto_deja_se_mira_con_ella;
