-- Un taller inventado para scripts/dev/local_shop/up.py: Daniela atiende, Bruno
-- revisa y hay tres bicis en recepción (con diagnóstico completo, sin pedido y con
-- un pedido puntual). Nombres, teléfonos y precios inventados. public.vid(n) da el
-- id de cada cosa: a1750000-0000-4000-8000- y el número.
create or replace function public.vid(n integer) returns uuid language sql immutable as
$$ select ('a1750000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', false), set_config('request.jwt.claim.sub', '', false);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values (public.vid(1), 'Taller de Prueba', 'taller@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (public.vid(11), 'authenticated', 'authenticated', 'daniela@example.invalid', '', now(), '{}', '{"full_name": "Daniela Prueba"}', now(), now());
delete from public.user_profiles where user_id = public.vid(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (public.vid(11), public.vid(1), 'admin', '{}', true);

insert into public.product_categories (id, tenant_id, name, full_path) values
  (public.vid(101), public.vid(1), 'Frenos', 'Servicio / Frenos'), (public.vid(102), public.vid(1), 'Transmisión', 'Servicio / Transmisión'),
  (public.vid(103), public.vid(1), 'Ruedas', 'Servicio / Ruedas');
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id)
select public.vid(v.n), public.vid(1), v.name, 'VIS-' || v.n, v.price, 0, true, 'service', true, public.vid(v.cat)
  from (values (201, 'Regulación de frenos', 4000, 101), (202, 'Regulación de cambios', 4000, 102), (203, 'Centrado de rueda (c/u)', 10000, 103),
               (204, 'Mantención de maza', 8000, 103), (205, 'Limpieza del sistema de transmisión', 5000, 102),
               (206, 'Cambio de piola + regulación', 6000, 102), (207, 'Mantención de cambio', 8000, 102)) v(n, name, price, cat);

set session_replication_role = replica;
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, job_title, user_id, status)
values (public.vid(51), public.vid(1), 'VIS-01', 'Bruno', 'Paredes', 'Mecánico', null, 'active');
insert into public.customers (id, tenant_id, name, phone, is_active) values
  (public.vid(21), public.vid(1), 'Camila Rojas', '+56900000001', true), (public.vid(22), public.vid(1), 'Tomás Vera', '+56900000002', true),
  (public.vid(23), public.vid(1), 'Elena Vidal', '+56900000003', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size) values
  (public.vid(31), public.vid(1), public.vid(21), 'Bianchi', 'XC 270', '27.5'), (public.vid(32), public.vid(1), public.vid(22), 'Trek', 'Marlin 4', '29'),
  (public.vid(33), public.vid(1), public.vid(23), 'Bianchi', 'Stone Mountain 29', '29'), (public.vid(34), public.vid(1), public.vid(21), 'Oxford', 'Drako', '29');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, quotation_status, quotation_valid_until,
  status, status_id, priority, client_request, total_cost, arrival_date, created_by)
select public.vid(v.n), public.vid(1), v.num, public.vid(v.c), public.vid(v.b), 'quotation', 'quotation', 'bike', 'pending', now() + interval '7 days',
       s.code, s.id, 'NORMAL', v.req, 0, now() - v.hace, public.vid(11)
  from (values (41, 'PG-90001', 21, 31, 'Diagnóstico completo', interval '2 days 3 hours'), (42, 'PG-90002', 22, 32, null, interval '3 hours'),
               (43, 'PG-90003', 23, 33, 'Revisar maza trasera y frenos', interval '1 hour')) v(n, num, c, b, req, hace)
  join lateral (select js.id, js.code from public.job_statuses js where js.tenant_id = public.vid(1) and js.code = 'DIAGNOSTICO' limit 1) s on true;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, work_requested, diagnosis_sheet_data)
select public.vid(v.n), public.vid(1), public.vid(v.j), public.vid(v.b), 0, v.req, '{}'
  from (values (61, 41, 31, 'Diagnóstico completo'), (62, 42, 32, null), (63, 43, 33, 'Revisar maza trasera y frenos')) v(n, j, b, req);
set session_replication_role = origin;

insert into public.company_settings (tenant_id, key, value) values
  (public.vid(1), 'quick_review', 'on'), (public.vid(1), 'shop_quick_reviewer', public.vid(51)::text), (public.vid(1), 'job_intake_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id) values
  (public.vid(1), 'adjust_brake', public.vid(201)), (public.vid(1), 'adjust_shifting', public.vid(202)), (public.vid(1), 'true_wheel', public.vid(203)),
  (public.vid(1), 'adjust_hub', public.vid(204)), (public.vid(1), 'service_hub', public.vid(204)), (public.vid(1), 'clean_drivetrain', public.vid(205)),
  (public.vid(1), 'frayed_shift_cable', public.vid(206)), (public.vid(1), 'stiff_shift_cable', public.vid(207));
select (select count(*) from public.job_statuses where tenant_id = public.vid(1)) as estados,
       (select count(*) from public.quick_review_interventions) as servicios, (select count(*) from public.mechanic_job_bikes) as bicis;
