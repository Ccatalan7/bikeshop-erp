-- R-78 · Conteos de toda la selección, una página de fichas y el taller de la sesión.
-- La matriz de paridad recorre los filtros. Aquí se fijan resultados concretos
-- independientes del cliente, incluidos datos de dos talleres y fichas antiguas.
begin;
select no_plan();

create function pg_temp.cat_id(n integer) returns uuid language sql immutable strict as $$
  select ('ca7a0078-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.cat_session(n integer) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('role','authenticated','sub',pg_temp.cat_id(n))::text, true);
  perform set_config('request.jwt.claim.sub', coalesce(pg_temp.cat_id(n)::text,''), true);
end;
$$;

-- Sólo se preparan las relaciones de lectura. Las consultas corren después
-- con los disparadores normales, como authenticated y sin desactivar la RLS.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.cat_id(n), 'Catálogo '||n, 'catalog-'||n||'@example.invalid', 'America/Santiago', true
  from generate_series(1,2) n;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.cat_id(n), 'authenticated', 'authenticated', 'catalog-'||n||'@example.invalid',
       '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from generate_series(11,13) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
select pg_temp.cat_id(n), pg_temp.cat_id(t), 'admin', '{}', n <> 13
  from (values (11,1),(12,2),(13,1)) x(n,t);

insert into public.product_categories(id,tenant_id,name,full_path,parent_id,level,is_active) values
  (pg_temp.cat_id(21),pg_temp.cat_id(1),'Raíz','Raíz',null,0,true),
  (pg_temp.cat_id(22),pg_temp.cat_id(1),'Transmisión','Raíz / Transmisión',pg_temp.cat_id(21),1,true),
  (pg_temp.cat_id(23),pg_temp.cat_id(1),'Retirada','Raíz / Retirada',pg_temp.cat_id(21),1,false);
insert into public.product_brands(id,tenant_id,name,is_active) values
  (pg_temp.cat_id(31),null,'R78-Global',true),
  (pg_temp.cat_id(32),pg_temp.cat_id(1),'R78-Local',true),
  (pg_temp.cat_id(33),pg_temp.cat_id(2),'R78-Externa',true);

insert into public.products(
  id,tenant_id,name,sku,price,cost,product_type,is_service,purchase_treatment,track_stock,
  inventory_qty,stock_quantity,min_stock_level,is_active,is_set,parent_set_id,component_position,
  category_id,category_name,brand_id,brand,barcode,alternate_codes,is_published,show_on_website,
  is_google_merchant, created_at)
select pg_temp.cat_id(n), pg_temp.cat_id(t), label, 'R78-'||n, 1000, unit_cost,
       case when n between 120 and 129 then 'service' else 'product' end, n between 120 and 129,
       case when n=103 then 'workshop_consumable' else 'inventory' end, n<>103 and n not between 120 and 129,
       qty, qty, 1, n not in (102,112,122), n in (110,113), pg_temp.cat_id(parent), pos,
       pg_temp.cat_id(cat), null, case when n=101 then pg_temp.cat_id(32) end,
       case n when 100 then 'r78-GLOBAL' when 101 then 'Otra' when 104 then 'R78-Externa' end,
       case when n=102 then 'EAN-102' end, case when n=100 then array['ZX-100'] else '{}'::text[] end,
       n<>121, n<>121, n=100, '2026-01-01'::timestamptz
from (values
  -- Tres empates. El orden de inserción no coincide con el de los ids.
  (104,1,'Piñón 160',  3, 4,null,null,null),
  (101,1,'Piñón 160',  0, 4,null,null,23),
  (100,1,'Piñón 160',  1, 4,null,null,22),
  (102,1,'Archivada',   2, 1,null,null,null),
  (103,1,'Consumible',  0, 9,null,null,null),
  (110,1,'Juego',       0,99,null,null,null),
  (111,1,'Pieza A',     5, 3, 110,   1,null),
  (112,1,'Pieza B',     1, 7, 110,   2,null),
  (113,1,'Sin piezas',  0,99,null,null,null),
  (114,1,'Negativo',   -2, 2,null,null,null),
  (120,1,'Revisión',    0, 0,null,null,null),
  (121,1,'Ajuste',      0, 0,null,null,null),
  (122,1,'Otro ajuste', 0, 0,null,null,null),
  -- Pública y con stock. Ni siquiera una pieza mal enlazada cambia el juego local.
  (200,2,'Piñón 160', 999,99,null,null,null),
  (201,2,'Pieza ajena', 0,99, 110,   3,null)
) x(n,t,label,qty,unit_cost,parent,pos,cat);

-- La segunda pieza no tiene cantidad registrada. La proyección usa uno.
insert into public.product_set_components(
  tenant_id,set_product_id,component_product_id,component_label,component_position,quantity_in_set)
values (pg_temp.cat_id(1),pg_temp.cat_id(110),pg_temp.cat_id(111),'A',1,2);
insert into public.service_product_profile_mappings(tenant_id,product_id,service_profile_id,status) values
  (pg_temp.cat_id(1),pg_temp.cat_id(120),pg_temp.cat_id(41),'active'),
  (pg_temp.cat_id(1),pg_temp.cat_id(121),pg_temp.cat_id(42),'pending');
set local session_replication_role = origin;

create function pg_temp.page_skus(q jsonb) returns text language sql as $$
  select coalesce(string_agg(row_data->>'sku',' ' order by pos),'')
  from jsonb_array_elements(public.inventory_catalog_page_v1(q)->'rows')
       with ordinality x(row_data,pos)
$$;

select ok(has_function_privilege('authenticated','public.inventory_catalog_page_v1(jsonb)','execute')
    and not has_function_privilege('anon','public.inventory_catalog_page_v1(jsonb)','execute'),
  'sólo una sesión autenticada puede pedir la página');
select ok((select not prosecdef and provolatile='s' from pg_proc
              where oid = 'public.inventory_catalog_page_v1(jsonb)'::regprocedure),
  'lectura estable con permisos de la sesión');
set local role authenticated;
select pg_temp.cat_session(null);
select throws_ok('select public.inventory_catalog_page_v1()', '42501', null::text,
  'un rol sin identidad no lee el catálogo');
select pg_temp.cat_session(13);
select throws_ok('select public.inventory_catalog_page_v1()', '42501', null::text,
  'un perfil inactivo no lee el catálogo');

select pg_temp.cat_session(11);
select is(public.inventory_catalog_page_v1(jsonb_build_object('tenant_id', pg_temp.cat_id(2))),
          public.inventory_catalog_page_v1(), 'el cuerpo no cambia el taller de la sesión');
select is((public.inventory_catalog_page_v1()->>'total')::int,7,
  'no cuenta componentes, servicios, inactivos ni publicaciones ajenas');
select is(pg_temp.page_skus(jsonb_build_object('ids',jsonb_build_array(pg_temp.cat_id(200)))), '',
  'seleccionar una ficha pública ajena por id no la trae');
select is(pg_temp.page_skus('{"barcode":"R78-200"}'), '', 'el lector sólo busca en el taller');
select is(pg_temp.page_skus('{"barcode":"ean-102","services":true,"ids":[]}'), 'R78-102',
  'el lector ignora los filtros, incluye inactivos y compara el código completo sin distinguir caja');
select is(pg_temp.page_skus('{"barcode":"r78-10"}'), '', 'un prefijo no es el código completo');

select is(pg_temp.page_skus('{"terms":["pinon","160"]}'), 'R78-100 R78-101 R78-104',
  'el nombre se compara sin tilde y el id desempata');
select is(pg_temp.page_skus('{"terms":["pinon","16"]}'), '', '16 no es 160');
select is(pg_temp.page_skus('{"terms":["pinon","transmision","zx-100"]}'), 'R78-100',
  'cruza palabras de campos distintos con la categoría vigente y códigos de fichas unidas');
select is(pg_temp.page_skus('{"terms":[".*"]}'), '', 'se busca el texto escrito de forma literal');
select is(pg_temp.page_skus('{"terms":["pinon"],"ids":[]}'), '', 'una selección vacía manda sobre el texto');
select is(pg_temp.page_skus(jsonb_build_object('ids',jsonb_build_array(pg_temp.cat_id(110)),
                                              'terms',jsonb_build_array('pinon'))), 'R78-110',
  'una selección del asistente reemplaza la búsqueda escrita');
select is(pg_temp.page_skus(jsonb_build_object('category_id',pg_temp.cat_id(21))), 'R78-100',
  'la raíz incluye las categorías hijas activas');
select is(pg_temp.page_skus(jsonb_build_object('brand_id',pg_temp.cat_id(31))), 'R78-100',
  'marca de catálogo compartido por nombre');
select is(pg_temp.page_skus(jsonb_build_object('brand_id',pg_temp.cat_id(32))), 'R78-101',
  'marca del taller por id aunque haya cambiado de nombre');
select is(pg_temp.page_skus(jsonb_build_object('brand_id',pg_temp.cat_id(33))), '',
  'una marca de otro taller no resuelve por nombre');

select is(pg_temp.page_skus('{"sort":"priceDesc","page":2,"page_size":2}'), 'R78-103 R78-104',
  'los empates de precio conservan id ascendente al pasar de página');
select is(pg_temp.page_skus('{"sort":"createdAtDesc","page":99,"page_size":2}'), 'R78-114',
  'después de reducirse el catálogo se muestra su última página');
select ok((select (r->>'total')::int=7 and (r->>'page')::int=4 and jsonb_array_length(r->'components')=0
             from (select public.inventory_catalog_page_v1('{"sort":"createdAtDesc","page":99,"page_size":2}') r) x),
  'el contador y el número de página corresponden a la selección y sólo vienen las piezas visibles');
select is((public.inventory_catalog_page_v1('{"page":99,"ids":[]}')->>'page')::int,1,
  'una selección vacía vuelve a la página 1');
select is((public.inventory_catalog_page_v1('{"terms":["pinon"],"page_size":1,"ids_only":true}')->'ids'),
          jsonb_build_array(pg_temp.cat_id(100),pg_temp.cat_id(101),pg_temp.cat_id(104)),
  'marcar todo recibe los ids de todas las páginas en orden y del taller');

select ok((select (r->>'inventory_cost')::numeric=34 and (r->>'low_stock')::int=2
             and (r->>'out_of_stock')::int=2 and (r->>'published')::int=7
             from (select public.inventory_catalog_page_v1('{"page_size":1}') r) x),
  'totales de toda la selección. El costo suma las piezas físicas incluso si el saldo es negativo');
select ok((select (r->>'inventory_cost')::numeric=22 and (r->>'low_stock')::int=1
             and (r->>'out_of_stock')::int=0 and (r#>>'{rows,0,effective_qty}')::int=1
             and jsonb_array_length(r->'components')=2 and (select sum((v->>'quantity_in_set')::int)
               from jsonb_array_elements(r->'components') v)=3
             from (select public.inventory_catalog_page_v1('{"terms":["juego"]}') r) x),
  'sólo las dos piezas propias aportan stock. La inactiva también cuenta y su cantidad implícita es uno');
select is(pg_temp.page_skus('{"stock":"lowStock","sort":"stockAsc"}'), 'R78-100 R78-110',
  'el filtro toma el stock del juego, no el de cada pieza ni el del padre');
select is(pg_temp.page_skus('{"stock":"outOfStock","sort":"createdAtAsc"}'), 'R78-101 R78-113 R78-114',
  'incluye juegos sin piezas, saldos negativos y ceros, excluye consumibles');
select ok((select (r->>'total')::int=2 and (r->>'missing_profile')::int=1
             and (r->>'published')::int=1 and (r->>'inventory_cost')::numeric=0
             and (r->>'services_total')::int=3 and (r->>'services_missing')::int=2
             from (select public.inventory_catalog_page_v1('{"services":true,"merchant":true,"stock":"inStock"}') r) x),
  'servicios separa el contador global del filtrado y sólo reconoce perfiles activos');

select pg_temp.cat_session(12);
select is(pg_temp.page_skus('{}'), 'R78-200', 'al cambiar la sesión del taller cambia el resultado');
select is((public.inventory_catalog_page_v1()->>'services_total')::int,0,
  'los conteos de servicios tampoco pasan de un taller a otro');
reset role;
select * from finish();
rollback;
