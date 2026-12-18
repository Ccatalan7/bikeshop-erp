-- Deshace 20261218191000_pata_de_cambio_is_the_derailleur.sql: «pata de cambio» vuelve a
-- la postiza y el grupo a llamarse «Pata de cambio».
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218191000_pata_de_cambio_is_the_derailleur.sql

begin;

set local lock_timeout = '5s';

update public.catalog_search_terms terms
   set phrases = array(select phrase from unnest(terms.phrases) phrase
                        where phrase not in ('pata de cambio', 'pata del cambio', 'pata de cambios')),
       updated_at = now()
 where terms.tenant_id is null and terms.concept = 'cambio';

update public.catalog_search_terms terms
   set phrases = array['pata de cambio', 'pata del cambio', 'colgador de cambio'],
       label = 'Pata de cambio',
       updated_at = now()
 where terms.tenant_id is null and terms.concept = 'pata_de_cambio';

commit;
