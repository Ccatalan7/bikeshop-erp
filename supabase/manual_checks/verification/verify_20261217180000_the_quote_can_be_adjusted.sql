-- Ajustar un presupuesto cuando el cliente duda (20261217180000).
select 1 / case when (
    select string_agg(f || ': ' || r, ', ' order by f, r)
      from unnest(array['public.bike_name_for_customer_internal(text,text)',
        'public.job_line_sides_internal(boolean,text,text,boolean,numeric,text,jsonb)',
        'public.job_line_says_side_internal(uuid,uuid,text,text,text,text,jsonb)', 'public.job_side_for_customer_internal(text,text,text)',
        'public.job_reason_is_safety_internal(text,text)', 'public.job_quote_lines_internal(uuid,uuid)',
        'public.job_quote_state_refusal_internal(public.mechanic_jobs,timestamptz)', 'public.job_quote_send_check_internal(public.mechanic_jobs,uuid,timestamptz)',
        'public.job_quote_send_internal(uuid,uuid,text,text)', 'public.job_quote_out_internal(jsonb)', 'public.job_quote_seen_internal(uuid,uuid)',
        'public.job_quote_text_internal(public.mechanic_jobs,text,jsonb)', 'public.workshop_quote_review_summary_internal(public.mechanic_jobs,text)',
        'public.job_quote_adjust_v1(uuid,uuid,jsonb)', 'public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', 'public.send_job_quote_v1(uuid,uuid)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, f::regprocedure, 'execute'))
    = 'public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text): authenticated, public.job_quote_adjust_v1(uuid,uuid,jsonb): authenticated, public.send_job_quote_v1(uuid,uuid): authenticated'
  then 1 else 0 end as who_can_call_what;
-- El historial acepta lo nuevo y conserva lo que ya había.
select 1 / case when pg_get_constraintdef((select c.oid from pg_constraint c
      where c.conrelid = 'public.mechanic_job_timeline'::regclass and c.conname = 'mechanic_job_timeline_event_type_check')) like '%''line_restored''%''quote_adjusted''%'
    and (select c.convalidated from pg_constraint c
      where c.conrelid = 'public.mechanic_job_timeline'::regclass and c.conname = 'mechanic_job_timeline_event_type_check')
  then 1 else 0 end as the_history_says_it;
-- La bici, el lado y lo de seguridad, dichos como se dicen.
select 1 / case when (select string_agg(coalesce(public.bike_name_for_customer_internal(v.brand, v.model), '?'), ' / ' order by v.n)
      from (values (1, 'Trek', 'Marlin 5'), (2, 'Generica', 'Rutera'), (3, 'AlpineXtrem', 'Genérico'), (4, '---', 'xxx'), (5, 'Upland', 'X100')) v(n, brand, model))
      = 'Trek Marlin 5 / Rutera / AlpineXtrem / ? / Upland X100'
    and public.job_line_sides_internal(true, null, 'brakes', false, 2, 'none', null) = array['front', 'rear']
    and public.job_line_sides_internal(true, null, 'cleaning', false, 2, 'none', null) is null
    and public.job_reason_is_safety_internal('brakes', 'Gastados') and not public.job_reason_is_safety_internal('chain', 'Muy gastada')
  then 1 else 0 end as how_it_is_said;
-- Cada presupuesto por decidir se puede escribir en un mensaje con botones, con el mismo
-- total que se aprueba, y sin el nombre de relleno de la bici.
select 1 / case when not exists (
    select 1 from public.tenants t
      join public.mechanic_jobs job on job.tenant_id = t.id and job.deleted_at is null
       and public.job_quote_state_refusal_internal(job, now()) is null
     cross join lateral public.job_quote_text_internal(job, 'Constanza Alejandra', '[]'::jsonb) said(r)
     where t.is_active
       and exists (select 1 from public.mechanic_job_items item where item.tenant_id = t.id and item.job_id = job.id)
       and (length(said.r->>'text') > 1024 or said.r->>'text' ~* 'gen[eé]ric'
            or (said.r->>'total')::numeric is distinct from public.workshop_notice_quote_total_internal(job)))
  then 1 else 0 end as every_open_quote_can_be_written;
