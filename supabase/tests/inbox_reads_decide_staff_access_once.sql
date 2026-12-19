begin;

select plan(31);

-- La bandeja del chat decide el acceso del personal una vez (20261204050000).
--
-- La prueba fuerte: las dos lecturas tal como estaban (preguntando el permiso
-- conversación por conversación) quedan guardadas aquí como
-- `zz_old_inbox_*`, y las de hoy tienen que responder lo mismo para cada tipo
-- de cuenta. Todo es inventado y se deshace al final.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function public.zz_old_inbox_unread_counts()
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language sql stable security definer
set search_path = pg_catalog, public
as $old$
  with me as (
    select auth.uid() as user_id
  ),
  -- Same predicate as messaging_is_staff_in_tenant, evaluated once.
  staff_tenants as (
    select profile.tenant_id
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
    join me on me.user_id = profile.user_id
    where profile.is_active is true
  ),
  participant_scope as (
    select participant.conversation_id,
           participant.user_id,
           participant.last_read_at,
           participant.last_read_message_sequence,
           conversation.type as conversation_type,
           conversation.tenant_id,
           conversation.staff_last_read_at,
           conversation.staff_last_read_message_sequence,
           exists (select 1 from staff_tenants st where st.tenant_id = conversation.tenant_id) as participant_is_staff
    from public.conversation_participants participant
    join public.conversations conversation on conversation.id = participant.conversation_id
    join me on me.user_id = participant.user_id
    where participant.tenant_id = conversation.tenant_id
      and public.messaging_can_access_conversation(conversation.id)
    union all
    select conversation.id as conversation_id,
           me.user_id,
           null::timestamptz as last_read_at,
           null::bigint as last_read_message_sequence,
           conversation.type as conversation_type,
           conversation.tenant_id,
           conversation.staff_last_read_at,
           conversation.staff_last_read_message_sequence,
           true as participant_is_staff
    from public.conversations conversation
    join staff_tenants st on st.tenant_id = conversation.tenant_id
    cross join me
    where conversation.type = 'support'
      and public.messaging_can_read_conversation_messages(conversation.id)
      and not exists (
        select 1 from public.conversation_participants participant
        where participant.conversation_id = conversation.id
          and participant.tenant_id = conversation.tenant_id
          and participant.user_id = me.user_id)
  ),
  marker_scope as (
    select ps.*,
           case when ps.conversation_type = 'support' and ps.participant_is_staff
                then greatest(ps.last_read_message_sequence, ps.staff_last_read_message_sequence)
                else ps.last_read_message_sequence end as read_message_sequence,
           case when ps.conversation_type = 'support' and ps.participant_is_staff
                     and ps.last_read_message_sequence is null and ps.staff_last_read_message_sequence is null
                then greatest(coalesce(ps.last_read_at, '1970-01-01 00:00:00+00'::timestamptz),
                              coalesce(ps.staff_last_read_at, '1970-01-01 00:00:00+00'::timestamptz))
                when ps.conversation_type = 'support' and ps.participant_is_staff
                     and coalesce(ps.staff_last_read_message_sequence, -1::bigint) >= coalesce(ps.last_read_message_sequence, -1::bigint)
                then coalesce(ps.staff_last_read_at, '1970-01-01 00:00:00+00'::timestamptz)
                else coalesce(ps.last_read_at, '1970-01-01 00:00:00+00'::timestamptz) end as read_at
    from participant_scope ps
  )
  select marker.conversation_id,
         marker.user_id,
         coalesce(count(message.id), 0)::integer as unread_count
  from marker_scope marker
  left join public.messages message
    on message.conversation_id = marker.conversation_id
   and message.tenant_id = marker.tenant_id
   and ((marker.read_message_sequence is not null and message.message_sequence > marker.read_message_sequence)
        or (marker.read_message_sequence is null and message.created_at > marker.read_at))
   and coalesce(message.type, 'text') <> 'system'
   and case when marker.conversation_type = 'support' and marker.participant_is_staff
            then message.message_direction = 'inbound'
                 or (message.message_direction is null
                     and (message.sender_id is null
                          or exists (select 1 from public.customers sender_customer
                                     where sender_customer.auth_user_id = message.sender_id
                                       and sender_customer.tenant_id = marker.tenant_id)))
            else message.sender_id is distinct from marker.user_id end
  group by marker.conversation_id, marker.user_id;
$old$;

create function public.zz_old_inbox_latest_messages(p_conversation_ids uuid[])
returns table (
  id uuid, conversation_id uuid, content text, type text, sender_id uuid,
  created_at timestamptz, message_sequence bigint, metadata jsonb,
  message_direction text, external_status text, external_provider text,
  external_message_id text
)
language sql stable security definer
set search_path = pg_catalog, public
as $old$
  -- Three per conversation: the client skips WhatsApp companion rows itself.
  select m.id, m.conversation_id, m.content, m.type, m.sender_id, m.created_at,
         m.message_sequence, m.metadata, m.message_direction, m.external_status,
         m.external_provider, m.external_message_id
  from unnest(coalesce(p_conversation_ids, '{}'::uuid[])) as wanted(conversation_id)
  join public.conversations c on c.id = wanted.conversation_id
  cross join lateral (
    select x.* from public.messages x
    where x.conversation_id = c.id and x.tenant_id = c.tenant_id
    order by x.message_sequence desc nulls last, x.created_at desc nulls last
    limit 3
  ) m
  where auth.uid() is not null
    and cardinality(p_conversation_ids) <= 500
    and public.messaging_can_read_conversation_messages(c.id)
  order by m.conversation_id, m.message_sequence desc nulls last, m.created_at desc nulls last;
$old$;
grant execute on function public.zz_old_inbox_unread_counts() to authenticated;
grant execute on function public.zz_old_inbox_latest_messages(uuid[]) to authenticated;

-- Dos talleres activos y uno apagado. En A: una persona del taller, otra con
-- el perfil apagado, y dos clientes con cuenta. En B: una persona del taller.
insert into public.tenants (id, shop_name, is_active) values
  ('5f760000-0000-4000-8000-000000000001', 'Bandeja A', true),
  ('5f760000-0000-4000-8000-000000000002', 'Bandeja B', true),
  ('5f760000-0000-4000-8000-000000000003', 'Bandeja apagada', false);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id, 'authenticated', 'authenticated', email, '', now(), '{}', '{}', now(), now()
  from (values
    ('5f760000-0000-4000-8000-000000000091'::uuid, 'bandeja-personal-a@example.invalid'),
    ('5f760000-0000-4000-8000-000000000092'::uuid, 'bandeja-apagado-a@example.invalid'),
    ('5f760000-0000-4000-8000-000000000093'::uuid, 'bandeja-personal-b@example.invalid'),
    ('5f760000-0000-4000-8000-000000000094'::uuid, 'bandeja-cliente-1@example.invalid'),
    ('5f760000-0000-4000-8000-000000000095'::uuid, 'bandeja-cliente-2@example.invalid'),
    ('5f760000-0000-4000-8000-000000000096'::uuid, 'bandeja-taller-apagado@example.invalid'),
    ('5f760000-0000-4000-8000-000000000097'::uuid, 'bandeja-colega-a@example.invalid')
  ) as people(id, email);
delete from public.user_profiles where user_id in (
  '5f760000-0000-4000-8000-000000000091', '5f760000-0000-4000-8000-000000000092', '5f760000-0000-4000-8000-000000000093', '5f760000-0000-4000-8000-000000000094', '5f760000-0000-4000-8000-000000000095', '5f760000-0000-4000-8000-000000000096', '5f760000-0000-4000-8000-000000000097');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5f760000-0000-4000-8000-000000000091', '5f760000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5f760000-0000-4000-8000-000000000092', '5f760000-0000-4000-8000-000000000001', 'mechanic', '{}', false),
  ('5f760000-0000-4000-8000-000000000093', '5f760000-0000-4000-8000-000000000002', 'admin', '{}', true),
  ('5f760000-0000-4000-8000-000000000096', '5f760000-0000-4000-8000-000000000003', 'admin', '{}', true),
  ('5f760000-0000-4000-8000-000000000097', '5f760000-0000-4000-8000-000000000001', 'mechanic', '{}', true);

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, email, auth_user_id, is_active) values
  ('5f760000-0000-4000-8000-000000000011', '5f760000-0000-4000-8000-000000000001', 'Cliente Bandeja Uno', 'bandeja-cliente-1@example.invalid', '5f760000-0000-4000-8000-000000000094', true),
  ('5f760000-0000-4000-8000-000000000012', '5f760000-0000-4000-8000-000000000001', 'Cliente Bandeja Dos', 'bandeja-cliente-2@example.invalid', '5f760000-0000-4000-8000-000000000095', true);
set local session_replication_role = origin;

-- Conversaciones: de atención en A (con el cliente 1 de participante, con el
-- cliente 2 de creador, por WhatsApp sin cuenta, con la persona del taller
-- de participante, y la de un proveedor), un chat interno de A, una de
-- atención en B y una en el taller apagado.
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by) values
  ('5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000001', 'support', 'website_portal', 'customer', 'Cliente 1', 'active', '5f760000-0000-4000-8000-000000000094'),
  ('5f760000-0000-4000-8000-000000000042', '5f760000-0000-4000-8000-000000000001', 'support', 'website_portal', 'customer', 'Cliente 2', 'active', '5f760000-0000-4000-8000-000000000095'),
  ('5f760000-0000-4000-8000-000000000043', '5f760000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'customer', 'WhatsApp', 'active', null),
  ('5f760000-0000-4000-8000-000000000044', '5f760000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'customer', 'Con participante', 'active', null),
  ('5f760000-0000-4000-8000-000000000045', '5f760000-0000-4000-8000-000000000001', 'internal', 'internal', 'internal', 'Interno', 'active', '5f760000-0000-4000-8000-000000000091'),
  ('5f760000-0000-4000-8000-000000000046', '5f760000-0000-4000-8000-000000000002', 'support', 'whatsapp', 'customer', 'De B', 'active', null),
  ('5f760000-0000-4000-8000-000000000047', '5f760000-0000-4000-8000-000000000003', 'support', 'whatsapp', 'customer', 'Del apagado', 'active', null),
  ('5f760000-0000-4000-8000-000000000048', '5f760000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'supplier', 'Proveedor', 'active', null);
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role, last_read_at) values
  ('5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000094', '5f760000-0000-4000-8000-000000000001', 'member', now() - interval '2 days'),
  ('5f760000-0000-4000-8000-000000000044', '5f760000-0000-4000-8000-000000000091', '5f760000-0000-4000-8000-000000000001', 'admin', now() - interval '2 days'),
  ('5f760000-0000-4000-8000-000000000045', '5f760000-0000-4000-8000-000000000091', '5f760000-0000-4000-8000-000000000001', 'admin', now() - interval '2 days'),
  ('5f760000-0000-4000-8000-000000000045', '5f760000-0000-4000-8000-000000000097', '5f760000-0000-4000-8000-000000000001', 'member', null),
  -- Un cliente puesto de participante en la conversación de un proveedor:
  -- no la ve.
  ('5f760000-0000-4000-8000-000000000048', '5f760000-0000-4000-8000-000000000095', '5f760000-0000-4000-8000-000000000001', 'member', null);

-- Mensajes: entrantes y salientes, uno de sistema, uno del cliente con
-- cuenta sin dirección, y una conversación larga para «los tres últimos».
insert into public.messages (id, conversation_id, tenant_id, sender_id, content, type, metadata, message_direction)
select gen_random_uuid(), c.id, c.tenant_id,
       case when n % 4 = 0 then '5f760000-0000-4000-8000-000000000091'::uuid when c.id = '5f760000-0000-4000-8000-000000000041' and n % 4 = 1 then '5f760000-0000-4000-8000-000000000094'::uuid end,
       'mensaje ' || n,
       case when n = 3 then 'system' else 'text' end,
       '{}'::jsonb,
       case when n % 4 = 0 then 'outbound' when c.id = '5f760000-0000-4000-8000-000000000041' and n % 4 = 1 then null else 'inbound' end
  from public.conversations c
 cross join generate_series(1, 9) n
 where c.id in ('5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000042', '5f760000-0000-4000-8000-000000000043', '5f760000-0000-4000-8000-000000000044', '5f760000-0000-4000-8000-000000000046', '5f760000-0000-4000-8000-000000000047', '5f760000-0000-4000-8000-000000000048');
insert into public.messages (id, conversation_id, tenant_id, sender_id, content, type, metadata)
select gen_random_uuid(), '5f760000-0000-4000-8000-000000000045', '5f760000-0000-4000-8000-000000000001',
       case when n % 2 = 0 then '5f760000-0000-4000-8000-000000000091'::uuid else '5f760000-0000-4000-8000-000000000097'::uuid end, 'interno ' || n, 'text', '{}'::jsonb
  from generate_series(1, 40) n;

-- Marcas de lectura de las dos formas: por número en una, por fecha en otra,
-- y dos conversaciones que el taller nunca leyó.
update public.conversations
   set staff_last_read_message_sequence = (
         select m.message_sequence from public.messages m
          where m.conversation_id = '5f760000-0000-4000-8000-000000000043' order by m.message_sequence offset 4 limit 1),
       staff_last_read_at = now()
 where id = '5f760000-0000-4000-8000-000000000043';
-- Un mensaje que manda el taller mueve su marca: se dejan a mano, después.
update public.conversations
   set staff_last_read_message_sequence = null, staff_last_read_at = null
 where id in ('5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000044');
update public.conversations
   set staff_last_read_message_sequence = null, staff_last_read_at = now() + interval '1 hour'
 where id = '5f760000-0000-4000-8000-000000000042';
update public.conversation_participants
   set last_read_message_sequence = (
         select m.message_sequence from public.messages m
          where m.conversation_id = '5f760000-0000-4000-8000-000000000045' order by m.message_sequence offset 29 limit 1)
 where conversation_id = '5f760000-0000-4000-8000-000000000045' and user_id = '5f760000-0000-4000-8000-000000000091';

create temporary table every_conversation on commit drop as
select array_agg(id) as ids from public.conversations where id::text like '5f760000-%';
grant select on every_conversation to authenticated;

-- Compara, para una cuenta, lo de antes con lo de hoy. Devuelve cuántas filas
-- respondió y cuántas difieren en cada lectura.
create function public.zz_inbox_compare(p_user uuid)
returns table (unread_rows bigint, unread_diff bigint, latest_rows bigint, latest_diff bigint)
language plpgsql
set search_path = pg_catalog, public
as $cmp$
begin
  perform set_config('request.jwt.claims',
    case when p_user is null then '{}' else json_build_object('sub', p_user, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
  return query
  with old_u as (select * from public.zz_old_inbox_unread_counts()),
       new_u as (select * from public.inbox_unread_counts_v1()),
       old_l as (select * from public.zz_old_inbox_latest_messages((select ids from every_conversation))),
       new_l as (select * from public.inbox_latest_messages_v1((select ids from every_conversation)))
  select (select count(*) from new_u),
         (select count(*) from (
            (select * from old_u except select * from new_u)
            union all
            (select * from new_u except select * from old_u)) d),
         (select count(*) from new_l),
         (select count(*) from (
            (select l.id, l.conversation_id, l.content, l.message_sequence from old_l l
             except select l.id, l.conversation_id, l.content, l.message_sequence from new_l l)
            union all
            (select l.id, l.conversation_id, l.content, l.message_sequence from new_l l
             except select l.id, l.conversation_id, l.content, l.message_sequence from old_l l)) d);
end;
$cmp$;
grant execute on function public.zz_inbox_compare(uuid) to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------------------
-- 1. Cada tipo de cuenta recibe lo mismo que antes
-- ---------------------------------------------------------------------------
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000091')), 0::bigint,
  'the staff of shop A gets what it got before');
select ok((select unread_rows = 6 and latest_rows = 18 from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000091')),
  'and that is its six conversations (five of support, one internal) with three messages each');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000097')), 0::bigint,
  'a second person of shop A too');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000092')), 0::bigint,
  'someone whose profile is off gets what they got before');
select ok((select unread_rows = 0 and latest_rows = 0 from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000092')),
  'which is nothing');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000093')), 0::bigint,
  'the staff of shop B gets what it got before');
select ok((select unread_rows = 1 and latest_rows = 3 from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000093')),
  'which is only the conversation of shop B');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000096')), 0::bigint,
  'the staff of a shop that is off gets what it got before');
select ok((select unread_rows = 0 and latest_rows = 0 from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000096')),
  'which is nothing: a shop that is off decides nothing');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000094')), 0::bigint,
  'a customer who takes part in a conversation gets what they got before');
select ok((select unread_rows = 1 and latest_rows = 3 from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000094')),
  'which is their own conversation and no other');
select is((select unread_diff + latest_diff from public.zz_inbox_compare('5f760000-0000-4000-8000-000000000095')), 0::bigint,
  'a customer who only started a conversation gets what they got before');
select is((select unread_diff + latest_diff from public.zz_inbox_compare(null)), 0::bigint,
  'and a session without an account gets what it got before');
select ok((select unread_rows = 0 and latest_rows = 0 from public.zz_inbox_compare(null)),
  'which is nothing');

-- ---------------------------------------------------------------------------
-- 2. Lo que no puede pasar, dicho de frente
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000093","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000093', true);
select is((select count(*) from public.inbox_latest_messages_v1((select ids from every_conversation))
            where conversation_id <> '5f760000-0000-4000-8000-000000000046'), 0::bigint,
  'the staff of shop B reads no message of shop A, whatever ids it asks for');
select is((select count(*) from public.conversation_unread_counts where conversation_id <> '5f760000-0000-4000-8000-000000000046'), 0::bigint,
  'and counts none of them');

select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000095","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000095', true);
select is((select count(*) from public.inbox_latest_messages_v1(array['5f760000-0000-4000-8000-000000000041', '5f760000-0000-4000-8000-000000000043', '5f760000-0000-4000-8000-000000000044', '5f760000-0000-4000-8000-000000000045', '5f760000-0000-4000-8000-000000000048']::uuid[])),
  0::bigint, 'a customer reads no conversation of another customer, of WhatsApp, of the staff or of a supplier, even listed in it');

select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000097","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000097', true);
select is((select count(*) from public.inbox_latest_messages_v1(array['5f760000-0000-4000-8000-000000000046', '5f760000-0000-4000-8000-000000000047']::uuid[])), 0::bigint,
  'the staff of shop A reads nothing of shop B or of the shop that is off');

-- ---------------------------------------------------------------------------
-- 3. Los números, dichos de frente
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"5f760000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5f760000-0000-4000-8000-000000000091', true);
-- 9 mensajes por conversación: 2 salientes (4 y 8), 1 de sistema (3) y 6 del
-- cliente. El taller nunca leyó la 41 ni la 44; leyó la 42 entera (por
-- fecha) y la 43 hasta su quinto mensaje (por número).
select is((select unread_count from public.conversation_unread_counts where conversation_id = '5f760000-0000-4000-8000-000000000041'), 6,
  'never read by the shop: every customer message counts, with or without a direction');
select is((select unread_count from public.conversation_unread_counts where conversation_id = '5f760000-0000-4000-8000-000000000042'), 0,
  'read by date: nothing left');
select is((select unread_count from public.conversation_unread_counts where conversation_id = '5f760000-0000-4000-8000-000000000043'), 3,
  'read up to a message number: only the customer messages after it (6, 7 and 9)');
select is((select unread_count from public.conversation_unread_counts where conversation_id = '5f760000-0000-4000-8000-000000000045'), 5,
  'an internal chat counts what the others wrote after my mark');
select is((select array_agg(content order by message_sequence desc)
             from public.inbox_latest_messages_v1(array['5f760000-0000-4000-8000-000000000045']::uuid[])),
  array['interno 40', 'interno 39', 'interno 38'], 'the three latest, newest first');
reset role;

-- ---------------------------------------------------------------------------
-- 4. Cuánto lee: el acceso del personal no se pregunta por conversación
-- ---------------------------------------------------------------------------
-- Cada función de acceso vuelve a mirar el taller (`tenants`) dos o tres
-- veces por llamada, y la bandeja sólo lo mira para armar staff_tenants: las
-- lecturas de esa tabla en la transacción cuentan cuántas veces se preguntó
-- el permiso. Con 60 conversaciones de atención más, la bandeja del personal
-- no puede preguntar una por una.
reset role;
create function public.zz_tenant_reads() returns bigint
language sql volatile set search_path = pg_catalog
as $reads$
  select (coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0))::bigint
    from pg_stat_xact_all_tables t
   where t.schemaname = 'public' and t.relname = 'tenants'
$reads$;
grant execute on function public.zz_tenant_reads() to authenticated;
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by)
select gen_random_uuid(), '5f760000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'customer', 'Extra ' || n, 'active', null
  from generate_series(1, 60) n;
create temporary table key_lookups on commit drop as
select 0::bigint as new_unread, 0::bigint as old_unread, 0::bigint as new_latest, 0::bigint as old_latest,
       0::bigint as mark, 0::bigint as seen;
grant select, update on key_lookups to authenticated;
create temporary table shop_a on commit drop as
select array_agg(id) as ids from public.conversations where tenant_id = '5f760000-0000-4000-8000-000000000001';
grant select on shop_a to authenticated;
set local role authenticated;
update key_lookups set mark = public.zz_tenant_reads();
update key_lookups set seen = (select count(*) from public.inbox_unread_counts_v1());
update key_lookups set new_unread = public.zz_tenant_reads() - mark;
select is((select seen from key_lookups), 66::bigint, 'the staff sees its 66 conversations');
update key_lookups set mark = public.zz_tenant_reads();
update key_lookups set seen = (select count(*) from public.zz_old_inbox_unread_counts());
update key_lookups set old_unread = public.zz_tenant_reads() - mark;
update key_lookups set mark = public.zz_tenant_reads();
update key_lookups set seen = (select count(distinct conversation_id) from public.inbox_latest_messages_v1((select ids from shop_a)));
update key_lookups set new_latest = public.zz_tenant_reads() - mark;
update key_lookups set mark = public.zz_tenant_reads();
update key_lookups set seen = (select count(distinct conversation_id) from public.zz_old_inbox_latest_messages((select ids from shop_a)));
update key_lookups set old_latest = public.zz_tenant_reads() - mark;
select ok((select new_unread <= 15 and old_unread - new_unread >= 100 from key_lookups),
  'counting unread looks at the shop a handful of times; it looked several times per conversation');
select ok((select new_latest <= 15 and old_latest - new_latest >= 100 from key_lookups),
  'and so do the latest messages');
reset role;

-- ---------------------------------------------------------------------------
-- 5. La forma
-- ---------------------------------------------------------------------------
-- 073000. La lista y el aviso comparten la selección y el cálculo de la marca.
with paths as (
  select pg_get_functiondef('public.inbox_unread_counts_v1()'::regprocedure) as whole,
         pg_get_functiondef('public.inbox_unread_counts_by_ids_v1(uuid[])'::regprocedure) as changed,
         pg_get_functiondef('public.inbox_unread_counts_internal(uuid[],boolean)'::regprocedure) as common
)
select ok(position('public.inbox_unread_counts_internal(null::uuid[], true)' in whole) > 0
      and position('public.inbox_unread_counts_internal(p_conversation_ids, false)' in changed) > 0
      and position('public.messaging_can_read_conversation_messages(' in common) = 0
      and position('exists (select 1 from staff_tenants st where st.tenant_id = conversation.tenant_id))' in common) > 0
      and position('or public.messaging_can_access_conversation(conversation.id)' in common) > 0,
  'the unread count asks per conversation only for whoever is not the staff of that shop') from paths;
select ok(position('or public.messaging_can_read_conversation_messages(c.id)' in
                   pg_get_functiondef('public.inbox_latest_messages_v1(uuid[])'::regprocedure)) > 0,
  'the latest messages keep asking per conversation for everyone else');
select ok(to_regclass('public.idx_messages_conversation_latest') is not null,
  'the latest messages of a conversation have an index in the order they are asked for');
select ok(not has_function_privilege('anon', 'public.inbox_unread_counts_v1()', 'EXECUTE')
      and not has_function_privilege('anon', 'public.inbox_latest_messages_v1(uuid[])', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.inbox_unread_counts_v1()', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.inbox_latest_messages_v1(uuid[])', 'EXECUTE'),
  'the two reads stay for signed-in accounts only');
select ok((select prosecdef from pg_proc where oid = 'public.inbox_unread_counts_v1()'::regprocedure)
      and (select prosecdef from pg_proc where oid = 'public.inbox_latest_messages_v1(uuid[])'::regprocedure),
  'and still decide access themselves');

select * from finish();
rollback;
