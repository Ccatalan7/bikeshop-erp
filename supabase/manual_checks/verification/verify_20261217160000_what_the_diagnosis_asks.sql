-- Lo que el diagnóstico pide y nadie puso (20261217160000).
select 1 / case when not exists (
    select 1 from unnest(array['job_sheet_asks_internal(jsonb,boolean)', 'job_sheet_gaps_internal(jsonb,boolean,jsonb)',
        'job_gap_lines_internal(uuid,jsonb,jsonb)', 'job_bike_has_rim_brakes_internal(uuid,uuid,jsonb,jsonb)',
        'job_line_left_for_real_internal(mechanic_job_declined_items)', 'job_gaps_internal(uuid,uuid[],boolean)',
        'job_option_fits_internal(text,text,jsonb)',
        'agent_today_missing_internal(uuid,uuid[])', 'agent_today_asks_text_internal(jsonb)',
        'agent_today_undone_text_internal(jsonb)', 'bike_pending_work_internal(uuid,uuid[],uuid)',
        'agent_today_pending_internal(uuid,uuid[])', 'agent_today_work_internal(uuid,uuid,timestamptz)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
    and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)', 'execute')
    and has_function_privilege('authenticated', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)', 'execute')
  then 1 else 0 end as who_can_call_what;
-- Dos frenos gastados y sólo un par de patines atrás: falta el de adelante.
select 1 / case when (
    select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason, gap.quantity), ', ')
      from public.job_sheet_gaps_internal(
        '{"front_brake": {"pad_wear_percent": 90}, "rear_brake": {"pad_wear_percent": 90}, "drivetrain": {"chain_wear_percent": 10}}', true,
        '[{"path": "componentes / frenos / pastillas", "part": "brakes", "whole": false, "service": false, "side": "rear", "name": "patin"}]') gap)
    = 'Patines de freno · Adelante · Cambio urgente · 1'
  then 1 else 0 end as the_front_brake_is_missing;
-- Los trabajos en curso de cada taller se leen enteros, y cada fila de «Hoy» que lo trae dice qué falta.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral jsonb_array_elements(public.agent_today_rows_internal(t.id, null, now())) r(item)
     where t.is_active and (r.item->>'kind' = 'source_down'
       or (r.item->'data' ? 'missing' and coalesce(jsonb_array_length(r.item#>'{data,missing,asks}'), 0) = 0)))
  then 1 else 0 end as today_still_reads;
