-- Lo que el Inicio pone arriba, con una sola regla (dueño, 2026-12-17: «armemos el de GPT»).
--
-- La franja del Inicio cuenta cuatro filas y la pestaña Taller cuenta lo que está en el
-- taller; las dos salen de aquí para que digan lo mismo. Antes, «Trabajos abiertos» juntaba
-- las bicicletas en el taller con las terminadas que esperan retiro y con una ya entregada
-- a $0, y lo que se llamaba «detenido» incluía cotizaciones sin bicicleta, vencidas o
-- rechazadas.
--
--   * Por retirar: etapa `para_retirar`. Lo que falta cobrar es lo que dice la factura menos
--     lo pagado; sin factura, el total del trabajo salvo que ya figure pagado.
--   * Por aprobar: ESPERANDO_APROBACION, salvo un presupuesto rechazado o vencido.
--   * Esperando repuesto: lo que lee `job_parts_read_internal`, sin los trabajos de prueba.
--     Los días parten cuando el trabajo empezó a necesitarlo: no antes de que existiera el
--     trabajo ni después de que se pidió (lo anotado por el ERP el día que nació el
--     seguimiento traía esa fecha y no la de la bicicleta).
--   * Detenidos: en el taller (recepción, con el cliente o taller) más de siete días sin
--     cambiar de etapa, y sin un motivo que ya esté en otra fila.
--   * En el taller: recepción, con el cliente y taller; sin cotizaciones sueltas (sin
--     bicicleta) ni trabajos de prueba. Los días se cuentan desde que entró.
--
-- Sólo lee. Los días son del calendario del taller (`tenant_business_date`).

create or replace function public.home_queues_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with zone as (
    select public.workshop_time_zone_internal(p_tenant_id) as z, public.tenant_business_date(p_tenant_id, p_now) as today
  ), job as (
    select j.id, j.job_number as number, j.created_at, j.status_updated_at, j.completed_at,
           upper(btrim(coalesce(status.code, j.status, ''))) as code,
           coalesce(nullif(btrim(status.name), ''), initcap(lower(replace(coalesce(j.status, ''), '_', ' ')))) as stage_name,
           -- Un estado sin etapa cuenta como taller: no se esconde.
           coalesce(status.stage, public.job_status_default_stage(coalesce(status.code, j.status)), 'taller') as stage,
           (j.workflow_kind = 'quotation' and coalesce(j.intake_kind, '') <> 'bike') as loose_quote,
           case when j.quotation_status in ('approved', 'rejected', 'expired') then j.quotation_status
                when j.quotation_valid_until is not null and j.quotation_valid_until <= p_now then 'expired'
                when j.quotation_status is not null then 'pending' end as quote_state,
           j.quotation_valid_until,
           coalesce(j.total_cost, 0) as total,
           case when invoice.id is not null then greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)
                when coalesce(j.is_paid, false) then 0
                else coalesce(j.total_cost, 0) end as to_collect,
           nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '') as bike
      from public.mechanic_jobs j
      left join public.job_statuses status on status.id = j.status_id and status.tenant_id = j.tenant_id
      left join public.sales_invoices invoice on invoice.id = j.invoice_id and invoice.tenant_id = j.tenant_id
      left join public.bikes bike on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
     where j.tenant_id = p_tenant_id and j.deleted_at is null and j.workflow_kind <> 'sale'
       and not public.job_is_test_internal(j)
  ), dated as (
    select job.*,
           zone.today - (coalesce(job.status_updated_at, job.created_at) at time zone zone.z)::date as stage_days,
           zone.today - (job.created_at at time zone zone.z)::date as age_days,
           zone.today - (coalesce(job.completed_at, job.status_updated_at, job.created_at) at time zone zone.z)::date as done_days
      from job cross join zone
  ), parts_read as (
    select item
      from jsonb_array_elements(public.job_parts_read_internal(p_tenant_id, null, p_now)) item
  ), parts as (
    select (pr.item->>'job_id')::uuid as job_id, pr.item, dated.number, dated.bike, dated.created_at,
           -- Desde cuándo lo espera: lo más temprano entre anotarlo y pedirlo, nunca antes del trabajo.
           greatest(dated.created_at, coalesce(least(waiting.noted, waiting.asked), waiting.noted, waiting.asked,
                    (pr.item->>'since')::timestamptz, dated.created_at)) as waiting_since,
           waiting.missing
      from parts_read pr
      join dated on dated.id = (pr.item->>'job_id')::uuid
      cross join lateral (
        select min((part->>'since')::timestamptz) as noted,
               min((part#>>'{order,asked_at}')::timestamptz) as asked,
               jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'name', part->>'name', 'short', part->>'short', 'step', part->>'step',
                 'supplier', part#>>'{order,supplier}', 'asked_at', part#>>'{order,asked_at}',
                 'on', part#>>'{order,on}', 'latest', part#>>'{order,latest}',
                 'late_days', (part#>>'{order,late_days}')::integer))
                 order by array_position(array['missing', 'ordered', 'coming', 'arrived'], part->>'step')) as missing
          from jsonb_array_elements(pr.item->'parts') part
         where part->>'step' <> 'here') waiting
     where waiting.missing is not null or (pr.item->>'paused')::boolean is true
  ), open_job as (
    select * from dated where stage in ('recepcion', 'con_cliente', 'taller') and not loose_quote
  ), approval as (
    select * from dated
     where stage = 'con_cliente' and code = 'ESPERANDO_APROBACION' and coalesce(quote_state, 'pending') not in ('rejected', 'expired')
  ), pickup as (
    select * from dated where stage = 'para_retirar'
  ), stalled as (
    select * from open_job
     where stage_days > 7
       and id not in (select id from approval)
       and id not in (select job_id from parts)
  )
  select jsonb_build_object(
    'today', (select today from zone),
    'pickup', jsonb_build_object(
      'count', (select count(*) from pickup),
      'to_collect', (select coalesce(sum(to_collect), 0) from pickup),
      'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'job_id', id, 'number', number, 'bike', bike,
                 'since', (coalesce(completed_at, status_updated_at, created_at) at time zone (select z from zone))::date,
                 'days', done_days, 'to_collect', to_collect)) order by done_days desc, number) from pickup), '[]'::jsonb)),
    'stalled', jsonb_build_object(
      'count', (select count(*) from stalled),
      'after_days', 7,
      'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'job_id', id, 'number', number, 'bike', bike, 'stage', stage_name,
                 'since', (coalesce(status_updated_at, created_at) at time zone (select z from zone))::date,
                 'days', stage_days)) order by stage_days desc, number) from stalled), '[]'::jsonb)),
    'approval', jsonb_build_object(
      'count', (select count(*) from approval),
      'amount', (select coalesce(sum(total), 0) from approval),
      'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'job_id', id, 'number', number, 'bike', bike, 'amount', total,
                 'since', (coalesce(status_updated_at, created_at) at time zone (select z from zone))::date,
                 'days', stage_days, 'valid_until', (quotation_valid_until at time zone (select z from zone))::date))
                 order by stage_days desc, number) from approval), '[]'::jsonb)),
    'parts', jsonb_build_object(
      'count', (select count(*) from parts),
      'jobs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                 'job_id', job_id, 'number', number, 'bike', bike,
                 'since', (waiting_since at time zone (select z from zone))::date,
                 'days', (select today from zone) - (waiting_since at time zone (select z from zone))::date,
                 'parts', missing)) order by waiting_since, number) from parts), '[]'::jsonb)),
    'in_shop', jsonb_build_object(
      'count', (select count(*) from open_job),
      'ages', jsonb_build_array(
        jsonb_build_object('label', '0–2 días', 'count', (select count(*) from open_job where age_days < 3)),
        jsonb_build_object('label', '3–5 días', 'count', (select count(*) from open_job where age_days between 3 and 5)),
        jsonb_build_object('label', '6–10 días', 'count', (select count(*) from open_job where age_days between 6 and 10)),
        jsonb_build_object('label', '11+ días', 'count', (select count(*) from open_job where age_days >= 11)))));
$function$;

create or replace function public.home_queues_v1()
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'home_queues_forbidden' using errcode = '42501';
  end if;
  return public.home_queues_internal(v_tenant);
end;
$function$;

revoke all on function public.home_queues_internal(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.home_queues_v1() from public, anon;
grant execute on function public.home_queues_v1() to authenticated;

comment on function public.home_queues_v1() is
  'Inicio: por retirar, detenidos, por aprobar, esperando repuesto y lo que está en el taller, con una sola regla.';
