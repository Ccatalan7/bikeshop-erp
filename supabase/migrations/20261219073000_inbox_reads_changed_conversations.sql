-- R-20. La lectura completa y la de un aviso comparten la selección de filas,
-- los permisos y el cálculo de no leídos. Se conservan las firmas de la app anterior.
-- Verificación: verify_20261219073000_inbox_reads_changed_conversations.sql
-- Recuperación: rollback_20261219073000_inbox_reads_changed_conversations.sql
-- Prueba: supabase/tests/inbox_reads_changed_conversations.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- Aceptar el punto de partida o la versión de esta misma migración.
do $guard$
declare
  changed text;
begin
  select string_agg(e.signature, ', ') into changed
    from (values
      ('public.inbox_conversations_internal(uuid[],boolean,text)', null, '02a2f75898c49549f29aea46f54a1ff0', false),
      ('public.inbox_conversations_v1(text)', 'bebaa178db41fd3e4e50b04f9e0c4df7', '82224e120c28359c767864820e6f1c4b', true),
      ('public.inbox_conversations_by_ids_v1(uuid[],text)', null, '25021bda2500b0782750ebd49f55d70d', true),
      ('public.inbox_unread_counts_internal(uuid[],boolean)', null, '9b5d6ee607e081097c2ced5efa0968fc', false),
      ('public.inbox_unread_counts_v1()', '976a138135f6a194877c126a98a91568', '1d5a20dbfacf5917da0f9a423bc4bbcd', true),
      ('public.inbox_unread_counts_by_ids_v1(uuid[])', null, '525e4cc99685f08bced8ca73953666cb', true)
    ) e(signature, previous, installed, exposed)
    left join pg_proc p on p.oid=to_regprocedure(e.signature)
    left join pg_language l on l.oid=p.prolang
   where (p.oid is null and e.previous is not null)
      or (p.oid is not null and (
             not (l.lanname='sql' and md5(p.prosrc) is not distinct from e.previous
                  or l.lanname=case when e.exposed then 'plpgsql' else 'sql' end
                     and md5(p.prosrc)=e.installed)
          or p.prosecdef<>e.exposed or p.provolatile<>'s' or not p.proretset
          or p.proconfig is distinct from case when e.exposed then array['search_path=pg_catalog, public'] end
          or has_function_privilege('anon',p.oid,'execute')
          or has_function_privilege('authenticated',p.oid,'execute')<>e.exposed));
  if changed is not null then
    raise exception 'Revisar las definiciones de la bandeja que cambiaron: %', changed;
  end if;
end;
$guard$;

-- Sólo las cuatro entradas fijan search_path y los permisos de ejecución.
-- Los auxiliares privados SQL son incorporables en la consulta de cada una.
-- p_all va como literal: aun con un plan genérico la lectura por identificador
-- entra por id = any (...) antes de armar los contextos o contar mensajes.
create or replace function public.inbox_conversations_internal(p_conversation_ids uuid[], p_all boolean, p_type text)
returns setof jsonb
language sql stable security invoker
as $$
  with me as (
    select auth.uid() as user_id
  ),
  -- El mismo criterio de messaging_is_staff_in_tenant, una vez por taller.
  staff_tenants as (
    select profile.tenant_id
    from public.user_profiles profile
    join public.tenants tenant on tenant.id = profile.tenant_id and tenant.is_active is true
    join me on me.user_id = profile.user_id
    where profile.is_active is true
  ),
  scoped as (
    select c.*
    from public.conversations c
    cross join me
    where (p_all or c.id = any (p_conversation_ids))
      and me.user_id is not null
      and (p_type is null or c.type = p_type)
      and (
        (c.type = 'support'
          and (exists (select 1 from staff_tenants st where st.tenant_id = c.tenant_id)
               or public.messaging_can_access_conversation(c.id)))
        or (c.type = 'internal'
          and exists (select 1 from public.conversation_participants p
                      where p.conversation_id = c.id and p.tenant_id = c.tenant_id)
          and public.messaging_can_access_conversation(c.id))
      )
  )
  select to_jsonb(s) || jsonb_build_object(
    'conversation_participants',
    coalesce((select jsonb_agg(jsonb_build_object('user_id', p.user_id))
              from public.conversation_participants p
              where p.conversation_id = s.id and p.tenant_id = s.tenant_id), '[]'::jsonb),
    'conversation_contexts',
    coalesce((select jsonb_agg(to_jsonb(x))
              from public.conversation_contexts x
              where x.conversation_id = s.id and x.tenant_id = s.tenant_id), '[]'::jsonb))
  from scoped s
  order by coalesce(s.last_message_at, s.updated_at) desc nulls last, s.id;
$$;
revoke all on function public.inbox_conversations_internal(uuid[],boolean,text) from public, anon, authenticated, service_role;

create or replace function public.inbox_conversations_v1(p_type text default null)
returns setof jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
begin
  return query select * from public.inbox_conversations_internal(null::uuid[], true, p_type);
end;
$$;

create or replace function public.inbox_conversations_by_ids_v1(p_conversation_ids uuid[], p_type text default null)
returns setof jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
begin
  return query select * from public.inbox_conversations_internal(p_conversation_ids, false, p_type);
end;
$$;
revoke all on function public.inbox_conversations_by_ids_v1(uuid[],text) from public, anon;
grant execute on function public.inbox_conversations_by_ids_v1(uuid[],text) to authenticated, service_role;
comment on function public.inbox_conversations_by_ids_v1(uuid[],text) is
  'Conversaciones visibles de la selección, con los participantes, contextos y orden de la bandeja. Una selección vacía o nula no devuelve filas.';

create or replace function public.inbox_unread_counts_internal(p_conversation_ids uuid[], p_all boolean)
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language sql stable security invoker
as $$
  with me as (
    select auth.uid() as user_id
  ),
  -- El mismo criterio de messaging_is_staff_in_tenant, una vez por taller.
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
    where (p_all or participant.conversation_id = any (p_conversation_ids))
      and participant.tenant_id = conversation.tenant_id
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
    where (p_all or conversation.id = any (p_conversation_ids))
      and conversation.type = 'support'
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
revoke all on function public.inbox_unread_counts_internal(uuid[],boolean) from public, anon, authenticated, service_role;

create or replace function public.inbox_unread_counts_v1()
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
begin
  return query select * from public.inbox_unread_counts_internal(null::uuid[], true);
end;
$$;

create or replace function public.inbox_unread_counts_by_ids_v1(p_conversation_ids uuid[])
returns table (conversation_id uuid, user_id uuid, unread_count integer)
language plpgsql stable security definer
set search_path = pg_catalog, public
as $$
begin
  return query select * from public.inbox_unread_counts_internal(p_conversation_ids, false);
end;
$$;
revoke all on function public.inbox_unread_counts_by_ids_v1(uuid[]) from public, anon;
grant execute on function public.inbox_unread_counts_by_ids_v1(uuid[]) to authenticated, service_role;
comment on function public.inbox_unread_counts_by_ids_v1(uuid[]) is
  'No leídos de la cuenta en las conversaciones indicadas, con la misma marca individual o común que la bandeja. Una selección vacía o nula no devuelve filas.';

commit;
