-- El asistente lee qué medida manda, en qué no coinciden las fichas y qué cuenta la cantidad (20261220123000).
select 1 / (case when position('stock_need_fit_text_internal' in d.def) > 0 and position(' ya cuenta ' in d.def) > 0
    and position('Fichas del grupo: ' in d.def) > 0 and position(' contando ' in d.def) > 0 and position('search_word_pattern_internal' in d.def) > 0
  then 1 else 0 end) as lo_dice
  from (select pg_get_functiondef('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure) as def) d;
select 1 / (case when public.stock_need_fit_text_internal(
    '{"facts":[{"label":"Aro","value":"29","unit":null,"decisive":true}],"differs":[{"label":"Largo","unit":"mm","readings":[{"value":"60","matches":3},{"value":"48","matches":2}]}]}'
  ) = 'Medida que manda: aro 29. No coinciden en largo: 60 mm (3), 48 mm (2)' then 1 else 0 end) as en_frases;
select 1 / (case when has_function_privilege('authenticated', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('service_role', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('authenticated', 'public.stock_need_fit_text_internal(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.stock_need_fit_internal(uuid, text)', 'execute')
  then 1 else 0 end) as el_mismo_acceso;
