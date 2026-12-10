-- R-47, la aprobación de los hitos en sombra: sólo el cierre es un sello.
--
-- 20261210004300 dejaba desconocida toda aprobación guardada en el trabajo que
-- fuera la hora de la conversión del presupuesto. Medido con los trabajos
-- reales desde agosto, de las 168 aprobaciones guardadas sin registro:
-- - 93 se marcaron a menos de 2 minutos de «lista» o de la entrega: 70 son la
--   conversión al cerrar y 23 la marca de quien cerró. Son sellos;
-- - 47 conversiones se anotaron antes del cierre, días antes a veces
--   (PG-00718, el viernes 4 a las 19:15, con la bici todavía en el taller);
--   23 de ellas junto con un cambio de estado como «Comenzar» o «En curso».
--   Es cuando el taller anotó el sí;
-- - 28 no son conversión ni cierre.
--
-- Desde aquí la aprobación guardada vale salvo el sello del cierre. Nada más
-- cambia, y la función sigue sin lectores.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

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
           jobs.job_started_at,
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
    -- La aprobación: la del registro; sin ella, la guardada en el trabajo,
    -- salvo el sello del cierre: la marcada a menos de 2 minutos de «lista»
    -- o de la entrega. Una conversión del presupuesto anotada antes del
    -- cierre es cuando el taller anotó el sí, y vale.
    select dated.*,
           case
             when dated.approval_at is not null then dated.approval_at
             when dated.job_approved_at is null then null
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
  'R-47, en sombra: los hitos de cada trabajo con su fuente, sin inventar ninguno. Recepción, presupuesto enviado (aviso), aprobación (registro; o la del trabajo si no es el sello del cierre), «Comenzar», inicio (en_curso medido; comenzar_tarde estimado con el calendario del taller), lista y entregada (estado, o trabajo si no hay cambios registrados) y sus marcas. Sin [p_job_ids], todos los trabajos del taller (20261210004300; la aprobación, 20261210021700).';

revoke all on function public.mechanic_job_milestones_internal_v1(uuid, uuid[])
  from public, anon, authenticated;

do $same$
declare
  v_known integer;
  v_closing integer;
begin
  select count(*) filter (where m.approved_source = 'trabajo'),
         count(*) filter (where m.approved_source = 'trabajo'
           and (abs(extract(epoch from m.approved_at - m.ready_at)) < 120
                or abs(extract(epoch from m.approved_at - m.delivered_at)) < 120))
    into v_known, v_closing
    from public.tenants tenant
   cross join lateral public.mechanic_job_milestones_internal_v1(tenant.id) m;
  if v_closing <> 0 then
    raise exception 'R-47: % aprobaciones del cierre quedaron como decisión', v_closing;
  end if;
end
$same$;

commit;
