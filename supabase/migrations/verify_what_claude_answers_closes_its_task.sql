select 1 / (case when position('chat_after_hours_replies' in pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure)) > 0 then 1 else 0 end) as regla;
select 1 / (case when not has_function_privilege('authenticated', 'public.chat_review_other_task_done_internal(public.chat_review_actions)', 'execute') then 1 else 0 end) as permisos;
