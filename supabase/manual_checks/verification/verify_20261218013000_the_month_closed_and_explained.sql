-- El mes, cerrado y explicado (20261218013000).
select 1 / case when (select relrowsecurity from pg_class where oid = 'public.month_closings'::regclass)
    and has_table_privilege('authenticated', 'public.month_closings', 'select')
    and not has_table_privilege('authenticated', 'public.month_closings', 'insert')
    and not has_table_privilege('authenticated', 'public.month_closings', 'update')
    and not has_table_privilege('authenticated', 'public.month_closings', 'delete')
    and not has_table_privilege('anon', 'public.month_closings', 'select')
  then 1 else 0 end as los_cierres_se_leen_y_no_se_tocan;

select 1 / case when (
    select bool_and(has_function_privilege('authenticated', f::regprocedure, 'execute')
                    and not has_function_privilege('anon', f::regprocedure, 'execute'))
      from unnest(array['public.month_review_v1(date)', 'public.accept_month_v1(date)']) f)
  and (select not bool_or(has_function_privilege('authenticated', f::regprocedure, 'execute'))
      from unnest(array['public.month_review_internal(uuid, date, timestamptz)', 'public.month_details_internal(uuid, jsonb, timestamptz)',
        'public.month_checks_internal(uuid, jsonb, timestamptz)', 'public.close_months_internal(timestamptz)',
        'public.business_result_internal(uuid, integer, timestamptz)', 'public.agent_today_month_internal(uuid, uuid, timestamptz)',
        'public.business_result_cut_internal(uuid, text, date, date, jsonb, integer, timestamptz)']) f)
  then 1 else 0 end as permisos;

select 1 / case when pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure) like '%''bills'', ''month''%'
    and pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure) like '%después de pagar todo%'
  then 1 else 0 end as hoy_trae_el_mes;

select 1 / case when (select count(*) from cron.job where jobname = 'vinabike_close_months' and active) = 1 then 1 else 0 end as se_cierra_solo_cada_manana;

-- En cada taller con ventas, las partes del último mes suman lo que quedó, y lo de
-- adentro de cada parte suma la parte.
with shops as (
  select distinct payment.tenant_id from public.sales_payments payment where payment.date > now() - interval '60 days' limit 5
), review as materialized (
  select shops.tenant_id, public.month_review_internal(shops.tenant_id, null, now())->'month' as m from shops
), parts as (
  select review.tenant_id, (review.m->>'result')::bigint as result, part->>'key' as key, (part->>'value')::bigint as value,
         part->'rows' as inside, coalesce((part->>'estimated')::boolean, false) as guessed
    from review cross join lateral jsonb_array_elements(review.m->'parts') part
)
select 1 / case when (select bool_and(abs(result - total) <= 3) from (
      select tenant_id, max(result) as result, sum(case key when 'sales' then value else -value end) as total from parts group by tenant_id) one)
    and (select bool_and(abs(parts.value - (select sum((r->>'value')::bigint) from jsonb_array_elements(parts.inside) r)) <= 100)
           from parts where parts.inside is not null and not parts.guessed)
  then 1 else 0 end as las_partes_suman;

-- Lo que leía el asistente sigue con sus claves de siempre.
with shops as (select distinct payment.tenant_id from public.sales_payments payment where payment.date > now() - interval '60 days' limit 5)
select 1 / case when (select bool_and((select string_agg(k, ' ' order by k) from jsonb_object_keys(one) k)
      = 'collected goodsCost invoiced month netSales otherExpenses partial rent rentSource result stockCorrections through wages wagesSource')
    from shops cross join lateral jsonb_array_elements(public.business_result_internal(shops.tenant_id, 3, now())->'months') one)
  then 1 else 0 end as el_asistente_lee_lo_mismo;
