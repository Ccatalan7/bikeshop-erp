-- 20261231004000 · «Hoy» se entera de todo y dice quién la tiene. Sólo lectura: divide por cero si algo falta.
select 1 / (case when count(*) = 14 then 1 else 0 end) as catorce_avisos
  from pg_trigger t
 where t.tgname in ('table_changes_broadcast_insert', 'table_changes_broadcast_update') and t.tgenabled = 'O'
   and t.tgfoid = 'public.broadcast_table_changes()'::regprocedure
   and t.tgrelid in ('public.agent_today_marks'::regclass, 'public.chat_review_actions'::regclass, 'public.customer_visits'::regclass, 'public.supplier_orders'::regclass,
                     'public.supply_needs'::regclass, 'public.supply_need_links'::regclass, 'public.customer_quotes'::regclass, 'public.stock_counts'::regclass);
select 1 / (case when pg_get_constraintdef(oid) like '%opened%' then 1 else 0 end) as se_anota_abrir from pg_constraint where conname = 'agent_today_marks_decision';
select 1 / (case when pg_get_functiondef('public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) like '%''doing''%m.decision not in (''acted'', ''opened'')%'
                  and pg_get_functiondef('public.day_close_agenda_internal(uuid, date, timestamptz, jsonb, timestamptz)'::regprocedure) like '%m.decision not in (''acted'', ''opened'')%'
                  and pg_get_functiondef('public.agent_today_mark_v1(text, text, text, timestamptz, text)'::regprocedure) like '%(''opened'', ''acted''%' then 1 else 0 end) as abrir_no_decide;
select 1 / (case when has_function_privilege('authenticated', 'public.agent_today_person_internal(uuid, uuid, timestamptz)', 'execute')
                   or has_function_privilege('anon', 'public.agent_today_person_internal(uuid, uuid, timestamptz)', 'execute') then 0 else 1 end) as cerrada;
