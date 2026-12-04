-- La bandeja del chat decide el acceso del personal una vez.
--
-- Cada ERP abierto relee la bandeja cada ~2 minutos: los no leídos
-- (`conversation_unread_counts`), los últimos mensajes de cada conversación
-- (`inbox_latest_messages_v1`) y la lista. Medido el 2026-12-04 con
-- `pg_stat_statements`: 138 ms y 111 ms por lectura las dos primeras, el
-- 11 % de todo el trabajo de la base, de noche y sin nadie escribiendo.
--
-- Con `explain (analyze)` sobre el cuerpo de cada una, como una cuenta de
-- personal y con las 123 conversaciones del taller:
--
-- 1. **El permiso se decidía dos veces.** `20260904000500` ya calcula una vez
--    los talleres donde la cuenta es personal (`staff_tenants`), pero después
--    le preguntaba a `messaging_can_access_conversation` o a
--    `messaging_can_read_conversation_messages` por cada conversación, y esas
--    funciones vuelven a buscar el taller, el perfil y la conversación:
--    ~0,5 ms cada una. 92 de los 134 ms de los no leídos y 59 de los 70 de
--    los últimos mensajes. Para el personal y una conversación de atención de
--    su taller, las dos funciones exigen exactamente lo que `staff_tenants`
--    ya comprobó (taller activo, perfil activo en ese taller): responden
--    siempre que sí.
-- 2. **Contar los no leídos recorría mensajes de toda la tabla.** La
--    condición «después de la marca por número, o por fecha si no hay
--    número» era un `or`, y con un `or` Postgres no puede entrar por el
--    índice de cada conversación: por cada una leía los ~900 mensajes
--    posteriores de TODAS (41 ms). Crece con cada mensaje que se guarda.
-- 3. **Los tres últimos mensajes se sacaban ordenando la conversación
--    entera**: no había un índice en ese orden.
--
-- Lo que cambia, sin cambiar ninguna respuesta:
--
-- * Al personal no se le pregunta por conversación lo que ya se decidió por
--   taller. A todos los demás —un chat interno, un cliente en su propia
--   conversación, una cuenta sin taller— se les sigue preguntando con las
--   mismas funciones de siempre. Es el mismo atajo que `inbox_conversations_v1`
--   usa desde `20260904003000`.
-- * Los no leídos se cuentan por la marca que la conversación tiene: por
--   número con (conversation_id, message_sequence), por fecha con
--   (conversation_id, created_at). Sólo se leen los mensajes sin leer.
-- * Un índice en el orden en que se piden los últimos mensajes.
--
-- Las reglas de acceso (`messaging_can_*`) y las políticas no se tocan.

begin;

create or replace function public.inbox_unread_counts_v1()
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language sql stable security definer
set search_path = pg_catalog, public
as $$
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
      -- El personal ya tiene decidido el acceso a las conversaciones de
      -- atención de su taller (staff_tenants): para ellas la función por
      -- conversación responde siempre que sí. Sólo se le pregunta por las
      -- demás: un chat interno, o un cliente en su propia conversación.
      and ((conversation.type = 'support'
            and exists (select 1 from staff_tenants st where st.tenant_id = conversation.tenant_id))
           or public.messaging_can_access_conversation(conversation.id))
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
    -- Aquí no se pregunta por conversación: una conversación de atención de
    -- un taller de staff_tenants cumple, una por una, todo lo que
    -- messaging_can_read_conversation_messages exige (taller activo, perfil
    -- activo en ese taller).
    where conversation.type = 'support'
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
         coalesce(sum(unread.n), 0)::integer as unread_count
  from marker_scope marker
  cross join lateral (
    select count(*) as n
    from (
      -- Con marca por número: los mensajes posteriores de ESTA conversación,
      -- por su índice (conversation_id, message_sequence).
      select newer.type, newer.message_direction, newer.sender_id
      from public.messages newer
      where marker.read_message_sequence is not null
        and newer.conversation_id = marker.conversation_id
        and newer.tenant_id = marker.tenant_id
        and newer.message_sequence > marker.read_message_sequence
      union all
      -- Sin marca por número: por fecha, con (conversation_id, created_at).
      select newer.type, newer.message_direction, newer.sender_id
      from public.messages newer
      where marker.read_message_sequence is null
        and newer.conversation_id = marker.conversation_id
        and newer.tenant_id = marker.tenant_id
        and newer.created_at > marker.read_at
    ) message
    where coalesce(message.type, 'text') <> 'system'
      and case when marker.conversation_type = 'support' and marker.participant_is_staff
               then message.message_direction = 'inbound'
                    or (message.message_direction is null
                        and (message.sender_id is null
                             or exists (select 1 from public.customers sender_customer
                                        where sender_customer.auth_user_id = message.sender_id
                                          and sender_customer.tenant_id = marker.tenant_id)))
               else message.sender_id is distinct from marker.user_id end
  ) unread
  group by marker.conversation_id, marker.user_id;
$$;

create or replace function public.inbox_latest_messages_v1(p_conversation_ids uuid[])
returns table (
  id uuid, conversation_id uuid, content text, type text, sender_id uuid,
  created_at timestamptz, message_sequence bigint, metadata jsonb,
  message_direction text, external_status text, external_provider text,
  external_message_id text
)
language sql stable security definer
set search_path = pg_catalog, public
as $$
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
  )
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
    -- El personal ya tiene decidido el acceso a las conversaciones de atención
    -- de su taller; a los demás se les pregunta conversación por conversación.
    and ((c.type = 'support'
          and exists (select 1 from staff_tenants st where st.tenant_id = c.tenant_id))
         or public.messaging_can_read_conversation_messages(c.id))
  order by m.conversation_id, m.message_sequence desc nulls last, m.created_at desc nulls last;
$$;

-- Los últimos mensajes de una conversación, en el orden en que se piden.
create index if not exists idx_messages_conversation_latest
  on public.messages (conversation_id, message_sequence desc nulls last, created_at desc nulls last);

revoke all on function public.inbox_unread_counts_v1() from public, anon;
grant execute on function public.inbox_unread_counts_v1() to authenticated, service_role;
revoke all on function public.inbox_latest_messages_v1(uuid[]) from public, anon;
grant execute on function public.inbox_latest_messages_v1(uuid[]) to authenticated, service_role;

commit;
