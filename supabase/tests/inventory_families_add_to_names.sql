-- 20261219066000. Datos sintéticos. La selección se amplía antes del límite.
begin;
select no_plan();
select set_config('request.jwt.claims','{}',true);
select set_config('request.jwt.claim.sub','',true);
create function pg_temp.name_id(n integer) returns uuid language sql immutable as $$
  select ('cf660000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
insert into public.tenants (id,shop_name,owner_email,timezone,is_active)
select pg_temp.name_id(n),'Prueba de catálogo','name-'||n||'@example.invalid','America/Santiago',true
  from generate_series(1,2) n;
insert into auth.users (id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values (pg_temp.name_id(11),'authenticated','authenticated','names@example.invalid','',now(),'{}','{}',now(),now());
delete from public.user_profiles where user_id=pg_temp.name_id(11);
insert into public.user_profiles (user_id,tenant_id,role,permissions,is_active)
values(pg_temp.name_id(11),pg_temp.name_id(1),'admin','{}',true);

set local session_replication_role=replica;
insert into public.product_categories(id,tenant_id,name,full_path,level,is_active)
select pg_temp.name_id(n),pg_temp.name_id(case when n=25 then 2 else 1 end),label,path,0,true
from (values (21,'Motor','Transmisión / Motores / Motor'),(22,'Herramientas','Herramientas'),
  (23,'Mantenciones','Mantenciones'),(24,'Motores','Transmisión / Motores'),
  (25,'Motor','Motor'),(26,'Discos de freno','Discos de freno')) c(n,label,path);

-- La plantilla compartida tiene una medida destacada que puede ser el largo
-- del eje. El ancho de la caja no se deduce de ese valor.
insert into public.products(id,tenant_id,name,sku,category_id,category_name,spec_template_id,price,cost,
   product_type,is_service,purchase_treatment,track_stock,inventory_qty,stock_quantity,min_stock_level,is_active,is_set)
select pg_temp.name_id(n),c.tenant_id,label,'N-'||n,c.id,c.name,t.id,1000+10*n,100,
  case when service then 'service' else 'product' end,service,'inventory',
  not service,amount,amount,0,n<>112,false
from (values
  (101,'Eje de motor sellado 68 X 117 mm',21,'bottom_bracket',false,11),
  (102,'Motor sellado 117,5x68mm',24,'bottom_bracket',false,13),
  (103,'Motor 68MMM - 127MM',21,'bottom_bracket',false,17),
  (104,'Eje de motor sellado 68/116.5 mm',22,'workshop_tool',false,19),
  (105,'Eje motor 115.5mm - 68mm',22,null,false,23),
  (106,'Motor 73x111',21,'bottom_bracket',false,29),
  (107,'Motor 168X119',21,'bottom_bracket',false,31),
  (108,'Motor 68,5 x 126',21,'bottom_bracket',false,37),
  (109,'Motor AB68',21,'bottom_bracket',false,41),
  (110,'Motor sellado 68x109',25,'bottom_bracket',false,43),
  (111,'Motor 68X128',21,'bottom_bracket',false,0),
  (112,'Motor 68X121',21,'bottom_bracket',false,47),
  (113,'Mantención full ruta',23,null,true,0),
  (114,'Mantención full urbana',22,null,true,0),
  (115,'Mantención de motor',23,null,true,0),
  (116,'Mantención full en otro taller',25,null,true,0),
  (117,'Disco 160 mm',26,'rotor',false,53),
  (118,'Disco liso',26,'rotor',false,59),
  (119,'Disco 160 mm sin ficha',22,'workshop_tool',false,61),
  (120,'Motor sellado 68 x 120 mm',21,'bottom_bracket',false,67)
) p(n,label,cat,family,service,amount)
join public.product_categories c on c.id=pg_temp.name_id(cat)
left join lateral (select id from public.spec_templates where tenant_id is null and technical_family=p.family
  and is_active order by id limit 1) t on true;

insert into public.spec_facts(id,tenant_id,subject_type,subject_id,spec_definition_id,value_number,source,confirmed)
select pg_temp.name_id(n+200),pg_temp.name_id(1),'product',pg_temp.name_id(n),d.id,measure,'catalog',true
from (values (101,'spindle_length_mm',117),(117,'rotor_diameter_mm_value',180),
             (118,'rotor_diameter_mm_value',160)) f(n,key,measure)
join public.spec_definitions d on d.key=f.key and d.tenant_id is null;

-- Más de una página, tanto en la categoría como fuera de ella.
insert into public.products(id,tenant_id,name,sku,category_id,category_name,price,cost,product_type,is_service,
  purchase_treatment,track_stock,inventory_qty,stock_quantity,min_stock_level,is_active,is_set)
select pg_temp.name_id(n),c.tenant_id,'Llave de prueba '||n,'N-'||n,c.id,c.name,n,100,
  'product',false,'inventory',true,1,1,0,true,false from generate_series(201,215) n
join public.product_categories c on c.id=pg_temp.name_id(case when n%2=0 then 22 else 23 end);
set local session_replication_role=origin;

select is((select count(*)::int from public.products where id in (pg_temp.name_id(101),pg_temp.name_id(104))
  and spec_template_id is not null),2,'existen ambas plantillas, incluida la asignación equivocada');
select is((select count(*)::int from public.spec_facts where tenant_id=pg_temp.name_id(1)),3,'las medidas están cargadas');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.name_id(11),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.name_id(11)::text,true);
set local role authenticated;

create function pg_temp.find_names(q text, availability text default 'any', request text default null,
  category text default null, filters jsonb default '[]', page_size int default 10)
returns jsonb language sql as $$
  select public.assistant_search_inventory_v9(q,category,availability,'[]',filters,'relevance','desc',page_size,'all_matches',request)
$$;
create function pg_temp.skus(r jsonb, source text default null) returns text language sql as $$
  select string_agg(right(i->>'sku',3),' ' order by i->>'sku') from jsonb_array_elements(r->'items') i
    where source is null or i->>'technicalMatch'=source
$$;
select is(pg_temp.skus(pg_temp.find_names(q,'in_stock',req),'identity_fallback'),'101 102 103 104 105 120',
  'todos los rótulos del ancho solicitado, incluso fuera de la familia con '||q)
from (values ('motor 68',null),('motor 68mm',null),('motor de 68 hay?',null),
             ('motor','¿Motor de 68 hay?'),('68','¿Motor de 68 hay?'),
             ('68mm','¿Tienen motor de 68 mm?'),('motor de 68 mm',null)) measures(q,req);
select is(pg_temp.skus(pg_temp.find_names('motor sellado 68','in_stock')),'101 102 104 120',
  'un calificativo adicional se respeta también al recuperar por nombre');
select is(pg_temp.skus(pg_temp.find_names('motor 68','any',null,'Herramientas')),'104 105',
  'la categoría explícita sí se conserva');
select is(pg_temp.skus(pg_temp.find_names('motor 68','any',null,null,
  '[{"field":"stock","operator":"gt","values":[20]}]')),'105 120',
  'se aplican las mismas comparaciones de stock a las dos fuentes');
select is(pg_temp.skus(pg_temp.find_names('motor 68','out_of_stock')),'111',
  'no se muestran agotados cuando se piden disponibles ni al revés');

select is(pg_temp.skus(pg_temp.find_names(q),'identity_fallback'),'113 114',
  'dos servicios por nombre incluso sin ficha y fuera de la rama con '||q)
from (values ('mantencion full'), ('Mantención full'),('¿Cuánto vale una mantención full?')) prices(q);
select is((select array_agg((i->>'price')::numeric order by i->>'sku') from jsonb_array_elements(
    pg_temp.find_names('mantencion full')->'items') i where i->>'availability'='not_tracked'),
  array[2130,2140]::numeric[], 'se entrega el precio de cada servicio sin exigirle control de stock');
select is(pg_temp.find_names('mantención full','in_stock')->>'resultCount','0',
  'sin control de stock no se convierte en existencias');
select is(pg_temp.skus(pg_temp.find_names('disco 160','in_stock')),'118 119',
  'la ficha contradictoria vence, el modelo sin medida en el nombre suma y la plantilla ajena no resta');
select is(pg_temp.skus(pg_temp.find_names('disco 160'),'product_spec'),'118','manda la ficha que sí demuestra la medida');

select ok(r#>>'{items,0,matchedCount}'='15' and r#>>'{inventoryCoverage,inStock}'='15'
  and r#>>'{inventoryCoverage,omittedInStock}'='13' and r#>>'{items,0,totalStock}'='15'
  and r->>'hasMore'='true' and r#>>'{inventoryCoverage,nameOnly}'='15',
  'sin duplicar ni perder lo que excede la primera página de la RPC anterior')
from (select pg_temp.find_names('llave','any',null,null,'[]',2) r) page;

select ok(not has_function_privilege('authenticated',
 'assistant_runtime.inventory_name_hits_internal_v1(text,text,text,jsonb,jsonb,text,text,integer,text)','execute'),
 'sólo la RPC puede usar la selección interna');
select * from finish();
rollback;
