-- 20261213030000: el stock del proveedor para el asistente. Falla si faltan
-- las tablas de cómo se lee cada tienda y de sus lecturas, o su RLS; si un
-- rol firmado puede escribirlas a mano; si quien conversa no alcanza la puerta
-- del asistente o la llave pública sí; si los ayudantes internos quedaron a la
-- vista; o si las palabras de una búsqueda no se arman como se espera.
--   scripts/db/query.sh production --file supabase/manual_checks/verify_supplier_stock_for_the_assistant.sql

select 1 / (count(*) = 2)::integer as afirma_tablas_con_rls
  from pg_class class
  join pg_namespace namespace on namespace.oid = class.relnamespace
 where namespace.nspname = 'public'
   and class.relname in ('supplier_store_sources', 'supplier_store_readings')
   and class.relrowsecurity;

select 1 / (not exists (
  select 1
    from unnest(array['public.supplier_store_sources', 'public.supplier_store_readings']) table_name
   cross join unnest(array['anon', 'authenticated']) role_name
   cross join unnest(array['INSERT', 'UPDATE', 'DELETE']) privilege
   where has_table_privilege(role_name, table_name, privilege)
))::integer as afirma_nadie_escribe_a_mano;

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_supplier_stock_v1(text,text[],integer)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_supplier_stock_v1(text,text[],integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)', 'EXECUTE')
)::integer as afirma_puerta_del_asistente;

select 1 / (
  not has_function_privilege('authenticated',
    'public.supplier_stock_query_tokens_internal_v1(text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.supplier_stock_query_key_internal_v1(text)', 'EXECUTE')
)::integer as afirma_ayudantes_internos;

select 1 / (
  public.supplier_stock_query_tokens_internal_v1('Motor  SELLADO de 118 mm')
    = array['motor', 'sellado', '118']
  and public.supplier_stock_query_key_internal_v1('  Cadena   11V ') = 'cadena 11v'
)::integer as afirma_palabras_de_la_busqueda;
