begin;
select plan(4);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 20261214060000: un aviso «enviado» por WhatsApp cuyo mensaje Meta dio por
-- fallido cuenta como fallido en Taller › Avisos y garantía. Todo sintético.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b7100000-0000-4000-8000-000000000001', 'Cuenta', 'cuenta@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b7100000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-cuenta@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'b7100000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b7100000-0000-4000-8000-000000000091', 'b7100000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.conversations (id, tenant_id, type, channel, status, counterparty_type, is_group,
  created_by, last_message_at) values
  ('b7100000-0000-4000-8000-000000000401', 'b7100000-0000-4000-8000-000000000001', 'support', 'whatsapp',
   'active', 'customer', false, 'b7100000-0000-4000-8000-000000000091', now());
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, external_status, created_at) values
  ('b7100000-0000-4000-8000-000000000611', 'b7100000-0000-4000-8000-000000000401',
   'b7100000-0000-4000-8000-000000000091', 'b7100000-0000-4000-8000-000000000001',
   'aviso entregado', 'text', 'outbound', 'delivered', now()),
  ('b7100000-0000-4000-8000-000000000612', 'b7100000-0000-4000-8000-000000000401',
   'b7100000-0000-4000-8000-000000000091', 'b7100000-0000-4000-8000-000000000001',
   'aviso rechazado', 'text', 'outbound', 'failed', now());

-- Tres entregas avisadas por WhatsApp: una llegó, otra Meta la rechazó y la
-- tercera se omitió por falta de número. Más un correo enviado.
insert into public.workshop_customer_notices (tenant_id, job_id, kind, channel, source_id, source_at,
  state, reason, sent_at, message_id, available_at, expires_at) values
  ('b7100000-0000-4000-8000-000000000001', 'b7100000-0000-4000-8000-000000000201', 'delivered', 'whatsapp',
   gen_random_uuid(), now(), 'sent', null, now(), 'b7100000-0000-4000-8000-000000000611', now(), now() + interval '1 day'),
  ('b7100000-0000-4000-8000-000000000001', 'b7100000-0000-4000-8000-000000000202', 'delivered', 'whatsapp',
   gen_random_uuid(), now(), 'sent', null, now(), 'b7100000-0000-4000-8000-000000000612', now(), now() + interval '1 day'),
  ('b7100000-0000-4000-8000-000000000001', 'b7100000-0000-4000-8000-000000000203', 'delivered', 'whatsapp',
   gen_random_uuid(), now(), 'skipped', 'no_mobile', null, null, now(), now() + interval '1 day'),
  ('b7100000-0000-4000-8000-000000000001', 'b7100000-0000-4000-8000-000000000201', 'delivered', 'email',
   gen_random_uuid(), now(), 'sent', null, now(), null, now(), now() + interval '1 day');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b7100000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b7100000-0000-4000-8000-000000000091', true);

create temporary table counts on commit drop as
select item->>'channel' channel, item->>'state' state, item->>'reason' reason, (item->>'count')::int total
  from jsonb_array_elements(public.workshop_customer_notice_overview_v1(
         'b7100000-0000-4000-8000-000000000001')->'counts') item
 where item->>'kind' = 'delivered';

select is((select total from counts where channel = 'whatsapp' and state = 'sent'), 1,
  'sólo el aviso que Meta entregó cuenta como enviado');
select is((select total from counts where channel = 'whatsapp' and state = 'failed' and reason = 'not_delivered'), 1,
  'el que Meta rechazó cuenta como fallido');
select is((select total from counts where channel = 'whatsapp' and state = 'skipped' and reason = 'no_mobile'), 1,
  'el omitido sigue omitido');
select is((select total from counts where channel = 'email' and state = 'sent'), 1,
  'el correo enviado no cambia');

select * from finish();
rollback;
