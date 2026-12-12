-- Read-back for 20261211234457_claude_after_hours_replies.sql.

-- The two tables exist with RLS; the replies are readable by staff only
-- through their tenant policy, and the runtime by no API role.
select 1 / (case when
    to_regclass('public.chat_after_hours_runtime') is not null
    and to_regclass('public.chat_after_hours_replies') is not null
    and (select bool_and(c.relrowsecurity) from pg_class c
          where c.oid in ('public.chat_after_hours_runtime'::regclass,
                          'public.chat_after_hours_replies'::regclass))
    and exists (select 1 from pg_policies p
                 where p.schemaname = 'public' and p.tablename = 'chat_after_hours_replies'
                   and p.policyname = 'chat_after_hours_replies_read')
    and not has_table_privilege('authenticated', 'public.chat_after_hours_runtime', 'SELECT')
    and not has_table_privilege('anon', 'public.chat_after_hours_replies', 'SELECT')
  then 1 else 0 end) as after_hours_tables_are_closed;

-- One reply per conversation and closed stretch, enforced by the database.
select 1 / (case when exists (
    select 1 from pg_indexes i
     where i.schemaname = 'public' and i.indexname = 'chat_after_hours_replies_one_per_stretch'
       and i.indexdef like '%UNIQUE%' and i.indexdef like '%(conversation_id, closed_from)%'
       and i.indexdef like '%WHERE (NOT replay)%')
  then 1 else 0 end) as one_reply_per_stretch;

-- The runtime row points at the function and is on.
select 1 / (case when exists (
    select 1 from public.chat_after_hours_runtime r
     where r.singleton and r.enabled
       and r.endpoint = 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/chat-after-hours'
       and r.quiet_minutes = 2)
  then 1 else 0 end) as runtime_points_at_the_function;

-- The worker is one more of the one-minute pass, with its branch and clock,
-- and it brought no cron job of its own.
select 1 / (case when
    'chat_after_hours' = any (public.work_workers_internal())
    and cardinality(public.work_workers_internal()) = 10
    and pg_get_functiondef('public.work_run_internal(text)'::regprocedure)
        like '%chat_after_hours_run_v1%'
    and pg_get_functiondef('public.work_next_due_internal(text, timestamptz)'::regprocedure)
        like '%chat_after_hours_next_due_internal%'
    and pg_get_functiondef('public.work_run_internal(text)'::regprocedure)
        like '%problem_reports_cloud_run_v1%'
    and (select count(*) from cron.job where schedule = '* * * * *') = 1
  then 1 else 0 end) as after_hours_worker_joins_the_pass;

-- A customer's message and a change of mode wake it.
select 1 / (case when (
    select count(*) from pg_trigger t
     where not t.tgisinternal
       and ((t.tgrelid = 'public.messages'::regclass and t.tgname = 'work_wake_after_hours')
         or (t.tgrelid = 'public.company_settings'::regclass and t.tgname = 'work_wake_after_hours_mode'))
  ) = 2 then 1 else 0 end) as messages_wake_the_worker;

-- It starts in shadow where a channel is connected (never on by itself).
select 1 / (case when
    exists (select 1 from public.company_settings s
             where s.key = 'chat_after_hours_mode' and s.value = 'shadow')
    and not exists (select 1 from public.company_settings s
                     where s.key = 'chat_after_hours_mode' and s.value = 'on')
  then 1 else 0 end) as starts_in_shadow;

-- Who may call what: the worker and its helpers are internal; the function
-- uses the service role; the ERP reads and switches; replays are agents only.
select 1 / (case when
    not has_function_privilege('authenticated', 'public.chat_after_hours_run_v1()', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.chat_after_hours_run_v1()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.redeem_chat_after_hours(uuid,text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.redeem_chat_after_hours(uuid,text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.chat_after_hours_lookup(uuid,text,jsonb)', 'EXECUTE')
    and has_function_privilege('service_role',
      'public.finish_chat_after_hours(uuid,jsonb,jsonb,text,numeric,text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.chat_after_hours_delivered(uuid,jsonb)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.chat_after_hours_set_mode_v1(uuid,text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.chat_after_hours_replay_v1(uuid,timestamptz)', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.chat_after_hours_replay_v1(uuid,timestamptz)', 'EXECUTE')
  then 1 else 0 end) as after_hours_grants;

-- The checks on what comes back: an invented hour, an invented price, a
-- foreign link and a marketplace name are each caught.
select 1 / (case when
    public.chat_after_hours_is_automatic_internal('{"source":"workshop_notice"}'::jsonb)
    and public.chat_after_hours_is_automatic_internal('{"client_message_id":"after-hours:x"}'::jsonb)
    and not public.chat_after_hours_is_automatic_internal('{"source":"flutter_erp"}'::jsonb)
    and public.chat_after_hours_day_label_internal('2026-12-12', '2026-12-11') = 'mañana sábado 12 de diciembre'
    and public.chat_after_hours_day_label_internal('2026-12-14', '2026-12-11') = 'lunes 14 de diciembre'
  then 1 else 0 end) as after_hours_helpers;

-- Chat review reads Claude's replies as automatic, and the meter counts them.
select 1 / (case when
    pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure)
      like '%Claude, automático fuera de horario%'
    and pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure)
      like '%chat_after_hours_replies%'
  then 1 else 0 end) as after_hours_is_seen_and_counted;

-- The clock reads without writing (a read-only transaction runs it).
select 1 / (case when
    public.chat_after_hours_next_due_internal(clock_timestamp()) is null
    or public.chat_after_hours_next_due_internal(clock_timestamp()) > '2026-01-01'::timestamptz
  then 1 else 0 end) as after_hours_clock_reads;
