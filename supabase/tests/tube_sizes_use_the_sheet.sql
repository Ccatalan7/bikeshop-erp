-- 20261219063000. La pregunta, el nombre de la cámara y la ficha pueden
-- escribir la medida de tres formas distintas. Datos sintéticos.
begin;
select no_plan();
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
select is(public.assistant_tube_measure_internal_v1('26 × 1,95')->>'bsd','559',
  'el ancho decimal identifica el aro de montaña');
select ok(not (public.assistant_tube_measure_internal_v1('26 × 1⅜') ? 'bsd')
      and not (public.assistant_tube_measure_internal_v1('26 × 1 3/8') ? 'lo')
      and not (public.assistant_tube_measure_internal_v1('26') ? 'bsd'),
  'la fracción antigua y el aro sin ancho no prometen el calce de una decimal');
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', pg_temp.tube_id(11), 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', pg_temp.tube_id(11)::text, true);
set local role authenticated;

create function pg_temp.tubes(q text, request text default null, availability text default 'any',
                              page_size integer default 10, category text default null)
returns jsonb language sql as $$
  select public.assistant_search_inventory_v8(q,category,availability,'[]','[]',
    'relevance','desc',page_size,'all_matches',request)
$$;
create function pg_temp.codes(result jsonb) returns text language sql as $$
  select coalesce(string_agg(right(item->>'sku',3), ' ' order by item->>'sku'),'')
    from jsonb_array_elements(result->'items') item
$$;

-- Variantes de una misma consulta, con y sin la pregunta original.
select is(pg_temp.codes(pg_temp.tubes(q, request, 'in_stock', 10, category)), '101 102 103 109',
          'mismas cámaras disponibles para ' || coalesce(request,q))
  from (values
    ('700x28', '¿Tenemos cámara para 700x28?', null),
    ('cámara', '¿Nos quedan cámaras para 28-622?', null),
    ('¿Qué cámara va para un neumático 700x28?', null, null),
    ('¿Hay cámaras disponibles en 700 x 28?', null, null),
    ('700x28mm', null, null),
    ('700x28', null, 'Cámaras'),
    ('¿Tenemos cámara para 700x28?', null, null),
    ('CÁMARAS 700 X 28C', null, null),
    ('cámara 700C × 28', null, null),
    ('camara para 28-622', null, null)
  ) prompts(q,request,category);

create temporary table tube_result as select pg_temp.tubes('cámara 700x28') as result;
select is(pg_temp.codes(result), '101 102 103 104 105 109',
  'quedan fuera ficha contradictoria, filas cruzadas, otra familia, otro taller e inactivas')
  from tube_result;
select is((select string_agg(right(item->>'sku',3), ' ' order by item->>'sku')
             from tube_result, jsonb_array_elements(result->'items') item
            where item->>'technicalMatch' = 'product_spec'), '101 109',
  'la ficha encuentra el artículo aunque falte la medida en su nombre');
select is((select string_agg(right(item->>'sku',3), ' ' order by item->>'sku')
             from tube_result, jsonb_array_elements(result->'items') item
            where item->>'technicalMatch' = 'identity_fallback'), '102 103 104 105',
  'el calce por nombre queda aparte, incluso para un rango o un código ETRTO');
select is(result#>'{tubeFit,sheet}', '{"count":2,"inStock":2,"units":37,"untracked":0}'::jsonb,
  'la ficha suma unidades disponibles y no las reservadas') from tube_result;
select is(result#>'{tubeFit,nameOnly}', '{"count":4,"inStock":2,"units":20,"untracked":0}'::jsonb,
  'el stock negativo no resta unidades de otras cámaras') from tube_result;
select is(result#>'{tubeFit,unverified}', '{"count":2,"inStock":1,"units":17,"untracked":1}'::jsonb,
  'lo que no se puede confirmar va aparte y distingue el stock sin controlar') from tube_result;
select is(result#>'{tubeFit,examples}', '["Cámara sin medida"]'::jsonb,
  'quien pregunta puede identificar la cámara pendiente de comprobar') from tube_result;
select is(result#>>'{items,0,totalStock}', '57',
  'el total de los resultados no suma las cámaras sin medida') from tube_result;
select is(pg_temp.codes(pg_temp.tubes('cámara 700 x 28/38C')), '101 102 103',
  'un intervalo pedido debe caber entero en una misma fila o rango del nombre');
select is(pg_temp.codes(pg_temp.tubes('cámara 700x28 Presta de 48 mm')), '101 103',
  'ficha y nombre distinguen la válvula francesa y el largo, incluso sin la palabra mm');
select is(pg_temp.codes(pg_temp.tubes('camara 28-622 valvula auto 60mm')), '109',
  'el tipo y largo en ficha prevalecen sobre el texto en conflicto');
select is(pg_temp.codes(pg_temp.tubes('camara 700x28 schrader 48 mm')), '102',
  'Schrader y auto son la misma válvula, la medida de 60 mm no calza');
select is(pg_temp.codes(pg_temp.tubes('700x28', '¿Tienen cámara 700 x 28 V/F 48 mm?')), '101 103',
  'recupera tipo y largo de la válvula si el modelo sólo mandó la medida');
select is(pg_temp.codes(pg_temp.tubes('camara 700x28 V/A 48')), '102',
  'la abreviatura con barra identifica la válvula de auto');
select is(pg_temp.codes(pg_temp.tubes('cámara de butilo para 700x28')), '101',
  'el calce no elimina otros filtros de ficha deducidos de la misma frase');
select is(pg_temp.codes(pg_temp.tubes('cámara lisa 700x28')), '101',
  'el nombre sigue acotando las coincidencias técnicas');
select is(pg_temp.codes(pg_temp.tubes('camara 700x28', null, 'out_of_stock')), '104 105',
  'se puede pedir sólo lo agotado');
select is(pg_temp.codes(pg_temp.tubes('camara 28-584')), '108',
  'la segunda medida de la ficha sirve para el diámetro que declara');
select is(pg_temp.tubes('camara 700x54')#>>'{tubeFit,unverified,inStock}', '1',
  'sin coincidencias, igual se conoce el stock sin medida para comprobarlo');
select ok((page->>'hasMore')::boolean and jsonb_array_length(page->'items') = 1
          and page#>>'{items,0,matchedCount}' = '6' and page#>>'{items,0,totalStock}' = '57'
          and (page#>>'{items,0,stock}')::int > 0
          and page#>'{tubeFit,sheet}' = result#>'{tubeFit,sheet}'
          and page#>'{tubeFit,nameOnly}' = result#>'{tubeFit,nameOnly}'
          and page#>'{tubeFit,unverified}' = result#>'{tubeFit,unverified}',
          'una página con una sola fila conserva los tres totales y prioriza stock disponible')
  from tube_result, (select pg_temp.tubes('cámara 700x28', null, 'any', 1) as page) limited;

select is(public.assistant_search_inventory_v8(q,null,'any','[]','[]','relevance','desc',10,'all_matches')->'items',
          public.assistant_search_inventory_v7(q,null,'any','[]','[]','relevance','desc',10,'all_matches')->'items',
          'la búsqueda habitual se conserva para ' || q)
  from (values ('neumático 700x28'), ('eje 12x142'), ('TUBE-101')) ordinary(q);
select ok(not (pg_temp.tubes('neumático 700x28') ? 'tubeFit'),
  'la medida del neumático no convierte su búsqueda en una de cámaras');
select ok(not (pg_temp.tubes('cadena 11v', 'Cámara 700x28 y cadena 11v') ? 'tubeFit')
          and not (pg_temp.tubes('700x28', '¿Tienen neumáticos 700x28?') ? 'tubeFit')
          and not (pg_temp.tubes('ABC-28-622') ? 'tubeFit'),
  'ni el código ni otro artículo del mismo encargo heredan las restricciones de una cámara');
select is(pg_temp.codes(pg_temp.tubes('camara 28-584','Cámara 700x28 auto y cámara 28-584')),
  '108','la segunda medida no hereda la válvula de la primera');
select ok(not has_function_privilege('anon',
  'public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text)', 'execute'),
  'la consulta de inventario no está disponible para anónimos');
reset role;
select * from finish();
rollback;
