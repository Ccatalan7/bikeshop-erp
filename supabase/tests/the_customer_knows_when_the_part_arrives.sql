-- El cliente sabe para cuándo llega lo que espera su trabajo (20261218032000). Datos
-- sintéticos, con rollback; el despacho real a Meta queda apagado.
--   * Apagado no sale nada; una lista de números lo prueba antes con uno propio.
--   * Se le dice una vez, cuando todo lo que falta ya está pedido.
--   * Si la fecha que se le dijo ya no se cumple, se le dice la nueva.
--   * Lo que ya le dijo una persona no se repite, y lo que llegó antes no se anuncia.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('bea10000-0000-4000-8000-000000000001', 'Taller Fecha', 'fecha@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('bea10000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-fecha@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'bea10000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('bea10000-0000-4000-8000-000000000091', 'bea10000-0000-4000-8000-000000000001', 'admin', '{}', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'bea10000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.i(n text) returns uuid language sql immutable as $$ select ('bea10000-0000-4000-8000-000000000' || n)::uuid $$;
create function pg_temp.hoy() returns date language sql stable as $$ select public.tenant_business_date(pg_temp.t(), now()) $$;
create function pg_temp.pone(p_key text, p_value text) returns void language sql as $$
  delete from public.company_settings where tenant_id = pg_temp.t() and key = p_key;
  insert into public.company_settings (tenant_id, key, value) select pg_temp.t(), p_key, p_value where p_value is not null;
$$;
create function pg_temp.plantillas(p_status text) returns void language sql as $$
  select public.record_whatsapp_template_reviews_v1(pg_temp.t(), jsonb_build_array(
    jsonb_build_object('name', 'taller_repuesto_pedido_v1', 'language', 'es_CL', 'status', p_status, 'category', 'UTILITY'),
    jsonb_build_object('name', 'taller_repuesto_atraso_v1', 'language', 'es_CL', 'status', p_status, 'category', 'UTILITY')));
$$;

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  (pg_temp.i('131'), pg_temp.t(), 'fecha-test', 'Sintético fecha', true);
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.t(), 'workshop_notices_started_at', '2026-01-01 00:00:00+00')
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.website_settings (tenant_id, key, value) values
  (pg_temp.t(), 'store_url', 'https://tienda-fecha.example.invalid'), (pg_temp.t(), 'store_name', 'Taller Fecha'),
  (pg_temp.t(), 'business_hours_json', jsonb_build_object('periods', (
    select jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900')))
      from generate_series(0, 6) d))::text);
insert into public.suppliers (id, tenant_id, name, rut) values (pg_temp.i('301'), pg_temp.t(), 'Repuestos Uno', '76.000.011-1');
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, inventory_qty, stock_quantity) values
  (pg_temp.i('401'), pg_temp.t(), 'VOLANTE 46D', 'FE-1', 25000, 13000, 19, 'product', 'inventory', false, true, false, true, 0, 0),
  (pg_temp.i('402'), pg_temp.t(), 'CADENA GRIS', 'FE-2', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, 0, 0);

-- 1 Ana y 2 Beto esperan un volante; 3 Cami, un volante y una cadena; 4 Dani pidió que
-- no le escribieran; 5 Eva no está en REPUESTOS.
set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.i('01' || v.n), pg_temp.t(), v.name, '+56 9 2323 450' || v.n, true
  from (values (1, 'Ana Ejemplo'), (2, 'Beto Ejemplo'), (3, 'Cami Ejemplo'), (4, 'Dani Ejemplo'), (5, 'Eva Ejemplo')) v(n, name);
insert into public.customer_workshop_notice_preferences (tenant_id, customer_id, whatsapp_enabled) values (pg_temp.t(), pg_temp.i('014'), false);
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.i('04' || n), pg_temp.t(), pg_temp.i('01' || n), 'Oxford', 'Capital' from generate_series(1, 5) n;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, status, status_id, priority, total_cost, created_by, created_at)
select pg_temp.i('02' || n), pg_temp.t(), 'PG-F-' || n, pg_temp.i('01' || n), pg_temp.i('04' || n), 'service', 'service', 'bike', code,
       (select id from public.job_statuses where tenant_id = pg_temp.t() and upper(job_statuses.code) = v.code limit 1), 'NORMAL', 30000, pg_temp.i('091'), now() - interval '5 days'
  from (select n, case when n = 5 then 'EN_CURSO' else 'ESPERANDO_REPUESTOS' end as code from generate_series(1, 5) n) v;
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select pg_temp.t(), pg_temp.i('02' || n), pg_temp.i('401'), 'Pieza', 'product', 1, 5000, 5000, 'none' from generate_series(1, 5) n
union all select pg_temp.t(), pg_temp.i('023'), pg_temp.i('402'), 'Pieza', 'product', 1, 5000, 5000, 'none';
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.i('091'), 'role', 'authenticated')::text, true),
       set_config('request.jwt.claim.sub', pg_temp.i('091')::text, true);
select isnt(jsonb_array_length(public.job_parts_v1()->'jobs'), 0, 'lo que falta queda anotado');

-- Una persona dice que se pidió, y para cuándo.
create function pg_temp.pedido(n text, p_product text, p_on date) returns void language sql as $$
  select public.job_part_decide_v1(need.id, 'ordered', jsonb_build_object('supplier_id', pg_temp.i('301'), 'expected_on', p_on))
    from public.supply_needs need where need.tenant_id = pg_temp.t() and need.mechanic_job_id = pg_temp.i('02' || n) and need.product_id = pg_temp.i(p_product) $$;
create function pg_temp.toca(n text) returns text language sql as $$
  select due.kind || ' ' || (due.promised_on - pg_temp.hoy()) || ' ' || due.said from public.job_parts_tell_due_internal(pg_temp.t(), now(), pg_temp.i('02' || n)) due $$;
create function pg_temp.aviso(n text) returns text language sql as $$
  select string_agg(kind || ' ' || state || coalesce(' ' || reason, ''), ', ' order by created_at) from public.workshop_customer_notices where job_id = pg_temp.i('02' || n) $$;
create function pg_temp.sale(n text) returns text language plpgsql as $$
declare v_notice public.workshop_customer_notices%rowtype;
begin
  select * into v_notice from public.workshop_customer_notices where job_id = pg_temp.i('02' || n) and state = 'pending';
  perform public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_notice.available_at, true);
  return (select message.content from public.workshop_customer_notices notice join public.messages message on message.id = notice.message_id where notice.id = v_notice.id);
end $$;
-- 2026-12-19. La promesa se cuenta desde el pedido, pero el texto se arma
-- al salir. Si el taller está cerrado, sale el siguiente día de apertura.
create function pg_temp.fecha_aviso(n text, p_kind text, p_promesa date)
returns text language sql stable as $$
  select public.customer_day_internal(p_promesa, (available_at at time zone 'America/Santiago')::date)
    from public.workshop_customer_notices
   where tenant_id = pg_temp.t() and job_id = pg_temp.i('02' || n) and kind = p_kind
$$;

-- 1. Cuándo hay algo que decir ----------------------------------------------------------

select is(pg_temp.toca('1'), null, 'sin pedir no hay fecha');
select pg_temp.pedido('1', '401', pg_temp.hoy() + 3), pg_temp.pedido('2', '401', pg_temp.hoy() + 3), pg_temp.pedido('3', '401', pg_temp.hoy() + 2),
       pg_temp.pedido('4', '401', pg_temp.hoy() + 3), pg_temp.pedido('5', '401', pg_temp.hoy() + 3);
select is(pg_temp.toca('1'), 'part_ordered 3 el volante', 'con su pedido, sí');
select is(pg_temp.toca('3'), null, 'a Cami le falta pedir la cadena');
select pg_temp.pedido('3', '402', pg_temp.hoy() + 9);
select is(pg_temp.toca('3'), 'part_ordered 9 el volante y la cadena', 'con todo pedido manda la más tarde');
select is(pg_temp.toca('5'), null, 'un trabajo que sigue en curso no espera');

-- 2. Apagado, y con un número propio ------------------------------------------------------

select pg_temp.plantillas('APPROVED');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 0, 'apagado no sale nada');
select pg_temp.pone('job_parts_tell', '56 9 2323 4502');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 1, 'una lista de números es sólo para ésos');
select is(pg_temp.aviso('2'), 'part_ordered pending', 'Beto la prueba');
select pg_temp.plantillas('PENDING'), pg_temp.pone('job_parts_tell', 'on');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 0, 'sin plantilla aprobada se espera');
select pg_temp.plantillas('APPROVED');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 2, 'a Ana y a Cami; Dani pidió que no');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 0, 'y una sola vez');
select ok((select bool_and(available_at >= now() + interval '30 minutes' and (available_at at time zone 'America/Santiago')::time between '10:30' and '19:00')
             from public.workshop_customer_notices where tenant_id = pg_temp.t()), 'media hora después, y con el taller abierto');

-- 3. Lo que le llega ------------------------------------------------------------------------

select is(pg_temp.sale('1'), format('Hola Ana, para seguir con tu Oxford Capital estamos esperando el volante. Ya hicimos el pedido y llega a más tardar el %s. Apenas terminemos te avisamos por aquí.',
  pg_temp.fecha_aviso('1', 'part_ordered', pg_temp.hoy() + 3)), 'la pieza, la fecha y qué sigue');
select is((select template_name || ' ' || (details->>'promised_on') from public.workshop_customer_notices where job_id = pg_temp.i('021')),
  'taller_repuesto_pedido_v1 ' || (pg_temp.hoy() + 3), 'queda para cuándo se le dijo');
select is((select string_agg(parameter->>'text', ' | ') from public.workshop_customer_notices notice join public.whatsapp_outbox outbox on outbox.message_id = notice.message_id,
                  jsonb_array_elements(outbox.request#>'{templateComponents,0,parameters}') parameter where notice.job_id = pg_temp.i('021')),
  'Ana | Oxford Capital | el volante | ' || pg_temp.fecha_aviso('1', 'part_ordered', pg_temp.hoy() + 3), 'y la plantilla lleva lo mismo');
select is(public.job_parts_v1(array[pg_temp.i('021')])#>>'{jobs,0,told,on}', (pg_temp.hoy() + 3)::text, 'la pantalla lo sabe');
select is(pg_temp.toca('1'), null, 'y no hay más que decirle');
select is(public.customer_day_internal('2026-11-30', '2026-11-26') || ' / ' || public.customer_day_internal('2026-12-10', '2026-11-26'), 'lunes 30 / jueves 10 de diciembre', 'el día, con su mes si está lejos');

-- 4. Se atrasa --------------------------------------------------------------------------------

select pg_temp.pedido('1', '401', pg_temp.hoy() + 8);
select is(pg_temp.toca('1'), null, 'faltan tres días: todavía puede llegar');
update public.workshop_customer_notices set details = details || jsonb_build_object('promised_on', pg_temp.hoy() + 1) where job_id = pg_temp.i('021');
select is(pg_temp.toca('1'), 'part_late 8 el volante', 'lo que se le dijo vence mañana y ya no se cumple');
select is(public.job_parts_tell_internal(pg_temp.t(), now()), 1, 'se arma el segundo aviso');
select is(pg_temp.sale('1'), format('Hola Ana, tenemos un atraso con tu Oxford Capital: seguimos esperando el volante. La nueva fecha es a más tardar el %s. Disculpa la espera; apenas terminemos te avisamos por aquí.',
  pg_temp.fecha_aviso('1', 'part_late', pg_temp.hoy() + 8)), 'con la fecha nueva');
select is(pg_temp.toca('1'), null, 'dicho');
select is((select public.chat_review_job_card_internal(job)#>>'{repuestos_por_conseguir,0,se_le_dijo_a_mas_tardar}' from public.mechanic_jobs job where job.id = pg_temp.i('021')),
  (pg_temp.hoy() + 8)::text, 'Claude, en el chat, sabe qué día se le dijo');
select is(public.customer_day_internal('2027-01-08', '2027-01-01'), 'viernes 8 de enero', 'a siete días del despacho incluye el mes');
select is(public.customer_day_internal('2027-01-08', '2027-01-02'), 'viernes 8', 'si el aviso sale un día después, quedan seis días y omite el mes');

-- 5. Lo que cambia antes de salir --------------------------------------------------------------

-- A Beto se lo dice una persona, en el mismo chat.
set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
values (pg_temp.i('501'), pg_temp.t(), 'support', 'whatsapp', 'Beto', 'active', pg_temp.i('091'), 'customer', now());
insert into public.messages (tenant_id, conversation_id, sender_id, message_direction, type, content, created_at)
values (pg_temp.t(), pg_temp.i('501'), pg_temp.i('091'), 'outbound', 'text', 'Hola Beto, llega a más tardar el viernes 20.', clock_timestamp());
set local session_replication_role = origin;
select lives_ok($$select public.job_part_tell_v1(pg_temp.i('022'), pg_temp.i('501'), pg_temp.hoy() + 3, 'viernes 20')$$, 'lo escribió una persona');
select is(pg_temp.sale('2'), null, 'el ERP no lo repite');
select is(pg_temp.aviso('2'), 'part_ordered skipped job_moved_on', 'y queda por qué');
-- A Cami le llega todo antes.
select public.job_part_decide_v1(need.id, 'here') from public.supply_needs need where need.mechanic_job_id = pg_temp.i('023');
select is(pg_temp.sale('3'), null, 'lo que ya llegó no se anuncia');
select is(pg_temp.aviso('3'), 'part_ordered skipped job_moved_on', 'ni queda esperando');

-- 6. Otra espera del mismo trabajo ----------------------------------------------------------------

-- A Beto le llegó el volante y semanas después le falta la cadena.
set local session_replication_role = replica;
update public.supply_needs set supply_state = 'received' where mechanic_job_id = pg_temp.i('022');
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.t(), pg_temp.i('022'), pg_temp.i('402'), 'Pieza', 'product', 1, 5000, 5000, 'none');
delete from public.mechanic_job_items where job_id = pg_temp.i('022') and product_id = pg_temp.i('401');
set local session_replication_role = origin;
select isnt(public.job_parts_v1(array[pg_temp.i('022')])->'jobs', '[]'::jsonb, 'a Beto ahora le falta la cadena');
select pg_temp.pedido('2', '402', pg_temp.hoy() + 6);
select is(pg_temp.toca('2'), 'part_ordered 6 la cadena', 'es otra espera, no un atraso de la anterior');

-- 7. La pasada --------------------------------------------------------------------------------

select is((select count(*)::integer from unnest(array['notice_on_internal(uuid, text, text)', 'job_parts_tell_internal(uuid, timestamptz)',
             'job_parts_tell_due_internal(uuid, timestamptz, uuid)', 'customer_day_internal(date, date)']) f
            where has_function_privilege('authenticated', 'public.' || f, 'execute')), 0, 'lo de adentro no se llama desde afuera');
select lives_ok('select public.supplier_orders_settle_all_v1()', 'la pasada de los pedidos lo mira');
select is(public.maintenance_reminder_on_internal(pg_temp.t(), '56923234501'), false, 'el aviso de mantención sigue con su propio interruptor');

select * from finish();
rollback;
