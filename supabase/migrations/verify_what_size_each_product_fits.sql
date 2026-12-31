-- Read-back for 20261231640000_what_size_each_product_fits.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / (count(*) = 1)::integer as sizes_are_a_public_definer_read
from pg_proc
where oid = 'public.get_public_product_size_fits_v1(uuid,uuid[])'::regprocedure
  and prosecdef
  and provolatile = 's'
  and proconfig = array['search_path=pg_catalog, public, pg_temp']
  and has_function_privilege('anon', oid, 'execute')
  and has_function_privilege('authenticated', oid, 'execute')
  and has_function_privilege('service_role', oid, 'execute')
  and not exists (
    select 1 from aclexplode(proacl) entry
     where entry.grantee = 0 and entry.privilege_type = 'EXECUTE');

-- The shop's tubes answer, all of them public, each with a rim and a range.
with sizes as (
  select read.*
    from public.product_categories c
    cross join lateral public.get_public_product_size_fits_v1(c.tenant_id, array[c.id]) read
   where c.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
     and lower(c.name) = 'cámaras'
)
select 1 / (count(*) = 1)::integer as the_tubes_of_the_shop_say_what_they_fit
from (
  select count(*) as rows_read,
         count(*) filter (
           where p.is_active and p.is_published and p.show_on_website
             and p.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
             and sizes.rim_mm between 200 and 640
             and sizes.width_min_mm <= sizes.width_max_mm) as good
    from sizes
    join public.products p on p.id = sizes.product_id
) read
where read.rows_read > 50
  and read.good = read.rows_read;

-- Another shop's id gets nothing of this one.
select 1 / (count(*) = 1)::integer as no_shop_reads_another
from (
  select count(*) as leaked
    from public.product_categories c
    cross join lateral public.get_public_product_size_fits_v1(
      '00000000-0000-4000-8000-000000000000'::uuid, array[c.id]) read
   where c.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'::uuid
     and lower(c.name) = 'cámaras'
) other
where other.leaked = 0;
