-- La factura sigue al trabajo (flujo del trabajo, bloque 4, tramos 2 y 3,
-- 20261215220000). Con las puertas contables en `on`: Entregado factura igual
-- que Terminado, Cancelado anula con su reverso, volver al taller reabre la
-- factura sin pagos, salir de Cancelado la recupera y «Deshacer» la repone. Una
-- factura con pagos no se toca y nada frena el cambio. Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Datos sintéticos, con
-- rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(60);

-- 1. Quién puede qué.
select ok(not has_function_privilege('authenticated',
    'public.void_sales_invoice_internal(uuid,uuid,uuid,text,text,uuid,text)', 'EXECUTE')
  and not has_function_privilege('service_role',
    'public.void_sales_invoice_internal(uuid,uuid,uuid,text,text,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_invoice_follow_status_internal(uuid,uuid,text,text,text,text,boolean,boolean,text)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_invoice_recover_internal(uuid,uuid)', 'EXECUTE'),
  'las puertas y la anulación por dentro sólo las llaman los comandos');
select ok(has_function_privilege('authenticated',
    'public.void_sales_invoice(uuid,text,text)', 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE'),
  'la app sigue llamando la anulación de Ventas y el cambio de estado');

-- 2. Un taller, con quien administra y con un mecánico sin permisos.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('c4220000-0000-4000-8000-000000000001', 'La factura sigue al trabajo', 'sigue@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c4220000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-sigue@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('c4220000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'mecanico-sigue@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (
  'c4220000-0000-4000-8000-000000000011', 'c4220000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4220000-0000-4000-8000-000000000011', 'c4220000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c4220000-0000-4000-8000-000000000012', 'c4220000-0000-4000-8000-000000000001', 'mechanic', '{}', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('c4220000-0000-4000-8000-000000000101', 'c4220000-0000-4000-8000-000000000001',
   'Cliente que vuelve', '+56 9 1234 5678', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('c4220000-0000-4000-8000-000000000301', 'c4220000-0000-4000-8000-000000000001',
   'c4220000-0000-4000-8000-000000000101', 'Oxford', 'Beast');
insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level
) values (
  'c4220000-0000-4000-8000-000000000401', 'c4220000-0000-4000-8000-000000000001',
  'Cadena 8 velocidades', 'SIGUE-CADENA-8', 15000, 8000, 'product', false,
  true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 10, stock_quantity = 10
 where id = 'c4220000-0000-4000-8000-000000000401';
select set_config('app.skip_stock_adjustment_trigger', '', true);

-- Los estados propios del taller que no trae un negocio nuevo.
insert into public.job_statuses (tenant_id, name, code, color, phase, stage, sort_order)
select 'c4220000-0000-4000-8000-000000000001', v.name, v.code, '#64748B', v.phase, v.stage, 90
from (values
  ('Contactar', 'CONTACTAR', 'in_progress', 'con_cliente'),
  ('Retiro sin servicio', 'RETIRO_SIN_SERVICIO', 'complete', 'para_retirar'),
  ('Presupuesto', 'PRESUPUESTO', 'todo', 'con_cliente')
) as v(name, code, phase, stage)
where not exists (
  select 1 from public.job_statuses status
   where status.tenant_id = 'c4220000-0000-4000-8000-000000000001'
     and upper(status.code) = v.code);
create temp table st on commit drop as
select upper(code) as code, id from public.job_statuses
 where tenant_id = 'c4220000-0000-4000-8000-000000000001';

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, created_by, arrival_date
)
select v.id::uuid, 'c4220000-0000-4000-8000-000000000001', v.number,
       'c4220000-0000-4000-8000-000000000101', 'c4220000-0000-4000-8000-000000000301',
       v.kind, case when v.kind = 'quotation' then 'pending' end,
       case when v.kind = 'quotation' then now() + interval '10 days' end,
       v.code, (select id from st where code = v.code), 'NORMAL', v.request,
       'c4220000-0000-4000-8000-000000000011', now() - interval '5 days'
from (values
  -- 201: presupuesto aprobado que se entrega sin pasar por Terminado.
  ('c4220000-0000-4000-8000-000000000201', 'PG-S-1', 'quotation', 'EN_CURSO', 'Cambio de cadena'),
  -- 202: presupuesto sin aprobar que se entrega; la aprobación llega después.
  ('c4220000-0000-4000-8000-000000000202', 'PG-S-2', 'quotation', 'EN_CURSO', 'Revisión'),
  -- 203: retiro sin servicio, con un borrador.
  ('c4220000-0000-4000-8000-000000000203', 'PG-S-3', 'service', 'EN_CURSO', 'No quiso'),
  -- 204: con un pago.
  ('c4220000-0000-4000-8000-000000000204', 'PG-S-4', 'service', 'EN_CURSO', 'Frenos'),
  -- 205: cancelado con su borrador y retomado.
  ('c4220000-0000-4000-8000-000000000205', 'PG-S-5', 'service', 'EN_CURSO', 'Centrado'),
  -- 206: en sombra.
  ('c4220000-0000-4000-8000-000000000206', 'PG-S-6', 'service', 'EN_CURSO', 'Sombra')
) as v(id, number, kind, code, request);
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id)
select tenant_id, id, bike_id from public.mechanic_jobs
 where tenant_id = 'c4220000-0000-4000-8000-000000000001';
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
select 'c4220000-0000-4000-8000-000000000001', v.job_id::uuid, v.product_id::uuid, v.name, v.kind,
       1, v.price, v.price, 'none'
from (values
  ('c4220000-0000-4000-8000-000000000201', 'c4220000-0000-4000-8000-000000000401', 'Cadena 8 velocidades', 'product', 15000),
  ('c4220000-0000-4000-8000-000000000201', null, 'Cambio de cadena', 'service', 9000),
  ('c4220000-0000-4000-8000-000000000202', null, 'Revisión', 'service', 10000),
  ('c4220000-0000-4000-8000-000000000203', null, 'Mantención', 'service', 30000),
  ('c4220000-0000-4000-8000-000000000204', 'c4220000-0000-4000-8000-000000000401', 'Cadena 8 velocidades', 'product', 15000),
  ('c4220000-0000-4000-8000-000000000205', null, 'Centrado', 'service', 12000),
  ('c4220000-0000-4000-8000-000000000206', null, 'Regulación', 'service', 4000)
) as v(job_id, product_id, name, kind, price);

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4220000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4220000-0000-4000-8000-000000000011', true);

create temp view ultimo as
select t.* from public.mechanic_job_status_transitions t
 where t.tenant_id = 'c4220000-0000-4000-8000-000000000001'
 order by t.occurred_at desc, t.created_at desc limit 1;
create temp view factura as
select job.job_number as numero, job.status as trabajo, invoice.id, invoice.invoice_number,
       invoice.status, invoice.total, invoice.date, invoice.paid_amount, invoice.void_operation_id,
       invoice.voided_at, invoice.voided_by, invoice.void_reason,
       (select count(*) from public.journal_entries entry
         where entry.tenant_id = job.tenant_id
           and entry.source_module = 'sales_invoices'
           and entry.source_reference = invoice.invoice_number) as asientos
  from public.mechanic_jobs job
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
 where job.tenant_id = 'c4220000-0000-4000-8000-000000000001';
create temp view stock as
select inventory_qty::int as qty, (inventory_qty = stock_quantity) as calza
  from public.products where id = 'c4220000-0000-4000-8000-000000000401';

-- Mover un trabajo por su número; con `p_undo`, deshacer su último cambio.
create or replace function pg_temp.mover(
  p_number text, p_code text, p_key text, p_undo boolean default false
) returns jsonb language plpgsql as $$
declare v_job uuid; v_undo uuid;
begin
  select id into v_job from public.mechanic_jobs
   where tenant_id = 'c4220000-0000-4000-8000-000000000001' and job_number = p_number;
  if p_undo then
    select t.id into v_undo from public.mechanic_job_status_transitions t
     where t.job_id = v_job order by t.occurred_at desc, t.created_at desc limit 1;
  end if;
  return public.transition_mechanic_job_status_v2(
    v_job, (select id from st where code = p_code), p_key, null, null, v_undo);
end;
$$;
create or replace function pg_temp.estado(p_number text) returns text language sql as $$
  select trabajo || ' ' || coalesce(status || ' ' || asientos, 'sin factura')
    from factura where numero = p_number;
$$;

-- 3. En sombra no pasa nada nuevo.
select ok(not (pg_temp.mover('PG-S-6', 'ENTREGADO', 's:sombra') ? 'invoice'),
  'en sombra, entregar no factura');
select is(pg_temp.estado('PG-S-6'), 'ENTREGADO sin factura', 'y el trabajo queda entregado');

select is(public.job_accounting_gates_set_mode_v1('on'), 'on', 'se encienden las puertas');

-- 4. Entregar sin pasar por Terminado factura y confirma.
select public.register_mechanic_job_approval_v1(
  'c4220000-0000-4000-8000-000000000201', 'in_person', null, 's:si-201');
create temp table entrega on commit drop as
select pg_temp.mover('PG-S-1', 'ENTREGADO', 's:entregar-1') as respuesta;
select is((select respuesta -> 'invoice' ->> 'result' from entrega),
  'facturada', 'Entregado hace lo mismo que Terminado');
select ok((select respuesta -> 'job' = respuesta -> 'response_snapshot' -> 'job'
                  and respuesta -> 'job' = to_jsonb(job)
                  and job.invoice_id is not null and job.workflow_kind = 'service'
             from entrega, public.mechanic_jobs job
            where job.id = 'c4220000-0000-4000-8000-000000000201'),
  'la respuesta lleva el trabajo como quedó, con su factura');
select is(pg_temp.estado('PG-S-1'), 'ENTREGADO confirmed 1', 'con su factura confirmada y su asiento');
select is((select total::bigint || ' ' || (select qty from stock) from factura where numero = 'PG-S-1'),
  '24000 9', 'por lo instalado, y la cadena salió del stock');
select ok(not (pg_temp.mover('PG-S-1', 'ENTREGADO', 's:entregar-1') ? 'invoice'),
  'la misma llave no factura de nuevo');
select is((select count(*)::int || ' ' || (select qty from stock) from public.sales_invoices
            where tenant_id = 'c4220000-0000-4000-8000-000000000001'), '1 9',
  'sigue habiendo una factura y una cadena fuera');

-- «Deshacer» la entrega.
select pg_temp.mover('PG-S-1', 'EN_CURSO', 's:deshacer-1', true);
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'EN_CURSO draft 0 10',
  '«Deshacer» la entrega devuelve el borrador, el asiento y el stock');
select is(pg_temp.mover('PG-S-1', 'ENTREGADO', 's:entregar-1b') -> 'invoice' ->> 'result',
  'confirmada', 'entregar otra vez confirma ese borrador');

-- 5. Volver al taller reabre la factura sin pagos.
create temp table antes on commit drop as
select invoice_number, date from factura where numero = 'PG-S-1';
select is(pg_temp.mover('PG-S-1', 'EN_CURSO', 's:volver-1') -> 'invoice' ->> 'result',
  'reabierta', 'volver desde Entregado reabre la factura');
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'EN_CURSO draft 0 10',
  'queda en borrador, sin asiento y con la cadena de vuelta');
select is((select factura.invoice_number = antes.invoice_number from factura, antes
            where factura.numero = 'PG-S-1'), true, 'con su mismo número');
select is((select accounting_gate || ' ' || accounting_gate_action || ' ' || accounting_gate_mode
                  || ' ' || accounting_gate_result from ultimo),
  'volver reabrir on reabierta', 'el registro del cambio dice lo que pasó');
select is(public.mechanic_job_invoice_lock_internal(
    'c4220000-0000-4000-8000-000000000001',
    (select id from factura where numero = 'PG-S-1')), null,
  'y el formulario puede corregir sus líneas');

-- «Deshacer» la vuelta la repone con su fecha.
select is(pg_temp.mover('PG-S-1', 'ENTREGADO', 's:deshacer-volver-1', true) -> 'invoice' ->> 'result',
  'repuesta', '«Deshacer» la vuelta repone la factura');
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'ENTREGADO confirmed 1 9',
  'confirmada, con su asiento y la cadena fuera');
select is((select factura.date = antes.date from factura, antes where factura.numero = 'PG-S-1'),
  true, 'y con su fecha de antes');

-- Terminado a Contactar es avisarle al cliente: no vuelve al taller.
select pg_temp.mover('PG-S-1', 'FINALIZADO', 's:a-terminado-1');
select ok(not (pg_temp.mover('PG-S-1', 'CONTACTAR', 's:contactar-1') ? 'invoice'),
  'Contactar no toca la factura');
select is(pg_temp.estado('PG-S-1'), 'CONTACTAR confirmed 1', 'que sigue confirmada');
select is(pg_temp.mover('PG-S-1', 'FINALIZADO', 's:de-contactar-1') -> 'invoice' ->> 'result',
  'ya_confirmada', 'y al volver a Terminado ya estaba');

-- 6. Cancelar anula con su reverso, también sin permiso para anular facturas.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4220000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'c4220000-0000-4000-8000-000000000012', true);
select throws_ok($$ select public.void_sales_invoice(
    (select id from factura where numero = 'PG-S-1'), 'Prueba', 's:anular-sin-permiso') $$,
  '42501', 'No tienes permiso para descartar facturas.',
  'un mecánico no anula facturas en Ventas');
select is(pg_temp.mover('PG-S-1', 'CANCELADO', 's:cancelar-1') -> 'invoice' ->> 'result',
  'anulada', 'pero cancelar el trabajo anula la suya');
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'CANCELADO cancelled 0 10',
  'sin asiento y con la cadena de vuelta en el stock');
select is((select void_reason || ' ' || (voided_by = 'c4220000-0000-4000-8000-000000000012')::text
             from factura where numero = 'PG-S-1'), 'Trabajo cancelado true',
  'la factura dice por qué y quién');
select is((select operation.source_channel || ' ' || operation.outcome || ' '
                  || (operation.context ->> 'job_id' = 'c4220000-0000-4000-8000-000000000201')::text
             from public.inventory_accounting_operations operation
             join factura on factura.void_operation_id = operation.id
            where factura.numero = 'PG-S-1'), 'mechanic_job_cancel completed true',
  'con su huella completa, a nombre del trabajo');

-- «Deshacer» el cancelado.
select is(pg_temp.mover('PG-S-1', 'FINALIZADO', 's:deshacer-cancelar-1', true) -> 'invoice' ->> 'result',
  'repuesta', '«Deshacer» el cancelado repone la factura');
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'FINALIZADO confirmed 1 9',
  'confirmada otra vez, con su asiento y su stock');
select is((select factura.date = antes.date and factura.voided_at is null
                  and factura.void_operation_id is null and factura.void_reason is null
             from factura, antes where factura.numero = 'PG-S-1'), true,
  'con su fecha y sin rastro de anulada');

-- Ventas sigue sin anular la factura de un trabajo.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c4220000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c4220000-0000-4000-8000-000000000011', true);
select throws_ok($$ select public.void_sales_invoice(
    (select id from factura where numero = 'PG-S-1'), 'Prueba', 's:anular-de-trabajo') $$,
  '23514', 'Esta factura pertenece a un trabajo de taller. Administra la anulación desde el trabajo para no separar sus datos.',
  'Ventas no anula la factura de un trabajo vivo');

-- 7. Cancelar y retomar: la factura vuelve como borrador y se confirma al terminar.
select pg_temp.mover('PG-S-1', 'CANCELADO', 's:cancelar-1b');
select is(pg_temp.mover('PG-S-1', 'PRESUPUESTO', 's:retomar-1') -> 'invoice' ->> 'result',
  'recuperada', 'salir de Cancelado recupera la factura');
select is(pg_temp.estado('PG-S-1') || ' ' || (select qty from stock), 'PRESUPUESTO draft 0 10',
  'en borrador, sin asiento');
select is(pg_temp.mover('PG-S-1', 'FINALIZADO', 's:terminar-1b') -> 'invoice' ->> 'result',
  'confirmada', 'y el próximo Terminado la confirma');
select is((select count(*)::int || ' ' || (select qty from stock) from public.sales_invoices
            where tenant_id = 'c4220000-0000-4000-8000-000000000001'), '1 9',
  'con todo eso el trabajo tuvo una sola factura');

-- 8. Entregado sin la aprobación; la aprobación que llega después factura.
select is(pg_temp.mover('PG-S-2', 'ENTREGADO', 's:entregar-2') -> 'invoice' ->> 'result',
  'sin_si', 'sin la aprobación no se factura');
select is(public.register_mechanic_job_approval_v1(
    'c4220000-0000-4000-8000-000000000202', 'phone', null, 's:si-202') -> 'invoice' ->> 'result',
  'facturada', 'la aprobación con el trabajo entregado la deja en ese momento');
select is(pg_temp.estado('PG-S-2'), 'ENTREGADO confirmed 1', 'confirmada');

-- 9. Retiro sin servicio: lo que se entrega no se cobra.
select public.create_billable_invoice_from_mechanic_job('c4220000-0000-4000-8000-000000000203');
select pg_temp.mover('PG-S-3', 'RETIRO_SIN_SERVICIO', 's:sin-servicio-3');
select ok(not (pg_temp.mover('PG-S-3', 'ENTREGADO', 's:entregar-3') ? 'invoice'),
  'entregar un retiro sin servicio no factura');
select is((select asientos::int from factura where numero = 'PG-S-3'), 0,
  'y su borrador no pasa a la contabilidad');

-- 10. Con pagos no se toca nada.
select pg_temp.mover('PG-S-4', 'FINALIZADO', 's:terminar-4');
insert into public.sales_payments (id, tenant_id, invoice_id, payment_method_id, amount, idempotency_key, date)
select 'c4220000-0000-4000-8000-000000000501', 'c4220000-0000-4000-8000-000000000001',
       factura.id, method.id, 5000, 's:abono-4', now()
  from factura, lateral (
    select id from public.payment_methods
     where tenant_id = 'c4220000-0000-4000-8000-000000000001' and is_active order by sort_order limit 1) method
 where factura.numero = 'PG-S-4';
select is((select paid_amount::bigint || ' ' || (select qty from stock) from factura where numero = 'PG-S-4'),
  '5000 8', 'un trabajo terminado con un abono');
select is(pg_temp.mover('PG-S-4', 'EN_CURSO', 's:volver-4') -> 'invoice' ->> 'result',
  'con_pagos', 'al volver, el registro dice que tiene pagos');
select is(pg_temp.estado('PG-S-4') || ' ' || (select paid_amount::bigint || ' ' || (select qty from stock)
             from factura where numero = 'PG-S-4'), 'EN_CURSO confirmed 1 5000 8',
  'y la factura, el pago y el stock siguen iguales');
select is(pg_temp.mover('PG-S-4', 'CANCELADO', 's:cancelar-4') -> 'invoice' ->> 'result',
  'con_pagos', 'cancelar tampoco la toca');
select is((select count(*)::int from public.sales_payments
            where invoice_id = (select id from factura where numero = 'PG-S-4')
              and deleted_at is null), 1, 'su pago sigue vivo');

-- 11. Un borrador que se cancela y se retoma.
select public.create_billable_invoice_from_mechanic_job('c4220000-0000-4000-8000-000000000205');
select is(pg_temp.mover('PG-S-5', 'CANCELADO', 's:cancelar-5') -> 'invoice' ->> 'result',
  'descartada', 'cancelar descarta el borrador');
select is(pg_temp.mover('PG-S-5', 'EN_CURSO', 's:deshacer-5', true) -> 'invoice' ->> 'result',
  'recuperada', '«Deshacer» lo recupera');
select is(pg_temp.estado('PG-S-5'), 'EN_CURSO draft 0', 'como borrador');

-- 12. Una anulación que no se puede hacer no frena el cancelado: queda dicha.
select pg_temp.mover('PG-S-5', 'FINALIZADO', 's:terminar-5');
delete from public.journal_entries
 where tenant_id = 'c4220000-0000-4000-8000-000000000001'
   and source_module = 'sales_invoices'
   and source_reference = (select invoice_number from factura where numero = 'PG-S-5');
select is(pg_temp.mover('PG-S-5', 'CANCELADO', 's:cancelar-5b') -> 'invoice' ->> 'result',
  'error', 'una factura sin su asiento no se anula');
select is(pg_temp.estado('PG-S-5'), 'CANCELADO confirmed 0', 'el trabajo se canceló igual');
select ok((select accounting_gate_error like '%asiento contable verificable%' from ultimo),
  'y el registro dice por qué');

-- 13. Una garantía cubierta lleva su documento interno con su propio disparador:
-- la puerta no lo hace dos veces, y deshacer un cancelado también lo repone.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind,
  status, status_id, priority, client_request, created_by
) values (
  'c4220000-0000-4000-8000-000000000207', 'c4220000-0000-4000-8000-000000000001', 'PG-S-7',
  'c4220000-0000-4000-8000-000000000101', 'c4220000-0000-4000-8000-000000000301',
  'warranty', 'warranty', 'bike', 'EN_CURSO', (select id from st where code = 'EN_CURSO'),
  'NORMAL', 'Vuelve la cadena', 'c4220000-0000-4000-8000-000000000011');
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key) values
  ('c4220000-0000-4000-8000-000000000001', 'c4220000-0000-4000-8000-000000000207',
   'c4220000-0000-4000-8000-000000000401', 'Cadena 8 velocidades', 'product', 1, 15000, 15000, 'none');
select public.register_mechanic_job_warranty_claim(
  'c4220000-0000-4000-8000-000000000207', 'c4220000-0000-4000-8000-000000000202', 's:garantia-7');
select public.decide_mechanic_job_warranty_claim(
  'c4220000-0000-4000-8000-000000000207', 'covered', null, 's:cubierta-7');
create temp table garantia on commit drop as select qty from stock;
select is(pg_temp.mover('PG-S-7', 'FINALIZADO', 's:terminar-7') -> 'invoice' ->> 'result',
  'ya_confirmada', 'la garantía cubierta confirma la suya al terminar');
select is((select status || ' ' || total::bigint || ' ' || (select garantia.qty - stock.qty from garantia, stock)
             from factura where numero = 'PG-S-7'), 'confirmed 0 1', 'en $0 y con su pieza fuera una vez');
select ok(not (pg_temp.mover('PG-S-7', 'EN_CURSO', 's:volver-7') ? 'invoice'),
  'al volver la reabre su disparador');
select is((select status || ' ' || (select garantia.qty - stock.qty from garantia, stock)
             from factura where numero = 'PG-S-7'), 'draft 0', 'y su pieza vuelve');
select pg_temp.mover('PG-S-7', 'ENTREGADO', 's:entregar-7');
select pg_temp.mover('PG-S-7', 'CANCELADO', 's:cancelar-7');
select is((select status || ' ' || (select garantia.qty - stock.qty from garantia, stock)
             from factura where numero = 'PG-S-7'), 'cancelled 0', 'cancelarla la anula');
select pg_temp.mover('PG-S-7', 'ENTREGADO', 's:deshacer-7', true);
select is((select status || ' ' || (select garantia.qty - stock.qty from garantia, stock)
             from factura where numero = 'PG-S-7'), 'confirmed 1', 'y «Deshacer» la repone');

-- 14. El libro cuadra y el stock también.
select is((select coalesce(sum(line.debit_amount), 0) = coalesce(sum(line.credit_amount), 0)
             from public.journal_entries entry
             join public.journal_lines line on line.entry_id = entry.id
            where entry.tenant_id = 'c4220000-0000-4000-8000-000000000001')
          and (select calza from stock), true, 'el libro y el stock cuadran');

select * from finish();
rollback;
