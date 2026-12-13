-- Read-back de 20261213091100_rbx_search_words_in_latin1.sql.
-- Cada fila debe decir ok = true.

select 'la sonda de RBX dice en qué codificación espera lo buscado' as check_name,
       not exists (
         select 1
         from public.supplier_portal_probes probe
         join public.suppliers supplier
           on supplier.id = probe.supplier_id and supplier.tenant_id = probe.tenant_id
         where supplier.name = 'RBX'
           and probe.need_search_adapter #>> '{word_search,match}' = 'prefix'
           and probe.need_search_url_template like 'http://www.rburgos.cl/%'
           and coalesce(probe.need_search_adapter #>> '{word_search,term_encoding}', '') <> 'latin1'
       ) as ok
union all
select 'y conserva lo demás que declaró de su buscador',
       not exists (
         select 1
         from public.supplier_portal_probes probe
         where probe.need_search_adapter #>> '{word_search,term_encoding}' = 'latin1'
           and (coalesce(probe.need_search_adapter #>> '{word_search,match}', '') <> 'prefix'
             or coalesce(probe.need_search_adapter #>> '{word_search,page_parameter}', '') = ''
             or coalesce(probe.need_search_adapter #>> '{word_search,control_term}', '') = '')
       );
