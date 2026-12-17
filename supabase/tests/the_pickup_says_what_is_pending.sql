begin;
select no_plan();

-- Al entregar, lo que quedó pendiente (20261217120000): la tarjeta de retiro de «Hoy»
-- trae lo que se sacó del presupuesto de esa bici, y el asistente lo lee en la misma
-- fila. Necesita la forma de producción: scripts/db/test_production_shape.sh. Inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a12d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

select is((select count(*)::int from unnest(array['anon', 'authenticated', 'service_role']) r
            where has_function_privilege(r, 'public.agent_today_pending_internal(uuid, uuid[])', 'execute')), 0, 'es de adentro');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Retiro', 'retiro@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'equipo-retiro@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Persona Retira', true), (pg_temp.id(22), pg_temp.id(1), 'Otra Persona', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Uno'), (pg_temp.id(32), pg_temp.id(1), pg_temp.id(22), 'Oxford', 'Dos');
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas');
update public.product_categories set full_path = 'Componentes / Transmisión / Cadenas' where id = pg_temp.id(101);
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_active, category_id) values
  (pg_temp.id(201), pg_temp.id(1), 'CADENA 1/2 X 3/32', 'RET-201', 16000, 0, 'product', true, pg_temp.id(101)),
  (pg_temp.id(202), pg_temp.id(1), 'Centrado de rueda (c/u)', 'RET-202', 10000, 0, 'service', true, null),
  (pg_temp.id(203), pg_temp.id(1), 'Limpieza general', 'RET-203', 8000, 0, 'service', true, null);

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
select pg_temp.id(v.n), pg_temp.id(1), 'PG-RET-' || v.n, pg_temp.id(v.customer), pg_temp.id(v.bike), 'quotation', 'pending',
       now() + interval '7 days', 'EN_CURSO',
       (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'EN_CURSO'), 'NORMAL', 'Revisión', 0, pg_temp.id(11)
  from (values (301, 21, 31), (302, 22, 32)) v(n, customer, bike);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key, created_at)
select pg_temp.id(v.n), pg_temp.id(1), pg_temp.id(v.job), p.id, case when p.is_service then p.id end, p.name,
       case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, v.side, now() - interval '3 days'
  from (values (401, 301, 201, 'none'), (402, 301, 202, 'front'), (403, 301, 202, 'rear'), (404, 301, 203, 'none'),
               (405, 302, 203, 'none')) v(n, job, product, side)
  join public.products p on p.id = pg_temp.id(v.product);
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, first_sent_at, last_sent_at, source)
values (pg_temp.id(1), pg_temp.id(301), 1, 44000, now() - interval '2 days', now() - interval '2 days', 'historia');
delete from public.mechanic_job_items where id in (pg_temp.id(401), pg_temp.id(402), pg_temp.id(403));
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id, diagnosis_sheet_data) values
  (pg_temp.id(1), pg_temp.id(301), pg_temp.id(31), '{"drivetrain": {"chain_wear_percent": 60}}')
on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
update public.mechanic_jobs set status = 'FINALIZADO',
  status_id = (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'FINALIZADO')
 where id in (pg_temp.id(301), pg_temp.id(302));

create temp table hoy as
select r.item->>'kind' as kind, r.item->'data' as data
  from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(11), now())) r(item);

select is((select data#>'{pending}' from hoy where data#>>'{job,id}' = pg_temp.id(301)::text),
  '{"count": 2, "total": 36000, "lines": [
     {"name": "Cadena", "quantity": 1, "total": 16000, "reason": "Gastada al 60 %", "told": true},
     {"name": "Centrado de rueda", "quantity": 2, "total": 20000, "told": true}]}'::jsonb,
  'la tarjeta de retiro trae lo que se sacó, hablado y junto por cosa; primero lo que tiene un motivo');
select ok((select not data ? 'pending' from hoy where data#>>'{job,id}' = pg_temp.id(302)::text), 'a quien no se le sacó nada, nada');
select ok((select public.agent_today_line_internal(kind, data, now(), 'America/Santiago') from hoy where data#>>'{job,id}' = pg_temp.id(301)::text)
    like '%quedó sin hacer: Cadena (Gastada al 60 \%), Centrado de rueda, costaría $36.000', 'el asistente lo lee en la misma fila, y no como deuda');
select ok((select public.agent_today_line_internal(kind, data, now(), 'America/Santiago') from hoy where data#>>'{job,id}' = pg_temp.id(302)::text)
    not like '%sin hacer%', 'y donde no hay, no lo nombra');
select is(public.agent_today_line_internal('job_pickup', jsonb_build_object('customer', '{"name": "Persona"}'::jsonb,
    'pending', jsonb_build_object('count', 5, 'total', 50000, 'lines', (
      select jsonb_agg(jsonb_build_object('name', 'Cosa ' || n, 'total', 10000, 'told', false) order by n) from generate_series(1, 5) n))),
    now(), 'America/Santiago'),
  'Persona retira su bicicleta · quedó sin hacer: Cosa 1, Cosa 2, Cosa 3, Cosa 4 y 1 más, costaría $50.000, no se le ofreció',
  'lo que nadie le ofreció, dicho así');

-- Si la lectura falla, la tarjeta sale igual.
create or replace function public.bike_pending_work_internal(p_tenant_id uuid, p_bike_ids uuid[], p_job_id uuid default null)
returns table (
  declined_id uuid, item_id uuid, job_id uuid, job_number text, bike_id uuid, same_job boolean,
  basis text, name text, short_name text, detail text, item_type text, product_id uuid, quantity numeric,
  unit_price numeric, offered_unit_price numeric, total numeric, part text, reason text, note text,
  left_at timestamptz, item jsonb
) language plpgsql stable as $$ begin raise exception 'se cayó'; end $$;
select is((select string_agg(r.item->>'kind', ',' order by r.item#>>'{data,job,number}')
     from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(11), now())) r(item)
    where r.item#>>'{data,job,id}' in (pg_temp.id(301)::text, pg_temp.id(302)::text)),
  (select string_agg(kind, ',' order by data#>>'{job,number}') from hoy where data#>>'{job,id}' in (pg_temp.id(301)::text, pg_temp.id(302)::text)),
  'las dos tarjetas siguen, sin lo pendiente');

select * from finish();
rollback;
