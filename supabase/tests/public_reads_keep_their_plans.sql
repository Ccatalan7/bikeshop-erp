-- R-132 (20261219040000, 20261219042000, 20261219043000 y 20261219045000): lo que la tienda pide en cada visita guarda su plan.
--
-- PostgreSQL 17 arma el plan de una función `language sql` que no puede embeber (con `SET` o
-- `security definer`) en cada consulta que la llama, y lo olvida al terminar. La ficha de
-- producto, con las suyas, se planificaba entera en cada visita: de 34,6 ms, 21 eran eso y
-- puntuar lo que no salía. Si alguien devuelve una de estas a `language sql`, la tienda vuelve a
-- pagar el plan y ninguna otra prueba lo nota, porque la respuesta es la misma.
-- Desde PostgreSQL 18 esas funciones guardan su plan: la regla del lenguaje deja de exigirse.
-- Datos sintéticos, con rollback.
begin;
select plan(16);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temp table visited(fn text) on commit drop;
insert into visited values
  ('public.get_public_product_page_v2(uuid,text,uuid,boolean)'),
  ('public.get_public_related_v2(uuid,uuid,integer)'),
  ('public.get_public_product_fits_v1(uuid,uuid,integer)'),
  ('public.get_public_product_model_v1(uuid,uuid)'),
  ('public.get_public_product_models_v1(uuid,uuid[])'),
  ('public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'),
  ('public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'),
  ('public.get_public_product_technical_specs(uuid,uuid)'),
  ('public.spec_payload_display_internal_v1(jsonb)'),
  ('public.spec_product_scope_payload_internal_v1(uuid,text)'),
  ('public.spec_coherence_fields_internal_v1(uuid)'),
  ('public.spec_coherence_pairs_internal_v1(jsonb,jsonb)'),
  ('public.spec_option_display_internal_v1(uuid,text,uuid)'),
  ('public.spec_template_resolution_internal_v1(uuid,uuid,uuid)'),
  ('public.get_public_sold_out_offers_v1(uuid,uuid[])'),
  ('public.get_public_image_thumbnails_v1(uuid,text[])'),
  ('public.catalog_on_order_product_ids_internal_v1(uuid)'),
  ('public.spec_public_facet_matches_internal_v1(uuid,jsonb,text)'),
  ('public.get_public_spec_option_labels_v1(uuid)'),
  ('public.get_public_featured_products(uuid,integer)'),
  ('public.get_public_showcase_products_v1(uuid,text,uuid[],integer)'),
  ('public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)'),
  ('public.get_public_products_faceted_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,text,integer,integer,boolean,boolean)'),
  ('public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)'),
  ('public.customer_quote_sold_out_modes_internal(uuid,uuid[])'),
  ('public.product_on_order_offer_internal_v1(uuid,uuid[])');

select is(
  (select coalesce(string_agg(v.fn, ', ' order by v.fn), '')
     from visited v
     join pg_proc p on p.oid = v.fn::regprocedure
     join pg_language l on l.oid = p.prolang
    where current_setting('server_version_num')::integer < 180000
      and l.lanname = 'sql'
      and (p.proconfig is not null or p.prosecdef)),
  '',
  'ninguna función que la tienda pide en cada visita se planifica de nuevo');

select ok(
  (select 'plan_cache_mode=force_generic_plan' = any (proconfig)
     from pg_proc where oid = 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure),
  'la lectura de productos usa un solo plan para todos');
select ok(
  (select 'plan_cache_mode=auto' = any (proconfig)
     from pg_proc where oid = 'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure),
  'y la interna decide el suyo: un listado o una búsqueda sí dependen de lo pedido');

-- Un taller con un neumático, dos cámaras que le calzan, otra que no, y una reserva.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13214200-0000-4000-8000-000000000001', 'Planes guardados', 'r132e@example.invalid', 'America/Santiago', true);
insert into public.product_brands (id, tenant_id, name, is_active) values
  ('13214200-0000-4000-8000-000000000203', '13214200-0000-4000-8000-000000000001', 'Marca tres', true),
  ('13214200-0000-4000-8000-000000000201', '13214200-0000-4000-8000-000000000001', 'Marca uno', true),
  ('13214200-0000-4000-8000-000000000202', '13214200-0000-4000-8000-000000000001', 'Marca dos', true);
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, brand_id
) values
  ('13214200-0000-4000-8000-000000000011', '13214200-0000-4000-8000-000000000001', 'Neumático 700 x 25', 'R142-11a',
   15000, 6000, 19, 'product', false, true, 3, 3, true, true, true, '13214200-0000-4000-8000-000000000203'),
  ('13214200-0000-4000-8000-000000000012', '13214200-0000-4000-8000-000000000001', 'Cámara cara', 'R142-12',
   6000, 2400, 19, 'product', false, true, 3, 3, true, true, true, '13214200-0000-4000-8000-000000000201'),
  ('13214200-0000-4000-8000-000000000013', '13214200-0000-4000-8000-000000000001', 'Cámara barata', 'R142-13',
   3000, 1200, 19, 'product', false, true, 3, 3, true, true, true, '13214200-0000-4000-8000-000000000202'),
  ('13214200-0000-4000-8000-000000000014', '13214200-0000-4000-8000-000000000001', 'Cámara agotada', 'R142-14',
   2000, 800, 19, 'product', false, true, 0, 0, true, true, true, null),
  ('13214200-0000-4000-8000-000000000015', '13214200-0000-4000-8000-000000000001', 'Bocina', 'R142-15',
   2500, 1000, 19, 'product', false, true, 3, 3, true, true, true, null);
insert into public.spec_definitions (id, tenant_id, key, label, data_type, is_filterable, is_customer_visible) values
  ('13214200-0000-4000-8000-000000000301', '13214200-0000-4000-8000-000000000001', 'bead_seat_diameter_mm', 'Aro (prueba)', 'number', true, true),
  ('13214200-0000-4000-8000-000000000302', '13214200-0000-4000-8000-000000000001', 'tire_width_mm', 'Ancho (prueba)', 'number', true, true),
  ('13214200-0000-4000-8000-000000000303', '13214200-0000-4000-8000-000000000001', 'tube_fit_rows', 'Medidas que cubre (prueba)', 'json', false, true);
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id, value_number, value_json) values
  ('13214200-0000-4000-8000-000000000001', 'product', '13214200-0000-4000-8000-000000000011', '13214200-0000-4000-8000-000000000301', 622, null),
  ('13214200-0000-4000-8000-000000000001', 'product', '13214200-0000-4000-8000-000000000011', '13214200-0000-4000-8000-000000000302', 25, null),
  ('13214200-0000-4000-8000-000000000001', 'product', '13214200-0000-4000-8000-000000000012', '13214200-0000-4000-8000-000000000303', null,
   '{"rows":[{"values":{"bead_seat_diameter_mm":622,"width_min_mm":18,"width_max_mm":28}}]}'),
  ('13214200-0000-4000-8000-000000000001', 'product', '13214200-0000-4000-8000-000000000013', '13214200-0000-4000-8000-000000000303', null,
   '{"rows":[{"values":{"bead_seat_diameter_mm":622,"width_min_mm":23,"width_max_mm":32}}]}'),
  ('13214200-0000-4000-8000-000000000001', 'product', '13214200-0000-4000-8000-000000000014', '13214200-0000-4000-8000-000000000303', null,
   '{"rows":[{"values":{"bead_seat_diameter_mm":622,"width_min_mm":23,"width_max_mm":32}}]}');
set local session_replication_role = origin;

create function pg_temp.page(p_last text) returns jsonb language sql as $$
  select public.get_public_product_page_v2(
    p_tenant_id := '13214200-0000-4000-8000-000000000001',
    p_product_id := ('13214200-0000-4000-8000-0000000000' || p_last)::uuid,
    p_group_models := true)
$$;

-- Lo que va con él se lee junto.
select is(
  (select jsonb_agg(item ->> 'name') from jsonb_array_elements(pg_temp.page('11') -> 'fits' -> 'items') item),
  '["Cámara barata", "Cámara cara"]'::jsonb,
  'las cámaras que calzan, la más barata primero y sin la agotada');
select is(pg_temp.page('11') -> 'fits' ->> 'kind', 'tubes', 'y dice que son cámaras');
select ok(coalesce(jsonb_typeof(pg_temp.page('15') -> 'fits' -> 'items'), 'null') = 'null', 'lo que no es neumático ni cámara no trae nada que vaya con él');
select is(
  (select jsonb_agg(brand ->> 'name') from jsonb_array_elements(pg_temp.page('11') -> 'brand_rows') brand),
  '["Marca uno", "Marca dos", "Marca tres"]'::jsonb,
  'las marcas salen siempre en el mismo orden');
select is(pg_temp.page('15') -> 'specs', '[]'::jsonb, 'sin ficha técnica la lista va vacía');

-- La lectura de productos, con el mismo plan, para cada forma de pedir y alternadas.
create function pg_temp.names(p_ids uuid[], p_sku text, p_in_stock boolean, p_many integer) returns text language sql as $$
  select coalesce(string_agg(name, ', ' order by ordinality), '')
    from public.get_public_products(
           p_tenant_id := '13214200-0000-4000-8000-000000000001',
           p_product_ids := p_ids, p_sku := p_sku,
           p_only_in_stock := p_in_stock, p_limit := p_many) with ordinality
$$;
do $alternate$
declare
  v_name text;
begin
  for i in 1..12 loop
    select pg_temp.names(array['13214200-0000-4000-8000-000000000015'::uuid], null, false, 1) into v_name;
    if v_name <> 'Bocina' then raise exception 'por id, vuelta %: %', i, v_name; end if;
    select pg_temp.names(null, 'r142-12', false, 1) into v_name;
    if v_name <> 'Cámara cara' then raise exception 'por código, vuelta %: %', i, v_name; end if;
    select pg_temp.names(null, null, false, 50) into v_name;
    if v_name <> 'Bocina, Cámara agotada, Cámara barata, Cámara cara, Neumático 700 x 25' then
      raise exception 'todo, vuelta %: %', i, v_name;
    end if;
  end loop;
end;
$alternate$;
select pass('por id, por código y todo el catálogo, alternados doce veces, responden lo suyo');
select is(pg_temp.names('{}'::uuid[], null, false, 50), 'Bocina, Cámara agotada, Cámara barata, Cámara cara, Neumático 700 x 25',
  'una lista vacía sigue siendo todo el catálogo');
select is(pg_temp.names(null, '  R142-11A ', false, 1), 'Neumático 700 x 25', 'el código se busca sin espacios ni mayúsculas');
select is(pg_temp.names(null, '   ', false, 2), 'Bocina, Cámara agotada', 'un código en blanco no es un código');
select is(
  pg_temp.names(array['13214200-0000-4000-8000-000000000012', '13214200-0000-4000-8000-000000000013']::uuid[], 'R142-13', false, 9),
  'Cámara barata', 'con ids y código, tiene que cumplir los dos');
select is(
  pg_temp.names(array['13214200-0000-4000-8000-000000000014', '13214200-0000-4000-8000-000000000015', null]::uuid[], null, false, 9),
  'Bocina, Cámara agotada', 'un id nulo en la lista no estorba');
select is(
  pg_temp.names(array['13214200-0000-4000-8000-000000000099']::uuid[], null, false, 9),
  '', 'un id que no existe no trae nada, y no el catálogo');
select is(
  public.get_public_sold_out_offers_v1('13214200-0000-4000-8000-000000000001', '{}'::uuid[]),
  '{}'::jsonb, 'sin productos no hay ofertas de lo agotado');

select * from finish();
rollback;
