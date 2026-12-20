begin;
select no_plan();

-- Una fecha nueva reemplaza a la anterior (20261220005500). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000001', 'Taller Citas', 'citas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('5e7e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'citas91@example.invalid', '', now(), '{}', '{}', now(), now());

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values
  ('5e7e0000-0000-4000-8000-000000000101', '5e7e0000-0000-4000-8000-000000000001', 'Persona Cita', true);
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at) values
  ('5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'Chat', 'active',
   '5e7e0000-0000-4000-8000-000000000091', 'customer', now());
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, contact_name, last_inbound_at) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000021',
   '5e7e0000-0000-4000-8000-000000000101', '56900000001', 'Persona Cita', now());
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, status, priority, total_cost) values
  ('5e7e0000-0000-4000-8000-000000000201', '5e7e0000-0000-4000-8000-000000000001', 'PG-C-1', '5e7e0000-0000-4000-8000-000000000101', 'service', 'FINALIZADO', 'NORMAL', 0),
  ('5e7e0000-0000-4000-8000-000000000202', '5e7e0000-0000-4000-8000-000000000001', 'PG-C-2', '5e7e0000-0000-4000-8000-000000000101', 'service', 'FINALIZADO', 'NORMAL', 0);
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction, created_at) values
  ('5e7e0000-0000-4000-8000-000000000501', '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000001', 'Voy a esa hora', 'text', 'inbound', now() - interval '1 day'),
  ('5e7e0000-0000-4000-8000-000000000502', '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000001', 'No alcancé, paso otro día', 'text', 'inbound', now() - interval '5 minutes');
insert into public.chat_reviews (id, tenant_id, conversation_id, state, to_sequence, finished_at)
select ('5e7e0000-0000-4000-8000-00000000060' || n)::uuid, '5e7e0000-0000-4000-8000-000000000001',
       '5e7e0000-0000-4000-8000-000000000401', 'done',
       (select max(m.message_sequence) from public.messages m where m.conversation_id = '5e7e0000-0000-4000-8000-000000000401'), now()
  from generate_series(1, 4) n;
-- La cita de hace veinte minutos, ya leída antes. Y la de otra bici, también pasada.
insert into public.customer_visits (id, tenant_id, conversation_id, customer_id, job_id, purpose, expected_from, expected_to, said, message_id, said_at, created_at) values
  ('5e7e0000-0000-4000-8000-000000000701', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000101',
   '5e7e0000-0000-4000-8000-000000000201', 'pickup', now() - interval '20 minutes', now() - interval '20 minutes', 'voy a esa hora', '5e7e0000-0000-4000-8000-000000000501', now() - interval '1 day', now() - interval '23 hours'),
  ('5e7e0000-0000-4000-8000-000000000702', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000401', '5e7e0000-0000-4000-8000-000000000101',
   '5e7e0000-0000-4000-8000-000000000202', 'pickup', now() - interval '3 hours', now() - interval '3 hours', 'la otra, a las diez', '5e7e0000-0000-4000-8000-000000000501', now() - interval '1 day', now() - interval '23 hours');
set local session_replication_role = origin;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);

create function pg_temp.local_time(p_at timestamptz) returns text language sql stable as
$$ select to_char(p_at at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI') $$;
create function pg_temp.vigentes() returns text language sql stable as $$
  select string_agg(coalesce(j.job_number, '—') || ' ' || case when v.expected_to < now() then 'pasada' else 'por venir' end, ', ' order by j.job_number, v.expected_from)
    from public.customer_visits v left join public.mechanic_jobs j on j.id = v.job_id
   where v.tenant_id = '5e7e0000-0000-4000-8000-000000000001' and v.replaced_at is null $$;

select is(public.save_chat_review_visits('5e7e0000-0000-4000-8000-000000000601', jsonb_build_array(jsonb_build_object(
  'trabajo', 'PG-C-1', 'motivo', 'retirar', 'desde', pg_temp.local_time(now() - interval '20 minutes'), 'hasta', pg_temp.local_time(now() - interval '20 minutes'),
  'cita', 'voy a esa hora', 'mensaje', '5e7e0000-0000-4000-8000-000000000501'))), 1, 'el chat se vuelve a leer pasada la hora');
select is(pg_temp.vigentes(), 'PG-C-1 pasada, PG-C-2 pasada', 'la misma cita no queda dos veces, y la de la otra bici sigue');

select is(public.save_chat_review_visits('5e7e0000-0000-4000-8000-000000000602', jsonb_build_array(jsonb_build_object(
  'trabajo', 'PG-C-1', 'motivo', 'retirar', 'desde', pg_temp.local_time(now() + interval '2 days'), 'hasta', pg_temp.local_time(now() + interval '2 days'),
  'cita', 'paso otro día', 'mensaje', '5e7e0000-0000-4000-8000-000000000502'))), 1, 'avisa tarde que viene otro día');
select is(pg_temp.vigentes(), 'PG-C-1 por venir, PG-C-2 pasada', 'la cita perdida deja de valer');

select is(public.save_chat_review_visits('5e7e0000-0000-4000-8000-000000000603', jsonb_build_array(
  jsonb_build_object('trabajo', 'PG-C-1', 'motivo', 'retirar', 'desde', pg_temp.local_time(now() + interval '2 days'), 'hasta', pg_temp.local_time(now() + interval '2 days'),
    'cita', 'una', 'mensaje', '5e7e0000-0000-4000-8000-000000000502'),
  jsonb_build_object('trabajo', 'PG-C-2', 'motivo', 'retirar', 'desde', pg_temp.local_time(now() + interval '3 days'), 'hasta', pg_temp.local_time(now() + interval '3 days'),
    'cita', 'y la otra', 'mensaje', '5e7e0000-0000-4000-8000-000000000502'))), 2, 'una lectura puede traer dos');
select is(pg_temp.vigentes(), 'PG-C-1 por venir, PG-C-2 por venir', 'cada bici con su última fecha');

select is(public.save_chat_review_visits('5e7e0000-0000-4000-8000-000000000604', jsonb_build_array(jsonb_build_object(
  'trabajo', 'PG-C-1', 'motivo', 'dejar', 'desde', pg_temp.local_time(now() + interval '4 days'), 'hasta', pg_temp.local_time(now() + interval '4 days'),
  'cita', 'le llevo otra', 'mensaje', '5e7e0000-0000-4000-8000-000000000502'))), 1, 'venir a dejar no es venir a retirar');

select * from finish();
rollback;
