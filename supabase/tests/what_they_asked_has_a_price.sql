begin;
select no_plan();
-- Lo que pidió el cliente, con su precio, sin que nadie haya revisado la bici (20261223190000).
-- Todo inventado. Necesita la forma de producción: scripts/db/test_production_shape.sh.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5f10000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pedido', 'pedido@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Ajeno', 'ajeno-pedido@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-pedido@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Pedido', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 36) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Piñones', 'Componentes / Transmisión / Piñones'),
  (pg_temp.id(104), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones'),
  (pg_temp.id(105), pg_temp.id(1), 'Neumáticos', 'Componentes / Ruedas / Neumáticos'),
  (pg_temp.id(106), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(107), pg_temp.id(1), 'Ruedas', 'Servicio / Ruedas'),
  (pg_temp.id(108), pg_temp.id(1), 'Mazas', 'Componentes / Ruedas / Mazas'),
  (pg_temp.id(109), pg_temp.id(1), 'Ejes', 'Componentes / Ruedas / Mazas / Ejes'),
  (pg_temp.id(110), pg_temp.id(1), 'Postiza', 'Componentes / Cambios / Postiza'),
  (pg_temp.id(111), pg_temp.id(1), 'Transmisión', 'Servicio / Transmisión'),
  (pg_temp.id(112), pg_temp.id(1), 'Llantas', 'Componentes / Ruedas / Llantas'),
  (pg_temp.id(113), pg_temp.id(1), 'Calipers', 'Componentes / Frenos / Calipers'),
  (pg_temp.id(114), pg_temp.id(1), 'Pedales', 'Accesorios / Pedales'),
  (pg_temp.id(115), pg_temp.id(1), 'Asiento', 'Accesorios / Asientos / Asiento');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Frenos / Pastillas'), (102, 'Servicio / Frenos'), (103, 'Componentes / Transmisión / Piñones'),
               (104, 'Servicio / Mantenciones'), (105, 'Componentes / Ruedas / Neumáticos'),
               (106, 'Componentes / Ruedas / Cámaras'), (107, 'Servicio / Ruedas'), (108, 'Componentes / Ruedas / Mazas'),
               (109, 'Componentes / Ruedas / Mazas / Ejes'), (110, 'Componentes / Cambios / Postiza'), (111, 'Servicio / Transmisión'),
               (112, 'Componentes / Ruedas / Llantas'), (113, 'Componentes / Frenos / Calipers'),
               (114, 'Accesorios / Pedales'), (115, 'Accesorios / Asientos / Asiento')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PED-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'Pastilla cerámica', 8000, false, 101, 9), (202, 'Piñón 7 vel', 12000, false, 103, 5), (203, 'Neumático 29x2.2', 25000, false, 105, 4), (204, 'Cámara 29x2.2', 5000, false, 106, 6), (205, 'Maza trasera 36', 18000, false, 108, 3),
               (206, 'Eje trasero 3/8', 3000, false, 109, 9), (207, 'Eje delantero 3/8', 2000, false, 109, 9), (208, 'Postiza', 7000, false, 110, 2), (218, 'Regular cambios', 4400, true, 111, null),
               (209, 'Llanta 29', 30000, false, 112, 4), (210, 'Cáliper mecánico', 15000, false, 113, 3), (219, 'Cambiar piola', 6000, true, 102, null),
               (221, 'Pedal de aluminio', 30000, false, 114, 5), (222, 'Pedal de resina', 6000, false, 114, 5), (223, 'Pedal común', 12000, false, 114, 5), (224, 'Asiento', 15000, false, 115, 5),
               (225, 'Pastilla de competencia', 20000, false, 101, 5), (226, 'Pastilla simple', 5000, false, 101, 5),
               (211, 'Regular freno', 4100, true, 102, null), (212, 'Mantener freno', 9200, true, 102, null),
               (213, 'Mantención completa', 30000, true, 104, null), (214, 'Centrado de rueda', 10100, true, 107, null), (215, 'Enrayado + centrado', 22000, true, 107, null),
               (216, 'Recarga de tubeless', 4200, true, 107, null), (217, 'Mantener maza', 8300, true, 107, null)) v(n, name, price, service, cat, stock);
create function pg_temp.job(p_n integer, p_bike integer, p_request text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-PED-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    'DIAGNOSTICO', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'DIAGNOSTICO'), 'NORMAL',
    p_request, 0, pg_temp.id(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike))
  on conflict (job_id, bike_id) do nothing;
$$;
-- La bici del trabajo, se haya creado sola o no.
create function pg_temp.jb(p_job integer) returns uuid language sql as $$
  select job_bike.id from public.mechanic_job_bikes job_bike where job_bike.job_id = pg_temp.id(p_job) $$;
create function pg_temp.sheet(p_job integer, p_sheet jsonb) returns void language sql as $$
  update public.mechanic_job_bikes set diagnosis_sheet_data = p_sheet where id = pg_temp.jb(p_job) $$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type,
    quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), pg_temp.jb(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.session(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('role','authenticated','sub',pg_temp.id(n))::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.id(n)::text,true);
$$;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quick_review', 'on'), (pg_temp.id(1), 'quote_kinds', 'on'), (pg_temp.id(1), 'fit_families', 'chain');
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id) values
  (pg_temp.id(1), 'adjust_brake', pg_temp.id(211)), (pg_temp.id(1), 'service_brake', pg_temp.id(212)), (pg_temp.id(1), 'true_wheel', pg_temp.id(214)),
  (pg_temp.id(1), 'lace_wheel', pg_temp.id(215)), (pg_temp.id(1), 'refill_tubeless', pg_temp.id(216)), (pg_temp.id(1), 'service_hub', pg_temp.id(217)),
  (pg_temp.id(1), 'adjust_shifting', pg_temp.id(218)), (pg_temp.id(1), 'frayed_shift_cable', pg_temp.id(219));
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'install_price:tube:tubes', '2000'), (pg_temp.id(1), 'install_price:tire:tires', '2000'), (pg_temp.id(1), 'install_price:pads:brakes', '4000');

-- Lo que ya se ha puesto: de ahí sale un precio aproximado.
select pg_temp.job(n, 36, 'Trabajo anterior') from generate_series(43, 45) n;
select pg_temp.line(520 + n, 43, 200 + n) from generate_series(1, 10) n;
select pg_temp.line(n, job, product) from (values (541, 43, 221), (542, 44, 221), (543, 45, 221), (544, 43, 222), (545, 44, 222), (546, 43, 223), (547, 44, 223),
  (548, 44, 225), (549, 45, 225), (550, 45, 226)) v(n, job, product);

-- Leer el pedido -------------------------------------------------------------------------------
create function pg_temp.lee(p_text text) returns text language sql as $$
  select coalesce(string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end, ' | ' order by a.ord), '') from public.job_request_asks_internal(p_text) a $$;
select is(pg_temp.lee('RECARGA DE TUBELESS AMBAS CÁMARAS'), 'service tubeless:tubes@both', 'recargar no pide dos cámaras nuevas');
select is(pg_temp.lee('cambio de cámara delantera y recarga de tubeless trasera'), 'change tube:tubes@front | service tubeless:tubes@rear', 'una cosa y la otra');
select is(pg_temp.lee('transformación de tubular a cámara normal'), 'review tube:tubes | review tubeless:tubes', 'lo que no es recargar sigue igual');
select is(pg_temp.lee('CAMIO DE PATINES Y REGULACION FRENO TRASERO'), 'change pads:brakes | service brake:brakes@rear', '«camio» es un cambio');

-- El servicio que dice el verbo -----------------------------------------------------------------
select is((select string_agg(coalesce(public.asked_intervention_internal(k, kind, said), '—'), ', ' order by n) from (values
    (1, 'brake:brakes', 'service', 'regulacion de frenos'), (2, 'brake:brakes', 'service', 'ajuste de frenos'), (3, 'brake:brakes', 'service', 'mantencion de freno'),
    (4, 'brake:brakes', 'service', 'mantencion basica de frenos'), (5, 'brake:brakes', 'service', 'arreglar freno trasero'), (6, 'wheel:truing', 'service', 'enrayado rueda trasera'),
    (7, 'wheel:truing', 'service', 'centrado de rueda'), (8, 'wheel:truing', 'change', 'cambio de llanta'), (9, 'spokes:truing', 'change', 'reposicion de rayo'),
    (10, 'cables:shifting', 'change', 'cambio de piolas'), (11, 'cables:shifting', 'change', 'cambio de fundas'), (12, 'caliper:brakes', 'service', 'regular caliper'),
    (13, 'chain:chain', 'service', 'limpieza de cadena'), (14, 'chain:chain', 'change', 'cambio de cadena'), (15, 'bearing:hubs', 'change', 'cambio de maza'),
    (16, 'brake_cables:brakes', 'change', 'cambio de piola de freno'), (17, 'brake_cables:brakes', 'change', 'cambio de fundas y piolas'), (18, 'spokes:truing', 'service', 'enrayado')) x(n, k, kind, said)),
  'adjust_brake, adjust_brake, service_brake, adjust_brake, —, lace_wheel, true_wheel, —, true_wheel, frayed_shift_cable, cables_and_housing, —, clean_drivetrain, —, —, frayed_shift_cable, —, lace_wheel',
  'y si no lo dice, nadie lo supone');

-- Al recibir: sin trabajo guardado ni hoja --------------------------------------------------------
create function pg_temp.pide(p_text text, p_lines jsonb default '[]', p_sheet jsonb default '{}', p_job integer default null) returns text language sql as $$
  select string_agg(concat_ws(' ', g.name, g.detail) || ' ' || case when g.quantity > 1 then g.quantity || '× ' else '' end
           || coalesce(g.best->>'name' || ' ' || round((g.best->>'price')::numeric), 'desde ' || round(g.about), g.asked, 'hoja') || coalesce(' +' || round(g.install), ''), ' | ')
    from public.job_diagnosis_gaps_v1(p_sheet, p_lines, case when p_job is not null then pg_temp.id(p_job) end, pg_temp.id(31), p_text) g $$;
create function pg_temp.puesta(n integer, side text default 'none') returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('product_id', p.id, 'item_type', case when p.is_service then 'service' else 'product' end, 'name', p.name, 'side', side)) from public.products p where p.id = pg_temp.id(n) $$;
select pg_temp.session(11);
select is(pg_temp.pide('Regulación de freno trasero'), 'Freno Atrás Regular freno 4100', 'el servicio, con su precio');
select is(pg_temp.pide('Regulación de frenos'), 'Freno Adelante y atrás 2× Regular freno 4100', 'los dos son dos');
select is(pg_temp.pide('CAMBIO DE CAMARA TRASERA'), 'Cámara Atrás desde 5000 +2000', 'el repuesto se elige: desde cuánto, y lo que se suma por ponerlo');
select is(pg_temp.pide('Cambio de maza trasera'), 'Maza Atrás desde 18000 | Enrayado Atrás Enrayado + centrado 22000', 'cambiar una maza no es hacerle mantención: es la maza y enrayarla');
select is(pg_temp.pide('Mantención de maza trasera'), 'Maza Atrás Mantener maza 8300', 'y mantenerla, sí');
select is(pg_temp.pide('Cambio de cámara y neumático trasero'), 'Cámara desde 5000 | Neumático Atrás desde 25000 +2000', 'se instala una vez');
select is(pg_temp.pide('Cambio de pastillas y regulación de frenos'), 'Pastillas desde 8000 | Freno Adelante y atrás 2× Regular freno 4100', 'regular el freno ya es ponerlas');
select is(pg_temp.pide('Reponer rayos atrás, centrado'), 'Rayos Atrás Centrado de rueda 10100', 'es un solo centrado');
select is(pg_temp.pide('Recarga de tubeless en ambas ruedas'), 'Tubeless Adelante y atrás 2× Recarga de tubeless 4200', 'las dos ruedas');
select is(pg_temp.pide('Revisar frenos y diagnóstico completo'), 'Freno Adelante y atrás 2× review | Diagnóstico completo full', 'lo que hay que mirar no lleva precio');
select is(pg_temp.pide('Arreglar freno trasero'), 'Freno Atrás service', 'sin saber qué servicio, se elige');
select is(pg_temp.pide('se la dejo para guardar'), null, 'lo que no se entiende no se inventa');
select is(pg_temp.pide(''), null, 'sin pedido, nada');

-- Puesta la línea, deja de faltar -----------------------------------------------------------------
select is(pg_temp.pide('Regulación de freno trasero', pg_temp.puesta(211, 'rear')), null, 'la regulación, puesta');
select is(pg_temp.pide('Reposición de rayo trasero', pg_temp.puesta(214, 'rear')), null, 'un rayo se resuelve centrando esa rueda');
select is(pg_temp.pide('Reposición de rayo trasero', pg_temp.puesta(214, 'front')), 'Rayos Atrás Centrado de rueda 10100', 'la otra, no');
select is(pg_temp.pide('Cambio de cámara trasera', pg_temp.puesta(204, 'rear')), null, 'la cámara, puesta');

-- La hoja y el pedido ------------------------------------------------------------------------------
select is(pg_temp.pide('Cambio de cadena', p_sheet => '{"drivetrain":{"chain_wear_band":"below_50"}}'), 'Cadena Se revisó, está bien change', 'pidió cambiarla y está buena');
select is(pg_temp.pide('Cambio de cámara trasera', p_sheet => '{"rear_wheel":{"tube_condition":"flat"}}'), 'Cámara Atrás hoja +2000', 'si la hoja ya la pide, es una sola y es la de la hoja');

-- El trabajo guardado --------------------------------------------------------------------------------
select pg_temp.job(41, 31, 'Regulación de freno trasero');
select is(pg_temp.pide(null, p_job => 41), 'Freno Atrás Regular freno 4100', 'sin texto en la pantalla, el guardado');
select is(pg_temp.pide('Mantención de freno trasero', p_job => 41), 'Freno Atrás Mantener freno 9200', 'y si se está corrigiendo, el de la pantalla');

-- Otro taller ------------------------------------------------------------------------------------------
select pg_temp.session(12);
select is(pg_temp.pide('Regulación de freno trasero'), 'Freno Atrás service', 'sin sus servicios elegidos no ofrece los de otro');
select is(pg_temp.pide(null, p_job => 41), null, 'ni ve el pedido de otro');
select pg_temp.session(11);

-- Para el asistente ----------------------------------------------------------------------------------
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.id(1), pg_temp.id(31), '{"values":{"drivetrainConfig":"3x7","brakeType":"mechanical_disc"}}')
  on conflict (bike_id) do update set technical_profile = excluded.technical_profile;
select pg_temp.job(42, 31, 'Regulación de freno trasero, cambio de cámara y neumático trasero, revisar dirección');
create function pg_temp.kinds(j integer, up_to numeric default null) returns jsonb language sql as $$ select public.job_quote_kinds_v1(pg_temp.id(j), up_to) $$;
create function pg_temp.works(p jsonb) returns text language sql as $$
  select string_agg((w->>'work') || ' ' || coalesce(w->>'amount', '?') || case when (w->>'about')::boolean then '≈' else '' end, ' | ' order by (w->>'n')::integer) from jsonb_array_elements(p->'works') w $$;
select is(pg_temp.works(pg_temp.kinds(42)), 'Regular freno, atrás 4100 | Neumático, atrás 27000≈ | Cámara, atrás 5000≈', 'lo pedido, aunque nadie haya mirado la bici');
select is((select string_agg(k->>'total', ' ') from jsonb_array_elements(pg_temp.kinds(42)->'kinds') k), '36100 36100 36100', 'va en los tres');
select ok(not exists (select from jsonb_array_elements(pg_temp.kinds(42)->'works') w where w->>'why' <> 'Lo pidió' or not (w->>'missing')::boolean), 'y dice que todavía no está puesto');
select is(pg_temp.kinds(42)->'bikes', '[{"name":"Oxford Bici 31","wheel":"29","gears":"3x7","brakes":"mechanical_disc"}]'::jsonb, 'con lo que ya dice la ficha');
select pg_temp.sheet(42, '{"rear_brake":{"symptom_keys":["low_power"]}}');
select is((select count(*) from jsonb_array_elements(pg_temp.kinds(42)->'works') w where w->>'work' like '%freno%'), 1::bigint, 'lo que la hoja ya propone para ese freno no se cuenta dos veces');
select pg_temp.line(501, 42, 211, 'rear');
select ok(pg_temp.works(pg_temp.kinds(42)) not like '%Lo pidió%' and (select count(*) from jsonb_array_elements(pg_temp.kinds(42)->'works') w where w->>'work' ~* 'freno') = 1, 'ni con la línea puesta');

-- Quién puede ------------------------------------------------------------------------------------------
select ok(has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)', 'execute') and has_function_privilege('authenticated', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric,boolean)', 'execute'), 'el taller las llama');
select ok(not exists (select from unnest(array['anon', 'service_role']) r cross join unnest(array['job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)', 'job_diagnosis_gap_options_v1(text,text,uuid,text,numeric,boolean)']) f where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r cross join unnest(array['asked_intervention_internal(text,text,text)', 'asked_offer_internal(uuid,text,text,text,text,uuid,text,numeric,uuid)',
    'job_part_options_internal(uuid,text,text,uuid,text,numeric,uuid,boolean)']) f where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'y nadie más, ni a las internas');
select is((select count(*) from pg_proc where proname in ('job_diagnosis_gaps_v1', 'job_diagnosis_gap_options_v1', 'job_part_options_internal')), 3::bigint, 'queda una sola de cada una: la app de antes llama a la misma');
-- Primero cuenta qué le pasa y después pide: vale la frase que pide (20261223210000).
select is((select a.kind || ' · ' || a.said from public.job_request_asks_internal('Llega con el freno trasero que no frena. Mantención de frenos') a),
  'service · mantencion de frenos', 'de lo que dijo del freno queda lo que pidió hacerle');
select is((select string_agg(a.key || ' ' || a.kind || ' · ' || a.said, ', ') from public.job_request_asks_internal('Cambio de cadena, revisar cadena') a),
  'chain:chain change · cambio de cadena', 'y lo que pide menos no la reemplaza');

-- El repuesto y su servicio (20261223220000) -------------------------------------------------------------
select pg_temp.session(11);
select is(pg_temp.lee('Cambio de eje trasero'), 'change axle:hubs@rear | service bearing:hubs@rear', 'para cambiar el eje se abre la maza');
select is(pg_temp.lee('Revisar maza trasera y cambio de eje trasero'), 'service bearing:hubs@rear | change axle:hubs@rear', 'y si iban a revisarla, ya es mantención');
select is(pg_temp.lee('Cambio de eje de motor'), 'change bearing:bottom_bracket', 'el eje de motor es del motor');
select is(pg_temp.lee('Cambio de postiza'), 'change hanger:shifting | service cables:shifting', 'con la postiza se regulan los cambios');
select is(pg_temp.lee('Cambio de postiza y pata de cambio'), 'change hanger:shifting | change derailleur:shifting', 'salvo que el cambio también sea nuevo');
select is(pg_temp.pide('Cambio de eje trasero'), 'Eje Atrás desde 3000 | Maza Atrás Mantener maza 8300', 'el eje de atrás, aunque el de adelante sea más barato, y la mantención');
select is(pg_temp.pide('Cambio de eje delantero'), 'Eje Adelante desde 2000 | Maza Adelante Mantener maza 8300', 'y adelante, el de adelante');
select is(pg_temp.pide('Cambio de eje trasero', pg_temp.puesta(206, 'rear')), 'Maza Atrás Mantener maza 8300', 'puesto el eje, falta la mantención');
select is(pg_temp.pide('Cambio de eje trasero', pg_temp.puesta(217, 'rear')), 'Eje Atrás desde 3000', 'puesta la mantención, falta el eje');
select is(pg_temp.pide('Cambio de eje trasero', pg_temp.puesta(206, 'rear') || pg_temp.puesta(217, 'rear')), null, 'con los dos, nada');
select is(pg_temp.pide('Mantención de frenos y cambio de pastillas', pg_temp.puesta(201)), 'Freno Adelante y atrás 2× Mantener freno 9200', 'unas pastillas no son la mantención');
select is(pg_temp.pide('Mantención de frenos y cambio de pastillas', pg_temp.puesta(201) || pg_temp.puesta(212)), null, 'con las dos, nada');
select is(pg_temp.pide('Mantención de maza trasera', pg_temp.puesta(205, 'rear')), null, 'una maza nueva no espera mantención');
select is(pg_temp.pide('Cambio de maza trasera y centrado'), 'Maza Atrás desde 18000 | Enrayado Atrás Enrayado + centrado 22000', 'enrayarla ya la centra');
select is(pg_temp.pide('Cambio de llanta trasera'), 'Rueda Atrás desde 30000 | Enrayado Atrás Enrayado + centrado 22000', 'la llanta también se enraya');
select is(pg_temp.pide('Cambio de llanta trasera', pg_temp.puesta(209, 'rear')), 'Enrayado Atrás Enrayado + centrado 22000', 'y la llanta puesta no se enraya sola');
select is(pg_temp.pide('Cambio de llanta trasera', pg_temp.puesta(209, 'rear') || pg_temp.puesta(215, 'rear')), null, 'con las dos, nada');
select is(pg_temp.lee('Cambio de rueda trasera'), 'change wheel:truing@rear', 'una rueda armada no se enraya');
-- Cada rueda con lo suyo (20261223230000).
select is(pg_temp.pide('Cambio de maza trasera, cambio de eje delantero'), 'Maza Atrás desde 18000 | Enrayado Atrás Enrayado + centrado 22000 | Eje Adelante desde 2000', 'una maza en cada rueda no son dos mazas nuevas');
select is(pg_temp.lee('Cambio de maza trasera y centrado de ambas ruedas'), 'change bearing:hubs@rear | service spokes:truing@rear | service wheel:truing@front', 'la que se enraya ya queda centrada: falta la otra');
select is(pg_temp.lee('Cambio de maza trasera y llanta trasera'), 'change bearing:hubs@rear | change wheel:truing@rear | service spokes:truing@rear', 'maza y llanta se enrayan una vez');
select is(pg_temp.lee('Cambio de maza y rayos'), 'change bearing:hubs | service spokes:truing', 'con rayos nuevos también es enrayar');
select is(pg_temp.pide('Cambio de freno trasero'), 'Freno Atrás change', 'un freno nuevo no cuesta lo que unas pastillas: se elige');
select is((select string_agg(o.name, ', ' order by o.place) from public.job_part_options_internal(pg_temp.id(1), 'brake:brakes', 'freno', pg_temp.id(31), 'rear', 1, null, true) o), 'Cáliper mecánico', 'entre frenos, no entre sus repuestos');
select is((select string_agg(o.name, ', ' order by o.place) from public.job_part_options_internal(pg_temp.id(1), 'bearing:hubs', 'maza', pg_temp.id(31), 'rear', 1, null, true) o), 'Maza trasera 36', 'y entre mazas, no entre ejes');
select is(pg_temp.pide('Cambio de piola de freno trasero'), 'Piolas de freno Atrás Cambiar piola 6000', 'la piola va con su regulación');
select is(pg_temp.pide('Cambio de transmisión'), 'Transmisión change', 'una transmisión tampoco tiene un precio');
-- El precio del medio (20261223240000).
select is(pg_temp.pide('Cambio de pedales'), 'Pedales desde 12000', 'el del medio entre los que se han puesto, no el del más usado');
select is(pg_temp.pide('Cambio de sillín'), 'Asiento change', 'si nadie ha puesto ninguno, no se inventa');
-- Instalar no es vender (20261223260000).
select is(pg_temp.pide('Instalar pedales'), 'Pedales change', 'los puede traer el cliente: sin precio');
select is(pg_temp.pide('Instalar maza trasera'), 'Maza Atrás change | Enrayado Atrás Enrayado + centrado 22000', 'pero la maza se enraya igual');
-- El mismo en los tres presupuestos (20261223250000).
select pg_temp.job(46, 32, 'Cambio de llanta trasera');
select is(pg_temp.works(pg_temp.kinds(46)), 'Rueda, atrás 30000≈ | Enrayado + centrado, atrás 22000', 'para el asistente la llanta también se enraya');
select pg_temp.job(47, 33, 'Dejarla lista');
select pg_temp.sheet(47, '{"rear_brake":{"pad_wear_percent":90}}');
select is(pg_temp.works(pg_temp.kinds(47)), 'Pastillas o patines, atrás 12000≈', 'y unas pastillas gastadas cuestan lo mismo que pedidas');
select is(pg_temp.pide(null, pg_temp.puesta(201, 'rear'), '{"rear_brake":{"symptom_keys":["low_power"]}}'), 'Freno Atrás hoja', 'lo que pide el diagnóstico, igual mientras se cotiza');
select is((select count(*) from public.job_sheet_gaps_internal('{"rear_brake":{"symptom_keys":["low_power"]}}', false, public.job_gap_lines_internal(pg_temp.id(1), pg_temp.puesta(201, 'rear'), '[]'))), 0::bigint,
  'y en «Hoy», el freno que salió con pastillas nuevas quedó resuelto');
select ok((select count(*) from pg_proc where proname = 'job_sheet_gaps_internal') = 1 and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r
  cross join unnest(array['part_leaves_service_internal(text,text)', 'job_sheet_gaps_internal(jsonb,boolean,jsonb,boolean)']) f where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'una sola y cerrada');

-- La medida que escribió el cliente (20261230150000) ------------------------------------------------
select is((select string_agg(coalesce(public.asked_measure_internal(k, said), '—'), ', ' order by n) from (values
    (1, 'chain:chain', 'cambio de cadena 10 velocidades'), (2, 'chain:chain', 'cadena 11v'), (3, 'chain:chain', 'cadena nueva 3x10'), (4, 'chain:chain', 'cambio de cadena'),
    (5, 'sprockets:sprockets', 'cassette 9 vel'), (6, 'tube:tubes', 'cambio de camara 26'), (7, 'tire:tires', 'neumatico 29x2'), (8, 'tube:tubes', 'cambio de camara 27'),
    (9, 'tube:tubes', 'cambio de camara $20'), (10, 'tube:tubes', 'cambio de 2 camaras'), (11, 'pads:brakes', 'pastillas 10 velocidades'), (12, 'tire:tires', 'neumatico 28')) x(n, k, said)),
  '10, 11, 10, —, 9, 26, 29, 27.5, —, —, —, 700', 'velocidades en la transmisión, aro en las ruedas; un precio no es una medida');
insert into public.product_categories (id, tenant_id, name, full_path) values (pg_temp.id(116), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas');
update public.product_categories c set full_path = 'Componentes / Transmisión / Cadenas' where c.id = pg_temp.id(116);
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PED-' || v.n, v.price, 0, false, 'product', true, pg_temp.id(116), v.stock
  from (values (231, 'Cadena 6-7-8 vel', 16000, 9), (232, 'Cadena X10 10 vel', 27000, 1)) v(n, name, price, stock);
select pg_temp.line(560 + n, 42 + n, 231) from generate_series(1, 3) n;
select is(pg_temp.pide('Cambio de cadena'), 'Cadena desde 16000', 'sin medida, la que más se pone');
select is(pg_temp.pide('CAMBIO DE CADENA 10 VELOCIDADES'), 'Cadena desde 27000', 'con la suya, la de 10');
select is(pg_temp.pide('CAMBIO DE CADENA 11 VELOCIDADES'), 'Cadena change', 'si no hay de ésa, no se dice un precio');
select is((select string_agg(distinct g.search, ', ') from public.job_diagnosis_gaps_v1('{}', '[]', null, pg_temp.id(31), 'Cambio de cadena 10 velocidades') g), 'cadena 10',
  'lo que se busca lleva la medida');
select is((select string_agg(o.name, ', ' order by o.name) from public.job_diagnosis_gap_options_v1('chain:chain', 'cadena 10', pg_temp.id(31), 'none', 1, true) o),
  'Cadena X10 10 vel', 'y las opciones, sólo las de esa medida');
select is((select string_agg(o.name, ', ' order by o.name) from public.job_diagnosis_gap_options_v1('chain:chain', 'cadena 10', null, 'none', 1, true) o),
  'Cadena X10 10 vel', 'también antes de elegir la bici');
select is(pg_temp.pide('Cambio de piñón 9 velocidades'), 'Piñón change', 'un piñón de 7 no es uno de 9');
select is(pg_temp.pide('Cambio de cámara trasera 26'), 'Cámara Atrás change +2000', 'ni una cámara de 29 cuando pidió la de 26');
select is(pg_temp.pide('Cambio de cámara trasera 29'), 'Cámara Atrás desde 5000 +2000', 'y si es la suya, su precio');

select * from finish();
rollback;
