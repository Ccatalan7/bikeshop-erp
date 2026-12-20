-- El texto del asistente trae el total entre modelos y el ritmo con el evento (20261220121000).
select 1 / (case when position(' modelos' in d.def) > 0 and position(' contando ' in d.def) > 0 and position('sólo se vende en ' in d.def) > 0
  then 1 else 0 end) as lo_dice
  from (select pg_get_functiondef('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure) as def) d;
select 1 / (case when has_function_privilege('authenticated', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
    and not has_function_privilege('service_role', 'public.assistant_list_stock_needs_v1(text, text, integer)', 'execute')
  then 1 else 0 end) as el_mismo_acceso;
