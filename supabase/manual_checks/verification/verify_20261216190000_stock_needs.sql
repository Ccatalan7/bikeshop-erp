-- Lo que no puede faltar quedó aplicado (20261216190000). Cada línea da 1; si
-- algo falta, la división por cero detiene el despliegue.
select 1 / case when (
  select count(*) from unnest(array['public.stock_needs', 'public.stock_need_products', 'public.stock_need_choices',
    'public.stock_need_checks', 'public.stock_need_runs', 'public.stock_need_asks']) t
   join pg_class c on c.oid = to_regclass(t) and c.relrowsecurity) = 6 then 1 else 0 end as tables_behind_rls;

select 1 / case when not exists (
  select 1 from unnest(array['public.stock_needs', 'public.stock_need_products', 'public.stock_need_choices',
      'public.stock_need_checks', 'public.stock_need_runs', 'public.stock_need_asks']) t
   cross join unnest(array['anon', 'authenticated']) r
   cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
   where has_table_privilege(r, t, p)) then 1 else 0 end as tables_closed_to_the_app;

select 1 / case when has_function_privilege('authenticated', 'public.stock_needs_v1()', 'execute')
   and has_function_privilege('authenticated', 'public.stock_need_decide_v1(text,text,integer,text)', 'execute')
   and has_function_privilege('authenticated', 'public.stock_need_check_v1(text,text)', 'execute')
   and has_function_privilege('authenticated', 'public.stock_need_ask_v1(uuid,jsonb,uuid)', 'execute')
   and has_function_privilege('authenticated', 'public.stock_need_ask_cancel_v1(uuid[])', 'execute')
   and not has_function_privilege('anon', 'public.stock_need_ask_v1(uuid,jsonb,uuid)', 'execute')
   and not has_function_privilege('anon', 'public.stock_need_ask_cancel_v1(uuid[])', 'execute')
   and not has_function_privilege('anon', 'public.stock_needs_v1()', 'execute')
   and not has_function_privilege('anon', 'public.stock_need_decide_v1(text,text,integer,text)', 'execute')
   and not has_function_privilege('anon', 'public.stock_need_check_v1(text,text)', 'execute')
  then 1 else 0 end as only_the_app_commands;

select 1 / case when not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and (p.proname like 'stock\_need%\_internal' or p.proname in ('refresh_stock_needs_internal',
         'refresh_stock_needs_all_internal', 'supplier_incoming_lines_internal', 'agent_today_stock_internal'))
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
  then 1 else 0 end as internals_closed;

-- Lo que viene por producto da lo mismo que antes: el asistente y la web lo
-- siguen leyendo por la función de siempre.
select 1 / case when has_function_privilege('service_role', 'public.supplier_incoming_products_internal(uuid)', 'execute')
  then 1 else 0 end as incoming_still_open_to_the_server;

-- Cada taller activo quedó calculado y la lectura contesta sin repetir nada.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   where tenant.is_active and not exists (select 1 from public.stock_need_runs run where run.tenant_id = tenant.id))
  then 1 else 0 end as every_shop_computed;

select 1 / case when not exists (
  select 1 from public.tenants tenant cross join lateral public.stock_needs_now_internal(tenant.id) n
   where tenant.is_active
   group by tenant.id, n.need_key having count(*) > 1) then 1 else 0 end as one_line_per_need;

select 1 / case when not exists (
  select 1 from public.tenants tenant cross join lateral public.stock_needs_now_internal(tenant.id) n
   where tenant.is_active and (n.suggest < 0 or n.topup < 0 or n.have < 0)) then 1 else 0 end as nothing_below_zero;

-- «Hoy» se arma con la fuente nueva y ninguna se cae.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   cross join lateral jsonb_array_elements(public.agent_today_list_internal(tenant.id, null, now())) item
   where tenant.is_active and item->>'kind' = 'source_down') then 1 else 0 end as every_source_answers;

select 1 / case when (select count(*) from cron.job where jobname = 'vinabike_stock_needs' and active) = 1
  then 1 else 0 end as refresh_scheduled;
