begin;
select no_plan();

-- Lo que el diagnóstico pide y nadie puso (20261217160000 y 20261217170000): qué pide la
-- hoja, qué líneas lo resuelven, «No hace falta», y cómo llega a «Hoy», a la bici y al
-- asistente. Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo
-- inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a16d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. Qué pide una hoja.
create function pg_temp.asks(p_sheet jsonb, p_rim boolean default true) returns text language sql as $$
  select string_agg(concat_ws(' ', ask.name, nullif(ask.side, 'none'), ask.reason), ', ' order by ask.ord)
    from public.job_sheet_asks_internal(p_sheet, p_rim) ask where ask.reason is not null
$$;
select is(pg_temp.asks('{"front_brake": {"pad_wear_percent": 60}, "rear_brake": {"pad_wear_percent": 90}}'),
  'Patines de freno front Gastados, Patines de freno rear Cambio urgente', 'cada freno con lo suyo, y los patines en masculino');
select is(pg_temp.asks('{"front_brake": {"pad_wear_percent": 60}}', false), 'Pastillas de freno front Gastadas', 'con disco son pastillas');
select is(pg_temp.asks('{"front_brake": {"pad_wear_percent": 60}}', null), 'Pastillas o patines front Gastadas', 'y si no se sabe, lo dice');
select is(pg_temp.asks('{"front_brake": {"pad_contamination_status": "contaminated", "rotor_trueness_status": "attention", "rotor_thickness_mm": 1.8},
    "drivetrain": {"rear_derailleur_condition": "bent", "shifter_condition": "sticky", "chain_wear_percent": 10, "cassette_condition": "attention"}}'),
  'Cambios Cambio trasero doblado', 'lo sucio, lo desviado y lo pegado no piden un repuesto');
select is(pg_temp.asks('{"front_wheel": {"hub_bearing_condition": "play", "spoke_condition": "uneven", "tire_condition": "worn"},
    "cockpit": {"headset_bearing_condition": "rough"}, "bottom_bracket": {"noise_status": "clicking"}, "suspension": {"fork_condition": "play"},
    "drivetrain": {"cable_condition": "frayed", "chain_lubrication_status": "dirty", "cassette_condition": "replace", "chain_wear_percent": 85}}'),
  'Cadena Muy gastada, Piñón Para cambiar, Neumático front Gastado, Rueda front Descentrada, Maza front Con juego, Dirección Gira áspero, '
  || 'Motor Suena, Cambios Piola deshilachada, Horquilla Con juego, Transmisión Transmisión sucia', 'lo demás, una vez cada cosa');
select is(pg_temp.asks(null), null, 'sin hoja no pide nada');
select is(pg_temp.asks('{"front_brake": "roto", "drivetrain": [1]}'), null, 'y una hoja mal guardada tampoco');
select is((select string_agg(ask.key, ',') from public.job_sheet_asks_internal('{"front_brake": {"pad_wear_percent": 20}, "drivetrain": {"cable_condition": "unknown"}}', true) ask where ask.seen),
  'pads:brakes', 'sabe qué piezas se miraron, aunque estén buenas');

-- 2. Qué líneas lo resuelven.
create function pg_temp.gaps(p_sheet jsonb, p_lines jsonb) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason, gap.quantity), ', ' order by gap.ord)
    from public.job_sheet_gaps_internal(p_sheet, true, p_lines) gap
$$;
create temp table hoja as select '{"front_brake": {"pad_wear_percent": 60, "symptom_keys": ["low_power"]}, "rear_brake": {"pad_wear_percent": 60}}'::jsonb as frenos;
select is((select pg_temp.gaps(frenos, '[]') from hoja), 'Patines de freno · Adelante y atrás · Gastados · 2, Freno · Adelante · Frena poco · 1', 'los dos frenos, una fila');
select is((select pg_temp.gaps(frenos, '[{"path": "componentes / frenos / pastillas", "part": "brakes", "service": false, "side": "rear", "name": "patin"}]') from hoja),
  'Patines de freno · Adelante · Gastados · 1, Freno · Adelante · Frena poco · 1', 'un par atrás no resuelve el de adelante');
select is((select pg_temp.gaps(frenos, '[{"path": "componentes / frenos / pastillas", "part": "brakes", "service": false, "side": "none", "name": "patin"}]') from hoja),
  null, 'sin lado, vale para los dos, y con repuesto ya hay una línea de frenos');
select is((select pg_temp.gaps(frenos, '[{"path": "servicio / frenos", "part": "brakes", "service": true, "side": "none", "name": "mantencion de freno"}]') from hoja),
  'Patines de freno · Adelante y atrás · Gastados · 2', 'la mantención no trae los patines');
select is((select pg_temp.gaps(frenos, '[{"path": "servicio / mantenciones", "part": null, "whole": true, "service": true, "side": "none", "name": "mantencion full"}]') from hoja),
  'Patines de freno · Adelante y atrás · Gastados · 2', 'ni la mantención completa');
select is((select pg_temp.gaps(frenos, '[{"path": null, "part": "brakes", "service": false, "side": "none", "name": "patines del cliente"}]') from hoja),
  null, 'una línea escrita a mano dice lo que es');
select is(pg_temp.gaps('{"front_wheel": {"hub_bearing_condition": "play"}, "rear_wheel": {"hub_bearing_condition": "rough"}}', '[]'),
  'Maza · Con juego adelante · Gira áspero atrás · 2', 'con motivos distintos, cada uno con su lado');
select is(pg_temp.gaps('{"drivetrain": {"chain_wear_percent": 85}}', '[{"path": "componentes / transmision / cadenas / guias de cadena", "part": "chain", "service": false, "side": "none", "name": "guia"},
    {"path": "servicio / limpieza", "part": "cleaning", "service": true, "side": "none", "name": "limpieza y cepillado de cadena"}]'),
  'Cadena · Muy gastada · 1', 'ni una guía ni una limpieza cambian la cadena');

-- 3. Un taller de verdad.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Diagnóstico', 'diagnostico@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-diagnostico@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-diagnostico@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Diagnóstico', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n from generate_series(31, 40) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'),
  (pg_temp.id(102), pg_temp.id(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.id(103), pg_temp.id(1), 'Frenos', 'Servicio / Frenos');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Componentes / Frenos / Pastillas'), (103, 'Servicio / Frenos')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'DIAG-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end, true, pg_temp.id(v.cat)
  from (values (201, 'Cadena plateada', 16000, false, 101), (202, 'Patín de freno MTB', 3000, false, 102),
    (203, 'Pastillas de disco', 8000, false, 102), (211, 'Mantención de freno', 9000, true, 103)) v(n, name, price, service, cat);

create function pg_temp.job(p_n integer, p_bike integer, p_sheet jsonb, p_status text default 'DIAGNOSTICO', p_ago interval default '3 days') returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-DIAG-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    p_status, (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = p_status), 'NORMAL', 'Revisión', 0, pg_temp.id(11));
  update public.mechanic_jobs set created_at = now() - p_ago where id = pg_temp.id(p_n);
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike), p_sheet)
  on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
$$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none', p_ago interval default '2 days') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side, now() - p_ago
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.missing(p_job integer, p_later boolean default false) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ' order by gap.ord)
    from public.job_gaps_internal(pg_temp.id(1), array[pg_temp.id(p_job)], p_later) gap;
$$;
create function pg_temp.status(p_job integer, p_status text) returns void language sql as $$
  update public.mechanic_jobs set status = p_status,
    status_id = (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = p_status) where id = pg_temp.id(p_job);
$$;

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['job_sheet_asks_internal(jsonb,boolean)', 'job_sheet_gaps_internal(jsonb,boolean,jsonb,boolean)', 'job_gap_lines_internal(uuid,jsonb,jsonb)',
       'job_bike_has_rim_brakes_internal(uuid,uuid,jsonb,jsonb)', 'job_line_left_for_real_internal(mechanic_job_declined_items)',
       'job_gaps_internal(uuid,uuid[],boolean)', 'agent_today_missing_internal(uuid,uuid[])', 'agent_today_asks_text_internal(jsonb)',
       'agent_today_undone_text_internal(jsonb)', 'job_option_fits_internal(text,text,jsonb)', 'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)',
       'job_diagnosis_gap_options_v1(text,text,uuid,text,numeric,boolean)', 'dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean): authenticated, job_diagnosis_gap_options_v1(text,text,uuid,text,numeric,boolean): authenticated, '
  || 'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text): authenticated',
  'el equipo lee y marca; lo demás es de adentro');

-- Dos frenos con «cambio urgente», dos pares de pastillas que se cambiaron por uno de patines atrás.
select pg_temp.job(301, 31, '{"front_brake": {"pad_wear_percent": 90, "notes": "Tipo de freno: Disco mecánico"}, "rear_brake": {"pad_wear_percent": 90}}');
select pg_temp.line(401, 301, 203), pg_temp.line(402, 301, 211, 'rear');
select is(pg_temp.missing(301), null, 'con las pastillas puestas no falta nada');
delete from public.mechanic_job_items where id = pg_temp.id(401);
select is(pg_temp.missing(301), null, 'si se sacaron, se ven en «Quedó fuera» y no dos veces');
select pg_temp.line(403, 301, 202, 'rear', '1 hour');
select is(pg_temp.missing(301), 'Pastillas o patines · Adelante · Cambio urgente',
  'si en vez de ésas quedó un par atrás, el de adelante sigue faltando; con «disco» anotado, no se sabe de cuáles');
update public.mechanic_job_bikes set diagnosis_sheet_data = '{"front_brake": {"pad_wear_percent": 90, "notes": "Tipo de freno: V-Brake"}, "rear_brake": {"pad_wear_percent": 90}}'
 where id = pg_temp.id(601);
select is(pg_temp.missing(301), 'Patines de freno · Adelante · Cambio urgente', 'si lo anotado calza con lo puesto, se dice cuáles');

-- Una línea que alguien puso y sacó al rato no es una decisión.
select pg_temp.job(302, 32, '{"drivetrain": {"chain_wear_percent": 60}}');
select pg_temp.line(411, 302, 201, 'none', '10 minutes');
delete from public.mechanic_job_items where id = pg_temp.id(411);
select is(pg_temp.missing(302), 'Cadena · Gastada', 'corregir lo que se escribió no la da por resuelta');

-- 4. La pantalla, con lo que se está escribiendo.
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
create function pg_temp.screen(p_lines jsonb, p_sheet jsonb default '{"front_brake": {"pad_wear_percent": 60}, "rear_brake": {"pad_wear_percent": 60}}',
  p_job integer default 303, p_bike integer default 33) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.side, gap.quantity, gap.search, case when gap.job_bike_id is null then 'sin guardar' end), ', ')
    from public.job_diagnosis_gaps_v1(p_sheet, p_lines, pg_temp.id(p_job), pg_temp.id(p_bike)) gap;
$$;
select pg_temp.job(303, 33, '{}');
select is(pg_temp.screen('[]'), 'Pastillas o patines · Adelante y atrás · none · 2 · freno', 'lee la hoja como está en la pantalla, no la guardada');
select is(pg_temp.screen(jsonb_build_array(jsonb_build_object('product_id', pg_temp.id(202), 'item_type', 'product', 'name', 'Patín de freno MTB', 'side', 'front'))),
  'Patines de freno · Atrás · rear · 1 · patin freno', 'y las líneas sin guardar');
select is(pg_temp.screen('[{"name": "Pastillas que trajo", "side": "none"}]'), null, 'también las escritas a mano');
select is(pg_temp.screen('[]', '{"drivetrain": {"chain_wear_percent": 60}}', 999, 33), 'Cadena · none · 1 · cadena · sin guardar', 'un trabajo nuevo también');
select is(pg_temp.screen('{"no": "es una lista"}', '"nada"'), null, 'lo que no es una hoja no pide nada');

-- 4b. Con qué se resuelve.
select is((select string_agg(v.name || ': ' || coalesce(public.job_option_fits_internal(v.key, v.name, v.bike::jsonb)::text, '—'), ', ' order by v.n)
    from (values (1, 'chain:chain', 'CADENA 1/2 X 3/32 HV408', '{"speeds": 7}'), (2, 'chain:chain', 'CADENA 1/2"x11/128" 9VEL. Z9', '{"speeds": 7}'),
      (3, 'chain:chain', 'Cadena 1 Vel. HV-410', '{"speeds": 1}'), (4, 'chain:chain', 'CADENA X8 SILVER 8 VEL.', '{"speeds": 6}'),
      (5, 'chain:chain', 'CADENA X9 9 VEL. 11', '{"speeds": 9}'), (6, 'chain:chain', 'Cadena 9 vel', '{}'),
      (7, 'sprockets:sprockets', 'PIÑON FW-71 FOR 7 SPEED 14-28T', '{"speeds": 7}'), (8, 'sprockets:sprockets', 'Piñon 8V. (12-32)', '{"speeds": 7}'),
      (9, 'derailleur:shifting', 'Desviador Trasero TY500 6-7Veloc', '{"speeds": 7}'), (10, 'derailleur:shifting', 'CAMBIO ALTUS 7/8V. NEGRO', '{"speeds": 6}'),
      (11, 'shifter:shifting', 'Manillas SENSAH 8x3 Velocidades', '{"speeds": 8}')) v(n, key, name, bike)),
  'CADENA 1/2 X 3/32 HV408: true, CADENA 1/2"x11/128" 9VEL. Z9: false, Cadena 1 Vel. HV-410: true, CADENA X8 SILVER 8 VEL.: true, CADENA X9 9 VEL. 11: true, '
  || 'Cadena 9 vel: —, PIÑON FW-71 FOR 7 SPEED 14-28T: true, Piñon 8V. (12-32): false, Desviador Trasero TY500 6-7Veloc: true, CAMBIO ALTUS 7/8V. NEGRO: false, '
  || 'Manillas SENSAH 8x3 Velocidades: —', 'las velocidades, como las escribe el catálogo');
select is((select string_agg(v.name || ': ' || coalesce(public.job_option_fits_internal(v.key, v.name, v.bike::jsonb)::text, '—'), ', ' order by v.n)
    from (values (1, 'tire:tires', 'Neumatico CST 29x2.25', '{"wheel": "29"}'), (2, 'tire:tires', 'NEUM. (W) 29 x 2.25"', '{"wheel": "26"}'),
      (3, 'tire:tires', 'Neumatico 27,5x2.10', '{"wheel": "27.5"}'), (4, 'tire:tires', 'Neumatico 24x1-3/8', '{"wheel": "24"}'), (5, 'tire:tires', 'Neumatico 700x28c', '{"wheel": "700"}'),
      (6, 'tire:tires', 'Neumatico 29x2.25', '{}'), (7, 'rotor:brakes', 'Disco 160mm', '{"rotor": 160}'), (8, 'rotor:brakes', 'Rotor 180x2.3mm', '{"rotor": 160}'),
      (9, 'pads:brakes', 'PATIN RUTA', '{"road": false}'), (10, 'pads:brakes', 'PATIN MTB', '{"road": false}'), (11, 'pads:brakes', 'PATIN RUTA', '{}')) v(n, key, name, bike)),
  'Neumatico CST 29x2.25: true, NEUM. (W) 29 x 2.25": false, Neumatico 27,5x2.10: true, Neumatico 24x1-3/8: true, Neumatico 700x28c: true, Neumatico 29x2.25: —, '
  || 'Disco 160mm: true, Rotor 180x2.3mm: false, PATIN RUTA: false, PATIN MTB: true, PATIN RUTA: —', 'el aro, el disco y los patines de ruta');
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'DIAG-' || v.n, v.price, 0, false, 'product', v.active, pg_temp.id(v.cat), v.stock
  from (values (221, 'Cadena 9 vel', 18000, true, 101, 4), (222, 'Cadena 8 vel', 13000, true, 101, 2), (223, 'Cadena 8 vel vieja', 9000, false, 101, 9),
    (224, 'Pastilla de scooter eléctrico', 5000, true, 102, 3)) v(n, name, price, active, cat, stock);
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.id(1), pg_temp.id(33), '{"values": {"drivetrainConfig": "3x7"}}')
on conflict (bike_id) do update set technical_profile = excluded.technical_profile;
create function pg_temp.options(p_key text, p_search text, p_bike integer, p_quantity numeric default 1) returns text language sql as $$
  select string_agg(o.name || coalesce(' ' || o.stock, '') || coalesce(' ' || o.fits, ''), ', ')
    from public.job_diagnosis_gap_options_v1(p_key, p_search, pg_temp.id(p_bike), 'none', p_quantity) o;
$$;
select is(pg_temp.options('chain:chain', 'cadena', 33), 'Cadena 8 vel 2 true, Cadena plateada 0', 'para 7 velocidades: la que calza, la que no lo dice, y no la de 9');
select is(pg_temp.options('chain:chain', 'cadena', 40), 'Cadena 8 vel 2, Cadena 9 vel 4, Cadena plateada 0', 'sin ficha van todas, primero las que hay');
select is(pg_temp.options('chain:chain', 'cadena', 40, 3), 'Cadena 9 vel 4, Cadena 8 vel 2, Cadena plateada 0', 'y si hacen falta tres, primero la que alcanza');
select is(pg_temp.options('pads:brakes', 'freno', 40), 'Patín de freno MTB 0, Pastillas de disco 0', 'sin saber cuáles lleva, de los dos');
select is(pg_temp.options('pads:brakes', 'patin freno', 40), 'Patín de freno MTB 0', 'con patines, patines');
select is(pg_temp.options('pads:brakes', 'pastilla freno', 40), 'Pastillas de disco 0', 'con disco, pastillas, y no las de un scooter');
select is(pg_temp.options('brake:brakes', 'freno', 40), 'Mantención de freno', 'un servicio, de su parte');
select is(pg_temp.options('cualquier:cosa', null, 40), null, 'y de lo que no se pide, nada');

-- 5. «No hace falta».
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(603), 'pads:brakes', 'Pastillas o patines', 'Gastadas') $$, 'se marca');
select is(pg_temp.screen('[]'), null, 'y deja de pedirlo');
select is(pg_temp.screen('[]', '{"front_brake": {"pad_wear_percent": 90}}'), 'Pastillas o patines · Adelante · front · 1 · freno', 'si el diagnóstico empeora, vuelve a pedirlo');
select is((select string_agg(origin || ' ' || (dismissed_by = pg_temp.id(11))::text, ',') from public.mechanic_job_declined_items where job_id = pg_temp.id(303)), 'sheet true', 'queda quién lo dijo');
select is((select count(*)::int from public.mechanic_job_line_approvals_v1(pg_temp.id(303))), 0, 'no es una línea que el cliente no aceptó');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(603), 'pads:brakes', 'Pastillas o patines', 'Gastadas', false) $$, 'se deshace');
select is(pg_temp.screen('[]'), 'Pastillas o patines · Adelante y atrás · none · 2 · freno', 'y vuelve');
select throws_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(603), 'cualquier:cosa', 'X', 'Y') $$, '22023', 'Eso no lo pide el diagnóstico.', 'sólo lo que la hoja pide');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select throws_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(603), 'pads:brakes', 'X', 'Y') $$, 'P0002', 'Esa bicicleta ya no está en el trabajo.', 'el taller vecino no marca nada');
select is(pg_temp.options('chain:chain', 'cadena', 33), null, 'ni ve el catálogo de éste');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is(pg_temp.screen('[]'), null, 'sin sesión no se lee');
select is(pg_temp.options('chain:chain', 'cadena', 33), null, 'ni se ve el catálogo');
select throws_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(603), 'pads:brakes', 'X', 'Y') $$, '42501', 'Se necesita una sesión del taller.', 'ni se marca');

-- 6. Lo que la bici se llevó sin hacer.
create function pg_temp.undone(p_bike integer, p_job integer default null) returns text language sql as $$
  select string_agg(concat_ws(' · ', w.job_number, w.basis, w.name, w.detail, w.reason, coalesce(w.total::int::text, 'sin precio')), ', ' order by w.job_number, w.name)
    from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(p_bike)], case when p_job is null then null else pg_temp.id(p_job) end) w;
$$;
select pg_temp.job(304, 34, '{"drivetrain": {"chain_wear_percent": 85, "chain_lubrication_status": "dirty"}, "rear_brake": {"symptom_keys": ["noise"]}}', 'EN_CURSO', '30 days');
select is(pg_temp.undone(34), null, 'mientras está en el taller es cosa de su trabajo');
select pg_temp.status(304, 'ENTREGADO');
select is(pg_temp.undone(34), 'PG-DIAG-304 · sheet · Cadena · Muy gastada · sin precio', 'al entregarla queda la cadena; la suciedad y el ruido eran de ese día');
select is((select item->'gap'->>'job_bike_id' || ' ' || (item#>>'{gap,key}') || ' ' || (item#>>'{gap,search}') from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(34)])),
  pg_temp.id(604)::text || ' chain:chain cadena', 'con lo que hace falta para ponerla');
select pg_temp.job(305, 34, '{}', 'DIAGNOSTICO', '1 day');
select is(pg_temp.undone(34, 305), 'PG-DIAG-304 · sheet · Cadena · Muy gastada · sin precio', 'cuando vuelve, sale en su trabajo nuevo');
update public.mechanic_job_bikes set diagnosis_sheet_data = '{"drivetrain": {"chain_wear_percent": 10}}' where id = pg_temp.id(605);
select is(pg_temp.undone(34, 305), null, 'si hoy la miran y está buena, vale lo de hoy');
update public.mechanic_job_bikes set diagnosis_sheet_data = '{}' where id = pg_temp.id(605);
select pg_temp.line(421, 305, 201);
select is(pg_temp.undone(34, 305), null, 'y si hoy se la ponen, ya no le falta');
delete from public.mechanic_job_items where id = pg_temp.id(421);
select is(pg_temp.undone(34, 305), 'PG-DIAG-305 · job · Cadena plateada · 16000', 'ofrecida y sacada hoy, sale una vez y con su precio');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select pg_temp.job(306, 35, '{"drivetrain": {"chain_wear_percent": 85}}', 'ENTREGADO', '40 days');
select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(606), 'chain:chain', 'Cadena', 'Muy gastada');
select is(pg_temp.undone(35), null, '«Ya no corre» también vale para lo que pidió el diagnóstico');
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active)
values (pg_temp.id(225), pg_temp.id(1), 'Volante 170 mm', 'DIAG-225', 90000, 0, false, 'product', true);
select pg_temp.job(310, 39, '{"front_brake": {"pad_wear_percent": 90}, "drivetrain": {"chain_wear_percent": 60}}', 'EN_CURSO', '20 days');
select pg_temp.line(451, 310, 201), pg_temp.line(452, 310, 225);
delete from public.mechanic_job_items where id in (pg_temp.id(451), pg_temp.id(452));
select pg_temp.status(310, 'ENTREGADO');
select is((select string_agg(w.name, ', ' order by w.n)
    from (select row_number() over () as n, u.name from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(39)]) u) w),
  'Pastillas o patines, Cadena plateada, Volante 170 mm', 'primero lo que pidió el diagnóstico, después lo que tiene un motivo y al final lo demás');

-- 7. «Hoy» y el asistente.
select pg_temp.job(307, 36, '{"front_brake": {"pad_wear_percent": 60}, "rear_brake": {"pad_wear_percent": 60}}', 'EN_CURSO');
select pg_temp.line(431, 307, 211);
select pg_temp.job(308, 37, '{"drivetrain": {"chain_wear_percent": 60}}', 'FINALIZADO');
select pg_temp.line(441, 308, 211);
create temp table hoy as
select r.item->>'kind' as kind, r.item->'data' as data
  from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(11), now())) r(item);
select is((select data#>'{missing,asks}' from hoy where data#>>'{job,id}' = pg_temp.id(307)::text),
  '[{"name": "Pastillas o patines", "detail": "Adelante y atrás", "reason": "Gastadas", "quantity": 2}]'::jsonb, 'el trabajo en curso dice qué le falta');
select ok((select public.agent_today_line_internal(kind, data, now(), 'America/Santiago') from hoy where data#>>'{job,id}' = pg_temp.id(307)::text)
  like '%el diagnóstico pide y no está: Pastillas o patines (Gastadas adelante y atrás)%', 'y el asistente lo lee en su renglón');
select is((select data->'pending' from hoy where data#>>'{job,id}' = pg_temp.id(308)::text),
  '{"count": 0, "total": 0, "lines": [], "asks": [{"name": "Cadena", "reason": "Gastada", "quantity": 1}]}'::jsonb, 'al retirar, lo que se lleva sin hacer');
select ok((select public.agent_today_line_internal(kind, data, now(), 'America/Santiago') from hoy where data#>>'{job,id}' = pg_temp.id(308)::text)
  like '%quedó sin hacer: Cadena (Gastada), no se le ofreció', 'sin inventarle un precio');
select is(public.agent_today_undone_text_internal('{"total": 36000, "asks": [{"name": "Patines de freno", "reason": "Cambio urgente", "detail": "Adelante"}],
    "lines": [{"name": "Cadena", "reason": "Gastada", "total": 16000, "told": true}, {"name": "Centrado de rueda", "total": 20000, "told": false}]}'),
  'quedó sin hacer: Patines de freno (Cambio urgente adelante), Cadena (Gastada), Centrado de rueda, costaría $36.000 más patines de freno', 'junto con lo que se sacó');
select is(public.agent_today_undone_text_internal('{"lines": [], "total": 0}'), null, 'y sin nada, nada');
select ok(public.agent_today_line_internal('job_quote', '{"customer": {"name": "Persona Uno"}, "job": {"step": "wait_answer", "number": "PG-1"},
    "missing": {"sent": "2026-12-16T20:41:00Z", "asks": [{"name": "Cadena", "reason": "Gastada"}]}}', now(), 'America/Santiago')
  = 'Completar el presupuesto de Persona · PG-1 · el diagnóstico pide y no está: Cadena (Gastada)', 'un presupuesto que salió incompleto se completa');

-- El presupuesto que salió sin la cadena vuelve a la lista, con su tarea en la misma
-- tarjeta: la tarea apura más, y en su grupo el que sube es el trabajo.
select pg_temp.job(311, 40, '{"drivetrain": {"chain_wear_percent": 85}}', 'ESPERANDO_APROBACION');
select pg_temp.line(461, 311, 211);
set local session_replication_role = replica;
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel, source_id, source_at, state, available_at, expires_at, sent_at)
values (pg_temp.id(801), pg_temp.id(1), pg_temp.id(311), pg_temp.id(21), 'quote_ready', 'whatsapp', pg_temp.id(801), now() - interval '1 day', 'sent',
  now() - interval '1 day', now(), now() - interval '1 day');
set local session_replication_role = origin;
create temp view lista as
select i.n, i.item->>'kind' as kind, i.item->>'group' as grp, i.item->'missing' as missing, i.item->'tasks' as tasks, coalesce(i.item#>>'{job,id}', '') as job_id
  from jsonb_array_elements(public.agent_today_v1()->'items') with ordinality i(item, n);
select is((select kind || ' ' || grp || ' ' || (missing ? 'sent')::text || ' ' || (missing#>>'{asks,0,name}') from lista where job_id = pg_temp.id(311)::text),
  'job_quote first true Cadena', 'el que salió sin lo que pide el diagnóstico vuelve para completarlo');
insert into public.smart_tasks (id, tenant_id, title, task_kind, visibility, status, priority, due_date, linked_job_id, created_by) values
  (pg_temp.id(701), pg_temp.id(1), 'Sumar la cadena', 'task', 'team', 'pending', 'normal', now() + interval '1 hour', pg_temp.id(311), pg_temp.id(11)),
  (pg_temp.id(702), pg_temp.id(1), 'Barrer', 'task', 'team', 'pending', 'normal', now() + interval '2 hours', null, pg_temp.id(11));
select is((select string_agg(kind || coalesce(' con ' || (tasks#>>'{0,title}'), ''), ' | ' order by n) from lista where grp = 'first' and (job_id = pg_temp.id(311)::text or kind = 'task')),
  'task | job_quote con Sumar la cadena | task', 'la tarea y su trabajo, juntos, y después lo demás');
set local session_replication_role = replica;
update public.workshop_customer_notices set sent_at = now() - interval '5 days' where id = pg_temp.id(801);
set local session_replication_role = origin;
select isnt((select min(kind) from lista where job_id = pg_temp.id(311)::text and kind <> 'task'), 'job_quote', 'a los cuatro días ya no es por eso');

-- Si la regla falla, las tarjetas salen igual.
create or replace function public.job_gaps_internal(p_tenant_id uuid, p_job_ids uuid[], p_later boolean default false)
returns table (job_id uuid, job_bike_id uuid, bike_id uuid, ord integer, key text, name text, detail text, reason text,
  side text, quantity integer, service boolean, search text, part text) language plpgsql stable as $$ begin raise exception 'se cayó'; end $$;
select is((select string_agg(r.item->>'kind', ',' order by r.item#>>'{data,job,number}')
     from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(11), now())) r(item)
    where r.item#>>'{data,job,id}' in (pg_temp.id(307)::text, pg_temp.id(308)::text)),
  (select string_agg(kind, ',' order by data#>>'{job,number}') from hoy where data#>>'{job,id}' in (pg_temp.id(307)::text, pg_temp.id(308)::text)),
  'las dos tarjetas siguen');

select * from finish();
rollback;
