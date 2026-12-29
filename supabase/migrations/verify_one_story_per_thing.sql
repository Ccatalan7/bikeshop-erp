-- Falla antes de 20261231180000 y pasa después.
select 1/(case when to_regprocedure('public.change_history_v1(text,text,timestamptz,integer)') is not null
                and to_regprocedure('public.change_marks_v1(text,text[],text[])') is not null
                and to_regprocedure('public.undo_change_v1(text)') is not null then 1 else 0 end) as estan;
select 1/(case when has_function_privilege('authenticated', 'public.change_marks_v1(text,text[],text[])', 'execute')
                and has_function_privilege('authenticated', 'public.change_history_v1(text,text,timestamptz,integer)', 'execute')
                and not has_function_privilege('anon', 'public.change_marks_v1(text,text[],text[])', 'execute')
                and not has_function_privilege('anon', 'public.undo_change_v1(text)', 'execute')
                and not has_function_privilege('authenticated', 'public.change_events_internal(uuid,text,text[])', 'execute')
                and not has_function_privilege('authenticated', 'public.change_row_internal(uuid,text,jsonb,jsonb,boolean)', 'execute')
               then 1 else 0 end) as con_sus_permisos;
