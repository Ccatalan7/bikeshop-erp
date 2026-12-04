-- «Relacionados» y «va con» leen lo que necesitan, no la tienda entera.
--
-- Después de 20261204060000 la ficha de un producto le costaba a la base
-- ~125 ms (antes ~310). De eso, 70 ms eran elegir los relacionados y 20 ms
-- buscar qué «va con» el producto. Las dos cosas por la misma causa de fondo:
-- preguntarle a todo el catálogo algo que sólo le incumbe a un producto.
--
-- * Relacionados. Para saber la medida, el ancho de cadena y si es de niño,
--   la lectura llamaba a tres funciones chicas por cada producto ofrecido
--   (563 productos, 2.250 llamadas por ficha: 42 de los 70 ms), antes de
--   saber cuáles podían ser candidatos. El 2026-11-21 (20261121030000) se
--   había reducido cuántos productos se miraban; la causa seguía ahí:
--     - El primer paso de la consulta (`products`) se guardaba completo en
--       memoria, con esas lecturas calculadas para todos. Ahora no se guarda
--       (`not materialized`): Postgres calcula cada lectura donde se usa, o
--       sea sólo para el producto de la ficha y para los candidatos.
--     - Las tres funciones estaban declaradas con `SET search_path`, y una
--       función SQL con SET no se integra en la consulta que la llama. Dos
--       pasan a ser expresiones que Postgres integra; la de la medida, que
--       necesita leer el resultado dos veces, pasa a plpgsql (un tercio del
--       costo por llamada, medido). Lo que responden no cambia: comparado
--       sobre los 1.864 nombres de producción y tres variantes de cada uno
--       (7.461 en total), sin diferencias.
--     - La lectura misma pasa a plpgsql, que guarda su plan en la conexión
--       (9 ms de planificar en cada ficha).
--   Medido en producción con el texto nuevo: un neumático 99 → 46 ms, una
--   cadena 91 → 58 ms, con los mismos relacionados.
--
-- * «Va con» (las cámaras de un neumático, los neumáticos de una cámara).
--   Armaba la lista de todos los neumáticos y todas las cámaras de la tienda,
--   cruzándolas entre sí, antes de mirar qué producto era: 18 ms en cada
--   ficha aunque fuera una cadena o un casco, que son la mayoría. Ahora parte
--   del producto: lee sus propios datos por su llave, y sólo si es neumático o
--   cámara va a buscar a los otros (y de los neumáticos, sólo los del aro que
--   la cámara nombra). Una cadena: 18 ms → menos de 1; un neumático: 20 → 9.
--
-- Lo que responden las dos lecturas no cambia.

begin;

set local lock_timeout = '5s';

-- Tres lecturas del nombre ---------------------------------------------------
--
-- Sin SET, sin STRICT y sin SECURITY DEFINER. Las funciones que usan llevan su
-- esquema escrito, que es lo que el SET protegía.

create or replace function public.catalog_related_chain_width_internal_v1(p_name text)
returns text
language sql
immutable
as $width$
  select (pg_catalog.regexp_match(
            pg_catalog.lower(coalesce(p_name, '')),
            '1/2\s*"?\s*x\s*(1/8|3/32|11/128|5/64)'))[1]
$width$;

create or replace function public.catalog_related_is_kids_internal_v1(p_name_n text)
returns boolean
language sql
immutable
as $kids$
  select (' ' || coalesce(p_name_n, '') || ' ')
         ~ ' (nino|nina|ninos|ninas|infantil|infantiles|youth|junior|kids|kid|juvenil) '
$kids$;

-- La medida sale del primer grupo que calza: antes del «x», las comillas o la
-- «c», o después de «aro». 28 es 700; 650b y «27,5» son 27.5. Una función SQL
-- sólo se integra si es una expresión sin FROM, y ésta necesita el resultado
-- de la expresión regular dos veces: en plpgsql se lee una vez y la llamada
-- cuesta un tercio de lo que costaba (17,6 → 6,4 µs en la misma máquina).
create or replace function public.catalog_related_size_label_internal_v1(p_name text)
returns text
language plpgsql
immutable
as $size$
declare
  v_size text[] := pg_catalog.regexp_match(
    pg_catalog.lower(coalesce(p_name, '')),
    '(?:^|[^0-9.,/])(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\s*(?:x|"|”|''''|c\y)'
    || '|(?:aro|rin|rodado)\s*(700|650b|29|28|27[.,]5|26|24|20|16|14|12)\y');
begin
  return case coalesce(v_size[1], v_size[2])
           when '28' then '700'
           when '650b' then '27.5'
           when '27,5' then '27.5'
           else coalesce(v_size[1], v_size[2])
         end;
end;
$size$;

-- Relacionados: el mismo texto, sin guardar su primer paso -------------------

create or replace function public.get_public_related_v2(
  p_tenant_id uuid,
  p_product_id uuid,
  p_limit integer default 9
)
returns table(product_id uuid, place integer, kind text)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $related$
#variable_conflict use_column
begin
  return query
  with products as not materialized (
      -- Each product of the store as the ranking reads it. Not kept in memory
      -- (20261204070000): what is read of a name is worked out where it is
      -- used, for the page's product and the candidates, not for every
      -- product offered.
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
                    when public.catalog_related_chain_width_internal_v1(p.name) = '1/8'
                     and not exists (
                           select 1
                             from unnest(coalesce(document.measures, '{}'::text[])) measure
                            where measure like 'speeds:%')
                      then array['speeds:1']
                    else '{}'::text[]
                  end as measures,
             public.catalog_related_size_label_internal_v1(p.name) as size_label,
             public.catalog_related_chain_width_internal_v1(p.name) as chain_width,
             public.catalog_related_is_kids_internal_v1(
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
     order by ordered.place;
end;
$related$;

-- «Va con»: parte del producto ---------------------------------------------

create or replace function public.get_public_product_fits_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_limit integer default 6
)
returns table(kind text, product_id uuid, fit_position integer)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $fits$
#variable_conflict use_column
begin
  return query
    with own as materialized (
      -- What the product itself says of the three facts the fit reads, by its
      -- key. Most products say none: nothing else is read for them.
      select d.key, f.value_number, f.value_json
        from public.spec_facts f
        join public.spec_definitions d on d.id = f.spec_definition_id
       where f.tenant_id = p_tenant_id
         and f.subject_type = 'product'
         and f.subject_id = p_product_id
         and f.subject_scope is null
         and d.is_customer_visible
         and d.key in ('bead_seat_diameter_mm', 'tire_width_mm', 'tube_fit_rows')
    ),
    own_rows as materialized (
      -- A tube: the tyre sizes its rows hold.
      select (row_value->'values'->>'bead_seat_diameter_mm')::numeric as bsd,
             (row_value->'values'->>'width_min_mm')::numeric as width_min,
             (row_value->'values'->>'width_max_mm')::numeric as width_max
        from own
        cross join lateral jsonb_array_elements(
               case when jsonb_typeof(own.value_json->'rows') = 'array'
                 then own.value_json->'rows' else '[]'::jsonb end) row_value
       where own.key = 'tube_fit_rows'
         and row_value->'values'->>'bead_seat_diameter_mm' ~ '^[0-9]+(\.[0-9]+)?$'
         and row_value->'values'->>'width_min_mm' ~ '^[0-9]+(\.[0-9]+)?$'
         and row_value->'values'->>'width_max_mm' ~ '^[0-9]+(\.[0-9]+)?$'
    ),
    own_tyre as materialized (
      -- A tyre: its bead seat and its width. What has tube rows is a tube.
      select diameter.value_number as bsd,
             width.value_number as width
        from own diameter
        join own width
          on width.key = 'tire_width_mm'
         and width.value_number is not null
       where diameter.key = 'bead_seat_diameter_mm'
         and diameter.value_number is not null
         and not exists (select 1 from own_rows)
    ),
    tube_rows as materialized (
      -- Every tube's rows: read for a tyre (its tubes) and for a tube (a tube
      -- is never offered as a tyre), never for anything else.
      select f.subject_id,
             (row_value->'values'->>'bead_seat_diameter_mm')::numeric as bsd,
             (row_value->'values'->>'width_min_mm')::numeric as width_min,
             (row_value->'values'->>'width_max_mm')::numeric as width_max
        from public.spec_facts f
        join public.spec_definitions d on d.id = f.spec_definition_id
        cross join lateral jsonb_array_elements(
               case when jsonb_typeof(f.value_json->'rows') = 'array'
                 then f.value_json->'rows' else '[]'::jsonb end) row_value
       where f.tenant_id = p_tenant_id
         and f.subject_type = 'product'
         and f.subject_scope is null
         and d.is_customer_visible
         and d.key = 'tube_fit_rows'
         and (exists (select 1 from own_tyre) or exists (select 1 from own_rows))
         and row_value->'values'->>'bead_seat_diameter_mm' ~ '^[0-9]+(\.[0-9]+)?$'
         and row_value->'values'->>'width_min_mm' ~ '^[0-9]+(\.[0-9]+)?$'
         and row_value->'values'->>'width_max_mm' ~ '^[0-9]+(\.[0-9]+)?$'
    ),
    tyres as (
      -- The tyres of a bead seat this tube names: read only for a tube.
      select diameter.subject_id,
             diameter.value_number as bsd,
             width.value_number as width
        from public.spec_facts diameter
        join public.spec_definitions diameter_definition
          on diameter_definition.id = diameter.spec_definition_id
         and diameter_definition.is_customer_visible
         and diameter_definition.key = 'bead_seat_diameter_mm'
        join public.spec_facts width
          on width.tenant_id = diameter.tenant_id
         and width.subject_type = 'product'
         and width.subject_id = diameter.subject_id
         and width.subject_scope is null
         and width.value_number is not null
        join public.spec_definitions width_definition
          on width_definition.id = width.spec_definition_id
         and width_definition.is_customer_visible
         and width_definition.key = 'tire_width_mm'
       where diameter.tenant_id = p_tenant_id
         and diameter.subject_type = 'product'
         and diameter.subject_scope is null
         and diameter.value_number is not null
         and exists (select 1 from own_rows)
         and diameter.value_number in (select own_rows.bsd from own_rows)
         and diameter.subject_id not in (select tube_rows.subject_id from tube_rows)
    ),
    matches as (
      -- A tyre: the tubes whose rows hold it.
      select 'tubes'::text as kind, tube_rows.subject_id as id
        from own_tyre
        join tube_rows
          on tube_rows.bsd = own_tyre.bsd
         and own_tyre.width between tube_rows.width_min and tube_rows.width_max
      union
      -- A tube: the tyres its rows hold.
      select 'tyres'::text, tyres.subject_id
        from own_rows
        join tyres
          on tyres.bsd = own_rows.bsd
         and tyres.width between own_rows.width_min and own_rows.width_max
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
     limit greatest(1, least(coalesce(p_limit, 6), 24));
end;
$fits$;

commit;
