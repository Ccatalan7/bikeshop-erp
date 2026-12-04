-- Read-back of 20261204050000. Fails before the migration and passes after:
-- * the two inbox reads ask the per-conversation permission only for whoever
--   is not the staff of that shop, the latest messages have their index, and
--   the reads are still for signed-in accounts only;
-- * on the live chat, as one staff account, the unread counts are exactly
--   what the text of before answers (kept here, asking conversation by
--   conversation);
-- * on the live chat, one read of the inbox looks at the shop a handful of
--   times, not several times per conversation.
-- The staff account is only named to the session for these reads; nothing is
-- written. Without a shop with chat the checks fail instead of passing on
-- nothing.

select 1 / (case when
  position('public.messaging_can_read_conversation_messages(' in
           pg_get_functiondef('public.inbox_unread_counts_v1()'::regprocedure)) = 0
  and position('or public.messaging_can_access_conversation(conversation.id)' in
               pg_get_functiondef('public.inbox_unread_counts_v1()'::regprocedure)) > 0
  and position('newer.message_sequence > marker.read_message_sequence' in
               pg_get_functiondef('public.inbox_unread_counts_v1()'::regprocedure)) > 0
  and position('or public.messaging_can_read_conversation_messages(c.id)' in
               pg_get_functiondef('public.inbox_latest_messages_v1(uuid[])'::regprocedure)) > 0
  and position('staff_tenants' in
               pg_get_functiondef('public.inbox_latest_messages_v1(uuid[])'::regprocedure)) > 0
  and to_regclass('public.idx_messages_conversation_latest') is not null
  and not has_function_privilege('anon', 'public.inbox_unread_counts_v1()', 'EXECUTE')
  and not has_function_privilege('anon', 'public.inbox_latest_messages_v1(uuid[])', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.inbox_unread_counts_v1()', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.inbox_latest_messages_v1(uuid[])', 'EXECUTE')
  and (select prosecdef from pg_proc where oid = 'public.inbox_unread_counts_v1()'::regprocedure)
  and (select prosecdef from pg_proc where oid = 'public.inbox_latest_messages_v1(uuid[])'::regprocedure)
then 1 else 0 end) as la_forma_es_la_nueva;

with staff as materialized (
  select p.tenant_id, p.user_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
    join public.tenants t on t.id = p.tenant_id and t.is_active is true
   where p.role = 'admin' and p.is_active is true
     and exists (select 1 from public.conversations c where c.tenant_id = p.tenant_id and c.type = 'support')
   order by p.tenant_id, p.user_id
   limit 1
),
me as (
  select auth.uid() as user_id from staff where claims is not null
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
    select ps.conversation_id, ps.user_id, ps.last_read_at, ps.last_read_message_sequence, ps.conversation_type, ps.tenant_id, ps.staff_last_read_at, ps.staff_last_read_message_sequence, ps.participant_is_staff,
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
  ),
before_text as (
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
  group by marker.conversation_id, marker.user_id
),
today as materialized (
  select u.conversation_id, u.user_id, u.unread_count
    from me, public.inbox_unread_counts_v1() u
   where me.user_id is not null
)
select 1 / coalesce((
  select case when
    (select count(*) from today) > 0
    and (select count(*) from before_text) = (select count(*) from today)
    and not exists (select b.conversation_id, b.user_id, b.unread_count from before_text b
                    except select t.conversation_id, t.user_id, t.unread_count from today t)
    and not exists (select t.conversation_id, t.user_id, t.unread_count from today t
                    except select b.conversation_id, b.user_id, b.unread_count from before_text b)
  then 1 else 0 end
), 0) as los_no_leidos_son_los_de_antes;

with staff as materialized (
  select p.tenant_id, p.user_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
    join public.tenants t on t.id = p.tenant_id and t.is_active is true
   where p.role = 'admin' and p.is_active is true
     and exists (select 1 from public.conversations c where c.tenant_id = p.tenant_id and c.type = 'support')
   order by p.tenant_id, p.user_id
   limit 1
),
shop as materialized (
  select s.tenant_id, array_agg(c.id) as ids,
         (select coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)
            from pg_stat_xact_all_tables t where t.schemaname = 'public' and t.relname = 'tenants') as reads_0
    from staff s
    join public.conversations c on c.tenant_id = s.tenant_id
   where s.claims is not null
   group by s.tenant_id
),
unread as materialized (
  select count(*) as n from shop, public.inbox_unread_counts_v1() u where shop.ids is not null
),
after_unread as materialized (
  select u.n,
         (select coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)
            from pg_stat_xact_all_tables t where t.schemaname = 'public' and t.relname = 'tenants') as reads_1
    from unread u
),
latest as materialized (
  select count(distinct l.conversation_id) as n
    from after_unread a, shop, public.inbox_latest_messages_v1(shop.ids) l
   where a.n is not null
),
after_latest as materialized (
  select l.n,
         (select coalesce(t.seq_scan, 0) + coalesce(t.idx_scan, 0)
            from pg_stat_xact_all_tables t where t.schemaname = 'public' and t.relname = 'tenants') as reads_2
    from latest l
)
select 1 / coalesce((
  select case when
    a.n > 20 and l.n > 20
    and a.reads_1 - shop.reads_0 between 1 and 15
    and l.reads_2 - a.reads_1 between 1 and 15
  then 1 else 0 end
    from shop, after_unread a, after_latest l
), 0) as la_bandeja_mira_el_taller_un_punado_de_veces;
