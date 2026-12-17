-- El motivo dice lo que marcó el taller, no un porcentaje (20261217140000).
select 1 / case when public.job_sheet_piece_reason_internal('pads', '{"pad_wear_percent": 60}') = 'Gastadas'
    and public.job_sheet_piece_reason_internal('pads', '{"pad_wear_percent": 90}') = 'Cambio urgente'
    and public.job_sheet_piece_reason_internal('pads', '{"pad_wear_percent": 25}') is null
    and public.job_sheet_piece_reason_internal('chain', '{"chain_wear_percent": 60}') = 'Gastada'
    and public.job_sheet_piece_reason_internal('chain', '{"chain_wear_percent": 85}') = 'Muy gastada'
    and public.job_sheet_piece_reason_internal('chain', '{"chain_wear_percent": 0.55}') = 'Gastada'
    and public.job_sheet_piece_reason_internal('chain', '{"chain_wear_percent": 10}') is null
  then 1 else 0 end as says_what_was_marked;
-- Nada de lo que hoy quedó sin hacer se explica con un porcentaje.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral public.bike_pending_work_internal(t.id,
       array(select distinct line.bike_id from public.mechanic_job_declined_items line
              where line.tenant_id = t.id and line.bike_id is not null), null) pending
     where t.is_active and pending.reason like '%\%%')
  then 1 else 0 end as nothing_says_a_percent;
select 1 / case when not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, 'public.job_sheet_piece_reason_internal(text,jsonb)', 'execute'))
  then 1 else 0 end as still_internal;
