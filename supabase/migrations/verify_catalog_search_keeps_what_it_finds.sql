-- Read-back for 20261204233000_catalog_search_keeps_what_it_finds.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.
select 1 / count(*)::integer as correction_knows_what_the_search_finds
from pg_proc
where oid = 'public.catalog_search_correct_v1(uuid,text)'::regprocedure
  and prosecdef
  and prosrc like '%catalog_search_alt_v1(t.token)%'
  and prosrc like '%generate_series(3, length(typo.token) - 3)%'
  and has_function_privilege('service_role', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute');

-- The owner's search (2026-12-04) is no longer corrected to «lock shoe».
select 1 / count(*)::integer as rock_shox_stays_as_typed
from (
  select public.get_public_search_correction_v1(
    '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'rock shox') as fixed
) c
where c.fixed is null;

-- A word that is two store words typed together is parted.
select 1 / count(*)::integer as royalbaby_is_parted
from (
  select public.get_public_search_correction_v1(
    '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'royalbaby') as fixed
) c
where c.fixed = 'royal baby';

-- A typo is still corrected.
select 1 / count(*)::integer as kasco_is_still_casco
from (
  select public.get_public_search_correction_v1(
    '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'kasco') as fixed
) c
where c.fixed = 'casco';
