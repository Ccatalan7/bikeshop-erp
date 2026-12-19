-- R-132 · El catálogo no se lee entero para mostrar lo que hay (2026-12-19).
--
-- Un listado «con stock» leía las ~1.270 fichas que la tienda puede mostrar, con su descripción y
-- sus fotos, les aplicaba la regla de venta, las ordenaba y recién entonces descartaba las que no
-- tienen unidades: quedaban 322. Los filtros de cada categoría leen el catálogo completo para
-- contar, así que lo pagaban en cada visita.
--
-- La lectura interna ya recibía «sólo con stock» y no lo miraba; los otros que la llaman le pasan
-- que no. Ahora deja de leer lo que no podría estar disponible. Quién lo está de verdad lo sigue
-- decidiendo `get_public_products`, que sabe de reservas y de conjuntos: una reserva sólo resta
-- (`quantity > 0`), así que lo que parte en cero termina en cero.
-- Pruebas: `the_listing_reads_what_can_be_in_stock.sql` y `catalog_read_without_search.sql`.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219046000_the_listing_reads_what_can_be_in_stock.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', '6609321e8f178c60b69eba11b85bacb3', '1be776c2583e5c5711a83cc71f120afb'),
      ('public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', '46d90d2b261a8063f0fbea6e02aa3d68', '947576b328634f8c36d65703ea25f3f4')
    ) expected(fn, body, left_by_this)
   where not exists (
     select 1 from pg_proc p
      where p.oid = expected.fn::regprocedure
        and md5(p.prosrc) in (expected.body, expected.left_by_this));
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Las versiones de hoy, para comparar al final con los datos reales.
do $keep$
begin
  execute replace(
    pg_get_functiondef('public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure),
    'CREATE OR REPLACE FUNCTION public.get_public_products_without_inventory_reservations(',
    'CREATE FUNCTION pg_temp.listing_rows_before(');
  execute replace(replace(
    pg_get_functiondef('public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure),
    'CREATE OR REPLACE FUNCTION public.get_public_products(',
    'CREATE FUNCTION pg_temp.listing_before('),
    'public.get_public_products_without_inventory_reservations(',
    'pg_temp.listing_rows_before(');
end;
$keep$;

-- Una sola definición de «puede haber»: la lectura interna la usa en sus cuatro formas de pedir.
-- Sin `set search_path` a propósito: así se embebe en la consulta y descarta al leer la tabla.
create or replace function public.catalog_may_be_in_stock_internal_v1(
  p_product_type text, p_track_stock boolean, p_is_set boolean,
  p_stock_quantity integer, p_inventory_qty integer
) returns boolean language sql immutable parallel safe
as $$
  select p_product_type = 'service'
      or not coalesce(p_track_stock, true)
      or coalesce(p_is_set, false)
      or coalesce(p_stock_quantity, p_inventory_qty, 0) > 0
$$;

comment on function public.catalog_may_be_in_stock_internal_v1(text,boolean,boolean,integer,integer) is
  'Si un producto podría estar disponible mirando sólo su fila: un servicio, uno que no lleva stock, un conjunto (lo deciden sus componentes) o uno con unidades. Quién lo está de verdad lo decide get_public_products con las reservas, que sólo restan.';

revoke all on function public.catalog_may_be_in_stock_internal_v1(text,boolean,boolean,integer,integer)
  from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_public_products_without_inventory_reservations(p_tenant_id uuid, p_category_ids uuid[] DEFAULT NULL::uuid[], p_product_ids uuid[] DEFAULT NULL::uuid[], p_sku text DEFAULT NULL::text, p_search_term text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_only_in_stock boolean DEFAULT true, p_sort_by text DEFAULT 'name'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric, inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text, image_urls text[], description text, website_description text, category text, category_id uuid, category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text, gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean, show_on_website boolean, created_at timestamp with time zone, updated_at timestamp with time zone, is_set boolean, is_service boolean, total_count bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
 SET plan_cache_mode TO 'auto'
AS $function$
#variable_conflict use_column
declare
  v_term text := '';
  v_policy jsonb;
  v_sort text := lower(coalesce(nullif(trim(p_sort_by), ''), 'name'));
  v_limit integer := greatest(coalesce(p_limit, 20), 0);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  -- Las palabras, como las entiende la tienda: normalizadas y corregidas
  -- contra su vocabulario. Sin palabras no se calcula nada de eso.
  if nullif(btrim(coalesce(p_search_term, '')), '') is not null then
    v_term := coalesce(public.catalog_search_correct_v1(
      p_tenant_id, public.catalog_search_query_v2(p_search_term)), '');
  end if;

  -- Los ajustes del sitio se leen una vez por llamada.
  v_policy := public.catalog_web_policy_v1(p_tenant_id);

  if v_term = '' then
    -- Sin búsqueda: lo que se puede mostrar, en el orden pedido. No toca
    -- nada del buscador. El stock lo decide get_public_products, que es
    -- quien sabe de reservas; con p_only_in_stock aquí sólo se deja de leer
    -- lo que no podría estar disponible (20261219046000).
    --
    -- Tres ramas con la misma dueña de la regla (R-132, 20261219040000). Lo
    -- que se pide por id o por código repite su condición aquí afuera para
    -- que el índice sirva también con un plan guardado: dentro de la regla va
    -- con «o no se pidió», y un plan guardado leía todo el catálogo.
    if coalesce(cardinality(p_product_ids), 0) > 0 then
      return query
      select r.*, count(*) over() as total_count
        from public.catalog_public_product_rows_internal_v1(
               p_tenant_id, v_policy, p_category_ids, p_product_ids, p_sku,
               p_product_type) r
       where r.id = any (p_product_ids)
         and (not coalesce(p_only_in_stock, false)
             or public.catalog_may_be_in_stock_internal_v1(
                  r.product_type, r.track_stock, r.is_set, r.stock_quantity, r.inventory_qty))
       order by
         case when v_sort = 'price_asc' then r.price end asc nulls last,
         case when v_sort = 'price_desc' then r.price end desc nulls last,
         case when v_sort = 'newest' then r.created_at end desc nulls last,
         r.name asc,
         r.id asc
       limit v_limit
      offset v_offset;
    elsif nullif(btrim(coalesce(p_sku, '')), '') is not null then
      return query
      select r.*, count(*) over() as total_count
        from public.catalog_public_product_rows_internal_v1(
               p_tenant_id, v_policy, p_category_ids, p_product_ids, p_sku,
               p_product_type) r
       where lower(r.sku) = lower(btrim(p_sku))
         and (not coalesce(p_only_in_stock, false)
             or public.catalog_may_be_in_stock_internal_v1(
                  r.product_type, r.track_stock, r.is_set, r.stock_quantity, r.inventory_qty))
       order by
         case when v_sort = 'price_asc' then r.price end asc nulls last,
         case when v_sort = 'price_desc' then r.price end desc nulls last,
         case when v_sort = 'newest' then r.created_at end desc nulls last,
         r.name asc,
         r.id asc
       limit v_limit
      offset v_offset;
    else
      return query
      select r.*, count(*) over() as total_count
        from public.catalog_public_product_rows_internal_v1(
               p_tenant_id, v_policy, p_category_ids, p_product_ids, p_sku,
               p_product_type) r
       where (not coalesce(p_only_in_stock, false)
             or public.catalog_may_be_in_stock_internal_v1(
                  r.product_type, r.track_stock, r.is_set, r.stock_quantity, r.inventory_qty))
       order by
         case when v_sort = 'price_asc' then r.price end asc nulls last,
         case when v_sort = 'price_desc' then r.price end desc nulls last,
         case when v_sort = 'newest' then r.created_at end desc nulls last,
         r.name asc,
         r.id asc
       limit v_limit
      offset v_offset;
    end if;
  else
    -- Con búsqueda: el buscador dice cuáles y con qué puntaje; la fila de
    -- cada uno sale de la misma dueña que sin búsqueda.
    return query
    select r.*, count(*) over() as total_count
      from public.catalog_public_search_hits_internal_v1(
             p_tenant_id, v_term, v_policy, p_category_ids, p_product_ids,
             p_sku, p_product_type) hit
      join public.catalog_public_product_rows_internal_v1(
             p_tenant_id, v_policy, null, null, null, null) r
        on r.id = hit.id
     where (not coalesce(p_only_in_stock, false)
           or public.catalog_may_be_in_stock_internal_v1(
                r.product_type, r.track_stock, r.is_set, r.stock_quantity, r.inventory_qty))
     order by
       hit.search_score desc nulls last,
       r.name asc,
       r.id asc
     limit v_limit
    offset v_offset;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_products(p_tenant_id uuid, p_category_ids uuid[] DEFAULT NULL::uuid[], p_product_ids uuid[] DEFAULT NULL::uuid[], p_sku text DEFAULT NULL::text, p_search_term text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_only_in_stock boolean DEFAULT true, p_sort_by text DEFAULT 'name'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric, inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text, image_urls text[], description text, website_description text, category text, category_id uuid, category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text, gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean, show_on_website boolean, created_at timestamp with time zone, updated_at timestamp with time zone, total_count bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
 SET plan_cache_mode TO 'force_generic_plan'
AS $function$
#variable_conflict use_column
begin
  return query
    with policy as (
      select case
        -- Una ficha pide productos puntuales sin filtrar por stock: un agotado
        -- conserva su ficha (con «Agotado» y sin compra) aunque el sitio oculte
        -- los agotados de los listados. Destacados, carrito y listados piden
        -- con p_only_in_stock y siguen el ajuste del sitio.
        when not coalesce(p_only_in_stock, true)
          and (
            coalesce(cardinality(p_product_ids), 0) > 0
            or nullif(btrim(coalesce(p_sku, '')), '') is not null
          )
          then 'all'
        -- Una búsqueda que el visitante amplía a los agotados («Incluir
        -- agotados»), si la tienda lo ofrece (Reglas de la tienda:
        -- product_visibility_search_out_of_stock, 'offer' sin ajuste): quien
        -- busca encuentra lo que existe aunque hoy no haya stock, con su
        -- «Agotado» (2026-10-24).
        when not coalesce(p_only_in_stock, true)
          and nullif(btrim(coalesce(p_search_term, '')), '') is not null
          and lower(coalesce(nullif(btrim(coalesce((
            select setting.value
              from public.website_settings setting
             where setting.tenant_id = p_tenant_id
               and setting.key = 'product_visibility_search_out_of_stock'
             limit 1
          ), '')), ''), 'offer')) = 'offer'
          then 'all'
        else case lower(coalesce(
          nullif(btrim(coalesce((
            select setting.value
              from public.website_settings setting
             where setting.tenant_id = p_tenant_id
               and setting.key = 'product_visibility_stock_policy'
             limit 1
          ), '')), ''),
          case when p_only_in_stock then 'available_only' else 'all' end
        ))
          when 'all' then 'all'
          when 'both' then 'all'
          when 'out_of_stock_only' then 'out_of_stock_only'
          when 'out_of_stock' then 'out_of_stock_only'
          when 'sin_stock' then 'out_of_stock_only'
          else 'available_only'
        end
      end as stock_policy
    ), raw_rows as (
      select raw.*
        from public.get_public_products_without_inventory_reservations(
          p_tenant_id,
          p_category_ids,
          p_product_ids,
          p_sku,
          p_search_term,
          p_product_type,
          -- When only what is available is asked for, what cannot be is not
          -- read (R-132, 20261219046000): the store read 1,270 products to
          -- keep the 322 in stock.
          (select policy.stock_policy = 'available_only' from policy),
          p_sort_by,
          2147483647,
          0
        ) with ordinality as raw
    ), candidate as (
      -- `is_set` and `is_service` come with each row of the listing
      -- (20261204060000). Reading them here again was a pass over every
      -- product of the store on each call, even to list one.
      select r.id,
             r.tenant_id,
             r.stock_quantity,
             r.inventory_qty,
             r.is_set,
             r.is_service
        from raw_rows r
       where r.product_type is distinct from 'service'
         and coalesce(r.track_stock, true)
    ), reserved as (
      -- Aggregated once for the whole tenant, then joined. Covers both the
      -- products themselves and the components of any set among them.
      select reservation.product_id,
             sum(reservation.quantity)::integer as quantity
        from public.online_order_inventory_reservations reservation
       where reservation.tenant_id = p_tenant_id
         and reservation.state = 'active'
         and reservation.expires_at > clock_timestamp()
       group by reservation.product_id
    ), simple_availability as (
      select candidate.id,
             greatest(
               coalesce(candidate.stock_quantity, candidate.inventory_qty, 0)
                 - coalesce(reserved.quantity, 0),
               0
             ) as available_quantity
        from candidate
        left join reserved on reserved.product_id = candidate.id
       where not candidate.is_set
         and not candidate.is_service
    ), set_availability as (
      -- A set is limited by its scarcest component. An inner join means a set
      -- with no components produces no row here and resolves to zero below,
      -- which is what the per-row function returned for that case.
      select candidate.id,
             min(greatest(floor(
               (
                 coalesce(component.stock_quantity, component.inventory_qty, 0)
                 - coalesce(component_reserved.quantity, 0)
               )::numeric / set_component.quantity_in_set
             ), 0))::integer as available_quantity
        from candidate
        join public.product_set_components set_component
          on set_component.tenant_id = candidate.tenant_id
         and set_component.set_product_id = candidate.id
        join public.products component
          on component.id = set_component.component_product_id
         and component.tenant_id = set_component.tenant_id
        left join reserved component_reserved
          on component_reserved.product_id = component.id
       where candidate.is_set
         and not candidate.is_service
       group by candidate.id
    ), availability as (
      select id, available_quantity from simple_availability
      union all
      select id, available_quantity from set_availability
    ), base_rows as (
      select r.*,
             case
               when r.product_type = 'service'
                 or not coalesce(r.track_stock, true)
                 or coalesce(service_like.is_service, false)
                 then greatest(coalesce(r.stock_quantity, r.inventory_qty, 0), 0)
               else coalesce(availability.available_quantity, 0)
             end as available_quantity
        from raw_rows r
        left join availability on availability.id = r.id
        left join candidate service_like on service_like.id = r.id
    ), filtered as (
      select base.*
        from base_rows base
        cross join policy
       where policy.stock_policy = 'all'
          or base.product_type = 'service'
          -- Un producto de venta que no controla stock pasa como antes; un
          -- consumible del taller (que tampoco lleva) ya no llega hasta aquí:
          -- lo saca la regla única en la lectura interna.
          or not coalesce(base.track_stock, true)
          or (
            policy.stock_policy = 'available_only'
            and base.available_quantity > 0
          )
          or (
            policy.stock_policy = 'out_of_stock_only'
            and base.available_quantity <= 0
          )
    ), paged as (
      select filtered.*,
             count(*) over() as filtered_total
        from filtered
       order by filtered.ordinality
       limit greatest(coalesce(p_limit, 20), 0)
       offset greatest(coalesce(p_offset, 0), 0)
    )
    select
      paged.id,
      paged.tenant_id,
      paged.name,
      paged.sku,
      paged.barcode,
      paged.price,
      paged.cost,
      case
        when paged.product_type = 'service'
          or not coalesce(paged.track_stock, true)
          then paged.inventory_qty
        else paged.available_quantity
      end as inventory_qty,
      case
        when paged.product_type = 'service'
          or not coalesce(paged.track_stock, true)
          then paged.stock_quantity
        else paged.available_quantity
      end as stock_quantity,
      paged.image_url,
      paged.image_url_optimized,
      paged.image_urls,
      paged.description,
      paged.website_description,
      paged.category,
      paged.category_id,
      paged.category_name,
      paged.brand_id,
      paged.brand,
      paged.model,
      paged.manufacturer,
      paged.manufacturer_sku,
      paged.gtin,
      paged.product_type,
      paged.track_stock,
      paged.is_active,
      paged.is_published,
      paged.show_on_website,
      paged.created_at,
      paged.updated_at,
      paged.filtered_total as total_count
    from paged
    order by paged.ordinality;
end;
$function$;

-- Cada taller se lee igual por id, por código, de a varios, por categoría, entero y buscando.
do $check$
declare
  v_different integer;
begin
  with sample as (
    select p.tenant_id, p.id, p.sku, p.category_id, split_part(btrim(p.name), ' ', 1) as word
      from public.products p
     where p.is_active and p.is_published and p.show_on_website
       and not coalesce(p.is_service, false)
     order by p.id
     limit 30
  ), words as (
    select distinct tenant_id, word from sample where length(word) > 2 order by word limit 6
  ), asked as (
    select s.tenant_id, null::uuid[] as categories, array[s.id] as ids, null::text as sku,
           null::text as words, true as in_stock, 1 as many
      from sample s
    union all select s.tenant_id, null, null, ' ' || upper(s.sku) || ' ', null, true, 1
      from sample s where nullif(btrim(s.sku), '') is not null
    union all select s.tenant_id, null, array_agg(s.id), null, null, true, 10 from sample s group by s.tenant_id
    union all select distinct s.tenant_id, array[s.category_id], null::uuid[], null, null, true, 24
      from sample s where s.category_id is not null
    union all select w.tenant_id, null, null, null, w.word, stock.wanted, 50
      from words w cross join (values (true), (false)) stock(wanted)
    union all select t.id, null, null, null, null, stock.wanted, 5000
      from public.tenants t cross join (values (true), (false)) stock(wanted)
  )
  select count(*) into v_different
    from asked
   where (select string_agg(r::text, '|' order by r.ordinality)
            from pg_temp.listing_before(asked.tenant_id, asked.categories, asked.ids, asked.sku,
                   asked.words, null, asked.in_stock, 'name', asked.many, 0) with ordinality r)
         is distinct from
         (select string_agg(r::text, '|' order by r.ordinality)
            from public.get_public_products(asked.tenant_id, asked.categories, asked.ids, asked.sku,
                   asked.words, null, asked.in_stock, 'name', asked.many, 0) with ordinality r);
  if v_different > 0 then
    raise exception 'R-132: % listings changed', v_different;
  end if;
end;
$check$;

commit;
