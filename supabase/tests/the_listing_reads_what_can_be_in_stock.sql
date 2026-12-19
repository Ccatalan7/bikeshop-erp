-- R-132 (20261219046000): un listado «con stock» no lee lo que no podría estar disponible.
--
-- La lectura interna deja fuera, mirando sólo la fila, lo que no tiene unidades y no es
-- servicio, ni sin control de stock, ni un conjunto. Quién está disponible lo sigue decidiendo
-- `get_public_products`, con las reservas y los componentes. Aquí va un producto de cada caso,
-- las cuatro formas de pedir y las tres políticas del sitio.
-- Datos sintéticos, con rollback.
begin;
select plan(27);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13214600-0000-4000-8000-000000000001', 'Lo que puede haber', 'r132f@example.invalid', 'America/Santiago', true);
insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order) values
  ('13214600-0000-4000-8000-000000000201', '13214600-0000-4000-8000-000000000001', 'Cadenas', 'Cadenas', null, 0, true, true, 1);
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, is_set, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, category_id
) values
  -- Con unidades.
  ('13214600-0000-4000-8000-000000000001', '13214600-0000-4000-8000-000000000001', 'Cadena con stock', 'R146-01',
   9000, 3000, 19, 'product', false, true, false, 3, 3, true, true, true, '13214600-0000-4000-8000-000000000201'),
  -- Agotada, y una que quedó en negativo.
  ('13214600-0000-4000-8000-000000000002', '13214600-0000-4000-8000-000000000001', 'Cadena agotada', 'R146-02',
   9000, 3000, 19, 'product', false, true, false, 0, 0, true, true, true, '13214600-0000-4000-8000-000000000201'),
  ('13214600-0000-4000-8000-000000000003', '13214600-0000-4000-8000-000000000001', 'Cadena en negativo', 'R146-03',
   9000, 3000, 19, 'product', false, true, false, -2, -2, true, true, true, null),
  -- Un servicio no se agota.
  ('13214600-0000-4000-8000-000000000004', '13214600-0000-4000-8000-000000000001', 'Ajuste general', 'R146-04',
   12000, 0, 19, 'service', true, true, false, 0, 0, true, true, true, null),
  -- Marcado servicio pero de tipo producto: cuenta con lo suyo.
  ('13214600-0000-4000-8000-000000000005', '13214600-0000-4000-8000-000000000001', 'Marca dispar sin unidades', 'R146-05',
   12000, 0, 19, 'product', true, true, false, 0, 0, true, true, true, null),
  ('13214600-0000-4000-8000-000000000006', '13214600-0000-4000-8000-000000000001', 'Marca dispar con unidades', 'R146-06',
   12000, 0, 19, 'product', true, true, false, 2, 2, true, true, true, null),
  -- No lleva stock.
  ('13214600-0000-4000-8000-000000000007', '13214600-0000-4000-8000-000000000001', 'Cadena sin control', 'R146-07',
   9000, 3000, 19, 'product', false, false, false, 0, 0, true, true, true, null),
  -- Conjuntos: los deciden sus componentes, no su propia cifra.
  ('13214600-0000-4000-8000-000000000008', '13214600-0000-4000-8000-000000000001', 'Pack con piezas', 'R146-08',
   20000, 6000, 19, 'product', false, true, true, 0, 0, true, true, true, null),
  ('13214600-0000-4000-8000-000000000009', '13214600-0000-4000-8000-000000000001', 'Pack sin piezas', 'R146-09',
   20000, 6000, 19, 'product', false, true, true, 5, 5, true, true, true, null),
  -- Reservada entera, y a medias.
  ('13214600-0000-4000-8000-000000000010', '13214600-0000-4000-8000-000000000001', 'Cadena reservada', 'R146-10',
   9000, 3000, 19, 'product', false, true, false, 2, 2, true, true, true, null),
  ('13214600-0000-4000-8000-000000000011', '13214600-0000-4000-8000-000000000001', 'Cadena a medias', 'R146-11',
   9000, 3000, 19, 'product', false, true, false, 2, 2, true, true, true, null);
insert into public.product_set_components (
  tenant_id, set_product_id, component_product_id, component_label, component_position, quantity_in_set
) values
  ('13214600-0000-4000-8000-000000000001', '13214600-0000-4000-8000-000000000008', '13214600-0000-4000-8000-000000000001', 'Cadena', 1, 1),
  ('13214600-0000-4000-8000-000000000001', '13214600-0000-4000-8000-000000000009', '13214600-0000-4000-8000-000000000002', 'Cadena', 1, 1);
insert into public.online_order_inventory_reservations (
  tenant_id, order_id, order_item_id, product_id, quantity, state, expires_at
) values
  ('13214600-0000-4000-8000-000000000001', '13214600-0000-4000-8000-000000000301', '13214600-0000-4000-8000-000000000311',
   '13214600-0000-4000-8000-000000000010', 2, 'active', now() + interval '20 minutes'),
  ('13214600-0000-4000-8000-000000000001', '13214600-0000-4000-8000-000000000301', '13214600-0000-4000-8000-000000000312',
   '13214600-0000-4000-8000-000000000011', 1, 'active', now() + interval '20 minutes');
set local session_replication_role = origin;

-- Los dos últimos números de cada código, en orden.
create function pg_temp.inside(
  p_in_stock boolean, p_categories uuid[] default null, p_ids uuid[] default null,
  p_sku text default null, p_words text default null
) returns text language sql as $$
  select coalesce(string_agg(right(l.sku, 2), ' ' order by l.sku collate "C"), '')
    from public.get_public_products_without_inventory_reservations(
           '13214600-0000-4000-8000-000000000001', p_categories, p_ids, p_sku, p_words, null,
           p_in_stock, 'name', 100, 0) l
$$;
create function pg_temp.store(
  p_in_stock boolean, p_categories uuid[] default null, p_ids uuid[] default null,
  p_sku text default null, p_words text default null
) returns text language sql as $$
  select coalesce(string_agg(right(l.sku, 2), ' ' order by l.sku collate "C"), '')
    from public.get_public_products(
           '13214600-0000-4000-8000-000000000001', p_categories, p_ids, p_sku, p_words, null,
           p_in_stock, 'name', 100, 0) l
$$;
create function pg_temp.ids(variadic p_last text[]) returns uuid[] language sql as $$
  select array_agg(('13214600-0000-4000-8000-0000000000' || l)::uuid) from unnest(p_last) l
$$;

-- Adentro: lo que se deja de leer, en las cuatro formas de pedir -----------------------

select is(pg_temp.inside(false), '01 02 03 04 05 06 07 08 09 10 11', 'sin pedir stock se leen los once');
select is(pg_temp.inside(true), '01 04 06 07 08 09 10 11',
  'con stock se deja fuera lo agotado, lo negativo y la marca dispar sin unidades');
select is(pg_temp.inside(null), '01 02 03 04 05 06 07 08 09 10 11', 'sin decirlo no se deja fuera nada');
select is(pg_temp.inside(true, p_ids := pg_temp.ids('02', '05', '08')), '08', 'por id');
select is(pg_temp.inside(true, p_sku := 'r146-02'), '', 'por código, lo agotado no se lee');
select is(pg_temp.inside(true, p_sku := 'r146-09'), '09', 'por código, un conjunto sí: lo deciden sus piezas');
select is(pg_temp.inside(true, p_categories := array['13214600-0000-4000-8000-000000000299'::uuid]), '', 'una categoría que no existe no trae nada');
select is(pg_temp.inside(true, p_categories := array['13214600-0000-4000-8000-000000000201'::uuid]), '01', 'por categoría');
select is(pg_temp.inside(true, p_words := 'cadena'), '01 07 10 11', 'buscando');
select is(pg_temp.inside(false, p_words := 'cadena'), '01 02 03 07 10 11', 'y buscando también lo agotado');

-- Afuera: quién está disponible, con reservas y componentes ----------------------------

select is(pg_temp.store(true), '01 04 06 07 08 11', 'la tienda muestra lo disponible de verdad');
select is(pg_temp.store(false), '01 02 03 04 05 06 07 08 09 10 11', 'y todo, si se pide todo');
select is(pg_temp.store(true, p_ids := pg_temp.ids('02', '08', '09', '10')), '08', 'por id, el conjunto que tiene sus piezas');
select is(pg_temp.store(false, p_ids := pg_temp.ids('02', '08', '09', '10')), '02 08 09 10', 'la ficha de un agotado se sigue viendo');
select is(pg_temp.store(false, p_sku := 'R146-02'), '02', 'también por su código');
select is(pg_temp.store(true, p_words := 'cadena'), '01 07 11', 'una búsqueda trae lo disponible');
select is(pg_temp.store(false, p_words := 'cadena'), '01 02 03 07 10 11', 'y ampliada a los agotados, todo lo que existe');
select is(
  (select string_agg(right(l.sku, 2) || '=' || l.stock_quantity || '/' || l.total_count, ' ' order by l.sku collate "C")
     from public.get_public_products(
            p_tenant_id := '13214600-0000-4000-8000-000000000001',
            p_product_ids := pg_temp.ids('01', '08', '10', '11'), p_only_in_stock := true, p_limit := 50) l),
  '01=3/3 08=3/3 11=1/3', 'cada uno con lo que queda, y la cuenta es la de lo disponible');

-- Las reglas del sitio: cada una, pida lo que pida el que llama ------------------------

insert into public.website_settings (tenant_id, key, value) values
  ('13214600-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'all');
select is(pg_temp.store(true), '01 02 03 04 05 06 07 08 09 10 11',
  'si el sitio muestra todo, un listado «con stock» también lo muestra');
update public.website_settings set value = 'out_of_stock_only'
 where tenant_id = '13214600-0000-4000-8000-000000000001' and key = 'product_visibility_stock_policy';
select is(pg_temp.store(true), '02 03 04 05 07 09 10',
  'si muestra sólo lo agotado, salen los agotados (y lo que no lleva stock)');
select is(pg_temp.store(false), '02 03 04 05 07 09 10', 'igual sin pedir stock');
update public.website_settings set value = 'available_only'
 where tenant_id = '13214600-0000-4000-8000-000000000001' and key = 'product_visibility_stock_policy';
select is(pg_temp.store(false), '01 04 06 07 08 11', 'si muestra sólo lo disponible, también cuando se pide todo');
insert into public.website_settings (tenant_id, key, value) values
  ('13214600-0000-4000-8000-000000000001', 'product_visibility_search_out_of_stock', 'hide');
select is(pg_temp.store(false, p_words := 'cadena'), '01 07 11', 'y sin ofrecer los agotados, tampoco al buscar');

-- Una sola definición, dentro de la consulta -------------------------------------------

select ok(
  (select p.provolatile = 'i' and p.proconfig is null and not p.prosecdef and l.lanname = 'sql'
     from pg_proc p join pg_language l on l.oid = p.prolang
    where p.oid = 'public.catalog_may_be_in_stock_internal_v1(text,boolean,boolean,integer,integer)'::regprocedure),
  'la definición se puede embeber en la consulta que la usa');
select ok(
  (select bool_and(not has_function_privilege(r.role, 'public.catalog_may_be_in_stock_internal_v1(text,boolean,boolean,integer,integer)', 'EXECUTE'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)),
  'y no se llama desde afuera');
create function pg_temp.plan_of(p_sql text) returns text language plpgsql as $$
declare v_line text; v_plan text := '';
begin
  for v_line in execute 'explain (costs off, verbose) ' || p_sql loop
    v_plan := v_plan || v_line || E'\n';
  end loop;
  return v_plan;
end $$;
select ok(
  plan.text !~ 'catalog_may_be_in_stock_internal_v1' and plan.text ~ 'stock_quantity' and plan.text !~ 'Function Scan',
  'el descarte queda en la lectura de la tabla, no en una llamada por producto')
  from (select pg_temp.plan_of(format(
    'select r.id from public.catalog_public_product_rows_internal_v1(%L, %L::jsonb, null, null, null, null) r
      where public.catalog_may_be_in_stock_internal_v1(r.product_type, r.track_stock, r.is_set, r.stock_quantity, r.inventory_qty)',
    '13214600-0000-4000-8000-000000000001',
    public.catalog_web_policy_v1('13214600-0000-4000-8000-000000000001'))) as text) plan;
select is(
  (select count(*)::integer from regexp_matches(
     (select prosrc from pg_proc where oid = 'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure),
     'catalog_may_be_in_stock_internal_v1\(', 'g')),
  4, 'y las cuatro formas de pedir usan la misma');

select * from finish();
rollback;
