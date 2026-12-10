-- «Catálogo de la tienda» calcula el estado web de cada producto una vez
-- (R-39, 2026-12-09).
--
-- Medido en producción el 2026-12-09 (pg_stat_statements desde el
-- 2026-12-04): catalog_web_items_v1 y catalog_category_counts_v1 tardaban
-- 2,16 s cada una (87 llamadas cada una, hasta 3,9 s), el 3,6 % del tiempo
-- de la base entre las dos. La pantalla pide las dos al abrir, y el conteo
-- por categoría volvía a calcular la lista entera para quedarse con la
-- categoría y el estado de cada producto. El 2026-10-25 el conteo solo tardó
-- 8,1 s, sobre el límite de 8 s de una sesión, y la pantalla decía «No se
-- pudo leer el catálogo».
--
-- Con explain (analyze, buffers) y track_functions, la lista (1.863
-- productos, ~8.200 bloques, casi todo en memoria) costaba 1,80 s:
-- - 1,59 s la marca sugerida desde el nombre (catalog_brand_from_words_v1):
--   754 llamadas de 2,1 ms para 205 productos que la necesitan. Postgres
--   copiaba la expresión en cada lugar que lee la sugerencia y la corría
--   hasta cuatro veces por producto; y dentro de la regla desplegaba
--   text_words en la búsqueda, así que normalizaba el nombre otra vez para
--   cada una de las 178 marcas.
-- - 70 ms el estado web (catalog_product_web_block_v1): 1.863 llamadas,
--   porque la política le llegaba como subconsulta y así no se despliega.
-- - Lo demás (productos, ventas de 12 meses, kits, avisos), ~130 ms.
-- El estado web no era lo caro: guardarlo al escribir el producto no hace
-- falta. Lo caro era la regla de la marca, mal evaluada.
--
-- Ahora:
-- - La regla normaliza el nombre una vez por llamada (text_words
--   materializada), y la lista la corre una vez por producto (suggested
--   materializada).
-- - La lista lee la política una vez, como valor: el estado web se
--   despliega dentro de la consulta.
-- - catalog_web_items_with_counts_v1 devuelve la lista y las categorías de
--   la misma pasada: la app nueva la pide una vez al abrir. El conteo por
--   categoría tiene un solo dueño, catalog_category_counts_internal_v1, que
--   cuenta sobre la lista que recibe.
-- - catalog_category_counts_v1 sigue para la app publicada (pide las dos
--   por separado) y cuenta con ese mismo dueño.
-- Ensayado sobre los datos reales antes de aplicar: la lista bajó de 1,80 s
-- a ~0,14 s con la misma respuesta (md5 de las 1.863 filas).
--
-- La migración lee, como alguien de cada taller, lo que responden la lista
-- y las categorías antes del cambio, y lo compara después, junto con la
-- pasada única: si algo difiere, aborta entera.
--
-- Volver atrás: supabase/manual_checks/recovery/
-- rollback_20261209214300_catalog_items_and_counts_one_pass.sql.

-- Repeatable read: the before and after reads see the same products, so a
-- sale or an edit committed meanwhile cannot look like a difference.
begin isolation level repeatable read;

set local lock_timeout = '5s';

-- What the list and the category counts answer for a tenant, rows in order.
create function pg_temp.r39_answer(p_tenant_id uuid)
returns table (items_md5 text, item_rows bigint, counts_md5 text, category_rows bigint)
language sql
as $answer$
  select listed.answer, listed.total, counted.answer, counted.total
    from (select md5(coalesce(string_agg(item::text, chr(30) order by item.ordinality), '')) as answer,
                 count(*) as total
            from public.catalog_web_items_v1(p_tenant_id) with ordinality as item) listed,
         (select md5(coalesce(string_agg(category::text, chr(30) order by category.ordinality), '')) as answer,
                 count(*) as total
            from public.catalog_category_counts_v1(p_tenant_id) with ordinality as category) counted;
$answer$;

create temporary table r39_before (
  tenant_id uuid primary key,
  user_id uuid not null,
  items_md5 text not null,
  item_rows bigint not null,
  counts_md5 text not null,
  category_rows bigint not null
) on commit drop;

-- Before: read as someone of each tenant, the way the screen reads.
do $before$
declare
  v_tenant uuid;
  v_user uuid;
begin
  for v_tenant in
    select tenant.id
      from public.tenants tenant
     where tenant.is_active is true
     order by tenant.id
  loop
    -- The first member whose session the guard reads as this tenant.
    for v_user in
      select profile.user_id
        from public.user_profiles profile
       where profile.tenant_id = v_tenant
         and profile.is_active is true
       order by profile.user_id
    loop
      perform set_config('request.jwt.claims',
        json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_user::text, true);
      if public.user_tenant_id() = v_tenant then
        insert into r39_before
        select v_tenant, v_user, answer.items_md5, answer.item_rows,
               answer.counts_md5, answer.category_rows
          from pg_temp.r39_answer(v_tenant) answer;
        exit;
      end if;
    end loop;
  end loop;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
end
$before$;


-- La marca del nombre: el nombre se normaliza una vez por llamada.
-- Sin «materialized», Postgres despliega text_words dentro de la búsqueda
-- y normalizaba el nombre otra vez para cada marca (178 el 2026-12-09).
create or replace function public.catalog_brand_from_words_v1(
  p_text text,
  p_ids uuid[],
  p_keys text[]
)
returns uuid
language sql
immutable
as $$
  with text_words as materialized (
    select public.catalog_brand_text_v1(p_text) as padded
  ), named as (
    select distinct on (word.name_key) word.id
      from unnest(coalesce(p_ids, '{}'::uuid[]), coalesce(p_keys, '{}'::text[]))
             with ordinality as word(id, name_key, position),
           text_words
     where case
             when position(' ' || word.name_key || ' ' in text_words.padded) > 0
               then text_words.padded !~ (
                 ' (para|compatible con|p|tipo|estilo|replica|igual a) ([[:alnum:]]+ ){0,2}'
                 || word.name_key || ' ')
             else false
           end
     order by word.name_key, word.position
  )
  select case when count(*) = 1 then (array_agg(named.id))[1] end
    from named;
$$;

revoke all on function public.catalog_brand_from_words_v1(text, uuid[], text[]) from public, anon;
grant execute on function public.catalog_brand_from_words_v1(text, uuid[], text[]) to authenticated;


-- La lista del catálogo: la política se lee una vez y la marca del nombre se
-- sugiere una vez por producto. Misma firma, mismas filas, mismo orden.
create or replace function public.catalog_web_items_v1(p_tenant_id uuid)
returns table (
  id uuid,
  name text,
  website_name text,
  sku text,
  gtin text,
  product_type text,
  kind text,
  category_id uuid,
  category_name text,
  brand_id uuid,
  brand text,
  price numeric,
  web_price numeric,
  cost numeric,
  tax_rate numeric,
  min_web_price numeric,
  image_url text,
  has_description boolean,
  web_on boolean,
  is_active boolean,
  clearance_until date,
  price_mode text,
  stock integer,
  available integer,
  block text,
  state text,
  sold_counter_12m integer,
  used_jobs_12m integer,
  sold_total_12m integer,
  issues text[],
  suggested_brand_id uuid,
  suggested_brand text,
  updated_at timestamptz
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
#variable_conflict use_column
declare
  -- La política se lee una vez y entra como un valor: así la regla del
  -- estado web (catalog_product_web_block_v1) se despliega dentro de la
  -- consulta en vez de llamarse una vez por producto (R-39).
  v_policy jsonb;
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);
  v_policy := public.catalog_web_policy_v1(p_tenant_id);

  return query
  with brand_words as materialized (
    -- Las marcas se normalizan una vez por lista, no una vez por producto
    -- (20261011020000).
    select array_agg(word.id order by word.position) as ids,
           array_agg(word.name_key order by word.position) as keys
      from public.catalog_brand_words_v1(p_tenant_id) with ordinality as word(id, name_key, position)
  ), reserved as (
    select reservation.product_id,
           sum(reservation.quantity)::integer as quantity
      from public.online_order_inventory_reservations reservation
     where reservation.tenant_id = p_tenant_id
       and reservation.state = 'active'
       and reservation.expires_at > clock_timestamp()
     group by reservation.product_id
  ), base as (
    select p.*,
           public.catalog_product_web_block_v1(p, v_policy) as blk,
           linked_brand.name as linked_brand_name
      from public.products p
      left join public.product_brands linked_brand
        on linked_brand.id = p.brand_id
       and linked_brand.is_active
       and (linked_brand.tenant_id is null or linked_brand.tenant_id = p.tenant_id)
     where p.tenant_id = p_tenant_id
  ), set_avail as (
    select b.id,
           min(greatest(floor(
             (coalesce(component.stock_quantity, component.inventory_qty, 0)
               - coalesce(component_reserved.quantity, 0))::numeric
             / nullif(set_component.quantity_in_set, 0)
           ), 0))::integer as available_quantity
      from base b
      join public.product_set_components set_component
        on set_component.tenant_id = b.tenant_id
       and set_component.set_product_id = b.id
      join public.products component
        on component.id = set_component.component_product_id
       and component.tenant_id = set_component.tenant_id
      left join reserved component_reserved
        on component_reserved.product_id = component.id
     where coalesce(b.is_set, false)
     group by b.id
  ), lines as (
    select (line ->> 'product_id')::uuid as product_id,
           coalesce((line ->> 'quantity')::numeric, 0) as quantity,
           (line ? 'job_bike_id' and line ->> 'job_bike_id' is not null) as in_job,
           invoice.created_at > now() - interval '12 months' as recent
      from public.sales_invoices invoice
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(invoice.items) = 'array' then invoice.items else '[]'::jsonb end
      ) line
     where invoice.tenant_id = p_tenant_id
       and coalesce(invoice.status, '') not in ('cancelled', 'void', 'anulada', 'draft')
       and (line ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  ), sales as (
    select lines.product_id,
           coalesce(sum(lines.quantity) filter (where lines.recent and not lines.in_job), 0)::integer as counter_12m,
           coalesce(sum(lines.quantity) filter (where lines.recent and lines.in_job), 0)::integer as jobs_12m,
           coalesce(sum(lines.quantity) filter (where lines.recent), 0)::integer as total_12m,
           count(*) as ever
      from lines
     group by lines.product_id
  ), bought as (
    select distinct purchase_line.product_id
      from public.purchase_invoice_lines purchase_line
     where purchase_line.tenant_id = p_tenant_id
       and purchase_line.product_id is not null
  ), ordered as (
    select distinct order_item.product_id
      from public.online_order_items order_item
      join public.online_orders online_order
        on online_order.id = order_item.order_id
     where online_order.tenant_id = p_tenant_id
  ), shaped as (
    select b.*,
           case
             when coalesce(b.product_type, 'product') = 'service' then 'service'
             when coalesce(b.purchase_treatment, 'inventory') = 'workshop_consumable' then 'consumable'
             when coalesce(b.is_set, false) then 'kit'
             else 'product'
           end as item_kind,
           greatest(coalesce(b.stock_quantity, 0), coalesce(b.inventory_qty, 0)) as raw_stock,
           case
             when coalesce(b.product_type, 'product') = 'service' then null::integer
             when coalesce(b.purchase_treatment, 'inventory') = 'workshop_consumable' then null::integer
             when not coalesce(b.track_stock, true) then null::integer
             when coalesce(b.is_set, false) then coalesce(sa.available_quantity, 0)
             else greatest(coalesce(b.stock_quantity, b.inventory_qty, 0) - coalesce(r.quantity, 0), 0)
           end as available_quantity,
           coalesce(s.counter_12m, 0) as counter_12m,
           coalesce(s.jobs_12m, 0) as jobs_12m,
           coalesce(s.total_12m, 0) as total_12m,
           (s.product_id is null and bo.product_id is null and o.product_id is null) as never_used,
           coalesce(
             nullif(btrim(b.website_image_url_optimized), ''),
             nullif(btrim(b.website_image_url), ''),
             (b.website_image_urls)[1],
             nullif(btrim(b.image_url_optimized), ''),
             nullif(btrim(b.image_url), ''),
             (b.image_urls)[1]
           ) as thumb
      from base b
      left join set_avail sa on sa.id = b.id
      left join reserved r on r.product_id = b.id
      left join sales s on s.product_id = b.id
      left join bought bo on bo.product_id = b.id
      left join ordered o on o.product_id = b.id
  ), stated as (
    select sh.*,
           case
             when sh.blk = 'workshop_consumable' then 'taller'
             when sh.blk in ('inactive', 'web_off') then 'oculto'
             when sh.blk is not null then 'falta'
             when sh.item_kind = 'service' then 'venta'
             when not coalesce(sh.track_stock, true) then 'venta'
             when coalesce(sh.available_quantity, 0) <= 0 then 'agotado'
             else 'venta'
           end as item_state
      from shaped sh
  ), suggested as materialized (
    -- A la venta sin una marca real enlazada, y el nombre que se ve dice cuál
    -- es (20261011010000, 20261011030000). Materializada, la regla corre una
    -- vez por producto: sin eso, Postgres copiaba la expresión en cada lugar
    -- que lee la sugerencia y la corría hasta cuatro veces (R-39).
    select st.*,
           case
             when st.item_state in ('venta', 'agotado')
                  and st.item_kind in ('product', 'kit')
                  and not public.catalog_is_public_brand_v1(st.linked_brand_name)
               then public.catalog_brand_from_words_v1(
                 coalesce(nullif(btrim(st.website_name), ''), st.name),
                 (select brand_words.ids from brand_words),
                 (select brand_words.keys from brand_words))
           end as named_brand
      from stated st
  ), branded as (
    -- Una marca escrita a mano que dice otra cosa no se pisa.
    select sg.*,
           case
             when sg.named_brand is not null
                  and public.catalog_brand_agrees_v1(sg.brand, sg.named_brand)
                  and public.catalog_brand_agrees_v1(sg.website_merchant_brand, sg.named_brand)
               then sg.named_brand
           end as brand_suggestion
      from suggested sg
  ), flagged as (
    select st.*,
           array_remove(array[
             case when st.item_state = 'falta' then st.blk end,
             case
               when st.item_kind in ('product', 'kit')
                    and nullif(btrim(coalesce(st.gtin, '')), '') is null
                    and nullif(btrim(coalesce(st.barcode, '')), '') is null
                    and public.catalog_gtin_is_valid_v1(btrim(st.sku))
                 then 'gtin_in_sku'
             end,
             case
               when st.item_state in ('venta', 'agotado')
                    and st.item_kind <> 'service'
                    and nullif(btrim(coalesce(st.website_name, '')), '') is null
                 then 'no_web_name'
             end,
             case
               when st.item_state in ('venta', 'agotado')
                    and st.item_kind in ('product', 'kit')
                    and st.brand_id is null
                    and st.brand_suggestion is null
                 then 'no_brand'
             end,
             case
               when st.brand_suggestion is not null
                 then 'brand_in_name'
             end,
             case
               when st.item_kind = 'consumable' and st.counter_12m > 0
                 then 'counter_consumable'
             end,
             case
               when st.item_kind in ('product', 'kit')
                    and st.item_state in ('venta', 'agotado')
                    and coalesce(nullif(btrim(st.website_name), ''), st.name)
                        ~* '(rollo\s+(de\s+)?[0-9]|gruesa|caja de [0-9]|pack de [0-9]|\([0-9]+ ?(un|pcs|unid|u)\.?\))'
                 then 'bulk_pack'
             end,
             case
               when st.item_kind = 'product'
                    and st.is_active
                    and coalesce(st.price, 0) <= 0
                    and coalesce(st.cost, 0) <= 0
                    and st.raw_stock <= 0
                    and st.never_used
                 then 'empty_record'
             end
           ], null) as raw_issues
      from branded st
  )
  select f.id,
         f.name,
         f.website_name,
         f.sku,
         f.gtin,
         f.product_type,
         f.item_kind,
         f.category_id,
         f.category_name,
         f.brand_id,
         f.brand,
         f.price,
         coalesce(f.website_price, f.price),
         f.cost,
         f.tax_rate,
         case
           when f.item_kind in ('product', 'kit') and coalesce(f.cost, 0) > 0
             then ceil(f.cost * public.catalog_tax_factor_v1(f.tax_rate))
         end,
         f.thumb,
         nullif(btrim(coalesce(f.website_description, '')), '') is not null,
         coalesce(f.is_published, false) and coalesce(f.show_on_website, false),
         coalesce(f.is_active, false),
         f.web_clearance_until,
         f.website_price_mode,
         f.raw_stock,
         f.available_quantity,
         f.blk,
         f.item_state,
         f.counter_12m,
         f.jobs_12m,
         f.total_12m,
         array(
           select candidate.issue_code
             from unnest(f.raw_issues) as candidate(issue_code)
            where not exists (
              select 1
                from public.catalog_issue_dismissals dismissal
               where dismissal.tenant_id = p_tenant_id
                 and dismissal.product_id = f.id
                 and dismissal.issue = candidate.issue_code
            )
         ),
         f.brand_suggestion,
         (select suggested.name from public.product_brands suggested where suggested.id = f.brand_suggestion),
         f.updated_at
    from flagged f
   order by coalesce(nullif(btrim(f.website_name), ''), f.name), f.id;
end;
$$;

revoke all on function public.catalog_web_items_v1(uuid) from public, anon;
grant execute on function public.catalog_web_items_v1(uuid) to authenticated;


-- «Categorías»: cuánto vende, cuánto está agotado y cuánto falta en cada
-- categoría con sus subcategorías, sobre la lista que recibe (la categoría
-- y el estado de cada producto y kit, en el mismo orden). Un solo dueño
-- para la pasada única y para catalog_category_counts_v1 (20261025030000).
create or replace function public.catalog_category_counts_internal_v1(
  p_tenant_id uuid,
  p_category_ids uuid[],
  p_states text[]
)
returns table (
  category_id uuid,
  name text,
  parent_id uuid,
  full_path text,
  level integer,
  sort_order integer,
  show_on_website boolean,
  subcategories integer,
  selling integer,
  out_of_stock integer,
  needs_attention integer,
  selling_direct integer
)
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  with recursive cat as (
    select c.id, c.name, c.parent_id, c.full_path, c.level, c.sort_order,
           c.show_on_website
      from public.product_categories c
     where c.tenant_id = p_tenant_id
       and c.is_active = true
  ), tree(root, id, depth) as (
    select cat.id, cat.id, 0 from cat
    union all
    select tree.root, child.id, tree.depth + 1
      from tree
      join cat child on child.parent_id = tree.id
     where tree.depth < 12
  ), per_category as (
    select item.category_id,
           count(*) filter (where item.state = 'venta')   as selling,
           count(*) filter (where item.state = 'agotado') as out_of_stock,
           count(*) filter (where item.state = 'falta')   as needs_attention
      from unnest(p_category_ids, p_states) as item(category_id, state)
     where item.category_id is not null
     group by item.category_id
  ), per_root as (
    select t.root,
           count(*) filter (where t.depth > 0)       as subcategories,
           coalesce(sum(p.selling), 0)               as selling,
           coalesce(sum(p.out_of_stock), 0)          as out_of_stock,
           coalesce(sum(p.needs_attention), 0)       as needs_attention
      from tree t
      left join per_category p on p.category_id = t.id
     group by t.root
  )
  select cat.id,
         cat.name,
         cat.parent_id,
         cat.full_path,
         cat.level,
         cat.sort_order,
         coalesce(cat.show_on_website, false),
         coalesce(r.subcategories, 0)::integer,
         coalesce(r.selling, 0)::integer,
         coalesce(r.out_of_stock, 0)::integer,
         coalesce(r.needs_attention, 0)::integer,
         coalesce(d.selling, 0)::integer
    from cat
    left join per_root r on r.root = cat.id
    left join per_category d on d.category_id = cat.id
   order by cat.full_path nulls last, cat.name, cat.id;
$$;

-- Internal: only the catalog readers call it, as the owner.
revoke all on function public.catalog_category_counts_internal_v1(uuid, uuid[], text[])
  from public, anon, authenticated, service_role;


-- Las categorías por separado, para la app publicada, que pide la lista y
-- las categorías en dos llamadas. Mismas filas, mismo orden.
create or replace function public.catalog_category_counts_v1(p_tenant_id uuid)
returns table (
  category_id uuid,
  name text,
  parent_id uuid,
  full_path text,
  level integer,
  sort_order integer,
  show_on_website boolean,
  subcategories integer,
  selling integer,
  out_of_stock integer,
  needs_attention integer,
  selling_direct integer
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
#variable_conflict use_column
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);

  return query
  select category.*
    from (select array_agg(item.category_id) as category_ids,
                 array_agg(item.state) as states
            from public.catalog_web_items_v1(p_tenant_id) item
           where item.kind in ('product', 'kit')) goods
   cross join lateral public.catalog_category_counts_internal_v1(
     p_tenant_id, goods.category_ids, goods.states) as category
   order by category.full_path nulls last, category.name, category.category_id;
end;
$$;

revoke all on function public.catalog_category_counts_v1(uuid) from public, anon;
grant execute on function public.catalog_category_counts_v1(uuid) to authenticated;


-- La lista y las categorías de una sola pasada: «Catálogo de la tienda» las
-- pide juntas al abrir, y el estado web de cada producto se calcula una vez.
-- {"items": [filas de catalog_web_items_v1, en su orden],
--  "categories": [filas de catalog_category_counts_v1, en su orden]}.
create or replace function public.catalog_web_items_with_counts_v1(p_tenant_id uuid)
returns json
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.catalog_assert_reader_v1(p_tenant_id);

  return (
    with items as materialized (
      select * from public.catalog_web_items_v1(p_tenant_id)
    ), goods as (
      select array_agg(item.category_id) as category_ids,
             array_agg(item.state) as states
        from items item
       where item.kind in ('product', 'kit')
    )
    select json_build_object(
      'items', coalesce((
        select json_agg(item order by coalesce(nullif(btrim(item.website_name), ''), item.name), item.id)
          from items item), '[]'::json),
      'categories', coalesce((
        select json_agg(category order by category.full_path nulls last, category.name, category.category_id)
          from goods
         cross join lateral public.catalog_category_counts_internal_v1(
           p_tenant_id, goods.category_ids, goods.states) as category), '[]'::json)));
end;
$$;

revoke all on function public.catalog_web_items_with_counts_v1(uuid) from public, anon;
grant execute on function public.catalog_web_items_with_counts_v1(uuid) to authenticated;


-- After: the same answers as before, and the single pass answers both.
do $after$
declare
  v_before record;
  v_after record;
  v_pass json;
  v_compared integer := 0;
begin
  for v_before in select * from r39_before order by tenant_id loop
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_before.user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_before.user_id::text, true);

    select * into v_after from pg_temp.r39_answer(v_before.tenant_id);
    if (v_after.items_md5, v_after.item_rows, v_after.counts_md5, v_after.category_rows)
       is distinct from
       (v_before.items_md5, v_before.item_rows, v_before.counts_md5, v_before.category_rows) then
      raise exception 'R-39: la lista o las categorías del taller % responden distinto que antes (filas % → %, categorías % → %)',
        v_before.tenant_id, v_before.item_rows, v_after.item_rows,
        v_before.category_rows, v_after.category_rows;
    end if;

    v_pass := public.catalog_web_items_with_counts_v1(v_before.tenant_id);
    if (v_pass -> 'items')::text is distinct from (
         select coalesce(json_agg(item order by coalesce(nullif(btrim(item.website_name), ''), item.name), item.id), '[]'::json)::text
           from public.catalog_web_items_v1(v_before.tenant_id) item)
       or (v_pass -> 'categories')::text is distinct from (
         select coalesce(json_agg(category order by category.full_path nulls last, category.name, category.category_id), '[]'::json)::text
           from public.catalog_category_counts_v1(v_before.tenant_id) category) then
      raise exception 'R-39: la pasada única del taller % no responde lo mismo que la lista y las categorías',
        v_before.tenant_id;
    end if;

    v_compared := v_compared + 1;
  end loop;

  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);

  if v_compared = 0 and exists (select 1 from public.products) then
    raise exception 'R-39: ningún taller con productos se pudo leer para comparar';
  end if;
  raise notice 'R-39: % taller(es) responden lo mismo que antes', v_compared;
end
$after$;

commit;
