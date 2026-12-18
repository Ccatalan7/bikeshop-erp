-- Verifica 20261218191000_pata_de_cambio_is_the_derailleur.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- «Pata de cambio» está en el cambio y en ningún otro grupo compartido.
select 1 / (select count(*) = 1 and bool_and(terms.concept = 'cambio')
              from public.catalog_search_terms terms
             where terms.tenant_id is null and 'pata de cambio' = any (terms.phrases))::integer as pata_es_el_cambio;

-- La postiza conserva sus nombres y se llama «Postiza».
select 1 / (select terms.label = 'Postiza'
                   and terms.terms @> array['postiza', 'postizas', 'hanger', 'patilla']
                   and terms.phrases @> array['pata postiza', 'colgador de cambio', 'fusible de cambio']
                   and not terms.phrases && array['pata de cambio', 'pata del cambio']
              from public.catalog_search_terms terms
             where terms.tenant_id is null and terms.concept = 'pata_de_cambio')::integer as la_postiza;
