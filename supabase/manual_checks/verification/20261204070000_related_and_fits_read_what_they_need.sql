-- Read-back of 20261204070000. The first two fail before the migration and
-- pass after; the last two hold before and after, and are what says nothing
-- the store shows changed:
-- * the three readings of a name carry no SET, the ranking of related
--   products does not keep every offered product in memory and keeps its plan
--   in the connection, and the fit of tyres and tubes starts from the product;
-- * on the live catalog, a product that is neither a tyre nor a tube reads
--   the sheet of no other product to learn that nothing goes with it (it read
--   every tyre and every tube of the shop);
-- * on the live catalog, the size, the chain width and «for a child» read
--   from every product name are what the texts they replace read;
-- * on the live catalog, tyres still get their tubes.

select 1 / (case when
  (select count(*) = 3
      and bool_and(p.provolatile = 'i')
      and bool_and(p.proconfig is null)
      and bool_and(not p.proisstrict)
      and bool_and(not p.prosecdef)
      and count(*) filter (where l.lanname = 'sql') = 2
     from pg_proc p
     join pg_language l on l.oid = p.prolang
    where p.oid in (
      to_regprocedure('public.catalog_related_size_label_internal_v1(text)'),
      to_regprocedure('public.catalog_related_chain_width_internal_v1(text)'),
      to_regprocedure('public.catalog_related_is_kids_internal_v1(text)')))
  and (select count(*) = 2
      and bool_and(l.lanname = 'plpgsql')
      and bool_and(p.prosecdef)
      and bool_and(p.provolatile = 's')
      and bool_and(p.proconfig = array['search_path=pg_catalog, public, pg_temp']::text[])
      and bool_and(owner_role.rolname = 'postgres')
     from pg_proc p
     join pg_language l on l.oid = p.prolang
     join pg_roles owner_role on owner_role.oid = p.proowner
    where p.oid in (
      to_regprocedure('public.get_public_related_v2(uuid, uuid, integer)'),
      to_regprocedure('public.get_public_product_fits_v1(uuid, uuid, integer)')))
  and (select position('products as not materialized' in p.prosrc) > 0
         and position('public.catalog_related_size_label_internal_v1(' in p.prosrc) > 0
     from pg_proc p
    where p.oid = to_regprocedure('public.get_public_related_v2(uuid, uuid, integer)'))
  and (select position('own as materialized' in p.prosrc) > 0
         and position('f.subject_id = p_product_id' in p.prosrc) > 0
     from pg_proc p
    where p.oid = to_regprocedure('public.get_public_product_fits_v1(uuid, uuid, integer)'))
  and has_function_privilege('anon', 'public.get_public_product_fits_v1(uuid, uuid, integer)', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_related_v2(uuid, uuid, integer)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.catalog_related_size_label_internal_v1(text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.catalog_related_chain_width_internal_v1(text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.catalog_related_is_kids_internal_v1(text)', 'EXECUTE')
then 1 else 0 end) as relacionados_y_va_con_tienen_la_forma_nueva;

-- One product of the shop with the largest public catalog whose sheet says
-- none of the three facts the fit reads. The rows this transaction has read
-- of the sheets are counted right before and right after asking what goes
-- with it; each step reads the previous one, so they run in this order.
-- Without such a product, or in a shop with no tyres and tubes to read, the
-- check fails instead of passing on nothing.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), fit_facts as materialized (
  select f.subject_id
    from shop s
    join public.spec_facts f on f.tenant_id = s.tenant_id and f.subject_type = 'product'
    join public.spec_definitions d on d.id = f.spec_definition_id
   where d.key in ('bead_seat_diameter_mm', 'tire_width_mm', 'tube_fit_rows')
), picked as materialized (
  select s.tenant_id, listed.id, (select count(*) from fit_facts) as facts_of_the_shop
    from shop s
   cross join lateral public.get_public_products(
     s.tenant_id, null, null, null, null, null, false, 'name', 200, 0) listed
   where listed.id not in (select ff.subject_id from fit_facts ff)
   order by listed.id
   limit 1
), before_read as materialized (
  select k.tenant_id, k.id, k.facts_of_the_shop, counted.n as read_before
    from picked k
   cross join lateral (
     select coalesce(sum(coalesce(t.seq_tup_read, 0) + coalesce(t.idx_tup_fetch, 0)), 0) as n
       from pg_stat_xact_all_tables t
      where t.schemaname = 'public' and t.relname = 'spec_facts' and k.id is not null
   ) counted
), asked as materialized (
  select b.facts_of_the_shop, b.read_before, found.n as fits
    from before_read b
   cross join lateral (
     select count(*) as n
       from public.get_public_product_fits_v1(b.tenant_id, b.id, 6) fit
      where b.read_before is not null
   ) found
), after_read as materialized (
  select a.facts_of_the_shop, a.read_before, a.fits, counted.n as read_after
    from asked a
   cross join lateral (
     select coalesce(sum(coalesce(t.seq_tup_read, 0) + coalesce(t.idx_tup_fetch, 0)), 0) as n
       from pg_stat_xact_all_tables t
      where t.schemaname = 'public' and t.relname = 'spec_facts' and a.fits is not null
   ) counted
)
select 1 / coalesce((
  select case when
    r.facts_of_the_shop >= 100
    and r.fits = 0
    and r.read_after - r.read_before <= 2
  then 1 else 0 end
    from after_read r
), 0) as lo_que_no_es_neumatico_ni_camara_no_lee_fichas_ajenas;

-- Every product name of that shop, read by the three functions and by the
-- texts they replace.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), named as (
  select p.name, lower(p.name) as name_n
    from shop s
    join public.products p on p.tenant_id = s.tenant_id
), compared as (
  select count(*) as names,
         count(*) filter (where public.catalog_related_size_label_internal_v1(n.name) is not null) as with_size,
         count(*) filter (where public.catalog_related_size_label_internal_v1(n.name) is distinct from
           case coalesce(found.size[1], found.size[2])
             when '28' then '700'
             when '650b' then '27.5'
             when '27,5' then '27.5'
             else coalesce(found.size[1], found.size[2])
           end) as size_differs,
         count(*) filter (where public.catalog_related_chain_width_internal_v1(n.name) is distinct from
           (regexp_match(lower(coalesce(n.name, '')), '1/2\s*"?\s*x\s*(1/8|3/32|11/128|5/64)'))[1]) as width_differs,
         count(*) filter (where public.catalog_related_is_kids_internal_v1(n.name_n) is distinct from
           ((' ' || coalesce(n.name_n, '') || ' ')
             ~ ' (nino|nina|ninos|ninas|infantil|infantiles|youth|junior|kids|kid|juvenil) ')) as kids_differs
    from named n
   cross join lateral (
     select regexp_match(
              lower(coalesce(n.name, '')),
              '(?:^|[^0-9.,/])(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\s*(?:x|"|”|''''|c\y)'
              || '|(?:aro|rin|rodado)\s*(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\y'
            ) as size
   ) found
)
select 1 / coalesce((
  select case when
    c.names > 0
    and c.with_size > 0
    and c.size_differs = 0
    and c.width_differs = 0
    and c.kids_differs = 0
  then 1 else 0 end
    from compared c
), 0) as los_nombres_se_leen_igual;

-- Tyres still get their tubes: of the first twenty listed products whose sheet
-- says a bead seat, at least one has something that goes with it.
with shop as materialized (
  select p.tenant_id
    from public.products p
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   group by p.tenant_id
   order by count(*) desc, p.tenant_id
   limit 1
), sized as materialized (
  select distinct s.tenant_id, f.subject_id as id
    from shop s
    join public.spec_facts f on f.tenant_id = s.tenant_id and f.subject_type = 'product' and f.subject_scope is null
    join public.spec_definitions d on d.id = f.spec_definition_id and d.key = 'bead_seat_diameter_mm'
    join public.products p on p.tenant_id = s.tenant_id and p.id = f.subject_id
   where p.is_active
     and coalesce(p.is_published, false)
     and coalesce(p.show_on_website, false)
   order by f.subject_id
   limit 20
)
select 1 / coalesce((
  select case when count(*) filter (where fit.n > 0) >= 1 then 1 else 0 end
    from sized z
   cross join lateral (
     select count(*) as n from public.get_public_product_fits_v1(z.tenant_id, z.id, 6) one
   ) fit
), 0) as los_neumaticos_siguen_teniendo_sus_camaras;
