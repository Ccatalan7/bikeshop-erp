-- B3.1 del plan del ciclo del trabajo: el estado de aprobación de cada línea
-- y lo que el cliente no aceptó. Datos sintéticos, con rollback.
begin;
select plan(31);

select has_table('public', 'mechanic_job_declined_items', 'lo que no aceptó es un hecho propio');
select ok((select relrowsecurity from pg_class where oid = 'public.mechanic_job_declined_items'::regclass),
          'se lee por taller');
select ok(not has_table_privilege('authenticated', 'public.mechanic_job_declined_items', 'INSERT'),
          'sólo se escribe por su comando');
select ok(has_function_privilege('authenticated', 'public.decline_mechanic_job_line_v1(uuid,text,text,text)', 'EXECUTE')
          and not has_function_privilege('authenticated',
            'public.decline_mechanic_job_line_internal(uuid,text,text,text,uuid,text)', 'EXECUTE'),
          'el ERP lo registra por su comando; el interno no se llama desde afuera');
select is((select prosecdef from pg_proc where oid = 'public.mechanic_job_line_approvals_v1(uuid)'::regprocedure),
          false, 'la lectura lee como quien llama');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b3100000-0000-4000-8000-000000000001', 'Líneas aprobadas', 'lineas@example.invalid', 'America/Santiago'),
  ('b3100000-0000-4000-8000-000000000002', 'Otro taller', 'otro-b31@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b3100000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'lineas@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b3100000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro-b31@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b3100000-0000-4000-8000-000000000011', 'b3100000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b3100000-0000-4000-8000-000000000011', 'b3100000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b3100000-0000-4000-8000-000000000012', 'b3100000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b3100000-0000-4000-8000-000000000101', 'b3100000-0000-4000-8000-000000000001', 'Camila Prueba', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b3100000-0000-4000-8000-000000000301', 'b3100000-0000-4000-8000-000000000001',
   'b3100000-0000-4000-8000-000000000101', 'Oxford', 'Merak');

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  ('b3100000-0000-4000-8000-000000000201', 'b3100000-0000-4000-8000-000000000001', 'PG-B31-1',
   'b3100000-0000-4000-8000-000000000101', 'b3100000-0000-4000-8000-000000000301',
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3100000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Mantención', 0, 'b3100000-0000-4000-8000-000000000011'),
  ('b3100000-0000-4000-8000-000000000202', 'b3100000-0000-4000-8000-000000000001', 'PG-B31-2',
   'b3100000-0000-4000-8000-000000000101', 'b3100000-0000-4000-8000-000000000301',
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3100000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Frenos', 0, 'b3100000-0000-4000-8000-000000000011');

-- El presupuesto: cadena y pastillas.
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values
  ('b3100000-0000-4000-8000-000000000501', 'b3100000-0000-4000-8000-000000000001',
   'b3100000-0000-4000-8000-000000000201', 'Cadena KMC 8v', 'product', 1, 16000, 16000, 'none'),
  ('b3100000-0000-4000-8000-000000000502', 'b3100000-0000-4000-8000-000000000001',
   'b3100000-0000-4000-8000-000000000201', 'Pastillas freno disco', 'product', 1, 12000, 12000, 'none');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3100000-0000-4000-8000-000000000011', true);

select is((select string_agg(state, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')),
          'none,none', 'sin aprobación, ninguna línea dice nada');

-- El sí en el mesón guarda la foto de las dos líneas.
select public.register_mechanic_job_approval_v1(
  'b3100000-0000-4000-8000-000000000201', 'in_person', null, 'b31-meson');

select is((select string_agg(state || ':' || basis, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')),
          'approved:snapshot,approved:snapshot', 'las dos líneas quedan aprobadas por la foto');
select is((select approved_total_price from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')
            where item_id = 'b3100000-0000-4000-8000-000000000501'),
          16000::numeric, 'cada línea trae lo que se aprobó');

-- Después de aprobar: el eje quebrado, dos pastillas y sin cadena.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3100000-0000-4000-8000-000000000503', 'b3100000-0000-4000-8000-000000000001',
  'b3100000-0000-4000-8000-000000000201', 'Eje trasero', 'product', 1, 12000, 12000, 'none');
update public.mechanic_job_items set quantity = 2
 where id = 'b3100000-0000-4000-8000-000000000502';
delete from public.mechanic_job_items
 where id = 'b3100000-0000-4000-8000-000000000501';
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3100000-0000-4000-8000-000000000011', true);

create temp table estados as
select * from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201');
select is((select state from estados where item_id = 'b3100000-0000-4000-8000-000000000503'),
          'pending', 'una línea nueva después del sí queda por aprobar');
select is((select state || ':' || approved_quantity::int from estados
            where item_id = 'b3100000-0000-4000-8000-000000000502'),
          'changed:1', 'una línea con otra cantidad cambió, y dice la aprobada');
select is((select state || ':' || product_name from estados
            where item_id = 'b3100000-0000-4000-8000-000000000501'),
          'removed:Cadena KMC 8v', 'lo aprobado que se quitó sale como quitado');
select is((select total_cost from public.mechanic_jobs where id = 'b3100000-0000-4000-8000-000000000201'),
          36000::numeric, 'el total de hoy: dos pastillas y el eje');

-- Camila no acepta el eje.
create temp table declinado as
select public.decline_mechanic_job_line_v1(
  'b3100000-0000-4000-8000-000000000503',
  (select updated_at::text from public.mechanic_job_items where id = 'b3100000-0000-4000-8000-000000000503'),
  'Lo cambia después', 'b31-no-eje') as r;

select is((select r->>'duplicate' from declinado), 'false', 'registra que no aceptó');
select ok(not exists (select 1 from public.mechanic_job_items where id = 'b3100000-0000-4000-8000-000000000503'),
          'la línea sale del trabajo: no se cobra');
select is((select (r->>'job_total')::numeric from declinado), 24000::numeric,
          'el total baja con los mismos disparadores del guardado');
select is((select bike_id from public.mechanic_job_declined_items where operation_key = 'b31-no-eje'),
          'b3100000-0000-4000-8000-000000000301'::uuid, 'queda con su bici, como recomendada');
select is((select approval_id from public.mechanic_job_declined_items where operation_key = 'b31-no-eje'),
          (select id from public.mechanic_job_approvals where operation_key = 'b31-meson'),
          'dice qué aprobación estaba vigente');
select is((select state || ':' || coalesce(note, '') from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')
            where item_id = 'b3100000-0000-4000-8000-000000000503'),
          'declined:Lo cambia después', 'la lectura lo trae como no aceptado, con su nota');
select ok(exists (select 1 from public.mechanic_job_timeline
                  where job_id = 'b3100000-0000-4000-8000-000000000201'
                    and event_type = 'line_declined'
                    and description = 'No aceptó · Eje trasero · $12.000 · Lo cambia después'),
          'el historial lo dice con el monto');
select is((public.decline_mechanic_job_line_v1(
            'b3100000-0000-4000-8000-000000000503', null, null, 'b31-no-eje'))->>'duplicate',
          'true', 'la misma operación no se registra dos veces');
select throws_ok(
  $$select public.decline_mechanic_job_line_v1('b3100000-0000-4000-8000-000000000502',
      '2000-01-01T00:00:00Z', null, 'b31-viejo')$$,
  '40001', null, 'si la línea cambió desde que se vio, no se toca');

-- Se marcó por error: vuelve al trabajo con su mismo id.
create temp table devuelto as
select public.restore_mechanic_job_declined_line_v1(
  (select id from public.mechanic_job_declined_items where operation_key = 'b31-no-eje'),
  'b31-vuelve') as r;
select is((select (r->>'item_id')::uuid from devuelto), 'b3100000-0000-4000-8000-000000000503'::uuid,
          'vuelve con su mismo id');
select is((select total_cost from public.mechanic_jobs where id = 'b3100000-0000-4000-8000-000000000201'),
          36000::numeric, 'y el total vuelve a contarla');
select is((select state from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')
            where item_id = 'b3100000-0000-4000-8000-000000000503'),
          'pending', 'de vuelta, queda por aprobar como antes');
select ok(exists (select 1 from public.mechanic_job_timeline
                  where job_id = 'b3100000-0000-4000-8000-000000000201'
                    and event_type = 'line_restored'),
          'el historial anota que volvió');
select is((public.restore_mechanic_job_declined_line_v1(
            (select id from public.mechanic_job_declined_items where operation_key = 'b31-no-eje'),
            'b31-vuelve'))->>'duplicate',
          'true', 'devolverla dos veces con la misma llave no hace nada');
select throws_ok(
  $$select public.restore_mechanic_job_declined_line_v1(
      (select id from public.mechanic_job_declined_items where operation_key = 'b31-no-eje'), 'b31-otra')$$,
  'P0001', null, 'con otra llave, dice que ya volvió');

-- Una aprobación rellenada desde el historial no tiene foto: manda la hora.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key, created_at)
values
  ('b3100000-0000-4000-8000-000000000511', 'b3100000-0000-4000-8000-000000000001',
   'b3100000-0000-4000-8000-000000000202', 'Purga de frenos', 'service', 1, 15000, 15000, 'none',
   now() - interval '2 hours'),
  ('b3100000-0000-4000-8000-000000000512', 'b3100000-0000-4000-8000-000000000001',
   'b3100000-0000-4000-8000-000000000202', 'Disco 160', 'product', 1, 9000, 9000, 'none',
   now());
insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
  approved_at, operation_key
) values (
  'b3100000-0000-4000-8000-000000000001', 'b3100000-0000-4000-8000-000000000202',
  'quote', 'whatsapp_button', 15000, '{}'::jsonb, '{"backfill": true}'::jsonb,
  now() - interval '1 hour', 'backfill:b31-boton'
);
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3100000-0000-4000-8000-000000000011', true);
select is((select string_agg(product_name || ':' || state || ':' || basis, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000202')),
          'Disco 160:pending:time,Purga de frenos:approved:time',
          'sin foto, lo creado antes del sí queda aprobado y lo de después por aprobar');

-- Otro taller no lee ni toca.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3100000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b3100000-0000-4000-8000-000000000012', true);
select is((select count(*)::int from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')),
          0, 'otro taller no lee las líneas');
select throws_ok(
  $$select public.decline_mechanic_job_line_v1('b3100000-0000-4000-8000-000000000502', null, null, 'b31-ajeno')$$,
  '42501', null, 'otro taller no saca una línea ajena');

-- Sin sesión, tampoco.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::int from public.mechanic_job_line_approvals_v1('b3100000-0000-4000-8000-000000000201')),
          0, 'sin sesión no se lee');

select * from finish();
rollback;
