begin;
select no_plan();

-- Lo que pidió el cliente y ninguna línea resuelve (20261218170000). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5c40000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. Lo que se pide, leído como lo dice el taller.
create function pg_temp.lee(p_text text) returns text language sql as $$
  select coalesce(string_agg(a.kind || ' ' || a.key || case when a.side <> 'none' then '@' || a.side else '' end,
                             ' | ' order by a.ord), '')
    from public.job_request_asks_internal(p_text) a $$;
select is(pg_temp.lee('Reponer rayos atras, centrado y diagnostico completo'),
  'change spokes:truing@rear | service wheel:truing@rear | full full', 'los rayos piden rayos; el centrado, aparte');
select is(pg_temp.lee('Revisión de freno delantero [disco]'), 'review brake:brakes@front', 'el tipo de freno no pide revisar el disco');
select is(pg_temp.lee('LIMPIEZA COMPLETA DE LA BICICLETA. [SISTEMA DE TRANSMISIÓN, MARCO Y RUEDAS]'), 'service wash:cleaning',
  'lo que sigue a una limpieza es lo que se limpia');
select is(pg_temp.lee('Limpieza de transmisión +Cambio de cámara'), 'service dirt:cleaning | change tube:tubes',
  'un verbo nuevo es otro pedido');
select is(pg_temp.lee('CAMBIO DE CAMARA TRASERA'), 'change tube:tubes@rear', 'lo anterior sigue igual');
select is(pg_temp.lee('CAMBIAR PIOLA DEL FRENO TRASERO+INSTALACION DE FUNDA'), 'change brake_cables:brakes@rear',
  'la funda es de la piola que se acaba de nombrar');
select is(pg_temp.lee('CAMBIO DE PIOLA DE FRENO + FUNDA DE CAMBIO'), 'change brake_cables:brakes | change cables:shifting',
  'la que dice de qué es, es de eso');
select is(pg_temp.lee('MANTENCIÓN DE FRENOS + CAMBIO DE FUNDA'), 'service brake:brakes@both | change cables:shifting',
  'sin una piola antes, sigue como estaba');

-- 2. Qué líneas lo resuelven.
create function pg_temp.faltan(p_text text, p_lines jsonb, p_sheet jsonb default null) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason, gap.quantity), ', ' order by gap.ord)
    from public.job_request_gaps_internal(p_text, p_sheet, true, p_lines) gap $$;
select is(pg_temp.faltan('CAMBIO DE CAMARA TRASERA', '[]'), 'Cámara · Atrás · Cambio pedido · 1', 'sin líneas, falta');
select is(pg_temp.faltan('CAMBIO DE CAMARA TRASERA',
    '[{"path": "componentes / ruedas / camaras", "part": "tires", "service": false, "side": "rear", "name": "camara 29 x 1.75"}]'),
  null, 'la cámara la resuelve');
select is(pg_temp.faltan('CAMBIO DE CAMARA TRASERA',
    '[{"path": "componentes / ruedas / camaras", "part": "tires", "service": false, "side": "front", "name": "camara 29 x 1.75"}]'),
  'Cámara · Atrás · Cambio pedido · 1', 'la de adelante no resuelve la de atrás');
select is(pg_temp.faltan('CAMBIO DE CAMARA TRASERA',
    '[{"path": "servicio / ruedas", "part": "tires", "service": true, "side": "none", "name": "cambio de camara (no incluye camara)"}]'),
  null, 'la cámara que trae el cliente: basta el servicio de cambiarla');
select is(pg_temp.faltan('CAMBIO DE MAZA TRASERA',
    '[{"path": "servicio / ruedas", "part": "hubs", "service": true, "side": "rear", "name": "mantencion de maza"}]'),
  'Maza · Atrás · Cambio pedido · 1, Enrayado · Atrás · Servicio pedido · 1', 'una mantención no cambia la maza, y la nueva se enraya');
select is(pg_temp.faltan('MANTENCIÓN DE MAZA TRASERA',
    '[{"path": "servicio / ruedas", "part": "hubs", "service": true, "side": "rear", "name": "mantencion de maza"}]'),
  null, 'pero sí la mantiene');
select is(pg_temp.faltan('REVISIÓN DE FRENOS', '[]'), 'Freno · Adelante y atrás · Revisión pedida · 2', 'los dos frenos, una fila');
select is(pg_temp.faltan('REVISIÓN DE FRENOS',
    '[{"path": "servicio / frenos", "part": "brakes", "service": true, "side": "front", "name": "regulacion de frenos"}]'),
  'Freno · Atrás · Revisión pedida · 1', 'un freno arreglado no resuelve el otro');
select is(pg_temp.faltan('REVISIÓN DE FRENOS', '[]', '{"front_brake": {"pad_wear_percent": 20}, "rear_brake": {"pad_wear_percent": 20}}'),
  null, 'lo que la hoja ya miró está revisado');
select is(pg_temp.faltan('REVISIÓN DE FRENOS', '[]', '{"front_brake": {"pad_wear_percent": 20}}'),
  'Freno · Atrás · Revisión pedida · 1', 'pero sólo en el lado que miró');
select is(pg_temp.faltan('REVISIÓN DE MAZA TRASERA', '[]', '{"front_wheel": {"hub_bearing_condition": "ok"}}'),
  'Maza · Atrás · Revisión pedida · 1', 'la maza de adelante no es la de atrás');
select is(pg_temp.faltan('CAMBIO DE PASTILLAS DELANTERAS', '[]', '{"front_brake": {"pad_wear_percent": 60}}'),
  null, 'si la hoja dice algo de esa pieza, el aviso es el de la hoja');
select is(pg_temp.faltan('DIAGNÓSTICO COMPLETO', '[]'), 'Diagnóstico completo · Pedido · 1', 'el diagnóstico sin hacer falta');
select is(pg_temp.faltan('DIAGNÓSTICO COMPLETO', '[]', '{"drivetrain": {"chain_wear_percent": 10}}'), null, 'con la hoja mirada, está');
select is(pg_temp.faltan('DIAGNÓSTICO COMPLETO',
    '[{"path": "servicio / limpieza", "part": "cleaning", "service": true, "side": "none", "name": "limpieza del sistema de transmision"}]'),
  null, 'o con lo que se presupuestó');
select is(pg_temp.faltan('CAMBIO DE CADENA Y LIMPIEZA DE PIÑON',
    '[{"path": "componentes / transmision / cadenas", "part": "chain", "service": false, "side": "none", "name": "cadena 116"},
      {"path": "servicio / limpieza", "part": "cleaning", "service": true, "side": "none", "name": "limpieza del sistema de transmision"}]'),
  null, 'la limpieza de la transmisión limpia el piñón');
select is(pg_temp.faltan('REVISIÓN DE DIRECCIÓN + CAMBIO DE PUÑOS',
    '[{"path": "servicio / mantenciones", "part": null, "whole": true, "service": true, "side": "none", "name": "mantencion full"}]'),
  'Puños · Cambio pedido · 1', 'una mantención completa revisa, pero no trae los puños');
select is(pg_temp.faltan('CAMBIO DE PUÑOS', '[{"path": null, "part": null, "service": false, "side": "none", "name": "punos del cliente"}]'),
  null, 'una línea escrita a mano dice lo que es');
select is(pg_temp.faltan('guardar bici para retirar mañana', '[]'), null, 'lo que no es una pieza no falta');
select is(pg_temp.faltan('CAMBIO DE PASTILLAS',
    '[{"path": null, "part": "brakes", "service": true, "side": "none", "name": "pastillas para freno deore"}]'),
  null, 'anotada como servicio, pero con el nombre de la pieza: es la pieza');
select is(pg_temp.faltan('CAMBIO DE PASTILLAS',
    '[{"path": null, "part": "brakes", "service": true, "side": "none", "name": "ajuste de pastillas"}]'),
  'Pastillas · Cambio pedido · 1', 'ajustarlas a mano no es cambiarlas');
select is(pg_temp.faltan('INFLAR RUEDAS',
    '[{"path": "servicio / ruedas", "part": null, "service": true, "side": "none", "name": "inflado de rueda"}]'),
  null, 'inflar es inflar');
select is(pg_temp.faltan('CAMBIO DE NEUMÁTICO',
    '[{"path": "accesorios / bombines", "part": null, "service": false, "side": "none", "name": "inflador de mano"}]'),
  'Neumático · Cambio pedido · 1', 'un inflador no es un neumático');
select is(pg_temp.faltan('COTIZACIÓN POR ARMADO DE BICICLETA',
    '[{"path": "servicio / armado", "part": null, "service": true, "side": "none", "name": "armado de bicicleta"}]'),
  null, 'el armado pedido es el armado');

-- 3. Un taller de verdad.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pedido', 'pedido@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'equipo-pedido@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Pedido', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 33) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(102), pg_temp.id(1), 'Ruedas', 'Servicio / Ruedas');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Ruedas / Cámaras'), (102, 'Servicio / Ruedas')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PED-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'CAMARA 29 X 1.75/2.35 V/AMERICANA 48mm', 9000, false, 101, 4),
               (202, 'CAMARA 26 X 1.50/2.20 V/AUTO 48MM', 8000, false, 101, 9),
               (211, 'Cambio de cámara (no incluye cámara)', 1990, true, 102, null)) v(n, name, price, service, cat, stock);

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
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.missing(p_job integer) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ' order by gap.ord)
    from public.job_request_gaps_saved_internal(pg_temp.id(1), array[pg_temp.id(p_job)]) gap $$;

select pg_temp.job(41, 31, 'CAMBIO DE CAMARA TRASERA');
select pg_temp.job(42, 32, 'REVISIÓN DE FRENOS');
select is(pg_temp.missing(41), 'Cámara · Atrás · Cambio pedido', 'recién recibida, falta lo pedido');
update public.mechanic_job_bikes set work_requested = 'CAMBIO DE CAMARA DELANTERA' where id = pg_temp.id(341);
select is(pg_temp.missing(41), 'Cámara · Adelante · Cambio pedido', 'lo escrito en la bici manda sobre el del trabajo');
select pg_temp.line(501, 41, 201, 'front');
select is(pg_temp.missing(41), null, 'con la cámara en el presupuesto, ya no falta');
insert into public.mechanic_job_declined_items (tenant_id, job_id, item_id, job_bike_id, bike_id, product_name, item_type, quantity,
  unit_price, total_price, item, note, operation_key, origin, dismissed_at)
values (pg_temp.id(1), pg_temp.id(42), md5('gap:' || pg_temp.id(342) || ':brake:brakes')::uuid, pg_temp.id(342), pg_temp.id(32), 'Freno',
  'service', 1, 0, 0, '{"gap": "brake:brakes"}', 'Revisión pedida', 'gap:' || pg_temp.id(342) || ':brake:brakes', 'sheet', now());
select is(pg_temp.missing(42), null, '«No hace falta» lo apaga');
select is((select count(*)::integer from public.job_request_gaps_saved_internal(pg_temp.id(2), array[pg_temp.id(41), pg_temp.id(42)])),
  0, 'otro taller no ve nada');

-- La instalación de lo que trajo el cliente se cobra como mano de obra general.
select pg_temp.job(43, 33, 'INSTALACIÓN NUEVA DE TRANSMISIÓN + REVISIÓN DE FRENO DELANTERO');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.id(503), pg_temp.id(1), pg_temp.id(43), 'Mecánica media', 'service', 3, 5000, 15000, 'none');
select is(pg_temp.missing(43), 'Transmisión · Cambio pedido, Freno · Adelante · Revisión pedida',
  'armando el presupuesto, lo pedido se sigue viendo');
update public.mechanic_jobs j set status = 'COMENZAR', status_id = (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'COMENZAR')
 where j.id = pg_temp.id(43);
select is(pg_temp.missing(43), 'Freno · Adelante · Revisión pedida', 'en el taller, esa mano de obra es el cambio; lo que había que mirar sigue');

-- 4. Con qué se resuelve: la cámara que calza con el aro de la bici.
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select is((select string_agg(o.name, ' | ' order by o.name) from public.job_diagnosis_gap_options_v1('tube:tubes', 'camara', pg_temp.id(33), 'rear', 1) o),
  'CAMARA 29 X 1.75/2.35 V/AMERICANA 48mm', 'sólo la del aro 29, aunque la de 26 tenga más stock');
select ok(public.job_option_fits_internal('tire:tires', 'NEUMATICO 29 X 2.10', '{"wheel": "29"}'), 'el neumático sigue igual');
select set_config('request.jwt.claims', '{}', true);

-- 5. Es interna.
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['job_request_rules_internal()', 'job_request_gaps_internal(text,jsonb,boolean,jsonb)',
       'job_request_gaps_saved_internal(uuid,uuid[],boolean)', 'job_request_asks_internal(text)', 'is_general_labour_internal(text)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  null, 'ninguna sesión la llama');

select * from finish();
rollback;
