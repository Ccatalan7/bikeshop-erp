-- «Pata de cambio» es el cambio trasero (2026-12-18, R-123).
--
-- El vocabulario de la búsqueda (20261024030000) ponía «pata de cambio» y «pata del
-- cambio» en la postiza. En el comercio chileno «pata de cambio» es el cambio trasero
-- completo (así se venden el RD-TZ500 y el RD-TY200 de Shimano en las tiendas grandes),
-- y el taller la usa igual: de los trabajos que la pidieron y cobraron algo del cambio,
-- 10 de 13 llevaron un cambio trasero y 2 una rectificación de postiza. La postiza
-- queda con sus nombres (postiza, patilla, hanger, «pata postiza», «colgador de
-- cambio», «fusible de cambio») y su grupo se llama «Postiza».
--
-- Cambiar el vocabulario olvida los documentos de búsqueda (disparador
-- catalog_search_documents_forget_all), que se vuelven a armar solos.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218191000_pata_de_cambio_is_the_derailleur.sql

begin;

set local lock_timeout = '5s';

update public.catalog_search_terms terms
   set phrases = terms.phrases || array(
         select phrase from unnest(array['pata de cambio', 'pata del cambio', 'pata de cambios']) phrase
          where not phrase = any (terms.phrases)),
       updated_at = now()
 where terms.tenant_id is null and terms.concept = 'cambio'
   and not terms.phrases @> array['pata de cambio', 'pata del cambio', 'pata de cambios'];

update public.catalog_search_terms terms
   set phrases = array(
         select phrase from unnest(terms.phrases) phrase
          where phrase not in ('pata de cambio', 'pata del cambio', 'pata de cambios'))
       || array(
         select phrase from unnest(array['pata postiza', 'fusible de cambio']) phrase
          where not phrase = any (terms.phrases)),
       label = 'Postiza',
       updated_at = now()
 where terms.tenant_id is null and terms.concept = 'pata_de_cambio'
   and (terms.phrases && array['pata de cambio', 'pata del cambio', 'pata de cambios']
        or not terms.phrases @> array['pata postiza', 'fusible de cambio']
        or terms.label is distinct from 'Postiza');

commit;
