-- Read-back de 20261214200000_suppliers_are_asked_in_the_shop_words.sql.
-- Cada fila debe decir ok = true.

select 'los otros nombres salen del vocabulario, escritos como en el catálogo' as check_name,
       to_regprocedure('private.supplier_query_other_names_v1(uuid,text)') is not null
       and exists (
         select 1
         from public.tenants tenant
         where 'piñon 11v' = any(private.supplier_query_other_names_v1(tenant.id, 'cassette 11v'))
           and 'disco 160' = any(private.supplier_query_other_names_v1(tenant.id, 'rotor 160'))
           and 'piola freno' = any(private.supplier_query_other_names_v1(tenant.id, 'cable freno'))
           and 'aceite mineral' = any(private.supplier_query_other_names_v1(tenant.id, 'liquido frenos mineral'))
           and cardinality(private.supplier_query_other_names_v1(tenant.id, 'camara 29')) = 0
       ) as ok
union all
select 'nadie los llama desde fuera',
       not exists (
         select 1
         from pg_proc
         cross join unnest(array['anon', 'authenticated']) role_name
         where pronamespace = 'private'::regnamespace
           and proname in ('supplier_word_stem_v1', 'supplier_query_words_v1',
             'supplier_query_other_names_v1', 'supplier_feed_stock_v1')
           and has_function_privilege(role_name, oid, 'EXECUTE')
       )
union all
select 'la revisión de stock los usa con el archivo y se los da al servidor',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%jsonb_build_object(''otherNames'', to_jsonb(v_other_names))%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%jsonb_build_object(''searchedAs'', v_name)%'
union all
select 'y el equipo que lee por otro los recibe con el pedido',
       pg_get_functiondef(
         'public.assistant_supplier_read_request_v1(uuid,boolean)'::regprocedure
       ) like '%''otherNames'', to_jsonb(private.supplier_query_other_names_v1(%'
union all
select 'las puertas siguen siendo de quien inició sesión',
       (select bool_and(
          has_function_privilege('authenticated', oid, 'EXECUTE')
          and has_function_privilege('service_role', oid, 'EXECUTE')
          and not has_function_privilege('anon', oid, 'EXECUTE'))
        from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname in ('assistant_supplier_stock_v1', 'assistant_supplier_read_request_v1'));
