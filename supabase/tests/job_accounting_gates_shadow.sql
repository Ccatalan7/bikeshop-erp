-- B5.1 y B5.2 en sombra (20261207180000): al pasar a Terminado, Cancelado o
-- Entregado, el registro anota qué habría hecho la puerta contable con la
-- factura, sin tocarla. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(24);

select has_function('public', 'job_accounting_gates_mode_v1', 'el modo se lee');
select ok(not has_function_privilege('anon',
  'public.job_accounting_gates_set_mode_v1(text)', 'EXECUTE'), 'sin sesión no se cambia');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b5100000-0000-4000-8000-000000000001', 'Puertas', 'puertas-b51@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b5100000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-b51@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
-- Crear el taller deja una identidad puesta en la sesión: se limpia.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b5100000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b5100000-0000-4000-8000-000000000011', 'b5100000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  ('b5100000-0000-4000-8000-000000000101', 'b5100000-0000-4000-8000-000000000001', 'Cliente Puertas', true);

create temp table st on commit drop as
select code, id from public.job_statuses
 where tenant_id = 'b5100000-0000-4000-8000-000000000001';

-- Las facturas, en sus estados (FV-B51-11 entra con el sinónimo viejo; el
-- traductor de B5.3 lo deja canónico).
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, total, paid_amount, balance)
values
  ('b5100000-0000-4000-8000-000000000301', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-1',
   'b5100000-0000-4000-8000-000000000101', 'draft', 10000, 0, 10000),
  ('b5100000-0000-4000-8000-000000000302', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-2',
   'b5100000-0000-4000-8000-000000000101', 'confirmed', 10000, 0, 10000),
  ('b5100000-0000-4000-8000-000000000306', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-6',
   'b5100000-0000-4000-8000-000000000101', 'confirmed', 10000, 0, 10000),
  ('b5100000-0000-4000-8000-000000000307', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-7',
   'b5100000-0000-4000-8000-000000000101', 'draft', 10000, 0, 10000),
  ('b5100000-0000-4000-8000-000000000308', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-8',
   'b5100000-0000-4000-8000-000000000101', 'confirmed', 10000, 5000, 5000),
  ('b5100000-0000-4000-8000-000000000309', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-9',
   'b5100000-0000-4000-8000-000000000101', 'draft', 10000, 0, 10000),
  ('b5100000-0000-4000-8000-000000000311', 'b5100000-0000-4000-8000-000000000001', 'FV-B51-11',
   'b5100000-0000-4000-8000-000000000101', 'cancelado', 10000, 0, 0);

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, client_request, job_type,
  quotation_status, quotation_valid_until, status, status_id, invoice_id, created_by)
values
  ('b5100000-0000-4000-8000-000000000201', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-1',
   'b5100000-0000-4000-8000-000000000101', 'Servicio con borrador', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000301', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000202', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-2',
   'b5100000-0000-4000-8000-000000000101', 'Servicio pagado', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000302', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000203', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-3',
   'b5100000-0000-4000-8000-000000000101', 'Presupuesto sin el sí', 'quotation', 'pending', now() + interval '7 days', 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), null, 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000204', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-4',
   'b5100000-0000-4000-8000-000000000101', 'Presupuesto con el sí', 'quotation', 'pending', now() + interval '7 days', 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), null, 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000205', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-5',
   'b5100000-0000-4000-8000-000000000101', 'Sin total', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), null, 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000206', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-6',
   'b5100000-0000-4000-8000-000000000101', 'Cancelar confirmada', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000306', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000207', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-7',
   'b5100000-0000-4000-8000-000000000101', 'Cancelar borrador', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000307', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000208', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-8',
   'b5100000-0000-4000-8000-000000000101', 'Entregar con deuda', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000308', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000209', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-9',
   'b5100000-0000-4000-8000-000000000101', 'Entregar borrador', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000309', 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000210', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-10',
   'b5100000-0000-4000-8000-000000000101', 'Entregar sin factura', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), null, 'b5100000-0000-4000-8000-000000000011'),
  ('b5100000-0000-4000-8000-000000000211', 'b5100000-0000-4000-8000-000000000001', 'PG-B51-11',
   'b5100000-0000-4000-8000-000000000101', 'Factura anulada', 'service', null, null, 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5100000-0000-4000-8000-000000000311', 'b5100000-0000-4000-8000-000000000011');

insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values
  ('b5100000-0000-4000-8000-000000000001', 'b5100000-0000-4000-8000-000000000203',
   'Mantención', 'service', 1, 20000, 20000, 'none'),
  ('b5100000-0000-4000-8000-000000000001', 'b5100000-0000-4000-8000-000000000204',
   'Mantención', 'service', 1, 30000, 30000, 'none'),
  ('b5100000-0000-4000-8000-000000000001', 'b5100000-0000-4000-8000-000000000210',
   'Mantención', 'service', 1, 5000, 5000, 'none');

-- El sí de PG-B51-4 como hecho, con la cotización todavía «pendiente»: lo
-- que B3.1 encontró. La puerta lee el hecho.
insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, approved_at, operation_key
) values (
  'b5100000-0000-4000-8000-000000000001', 'b5100000-0000-4000-8000-000000000204',
  'quote', 'in_person', 30000, '{}'::jsonb, '{}'::jsonb, now(), 'b51:si'
);

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b5100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b5100000-0000-4000-8000-000000000011', true);

select is(public.job_accounting_gates_mode_v1(), 'shadow', 'sin fila, la sombra');

create temp view puerta as
select distinct on (t.job_id) j.job_number, t.accounting_gate, t.accounting_gate_action,
       t.accounting_gate_invoice_status, t.accounting_gate_mode
  from public.mechanic_job_status_transitions t
  join public.mechanic_jobs j on j.id = t.job_id
 where t.tenant_id = 'b5100000-0000-4000-8000-000000000001'
 order by t.job_id, t.occurred_at desc, t.created_at desc;

-- Un cambio que no pasa por una puerta no anota nada.
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000201',
  (select id from st where code = 'EN_CURSO'), 'b51:1a');
select is((select accounting_gate from puerta where job_number = 'PG-B51-1'), null,
  'En curso no es una puerta');

select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000201',
  (select id from st where code = 'FINALIZADO'), 'b51:1');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000202',
  (select id from st where code = 'FINALIZADO'), 'b51:2');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000203',
  (select id from st where code = 'FINALIZADO'), 'b51:3');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000204',
  (select id from st where code = 'FINALIZADO'), 'b51:4');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000205',
  (select id from st where code = 'FINALIZADO'), 'b51:5');
-- Terminado no confirmó nada: la sombra no toca la factura.
select is((select status from public.sales_invoices where invoice_number = 'FV-B51-1'
             and tenant_id = 'b5100000-0000-4000-8000-000000000001'), 'draft',
  'Terminado deja el borrador como estaba');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000206',
  (select id from st where code = 'CANCELADO'), 'b51:6');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000207',
  (select id from st where code = 'CANCELADO'), 'b51:7');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000208',
  (select id from st where code = 'ENTREGADO'), 'b51:8');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000209',
  (select id from st where code = 'ENTREGADO'), 'b51:9');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000210',
  (select id from st where code = 'ENTREGADO'), 'b51:10');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000211',
  (select id from st where code = 'ENTREGADO'), 'b51:11');

select is((select accounting_gate || ':' || accounting_gate_action || ':' || accounting_gate_invoice_status || ':' || accounting_gate_mode
             from puerta where job_number = 'PG-B51-1'),
  'terminado:confirmar:borrador:shadow', 'Terminado con borrador: confirmaría la factura');
select is((select accounting_gate_action || ':' || accounting_gate_invoice_status from puerta where job_number = 'PG-B51-2'),
  'ya_confirmada:confirmada', 'Terminado ya confirmado: nada que confirmar');
select is((select accounting_gate_action || ':' || accounting_gate_invoice_status from puerta where job_number = 'PG-B51-3'),
  'revisar_sin_si:sin_factura', 'un presupuesto sin el sí queda para revisar');
select is((select accounting_gate_action from puerta where job_number = 'PG-B51-4'),
  'convertir', 'con el sí como hecho se convertiría, aunque la cotización diga pendiente');
select is((select accounting_gate_action from puerta where job_number = 'PG-B51-5'),
  'nada', 'sin total no hay nada que facturar');
select is((select accounting_gate || ':' || accounting_gate_action || ':' || accounting_gate_invoice_status from puerta where job_number = 'PG-B51-6'),
  'cancelado:anular:confirmada', 'Cancelado con factura confirmada: la anularía con su reverso');
select is((select accounting_gate_action from puerta where job_number = 'PG-B51-7'),
  'descartar_borrador', 'Cancelado con borrador: lo descartaría');
select is((select accounting_gate || ':' || accounting_gate_action from puerta where job_number = 'PG-B51-8'),
  'entregado:deuda_escrita', 'Entregado con saldo en una factura confirmada: la deuda está escrita');
select is((select accounting_gate_action from puerta where job_number = 'PG-B51-9'),
  'revisar_borrador', 'Entregado con borrador: para revisar');
select is((select accounting_gate_action || ':' || accounting_gate_invoice_status from puerta where job_number = 'PG-B51-10'),
  'revisar_sin_factura:sin_factura', 'Entregado sin factura y con total: para revisar');
select is((select accounting_gate_invoice_status from puerta where job_number = 'PG-B51-11'),
  'anulada', '«cancelado» y «cancelled» son la misma anulada');

-- Lo que hace el disparador viejo `handle_mechanic_job_change` desde B5.3:
-- entregar pasa el borrador a «sent» y cancelar anula sólo lo no
-- contabilizado; la confirmada queda hasta su reverso. La puerta se leyó
-- antes de eso.
select is((select string_agg(invoice_number || '=' || status, ',' order by invoice_number)
             from public.sales_invoices
            where tenant_id = 'b5100000-0000-4000-8000-000000000001'
              and invoice_number in ('FV-B51-6', 'FV-B51-7', 'FV-B51-9')),
  'FV-B51-6=confirmed,FV-B51-7=cancelled,FV-B51-9=sent',
  'cancelar no toca la confirmada y anula el borrador; entregar «envía» el borrador');
select is((select count(*)::int from public.mechanic_jobs
            where tenant_id = 'b5100000-0000-4000-8000-000000000001' and workflow_kind = 'quotation'),
  2, 'ni se convirtió ningún presupuesto');

-- El interruptor: lo cambia quien edita la configuración, y queda anotado.
select is(public.job_accounting_gates_set_mode_v1('off'), 'off', 'el dueño lo apaga');
select public.transition_mechanic_job_status('b5100000-0000-4000-8000-000000000201',
  (select id from st where code = 'ENTREGADO'), 'b51:12');
select is((select accounting_gate_mode from puerta where job_number = 'PG-B51-1'), 'off',
  'el registro dice el modo de ese momento');
select throws_ok($$select public.job_accounting_gates_set_mode_v1('a veces')$$, '22023', null,
  'un modo desconocido no se acepta');

-- Una fila restaurada de antes no se clasifica con el estado de hoy.
reset role;
insert into public.mechanic_job_status_transitions (tenant_id, job_id, to_status_id, to_status, occurred_at)
values ('b5100000-0000-4000-8000-000000000001', 'b5100000-0000-4000-8000-000000000209',
        (select id from st where code = 'FINALIZADO'), 'FINALIZADO', now() - interval '30 days');
select is((select accounting_gate from public.mechanic_job_status_transitions
            where job_id = 'b5100000-0000-4000-8000-000000000209'
              and occurred_at < now() - interval '1 day'), null,
  'una fila restaurada queda sin puerta');

-- Un cambio de estado nunca se frena por la sombra, aunque la factura no exista.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b5100000-0000-4000-8000-000000000011"}', true);
select is((select count(*)::int from public.mechanic_job_status_transitions
            where tenant_id = 'b5100000-0000-4000-8000-000000000001' and accounting_gate is not null),
  12, 'cada paso por una puerta quedó anotado');
select is((select count(*)::int from public.mechanic_jobs
            where tenant_id = 'b5100000-0000-4000-8000-000000000001'
              and status in ('FINALIZADO', 'CANCELADO', 'ENTREGADO')),
  11, 'y todos los cambios pasaron');

select * from finish();
rollback;
