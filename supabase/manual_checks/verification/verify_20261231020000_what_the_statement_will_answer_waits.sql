-- 20261231020000 · Lo que la próxima cartola va a contestar no se pregunta. Sólo lectura: divide por cero si algo falta.
select 1 / (case when public.bill_statement_says_internal('2026-12-23', '2026-12-20', false, '2026-12-16', '2026-12-17') = 'ask'
                  and public.bill_statement_says_internal('2026-12-24', '2026-12-20', false, '2026-12-16', '2026-12-17') = 'waits'
                  and public.bill_statement_says_internal('2026-12-29', '2026-12-20', false, '2026-12-25', '2026-12-28') = 'missing'
                  and public.bill_statement_says_internal('2026-12-29', '2026-12-20', true, '2026-12-28', '2026-12-29') = 'waits'
                  and public.bill_statement_says_internal('2027-01-21', '2026-12-20', false, '2026-12-16', '2026-12-17') = 'ask'
                  and public.bill_statement_says_internal('2026-12-29', '2026-12-20', false, null, null) = 'ask' then 1 else 0 end) as la_regla;
select 1 / (case when pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%public.agent_today_waiting_internal(v_tenant, v_now) end%'
                  and pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%bill.item_key = i.item_key and bill.waits) then ''moved''%'
                  and pg_get_functiondef('public.agent_today_bills_internal(uuid, uuid, timestamptz)'::regprocedure) like '%where not bill.waits%'
                  and pg_get_functiondef('public.bills_ahead_internal(uuid, date, timestamptz)'::regprocedure) like '%agent_today_statement_mode_internal(p_tenant_id) then 1 else 0 end%' then 1 else 0 end) as puestas;
select 1 / (case when not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
                                    cross join unnest(array['agent_today_statement_mode_internal(uuid)', 'bank_statement_through_internal(uuid, timestamptz)',
                                                            'agent_today_waiting_internal(uuid, timestamptz)', 'agent_today_bills_all_internal(uuid, timestamptz)',
                                                            'bill_statement_says_internal(date, date, boolean, date, date)', 'agent_today_bills_internal(uuid, uuid, timestamptz)']) f
                                   where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')) then 1 else 0 end) as por_dentro;
