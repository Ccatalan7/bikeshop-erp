-- Lo prometido por 20261229120000: toda diferencia que se muestra vale la pena, y el asistente la conoce.
select 1/(case when not exists (
  select 1 from public.aliexpress_offers_internal('5443b130-cc28-45af-a420-cd500b288890') o
   where (o.offer #>> '{other,saves}')::numeric < 1500) then 1 else 0 end) as sin_diferencias_chicas;
select 1/(case when pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure) like '%Lo mismo está en otra publicación%'
                and pg_get_functiondef('public.aliexpress_offers_internal(uuid)'::regprocedure) like '%same.units%'
               then 1 else 0 end) as las_dos;
select 1/(case when not has_function_privilege('authenticated', 'public.aliexpress_offers_internal(uuid)', 'execute')
                and has_function_privilege('authenticated', 'public.assistant_list_stock_needs_v1(text,text,integer)', 'execute')
                and not has_function_privilege('anon', 'public.assistant_list_stock_needs_v1(text,text,integer)', 'execute')
               then 1 else 0 end) as permisos;
