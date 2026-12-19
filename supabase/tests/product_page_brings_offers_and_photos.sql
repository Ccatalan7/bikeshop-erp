-- R-132 (20261219043000): la ficha trae en la misma respuesta cómo se ofrece cada producto sin
-- stock y las copias chicas de las fotos de todo lo que muestra. El servidor de páginas las pedía
-- en un segundo viaje. Las responden las mismas funciones, con sus mismas reglas.
-- Datos sintéticos, con rollback.
begin;
select plan(12);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13214300-0000-4000-8000-000000000001', 'Una sola respuesta', 'r132f@example.invalid', 'America/Santiago', true),
  ('13214300-0000-4000-8000-000000000002', 'Otro taller', 'r132g@example.invalid', 'America/Santiago', true);
insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order) values
  ('13214300-0000-4000-8000-000000000101', '13214300-0000-4000-8000-000000000001', 'Cascos', 'Cascos', null, 0, true, true, 1);
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, track_stock,
  inventory_qty, stock_quantity, is_active, is_published, show_on_website, category_id,
  image_url, image_urls, website_image_url
) values
  -- Agotado, con dos fotos en su galería y una dirección con espacios.
  ('13214300-0000-4000-8000-000000000011', '13214300-0000-4000-8000-000000000001', 'Casco urbano azul', 'R143-11',
   30000, 12000, 19, 'product', false, true, 0, 0, true, true, true, '13214300-0000-4000-8000-000000000101',
   ' https://example.invalid/11.jpg ', array['https://example.invalid/11.jpg', 'https://example.invalid/11-b.jpg'], null),
  -- Su parecido, con la foto del sitio puesta aparte.
  ('13214300-0000-4000-8000-000000000012', '13214300-0000-4000-8000-000000000001', 'Casco urbano rojo', 'R143-12',
   31000, 12400, 19, 'product', false, true, 2, 2, true, true, true, '13214300-0000-4000-8000-000000000101',
   'https://example.invalid/12.jpg', '{}', 'https://example.invalid/12-web.jpg'),
  ('13214300-0000-4000-8000-000000000013', '13214300-0000-4000-8000-000000000001', 'Borrador', 'R143-13',
   31000, 12400, 19, 'product', false, true, 2, 2, true, false, false, '13214300-0000-4000-8000-000000000101',
   'https://example.invalid/13.jpg', '{}', null);
insert into public.product_on_order_terms (tenant_id, product_id, is_active, quote_when_sold_out) values
  ('13214300-0000-4000-8000-000000000001', '13214300-0000-4000-8000-000000000011', false, true);
insert into public.catalog_search_documents (tenant_id, product_id, version, source_md5, name_n, own_parts, measures, related_is_kids) values
  ('13214300-0000-4000-8000-000000000001', '13214300-0000-4000-8000-000000000011', 1, 'r143', 'casco urbano azul', array['casco'], '{}', false),
  ('13214300-0000-4000-8000-000000000001', '13214300-0000-4000-8000-000000000012', 1, 'r143', 'casco urbano rojo', array['casco'], '{}', false);
insert into public.public_image_thumbnails (tenant_id, source_url, source_signature, source_width, source_height, variants) values
  ('13214300-0000-4000-8000-000000000001', 'https://example.invalid/11.jpg', 'r143', 1200, 1200, '[]'),
  ('13214300-0000-4000-8000-000000000001', 'https://example.invalid/11-b.jpg', 'r143', 1100, 1100, '[]'),
  ('13214300-0000-4000-8000-000000000001', 'https://example.invalid/12-web.jpg', 'r143', 1000, 1000, '[]'),
  ('13214300-0000-4000-8000-000000000001', 'https://example.invalid/13.jpg', 'r143', 900, 900, '[]'),
  ('13214300-0000-4000-8000-000000000002', 'https://example.invalid/12.jpg', 'r143', 800, 800, '[]');
set local session_replication_role = origin;

create temp table page on commit drop as
  select public.get_public_product_page_v2(
    p_tenant_id := '13214300-0000-4000-8000-000000000001', p_sku := 'R143-11', p_group_models := true) as answer;

select is((select answer #>> '{product,id}' from page), '13214300-0000-4000-8000-000000000011', 'la ficha del casco agotado se lee');
select is((select jsonb_array_length(answer -> 'related') from page), 1, 'con su parecido');
select is(
  (select answer -> 'sold_out_offers' from page),
  (select public.get_public_sold_out_offers_v1('13214300-0000-4000-8000-000000000001',
     array['13214300-0000-4000-8000-000000000011', '13214300-0000-4000-8000-000000000012']::uuid[])),
  'trae las ofertas que daba pedirlas aparte');
select is(
  (select answer #>> '{sold_out_offers,13214300-0000-4000-8000-000000000011,mode}' from page),
  'quote', 'el agotado se cotiza');
select is(
  (select jsonb_agg(copy ->> 'source_url') from page, jsonb_array_elements(answer -> 'photo_copies') copy),
  '["https://example.invalid/11-b.jpg", "https://example.invalid/11.jpg", "https://example.invalid/12-web.jpg"]'::jsonb,
  'y las copias de sus fotos y de la de su parecido, la escrita con espacios incluida');
select is(
  (select jsonb_agg(copy order by copy ->> 'source_url') from page, jsonb_array_elements(answer -> 'photo_copies') copy),
  (select jsonb_agg(to_jsonb(c) order by c.source_url) from public.get_public_image_thumbnails_v1(
     '13214300-0000-4000-8000-000000000001',
     array['https://example.invalid/11.jpg', 'https://example.invalid/11-b.jpg', 'https://example.invalid/12-web.jpg', 'https://example.invalid/12.jpg']) c),
  'son las mismas filas que daba pedirlas aparte');
select ok(
  (select not exists (select 1 from jsonb_array_elements(answer -> 'photo_copies') copy
                       where copy ->> 'source_url' in ('https://example.invalid/12.jpg', 'https://example.invalid/13.jpg')) from page),
  'nunca la copia de otro taller ni la de un producto que no está en la ficha');
select ok(
  (select answer ?& array['product', 'brand_rows', 'specs', 'related', 'fits', 'model'] from page),
  'lo de antes sigue en su lugar');
select is(
  public.get_public_product_page_v2(p_tenant_id := '13214300-0000-4000-8000-000000000001', p_sku := 'R143-13', p_group_models := true),
  null, 'un borrador sigue sin página');
select is(
  public.get_public_product_page_v2(p_tenant_id := '13214300-0000-4000-8000-000000000001', p_sku := 'NO-EXISTE', p_group_models := true),
  null, 'y un código desconocido también');
select is(
  (select count(*)::integer from public.get_public_image_thumbnails_v1('13214300-0000-4000-8000-000000000001', null)),
  0, 'sin fotos no hay copias');
set local role anon;
select ok(
  (select public.get_public_product_page_v2(
     p_tenant_id := '13214300-0000-4000-8000-000000000001', p_sku := 'R143-11', p_group_models := true) ? 'photo_copies'),
  'la tienda, con su llave pública, recibe todo');
reset role;

select * from finish();
rollback;
