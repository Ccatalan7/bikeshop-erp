-- Falla antes de 20261231190000 y pasa después.
select 1/(case when position('i.done_by' in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) > 0
                and position('''conversation_id'', n.data->>''conversation_id''' in pg_get_functiondef('public.agent_today_v1()'::regprocedure)) > 0
               then 1 else 0 end) as la_lista_dice_quien;
select 1/(case when exists (select 1 from pg_trigger where tgrelid = 'public.agent_today_items'::regclass and tgname = 'agent_today_done_by' and tgenabled = 'O')
                and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'agent_today_items' and column_name = 'done_by')
               then 1 else 0 end) as se_anota_al_darla_por_hecha;
select 1/(case when not has_function_privilege('authenticated', 'public.agent_today_done_by_internal(uuid,text,text,jsonb,timestamptz,timestamptz)', 'execute')
                and has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
               then 1 else 0 end) as con_sus_permisos;
