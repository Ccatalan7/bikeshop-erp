-- El centro de notificaciones no cuenta las pruebas (20261224100000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(23);

create function pg_temp.k(p text) returns uuid language sql immutable as
$$ select ('98e41000-0000-4000-8000-' || lpad(p, 12, '0'))::uuid $$;
create function pg_temp.avisos(p_entity uuid) returns text language sql volatile as
$$ select string_agg(type, ',' order by type) from public.erp_notifications
    where tenant_id = pg_temp.k('1') and entity_id = p_entity $$;
create function pg_temp.llega(p_kind text, p_entity uuid, p_data jsonb) returns boolean language plpgsql volatile as $$
declare v_id uuid;
begin
  insert into public.erp_notifications(tenant_id, type, title, entity_type, entity_id, data)
  values (pg_temp.k('1'), 'aviso_' || p_kind, 'Aviso', p_kind, p_entity, p_data)
  returning id into v_id;
  return v_id is not null;
end $$;

insert into public.tenants(id, shop_name) values (pg_temp.k('1'), 'Avisos sin pruebas');
insert into public.customers(id, tenant_id, name) values
  (pg_temp.k('10'), pg_temp.k('1'), 'Ana Rojas'),
  (pg_temp.k('11'), pg_temp.k('1'), 'Test'),
  (pg_temp.k('12'), pg_temp.k('1'), 'Prueba interna');
insert into public.bikes(id, tenant_id, customer_id, brand, model, color) values
  (pg_temp.k('20'), pg_temp.k('1'), pg_temp.k('10'), 'Oxford', 'Orion 4', 'Negro'),
  (pg_temp.k('21'), pg_temp.k('1'), pg_temp.k('11'), 'Trek', 'Marlin 5', 'Rojo'),
  (pg_temp.k('22'), pg_temp.k('1'), pg_temp.k('10'), 'Test', 'Test 2', 'Azul');

-- Los nombres --------------------------------------------------------------

select ok(public.is_test_name_internal('Test') and public.is_test_name_internal('  TEST taller ')
      and public.is_test_name_internal('Prueba') and public.is_test_name_internal('prueba interna'),
  'un nombre de prueba se reconoce sin importar mayúsculas ni espacios');
select ok(not public.is_test_name_internal('Testarossa') and not public.is_test_name_internal('Ana Test')
      and not public.is_test_name_internal('') and not public.is_test_name_internal(null),
  'una palabra parecida, un apellido o un vacío no son una prueba');
select ok(public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Prueba', null, null, null, null)
      and public.mechanic_job_is_test_fixture_internal(null, null, null, null, '[PRUEBA recepción]', 'Ana', null, null, null, null)
      and not public.mechanic_job_is_test_fixture_internal(null, 'Hacer prueba de ruta', null, null, null, 'Ana', null, null, null, null),
  'los trabajos usan la misma regla, y una prueba de ruta es un trabajo real');

-- Trabajos -----------------------------------------------------------------

insert into public.mechanic_jobs(id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, client_request) values
  (pg_temp.k('30'), pg_temp.k('1'), pg_temp.k('10'), pg_temp.k('20'), 'PG-A1', 'service', 'service', 'bike', 'Revisión de frenos'),
  (pg_temp.k('31'), pg_temp.k('1'), pg_temp.k('11'), pg_temp.k('21'), 'PG-A2', 'service', 'service', 'bike', 'Revisión de frenos'),
  (pg_temp.k('32'), pg_temp.k('1'), pg_temp.k('10'), pg_temp.k('22'), 'PG-A3', 'service', 'service', 'bike', 'Cambio de cadena'),
  (pg_temp.k('33'), pg_temp.k('1'), pg_temp.k('10'), pg_temp.k('20'), 'PG-A4', 'service', 'service', 'bike', '[TEST AVISOS] Frenos');
select is(pg_temp.avisos(pg_temp.k('30')), 'mechanic_job_created', 'un trabajo real avisa');
select is(pg_temp.avisos(pg_temp.k('31')), null, 'el del cliente «Test» no');
select is(pg_temp.avisos(pg_temp.k('32')), null, 'el de una bici «Test» tampoco');
select is(pg_temp.avisos(pg_temp.k('33')), null, 'ni el que lleva la marca en su texto');

-- Lo que habla de un trabajo ------------------------------------------------

select ok(pg_temp.llega('smart_task', pg_temp.k('41'), jsonb_build_object('job_id', pg_temp.k('30'), 'task_title', 'Prueba de ruta')),
  'la tarea de un trabajo real llega, aunque se llame «Prueba de ruta»');
select ok(not pg_temp.llega('smart_task', pg_temp.k('42'), jsonb_build_object('job_id', pg_temp.k('33'))),
  'la de un trabajo de prueba no');

-- Pagos ----------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.sales_invoices(id, tenant_id, invoice_number, customer_id, customer_name, source, status, subtotal, net_amount, iva_amount, total, items) values
  (pg_temp.k('50'), pg_temp.k('1'), 'FV-A1', pg_temp.k('10'), 'Ana Rojas', 'manual_sale', 'confirmed', 1000, 1000, 0, 1000, '[]'),
  (pg_temp.k('51'), pg_temp.k('1'), 'FV-A2', pg_temp.k('11'), 'Otro nombre', 'manual_sale', 'confirmed', 1000, 1000, 0, 1000, '[]'),
  (pg_temp.k('52'), pg_temp.k('1'), 'FV-A3', pg_temp.k('10'), 'Ana Rojas', 'manual_sale', 'confirmed', 1000, 1000, 0, 1000, '[]'),
  (pg_temp.k('53'), pg_temp.k('1'), 'FV-A4', null, 'Usuario', 'manual_sale', 'confirmed', 1000, 1000, 0, 1000, '[]');
update public.mechanic_jobs set invoice_id = pg_temp.k('52') where id = pg_temp.k('33');
set local session_replication_role = origin;
select ok(pg_temp.llega('sales_payment', pg_temp.k('60'), jsonb_build_object('invoice_id', pg_temp.k('50'), 'customer_name', 'Ana Rojas')),
  'un pago real llega');
select ok(not pg_temp.llega('sales_payment', pg_temp.k('61'), jsonb_build_object('invoice_id', pg_temp.k('51'), 'customer_name', 'Otro nombre')),
  'el de la ficha «Test» no, aunque la factura diga otro nombre');
select ok(not pg_temp.llega('sales_payment', pg_temp.k('62'), jsonb_build_object('invoice_id', pg_temp.k('52'), 'customer_name', 'Ana Rojas')),
  'el de la factura de un trabajo de prueba tampoco');

-- Pedidos web y cotizaciones --------------------------------------------------

set local session_replication_role = replica;
insert into public.online_orders(id, tenant_id, order_number, customer_name, customer_email, subtotal, total, status, payment_status, sales_invoice_id, is_test) values
  (pg_temp.k('70'), pg_temp.k('1'), 'WEB-A1', 'Usuario', 'uno@example.invalid', 1000, 1000, 'pending', 'pending', pg_temp.k('53'), false),
  (pg_temp.k('71'), pg_temp.k('1'), 'WEB-A2', 'Usuario', 'dos@example.invalid', 1000, 1000, 'pending', 'pending', null, true);
insert into public.sales_payments(id, tenant_id, invoice_id, payment_method_id, amount, date) values
  (pg_temp.k('63'), pg_temp.k('1'), pg_temp.k('53'), pg_temp.k('99'), 1000, now());
set local session_replication_role = origin;
select ok(pg_temp.llega('online_order', pg_temp.k('70'), '{"customer_name": "Usuario"}')
      and pg_temp.llega('sales_payment', pg_temp.k('63'), jsonb_build_object('invoice_id', pg_temp.k('53'))),
  'un pedido web real y su pago llegan');
select ok(not pg_temp.llega('online_order', pg_temp.k('71'), '{"customer_name": "Usuario"}'), 'el marcado como prueba no');
update public.online_orders set is_test = true where id = pg_temp.k('70');
select is(coalesce(pg_temp.avisos(pg_temp.k('70')), '') || coalesce(pg_temp.avisos(pg_temp.k('63')), ''), '',
  'marcarlo como prueba retira su aviso y el de su pago');
select ok(not pg_temp.llega('sales_payment', pg_temp.k('64'), jsonb_build_object('invoice_id', pg_temp.k('53'))),
  'otro pago de ese pedido ya no avisa');
select ok(not pg_temp.llega('customer_quote', pg_temp.k('80'), '{"customer_name": "Prueba interna"}')
      and pg_temp.llega('customer_quote', pg_temp.k('81'), '{"customer_name": "Usuario"}'),
  'una cotización se juzga por el nombre de quien la pidió');

-- Chats ------------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.whatsapp_channels(id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.k('90'), pg_temp.k('1'), 'avisos-sin-pruebas', 'Canal', true);
insert into public.conversations(id, tenant_id, type, channel, title, status, counterparty_type) values
  (pg_temp.k('91'), pg_temp.k('1'), 'support', 'whatsapp', 'Chat de Ana', 'active', 'customer'),
  (pg_temp.k('92'), pg_temp.k('1'), 'support', 'whatsapp', 'Chat de ensayo', 'active', 'customer');
insert into public.whatsapp_conversation_bindings(tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number) values
  (pg_temp.k('1'), pg_temp.k('91'), pg_temp.k('90'), pg_temp.k('10'), '56900000091', '56900000091'),
  (pg_temp.k('1'), pg_temp.k('92'), pg_temp.k('90'), pg_temp.k('11'), '56900000092', '56900000092');
set local session_replication_role = origin;
select ok(pg_temp.llega('message', pg_temp.k('93'), jsonb_build_object('conversation_id', pg_temp.k('91')))
      and not pg_temp.llega('message', pg_temp.k('94'), jsonb_build_object('conversation_id', pg_temp.k('92'))),
  'lo de un chat se juzga por la ficha de su cliente');

-- Lo que no habla de nadie, y una falla de la regla ------------------------------

select ok(pg_temp.llega('day_close', pg_temp.k('95'), '{"day": "2026-12-24"}')
      and pg_temp.llega('expense', pg_temp.k('96'), '{"supplier_name": "Oxford"}')
      and pg_temp.llega('otra_cosa', pg_temp.k('97'), '{}'),
  'el cierre del día, un gasto y un aviso sin nadie llegan igual');
select ok(pg_temp.llega('otra_cosa', pg_temp.k('98'), '{"job_id": "no-es-un-id"}'), 'si la regla falla, el aviso llega');
select ok(not exists (select 1 from public.erp_notifications notice
                       where notice.tenant_id = pg_temp.k('1') and notice.entity_id <> pg_temp.k('98')
                         and public.erp_notice_is_test_internal(notice)),
  'no queda guardado ningún aviso de prueba');

-- Quién la puede llamar ----------------------------------------------------------

select ok(not has_function_privilege('authenticated', 'public.is_test_name_internal(text)', 'execute')
      and not has_function_privilege('anon', 'public.is_test_name_internal(text)', 'execute')
      and not has_function_privilege('authenticated', 'public.erp_notice_is_test_internal(public.erp_notifications)', 'execute')
      and not has_function_privilege('anon', 'public.erp_notice_is_test_internal(public.erp_notifications)', 'execute'),
  'la regla es interna');
select ok(not has_function_privilege('authenticated', 'public.erp_notifications_skip_tests()', 'execute')
      and not has_function_privilege('authenticated', 'public.online_order_test_withdraws_its_notices()', 'execute'),
  'y los disparadores también');

select * from finish();
rollback;
