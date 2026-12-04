-- Read-back of 20261204040000. Fails before the migration and passes after:
-- * the two signatures that took the whole mail are gone, the three rule
--   functions exist and can be inlined, the four reads are still the staff's
--   and the rules nobody's, and a payment can be found by its amount;
-- * on the live mail, the counter answers what the long way answers: the
--   state of every mail and the rule of the lists as it was written before;
-- * on the live mail, one count goes for a mail by its key once or twice per
--   mail that can ask, and for no other (it went three times for every mail).

select 1 / (case when
  to_regprocedure('public.mail_in_view_internal(text, public.mail_messages, jsonb)') is null
  and to_regprocedure('public.mail_message_json_internal(public.mail_messages, boolean)') is null
  and to_regprocedure('public.mail_in_view_internal(text, text, text, timestamptz, timestamptz, boolean, jsonb)') is not null
  and to_regprocedure('public.mail_message_json_internal(uuid, boolean)') is not null
  and (select count(*) = 3 from pg_proc p
        where p.pronamespace = 'public'::regnamespace
          and p.proname in ('mail_can_ask_internal', 'mail_state_matters_internal', 'mail_in_view_internal')
          and p.prolang = (select oid from pg_language where lanname = 'sql')
          and p.proconfig is null and not p.prosecdef)
  and position('stated as materialized' in pg_get_functiondef('public.mail_counts_v2(text)'::regprocedure)) > 0
  and position('mail_can_ask_internal' in pg_get_functiondef('public.mail_message_state_internal(uuid)'::regprocedure)) > 0
  and position('select * into m' in pg_get_functiondef('public.mail_message_state_internal(uuid)'::regprocedure)) = 0
  and not has_function_privilege('authenticated', 'public.mail_can_ask_internal(text, text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_state_matters_internal(text, text, timestamptz, timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_in_view_internal(text, text, text, timestamptz, timestamptz, boolean, jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_message_json_internal(uuid, boolean)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.mail_message_json_internal(uuid, boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.mail_message_state_internal(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mail_counts_v2(text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mail_inbox_v2(text, text, text, integer, timestamptz, text)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mail_message_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mail_record_messages_v1(text, uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_counts_v2(text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_inbox_v2(text, text, text, integer, timestamptz, text)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_message_v1(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.mail_record_messages_v1(text, uuid)', 'EXECUTE')
  and to_regclass('public.idx_sales_payments_tenant_amount_date') is not null
then 1 else 0 end) as la_forma_es_la_nueva;

-- The counter against the long way, as one staff account of one shop that has
-- mail. The account is only named to the session for this read; nothing is
-- written. Without such a shop the check fails instead of passing on nothing.
with staff as materialized (
  select p.tenant_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
   where p.role = 'admin' and coalesce(p.is_active, true)
     and exists (select 1 from public.mail_mailboxes mb where mb.tenant_id = p.tenant_id and mb.is_active)
   order by p.tenant_id, p.user_id
   limit 1
), counted as materialized (
  select s.tenant_id, public.mail_counts_v2() as c
    from staff s
   where s.claims is not null
), long_way as (
  select count(*) filter (where m.archived_at is null
           and m.received_at > now() - interval '45 days'
           and coalesce((x.st->>'actionable')::boolean, false)
           and not coalesce((x.st->>'done')::boolean, false)
           and case when x.st->>'action' = 'remind'
                 then coalesce((x.st->>'overdue')::boolean, false)
                      or (m.direction = 'in' and m.read_at is null and not m.provider_read)
                 else m.direction = 'in' end) as today,
         count(*) filter (where m.archived_at is null
           and x.st->>'action' = 'remind'
           and coalesce((x.st->>'actionable')::boolean, false)
           and not coalesce((x.st->>'done')::boolean, false)) as waiting,
         count(*) filter (where m.read_at is null and not m.provider_read and m.archived_at is null
           and m.direction = 'in' and m.kind not in ('promo', 'noise')) as unread,
         count(*) filter (where m.archived_at is not null
           or (m.kind = 'promo' and m.received_at < now() - interval '7 days')) as archived,
         count(*) as mails
    from counted k
    join public.mail_messages m on m.tenant_id = k.tenant_id
    join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
   cross join lateral (select public.mail_message_state_internal(m.id) as st offset 0) x
   where m.received_at > now() - interval '120 days'
)
select 1 / coalesce((
  select case when
    w.mails > 0
    and (k.c->>'today')::bigint = w.today
    and (k.c->>'waiting')::bigint = w.waiting
    and (k.c->>'unread')::bigint = w.unread
    and (k.c->>'archived')::bigint = w.archived
  then 1 else 0 end
    from counted k cross join long_way w
), 0) as el_contador_da_lo_mismo_que_el_camino_largo;

-- How much one count reads: the lookups of a mail by its key in this
-- transaction, taken right before and right after the count.
with staff as materialized (
  select p.tenant_id,
         set_config('request.jwt.claims',
                    json_build_object('sub', p.user_id, 'role', 'authenticated')::text, true) as claims
    from public.user_profiles p
   where p.role = 'admin' and coalesce(p.is_active, true)
     and exists (select 1 from public.mail_mailboxes mb where mb.tenant_id = p.tenant_id and mb.is_active)
   order by p.tenant_id, p.user_id
   limit 1
), before_count as materialized (
  select s.tenant_id, pg_stat_get_xact_numscans('public.mail_messages_pkey'::regclass) as n
    from staff s
   where s.claims is not null
), counted as materialized (
  select b.tenant_id, public.mail_counts_v2() as c
    from before_count b
), after_count as materialized (
  select k.tenant_id, pg_stat_get_xact_numscans('public.mail_messages_pkey'::regclass) as n
    from counted k
   where k.c is not null
), mail as (
  select count(*) as in_window,
         count(*) filter (where public.mail_state_matters_internal(
           m.kind, m.direction, m.received_at, m.archived_at)) as can_ask
    from after_count a
    join public.mail_messages m on m.tenant_id = a.tenant_id
    join public.mail_mailboxes mb on mb.id = m.mailbox_id and mb.is_active
   where m.received_at > now() - interval '120 days'
)
select 1 / coalesce((
  select case when
    mail.can_ask > 0
    and a.n - b.n between mail.can_ask and 2 * mail.can_ask
  then 1 else 0 end
    from after_count a
    join before_count b on b.tenant_id = a.tenant_id
   cross join mail
), 0) as un_conteo_lee_solo_el_correo_que_puede_pedir_algo;
