-- 20261219067000. Equivalencia v9 ↔ v10 sobre todo el vocabulario compartido y local.
-- Los talleres y los productos son sintéticos. Todo se deshace al finalizar.
begin;
select no_plan();
set local statement_timeout = '10min';

-- JSONB compara los objetos completos y conserva el orden de cada arreglo.
-- Incluye entityId, posición, todos los campos por fila, agregados, hasMore,
-- inventoryCoverage y tubeFit. Sólo se omite asOf en la raíz de la respuesta.
create function pg_temp.same_search(
  q text, request text default null, availability text default 'any',
  category text default null, technical jsonb default '[]', operational jsonb default '[]',
  sort_key text default 'relevance', direction text default 'desc',
  page_size int default 10, selection text default 'all_matches', expected_stock jsonb default null
) returns text language plpgsql as $$
declare
  ref jsonb;
  got jsonb;
  label text := format('«%s» %s', coalesce(q,'∅'), concat_ws(' · ', request, category, availability,
    sort_key || ' ' || direction, selection || ' ' || page_size,
    nullif(technical, '[]'::jsonb), nullif(operational, '[]'::jsonb)));
  observed_stock jsonb;
  differing text;
  pos int;
begin
  set local role authenticated;
  ref := public.assistant_search_inventory_v9(q, category, availability, technical, operational,
    sort_key, direction, page_size, selection, request) - 'asOf';
  got := public.assistant_search_inventory_v10(q, category, availability, technical, operational,
    sort_key, direction, page_size, selection, request) - 'asOf';
  reset role;

  if ref is null or got is null or jsonb_typeof(ref->'items') is distinct from 'array' then
    return ok(false, label || ' · respuesta incompleta');
  end if;
  -- En las pruebas de disponibilidad hay una referencia independiente.
  -- Si ambas versiones quedan vacías por error, la coincidencia sola no basta.
  if expected_stock is not null then
    select coalesce(jsonb_object_agg(i->>'sku', i->'stock'), '{}') into observed_stock
      from jsonb_array_elements(ref->'items') i;
    if observed_stock <> expected_stock
       or jsonb_array_length(ref->'items') <> (select count(*) from jsonb_object_keys(expected_stock)) then
      return ok(false, format('%s · stock v9 %s, esperado %s', label, observed_stock, expected_stock));
    end if;
  end if;
  if ref = got then
    return ok(true, label);
  end if;

  -- Diagnóstico acotado. La comparación de arriba cubre el JSON entero.
  select string_agg(k, ', ' order by k) into differing
    from jsonb_object_keys(ref || got) as keys(k) where ref->k is distinct from got->k;
  if ref->'items' is distinct from got->'items' then
    select i into pos
      from generate_series(0, greatest(jsonb_array_length(ref->'items'),
                                       jsonb_array_length(got->'items')) - 1) as positions(i)
     where ref->'items'->i is distinct from got->'items'->i
     order by i limit 1;
    differing := differing || format(' · fila %s · sku v9=%s v10=%s', pos+1,
      ref->'items'->pos->>'sku', got->'items'->pos->>'sku');
  end if;
  return ok(false, label || ' · diferencias en ' || differing);
end;
$$;

-- Disponibilidad. La pieza 104, inactiva para la venta, limita el conjunto.
-- Una categoría vacía con plantilla y otra con plantilla explícita en una pieza
-- alcanzan la misma familia. Sólo la segunda incluye además su rama comercial.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.stock_id(n integer) returns uuid language sql immutable as $$
  select ('ea670000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.stock_id(1), 'Prueba de disponibilidad', 'stock@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.stock_id(2), 'authenticated', 'authenticated', 'inventory@example.invalid',
        '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id=pg_temp.stock_id(2);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.stock_id(2), pg_temp.stock_id(1), 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active)
select pg_temp.stock_id(n), pg_temp.stock_id(1), label,
       case when n=25 then 'Central / ' || label else label end,
       case when n=25 then pg_temp.stock_id(22) end, (n=25)::int, true
  from (values (21,'Superior'), (22,'Central'), (23,'Otros'), (24,'Auxiliar'), (25,'Local')) c(n,label);
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values (pg_temp.stock_id(51), pg_temp.stock_id(1), 'demo_spoke', 'Rayo de prueba', 'spoke', '{}');
insert into public.category_tech_mappings (tenant_id, category_id, technical_family, template_id, status)
select pg_temp.stock_id(1), pg_temp.stock_id(n), 'spoke', pg_temp.stock_id(51), 'active'
  from unnest(array[21,24]) n;
insert into public.products (id, tenant_id, name, sku, category_id, category_name, spec_template_id,
  price, cost, product_type, is_service, purchase_treatment, track_stock, inventory_qty,
  stock_quantity, min_stock_level, is_active, is_set)
select pg_temp.stock_id(n), c.tenant_id, label, 'S-'||n, c.id, c.name,
       case when n in (101,102,103) then pg_temp.stock_id(51) end,
       1000, 400, 'product', false, 'inventory', true, units, units, 2, n<>104, n in (105,106)
  from (values (101,22,'Pieza compartida',21), (102,22,'Pieza comprometida',6),
               (103,23,'Repuesto plateado de perfil fino con acabado brillante para ajuste lateral de precisión en banco portátil',5),
               (104,23,'Componente retirado',11), (105,23,'Conjunto doble',0),
               (106,23,'Conjunto simple',13), (107,24,'Pieza con reserva vencida',4),
               (108,22,'Pieza genérica',2), (109,25,'Pieza de subcategoría',1)) p(n,cat,label,units)
  join public.product_categories c on c.id=pg_temp.stock_id(cat);
insert into public.product_set_components
  (tenant_id, set_product_id, component_product_id, quantity_in_set, component_label, component_position)
select pg_temp.stock_id(1), pg_temp.stock_id(kit), pg_temp.stock_id(piece), qty, 'Pieza '||piece, pos
  from (values (105,101,2,1), (105,104,3,2), (106,102,1,1)) parts(kit,piece,qty,pos);
insert into public.online_order_inventory_reservations
  (tenant_id, order_id, order_item_id, product_id, quantity, reserved_at, expires_at, state)
select pg_temp.stock_id(1), pg_temp.stock_id(n+200), pg_temp.stock_id(n+300), pg_temp.stock_id(piece),
       qty, now()-interval '2 hours', now()+hours*interval '1 hour', 'active'
  from (values (1,101,4,1), (2,101,8,-1), (3,104,1,1), (4,107,4,-1)) r(n,piece,qty,hours);
insert into public.workshop_inventory_commitments
  (tenant_id, supply_need_id, source_product_id, product_id, quantity, state, released_at, release_reason)
select pg_temp.stock_id(1), pg_temp.stock_id(n+400), pg_temp.stock_id(piece), pg_temp.stock_id(piece),
       qty, state, case when state='released' then now() end,
       case when state='released' then 'Liberación de prueba' end
  from (values (1,101,3,'active'), (2,102,6,'active'), (3,103,2,'active'), (4,104,2,'active'),
               (5,101,5,'released')) orders(n,piece,qty,state);
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.stock_id(2), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.stock_id(2)::text, true);

-- S-101 conserva 21 - 4 - 3. S-105 admite min(14 / 2, (11 - 1 - 2) / 3) conjuntos enteros.
select pg_temp.same_search('s-101', expected_stock=>'{"S-101":14}');
select pg_temp.same_search('S-107', expected_stock=>'{"S-107":4}');
select pg_temp.same_search('S-105', availability=>'in_stock', expected_stock=>'{"S-105":2}');
select pg_temp.same_search('S-104', expected_stock=>'{}');
select pg_temp.same_search(null, availability=>'out_of_stock', expected_stock=>'{"S-102":0,"S-106":0}');
select pg_temp.same_search(null, availability=>'in_stock',
  expected_stock=>'{"S-101":14,"S-103":3,"S-105":2,"S-107":4,"S-108":2,"S-109":1}');
select pg_temp.same_search(null, availability=>'low_stock', expected_stock=>'{"S-105":2,"S-108":2,"S-109":1}');
select pg_temp.same_search(null, category=>'Superior', expected_stock=>'{"S-101":14,"S-102":0,"S-103":3,"S-107":4}');
select pg_temp.same_search(null, category=>'Central', expected_stock=>'{"S-101":14,"S-102":0,"S-108":2}');
-- El código exacto evita que la categoría sola se interprete como frase.
-- Superior aporta la plantilla por mapeo. Central la recibe de S-101.
-- Ambos alcanzan S-103 (plantilla explícita) y S-107 (heredada de Auxiliar).
select pg_temp.same_search('S-103', category=>c, expected_stock=>'{"S-103":3}')
  from unnest(array['Superior','Central']) c;
select pg_temp.same_search('S-107', category=>c, expected_stock=>'{"S-107":4}')
  from unnest(array['Superior','Central']) c;
select pg_temp.same_search('S-109', category=>c, expected_stock=>'{"S-109":1}')
  from unnest(array['Central','Central / Local']) c;
select pg_temp.same_search('S-109', category=>'Superior', expected_stock=>'{}');
select pg_temp.same_search('S-103', category=>'Central / Local', expected_stock=>'{}');
select pg_temp.same_search('repuesto plateado de perfil fino con acabado brillante para ajuste lateral de precisión en banco portátil',
  expected_stock=>'{"S-103":3}');

-- Nombres y servicios que la familia debe conservar. Incluye una plantilla
-- ajena, una medida contradictoria, agotados, un inactivo y otro taller.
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
update public.products set barcode='9900000000091' where id=pg_temp.name_id(101);
set local session_replication_role=origin;

select is((select count(*)::int from public.products where id in (pg_temp.name_id(101),pg_temp.name_id(104))
  and spec_template_id is not null),2,'existen ambas plantillas, incluida la asignación equivocada');
select is((select count(*)::int from public.spec_facts where tenant_id=pg_temp.name_id(1)),3,'las medidas están cargadas');
select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.name_id(11),'role','authenticated')::text,true);
select set_config('request.jwt.claim.sub',pg_temp.name_id(11)::text,true);

select pg_temp.same_search(q, req, 'in_stock')
  from (values ('motor 68',null),('motor 68mm',null),('motor de 68 hay?',null),
               ('motor','¿Motor de 68 hay?'),('68','¿Motor de 68 hay?'),
               ('68mm','¿Tienen motor de 68 mm?'),('motor sellado 68',null)) prompts(q,req);
select pg_temp.same_search(q)
  from unnest(array['motor','motor 68','Mantención full','mantencion full',
    '¿Cuánto vale una mantención full?','disco 160','N-112','N-110','9900000000091']) as words(q);
select pg_temp.same_search('motor 68', category=>'Herramientas');
select pg_temp.same_search('motor 68', operational=>'[{"field":"stock","operator":"gt","values":[20]}]');
select pg_temp.same_search('motor 68', availability=>'out_of_stock');
select pg_temp.same_search('mantención full', availability=>'in_stock');
select pg_temp.same_search('llave', page_size=>2);
select pg_temp.same_search('llave', sort_key=>key, direction=>dir, page_size=>3, selection=>'top_n')
  from unnest(array['name','stock','minimum_stock','price','margin','sold_recently']) as fields(key)
 cross join unnest(array['asc','desc']) as directions(dir);

-- Fichas propias, palabras del taller y ajenas, diámetros, largos, opciones,
-- rangos, productos agotados y páginas con coincidencias aún disponibles.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.part_id(n integer) returns uuid language sql immutable as $$
  select ('ea650000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.part_id(1), 'Prueba A', 'parts-a@example.invalid', 'America/Santiago', true),
  (pg_temp.part_id(2), 'Prueba B', 'parts-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.part_id(11), 'authenticated', 'authenticated', 'parts-staff@example.invalid',
   '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.part_id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.part_id(11), pg_temp.part_id(1), 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.catalog_search_terms (tenant_id, concept, kind, label, terms, phrases) values
  (pg_temp.part_id(1), 'disco', 'part', 'Disco de freno', array['platoide'], '{}'),
  (pg_temp.part_id(2), 'disco', 'part', 'Disco de freno', array['orbital'], '{}');

insert into public.product_categories (id, tenant_id, name, full_path, level, is_active)
select pg_temp.part_id(n), pg_temp.part_id(case when n=26 then 2 else 1 end), label, label, 0, true
from (values (21,'Discos de freno'), (22,'Rayos'), (23,'Manubrios'),
             (24,'Cadenas'), (25,'Adaptadores'), (26,'Discos de freno'), (27,'Cámaras')) c(n,label);
insert into public.spec_definitions (id, tenant_id, key, label, data_type, unit, allowed_values,
    is_filterable, is_customer_visible) values
  (pg_temp.part_id(31), pg_temp.part_id(1), 'rotor_diameter_mm_value', 'Diámetro del rotor',
    'number', 'mm', '[]', true, true),
  (pg_temp.part_id(32), pg_temp.part_id(1), 'spoke_length_mm', 'Largo de Rayo (mm)',
    'number', 'mm', '[]', true, true),
  (pg_temp.part_id(33), pg_temp.part_id(1), 'bar_clamp_diameter_mm', 'Diámetro de abrazadera',
    'number', 'mm', '[]', true, true),
  (pg_temp.part_id(34), pg_temp.part_id(1), 'chain_speeds', 'Velocidades cadena',
    'multi_select', null, '["10","11","12"]', true, true);
insert into public.spec_definition_values (id, tenant_id, spec_definition_id, code, label, sort_order, is_active)
select pg_temp.part_id(n+30), pg_temp.part_id(1), pg_temp.part_id(34),
       'v_' || n, n::text, n, true from generate_series(10,12) n;
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
select pg_temp.part_id(n), pg_temp.part_id(1), 'demo_' || family, label, family, '{}'
from (values (51,'rotor','Disco de freno'),(52,'spoke','Rayo'),
             (53,'handlebar','Manubrio'),(54,'chain','Cadena'),
             (55,'brake_adapter','Adaptador')) t(n,family,label);
insert into public.spec_template_fields (template_id, spec_definition_id, section_key, sort_order, store_highlight)
select pg_temp.part_id(n+20), pg_temp.part_id(n), 'measurement', 1, 1
  from generate_series(31,34) n;

insert into public.products (id, tenant_id, name, sku, category_id, category_name,
  spec_template_id, price, cost, product_type, is_service, purchase_treatment,
  track_stock, inventory_qty, stock_quantity, min_stock_level, is_active, is_set)
select pg_temp.part_id(p.n), c.tenant_id, p.label, 'DEMO-' || p.n, c.id, c.name,
       case when p.category_no < 26 then pg_temp.part_id(p.category_no + 30) end,
       1000, 500, 'product', false, 'inventory', p.n <> 113, p.units, p.units, 1, p.n <> 108, false
  from (values
    (101, 21, 'Disco sólido',                      9),
    (102, 21, 'Disco freno liviano 160MM',          7),
    (103, 21, 'Disco flotante',                    0),
    (104, 21, 'Disco de freno 160 mm',             13),
    (105, 21, 'Disco sin medida',                  17),
    (106, 25, 'Adaptador para disco 160 mm',       19),
    (107, 26, 'Disco 160 mm de otro taller',       23),
    (108, 21, 'Disco 160 mm inactivo',             29),
    (109, 22, 'Rayo 160 mm',                       31),
    (110, 22, 'Rayo recto',                        37),
    (111, 22, 'Rayo 264 mm',                       41),
    (112, 23, 'Manubrio plano',                    43),
    (113, 23, 'Manubrio curvo',                    47),
    (114, 24, 'Cadena reforzada',                  53),
    (115, 24, 'Cadena 11v de otra velocidad',      59),
    (116, 27, 'Cámara 700 x 25/38C Presta',        61)
  ) p(n, category_no, label, units)
  join public.product_categories c on c.id = pg_temp.part_id(p.category_no);
-- La 104 contradice el rótulo. La 114 sirve para dos velocidades.
insert into public.spec_facts (id, tenant_id, subject_type, subject_id, spec_definition_id,
  value_number, source, confirmed)
select pg_temp.part_id(n+200), pg_temp.part_id(1), 'product', pg_temp.part_id(n),
       pg_temp.part_id(field_no), measure, 'catalog', true
  from (values (101,31,160), (103,31,160), (104,31,180),
               (109,32,160), (110,32,264), (112,33,31.8), (113,33,35),
               (114,34,null), (115,34,null)) f(n,field_no,measure);
insert into public.spec_fact_values (fact_id, value_id, position) values
  (pg_temp.part_id(314), pg_temp.part_id(40), 0),
  (pg_temp.part_id(314), pg_temp.part_id(41), 1),
  (pg_temp.part_id(315), pg_temp.part_id(42), 0);
set local session_replication_role = origin;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.part_id(11), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.part_id(11)::text, true);

select pg_temp.same_search(q, req, 'in_stock')
  from (values ('¿Hay rotores de 160?',null), ('¿Tienen dos discos de 160 mm?',null),
    ('¿Tienen 2 rotores de 160?',null), ('rotores','¿Hay rotores de 160?'),
    ('disco','Rotores de 160 y radios de 264'), ('160','¿Tienen rotores de 160?'),
    ('rotor 160 mm',null),('disco de freno 160mm',null),('platoide 160',null)) prompts(q,req);
select pg_temp.same_search(q)
  from unnest(array['orbital 160','rotores 160','rotores 180','radios 264','rayo 264 mm',
    'manillar de 31,8 mm','manubrio 31.8','chain 11v','cadena de 11 velocidades','rotores',
    'DEMO-110','demo-110','disco Z9 160','rotores 160 o 180','palabrainexistente',
    'cámara 28-622','DEMO']) as words(q);
select pg_temp.same_search('rotores 160', availability=>a, page_size=>1, selection=>m)
  from unnest(array['any','in_stock','out_of_stock','low_stock']) as filters(a)
 cross join unnest(array['all_matches','top_n']) as modes(m);
select pg_temp.same_search('DEMO', availability=>'in_stock');
select pg_temp.same_search('rotores',
  technical=>'[{"field":"rotor_diameter_mm_value","operator":"between","values":[150,170]}]');
select pg_temp.same_search('cadena',
  technical=>'[{"field":"chain_speeds","operator":"eq","values":["11"]}]');
select pg_temp.same_search(null, category=>'Manubrios');
select pg_temp.same_search(null, technical=>'[{"field":"spoke_length_mm","operator":"eq","values":[264]}]');

-- Repetir sobre las plantillas compartidas. Agregan campos de la misma
-- unidad, fijaciones con un número y otras piezas con palabras en común.
set local session_replication_role = replica;
update public.products p set spec_template_id=t.id
  from public.spec_templates fixture join public.spec_templates t
    on t.technical_family=fixture.technical_family and t.tenant_id is null and t.is_active
 where p.tenant_id=pg_temp.part_id(1) and p.spec_template_id=fixture.id
   and fixture.tenant_id=pg_temp.part_id(1);
update public.spec_facts f set spec_definition_id=d.id
  from public.spec_definitions fixture join public.spec_definitions d on d.key=fixture.key and d.tenant_id is null
 where fixture.tenant_id=pg_temp.part_id(1) and f.spec_definition_id=fixture.id and f.tenant_id=pg_temp.part_id(1);
update public.spec_fact_values fv set value_id=v.id
  from public.spec_definition_values fixture join public.spec_definition_values v
    on v.label=fixture.label and v.tenant_id is null
  join public.spec_definitions d on d.id=v.spec_definition_id and d.key='chain_speeds'
 where fixture.tenant_id=pg_temp.part_id(1) and fixture.id=fv.value_id;
set local session_replication_role = origin;
select pg_temp.same_search(q)
  from unnest(array['rotores de 160','radios 264','manillar 31,8 mm','chain 11v',
                    'rotores 160 6 pernos','poste de asiento de 27,2']) as words(q);

-- Intervalos por diámetro, válvulas, reservas, agotados y medidas sin confirmar.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.tube_id(n integer) returns uuid language sql immutable as $$
  select ('ea630000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.tube_id(1), 'Prueba A', 'tube-a@example.invalid', 'America/Santiago', true),
  (pg_temp.tube_id(2), 'Prueba B', 'tube-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.tube_id(11), 'authenticated', 'authenticated', 'tube-staff@example.invalid',
   '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.tube_id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.tube_id(11), pg_temp.tube_id(1), 'admin', '{}', true);

-- Montar sólo lo que leen la búsqueda y el cálculo de disponibilidad.
set local session_replication_role = replica;
insert into public.product_categories (id, tenant_id, name, full_path, level, is_active) values
  (pg_temp.tube_id(21), pg_temp.tube_id(1), 'Cámaras', 'Cámaras', 0, true),
  (pg_temp.tube_id(22), pg_temp.tube_id(1), 'Neumáticos', 'Neumáticos', 0, true),
  (pg_temp.tube_id(23), pg_temp.tube_id(2), 'Cámaras', 'Cámaras', 0, true);

insert into public.spec_definitions (id, tenant_id, key, label, data_type, unit, allowed_values,
  is_filterable, is_customer_visible) values
  (pg_temp.tube_id(31), pg_temp.tube_id(1), 'tube_fit_rows', 'Medidas', 'json', 'mm', '[]', false, true),
  (pg_temp.tube_id(32), pg_temp.tube_id(1), 'valve_standard', 'Válvula', 'single_select', null,
   '["Francesa (Presta)","Auto (Schrader / americana)"]', true, true),
  (pg_temp.tube_id(33), pg_temp.tube_id(1), 'valve_length_mm_value', 'Largo', 'number', 'mm', '[]', true, true),
  (pg_temp.tube_id(34), pg_temp.tube_id(1), 'test_tube_material', 'Material', 'single_select', null,
   '["Butilo"]', true, true);
insert into public.spec_definition_values (id, tenant_id, spec_definition_id, code, label, sort_order, is_active) values
  (pg_temp.tube_id(41), pg_temp.tube_id(1), pg_temp.tube_id(32), 'option_x', 'Francesa (Presta)', 1, true),
  (pg_temp.tube_id(42), pg_temp.tube_id(1), pg_temp.tube_id(32), 'option_y', 'Auto (Schrader / americana)', 2, true),
  (pg_temp.tube_id(43), pg_temp.tube_id(1), pg_temp.tube_id(34), 'option_z', 'Butilo', 1, true);
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values (pg_temp.tube_id(51), pg_temp.tube_id(1), 'tube_size_test', 'Cámara', 'tube', '{}');
insert into public.spec_template_fields (template_id, spec_definition_id, section_key, sort_order)
select pg_temp.tube_id(51), pg_temp.tube_id(n), 'measurement', n
  from generate_series(31, 34) n;

insert into public.products (id, tenant_id, name, sku, category_id, category_name,
  spec_template_id, price, cost, product_type, is_service, purchase_treatment,
  track_stock, inventory_qty, stock_quantity, min_stock_level, is_active, is_set)
select pg_temp.tube_id(p.n), c.tenant_id, p.label, 'TUBE-' || p.n, c.id, c.name,
       case when p.has_sheet then pg_temp.tube_id(51) end, 1000, 500, 'product', false,
       'inventory', p.n <> 113, p.units, p.units, 1, p.n <> 112, false
  from (values
    (101, 21, 'Cámara lisa',                                  11, true),
    (102, 21, 'CÁMARA 700 X 28/38C V/AUTO 48MM',                7, false),
    (103, 21, 'Cámara 700x25/38 válvula francesa 48',          13, false),
    (104, 21, 'Cámara 700x28C Presta 60 mm',                    0, false),
    (105, 21, 'Cámara 28-622 Schrader 40 mm',                  -7, false),
    (106, 21, 'Cámara sin medida',                            17, false),
    (107, 21, 'Cámara 700x28 con ficha que la contradice',     19, true),
    (108, 21, 'Cámara para dos aros',                         23, true),
    (109, 21, 'Cámara 700x28 francesa 48mm',                  31, true),
    (110, 22, 'Neumático 700x28C',                            37, false),
    (111, 23, 'Cámara 700x28 de otro taller',                 41, false),
    (112, 21, 'Cámara 700x28 inactiva',                       43, false),
    (113, 21, 'Cámara sin control de existencias',              0, false)
  ) p(n, category_no, label, units, has_sheet)
  join public.product_categories c on c.id = pg_temp.tube_id(p.category_no);

insert into public.online_order_inventory_reservations (
  tenant_id, order_id, order_item_id, product_id, quantity, state, expires_at)
values (pg_temp.tube_id(1), pg_temp.tube_id(201), pg_temp.tube_id(202), pg_temp.tube_id(101),
        5, 'active', now() + interval '1 hour');

-- Las fichas guardan un intervalo por diámetro. La 108 tiene el ancho en
-- una fila y el diámetro en otra. Ni siquiera juntas prueban el calce.
insert into public.spec_facts (tenant_id, subject_type, subject_id, spec_definition_id,
  value_json, source, confirmed)
select pg_temp.tube_id(1), 'product', pg_temp.tube_id(n), pg_temp.tube_id(31),
       jsonb_build_object('schema_version', 1, 'rows', jsonb_agg(jsonb_build_object(
         'id', 'bsd-' || bsd, 'values', jsonb_build_object('bead_seat_diameter_mm', bsd::text,
           'width_min_mm', lo::text, 'width_max_mm', hi::text)) order by bsd)),
       'supplier_text', false
  from (values (101,622,25,40), (107,622,32,42), (108,584,25,32), (108,622,38,45),
               (109,622,22,28)) measures(n,bsd,lo,hi)
 group by n;
insert into public.spec_facts (id, tenant_id, subject_type, subject_id, spec_definition_id,
  value_number, source, confirmed)
select pg_temp.tube_id(fact), pg_temp.tube_id(1), 'product', pg_temp.tube_id(n),
       pg_temp.tube_id(def), length_mm, 'catalog', true
  from (values (301,101,32,null), (302,101,33,48), (303,109,32,null), (304,109,33,60), (305,101,34,null))
       facts(fact,n,def,length_mm);
insert into public.spec_fact_values (fact_id, value_id, position) values
  (pg_temp.tube_id(301), pg_temp.tube_id(41), 0),
  (pg_temp.tube_id(303), pg_temp.tube_id(42), 0),
  (pg_temp.tube_id(305), pg_temp.tube_id(43), 0);
set local session_replication_role = origin;

select is(public.inventory_available_quantity_v1(pg_temp.tube_id(1), pg_temp.tube_id(101)),
  6, 'la referencia del taller descuenta las piezas comprometidas');
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.tube_id(11), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.tube_id(11)::text, true);

select pg_temp.same_search(q, req, 'in_stock', cat)
  from (values ('700x28','¿Tenemos cámara para 700x28?',null),
    ('cámara','¿Nos quedan cámaras para 28-622?',null),
    ('¿Qué cámara va para un neumático 700x28?',null,null),
    ('¿Hay cámaras disponibles en 700 x 28?',null,null),
    ('700x28mm',null,null), ('700x28',null,'Cámaras'),
    ('¿Tenemos cámara para 700x28?',null,null), ('CÁMARAS 700 X 28C',null,null),
    ('cámara 700C × 28',null,null), ('camara para 28-622',null,null)) prompts(q,req,cat);
select pg_temp.same_search(q)
  from unnest(array['cámara 700x28','cámara 700 x 28/38C','cámara 700x28 Presta de 48 mm',
    'camara 28-622 valvula auto 60mm','camara 700x28 schrader 48 mm','camara 700x28 V/A 48',
    'cámara de butilo para 700x28','cámara lisa 700x28','camara 28-584','camara 700x54',
    'neumático 700x28','eje 12x142','TUBE-101','ABC-28-622','cámara 26','cámara 26 × 1,95',
    'cámara 26 × 1⅜','cámara 26 × 1 3/8']) as words(q);
select pg_temp.same_search('700x28','¿Tienen cámara 700 x 28 V/F 48 mm?');
select pg_temp.same_search('camara 700x28', availability=>'out_of_stock');
select pg_temp.same_search('cámara 700x28', page_size=>1);
select pg_temp.same_search('cadena 11v','Cámara 700x28 y cadena 11v');
select pg_temp.same_search('700x28','¿Tienen neumáticos 700x28?');
select pg_temp.same_search('camara 28-584','Cámara 700x28 auto y cámara 28-584');

-- Barrido del diccionario completo, nombres de categorías y servicios activos.
-- Cada término se prueba con una pieza mal clasificada y un servicio sin ficha.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.sample_id(n integer) returns uuid language sql immutable as $$
  select ('ea660000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (pg_temp.sample_id(1), 'Prueba de nombres', 'vocab@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.sample_id(2), 'authenticated', 'authenticated', 'words@example.invalid',
   '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id=pg_temp.sample_id(2);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values (pg_temp.sample_id(2), pg_temp.sample_id(1), 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.catalog_search_terms (tenant_id, concept, kind, label, terms, phrases)
values (pg_temp.sample_id(1), 'demo', 'part', 'Pieza local', array['muestrita'], array['pieza local']);
insert into public.product_categories (id, tenant_id, name, full_path, level, is_active)
select pg_temp.sample_id(n), pg_temp.sample_id(1), label, label, 0, true
  from (values (10,'Transmisión'), (11,'Mantenciones'), (12,'Armado')) c(n,label);
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values (pg_temp.sample_id(20), pg_temp.sample_id(1), 'demo_other', 'Otra pieza', 'other', '{}');
insert into public.products (id, tenant_id, name, sku, category_id, category_name,
  spec_template_id, price, cost, product_type, is_service, purchase_treatment,
  track_stock, inventory_qty, stock_quantity, min_stock_level, is_active, is_set)
select pg_temp.sample_id(n), c.tenant_id, label, 'VOC-'||n, c.id, c.name,
       case when n=31 then pg_temp.sample_id(20) end, 1200, 0,
       case when service then 'service' else 'product' end, service, 'inventory',
       not service, units, units, 0, true, false
  from (values (31,10,'Pieza',false,1), (32,11,'Servicio',true,0),
               (33,11,'Mantención full',true,0), (34,11,'Mantención de motor',true,0),
               (35,12,'Armado de bicicleta',true,0), (36,12,'Centrado de rueda',true,0)
       ) fixture(n,category_no,label,service,units)
  join public.product_categories c on c.id=pg_temp.sample_id(category_no);

-- Se congela la lista antes de cambiar los dos rótulos de prueba. Cada
-- ampliación del diccionario entra en el recorrido sin editar este archivo.
create temporary table vocabulary on commit drop as
  select unnest(v.terms || v.phrases || v.broader) as term
    from public.catalog_search_terms v
   where v.tenant_id is null or v.tenant_id=pg_temp.sample_id(1)
  union
  select name from public.product_categories where tenant_id=pg_temp.sample_id(1) and is_active
  union
  select name from public.products where tenant_id=pg_temp.sample_id(1) and is_service and is_active;

select ok(exists (select from public.catalog_search_terms where tenant_id is null and kind='part'),
          'la prueba tiene el vocabulario compartido de piezas');
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.sample_id(2), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.sample_id(2)::text, true);

create function pg_temp.compare_word(q text) returns text language plpgsql as $$
begin
  update public.products
     set name=case when is_service then 'Revisión de ' else 'Repuesto ' end || q
   where tenant_id=pg_temp.sample_id(1) and id in (pg_temp.sample_id(31),pg_temp.sample_id(32));
  return pg_temp.same_search(q);
end;
$$;

select pg_temp.compare_word(term) from vocabulary order by term;
set local session_replication_role = origin;
select * from finish();
rollback;
