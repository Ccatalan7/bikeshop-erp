-- «Hoy» quedó aplicada (20261216150000). Cada línea da 1; si algo falta, la
-- división por cero detiene el despliegue.
select 1 / case when (
  select count(*) from unnest(array['public.agent_today_items', 'public.agent_today_marks', 'public.customer_visits']) t
   join pg_class c on c.oid = to_regclass(t) and c.relrowsecurity) = 3 then 1 else 0 end as tables_behind_rls;

select 1 / case when not exists (
  select 1 from unnest(array['public.agent_today_items', 'public.agent_today_marks', 'public.customer_visits']) t
   cross join unnest(array['anon', 'authenticated']) r
   cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
   where has_table_privilege(r, t, p)) then 1 else 0 end as tables_closed_to_the_app;

select 1 / case when has_function_privilege('authenticated', 'public.agent_today_v1()', 'execute')
   and has_function_privilege('authenticated', 'public.agent_today_mark_v1(text,text,text,timestamptz,text)', 'execute')
   and not has_function_privilege('anon', 'public.agent_today_v1()', 'execute')
   and has_function_privilege('service_role', 'public.save_chat_review_visits(uuid,jsonb)', 'execute')
   and not has_function_privilege('authenticated', 'public.save_chat_review_visits(uuid,jsonb)', 'execute')
   then 1 else 0 end as only_the_app_commands;

select 1 / case when not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'agent\_today\_%\_internal'
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
  then 1 else 0 end as internals_closed;

-- La lista de cada taller activo se arma sin que falle ninguna fuente.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   cross join lateral jsonb_array_elements(public.agent_today_list_internal(tenant.id, null, now())) item
   where tenant.is_active and item->>'kind' = 'source_down') then 1 else 0 end as every_source_answers;

-- Y un trabajo no sale dos veces.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   cross join lateral jsonb_array_elements(public.agent_today_list_internal(tenant.id, null, now())) item
   where tenant.is_active and item->>'kind' like 'job\_%'
   group by tenant.id, item#>>'{data,job,id}' having count(*) > 1) then 1 else 0 end as one_line_per_job;
