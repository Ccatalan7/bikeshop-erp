begin;

select no_plan();

-- Lo que un cliente ve de un producto no nombra a quien se lo vendió a la
-- tienda (20261205030000). Los proveedores de esta prueba son inventados:
-- el repositorio es público y los de verdad no se escriben aquí.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values ('5a9e0000-0000-4000-8000-000000000001', 'Tienda de los proveedores',
  'proveedores@example.invalid', 'America/Santiago', true);

insert into public.suppliers (id, tenant_id, name, aliases, is_also_brand) values
  ('5a9e0000-0000-4000-8000-000000000201', '5a9e0000-0000-4000-8000-000000000001',
   'Ejemplo Bikes', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000202', '5a9e0000-0000-4000-8000-000000000001',
   'Bicicletas Lejanas', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000203', '5a9e0000-0000-4000-8000-000000000001',
   'MarcaPropia', '{}', true),
  ('5a9e0000-0000-4000-8000-000000000204', '5a9e0000-0000-4000-8000-000000000001',
   'Importadora Kappa Imports', '{QPX}', false),
  ('5a9e0000-0000-4000-8000-000000000205', '5a9e0000-0000-4000-8000-000000000001',
   'Ruta Norte Store', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000206', '5a9e0000-0000-4000-8000-000000000001',
   'Proveedor Sin Productos', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000207', '5a9e0000-0000-4000-8000-000000000001',
   'Zentra Chile', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000208', '5a9e0000-0000-4000-8000-000000000001',
   'Kona Bikes', '{}', false),
  ('5a9e0000-0000-4000-8000-000000000209', '5a9e0000-0000-4000-8000-000000000001',
   'Bicicletas Peñalolén', '{}', false);

insert into public.product_brands (id, tenant_id, name, is_active) values
  ('5a9e0000-0000-4000-8000-000000000301', '5a9e0000-0000-4000-8000-000000000001', 'Ejemplo Bikes', true),
  ('5a9e0000-0000-4000-8000-000000000302', '5a9e0000-0000-4000-8000-000000000001', 'Shimano', true),
  ('5a9e0000-0000-4000-8000-000000000303', '5a9e0000-0000-4000-8000-000000000001', 'QPX', true),
  ('5a9e0000-0000-4000-8000-000000000304', null, 'Kona', true);

-- Written before the rule existed (replica mode: no trigger runs).
insert into public.products (
  id, tenant_id, supplier_id, name, website_name, sku, price, cost, tax_rate,
  product_type, is_service, purchase_treatment, track_stock, inventory_qty,
  stock_quantity, is_active, is_published, show_on_website, brand, brand_id,
  website_search_terms, tags, website_description
) values
  ('5a9e0000-0000-4000-8000-000000000101', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000201', 'Piola Freno Ejemplo Bikes', null, 'SP-101',
   3000, 1000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'Ejemplo Bikes', '5a9e0000-0000-4000-8000-000000000301',
   array['ejemplobikes', 'piola'], array['EjemploBikes', 'freno'],
   'Piola de freno, de Ejemplo Bikes.'),
  ('5a9e0000-0000-4000-8000-000000000102', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000201', 'Rayo Negro 29 cm (Ejemplo)', 'Llanta Aro 20 EjemploBikes', 'SP-102',
   1000, 300, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'Shimano', '5a9e0000-0000-4000-8000-000000000302', '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000103', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000202', 'Pedales BMX 1/2" Lejanas', null, 'SP-103',
   8000, 3000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000104', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000203', 'Lubricante MarcaPropia 120 ml', null, 'SP-104',
   6000, 2000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'MarcaPropia', null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000105', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000204', 'CADENA  8 VEL.  KMC  C/U', null, 'SP-105',
   9000, 4000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'QPX', '5a9e0000-0000-4000-8000-000000000303', '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000106', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000201', 'EJEMPLO BIKES', null, 'SP-106',
   1000, 300, 19, 'product', false, 'inventory', true, 2, 2, true, false, false,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000107', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000205', 'Casco Rapido Ruta  Norte Store', null, 'SP-107',
   20000, 9000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000108', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000202', 'Cámara Amazonas 26 x 1.95', null, 'SP-108',
   3000, 1000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000109', '5a9e0000-0000-4000-8000-000000000001',
   null, 'Luz LED Proveedor Sin Productos AliExpress', null, 'SP-109',
   10000, 4000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000110', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000201', 'Cadena Zentra 11v', null, 'SP-110',
   30000, 15000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'Zentra', null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000111', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000207', 'Grasa Zentra Chile 100 g', null, 'SP-111',
   7000, 3000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'Zentra', null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000112', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000208', 'Casco Kona Bikes M', null, 'SP-112',
   40000, 20000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000113', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000208', 'Bicicleta Kona Lava Dome', null, 'SP-113',
   900000, 600000, 19, 'product', false, 'inventory', true, 1, 1, true, true, true,
   'Kona', '5a9e0000-0000-4000-8000-000000000304', '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000114', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000202', 'Bombín Lejanitas', null, 'SP-114',
   9000, 4000, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null),
  ('5a9e0000-0000-4000-8000-000000000115', '5a9e0000-0000-4000-8000-000000000001',
   '5a9e0000-0000-4000-8000-000000000209', 'Timbre PEÑALOLÉN', null, 'SP-115',
   2000, 800, 19, 'product', false, 'inventory', true, 2, 2, true, true, true,
   null, null, '{}', '{}', null);

set local session_replication_role = origin;

-- The cleanup of what existed: every product that names a supplier today.
select is(
  private.clean_supplier_words_v1('5a9e0000-0000-4000-8000-000000000001'),
  10, 'the cleanup touches only the products that name a supplier');

select is(
  (select name from public.products where sku = 'SP-101'),
  'Piola Freno', 'the supplier leaves the name');
select ok(
  (select brand is null and brand_id is null from public.products where sku = 'SP-101'),
  'a brand that is only the supplier is no brand, by text or by row');
select is(
  (select website_search_terms from public.products where sku = 'SP-101'),
  array['piola'], 'the search terms lose the supplier written together');
select is(
  (select tags from public.products where sku = 'SP-101'),
  array['freno'], 'and so do the tags');
select is(
  (select website_description from public.products where sku = 'SP-101'),
  'Piola de freno, de.', 'and the description');
select is(
  (select name || ' / ' || website_name from public.products where sku = 'SP-102'),
  'Rayo Negro 29 cm / Llanta Aro 20',
  'its own word in brackets goes with the brackets; written together, too');
select is(
  (select brand_id from public.products where sku = 'SP-102'),
  '5a9e0000-0000-4000-8000-000000000302'::uuid, 'a real brand stays');
select is(
  (select name from public.products where sku = 'SP-103'),
  'Pedales BMX 1/2"', '«Bicicletas X» is known by X alone');
select is(
  (select name || ' / ' || brand from public.products where sku = 'SP-104'),
  'Lubricante MarcaPropia 120 ml / MarcaPropia',
  'a supplier that is also the brand of what it sells is shown');
select is(
  (select name from public.products where sku = 'SP-105'),
  'CADENA  8 VEL.  KMC  C/U', 'a name without a supplier is not touched at all');
select ok(
  (select brand is null and brand_id is null from public.products where sku = 'SP-105'),
  'a supplier''s other name, used as brand, is no brand');
select is(
  (select name from public.products where sku = 'SP-106'),
  'EJEMPLO BIKES', 'a name that is only a supplier, already there, stays until someone names it');
select is(
  (select name from public.products where sku = 'SP-107'),
  'Casco Rapido', 'a name written with two spaces is still the name');
select is(
  (select name from public.products where sku = 'SP-108'),
  'Cámara Amazonas 26 x 1.95', 'a word is cut whole: «Amazonas» is not «Amazon»');
select is(
  (select name from public.products where sku = 'SP-109'),
  'Luz LED Proveedor Sin Productos',
  'an online marketplace always leaves; a supplier without products is no word');
select is(
  (select name || ' / ' || brand from public.products where sku = 'SP-110'),
  'Cadena Zentra 11v / Zentra',
  '«X Chile» is never shortened: X is the brand its representative sells');
select is(
  (select name || ' / ' || brand from public.products where sku = 'SP-111'),
  'Grasa 100 g / Zentra', 'the representative''s full name leaves, the brand stays');
select is(
  (select name from public.products where sku = 'SP-112'),
  'Casco M', 'a shop named after a brand leaves by its full name');
select is(
  (select name || ' / ' || brand from public.products where sku = 'SP-113'),
  'Bicicleta Kona Lava Dome / Kona',
  'a short name that is a brand of the catalog is never cut');
select is(
  (select name from public.products where sku = 'SP-115'),
  'Timbre', 'accents and «ñ» do not hide a supplier');

select throws_ok(
  $$update public.products set name = 'Ejemplo Bikes' where sku = 'SP-103'$$,
  '23514', null, 'a name that is only a supplier cannot be typed');

-- A product given to a supplier with no other products: that supplier is
-- one of its words already.
update public.products set supplier_id = '5a9e0000-0000-4000-8000-000000000206'
where sku = 'SP-109';
select is(
  (select name from public.products where sku = 'SP-109'),
  'Luz LED', 'its own supplier leaves the product');

-- A save that changes nothing a customer reads costs nothing and changes
-- nothing; a save that changes the text is cleaned.
set local session_replication_role = replica;
update public.products set name = 'Sillín Ejemplo Bikes' where sku = 'SP-106';
set local session_replication_role = origin;
update public.products set name = name, price = price where sku = 'SP-106';
select is(
  (select name from public.products where sku = 'SP-106'),
  'Sillín Ejemplo Bikes', 'a save without changes does not run the rule');
update public.products set name = 'Sillín Ejemplo Bikes Gel' where sku = 'SP-106';
select is(
  (select name from public.products where sku = 'SP-106'),
  'Sillín Gel', 'a changed name is cleaned');

-- Another name for a supplier: what already used it is cleaned at once.
update public.suppliers set aliases = array['Lejanitas']
where id = '5a9e0000-0000-4000-8000-000000000202';
select is(
  (select name from public.products where sku = 'SP-114'),
  'Bombín', 'a new other name of a supplier leaves the products that used it');

-- A supplier renamed: what already named it is cleaned without a save.
set local session_replication_role = replica;
update public.products set name = 'Casco Rapido Ruta Sur Store' where sku = 'SP-107';
set local session_replication_role = origin;
update public.suppliers set name = 'Ruta Sur Store'
where id = '5a9e0000-0000-4000-8000-000000000205';
select is(
  (select name from public.products where sku = 'SP-107'),
  'Casco Rapido', 'a renamed supplier leaves the products that name it');

-- The switch of the supplier's profile.
select throws_ok(
  $$select public.update_supplier_is_also_brand(
      '5a9e0000-0000-4000-8000-000000000001',
      '5a9e0000-0000-4000-8000-000000000203', false)$$,
  '42501', null, 'only a member of the shop moves the switch');

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(
  public.update_supplier_is_also_brand(
    '5a9e0000-0000-4000-8000-000000000001',
    '5a9e0000-0000-4000-8000-000000000203', false)->>'is_also_brand',
  'false', 'the switch answers what it saved');
select is(
  (select name || ' / ' || coalesce(brand, '') from public.products where sku = 'SP-104'),
  'Lubricante 120 ml / ', 'no longer a brand, its name leaves what was saved');
select is(
  (select is_also_brand from public.supplier_profile_read_model
   where supplier_id = '5a9e0000-0000-4000-8000-000000000203'),
  false, 'the profile reads the switch with everything else');
select throws_ok(
  $$select public.update_supplier_is_also_brand(
      '5a9e0000-0000-4000-8000-000000000001',
      '5a9e0000-0000-4000-8000-000000000999', true)$$,
  'P0002', null, 'a supplier of another shop, or none, is not found');
select set_config('request.jwt.claims', '{}', true);

select ok(
  not has_function_privilege('anon', 'private.supplier_words_v1(uuid,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'private.supplier_words_v1(uuid,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'private.clean_supplier_words_v1(uuid)', 'execute')
  and not has_table_privilege('anon', 'private.products_supplier_text_archive_20261205', 'select')
  and not has_table_privilege('authenticated', 'private.products_supplier_text_archive_20261205', 'select'),
  'nobody outside the database can ask which suppliers are hidden');
select ok(
  has_function_privilege('authenticated', 'public.update_supplier_is_also_brand(uuid,uuid,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.update_supplier_is_also_brand(uuid,uuid,boolean)', 'execute')
  and has_column_privilege('authenticated', 'public.suppliers', 'is_also_brand', 'select'),
  'the app reads and moves the switch; a visitor does neither');

select * from finish();

rollback;
