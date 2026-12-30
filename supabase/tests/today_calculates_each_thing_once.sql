-- «Hoy» calcula cada cosa una vez (R-333, 20261231330000). La respuesta es la de siempre; lo que se prueba es que no vuelva el trabajo de sobra.
--   * La zona horaria del taller no se pregunta por fila: con el triple de compras, pedidos y entregas, las mismas preguntas.
--   * Lo que no sale en «Hoy» no se calcula: pedir unas cuentas no arma los pedidos a proveedores.
--   * El pedido en curso usa el costo que ya trae cada necesidad, y dice lo mismo que buscándolo.
--   * Las reglas que corren por fila contestan lo de siempre, y la base las escribe dentro de la consulta en vez de llamarlas.
-- `track_functions` no se deja prender en la copia local (en producción sí): aquí se cuenta cuántas veces se leen las tablas.
-- La carrera (dos moviendo stock mientras otra lee) va aparte, porque deja datos: supabase/manual_checks/probes/today_reads_while_stock_moves.sql.
-- Todo inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0ce00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

-- 1. Quién puede ------------------------------------------------------------------------------------------------------------

select is((select count(*)::integer from unnest(array['bills_ahead_all_internal(uuid,date,timestamptz,text[])', 'stock_cart_rows_internal(uuid,jsonb)']) f
             cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.' || f, 'execute')), 0,
  'las dos formas nuevas no se llaman desde afuera');

-- 2. El taller --------------------------------------------------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.k(1), 'Taller Una Vez', 'una-vez@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.k(11), 'authenticated', 'authenticated', 'una-vez@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true);
insert into public.suppliers (id, tenant_id, name, is_active) values (pg_temp.k(21), pg_temp.k(1), 'Proveedor Uno', true), (pg_temp.k(22), pg_temp.k(1), 'Proveedor Dos', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, is_service, inventory_qty, stock_quantity, supplier_id)
select pg_temp.k(n), pg_temp.k(1), 'Cosa ' || n, 'UV-' || n, 9000, 1000 + n, true, false, 0, 0, pg_temp.k(21) from generate_series(31, 34) n;
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm)
select pg_temp.k(1), 'cosa:' || n, 'Cosa ' || n, 'Cosas', false, 96, 24, 12, 'always' from generate_series(31, 34) n;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
select pg_temp.k(1), pg_temp.k(n), 'cosa:' || n, 40, current_date - 60, 1000 + n, pg_temp.k(21) from generate_series(31, 34) n;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'stock_forecast_mode', 'off')
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(41), pg_temp.k(1), 'Persona Una Vez', true);
-- Compras recibidas, pedidos en camino, sueltos por pedir y trabajos entregados.
create function pg_temp.siembra(p_from integer, p_to integer) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  insert into public.purchase_invoices (id, tenant_id, supplier_id, supplier_name, invoice_number, total, status, date, created_at, tax_treatment)
  select pg_temp.k(1000 + n), pg_temp.k(1), pg_temp.k(22), 'Proveedor Dos', 'UV-' || n, 10000, 'received', now() - n * interval '8 days', now(), 'tax_included' from generate_series(p_from, p_to) n;
  insert into public.purchase_receipts (tenant_id, purchase_invoice_id, receipt_number, status, received_at, idempotency_key, operation_id)
  select pg_temp.k(1), pg_temp.k(1000 + n), 'UV-' || n, 'posted', now() - n * interval '8 days' + interval '3 days', 'UV-' || n, gen_random_uuid() from generate_series(p_from, p_to) n;
  insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, asked_at)
  select pg_temp.k(1), pg_temp.k(22), pg_temp.k(31 + n % 4), 'cosa:' || (31 + n % 4), 1, now() - n * interval '1 day' from generate_series(p_from, p_to) n;
  insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status, total_cost, created_at, delivered_at)
  select pg_temp.k(2000 + n * 10 + h), pg_temp.k(1), pg_temp.k(41), 'UV-' || n || '-' || h, 'service', 'service', 'bike', 'ENTREGADO', 20000, now() - n * interval '2 days' - interval '3 days', now() - n * interval '2 days' - h * interval '1 hour'
    from generate_series(p_from, p_to) n, generate_series(0, 5) h;
  set local session_replication_role = origin;
end $$;
select pg_temp.siembra(1, 8);
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.k(11), 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pg_temp.k(11)::text, true);

-- Cuántas veces se leyó una tabla mientras corría algo.
create function pg_temp.lecturas(p_table regclass, p_sql text) returns bigint language plpgsql as $$
declare
  v_antes bigint;
begin
  select coalesce(sum(coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)), 0) into v_antes from pg_stat_xact_all_tables t where t.relid = p_table;
  execute p_sql;
  return (select coalesce(sum(coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)), 0) from pg_stat_xact_all_tables t where t.relid = p_table) - v_antes;
end $$;

-- 3. La zona horaria --------------------------------------------------------------------------------------------------------

create temp table zona (que text primary key, consulta text, pocas bigint, muchas bigint);
insert into zona (que, consulta)
select v.que, replace(v.consulta, ':t', quote_literal(pg_temp.k(1)) || '::uuid') from (values
  ('cada cuánto se le compra a cada proveedor', 'select count(*) from public.stock_supplier_rhythm_internal(:t)'),
  ('lo que se pidió y no llega', 'select count(*) from public.stock_need_asks_open_internal(:t)'),
  ('a qué hora retira la gente', 'select public.agent_today_rhythm_internal(:t, now())'),
  ('«Hoy» entero', 'select public.agent_today_rows_internal(:t, ' || quote_literal(pg_temp.k(11)) || '::uuid, now())')) v(que, consulta);
update zona set pocas = pg_temp.lecturas('public.tenants', consulta);
select pg_temp.siembra(9, 24);
update zona set muchas = pg_temp.lecturas('public.tenants', consulta);
select cmp_ok(zona.pocas, '>', 0::bigint, zona.que || ': la zona se pregunta') from zona order by zona.que;
select is(zona.muchas, zona.pocas, zona.que || ': con el triple de filas, las mismas veces') from zona order by zona.que;
select ok((select count(*) from public.stock_need_asks_open_internal(pg_temp.k(1))) = 24 and public.agent_today_rhythm_internal(pg_temp.k(1), now()) is not null
    and exists (select 1 from public.stock_supplier_rhythm_internal(pg_temp.k(1))), 'y las filas estaban: lo contado leyó algo');
select is(pg_temp.lecturas('public.tenants', format('select count(*) from public.workshop_open_periods_internal(%L::uuid, current_date, current_date + 60)', pg_temp.k(1))),
  pg_temp.lecturas('public.tenants', format('select count(*) from public.workshop_open_periods_internal(%L::uuid, current_date, current_date + 6)', pg_temp.k(1))), 'los turnos de dos meses, como los de una semana');

-- 4. Lo que no sale, no se calcula --------------------------------------------------------------------------------------------

insert into public.planned_bills (id, tenant_id, label, amount, first_on, is_active) values (pg_temp.k(61), pg_temp.k(1), 'Seguro', 50000, current_date + 2, true);
create temp table cuentas as select b.* from public.bills_ahead_all_internal(pg_temp.k(1), current_date + 5, now()) b;
select set_eq(format('select b::text from public.bills_ahead_all_internal(%L::uuid, current_date + 5, now(), array[''vat'', ''monthly'', ''planned'']) b', pg_temp.k(1)),
  $$select b::text from cuentas b where b.kind in ('vat', 'monthly', 'planned')$$, 'las cuentas de unos tipos son las mismas que salen al pedirlas todas');
select ok(exists (select 1 from cuentas where kind = 'planned'), 'y había una');
select is(pg_temp.lecturas('public.supplier_orders', format('select count(*) from public.bills_ahead_all_internal(%L::uuid, current_date + 5, now(), array[''vat'', ''monthly'', ''planned''])', pg_temp.k(1))), 0::bigint,
  'sin armar los pedidos a proveedores');
select cmp_ok(pg_temp.lecturas('public.supplier_orders', format('select count(*) from public.bills_ahead_all_internal(%L::uuid, current_date + 5, now())', pg_temp.k(1))), '>', 0::bigint,
  'que sí se leen cuando se piden todas');

-- 5. El costo, una vez ----------------------------------------------------------------------------------------------------------

insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id) values
  (pg_temp.k(1), 'need:cosa:31', 1, 'need', pg_temp.k(21), 'cosa:31', pg_temp.k(31), 5, pg_temp.k(11)),
  -- Con otro proveedor: ése no viene con la necesidad y hay que buscarlo.
  (pg_temp.k(1), 'need:cosa:32', 1, 'need', pg_temp.k(22), 'cosa:32', pg_temp.k(32), 3, pg_temp.k(11)),
  (pg_temp.k(1), 'product:33', 1, 'product', pg_temp.k(21), null, pg_temp.k(33), 2, pg_temp.k(11));
create temp table necesidades as select jsonb_agg(to_jsonb(n)) as todas from public.stock_needs_now_internal(pg_temp.k(1)) n;
select is((select count(*)::integer from public.stock_cart_rows_internal(pg_temp.k(1))), 3, 'tres líneas en el pedido en curso');
select results_eq(format('select r.line_key, r.data from necesidades, public.stock_cart_rows_internal(%L::uuid, necesidades.todas) r order by 1', pg_temp.k(1)),
  format('select r.line_key, r.data from public.stock_cart_rows_internal(%L::uuid) r order by 1', pg_temp.k(1)), 'con lo que ya traen las necesidades dicen lo mismo que buscándolo');
select results_eq(format('select o::text from necesidades, public.stock_orders_internal(%L::uuid, necesidades.todas) o order by 1', pg_temp.k(1)),
  format('select o::text from public.stock_orders_internal(%L::uuid) o order by 1', pg_temp.k(1)), 'y el pedido suma igual');

-- 6. Las reglas por fila ----------------------------------------------------------------------------------------------------------

-- De qué parte es una línea: cada alternativa de la regla, por su ficha o por su nombre.
create temp table partes (perfil text, ficha text, sistema text, nombre text, parte text);
insert into partes values
  ('brake_adjustment', null, null, 'cadena', 'brakes'), ('rotor_truing', null, null, null, 'brakes'), ('bottom_bracket_service', null, null, null, 'bottom_bracket'),
  ('headset_service', null, null, null, 'headset'), ('derailleur_adjustment', null, null, null, 'shifting'), ('chain_lube', null, null, null, 'cleaning'),
  ('hub_service', null, null, null, 'hubs'), ('wheel_truing', null, null, null, 'truing'), ('tubeless_conversion', null, null, null, 'tires'), ('otro', null, null, null, null),
  (null, 'Componentes / Cables y fundas', 'rear_brake', 'Piola', 'brakes'), (null, 'Componentes / Fundas y piolas', null, 'Piola de freno', 'brakes'),
  (null, 'Componentes / Fundas y piolas', null, 'Piola de freno y cambio', 'shifting'), (null, 'Componentes / Fundas y piolas', null, 'Piola', 'shifting'),
  (null, 'Componentes / Frenos / Pastillas', null, 'x', 'brakes'), (null, 'Componentes / Motor', null, 'x', 'bottom_bracket'), (null, 'Componentes / Transmisión / Piñones', null, 'x', 'sprockets'),
  (null, 'Componentes / Transmisión / Cadenas', null, 'x', 'chain'), (null, 'Componentes / Transmisión / Missinglink', null, 'x', 'chain'), (null, 'Componentes / Transmisión / Volantes', null, 'x', null),
  (null, 'Componentes / Suspensión', null, 'x', 'suspension'), (null, 'Componentes / Cambios / Shifters', null, 'x', 'shifting'), (null, 'Accesorios / Limpieza', null, 'x', 'cleaning'),
  (null, 'Componentes / Ruedas / Mazas', null, 'x', 'hubs'), (null, 'Componentes / Ruedas / Neumáticos', null, 'x', 'tires'), (null, 'Componentes / Ruedas / Cámaras', null, 'x', 'tires'),
  (null, 'Componentes / Ruedas / Tubeless', null, 'x', 'tires'), (null, 'Componentes / Ruedas / Llantas', null, 'x', null),
  (null, 'Componentes / Dirección / Juego', null, 'x', 'headset'), (null, 'Componentes / Dirección / Araña', null, 'x', 'headset'), (null, 'Componentes / Dirección / Espaciadores', null, 'x', 'headset'),
  (null, 'Servicio / Dirección', null, 'Ajuste', 'headset'), (null, 'Servicio / Dirección', null, 'Cambio de cinta', null), (null, 'Componentes / Dirección / Tee', null, 'x', null),
  (null, null, null, 'Mantención de frenos', 'brakes'), (null, null, null, 'AJUSTE FRENO', 'brakes'), (null, null, null, 'Regulación de frenos', 'brakes'), (null, null, null, 'Servicio freno', 'brakes'),
  (null, null, null, 'Reemplazo de freno', 'brakes'), (null, null, null, 'Cambio de freno', 'brakes'), (null, null, null, 'Pastillas', 'brakes'), (null, null, null, 'Patines', 'brakes'),
  (null, null, null, 'Freno', null), (null, null, null, 'Freno con ajuste', null), (null, null, null, 'espatina', null),
  (null, null, null, 'Mantención de dirección', 'headset'), (null, null, null, 'Ajuste de motor', 'bottom_bracket'), (null, null, null, 'Servicio de maza', 'hubs'), (null, null, null, 'Regulación de cambios', 'shifting'),
  (null, null, null, 'Regulación de maza', null), (null, null, null, 'Centrado de rueda', 'truing'), (null, null, null, 'Limpieza', 'cleaning'), (null, null, null, 'Óxido', 'cleaning'),
  (null, null, null, 'Lavado', 'cleaning'), (null, null, null, 'Lubricación', 'cleaning'), (null, null, null, 'Cadena 9v', 'chain'), (null, null, null, 'Encadenado', null), (null, null, null, null, null);
select is((select string_agg(format('%s|%s|%s|%s: %s', p.perfil, p.ficha, p.sistema, p.nombre, public.job_line_part_internal(p.perfil, p.ficha, p.sistema, p.nombre)), ', ') from partes p
            where public.job_line_part_internal(p.perfil, p.ficha, p.sistema, p.nombre) is distinct from p.parte), null, 'de qué parte es una línea, por cada alternativa');

-- Qué pide la hoja de cada pieza.
create temp table piezas (pieza text, hoja jsonb, pide text);
insert into piezas values
  ('pads', '{"pad_wear_percent": 75}', 'Cambio urgente'), ('pads', '{"pad_wear_percent": "0.8"}', 'Cambio urgente'), ('pads', '{"pad_wear_percent": 60}', 'Gastadas'), ('pads', '{"pad_wear_percent": 59}', null),
  ('pads', '{"pad_wear_percent": 60, "pad_contamination_status": "replace"}', 'Para cambiar'), ('pads', '{"pad_contamination_status": "contaminated"}', 'Contaminadas'), ('pads', '{"pad_wear_percent": "mucho"}', null),
  ('rotor', '{"rotor_trueness_status": "replace"}', 'Para cambiar'), ('rotor', '{"rotor_contamination_status": "replace", "rotor_thickness_mm": 1.4}', 'Para cambiar'), ('rotor', '{"rotor_thickness_mm": 1.4}', 'Delgado, 1,4 mm'),
  ('rotor', '{"rotor_thickness_mm": 1.8, "rotor_trueness_status": "misaligned"}', 'Desviado'), ('rotor', '{"rotor_contamination_status": "contaminated"}', 'Contaminado'), ('rotor', '{"rotor_thickness_mm": 0.2}', null),
  ('brake', '{"symptom_keys": ["noise", "low_power"]}', 'Frena poco'), ('brake', '{"symptom_keys": ["spongy_lever"]}', 'Manilla esponjosa'), ('brake', '{"symptom_keys": ["intermittent"]}', 'Frena a ratos'),
  ('brake', '{"symptom_keys": ["rubbing"]}', 'Roza'), ('brake', '{"symptom_keys": ["vibration"]}', 'Vibra'), ('brake', '{"symptom_keys": ["noise"]}', 'Suena'), ('brake', '{"symptom_keys": "noise"}', null),
  ('bearing', '{"hub_bearing_condition": "replace"}', 'Para cambiar'), ('bearing', '{"headset_bearing_condition": "play"}', 'Con juego'), ('bearing', '{"bearing_condition": "rough"}', 'Gira áspero'),
  ('bearing', '{"bearing_condition": "service"}', 'Pide mantención'), ('bearing', '{"noise_status": "creaking"}', 'Suena'), ('bearing', '{"headset_noise_status": "none", "noise_status": "creaking"}', null),
  ('wheel', '{"rim_condition": "cracked"}', 'Llanta trizada'), ('wheel', '{"rim_condition": "replace"}', 'Llanta para cambiar'), ('wheel', '{"rim_condition": "bent"}', 'Llanta doblada'),
  ('wheel', '{"spoke_condition": "broken"}', 'Rayo cortado'), ('wheel', '{"spoke_condition": "loose"}', 'Rayos sueltos'), ('wheel', '{"spoke_condition": "uneven"}', 'Descentrada'),
  ('tire', '{"tire_condition": "replace"}', 'Para cambiar'), ('tire', '{"tire_condition": "damaged"}', 'Dañado'), ('tire', '{"tire_condition": "worn"}', 'Gastado'), ('tube', '{"tube_condition": "flat"}', 'Pinchada'),
  ('chain', '{"chain_wear_percent": 0.75}', 'Muy gastada'), ('chain', '{"chain_wear_percent": 50}', 'Gastada'), ('chain', '{"chain_wear_percent": 30, "chain_wear_band": "over_75"}', null),
  ('chain', '{"chain_wear_band": "over_75"}', 'Muy gastada'), ('chain', '{"chain_wear_band": "50_to_75"}', 'Gastada'),
  ('sprockets', '{"cassette_condition": "replace"}', 'Para cambiar'), ('sprockets', '{"cassette_condition": "worn"}', 'Gastado'), ('chainrings', '{"chainring_condition": "replace"}', 'Para cambiar'),
  ('chainrings', '{"chainring_condition": "worn"}', 'Gastado'), ('derailleur', '{"rear_derailleur_condition": "replace"}', 'Para cambiar'), ('derailleur', '{"rear_derailleur_condition": "bent"}', 'Doblado'),
  ('front_derailleur', '{"front_derailleur_condition": "replace"}', 'Para cambiar'), ('front_derailleur', '{"front_derailleur_condition": "bent"}', 'Doblado'),
  ('shifter', '{"shifter_condition": "replace"}', 'Para cambiar'), ('shifter', '{"shifter_condition": "sticky"}', 'Pegado'),
  ('cables', '{"cable_condition": "frayed"}', 'Piola deshilachada'), ('cables', '{"cable_condition": "replace"}', 'Piolas para cambiar'), ('cables', '{"cable_condition": "housing_damaged"}', 'Funda dañada'),
  ('cables', '{"cable_condition": "corroded"}', 'Piola oxidada'), ('cables', '{"cable_condition": "high_friction", "rear_derailleur_condition": "bent"}', 'Cambio trasero doblado'), ('cables', '{"cable_condition": "high_friction"}', 'Piola dura'),
  ('dirt', '{"chain_lubrication_status": "dirty"}', 'Transmisión sucia'), ('dirt', '{"chain_lubrication_status": "contaminated"}', 'Transmisión sucia'), ('dirt', '{"chain_lubrication_status": "dry"}', 'Transmisión seca'),
  ('fork', '{"fork_condition": "replace"}', 'Para cambiar'), ('fork', '{"fork_condition": "leaking"}', 'Con fuga'), ('fork', '{"fork_condition": "play"}', 'Con juego'), ('fork', '{"fork_condition": "sticky"}', 'Pegada'),
  ('fork', '{"fork_condition": "rough"}', 'Áspera'), ('fork', '{"fork_condition": "service"}', 'Pide mantención'),
  ('otra', '{"fork_condition": "service"}', null), (null, '{"fork_condition": "service"}', null), ('fork', null, null), ('brake', null, null), ('fork', '{}', null);
select is((select string_agg(format('%s %s: %s', p.pieza, p.hoja, public.job_sheet_piece_reason_internal(p.pieza, p.hoja)), ', ') from piezas p
            where public.job_sheet_piece_reason_internal(p.pieza, p.hoja) is distinct from p.pide), null, 'qué pide la hoja de cada pieza, por cada respuesta');
-- Un número mal escrito en una pieza no bota la hoja de las demás.
select is(public.job_sheet_piece_reason_internal('fork', '{"fork_condition": "play", "pad_wear_percent": "1.2.3"}'), 'Con juego', 'un número mal escrito en los frenos no bota lo de la horquilla');

-- De qué son los frenos, por lo que ya tiene el trabajo y por la nota de la hoja.
select is((select string_agg(coalesce(public.job_bike_has_rim_brakes_internal(pg_temp.k(1), null, v.lineas, v.hoja)::text, '—'), ' ' order by v.n) from (values
  (1, '[{"name": "patines vbrake", "gone": false}]'::jsonb, '{}'::jsonb), (2, '[{"name": "pastillas de disco", "gone": false}]', '{}'), (3, '[{"name": "patin y disco", "gone": false}]', '{}'),
  (4, '[{"name": "patines", "gone": true}]', '{}'), (5, '[]', '{"front_brake": {"notes": "Tipo de freno: Hidráulico"}}'), (6, '[]', '{"rear_brake": {"notes": "tipo de freno: Herradura"}}'),
  (7, '[{"name": "patines", "gone": false}]', '{"rear_brake": {"notes": "tipo de freno: disco"}}'), (8, '[{"name": "espatina", "gone": false}]', '{}')) v(n, lineas, hoja)), 'true false — — false true — —', 'de qué son los frenos');

-- Escritas dentro de la consulta: con un `set` propio, la base las llama por fila.
create function pg_temp.se_llama(p_expr text) returns boolean language plpgsql as $$
declare
  v_line text;
  v_name text := substring(p_expr from 'public\.(\w+)\(');
begin
  for v_line in execute format('explain (verbose, costs off) select %s from (select n::text as t, jsonb_build_object(''a'', n) as j, n from generate_series(1, 3) n offset 0) x', p_expr) loop
    if v_line like '%' || v_name || '%' then return true; end if;
  end loop;
  return false;
end $$;
select ok(not pg_temp.se_llama(v.expr), 'corre dentro de la consulta: ' || substring(v.expr from 'public\.(\w+)\(')) from unnest(array[
  'public.chat_message_class_internal(x.j)', 'public.agent_today_message_failed_internal(x.t, x.j)', 'public.chat_after_hours_is_tap_internal(x.j)', 'public.message_said_internal(x.t, x.j)',
  'public.mechanic_job_step_is_wait_code(x.t)', 'public.agent_today_streak_key_internal(x.t, x.t)', 'public.stock_need_whole_packs_internal(x.j, x.n)', 'public.stock_cart_ali_internal(x.t, x.t)']) v(expr);
select ok(pg_temp.se_llama('public.job_line_part_internal(null, x.t, null, x.t)'), 'y se nota cuando no: ésta es de varios pasos');
select ok(not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
                       where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
                         and p.proname in ('chat_message_class_internal', 'agent_today_message_failed_internal', 'chat_after_hours_is_tap_internal', 'message_said_internal', 'mechanic_job_step_is_wait_code',
                                           'agent_today_streak_key_internal', 'stock_need_whole_packs_internal', 'stock_cart_ali_internal', 'job_line_kind_internal', 'job_sheet_asks_internal', 'job_line_part_internal',
                                           'job_sheet_piece_reason_internal')), 'sin su propio `search_path`, nadie de afuera las ejecuta');

select * from finish();
rollback;
