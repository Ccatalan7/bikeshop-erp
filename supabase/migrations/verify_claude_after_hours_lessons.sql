-- Read-back for 20261211234846_claude_after_hours_lessons.sql.

-- A tap on a button is recognised and does not wake Claude.
select 1 / (case when
    public.chat_after_hours_is_tap_internal('{"raw_payload":{"message":{"type":"button"}}}'::jsonb)
    and public.chat_after_hours_is_tap_internal('{"raw_payload":{"message":{"type":"interactive"}}}'::jsonb)
    and public.chat_after_hours_is_tap_internal('{"whatsapp_job_action":{"action":"approve_quote"}}'::jsonb)
    and not public.chat_after_hours_is_tap_internal('{"raw_payload":{"message":{"type":"text"}}}'::jsonb)
    and pg_get_functiondef('public.chat_after_hours_pending_internal(timestamptz)'::regprocedure)
        like '%chat_after_hours_is_tap_internal(message.metadata)%'
    and pg_get_functiondef('public.chat_after_hours_replay_v1(uuid,timestamptz)'::regprocedure)
        like '%chat_after_hours_is_tap_internal(message.metadata)%'
  then 1 else 0 end) as taps_do_not_wake_claude;

-- An hour is written with a colon: a size like 1.75-2.40 is no hour.
select 1 / (case when
    pg_get_functiondef('public.chat_after_hours_check_internal(public.chat_after_hours_replies,text)'::regprocedure)
      like '%([0-9]{1,2}):([0-5][0-9])%'
    and pg_get_functiondef('public.chat_after_hours_check_internal(public.chat_after_hours_replies,text)'::regprocedure)
      not like '%[:.]([0-5][0-9])%'
  then 1 else 0 end) as hours_need_a_colon;

-- Instagram is greeted without a name; the overview shows the last of each stretch.
select 1 / (case when
    pg_get_functiondef('public.chat_after_hours_context_internal(uuid)'::regprocedure)
      not like '%meta_conversation_bindings%'
    and pg_get_functiondef('public.chat_after_hours_overview_v1(uuid)'::regprocedure)
      like '%distinct on (latest.conversation_id, latest.closed_from, latest.replay)%'
    and has_function_privilege('authenticated', 'public.chat_after_hours_overview_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.chat_after_hours_is_tap_internal(jsonb)', 'EXECUTE')
  then 1 else 0 end) as greeting_and_overview;
