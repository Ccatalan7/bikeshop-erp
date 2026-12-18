begin;
select no_plan();

-- El presupuesto en sombra (20261218200000): lo que el ERP habría propuesto al recibir,
-- antes de la primera línea y al primer envío, contra el mismo primer presupuesto.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.
-- Una prueba corre en una sola transacción: «una transacción anterior» se simula
-- cambiando el `xact_id` de la foto.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5d00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Sombra', 'sombra@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-sombra@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-sombra@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Sombra', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 36) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Limpieza', 'Servicio / Limpieza');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Servicio / Frenos'), (103, 'Servicio / Limpieza')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'SOM-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'Cadena 8 velocidades', 9000, false, 101, 4),
               (211, 'Regulación de frenos', 4000, true, 102, null),
               (212, 'Limpieza del sistema de transmisión', 5000, true, 103, null)) v(n, name, price, service, cat, stock);

create function pg_temp.job(p_n integer, p_bike integer, p_request text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-SOM-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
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
-- Lo de antes queda en una transacción anterior.
create function pg_temp.before(p_job integer) returns void language sql as $$
  update public.job_diagnosis_snapshots set xact_id = '10'::xid8 where job_bike_id = pg_temp.jb(p_job) $$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type,
    quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), pg_temp.jb(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.proposal(p_job integer, p_moment text) returns public.job_quote_proposals language sql as $$
  select * from public.job_quote_proposals where job_bike_id = pg_temp.jb(p_job) and moment = p_moment $$;
create function pg_temp.items(p_job integer, p_moment text) returns text language sql as $$
  select string_agg(concat_ws(' ', item->>'key', item->>'action', case when (item->>'decision')::boolean then 'decisión' end), ', ')
    from jsonb_array_elements((pg_temp.proposal(p_job, p_moment)).proposal->'items') item $$;
create function pg_temp.week(p_moment text) returns record language sql as $$
  select (w.bikes, w.independent, w.proposed, w.decisions, w.resolved, w.extra, w.lines, w.anticipated, w.by_decision,
          w.missed, w.missed_amount, w.safety_missed, w.evidenced)
    from public.quote_shadow_week_internal(pg_temp.id(1), now() - interval '1 day', now() + interval '1 day') w
   where w.moment = p_moment $$;

-- 1. Al recibir: una foto con lo pedido, también sin pedido.
select pg_temp.job(41, 31, 'Cambiar cadena y revisar frenos');
select is(pg_temp.items(41, 'reception'), 'chain:chain change, brake:brakes review decisión',
  'al recibir, lo pedido: la cadena es una línea; revisar los frenos, una decisión');
select pg_temp.job(42, 32, null);
select is((pg_temp.proposal(42, 'reception')).proposal->'items', '[]'::jsonb, 'también se guarda una recepción sin pedido');
select is((select count(*)::integer from public.job_diagnosis_snapshots where job_bike_id = pg_temp.jb(41)), 1,
  'y la hoja de ese momento');

-- 2. La hoja de antes de la primera línea, no la que se amplió con las líneas.
select pg_temp.sheet(41, '{"drivetrain": {"chain_wear_percent": 0.75}}');
select pg_temp.before(41);
select pg_temp.sheet(41, '{"drivetrain": {"chain_wear_percent": 0.75, "chain_lubrication_status": "dirty"}}');
select is((select count(*)::integer from public.job_diagnosis_snapshots where job_bike_id = pg_temp.jb(41)), 2,
  'una foto por transacción: la de antes y la de ésta');
select pg_temp.line(501, 41, 201);
select is((pg_temp.proposal(41, 'before_lines')).diagnosis, 'independent', 'con una hoja de antes, el diagnóstico es independiente');
select is((pg_temp.proposal(41, 'before_lines')).sheet, '{"drivetrain": {"chain_wear_percent": 0.75}}'::jsonb,
  'y es la hoja de antes, no la ampliada junto con las líneas');
select is(pg_temp.items(41, 'before_lines'), 'chain:chain change, brake:brakes review decisión',
  'la cadena la pide la hoja; lo pedido de la cadena ya está en la hoja');
select pg_temp.line(502, 41, 211);
select pg_temp.line(503, 41, 212);
select is((select count(*)::integer from public.job_quote_proposals where job_bike_id = pg_temp.jb(41) and moment = 'before_lines'), 1,
  'sólo la primera línea saca la foto');
select is((select count(*)::integer from public.job_diagnosis_snapshots where job_bike_id = pg_temp.jb(41)), 2,
  'con líneas, la hoja ya no se fotografía');

-- 3. La hoja llega con la primera línea: simultáneo.
select pg_temp.job(43, 33, 'Mantención general');
select pg_temp.before(43);
select pg_temp.sheet(43, '{"drivetrain": {"chain_wear_percent": 0.75}}');
select pg_temp.line(504, 43, 201);
select is((pg_temp.proposal(43, 'before_lines')).diagnosis, 'simultaneous', 'una hoja escrita junto con las líneas es simultánea');
select is((pg_temp.proposal(43, 'before_lines')).sheet, '{}'::jsonb, 'y la propuesta de antes no la ve');

-- 4. Sin hoja: sin diagnóstico.
select pg_temp.job(44, 34, 'Revisar frenos');
select pg_temp.before(44);
select pg_temp.line(505, 44, 211);
select is((pg_temp.proposal(44, 'before_lines')).diagnosis, 'none', 'sin hoja, sin diagnóstico');

-- 5. El primer presupuesto enviado: las líneas congeladas y la última foto. El segundo no.
select ok((public.mechanic_job_record_quote_version_internal(pg_temp.id(1), pg_temp.id(41), null, null, pg_temp.id(11), now())).version = 1,
  'se envía el presupuesto');
select is((select jsonb_array_length(lines) from public.job_quote_first_sends where job_id = pg_temp.id(41)), 3,
  'las tres líneas quedan congeladas');
select is(pg_temp.items(41, 'first_send'), 'chain:chain change, dirt:cleaning clean, brake:brakes review decisión',
  'al enviar, la hoja ya dice que la transmisión está sucia');
select pg_temp.line(506, 41, 211, 'front');
select ok((public.mechanic_job_record_quote_version_internal(pg_temp.id(1), pg_temp.id(41), null, null, pg_temp.id(11), now())).version = 2,
  'se envía otra versión');
select is((select jsonb_array_length(lines) from public.job_quote_first_sends where job_id = pg_temp.id(41)), 3,
  'lo congelado es el primero');

-- 6. Las tres fotos contra el mismo primer presupuesto (cadena $9.000, regulación de frenos
--    $4.000, limpieza $5.000).
--    bicis, independientes, propuestas, decisiones, resueltas, sobrantes, líneas, anticipadas,
--    por decisión, faltaron, pesos que faltaron, seguridad que faltó, con evidencia.
select is(pg_temp.week('reception')::text, '(1,0,1,1,1,0,3,1,1,2,9000.00,1,2)',
  'al recibir: la cadena; los frenos, por decidir; la limpieza no la anticipa nadie');
select is(pg_temp.week('before_lines')::text, '(1,1,1,1,1,0,3,1,1,2,9000.00,1,2)',
  'antes de la primera línea, lo mismo: la suciedad no estaba anotada');
select is(pg_temp.week('first_send')::text, '(1,0,2,1,2,0,3,2,1,1,4000.00,1,3)',
  'al enviar, la hoja ya trae la limpieza: falta sólo la regulación, que era una decisión');

-- 7. El interruptor, sin publicar la app.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quote_shadow', 'off');
select pg_temp.job(45, 35, 'Cambiar cadena');
select is((select count(*)::integer from public.job_quote_proposals where job_id = pg_temp.id(45)), 0, 'apagado, no guarda nada');
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'quote_shadow';

-- 8. Un trabajo recibido antes de que esto existiera no se mide.
select pg_temp.line(507, 45, 201);
select is((select count(*)::integer from public.job_quote_proposals where job_id = pg_temp.id(45)), 0,
  'sin foto de recepción, la primera línea no saca foto');

-- 9. Cada taller ve lo suyo, y nada se perdió.
select is((select sum(w.bikes)::integer from public.quote_shadow_week_internal(pg_temp.id(2), now() - interval '1 day', now() + interval '1 day') w), 0,
  'el otro taller no ve nada');
select is((select count(*)::integer from public.job_quote_capture_failures where tenant_id = pg_temp.id(1)), 0, 'ninguna foto falló');

-- 10. Nada de esto se lee desde la app.
select ok(not has_table_privilege('authenticated', 'public.job_quote_proposals', 'select')
  and not has_function_privilege('authenticated', 'public.quote_shadow_week_internal(uuid,timestamptz,timestamptz)', 'execute')
  and not has_function_privilege('service_role', 'public.quote_shadow_week_internal(uuid,timestamptz,timestamptz)', 'execute'),
  'es interno');

select * from finish();
rollback;
