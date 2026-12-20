-- Sólo lee. Cada fila da error si la promesa no se cumple.
select 1 / (case when (select count(distinct x.need_key) = 1 from (values
    ('Pastilla Uno para SRAM', 'SRAM Level y DB (2 pistones)'), ('Pastilla Dos BRX', 'SRAM Level y DB')) v(n, s)
    cross join lateral public.stock_need_internal('Pastillas', v.n, jsonb_build_object('braking_surface', 'Disco', 'pad_shape_code', v.s)) x)
  then 1 else 0 end) as la_misma_forma_queda_junta;
select 1 / (case when (select count(distinct x.need_key) = 3 from (values
    ('SRAM Level y DB (2 pistones)'), ('SRAM Guide y G2 (4 pistones)'), ('Avid BB7 y Juicy')) v(s)
    cross join lateral public.stock_need_internal('Pastillas', 'Pastilla Uno para SRAM', jsonb_build_object('braking_surface', 'Disco', 'pad_shape_code', v.s)) x)
  then 1 else 0 end) as formas_distintas_quedan_aparte;
select 1 / (case when not exists (select 1 from public.stock_need_internal('Pastillas', 'Pastilla para Avid y SRAM', '{"braking_surface":"Disco"}'))
  then 1 else 0 end) as la_marca_sola_no_agrupa;
select 1 / (case when position('pad_shape_code' in pg_get_functiondef('public.stock_need_facts_internal(uuid)'::regprocedure)) > 0
  then 1 else 0 end) as la_forma_llega_al_calculo;
