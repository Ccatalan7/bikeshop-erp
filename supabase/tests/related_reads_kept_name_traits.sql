-- R-132 (20261218231000): los relacionados leen la talla, el ancho de cadena y el niño
-- guardados con el documento del buscador cuando ese documento está al día, y los calculan
-- del nombre como antes cuando no: anotado como viejo, sin calcular o de un producto que la
-- tienda no muestra. Para verlo, el documento del candidato dice una talla que su nombre no
-- dice: si se lee lo guardado, no choca con la del producto de la página.
-- Datos sintéticos, con rollback.
begin;
select plan(6);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('13213300-0000-4000-8000-000000000001', 'Relacionados R-132', 'r132b@example.invalid', 'America/Santiago', true);
-- Sembrar un taller dejaba fijado el usuario de la sesión antes de 20261207235000 (R-30).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order) values
  ('13213300-0000-4000-8000-000000000101', '13213300-0000-4000-8000-000000000001', 'Neumáticos', 'Neumáticos', null, 0, true, true, 1);
insert into public.product_brands (id, tenant_id, name, is_active) values
  ('13213300-0000-4000-8000-000000000201', '13213300-0000-4000-8000-000000000001', 'Kenda', true);
insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, category_id, brand_id
) values
  ('13213300-0000-4000-8000-000000000011', '13213300-0000-4000-8000-000000000001', 'Neumático Kenda 29 x 2.25', 'R132B-11',
   25000, 10000, 19, 'product', false, true, 3, 3, true, true, true,
   '13213300-0000-4000-8000-000000000101', '13213300-0000-4000-8000-000000000201'),
  ('13213300-0000-4000-8000-000000000012', '13213300-0000-4000-8000-000000000001', 'Neumático Kenda 26 x 2.25', 'R132B-12',
   24000, 9600, 19, 'product', false, true, 3, 3, true, true, true,
   '13213300-0000-4000-8000-000000000101', '13213300-0000-4000-8000-000000000201');

insert into public.catalog_search_documents (
  tenant_id, product_id, version, source_md5, name_n, own_parts, measures,
  related_size_label, related_chain_width, related_is_kids
) values
  ('13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000011', 1, 'r132',
   'neumatico kenda 29 x 2.25', array['neumatico']::text[], '{}'::text[], '29', null, false),
  ('13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000012', 1, 'r132',
   'neumatico kenda 26 x 2.25', array['neumatico']::text[], '{}'::text[], '26', null, false);

-- Escribir un producto anota su documento como viejo (`catalog_search_documents_note`): la
-- pasada de cada minuto lo rearma y borra la nota. Aquí los documentos ya están al día.
delete from public.catalog_search_documents_pending
 where tenant_id = '13213300-0000-4000-8000-000000000001';

create function pg_temp.shows_the_26() returns boolean language sql as $$
  select exists (
    select 1 from public.get_public_related_v2(
      '13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000011', 9) related
     where related.product_id = '13213300-0000-4000-8000-000000000012')
$$;

select ok(not pg_temp.shows_the_26(),
  'a 26 tyre is no alternative to a 29 one');

-- El documento del 26 dice 29: al día, se lee lo guardado.
update public.catalog_search_documents set related_size_label = '29'
 where product_id = '13213300-0000-4000-8000-000000000012';
select ok(pg_temp.shows_the_26(),
  'a current document is read: what it keeps is what counts');

-- Anotado como viejo (dos veces: la tabla guarda repetidos), se calcula del nombre.
insert into public.catalog_search_documents_pending (tenant_id, product_id) values
  ('13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000012'),
  ('13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000012');
select ok(not pg_temp.shows_the_26(),
  'a document noted as old is not read: the name decides');
select is(
  (select (count(*) - count(distinct related.product_id))::integer
     from public.get_public_related_v2(
       '13213300-0000-4000-8000-000000000001', '13213300-0000-4000-8000-000000000011', 9) related),
  0,
  'the duplicate notes do not repeat any related product');
delete from public.catalog_search_documents_pending
 where product_id = '13213300-0000-4000-8000-000000000012';

-- Sin la marca de calculado, se calcula del nombre.
update public.catalog_search_documents set related_is_kids = null
 where product_id = '13213300-0000-4000-8000-000000000012';
select ok(not pg_temp.shows_the_26(),
  'a document without its traits worked out is not read');

-- Lo que la tienda no muestra puede tener un documento más viejo que su último cambio:
-- el producto de la página, si no se muestra, se lee de su nombre.
update public.catalog_search_documents set related_is_kids = false
 where product_id = '13213300-0000-4000-8000-000000000012';
update public.catalog_search_documents set related_size_label = '26'
 where product_id = '13213300-0000-4000-8000-000000000011';
update public.products set show_on_website = false
 where id = '13213300-0000-4000-8000-000000000011';
-- Sólo por no mostrarse, no por la nota que deja el cambio.
delete from public.catalog_search_documents_pending
 where tenant_id = '13213300-0000-4000-8000-000000000001';
select ok(pg_temp.shows_the_26(),
  'the page''s own product, not shown, is read from its name (29), not from its document (26)');

select * from finish();
rollback;
