-- El asistente sabe en qué va cada repuesto (20261218033000).
select 1/(case when has_function_privilege('authenticated', 'public.assistant_query_workshop_jobs_v4(text, text, text, text, integer)', 'execute')
    and not has_function_privilege('anon', 'public.assistant_query_workshop_jobs_v4(text, text, text, text, integer)', 'execute')
    and not has_function_privilege('authenticated', 'public.job_parts_text_internal(jsonb, text)', 'execute')
    -- El servidor de antes sigue preguntando por la versión anterior hasta que se suba el nuevo.
    and to_regprocedure('public.assistant_query_workshop_jobs_v3(text, text, text, text, integer)') is not null then 1 else 0 end) as la_usa_el_asistente;

select 1/(case when public.agent_today_line_internal('part_buy', '{"job": {"number": "PG-1"}, "part": {"spoken": "el volante", "since": "2026-12-01T15:00:00Z"}}', clock_timestamp(), 'America/Santiago') like 'Pedir el volante de PG-1%'
    and public.agent_today_line_internal('order_enter', '{"order": {"supplier": "Uno"}}', clock_timestamp(), 'America/Santiago') = 'Ingresar la caja de Uno' then 1 else 0 end) as hoy_lo_dice_con_palabras;

-- Con los trabajos de verdad: cada línea cabe en lo que acepta el asistente.
select 1/(case when not exists (
    select 1 from public.tenants tenant
      cross join lateral jsonb_array_elements(public.job_parts_read_internal(tenant.id)) job
     where octet_length(coalesce(public.job_parts_text_internal(job.value, 'America/Santiago'), '')) > 512) then 1 else 0 end) as cabe;
