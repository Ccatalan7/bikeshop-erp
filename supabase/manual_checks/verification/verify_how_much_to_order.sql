-- Sólo lectura. Comprueba el contrato instalado sin pedir ventas ni recalcular.
with expected(signature, checksum, definer, volatility, path, app, backend) as (values
  ('assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)', '6b92a052372f6a96cad91636e0d1718b', false, 'i', 'search_path=pg_catalog, pg_temp', false, false),
  ('public.agent_today_stock_internal(uuid, uuid, timestamp with time zone)', '1c6901415a61092a2bafee416226f0be', true, 's', 'search_path=pg_catalog, public', false, false),
  ('public.assistant_apply_approval_v2(uuid, text, uuid)', '9aa5630c9a3ce81cafcbe5835658e405', true, 'v', 'search_path=pg_catalog, public, auth, extensions, pg_temp', true, false),
  ('public.assistant_cards_valid_v1(jsonb)', 'c27a44f46513831d5abcd5d67f40848b', false, 'i', 'search_path=pg_catalog, pg_temp', false, false),
  ('public.assistant_list_stock_needs_v1(text, text, integer)', '92c15fc5949e2d5f0c63ecbc76081fe7', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.assistant_prepare_stock_event_v1(text, date, date, date, boolean, text, uuid, integer, text, text)', '7c1714fbe6b0552c6b1f7d6abaa42bf1', true, 'v', 'search_path=pg_catalog, public, auth, extensions, pg_temp', true, false),
  ('public.refresh_stock_needs_all_internal()', '1632751fe5616ea589d23f52d2c555b1', true, 'v', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.refresh_stock_needs_internal(uuid)', '3290d059a82f08e5592b1c4102ca84fe', true, 'v', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_demand_tails_internal(double precision, double precision, integer, integer)', '423cdc4b9ed9bcaeb218dfb3bd662eac', false, 'i', 'search_path=pg_catalog', false, false),
  ('public.stock_event_calendar_internal(uuid, date, date)', 'd131f6409f7ed5c37ec8078b8315a7cf', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_event_candidates_internal(uuid)', 'aa7e70b34486cf90cd22f7a979a29259', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_event_dismiss_v1(uuid)', 'eb2c8e3eea9f548d8e6d5f9856bf9ff2', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_event_gap_internal(numeric, integer, numeric, numeric)', '149215d2d5dd624784775a2bd584dd6c', false, 'i', 'search_path=pg_catalog', false, false),
  ('public.stock_event_orders_internal(uuid)', '1dafc3687e835a20ec2aba063f7c852b', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_event_save_v1(text, date, date, date, boolean, text, uuid)', '90e0581bed88e083180abc27fb00be99', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_event_targets_internal(uuid)', 'ad98cf95e89ccbee80b228659c941ff0', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_events_v1()', '21ac9f36eadedb4a35ef21ffd738ed30', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_forecast_enabled_internal(uuid)', 'abacb25bb15ea943d58c131a02e9a97b', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_need_check_v1(text, text)', 'fd2013a3061988fb6470799c14494678', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_need_detail_v1(text)', 'f9f0b94ab6723baf1422985294d8d998', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_need_fit_internal(uuid, text)', '3396c58ea28448d32410cb3c69b24e01', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_need_position_internal(uuid)', 'a3ff00358614e12d504f849cea9a844f', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_needs_now_internal(uuid)', 'c96c500c149d25164934567d2f19713b', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false),
  ('public.stock_needs_v1()', '6bec4c3678e1b2e1420242612d98d96d', true, 's', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_supplier_cycle_save_v1(uuid, integer, integer)', 'b487b1b23413318c4a33ba86a07835d8', true, 'v', 'search_path=pg_catalog, public, pg_temp', true, false),
  ('public.stock_team_tenant_internal()', '7e0ef57ee798cd20cd9bf3d1a7cdcd89', true, 's', 'search_path=pg_catalog, public, pg_temp', false, false)
), unexpected as (
  select e.signature from expected e left join pg_proc p on p.oid = to_regprocedure(e.signature)
   where p.oid is null or md5(p.prosrc) <> e.checksum or p.prosecdef <> e.definer
      or p.provolatile::text <> e.volatility or p.proconfig is distinct from
        case when p.proname in ('assistant_apply_approval_v2','assistant_list_stock_needs_v1','assistant_prepare_stock_event_v1')
             then array[e.path, 'statement_timeout=4500ms'] else array[e.path] end
      or has_function_privilege('authenticated', p.oid, 'execute') <> e.app
      or has_function_privilege('service_role', p.oid, 'execute') <> e.backend
      or has_function_privilege('anon', p.oid, 'execute')
)
select 1 / case when not exists (select from unexpected) then 1 else 0 end as bodies_and_access;

select 1 / case when not exists (
  select from unnest(array['public.stock_supplier_cycles','public.stock_events']) t
    cross join unnest(array['anon','authenticated','service_role']) r
    left join pg_class c on c.oid = to_regclass(t)
   where c.oid is null or not c.relrowsecurity
      or has_table_privilege(r, c.oid, 'select,insert,update,delete,truncate,references,trigger')
) and (select count(*) from pg_attribute where attrelid='public.stock_needs'::regclass and not attisdropped
        and attname in ('weekly_mean','weekly_variance','raw_weekly_mean','untracked','week_history','event_history')) = 6
  and to_regclass('public.stock_events_name_year') is not null
  then 1 else 0 end as private_storage;

select 1 / case when
  abs((public.stock_demand_tails_internal(3,3,1,1))[1] - (1 - 4*exp(-3.0))) < 1e-10
  and abs((public.stock_demand_tails_internal(2,6,2,1))[1] - 8.0/27) < 1e-10
  and public.stock_event_gap_internal(10,14,1,5) = 7
  and (select risk = 'draft' and policy_decision = 'approval_required'
         from assistant_runtime.assistant_tool_receipt_contract_internal_v1('prepare_stock_event'))
  then 1 else 0 end as purchase_rule;
