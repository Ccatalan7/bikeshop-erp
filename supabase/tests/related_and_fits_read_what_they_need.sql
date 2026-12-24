-- 20261204070000: «relacionados» and «va con» read what they need.
--
-- The bodies that were live in production on 2026-12-04 are kept here as
-- temporary functions: the three readings of a product's name as they were
-- (SQL with SET, which the planner cannot merge), the ranking of related
-- products calling those, and the fit of tyres and tubes that built every
-- tyre and every tube of the shop for each product. Every product of the
-- fixture is asked both ways, with every limit, and must get the same.
begin;

select plan(30);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.old_chain_width(p_name text)
returns text language sql immutable
set search_path = pg_catalog
as $old$
  select (regexp_match(
            lower(coalesce(p_name, '')),
            '1/2\s*"?\s*x\s*(1/8|3/32|11/128|5/64)'))[1]
$old$;

create function pg_temp.old_is_kids(p_name_n text)
returns boolean language sql immutable
set search_path = pg_catalog
as $old$
  select (' ' || coalesce(p_name_n, '') || ' ')
         ~ ' (nino|nina|ninos|ninas|infantil|infantiles|youth|junior|kids|kid|juvenil) '
$old$;

create function pg_temp.old_size_label(p_name text)
returns text language sql immutable
set search_path = pg_catalog
as $old$
  select case coalesce(found.size[1], found.size[2])
           when '28' then '700'
           when '650b' then '27.5'
           when '27,5' then '27.5'
           else coalesce(found.size[1], found.size[2])
         end
    from (
      select regexp_match(
               lower(coalesce(p_name, '')),
               '(?:^|[^0-9.,/])(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\s*(?:x|"|”|''''|c\y)'
               || '|(?:aro|rin|rodado)\s*(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\y'
             ) as size
    ) found
$old$;

create function pg_temp.old_related(p_tenant_id uuid, p_product_id uuid, p_limit integer default 9)
returns table(product_id uuid, place integer, kind text)
language sql stable
set search_path = pg_catalog, public, pg_temp
as $old$
with products as (
    -- Each product of the store as the ranking reads it.
    select p.id,
           p.category_id,
           -- «Genérico», a marketplace or a country says nothing of the
           -- product: only a real brand counts as the same brand.
           case
             when lower(coalesce(brand.name, '')) in (
               '', 'genérico', 'generico', 'genérica', 'generica', 'aliexpress',
               'taiwan', 'china', 'sin marca', 'compatible', 'varios', 'otros')
               then null
             else p.brand_id
           end as brand_key,
           coalesce(nullif(p.website_price, 0), p.price) as price,
           coalesce(document.own_parts, '{}'::text[]) as parts,
           coalesce(nullif(document.name_n, ''), lower(p.name)) as name_n,
           -- A 1/8 chain is single speed: it says «speeds 1» to whatever
           -- names its speeds.
           coalesce(document.measures, '{}'::text[])
             || case
                  when pg_temp.old_chain_width(p.name) = '1/8'
                   and not exists (
                         select 1
                           from unnest(coalesce(document.measures, '{}'::text[])) measure
                          where measure like 'speeds:%')
                    then array['speeds:1']
                  else '{}'::text[]
                end as measures,
           pg_temp.old_size_label(p.name) as size_label,
           pg_temp.old_chain_width(p.name) as chain_width,
           pg_temp.old_is_kids(
             coalesce(nullif(document.name_n, ''), lower(p.name))) as kids,
           member.model_id,
           p.is_active
             and p.is_published
             and p.show_on_website
             and not coalesce(p.is_service, false)
             and coalesce(p.product_type, 'product') <> 'service'
             and coalesce(nullif(p.website_price, 0), p.price) > 0
             -- Buyable today: on the shelf, not counted, or bought to order.
             and (coalesce(p.stock_quantity, 0) > 0
                  or not coalesce(p.track_stock, true)
                  or coalesce(terms.is_active, false)) as offered,
           (coalesce(p.stock_quantity, 0) > 0 or not coalesce(p.track_stock, true)) as in_stock,
           coalesce(popularity.tickets, 0) as tickets
      from public.products p
      left join public.product_brands brand
        on brand.id = p.brand_id
      left join public.catalog_search_documents document
        on document.tenant_id = p.tenant_id
       and document.product_id = p.id
      left join public.product_model_members member
        on member.tenant_id = p.tenant_id
       and member.product_id = p.id
      left join public.product_on_order_terms terms
        on terms.tenant_id = p.tenant_id
       and terms.product_id = p.id
      left join public.catalog_product_popularity popularity
        on popularity.tenant_id = p.tenant_id
       and popularity.product_id = p.id
     where p.tenant_id = p_tenant_id
       -- Only the page's product and what could be shown: the names of
       -- everything else are never read (20261121030000: 165 ms → ~100).
       and (p.id = p_product_id
            or (p.is_active
                and p.is_published
                and p.show_on_website
                and not coalesce(p.is_service, false)
                and coalesce(p.product_type, 'product') <> 'service'
                and coalesce(nullif(p.website_price, 0), p.price) > 0
                and (coalesce(p.stock_quantity, 0) > 0
                     or not coalesce(p.track_stock, true)
                     or coalesce(terms.is_active, false))))
  ),
  base as (
    select products.* from products where products.id = p_product_id
  ),
  links as (
    -- What the shop sells with this kind of part: a workshop pair, or a sale
    -- pattern seen at least eight times, in at least 8 of each 100 tickets,
    -- and three times more than chance (a full service sells grips with a
    -- chain; that is not a reason to suggest them).
    select link.other_part, max(link.strength) as strength
      from base
      join public.catalog_part_affinity link
        on link.tenant_id = p_tenant_id
       and link.part = any (base.parts)
       and not (link.other_part = any (base.parts))
     where link.workshop
        or (link.together >= 8 and link.strength >= 0.08 and coalesce(link.lift, 0) >= 3)
     group by link.other_part
  ),
  pool as (
    select products.*
      from products
      cross join base
     where products.id <> base.id
       and products.offered
       -- The page's own sizes and colors are in its selector.
       and (base.model_id is null or products.model_id is distinct from base.model_id)
  ),
  first_pass as (
    select pool.*,
           case
             when cardinality(base.parts) > 0 and pool.parts && base.parts then 'alternativa'
             when link.strength is not null then 'complemento'
             when pool.category_id = base.category_id then 'categoria'
           end as kind,
           link.other_part as via_part,
           coalesce(link.strength, 0) as strength,
           -- A broad word (a «protector» may be a frame sticker or a
           -- backpack cover) needs a resemblance to count as the same thing.
           (pool.parts && base.parts
             and array(select unnest(pool.parts) intersect select unnest(base.parts))
                 <@ array['protector', 'herramienta', 'adaptador']) as broad_type,
           similarity(pool.name_n, base.name_n) as likeness,
           coalesce(base.brand_key is not null and pool.brand_key = base.brand_key, false) as same_brand,
           case
             when base.price > 0 and pool.price > 0
               then greatest(-1, 1 - abs(ln(pool.price / base.price)) / ln(4))
             else 0
           end as price_close,
           (pool.kids is distinct from base.kids) as kids_clash,
           (pool.size_label is not null and base.size_label is not null
             and pool.size_label <> base.size_label) as size_clash,
           (pool.chain_width is not null and base.chain_width is not null
             and pool.chain_width <> base.chain_width) as chain_clash,
           -- A tube, tyre, rim or wheel that does not say its size, for a
           -- product that does.
           (base.size_label is not null and pool.size_label is null
             and pool.parts && array['camara', 'neumatico', 'llanta', 'rueda', 'cinta_llanta']
           ) as size_unknown,
           -- A measure both name (bead seat, speeds) with no value in common.
           exists (
             select 1
               from unnest(pool.measures) own(measure)
              where split_part(own.measure, ':', 1) in (
                      select split_part(other.measure, ':', 1)
                        from unnest(base.measures) other(measure))
              group by split_part(own.measure, ':', 1)
             having not bool_or(own.measure = any (base.measures))
           ) as measure_clash
      from pool
      cross join base
      left join lateral (
        select candidate_link.other_part, candidate_link.strength
          from links candidate_link
         where candidate_link.other_part = any (pool.parts)
         order by candidate_link.strength desc, candidate_link.other_part
         limit 1
      ) link on true
  ),
  pre as (
    select first_pass.*,
           case first_pass.kind
             -- A much cheaper or dearer one (four times or more) is another
             -- class of product: a $6.000 kids' set is no alternative to a
             -- $65.990 Leatt knee pad.
             when 'alternativa' then 1000 + 250 * first_pass.likeness
               + case when first_pass.price_close >= 0 then 120 else 300 end
                 * first_pass.price_close
             when 'complemento' then 600 + 400 * least(first_pass.strength, 1)
             else 200 + 300 * first_pass.likeness
           end
           + 60 * first_pass.same_brand::int
           + 20 * first_pass.in_stock::int
           + least(30, 6 * ln(1 + first_pass.tickets))
           - case
               when first_pass.kids_clash or first_pass.size_clash
                 or first_pass.chain_clash or first_pass.measure_clash then 2000
               else 0
             end
           - case when first_pass.size_unknown then 600 else 0 end as pre_score
      from first_pass
     where first_pass.kind is not null
  ),
  top as (
    select pre.*
      from pre
     where pre.pre_score > 0
     order by pre.pre_score desc, pre.id
     limit 60
  ),
  facets as (
    select value.product_id, value.spec_key, value.value_text
      from public.spec_public_facet_values_compute_internal_v1(
             p_tenant_id,
             array(select top.id from top) || array[p_product_id]
           ) value
  ),
  base_facets as (
    select facets.spec_key, facets.value_text
      from facets
     where facets.product_id = p_product_id
  ),
  critical as (
    -- Keys where a different value means it does not fit or is not the same
    -- thing: rim, valve, speeds, brake, mounts, threads, who it is for.
    select key
      from unnest(array[
        'bead_seat_diameter_mm', 'valve_standard', 'sprocket_count', 'chain_width_family',
        'braking_surface', 'rotor_mount_type', 'handlebar_clamp_mm',
        'grip_bar_nominal_diameter_mm', 'pedal_thread_standard', 'pedal_thread',
        'cassette_spline_standard', 'hub_old_mm', 'intended_audience', 'intended_rider',
        'tire_use', 'spoke_hole_count', 'drivetrain_mode', 'rear_derailleur_mount_type',
        'freewheel_thread_standard', 'spindle_interface', 'hub_axle_mount_kind', 'tool_kind'
      ]) key
     where key in (select base_facets.spec_key from base_facets)
  ),
  fit as (
    select top.id,
           (select count(distinct candidate.spec_key)
              from facets candidate
              join base_facets own
                on own.spec_key = candidate.spec_key
               and own.value_text = candidate.value_text
             where candidate.product_id = top.id) as shared,
           (select count(*)
              from critical
             where exists (
                     select 1 from facets candidate
                      where candidate.product_id = top.id
                        and candidate.spec_key = critical.key)
               and not exists (
                     select 1
                       from facets candidate
                       join base_facets own
                         on own.spec_key = candidate.spec_key
                        and own.value_text = candidate.value_text
                      where candidate.product_id = top.id
                        and candidate.spec_key = critical.key)) as clash,
           (select count(*)
              from critical
             where exists (
                     select 1 from facets candidate
                      where candidate.product_id = top.id
                        and candidate.spec_key = critical.key)) as known
      from top
  ),
  scored as (
    select top.*,
           top.pre_score
             + 80 * least(fit.shared, 4)
             - case when fit.clash > 0 then 2000 else 0 end
             -- Nothing in its sheet says it is the same size or use.
             - case
                 when top.kind = 'alternativa'
                  and fit.known = 0
                  and exists (select 1 from critical) then 150
                 else 0
               end
             -- A broad word with nothing else in common is not the same thing.
             - case
                 when top.kind = 'alternativa'
                  and top.broad_type
                  and top.likeness < 0.25
                  and fit.shared = 0
                  and not top.same_brand then 600
                 else 0
               end as score
      from top
      join fit on fit.id = top.id
  ),
  listed as (
    -- What the store publishes today, with the page's own id so the list is
    -- never empty (an empty list would read the whole catalog).
    select listed.id
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := array(select scored.id from scored where scored.score > 0)
                              || array[p_product_id],
             p_only_in_stock := false,
             p_limit := 61
           ) listed
  ),
  kept as (
    select scored.*,
           row_number() over (
             partition by coalesce(scored.model_id, scored.id)
             order by scored.score desc, scored.in_stock desc, scored.id
           ) as model_rank
      from scored
      join listed on listed.id = scored.id
     where scored.score >= case scored.kind
             when 'alternativa' then 900
             when 'complemento' then 550
             else 250
           end
  ),
  grouped as (
    select kept.*,
           row_number() over (
             partition by kept.kind,
                          case when kept.kind = 'complemento' then kept.via_part end
             order by kept.score desc, kept.id
           ) as in_group
      from kept
     where kept.model_rank = 1
  ),
  ordered as (
    -- Up to five that replace it, then two of each thing that goes with it,
    -- then the rest by score: a third of a kind that goes with it at most,
    -- and the category's last.
    select grouped.id,
           grouped.kind,
           row_number() over (
             order by
               case
                 when grouped.kind = 'alternativa' and grouped.in_group <= 5 then 0
                 when grouped.kind = 'complemento' and grouped.in_group <= 2 then 1
                 when grouped.kind <> 'categoria' then 2
                 else 3
               end,
               grouped.score desc,
               grouped.id
           )::integer as place
      from grouped
     where grouped.kind <> 'complemento' or grouped.in_group <= 3
  )
  select ordered.id, ordered.place, ordered.kind
    from ordered
   where ordered.place <= greatest(1, least(coalesce(p_limit, 9), 24))
   order by ordered.place
$old$;

create function pg_temp.old_fits(p_tenant_id uuid, p_product_id uuid, p_limit integer default 6)
returns table(kind text, product_id uuid, fit_position integer)
language sql stable
set search_path = pg_catalog, public, pg_temp
as $old$
  with facts as (
    -- The product facts the fit reads, customer-visible definitions only.
    select f.subject_id, d.key, f.value_number, f.value_json
      from public.spec_facts f
      join public.spec_definitions d on d.id = f.spec_definition_id
     where f.tenant_id = p_tenant_id
       and f.subject_type = 'product'
       and f.subject_scope is null
       and d.is_customer_visible
       and d.key in ('bead_seat_diameter_mm', 'tire_width_mm', 'tube_fit_rows')
  ),
  tube_rows as (
    select facts.subject_id,
           (row_value->'values'->>'bead_seat_diameter_mm')::numeric as bsd,
           (row_value->'values'->>'width_min_mm')::numeric as width_min,
           (row_value->'values'->>'width_max_mm')::numeric as width_max
      from facts
      cross join lateral jsonb_array_elements(
             case when jsonb_typeof(facts.value_json->'rows') = 'array'
               then facts.value_json->'rows' else '[]'::jsonb end) row_value
     where facts.key = 'tube_fit_rows'
       and row_value->'values'->>'bead_seat_diameter_mm' ~ '^[0-9]+(\.[0-9]+)?$'
       and row_value->'values'->>'width_min_mm' ~ '^[0-9]+(\.[0-9]+)?$'
       and row_value->'values'->>'width_max_mm' ~ '^[0-9]+(\.[0-9]+)?$'
  ),
  tyres as (
    select diameter.subject_id,
           diameter.value_number as bsd,
           width.value_number as width
      from facts diameter
      join facts width
        on width.subject_id = diameter.subject_id
       and width.key = 'tire_width_mm'
       and width.value_number is not null
     where diameter.key = 'bead_seat_diameter_mm'
       and diameter.value_number is not null
       and not exists (
         select 1 from tube_rows where tube_rows.subject_id = diameter.subject_id
       )
  ),
  matches as (
    -- A tyre: the tubes whose rows hold it.
    select 'tubes'::text as kind, tube_rows.subject_id as id
      from tyres
      join tube_rows
        on tube_rows.bsd = tyres.bsd
       and tyres.width between tube_rows.width_min and tube_rows.width_max
     where tyres.subject_id = p_product_id
    union
    -- A tube: the tyres its rows hold.
    select 'tyres'::text, tyres.subject_id
      from tube_rows
      join tyres
        on tyres.bsd = tube_rows.bsd
       and tyres.width between tube_rows.width_min and tube_rows.width_max
     where tube_rows.subject_id = p_product_id
  ),
  listed as (
    select listed.id, listed.price, listed.name
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             -- An empty or null list is the whole catalog to the listing:
             -- with no match it reads only the product itself, left out below.
             p_product_ids := coalesce(
               (select array_agg(distinct matches.id) from matches),
               array[p_product_id]),
             p_only_in_stock := true,
             p_limit := 200
           ) listed
     where listed.id <> p_product_id
  )
  select (select min(matches.kind) from matches),
         listed.id,
         row_number() over (order by listed.price, listed.name)::integer
    from listed
   where exists (select 1 from matches)
   order by 3
   limit greatest(1, least(coalesce(p_limit, 6), 24))
$old$;

-- Fixtures without triggers.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('f17a0000-0000-4000-8000-000000000001', 'Tienda de relacionados', 'relacionados@example.invalid', 'America/Santiago', true),
  ('f17a0000-0000-4000-8000-000000000002', 'Otra tienda', 'otra-relacionados@example.invalid', 'America/Santiago', true);

insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order)
values
  ('f17a3000-0000-4000-8000-000000000001', 'f17a0000-0000-4000-8000-000000000001', 'Neumáticos', 'Neumáticos', null, 0, true, true, 1),
  ('f17a3000-0000-4000-8000-000000000002', 'f17a0000-0000-4000-8000-000000000001', 'Cámaras', 'Cámaras', null, 0, true, true, 2),
  ('f17a3000-0000-4000-8000-000000000003', 'f17a0000-0000-4000-8000-000000000001', 'Transmisión', 'Transmisión', null, 0, true, true, 3),
  ('f17a3000-0000-4000-8000-000000000004', 'f17a0000-0000-4000-8000-000000000001', 'Cascos', 'Cascos', null, 0, true, true, 4),
  ('f17a3000-0000-4000-8000-000000000005', 'f17a0000-0000-4000-8000-000000000001', 'Accesorios', 'Accesorios', null, 0, true, true, 5);

insert into public.product_brands (id, tenant_id, name, is_active)
values
  ('f17a4000-0000-4000-8000-000000000001', 'f17a0000-0000-4000-8000-000000000001', 'Kenda', true),
  ('f17a4000-0000-4000-8000-000000000002', 'f17a0000-0000-4000-8000-000000000001', 'Maxxis', true),
  ('f17a4000-0000-4000-8000-000000000003', 'f17a0000-0000-4000-8000-000000000001', 'WTB', true),
  ('f17a4000-0000-4000-8000-000000000004', 'f17a0000-0000-4000-8000-000000000001', 'Genérico', true),
  ('f17a4000-0000-4000-8000-000000000005', 'f17a0000-0000-4000-8000-000000000001', 'KMC', true),
  ('f17a4000-0000-4000-8000-000000000006', 'f17a0000-0000-4000-8000-000000000001', 'Shimano', true);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, category_id, brand_id
) values
  ('f17a2000-0000-4000-8000-000000000601', 'f17a0000-0000-4000-8000-000000000001', 'Neumático Kenda 700x25c', 'F17-601', 12000, 4800, 19, 'product', false, true, 3, 3, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000602', 'f17a0000-0000-4000-8000-000000000001', 'Neumático Maxxis 700x40c gravel', 'F17-602', 21000, 8400, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000002'),
  ('f17a2000-0000-4000-8000-000000000603', 'f17a0000-0000-4000-8000-000000000001', 'Neumático WTB 27.5 x 2.25', 'F17-603', 25000, 10000, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000003'),
  ('f17a2000-0000-4000-8000-000000000604', 'f17a0000-0000-4000-8000-000000000001', 'Neumático sin ancho aro 26', 'F17-604', 9000, 3600, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000001', null),
  ('f17a2000-0000-4000-8000-000000000605', 'f17a0000-0000-4000-8000-000000000001', 'Neumático agotado 700x25c', 'F17-605', 11000, 4400, 19, 'product', false, true, 0, 0, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000606', 'f17a0000-0000-4000-8000-000000000001', 'Neumático niño 20 x 1.75', 'F17-606', 8000, 3200, 19, 'product', false, true, 4, 4, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000611', 'f17a0000-0000-4000-8000-000000000001', 'Cámara 700 x 18/28 presta', 'F17-611', 4000, 1600, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000612', 'f17a0000-0000-4000-8000-000000000001', 'Cámara 700 y 27.5 ancha', 'F17-612', 5000, 2000, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', 'f17a4000-0000-4000-8000-000000000002'),
  ('f17a2000-0000-4000-8000-000000000613', 'f17a0000-0000-4000-8000-000000000001', 'Cámara mal cargada', 'F17-613', 4100, 1640, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', null),
  ('f17a2000-0000-4000-8000-000000000614', 'f17a0000-0000-4000-8000-000000000001', 'Cámara sin lista', 'F17-614', 4200, 1680, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', null),
  ('f17a2000-0000-4000-8000-000000000615', 'f17a0000-0000-4000-8000-000000000001', 'Cámara con medidas de neumático 700', 'F17-615', 4500, 1800, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000616', 'f17a0000-0000-4000-8000-000000000001', 'Cámara sin publicar 700', 'F17-616', 3900, 1560, 19, 'product', false, true, 5, 5, true, false, true, 'f17a3000-0000-4000-8000-000000000002', 'f17a4000-0000-4000-8000-000000000001'),
  ('f17a2000-0000-4000-8000-000000000617', 'f17a0000-0000-4000-8000-000000000001', 'Cámara 700 barata', 'F17-617', 3000, 1200, 19, 'product', false, true, 5, 5, true, true, true, 'f17a3000-0000-4000-8000-000000000002', 'f17a4000-0000-4000-8000-000000000004'),
  ('f17a2000-0000-4000-8000-000000000621', 'f17a0000-0000-4000-8000-000000000001', 'Cadena KMC 1/2" x 1/8 single speed', 'F17-621', 7000, 2800, 19, 'product', false, true, 6, 6, true, true, true, 'f17a3000-0000-4000-8000-000000000003', 'f17a4000-0000-4000-8000-000000000005'),
  ('f17a2000-0000-4000-8000-000000000622', 'f17a0000-0000-4000-8000-000000000001', 'Cadena KMC X11 1/2 x 11/128', 'F17-622', 26000, 10400, 19, 'product', false, true, 6, 6, true, true, true, 'f17a3000-0000-4000-8000-000000000003', 'f17a4000-0000-4000-8000-000000000005'),
  ('f17a2000-0000-4000-8000-000000000623', 'f17a0000-0000-4000-8000-000000000001', 'Cadena Shimano HG40 8v 1/2 x 3/32', 'F17-623', 12000, 4800, 19, 'product', false, false, 0, 0, true, true, true, 'f17a3000-0000-4000-8000-000000000003', 'f17a4000-0000-4000-8000-000000000006'),
  ('f17a2000-0000-4000-8000-000000000624', 'f17a0000-0000-4000-8000-000000000001', 'Cadena Shimano HG701 11v', 'F17-624', 30000, 12000, 19, 'product', false, true, 1, 1, true, true, true, 'f17a3000-0000-4000-8000-000000000003', 'f17a4000-0000-4000-8000-000000000006'),
  ('f17a2000-0000-4000-8000-000000000631', 'f17a0000-0000-4000-8000-000000000001', 'Casco niño Kali Chakra', 'F17-631', 20000, 8000, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000004', null),
  ('f17a2000-0000-4000-8000-000000000632', 'f17a0000-0000-4000-8000-000000000001', 'Casco Kali Maya adulto', 'F17-632', 60000, 24000, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000004', null),
  ('f17a2000-0000-4000-8000-000000000633', 'f17a0000-0000-4000-8000-000000000001', 'Casco Fox Mainframe Youth', 'F17-633', 55000, 22000, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000004', null),
  ('f17a2000-0000-4000-8000-000000000641', 'f17a0000-0000-4000-8000-000000000001', 'Protector de cuadro transparente', 'F17-641', 9000, 3600, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000005', 'f17a4000-0000-4000-8000-000000000004'),
  ('f17a2000-0000-4000-8000-000000000642', 'f17a0000-0000-4000-8000-000000000001', 'Protector de mochila impermeable', 'F17-642', 12000, 4800, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000005', 'f17a4000-0000-4000-8000-000000000004'),
  ('f17a2000-0000-4000-8000-000000000651', 'f17a0000-0000-4000-8000-000000000001', 'Guante Fox Ranger negro M', 'F17-651', 22000, 8800, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000005', null),
  ('f17a2000-0000-4000-8000-000000000652', 'f17a0000-0000-4000-8000-000000000001', 'Guante Fox Ranger negro L', 'F17-652', 22000, 8800, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000005', null),
  ('f17a2000-0000-4000-8000-000000000653', 'f17a0000-0000-4000-8000-000000000001', 'Guante Giro DND', 'F17-653', 24000, 9600, 19, 'product', false, true, 2, 2, true, true, true, 'f17a3000-0000-4000-8000-000000000005', null),
  ('f17a2000-0000-4000-8000-000000000661', 'f17a0000-0000-4000-8000-000000000001', 'Neumático a pedido 700x28c', 'F17-661', 15000, 6000, 19, 'product', false, true, 0, 0, true, true, true, 'f17a3000-0000-4000-8000-000000000001', 'f17a4000-0000-4000-8000-000000000002'),
  ('f17a2000-0000-4000-8000-000000000662', 'f17a0000-0000-4000-8000-000000000001', 'Aceite de cadena Finish Line', 'F17-662', 8000, 3200, 19, 'product', false, true, 9, 9, true, true, true, 'f17a3000-0000-4000-8000-000000000003', null),
  ('f17a2000-0000-4000-8000-000000000663', 'f17a0000-0000-4000-8000-000000000001', 'Servicio de cambio de cadena', 'F17-663', 5000, 2000, 19, 'service', true, false, 0, 0, true, true, true, 'f17a3000-0000-4000-8000-000000000003', null),
  ('f17a2000-0000-4000-8000-000000000701', 'f17a0000-0000-4000-8000-000000000002', 'Neumático de la otra tienda 700x25c', 'F17-701', 12000, 4000, 19,
   'product', false, true, 3, 3, true, true, true, null, null);

-- What the search knows of each product: its parts and its measures.
insert into public.catalog_search_documents (tenant_id, product_id, version, source_md5, name_n, own_parts, measures)
values
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 1, 'f17', 'neumatico kenda 700x25c', array['neumatico']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000602', 1, 'f17', 'neumatico maxxis 700x40c gravel', array['neumatico']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000603', 1, 'f17', 'neumatico wtb 27.5 x 2.25', array['neumatico']::text[], array['bead:584']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000604', 1, 'f17', 'neumatico sin ancho aro 26', array['neumatico']::text[], array['bead:559']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000605', 1, 'f17', 'neumatico agotado 700x25c', array['neumatico']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000606', 1, 'f17', 'neumatico nino 20 x 1.75', array['neumatico']::text[], array['bead:406']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000611', 1, 'f17', 'camara 700 x 18/28 presta', array['camara']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000612', 1, 'f17', 'camara 700 y 27.5 ancha', array['camara']::text[], array['bead:622', 'bead:584']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000613', 1, 'f17', 'camara mal cargada', array['camara']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000614', 1, 'f17', 'camara sin lista', array['camara']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000615', 1, 'f17', 'camara con medidas de neumatico 700', array['camara']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000616', 1, 'f17', 'camara sin publicar 700', array['camara']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000617', 1, 'f17', 'camara 700 barata', array['camara']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000621', 1, 'f17', 'cadena kmc 1/2 x 1/8 single speed', array['cadena']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000622', 1, 'f17', 'cadena kmc x11 1/2 x 11/128', array['cadena']::text[], array['speeds:11']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000623', 1, 'f17', 'cadena shimano hg40 8v 1/2 x 3/32', array['cadena']::text[], array['speeds:8']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000624', 1, 'f17', 'cadena shimano hg701 11v', array['cadena']::text[], array['speeds:11']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000631', 1, 'f17', 'casco nino kali chakra', array['casco']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000632', 1, 'f17', 'casco kali maya adulto', array['casco']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000633', 1, 'f17', 'casco fox mainframe youth', array['casco']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000641', 1, 'f17', 'protector de cuadro transparente', array['protector']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000642', 1, 'f17', 'protector de mochila impermeable', array['protector']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000651', 1, 'f17', 'guante fox ranger negro m', array['guante']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000652', 1, 'f17', 'guante fox ranger negro l', array['guante']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000653', 1, 'f17', 'guante giro dnd', array['guante']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000661', 1, 'f17', 'neumatico a pedido 700x28c', array['neumatico']::text[], array['bead:622']::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000662', 1, 'f17', 'aceite de cadena finish line', array['aceite']::text[], '{}'::text[]),
  ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000663', 1, 'f17', 'servicio de cambio de cadena', array['cadena']::text[], '{}'::text[]);

-- A model: the same glove in two sizes.
insert into public.product_models (id, tenant_id, name, axes)
values ('f17a6000-0000-4000-8000-000000000001', 'f17a0000-0000-4000-8000-000000000001', 'Guante Fox Ranger', '[{"name": "Talla"}]'::jsonb);
insert into public.product_model_members (product_id, tenant_id, model_id, options, position)
values
  ('f17a2000-0000-4000-8000-000000000651', 'f17a0000-0000-4000-8000-000000000001', 'f17a6000-0000-4000-8000-000000000001', '{"Talla": "M"}'::jsonb, 1),
  ('f17a2000-0000-4000-8000-000000000652', 'f17a0000-0000-4000-8000-000000000001', 'f17a6000-0000-4000-8000-000000000001', '{"Talla": "L"}'::jsonb, 2);

-- Sold out and bought to order: still offered.
insert into public.product_on_order_terms (product_id, tenant_id, is_active)
values ('f17a2000-0000-4000-8000-000000000661', 'f17a0000-0000-4000-8000-000000000001', true);

insert into public.catalog_part_affinity (tenant_id, part, other_part, together, part_tickets, strength, lift, source, workshop)
values
  ('f17a0000-0000-4000-8000-000000000001', 'neumatico', 'camara', 12, 40, 0.30, 4.0, 'ventas', false),
  ('f17a0000-0000-4000-8000-000000000001', 'camara', 'neumatico', 12, 60, 0.20, 4.0, 'ventas', false),
  ('f17a0000-0000-4000-8000-000000000001', 'cadena', 'aceite', 3, 30, 0.10, 1.0, 'taller', true),
  ('f17a0000-0000-4000-8000-000000000001', 'casco', 'guante', 9, 30, 0.30, 3.5, 'ventas', false),
  ('f17a0000-0000-4000-8000-000000000001', 'guante', 'casco', 2, 30, 0.05, 1.1, 'ventas', false);

insert into public.catalog_product_popularity (tenant_id, product_id, tickets)
values ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 12), ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000617', 30), ('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000632', 4);

-- The sheet: a tyre says its bead seat and its width, a tube the sizes it
-- holds.
insert into public.spec_definitions (id, tenant_id, key, label, data_type, is_filterable, is_customer_visible)
values
  ('f17a5000-0000-4000-8000-000000000001', 'f17a0000-0000-4000-8000-000000000001', 'bead_seat_diameter_mm', 'Aro (prueba)', 'number', true, true),
  ('f17a5000-0000-4000-8000-000000000002', 'f17a0000-0000-4000-8000-000000000001', 'tire_width_mm', 'Ancho (prueba)', 'number', true, true),
  ('f17a5000-0000-4000-8000-000000000003', 'f17a0000-0000-4000-8000-000000000001', 'tube_fit_rows', 'Medidas que cubre (prueba)', 'json', false, true);

insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number, subject_scope, value_json)
values
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000601', 'f17a5000-0000-4000-8000-000000000001', 622, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000601', 'f17a5000-0000-4000-8000-000000000002', 25, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000601', 'f17a5000-0000-4000-8000-000000000002', 99, 'rear', null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000602', 'f17a5000-0000-4000-8000-000000000001', 622, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000602', 'f17a5000-0000-4000-8000-000000000002', 40, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000603', 'f17a5000-0000-4000-8000-000000000001', 584, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000603', 'f17a5000-0000-4000-8000-000000000002', 57, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000604', 'f17a5000-0000-4000-8000-000000000001', 559, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000605', 'f17a5000-0000-4000-8000-000000000001', 622, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000605', 'f17a5000-0000-4000-8000-000000000002', 25, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000606', 'f17a5000-0000-4000-8000-000000000001', 406, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000606', 'f17a5000-0000-4000-8000-000000000002', 44, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000661', 'f17a5000-0000-4000-8000-000000000001', 622, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000661', 'f17a5000-0000-4000-8000-000000000002', 28, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000611', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "18", "width_max_mm": "28"}}]}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000612', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "28", "width_max_mm": "45"}}, {"values": {"bead_seat_diameter_mm": "584", "width_min_mm": "50", "width_max_mm": "60"}}]}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000613', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622mm", "width_min_mm": "x", "width_max_mm": "28"}}]}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000614', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": "no"}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000615', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "20", "width_max_mm": "30"}}]}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000615', 'f17a5000-0000-4000-8000-000000000001', 622, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000615', 'f17a5000-0000-4000-8000-000000000002', 23, null, null),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000616', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "18", "width_max_mm": "45"}}]}'::jsonb),
  ('f17a0000-0000-4000-8000-000000000001', 'product', 'f17a2000-0000-4000-8000-000000000617', 'f17a5000-0000-4000-8000-000000000003', null, null, '{"rows": [{"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "23", "width_max_mm": "32"}}, {"values": {"bead_seat_diameter_mm": "622", "width_min_mm": "24", "width_max_mm": "30"}}]}'::jsonb);

set local session_replication_role = origin;

create temporary table bases (id uuid) on commit drop;
insert into bases values ('f17a2000-0000-4000-8000-000000000601'::uuid), ('f17a2000-0000-4000-8000-000000000602'::uuid), ('f17a2000-0000-4000-8000-000000000603'::uuid), ('f17a2000-0000-4000-8000-000000000604'::uuid), ('f17a2000-0000-4000-8000-000000000605'::uuid), ('f17a2000-0000-4000-8000-000000000606'::uuid), ('f17a2000-0000-4000-8000-000000000611'::uuid), ('f17a2000-0000-4000-8000-000000000612'::uuid), ('f17a2000-0000-4000-8000-000000000613'::uuid), ('f17a2000-0000-4000-8000-000000000614'::uuid), ('f17a2000-0000-4000-8000-000000000615'::uuid), ('f17a2000-0000-4000-8000-000000000616'::uuid), ('f17a2000-0000-4000-8000-000000000617'::uuid), ('f17a2000-0000-4000-8000-000000000621'::uuid), ('f17a2000-0000-4000-8000-000000000622'::uuid), ('f17a2000-0000-4000-8000-000000000623'::uuid), ('f17a2000-0000-4000-8000-000000000624'::uuid), ('f17a2000-0000-4000-8000-000000000631'::uuid), ('f17a2000-0000-4000-8000-000000000632'::uuid), ('f17a2000-0000-4000-8000-000000000633'::uuid), ('f17a2000-0000-4000-8000-000000000641'::uuid), ('f17a2000-0000-4000-8000-000000000642'::uuid), ('f17a2000-0000-4000-8000-000000000651'::uuid), ('f17a2000-0000-4000-8000-000000000652'::uuid), ('f17a2000-0000-4000-8000-000000000653'::uuid), ('f17a2000-0000-4000-8000-000000000661'::uuid), ('f17a2000-0000-4000-8000-000000000662'::uuid), ('f17a2000-0000-4000-8000-000000000663'::uuid), ('f17a2000-0000-4000-8000-000000000999'::uuid);
create temporary table fit_limits (n integer) on commit drop;
insert into fit_limits values (6::integer), (1::integer), (24::integer), (100::integer), (0::integer), (-3::integer), (null::integer);
create temporary table rel_limits (n integer) on commit drop;
insert into rel_limits values (9::integer), (3::integer), (24::integer), (100::integer), (0::integer), (null::integer);

create temporary table names (name text, name_n text) on commit drop;
insert into names values
    ('Neumático Kenda 700x25c', null),
    ('NEUMATICO 29"X2.25', null),
    ('Neumático 29''''x2.10', null),
    ('Cámara 27,5 x 2.10', null),
    ('Camara 27.5 x 2.10', null),
    ('Rueda 650B gravel', null),
    ('Rueda 650b x 47', null),
    ('Llanta aro 26 doble pared', null),
    ('Bicicleta rodado 24', null),
    ('Rin 20 aluminio', null),
    ('Neumático 28" x 1.75', null),
    ('Neumático 28 c', null),
    ('Neumático 700c', null),
    ('Cámara 12 x 1/2', null),
    ('Cubierta 16"', null),
    ('Tubular 14 x 1.75', null),
    ('Bolsa de 20 unidades', null),
    ('Kit de 12 parches', null),
    ('Rotor 160', null),
    ('Eje 12x148', null),
    ('Cassette 11-28', null),
    ('Horquilla 29er', null),
    ('Neumático 2.25 x 29', null),
    ('Aro26', null),
    ('aro  27,5', null),
    ('RODADO 29', null),
    ('Portabidón', null),
    ('', null),
    (null, null),
    ('Cadena KMC 1/2" x 1/8', null),
    ('Cadena 1/2 X 3/32 8v', null),
    ('Cadena 1/2"x11/128', null),
    ('Cadena 1/2 x 5/64 12v', null),
    ('Cadena 1/2 x 1/4', null),
    ('Cadena single speed', null),
    ('cadena 1/2 "x 1/8', null),
    (null, 'casco nino kali'),
    (null, 'casco kali nina'),
    (null, 'bicicleta infantil aro 16'),
    (null, 'guantes infantiles'),
    (null, 'casco youth fox'),
    (null, 'casco junior'),
    (null, 'kids bike'),
    (null, 'kid'),
    (null, 'zapatillas juvenil'),
    (null, 'ninos'),
    (null, 'ninas'),
    (null, 'casco adulto'),
    (null, 'kidney belt'),
    (null, 'infantilmente'),
    (null, 'junior2'),
    (null, ''),
    (null, null),
    ('Neumático Kenda 700x25c', 'neumático kenda 700x25c'),
    ('Neumático Maxxis 700x40c gravel', 'neumático maxxis 700x40c gravel'),
    ('Neumático WTB 27.5 x 2.25', 'neumático wtb 27.5 x 2.25'),
    ('Neumático sin ancho aro 26', 'neumático sin ancho aro 26'),
    ('Neumático agotado 700x25c', 'neumático agotado 700x25c'),
    ('Neumático niño 20 x 1.75', 'neumático niño 20 x 1.75'),
    ('Cámara 700 x 18/28 presta', 'cámara 700 x 18/28 presta'),
    ('Cámara 700 y 27.5 ancha', 'cámara 700 y 27.5 ancha'),
    ('Cámara mal cargada', 'cámara mal cargada'),
    ('Cámara sin lista', 'cámara sin lista'),
    ('Cámara con medidas de neumático 700', 'cámara con medidas de neumático 700'),
    ('Cámara sin publicar 700', 'cámara sin publicar 700'),
    ('Cámara 700 barata', 'cámara 700 barata'),
    ('Cadena KMC 1/2" x 1/8 single speed', 'cadena kmc 1/2" x 1/8 single speed'),
    ('Cadena KMC X11 1/2 x 11/128', 'cadena kmc x11 1/2 x 11/128'),
    ('Cadena Shimano HG40 8v 1/2 x 3/32', 'cadena shimano hg40 8v 1/2 x 3/32'),
    ('Cadena Shimano HG701 11v', 'cadena shimano hg701 11v'),
    ('Casco niño Kali Chakra', 'casco niño kali chakra'),
    ('Casco Kali Maya adulto', 'casco kali maya adulto'),
    ('Casco Fox Mainframe Youth', 'casco fox mainframe youth'),
    ('Protector de cuadro transparente', 'protector de cuadro transparente'),
    ('Protector de mochila impermeable', 'protector de mochila impermeable'),
    ('Guante Fox Ranger negro M', 'guante fox ranger negro m'),
    ('Guante Fox Ranger negro L', 'guante fox ranger negro l'),
    ('Guante Giro DND', 'guante giro dnd'),
    ('Neumático a pedido 700x28c', 'neumático a pedido 700x28c'),
    ('Aceite de cadena Finish Line', 'aceite de cadena finish line'),
    ('Servicio de cambio de cadena', 'servicio de cambio de cadena');

create function pg_temp.plan_of(p_sql text)
returns text language plpgsql as $$
declare v_line text; v_plan text := '';
begin
  for v_line in execute 'explain (costs off, verbose) ' || p_sql loop
    v_plan := v_plan || v_line || E'\n';
  end loop;
  return v_plan;
end $$;

-- How many rows of a table this transaction has read so far.
create function pg_temp.rows_read(p_table text)
returns numeric language sql volatile as $$
  select coalesce(sum(coalesce(t.seq_tup_read, 0) + coalesce(t.idx_tup_fetch, 0)), 0)
    from pg_stat_xact_all_tables t
   where t.schemaname = 'public' and t.relname = p_table
$$;

-- The three readings of a name ---------------------------------------------------

select is(
  (select count(*) from names n
    where public.catalog_related_size_label_internal_v1(n.name) is distinct from pg_temp.old_size_label(n.name)),
  0::bigint,
  'the size a name says is what it was, for every name of the list'
);
select is(
  (select count(*) from names n
    where public.catalog_related_chain_width_internal_v1(n.name) is distinct from pg_temp.old_chain_width(n.name)),
  0::bigint,
  'and the chain width'
);
select is(
  (select count(*) from names n
    where public.catalog_related_is_kids_internal_v1(n.name_n) is distinct from pg_temp.old_is_kids(n.name_n)
       or public.catalog_related_is_kids_internal_v1(lower(n.name)) is distinct from pg_temp.old_is_kids(lower(n.name))),
  0::bigint,
  'and whether it is for a child'
);
select ok(
  (select count(*) filter (where pg_temp.old_size_label(n.name) is not null) >= 12
      and count(*) filter (where pg_temp.old_size_label(n.name) is null) >= 12
      and count(*) filter (where pg_temp.old_chain_width(n.name) is not null) >= 5
      and count(*) filter (where pg_temp.old_is_kids(n.name_n)) >= 8
     from names n),
  'the list has names with and without each of them'
);
select is(
  (select array_agg(public.catalog_related_size_label_internal_v1(x.name) order by x.n)
     from (values (1, 'Neumático 28" x 1.75'), (2, 'Rueda 650B x 47'), (3, 'Cámara 27,5 x 2.10'),
                  (4, 'Llanta aro 26'), (5, 'Neumático 700x25c'), (6, 'Kit de 12 parches'),
                  (7, 'Neumático 29''''x2.10'), (8, null)) x(n, name)),
  array['700', '27.5', '27.5', '26', '700', null, '29', null]::text[],
  '28 is 700, 650b and «27,5» are 27.5, and a count of patches is no size'
);
select is(
  (select array_agg(public.catalog_related_chain_width_internal_v1(x.name) order by x.n)
     from (values (1, 'Cadena KMC 1/2" x 1/8'), (2, 'Cadena 1/2 X 11/128 12v'), (3, 'Cadena single speed')) x(n, name)),
  array['1/8', '11/128', null]::text[],
  'a chain says its width after «1/2 x»'
);
select is(
  (select array_agg(public.catalog_related_is_kids_internal_v1(x.name_n) order by x.n)
     from (values (1, 'casco nino kali'), (2, 'casco youth fox'), (3, 'kidney belt'), (4, null)) x(n, name_n)),
  array[true, true, false, false],
  'a whole word says it is for a child; null is not'
);
select ok(
  (select count(*) = 3
      and bool_and(p.provolatile = 'i')
      and bool_and(p.proconfig is null)
      and bool_and(not p.proisstrict)
      and bool_and(not p.prosecdef)
      and count(*) filter (where l.lanname = 'sql') = 2
     from pg_proc p
     join pg_language l on l.oid = p.prolang
    where p.oid in (
      'public.catalog_related_size_label_internal_v1(text)'::regprocedure,
      'public.catalog_related_chain_width_internal_v1(text)'::regprocedure,
      'public.catalog_related_is_kids_internal_v1(text)'::regprocedure)),
  'none of the three carries a SET, a STRICT or a definer: that is what made each call cost a query'
);
select ok(
  plan.text !~ 'catalog_related_(chain_width|is_kids)'
  and plan.text ~ 'regexp_match',
  'and the planner merges the two that are one expression into the query that calls them'
)
  from (select pg_temp.plan_of(
    'select public.catalog_related_chain_width_internal_v1(p.name), public.catalog_related_is_kids_internal_v1(lower(p.name)) from public.products p'
  ) as text) plan;
select ok(
  position('products as not materialized' in pg_get_functiondef('public.get_public_related_v2(uuid,uuid,integer)'::regprocedure)) > 0,
  'the ranking does not keep every offered product in memory before knowing the candidates'
);
select ok(
  not has_function_privilege('anon', 'public.catalog_related_size_label_internal_v1(text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.catalog_related_chain_width_internal_v1(text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.catalog_related_is_kids_internal_v1(text)', 'EXECUTE'),
  'they are still nobody''s to call from outside'
);

-- «Va con» --------------------------------------------------------------------------

select is(
  (select count(*)
     from bases b cross join fit_limits l
    where (select coalesce(jsonb_agg(to_jsonb(o) order by o.fit_position), '[]'::jsonb)
             from pg_temp.old_fits('f17a0000-0000-4000-8000-000000000001', b.id, l.n) o)
          is distinct from
          (select coalesce(jsonb_agg(to_jsonb(f) order by f.fit_position), '[]'::jsonb)
             from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', b.id, l.n) f)),
  0::bigint,
  'every product, with every limit, gets the fit it got'
);
select ok(
  (select count(*) filter (where exists (select 1 from pg_temp.old_fits('f17a0000-0000-4000-8000-000000000001', b.id, 6))) >= 7
      and count(*) filter (where not exists (select 1 from pg_temp.old_fits('f17a0000-0000-4000-8000-000000000001', b.id, 6))) >= 15
     from bases b),
  'the fixture has products with a fit and many without'
);
select is(
  (select array_agg(p.sku || ':' || f.kind order by f.fit_position)
     from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 6) f
     join public.products p on p.id = f.product_id),
  array['F17-617:tubes', 'F17-611:tubes', 'F17-615:tubes'],
  'a 700x25 tyre: the tubes whose rows hold it, cheapest first; not the wide one, nor the unpublished'
);
select is(
  (select array_agg(p.sku || ':' || f.kind order by f.fit_position)
     from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000612', 6) f
     join public.products p on p.id = f.product_id),
  array['F17-602:tyres', 'F17-603:tyres'],
  'a tube of two sizes: the tyres of both; a tube with a tyre''s measures is no tyre'
);
select is(
  (select array_agg(p.sku order by f.fit_position)
     from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000611', 6) f
     join public.products p on p.id = f.product_id),
  array['F17-601'],
  'a narrow 700 tube: the 25, not the sold out one, the wide one or the to-order 28'
);
select is(
  (select count(*)::integer
     from (values ('f17a2000-0000-4000-8000-000000000604'::uuid), ('f17a2000-0000-4000-8000-000000000613'), ('f17a2000-0000-4000-8000-000000000614'), ('f17a2000-0000-4000-8000-000000000621'), ('f17a2000-0000-4000-8000-000000000663'), ('f17a2000-0000-4000-8000-000000000999')) x(id)
    cross join lateral public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', x.id, 6) f),
  0,
  'a tyre without its width, a tube with rows that say nothing, a chain and a product that does not exist: none'
);
select is(
  (select count(*)::integer from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000002', 'f17a2000-0000-4000-8000-000000000601', 6)),
  0,
  'asked as another shop: none'
);

-- The table gets the size of a real one: three thousand more tyres, of a size
-- no tube of the fixture holds. Production had 7,867 product facts on
-- 2026-12-08 and a real tyre read 134 of them; with three hundred, once the
-- copy brought the shared spec catalog, the planner read the whole table in
-- one pass (626 rows). R-34, 2026-12-08.
set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, price, is_active, is_published, show_on_website)
select ('f17a8000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, 'f17a0000-0000-4000-8000-000000000001', 'Relleno ' || g, 'F17-RELLENO-' || g, 1000, true, false, false
  from generate_series(1, 3000) g;
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number)
select 'f17a0000-0000-4000-8000-000000000001', 'product', ('f17a8000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, d.id, d.value
  from generate_series(1, 3000) g
 cross join (values ('f17a5000-0000-4000-8000-000000000001'::uuid, 305::numeric), ('f17a5000-0000-4000-8000-000000000002'::uuid, 40::numeric)) d(id, value);
-- And the variety of a real one: production answers some three hundred different
-- fields. With only these three, each looks like a third of the table and
-- reading it whole is the cheaper guess (2026-12-23).
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number)
select 'f17a0000-0000-4000-8000-000000000001', 'product', ('f17a8000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, d.id, 1
  from generate_series(1, 3000) g
  join (select id, row_number() over (order by key) as n from public.spec_definitions where tenant_id is null limit 300) d on d.n = 1 + g % 300;
set local session_replication_role = origin;
analyze public.spec_facts;
analyze public.spec_definitions;

select ok(
  (select after_read.n - before_read.n
     from (select pg_temp.rows_read('spec_facts') as n offset 0) before_read
    cross join lateral (
      select count(*) as n from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000621', 6)
       where before_read.n is not null offset 0) found
    -- The executor reads none; the planner peeks at the ends of an index and those few count too.
    cross join lateral (select pg_temp.rows_read('spec_facts') as n where found.n = 0) after_read) < 20,
  'a chain reads the sheet of no other product to learn that nothing goes with it'
);
select ok(
  (select after_read.n - before_read.n
     from (select pg_temp.rows_read('spec_facts') as n offset 0) before_read
    cross join lateral (
      select count(*) as n from pg_temp.old_fits('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000621', 6)
       where before_read.n is not null offset 0) found
    cross join lateral (select pg_temp.rows_read('spec_facts') as n where found.n = 0) after_read) >= 600,
  'the body it replaces read every tyre and every tube of the shop for that chain'
);
select ok(
  (select after_read.n - before_read.n
     from (select pg_temp.rows_read('spec_facts') as n offset 0) before_read
    cross join lateral (
      select count(*) as n from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 6)
       where before_read.n is not null offset 0) found
    cross join lateral (select pg_temp.rows_read('spec_facts') as n where found.n = 3) after_read) < 100,
  'a tyre reads its own sheet and the tubes'', not the other three thousand tyres'
);
select is(
  (select count(*)
     from bases b
    where (select coalesce(jsonb_agg(to_jsonb(o) order by o.fit_position), '[]'::jsonb)
             from pg_temp.old_fits('f17a0000-0000-4000-8000-000000000001', b.id, 6) o)
          is distinct from
          (select coalesce(jsonb_agg(to_jsonb(f) order by f.fit_position), '[]'::jsonb)
             from public.get_public_product_fits_v1('f17a0000-0000-4000-8000-000000000001', b.id, 6) f)),
  0::bigint,
  'and with the table that size, every product still gets the fit it got'
);

-- Relacionados ------------------------------------------------------------------------

select is(
  (select count(*)
     from bases b cross join rel_limits l
    where (select coalesce(jsonb_agg(to_jsonb(o) order by o.place), '[]'::jsonb)
             from pg_temp.old_related('f17a0000-0000-4000-8000-000000000001', b.id, l.n) o)
          is distinct from
          (select coalesce(jsonb_agg(to_jsonb(r) order by r.place), '[]'::jsonb)
             from public.get_public_related_v2('f17a0000-0000-4000-8000-000000000001', b.id, l.n) r)),
  0::bigint,
  'every product, with every limit, gets the related products it got, in the same order'
);
select ok(
  (select count(*) filter (where (select count(*) from pg_temp.old_related('f17a0000-0000-4000-8000-000000000001', b.id, 9)) >= 2) >= 15
     from bases b),
  'most products of the fixture have several related'
);
select ok(
  (select bool_or(r.kind = 'alternativa') and bool_or(r.kind = 'complemento')
     from bases b
    cross join lateral public.get_public_related_v2('f17a0000-0000-4000-8000-000000000001', b.id, 24) r),
  'the fixture reaches what replaces a product and what goes with it'
);
select is(
  (select count(*)
     from public.get_public_related_v2('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 24) r
     join public.products p on p.id = r.product_id
    where r.kind = 'alternativa'
      and public.catalog_related_size_label_internal_v1(p.name) is distinct from '700'),
  0::bigint,
  'what replaces a 700 tyre is a 700 tyre: the size a name says still decides'
);
select ok(
  exists (
    select 1
      from public.get_public_related_v2('f17a0000-0000-4000-8000-000000000001', 'f17a2000-0000-4000-8000-000000000601', 24) r
      join public.products p on p.id = r.product_id
     where r.kind = 'alternativa' and p.sku = 'F17-602'),
  'and the other 700 tyre is among them'
);

-- Their shape -----------------------------------------------------------------------

select ok(
  (select count(*) = 2
      and bool_and(l.lanname = 'plpgsql')
      and bool_and(p.prosecdef)
      and bool_and(p.provolatile = 's')
      and bool_and(p.proconfig = array['search_path=pg_catalog, public, pg_temp']::text[])
      and bool_and(owner_role.rolname = 'postgres')
     from pg_proc p
     join pg_language l on l.oid = p.prolang
     join pg_roles owner_role on owner_role.oid = p.proowner
    where p.oid in (
      'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure,
      'public.get_public_product_fits_v1(uuid,uuid,integer)'::regprocedure)),
  'both keep their plan in the connection, with the same owner, rights and search path'
);
select ok(
  position('own as materialized' in pg_get_functiondef('public.get_public_product_fits_v1(uuid,uuid,integer)'::regprocedure)) > 0
  and position('f.subject_id = p_product_id' in pg_get_functiondef('public.get_public_product_fits_v1(uuid,uuid,integer)'::regprocedure)) > 0,
  'the fit starts from the product''s own sheet'
);
select ok(
  has_function_privilege('anon', 'public.get_public_product_fits_v1(uuid,uuid,integer)', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_related_v2(uuid,uuid,integer)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_public_product_fits_v1(uuid,uuid,integer)', 'EXECUTE'),
  'and the store can still call them'
);

select * from finish();
rollback;
