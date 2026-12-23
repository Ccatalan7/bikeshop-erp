-- Un pedido por transferencia no se queda esperando un clic. Datos inventados;
-- la cola de correos sólo existe dentro de esta transacción.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'a2860000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n integer) returns uuid language sql immutable as $$
  select ('a2860000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid $$;
insert into public.tenants (id, shop_name, is_active, timezone) values (pg_temp.t(), 'Tienda de prueba', true, 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('a2860000-0000-4000-8000-000000000099', 'authenticated', 'authenticated', 'equipo-reloj@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'a2860000-0000-4000-8000-000000000099';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values ('a2860000-0000-4000-8000-000000000099', pg_temp.t(), 'admin', '{}', true);
-- 1: de sobra; 2: la última; 3: sin control de stock.
insert into public.products (id, tenant_id, name, sku, price, website_price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level, is_active, is_published, show_on_website)
select pg_temp.p(n), pg_temp.t(), 'Repuesto ' || n, 'RL-' || n, 11900, 11900, 3000, 19, 'product', false, 'inventory',
       n <> 3, case n when 1 then 20 when 2 then 1 else 0 end, case n when 1 then 20 when 2 then 1 else 0 end, 0, 100, true, true, true
  from generate_series(1, 3) n;
-- El reloj sólo cree en lo que alguien vio hace poco: los dos se contaron.
insert into public.stock_counts (tenant_id, product_id, group_key, seen, counted, operation_key)
select pg_temp.t(), pg_temp.p(n), 'prueba', 1, 1, 'conteo-' || n from generate_series(1, 2) n;
insert into public.website_settings (tenant_id, key, value)
select pg_temp.t(), 'payment_transfer_' || k, case k when 'contact_email' then 'pagos@example.invalid'
         when 'account_number' then '00001234' else 'Texto ' || k end
  from unnest(array['bank_name','account_type','account_number','account_holder','rut','contact_email','checkout','received_subject',
    'received_body','confirmed_subject','confirmed_body','missing_subject','missing_body','paid_subject','paid_body','ready_subject','ready_body']) k
on conflict (tenant_id, key) do update set value = excluded.value;
-- Lunes a viernes de 10:30 a 19:00.
insert into public.website_settings (tenant_id, key, value)
select pg_temp.t(), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(1, 5) d
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.transactional_email_settings (tenant_id, enabled, delivery_mode, from_name, from_email)
values (pg_temp.t(), true, 'send', 'Prueba', 'tienda@example.invalid')
on conflict (tenant_id) do update set enabled = true, delivery_mode = 'send', from_name = excluded.from_name, from_email = excluded.from_email;
insert into public.online_transfer_settings values (pg_temp.t(), 'live');

create function pg_temp.act_as(who uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when who is null then '{}'
    else jsonb_build_object('sub', who, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(who::text, ''), true);
end $$;
create temp table bought (k text primary key, id uuid);
create function pg_temp.buy(name text, product integer, units integer default 1, delivery text default 'pickup') returns uuid
language plpgsql as $$
declare made uuid;
begin
  perform pg_temp.act_as(null);
  made := (public.create_public_online_order_with_access(jsonb_build_object('tenant_id', pg_temp.t(),
    'checkout_idempotency_key', gen_random_uuid(), 'customer_email', 'cliente-' || name || '@example.invalid',
    'customer_name', 'Cliente ' || name, 'delivery_type', delivery, 'payment_method', 'transfer'),
    jsonb_build_array(jsonb_build_object('product_id', pg_temp.p(product), 'quantity', units)))->>'order_id')::uuid;
  insert into pg_temp.bought values (name, made);
  return made;
end $$;
create function pg_temp.o(name text) returns uuid language sql stable as $$ select id from pg_temp.bought where k = name $$;
create function pg_temp.s(name text) returns public.online_transfer_stock language sql stable as $$
  select s from public.online_transfer_stock s where s.order_id = pg_temp.o(name) $$;
create function pg_temp.mails(name text) returns text language sql stable as $$
  select string_agg(b.message_kind, ' ' order by b.created_at) from public.transactional_email_outbox b where b.order_id = pg_temp.o(name) $$;
create function pg_temp.said(name text, what text default 'online_order_waiting') returns text language sql stable as $$
  select n.title || ' | ' || n.body from public.erp_notifications n where n.entity_id = pg_temp.o(name) and n.type = what $$;
-- La hora del pedido [name] se cumplió, y nada más.
create function pg_temp.ring(name text) returns jsonb language plpgsql as $$
begin
  update public.online_transfer_stock set clock_at = null where tenant_id = pg_temp.t() and order_id <> pg_temp.o(name);
  update public.online_transfer_stock set clock_at = clock_timestamp() where order_id = pg_temp.o(name);
  perform pg_temp.act_as(null);
  return public.online_transfers_run_internal(clock_timestamp());
end $$;
create function pg_temp.today(name text, elapsed interval default '0') returns text language sql stable as $$
  select f.kind from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp() + elapsed) f
   where f.data#>>'{web,id}' = pg_temp.o(name)::text $$;

-- 0. Quién puede qué ---------------------------------------------------------
select ok(not has_function_privilege('authenticated', 'public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)', 'execute')
  and not has_function_privilege('service_role', 'public.online_transfers_run_internal(timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.online_order_waits_for_stock_v1(uuid)', 'execute')
  and has_function_privilege('service_role', 'public.online_order_waits_for_stock_v1(uuid)', 'execute'),
  'nadie confirma por su cuenta desde afuera');

-- 1. Una hora con el taller abierto -------------------------------------------
delete from public.workshop_calendar_days where tenant_id = pg_temp.t();
create function pg_temp.at_hour(moment timestamp) returns text language sql stable as $$
  select to_char(public.workshop_open_moment_internal(pg_temp.t(), moment at time zone 'America/Santiago', 60)
                 at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') $$;
select is(pg_temp.at_hour('2026-12-22 12:00'), '2026-12-22 13:00', 'en horario, una hora después');
select is(pg_temp.at_hour('2026-12-20 19:42'), '2026-12-21 11:30', 'un domingo en la noche, el lunes a las 11:30');
select is(pg_temp.at_hour('2026-12-22 18:30'), '2026-12-23 11:00', 'lo que faltaba al cerrar se completa al otro día');
insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin) values (pg_temp.t(), '2026-12-23', true, 'Cerrado', 'workshop')
on conflict do nothing;
select is(pg_temp.at_hour('2026-12-22 18:30'), '2026-12-24 11:00', 'un día cerrado no cuenta');
select is(public.workshop_open_moment_internal(gen_random_uuid(), now(), 60), null::timestamptz, 'sin horario escrito no hay reloj');

-- 2. Al comprar ----------------------------------------------------------------
select pg_temp.buy('sobra', 1);
select ok((pg_temp.s('sobra')).waiting_since is not null and (pg_temp.s('sobra')).confirmed_at is null, 'el cliente quedó esperando');
select is((pg_temp.s('sobra')).clock_at, public.workshop_open_moment_internal(pg_temp.t(), (pg_temp.s('sobra')).waiting_since, 60),
  'y el reloj sabe a qué hora le toca');
select is(public.work_next_due_internal('web_transfers', now()), (select min(clock_at) from public.online_transfer_stock), 'el reloj común lo espera a esa hora');
select ok(exists (select from public.work_wakeups where worker = 'web_transfers'), 'y la compra lo despertó');
select ok('web_transfers' = any(public.work_workers_internal()), 'está entre los trabajadores que la defensa revisa');
select ok(public.online_order_waits_for_stock_v1(pg_temp.o('sobra')), 'el aviso del teléfono pide mirar el stock');
select is(public.online_transfers_run_internal(clock_timestamp() - interval '1 minute'), '{"confirmed":0,"held":0}'::jsonb, 'antes de su hora no hace nada');
select is(pg_temp.today('sobra'), 'web_stock', 'mientras tanto está en Hoy');

-- 3. De sobra: se confirma solo ---------------------------------------------------
select is(pg_temp.ring('sobra'), '{"confirmed":1,"held":0}'::jsonb, 'cumplida la hora, el reloj confirma');
select ok((pg_temp.s('sobra')).confirmed_at is not null and (pg_temp.s('sobra')).confirmed_by_clock and (pg_temp.s('sobra')).clock_at is null,
  'queda escrito que no fue una persona');
select is(pg_temp.mails('sobra'), 'order_received transfer_stock_confirmed', 'sale el correo con la cuenta');
select ok((select e.actor_id is null and e.request_snapshot->>'source' = 'clock' from public.online_order_events e
   where e.order_id = pg_temp.o('sobra') and e.event_type = 'transfer_stock_confirmed'), 'el historial dice que fue el reloj');
select is((select count(*) from public.online_order_inventory_reservations r where r.order_id = pg_temp.o('sobra') and r.state = 'active'
   and r.expires_at > now() + interval '23 hours'), 1::bigint, 'y lo aparta por un día');
select is(pg_temp.said('sobra'), null::text, 'no hay nada que avisar');
select is(pg_temp.ring('sobra'), '{"confirmed":0,"held":0}'::jsonb, 'volver a sonar no hace nada');
select is(pg_temp.mails('sobra'), 'order_received transfer_stock_confirmed', 'ni repite el correo');
select ok(not public.online_order_waits_for_stock_v1(pg_temp.o('sobra')), 'ya no espera stock');
select is(pg_temp.today('sobra'), null::text, 'sale de Hoy');
select is(pg_temp.today('sobra', '25 hours'), 'web_transfer', 'y vuelve al día si no llega la plata');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok((public.get_online_order_transfer_v1(pg_temp.o('sobra')) @> '{"active":true,"automatic":true}'), 'la ficha dice que se confirmó solo');

-- 4. Pagado: primero se prepara -----------------------------------------------------
select public.confirm_online_order_payment(pg_temp.o('sobra'), 'PRUEBA-1', clock_timestamp());
select is((select status from public.online_orders where id = pg_temp.o('sobra')), 'confirmed', 'nadie lo ha visto: no está listo para retirar');
select is(pg_temp.mails('sobra'), 'order_received transfer_stock_confirmed payment_confirmed', 'el cliente sabe que el pago llegó');
select is(pg_temp.said('sobra', 'online_order_paid'), null::text, 'lo registró una persona: no se le avisa');
select ok(exists (select from public.agent_today_orders_internal(pg_temp.t(), null, clock_timestamp()) f
   where f.kind = 'web_prepare' and f.data#>>'{web,id}' = pg_temp.o('sobra')::text), 'y en Hoy está por preparar');

select pg_temp.buy('persona', 1);
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('persona')) @> '{"automatic":false}', 'una persona lo confirma antes');
select ok((pg_temp.s('persona')).clock_at is null, 'y el reloj ya no tiene que mirarlo');
-- La plata la cruzó el servidor con la cartola: nadie del taller se enteró.
select pg_temp.act_as(null);
select public.online_transfer_payment_internal(pg_temp.t(), pg_temp.o('persona'), 'PRUEBA-2', clock_timestamp(), gen_random_uuid());
select is((select status from public.online_orders where id = pg_temp.o('persona')), 'ready_for_pickup', 'con el producto visto, queda listo');
select is(pg_temp.mails('persona'), 'order_received transfer_stock_confirmed ready_for_pickup', 'con un solo correo');
select ok(pg_temp.said('persona', 'online_order_paid') like 'Venta online pagada | WEB-% · Cliente persona · $%', 'y el taller recibe el aviso');

-- 5. Lo que el reloj no puede afirmar --------------------------------------------------
select pg_temp.buy('ultima', 2);
select is(pg_temp.ring('ultima'), '{"confirmed":0,"held":1}'::jsonb, 'con la última unidad no confirma');
select ok(pg_temp.said('ultima') like 'Pedido web sin confirmar | WEB-% · Cliente ultima · $11.900 · queda la última', 'avisa por qué');
select is((select route from public.erp_notifications where entity_id = pg_temp.o('ultima') and type = 'online_order_waiting'),
  '/website/orders?order=' || pg_temp.o('ultima'), 'y el aviso abre el pedido');
select is(pg_temp.mails('ultima'), 'order_received', 'sin escribirle al cliente');
select is(pg_temp.today('ultima'), 'web_stock', 'sigue en Hoy');
select ok((pg_temp.s('ultima')).clock_at is null, 'y no insiste');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('ultima'))->>'confirmed_at' is not null, 'quien ve la última la confirma');

select pg_temp.buy('comprobante', 1);
insert into public.mail_mailboxes (tenant_id, address, provider, is_active) values (pg_temp.t(), 'pagos@example.invalid', 'gmail', true);
select public.mail_upsert_messages_v1((select id from public.mail_mailboxes where tenant_id = pg_temp.t()), jsonb_build_array(jsonb_build_object(
  'provider_message_id', 'comprobante-1', 'direction', 'in', 'subject', 'Comprobante ' || o.order_number, 'from_address', 'cliente-comprobante@example.invalid',
  'to_addresses', jsonb_build_array('pagos@example.invalid'), 'received_at', clock_timestamp(), 'body_text', 'Transferencia realizada')))
  from public.online_orders o where o.id = pg_temp.o('comprobante');
select is((select state from public.online_transfer_receipts where order_id = pg_temp.o('comprobante')), 'queued', 'llegó un comprobante y nadie lo ha leído');
select is(pg_temp.ring('comprobante'), '{"confirmed":0,"held":1}'::jsonb, 'no se le pide pagar otra vez');
select ok(pg_temp.said('comprobante') like '% · por revisar', 'lo mira una persona');

select pg_temp.buy('suelto', 3);
select is(pg_temp.ring('suelto'), '{"confirmed":0,"held":1}'::jsonb, 'sin control de stock no hay qué afirmar');

-- Los compromisos de otros pedidos se descuentan: 20 menos lo apartado.
select pg_temp.buy('muchos', 1, 16);
select is(pg_temp.ring('muchos'), '{"confirmed":1,"held":0}'::jsonb, 'dieciséis de veinte, con otros tres pedidos: aún sobra');
select pg_temp.buy('resto', 1, 1);
select is(pg_temp.ring('resto'), '{"confirmed":0,"held":1}'::jsonb, 'el que sigue ya es el último');

-- 6. Cosas que pasan entremedio ---------------------------------------------------------
update public.products set inventory_qty = 100, stock_quantity = 100 where id = pg_temp.p(1);
select pg_temp.buy('apagado', 1);
update public.online_transfer_settings set mode = 'shadow' where tenant_id = pg_temp.t();
select is(pg_temp.ring('apagado'), '{"confirmed":0,"held":0}'::jsonb, 'apagado, el reloj no hace nada');
select is(pg_temp.said('apagado'), null::text, 'ni avisa');
update public.online_transfer_settings set mode = 'live' where tenant_id = pg_temp.t();

select pg_temp.buy('sin_correo', 1);
update public.transactional_email_settings set enabled = false, delivery_mode = 'dry_run' where tenant_id = pg_temp.t();
select is(pg_temp.ring('sin_correo'), '{"confirmed":0,"held":1}'::jsonb, 'si el correo no puede salir, no lo da por confirmado');
select ok((pg_temp.s('sin_correo')).confirmed_at is null and not exists (select from public.online_order_events
   where order_id = pg_temp.o('sin_correo') and event_type = 'transfer_stock_confirmed'), 'y no queda nada a medias');
update public.transactional_email_settings set enabled = true, delivery_mode = 'send' where tenant_id = pg_temp.t();

select pg_temp.buy('falla', 1);
update public.online_orders set total = 0 where id = pg_temp.o('falla');
select is(pg_temp.ring('falla'), '{"confirmed":0,"held":0}'::jsonb, 'una falla no frena la pasada');
select ok((pg_temp.s('falla')).clock_at between clock_timestamp() + interval '9 minutes' and clock_timestamp() + interval '11 minutes', 'se repite a los diez minutos');
update public.online_transfer_stock set waiting_since = clock_timestamp() - interval '2 days' where order_id = pg_temp.o('falla');
select pg_temp.ring('falla');
select ok((pg_temp.s('falla')).clock_at is null, 'y no para siempre');

-- La reserva venció y la unidad que quedaba es de otro pedido.
update public.products set inventory_qty = 2, stock_quantity = 2 where id = pg_temp.p(2);
select pg_temp.buy('avisado', 2);
update public.online_order_inventory_reservations set reserved_at = now() - interval '2 hours', expires_at = now() - interval '1 hour'
 where order_id = pg_temp.o('avisado');
select public.expire_online_order_inventory_reservations(pg_temp.t(), 100);
update public.products set inventory_qty = 1, stock_quantity = 1 where id = pg_temp.p(2);
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('avisado'), true)->>'notified_at' is not null, 'una persona avisó que falta');
select ok((pg_temp.s('avisado')).clock_at is null and not (pg_temp.s('avisado')).confirmed_by_clock, 'el reloj no lo toca');
update public.products set inventory_qty = 50, stock_quantity = 50 where id = pg_temp.p(2);
select pg_temp.ring('avisado');
select ok((pg_temp.s('avisado')).confirmed_at is null, 'aunque llegue stock: ya se le dijo otra cosa al cliente');

-- 7. Va antes que todo lo demás de Hoy, y dice qué buscar ------------------------------------
select pg_temp.buy('dos', 1, 2);
select is((select f.data#>>'{web,what}' from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp()) f
   where f.data#>>'{web,id}' = pg_temp.o('dos')::text), '2 × Repuesto 1', 'cuántos y de qué');
select ok((select public.agent_today_line_internal(f.kind, f.data, clock_timestamp(), 'America/Santiago')
             ~ '^Confirmar el stock del pedido web WEB-[0-9-]+: 2 × Repuesto 1' from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp()) f
   where f.data#>>'{web,id}' = pg_temp.o('dos')::text), 'y el asistente lo dice igual');
select ok((select max(f.rank) from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp()) f where f.kind = 'web_stock') = 1
   and (select min(f.rank) from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp() + interval '3 days') f where f.kind = 'web_transfer') = 10,
   'el que espera va primero; el que no ha pagado, después');
select is((select f.rank from public.agent_today_orders_internal(pg_temp.t(), null, clock_timestamp()) f
   where f.data#>>'{web,id}' = pg_temp.o('sobra')::text), 1::numeric, 'y el pagado por preparar, también primero');

-- 8. Lo que hay que mirar antes de confirmar y de entregar --------------------------------------
select is((select string_agg(case when public.phone_to_confirm_internal(p) then 'sí' else 'no' end, ' ' order by n)
    from unnest(array['910001000', '+56 9 2121 2124', '9 1112 1734', '+56912345678', '900000000']) with ordinality x(p, n)),
  'sí sí no sí sí', 'un número de relleno se nota');
select is((select count(*) from unnest(array['+56 9 6365 4323', '987412563', '9 8811 2234', '322123456', '+54 9 11 1111 1111', '', null]) p
   where public.phone_to_confirm_internal(p)), 0::bigint, 'uno normal, uno fijo o de otro país no se juzgan');
select pg_temp.buy('celular', 1);
update public.online_orders set customer_phone = '910001000' where id = pg_temp.o('celular');
select is(pg_temp.ring('celular'), '{"confirmed":0,"held":1}'::jsonb, 'con el celular por confirmar no confirma el reloj');
select ok(pg_temp.said('celular') like '% · por revisar', 'lo mira una persona');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.get_online_order_transfer_v1(pg_temp.o('celular')) @> '{"phone_to_confirm":true,"bank":{"through":null,"credit":null}}',
  'la ficha dice las dos cosas');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('celular'))->>'confirmed_at' is not null, 'y la persona puede confirmarlo igual');
-- El ERP cree tener y en el estante no hay: se corrige en el pedido.
create function pg_temp.queda(n integer, units integer) returns void language sql as $$
  update public.online_order_inventory_reservations set reserved_at = now() - interval '26 hours', expires_at = now() - interval '2 hours'
   where tenant_id = pg_temp.t() and product_id = pg_temp.p(n) and state = 'active';
  select public.expire_online_order_inventory_reservations(pg_temp.t(), 100);
  update public.products set inventory_qty = units, stock_quantity = units where id = pg_temp.p(n) $$;
select pg_temp.queda(1, 100);
select pg_temp.buy('previo', 1, 2);
select pg_temp.buy('estante', 1, 2);
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select is(public.get_online_order_transfer_v1(pg_temp.o('estante'))->'shelf',
  (select jsonb_build_array(jsonb_build_object('product_id', p.id, 'name', 'Repuesto 1', 'stock', p.stock_quantity)) from public.products p where p.id = pg_temp.p(1)),
  'la ficha trae cada producto con lo que el ERP cree tener');
select ok(public.get_online_order_transfer_v1(pg_temp.o('estante'))->'missing' = '[]'::jsonb, 'según el ERP no falta nada');
create function pg_temp.apartado(name text) returns text language sql stable as $$
  select r.state || ' ' || r.quantity from public.online_order_inventory_reservations r where r.order_id = pg_temp.o(name) $$;
create function pg_temp.en_erp(n integer) returns integer language sql stable as $$ select stock_quantity::integer from public.products where id = pg_temp.p(n) $$;
select is(public.count_online_order_shelf_v1(pg_temp.o('estante'), pg_temp.p(1), pg_temp.en_erp(1), 3)->>'error', 'held_elsewhere',
  'hay tres, y dos son del que pidió antes');
select is(pg_temp.apartado('estante') || ' de ' || pg_temp.en_erp(1) || ', previo ' || pg_temp.apartado('previo'), 'released 2 de 3, previo active 2',
  'lo contado queda escrito igual y lo de antes sigue apartado');
update public.online_order_inventory_reservations set reserved_at = now() - interval '2 hours', expires_at = now() - interval '1 hour'
 where tenant_id = pg_temp.t() and product_id = pg_temp.p(1) and state = 'active' and order_id <> pg_temp.o('estante');
select is(public.count_online_order_shelf_v1(pg_temp.o('estante'), pg_temp.p(1), pg_temp.en_erp(1) - 1, 3)->>'error', 'stock_moved', 'si cambió entretanto, se vuelve a contar');
select is(public.count_online_order_shelf_v1(pg_temp.o('estante'), pg_temp.p(1), pg_temp.en_erp(1), 3) #> '{missing}', '[]'::jsonb, 'hay tres y pidió dos');
select is(pg_temp.apartado('estante') || ' de ' || pg_temp.en_erp(1), 'active 2 de 3', 'el ERP queda con lo que hay y las dos siguen apartadas');
select is(public.count_online_order_shelf_v1(pg_temp.o('estante'), pg_temp.p(1), 3, 0) #>> '{missing,0,quantity}', '2', 'no hay ninguna: el pedido dice que faltan dos');
select is(pg_temp.apartado('estante') || ' de ' || pg_temp.en_erp(1), 'released 2 de 0', 'y ya no hay nada apartado');
select is(public.count_online_order_shelf_v1(pg_temp.o('estante'), pg_temp.p(2), 1, 0)->>'confirmed_at', null::text, 'un producto que no es del pedido no se cuenta aquí');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('estante'))->>'confirmed_at' is null, 'ya no se puede confirmar');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('estante'), true)->>'notified_at' is not null, 'se le avisa al cliente');
-- Ya confirmado, venció lo apartado y la unidad se vendió en el mesón: se cuenta y el pago entra.
update public.products set inventory_qty = 4, stock_quantity = 4 where id = pg_temp.p(1);
select pg_temp.buy('vencido', 1);
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('vencido'))->>'confirmed_at' is not null, 'confirmado y apartado');
update public.online_order_inventory_reservations set reserved_at = now() - interval '26 hours', expires_at = now() - interval '2 hours' where order_id = pg_temp.o('vencido');
select public.expire_online_order_inventory_reservations(pg_temp.t(), 100);
update public.products set inventory_qty = 0, stock_quantity = 0 where id = pg_temp.p(1);
select is(public.get_online_order_transfer_v1(pg_temp.o('vencido')) #>> '{missing,0,quantity}', '1', 'el ERP dice que falta');
select ok(public.count_online_order_shelf_v1(pg_temp.o('vencido'), pg_temp.p(1), 0, 1) @> '{"missing":[]}', 'está en el estante, apartado con su nombre');
select is(pg_temp.apartado('vencido') || ' de ' || pg_temp.en_erp(1), 'active 1 de 1', 'y vuelve a quedar apartado en el ERP');
select public.confirm_online_order_payment(pg_temp.o('vencido'), 'PRUEBA-3', clock_timestamp());
select is((select status || ' ' || payment_status from public.online_orders where id = pg_temp.o('vencido')), 'ready_for_pickup paid', 'el pago se registra');
-- 9. Lo contado se escribe, aunque haya algo apartado -----------------------------------------
select pg_temp.queda(1, 4), pg_temp.queda(2, 4);
select pg_temp.buy('antes', 2, 2);
select pg_temp.buy('después', 2, 1);
update public.online_order_inventory_reservations set reserved_at = now() - interval '1 hour' where order_id = pg_temp.o('antes');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select throws_ok($$update public.products set inventory_qty = 0, stock_quantity = 0 where id = pg_temp.p(2)$$, '23514', null,
  'venderlo en el mesón sigue protegido');
select is(public.catalog_correct_stock_v1(pg_temp.t(), jsonb_build_array(
    jsonb_build_object('product_id', pg_temp.p(1), 'seen', 4, 'count', 6), jsonb_build_object('product_id', pg_temp.p(2), 'seen', 4, 'count', 2)))
    ->>'adjusted', '2', 'la tanda entera se escribe');
select is(pg_temp.en_erp(1) || ' y ' || pg_temp.en_erp(2), '6 y 2', 'con lo que hay en el estante');
select is(pg_temp.apartado('antes') || ', ' || pg_temp.apartado('después'), 'active 2, released 1', 'lo que hay es del que pidió primero');
select is(public.get_online_order_transfer_v1(pg_temp.o('después'))#>>'{missing,0,quantity}', '1', 'y el otro pedido dice que le falta una');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('después'))->>'confirmed_at' is null, 'sin datos para transferir');
select is(public.catalog_correct_stock_v1(pg_temp.t(), jsonb_build_array(jsonb_build_object('product_id', pg_temp.p(2), 'seen', 2, 'count', 3)))->>'adjusted',
  '1', 'apareció la otra');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('después'))->>'confirmed_at' is not null, 'y ahora sí');
select throws_ok($$update public.products set inventory_qty = 0, stock_quantity = 0 where id = pg_temp.p(2)$$, '23514', null,
  'contar no deja el piso abierto');
-- Una pérdida también es un hecho; usarla en el taller, no.
select throws_ok($$select public.apply_inventory_stock_adjustment(pg_temp.p(2), 3, 'OUT', 'internal_use')$$, '23514', null,
  'usar en el taller lo de un pedido sigue protegido');
select lives_ok($$select public.apply_inventory_stock_adjustment(pg_temp.p(2), 1, 'OUT', 'damage')$$, 'una que se rompió se anota');
select is(pg_temp.apartado('antes') || ', ' || pg_temp.apartado('después'), 'active 2, released 1', 'y la paga el último');
select ok((pg_temp.s('después')).confirmed_at is null, 'que deja de estar confirmado');

-- 10. Lo confirmó el reloj y en el estante no está --------------------------------------------
select pg_temp.queda(1, 50);
select pg_temp.buy('reloj', 1);
select is(pg_temp.ring('reloj'), '{"confirmed":1,"held":0}'::jsonb, 'el ERP cree tener de sobra');
create function pg_temp.correos(name text) returns text language sql stable as $$
  select string_agg(replace(message_kind, 'transfer_stock_', '') || case state when 'suppressed' then ' no sale' else '' end, ', ' order by created_at, message_kind)
    from public.transactional_email_outbox where order_id = pg_temp.o(name) $$;
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.get_online_order_transfer_v1(pg_temp.o('reloj')) @> jsonb_build_object('automatic', true,
  'shelf', jsonb_build_array(jsonb_build_object('product_id', pg_temp.p(1), 'stock', 50))), 'confirmado también se puede contar');
select ok(public.count_online_order_shelf_v1(pg_temp.o('reloj'), pg_temp.p(1), 50, 0)
  @> '{"confirmed_at":null,"automatic":false,"missing":[{"quantity":1}]}', 'no había ninguno: deja de estar confirmado y dice que falta');
select is((select f.kind from public.agent_today_transfers_internal(pg_temp.t(), null, clock_timestamp()) f where f.data#>>'{web,id}' = pg_temp.o('reloj')::text),
  'web_stock', 'vuelve a Hoy');
select is(pg_temp.ring('reloj')->>'confirmed', '0', 'y el reloj no lo confirma otra vez');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('reloj'), true)->>'notified_at' is not null, 'se le avisa al cliente');
select pg_temp.queda(1, 3);
select ok(public.confirm_online_order_stock_v1(pg_temp.o('reloj'))->>'confirmed_at' is not null, 'llegó, y se confirma otra vez');
select is(pg_temp.correos('reloj'), 'order_received, confirmed, missing, confirmed', 'cada vez con su correo');
select ok(public.count_online_order_shelf_v1(pg_temp.o('reloj'), pg_temp.p(1), 3, 0)->>'confirmed_at' is null, 'tampoco estaba');
insert into public.transactional_email_worker_runtime (singleton, tenant_id, enabled, delivery_mode) values (true, pg_temp.t(), true, 'send')
on conflict (singleton) do update set tenant_id = excluded.tenant_id, enabled = true, delivery_mode = 'send';
select count(*) from public.claim_transactional_email_outbox_for_tenant(pg_temp.t(), 'prueba', 'send', 1, 60);
select ok(pg_temp.correos('reloj') like '%confirmed no sale%confirmed no sale', 'y la cuenta que no había salido ya no sale');
select ok(not has_function_privilege('authenticated', 'public.count_frees_reserved_internal(uuid,uuid,integer)', 'execute')
  and not has_function_privilege('authenticated', 'public.online_transfer_unconfirm_internal(uuid,uuid)', 'execute'), 'nadie suelta lo apartado desde afuera');

-- Con de sobra en la ficha, pero nadie lo ha visto en tres meses: lo mira una persona.
select pg_temp.queda(1, 50);
update public.stock_counts set counted_at = now() - interval '91 days' where product_id = pg_temp.p(1);
delete from public.stock_movements where product_id = pg_temp.p(1);
select pg_temp.buy('sin-ver', 1);
select is(pg_temp.ring('sin-ver'), '{"confirmed":0,"held":1}'::jsonb, 'el reloj no promete lo que nadie ha visto');
select ok(pg_temp.said('sin-ver') like '% · por revisar', 'avisa');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select ok(public.confirm_online_order_stock_v1(pg_temp.o('sin-ver'))->>'confirmed_at' is not null, 'y una persona lo confirma igual');
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, reference, created_at)
  values (pg_temp.t(), pg_temp.p(1), 5, 'IN', 'purchase_receipt', 'purchase_receipt:prueba', now() - interval '20 days');
select pg_temp.buy('recién-llegó', 1);
select is(pg_temp.ring('recién-llegó'), '{"confirmed":1,"held":0}'::jsonb, 'lo que llegó hace poco sí lo confirma');

-- 11. Antes de que venza lo apartado ----------------------------------------------------------
select is((select string_agg(to_char(public.online_transfer_remind_at_internal(pg_temp.t(), desde::timestamptz, hasta::timestamptz) at time zone 'America/Santiago', 'DD HH24:MI'), ', ' order by n)
    from (values (1, '2026-12-23 15:30-03', '2026-12-24 15:30-03'), (2, '2026-12-23 11:00-03', '2026-12-24 11:00-03'),
                 (3, '2026-12-23 09:30-03', '2026-12-24 09:30-03')) x(n, desde, hasta)),
  '24 11:30, 24 09:00, 23 20:00', 'cuatro horas antes, nunca de madrugada');
select is(public.online_transfer_remind_at_internal(pg_temp.t(), '2026-12-23 11:00-03', '2026-12-23 17:00-03'), null::timestamptz, 'con seis horas de plazo no se le recuerda');
create function pg_temp.recuerda(name text) returns jsonb language plpgsql as $$
begin
  perform pg_temp.act_as(null);
  return public.online_transfers_run_internal((pg_temp.s(name)).remind_at);
end $$;
create function pg_temp.confirmado(name text) returns void language plpgsql as $$
begin
  perform pg_temp.buy(name, 1);
  perform pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
  perform public.confirm_online_order_stock_v1(pg_temp.o(name));
end $$;
select pg_temp.queda(1, 20);
select pg_temp.confirmado('sin-texto');
select ok((pg_temp.s('sin-texto')).remind_at between now() + interval '3 hours' and now() + interval '23 hours'
  and public.online_transfers_next_due_internal(now()) <= (pg_temp.s('sin-texto')).remind_at, 'el reloj despierta para recordárselo');
select is(pg_temp.recuerda('sin-texto')->>'reminded', null::text, 'sin texto en el editor no sale nada');
select ok(pg_temp.correos('sin-texto') = 'order_received, confirmed' and (pg_temp.s('sin-texto')).remind_at is null, 'ni se queda esperando');
insert into public.website_settings (tenant_id, key, value) values
  (pg_temp.t(), 'payment_transfer_reminder_subject', 'Texto asunto'), (pg_temp.t(), 'payment_transfer_reminder_body', 'Texto recordatorio')
on conflict (tenant_id, key) do update set value = excluded.value;
select pg_temp.confirmado('olvida');
select ok(public.get_online_order_transfer_v1(pg_temp.o('olvida')) @> '{"reminded_at":null}'
  and (public.get_online_order_transfer_v1(pg_temp.o('olvida'))->>'reserved_until')::timestamptz > now() + interval '23 hours', 'la ficha dice hasta cuándo');
select is(pg_temp.recuerda('olvida')->>'reminded', '1', 'con texto, sale');
select ok((select render_payload->'transfer' @> '{"subject":"Texto asunto","body":"Texto recordatorio","accountNumber":"00001234"}'
     and (render_payload#>>'{transfer,reservedUntil}')::timestamptz > now() + interval '23 hours' and delivery_mode = 'send'
    from public.transactional_email_outbox where order_id = pg_temp.o('olvida') and message_kind = 'transfer_reminder'), 'con la cuenta y hasta cuándo');
select ok((select render_payload#>>'{transfer,reservedUntil}' is not null from public.transactional_email_outbox
   where order_id = pg_temp.o('olvida') and message_kind = 'transfer_stock_confirmed'), 'el primer correo también lo dice');
update public.online_transfer_stock set remind_at = clock_timestamp() where order_id = pg_temp.o('olvida');
select is(pg_temp.recuerda('olvida')->>'reminded', null::text, 'una sola vez');
select pg_temp.confirmado('paga');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select public.confirm_online_order_payment(pg_temp.o('paga'), 'PRUEBA-7', clock_timestamp());
select is(pg_temp.recuerda('paga')->>'reminded', null::text, 'a quien pagó no se le recuerda');
select pg_temp.confirmado('no-estaba');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select public.count_online_order_shelf_v1(pg_temp.o('no-estaba'), pg_temp.p(1), pg_temp.en_erp(1), 0);
select is((pg_temp.s('no-estaba')).remind_at, null::timestamptz, 'ni a quien ya no se le puede entregar');
select ok(not has_function_privilege('authenticated', 'public.online_transfer_remind_internal(uuid,uuid)', 'execute')
  and not has_function_privilege('service_role', 'public.online_transfer_remind_internal(uuid,uuid)', 'execute'), 'nadie lo manda desde afuera');

-- 12. La plata llegó y la unidad no está ------------------------------------------------------
create function pg_temp.pagado(name text) returns text language sql stable as $$
  select concat_ws(' · ', payment_status, status, payment_reference, case when sales_invoice_id is null then 'sin venta' end)
    from public.online_orders where id = pg_temp.o(name) $$;
create function pg_temp.descuadre() returns bigint language sql stable as $$
  select count(*) from (select l.entry_id from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    where e.tenant_id = pg_temp.t() group by 1 having sum(l.debit_amount) <> sum(l.credit_amount)) x $$;
select pg_temp.queda(1, 5), pg_temp.queda(2, 1);
select pg_temp.buy('pagó', 2);
update public.online_order_items set product_name = 'Repuesto 2' where order_id = pg_temp.o('pagó');
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select public.confirm_online_order_stock_v1(pg_temp.o('pagó'));
select public.count_online_order_shelf_v1(pg_temp.o('pagó'), pg_temp.p(2), 1, 0);
create temp table antes as select sales_invoice_id as venta from public.online_orders where id = pg_temp.o('pagó');
select is(public.confirm_online_order_payment(pg_temp.o('pagó'), 'PRUEBA-8', clock_timestamp()), null::uuid, 'el pago se anota aunque la unidad no esté');
select is(pg_temp.pagado('pagó'), 'paid · confirmed · PRUEBA-8 · sin venta', 'queda pagado y esperando, no listo para retirar');
select is((select i.status || ' ' || (select count(*) from public.sales_payments p where p.invoice_id = i.id) || ' ' || pg_temp.en_erp(2)
   from public.sales_invoices i join antes on antes.venta = i.id), 'cancelled 0 0', 'la venta de antes se anula: no había movido nada');
select is((select fulfillment || ' ' || coalesce(on_order_supplier_id::text, 'sin proveedor') from public.online_order_items where order_id = pg_temp.o('pagó')),
  'on_order sin proveedor', 'la línea espera, y quién la trae lo decide una persona');
select is((select count(*) from public.customer_quote_purchase_orders where online_order_id = pg_temp.o('pagó')), 0::bigint, 'ningún pedido de compra sale solo');
select is(pg_temp.correos('pagó'), 'order_received, confirmed, payment_confirmed', 'al cliente le llega que recibimos su pago, no que retire');
select is((select title from public.erp_notifications where entity_id = pg_temp.o('pagó') and type = 'customer_quote_order_to_purchase'),
  'Pagado y falta stock', 'y el equipo se entera');
select is(public.confirm_online_order_payment(pg_temp.o('pagó'), 'PRUEBA-8', clock_timestamp()), null::uuid, 'apretarlo otra vez no cobra dos veces');
-- Llegó: la venta sale sola, con su pago y su stock.
select pg_temp.queda(2, 1);
select pg_temp.act_as(null);
select public.customer_quote_orders_check_arrivals_v1();
select is((select i.status || ' ' || p.reference || ' ' || p.amount::integer from public.online_orders o join public.sales_invoices i on i.id = o.sales_invoice_id
    join public.sales_payments p on p.invoice_id = i.id and p.deleted_at is null where o.id = pg_temp.o('pagó')),
  'paid PRUEBA-8 11900', 'al llegar sale la venta con ese pago');
select is(pg_temp.en_erp(2) || ' ' || pg_temp.descuadre(), '0 0', 'descuenta la unidad y la contabilidad cuadra');
-- Dos productos y falta uno: el que está se guarda para él.
select pg_temp.queda(1, 5), pg_temp.queda(2, 0);
select pg_temp.act_as(null);
insert into pg_temp.bought select 'mitad', (public.create_public_online_order_with_access(jsonb_build_object('tenant_id', pg_temp.t(),
    'checkout_idempotency_key', gen_random_uuid(), 'customer_email', 'cliente-mitad@example.invalid', 'customer_name', 'Cliente mitad',
    'delivery_type', 'pickup', 'payment_method', 'transfer'), jsonb_build_array(jsonb_build_object('product_id', pg_temp.p(1), 'quantity', 2),
    jsonb_build_object('product_id', pg_temp.p(3), 'quantity', 1)))->>'order_id')::uuid;
update public.products set track_stock = true, inventory_qty = 0, stock_quantity = 0 where id = pg_temp.p(3);
select pg_temp.act_as('a2860000-0000-4000-8000-000000000099');
select public.confirm_online_order_payment(pg_temp.o('mitad'), 'PRUEBA-9', clock_timestamp());
select is((select string_agg(i.fulfillment, ', ' order by i.fulfillment) from public.online_order_items i where i.order_id = pg_temp.o('mitad')) || ' · ' || pg_temp.apartado('mitad'),
  'on_order, stock · active 2', 'lo que hay queda apartado y lo otro espera');
select ok((select r.expires_at > now() + interval '60 days' from public.online_order_inventory_reservations r where r.order_id = pg_temp.o('mitad') and r.state = 'active'),
  'sin vencer mientras espera');
-- O se le devuelve la plata, con el camino de siempre.
select public.online_order_on_order_cancel_v1(pg_temp.t(), pg_temp.o('mitad'),
  '{"operation_key":"8b1c2a3b-4d5e-4f60-8a71-0000000000a1","reason":"No quedaba","refund_reference":"DEV-1"}');
select is((select status || ' ' || payment_status || ' ' || refund_amount::integer from public.online_orders where id = pg_temp.o('mitad')) || ' · ' || pg_temp.apartado('mitad'),
  'cancelled refunded 35700 · released 2', 'devuelto, y lo apartado queda libre');

select ok(not has_function_privilege('anon', 'public.count_online_order_shelf_v1(uuid,uuid,integer,integer)', 'execute')
  and not has_function_privilege('authenticated', 'public.online_transfer_shelf_internal(public.online_orders)', 'execute')
  and not has_function_privilege('authenticated', 'public.online_transfer_bank_internal(public.online_orders)', 'execute'),
  'la cartola no se lee desde afuera');

select * from finish();
rollback;
