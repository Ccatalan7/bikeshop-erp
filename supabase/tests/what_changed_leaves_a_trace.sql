-- Lo que cambia deja huella (20261231170000). Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('f1be0000-0000-4000-8000-000000000001', 'Taller Huella', 'huella@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('f1be0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'h' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}', '{}', now(), now() from unnest(array['91', '92']) n;
delete from public.user_profiles where user_id::text like 'f1be0000-%';
create function pg_temp.t() returns uuid language sql immutable as $$ select 'f1be0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.id(n text) returns uuid language sql immutable as $$ select ('f1be0000-0000-4000-8000-000000000' || n)::uuid $$;
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.id('201'), pg_temp.t(), 'Marta', 'Ejemplo'), (pg_temp.id('202'), pg_temp.t(), 'Pía', 'Ejemplo');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.id('091'), pg_temp.t(), pg_temp.id('201'), 'admin', '{}', true), (pg_temp.id('092'), pg_temp.t(), pg_temp.id('202'), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id('301'), pg_temp.t(), 'Cliente Ejemplo', true);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, priority, client_request, deadline) values
  (pg_temp.id('401'), pg_temp.t(), 'HUELLA-1', pg_temp.id('301'), 'service', 'PENDIENTE', 'NORMAL', 'Revisar frenos', '2026-12-28 15:00+00');
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type) values
  (pg_temp.id('501'), pg_temp.t(), pg_temp.id('401'), 'Cadena Beta', 1, 10000, 10000, 'product');
insert into public.products (id, tenant_id, name, sku, price, cost, stock_quantity, inventory_qty, show_on_website, is_active) values
  (pg_temp.id('601'), pg_temp.t(), 'Cámara Alfa', 'HUELLA-CAM', 5000, 2000, 4, 4, false, true);
set local session_replication_role = origin;

create function pg_temp.entra(p_user text, p_door text default null) returns void language sql as $$
  select set_config('request.path', coalesce('/rpc/' || p_door, ''), true),
         set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('sub', pg_temp.id(p_user),
           'role', case when p_user is null then 'service_role' else 'authenticated' end, 'exp', 4102444800))::text, true) $$;
create function pg_temp.huella(p_kind text, p_field text) returns text language sql as $$
  select coalesce(string_agg(coalesce(c.before, '·') || '→' || coalesce(c.after, '·') || ' ' || coalesce(split_part(c.change_actor->>'name', ' ', 1), c.change_actor->>'kind', '?'), ', ' order by c.id), 'nada')
    from public.record_changes c where c.tenant_id = pg_temp.t() and c.record_kind = p_kind and c.field = p_field $$;

-- Un trabajo.
select pg_temp.entra('091');
update public.mechanic_jobs set priority = 'ALTA' where id = pg_temp.id('401');
select is(pg_temp.huella('job', 'priority'), 'NORMAL→ALTA Marta', 'la prioridad: de qué a qué y quién');
update public.mechanic_jobs set priority = 'ALTA', updated_at = now() where id = pg_temp.id('401');
select is(pg_temp.huella('job', 'priority'), 'NORMAL→ALTA Marta', 'guardar sin cambiar no es un cambio');
update public.mechanic_jobs set priority = 'URGENTE' where id = pg_temp.id('401');
select is(pg_temp.huella('job', 'priority'), 'NORMAL→URGENTE Marta', 'dos toques seguidos de la misma persona son uno');
update public.mechanic_jobs set priority = 'NORMAL' where id = pg_temp.id('401');
select is(pg_temp.huella('job', 'priority'), 'nada', 'si quedó como estaba, no hubo cambio');

update public.mechanic_jobs set deadline = '2026-12-30 15:00+00' where id = pg_temp.id('401');
select pg_temp.entra(null, 'finish_chat_review');
update public.mechanic_jobs set deadline = '2026-12-31 15:00+00' where id = pg_temp.id('401');
select pg_temp.entra('092');
update public.mechanic_jobs set deadline = null where id = pg_temp.id('401');
select is((select string_agg(coalesce(split_part(change_actor->>'name', ' ', 1), change_actor->>'kind'), ',' order by id)
             from public.record_changes where record_kind = 'job' and field = 'deadline'), 'Marta,claude,Pía', 'cada autor, su fila');
select is((select after from public.record_changes where record_kind = 'job' and field = 'deadline' order by id desc limit 1), null, 'sacar un plazo también queda');

update public.record_changes set at = now() - interval '11 minutes' where record_kind = 'job';
update public.mechanic_jobs set deadline = '2027-01-02 15:00+00' where id = pg_temp.id('401');
select is((select count(*)::integer from public.record_changes where record_kind = 'job' and field = 'deadline'), 4, 'pasados diez minutos es otro cambio');

update public.mechanic_jobs set client_request = repeat('a', 400) where id = pg_temp.id('401');
select is((select length(after) from public.record_changes where record_kind = 'job' and field = 'client_request'), 280, 'un texto largo se recorta');

-- Una línea.
select pg_temp.entra('091');
update public.mechanic_job_items set quantity = 2 where id = pg_temp.id('501');
update public.mechanic_job_items set unit_price = 12000 where id = pg_temp.id('501');
select is(pg_temp.huella('line', 'quantity'), '1→2 Marta', 'la cantidad de una línea');
select is(pg_temp.huella('line', 'unit_price'), '10000→12000 Marta', 'y su precio');
select is((select label || ' ' || (parent_id = pg_temp.id('401'))::text from public.record_changes where record_kind = 'line' and field = 'quantity'), 'Cadena Beta true', 'con su nombre y su trabajo');

-- Un producto.
update public.products set name = 'Cámara Alfa 26', show_on_website = true where id = pg_temp.id('601');
select is(pg_temp.huella('product', 'show_on_website'), 'false→true Marta', 'lo que se ve en la web');
select is((select count(*)::integer from public.record_changes where record_kind = 'product'), 2, 'y el nombre');
update public.products set min_stock_level = 3 where id = pg_temp.id('601');
select is((select count(*)::integer from public.record_changes where record_kind = 'product'), 2, 'lo que no se vigila no se anota');

-- Los ajustes: el caso del agente apagado.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'chat_review_mode', 'act');
update public.company_settings set value = 'shadow' where tenant_id = pg_temp.t() and key = 'chat_review_mode';
update public.company_settings set value = 'act' where tenant_id = pg_temp.t() and key = 'chat_review_mode';
select is((select string_agg(coalesce(before, '·') || '→' || after || ' ' || split_part(change_actor->>'name', ' ', 1), ', ' order by id)
             from public.record_changes where record_kind = 'setting' and record_id = 'chat_review_mode'), '·→act Marta, act→shadow Marta, shadow→act Marta', 'en un ajuste cada toque cuenta, también el que vuelve atrás');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'document_relay_token', 'no-se-guarda');
select is((select coalesce(before, after, 'sin valor') from public.record_changes where record_id = 'document_relay_token'), 'sin valor', 'de una clave, sólo que cambió');
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'chat_review_mode';
select is((select count(*)::integer from public.record_changes where record_id = 'chat_review_mode'), 4, 'borrarlo también queda');

-- Nadie lo lee ni lo escribe desde afuera.
set local role authenticated;
select throws_ok($$ select * from public.record_changes $$, '42501', null, 'no se lee directo');
select throws_ok($$ insert into public.record_changes (tenant_id, record_kind, record_id, field) values ('f1be0000-0000-4000-8000-000000000001', 'job', 'x', 'y') $$, '42501', null, 'ni se escribe');
reset role;

-- El interruptor, y que anotar no detiene nada.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'record_changes_mode', 'off');
update public.mechanic_jobs set priority = 'BAJA' where id = pg_temp.id('401');
select is(pg_temp.huella('job', 'priority'), 'nada', 'apagado no anota');
update public.company_settings set value = 'on' where tenant_id = pg_temp.t() and key = 'record_changes_mode';
alter table public.record_changes add constraint no_entra check (field <> 'priority');
update public.mechanic_jobs set priority = 'ALTA' where id = pg_temp.id('401');
select is((select priority from public.mechanic_jobs where id = pg_temp.id('401')), 'ALTA', 'si no se puede anotar, el cambio pasa igual');

select * from finish();
rollback;
