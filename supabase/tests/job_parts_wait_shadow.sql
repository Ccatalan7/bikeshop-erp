-- B6.4 en sombra (20261207210000): la pausa y la vuelta por repuesto. Sólo
-- anota cuándo un trabajo se pausaría por un repuesto sin stock y cuándo
-- volvería a la fila; ningún estado se mueve. Datos sintéticos, con rollback.
begin;
select plan(27);

-- Las reglas de B3.4, con un solo dueño.
select ok(public.product_counts_job_stock(true, false, false, 'product'),
  'un repuesto con stock propio cuenta');
select ok(not public.product_counts_job_stock(true, true, false, 'product')
          and not public.product_counts_job_stock(false, false, false, 'product')
          and not public.product_counts_job_stock(true, false, true, 'product'),
  'un servicio, algo sin seguimiento o un set, no');
select ok(public.mechanic_job_holds_parts(null, null, 'recepcion', 'service', null, false),
  'un servicio aparta desde que entra');
select ok(not coalesce(public.mechanic_job_holds_parts(null, null, 'recepcion', 'quotation', 'pending', false), false),
  'un presupuesto en recepción sin el sí no aparta');
select ok(public.mechanic_job_holds_parts(null, null, 'recepcion', 'quotation', 'pending', true),
  'con el sí, aparta');
select ok(not public.mechanic_job_holds_parts(null, 'b6400000-0000-4000-8000-000000000999', 'taller', 'service', null, false),
  'con factura ya no aparta');
select is((select prosecdef from pg_proc where oid = 'public.mechanic_job_line_stock_v1(uuid)'::regprocedure),
  false, 'la lectura de B3.4 sigue leyendo como quien llama');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b6400000-0000-4000-8000-000000000001', 'Repuestos', 'repuestos@example.invalid', 'America/Santiago'),
  ('b6400000-0000-4000-8000-000000000002', 'Otro', 'otro-b64@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b6400000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'repuestos@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b6400000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro-b64@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b6400000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
   'mecanico-b64@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (
  'b6400000-0000-4000-8000-000000000011', 'b6400000-0000-4000-8000-000000000012',
  'b6400000-0000-4000-8000-000000000013');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b6400000-0000-4000-8000-000000000011', 'b6400000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b6400000-0000-4000-8000-000000000012', 'b6400000-0000-4000-8000-000000000002', 'admin', '{}', true),
  ('b6400000-0000-4000-8000-000000000013', 'b6400000-0000-4000-8000-000000000001', 'mechanic', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b6400000-0000-4000-8000-000000000101', 'b6400000-0000-4000-8000-000000000001', 'Cliente Repuestos', true);
insert into public.products (
  id, tenant_id, name, sku, inventory_qty, stock_quantity, min_stock_level,
  track_stock, is_service, purchase_treatment, is_active
) values
  ('b6400000-0000-4000-8000-000000000401', 'b6400000-0000-4000-8000-000000000001',
   'Neumático 26x2.5', 'B64-NEU', 0, 0, 1, true, false, 'inventory', true),
  ('b6400000-0000-4000-8000-000000000402', 'b6400000-0000-4000-8000-000000000001',
   'Cadena 8v', 'B64-CAD', 5, 5, 1, true, false, 'inventory', true),
  ('b6400000-0000-4000-8000-000000000403', 'b6400000-0000-4000-8000-000000000001',
   'Eje trasero', 'B64-EJE', 0, 0, 1, true, false, 'inventory', true);

create temp table st as
select code, id from public.job_statuses
 where tenant_id = 'b6400000-0000-4000-8000-000000000001';

-- J1: un servicio en recepción, con un neumático que no hay y una cadena
-- que sí. J2: un presupuesto pendiente en recepción con el neumático. J3: un
-- servicio en curso con un eje que no hay.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  ('b6400000-0000-4000-8000-000000000201', 'b6400000-0000-4000-8000-000000000001', 'PG-B64-1',
   'b6400000-0000-4000-8000-000000000101', 'service', null, null,
   'PENDIENTE', (select id from st where code = 'PENDIENTE'),
   'NORMAL', 'Neumático', 0, 'b6400000-0000-4000-8000-000000000011'),
  ('b6400000-0000-4000-8000-000000000202', 'b6400000-0000-4000-8000-000000000001', 'PG-B64-2',
   'b6400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from st where code = 'PENDIENTE'),
   'NORMAL', 'Presupuesto', 0, 'b6400000-0000-4000-8000-000000000011'),
  ('b6400000-0000-4000-8000-000000000203', 'b6400000-0000-4000-8000-000000000001', 'PG-B64-3',
   'b6400000-0000-4000-8000-000000000101', 'service', null, null,
   'EN_CURSO', (select id from st where code = 'EN_CURSO'),
   'NORMAL', 'Eje', 0, 'b6400000-0000-4000-8000-000000000011');

insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
values
  ('b6400000-0000-4000-8000-000000000501', 'b6400000-0000-4000-8000-000000000001',
   'b6400000-0000-4000-8000-000000000201', 'b6400000-0000-4000-8000-000000000401',
   'Neumático 26x2.5', 'product', 1, 25000, 25000, 'none'),
  ('b6400000-0000-4000-8000-000000000502', 'b6400000-0000-4000-8000-000000000001',
   'b6400000-0000-4000-8000-000000000201', 'b6400000-0000-4000-8000-000000000402',
   'Cadena 8v', 'product', 1, 16000, 16000, 'none'),
  ('b6400000-0000-4000-8000-000000000503', 'b6400000-0000-4000-8000-000000000001',
   'b6400000-0000-4000-8000-000000000201', null,
   'Instalación', 'service', 1, 5000, 5000, 'none'),
  ('b6400000-0000-4000-8000-000000000511', 'b6400000-0000-4000-8000-000000000001',
   'b6400000-0000-4000-8000-000000000202', 'b6400000-0000-4000-8000-000000000401',
   'Neumático 26x2.5', 'product', 1, 25000, 25000, 'none'),
  ('b6400000-0000-4000-8000-000000000521', 'b6400000-0000-4000-8000-000000000001',
   'b6400000-0000-4000-8000-000000000203', 'b6400000-0000-4000-8000-000000000403',
   'Eje trasero', 'product', 1, 12000, 12000, 'none');

create temporary view espera as
select job.job_number, wait.opened_by, wait.status_at_open, wait.missing, wait.closed_by,
       wait.status_at_close, wait.mode, wait.closed_at
  from public.mechanic_job_parts_waits wait
  join public.mechanic_jobs job on job.id = wait.job_id and job.tenant_id = wait.tenant_id
 where wait.tenant_id = 'b6400000-0000-4000-8000-000000000001';

select is((select opened_by || ':' || status_at_open || ':' || mode from espera where job_number = 'PG-B64-1'),
  'lines:PENDIENTE:shadow', 'un servicio con un repuesto sin stock se pausaría al anotar sus líneas');
select is((select missing from espera where job_number = 'PG-B64-1'),
  '[{"product_id": "b6400000-0000-4000-8000-000000000401", "quantity": 1, "on_hand": 0}]'::jsonb,
  'falta sólo el neumático: la cadena está y el servicio no cuenta');
select is((select count(*)::int from espera where job_number = 'PG-B64-2'), 0,
  'un presupuesto pendiente en recepción todavía no aparta: no se pausaría');
select is((select count(*)::int from espera where closed_at is null), 2, 'dos esperas abiertas: J1 y J3');

-- El sí del presupuesto: ahora aparta y le falta el neumático.
insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence, approved_at, operation_key
) values (
  'b6400000-0000-4000-8000-000000000001', 'b6400000-0000-4000-8000-000000000202',
  'quote', 'in_person', 25000, '{}'::jsonb, '{}'::jsonb, now(), 'b64:si'
);
select is((select opened_by from espera where job_number = 'PG-B64-2'), 'approval',
  'con el sí se pausaría por el neumático');

-- Llega la compra: hay dos neumáticos.
update public.products set stock_quantity = 2
 where id = 'b6400000-0000-4000-8000-000000000401';
select is((select string_agg(job_number || ':' || closed_by || ':' || status_at_close, ',' order by job_number)
             from espera where closed_at is not null),
  'PG-B64-1:stock:PENDIENTE,PG-B64-2:stock:PENDIENTE',
  'al llegar el stock, los dos volverían a la fila');
select is((select count(*)::int from espera where job_number = 'PG-B64-3' and closed_at is null), 1,
  'el eje sigue faltando');

-- Se vende uno en el mesón y J1 pide dos: se pausaría otra vez.
update public.mechanic_job_items set quantity = 2
 where id = 'b6400000-0000-4000-8000-000000000501';
select is((select count(*)::int from espera where job_number = 'PG-B64-1'), 1,
  'con dos neumáticos todavía alcanza');
update public.products set stock_quantity = 1
 where id = 'b6400000-0000-4000-8000-000000000401';
select is((select opened_by || ':' || ((missing -> 0 ->> 'quantity')::numeric)::int || ':'
                    || ((missing -> 0 ->> 'on_hand')::numeric)::int
             from espera where job_number = 'PG-B64-1' and closed_at is null),
  'stock:2:1', 'si el stock baja y ya no alcanza, se anota otra espera, abierta por el stock');

-- Sacar la línea que falta cierra la espera por las líneas.
delete from public.mechanic_job_items where id = 'b6400000-0000-4000-8000-000000000521';
select is((select closed_by from espera where job_number = 'PG-B64-3'), 'lines',
  'sin el eje, la espera se cierra por las líneas');

-- Cancelar: el trabajo deja de apartar.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6400000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b6400000-0000-4000-8000-000000000011', true);
select public.transition_mechanic_job_status('b6400000-0000-4000-8000-000000000201',
  (select id from st where code = 'CANCELADO'), 'b64:cancelar');
select is((select closed_by || ':' || status_at_close from espera
            where job_number = 'PG-B64-1' and closed_at is not null and opened_by = 'stock'),
  'not_holding:CANCELADO', 'al cancelar, la espera se cierra porque el trabajo ya no aparta');

reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
update public.products set stock_quantity = 0
 where id = 'b6400000-0000-4000-8000-000000000401';
select is((select count(*)::int from espera where job_number = 'PG-B64-2' and closed_at is null), 1,
  'sin stock otra vez, J2 vuelve a esperar');

-- La restauración de un respaldo no se mira: el stock vuelve sin cerrar nada.
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set stock_quantity = 3
 where id = 'b6400000-0000-4000-8000-000000000401';
select set_config('app.skip_stock_adjustment_trigger', '', true);
select is((select count(*)::int from espera where job_number = 'PG-B64-2' and closed_at is null), 1,
  'dentro de una restauración no se cierra ni se abre nada');

-- Un cambio de estado repuesto con su hora vieja tampoco se mira.
insert into public.mechanic_job_status_transitions (tenant_id, job_id, to_status_id, to_status, occurred_at)
values ('b6400000-0000-4000-8000-000000000001', 'b6400000-0000-4000-8000-000000000202',
        (select id from st where code = 'EN_CURSO'), 'EN_CURSO', now() - interval '30 days');
select is((select count(*)::int from espera where job_number = 'PG-B64-2' and closed_at is null), 1,
  'una fila vieja no se mira: la espera sigue abierta aunque el stock ya alcance');

-- El interruptor: lo cambia quien edita la configuración.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6400000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b6400000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is(public.job_parts_wait_mode_v1(), 'shadow', 'sin fila, parte en sombra');
select is((select count(*)::int from public.mechanic_job_parts_waits), 5,
  'el taller lee sus cinco esperas');
reset role;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6400000-0000-4000-8000-000000000013"}', true);
select set_config('request.jwt.claim.sub', 'b6400000-0000-4000-8000-000000000013', true);
set local role authenticated;
select throws_ok($$select public.job_parts_wait_set_mode_v1('off')$$, '42501', null,
  'un mecánico no lo cambia');
reset role;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6400000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b6400000-0000-4000-8000-000000000012', true);
set local role authenticated;
select is((select count(*)::int from public.mechanic_job_parts_waits), 0,
  'otro taller no lee nada');
reset role;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6400000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b6400000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is(public.job_parts_wait_set_mode_v1('off'), 'off', 'el dueño lo apaga');
reset role;
update public.products set stock_quantity = 5
 where id = 'b6400000-0000-4000-8000-000000000401';
select is((select count(*)::int from espera where job_number = 'PG-B64-2' and closed_at is null), 1,
  'apagado, no anota nada');

select * from finish();
rollback;
