begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);

-- El asistente lee lo que se dijo en los chats (20261230030000): los de una persona o los que
-- nombran algo, con lo de alrededor, y sólo los que puede abrir quien pregunta. Todo es
-- inventado y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$
  select format('c3300000-0000-4000-8000-%s', lpad(p_n::text, 12, '0'))::uuid
$$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Lee A', 'lee-a@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Lee B', 'lee-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'meson-lee@example.invalid', '', now(), '{}', '{"full_name": "Ada Mesón"}', now(), now()),
  (pg_temp.id(12), 'authenticated', 'authenticated', 'otro-lee@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, phone) values
  (pg_temp.id(21), pg_temp.id(1), 'Berta Rivas', '+56900000021'),
  (pg_temp.id(22), pg_temp.id(1), 'Ciro Lagos', '+56900000022');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Marca Inventada', 'Cordillera');
insert into public.conversations (id, tenant_id, type, channel, title, status, counterparty_type, created_by) values
  (pg_temp.id(41), pg_temp.id(1), 'support', 'whatsapp', 'Berta Rivas', 'active', 'customer', null),
  (pg_temp.id(42), pg_temp.id(1), 'support', 'whatsapp', 'Ciro Lagos', 'active', 'customer', null),
  (pg_temp.id(43), pg_temp.id(1), 'internal', 'internal', 'Entre dos', 'active', 'internal', pg_temp.id(12)),
  (pg_temp.id(44), pg_temp.id(2), 'support', 'whatsapp', 'De otro taller', 'active', 'customer', null);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id(3), pg_temp.id(1), 'lee-telefono', 'Taller', true);
insert into public.whatsapp_conversation_bindings (tenant_id, channel_id, conversation_id, external_wa_id, contact_name, customer_id)
values (pg_temp.id(1), pg_temp.id(3), pg_temp.id(41), '56900000021', 'Berta', pg_temp.id(21));

create function pg_temp.dice(p_n integer, p_chat integer, p_who text, p_text text, p_minutes integer, p_metadata jsonb default '{}')
returns void language sql as $$
  insert into public.messages (id, conversation_id, tenant_id, sender_id, content, type, message_direction, metadata, created_at)
  select pg_temp.id(p_n), c.id, c.tenant_id, case when p_who = 'taller' then pg_temp.id(11) end, p_text,
         case when p_metadata ? 'content_type' then 'file' else 'text' end,
         case p_who when 'taller' then 'outbound' else 'inbound' end,
         p_metadata || case when p_who = 'taller' then jsonb_build_object('client_message_id', 'temp-' || p_n) else '{}'::jsonb end,
         now() - make_interval(mins => p_minutes)
    from public.conversations c where c.id = pg_temp.id(p_chat)
$$;
select pg_temp.dice(501, 41, 'cliente', 'Hola', 900);
select pg_temp.dice(502, 41, 'taller', 'Hola Berta', 899);
select pg_temp.dice(503, 41, 'cliente', 'Gracias', 898);
select pg_temp.dice(504, 41, 'cliente', 'Audio recibido', 500, '{"content_type": "audio/ogg"}');
insert into public.message_transcripts (tenant_id, message_id, conversation_id, state, text, quality)
values (pg_temp.id(1), pg_temp.id(504), pg_temp.id(41), 'done', '¿Cuánto podría costar cambiar el piñón?', 'usable');
select pg_temp.dice(505, 41, 'taller', 'Tráigala y la revisamos', 480);
select pg_temp.dice(506, 42, 'cliente', 'Paso el lunes', 60);
select pg_temp.dice(507, 43, 'taller', 'Hay que pedir piñones', 50);
select pg_temp.dice(508, 44, 'cliente', 'Quiero un piñón', 40);

create function pg_temp.lee(p_person text, p_words text[], p_days integer default 30, p_limit integer default 3)
returns jsonb language sql as $$ select public.assistant_read_chats_v1(p_person, p_words, p_days, p_limit) $$;

select ok(not has_function_privilege('anon', 'public.assistant_read_chats_v1(text, text[], integer, integer)', 'execute')
          and not has_function_privilege('service_role', 'public.assistant_read_chats_v1(text, text[], integer, integer)', 'execute')
          and has_function_privilege('authenticated', 'public.assistant_read_chats_v1(text, text[], integer, integer)', 'execute'),
  'sólo lee quien entró con su cuenta');
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(11), 'role', 'authenticated')::text, true);

create temp table before_reading as select to_jsonb(c) as chat from public.conversations c where c.id = pg_temp.id(41);
select throws_ok($$select pg_temp.lee(null, '{}')$$, '22023', null, 'sin persona ni palabra no hay qué leer');
select throws_ok($$select pg_temp.lee('Berta', '{}', 30, 6)$$, '22023', null, 'más de cinco chats no');

select is((select jsonb_agg(split_part(line, ' · ', 2) order by n)
             from jsonb_array_elements_text(pg_temp.lee('berta', '{}')->'items'->0->'messages') with ordinality m(line, n)),
  '["Cliente: Hola", "Ada Mesón: Hola Berta", "Cliente: Gracias", "Cliente (audio): ¿Cuánto podría costar cambiar el piñón?", "Ada Mesón: Tráigala y la revisamos"]'::jsonb,
  'lo que se dijo con una persona, en orden, con quién lo dijo y el audio escrito');
select is(pg_temp.lee('Cordillera', '{}')->'items'->0->>'contact', 'Berta Rivas', 'también por su bicicleta');
select is(pg_temp.lee('nadie', '{}')->>'status', 'verifiedEmpty', 'quien no está, no está');

select is((select string_agg(i->>'contact', ', ') from jsonb_array_elements(pg_temp.lee(null, array['piñones', 'costar'])->'items') i),
  'Berta Rivas', 'por lo que se dijo: ni el chat interno de otros ni el otro taller');
select ok((pg_temp.lee(null, array['piñones'])->'items'->0->'messages')::text like '%Tráigala y la revisamos%',
  'con lo que se le contestó');
select is((select to_jsonb(c) from public.conversations c where c.id = pg_temp.id(41)), (select chat from before_reading),
  'leerlos no los marca como vistos');

select set_config('request.jwt.claims', '{}', true);
select throws_ok($$select pg_temp.lee('Berta', '{}')$$, null, null, 'sin sesión no lee nadie');

select * from finish();
rollback;
