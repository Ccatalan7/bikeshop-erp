-- El repuesto sigue en garantía aunque la del trabajo haya vencido (20270101030517).
-- Datos sintéticos, con rollback. Ningún aviso sale: la cola queda apagada.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(11);
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(n int) returns uuid language sql immutable strict as $$
  select ('ba27a000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.estado(codigo text) returns uuid language sql stable strict as $$
  select id from public.job_statuses where tenant_id = pg_temp.id(1) and upper(code) = codigo and is_active
$$;

insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.id(1), 'Taller con repuestos', 'repuestos@example.invalid', 'America/Santiago'),
  (pg_temp.id(2), 'Otro taller', 'repuestos-otro@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'repuestos-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from generate_series(11, 12) n;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(31), pg_temp.id(1), 'Cliente de prueba', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(41), pg_temp.id(1), pg_temp.id(31), 'Serie', 'Uno');
insert into public.company_settings (tenant_id, key, value)
select pg_temp.id(1), k, v from (values ('job_next_step_mode', 'on'), ('job_accounting_gates_mode', 'on'), ('job_move_mode', 'on'),
  -- El trabajo sin plazo: vence al entregar, sin tener que adelantar el reloj.
  ('workshop_service_warranty_days', '0'), ('workshop_parts_warranty_months', '6')) s(k, v)
on conflict (tenant_id, key) do update set value = excluded.value;

insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type,
  status, status_id, priority, client_request, created_by, arrival_date)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(31), pg_temp.id(41), 'RE-' || n, 'service',
       'FINALIZADO', pg_temp.estado('FINALIZADO'), 'NORMAL', 'Ajuste', pg_temp.id(11), now() - interval '6 days'
  from generate_series(201, 203) n;
-- El 201 puso un repuesto; el 202, sólo trabajo; el 203 puso uno cuando el taller no da plazo por repuestos.
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.id(701), pg_temp.id(1), pg_temp.id(201), 'Cadena de prueba', 'product', 1, 0, 0, 'none'),
       (pg_temp.id(702), pg_temp.id(1), pg_temp.id(202), 'Ajuste de prueba', 'service', 1, 0, 0, 'none'),
       (pg_temp.id(703), pg_temp.id(1), pg_temp.id(203), 'Cadena de prueba', 'product', 1, 0, 0, 'none');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
create function pg_temp.mover(n int, destino text, respuestas jsonb default '{}', deshace uuid default null)
returns uuid language sql as $$
  select (public.transition_mechanic_job_status_v3(
    p_job_id => pg_temp.id(n), p_status_id => pg_temp.estado(destino), p_operation_key => gen_random_uuid()::text,
    p_reason_code => respuestas->>'reason', p_undoes_transition_id => deshace,
    p_seen_status_id => (select status_id from public.mechanic_jobs where id = pg_temp.id(n)),
    p_answers => respuestas) ->> 'transition_id')::uuid
$$;
create function pg_temp.hasta(n int) returns timestamptz language sql stable as $$
  select parts_warranty_open_until from public.mechanic_job_service_warranty_view where job_id = pg_temp.id(n)
$$;
create function pg_temp.ficha(n int) returns jsonb language sql stable as $$
  select public.chat_review_job_card_internal(job)->'garantia' from public.mechanic_jobs job where job.id = pg_temp.id(n)
$$;

select is(pg_temp.hasta(201), null, 'sin entregar no hay plazo');
create temp table mov on commit drop as select pg_temp.mover(201, 'ENTREGADO', '{"amount":"no_charge"}') as id;
do $$ begin perform pg_temp.mover(202, 'ENTREGADO', '{"amount":"no_charge"}'); end $$;
update public.company_settings set value = '0' where tenant_id = pg_temp.id(1) and key = 'workshop_parts_warranty_months';
do $$ begin perform pg_temp.mover(203, 'ENTREGADO', '{"amount":"no_charge"}'); end $$;

select is((select warranty_state from public.mechanic_job_service_warranty_view where job_id = pg_temp.id(201)), 'expired', 'la del trabajo venció');
select is(pg_temp.hasta(201), (select parts_warranty_expires_at from public.mechanic_job_delivery_documents where job_id = pg_temp.id(201)),
  'la del repuesto sigue, hasta la fecha de su comprobante');
select is(pg_temp.hasta(202), null, 'un trabajo sin repuestos no promete ninguno');
select is(pg_temp.hasta(203), null, 'ni uno entregado sin plazo para repuestos');
select is(pg_temp.ficha(201)->>'estado', 'vencida por el trabajo, vigente por los repuestos que puso el taller', 'Claude lee las dos');
select is(pg_temp.ficha(201)->>'repuestos_hasta',
  (select to_char(parts_warranty_expires_at at time zone 'America/Santiago', 'YYYY-MM-DD') from public.mechanic_job_delivery_documents where job_id = pg_temp.id(201)),
  'con la fecha del repuesto');
select is(pg_temp.ficha(202) - 'vence', '{"estado":"vencida"}'::jsonb, 'sin repuestos, vencida y nada más');

set local role authenticated;
select is(pg_temp.hasta(201) is not null, true, 'quien trabaja en el taller lo ve');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select is((select count(*)::int from public.mechanic_job_service_warranty_view where job_id = pg_temp.id(201)), 0, 'otro taller no ve nada');
reset role;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);

do $$ begin perform pg_temp.mover(201, 'FINALIZADO', '{}', (select id from mov)); end $$;
select is(pg_temp.hasta(201), null, 'una entrega deshecha no deja plazo');
select * from finish();
rollback;
