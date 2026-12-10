-- R-47 de docs/development/AGENT_ROOT_FIX_PLAN.md, primer paso: los hitos de
-- cada trabajo, en sombra.
--
-- Hoy el inicio de un trabajo se inventa al terminarlo:
-- normalize_mechanic_job_lifecycle_timestamps guarda la hora del término, y
-- get_mechanic_job_time_metrics la da como hito exacto. Pasa en 55 de los 156
-- trabajos terminados desde agosto. La auditoría está en
-- docs/architecture/metricas-de-operacion-del-taller.md.
--
-- Desde aquí:
-- - mechanic_job_is_test_fixture_internal es la regla de «trabajo de prueba»
--   en la base (mechanicJobMatchesTestFixture de la app). La lee la tabla de
--   trabajos activos, que la tenía escrita adentro, y la leen los hitos.
-- - mechanic_job_milestones_internal_v1 da los hitos de cada trabajo con su
--   fuente, sin inventar ninguno:
--   - recepción: la llegada del trabajo;
--   - presupuesto enviado: el primer aviso «quote_ready» que salió, con su
--     canal;
--   - aprobación: la primera del registro de aprobaciones que no se deshizo,
--     con su canal. Sin ella, la hora guardada en el trabajo, sólo si no es
--     un sello: el ERP la estampa al convertir el presupuesto, casi siempre
--     al entregar (117 de 168 trabajos desde agosto), y quien cierra el
--     trabajo la marca de paso (23 de los otros 51). Un sello no es la
--     decisión del cliente: queda desconocida;
--   - «Comenzar»: el último antes de «lista» (o de la entrega, sin ella), y
--     si se marcó desde las 17:00;
--   - inicio: el primer «En curso» antes de «lista» (medido). Sin él, un
--     «Comenzar» marcado desde las 17:00, ya aprobado, da la apertura
--     siguiente del calendario del taller (estimado, R-48), si no queda
--     después de «lista». Si no, desconocido;
--   - lista y entregada: el primer cambio a un estado que termina o que
--     entrega. Un trabajo sin ningún cambio registrado (los de antes del
--     registro) usa las horas guardadas en el trabajo;
--   - las marcas: «lista» marcada en tanda (el mismo usuario terminó otro
--     trabajo a menos de 3 minutos), entregada sin pasar por «lista»,
--     reabierta después de «lista», y la aprobación y el inicio guardados hoy
--     (el inicio, si fue inventado: el del fin, sin un «En curso» antes).
--   Un cambio deshecho no cuenta, ni su deshacer.
-- - Nadie la usa todavía: se compara con los trabajos reales antes de que la
--   lea la sección de métricas. El inicio guardado sigue igual: lo leen 17
--   funciones, entre ellas el Inicio del dueño, y se cambian una por una.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-09.
do $guard$
declare
  v_src text;
begin
  select p.prosrc into v_src
    from pg_catalog.pg_proc p
   where p.oid = 'public.workshop_active_jobs_internal_v1(uuid)'::regprocedure;
  if md5(v_src) is distinct from 'f64c618ad105961dbd606d7ffce2aa7e'
     and position('mechanic_job_is_test_fixture_internal' in coalesce(v_src, '')) = 0 then
    raise exception 'R-47: workshop_active_jobs_internal_v1 cambió desde que se leyó (md5 %)', md5(v_src);
  end if;
end
$guard$;

-- Lo que la tabla de trabajos activos responde hoy, en cada taller, y la
-- regla de prueba como estaba escrita adentro, trabajo por trabajo.
create temporary table r47_active_before on commit drop as
select tenant.id as tenant_id, active.*
  from public.tenants tenant
 cross join lateral public.workshop_active_jobs_internal_v1(tenant.id) active;

create temporary table r47_test_rule_before on commit drop as
select j.id as job_id,
       (lower(btrim(coalesce(customer.name, ''))) = 'test'
        or starts_with(lower(btrim(coalesce(customer.name, ''))), 'test ')
        or bike_key.value = 'test' or starts_with(bike_key.value, 'test ')
        or strpos(audit.value, '[test') > 0
        or strpos(audit.value, 'test perfil') > 0
        or strpos(audit.value, 'test data') > 0
        or strpos(audit.value, 'sandbox') > 0
        or strpos(audit.value, 'dummy') > 0) as is_test
  from public.mechanic_jobs j
  left join public.customers customer
    on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
  left join public.bikes bike
    on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
 cross join lateral (select lower(btrim(case
        when bike.id is null then ''
        when coalesce(bike.brand, '') = '' and coalesce(bike.model, '') = ''
          and bike.year is null then 'Bicicleta sin nombre'
        else concat_ws(' ', nullif(bike.brand, ''), nullif(bike.model, ''),
          bike.year::text)
      end)) as value) bike_key
 cross join lateral (select lower(concat_ws(' ', j.job_number, j.client_request,
        j.diagnosis, j.work_performed, j.notes, bike.brand, bike.model,
        bike.serial_number)) as value) audit;

-- ---------------------------------------------------------------------------
-- 1. La regla de «trabajo de prueba»
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_is_test_fixture_internal(
  p_job_number text,
  p_client_request text,
  p_diagnosis text,
  p_work_performed text,
  p_notes text,
  p_customer_name text,
  p_bike_brand text,
  p_bike_model text,
  p_bike_year integer,
  p_bike_serial text
)
returns boolean
language sql
immutable
parallel safe
as $$
  -- mechanicJobMatchesTestFixture (mechanic_job_visibility_policy.dart): el
  -- cliente o la bici se llaman «test», o el texto del trabajo y de la bici
  -- lleva una marca de prueba. Una bici sin marca, modelo ni año se llama
  -- «Bicicleta sin nombre», que no es de prueba. Corre por fila: va sin
  -- `set` para incrustarse en quien la llama, y sólo usa funciones del
  -- sistema.
  select lower(btrim(coalesce(p_customer_name, ''))) = 'test'
      or starts_with(lower(btrim(coalesce(p_customer_name, ''))), 'test ')
      or lower(btrim(concat_ws(' ', nullif(p_bike_brand, ''),
           nullif(p_bike_model, ''), p_bike_year::text))) = 'test'
      or starts_with(lower(btrim(concat_ws(' ', nullif(p_bike_brand, ''),
           nullif(p_bike_model, ''), p_bike_year::text))), 'test ')
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), '[test') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'test perfil') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'test data') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'sandbox') > 0
      or strpos(lower(concat_ws(' ', p_job_number, p_client_request,
           p_diagnosis, p_work_performed, p_notes, p_bike_brand,
           p_bike_model, p_bike_serial)), 'dummy') > 0;
$$;

comment on function public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text) is
  'R-47: la regla de «trabajo de prueba» de la base, la misma de mechanicJobMatchesTestFixture en la app. La leen workshop_active_jobs_internal_v1 y mechanic_job_milestones_internal_v1 (20261210004300).';

revoke all on function public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. La tabla de trabajos activos la lee, sin cambiar nada más
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.workshop_active_jobs_internal_v1(p_tenant_id uuid)
 RETURNS TABLE(job_id uuid, job_number text, workflow_kind text, intake_kind text, bike_count integer, is_open_warranty boolean, billed_total numeric, billed_paid numeric, proposal_total numeric, deadline timestamp with time zone, priority text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with job as (
    select j.id, j.job_number, j.workflow_kind, j.intake_kind, j.deadline,
      j.priority,
      coalesce(j.total_cost, 0) as total_cost,
      (j.invoice_id is not null or coalesce(j.is_invoiced, false)) as is_invoiced,
      coalesce(j.is_paid, false) as job_is_paid,
      coalesce(j.is_warranty_job, false) as is_warranty_job,
      j.quotation_status, j.quotation_valid_until,
      -- JobStatus.fromDbValue: mayúsculas, sin recortar.
      upper(coalesce(j.status, '')) as legacy_status,
      status.id is not null as has_custom_status,
      status.phase as custom_phase,
      coalesce(status.triggers_delivery, false) as status_triggers_delivery,
      lower(btrim(coalesce(status.code, ''))) as status_code,
      invoice.id is not null as has_invoice,
      -- InvoiceStatusX.fromName: recortado y con los alias en castellano.
      lower(btrim(coalesce(invoice.status, ''))) as invoice_status,
      coalesce(invoice.total, 0) as invoice_total,
      coalesce(invoice.paid_amount, 0) as invoice_paid,
      -- mechanicJobMatchesTestFixture: la regla de la base (R-47).
      public.mechanic_job_is_test_fixture_internal(j.job_number,
        j.client_request, j.diagnosis, j.work_performed, j.notes,
        customer.name, bike.brand, bike.model, bike.year,
        bike.serial_number) as is_test_fixture
    from public.mechanic_jobs j
    left join public.job_statuses status
      on status.id = j.status_id and status.tenant_id = j.tenant_id
    left join public.sales_invoices invoice
      on invoice.id = j.invoice_id and invoice.tenant_id = j.tenant_id
    left join public.customers customer
      on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
    left join public.bikes bike
      on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
    where j.tenant_id = p_tenant_id
      and j.deleted_at is null
  ), judged as (
    select job.id, job.job_number, job.workflow_kind, job.intake_kind,
      job.deadline, job.priority, job.total_cost, job.has_invoice,
      job.invoice_total, job.invoice_paid, job.has_custom_status,
      job.custom_phase, job.legacy_status, job.is_invoiced,
      job.is_warranty_job,
      job.is_test_fixture,
      -- isMechanicJobCurrentlyDelivered
      (job.legacy_status = 'ENTREGADO' or job.status_triggers_delivery
        or job.status_code = 'entregado') as is_delivered,
      case when job.has_invoice
        then job.invoice_status in ('paid', 'pagado', 'pagada')
        else job.job_is_paid
      end as is_paid,
      -- isMechanicJobSaleFullyPaid
      case
        when not job.has_invoice then job.job_is_paid
        when job.invoice_status in ('paid', 'pagado', 'pagada') then true
        when job.invoice_status in ('cancelled', 'canceled', 'cancelado',
          'cancelada', 'anulado', 'anulada') then false
        else (case when job.invoice_total > 0 then job.invoice_total
                else job.total_cost end) > 0.01
          and job.invoice_paid >= (case when job.invoice_total > 0
                then job.invoice_total else job.total_cost end) - 0.01
      end as sale_fully_paid,
      (job.workflow_kind = 'quotation'
        and coalesce(job.intake_kind, '') <> 'bike') as is_standalone_quotation,
      -- effectiveQuotationStatus: sólo una propuesta pendiente vence por fecha.
      case
        when job.quotation_status in ('approved', 'rejected', 'expired')
          then job.quotation_status
        when job.quotation_valid_until is not null
          and job.quotation_valid_until <= now() then 'expired'
        else 'pending'
      end as effective_quotation_status
    from job
  )
  select judged.id, judged.job_number, judged.workflow_kind,
    judged.intake_kind,
    (select count(*)::integer
       from public.mechanic_job_bikes job_bike
      where job_bike.job_id = judged.id
        and job_bike.tenant_id = p_tenant_id),
    -- Garantías de la franja: las que no llegaron a una fase terminada.
    judged.workflow_kind = 'warranty' and not (case
      when judged.has_custom_status
        then coalesce(judged.custom_phase, '') = 'complete'
      else judged.legacy_status in ('FINALIZADO', 'ENTREGADO', 'CANCELADO')
    end),
    -- _financialSummaryForJobs: presupuestos y cotizaciones van aparte; lo
    -- demás suma la factura si la hay, o el total del trabajo.
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_total
      else judged.total_cost end,
    case when judged.workflow_kind = 'quotation' then 0
      when judged.has_invoice then judged.invoice_paid
      else 0 end,
    case when judged.workflow_kind = 'quotation' then judged.total_cost
      else 0 end,
    judged.deadline, judged.priority
  from judged
  where not judged.is_test_fixture
    and case
      when judged.workflow_kind = 'sale'
        then judged.legacy_status <> 'CANCELADO' and not judged.sale_fully_paid
      when judged.is_standalone_quotation
        and judged.effective_quotation_status in ('rejected', 'expired')
        then false
      when judged.legacy_status = 'CANCELADO' then false
      when judged.is_delivered and judged.is_invoiced and judged.is_paid
        then false
      when judged.is_warranty_job and judged.is_delivered
        and (judged.total_cost <= 0
          or (judged.is_invoiced and judged.is_paid)) then false
      else true
    end;
$function$;


-- ---------------------------------------------------------------------------
-- 3. Los hitos de cada trabajo, en sombra
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_milestones_internal_v1(
  p_tenant_id uuid,
  p_job_ids uuid[] default null
)
returns table (
  job_id uuid,
  is_test_fixture boolean,
  has_moves boolean,
  received_at timestamptz,
  quote_sent_at timestamptz,
  quote_sent_channel text,
  approved_at timestamptz,
  approved_source text,
  approved_channel text,
  queued_at timestamptz,
  queued_late boolean,
  started_at timestamptz,
  started_source text,
  ready_at timestamptz,
  ready_source text,
  ready_in_batch boolean,
  delivered_at timestamptz,
  delivered_source text,
  delivered_without_ready boolean,
  reopened boolean,
  legacy_approved_at timestamptz,
  legacy_started_at timestamptz,
  legacy_start_invented boolean
)
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
#variable_conflict use_column
declare
  v_zone text := public.workshop_time_zone_internal(p_tenant_id);
begin
  return query
  with jobs as materialized (
    select j.id, j.arrival_date, j.approved_at as job_approved_at,
           j.converted_at as job_converted_at,
           j.started_at as job_started_at, j.completed_at as job_completed_at,
           j.delivered_at as job_delivered_at,
           public.mechanic_job_is_test_fixture_internal(j.job_number,
             j.client_request, j.diagnosis, j.work_performed, j.notes,
             customer.name, bike.brand, bike.model, bike.year,
             bike.serial_number) as is_test
      from public.mechanic_jobs j
      left join public.customers customer
        on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
      left join public.bikes bike
        on bike.id = j.bike_id and bike.tenant_id = j.tenant_id
     where j.tenant_id = p_tenant_id
       and j.deleted_at is null
       and (p_job_ids is null or j.id = any (p_job_ids))
  ), moves as materialized (
    -- Los cambios de estado que cuentan: ni uno deshecho ni su deshacer. Cada
    -- uno lleva lo que su estado hacía cuando se marcó.
    select t.job_id, t.occurred_at, t.actor_user_id,
           coalesce(t.to_phase, '') as to_phase,
           coalesce(t.to_triggers_start, false) as starts,
           coalesce(t.to_triggers_completion, false) as completes,
           coalesce(t.to_triggers_delivery, false) as delivers,
           upper(btrim(coalesce(status.code, ''))) = 'COMENZAR' as queues
      from public.mechanic_job_status_transitions t
      join jobs on jobs.id = t.job_id
      left join public.job_statuses status
        on status.id = t.to_status_id and status.tenant_id = t.tenant_id
     where t.tenant_id = p_tenant_id
       and t.undoes_transition_id is null
       and not exists (
         select 1
           from public.mechanic_job_status_transitions undo
          where undo.tenant_id = p_tenant_id
            and undo.undoes_transition_id = t.id)
  ), ends as materialized (
    select m.job_id,
           min(m.occurred_at) filter (where m.completes) as ready_at,
           (array_agg(m.actor_user_id order by m.occurred_at)
              filter (where m.completes))[1] as ready_actor,
           min(m.occurred_at) filter (where m.delivers) as delivered_at
      from moves m
     group by m.job_id
  ), marks as materialized (
    -- Lo que pasó antes del fin: «lista» o, sin ella, la entrega.
    select m.job_id,
           min(m.occurred_at) filter (where m.starts
             and m.occurred_at < coalesce(e.ready_at, e.delivered_at,
                                          'infinity'::timestamptz)) as en_curso_at,
           max(m.occurred_at) filter (where m.queues
             and m.occurred_at < coalesce(e.ready_at, e.delivered_at,
                                          'infinity'::timestamptz)) as comenzar_at,
           coalesce(bool_or(e.ready_at is not null
             and m.occurred_at > e.ready_at
             and m.to_phase in ('todo', 'in_progress')), false) as reopened
      from moves m
      join ends e on e.job_id = m.job_id
     group by m.job_id
  ), quote as materialized (
    select distinct on (notice.job_id) notice.job_id, notice.sent_at, notice.channel
      from public.workshop_customer_notices notice
      join jobs on jobs.id = notice.job_id
     where notice.tenant_id = p_tenant_id
       and notice.kind = 'quote_ready'
       and notice.state = 'sent'
       and notice.sent_at is not null
     order by notice.job_id, notice.sent_at
  ), approval as materialized (
    select distinct on (a.job_id) a.job_id, a.approved_at, a.channel
      from public.mechanic_job_approvals a
      join jobs on jobs.id = a.job_id
     where a.tenant_id = p_tenant_id
       and a.scope = 'quote'
       and a.undone_at is null
     order by a.job_id, a.approved_at
  ), dated as materialized (
    select jobs.id, jobs.is_test, jobs.arrival_date, jobs.job_approved_at,
           jobs.job_converted_at, jobs.job_started_at,
           ends.job_id is not null as has_moves,
           case when ends.job_id is not null then ends.ready_at
                else jobs.job_completed_at end as ready,
           case when ends.job_id is not null then ends.delivered_at
                else jobs.job_delivered_at end as delivered,
           ends.ready_actor,
           marks.en_curso_at, marks.comenzar_at,
           marks.reopened,
           case when marks.comenzar_at is not null
                then (marks.comenzar_at at time zone v_zone)::time >= time '17:00'
           end as late,
           quote.sent_at as quote_at, quote.channel as quote_channel,
           approval.approved_at as approval_at, approval.channel as approval_channel
      from jobs
      left join ends on ends.job_id = jobs.id
      left join marks on marks.job_id = jobs.id
      left join quote on quote.job_id = jobs.id
      left join approval on approval.job_id = jobs.id
  ), decided as materialized (
    -- La aprobación: la del registro; sin ella, la guardada en el trabajo si
    -- no es el sello de la conversión ni el del cierre.
    select dated.*,
           case
             when dated.approval_at is not null then dated.approval_at
             when dated.job_approved_at is null then null
             when dated.job_converted_at is not null
               and abs(extract(epoch from dated.job_approved_at
                                          - dated.job_converted_at)) < 5 then null
             when abs(extract(epoch from dated.job_approved_at - dated.ready)) < 120 then null
             when abs(extract(epoch from dated.job_approved_at - dated.delivered)) < 120 then null
             else dated.job_approved_at
           end as approved
      from dated
  ), estimated as materialized (
    -- Un «Comenzar» marcado desde las 17:00, sin «En curso»: la bici empieza
    -- en la apertura siguiente del calendario del taller (R-48), si ya estaba
    -- aprobada cuando se marcó.
    select decided.id,
           (select min(period.opens_at)
              from public.workshop_open_periods_internal(
                     p_tenant_id,
                     (decided.comenzar_at at time zone v_zone)::date,
                     (decided.comenzar_at at time zone v_zone)::date + 62) period
             where period.opens_at > decided.comenzar_at) as next_open_at
      from decided
     where decided.en_curso_at is null
       and decided.late
       and (decided.approved is null or decided.approved <= decided.comenzar_at)
  ), started as materialized (
    select decided.id,
           case when decided.en_curso_at is not null then decided.en_curso_at
                when estimated.next_open_at <= coalesce(decided.ready, 'infinity'::timestamptz)
                  then estimated.next_open_at
           end as start_value,
           case when decided.en_curso_at is not null then 'en_curso'
                when estimated.next_open_at <= coalesce(decided.ready, 'infinity'::timestamptz)
                  then 'comenzar_tarde'
           end as start_origin
      from decided
      left join estimated on estimated.id = decided.id
  )
  select decided.id,
         decided.is_test,
         decided.has_moves,
         decided.arrival_date,
         decided.quote_at,
         decided.quote_channel,
         decided.approved,
         case when decided.approval_at is not null then 'aprobacion'
              when decided.approved is not null then 'trabajo'
         end,
         decided.approval_channel,
         decided.comenzar_at,
         decided.late,
         started.start_value,
         started.start_origin,
         decided.ready,
         case when decided.ready is null then null
              when decided.has_moves then 'estado'
              else 'trabajo'
         end,
         case when decided.ready is not null and decided.has_moves then
           decided.ready_actor is not null and exists (
             select 1
               from public.mechanic_job_status_transitions other
              where other.tenant_id = p_tenant_id
                and other.occurred_at between decided.ready - interval '3 minutes'
                                          and decided.ready + interval '3 minutes'
                and other.job_id <> decided.id
                and other.actor_user_id = decided.ready_actor
                and coalesce(other.to_triggers_completion, false)
                and other.undoes_transition_id is null)
         end,
         decided.delivered,
         case when decided.delivered is null then null
              when decided.has_moves then 'estado'
              else 'trabajo'
         end,
         case when decided.delivered is not null and decided.has_moves
              then decided.ready is null or decided.ready > decided.delivered
         end,
         case when decided.ready is not null then coalesce(decided.reopened, false) end,
         decided.job_approved_at,
         decided.job_started_at,
         -- El inicio guardado es el del fin, sin un «En curso» antes: lo
         -- puso normalize_mechanic_job_lifecycle_timestamps al terminar.
         decided.job_started_at is not null
           and coalesce(decided.ready, decided.delivered) is not null
           and abs(extract(epoch from decided.job_started_at
                   - coalesce(decided.ready, decided.delivered))) < 120
           and decided.en_curso_at is null
    from decided
    join started on started.id = decided.id;
end;
$function$;

comment on function public.mechanic_job_milestones_internal_v1(uuid, uuid[]) is
  'R-47, en sombra: los hitos de cada trabajo con su fuente, sin inventar ninguno. Recepción, presupuesto enviado (aviso), aprobación (registro; o la del trabajo si no es el sello de la conversión ni el del cierre), «Comenzar», inicio (en_curso medido; comenzar_tarde estimado con el calendario del taller), lista y entregada (estado, o trabajo si no hay cambios registrados) y sus marcas. Sin [p_job_ids], todos los trabajos del taller (20261210004300).';

revoke all on function public.mechanic_job_milestones_internal_v1(uuid, uuid[])
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. La tabla de trabajos activos responde lo mismo, y la regla también
-- ---------------------------------------------------------------------------

do $same$
declare
  v_diff integer;
  v_rule_diff integer;
  v_jobs integer;
begin
  select count(*) into v_diff
    from ((select * from r47_active_before
           except all
           select tenant.id, active.*
             from public.tenants tenant
            cross join lateral public.workshop_active_jobs_internal_v1(tenant.id) active)
          union all
          (select tenant.id, active.*
             from public.tenants tenant
            cross join lateral public.workshop_active_jobs_internal_v1(tenant.id) active
           except all
           select * from r47_active_before)) changed;
  if v_diff <> 0 then
    raise exception 'R-47: la tabla de trabajos activos cambió en % filas', v_diff;
  end if;

  select count(*), count(*) filter (where before.is_test is distinct from
           public.mechanic_job_is_test_fixture_internal(j.job_number,
             j.client_request, j.diagnosis, j.work_performed, j.notes,
             customer.name, bike.brand, bike.model, bike.year,
             bike.serial_number))
    into v_jobs, v_rule_diff
    from r47_test_rule_before before
    join public.mechanic_jobs j on j.id = before.job_id
    left join public.customers customer
      on customer.id = j.customer_id and customer.tenant_id = j.tenant_id
    left join public.bikes bike
      on bike.id = j.bike_id and bike.tenant_id = j.tenant_id;
  if v_rule_diff <> 0 then
    raise exception 'R-47: la regla de prueba responde distinto en % de % trabajos', v_rule_diff, v_jobs;
  end if;
end
$same$;

commit;
