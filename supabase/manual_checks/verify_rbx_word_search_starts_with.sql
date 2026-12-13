-- Read-back de 20261213084300_rbx_word_search_starts_with.sql.
-- Cada fila debe decir ok = true.

select 'la sonda de RBX declara que su buscador calza por comienzo' as check_name,
       not exists (
         select 1
         from public.supplier_portal_probes probe
         join public.suppliers supplier
           on supplier.id = probe.supplier_id and supplier.tenant_id = probe.tenant_id
         where supplier.name = 'RBX'
           and probe.need_search_adapter is not null
           and probe.need_search_url_template like 'http://www.rburgos.cl/%'
           and coalesce(probe.need_search_adapter #>> '{word_search,match}', '') <> 'prefix'
       ) as ok
union all
select 'y cómo se recorren sus páginas, de 10 filas',
       not exists (
         select 1
         from public.supplier_portal_probes probe
         join public.suppliers supplier
           on supplier.id = probe.supplier_id and supplier.tenant_id = probe.tenant_id
         where supplier.name = 'RBX'
           and probe.need_search_adapter is not null
           and probe.need_search_url_template like 'http://www.rburgos.cl/%'
           and (coalesce(probe.need_search_adapter #>> '{word_search,page_parameter}', '') <> 'paginaabsoluta'
             or coalesce(probe.need_search_adapter #>> '{word_search,page_size}', '') <> '10'
             or position('paginaabsoluta=' in probe.need_search_url_template) = 0)
       )
union all
select 'la página de error es «no hay» sólo para la búsqueda por palabra',
       not exists (
         select 1
         from public.supplier_portal_probes probe
         where probe.need_search_adapter #> '{result_schema,no_result_phrases}'
               @> '["Error interno en el servidor"]'::jsonb
       )
union all
select 'ningún adaptador quedó fuera de su forma',
       not exists (
         select 1
         from public.supplier_portal_probes probe
         where probe.need_search_adapter is not null
           and probe.need_search_adapter ? 'word_search'
           and jsonb_typeof(probe.need_search_adapter -> 'word_search') <> 'object'
       );
