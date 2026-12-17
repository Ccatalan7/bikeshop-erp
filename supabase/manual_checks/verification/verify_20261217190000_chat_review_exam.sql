-- El examen de la lectura de los chats (20261217190000).
select 1 / case when (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.chat_review_cases'::regclass, 'public.chat_review_case_runs'::regclass))
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['chat_review_cases', 'chat_review_case_runs']) t,
                      unnest(array['select', 'insert', 'update', 'delete']) a where has_table_privilege(r, 'public.' || t, a))
    and not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
          where p.pronamespace = 'public'::regnamespace
            and p.proname in ('redeem_chat_review_case_internal', 'finish_chat_review_case_internal', 'replay_chat_review_cases',
                              'chat_review_case_matches_internal', 'chat_review_exam_internal')
            and has_function_privilege(r, p.oid, 'execute'))
    and position('redeem_chat_review_case_internal' in pg_get_functiondef('public.redeem_chat_review(uuid,text)'::regprocedure)) > 0
    and position('finish_chat_review_case_internal' in pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure)) > 0
    and position('chat_review_case_runs' in pg_get_functiondef('public.chat_review_lookup(uuid,text,jsonb)'::regprocedure)) > 0
    and position('chat_review_case_runs' in pg_get_functiondef('private.ai_claude_spend(uuid,timestamptz)'::regprocedure)) > 0
    -- Quien corre esas funciones sigue siendo sólo la revisión.
    and has_function_privilege('service_role', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
    and not has_function_privilege('authenticated', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
  then 1 else 0 end as chat_review_exam;
