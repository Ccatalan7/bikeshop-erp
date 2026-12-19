-- 20261219065000. Todos los datos son sintéticos. Las palabras del cliente
-- y la medida solicitada pueden faltar por completo en el nombre del producto.
begin;
select no_plan();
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
-- El mismo vocabulario en una copia con y sin las palabras compartidas.
-- Los dos talleres agregaron nombres distintos a la misma pieza.
insert into public.catalog_search_terms (tenant_id, concept, kind, label, terms, phrases) values
  (null, 'disco', 'part', 'Disco de freno', array['disco','discos','rotor','rotores'],
    array['disco de freno','discos de freno']),
  (null, 'rayo', 'part', 'Rayo', array['rayo','rayos','radio','radios'], '{}'),
  (null, 'manubrio', 'part', 'Manubrio', array['manubrio','manubrios','manillar','manillares'], '{}'),
  (null, 'cadena', 'part', 'Cadena', array['cadena','cadenas','chain','chains'], '{}'),
  (pg_temp.part_id(1), 'disco', 'part', 'Disco de freno', array['platoide'], '{}'),
  (pg_temp.part_id(2), 'disco', 'part', 'Disco de freno', array['orbital'], '{}')
on conflict do nothing;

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
set local role authenticated;

create function pg_temp.find_parts(q text, request text default null, available text default 'any',
                                   page_size integer default 10, mode text default 'all_matches')
returns jsonb language sql as $$
  select public.assistant_search_inventory_v9(q,null,available,'[]','[]',
    'relevance','desc',page_size,mode,request)
$$;
create function pg_temp.part_codes(result jsonb, evidence text default null)
returns text language sql as $$
  select coalesce(string_agg(right(item->>'sku',3), ' ' order by item->>'sku'),'')
    from jsonb_array_elements(result->'items') item
   where evidence is null or item->>'technicalMatch'=evidence
$$;

select is(pg_temp.part_codes(pg_temp.find_parts(q, request, 'in_stock')), '101 102',
    'mismos discos disponibles con ' || q || coalesce(' en ' || request,''))
  from (values
    ('¿Hay rotores de 160?', null),
    ('¿Tienen dos discos de 160 mm?', null),
    ('¿Tienen 2 rotores de 160?', null),
    ('rotores', '¿Hay rotores de 160?'),
    ('disco', 'Rotores de 160 y radios de 264'),
    ('160', '¿Tienen rotores de 160?'),
    ('rotor 160 mm', null),
    ('disco de freno 160mm', null),
    ('discos 160', null),
    ('platoide 160', null)
  ) questions(q,request);
select is(pg_temp.part_codes(pg_temp.find_parts('orbital 160')), '',
  'las palabras propias de otro taller no se incorporan al vocabulario');

create temporary table discs as select pg_temp.find_parts('rotores 160') as result;
select is(pg_temp.part_codes(result), '101 102 103',
  'sólo discos activos del taller, sin adaptador ni rayo de la misma medida') from discs;
select is(pg_temp.part_codes(result,'product_spec'), '101 103',
  'el diámetro en ficha sirve sin estar escrito en el nombre') from discs;
select is(pg_temp.part_codes(result,'identity_fallback'), '102',
  'el rótulo sólo completa una ficha que no dice el diámetro') from discs;
select is(pg_temp.part_codes(pg_temp.find_parts('rotores 180')), '104',
  'la ficha contradice el nombre y manda también al buscar el diámetro correcto');
select is(result#>>'{inventoryCoverage,inStock}', '2', 'cuenta modelos disponibles, no unidades') from discs;
select is(result#>>'{inventoryCoverage,units}', '16', 'unidades disponibles de modelos que calzan') from discs;
select is(result#>>'{inventoryCoverage,mode}', 'family', 'la respuesta distingue la familia de una palabra') from discs;
select is(result#>>'{inventoryCoverage,omittedInStock}', '0', 'la página completa no oculta stock') from discs;
select is(result#>>'{inventoryCoverage,sheet}', '2', 'cuenta las fichas con y sin existencias') from discs;
select is(result#>>'{inventoryCoverage,nameOnly}', '1', 'separa el calce sólo por nombre') from discs;
select is(result#>>'{inventoryCoverage,unverified}', '1', 'hay otro modelo en stock por confirmar') from discs;
select is(result#>'{inventoryCoverage,examples}', '["Disco sin medida"]'::jsonb,
  'identifica lo que falta medir y lo deja fuera del inventario que calza') from discs;
select is(result#>>'{items,0,totalStock}', '16',
  'no suma el disco sin medir ni el de la medida en conflicto') from discs;

select is(pg_temp.part_codes(pg_temp.find_parts(q)), expected, 'medida de su familia en ' || q)
  from (values ('radios 264', '110 111'), ('rayo 264 mm', '110 111'),
               ('manillar de 31,8 mm', '112'), ('manubrio 31.8', '112'),
               ('chain 11v', '114'), ('cadena de 11 velocidades', '114')) cases(q,expected);
select is(pg_temp.part_codes(pg_temp.find_parts('rotores')), '101 102 103 104 105',
  'un sinónimo sin medida conserva toda la familia, incluso el disco sin ficha');
select is(pg_temp.part_codes(pg_temp.find_parts('DEMO-110')), '110',
  'un código exacto conserva su significado aunque contenga un número');
select is(pg_temp.part_codes(pg_temp.find_parts('disco Z9 160')), '',
  'un código de modelo corto también acota una familia');
select is(pg_temp.find_parts('disco Z9 160')#>>'{inventoryCoverage,mode}', 'text',
  'un modelo ausente no acredita que se haya agotado toda la familia');
select ok(r#>>'{inventoryCoverage,unverified}'='4' and r->>'resultCount'='0',
  'dos diámetros en el mismo campo necesitan búsquedas separadas, no agotan la familia')
  from (select pg_temp.find_parts('rotores 160 o 180') r) alternatives;
select is(pg_temp.find_parts('palabrainexistente')#>>'{inventoryCoverage,mode}', 'text',
  'una palabra sin coincidencias no acredita que se haya revisado toda la familia');
select ok(result#>>'{inventoryCoverage,mode}'='tube' and result#>>'{inventoryCoverage,nameOnly}'='1'
          and result#>>'{tubeFit,nameOnly,units}'='61' and pg_temp.part_codes(result)='116',
  'las cámaras conservan su regla de intervalos y sus dos lecturas concuerdan')
  from (select pg_temp.find_parts('cámara 28-622') as result) tubes;

-- También en top_n hay que distinguir una fila de todas las opciones.
select ok(jsonb_array_length(result->'items')=1
          and result#>>'{inventoryCoverage,inStock}'='2'
          and result#>>'{inventoryCoverage,omittedInStock}'='1'
          and result#>>'{inventoryCoverage,sheet}'='1'
          and result#>>'{inventoryCoverage,nameOnly}'='1',
          'la página de una fila informa lo que queda disponible fuera con ' || mode)
  from (select mode, pg_temp.find_parts('rotores 160',null,'in_stock',1,mode) as result
        from unnest(array['all_matches','top_n']) as modes(mode)) pages;
select is(pg_temp.find_parts('rotores',null,'in_stock',1)#>>'{inventoryCoverage,omittedInStock}', '3',
  'el stock que no cabe también se conoce cuando se busca sin medida');
select ok(jsonb_array_length(result->'items')=10 and result#>>'{inventoryCoverage,inStock}'='12'
          and result#>>'{inventoryCoverage,omittedInStock}'='2',
  'la búsqueda por texto también sabe cuántos modelos disponibles no cupieron')
  from (select pg_temp.find_parts('DEMO',null,'in_stock') as result) labels;
select is(pg_temp.find_parts('DEMO')#>>'{inventoryCoverage,untracked}', '1',
  'el artículo sin control de stock se distingue aunque tenga cantidad cargada');
select ok(not has_function_privilege('anon',
  'public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)', 'execute'),
  'la consulta no queda disponible para anónimos');
reset role;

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

select is((select array_agg(distinct t.technical_family) from public.spec_templates t
          join jsonb_array_elements_text(assistant_runtime.inventory_part_internal_v1(
            pg_temp.part_id(1), 'rotores 160', null, null)->'templates') p on t.id=p.value::uuid),
          array['rotor'], 'un rotor de cables no es el disco del freno');
select is((select array_agg(distinct t.technical_family) from public.spec_templates t
          join jsonb_array_elements_text(assistant_runtime.inventory_part_internal_v1(
            pg_temp.part_id(1), 'poste de asiento de 27,2', null, null)->'templates') p on t.id=p.value::uuid),
          array['seatpost'], 'la frase completa reconoce el poste y no el asiento');
select ok(not has_function_privilege('authenticated',
  'assistant_runtime.inventory_part_internal_v1(uuid,text,text,text)','execute'),
  'el ayudante que recibe un taller sólo lo usa la RPC');

set local role authenticated;
select is(pg_temp.part_codes(pg_temp.find_parts(q)), expected, 'plantilla compartida con '||q)
  from (values ('rotores de 160','101 102 103'),('radios 264','110 111'),
               ('manillar 31,8 mm','112'),('chain 11v','114')) shared(q,expected);
select ok(r#>>'{inventoryCoverage,unverified}'='3' and r->>'resultCount'='0',
  'una opción con número se comprueba aparte y la fijación desconocida no se da por hecha')
  from (select pg_temp.find_parts('rotores 160 6 pernos') r) m;
reset role;
select * from finish();
rollback;
