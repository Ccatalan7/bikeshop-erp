begin;
select no_plan();

-- Lo que se saca de un trabajo queda pendiente en la bicicleta (20261217110000): qué se
-- guarda, cuál de eso quedó pendiente de verdad y cuándo deja de estarlo. Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a11d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. Quién puede qué.
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['job_line_part_internal(text,text,text,text)', 'job_sheet_piece_reason_internal(text,jsonb)',
       'job_line_sheet_reason_internal(text,text,boolean,text,jsonb)', 'job_line_kind_internal(uuid,uuid,text,text,text)',
       'job_line_short_name_internal(boolean,text,text)',
       'job_line_same_work_internal(uuid,boolean,text,text,text,uuid,boolean,text,text,text,boolean)',
       'mechanic_job_items_keep_what_left()', 'bike_pending_work_internal(uuid,uuid[],uuid)',
       'bike_pending_work_v1(uuid[],uuid)', 'dismiss_bike_pending_work_v1(uuid,uuid,boolean)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'bike_pending_work_v1(uuid[],uuid): authenticated, dismiss_bike_pending_work_v1(uuid,uuid,boolean): authenticated',
  'el equipo lee y descarta; lo demás es de adentro');
select ok(not has_table_privilege('authenticated', 'public.mechanic_job_declined_items', 'INSERT, UPDATE, DELETE'),
  'la tabla no se escribe desde afuera');

-- 2. Un taller, sus bicis y su catálogo.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pendiente', 'pendiente@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-pendiente@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-pendiente@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Persona Pendiente', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n from generate_series(31, 49) n;

insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'),
  (pg_temp.id(102), pg_temp.id(1), 'Piñones', 'Componentes / Transmisión / Piñones'),
  (pg_temp.id(103), pg_temp.id(1), 'Cassette', 'Componentes / Transmisión / Piñones / Cassette'),
  (pg_temp.id(104), pg_temp.id(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.id(105), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(106), pg_temp.id(1), 'Dirección', 'Servicio / Dirección'),
  (pg_temp.id(107), pg_temp.id(1), 'Ruedas', 'Servicio / Ruedas'),
  (pg_temp.id(108), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones'),
  (pg_temp.id(109), pg_temp.id(1), 'Limpieza', 'Servicio / Limpieza');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Componentes / Transmisión / Piñones'),
    (103, 'Componentes / Transmisión / Piñones / Cassette'), (104, 'Componentes / Frenos / Pastillas'),
    (105, 'Servicio / Frenos'), (106, 'Servicio / Dirección'), (107, 'Servicio / Ruedas'),
    (108, 'Servicio / Mantenciones'), (109, 'Servicio / Limpieza')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PEND-' || v.n, v.price, 0, v.service,
       case when v.service then 'service' else 'product' end, v.active, pg_temp.id(v.cat)
  from (values
    (201, 'Cadena plateada', 16000, false, true, 101), (202, 'Cadena gris', 15000, false, true, 101),
    (203, 'Piñón 7 velocidades', 12000, false, true, 102), (204, 'Cassette 8 velocidades', 26000, false, true, 103),
    (205, 'Pastillas de disco', 8000, false, true, 104), (206, 'Pastillas descontinuadas', 0, false, false, 104),
    (211, 'Purgado de frenos', 18000, true, true, 105), (212, 'Regulación de frenos', 4000, true, true, 105),
    (213, 'Mantención de dirección', 5000, true, true, 106), (214, 'Ajuste de dirección', 3000, true, true, 106),
    (215, 'Mantención de maza', 8000, true, true, 107), (216, 'Mantención completa', 70000, true, true, 108),
    (217, 'Limpieza general', 8000, true, true, 109)) v(n, name, price, service, active, cat);

create function pg_temp.job(p_n integer, p_bike integer, p_status text default 'DIAGNOSTICO') returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-PEND-' || p_n, pg_temp.id(21),
    case when p_bike is null then null else pg_temp.id(p_bike) end, 'quotation', 'pending', now() + interval '7 days',
    p_status, (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = p_status),
    'NORMAL', 'Revisión', 0, pg_temp.id(11));
$$;
-- Una línea: `p_ago` es cuánto hace que entró.
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_quantity numeric default 1,
  p_ago interval default '2 days', p_side text default 'none', p_price numeric default null) returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type,
    quantity, unit_price, total_price, location_key, created_at)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, p_quantity, coalesce(p_price, p.price),
    p_quantity * coalesce(p_price, p.price), p_side, now() - p_ago
    from public.products p where p.id = pg_temp.id(p_product);
$$;
-- El presupuesto salió hace `p_ago`.
create function pg_temp.sent(p_job integer, p_ago interval default '1 day', p_version integer default 1) returns void language sql as $$
  insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, first_sent_at, last_sent_at, source)
  values (pg_temp.id(1), pg_temp.id(p_job), p_version, 100000, now() - p_ago, now() - p_ago, 'historia');
$$;
create function pg_temp.takes_out(p_n integer) returns void language sql as $$
  delete from public.mechanic_job_items where id = pg_temp.id(p_n);
$$;
create function pg_temp.status(p_job integer, p_status text) returns void language sql as $$
  update public.mechanic_jobs set status = p_status,
    status_id = (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = p_status)
   where id = pg_temp.id(p_job);
$$;
-- Lo pendiente de una bici, en una línea: `nombre xN (motivo de por qué cuenta)`.
create function pg_temp.pending(p_bike integer, p_job integer default null) returns text language sql as $$
  select string_agg(w.name || ' x' || trim_scale(w.quantity) || ' ' || w.basis, ', ' order by w.name, w.detail)
    from public.bike_pending_work_internal(pg_temp.id(1),
      case when p_bike is null then '{}'::uuid[] else array[pg_temp.id(p_bike)] end,
      case when p_job is null then null else pg_temp.id(p_job) end) w;
$$;

-- 3. Lo que sale queda guardado, entero y con su bici.
select pg_temp.job(301, 31);
select pg_temp.line(401, 301, 201), pg_temp.line(402, 301, 211, 2), pg_temp.line(403, 301, 213);
select pg_temp.sent(301);
select pg_temp.takes_out(401), pg_temp.takes_out(402);
select results_eq(
  $$ select origin, product_name, quantity, total_price, bike_id, job_stage, item->>'product_id'
       from public.mechanic_job_declined_items where job_id = pg_temp.id(301) order by product_name $$,
  $$ values ('left', 'Cadena plateada', 1::numeric, 16000::numeric, pg_temp.id(31), 'recepcion', pg_temp.id(201)::text),
            ('left', 'Purgado de frenos', 2::numeric, 36000::numeric, pg_temp.id(31), 'recepcion', pg_temp.id(211)::text) $$,
  'cada línea que sale queda entera, con su bici y la etapa del trabajo');
select is(pg_temp.pending(31), 'Cadena plateada x1 sent, Purgado de frenos x2 sent',
  'iban en el presupuesto enviado: quedaron pendientes');
select is((select count(*)::int from public.bike_observations where bike_id = pg_temp.id(31) and source = 'job_declined_item'), 0,
  'no se anota como «No aceptó» en la memoria de la bici: eso lo dice una persona');
select is((select bool_and(same_job) from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(31)], pg_temp.id(301))), true,
  'mirado desde su trabajo, dice que es de ése');
select is((select bool_or(same_job) from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(31)], null)), false,
  'mirado desde la bici, no');

-- 4. Corregir lo que se escribió no es dejar algo pendiente.
select pg_temp.job(302, 32);
select pg_temp.line(411, 302, 201, 1, '20 minutes'), pg_temp.line(412, 302, 203, 1, '3 hours');
select pg_temp.takes_out(411), pg_temp.takes_out(412);
select is((select count(*)::int from public.mechanic_job_declined_items where job_id = pg_temp.id(302)), 2, 'las dos quedan guardadas');
select is(pg_temp.pending(32), 'Piñón 7 velocidades x1 job',
  'la de veinte minutos era una corrección; la que estuvo tres horas la encontró el diagnóstico, aunque no se ofreció');

-- 5. Cambiarla por otra que hace lo mismo tampoco.
select pg_temp.job(303, 33);
select pg_temp.line(421, 303, 201), pg_temp.line(422, 303, 213), pg_temp.line(423, 303, 203), pg_temp.line(424, 303, 205);
select pg_temp.sent(303);
select pg_temp.line(425, 303, 202, 1, '1 hour'), pg_temp.line(426, 303, 214, 1, '1 hour'), pg_temp.line(427, 303, 204, 1, '1 hour');
select pg_temp.takes_out(421), pg_temp.takes_out(422), pg_temp.takes_out(423), pg_temp.takes_out(424);
select is(pg_temp.pending(33), 'Pastillas de disco x1 sent',
  'otra cadena, un ajuste en vez de la mantención y un cassette en vez del piñón las reemplazan; las pastillas, nada');

-- Cambiada en la misma fila, o dos fichas que se unieron.
select pg_temp.job(304, 34);
select pg_temp.line(431, 304, 201), pg_temp.line(432, 304, 205), pg_temp.line(433, 304, 203);
select pg_temp.sent(304);
update public.mechanic_job_items set product_id = pg_temp.id(202), product_name = 'Cadena gris', unit_price = 15000 where id = pg_temp.id(431);
update public.mechanic_job_items set product_id = pg_temp.id(206) where id = pg_temp.id(432);
update public.mechanic_job_items set product_id = pg_temp.id(217), product_name = 'Limpieza general', item_type = 'service' where id = pg_temp.id(433);
select is((select string_agg(product_name, ', ' order by product_name) from public.mechanic_job_declined_items where job_id = pg_temp.id(304)),
  'Cadena plateada, Piñón 7 velocidades', 'un cambio de ficha con el mismo nombre no es una salida');
select is(pg_temp.pending(34), 'Piñón 7 velocidades x1 sent', 'cadena por cadena, resuelto; piñón por limpieza, no');

-- 6. Adelante y atrás son trabajos distintos.
select pg_temp.job(305, 35);
select pg_temp.line(441, 305, 215, 1, '2 days', 'front'), pg_temp.line(442, 305, 215, 1, '2 days', 'rear');
select pg_temp.sent(305);
select pg_temp.takes_out(441);
select is((select name || ' · ' || detail from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(35)], null)),
  'Mantención de maza · Delantero', 'se hizo la trasera: la delantera sigue pendiente');

-- 7. Una mantención completa trae los servicios, no los repuestos.
select pg_temp.job(306, 36);
select pg_temp.line(451, 306, 212), pg_temp.line(452, 306, 213), pg_temp.line(453, 306, 201);
select pg_temp.sent(306);
select pg_temp.line(454, 306, 216, 1, '1 hour');
select pg_temp.takes_out(451), pg_temp.takes_out(452), pg_temp.takes_out(453);
select is(pg_temp.pending(36), 'Cadena plateada x1 sent', 'la cadena sigue faltando');

-- 8. Bajar la cantidad deja pendiente lo que falta, salvo una limpieza.
select pg_temp.job(307, 37);
select pg_temp.line(461, 307, 215, 3), pg_temp.line(462, 307, 217, 2);
select pg_temp.sent(307);
update public.mechanic_job_items set quantity = 2 where id = pg_temp.id(461);
update public.mechanic_job_items set quantity = 1 where id in (pg_temp.id(461), pg_temp.id(462));
select is(pg_temp.pending(37), 'Mantención de maza x1 sent, Mantención de maza x1 sent', 'faltan dos mazas; la limpieza sólo bajó de precio');
update public.mechanic_job_items set quantity = 2 where id = pg_temp.id(461);
select is(pg_temp.pending(37), 'Mantención de maza x1 sent', 'volvió una: falta una');
update public.mechanic_job_items set quantity = 3 where id = pg_temp.id(461);
select is(pg_temp.pending(37), null, 'volvieron todas: no falta nada');

-- 9. Se hizo después, en otro trabajo de la misma bici.
select pg_temp.job(308, 38);
select pg_temp.line(471, 308, 201), pg_temp.line(472, 308, 211);
select pg_temp.sent(308);
select pg_temp.takes_out(471), pg_temp.takes_out(472), pg_temp.status(308, 'ENTREGADO');
select is(pg_temp.pending(38), 'Cadena plateada x1 sent, Purgado de frenos x1 sent', 'entregado, sigue pendiente en la bici');
select pg_temp.job(309, 38);
select is(pg_temp.pending(38, 309), 'Cadena plateada x1 sent, Purgado de frenos x1 sent', 'y sale en el trabajo que se abre cuando vuelve');
select is((select bool_or(same_job) from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(38)], pg_temp.id(309))), false, 'dicho como de antes');
select pg_temp.line(473, 309, 202, 1, '0 minutes');
select is(pg_temp.pending(38, 309), 'Purgado de frenos x1 sent', 'se le puso una cadena: queda el purgado');
select pg_temp.status(309, 'CANCELADO');
select is(pg_temp.pending(38), 'Cadena plateada x1 sent, Purgado de frenos x1 sent', 'ese trabajo se canceló: no se hizo');
select pg_temp.status(309, 'DIAGNOSTICO'), pg_temp.sent(309, '0 minutes');
select pg_temp.takes_out(473);
select is((select string_agg(job_number || ' ' || name, ', ' order by name) from public.bike_pending_work_internal(pg_temp.id(1), array[pg_temp.id(38)], null)),
  'PG-PEND-309 Cadena gris, PG-PEND-308 Purgado de frenos', 'lo mismo pendiente dos veces sale una vez, la última');

-- 10. Un trabajo cancelado después del presupuesto: queda pendiente todo.
select pg_temp.job(310, 39), pg_temp.job(311, 40);
select pg_temp.line(481, 310, 201), pg_temp.line(482, 310, 213), pg_temp.line(483, 310, 203), pg_temp.line(484, 311, 201);
select pg_temp.sent(310);
select pg_temp.takes_out(483);
select pg_temp.status(310, 'CANCELADO'), pg_temp.status(311, 'CANCELADO');
select is(pg_temp.pending(39), 'Cadena plateada x1 sent, Mantención de dirección x1 sent, Piñón 7 velocidades x1 sent', 'lo que quedaba y lo que ya se había sacado');
select is(pg_temp.pending(40), null, 'si nunca se le envió, un trabajo cancelado no deja nada');

-- 11. Lo que se corrige en un trabajo ya entregado no es del cliente.
select pg_temp.job(312, 41);
select pg_temp.line(491, 312, 201), pg_temp.sent(312);
select pg_temp.status(312, 'ENTREGADO');
select pg_temp.takes_out(491);
select is(pg_temp.pending(41), null, 'no queda pendiente');
select is((select job_stage from public.mechanic_job_declined_items where job_id = pg_temp.id(312)), 'cerrado', 'pero queda guardado que salió');

-- 12. «No aceptó» sigue igual, y no se guarda dos veces.
select pg_temp.job(313, 42);
select pg_temp.line(501, 313, 201), pg_temp.line(502, 313, 205);
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select public.decline_mechanic_job_line_v1(pg_temp.id(501), null, 'Lo hace en marzo', 'pend:no');
select is((select string_agg(origin || ' ' || note, ', ') from public.mechanic_job_declined_items where job_id = pg_temp.id(313)),
  'declined Lo hace en marzo', 'una sola vez, con su motivo');
select is((select basis || ' ' || note from public.bike_pending_work_v1(array[pg_temp.id(42)])), 'declined Lo hace en marzo', 'y queda pendiente');
select is((select count(*)::int from public.bike_observations where bike_id = pg_temp.id(42) and source = 'job_declined_item'), 1, 'con su aviso en la memoria de la bici');
delete from public.mechanic_job_items where id = pg_temp.id(502);
select is((select declined_by from public.mechanic_job_declined_items where job_id = pg_temp.id(313) and origin = 'left'), pg_temp.id(11), 'dice quién sacó la otra');
select is((select string_agg(state || ' ' || product_name, ', ' order by product_name) from public.mechanic_job_line_approvals_v1(pg_temp.id(313))),
  'declined Cadena plateada', 'la que salió sola no se muestra como «No aceptó»');

-- 13. Vuelve al trabajo con el mismo «Deshacer».
select public.restore_mechanic_job_declined_line_v1(
  (select id from public.mechanic_job_declined_items where job_id = pg_temp.id(313) and origin = 'left'), 'pend:vuelve');
select is((select count(*)::int from public.mechanic_job_items where id = pg_temp.id(502)), 1, 'la línea vuelve con su mismo id');
select is((select string_agg(name, ', ') from public.bike_pending_work_v1(array[pg_temp.id(42)])), 'Cadena plateada', 'y deja de estar pendiente');

-- 14. «Ya no corre», y su vuelta atrás.
select public.dismiss_bike_pending_work_v1(w.item_id, w.declined_id) from public.bike_pending_work_v1(array[pg_temp.id(42)]) w;
select is(pg_temp.pending(42), null, 'descartado, no sale más');
select public.dismiss_bike_pending_work_v1(null, (select id from public.mechanic_job_declined_items where operation_key = 'pend:no'), false);
select is(pg_temp.pending(42), 'Cadena plateada x1 declined', 'y se puede deshacer');
select public.dismiss_bike_pending_work_v1(pg_temp.id(481));
select is(pg_temp.pending(39), 'Mantención de dirección x1 sent, Piñón 7 velocidades x1 sent', 'también una línea de un trabajo cancelado');
select is((select count(*)::int from public.mechanic_job_items where id = pg_temp.id(481)), 1, 'que sigue en su trabajo');
select public.dismiss_bike_pending_work_v1(pg_temp.id(481), null, false);
select is(pg_temp.pending(39), 'Cadena plateada x1 sent, Mantención de dirección x1 sent, Piñón 7 velocidades x1 sent', 'y vuelve');

-- 15. El precio: el repuesto, a lo de hoy; el servicio, a lo que se ofreció si fue más.
select pg_temp.job(314, 43);
select pg_temp.line(511, 314, 201, 1, '2 days', 'none', 14000), pg_temp.line(512, 314, 217, 1, '2 days', 'none', 12000),
       pg_temp.line(513, 314, 206, 1, '2 days', 'none', 9000);
select pg_temp.sent(314);
select pg_temp.takes_out(511), pg_temp.takes_out(512), pg_temp.takes_out(513);
select results_eq(
  $$ select name, unit_price::int, offered_unit_price::int from public.bike_pending_work_v1(array[pg_temp.id(43)]) order by name $$,
  $$ values ('Cadena plateada', 16000, 14000), ('Limpieza general', 12000, 12000), ('Pastillas descontinuadas', 9000, 9000) $$,
  'y lo que ya no se vende, a lo que se ofreció');

-- 16. El motivo, de la hoja del diagnóstico.
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data) values
  (pg_temp.id(601), pg_temp.id(1), pg_temp.id(314), pg_temp.id(43),
   '{"drivetrain": {"chain_wear_percent": 85, "cassette_condition": "ok", "chain_lubrication_status": "dirty"},
     "front_brake": {"pad_wear_percent": 20}, "rear_brake": {"pad_wear_percent": 90, "pad_contamination_status": "ok"}}')
on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
select is((select string_agg(name || ': ' || reason, ', ' order by name) from public.bike_pending_work_v1(array[pg_temp.id(43)])),
  'Cadena plateada: Muy gastada, Limpieza general: Transmisión sucia, Pastillas descontinuadas: Cambio urgente atrás', 'cada línea con lo suyo');
select is(public.job_line_sheet_reason_internal('brakes', 'Componentes / Frenos / Rotores', false, 'none',
    '{"front_brake": {"pad_wear_percent": 90, "rotor_thickness_mm": "1.49"}, "rear_brake": {"pad_wear_percent": 90}}'),
  'Delgado, 1,49 mm adelante', 'un disco no está gastado porque lo estén sus pastillas');
select is(public.job_line_sheet_reason_internal('hubs', 'Servicio / Ruedas', true, 'none',
    '{"front_wheel": {"hub_bearing_condition": "play"}, "rear_wheel": {"hub_bearing_condition": "rough"}}'),
  'Con juego adelante · Gira áspero atrás', 'cada rueda con lo suyo');
select is(public.job_line_sheet_reason_internal('hubs', 'Servicio / Ruedas', true, 'rear',
    '{"front_wheel": {"hub_bearing_condition": "play"}, "rear_wheel": {"hub_bearing_condition": "ok"}}'),
  null, 'y la trasera no hereda lo de la delantera');
-- El formulario guarda 60 cuando alguien elige «Desgastada»: nadie midió un 60 %.
select is((select string_agg(v.piece || ' ' || v.worn || ': ' || coalesce(public.job_sheet_piece_reason_internal(v.piece, jsonb_build_object(v.key, v.worn)), '—'), ', ' order by v.n)
    from (values (1, 'pads', 'pad_wear_percent', 25.0), (2, 'pads', 'pad_wear_percent', 60), (3, 'pads', 'pad_wear_percent', 90),
                 (4, 'chain', 'chain_wear_percent', 10), (5, 'chain', 'chain_wear_percent', 0.55), (6, 'chain', 'chain_wear_percent', 60),
                 (7, 'chain', 'chain_wear_percent', 85)) v(n, piece, key, worn)),
  'pads 25.0: —, pads 60: Gastadas, pads 90: Cambio urgente, chain 10: —, chain 0.55: Gastada, chain 60: Gastada, chain 85: Muy gastada',
  'el desgaste se dice en palabras, con los cortes del formulario');
select is((select string_agg(coalesce(public.job_sheet_piece_reason_internal(v.piece, v.seen::jsonb), '—'), ', ' order by v.n)
    from (values (1, 'pads', '{"pad_wear_percent": 60, "pad_contamination_status": "replace"}'), (2, 'wheel', '{"spoke_condition": "broken", "rim_condition": "attention"}'),
                 (3, 'cables', '{"cable_condition": "replace"}'), (4, 'derailleur', '{"rear_derailleur_condition": "replace"}'),
                 (5, 'fork', '{"fork_condition": "leaking"}'), (6, 'bearing', '{"headset_noise_status": "clicking"}'),
                 (7, 'bearing', '{"headset_bearing_condition": "play", "headset_noise_status": "clicking"}'),
                 (8, 'sprockets', '{"cassette_condition": "attention"}'), (9, 'rotor', '{"rotor_thickness_mm": "1.49"}')) v(n, piece, seen)),
  'Para cambiar, Rayo cortado, Piolas para cambiar, Para cambiar, Con fuga, Suena, Con juego, —, Delgado, 1,49 mm',
  'cada estado malo de la hoja dice algo, y lo que se mide, su medida');

select is((select string_agg(public.job_line_short_name_internal(v.service, v.path, v.name), ' | ' order by v.n)
    from (values (1, false, 'Componentes / Transmisión / Cadenas', 'CADENA 1/2 X 3/32 116 E 6 VEL'),
      (2, false, 'Componentes / Transmisión / Piñones / Cassette', 'CASSETTE 8V 12-32'),
      (3, false, 'Componentes / Frenos / Pastillas', 'PATIN FRENO M.T.B. TUERCA'), (4, false, 'Componentes / Frenos / Pastillas', 'Pastilla Freno Disco'),
      (5, true, 'Servicio / Ruedas', 'Centrado de rueda (c/u)'), (6, false, 'Accesorios / Luces', 'LUZ TRASERA USB'),
      (7, false, null, 'Extensión larguísima para una postiza que nadie termina de leer')) v(n, service, path, name)),
  'Cadena | Piñón | Patines de freno | Pastillas de freno | Centrado de rueda | Luz trasera usb | Extensión larguísima para una postiza', 'cada cosa con el nombre con que se dice');

-- 17. Lo que no es una salida.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select pg_temp.job(315, 44);
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values (pg_temp.id(602), pg_temp.id(1), pg_temp.id(315), pg_temp.id(45));
select pg_temp.line(521, 315, 201), pg_temp.line(522, 315, 203), pg_temp.line(523, 315, 205, 1, '2 days', 'none', 0);
update public.mechanic_job_items set job_bike_id = pg_temp.id(602) where id = pg_temp.id(522);
delete from public.mechanic_job_bikes where id = pg_temp.id(602);
select is((select count(*)::int from public.mechanic_job_declined_items where job_id = pg_temp.id(315)), 0, 'una bici que sale del trabajo se lleva sus líneas');
select pg_temp.takes_out(523);
select is((select count(*)::int from public.mechanic_job_declined_items where job_id = pg_temp.id(315)), 0, 'una línea sin precio no es un trabajo por hacer');
select lives_ok($$ delete from public.mechanic_jobs where id = pg_temp.id(315) $$, 'borrar el trabajo entero no tropieza');

-- 18. Un trabajo sin bici muestra lo suyo, y otro taller no ve nada.
select pg_temp.job(316, null);
select pg_temp.line(531, 316, 201), pg_temp.sent(316);
select pg_temp.takes_out(531);
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select is((select string_agg(name, ', ') from public.bike_pending_work_v1(null, pg_temp.id(316))), 'Cadena plateada', 'en el trabajo se ve aunque no tenga bici');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select is((select count(*)::int from public.bike_pending_work_v1(array[pg_temp.id(31), pg_temp.id(39)], pg_temp.id(316))), 0, 'el taller vecino no ve nada');
select throws_ok($$ select public.dismiss_bike_pending_work_v1(pg_temp.id(481)) $$, 'P0002', 'Eso ya no está pendiente.', 'ni descarta nada');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::int from public.bike_pending_work_v1(array[pg_temp.id(31)])), 0, 'sin sesión tampoco');
select throws_ok($$ select public.dismiss_bike_pending_work_v1(pg_temp.id(481)) $$, '42501', 'Se necesita una sesión del taller.', 'ni se descarta');

select * from finish();
rollback;
