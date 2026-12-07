-- B1.3 del plan del ciclo del trabajo: aprobar deja de congelar. Lo aprobado
-- se sigue editando y la aprobación guarda su foto; lo rechazado o vencido se
-- reabre con motivo. Registrar el sí deja el presupuesto aprobado para
-- facturar, y deshacer la última aprobación lo devuelve a pendiente.
-- Datos sintéticos, con rollback.
begin;
select plan(13);

select ok(not has_function_privilege('authenticated',
            'public.mechanic_job_approval_open_gate_internal(uuid,text)', 'EXECUTE'),
          'abrir la puerta de facturar es sólo de la base');
select ok(not has_function_privilege('authenticated',
            'public.mechanic_job_approval_close_gate_internal(uuid,text)', 'EXECUTE'),
          'cerrarla también');

insert into public.tenants (id, shop_name, owner_email, timezone)
values ('c1300000-0000-4000-8000-000000000001', 'Sin congelar', 'congelar@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'c1300000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
  'congelar@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()
);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'c1300000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values ('c1300000-0000-4000-8000-000000000011', 'c1300000-0000-4000-8000-000000000001',
        'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active)
values ('c1300000-0000-4000-8000-000000000101', 'c1300000-0000-4000-8000-000000000001', 'Cliente Congelar', true);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, quotation_status,
  quotation_valid_until, status, priority, client_request, created_by
) values
  ('c1300000-0000-4000-8000-000000000201', 'c1300000-0000-4000-8000-000000000001', 'PG-B13-1',
   'c1300000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Mantención', 'c1300000-0000-4000-8000-000000000011'),
  ('c1300000-0000-4000-8000-000000000202', 'c1300000-0000-4000-8000-000000000001', 'PG-B13-2',
   'c1300000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Frenos', 'c1300000-0000-4000-8000-000000000011'),
  ('c1300000-0000-4000-8000-000000000203', 'c1300000-0000-4000-8000-000000000001', 'PG-B13-3',
   'c1300000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Sin líneas', 'c1300000-0000-4000-8000-000000000011'),
  ('c1300000-0000-4000-8000-000000000204', 'c1300000-0000-4000-8000-000000000001', 'PG-B13-4',
   'c1300000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', 'NORMAL', 'Vencido', 'c1300000-0000-4000-8000-000000000011');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values
  ('c1300000-0000-4000-8000-000000000001', 'c1300000-0000-4000-8000-000000000201',
   'Mantención', 'service', 1, 40000, 40000, 'none'),
  ('c1300000-0000-4000-8000-000000000001', 'c1300000-0000-4000-8000-000000000202',
   'Frenos', 'service', 1, 25000, 25000, 'none'),
  ('c1300000-0000-4000-8000-000000000001', 'c1300000-0000-4000-8000-000000000204',
   'Revisión', 'service', 1, 10000, 10000, 'none');
-- El presupuesto vencido: su plazo ya pasó.
update public.mechanic_jobs set quotation_valid_until = now() - interval '1 day'
 where id = 'c1300000-0000-4000-8000-000000000204';

-- El coworker registra el sí en el mesón.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c1300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c1300000-0000-4000-8000-000000000011', true);
select public.register_mechanic_job_approval_v1(
  'c1300000-0000-4000-8000-000000000201', 'in_person', null, 'b13-meson');
select is((select quotation_status || ':' || approved_by_customer::text
             from public.mechanic_jobs where id = 'c1300000-0000-4000-8000-000000000201'),
          'approved:true', 'registrar el sí deja el presupuesto aprobado para facturar');
select is((select string_agg(channel, ',') from public.mechanic_job_approvals
            where job_id = 'c1300000-0000-4000-8000-000000000201'),
          'in_person', 'con una sola aprobación: la cotización no anota otra «En el ERP»');

-- Lo aprobado se sigue editando.
select lives_ok(
  $$insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
      unit_price, total_price, location_key)
    values ('c1300000-0000-4000-8000-000000000001', 'c1300000-0000-4000-8000-000000000201',
      'Cadena', 'service', 1, 16000, 16000, 'none')$$,
  'un presupuesto aprobado acepta una línea nueva');
select lives_ok(
  $$update public.mechanic_jobs set diagnosis = 'Cadena estirada'
     where id = 'c1300000-0000-4000-8000-000000000201'$$,
  'y su diagnóstico se sigue escribiendo');
select is((select difference from public.mechanic_job_approval_states_v1(
             array['c1300000-0000-4000-8000-000000000201'::uuid])),
          16000::numeric, 'la diferencia con lo aprobado queda a la vista');

-- Deshacer la única aprobación vigente lo devuelve a pendiente.
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals where operation_key = 'b13-meson'),
  'Era de otro trabajo');
select is((select quotation_status from public.mechanic_jobs
            where id = 'c1300000-0000-4000-8000-000000000201'),
          'pending', 'deshacer la única aprobación devuelve el presupuesto a pendiente');
select is((select reason from public.mechanic_job_mode_events
            where job_id = 'c1300000-0000-4000-8000-000000000201'
              and event_type = 'quotation_status_changed'
            order by occurred_at desc, id desc limit 1),
          'Aprobación deshecha · Era de otro trabajo', 'con el motivo en el historial del presupuesto');

-- Lo rechazado sigue pidiendo reabrir.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select public.transition_mechanic_job_quotation(
  'c1300000-0000-4000-8000-000000000202', 'rejected', 'No quiso',
  'c1300000-0000-4000-8000-0000000009b1');
select throws_ok(
  $$insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
      unit_price, total_price, location_key)
    values ('c1300000-0000-4000-8000-000000000001', 'c1300000-0000-4000-8000-000000000202',
      'Pastillas', 'service', 1, 9000, 9000, 'none')$$,
  '23514',
  'Los ítems de una cotización rechazada o vencida no se editan; reábrela antes de cambiarlos.',
  'un presupuesto rechazado se reabre con motivo antes de cambiarlo');

-- Sin líneas no se aprueba el presupuesto, pero el sí queda anotado.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"c1300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'c1300000-0000-4000-8000-000000000011', true);
select public.register_mechanic_job_approval_v1(
  'c1300000-0000-4000-8000-000000000203', 'phone', 'Lo pidió por teléfono', 'b13-telefono');
select is((select j.quotation_status || ':' || count(a.id)::text
             from public.mechanic_jobs j
             left join public.mechanic_job_approvals a on a.job_id = j.id
            where j.id = 'c1300000-0000-4000-8000-000000000203'
            group by j.quotation_status),
          'pending:1', 'sin líneas el presupuesto sigue pendiente y el sí queda anotado');

-- Vencido, el sí registrado aprueba con su motivo.
select public.register_mechanic_job_approval_v1(
  'c1300000-0000-4000-8000-000000000204', 'workshop', null, 'b13-vencido');
select is((select quotation_status from public.mechanic_jobs
            where id = 'c1300000-0000-4000-8000-000000000204'),
          'approved', 'un presupuesto vencido también queda aprobado al registrar el sí');
select is((select (metadata->>'approved_after_expiry') || ':' || reason
             from public.mechanic_job_mode_events
            where job_id = 'c1300000-0000-4000-8000-000000000204'
              and to_quotation_status = 'approved'),
          'true:Aprobación registrada · Autorización del taller',
          'como aprobación tardía, con el canal como motivo');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select * from finish();
rollback;
