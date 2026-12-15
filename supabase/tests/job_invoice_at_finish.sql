-- La factura nace al terminar (flujo del trabajo, bloque 4, tramo 1,
-- 20261215070000). Con las puertas contables en `on`, Terminado convierte el
-- presupuesto con el sí, factura el servicio sin factura o confirma su
-- borrador, con stock y asiento; sin el sí no factura; el sí que llega después
-- factura en ese momento; «Deshacer» devuelve la factura a borrador. Nada de
-- eso frena el cambio de estado. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(33);

-- 1. Quién puede qué.
select ok(not has_function_privilege('authenticated',
    'public.mechanic_job_invoice_at_finish_internal(uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_invoice_at_finish_internal(uuid,uuid,text)', 'EXECUTE'),
  'la factura al terminar sólo la llaman los comandos');
select ok(has_function_privilege('authenticated',
    'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'EXECUTE'),
  'la app sigue llamando el cambio de estado y el registro del sí');

-- 2. Un taller con sus trabajos en curso.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c4150000-0000-4000-8000-000000000001', 'Factura al terminar', 'factura@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c4150000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-factura@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'c4150000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4150000-0000-4000-8000-000000000011', 'c4150000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('c4150000-0000-4000-8000-000000000101', 'c4150000-0000-4000-8000-000000000001',
   'Cliente que retira', '+56 9 1234 5678', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('c4150000-0000-4000-8000-000000000301', 'c4150000-0000-4000-8000-000000000001',
   'c4150000-0000-4000-8000-000000000101', 'Oxford', 'Beast');
insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level
) values (
  'c4150000-0000-4000-8000-000000000401', 'c4150000-0000-4000-8000-000000000001',
  'Cadena 8 velocidades', 'FACT-CADENA-8', 15000, 8000, 'product', false,
  true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 10, stock_quantity = 10
 where id = 'c4150000-0000-4000-8000-000000000401';
select set_config('app.skip_stock_adjustment_trigger', '', true);

create temp table st on commit drop as
select upper(code) as code, id from public.job_statuses
 where tenant_id = 'c4150000-0000-4000-8000-000000000001';

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, created_by, arrival_date
)
select v.id::uuid, 'c4150000-0000-4000-8000-000000000001', v.number,
       'c4150000-0000-4000-8000-000000000101', 'c4150000-0000-4000-8000-000000000301',
       v.kind, case when v.kind = 'quotation' then 'pending' end,
       case when v.kind = 'quotation' then now() + interval '10 days' end,
       'EN_CURSO', (select id from st where code = 'EN_CURSO'), 'NORMAL', v.request,
       'c4150000-0000-4000-8000-000000000011', now() - interval '5 days'
from (values
  -- 201: presupuesto con el sí, una cadena y la mano de obra.
  ('c4150000-0000-4000-8000-000000000201', 'PG-F-1', 'quotation', 'Cambio de cadena'),
  -- 202: presupuesto sin el sí.
  ('c4150000-0000-4000-8000-000000000202', 'PG-F-2', 'quotation', 'Revisión'),
  -- 203: un servicio que nació sin presupuesto, sin factura.
  ('c4150000-0000-4000-8000-000000000203', 'PG-F-3', 'service', 'Frenos'),
  -- 205: lo que se ve en sombra.
  ('c4150000-0000-4000-8000-000000000205', 'PG-F-5', 'quotation', 'Sombra')
) as v(id, number, kind, request);

-- La bici recibida de cada trabajo, como la deja «Recibir».
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id)
select 'c4150000-0000-4000-8000-000000000001', job_id::uuid, 'c4150000-0000-4000-8000-000000000301'
from (values ('c4150000-0000-4000-8000-000000000201'), ('c4150000-0000-4000-8000-000000000202'),
             ('c4150000-0000-4000-8000-000000000203'), ('c4150000-0000-4000-8000-000000000205')) as v(job_id);

insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key) values
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000201',
   'c4150000-0000-4000-8000-000000000401', 'Cadena 8 velocidades', 'product', 1, 15000, 15000, 'none'),
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000201',
   null, 'Cambio de cadena', 'service', 1, 9000, 9000, 'none'),
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000202',
   null, 'Revisión', 'service', 1, 10000, 10000, 'none'),
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000203',
   null, 'Regulación de frenos', 'service', 1, 12000, 12000, 'none'),
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000205',
   null, 'Mantención', 'service', 1, 20000, 20000, 'none');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4150000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4150000-0000-4000-8000-000000000011', true);

select public.register_mechanic_job_approval_v1(
  'c4150000-0000-4000-8000-000000000201', 'in_person', null, 'f:si-201');
select public.register_mechanic_job_approval_v1(
  'c4150000-0000-4000-8000-000000000205', 'in_person', null, 'f:si-205');

create temp view ultimo as
select t.* from public.mechanic_job_status_transitions t
 where t.tenant_id = 'c4150000-0000-4000-8000-000000000001'
 order by t.occurred_at desc, t.created_at desc limit 1;

create temp view factura as
select job.id as job_id, job.workflow_kind, invoice.id, invoice.invoice_number, invoice.status,
       invoice.total, invoice.date,
       (select count(*) from public.journal_entries entry
         where entry.tenant_id = job.tenant_id
           and entry.source_module = 'sales_invoices'
           and entry.source_reference = invoice.invoice_number) as asientos
  from public.mechanic_jobs job
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
 where job.tenant_id = 'c4150000-0000-4000-8000-000000000001';

create temp view stock as
select inventory_qty::int as qty from public.products
 where id = 'c4150000-0000-4000-8000-000000000401';

-- 3. En sombra: Terminado anota lo que habría hecho y no factura.
select is(public.job_accounting_gates_mode('c4150000-0000-4000-8000-000000000001'), 'shadow',
  'sin fila, las puertas están en sombra');
select ok(not (public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000205', (select id from st where code = 'FINALIZADO'),
  'f:sombra') ? 'invoice'), 'en sombra la respuesta no trae factura');
select is((select accounting_gate_action || ' ' || coalesce(accounting_gate_result, '-') from ultimo),
  'convertir -', 'el registro anota «convertir» y no hizo nada');
select is((select id from factura where job_id = 'c4150000-0000-4000-8000-000000000205'),
  null, 'el trabajo terminó sin factura');

-- 4. Encendido: Terminado convierte, factura y confirma.
select is(public.job_accounting_gates_set_mode_v1('on'), 'on', 'el administrador enciende las puertas');

create temp table r on commit drop as
select 'terminar'::text as paso, public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000201', (select id from st where code = 'FINALIZADO'),
  'f:terminar-201') as respuesta;

select is((select status from public.mechanic_jobs where id = 'c4150000-0000-4000-8000-000000000201'),
  'FINALIZADO', 'el trabajo terminó');
select is((select respuesta -> 'invoice' ->> 'result' from r where paso = 'terminar'),
  'facturada', 'la respuesta dice que quedó facturada');
select is((select workflow_kind || ' ' || status || ' ' || total::bigint || ' ' || asientos
             from factura where job_id = 'c4150000-0000-4000-8000-000000000201'),
  'service confirmed 24000 1', 'el presupuesto pasó a servicio con su factura confirmada y su asiento');
select ok((select date >= now() from factura
            where job_id = 'c4150000-0000-4000-8000-000000000201'),
  'la factura lleva la fecha en que se terminó, no la del ingreso');
select is((select qty from stock), 9, 'la cadena salió del stock');
select is((select accounting_gate_result || ' ' || (accounting_gate_invoice_id is not null)::text
             from ultimo), 'facturada true', 'el registro del cambio guarda lo que hizo la puerta');
select is((select sum(line.debit_amount) = sum(line.credit_amount)
             from public.journal_entries entry
             join public.journal_lines line on line.entry_id = entry.id
            where entry.tenant_id = 'c4150000-0000-4000-8000-000000000001'),
  true, 'el libro cuadra');

-- La app reintenta con la misma llave: no se factura dos veces.
select ok(not (public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000201', (select id from st where code = 'FINALIZADO'),
  'f:terminar-201') ? 'invoice'), 'la misma llave devuelve su recibo sin volver a facturar');
select is((select count(*)::int || ' ' || (select qty from stock)
             from public.sales_invoices invoice
            where invoice.tenant_id = 'c4150000-0000-4000-8000-000000000001'),
  '1 9', 'sigue habiendo una factura y una cadena fuera del stock');

-- 5. «Deshacer» Terminado: la factura vuelve a borrador, sin asiento, y la
-- cadena vuelve al stock.
select ok(public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'),
  'f:deshacer-201', null, null,
  (select (respuesta ->> 'transition_id')::uuid from r where paso = 'terminar')) ? 'transition_id',
  'se deshace dentro de sus diez minutos');
select is((select status || ' ' || asientos from factura
            where job_id = 'c4150000-0000-4000-8000-000000000201'),
  'draft 0', 'la factura volvió a borrador y su asiento se fue');
select is((select qty from stock), 10, 'la cadena volvió al stock');

-- 6. Terminar otra vez confirma el borrador.
select is((public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000201', (select id from st where code = 'FINALIZADO'),
  'f:terminar-201-otra-vez') -> 'invoice' ->> 'result'), 'confirmada',
  'el borrador se confirma');
select is((select status || ' ' || asientos from factura
            where job_id = 'c4150000-0000-4000-8000-000000000201'),
  'confirmed 1', 'con su asiento');
select is((select qty from stock), 9, 'y la cadena sale de nuevo');

-- 7. Sin el sí: termina igual, sin factura; el sí que llega después factura.
select is((public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000202', (select id from st where code = 'FINALIZADO'),
  'f:terminar-202') -> 'invoice' ->> 'result'), 'sin_si', 'sin el sí no se factura');
select is((select job.status || ' ' || coalesce(factura.status, 'sin factura')
             from public.mechanic_jobs job join factura on factura.job_id = job.id
            where job.id = 'c4150000-0000-4000-8000-000000000202'),
  'FINALIZADO sin factura', 'pero el trabajo terminó');
select is((public.register_mechanic_job_approval_v1(
  'c4150000-0000-4000-8000-000000000202', 'phone', null, 'f:si-202') -> 'invoice' ->> 'result'),
  'facturada', 'el sí con el trabajo terminado factura en ese momento');
select is((select workflow_kind || ' ' || status || ' ' || asientos from factura
            where job_id = 'c4150000-0000-4000-8000-000000000202'),
  'service confirmed 1', 'con su factura confirmada y su asiento');

-- 8. Un servicio sin factura se factura al terminar.
select is((public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000203', (select id from st where code = 'FINALIZADO'),
  'f:terminar-203') -> 'invoice' ->> 'result'), 'facturada', 'el servicio se factura');
select is((select status || ' ' || total::bigint from factura
            where job_id = 'c4150000-0000-4000-8000-000000000203'),
  'confirmed 12000', 'con lo que suman sus líneas');

-- 9. Una factura `sent` no está contabilizada: para la puerta es un borrador.
reset role;
update public.sales_invoices set status = 'sent'
 where id = (select id from factura where job_id = 'c4150000-0000-4000-8000-000000000203');
select is((select action || ' ' || invoice_status from public.mechanic_job_accounting_gate_action(
  'c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000203', 'FINALIZADO')),
  'confirmar borrador', '«sent» se confirma, no se da por confirmada');

-- 10. Una conversión que no se puede hacer no frena el cambio.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind,
  quotation_status, quotation_valid_until, status, status_id, priority, client_request, created_by
) values (
  'c4150000-0000-4000-8000-000000000206', 'c4150000-0000-4000-8000-000000000001', 'PG-F-6',
  'c4150000-0000-4000-8000-000000000101', 'quotation', 'quotation', 'component',
  'pending', now() + interval '10 days', 'EN_CURSO', (select id from st where code = 'EN_CURSO'),
  'NORMAL', 'Rueda sin identificar', 'c4150000-0000-4000-8000-000000000011');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type,
  quantity, unit_price, total_price, location_key) values
  ('c4150000-0000-4000-8000-000000000001', 'c4150000-0000-4000-8000-000000000206',
   'Centrado', 'service', 1, 8000, 8000, 'none');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4150000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4150000-0000-4000-8000-000000000011', true);
select public.register_mechanic_job_approval_v1(
  'c4150000-0000-4000-8000-000000000206', 'in_person', null, 'f:si-206');
select is((public.transition_mechanic_job_status_v2(
  'c4150000-0000-4000-8000-000000000206', (select id from st where code = 'FINALIZADO'),
  'f:terminar-206') -> 'invoice' ->> 'result'), 'error',
  'una conversión imposible se anota como error');
select is((select status from public.mechanic_jobs where id = 'c4150000-0000-4000-8000-000000000206'),
  'FINALIZADO', 'y el trabajo terminó igual');
select ok((select accounting_gate_error is not null and accounting_gate_invoice_id is null from ultimo),
  'con el motivo en el registro y sin factura');

-- 11. Apagado vuelve a la sombra.
select is(public.job_accounting_gates_set_mode_v1('shadow'), 'shadow', 'se apaga sin publicar la app');

select * from finish();
rollback;
