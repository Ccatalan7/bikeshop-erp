-- Comprueba 20261231193000_what_it_costs_today.sql. Falla con una división por cero si algo no quedó.
select 1/(case when to_regprocedure('public.stock_costs_internal(uuid,jsonb)') is not null
  and to_regprocedure('public.stock_prices_known_internal(uuid,jsonb)') is not null
  and to_regprocedure('public.stock_need_incoming_internal(uuid)') is not null
  and to_regprocedure('private.supplier_feed_cost_v1(numeric,numeric,numeric,numeric)') is not null
  then 1 else 0 end) as piezas;
-- Nadie más pone su propio costo. Las tres que quedan sólo cuentan cuántas trae la caja (`stock_need_contents_internal`).
select 1/(case when not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname in ('public', 'private') and p.prokind = 'f' and p.prosrc ~ 'bought_cost, product\.cost\)|bought_cost end,p\.cost\)'
       and p.proname not in ('aliexpress_search_list_internal', 'stock_needs_v1', 'stock_cart_rows_internal'))
  and (select bool_and(p.prosrc ~ 'stock_costs_internal') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname in ('stock_need_position_internal', 'stock_cart_rows_internal', 'stock_needs_v1', 'stock_order_offers_internal',
                                                     'purchases_on_order_internal', 'job_parts_display_internal'))
  then 1 else 0 end) as un_solo_costo;
select 1/(case when (select bool_and(p.prosrc ~ 'stock_need_incoming_internal') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                      where n.nspname = 'public' and p.proname in ('stock_need_position_internal', 'stock_needs_v1', 'assistant_list_stock_needs_v1'))
  then 1 else 0 end) as una_sola_cuenta_de_lo_que_viene;
-- Todo es de adentro.
select 1/(case when not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) role_name
     cross join unnest(array['public.stock_fact_mode_internal(uuid,text)', 'public.stock_costs_internal(uuid,jsonb)', 'public.stock_prices_known_internal(uuid,jsonb)',
                             'public.refresh_stock_prices_internal(uuid)', 'public.stock_need_incoming_internal(uuid)', 'public.stock_facts_compared_internal(uuid)',
                             'public.note_stock_facts_internal(uuid)', 'private.supplier_feed_cost_v1(numeric,numeric,numeric,numeric)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and not exists (select 1 from unnest(array['anon', 'authenticated']) role_name where has_table_privilege(role_name, 'public.stock_fact_notes', 'select, insert, update, delete'))
  and (select relrowsecurity from pg_class where oid = 'public.stock_fact_notes'::regclass)
  then 1 else 0 end) as permisos;
-- Parte en sombra: ningún taller la tiene prendida, y ya hay precios guardados donde hay lista.
select 1/(case when not exists (select 1 from public.company_settings setting where setting.key in ('stock_cost_today', 'stock_late_boxes') and setting.value = 'on')
  and not exists (select 1 from public.stock_need_runs run
                   where exists (select 1 from public.stock_need_products member where member.tenant_id = run.tenant_id and member.bought_cost > 0)
                     and not exists (select 1 from public.stock_need_products member where member.tenant_id = run.tenant_id and member.price_net > 0))
  then 1 else 0 end) as en_sombra;
-- Y con ella en sombra cada costo es el de siempre.
select 1/(case when not exists (
    select 1 from public.stock_need_runs run
     cross join lateral public.stock_costs_internal(run.tenant_id) today
      join public.stock_need_products member on member.tenant_id = run.tenant_id and member.product_id = today.product_id
      join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
     where today.source <> 'ali' and (today.cost is distinct from coalesce(member.bought_cost, product.cost) or today.said <> '{}'::jsonb or today.gone))
  then 1 else 0 end) as igual_que_antes;
