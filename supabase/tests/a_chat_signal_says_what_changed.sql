begin;
select no_plan();

-- Qué dice el aviso de un chat, y la bandeja en una sola pregunta (20261231850000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4e0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Señal', 'duenio-senal@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'duenio-vecino@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-senal@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 13) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 13) n);
-- 11 y 12 son del taller; 13 es del vecino.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(13), pg_temp.id(2), 'admin', '{}', true);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, title) values
  (pg_temp.id(21), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', 'Consulta inventada'),
  (pg_temp.id(22), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', 'Otra consulta');

-- La partición del día la crea Supabase en producción; aquí se va con la prueba.
do $$
begin
  execute format('create table realtime.%I partition of realtime.messages for values from (%L) to (%L)',
    'messages_chat_signal_' || pg_backend_pid(), date_trunc('day', current_timestamp), date_trunc('day', current_timestamp) + interval '1 day');
exception when duplicate_table or invalid_object_definition or insufficient_privilege then null;
end $$;

create temp table heard (id uuid primary key);
grant all on heard to public;
-- Lo que se avisó desde la última vez que se miró. Cada vez es como otra transacción: dentro de una, el mismo aviso
-- no se repite.
create function pg_temp.said() returns text language sql security definer as $$
  select set_config('vinabike.notices_sent', '', true);
  with fresh as (
    insert into heard select sent.id from realtime.messages sent
     where sent.topic = 'messaging:' || pg_temp.id(1)::text
       and not exists (select from heard where heard.id = sent.id)
    returning id
  )
  select string_agg(line, ', ' order by line)
    from (select (sent.payload ->> 'table') || ' ' || (sent.payload ->> 'operation')
                 || case when sent.payload ? 'read_through' then ' leído hasta ' || coalesce(
                      (select 'el ' || message.content from public.messages message
                        where message.conversation_id = (sent.payload ->> 'conversation_id')::uuid
                          and message.message_sequence = (sent.payload ->> 'read_through')::bigint), 'ninguno') else '' end as line
            from fresh join realtime.messages sent using (id)) lines $$;
-- El aviso tal cual, menos lo que Realtime le agrega.
create function pg_temp.raw(p_table text, p_operation text) returns jsonb language sql security definer as $$
  select sent.payload - 'event_id' - 'id' from realtime.messages sent
   where sent.topic = 'messaging:' || pg_temp.id(1)::text
     and sent.payload ->> 'table' = p_table and sent.payload ->> 'operation' = p_operation $$;
create function pg_temp.enters(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', pg_temp.id(p_n)::text, true) $$;
select pg_temp.said();

-- Entra un mensaje: lo avisa él, y su chat no repite que le cambió la hora.
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction)
values (pg_temp.id(31), pg_temp.id(21), pg_temp.id(1), 'primero', 'text', 'inbound');
select is(pg_temp.said(), 'messages insert', 'el mensaje avisa una sola vez');
select is(pg_temp.raw('messages', 'insert'),
  jsonb_build_object('table', 'messages', 'operation', 'insert', 'message_id', pg_temp.id(31), 'conversation_id', pg_temp.id(21),
    'external_status', null, 'message_sequence', (select message_sequence from public.messages where id = pg_temp.id(31))),
  'con lo de siempre, y su número');

-- Alguien del taller lo lee: el aviso dice hasta dónde.
select pg_temp.enters(12);
select public.mark_conversation_read(pg_temp.id(21), pg_temp.id(31));
select is(pg_temp.said(), 'conversation_participants insert, conversations update leído hasta el primero', 'leerlo dice hasta dónde se leyó');
select is(pg_temp.raw('conversations', 'update') - 'read_through',
  jsonb_build_object('table', 'conversations', 'operation', 'update', 'conversation_id', pg_temp.id(21)),
  'una app anterior lee lo mismo que antes, y vuelve a pedir ese chat');

-- El taller contesta: queda leído hasta su respuesta.
insert into public.messages (id, conversation_id, tenant_id, sender_id, content, type, message_direction, metadata)
values (pg_temp.id(32), pg_temp.id(21), pg_temp.id(1), pg_temp.id(12), 'segundo', 'text', 'outbound', '{"client_message_id": "temp-inventado"}');
select is(pg_temp.said(), 'conversations update leído hasta el segundo, messages insert', 'contestar también lo deja leído');

-- El envío vuelve a escribir la misma fila.
update public.conversations set title = title, updated_at = clock_timestamp() where id = pg_temp.id(21);
select is(pg_temp.said(), null, 'si sólo se movió la hora no hay nada que decir');

-- Lo que cambia de verdad se avisa como cambio, también si de paso se leyó.
update public.conversations set title = 'Consulta con nombre', updated_at = clock_timestamp() where id = pg_temp.id(21);
select is(pg_temp.said(), 'conversations update', 'un nombre nuevo');
update public.conversations set status = 'resolved', staff_last_read_at = clock_timestamp() where id = pg_temp.id(21);
select is(pg_temp.said(), 'conversations update, messages insert', 'cerrarlo, aunque se haya leído a la vez');
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, title)
values (pg_temp.id(23), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', 'Recién abierto');
select is(pg_temp.said(), 'conversations insert', 'un chat nuevo');

-- La bandeja en una pregunta contesta lo mismo que las tres.
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction)
values (pg_temp.id(33), pg_temp.id(22), pg_temp.id(1), 'tercero', 'text', 'inbound');
create temp table asked as select array[pg_temp.id(21), pg_temp.id(22)] as ids;
grant select on asked to public;
select pg_temp.enters(12);
set local role authenticated;
select is(
  (select public.inbox_changes_v1(ids) from asked),
  (select jsonb_build_object(
     'conversations', (select jsonb_agg(row_) from public.inbox_conversations_by_ids_v1(ids) row_),
     'unread', (select jsonb_agg(to_jsonb(row_)) from public.inbox_unread_counts_by_ids_v1(ids) row_),
     'latest', (select jsonb_agg(to_jsonb(row_)) from public.inbox_latest_messages_v1(ids) row_)) from asked),
  'las tres respuestas, juntas');
select is((select jsonb_array_length(public.inbox_changes_v1(ids) -> 'conversations') from asked), 2, 'los dos chats');
select is((select jsonb_agg(row_ -> 'unread_count' order by (row_ ->> 'unread_count')::integer)
             from asked, jsonb_array_elements(public.inbox_changes_v1(ids) -> 'unread') row_), '[0, 1]'::jsonb, 'y lo que falta leer');
select is((select jsonb_array_length(public.inbox_changes_v1(ids, 'internal') -> 'conversations') from asked), 0, 'con el mismo filtro');
reset role;

-- El vecino no ve nada, y sin entrar tampoco.
select pg_temp.enters(13);
set local role authenticated;
select is((select public.inbox_changes_v1(ids) from asked),
          '{"conversations": [], "unread": [], "latest": []}'::jsonb, 'otro taller no ve estos chats');
reset role;
select ok(not has_function_privilege('anon', 'public.inbox_changes_v1(uuid[], text)', 'execute'), 'sin entrar no se pregunta');

select * from finish();
rollback;
