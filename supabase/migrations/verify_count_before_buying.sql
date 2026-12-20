-- Contar antes de comprar (20261220141000).
select 1 / (case when position('raw_pack_count' in pg_get_functiondef('public.stock_count_groups_internal(uuid, timestamptz)'::regprocedure)) > 0
  then 1 else 0 end) as el_paquete_es_duda;
select 1 / (case when position('bajo cero en el ERP' in d.def) > 0 and position('stock_need_fit_text_internal' in d.def) > 0
    and position(' ya cuenta ' in d.def) > 0 and position('Fichas del grupo: ' in d.def) > 0 then 1 else 0 end) as el_asistente_avisa
  from (select pg_get_functiondef('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure) as def) d;
select 1 / (case when not has_function_privilege('authenticated', 'public.stock_count_groups_internal(uuid, timestamptz)', 'execute')
    and has_function_privilege('authenticated', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
  then 1 else 0 end) as el_mismo_acceso;
