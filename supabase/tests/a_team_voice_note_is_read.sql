begin;
select no_plan();
set local client_min_messages = error;

-- Una nota de voz del equipo se lee escrita (20261231045000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4e0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Voz', 'duenio-voz@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-voz@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 12) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'audio_transcripts_mode', 'on');
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, true, 'https://example.supabase.co/functions/v1/message-transcribe')
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by) values
  (pg_temp.id(21), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(11)),
  (pg_temp.id(22), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, pg_temp.id(11)),
  (pg_temp.id(23), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', false, pg_temp.id(11));
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  (pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(21), pg_temp.id(12), pg_temp.id(1), 'member');

create function pg_temp.voice(p_n integer, p_chat integer, p_direction text) returns text language plpgsql as $$
begin
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata)
  values (pg_temp.id(p_n), pg_temp.id(p_chat), case when p_direction = 'inbound' then null else pg_temp.id(11) end, pg_temp.id(1),
          'Archivo adjunto', 'file', p_direction, '{"content_type": "audio/mp4", "duration_seconds": 40}');
  insert into public.messaging_attachments (id, tenant_id, conversation_id, storage_bucket, storage_path, original_filename, extension,
    declared_mime_type, size_bytes, status)
  values (pg_temp.id(p_n + 100), pg_temp.id(1), pg_temp.id(p_chat), 'chat-attachments',
          concat_ws('/', pg_temp.id(1), pg_temp.id(p_chat), pg_temp.id(p_n + 100) || '.m4a'), 'nota-de-voz.m4a', 'm4a', 'audio/mp4', 26000, 'reserved');
  update public.messaging_attachments set status = 'attached', message_id = pg_temp.id(p_n), attached_at = now() where id = pg_temp.id(p_n + 100);
  return (select state from public.message_transcripts where message_id = pg_temp.id(p_n));
end $$;
create function pg_temp.hears(p_n integer, p_text text) returns text language plpgsql as $$
begin
  insert into public.message_transcripts (tenant_id, message_id, conversation_id, state)
  select message.tenant_id, message.id, message.conversation_id, 'running' from public.messages message where message.id = pg_temp.id(p_n)
  on conflict (message_id) do nothing;
  update public.message_transcripts set state = 'done', text = p_text, quality = 'usable' where message_id = pg_temp.id(p_n);
  return (select metadata #>> '{transcript,text}' from public.messages where id = pg_temp.id(p_n));
end $$;

select is(pg_temp.voice(31, 21, null), 'dispatched', 'una nota de voz a un compañero se manda a escribir');
select is(pg_temp.hears(31, 'Hay que pedir dos cámaras'), 'Hay que pedir dos cámaras', 'y lo que dice queda en el mensaje');
update public.messages set metadata = metadata - 'transcript' || '{"otro": true}' where id = pg_temp.id(31);
select is((select metadata #>> '{transcript,text}' from public.messages where id = pg_temp.id(31)), 'Hay que pedir dos cámaras', 'aunque alguien guarde el resto encima');
select is(pg_temp.voice(32, 22, 'inbound'), 'dispatched', 'la de un cliente, como siempre');
select is(pg_temp.hears(32, '¿Está lista?'), '¿Está lista?', 'se lee');
select is(pg_temp.voice(33, 22, 'outbound'), null, 'la que el taller le manda a un cliente, no');
select is(pg_temp.voice(34, 23, null), 'dispatched', 'la del chat de la página se escribe para quien revisa el chat, como hasta ahora');
select is(pg_temp.hears(34, 'Por la página'), null, 'y sigue sin mostrarse');

select * from finish();
rollback;
