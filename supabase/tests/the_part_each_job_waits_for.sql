-- El repuesto que espera cada trabajo (20261218030000). Datos sintéticos, con rollback.
--   * Lo que falta se anota solo, y sólo en un trabajo que sigue adelante.
--   * Se une al pedido que lo trae; cada unidad es de quien dijo que sí primero.
--   * En camino, en el taller, atrasado y puesto salen de los hechos del pedido, del
--     stock y del estado del trabajo.
--   * Otra marca de la misma medida también sirve, y se dice.
--   * Lo que decide una persona no se discute ni se vuelve a anotar.
--   * Con el interruptor en `on`, el trabajo pasa a REPUESTOS y vuelve a donde estaba.
--   * Un trabajo facturado antes de terminar sigue esperando lo que le falta.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('be9a0000-0000-4000-8000-000000000001', 'Taller Espera', 'espera@example.invalid', 'America/Santiago', true),
  ('be9a0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-espera@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('be9a0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-espera@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('be9a0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'ajeno-espera@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'be9a0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('be9a0000-0000-4000-8000-000000000091', 'be9a0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('be9a0000-0000-4000-8000-000000000093', 'be9a0000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active) values
  ('be9a0000-0000-4000-8000-000000000001', 'Comenzar', 'COMENZAR', 'in_progress', 9, false, true)
on conflict (tenant_id, code) do nothing;

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', 'be9a0000-0000-4000-8000-0000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('be9a0000-0000-4000-8000-0000000000' || p_user, ''), true);
$$;
create function pg_temp.t() returns uuid language sql immutable as $$ select 'be9a0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('be9a0000-0000-4000-8000-0000000001' || n)::uuid $$;
create function pg_temp.o(n text) returns uuid language sql immutable as $$ select ('be9a0000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('be9a0000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.j(n text) returns uuid language sql immutable as $$ select ('be9a0000-0000-4000-8000-0000000004' || n)::uuid $$;
create function pg_temp.estado(p_code text) returns uuid language sql stable as $$
  select id from public.job_statuses where tenant_id = pg_temp.t() and upper(code) = p_code limit 1 $$;
-- Volátil: en la misma sentencia tiene que ver lo que movió la lectura anterior.
create function pg_temp.va(n text) returns text language sql as $$
  select upper(status.code) from public.mechanic_jobs job join public.job_statuses status on status.id = job.status_id where job.id = pg_temp.j(n) $$;
create function pg_temp.pasa(n text, p_code text) returns text language sql as $$
  select public.transition_mechanic_job_status(pg_temp.j(n), pg_temp.estado(p_code), 'prueba:' || n || ':' || p_code || ':' || gen_random_uuid())->>'status' $$;
-- «paso nombre» de cada repuesto de un trabajo, como lo lee la pantalla.
create function pg_temp.pasos(n text) returns text language sql as $$
  select string_agg((part->>'step') || ' ' || (part->>'name'), ' | ' order by part->>'name')
    from jsonb_array_elements(public.job_parts_v1(array[pg_temp.j(n)])->'jobs') job, jsonb_array_elements(job->'parts') part $$;
create function pg_temp.parte(n text) returns jsonb language sql as $$
  select public.job_parts_v1(array[pg_temp.j(n)])#>'{jobs,0,parts,0}' $$;
create function pg_temp.falta(n text) returns uuid language sql stable as $$
  select id from public.supply_needs where tenant_id = pg_temp.t() and mechanic_job_id = pg_temp.j(n) and supply_state <> 'cancelled' order by created_at desc limit 1 $$;
create function pg_temp.dice(n text, p_action text, p_details jsonb default '{}') returns text language sql as $$
  select public.job_part_decide_v1(pg_temp.falta(n), p_action, p_details)#>>'{jobs,0,parts,0,step}' $$;

insert into public.suppliers (id, tenant_id, name, rut) values
  (pg_temp.s('01'), pg_temp.t(), 'Repuestos Uno', '76.000.001-1'), (pg_temp.s('02'), pg_temp.t(), 'Comercial Dos', '76.000.002-2');
insert into public.products (id, tenant_id, name, website_name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, inventory_qty, stock_quantity) values
  (pg_temp.p('11'), pg_temp.t(), 'VOLANTE 46D', 'Volante de una velocidad', 'ES-11', 25000, 13000, 19, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.p('12'), pg_temp.t(), 'CADENA GRIS', 'Cadena gris', 'ES-12', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.p('13'), pg_temp.t(), 'CADENA PLATA', 'Cadena plata', 'ES-13', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.p('14'), pg_temp.t(), 'PEDAL', 'Pedal', 'ES-14', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, 5, 5),
  (pg_temp.p('15'), pg_temp.t(), 'PIOLA', 'Piola', 'ES-15', 500, 100, 19, 'product', 'workshop_consumable', false, false, false, true, 0, 0),
  (pg_temp.p('16'), pg_temp.t(), 'SILLIN', 'Sillín', 'ES-16', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, 0, 0);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year) values
  (pg_temp.t(), pg_temp.p('12'), 'cadena:6-8', 5), (pg_temp.t(), pg_temp.p('13'), 'cadena:6-8', 5);

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active)
select pg_temp.o('a' || n), pg_temp.t(), name, true
  from (values (1, 'Ana Ejemplo'), (2, 'Beto Ejemplo'), (3, 'Cami Ejemplo'), (4, 'Dani Ejemplo'), (5, 'Eva Ejemplo'), (6, 'Fede Ejemplo'), (7, 'Gabi Ejemplo'), (8, 'Hugo Ejemplo')) v(n, name);
-- 01 Ana y 02 Beto quieren el mismo volante; 03 Cami una cadena; 04 Dani todavía no dice
-- que sí; 05 Eva pide lo que hay; 06 Fede está en REPUESTOS sin decir qué; 07 Gabi y 08
-- Hugo, para lo que decide una persona.
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, quotation_status, workflow_kind, intake_kind, status, status_id, priority, total_cost, created_at)
select pg_temp.j('0' || v.n), pg_temp.t(), 'PG-E-' || v.n, pg_temp.o('a' || v.n), v.kind, case when v.kind = 'quotation' then 'pending' end, v.kind, 'bike', v.code,
       pg_temp.estado(v.code), 'NORMAL', 30000, now() - make_interval(days => 20 - v.n)
  from (values (1, 'service', 'COMENZAR'), (2, 'service', 'COMENZAR'), (3, 'service', 'COMENZAR'), (4, 'quotation', 'PENDIENTE'), (5, 'service', 'EN_CURSO'),
               (6, 'service', 'ESPERANDO_REPUESTOS'), (7, 'service', 'EN_CURSO'), (8, 'service', 'EN_CURSO')) v(n, kind, code);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select pg_temp.t(), pg_temp.j(v.n), pg_temp.p(v.p), 'Pieza', 'product', v.q, 5000, 5000 * v.q, 'none'
  from (values ('01', '11', 1), ('01', '15', 2), ('02', '11', 1), ('03', '12', 1), ('04', '11', 1), ('05', '14', 1)) v(n, p, q);
insert into public.mechanic_job_approvals (tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, approved_at, operation_key)
select pg_temp.t(), pg_temp.j(v.n), 'quote', 'in_person', 30000, '{}', '{}', now() - make_interval(days => v.d), 'prueba:' || v.n
  from (values ('01', 5), ('02', 4), ('03', 3)) v(n, d);
-- El volante se compró una vez, a Uno.
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, tax, iva_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.o('f1'), pg_temp.t(), '700', pg_temp.s('01'), 'Repuestos Uno', now() - interval '40 days', 'paid', 13000, 13000, 2470, 2470, 15470, 15470, 'tax_included', '[]');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  (pg_temp.t(), pg_temp.o('f1'), 1, pg_temp.p('11'), 'VOLANTE 46D', 1, 13000, 13000);
set local session_replication_role = origin;

-- 1. Quién puede ------------------------------------------------------------------

select is((select string_agg(f, ', ' order by f)
     from unnest(array['job_part_tell_v1(uuid, uuid, date, text)', 'job_part_told_internal(uuid, uuid, timestamptz)', 'job_parts_v1(uuid[])', 'job_part_decide_v1(uuid, text, jsonb)', 'job_parts_settle_internal(uuid)', 'job_parts_read_internal(uuid, uuid[], timestamptz)',
                       'job_parts_lines_internal(uuid)', 'supplier_days_internal(uuid, uuid)', 'supplier_order_arrival_internal(public.supplier_orders, timestamptz)',
                       'job_part_move_internal(uuid, uuid, text, text, jsonb, uuid, boolean)', 'job_parts_step_internal(uuid, uuid, text, uuid, text)',
                       'agent_today_parts_internal(uuid, uuid, timestamptz)', 'job_is_test_internal(public.mechanic_jobs)', 'job_part_entered_internal(uuid, uuid, timestamptz)',
                       'job_part_short_internal(text, text)', 'job_part_spoken_internal(text)']) f
    where has_function_privilege('authenticated', 'public.' || f, 'execute')),
  'job_part_decide_v1(uuid, text, jsonb), job_part_tell_v1(uuid, uuid, date, text), job_parts_v1(uuid[])', 'lo de adentro no se llama desde afuera');
select is(has_function_privilege('anon', 'public.job_parts_v1(uuid[])', 'execute'), false, 'ni sin cuenta');
select throws_like($$select public.job_parts_v1()$$, '%job_parts_forbidden%', 'sin sesión no se lee');
select pg_temp.entra('93');
select is(public.job_parts_v1()->'jobs', '[]'::jsonb, 'otro taller no ve nada');
select pg_temp.entra('91');

-- 2. Lo que falta se anota solo ------------------------------------------------------

select is(public.job_parts_wait_mode(pg_temp.t()), 'shadow', 'una regla nueva parte sin mover trabajos');
select is(pg_temp.pasos('01'), 'missing Volante de una velocidad', 'a Ana le falta el volante; la piola no se cuenta');
select is(pg_temp.parte('01')#>>'{buy,supplier}' || ' ' || (pg_temp.parte('01')#>>'{buy,cost}')::numeric::integer, 'Repuestos Uno 13000', 'y dice a quién se compró y a cuánto');
select is((select count(*)::integer from public.supply_needs where tenant_id = pg_temp.t()), 3, 'uno por Ana, Beto y Cami: leer dos veces no anota de nuevo');
select is((select count(*)::integer from public.supply_needs where tenant_id = pg_temp.t() and mechanic_job_id in (pg_temp.j('04'), pg_temp.j('05'))), 0,
  'quien no dijo que sí no espera nada, y lo que hay tampoco');
select is(pg_temp.va('01') || ' ' || pg_temp.va('02'), 'COMENZAR COMENZAR', 'en sombra nadie se mueve');
select is((select string_agg(event.action, ',' order by event.occurred_at) from public.supply_need_events event where event.supply_need_id = pg_temp.falta('01')), 'created', 'queda escrito');

-- Cómo se le dice a cada pieza. Manda su categoría, como en el presupuesto.
select is((select string_agg(public.job_part_spoken_internal(public.job_part_short_internal(path, name)), ' | ' order by n) from (values
    (1, 'Componentes / Transmisión / Cadenas', 'KMC X9 SILVER 116L'), (2, 'Componentes / Transmisión / Desviadores / Desviador trasero', 'CAMBIO 9V. RD-R3000'),
    (3, 'Componentes / Frenos / Pastillas', 'PATIN (PAR) V-BRAKE'), (4, 'Componentes / Frenos / Pastillas', 'Pastillas A2Z Resina')) v(n, path, name)),
  'la cadena | el cambio trasero | los patines de freno | las pastillas de freno', 'por su categoría');
select is((select string_agg(coalesce(public.job_part_spoken_internal(public.job_part_short_internal(null, name)), 'sin nombre'), ' | ' order by n) from (values
    (1, 'VOLANTE SHIMANO FC-TY501 6/7/8-SPEED, 170MM'), (2, 'CAMARA 700 X 28/38C V/AUTO 48MM'), (3, 'NEUM. (W) 29 x 2.25"'), (4, 'Juego de Dirección Semi-integrado'),
    (5, 'PATA CAMBIO CROMADA INDEX'), (6, 'TUBO ASIENTO ALUMINIO 27.2x400MM'), (7, 'SILLIN MTB NEGRO'), (8, 'PUÑOS NEGROS'), (9, 'Luz trasera USB'), (10, 'Extensión para postiza'),
    (11, 'SHIMANO CUES U6000 1X11'), (12, '104BCD-cubierta protectora'), (13, 'Set de tapabarros'), (14, '')) v(n, name)),
  'el volante | la cámara | el neumático | el juego de dirección | la pata de cambio | el tubo de asiento | el asiento | los puños | la luz | la extensión | sin nombre | sin nombre | sin nombre | sin nombre',
  'o por la palabra con que parte; una marca, una medida o un código no dicen qué es');
select is(pg_temp.parte('01')->>'short' || ', ' || (pg_temp.parte('01')->>'spoken'), 'volante, el volante', 'y la pantalla lo recibe dicho');

-- 3. El pedido que lo trae -------------------------------------------------------------

insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state) values
  (pg_temp.o('01'), pg_temp.t(), pg_temp.s('01'), 'mail', 'U-1', now() - interval '2 days', 13000, 2470, 15470, 'ok');
insert into public.supplier_order_lines (id, tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id) values
  (pg_temp.o('11'), pg_temp.t(), pg_temp.o('01'), 1, 'V', 'VOLANTE 46D', 1, 13000, 13000, pg_temp.p('11'));
select is(pg_temp.pasos('01') || ' / ' || pg_temp.pasos('02'), 'ordered Volante de una velocidad / missing Volante de una velocidad',
  'viene uno solo: es de Ana, que dijo que sí primero');
select is(pg_temp.parte('01')#>>'{order,supplier}' || ' ' || (pg_temp.parte('01')#>>'{order,ref}'), 'Repuestos Uno U-1', 'con su pedido');
select ok(pg_temp.parte('01')#>>'{order,on}' is not null and pg_temp.parte('01')#>>'{order,latest}' >= pg_temp.parte('01')#>>'{order,on}', 'cuándo llega, y la fecha que se puede prometer');
select is((select need.supply_state from public.supply_needs need where need.id = pg_temp.falta('01')), 'in_purchase', 'la necesidad avanza');

insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  (pg_temp.t(), pg_temp.s('01'), pg_temp.o('01'), 'shipped', now() - interval '1 day', 'mail', 'e1', '{"carrier": "Transporte", "freight_order": "99"}');
select is(pg_temp.parte('01')->>'step' || ' ' || (pg_temp.parte('01')#>>'{order,carrier}'), 'coming Transporte', 'en camino, y con quién');

-- Lo que sabe el cliente: vale cuando sale un mensaje que nombra el día.
set local session_replication_role = replica;
update public.customers set phone = '+56 9 1234 5678' where id = pg_temp.o('a1');
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
values (pg_temp.o('c1'), pg_temp.t(), 'support', 'whatsapp', 'Ana', 'active', 'be9a0000-0000-4000-8000-000000000091', 'customer', now());
set local session_replication_role = origin;
select is(public.job_parts_v1(array[pg_temp.j('01')])#>>'{jobs,0,reach}', pg_temp.o('a1')::text, 'a Ana se le puede escribir');
select is(public.job_parts_v1(array[pg_temp.j('02')])#>>'{jobs,0,reach}', null, 'a quien no dejó celular, no');
select lives_ok($$select public.job_part_tell_v1(pg_temp.j('01'), pg_temp.o('c1'), current_date + 3, 'viernes 20')$$, 'queda escrito');
select is(public.job_parts_v1(array[pg_temp.j('01')])#>'{jobs,0,told}', null, 'sin salir no se le ha dicho nada');
set local session_replication_role = replica;
insert into public.messages (tenant_id, conversation_id, sender_id, message_direction, type, content, created_at)
select pg_temp.t(), pg_temp.o('c1'), 'be9a0000-0000-4000-8000-000000000091', 'outbound', 'text', t, clock_timestamp()
  from unnest(array['Hola Ana, se lo cuento luego', 'Hola Ana, llega a más tardar el Viernes 20.']) t;
set local session_replication_role = origin;
select is(public.job_parts_v1(array[pg_temp.j('01')])#>>'{jobs,0,told,on}', (current_date + 3)::text, 'salió: sabe para cuándo');
select throws_like($$select public.job_part_tell_v1(pg_temp.j('01'), gen_random_uuid(), current_date, 'viernes 20')$$, '%job_part_unknown%', 'un chat que no existe');

-- 4. Con el interruptor prendido --------------------------------------------------------

insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'job_parts_wait_mode', 'on') on conflict (tenant_id, key) do update set value = excluded.value;
select is(pg_temp.va('01') || ' ' || pg_temp.va('02'), 'COMENZAR COMENZAR', 'los que ya esperaban se quedan donde están');
-- Otro trabajo que parte ahora.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind, status, status_id, priority, total_cost)
values (pg_temp.j('09'), pg_temp.t(), 'PG-E-9', pg_temp.o('a8'), 'service', 'service', 'bike', 'COMENZAR', pg_temp.estado('COMENZAR'), 'NORMAL', 30000);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.t(), pg_temp.j('09'), pg_temp.p('16'), 'Pieza', 'product', 1, 5000, 5000, 'none');
set local session_replication_role = origin;
select is(public.job_parts_v1(array[pg_temp.j('09')])->'moved', jsonb_build_array(pg_temp.j('09')), 'dice a quién movió');
select is(pg_temp.va('09'), 'ESPERANDO_REPUESTOS', 'el que falta un repuesto pasa a REPUESTOS');
select is((select step || ' ' || step_source from public.mechanic_job_status_transitions where job_id = pg_temp.j('09') order by occurred_at desc limit 1), 'missing_part accion', 'como lo haría su botón');
select is(pg_temp.pasa('09', 'EN_CURSO') || ' ' || coalesce(pg_temp.pasos('09'), '') || ' ' || pg_temp.va('09'), 'EN_CURSO missing Sillín EN_CURSO', 'si alguien lo mueve, ahí se queda');
select is(pg_temp.pasa('09', 'ESPERANDO_REPUESTOS'), 'ESPERANDO_REPUESTOS', 'y lo puede devolver');
update public.products set stock_quantity = 1, inventory_qty = 1 where id = pg_temp.p('16');
select is(pg_temp.pasos('09') || ' ' || pg_temp.va('09'), 'here Sillín EN_CURSO', 'al llegar vuelve solo a donde estaba');
select is((select closed_by || ' ' || (resumed_at is not null) from public.mechanic_job_parts_waits where job_id = pg_temp.j('09')), 'stock true', 'con su espera cerrada');

-- 5. Llegó, entró y se puso --------------------------------------------------------------

insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  (pg_temp.t(), pg_temp.s('01'), pg_temp.o('01'), 'delivered', now() - interval '1 hour', 'mail', 'e2', '{}');
select is(pg_temp.parte('01')->>'step', 'arrived', 'en el taller, sin ingresar');
select ok(pg_temp.parte('01')#>'{order,on}' is null, 'ya no hay fecha que esperar');
select is((select string_agg(who->>'who', ',') from jsonb_array_elements(public.agent_today_list_internal(pg_temp.t(), 'be9a0000-0000-4000-8000-000000000091', now())) item,
            jsonb_array_elements(item#>'{data,order,waiting}') who where item->>'kind' = 'order_enter'), 'Ana', 'la fila de la caja dice quién la espera');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  (pg_temp.t(), pg_temp.s('01'), pg_temp.o('01'), 'received', now(), 'purchase_receipt', 'e3', '{}');
update public.products set stock_quantity = 1, inventory_qty = 1 where id = pg_temp.p('11');
select is(pg_temp.pasos('01') || ' / ' || pg_temp.pasos('02'), 'here Volante de una velocidad / missing Volante de una velocidad', 'entró uno: el de Ana');
select is(pg_temp.parte('01')#>>'{order,ref}', 'U-1', 'y se sigue viendo de dónde vino');
select is(pg_temp.pasa('01', 'FINALIZADO'), 'FINALIZADO', 'Ana termina');
select is(public.job_parts_v1(array[pg_temp.j('01')])->'jobs', '[]'::jsonb, 'y deja de esperar');
select is((select need.supply_state || ' ' || need.usage_state from public.supply_needs need where need.mechanic_job_id = pg_temp.j('01')), 'covered installed', 'el volante quedó puesto');
-- Con su factura, el volante sale del stock.
update public.products set stock_quantity = 0, inventory_qty = 0 where id = pg_temp.p('11');

-- 6. Otra marca de lo mismo, y un pedido atrasado -------------------------------------------

insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  (pg_temp.o('02'), pg_temp.t(), pg_temp.s('02'), 'mail', 'D-1', now() - interval '25 days', 11900, 'ok');
insert into public.supplier_order_lines (id, tenant_id, order_id, line_no, description, quantity, unit_net, line_net, product_id) values
  (pg_temp.o('21'), pg_temp.t(), pg_temp.o('02'), 1, 'CADENA PLATA', 3, 3000, 9000, pg_temp.p('13'));
select is(pg_temp.parte('03')->>'step' || ' ' || (pg_temp.parte('03')->>'name') || ' → ' || (pg_temp.parte('03')->>'instead'), 'ordered Cadena gris → Cadena plata', 'a Cami le sirve la otra, y se dice');
select ok((pg_temp.parte('03')#>>'{order,late_days}')::integer >= 10, 'y viene atrasada');
select is((select item->>'grp' from jsonb_array_elements(public.agent_today_list_internal(pg_temp.t(), 'be9a0000-0000-4000-8000-000000000091', now())) item
            where item->>'kind' = 'order_coming' and item#>>'{data,order,ref}' = 'D-1'), 'first', 'un pedido atrasado que alguien espera sube en «Hoy»');

-- Lo que viene para Cami no es para tener (20261218034000).
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, rhythm, used_year, used_quarter, used_months, last_used_on) values
  (pg_temp.t(), 'cadena:6-8', 'Cadena 6 a 8 v', 'cadena', false, 'always', 12, 3, 12, current_date);
create function pg_temp.queda() returns text language sql as $$
  select have || ' ' || on_site::integer || ' ' || coming::integer from public.stock_needs_now_internal(pg_temp.t()) where need_key = 'cadena:6-8' $$;
select is(pg_temp.queda(), '0 0 2', 'vienen tres y una es de Cami: quedan dos para tener');
update public.products set stock_quantity = 2, inventory_qty = 2 where id = pg_temp.p('13');
select is(pg_temp.queda(), '1 0 3', 'con dos en el estante, la de Cami sale de ahí');
update public.products set stock_quantity = 0, inventory_qty = 0 where id = pg_temp.p('13');

-- 7. Lo que decide una persona ------------------------------------------------------------

select is(pg_temp.dice('03', 'not_there'), 'missing', 'no viene ahí');
select is(pg_temp.pasos('03'), 'missing Cadena gris', 'y no se vuelve a unir a ese pedido');
select is(pg_temp.dice('03', 'back'), 'ordered', 'deshacerlo lo devuelve a su pedido');
select is(pg_temp.dice('03', 'not_there'), 'missing', 'y se puede soltar otra vez');
select is(pg_temp.dice('03', 'ordered', jsonb_build_object('order_id', pg_temp.o('02'))), 'ordered', 'o lo une quien sabe');
select is(pg_temp.dice('02', 'ordered', jsonb_build_object('supplier_id', pg_temp.s('02'), 'expected_on', current_date - 3)), 'ordered', 'se pidió por fuera, con su fecha');
select is((pg_temp.parte('02')#>>'{order,late_days}')::integer between 2 and 4, true, 'y pasada la fecha se ve atrasado');
select is(pg_temp.dice('02', 'here') || ' ' || (pg_temp.parte('02')->>'said'), 'here true', 'ya está aquí, aunque el ERP no lo tenga, y consta que lo dijo alguien');
select is(pg_temp.pasos('02'), 'here Volante de una velocidad', 'y no se vuelve a pedir');
select is(pg_temp.dice('02', 'back'), 'missing', 'se puede deshacer');
select is(pg_temp.dice('02', 'drop'), null, 'ya no hace falta');
select is(coalesce(pg_temp.pasos('02'), 'nada'), 'nada', 'y no se vuelve a anotar');
select throws_like(format($$select public.job_part_decide_v1(%L, 'vuela')$$, pg_temp.falta('03')), '%job_part_bad_action%', 'una acción que no existe');
select pg_temp.entra('93');
select throws_like(format($$select public.job_part_decide_v1(%L, 'here')$$, pg_temp.falta('03')), '%job_part_unknown%', 'ni de otro taller');
select pg_temp.entra('91');

-- 8. A mano, y sin decir qué ----------------------------------------------------------------

select is(public.job_parts_v1(array[pg_temp.j('06')])#>>'{jobs,0,unknown}', 'true', 'Fede está en REPUESTOS y nadie dijo cuál');
select ok(exists (select 1 from jsonb_array_elements(public.agent_today_list_internal(pg_temp.t(), 'be9a0000-0000-4000-8000-000000000091', now())) item
                   where item->>'kind' = 'part_which' and item#>>'{data,job,number}' = 'PG-E-6'), '«Hoy» lo pregunta');
select lives_ok($$select public.create_supply_need_v1('mechanic_job', pg_temp.j('06'), null, 'Una pata de cambio Claris', null, 1, 'unit', null, 'prueba:mano')$$, 'se anota a mano');
select is(pg_temp.pasos('06'), 'missing Una pata de cambio Claris', 'y entra al mismo seguimiento');
select is((select item->>'kind' || ' ' || public.agent_today_title_internal('part_buy', item->'data') from jsonb_array_elements(public.agent_today_list_internal(pg_temp.t(), 'be9a0000-0000-4000-8000-000000000091', now())) item
            where item->>'kind' = 'part_buy' and item#>>'{data,job,number}' = 'PG-E-6'), 'part_buy Una pata de cambio Claris · Fede', 'falta pedirla');
select is(pg_temp.dice('06', 'here') || ' ' || pg_temp.va('06'), 'here COMENZAR', 'al llegar, el trabajo vuelve a la fila');

-- El ERP cree que hay y alguien fue a buscarlo y no estaba.
set local session_replication_role = replica;
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.t(), pg_temp.j('08'), pg_temp.p('14'), 'Pieza', 'product', 1, 5000, 5000, 'none');
update public.mechanic_jobs set status = 'ESPERANDO_REPUESTOS', status_id = pg_temp.estado('ESPERANDO_REPUESTOS') where id = pg_temp.j('08');
set local session_replication_role = origin;
select is(public.job_parts_v1(array[pg_temp.j('08')])#>>'{jobs,0,lines,0,name}' || ' ' || (public.job_parts_v1(array[pg_temp.j('08')])#>>'{jobs,0,lines,0,stock}')::numeric::integer,
  'Pedal 5', 'Hugo espera algo y nadie dijo qué: se elige de lo que lleva');
select lives_ok($$select public.create_supply_need_v1('mechanic_job', pg_temp.j('08'), null, 'Pedal', pg_temp.p('14'), 1, 'unit', null, 'prueba:estante')$$, 'es el pedal');
select is(pg_temp.pasos('08') || ' ' || pg_temp.pasos('08'), 'missing Pedal missing Pedal', 'manda quien fue a mirar, no el número');
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference)
values (pg_temp.t(), pg_temp.p('14'), 1, 'IN', 'purchase', now(), clock_timestamp(), 'prueba');
select is(pg_temp.pasos('08'), 'here Pedal', 'y llega cuando entra uno');

-- 9. Escrito a un proveedor desde el ERP ----------------------------------------------------

update public.products set stock_quantity = 0, inventory_qty = 0 where id = pg_temp.p('11');
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.t(), pg_temp.j('07'), pg_temp.p('11'), 'Pieza', 'product', 1, 5000, 5000, 'none');
select is(pg_temp.pasos('07'), 'missing Volante de una velocidad', 'a Gabi le falta uno');
select is(array_length(public.stock_need_ask_v1(pg_temp.s('01'), jsonb_build_array(jsonb_build_object('product_id', pg_temp.p('11'), 'quantity', 1)), null), 1), 1, 'un repuesto sin concepto también se pide');
select is(pg_temp.parte('07')->>'step' || ' ' || coalesce(pg_temp.parte('07')#>>'{order,ref}', 'sin número'), 'ordered sin número', 'queda pedido');
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  (pg_temp.o('03'), pg_temp.t(), pg_temp.s('01'), 'mail', 'U-2', now(), 15470, 'none');
select is(pg_temp.parte('07')#>>'{order,ref}', 'U-2', 'y cuando llega el correo, es ese pedido');

-- 10. Salió del trabajo, o no se hizo ---------------------------------------------------------

delete from public.mechanic_job_items where job_id = pg_temp.j('07') and product_id = pg_temp.p('11');
select is(coalesce(pg_temp.pasos('07'), 'nada'), 'nada', 'la línea se sacó: ya no espera');
select is((select cancellation_reason from public.supply_needs where mechanic_job_id = pg_temp.j('07')), 'Salió del trabajo', 'con su motivo');
select is((select count(*)::integer from public.supply_need_links link join public.supply_needs need on need.id = link.supply_need_id
            where need.mechanic_job_id = pg_temp.j('07') and link.undone_at is null), 0, 'y suelta el pedido');
select is((select string_agg(job->>'number', ',' order by job->>'number') from jsonb_array_elements(public.job_parts_v1()->'jobs') job), 'PG-E-3,PG-E-6,PG-E-8,PG-E-9', 'quedan los que de verdad esperan o recién recibieron');
select is((select count(*)::integer from public.supply_need_links where tenant_id = pg_temp.t() and undone_at is null group by supply_need_id order by 1 desc limit 1), 1, 'nunca dos pedidos vivos para un repuesto');

-- 11. Lo que sabe Claude en el chat, y la sombra que se fue -------------------------------------

select is(pg_temp.dice('03', 'ordered', jsonb_build_object('supplier_id', pg_temp.s('02'), 'expected_on', ((now() at time zone 'America/Santiago')::date + 15))), 'ordered', 'pedido por fuera, sin un pedido que mirar');
select is((select public.chat_review_job_card_internal(job)#>>'{repuestos_por_conseguir,0,a_mas_tardar}' from public.mechanic_jobs job where job.id = pg_temp.j('03')), ((now() at time zone 'America/Santiago')::date + 15)::text, 'Claude igual sabe para cuándo');

select is((select public.chat_review_job_card_internal(job)#>>'{repuestos_por_conseguir,0,estado}' from public.mechanic_jobs job where job.id = pg_temp.j('03')), 'pedido', 'Claude sabe en qué va');
select is((select count(*)::integer from pg_trigger where tgname ~ 'parts_wait' and not tgisinternal), 0, 'ningún guardado mira ya la espera');
select is((select to_regprocedure('public.mechanic_job_parts_wait_evaluate_internal(uuid, uuid, text)')::text), null, 'ni queda la función');

-- 12. Lo que contesta el asistente (20261218033000) ------------------------------------------------

select is((select item->>'waitingFor' from jsonb_array_elements(public.assistant_query_workshop_jobs_v4('PG-E-3', 'any', 'any', 'any', 5)->'items') item),
  'la cadena: pedido a Comercial Dos el ' || to_char(now() at time zone 'America/Santiago', 'DD-MM') || ', llega el ' || to_char(((now() at time zone 'America/Santiago')::date + 15), 'DD-MM'), '«¿en qué va lo de Cami?»');
select is((select jsonb_agg(item->'waitingFor') from jsonb_array_elements(public.assistant_query_workshop_jobs_v4('PG-E-5', 'any', 'any', 'any', 5)->'items') item), '[null]'::jsonb, 'el que no espera nada lo trae vacío');
select is(public.job_parts_text_internal('{"told": {"on": "2026-11-30"}, "parts": [
    {"step": "missing", "name": "VOLANTE 46D", "spoken": "el volante", "since": "2026-11-14T15:00:00Z"},
    {"step": "coming", "spoken": "las pastillas de freno", "order": {"supplier": "Repuestos Uno", "asked_at": "2026-11-25T14:00:00Z", "on": "2026-11-27", "latest": "2026-11-30"}},
    {"step": "ordered", "spoken": "la cadena", "order": {"supplier": "Comercial Dos", "asked_at": "2026-11-20T14:00:00Z", "on": "2026-11-23", "late_days": 3}},
    {"step": "arrived", "spoken": "los puños", "order": {"supplier": "Repuestos Uno"}}, {"step": "here", "name": "SHIMANO CUES"}]}', 'America/Santiago'),
  'el volante: falta pedir, desde el 14-11; las pastillas de freno: pedido a Repuestos Uno el 25-11, ya despachado, llega el 27-11 o a más tardar el 30-11; '
  || 'la cadena: pedido a Comercial Dos el 20-11, atrasado 3 días; los puños: llegó la caja de Repuestos Uno y falta ingresarla; SHIMANO CUES: ya está en el taller; '
  || 'al cliente se le dijo a más tardar el 30-11', 'cada uno con su momento, y qué se le dijo al cliente');
select is(public.job_parts_text_internal('{"unknown": true, "parts": []}', 'America/Santiago'), 'está en REPUESTOS y nadie anotó qué espera', 'y si nadie dijo qué, también');
select is(public.agent_today_line_internal('part_buy', '{"job": {"number": "PG-9"}, "customer": {"name": "Marina Ejemplo"}, "part": {"name": "VOLANTE 46D", "spoken": "el volante", "since": "2026-11-20T15:00:00Z", "buy": {"supplier": "Repuestos Uno"}}}',
  '2026-11-26 12:00-03', 'America/Santiago'), 'Pedir el volante de Marina · PG-9 · falta ' || public.agent_today_ago_internal('2026-11-20T15:00:00Z', '2026-11-26 12:00-03', 'America/Santiago') || ', la última vez se compró a Repuestos Uno', '«¿qué hago hoy?»');
select is(public.agent_today_line_internal('part_which', '{"job": {"number": "PG-9"}, "customer": {"name": "Marina Ejemplo"}}', now(), 'America/Santiago'), 'Anotar qué repuesto espera la de Marina · PG-9', 'lo que nadie anotó');
select is(public.agent_today_line_internal('order_coming', '{"order": {"supplier": "Comercial Dos", "late_days": 2, "waiting": [{"who": "Marina", "number": "PG-9"}, {"number": "PG-10"}]}}', now(), 'America/Santiago'),
  'Viene en camino lo de Comercial Dos · espera Marina, PG-10 · atrasado 2 días', 'y quién espera cada pedido');
select is(has_function_privilege('anon', 'public.assistant_query_workshop_jobs_v4(text, text, text, text, integer)', 'execute'), false, 'sin cuenta no se pregunta');

-- 13. Facturado antes de terminar (20261231560000) --------------------------------------------------
-- Ivo lleva dos neumáticos y hay uno. Dejó un abono, y la factura ya sacó los dos del stock.
-- Lía quiere el mismo y llegó después.

set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, website_name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, inventory_qty, stock_quantity) values
  (pg_temp.p('17'), pg_temp.t(), 'NEUMATICO 29', 'Neumático 29', 'ES-17', 22000, 9000, 19, 'product', 'inventory', false, true, false, true, 1, 1);
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.o('b1'), pg_temp.t(), 'Ivo Ejemplo', true), (pg_temp.o('b2'), pg_temp.t(), 'Lía Ejemplo', true);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind, status, status_id, priority, total_cost, created_at)
select pg_temp.j(v.n), pg_temp.t(), 'PG-E-' || v.n, pg_temp.o(v.c), 'service', 'service', 'bike', 'EN_CURSO', pg_temp.estado('EN_CURSO'), 'NORMAL', 44000, now() - make_interval(days => v.d)
  from (values ('10', 'b1', 3), ('11', 'b2', 1)) v(n, c, d);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select pg_temp.t(), pg_temp.j(v.n), pg_temp.p('17'), 'Neumático', 'product', 1, 22000, 22000, v.l
  from (values ('10', 'front'), ('10', 'rear')) v(n, l);
set local session_replication_role = origin;
select is(pg_temp.pasos('10'), 'missing Neumático 29', 'lleva dos y hay uno');
select is((select quantity::integer from public.supply_needs where id = pg_temp.falta('10')), 1, 'falta uno');

set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, total, paid_amount, balance) values
  (pg_temp.o('e1'), pg_temp.t(), 'FV-E-1', pg_temp.o('b1'), 'confirmed', 44000, 20000, 24000);
update public.mechanic_jobs set invoice_id = pg_temp.o('e1') where id = pg_temp.j('10');
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference, source_document_type, source_document_id) values
  (pg_temp.t(), pg_temp.p('17'), -2, 'OUT', 'sale', now(), clock_timestamp(), 'sales_invoice:' || pg_temp.o('e1'), 'sales_invoice', pg_temp.o('e1'));
update public.products set stock_quantity = -1, inventory_qty = -1 where id = pg_temp.p('17');
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key) values
  (pg_temp.t(), pg_temp.j('11'), pg_temp.p('17'), 'Neumático', 'product', 1, 22000, 22000, 'rear');
set local session_replication_role = origin;
select is(pg_temp.pasos('10'), 'missing Neumático 29', 'con la factura hecha le sigue faltando');
select is((select count(*)::integer from public.supply_needs where mechanic_job_id = pg_temp.j('10')), 1, 'es la misma falta: no se borró sola ni se anotó otra');
select is((select string_agg(line.wanted::integer || ' ' || line.short::integer, ' | ' order by line.since) from public.job_parts_lines_internal(pg_temp.t()) line where line.product_id = pg_temp.p('17')),
  '1 1 | 1 1', 'de lo suyo queda por conseguir uno, porque el otro ya salió de la bodega; y ese no es de Lía');

set local session_replication_role = replica;
update public.products set stock_quantity = 0, inventory_qty = 0 where id = pg_temp.p('17');
set local session_replication_role = origin;
select is(pg_temp.pasos('10') || ' / ' || pg_temp.pasos('11'), 'here Neumático 29 / missing Neumático 29', 'entra uno y es de Ivo, que estaba antes');

set local session_replication_role = replica;
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference, source_document_type, source_document_id) values
  (pg_temp.t(), pg_temp.p('17'), 2, 'IN', 'sales_invoice_reversal', now(), clock_timestamp(), 'sales_invoice:' || pg_temp.o('e1'), 'sales_invoice', pg_temp.o('e1'));
update public.products set stock_quantity = 2, inventory_qty = 2 where id = pg_temp.p('17');
update public.sales_invoices set status = 'cancelled' where id = pg_temp.o('e1');
set local session_replication_role = origin;
select is((select string_agg(line.wanted::integer || ' ' || line.short::integer, ' | ' order by line.since) from public.job_parts_lines_internal(pg_temp.t()) line where line.product_id = pg_temp.p('17')),
  '2 0 | 1 1', 'anulada la factura, lo suyo vuelve a estar en la bodega y se cuenta una sola vez');

insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'job_parts_wait_mode', 'off') on conflict (tenant_id, key) do update set value = excluded.value;
select is(public.job_parts_v1(), '{"mode": "off", "jobs": []}'::jsonb, 'apagado no mira ni muestra');

select * from finish();
rollback;
