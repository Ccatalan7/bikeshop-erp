-- 20261222232000 y 20261222233000. La memoria de la bici se calcula desde sus trabajos: la misma historia da
-- siempre lo mismo.
begin;
select plan(80);
create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('9f0d0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.id(1), 'Memoria', 'memoria@example.invalid', 'America/Santiago'), (pg_temp.id(2), 'Otro', 'otro@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'memoria@example.invalid', '', now(), '{}', '{}', now(), now()),
  (pg_temp.id(12), 'authenticated', 'authenticated', 'otro@example.invalid', '', now(), '{}', '{}', now(), now());
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(101), pg_temp.id(1), 'Persona', true);

create function pg_temp.template(family text) returns uuid language sql as $$
  select id from public.spec_templates where technical_family = family and is_active and tenant_id is null order by key limit 1
$$;
insert into public.products (id, tenant_id, name, sku, price, spec_template_id) values
  (pg_temp.id(601), pg_temp.id(1), 'Pastilla Freno Disco Orgánica', 'MEM-1', 9000, pg_temp.template('brake_pad')),
  (pg_temp.id(602), pg_temp.id(1), 'Maza Trasera Disco para Piñón con hilo', 'MEM-2', 19000, pg_temp.template('hub')),
  (pg_temp.id(603), pg_temp.id(1), 'Cámara 29', 'MEM-3', 7000, pg_temp.template('tube')),
  (pg_temp.id(604), pg_temp.id(1), 'Cadena A', 'MEM-4', 9000, pg_temp.template('chain')),
  (pg_temp.id(605), pg_temp.id(1), 'Cadena B', 'MEM-5', 9500, pg_temp.template('chain')),
  (pg_temp.id(606), pg_temp.id(1), 'Líquido de freno', 'MEM-6', 5000, pg_temp.template('brake_fluid')),
  (pg_temp.id(607), pg_temp.id(1), 'Luz trasera con cadena', 'MEM-7', 5000, pg_temp.template('light')),
  (pg_temp.id(609), pg_temp.id(1), 'Desviador 8 Velocidades', 'MEM-9', 25000, pg_temp.template('rear_derailleur'));

-- Una bici, un trabajo con su fecha de llegada (terminó ese mismo día) y sus líneas.
create function pg_temp.bike(b integer) returns void language sql as $$
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(300 + b), pg_temp.id(1), pg_temp.id(101), 'Oxford', 'Merak ' || b)
$$;
create function pg_temp.status_of(said text) returns uuid language sql as $$
  select id from public.job_statuses where tenant_id = pg_temp.id(1) and code = said
$$;
create function pg_temp.job(n integer, b integer, said text, at timestamptz, sheet jsonb default null, asked text default null, wrote text default null)
returns void language plpgsql as $$
begin
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, total_cost, created_by, arrival_date, completed_at)
  values (pg_temp.id(200 + n), pg_temp.id(1), 'PG-MEM-' || n, pg_temp.id(101), pg_temp.id(300 + b), 'work_order', said, pg_temp.status_of(said), 'NORMAL', asked, 0,
    pg_temp.id(11), at, case when said in ('FINALIZADO', 'ENTREGADO') then at end);
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values (pg_temp.id(400 + n), pg_temp.id(1), pg_temp.id(200 + n), pg_temp.id(300 + b)) on conflict do nothing;
  update public.mechanic_job_bikes set work_requested = asked, diagnosis = wrote, diagnosis_sheet_data = coalesce(sheet, diagnosis_sheet_data)
   where job_id = pg_temp.id(200 + n);
end $$;
create function pg_temp.becomes(n integer, said text) returns void language sql as $$
  update public.mechanic_jobs set status = said, status_id = pg_temp.status_of(said) where id = pg_temp.id(200 + n)
$$;
-- El comando real de Eliminar y Restaurar.
create function pg_temp.archive(n integer, gone boolean) returns void language sql as $$
  select public.set_mechanic_job_archived(pg_temp.id(200 + n), gone, 'Prueba de la memoria', 'memoria-' || n || gone)
$$;
create function pg_temp.line(job integer, line integer, product integer, side text default 'none', many numeric default 1, own boolean default true)
returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, product_name, quantity, unit_price, total_price, item_type, location_key)
  select pg_temp.id(line), pg_temp.id(1), pg_temp.id(200 + job), case when own then (select id from public.mechanic_job_bikes where job_id = pg_temp.id(200 + job) limit 1) end,
         p.id, p.name, many, p.price, p.price * many, 'product', side from public.products p where p.id = pg_temp.id(product)
$$;
create function pg_temp.work(job integer, line integer, name text, side text default 'none', answers jsonb default '{}') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_name, quantity, unit_price, total_price, item_type, location_key, service_configuration_data)
  select pg_temp.id(line), pg_temp.id(1), pg_temp.id(200 + job), (select id from public.mechanic_job_bikes where job_id = pg_temp.id(200 + job) limit 1),
         name, 1, 1000, 1000, 'service', side, answers
$$;
create function pg_temp.has(b integer) returns text language sql as $$
  select coalesce(string_agg((p ->> 'system') || ' ' || (p ->> 'slot') || ': ' || (p ->> 'name') || case p ->> 'quantity' when '1' then '' else ' ×' || (p ->> 'quantity') end, ' | '
           order by p ->> 'system', p ->> 'slot', p ->> 'name'), '-')
    from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(300 + b)) -> 'parts') p
$$;
create function pg_temp.state(b integer, what text) returns text language sql as $$
  select coalesce((select concat_ws(' ', s ->> 'status', '[' || (s ->> 'job_number') || ']', s ->> 'note')
    from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(300 + b)) -> 'systems') s where s ->> 'system' = what), 'sin estado')
$$;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true),
       set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);

-- Las piezas, por su ficha -----------------------------------------------------------------
select pg_temp.bike(1), pg_temp.job(1, 1, 'ENTREGADO', '2026-03-10 12:00-03'),
       pg_temp.line(1, 501, 601, 'front'), pg_temp.line(1, 502, 602), pg_temp.line(1, 503, 603, 'none', 2), pg_temp.line(1, 504, 606), pg_temp.line(1, 505, 607);
select is(pg_temp.has(1), 'front_brake brake_pad: Pastilla Freno Disco Orgánica | rear_wheel hub: Maza Trasera Disco para Piñón con hilo | wheels tube: Cámara 29 ×2',
  'cada pieza por su familia: ni la pastilla es disco, ni la maza es piñón, ni la luz es cadena, y el líquido no queda puesto');
select is(public.bike_memory_v1(pg_temp.id(301)), public.bike_memory_v1(pg_temp.id(301)), 'preguntar dos veces da lo mismo');

-- Marzo se escribe antes que enero.
select pg_temp.bike(2), pg_temp.job(3, 2, 'ENTREGADO', '2026-03-20 12:00-03'), pg_temp.line(3, 512, 605),
       pg_temp.job(2, 2, 'ENTREGADO', '2026-01-10 12:00-03'), pg_temp.line(2, 511, 604);
select is(pg_temp.has(2), 'drivetrain chain: Cadena B', 'queda la de marzo aunque enero se haya escrito después');
select is((select gone_at from public.bike_parts_internal(pg_temp.id(1), array[pg_temp.id(302)]) where line_id = pg_temp.id(511)), '2026-03-20 12:00-03'::timestamptz, 'y la de enero salió en marzo');
select pg_temp.becomes(3, 'EN_CURSO');
select is(pg_temp.has(2), 'drivetrain chain: Cadena A', 'si marzo se reabre, vuelve la de enero');
select pg_temp.becomes(3, 'ENTREGADO');
select pg_temp.archive(3, true);
select is(pg_temp.has(2), 'drivetrain chain: Cadena A', 'si marzo se archiva, también');
select pg_temp.archive(3, false);
select is(pg_temp.has(2), 'drivetrain chain: Cadena B', 'y al restaurarlo vuelve la de marzo');
select pg_temp.line(3, 513, 604);
select is(pg_temp.has(2), 'drivetrain chain: Cadena A', 'dos en el mismo trabajo: queda la última línea');

-- Adelante, atrás y sin decir.
select pg_temp.bike(3), pg_temp.job(4, 3, 'ENTREGADO', '2026-04-01 12:00-03'), pg_temp.line(4, 521, 603);
select is(pg_temp.has(3), 'wheels tube: Cámara 29', 'una cámara sin lado');
select pg_temp.job(5, 3, 'ENTREGADO', '2026-05-01 12:00-03'), pg_temp.line(5, 522, 603, 'front');
select is(pg_temp.has(3), 'front_wheel tube: Cámara 29 | wheels tube: Cámara 29', 'la de adelante no saca a la que no se sabe dónde va');
select pg_temp.job(6, 3, 'ENTREGADO', '2026-06-01 12:00-03'), pg_temp.line(6, 523, 603, 'rear');
select is(pg_temp.has(3), 'front_wheel tube: Cámara 29 | rear_wheel tube: Cámara 29', 'con las dos puestas ya no cabe');
select pg_temp.job(7, 3, 'ENTREGADO', '2026-07-01 12:00-03'), pg_temp.line(7, 524, 603);
select is(pg_temp.has(3), 'rear_wheel tube: Cámara 29 | wheels tube: Cámara 29', 'otra sin lado: caben dos y sale la más antigua');
select pg_temp.job(8, 3, 'ENTREGADO', '2026-08-01 12:00-03'), pg_temp.line(8, 525, 603), pg_temp.line(8, 526, 603);
select is((select string_agg(job_number, ' ') from public.bike_parts_internal(pg_temp.id(1), array[pg_temp.id(303)]) where gone_by is null), 'PG-MEM-8 PG-MEM-8', 'dos líneas sin lado son las dos cámaras');
select pg_temp.job(9, 3, 'ENTREGADO', '2026-09-01 12:00-03'), pg_temp.line(9, 527, 603, 'none', 2);
select is(pg_temp.has(3), 'wheels tube: Cámara 29 ×2', 'y un par las reemplaza a las dos');
select pg_temp.job(10, 3, 'ENTREGADO', '2026-10-01 12:00-03'), pg_temp.line(10, 528, 603, 'rear');
select is(pg_temp.has(3), 'front_wheel tube: Cámara 29 | rear_wheel tube: Cámara 29', 'después de cambiar la de atrás, del par queda la de adelante');

select pg_temp.bike(9), pg_temp.job(25, 9, 'ENTREGADO', '2026-01-01 12:00-03'), pg_temp.line(25, 581, 603, 'none', 2),
       pg_temp.job(26, 9, 'ENTREGADO', '2026-02-01 12:00-03'), pg_temp.line(26, 582, 603);
select is(pg_temp.has(9), 'wheels tube: Cámara 29 | wheels tube: Cámara 29', 'y si no se dijo cuál se cambió, queda una de cada una, sin inventar el lado');

-- Lo que no quedó puesto: abierto, de General, pendiente. Y el trabajo antiguo.
select pg_temp.bike(4), pg_temp.job(11, 4, 'EN_CURSO', '2026-04-01 12:00-03'), pg_temp.line(11, 531, 604);
select is(pg_temp.has(4), '-', 'un trabajo sin terminar no pone nada');
select pg_temp.job(12, 4, 'ENTREGADO', '2026-04-02 12:00-03'), pg_temp.line(12, 532, 605, 'none', 1, false);
select is(pg_temp.has(4), '-', 'lo de General lo compró el cliente aparte');
select pg_temp.job(13, 4, 'ENTREGADO', '2026-04-03 12:00-03'), pg_temp.line(13, 533, 604);
insert into public.supply_needs (id, tenant_id, origin_kind, original_description, quantity, mechanic_job_id, product_id, identity_state, usage_state, supply_state, job_move_left_open)
values (pg_temp.id(701), pg_temp.id(1), 'mechanic_job', 'Cadena A', 1, pg_temp.id(213), pg_temp.id(604), 'confirmed', 'pending', 'open', true);
select is(pg_temp.has(4), '-', 'lo que el trabajo dejó pendiente no se puso');
update public.supply_needs set usage_state = 'installed', supply_state = 'covered', job_move_left_open = false where id = pg_temp.id(701);
select is(pg_temp.has(4), 'drivetrain chain: Cadena A', 'y cuando se pone, aparece');
delete from public.mechanic_job_bikes where job_id = pg_temp.id(212);
select is((select gone_by from public.bike_parts_internal(pg_temp.id(1), array[pg_temp.id(304)]) where line_id = pg_temp.id(532)), pg_temp.id(533),
  'un trabajo antiguo, sin fila por bici, es de la bici de la cabecera y cuenta en el orden');

-- El estado, por lo que miró la hoja --------------------------------------------------------
select pg_temp.bike(5), pg_temp.job(14, 5, 'ENTREGADO', '2026-02-01 12:00-03', null, 'Cambio de cadena', 'Cadena mala, frenos pésimos');
select is(public.bike_memory_v1(pg_temp.id(305)) -> 'systems', '[]'::jsonb, 'lo escrito no dice que algo esté malo, y cobrar no dice que esté bueno');
select pg_temp.job(15, 5, 'ENTREGADO', '2026-03-01 12:00-03',
  '{"drivetrain": {"chain_wear_band": "over_75", "cassette_condition": "attention", "chain_lubrication_status": "dirty", "notes": "Salta en el piñón chico"},
    "front_brake": {"pad_wear_percent": 80, "symptom_keys": ["noise"]}, "rear_brake": {"pad_wear_percent": 0.2}, "cockpit": {"headset_bearing_condition": "play"}}');
select is(pg_temp.state(5, 'drivetrain'), 'critical [PG-MEM-15] Cadena: muy gastada, más de 0,75 · Piñón: con desgaste', 'lo que miró la hoja, lo peor primero; lo sucio era de ese día');
select is(pg_temp.state(5, 'front_brake'), 'critical [PG-MEM-15] Pastillas o patines: cambio urgente, 80 % · Freno: suena', 'cada problema, con su medida');
select is(pg_temp.state(5, 'rear_brake'), 'ok [PG-MEM-15]', 'atrás estaba bien');
select is(pg_temp.state(5, 'cockpit'), 'attention [PG-MEM-15] Dirección: con juego', 'la dirección pide atención');
select is(pg_temp.state(5, 'front_wheel'), 'sin estado', 'lo que nadie miró no tiene estado');

select pg_temp.job(16, 5, 'ENTREGADO', '2026-04-01 12:00-03'), pg_temp.work(16, 541, 'Regulación de cambios'), pg_temp.work(16, 542, 'Ajuste de dirección');
select is(pg_temp.state(5, 'drivetrain'), 'critical [PG-MEM-15] Cadena: muy gastada, más de 0,75 · Piñón: con desgaste', 'regular no arregla una cadena gastada');
select is(pg_temp.state(5, 'cockpit'), 'ok [PG-MEM-16]', 'ajustar la dirección sí le quita el juego');
select pg_temp.line(16, 543, 601, 'rear');
select is(pg_temp.state(5, 'front_brake'), 'critical [PG-MEM-15] Pastillas o patines: cambio urgente, 80 % · Freno: suena', 'las pastillas de atrás no son las de adelante');
select pg_temp.line(16, 544, 601, 'front'), pg_temp.line(16, 545, 605);
select is(pg_temp.state(5, 'front_brake'), 'ok [PG-MEM-16]', 'cambiarlas sí');
select is(pg_temp.state(5, 'drivetrain'), 'attention [PG-MEM-15] Piñón: con desgaste', 'con cadena nueva queda el piñón');
select pg_temp.archive(16, true);
select is(pg_temp.state(5, 'drivetrain'), 'critical [PG-MEM-15] Cadena: muy gastada, más de 0,75 · Piñón: con desgaste', 'sin ese trabajo, vuelve lo que faltaba');
select pg_temp.job(17, 5, 'EN_CURSO', '2026-05-01 12:00-03', '{"drivetrain": {"chain_wear_band": "below_50", "cassette_condition": "ok", "chain_lubrication_status": "dirty"}}');
select is(pg_temp.state(5, 'drivetrain'), 'attention [PG-MEM-17] Transmisión: sucia', 'manda la última hoja, y lo sucio cuenta mientras la bici está aquí');
select pg_temp.becomes(17, 'FINALIZADO');
select is(pg_temp.state(5, 'drivetrain'), 'attention [PG-MEM-17] Transmisión: sucia', 'también lista y sin retirar');
select pg_temp.becomes(17, 'CANCELADO');
select is(pg_temp.state(5, 'drivetrain'), 'ok [PG-MEM-17]', 'se fue sin trabajo: lo que se vio de la cadena vale igual');
insert into public.bike_profiles (tenant_id, bike_id, technical_profile) values (pg_temp.id(1), pg_temp.id(305), '{"values": {"brakeType": "rim"}}')
  on conflict (bike_id) do update set technical_profile = excluded.technical_profile;
select is(pg_temp.state(5, 'front_brake'), 'critical [PG-MEM-15] Patines: cambio urgente, 80 % · Freno: suena', 'una bici con patines no tiene pastillas');

-- Las dos ruedas malas y una sola unidad sin lado.
select pg_temp.bike(6), pg_temp.job(18, 6, 'ENTREGADO', '2026-03-01 12:00-03', '{"front_brake": {"pad_wear_percent": 90}, "rear_brake": {"pad_wear_percent": 70}}'), pg_temp.line(18, 551, 601);
select is(pg_temp.state(6, 'front_brake') || ' / ' || pg_temp.state(6, 'rear_brake'),
  'critical [PG-MEM-18] Pastillas o patines: cambio urgente, 90 % / attention [PG-MEM-18] Pastillas o patines: gastadas, 70 %', 'unas pastillas sin lado no dicen cuál freno se arregló');
update public.mechanic_job_items set quantity = 2 where id = pg_temp.id(551);
select is(pg_temp.state(6, 'front_brake') || ' / ' || pg_temp.state(6, 'rear_brake'), 'ok [PG-MEM-18] / ok [PG-MEM-18]', 'dos juegos sí: los dos');
select pg_temp.job(19, 6, 'ENTREGADO', '2026-04-01 12:00-03', '{"front_brake": {"pad_wear_percent": 90}, "rear_brake": {"pad_wear_percent": 10}}'), pg_temp.line(19, 552, 601);
select is(pg_temp.state(6, 'front_brake'), 'ok [PG-MEM-19]', 'y con un solo freno malo, son de ese');
select pg_temp.job(20, 6, 'ENTREGADO', '2026-05-01 12:00-03', '{"rear_brake": {"pad_wear_percent": 90}}');
select is(pg_temp.state(6, 'front_brake'), 'ok [PG-MEM-19]', 'aunque el otro se gaste después');

-- Un problema por vez: medir una cosa no borra otra, y cada arreglo arregla lo suyo.
select pg_temp.bike(7), pg_temp.job(21, 7, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"front_brake": {"pad_wear_percent": 65, "pad_contamination_status": "contaminated", "rotor_thickness_mm": 1.4, "rotor_trueness_status": "misaligned"},
    "drivetrain": {"cable_condition": "frayed", "rear_derailleur_condition": "attention"}, "rear_wheel": {"overall_status": "critical", "hub_bearing_condition": "ok"}}');
select is(pg_temp.state(7, 'front_brake'), 'critical [PG-MEM-21] Pastillas o patines: contaminadas, gastadas, 65 % · Disco: delgado, 1,4 mm, desviado', 'gastadas y además contaminadas; delgado y además desviado');
select is(pg_temp.state(7, 'rear_wheel'), 'critical [PG-MEM-21] Sin detalle: crítico', 'lo que el mecánico marcó sin decir por qué no se pierde');
select pg_temp.job(22, 7, 'ENTREGADO', '2026-02-10 12:00-03', '{"front_brake": {"rotor_trueness_status": "ok"}}'), pg_temp.work(22, 561, 'Regulación de frenos de disco'), pg_temp.work(22, 562, 'Regulación de cambios');
select is(pg_temp.state(7, 'front_brake'), 'critical [PG-MEM-21] Pastillas o patines: contaminadas, gastadas, 65 % · Disco: delgado, 1,4 mm', 'está derecho, pero nadie volvió a medir el espesor');
select is(pg_temp.state(7, 'drivetrain'), 'attention [PG-MEM-21] Piolas de cambio: deshilachadas', 'la regulación ajusta el cambio, no cambia la piola');
select pg_temp.job(23, 7, 'ENTREGADO', '2026-03-10 12:00-03'), pg_temp.line(23, 563, 601, 'front'), pg_temp.work(23, 564, 'Reemplazo de fundas y piolas + regulación de cambios');
select is(pg_temp.state(7, 'front_brake'), 'critical [PG-MEM-21] Disco: delgado, 1,4 mm', 'unas «pastillas de disco» no cambian el disco');
select is(pg_temp.state(7, 'drivetrain'), 'ok [PG-MEM-23]', 'y las piolas sí se cambiaron');

-- Una mantención completa ajusta; no cambia piezas ni endereza un disco.
insert into public.product_categories (id, tenant_id, name, full_path) values (pg_temp.id(802), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones');
update public.product_categories set full_path = 'Servicio / Mantenciones' where id = pg_temp.id(802);
insert into public.products (id, tenant_id, name, sku, price, is_service, category_id) values (pg_temp.id(608), pg_temp.id(1), 'Mantención Full', 'MEM-8', 90000, true, pg_temp.id(802));
select pg_temp.bike(8), pg_temp.job(24, 8, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"front_brake": {"rotor_trueness_status": "misaligned", "symptom_keys": ["low_power"]}, "front_wheel": {"hub_bearing_condition": "play", "tire_condition": "worn"}}'), pg_temp.line(24, 571, 608);
update public.mechanic_job_items set item_type = 'service' where id = pg_temp.id(571);
select is(pg_temp.state(8, 'front_brake') || ' / ' || pg_temp.state(8, 'front_wheel'),
  'attention [PG-MEM-24] Disco: desviado / attention [PG-MEM-24] Neumático: gastado', 'el juego de la maza y la falta de frenada sí; el disco y el neumático no');
update public.mechanic_job_items set location_key = 'rear' where id = pg_temp.id(571);
select is(pg_temp.state(8, 'front_wheel'), 'attention [PG-MEM-24] Neumático: gastado', 'es de toda la bici aunque la línea diga un lado');
select pg_temp.work(24, 572, 'Centrado Rotor de Freno', 'front');
select is(pg_temp.state(8, 'front_brake'), 'ok [PG-MEM-24]', 'el servicio que lo dice, sí');

-- Un juego de pastillas, sin decir de cuál, con los dos frenos malos por motivos distintos.
select pg_temp.bike(10), pg_temp.job(27, 10, 'ENTREGADO', '2026-01-10 12:00-03', '{"front_brake": {"pad_wear_percent": 80}, "rear_brake": {"pad_contamination_status": "contaminated"}}'), pg_temp.line(27, 601, 601);
select is(pg_temp.state(10, 'front_brake') || ' / ' || pg_temp.state(10, 'rear_brake'),
  'critical [PG-MEM-27] Pastillas o patines: cambio urgente, 80 % / critical [PG-MEM-27] Pastillas o patines: contaminadas', 'gastadas adelante y contaminadas atrás: un juego sin lado no cierra ninguno');
update public.mechanic_job_items set quantity = 2, location_key = 'front' where id = pg_temp.id(601);
select is(pg_temp.state(10, 'front_brake') || ' / ' || pg_temp.state(10, 'rear_brake'),
  'ok [PG-MEM-27] / critical [PG-MEM-27] Pastillas o patines: contaminadas', 'si la línea dice adelante, es adelante aunque sean dos');

-- Cada síntoma del freno se arregla con lo suyo.
select pg_temp.bike(11), pg_temp.job(28, 11, 'ENTREGADO', '2026-01-10 12:00-03', '{"front_brake": {"symptom_keys": ["spongy_lever", "rubbing"]}}'), pg_temp.work(28, 611, 'Regulación de frenos', 'front');
select is(pg_temp.state(11, 'front_brake'), 'attention [PG-MEM-28] Freno: manilla esponjosa', 'regular quita el roce; la manilla esponjosa pide purgar');
select pg_temp.work(28, 612, 'Purgado de Freno Hidráulicos', 'front');
select is(pg_temp.state(11, 'front_brake'), 'ok [PG-MEM-28]', 'y purgado, queda');
select pg_temp.job(29, 11, 'ENTREGADO', '2026-02-10 12:00-03', '{"front_brake": {"symptom_keys": ["low_power"]}, "rear_brake": {"symptom_keys": ["low_power"]}}'), pg_temp.work(29, 613, 'CAMBIO DE FUNDAS Y PIOLAS FRENOS/CAMBIOS');
select is(pg_temp.state(11, 'front_brake') || ' / ' || pg_temp.state(11, 'rear_brake'), 'ok [PG-MEM-29] / ok [PG-MEM-29]', 'las piolas de «frenos/cambios» son todas las de la bici');

-- Centrar no enraya ni endereza, y centrar un disco no centra la rueda.
select pg_temp.bike(12), pg_temp.job(30, 12, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"front_wheel": {"spoke_condition": "broken", "hub_bearing_condition": "replace"}, "rear_wheel": {"rim_condition": "bent", "spoke_condition": "loose"}}'),
  pg_temp.work(30, 626, 'Centrado Rotor de Freno', 'rear');
select is(pg_temp.state(12, 'rear_wheel'), 'critical [PG-MEM-30] Rueda: llanta doblada, rayos sueltos', 'el centrado era del disco');
select pg_temp.work(30, 621, 'Centrado de rueda (C/U)', 'front'), pg_temp.work(30, 622, 'Centrado de rueda (C/U)', 'rear'), pg_temp.work(30, 623, 'Mantención Maza', 'front');
select is(pg_temp.state(12, 'front_wheel') || ' / ' || pg_temp.state(12, 'rear_wheel'),
  'critical [PG-MEM-30] Rueda: rayos cortados · Maza: para cambiar / critical [PG-MEM-30] Rueda: llanta doblada', 'ni la mantención cambia una maza que está para cambiar');
select pg_temp.work(30, 624, 'Enrayado + Centrado', 'front'), pg_temp.work(30, 625, 'Cambio de rodamientos de maza', 'front');
select is(pg_temp.state(12, 'front_wheel'), 'ok [PG-MEM-30]', 'enrayar y cambiar los rodamientos sí');
select pg_temp.work(30, 627, 'Enrayado + Centrado', 'rear');
select is(pg_temp.state(12, 'rear_wheel'), 'ok [PG-MEM-30]', 'una rueda enrayada y centrada ya no tiene la llanta doblada');

-- El cambio trasero y el delantero son dos.
select pg_temp.bike(13), pg_temp.job(31, 13, 'ENTREGADO', '2026-01-10 12:00-03', '{"drivetrain": {"rear_derailleur_condition": "bent", "front_derailleur_condition": "attention"}}'),
       pg_temp.work(31, 631, 'Regulación de Cambios', 'none', '{"derailleurs": ["rear"]}');
select is(pg_temp.state(13, 'drivetrain'), 'critical [PG-MEM-31] Cambio trasero: doblado · Cambio delantero: requiere ajuste', 'se reguló el trasero: el delantero sigue igual, y regular no endereza');
select pg_temp.line(31, 632, 609);
select is(pg_temp.state(13, 'drivetrain'), 'attention [PG-MEM-31] Cambio delantero: requiere ajuste', 'con cambio trasero nuevo, sin que la línea diga el lado');
update public.mechanic_job_items set service_configuration_data = '{"derailleurs": ["rear", "front"]}' where id = pg_temp.id(631);
select is(pg_temp.state(13, 'drivetrain'), 'ok [PG-MEM-31]', 'regulados los dos');

-- Las piolas duras se limpian; las deshilachadas se cambian. Y la transmisión entera son los dos cambios.
select pg_temp.bike(16), pg_temp.job(35, 16, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"drivetrain": {"cable_condition": "high_friction", "rear_derailleur_condition": "attention", "front_derailleur_condition": "attention"}}'), pg_temp.work(35, 661, 'Regulación de Cambios', 'none', '{"derailleurs": ["rear", "front"]}');
select is(pg_temp.state(16, 'drivetrain'), 'attention [PG-MEM-35] Piolas de cambio: duras', 'regular no suelta una piola dura');
select pg_temp.work(35, 662, 'Mantención de cambio');
select is(pg_temp.state(16, 'drivetrain'), 'ok [PG-MEM-35]', 'la mantención sí');
select pg_temp.job(36, 16, 'ENTREGADO', '2026-02-10 12:00-03',
  '{"drivetrain": {"cable_condition": "frayed", "rear_derailleur_condition": "attention", "front_derailleur_condition": "attention"}}'), pg_temp.work(36, 663, 'Mantención De Sistema De Transmisión');
select is(pg_temp.state(16, 'drivetrain'), 'attention [PG-MEM-36] Piolas de cambio: deshilachadas', 'una deshilachada sigue así');

-- La marca del mecánico, cuando dice más que lo que anotó.
select pg_temp.bike(14), pg_temp.job(32, 14, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"suspension": {"overall_status": "critical", "fork_condition": "play", "notes": "[Servicio guiado: Mantención] Tipo: Aire · Observación: Golpea al frenar"}, "cockpit": {"overall_status": "critical"},
    "drivetrain": {"overall_status": "attention", "cassette_condition": "worn"}, "front_wheel": {"overall_status": "ok"}}'), pg_temp.work(32, 641, 'Mantención De Dirección');
select is(pg_temp.state(14, 'suspension'), 'critical [PG-MEM-32] Nota del taller: Golpea al frenar · Horquilla: con juego', 'con lo que escribió, sin lo que agregó «Configurar»');
select is(pg_temp.state(14, 'cockpit'), 'ok [PG-MEM-32]', 'sin detalle, la cierra trabajar en ese sistema');
select is(pg_temp.state(14, 'drivetrain'), 'attention [PG-MEM-32] Piñón: gastado', 'si lo anotado ya la explica, no se repite');
select is(pg_temp.state(14, 'front_wheel'), 'ok [PG-MEM-32]', 'y marcar que está bien también es mirar');
select pg_temp.work(32, 642, 'Mantención horquilla de aire');
select is(pg_temp.state(14, 'suspension'), 'ok [PG-MEM-32]', 'la mantención de la horquilla cierra las dos');

-- Lo que contesta el diagnóstico rápido vale también para el campo largo.
select pg_temp.bike(15), pg_temp.job(33, 15, 'ENTREGADO', '2026-01-10 12:00-03',
  '{"rear_wheel": {"spoke_condition": "loose"}, "front_wheel": {"spoke_condition": "uneven", "tire_condition": "unknown"}, "drivetrain": {"rear_derailleur_condition": "attention", "shifter_condition": "sticky", "cable_condition": "frayed"}}'),
       pg_temp.job(34, 15, 'ENTREGADO', '2026-02-10 12:00-03', '{"rear_wheel": {"rim_condition": "ok"}, "front_wheel": {"rim_condition": "ok"}, "drivetrain": {"shifting_condition": "ok"}}');
select is(pg_temp.state(15, 'rear_wheel') || ' / ' || pg_temp.state(15, 'front_wheel') || ' / ' || pg_temp.state(15, 'drivetrain'),
  'ok [PG-MEM-34] / ok [PG-MEM-34] / attention [PG-MEM-33] Piolas de cambio: deshilachadas', 'centrada y pasan bien; una piola deshilachada lo sigue estando');
select is((select string_agg(l ->> 'said', ' / ' order by l ->> 'job_number', l ->> 'systems') from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(315)) -> 'looks') l),
  'Cambio trasero: requiere ajuste · Manilla de cambio: pegada · Piolas de cambio: deshilachadas / Rueda: descentrada / Rueda: rayos sueltos / Cambios: bien / Rueda: bien / Rueda: bien',
  'y en la visita sale lo que se contestó, no lo que se dedujo');

-- Las opciones malas de la hoja, todas: ninguna queda como «bien» porque la tabla no la conozca.
select is((select string_agg(field.key || '=' || option.value, ', ') from (values
    ('front_brake', 'pad_wear_percent', array['50', '60', '75', '90', '0.8']), ('front_brake', 'pad_contamination_status', array['dirty', 'contaminated', 'replace']),
    ('front_brake', 'rotor_thickness_mm', array['1.5', '1.55', '1.7']), ('front_brake', 'rotor_trueness_status', array['attention', 'misaligned', 'replace']),
    ('front_brake', 'rotor_contamination_status', array['dirty', 'contaminated', 'replace']), ('drivetrain', 'chain_wear_percent', array['50', '75', '0.8']),
    ('drivetrain', 'chain_wear_band', array['50_to_75', 'over_75']), ('drivetrain', 'cassette_condition', array['attention', 'worn', 'replace']),
    ('drivetrain', 'chainring_condition', array['attention', 'worn', 'replace']), ('drivetrain', 'rear_derailleur_condition', array['attention', 'bent', 'replace']),
    ('drivetrain', 'front_derailleur_condition', array['attention', 'bent', 'replace']), ('drivetrain', 'shifter_condition', array['attention', 'sticky', 'replace']), ('drivetrain', 'cable_condition', array['frayed', 'replace', 'housing_damaged', 'corroded', 'high_friction']),
    ('drivetrain', 'chain_lubrication_status', array['dry', 'dirty', 'contaminated']), ('front_wheel', 'tire_condition', array['worn', 'damaged', 'replace']), ('front_wheel', 'tube_condition', array['flat']),
    ('front_wheel', 'rim_condition', array['attention', 'bent', 'cracked', 'replace']), ('front_wheel', 'tubeless_status', array['leaking', 'dry_sealant']), ('front_wheel', 'spoke_condition', array['uneven', 'loose', 'broken']),
    ('front_wheel', 'hub_bearing_condition', array['play', 'rough', 'service', 'replace']), ('bottom_bracket', 'bearing_condition', array['play', 'rough', 'service', 'replace']),
    ('bottom_bracket', 'noise_status', array['creaking', 'clicking', 'knocking', 'service']), ('cockpit', 'headset_bearing_condition', array['play', 'rough', 'service', 'replace']),
    ('cockpit', 'headset_noise_status', array['creaking', 'clicking', 'knocking', 'service']),
    ('suspension', 'fork_condition', array['play', 'rough', 'sticky', 'service', 'leaking', 'replace']), ('suspension', 'rear_shock_condition', array['play', 'rough', 'sticky', 'service', 'leaking', 'replace']),
    ('suspension', 'fork_noise_status', array['creaking', 'clicking', 'knocking', 'service']), ('suspension', 'rear_shock_noise_status', array['creaking', 'clicking', 'knocking', 'service'])) field(seat, key, options)
  cross join lateral unnest(field.options) option(value)
  cross join lateral (select jsonb_build_object(field.seat, jsonb_build_object(field.key, option.value)) as data) sheet
  where not exists (select from public.bike_findings_internal(sheet.data, null) found where found.level > 0)), null, 'cada valor malo de la hoja tiene su problema en la memoria');

-- Lo que se midió y lo que se dijo ----------------------------------------------------------
select is((select string_agg((m ->> 'system') || ' ' || (m ->> 'key') || ' ' || (m ->> 'value')::numeric::float, ', ' order by m ->> 'system')
  from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(305)) -> 'measures') m), 'front_brake pad_wear_percent 80, rear_brake pad_wear_percent 20',
  'las mediciones de 0 a 100, también las que un tiempo se guardaron de 0 a 1');
select is((select (l ->> 'said') || ' + ' || (l ->> 'note') from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(305)) -> 'looks') l
  where l ->> 'kind' = 'sheet' and l -> 'systems' ? 'drivetrain' and l ->> 'job_number' = 'PG-MEM-15'),
  'Cadena: muy gastada, más de 0,75 · Piñón: con desgaste · Transmisión: sucia + Salta en el piñón chico', 'la visita conserva todo lo que se vio, con la nota del mecánico aparte');
select is((select string_agg((l ->> 'kind') || ' ' || (l ->> 'systems'), ' | ' order by l ->> 'kind') from jsonb_array_elements(public.bike_memory_v1(pg_temp.id(305)) -> 'looks') l
  where l ->> 'job_number' = 'PG-MEM-14'), 'asked ["drivetrain"] | wrote ["drivetrain", "front_brake", "rear_brake"]', 'lo pedido y lo escrito quedan en el sistema de que hablan');

-- Quién puede ------------------------------------------------------------------------------
set local role authenticated;
select ok(public.bike_memory_v1(pg_temp.id(302)) -> 'parts' <> '[]'::jsonb, 'el taller lee la suya');
select throws_ok($$ select * from public.bike_parts_internal('9f0d0000-0000-4000-8000-000000000001', array['9f0d0000-0000-4000-8000-000000000302']::uuid[]) $$, '42501', null, 'las piezas internas no se llaman desde la app');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select throws_ok($$ select public.bike_memory_v1('9f0d0000-0000-4000-8000-000000000302') $$, 'P0002', null, 'otro taller no');
reset role;
select ok(not has_function_privilege('anon', 'public.bike_memory_v1(uuid)', 'execute'), 'sin cuenta tampoco');
select * from finish();
rollback;
